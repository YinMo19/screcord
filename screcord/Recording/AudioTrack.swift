import AVFoundation

/// Each source has its own sample clock and may go silent or switch devices.
/// Align both to the video timeline before FFmpeg mixes them.
nonisolated final class AudioTrack {
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000,
                                       channels: 2, interleaved: true)!
    private var converter: AVAudioConverter?
    private var frames = 0
    private let id: UInt8
    private let pipe: MatroskaPipe

    init(id: UInt8, pipe: MatroskaPipe) {
        self.id = id
        self.pipe = pipe
    }

    func append(_ sample: CMSampleBuffer, at time: Double) throws {
        guard var description = sample.formatDescription?.audioStreamBasicDescription,
              let source = AVAudioFormat(streamDescription: &description),
              let input = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: AVAudioFrameCount(sample.numSamples))
        else { throw RecordingError(String(localized: "Unsupported audio format.")) }

        input.frameLength = input.frameCapacity
        try sample.copyPCMData(fromRange: 0..<sample.numSamples, into: input.mutableAudioBufferList)
        if converter?.inputFormat != source {
            converter = AVAudioConverter(from: source, to: format)
            if source.channelCount == 1 { converter?.channelMap = [0, 0] }
        }
        let capacity = Double(input.frameLength) * format.sampleRate / source.sampleRate
        guard let converter,
              let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(ceil(capacity)) + 64)
        else { throw RecordingError(String(localized: "Unsupported audio format.")) }

        var supplied = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            status.pointee = supplied ? .noDataNow : .haveData
            defer { supplied = true }
            return status.pointee == .haveData ? input : nil
        }
        if let error { throw error }
        guard let data = output.audioBufferList.pointee.mBuffers.mData else { return }

        let gap = Int((time * format.sampleRate).rounded()) - frames
        // Ignore small callback jitter. Correct real discontinuities and clock drift.
        if gap > 960 { try pad(until: time) }
        let skip = gap < -960 ? min(-gap, Int(output.frameLength)) : 0
        let count = Int(output.frameLength) - skip
        if count > 0 {
            try write(Data(bytes: data.advanced(by: skip * 8), count: count * 8))
        }
    }

    func pad(until time: Double) throws {
        let target = Int((time * format.sampleRate).rounded())
        while frames < target {
            try write(Data(count: min(4800, target - frames) * 8))
        }
    }

    private func write(_ data: Data) throws {
        try pipe.write(data, track: id, seconds: Double(frames) / format.sampleRate)
        frames += data.count / 8
    }
}
