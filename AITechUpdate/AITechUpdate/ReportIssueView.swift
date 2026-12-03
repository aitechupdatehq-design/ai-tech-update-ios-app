import SwiftUI
import UIKit

/// "Report an issue" (3.1): a short form — category, subject, details,
/// optional email for a reply — that inserts into the `issue_reports`
/// table with the publishable key (see reports-schema.sql). The policy
/// is insert-only: the app can file a report but can never read anyone's,
/// including its own.
///
/// Context rides along automatically (app version, build, device model,
/// OS) so a report is actionable without a back-and-forth. When the form
/// is opened from a story, that story's id is attached too.
///
/// Every submitted report also triggers a notification email to the
/// channel inbox (report-notify Edge Function), with Reply-To set to the
/// reporter's email when they gave one.
///
/// Abuse guards (SECURITY-3.1 item 6): the database caps subject at
/// 200 / details at 4000 / email at 254 characters and the submit path
/// clamps to the same limits, so a long paste can never fail against
/// the constraint; SubmissionCooldown limits this device to one report
/// per 30 seconds.
struct ReportIssueView: View {
    /// Set when reporting from a story screen; nil from Settings/Support.
    var storyID: String? = nil
    /// The category the form opens on: "content" from a story screen,
    /// "playback" from a video screen, "bug" everywhere else.
    var initialCategory: String = "bug"

    @EnvironmentObject private var auth: AuthStore
    @State private var category: String
    @State private var subject = ""
    @State private var details = ""
    @State private var email = ""
    @State private var isSubmitting = false
    @State private var didSend = false
    @State private var submitError: String?

    init(storyID: String? = nil, initialCategory: String = "bug") {
        self.storyID = storyID
        self.initialCategory = initialCategory
        _category = State(initialValue: initialCategory)
    }

    private let categories: [(value: String, label: String)] = [
        ("bug", "Something's broken"),
        ("content", "A story is wrong"),
        ("playback", "Video won't play"),
        ("account", "Account problem"),
        ("other", "Other"),
    ]

    /// Client-side mirrors of the database caps (reports-schema.sql).
    private enum Cap {
        static let subject = 200
        static let details = 4000
        static let email = 254
    }

    var body: some View {
        Form {
            if didSend {
                Section {
                    Label {
                        Text(L("Thanks — your report is in. If you left an email, we'll reply there."))
                    } icon: {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.accentText)
                    }
                }
                .listRowBackground(Color.rowBackground)
            } else {
                formSections
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.screenBackground)
        .navigationTitle(L("Report an Issue"))
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var formSections: some View {
        Section {
            Picker(L("What's this about?"), selection: $category) {
                ForEach(categories, id: \.value) { item in
                    Text(L(item.label)).tag(item.value)
                }
            }
            TextField(L("Subject"), text: $subject)
        } header: {
            Text(L("Category"))
        }
        .listRowBackground(Color.rowBackground)

        Section {
            TextField(L("What happened? The more detail, the faster the fix."),
                      text: $details, axis: .vertical)
                .lineLimit(4...10)
        } header: {
            Text(L("Details"))
        }
        .listRowBackground(Color.rowBackground)

        Section {
            TextField(L("Email (only used to reply to this report)"), text: $email)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Text(L("Your app version and device are included automatically so the issue is easier to track down."))
                .font(.footnote)
                .foregroundColor(.secondaryText)
        } header: {
            Text(L("Reply"))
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
                    Text(L("Send Report"))
                    if isSubmitting {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                      || details.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                      || isSubmitting)
        }
        .listRowBackground(Color.rowBackground)
    }

    // MARK: Submission

    private func submit() async {
        guard SubmissionCooldown.canSend("issueReport") else {
            submitError = L("You've just sent a report — give it a few seconds before sending another.")
            return
        }
        isSubmitting = true
        submitError = nil
        defer { isSubmitting = false }
        do {
            var request = SupabaseHTTP.request(
                url: SupabaseConfig.restURL.appendingPathComponent("issue_reports"),
                method: "POST", accessToken: auth.session?.accessToken)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
            var payload: [String: Any] = [
                "category": category,
                "subject": String(subject.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Cap.subject)),
                "details": String(details.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Cap.details)),
                "app_version": Self.appVersion,
                "build": Self.appBuild,
                "platform": Self.platform,
                "device_model": Self.deviceModel,
            ]
            let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedEmail.isEmpty {
                payload["contact_email"] = String(trimmedEmail.prefix(Cap.email))
            }
            if let storyID {
                payload["story_id"] = storyID
            }
            if let userID = auth.session?.userID {
                payload["user_id"] = userID
            }
            request.httpBody = try JSONSerialization.data(withJSONObject: payload)
            let (data, response) = try await URLSession.shared.data(for: request)
            try SupabaseHTTP.ensureSuccess(response, data: data)
            SubmissionCooldown.record("issueReport")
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
        "iOS \(UIDevice.current.systemVersion)"
    }

    private static var deviceModel: String {
        var info = utsname()
        uname(&info)
        let machine = Mirror(reflecting: info.machine)
        return machine.children.reduce("") { acc, child in
            guard let value = child.value as? Int8, value != 0 else { return acc }
            return acc + String(UnicodeScalar(UInt8(value)))
        }
    }
}
