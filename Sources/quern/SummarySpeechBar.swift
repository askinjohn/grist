import SwiftUI

struct SummarySpeechBar: View {
    let text: String
    @ObservedObject private var speech = SpeechService.shared

    var body: some View {
        HStack(spacing: 10) {
            Button {
                if speech.isSpeaking { speech.stop() }
                else { speech.speak(text) }
            } label: {
                Label(speech.isSpeaking ? "Stop reading" : "Listen", systemImage: speech.isSpeaking ? "stop.fill" : "speaker.wave.2")
            }
            .buttonStyle(.borderless).controlSize(.small)
            .help("Read the summary aloud")
            if !speech.status.isEmpty {
                Text(speech.status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, 24).padding(.vertical, 8)
    }
}
