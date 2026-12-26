import Foundation

/// A live, uncompressed Matroska stream for FFmpeg's stdin. A single pipe carries
/// timestamped NV12 and PCM packets, even when the desktop stops changing.
/// Only FFmpeg's compressed output touches disk.
nonisolated struct MatroskaPipe {
    let handle: FileHandle

    func start(_ options: RecordingOptions) throws {
        let ebml = element(0x1A45DFA3,
            element(0x4282, Data("matroska".utf8)) + number(0x4287, 4) + number(0x4285, 2))
        let liveSegment = Data([0x18, 0x53, 0x80, 0x67, 0xFF]) // Unknown length
        let info = element(0x1549A966, number(0x2AD7B1, 1_000_000)
            + element(0x4D80, Data("screcord".utf8)) + element(0x5741, Data("screcord".utf8)))

        let video = element(0xE0, number(0xB0, Int(options.size.width))
            + number(0xBA, Int(options.size.height)) + element(0x2EB524, Data("NV12".utf8)))
        var tracks = track(1, type: 1, codec: "V_UNCOMPRESSED",
                           settings: number(0x23E383, 1_000_000_000 / options.fps) + video)
        let audio = element(0xE1, number(0x9F, 2) + number(0x6264, 32)
            + element(0xB5, bytes(Float(48_000).bitPattern)))
        for index in 0..<options.audioTracks {
            tracks += track(index + 2, type: 2, codec: "A_PCM/FLOAT/IEEE", settings: audio)
        }
        try handle.write(contentsOf: ebml + liveSegment + info + element(0x1654AE6B, tracks))
    }

    func write(_ data: Data, track: UInt8, seconds: Double) throws {
        // One cluster per packet, so the signed 16-bit relative time is always zero.
        let timestamp = number(0xE7, Int((seconds * 1000).rounded()))
        let block = Data([0xA3]) + size(data.count + 4) + Data([0x80 | track, 0, 0, 0x80])
        let cluster = bytes(UInt32(0x1F43B675)) + size(timestamp.count + block.count + data.count)
        try handle.write(contentsOf: cluster + timestamp + block)
        try handle.write(contentsOf: data)
    }

    private func track(_ id: Int, type: Int, codec: String, settings: Data) -> Data {
        element(0xAE, number(0xD7, id) + number(0x73C5, id) + number(0x83, type)
            + element(0x86, Data(codec.utf8)) + settings)
    }

    private func element(_ id: UInt32, _ payload: Data) -> Data {
        bytes(id).drop(while: { $0 == 0 }) + size(payload.count) + payload
    }

    private func number(_ id: UInt32, _ value: Int) -> Data {
        element(id, bytes(UInt32(value)))
    }

    // Four-byte EBML variable-length integers cover even a raw UHD frame.
    private func size(_ count: Int) -> Data { bytes(UInt32(count) | 0x1000_0000) }

    private func bytes(_ value: UInt32) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }
}
