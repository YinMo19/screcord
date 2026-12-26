import SwiftUI

struct SettingsView: View {
    let recorder: Recorder
    var body: some View {
        @Bindable var preferences = recorder.preferences
        PanelSurface {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Button { recorder.returnToSelection() } label: {
                        Label("Back", systemImage: "chevron.left").foregroundStyle(Color.accentColor)
                    }
                    Spacer()
                    Text("Settings").font(.headline)
                    Spacer()
                    Button { recorder.dismiss() } label: {
                        Image(systemName: "xmark").frame(width: 32, alignment: .trailing)
                    }.help("Dismiss (Esc)")
                }
                Divider()
                HStack {
                    Text("Global shortcut")
                    Spacer()
                    Button {
                        recorder.listening.toggle()
                        recorder.shortcutError = nil
                    } label: {
                        Text(recorder.listening ? String(localized: "Press keys…") : preferences.shortcut.label)
                            .fontWeight(.semibold)
                            .frame(minWidth: 90).padding(.vertical, 6).padding(.horizontal, 6)
                            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(recorder.listening ? Color.accentColor : .clear))
                    }
                    Button { recorder.bind(.standard) } label: { Image(systemName: "arrow.counterclockwise") }
                        .help("Restore default shortcut")
                }
                Group {
                    if let error = recorder.shortcutError { Text(error).foregroundStyle(.red) }
                    else if recorder.sharedShortcut {
                        Text("Another app also uses this shortcut. Both apps may respond.").foregroundStyle(.orange)
                    }
                    else if preferences.instantStart { Text("Press once to record the display under the pointer and again to stop.") }
                    else { Text("Press once to choose a source, again to record and once more to stop.") }
                }
                .foregroundStyle(.secondary).font(.callout).frame(height: 34, alignment: .topLeading)
                setting("Start full screen immediately with shortcut", isOn: $preferences.instantStart)
                setting("Show pointer in recordings", isOn: $preferences.cursor)
                setting("Show in menu bar", isOn: $preferences.showInMenuBar)
                    .onChange(of: preferences.showInMenuBar) { recorder.updateMenuBar() }
                Divider()
                HStack {
                    Label("Downloads · MP4", systemImage: "arrow.down.circle").foregroundStyle(.secondary)
                    Spacer()
                    Button("Quit Screcord") { NSApp.terminate(nil) }
                }
            }
            .toggleStyle(.switch).controlSize(.small)
            .frame(width: 350).padding(20)
        }
    }

    private func setting(_ title: LocalizedStringKey, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Toggle(title, isOn: isOn).labelsHidden()
        }
    }
}
