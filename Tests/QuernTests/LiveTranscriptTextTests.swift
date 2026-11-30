import Foundation
import Testing
@testable import quern

struct LiveTranscriptTextTests {
    @Test func reconcilesShortOverlapWithoutDuplicatingWords() {
        #expect(LiveTranscriptText.merging("We agreed to ship the feature", with: "the feature tomorrow.") == "We agreed to ship the feature tomorrow.")
        #expect(LiveTranscriptText.merging("Send it to the team.", with: "THE TEAM, then review it.") == "Send it to THE TEAM, then review it.")
        #expect(LiveTranscriptText.merging("One whole sentence.", with: "One whole sentence.") == "One whole sentence.")
    }

    @Test func preservesDistinctSpeechAndRemovesOnlyRecognizedNoiseMarkers() {
        #expect(LiveTranscriptText.merging("We should do it", with: "it might work") == "We should do it\nit might work")
        #expect(LiveTranscriptText.speechOnly("[BLANK_AUDIO]\n(crickets chirping)") == nil)
        #expect(LiveTranscriptText.speechOnly("[Music] Thank you.") == "Thank you.")
        #expect(LiveTranscriptText.speechOnly("I agree (with reservations).") == "I agree (with reservations).")
    }

    @Test func tenMinutesOfFastInferenceDoesNotAccumulateTimerBacklog() {
        var cadence = LiveTranscriptCadence()
        var nextReady = 0.0
        var lastEnd = 0.0
        for tick in 0...2400 {
            let time = Double(tick) * 0.25
            let end = cadence.nextStart + cadence.windowSeconds
            if time >= nextReady, end <= time {
                cadence.consumed(start: cadence.nextStart, end: end)
                lastEnd = end
                nextReady = time + 0.35
            }
        }
        #expect(600 - lastEnd < 4)
        #expect(cadence.nextStart > 590)
        cadence.reset()
        #expect(cadence.nextStart == 0)
    }
}
