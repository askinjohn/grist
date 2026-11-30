import SwiftUI

struct RecordingSessionBanner: View {
    @ObservedObject var session: RecordingSession
    let openRecording: () -> Void

    var body: some View {
        if session.isBusy {
            HStack(spacing: 14) {
                if session.isRecording {
                    Image(systemName: "record.circle.fill").foregroundStyle(.red)
                } else {
                    ProgressView().controlSize(.small)
                }
                Button(action: openRecording) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.isRecording ? "Recording" : session.message)
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(session.title).font(.callout.weight(.medium)).lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
                .help("Open the active recording")
                Spacer(minLength: 8)
                if session.isRecording {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            input("Microphone", active: session.microphoneAvailable)
                            input("System audio", active: session.systemAudioAvailable)
                        }
                        Image(systemName: session.systemAudioAvailable ? "waveform" : "exclamationmark.triangle")
                            .foregroundStyle(session.systemAudioAvailable ? Color.secondary : .orange)
                            .help(session.message)
                    }
                    Text(Duration.seconds(session.elapsedSeconds).formatted(.time(pattern: .minuteSecond)))
                        .font(.system(.callout, design: .monospaced)).monospacedDigit()
                    Button("Stop", systemImage: "stop.fill") {
                        Task { await session.stop() }
                    }
                    .buttonStyle(.bordered).tint(.red)
                    .keyboardShortcut(".", modifiers: [.command, .shift])
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
            .background(.bar)
            .overlay(alignment: .bottom) { Divider() }
        } else if let failure = session.failure {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                Text(failure).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                if let result = session.completion, !result.succeeded, let meeting = result.meeting {
                    Button("Retry") { Task { await session.retry(meetingID: meeting.id) } }
                }
                Button("Dismiss", systemImage: "xmark") { session.dismissFailure() }
                    .labelStyle(.iconOnly).buttonStyle(.plain)
            }
            .padding(14).background(Color.orange.opacity(0.07))
        }
    }

    private func input(_ title: String, active: Bool) -> some View {
        Label(title, systemImage: active ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            .font(.caption).foregroundStyle(active ? Color.secondary : .orange)
            .help(active ? "\(title) is being captured" : "\(title) is unavailable")
    }
}

struct LiveTranscriptView: View {
    @ObservedObject var service: LiveTranscriptionService
    var isFinalizing = false
    @State private var followsLive = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if service.isProcessingChunk || isFinalizing { ProgressView().controlSize(.mini) }
                Text(isFinalizing ? "Finishing transcript" : "Live transcript")
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                if service.lagSeconds > 8, !isFinalizing {
                    Text("\(Int(service.lagSeconds))s behind").font(.caption).foregroundStyle(.orange)
                }
                Spacer()
                if !isFinalizing {
                    Toggle("Follow live", isOn: $followsLive)
                        .toggleStyle(.checkbox).font(.caption)
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if !service.lastError.isEmpty, !isFinalizing {
                            Label(service.lastError, systemImage: "exclamationmark.triangle")
                                .font(.callout).foregroundStyle(.orange)
                        }
                        Text(service.liveText.isEmpty ? "Listening…" : service.liveText)
                            .font(.system(size: 16)).lineSpacing(6)
                            .foregroundStyle(service.liveText.isEmpty ? .secondary : .primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Color.clear.frame(height: 1).id("live-tail")
                    }
                    .padding(28).frame(maxWidth: 820, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: service.liveText) { _, _ in
                    if followsLive { proxy.scrollTo("live-tail", anchor: .bottom) }
                }
                .onChange(of: followsLive) { _, follows in
                    if follows { proxy.scrollTo("live-tail", anchor: .bottom) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
