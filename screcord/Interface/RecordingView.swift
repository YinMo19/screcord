import SwiftUI

struct RecordingView: View {
    let started: Date
    let stop: () -> Void
    var body: some View {
        PanelSurface {
            HStack(spacing: 12) {
                Circle().fill(Color.recordRed).frame(width: 9, height: 9)
                Text(started, style: .timer).monospacedDigit().font(.headline)
                    .frame(width: 68, alignment: .leading)
                Button(action: stop) {
                    Image(systemName: "stop.fill").foregroundStyle(.white)
                        .frame(width: 30, height: 30).background(Color.recordRed, in: Circle())
                }.help("Stop Recording")
            }.padding(.leading, 15).padding(.trailing, 6).padding(.vertical, 6)
        }
    }
}

struct ProgressPanel: View {
    let title: LocalizedStringKey

    var body: some View {
        PanelSurface {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(title)
            }.padding(15)
        }
    }
}

struct ResultView: View {
    let file: URL
    let copied: Bool
    let interrupted: Bool

    var body: some View {
        PanelSurface {
            HStack(spacing: 14) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.title2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(interrupted ? "Recording interrupted · Saved to Downloads" : "Saved to Downloads")
                        .font(.headline)
                    Text(copied ? "File copied to clipboard" : "Could not copy to clipboard")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Button { NSWorkspace.shared.activateFileViewerSelecting([file]) } label: {
                    Image(systemName: "folder").font(.title3)
                }.help("Show in Finder")
            }.padding(16)
        }
    }
}
