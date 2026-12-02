import SwiftUI
import PhotosUI

// MARK: - Profile editing

/// Edit (or, right after first sign-in, create) the user's profile:
/// display name, unique handle, bio, location, favourite topics, and
/// a profile picture — one of the brand presets, or an uploaded photo
/// stored in the avatars bucket under the user's own folder. Optional
/// fields stay optional; only the display name and handle are asked
/// for during setup.
struct ProfileEditView: View {
    @EnvironmentObject private var auth: AuthStore
    @Environment(\.dismiss) private var dismiss

    let isSetup: Bool

    @State private var displayName = ""
    @State private var handle = ""
    @State private var bio = ""
    @State private var location = ""
    @State private var avatarURL: String?
    @State private var favouriteTopics: Set<String> = []

    @State private var photoItem: PhotosPickerItem?
    @State private var isUploadingPhoto = false
    @State private var didLoad = false

    private static let presets = ["chip-lime", "mark-navy", "ring-lime"]

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    ProfileAvatarView(avatarURL: avatarURL, size: 60)
                    VStack(alignment: .leading, spacing: 6) {
                        Picker(L("Picture"), selection: presetSelection) {
                            Text(L("Uploaded photo")).tag(String?.none)
                            ForEach(Self.presets, id: \.self) { preset in
                                Text(presetLabel(preset)).tag(Optional("preset:\(preset)"))
                            }
                        }
                        .pickerStyle(.menu)

                        PhotosPicker(selection: $photoItem, matching: .images) {
                            HStack {
                                Text(L("Upload a photo"))
                                if isUploadingPhoto {
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(isUploadingPhoto)
                    }
                }
            } header: {
                Text(L("Profile picture"))
            }
            .listRowBackground(Color.rowBackground)

            Section {
                TextField(L("Display name"), text: $displayName)
                    .textContentType(.name)
                HStack {
                    Text("@").foregroundColor(.secondaryText)
                    TextField(L("handle"), text: $handle)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                }
                TextField(L("Bio (optional)"), text: $bio, axis: .vertical)
                    .lineLimit(2...4)
                TextField(L("Location (optional)"), text: $location)
                    .textContentType(.location)
            } header: {
                Text(L("About you"))
            } footer: {
                Text(L("Handles are lowercase and unique — letters, numbers and underscores work best."))
            }
            .listRowBackground(Color.rowBackground)

            Section {
                ForEach(SupabaseConfig.topics, id: \.self) { topic in
                    Toggle(SupabaseConfig.topicLabel(topic), isOn: topicBinding(topic))
                        .foregroundColor(.primaryText)
                }
            } header: {
                Text(L("Favourite topics"))
            }
            .listRowBackground(Color.rowBackground)

            if let error = auth.lastError {
                Section {
                    Text(error)
                        .foregroundColor(.red)
                        .font(.callout)
                }
                .listRowBackground(Color.rowBackground)
            }

            Section {
                Button {
                    Task {
                        if await auth.saveProfile(draft) {
                            dismiss()
                        }
                    }
                } label: {
                    HStack {
                        Text(L(isSetup ? "Create Profile" : "Save Profile"))
                        if auth.isBusy {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(!canSave || auth.isBusy)
            }
            .listRowBackground(Color.rowBackground)
        }
        .scrollContentBackground(.hidden)
        .background(BrandBackground())
        .tint(Color.accentText)
        .navigationTitle(L(isSetup ? "Set Up Your Profile" : "Edit Profile"))         
                .hideAncestorNavigationBar()
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            if let profile = auth.profile {
                displayName = profile.displayName ?? ""
                handle = profile.handle ?? ""
                bio = profile.bio ?? ""
                location = profile.location ?? ""
                avatarURL = profile.avatarURL
                favouriteTopics = Set(profile.favouriteTopics)
            }
            if displayName.isEmpty, let suggestedName = auth.pendingSocialDisplayName {
                displayName = suggestedName
            }
        }
        .onChange(of: photoItem) { newItem in
            guard let newItem else { return }
            Task { await uploadPhoto(newItem) }
        }
    }

    // MARK: State helpers

    private var canSave: Bool {
        !displayName.trimmingCharacters(in: .whitespaces).isEmpty
            && !handle.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var draft: UserProfile {
        UserProfile(
            userID: auth.session?.userID ?? "",
            displayName: displayName.trimmingCharacters(in: .whitespaces),
            handle: handle.trimmingCharacters(in: .whitespaces).lowercased(),
            bio: bio.isEmpty ? nil : bio,
            avatarURL: avatarURL,
            coverURL: auth.profile?.coverURL,
            location: location.isEmpty ? nil : location,
            links: auth.profile?.links ?? [:],
            favouriteTopics: SupabaseConfig.topics.filter { favouriteTopics.contains($0) }
        )
    }

    /// The picture picker works on the same stored value the profile
    /// uses: nil = uploaded photo (or none yet), "preset:<id>" = one
    /// of the brand marks.
    private var presetSelection: Binding<String?> {
        Binding(
            get: { avatarURL?.hasPrefix("preset:") == true ? avatarURL : nil },
            set: { newValue in
                if let newValue {
                    avatarURL = newValue
                } else if avatarURL?.hasPrefix("preset:") == true {
                    avatarURL = nil
                }
            }
        )
    }

    private func presetLabel(_ preset: String) -> String {
        switch preset {
        case "chip-lime": return L("Lime chip")
        case "mark-navy": return L("Navy mark")
        case "ring-lime": return L("Lime ring")
        default: return preset
        }
    }

    private func topicBinding(_ topic: String) -> Binding<Bool> {
        Binding(
            get: { favouriteTopics.contains(topic) },
            set: { isOn in
                if isOn { favouriteTopics.insert(topic) } else { favouriteTopics.remove(topic) }
            }
        )
    }

    private func uploadPhoto(_ item: PhotosPickerItem) async {
        isUploadingPhoto = true
        defer { isUploadingPhoto = false }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let jpeg = Self.jpegData(from: data) else {
            return
        }
        if let url = await auth.uploadAvatar(jpegData: jpeg) {
            avatarURL = url
        }
    }

    /// Normalises a picked image to JPEG data (photos may arrive as
    /// HEIC or PNG). Returns the data unchanged when it is already
    /// JPEG, and nil when it cannot be converted.
    private static func jpegData(from data: Data) -> Data? {
        #if canImport(UIKit)
        if let image = UIImage(data: data) {
            return image.jpegData(compressionQuality: 0.85)
        }
        return nil
        #elseif canImport(AppKit)
        if let image = NSImage(data: data),
           let tiff = image.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiff) {
            return bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.85])
        }
        return nil
        #else
        return data
        #endif
    }
}
