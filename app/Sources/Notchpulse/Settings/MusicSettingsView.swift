import SwiftUI

struct MusicSettingsView: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Form {
            Section("Players") {
                Text("Apple Music and Spotify get the full card: title, artist, artwork, position, seek and volume. macOS asks once per app for Automation access, after Notchpulse explains why.")
                    .font(.callout).foregroundStyle(.secondary)
                Text("Any other app (browser video, podcasts, VLC) gets a Media card with play/pause, next and previous, sent as the standard media keys. That needs Accessibility access.")
                    .font(.callout).foregroundStyle(.secondary)
                Text("Spotify artwork is not shown, because Spotify only provides it as a web link and Notchpulse makes no network requests.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Beside the notch") {
                Toggle("Animated equalizer while music plays", isOn: $settings.equalizerEnabled)
                Text("Drawn with Core Animation and stopped when music pauses, the display sleeps or Low Power Mode is on.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Experimental") {
                Toggle("Read Now Playing info for other apps (MediaRemote)", isOn: $settings.mediaRemoteEnabled)
                Text("Uses a private macOS interface that Apple has restricted on recent versions. If it doesn't work on your Mac, Notchpulse quietly falls back to the Media card.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
