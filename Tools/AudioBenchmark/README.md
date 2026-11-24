# Local speech evaluation

This separate Swift package evaluates FluidAudio without changing Quern's app,
database, saved summaries, or default speech engine. FluidAudio is pinned to
0.18.4. Only its diarization trait is enabled; text generation is still handled
by Quern's existing Ollama integration.

## Run

Build with Swift 6.2 or later on Apple Silicon:

```sh
swift build --package-path Tools/AudioBenchmark -c release
```

Pass a short, finalized audio file and a new output filename. Initial model
preparation downloads and compiles model files; inference processes audio
locally. Results include private transcript text and must stay outside commits.
The `results/` directory and nested build directories are ignored by Git.

```sh
Tools/AudioBenchmark/.build/release/AudioBenchmark transcribe INPUT.wav Tools/AudioBenchmark/results/asr.json
Tools/AudioBenchmark/.build/release/AudioBenchmark diarize INPUT.wav Tools/AudioBenchmark/results/speakers.json
```

Transcription uses Parakeet v3 and records token timestamps. Diarization runs
the offline pipeline independently and returns anonymous speaker turns. These
outputs are not yet reconciled; speaker names and identity are not inferred.
Do not use a whole long meeting for the first run: this prototype loads audio
into memory before processing.

## Comparison gate

Run the current whisper.cpp binary and configured model on the exact same
mono 16 kHz excerpt. Keep its stdout, stderr, transcript, and elapsed time in
`results/`. Report failures as failures; never compare an empty output's speed.

The FluidAudio JSON separates preparation (which can include downloads and
compilation) from inference time. Whisper CLI wall time includes model startup,
so these figures are not a pure inference speed comparison. Repeat with warm
models and measure startup separately before making a performance decision.

Review several excerpts covering accents, remote speech, local speech, silence,
overlap, and domain terminology. Accuracy requires a manually checked reference;
agreement with the existing transcript does not establish correctness. Measure
speaker error against annotated turns. Track latency, memory, and capture
interruptions separately before changing app defaults.

## Integration boundary

If the comparison passes, add a speech backend behind a small interface that
accepts timestamped audio and produces transcript segments. Keep capture and
durable audio writing independent of inference. Preserve the existing backend
while implementing cancellation, bounded queues, timestamps, speaker correction,
and model setup. This prototype does not install or replace the Quern app.

Upstream: https://github.com/FluidInference/FluidAudio/tree/v0.18.4

## Initial local result

One 120-second finalized meeting excerpt, evaluated on 2026-11-23:

| Engine/run | Preparation | Processing |
| --- | ---: | ---: |
| Current whisper.cpp, base model | 0.126 s model load (reported internally) | 2.93 s CLI wall time including startup |
| FluidAudio Parakeet v3, first run | 87.401 s including download/preparation | 1.253 s |
| FluidAudio Parakeet v3, cached run | 0.169 s | 1.520 s |
| FluidAudio offline diarization, first run | 22.362 s including preparation | 2.470 s |

Transcription returned nonempty text and 707 token timing entries. Diarization
returned 25 turns across two anonymous labels. These are functional results, not
accuracy scores: neither word errors nor speaker errors were measured against a
human reference. Both transcription outputs visibly contain name errors. The
cached transcription overlapped with diarizer preparation; timings are
exploratory and not controlled performance claims. Peak memory, battery use,
streaming latency, echo, device changes, and long-session recovery remain unmeasured.

Decision: the native API and local model execution are viable enough to prototype
behind a backend interface. This does **not** establish an accuracy winner or
justify replacing the app default yet. Complete the comparison gate above before
shipping the backend. No private excerpts, text, names, or recording paths belong
in tracked results.
