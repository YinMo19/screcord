import AVFoundation
import ScreenCaptureKit

@MainActor
final class Capture {
    private let stream: SCStream
    private let writer: SampleWriter
    var recoveryURL: URL { writer.encoder.mkv }

    static func prepare(_ selection: Selection, preferences: Preferences,
                        interrupted: @escaping @Sendable (Error) -> Void) async throws -> Capture {
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            throw PermissionError.screen
        }
        if preferences.microphone {
            guard await AVCaptureDevice.requestAccess(for: .audio) else { throw PermissionError.microphone }
            guard AVCaptureDevice.default(for: .audio) != nil else {
                throw RecordingError(String(localized: "No microphone is available. Connect one or turn off the microphone."))
            }
        }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let filter: SCContentFilter
        let unavailable = RecordingError(String(localized: "The selected source is no longer available. Please select it again."))
        if case .window(let choice) = selection.target {
            guard let window = content.windows.first(where: { $0.windowID == choice.id }) else {
                throw unavailable
            }
            filter = SCContentFilter(desktopIndependentWindow: window)
        } else {
            guard let display = content.displays.first(where: { $0.displayID == selection.screen.displayID }) else {
                throw unavailable
            }
            let ownApps = content.applications.filter { $0.processID == getpid() }
            filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])
            filter.includeMenuBar = true
        }
        let rect: CGRect? = if case .area(let area) = selection.target { area } else { nil }
        let size = preferences.quality.outputSize(for: rect?.size ?? filter.contentRect.size,
                                                  scale: CGFloat(filter.pointPixelScale))
        let options = RecordingOptions(size: size, quality: preferences.quality, fps: preferences.fps,
                                       systemAudio: preferences.systemAudio, microphone: preferences.microphone,
                                       cursor: preferences.cursor)
        return try Capture(filter: filter, region: rect, options: options, interrupted: interrupted)
    }

    private init(filter: SCContentFilter, region: CGRect?, options: RecordingOptions,
                 interrupted: @escaping @Sendable (Error) -> Void) throws {
        let config = SCStreamConfiguration()
        config.width = Int(options.size.width)
        config.height = Int(options.size.height)
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(options.fps))
        config.queueDepth = 5
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        config.colorSpaceName = CGColorSpace.itur_709
        config.colorMatrix = kCVImageBufferYCbCrMatrix_ITU_R_709_2
        config.showsCursor = options.cursor
        config.ignoreShadowsSingleWindow = true
        config.scalesToFit = true
        config.preservesAspectRatio = true
        if let region { config.sourceRect = region }
        config.capturesAudio = options.systemAudio
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48_000
        config.channelCount = 2
        config.captureMicrophone = options.microphone

        let encoder = try Encoder(options: options)
        writer = SampleWriter(options: options, encoder: encoder, interrupted: interrupted)
        stream = SCStream(filter: filter, configuration: config, delegate: writer)
        try stream.addStreamOutput(writer, type: .screen, sampleHandlerQueue: writer.queue)
        if options.systemAudio { try stream.addStreamOutput(writer, type: .audio, sampleHandlerQueue: writer.queue) }
        if options.microphone { try stream.addStreamOutput(writer, type: .microphone, sampleHandlerQueue: writer.queue) }
    }

    func start() async throws {
        try await stream.startCapture()
        writer.startTimer()
    }

    func stop() async throws -> URL {
        let end = SampleWriter.now
        // The stream may already have stopped (window closed or screen sharing ended).
        try? await stream.stopCapture()
        return try await writer.finish(at: end)
    }
}

enum PermissionError: LocalizedError {
    case screen, microphone
    var errorDescription: String? {
        switch self {
        case .screen:
            String(localized: "Allow Screcord in Privacy & Security → Screen & System Audio Recording, then reopen the app.")
        case .microphone:
            String(localized: "Allow Screcord in Privacy & Security → Microphone, or disable the microphone.")
        }
    }
    var url: URL {
        let pane = self == .screen ? "ScreenCapture" : "Microphone"
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + pane)!
    }
}
