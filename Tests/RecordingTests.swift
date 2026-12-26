import AVFoundation
import XCTest
@testable import screcord

final class RecordingTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testBundledEncoderTakesPrecedence() throws {
        let folder = try XCTUnwrap(Bundle.main.executableURL).deletingLastPathComponent()
        let bundled = folder.appending(path: "ffmpeg")
        if FileManager.default.fileExists(atPath: bundled.path) {
            XCTAssertEqual(Encoder.executableURL?.standardizedFileURL, bundled.standardizedFileURL)
        } else {
            XCTAssertNotNil(Encoder.executableURL, "Install FFmpeg or bundle it in the test host.")
        }
    }

    func testPixelSizing() {
        let landscape = Quality.high.outputSize(for: CGSize(width: 1728, height: 1117), scale: 2)
        XCTAssertEqual(landscape, CGSize(width: 1920, height: 1242))
        let portrait = Quality.compact.outputSize(for: CGSize(width: 640, height: 1280), scale: 2)
        XCTAssertEqual(portrait, CGSize(width: 640, height: 1280))
        let small = Quality.original.outputSize(for: CGSize(width: 109, height: 61), scale: 1)
        XCTAssertEqual(small, CGSize(width: 110, height: 62))
    }

    func testSilentDesktopRetainsDuration() async throws {
        let options = options(system: false, mic: false)
        let encoder = try Encoder(options: options, directory: directory)
        let writer = SampleWriter(options: options, encoder: encoder) { _ in XCTFail() }
        var image: CVPixelBuffer?
        let format = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let attributes = [kCVPixelBufferBytesPerRowAlignmentKey: 256] as CFDictionary
        XCTAssertEqual(CVPixelBufferCreate(nil, 320, 180, format, attributes, &image), kCVReturnSuccess)
        let buffer = try XCTUnwrap(image)
        CVPixelBufferLockBaseAddress(buffer, [])
        for i in 0...1 {
            let bytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, i) * CVPixelBufferGetHeightOfPlane(buffer, i)
            memset(CVPixelBufferGetBaseAddressOfPlane(buffer, i)!, 128, bytes)
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        try writer.appendVideo(buffer, at: 12)
        let result = try await writer.finish(at: 14)
        try await verify(result, duration: 2, audio: false)
        XCTAssertFalse(FileManager.default.fileExists(atPath: encoder.mkv.path))
    }

    func testAudioSources() async throws {
        for (system, mic) in [(true, false), (false, true), (true, true)] {
            let settings = options(system: system, mic: mic)
            let encoder = try Encoder(options: settings, directory: directory)
            var tracks: [(AudioTrack, CMSampleBuffer)] = []
            if system { tracks.append((AudioTrack(id: 2, pipe: encoder.input), try pcm(rate: 48000, channels: 2))) }
            if mic { tracks.append((AudioTrack(id: system ? 3 : 2, pipe: encoder.input), try pcm(rate: 44100, channels: 1))) }
            for index in 0..<30 {
                let time = Double(index) / 30
                try encoder.input.write(Data(repeating: UInt8(80 + index), count: 320 * 180 * 3 / 2),
                                        track: 1, seconds: time)
                for (track, sample) in tracks { try track.append(sample, at: time) }
            }
            let result = try encoder.finish()
            try await verify(result, duration: 1, audio: true)
        }
    }

    func testFailedPublicationPreservesBothFiles() throws {
        let encoder = try Encoder(options: options(system: false, mic: false), directory: directory)
        let existing = encoder.mkv.deletingPathExtension().appendingPathExtension("mp4")
        let sentinel = Data("existing".utf8)
        try sentinel.write(to: existing)
        try encoder.input.write(Data(count: 320 * 180 * 3 / 2), track: 1, seconds: 0)
        XCTAssertThrowsError(try encoder.finish())
        XCTAssertEqual(try Data(contentsOf: existing), sentinel)
        XCTAssertEqual(try Data(contentsOf: encoder.mkv).prefix(4), Data([0x1a, 0x45, 0xdf, 0xa3]))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 2)
    }

    private func options(system: Bool, mic: Bool) -> RecordingOptions {
        RecordingOptions(size: CGSize(width: 320, height: 180), quality: .high, fps: 30,
                         systemAudio: system, microphone: mic, cursor: true)
    }

    private func pcm(rate: Double, channels: AVAudioChannelCount) throws -> CMSampleBuffer {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels))
        let frames = Int(rate / 30)
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)))
        pcm.frameLength = pcm.frameCapacity
        for channel in 0..<Int(channels) {
            for index in 0..<frames {
                pcm.floatChannelData![channel][index] = 0.1 * sin(Float(index) / 16)
            }
        }
        let description = try CMAudioFormatDescription(audioStreamBasicDescription: format.streamDescription.pointee)
        var buffer: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: Int32(rate)),
                                        presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        XCTAssertEqual(CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false,
                                             makeDataReadyCallback: nil, refcon: nil, formatDescription: description,
                                             sampleCount: frames, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                                             sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &buffer), noErr)
        let sample = try XCTUnwrap(buffer)
        try sample.setDataBuffer(fromAudioBufferList: pcm.audioBufferList)
        XCTAssertEqual(CMSampleBufferSetDataReady(sample), noErr)
        return sample
    }

    private func verify(_ file: URL, duration: Double, audio: Bool) async throws {
        let asset = AVURLAsset(url: file)
        let length = try await asset.load(.duration)
        XCTAssertEqual(length.seconds, duration, accuracy: 0.08)
        let tracks = try await asset.load(.tracks)
        XCTAssertEqual(tracks.count, audio ? 2 : 1)
        for track in tracks {
            let descriptions = try await track.load(.formatDescriptions)
            let format = try XCTUnwrap(descriptions.first)
            let expected = track.mediaType == .video ? kCMVideoCodecType_H264 : kAudioFormatMPEG4AAC
            XCTAssertEqual(CMFormatDescriptionGetMediaSubType(format), expected)
            let range = try await track.load(.timeRange)
            XCTAssertEqual(range.duration.seconds, duration, accuracy: 0.08)
        }
    }
}
