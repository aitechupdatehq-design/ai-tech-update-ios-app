import SwiftUI
import AuthenticationServices

// MARK: - Account (Settings → Account)

/// The account home for 2.0. Signed out, it is the sign-in / sign-up
/// form (email + password — the backend has email confirmation on,
/// so a fresh sign-up may land in the "check your email" state, and
/// this screen says exactly that instead of pretending otherwise).
/// Signed in, it shows the profile summary and leads to profile
/// editing and account deletion.
struct AccountView: View {
    @EnvironmentObject private var auth: AuthStore 
    @Environment(\.colorScheme) private var colorScheme

    @State private var email = ""
    @State private var password = ""
    @State private var mode: Mode = .signIn
    /// Show/hide for the password field (2.0 fixes, Dec 2, 2026): the
    /// bare SecureField rendered as an unlabelled blank row on the
    /// light row background, so the form now labels both credential
    /// fields explicitly and offers an eye toggle.
    @State private var isPasswordVisible = false 
    @State private var appleRawNonce = ""

    private enum Mode {
        case signIn, signUp
    }

    var body: some View {
        List {
            if auth.isSignedIn {
                signedInSections
            } else {
                signedOutSections
            }
        }
        .scrollContentBackground(.hidden)
        .background(BrandBackground())
        .tint(Color.accentText)
        .navigationTitle(L("Account"))
        .hideAncestorNavigationBar()
    }

    // MARK: Signed out

    @ViewBuilder
    private var signedOutSections: some View {
        Section {
            Picker(L("Mode"), selection: $mode) {
                Text(L("Sign In")).tag(Mode.signIn)
                Text(L("Create Account")).tag(Mode.signUp)
            }
            .pickerStyle(.segmented)

            // Labelled credential rows (2.0 fixes, Dec 2, 2026): a
            // visible caption above each field plus a forced primary
            // text colour, so neither field can read as empty space
            // the way the unlabelled SecureField did.
            VStack(alignment: .leading, spacing: 4) {
                Text(L("Email"))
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

            VStack(alignment: .leading, spacing: 4) {
                Text(L("Password"))
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondaryText)
                HStack(spacing: 8) {
                    if isPasswordVisible {
                        TextField(L("Password"), text: $password)
                            .foregroundColor(.primaryText)
                            .textContentType(mode == .signIn ? .password : .newPassword)
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            #endif
                    } else {
                        SecureField(L("Password"), text: $password)
                            .foregroundColor(.primaryText)
                            .textContentType(mode == .signIn ? .password : .newPassword)
                    }
                    Button {
                        isPasswordVisible.toggle()
                    } label: {
                        Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                            .foregroundColor(.secondaryText)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(L(isPasswordVisible ? "Hide password" : "Show password"))
                }
            }

            Button {
                Task {
                    if mode == .signIn {
                        await auth.signIn(email: email.trimmingCharacters(in: .whitespaces),
                                          password: password)
                    } else {
                        await auth.signUp(email: email.trimmingCharacters(in: .whitespaces),
                                          password: password)
                    }
                }
            } label: {
                HStack {
                    Text(L(mode == .signIn ? "Sign In" : "Create Account"))
                    if auth.isBusy {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(email.isEmpty || password.isEmpty || auth.isBusy)
        } header: {
            Text(L("AI Tech Update Account"))
        } footer: {
            Text(L("An account syncs your saved stories and profile across your devices. Everything else in the app works the same signed out."))
        }
        .listRowBackground(Color.rowBackground)

                Section {
            SignInWithAppleButton(.continue) { request in
                let rawNonce = OAuthNonce.makeRaw()
                appleRawNonce = rawNonce
                request.nonce = OAuthNonce.sha256Hex(rawNonce)
                request.requestedScopes = [.fullName, .email]
            } onCompletion: { result in
                Task { await auth.completeAppleSignIn(result: result, rawNonce: appleRawNonce) }
            }
            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
            .frame(height: 48)
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))

            Button {
                Task { await auth.signInWithGoogle() }
            } label: {
                HStack(spacing: 10) {
                    // Text "G" in Google's blue stands in for the
                    // official multicolour G asset, which the project
                    // does not ship yet (see ACCOUNT-PROVIDERS.md).
                    Text("G")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(Color(hex: "4285F4"))
                    Text(L("Continue with Google"))
                        .fontWeight(.medium)
                        .foregroundColor(Color(hex: "1F1F1F"))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.black.opacity(0.15), lineWidth: 1)
                )
            }
            .buttonStyle(.borderless)
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
        } header: {
            Text(L("Or continue with"))
        } footer: {
            Text(L("Apple and Google handle the sign-in themselves — we never see those passwords. If you hide your email with Apple, Apple gives us a private relay address instead; it still forwards to you."))
        }
        .listRowBackground(Color.rowBackground)
        if let pending = auth.pendingConfirmationEmail {
            Section {
                Label {
                    Text(L("Check your email to confirm your account — we sent a confirmation link to \(pending). Then come back here and sign in."))
                        .foregroundColor(.primaryText)
                } icon: {
                    Image(systemName: "envelope.badge")
                        .foregroundColor(Color.accentText)
                }
            }
            .listRowBackground(Color.rowBackground)
        }

        if let error = auth.lastError {
            Section {
                Text(error)
                    .foregroundColor(.red)
                    .font(.callout)
            }
            .listRowBackground(Color.rowBackground)
        }
    }

    // MARK: Signed in

    @ViewBuilder
    private var signedInSections: some View {
        Section {
            HStack(spacing: 14) {
                ProfileAvatarView(avatarURL: auth.profile?.avatarURL, size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(auth.profile?.displayName ?? auth.pendingSocialDisplayName ?? auth.session?.email ?? "")
                        .font(.headline)
                        .foregroundColor(.primaryText)
                    if let handle = auth.profile?.handle {
                        Text("@\(handle)")
                            .font(.subheadline)
                            .foregroundColor(.secondaryText)
                    } else if let email = auth.session?.email {
                        Text(email)
                            .font(.subheadline)
                            .foregroundColor(.secondaryText)
                    }
                }
            }
        }
        .listRowBackground(Color.rowBackground)

        if auth.needsProfileSetup {
            Section {
                NavigationLink {
                    ProfileEditView(isSetup: true)
                } label: {
                    Label(L("Finish setting up your profile"), systemImage: "person.crop.circle.badge.plus")
                        .foregroundColor(.primaryText)
                }
                Text(L("Pick a display name and a unique handle to complete your account."))
                    .font(.caption)
                    .foregroundColor(.secondaryText)
            } header: {
                Text(L("One more step"))
            }
            .listRowBackground(Color.rowBackground)
        } else {
            Section {
                NavigationLink {
                    ProfileEditView(isSetup: false)
                } label: {
                    Label(L("Edit Profile"), systemImage: "person.crop.circle")
                        .foregroundColor(.primaryText)
                }
            }
            .listRowBackground(Color.rowBackground)
        }

        Section {
            Button(role: .destructive) {
                Task { await auth.signOut() }
            } label: {
                Text(L("Sign Out"))
            }
        }
        .listRowBackground(Color.rowBackground)

        Section {
            NavigationLink {
                DeleteAccountView()
            } label: {
                Label(L("Delete Account"), systemImage: "trash")
                    .foregroundColor(.red)
            }
        } header: {
            Text(L("Danger zone"))
        }
        .listRowBackground(Color.rowBackground)
    }
}

// MARK: - Avatar rendering

/// Renders a profile's avatar from its stored value: an uploaded
/// photo's public URL, an "asset:<name>" bundled AI character image,
/// a "preset:<id>" brand mark, or — with none of those — a neutral
/// placeholder. Presets are drawn from the brand colours so they
/// read as part of the app, not stock imagery.
struct ProfileAvatarView: View {
    let avatarURL: String?
    var size: CGFloat = 44

    var body: some View {
        Group {
            if let avatarURL, avatarURL.hasPrefix("asset:") {
                Image(String(avatarURL.dropFirst("asset:".count)))
                    .resizable()
                    .scaledToFill()
            } else if let avatarURL, let url = URL(string: avatarURL), avatarURL.hasPrefix("http") {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    placeholder
                }
            } else {
                presetView
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    private var placeholder: some View {
        Circle()
            .fill(Color.rowBackground)
            .overlay(
                Image(systemName: "person.fill")
                    .foregroundColor(.secondaryText)
            )
    }

    @ViewBuilder
    private var presetView: some View {
        let preset = avatarURL?.hasPrefix("preset:") == true
            ? String(avatarURL!.dropFirst("preset:".count))
            : "chip-lime"
        ZStack {
            Circle().fill(
                LinearGradient(
                    colors: preset == "mark-navy"
                        ? [Color.accentText, Color.brandNavy]
                        : [Color.brandNavy, Color.accentText.opacity(0.55)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
            )
            Image(systemName: preset == "ring-lime" ? "circle.circle" : "cpu")
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundColor(preset == "mark-navy" ? Color.brandNavy : .white)
        }
    }
}
