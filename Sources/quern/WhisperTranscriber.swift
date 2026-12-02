import Foundation

enum LiveTranscriptionError: LocalizedError {
    case unavailable
    case recognitionFailed(Int32)

    var errorDescription: String? {
        switch self {
        case .unavailable: "Whisper or its model is unavailable"
        case .recognitionFailed(let code): "Whisper exited with status \(code)"
        }
    }
}

class WhisperTranscriber: @unchecked Sendable {
    static let shared = WhisperTranscriber()

    private var whisperDir: String {
        QuernPaths.whisperDirectory.path
    }
    private init() {}

    /// Resolve ffmpeg like yt-dlp (Homebrew Intel/Apple Silicon, PATH, UserDefaults).
    var ffmpegPath: String {
        Self.resolveFFmpegPath() ?? "/opt/homebrew/bin/ffmpeg"
    }

    static func resolveFFmpegPath() -> String? {
        let candidates = [
            UserDefaults.standard.string(forKey: "ffmpegPath"),
            "/opt/homebrew/bin/ffmpeg",
            "/usr/local/bin/ffmpeg",
            (ProcessInfo.processInfo.environment["HOME"] ?? "") + "/.local/bin/ffmpeg",
        ].compactMap { $0 }.filter { !$0.isEmpty }
        for path in candidates {
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        proc.arguments = ["ffmpeg"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let path = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !path.isEmpty,
               FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        } catch {}
        return nil
    }

    /// Full meeting transcription after Stop (existing behavior).
    func transcribe(meetingId: String) async -> String {
        let meetingFolder = AudioRecorder.shared.getMeetingFolder(meetingId: meetingId)

        let micURL = meetingFolder.appendingPathComponent("mic.m4a")
        let systemURL = meetingFolder.appendingPathComponent("system.wav")
        let rawURL = meetingFolder.appendingPathComponent("raw.m4a") // legacy format
        let wavURL = meetingFolder.appendingPathComponent("mono.wav")
        let txtURL = meetingFolder.appendingPathComponent("mono.wav.txt")

        // Always clean old outputs
        try? FileManager.default.removeItem(at: wavURL)
        try? FileManager.default.removeItem(at: txtURL)

        let hasMic = FileManager.default.fileExists(atPath: micURL.path)
        let hasSystem = FileManager.default.fileExists(atPath: systemURL.path)
        let hasRaw = FileManager.default.fileExists(atPath: rawURL.path)

        // Check system.wav is non-empty (SCK writes a header even with no audio)
        let systemSize = (try? FileManager.default.attributesOfItem(atPath: systemURL.path))?[.size] as? Int64 ?? 0
        let hasUsableSystem = hasSystem && systemSize > 100

        print("[WhisperTranscriber] Sources: mic=\(hasMic), system=\(hasUsableSystem) (\(systemSize)B), raw=\(hasRaw)")

        // Step 1: Convert/merge sources into mono.wav
        var ffmpegArgs: [String]

        if hasMic && hasUsableSystem {
            print("[WhisperTranscriber] Merging mic + system audio...")
            ffmpegArgs = [
                "-y", "-nostdin",
                "-i", micURL.path,
                "-i", systemURL.path,
                "-filter_complex", "amix=inputs=2:duration=longest",
                "-ar", "16000",
                "-ac", "1",
                wavURL.path
            ]
        } else if hasMic {
            print("[WhisperTranscriber] Converting mic audio only...")
            ffmpegArgs = [
                "-y", "-nostdin",
                "-i", micURL.path,
                "-ar", "16000",
                "-ac", "1",
                wavURL.path
            ]
        } else if hasUsableSystem {
            print("[WhisperTranscriber] Converting system audio only...")
            ffmpegArgs = [
                "-y", "-nostdin",
                "-i", systemURL.path,
                "-ar", "16000",
                "-ac", "1",
                wavURL.path
            ]
        } else if hasRaw {
            print("[WhisperTranscriber] Converting legacy raw.m4a...")
            ffmpegArgs = [
                "-y", "-nostdin",
                "-i", rawURL.path,
                "-ar", "16000",
                "-ac", "1",
                wavURL.path
            ]
        } else {
            return "[Error: No recording file found]"
        }

        let ffmpegSuccess = await runProcess(executable: ffmpegPath, arguments: ffmpegArgs)
        guard ffmpegSuccess else {
            return "[Error: Failed to convert audio to WAV]"
        }

        guard FileManager.default.fileExists(atPath: wavURL.path) else {
            return "[Error: FFmpeg succeeded but WAV file is missing]"
        }

        if UserDefaults.standard.string(forKey: "finalTranscriptEngine") == "fluidAudio" {
            do {
                return try await NativeSpeechBackend.shared.transcribe(wavURL)
            } catch is CancellationError {
                return "[Error: Transcription cancelled]"
            } catch {
                QuernLog.log("[NativeSpeech] native transcription failed; falling back to Whisper")
            }
        }

        guard let finalModel = resolveModelPath() else {
            return "[Error: Whisper model not found]"
        }
        guard let finalBinary = resolveBinaryPath() else {
            return "[Error: whisper.cpp binary not found]"
        }

        print("[WhisperTranscriber] Running Whisper transcription...")
        print("[WhisperTranscriber] Binary: \(finalBinary)")
        print("[WhisperTranscriber] Model: \(finalModel)")

        let whisperSuccess = await runProcess(
            executable: finalBinary,
            arguments: Self.transcriptionArguments(model: finalModel, audio: wavURL.path)
        )

        guard whisperSuccess else {
            return "[Error: Whisper.cpp process failed. Binary: \(finalBinary)]"
        }

        if FileManager.default.fileExists(atPath: txtURL.path) {
            do {
                let text = try String(contentsOf: txtURL, encoding: .utf8)
                let result = text.trimmingCharacters(in: .whitespacesAndNewlines)
                print("[WhisperTranscriber] ✅ Transcript (\(result.count) chars)")
                return result
            } catch {
                return "[Error reading transcript: \(error.localizedDescription)]"
            }
        } else {
            return "[Error: Transcript file not generated]"
        }
    }

    /// Transcribe a short WAV/audio chunk for live transcription (no meeting merge).
    func transcribeChunk(wavURL: URL, preferFastModel: Bool = true) async throws -> String? {
        guard FileManager.default.fileExists(atPath: wavURL.path) else { throw CocoaError(.fileNoSuchFile) }
        let size = (try? FileManager.default.attributesOfItem(atPath: wavURL.path))?[.size] as? Int64 ?? 0
        guard size > 1000 else { throw CocoaError(.fileReadCorruptFile) }

        guard let binary = resolveBinaryPath() else { throw LiveTranscriptionError.unavailable }
        guard let model = preferFastModel ? resolveFastModelPath() ?? resolveModelPath() : resolveModelPath() else {
            throw LiveTranscriptionError.unavailable
        }

        let txtURL = URL(fileURLWithPath: wavURL.path + ".txt")
        try? FileManager.default.removeItem(at: txtURL)

        defer { try? FileManager.default.removeItem(at: txtURL) }
        let result = await runProcessCapturing(
            executable: binary,
            arguments: Self.transcriptionArguments(model: model, audio: wavURL.path)
        )
        guard result.exitCode == 0 else {
            throw LiveTranscriptionError.recognitionFailed(result.exitCode)
        }
        guard FileManager.default.fileExists(atPath: txtURL.path) else { throw CocoaError(.fileNoSuchFile) }

        let text = try String(contentsOf: txtURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return LiveTranscriptText.speechOnly(text)
    }

    /// Translate a saved meeting's normalized audio for an English summary without replacing its transcript.
    func translateSavedAudioForEnhance(meetingID: String) async -> String? {
        let wavURL = AudioRecorder.shared.getMeetingFolder(meetingId: meetingID).appendingPathComponent("mono.wav")
        guard FileManager.default.fileExists(atPath: wavURL.path),
              let model = resolveMultilingualModelPath(),
              let binary = resolveBinaryPath() else { return nil }

        let txtURL = URL(fileURLWithPath: wavURL.path + ".txt")
        try? FileManager.default.removeItem(at: txtURL)
        defer { try? FileManager.default.removeItem(at: txtURL) }

        let result = await runProcessCapturing(
            executable: binary,
            arguments: Self.transcriptionArguments(model: model, audio: wavURL.path, translateToEnglish: true)
        )
        guard result.exitCode == 0,
              let translated = try? String(contentsOf: txtURL, encoding: .utf8) else {
            QuernLog.log("[Whisper] translation for Enhance failed; retaining original transcript")
            return nil
        }
        let text = translated.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// Extract a mono 16 kHz WAV window from a (possibly still-growing) recording file.
    func extractChunkWAV(
        from sourceURL: URL,
        startSeconds: Double,
        durationSeconds: Double,
        to outputURL: URL
    ) async -> Bool {
        guard FileManager.default.fileExists(atPath: sourceURL.path) else { return false }
        try? FileManager.default.removeItem(at: outputURL)
        let start = max(0, startSeconds)
        let dur = max(0.5, durationSeconds)
        let args = [
            "-y", "-nostdin",
            "-ss", String(format: "%.2f", start),
            "-t", String(format: "%.2f", dur),
            "-i", sourceURL.path,
            "-ar", "16000",
            "-ac", "1",
            outputURL.path
        ]
        return await runProcess(executable: ffmpegPath, arguments: args)
    }

    /// Extract and mix microphone + system audio for the same live window, matching final transcription.
    func extractChunkWAV(
        from sourceURLs: [URL],
        startSeconds: Double,
        durationSeconds: Double,
        to outputURL: URL
    ) async -> Bool {
        let sources = sourceURLs.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !sources.isEmpty else { return false }
        guard sources.count > 1 else {
            return await extractChunkWAV(from: sources[0], startSeconds: startSeconds,
                                         durationSeconds: durationSeconds, to: outputURL)
        }

        try? FileManager.default.removeItem(at: outputURL)
        let start = max(0, startSeconds)
        let duration = max(0.5, durationSeconds)
        var args = ["-y", "-nostdin", "-ss", String(format: "%.2f", start), "-t", String(format: "%.2f", duration)]
        for source in sources { args += ["-i", source.path] }
        args += ["-filter_complex", "amix=inputs=\(sources.count):duration=longest", "-ar", "16000", "-ac", "1", outputURL.path]
        return await runProcess(executable: ffmpegPath, arguments: args)
    }

    func resolveBinaryPath() -> String? {
        var whisperBinary = UserDefaults.standard.string(forKey: "whisperBinaryPath")
        if whisperBinary == nil || whisperBinary!.isEmpty || !FileManager.default.fileExists(atPath: whisperBinary!) {
            whisperBinary = "\(whisperDir)/build/bin/whisper-cli"
            if !FileManager.default.fileExists(atPath: whisperBinary!) {
                whisperBinary = "\(whisperDir)/build/bin/main"
            }
        }
        guard let path = whisperBinary, FileManager.default.fileExists(atPath: path) else { return nil }
        return path
    }

    func resolveModelPath() -> String? {
        var whisperModel = UserDefaults.standard.string(forKey: "whisperModelPath")
        if whisperModel == nil || whisperModel!.isEmpty || !FileManager.default.fileExists(atPath: whisperModel!) {
            whisperModel = Self.resolveBundledModel(in: "\(whisperDir)/models", preferFast: false)
        }
        guard let path = whisperModel, FileManager.default.fileExists(atPath: path) else { return nil }
        return path
    }

    /// Prefer the smallest multilingual model first for live speed and language coverage.
    func resolveFastModelPath() -> String? {
        return Self.resolveBundledModel(in: "\(whisperDir)/models", preferFast: true)
    }

    /// Keep the app's default Whisper path multilingual for Tamil-English code-switching.
    static func resolveBundledModel(in directory: String, preferFast: Bool) -> String? {
        let names = preferFast
            ? ["ggml-tiny.bin", "ggml-base.bin", "ggml-tiny.en.bin", "ggml-base.en.bin"]
            : ["ggml-base.bin", "ggml-base.en.bin"]
        return names.map { URL(fileURLWithPath: directory).appendingPathComponent($0).path }
            .first { FileManager.default.fileExists(atPath: $0) }
    }

    private func resolveMultilingualModelPath() -> String? {
        if let configured = UserDefaults.standard.string(forKey: "whisperModelPath"),
           !configured.isEmpty,
           FileManager.default.fileExists(atPath: configured),
           !URL(fileURLWithPath: configured).lastPathComponent.contains(".en.") {
            return configured
        }
        let bundled = URL(fileURLWithPath: whisperDir)
            .appendingPathComponent("models/ggml-base.bin")
            .path
        return FileManager.default.fileExists(atPath: bundled) ? bundled : nil
    }

    static func transcriptionArguments(model: String, audio: String, translateToEnglish: Bool = false) -> [String] {
        var arguments = ["-m", model, "-f", audio, "-l", "auto"]
        if translateToEnglish { arguments.append("-tr") }
        arguments += ["-nt", "-otxt"]
        return arguments
    }

    var isAvailable: Bool {
        resolveBinaryPath() != nil && (resolveFastModelPath() != nil || resolveModelPath() != nil)
    }

    /// Result of a real launch probe (binary + dylibs + model present) before recording.
    enum PreflightResult: Sendable {
        case ok
        case failed(String)

        var isOK: Bool {
            if case .ok = self { return true }
            return false
        }

        var message: String? {
            if case .failed(let m) = self { return m }
            return nil
        }
    }

    /// Actually runs `whisper-cli --help` so broken rpaths / missing dylibs fail *before* a meeting.
    func preflightForRecording() async -> PreflightResult {
        // After Grist→Quern folder moves, Mach-O @rpath can still point at the old path.
        QuernPaths.fixWhisperRpathsIfNeeded()

        guard let binary = resolveBinaryPath() else {
            return .failed("Whisper is not installed. Run ./setup.sh (Step 2: Speech-to-text) before recording.")
        }
        guard resolveModelPath() != nil || resolveFastModelPath() != nil else {
            return .failed("Whisper model missing (ggml-base.bin). Run ./setup.sh to download it.")
        }

        let probe = await runProcessCapturing(executable: binary, arguments: ["--help"])
        if probe.exitCode == 0 {
            QuernLog.log("[Whisper] preflight OK binary=\(binary)")
            return .ok
        }

        let err = (probe.stderr + "\n" + probe.stdout)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        QuernLog.log("[Whisper] preflight FAILED binary=\(binary) exit=\(probe.exitCode) err=\(err.prefix(400))")

        if err.localizedCaseInsensitiveContains("library not loaded")
            || err.localizedCaseInsensitiveContains("libwhisper")
            || err.localizedCaseInsensitiveContains("image not found") {
            // One more rpath repair pass, then retry once.
            QuernPaths.fixWhisperRpathsIfNeeded()
            let retry = await runProcessCapturing(executable: binary, arguments: ["--help"])
            if retry.exitCode == 0 {
                QuernLog.log("[Whisper] preflight OK after rpath repair")
                return .ok
            }
            return .failed(
                "Whisper can’t start (broken library path after rename). Re-run ./setup.sh Step 2, or ask Quern to rebuild whisper.cpp under Application Support/Quern."
            )
        }

        let short = err.isEmpty ? "exit \(probe.exitCode)" : String(err.prefix(180))
        return .failed("Whisper preflight failed: \(short)")
    }

    private nonisolated func runProcess(executable: String, arguments: [String]) async -> Bool {
        let result = await runProcessCapturing(executable: executable, arguments: arguments)
        return result.exitCode == 0
    }

    private nonisolated func runProcessCapturing(
        executable: String,
        arguments: [String]
    ) async -> (exitCode: Int32, stdout: String, stderr: String) {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            process.terminationHandler = { proc in
                let out = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                continuation.resume(returning: (proc.terminationStatus, out, err))
            }

            do {
                try process.run()
            } catch {
                print("[WhisperTranscriber] Failed to run \(executable): \(error.localizedDescription)")
                continuation.resume(returning: (-1, "", error.localizedDescription))
            }
        }
    }
}
