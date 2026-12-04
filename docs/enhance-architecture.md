# Enhance workflow

Manual Enhance and automatic Enhance after imports both call `MeetingEnhanceService`.

1. The screen snapshots the item and selected model/template into a request.
2. The service validates the request and pauses background indexing while generation runs.
3. It optionally translates saved audio for English output, falling back to the original source if unavailable.
4. It asks `OllamaClient` to generate the summary. Provider requests, prompts, and long-input processing remain in that client for now.
5. It patches the latest database row's summary and, if still a placeholder, its title. User edits to other fields survive. Deleted items are not recreated.
6. It queues indexing and resumes background indexing when all active service runs finish.
7. The screen updates its displayed item and invokes its existing optional task extraction and export actions.

The request always derives from the transcript or handwritten notes, never the old AI summary. Translation does not replace the saved source transcript. Dependencies can be injected so service behavior can be checked without audio hardware or a running model.

This is the first extraction, not a persistent job system. Runs are not yet durable across app restarts. Task extraction and export orchestration remain at the view boundary; those will become separate processing stages when persistent jobs are introduced. Source-version tracking is also pending: a summary describes its request snapshot even if the source text is edited during generation.
