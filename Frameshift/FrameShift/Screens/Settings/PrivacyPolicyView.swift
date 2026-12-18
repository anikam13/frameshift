import SwiftUI

/// In-app copy of the hosted privacy policy (App Review 5.1.1(i) requires
/// both an App Store Connect URL and an easily accessible in-app copy).
/// Keep this text in sync with PRIVACY.md at the workspace root.
struct PrivacyPolicyView: View {
    private struct Section: Identifiable {
        let title: String
        let body: String
        var id: String { title }
    }

    private let lastUpdated = "December 17, 2026"

    private let sections: [Section] = [
        Section(
            title: "Information We Collect",
            body: "FrameShift does not collect, transmit, or store any information outside of your device. There are no accounts and no sign-in, and the app has no backend server to send data to.\n\nThe app makes one kind of network request: on launch it downloads the list of curated Explore reference photos, and any new photos on it, from a public website (anikam13.github.io). These are plain downloads of public files. Nothing about you, your device, or your photos is sent with them — no identifiers, cookies, or analytics. If you're offline, the app works normally with the photos it already has."
        ),
        Section(
            title: "Camera Access",
            body: "FrameShift requests camera access to show the live viewfinder and to capture photos and videos. The video recorder requests microphone access for sound. When you stop recording, FrameShift saves the video to Apple Photos and removes its temporary copy after saving or discarding it. When you choose Scan QR Code, FrameShift decodes the result on your device. Copy places it on the system clipboard. Open Website sends the selected link to your browser. Camera frames are analyzed on-device to draw framing guides — this analysis never leaves your device, and frames are not stored unless you deliberately capture a photo or video."
        ),
        Section(
            title: "Photo Library Access",
            body: "Importing reference photos is handled through Apple's system photo picker, which runs outside of FrameShift's process — FrameShift only ever receives the specific photos you choose to import, never broad library access. Saving photos and videos uses add-only access to your camera roll. This permission does not allow FrameShift to browse your library. If you choose Delete on a photo you took in FrameShift, iOS asks you to allow photo access and confirm; FrameShift uses it only to delete the photos it saved for you (they go to Recently Deleted) and never reads the rest of your library."
        ),
        Section(
            title: "On-Device Processing",
            body: "When you import a reference photo, FrameShift analyzes it entirely on your device (detecting the subject, pose, and horizon) to build the framing guide shown on the camera screen. No image, video, or analysis result is ever uploaded anywhere."
        ),
        Section(
            title: "Data Storage",
            body: "Reference photos and your app settings are stored locally in FrameShift's private storage on your device. Photos you take are saved to your camera roll; FrameShift keeps only a temporary copy while your shooting session is open, deleted when the session ends (30 minutes after your last photo). Nothing is synced to iCloud or any external server by FrameShift itself."
        ),
        Section(
            title: "Data Deletion",
            body: "You can remove imported reference photos at any time from within the app, or use \"Clear Imported References\" in Settings → Storage. Deleting the app removes all of its data from your device."
        ),
        Section(
            title: "Third-Party Sharing",
            body: "FrameShift does not share data with any third party. FrameShift contains no third-party analytics, advertising, or tracking SDKs."
        ),
        Section(
            title: "Children's Privacy",
            body: "FrameShift does not knowingly collect personal information from anyone, including children, because it does not collect personal information from anyone."
        ),
        Section(
            title: "Contact",
            body: "Questions about this policy can be sent to anirudhkamath01@gmail.com."
        )
    ]

    var body: some View {
        ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Last updated: \(lastUpdated)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Text("FrameShift is designed to work entirely on your device. This policy explains exactly what that means.")
                        .font(.body)

                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(section.title)
                                .font(.headline)
                            Text(section.body)
                                .font(.body)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding()
        }
        .navigationTitle("Privacy Policy")
        .navigationBarTitleDisplayMode(.inline)
    }
}
