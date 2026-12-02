import SwiftUI
import AppKit

struct VoiceSettingsCard: View {
    @ObservedObject private var speech = SpeechService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                QuernIconBadge(systemName: "speaker.wave.2.fill", tint: .purple, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Read aloud")
                        .font(.headline)
                    Text("macOS system voice — on-device only. No cloud, no extra app.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Text("For a more natural voice, install Enhanced or Premium voices in System Settings → Accessibility → Spoken Content → System Voice → Manage Voices…, then pick them below. Rate and pitch help a little; true emotion/cloning needs neural TTS later.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Picker("Voice", selection: $speech.selectedVoiceId) {
                Text("Best available English").tag("")
                ForEach(speech.availableVoices, id: \.identifier) { v in
                    Text(SpeechService.voiceLabel(v)).tag(v.identifier)
                }
            }
            .help("Choose an installed macOS system voice for read aloud.")

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Rate")
                    Spacer()
                    Text(String(format: "%.0f%%", speech.rate * 100))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $speech.rate, in: 0.5...1.15, step: 0.05)
                    .help("Adjust how quickly the system voice speaks.")
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Pitch")
                    Spacer()
                    Text(String(format: "%.2f", speech.pitch))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $speech.pitch, in: 0.7...1.4, step: 0.05)
                    .help("Adjust the pitch of the system voice.")
            }

            HStack {
                Button("System voice settings…") {
                    speech.openSpokenContentSettings()
                }
                .buttonStyle(.bordered)
                Spacer()
                Button("Test voice") {
                    speech.speak("Hello from Quern. This is your read aloud voice.")
                }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
            }
        }
        .padding(18)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.purple.opacity(0.2), lineWidth: 1)
        )
    }
}
