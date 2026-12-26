import Foundation

/// Owned by the capture queue. Closing stdin flushes delayed frames before remuxing.
nonisolated final class Encoder {
    let input: MatroskaPipe
    let mkv: URL
    private let executable: URL
    private let encoding = Process()
    private let log: URL
    private let diagnostics: FileHandle

    static var executableURL: URL? {
        let candidates = [
            Bundle.main.url(forAuxiliaryExecutable: "ffmpeg"),
            URL(filePath: "/opt/homebrew/bin/ffmpeg"),
            URL(filePath: "/usr/local/bin/ffmpeg")
        ]
        return candidates.compactMap { $0 }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    init(options: RecordingOptions, directory: URL = .downloadsDirectory) throws {
        guard let executable = Self.executableURL else {
            throw RecordingError(String(localized: "Install FFmpeg with libx264 using “brew install ffmpeg”, then try again."))
        }
        self.executable = executable
        let date = Date.now.formatted(.iso8601).replacingOccurrences(of: ":", with: "-")
        let name = "Screcord \(date) \(UUID().uuidString.prefix(6))"
        mkv = directory.appending(path: name + ".mkv")
        log = FileManager.default.temporaryDirectory.appending(path: name + ".log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        diagnostics = try FileHandle(forWritingTo: log)

        let pipe = Pipe()
        input = MatroskaPipe(handle: pipe.fileHandleForWriting)
        _ = fcntl(input.handle.fileDescriptor, F_SETNOSIGPIPE, 1)
        encoding.standardInput = pipe
        var arguments = ["-probesize", "32", "-analyzeduration", "1", "-f", "matroska", "-i", "pipe:0",
                         "-map", "0:v", "-c:v", "libx264", "-preset", "veryfast", "-crf", String(options.quality.crf),
                         "-pix_fmt", "nv12", "-profile:v", "high", "-colorspace", "bt709", "-color_trc", "bt709",
                         "-color_primaries", "bt709", "-color_range", "tv",
                         "-fps_mode", "vfr", "-force_key_frames", "expr:gte(t,n_forced*4)"]
        if options.audioTracks == 2 {
            arguments += ["-filter_complex", "[0:a:0][0:a:1]amix=inputs=2:duration=longest[mix]", "-map", "[mix]"]
        } else if options.audioTracks == 1 {
            arguments += ["-map", "0:a:0"]
        }
        if options.audioTracks > 0 {
            arguments += ["-c:a", "aac", "-b:a", "160k", "-ar", "48000"]
        }
        arguments += ["-cluster_time_limit", "1000", "-flush_packets", "1", mkv.path]
        try launch(encoding, arguments)
        do {
            try input.start(options)
        } catch {
            try? input.handle.close()
            encoding.waitUntilExit()
            throw failure()
        }
    }

    private func launch(_ process: Process, _ arguments: [String]) throws {
        process.executableURL = executable
        process.arguments = ["-hide_banner", "-loglevel", "error", "-nostdin", "-n"] + arguments
        process.standardError = diagnostics
        process.standardOutput = FileHandle.nullDevice
        try process.run()
    }

    func finish() throws -> URL {
        try? input.handle.close()
        encoding.waitUntilExit()
        guard encoding.terminationStatus == 0 else { throw failure() }

        let output = mkv.deletingPathExtension().appendingPathExtension("mp4")
        let partial = output.deletingLastPathComponent().appending(path: ".\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: partial) }
        let remux = Process()
        try launch(remux, ["-i", mkv.path, "-map", "0", "-c", "copy", "-movflags", "+faststart", partial.path])
        remux.waitUntilExit()
        guard remux.terminationStatus == 0 else { throw failure() }
        try FileManager.default.moveItem(at: partial, to: output)
        try? FileManager.default.removeItem(at: mkv)
        return output
    }

    private func failure() -> RecordingError {
        let details = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        return RecordingError(String(localized: "FFmpeg could not finish recording.") + "\n" + details.suffix(1000))
    }

    deinit {
        try? input.handle.close()
        try? diagnostics.close()
        try? FileManager.default.removeItem(at: log)
    }
}
