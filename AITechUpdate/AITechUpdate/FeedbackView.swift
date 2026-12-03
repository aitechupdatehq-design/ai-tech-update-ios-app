import SwiftUI

// MARK: - Submit Feedback (Settings → Support → Submit Feedback)

/// A one-screen feedback form: a category, a message, and an optional
/// email for a reply. Submissions insert straight into the `feedback`
/// table on the AI Tech Update Supabase project (schema:
/// fixes-2026-12-02/feedback-schema.sql) with the publishable key.
/// The table's only client policy is INSERT — the app can send
/// feedback but can never read anyone's, including its own.
///
/// Works signed out (user_id stays null) and signed in (the account
/// is attached and the reply email prefilled from the session — both
/// remain editable). App version, build and platform ride along
/// automatically so a report says what it was sent from.
struct FeedbackView: View {
    @EnvironmentObject private var auth: AuthStore

    @State private var category = "bug"
    @State private var message = ""
    @State private var email = ""
    @State private var isSubmitting = false
    @State private var submitError: String?
    @State private var didSend = false
    @State private var didPrefill = false

    /// Stored values match the table's CHECK constraint exactly.
    private static let categories: [(value: String, label: String)] = [
        ("bug", "Bug report"),
        ("idea", "Idea"),
        ("other", "Other"),
    ]

    var body: some View {
        List {
            if didSend {
                Section {
                    Label {
                        Text(L("Thanks — your feedback is on its way to the AI Tech Update team."))
                            .foregroundColor(.primaryText)
                    } icon: {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(Color.accentText)
                    }
                    Button(L("Send another")) {
                        message = ""
                        submitError = nil
                        didSend = false
                    }
                }
                .listRowBackground(Color.rowBackground)
            } else {
                formSections
            }
        }
        .scrollContentBackground(.hidden)
        .background(BrandBackground())
        .tint(Color.accentText)
        .navigationTitle(L("Submit Feedback"))
        .hideAncestorNavigationBar()
        .onAppear {
            guard !didPrefill else { return }
            didPrefill = true
            if email.isEmpty, let sessionEmail = auth.session?.email {
                email = sessionEmail
            }
        }
    }

    @ViewBuilder
    private var formSections: some View {
        Section {
            Picker(L("Category"), selection: $category) {
                ForEach(Self.categories, id: \.value) { entry in
                    Text(L(entry.label)).tag(entry.value)
                }
            }
            .foregroundColor(.primaryText)
        } header: {
            Text(L("What is this about?"))
        }
        .listRowBackground(Color.rowBackground)

        Section {
            // Labelled rows, same treatment as the account form: a
            // visible caption above the field, so nothing reads as an
            // empty box.
            VStack(alignment: .leading, spacing: 4) {
                Text(L("Message"))
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondaryText)
                TextField(L("Your message"), text: $message, axis: .vertical)
                    .foregroundColor(.primaryText)
                    .lineLimit(4...8)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(L("Email for a reply (optional)"))
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondaryText)
                TextField(L("Email"), text: $email)
                    .foregroundColor(.primaryText)
                    .textContentType(.emailAddress)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    #endif
            }
        } footer: {
            Text(L("Feedback goes to the AI Tech Update team. Your email is only used to reply to this feedback — nothing else."))
        }
        .listRowBackground(Color.rowBackground)

        if let submitError {
            Section {
                Text(submitError)
                    .foregroundColor(.red)
                    .font(.callout)
            }
            .listRowBackground(Color.rowBackground)
        }

        Section {
            Button {
                Task { await submit() }
            } label: {
                HStack {
                    Text(L("Send Feedback"))
                    if isSubmitting {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSubmitting)
        }
        .listRowBackground(Color.rowBackground)
    }

    // MARK: Submission

    private func submit() async {
        // 3.1 (security item 6): one feedback submission per 30
        // seconds from this device — the client half of the abuse
        // guards, shared with the issue-report form.
        guard SubmissionCooldown.canSend("feedback") else {
            submitError = L("You've just sent feedback — give it a few seconds before sending more.")
            return
        }
        isSubmitting = true
        submitError = nil
        defer { isSubmitting = false }
        do {
            var request = SupabaseHTTP.request(
                url: SupabaseConfig.restURL.appendingPathComponent("feedback"),
                method: "POST", accessToken: await auth.freshAccessToken())
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
            var payload: [String: Any] = [
                "category": category,
                "message": message.trimmingCharacters(in: .whitespacesAndNewlines),
                "app_version": Self.appVersion,
                "build": Self.appBuild,
                "platform": Self.platform,
            ]
            let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedEmail.isEmpty {
                payload["email"] = trimmedEmail
            }
            if let userID = auth.session?.userID {
                payload["user_id"] = userID
            }
            request.httpBody = try JSONSerialization.data(withJSONObject: payload)
            let (data, response) = try await URLSession.shared.data(for: request)
            try SupabaseHTTP.ensureSuccess(response, data: data)
            SubmissionCooldown.record("feedback")
            didSend = true
        } catch {
            // The typed text stays put — only the error is new.
            submitError = (error as NSError).localizedDescription
        }
    }

    private static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }

    private static var appBuild: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
    }

    private static var platform: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let versionString = "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        #if os(iOS)
        return "iOS \(versionString)"
        #elseif os(macOS)
        return "macOS \(versionString)"
        #else
        return versionString
        #endif
    }
}
