import SwiftUI

// MARK: - Account deletion

/// The account-deletion screen Apple requires, wired to the
/// delete-account Edge Function. The wording matters and is
/// deliberate: it states plainly what deletion removes AND what it
/// does not — a Plus subscription is billed through Apple and is NOT
/// cancelled by deleting the account, so the user is told to cancel
/// it separately if they have one. Deletion needs an explicit
/// two-step confirmation; there is no undo.
struct DeleteAccountView: View {
    @EnvironmentObject private var auth: AuthStore
    @Environment(\.dismiss) private var dismiss

    @State private var showConfirmation = false
    @State private var isDeleting = false
    @State private var deleteError: String?

    var body: some View {
        List {
            Section {
                Text(L("Deleting your account permanently removes:"))
                    .foregroundColor(.primaryText)
                Label(L("Your profile (name, handle, bio, picture)"), systemImage: "person.crop.circle")
                Label(L("Your saved stories on this account"), systemImage: "bookmark")
                Label(L("This device's push-notification registration for your account"), systemImage: "bell.slash")
            } header: {
                Text(L("What gets deleted"))
            }
            .listRowBackground(Color.rowBackground)

            Section {
                Text(L("Deleting your account does NOT cancel an AI Tech Update Plus subscription. Subscriptions are billed by Apple — if you have Plus, cancel it separately in the Settings app under your Apple ID → Subscriptions, or it will keep renewing."))
                    .foregroundColor(.primaryText)
                Text(L("Stories saved only on this device (not synced to your account) stay on the device."))
                    .font(.callout)
                    .foregroundColor(.secondaryText)
            } header: {
                Text(L("What does not change"))
            }
            .listRowBackground(Color.rowBackground)

            if let deleteError {
                Section {
                    Text(deleteError)
                        .foregroundColor(.red)
                        .font(.callout)
                }
                .listRowBackground(Color.rowBackground)
            }

            Section {
                Button(role: .destructive) {
                    showConfirmation = true
                } label: {
                    HStack {
                        Text(L("Delete My Account"))
                        if isDeleting {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(isDeleting)
            }
            .listRowBackground(Color.rowBackground)
        }
        .scrollContentBackground(.hidden)
        .background(BrandBackground())
        .tint(Color.accentText)
        .navigationTitle(L("Delete Account"))         .
                .hideAncestorNavigationBar()
        .confirmationDialog(
            L("Delete your account permanently?"),
            isPresented: $showConfirmation,
            titleVisibility: .visible
        ) {
            Button(L("Delete Permanently"), role: .destructive) {
                Task { await performDeletion() }
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("This cannot be undone. Your profile, saved stories and push registration will be removed. This does NOT cancel a Plus subscription."))
        }
    }

    private func performDeletion() async {
        isDeleting = true
        deleteError = nil
        let succeeded = await auth.deleteAccount()
        isDeleting = false
        if succeeded {
            // The account is gone and AuthStore has cleared the local
            // session; popping back to Settings shows the signed-out
            // state.
            dismiss()
        } else {
            deleteError = auth.lastError
                ?? L("Deletion did not complete. Please check your connection and try again.")
        }
    }
}
