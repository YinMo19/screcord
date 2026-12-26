import ScreenCaptureKit

/// All sample callbacks, timers and finalization share one serial queue.
nonisolated final class SampleWriter: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "screcord.samples", qos: .userInitiated)
    let encoder: Encoder
    private let options: RecordingOptions
    private let audio: [SCStreamOutputType: AudioTrack]
    private let interrupted: @Sendable (Error) -> Void
    private var timer: DispatchSourceTimer?
    private var origin: Double?
    private var lastFrame: Data?
    private var lastVideoTime = -1.0
    private var failed = false
    private var finished = false

    static var now: Double { CMClockGetTime(CMClockGetHostTimeClock()).seconds }

    init(options: RecordingOptions, encoder: Encoder, interrupted: @escaping @Sendable (Error) -> Void) {
        self.options = options
        self.encoder = encoder
        self.interrupted = interrupted
        var tracks = [SCStreamOutputType: AudioTrack]()
        if options.systemAudio { tracks[.audio] = AudioTrack(id: 2, pipe: encoder.input) }
        if options.microphone { tracks[.microphone] = AudioTrack(id: UInt8(2 + tracks.count), pipe: encoder.input) }
        self.audio = tracks
    }

    func startTimer() {
        let start = Self.now
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.25, repeating: 0.25)
        timer.setEventHandler { [weak self] in
            guard let self, !failed, !finished else { return }
            do {
                if origin != nil {
                    try extend(to: Self.now, final: false)
                } else if Self.now - start > 6 {
                    throw RecordingError(String(localized: "No video frames arrived. Check the source and screen recording permission."))
                }
            } catch { fail(error) }
        }
        self.timer = timer
        timer.resume()
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        queue.async { self.fail(error) }
    }

    private func fail(_ error: Error) {
        guard !failed, !finished else { return }
        failed = true
        interrupted(error)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard !failed, !finished, sample.isValid, sample.dataReadiness == .ready else { return }
        let now = Self.now
        let pts = sample.presentationTimeStamp.seconds
        let time = abs(pts - now) < 5 ? pts : now
        do {
            if type == .screen {
                let metadata = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                                as? [[SCStreamFrameInfo: Any]])?.first
                guard let status = metadata?[.status] as? Int, status == SCFrameStatus.complete.rawValue,
                      let image = sample.imageBuffer else { return }
                try appendVideo(image, at: time)
            } else if let origin, sample.numSamples > 0 {
                try audio[type]?.append(sample, at: time - origin)
            }
        } catch { fail(error) }
    }

    func appendVideo(_ image: CVPixelBuffer, at time: Double) throws {
        if origin == nil { origin = time }
        guard let origin, time - origin > lastVideoTime else { return }
        let width = Int(options.size.width)
        let height = Int(options.size.height)
        guard CVPixelBufferGetWidth(image) == width, CVPixelBufferGetHeight(image) == height,
              CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
              CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess else {
            throw RecordingError(String(localized: "The video format changed. Please start a new recording."))
        }
        // Copy just the visible rows and release the IOSurface before blocking on the encoder.
        var frame = Data(count: width * height * 3 / 2)
        frame.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
            var destination = buffer.baseAddress!
            for plane in 0...1 {
                let source = CVPixelBufferGetBaseAddressOfPlane(image, plane)!
                let stride = CVPixelBufferGetBytesPerRowOfPlane(image, plane)
                let rows = CVPixelBufferGetHeightOfPlane(image, plane)
                if stride == width {
                    memcpy(destination, source, rows * width)
                } else {
                    for row in 0..<rows {
                        memcpy(destination + row * width, source + row * stride, width)
                    }
                }
                destination += rows * width
            }
        }
        CVPixelBufferUnlockBaseAddress(image, .readOnly)
        lastFrame = frame
        try writeVideo(frame, at: time - origin)
    }

    private func writeVideo(_ frame: Data, at time: Double) throws {
        try encoder.input.write(frame, track: 1, seconds: time)
        lastVideoTime = time
    }

    private func extend(to time: Double, final: Bool) throws {
        guard let origin, let lastFrame else { return }
        let elapsed = time - origin
        // ScreenCaptureKit does not send new frames for an unchanged desktop.
        if elapsed - lastVideoTime >= (final ? 1 / Double(options.fps) : 0.5) {
            try writeVideo(lastFrame, at: elapsed)
        }
        for track in audio.values { try track.pad(until: elapsed - (final ? 0 : 0.25)) }
    }

    func finish(at time: Double) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                self.timer?.cancel()
                self.finished = true
                do {
                    if !self.failed { try self.extend(to: time, final: true) }
                    let output = try self.encoder.finish()
                    continuation.resume(returning: output)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
