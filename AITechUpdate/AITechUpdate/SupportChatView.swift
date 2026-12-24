import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Support chat store

/// State for the support chat (SPEC.md §1): the user's one thread,
/// its confirmed messages, and any local sends still in flight.
///
/// Sends are optimistic but honest: a message appears immediately as
/// "sending", and if the request fails it stays on screen marked
/// "Not sent — tap to retry" — nothing is silently dropped. Every send
/// carries a client UUID the database treats as unique, so a retry
/// (or a send that landed while the response was lost) can never
/// double-post.
///
/// There is no realtime client in this app (no third-party SDKs), so
/// while the chat is on screen the store re-fetches every 15 seconds;
/// Andrew's reply appears on the next poll, and the unread badge is
/// driven by the same fetch from the Support screen.
@MainActor
final class SupportChatStore: ObservableObject {
    @Published private(set) var thread: SupportThread?
    @Published private(set) var messages: [SupportMessage] = []
    @Published private(set) var pending: [PendingMessage] = []
    @Published private(set) var unreadCount = 0
    @Published private(set) var isLoading = false
    @Published var lastError: String?

    private var identity: SupportChatService.Identity?
    private var pollTask: Task<Void, Never>?

    /// 3.3 (priority support): the owner's Plus entitlement, kept in
    /// step by SupportView (which owns the MembershipStore). Passed to
    /// openThread so the thread row carries the flag for the console.
    var isPlus = false

    struct PendingMessage: Identifiable, Equatable {
        let clientID: String
        let body: String
        var failed: Bool
        var id: String { clientID }
    }

    // MARK: Badge

    /// Launch / foreground badge refresh. Never creates an identity:
    /// someone who has never opened Support simply has no thread and
    /// no badge.
    func refreshBadge(auth: AuthStore) async {
        guard let identity = try? await SupportChatService.identity(
            auth: auth, allowAnonymous: false) else {
            unreadCount = 0
            return
        }
        self.identity = identity
        if let thread = try? await SupportChatService.fetchThread(identity: identity) {
            self.thread = thread
            unreadCount = thread.unreadForUser
        } else {
            unreadCount = 0
        }
    }

    // MARK: Chat lifecycle

    /// Opens Support: resolves the identity (creating the silent
    /// anonymous session on first ever open), creates or refreshes the
    /// thread, loads history, and clears the user's unread counter.
    func start(auth: AuthStore) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let identity = try await SupportChatService.identity(
                auth: auth, allowAnonymous: true)
            self.identity = identity
            let thread = try await SupportChatService.openThread(identity: identity, isPlus: isPlus)
            self.thread = thread
            await reloadMessages()
            if thread.unreadForUser > 0 {
                try? await SupportChatService.updateThread(
                    identity: identity, threadID: thread.id,
                    clearUnread: true, contactEmail: nil)
                self.thread?.unreadForUser = 0
            }
            unreadCount = 0
            lastError = nil
        } catch {
            lastError = (error as NSError).localizedDescription
        }
    }

    /// Polls for Andrew's replies while the chat is visible.
    func startPolling(auth: AuthStore) {
        stopPolling()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard let self, !Task.isCancelled else { return }
                await self.pollOnce()
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    private func pollOnce() async {
        guard let identity, let thread else { return }
        let before = messages.count
        await reloadMessages()
        if let fresh = try? await SupportChatService.fetchThread(identity: identity) {
            self.thread = fresh
            // A new admin message arrived while the user is looking at
            // the chat: it is read by definition, so clear the counter
            // server-side too.
            if messages.count > before, fresh.unreadForUser > 0 {
                try? await SupportChatService.updateThread(
                    identity: identity, threadID: thread.id,
                    clearUnread: true, contactEmail: nil)
                self.thread?.unreadForUser = 0
            }
        }
    }

    private func reloadMessages() async {
        guard let identity, let thread else { return }
        guard let fetched = try? await SupportChatService.fetchMessages(
            identity: identity, threadID: thread.id) else { return }
        messages = fetched
        // A pending send whose client UUID is now in the confirmed
        // history has landed — drop the local copy.
        let confirmedClientIDs = Set(fetched.map(\.clientID))
        pending.removeAll { confirmedClientIDs.contains($0.clientID) }
    }

    // MARK: Sending

    func send(body rawBody: String, auth: AuthStore) async {
        let body = rawBody.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        if identity == nil || thread == nil {
            await start(auth: auth)
        }
        guard let identity, let thread else {
            lastError = L("Support isn't available right now. Please try again later.")
            return
        }
        let item = PendingMessage(
            clientID: UUID().uuidString.lowercased(),
            body: String(body.prefix(4000)),
            failed: false)
        pending.append(item)
        await deliver(item, identity: identity, threadID: thread.id)
    }

    func retry(_ item: PendingMessage, auth: AuthStore) async {
        guard let identity, let thread else {
            await start(auth: auth)
            return
        }
        if let index = pending.firstIndex(of: item) {
            pending[index].failed = false
        }
        // Same client UUID as the first attempt — the database unique
        // index makes this retry idempotent.
        await deliver(item, identity: identity, threadID: thread.id)
    }

    private func deliver(_ item: PendingMessage,
                         identity: SupportChatService.Identity,
                         threadID: String) async {
        do {
            try await SupportChatService.sendMessage(
                identity: identity, threadID: threadID,
                clientID: item.clientID, body: item.body)
            await reloadMessages()
            pending.removeAll { $0.clientID == item.clientID }
            lastError = nil
        } catch SupportChatService.SupportError.rateLimited {
            pending.removeAll { $0.clientID == item.clientID }
            lastError = L("You're sending messages very quickly — give it a few minutes.")
        } catch {
            if let index = pending.firstIndex(where: { $0.clientID == item.clientID }) {
                pending[index].failed = true
            }
        }
    }

    // MARK: Contact email

    func saveContactEmail(_ email: String, auth: AuthStore) async {
        guard let identity, let thread else { return }
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await SupportChatService.updateThread(
                identity: identity, threadID: thread.id,
                clearUnread: false,
                contactEmail: String(trimmed.prefix(254)))
            self.thread?.contactEmail = trimmed.isEmpty ? nil : trimmed
            lastError = nil
        } catch {
            lastError = (error as NSError).localizedDescription
        }
    }
}

// MARK: - Support chat view

/// The Support chat screen (More / Settings → Support → "Chat with
/// support"). One ongoing conversation: the user's messages on the
/// right, Andrew's replies on the left under "Andrew — Support".
/// Text only in v1 — no attachments, no voice notes.
struct SupportChatView: View {
    @EnvironmentObject private var auth: AuthStore
    @StateObject private var store: SupportChatStore
    @State private var draft = ""
    @State private var emailDraft = ""
    @State private var emailLoaded = false

    init(store: SupportChatStore? = nil) {
        _store = StateObject(wrappedValue: store ?? SupportChatStore())
    }

    var body: some View {
        VStack(spacing: 0) {
            contactEmailBar
            messageList
            if let lastError = store.lastError {
                Text(lastError)
                    .font(.footnote)
                    .foregroundColor(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                    .padding(.top, 6)
            }
            composer
        }
        .background(BrandBackground())
        .navigationTitle(L("Support"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await store.start(auth: auth)
            if !emailLoaded {
                emailDraft = store.thread?.contactEmail ?? ""
                emailLoaded = true
            }
            store.startPolling(auth: auth)
        }
        .onDisappear { store.stopPolling() }
    }

    // MARK: Contact email

    /// "Email me when you reply — optional." Stored on the thread;
    /// used only if Andrew answers by email instead of in-app.
    @ViewBuilder
    private var contactEmailBar: some View {
        if store.thread != nil {
            HStack(spacing: 8) {
                Image(systemName: "envelope")
                    .foregroundColor(.secondaryText)
                TextField(L("Email me when you reply — optional"), text: $emailDraft)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.footnote)
                if emailDraft != (store.thread?.contactEmail ?? "") {
                    Button(L("Save")) {
                        Task { await store.saveContactEmail(emailDraft, auth: auth) }
                    }
                    .font(.footnote.bold())
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            Divider()
        }
    }

    // MARK: Messages

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if store.isLoading && store.messages.isEmpty && store.pending.isEmpty {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    } else if store.messages.isEmpty && store.pending.isEmpty {
                        emptyState
                    }
                    ForEach(store.messages) { message in
                        bubble(for: message)
                            .id(message.id)
                    }
                    ForEach(store.pending) { item in
                        pendingBubble(for: item)
                            .id(item.clientID)
                    }
                }
                .padding()
            }
            .onChange(of: store.messages.count) { _, _ in scrollToBottom(proxy) }
            .onChange(of: store.pending.count) { _, _ in scrollToBottom(proxy) }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Ask a question or report a problem — Andrew reads and replies personally."))
                .font(.callout)
                .foregroundColor(.primaryText)
            Text(L("Support messages are stored on our server so we can reply. They're private between you and the support team, but not end-to-end encrypted."))
                .font(.footnote)
                .foregroundColor(.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 24)
    }

    private func bubble(for message: SupportMessage) -> some View {
        HStack {
            if message.isFromUser { Spacer(minLength: 48) }
            VStack(alignment: message.isFromUser ? .trailing : .leading, spacing: 3) {
                if !message.isFromUser {
                    Text(L("Andrew — Support"))
                        .font(.caption2.bold())
                        .foregroundColor(.secondaryText)
                }
                Text(message.body)
                    .font(.callout)
                    .foregroundColor(message.isFromUser ? Color.brandNavy : .primaryText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(message.isFromUser ? Color.brandLime : Color.rowBackground))
                Text(message.date, style: .time)
                    .font(.caption2)
                    .foregroundColor(.secondaryText)
            }
            if !message.isFromUser { Spacer(minLength: 48) }
        }
    }

    private func pendingBubble(for item: SupportChatStore.PendingMessage) -> some View {
        HStack {
            Spacer(minLength: 48)
            VStack(alignment: .trailing, spacing: 3) {
                Text(item.body)
                    .font(.callout)
                    .foregroundColor(Color.brandNavy)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(Color.brandLime.opacity(0.55)))
                if item.failed {
                    Button {
                        Task { await store.retry(item, auth: auth) }
                    } label: {
                        Label(L("Not sent — tap to retry"), systemImage: "exclamationmark.circle")
                            .font(.caption2.bold())
                            .foregroundColor(.red)
                    }
                } else {
                    Text(L("Sending…"))
                        .font(.caption2)
                        .foregroundColor(.secondaryText)
                }
            }
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        let target = store.pending.last?.clientID ?? store.messages.last?.id
        guard let target else { return }
        withAnimation(.easeOut(duration: 0.2)) {
            proxy.scrollTo(target, anchor: .bottom)
        }
    }

    // MARK: Composer

    private var composer: some View {
        VStack(spacing: 4) {
            Divider()
            HStack(alignment: .bottom, spacing: 8) {
                TextField(L("Message support"), text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .textFieldStyle(.roundedBorder)
                Button {
                    let text = draft
                    draft = ""
                    Task { await store.send(body: text, auth: auth) }
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal)
            .padding(.top, 6)
            Text(L("Support messages are stored on our server so we can reply. They're private between you and the support team, but not end-to-end encrypted."))
                .font(.caption2)
                .foregroundColor(.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
                .padding(.bottom, 6)
        }
    }
}

// MARK: - Entry row (Support screen → chat)

/// The "Chat with support" row for the Support screen's Help section,
/// with the unread badge. SupportView owns a SupportChatStore, passes
/// its unreadCount here, and hands the same store to SupportChatView
/// so the badge and the chat never disagree.
struct SupportChatLinkRow: View {
    var unreadCount: Int

    var body: some View {
        HStack {
            Label(L("Chat with Support"), systemImage: "bubble.left.and.bubble.right")
                .frame(maxWidth: .infinity)
            if unreadCount > 0 {
                Text("\(unreadCount)")
                    .font(.caption2.bold())
                    .foregroundColor(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.red))
            }
        }
    }
}
