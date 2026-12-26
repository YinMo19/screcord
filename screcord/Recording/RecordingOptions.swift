import Foundation

nonisolated enum Quality: String, CaseIterable {
    case compact, high, original

    var title: String {
        switch self {
        case .compact: String(localized: "Compact")
        case .high: String(localized: "High")
        case .original: String(localized: "Ultra")
        }
    }

    var maxEdge: Int {
        switch self {
        case .compact: 1280
        case .high: 1920
        case .original: 3840
        }
    }

    var crf: Int {
        switch self {
        case .compact: 24
        case .high: 20
        case .original: 17
        }
    }

    func outputSize(for points: CGSize, scale: CGFloat) -> CGSize {
        let factor = min(scale, CGFloat(maxEdge) / max(points.width, points.height, 1))
        func even(_ length: CGFloat) -> CGFloat { max(2, (length * factor / 2).rounded() * 2) }
        return CGSize(width: even(points.width), height: even(points.height))
    }
}

nonisolated struct RecordingOptions {
    let size: CGSize
    let quality: Quality
    let fps: Int
    let systemAudio: Bool
    let microphone: Bool
    let cursor: Bool

    var audioTracks: Int { (systemAudio ? 1 : 0) + (microphone ? 1 : 0) }
}

nonisolated struct RecordingError: LocalizedError {
    let message: String
    var errorDescription: String? { message }

    init(_ message: String) { self.message = message }
}
