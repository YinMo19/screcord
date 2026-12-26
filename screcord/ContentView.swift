import SwiftUI

struct ContentView: View {
    let recorder: Recorder
    let selection: Selection
    private var preferences: Preferences { recorder.preferences }

    var body: some View {
        PanelSurface(cornerRadius: 12) {
            HStack(spacing: 5) {
                Button {
                    recorder.select(Selection(screen: selection.screen, target: .display))
                } label: {
                    Image(systemName: "display").frame(width: 28, height: 28)
                        .foregroundStyle(selection.target == .display ? Color.accentColor : .primary)
                }
                .help("Full screen (Space)")
                Divider().frame(height: 17)
                quality
                Divider().frame(height: 17)
                audioButton(preferences.systemAudio, symbol: "speaker.wave.2", off: "speaker.slash",
                            title: String(localized: "System audio")) { preferences.systemAudio.toggle() }
                audioButton(preferences.microphone, symbol: "mic", off: "mic.slash",
                            title: String(localized: "Microphone")) { preferences.microphone.toggle() }
                Button { recorder.showSettings() } label: {
                    Image(systemName: "gearshape").frame(width: 28, height: 28)
                }.help("Settings")
                Button { recorder.start() } label: {
                    HStack(spacing: 5) {
                        Circle().frame(width: 8, height: 8)
                        Text("Record").font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.horizontal, 13).frame(height: 28)
                    .foregroundStyle(.white).background(Color.recordRed.gradient, in: Capsule())
                }.help("Start recording (Return)")
                Button { recorder.dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .medium))
                        .frame(width: 26, height: 28)
                }.help("Dismiss (Esc)")
            }
            .lineLimit(1)
            .font(.system(size: 16, weight: .medium))
            .padding(.vertical, 6).padding(.horizontal, 8)
        }
    }

    private var quality: some View {
        @Bindable var options = preferences
        return Menu {
            Picker("Quality", selection: $options.quality) {
                ForEach(Quality.allCases, id: \.self) { quality in
                    Text(verbatim: "\(quality.title)  ·  \(quality.maxEdge) px").tag(quality)
                }
            }.pickerStyle(.inline)
            Divider()
            Picker("Frame rate", selection: $options.fps) {
                Text(verbatim: "30 fps").tag(30)
                Text(verbatim: "60 fps").tag(60)
            }.pickerStyle(.inline)
        } label: {
            Text(options.quality.title)
                .font(.system(size: 12, weight: .medium))
        }
        .menuStyle(.borderlessButton).frame(width: 74).help("Quality and frame rate")
    }

    private func audioButton(_ enabled: Bool, symbol: String, off: String, title: String,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: enabled ? symbol : off)
                .frame(width: 28, height: 28)
                .foregroundStyle(enabled ? Color.accentColor : Color.secondary)
                .contentShape(Rectangle())
        }
        .help(title).accessibilityLabel(title).accessibilityValue(enabled ? Text("On") : Text("Off"))
    }
}

extension Color {
    static let recordRed = Color(red: 0.92, green: 0.16, blue: 0.24)
}
