import SwiftUI
import PhotosUI
import CoreLocation
import Combine

// MARK: - Profile editing

/// Edit (or, right after first sign-in, create) the user's profile:
/// display name, unique handle, bio, location, favourite topics, and
/// a profile picture — an uploaded photo stored in the avatars bucket
/// under the user's own folder. The location can also be filled from
/// the device's current locality via the "Use my location" button.
/// Optional fields stay optional; only the display name and handle
/// are asked for during setup.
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

    @StateObject private var locationFetcher = ProfileLocationFetcher()
    @State private var locationNote: String?

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    ProfileAvatarView(avatarURL: avatarURL, size: 60)
                    VStack(alignment: .leading, spacing: 6) {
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
                Button {
                    locationNote = nil
                    locationFetcher.fetchLocality { locality in
                        if let locality {
                            location = locality
                        } else {
                            locationNote = L("Couldn't get your location — check that Location Services are on for AI Tech Update in Settings, or type your location instead.")
                        }
                    }
                } label: {
                    HStack {
                        Label(L("Use my location"), systemImage: "location.fill")
                        if locationFetcher.isLocating {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(locationFetcher.isLocating)
                if let locationNote {
                    Text(locationNote)
                        .font(.footnote)
                        .foregroundColor(.secondaryText)
                }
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

// MARK: - One-shot location for the profile form

/// Fetches the device's current locality once, when the user taps
/// "Use my location" on the profile form. Asks for When-In-Use
/// permission when it hasn't been decided yet, reverse-geocodes the
/// first fix to "City, Province/State", and hands the string back on
/// the main queue. Every failure — permission denied, no fix, no
/// placemark — completes with nil so the form can show a short note
/// instead of failing. One-shot only: no background modes, no
/// continuous updates, nothing is stored or sent anywhere — the
/// resulting text lands in the form's Location field, and only what
/// the user then saves becomes part of their profile.
final class ProfileLocationFetcher: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var isLocating = false

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var completion: ((String?) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    /// Starts a one-shot fetch, asking for permission first when the
    /// user hasn't decided yet. A tap while a fetch is already
    /// running is ignored.
    func fetchLocality(completion: @escaping (String?) -> Void) {
        guard !isLocating else { return }
        self.completion = completion
        isLocating = true
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        default:
            finish(nil)
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        // Also fires once when the delegate is first set; the guard
        // keeps that initial callback from doing anything.
        guard isLocating, completion != nil else { return }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        case .notDetermined:
            break // The user hasn't answered the prompt yet.
        default:
            finish(nil)
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.first else {
            finish(nil)
            return
        }
        geocoder.reverseGeocodeLocation(location) { [weak self] placemarks, _ in
            let placemark = placemarks?.first
            let parts = [placemark?.locality, placemark?.administrativeArea]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
            self?.finish(parts.isEmpty ? nil : parts.joined(separator: ", "))
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(nil)
    }

    private func finish(_ locality: String?) {
        let completion = self.completion
        self.completion = nil
        DispatchQueue.main.async { [weak self] in
            self?.isLocating = false
            completion?(locality)
        }
    }
}
