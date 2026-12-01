import AVFoundation
import SwiftUI

enum MeetingAudioArchive {
    static func fileURL(for meetingID: String, supportDirectory: URL = QuernPaths.supportDirectory) -> URL? {
        guard !meetingID.isEmpty,
              meetingID.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil else { return nil }
        let folder = supportDirectory
            .appendingPathComponent("meetings", isDirectory: true)
            .appendingPathComponent(meetingID, isDirectory: true)
        for name in ["mono.wav", "system.wav", "mic.m4a", "raw.m4a"] {
            let url = folder.appendingPathComponent(name)
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true, (values.fileSize ?? 0) > 44 else { continue }
            return url
        }
        return nil
    }
}

private enum AudioWaveformReader {
    static func read(at url: URL, barCount: Int) -> [Float] {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0 else { return [] }
        let total = AVAudioFramePosition(file.length)
        let format = file.processingFormat
        let count = min(barCount, max(1, Int(total / 512)))
        return (0..<count).map { index in
            let start = total * AVAudioFramePosition(index) / AVAudioFramePosition(count)
            let end = total * AVAudioFramePosition(index + 1) / AVAudioFramePosition(count)
            let frames = min(2048, max(1, Int(end - start)))
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { return 0 }
            file.framePosition = start
            guard (try? file.read(into: buffer, frameCount: AVAudioFrameCount(frames))) != nil,
                  let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
            var sum: Double = 0
            let samples = Int(buffer.frameLength)
            for sample in 0..<samples {
                let value = Double(channel[sample])
                sum += value * value
            }
            return Float(sqrt(sum / Double(samples)))
        }
    }
}

@MainActor
final class MeetingAudioPlayback: ObservableObject {
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var isPlaying = false
    @Published private(set) var waveform: [Float] = []
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasAudio = false

    private var player: AVAudioPlayer?
    private var clockTask: Task<Void, Never>?
    private var playbackRate: Float = 1

    func load(meetingID: String) async {
        stop()
        hasAudio = false
        errorMessage = nil
        waveform = []
        guard let url = MeetingAudioArchive.fileURL(for: meetingID) else { return }
        do {
            let audioPlayer = try AVAudioPlayer(contentsOf: url)
            audioPlayer.enableRate = true
            audioPlayer.prepareToPlay()
            player = audioPlayer
            duration = audioPlayer.duration
            currentTime = 0
            hasAudio = duration > 0
            let levels = await Task.detached(priority: .utility) {
                AudioWaveformReader.read(at: url, barCount: 72)
            }.value
            guard !Task.isCancelled else { stop(); return }
            waveform = levels
        } catch {
            errorMessage = "Saved audio could not be opened."
        }
    }

    func togglePlayback() {
        guard let player else { return }
        if player.isPlaying {
            player.pause()
            isPlaying = false
            clockTask?.cancel()
        } else {
            if player.currentTime >= player.duration { player.currentTime = 0 }
            player.rate = playbackRate
            guard player.play() else {
                errorMessage = "Audio playback could not start."
                return
            }
            isPlaying = true
            startClock()
        }
    }

    func seek(to seconds: TimeInterval) {
        guard let player, duration > 0 else { return }
        player.currentTime = min(max(0, seconds), duration)
        currentTime = player.currentTime
    }

    func setRate(_ rate: Float) {
        playbackRate = rate
        if isPlaying { player?.rate = rate }
    }

    func stop() {
        clockTask?.cancel()
        clockTask = nil
        player?.stop()
        player = nil
        isPlaying = false
        currentTime = 0
        duration = 0
    }

    private func startClock() {
        clockTask?.cancel()
        clockTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(160))
                guard let self, let player = self.player else { return }
                self.currentTime = player.currentTime
                if !player.isPlaying {
                    self.isPlaying = false
                    return
                }
            }
        }
    }

}

struct MeetingAudioPlayer: View {
    let meetingID: String
    @StateObject private var playback = MeetingAudioPlayback()
    @State private var selectedRate: Float = 1
    @ObservedObject private var recordingSession = RecordingSession.shared

    private var shouldWaitForRecordingToFinish: Bool {
        recordingSession.meetingID == meetingID && recordingSession.isBusy
    }

    var body: some View {
        Group {
            if playback.hasAudio {
                VStack(spacing: 8) {
                    HStack(spacing: 12) {
                        Button(action: playback.togglePlayback) {
                            Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(width: 34, height: 34)
                                .background(Color.primary.opacity(0.07), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(playback.isPlaying ? "Pause recording" : "Play recording")

                        Text(time(playback.currentTime))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 38, alignment: .trailing)

                        VStack(spacing: 3) {
                            Canvas { context, size in
                                guard !playback.waveform.isEmpty else { return }
                                let count = max(1, playback.waveform.count)
                                let gap: CGFloat = 2
                                let width = max(1, (size.width - CGFloat(count - 1) * gap) / CGFloat(count))
                                for index in 0..<count {
                                    let level = CGFloat(playback.waveform[index])
                                    let height = max(2, min(size.height, level * size.height * 3.4))
                                    let rect = CGRect(x: CGFloat(index) * (width + gap), y: (size.height - height) / 2,
                                                      width: width, height: height)
                                    context.fill(Path(roundedRect: rect, cornerRadius: width / 2),
                                                 with: .color(.green.opacity(0.68)))
                                }
                            }
                            .frame(height: 24)
                            Slider(value: Binding(get: { playback.currentTime }, set: { value in playback.seek(to: value) }),
                                   in: 0...max(0.1, playback.duration))
                                .controlSize(.mini)
                                .tint(.green)
                                .accessibilityLabel("Recording position")
                        }

                        Text(time(playback.duration))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 38, alignment: .trailing)
                        Menu {
                            ForEach([0.75, 1, 1.25, 1.5, 2.0], id: \.self) { rate in
                                Button("\(rate.formatted())×") {
                                    selectedRate = Float(rate)
                                    playback.setRate(Float(rate))
                                }
                            }
                        } label: {
                            Text("\(selectedRate.formatted())×").font(.caption.weight(.medium))
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .accessibilityLabel("Playback speed")
                    }
                    if let errorMessage = playback.errorMessage {
                        Text(errorMessage).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
            } else if let errorMessage = playback.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .task(id: "\(meetingID)-\(shouldWaitForRecordingToFinish)") {
            if shouldWaitForRecordingToFinish {
                playback.stop()
            } else {
                await playback.load(meetingID: meetingID)
            }
        }
        .onDisappear { playback.stop() }
    }

    private func time(_ value: TimeInterval) -> String {
        let seconds = max(0, Int(value))
        return seconds >= 3600
            ? String(format: "%d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60)
            : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
