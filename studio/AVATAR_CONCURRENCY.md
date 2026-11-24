# HeyGen concurrency

The default is **10 concurrent videos per runtime**, shared across all lecture projects. To choose a lower limit, set `max_concurrent_videos` in the runtime's `avatar-policy.json` (normally `%LOCALAPPDATA%\LectureForge\avatar-policy.json`):

```json
{
  "max_concurrent_videos": 10
}
```

Merge this property into the existing file; preserve other settings, especially `provider_calls_enabled`. A missing property/file defaults to 10. The value must be a JSON integer from 1 to 10. Invalid settings stop new scheduling rather than falling back to a higher limit. The worker reads this setting every scheduling pass, so changes take effect without a restart once the updated worker code is running. Restart Studio once after installing this code update.

Both the scheduler and the local executor pool use the same limit. Each worker pass removes exited executors and fills available slots, including multiple jobs from one lecture. The existing 500 ms worker loop repeats this automatically. A provider completion/failure releases its generation slot when that terminal state is recorded locally; an existing processing job can still be polled at full generation capacity, respecting its existing polling interval. Local download/conversion/validation and approved reuse do not consume new generation slots. Lowering the setting never kills in-flight work; new submissions wait until occupancy is below the new limit.

Durable nonterminal submissions and uncertain submission outcomes retain their provider reservations across restart. Live pre-submission claims also reserve a slot. A job is counted once during the transition from a claimed queue entry to persisted submission intent. A runtime-wide mutex serializes counting and claiming across scheduler processes and projects. Paused projects stay paused. Slot availability does not create authorizations or retry failed/uncertain generations. Generation engine checks, selected narration bindings, explicit paid replacement authorization, immutable billing receipts, recovery handling, and historical Recording PowerPoint compatibility remain in place.

`tests/v2/Test-AvatarConcurrency.ps1` exercises real authorization, scheduler reservations, and the same refill function used by `Worker.ps1`, with simulated executors and forbidden provider transport. It includes separate scheduler processes competing for the same budget. `-SandboxFileWrites` selects a fixture-only JSON writer for restricted Windows runners that deny `File.Replace`; production file writing is unchanged. `Test-AvatarGuards.ps1` explicitly configures three slots to retain coverage of a lower limit.
