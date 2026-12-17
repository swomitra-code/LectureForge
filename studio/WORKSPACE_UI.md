# LectureForge Studio workspace redesign (development branch)

## Scope and design rationale

The instructor brings a finished PowerPoint and script, chooses human-approved ElevenLabs
narration takes, authorizes the exact HeyGen work, then creates a recording-ready editable
PowerPoint. The final cursor/ink/laser teaching pass and video export remain in PowerPoint.

The redesign uses a flexible, five-stage workspace (Prepare, Narration, Avatars,
Production, Assemble). The instructor can navigate freely; server checks, explicit
provider authorization, source identity, and assembly gates remain authoritative.
The UI does not introduce any new paid endpoints or automatic provider requests.
Navigation and placement previews are read-only. Script edits retain the existing
explicit Save Changes behavior and revision checks. Ctrl+S invokes the same save handler.

Design patterns: familiar slide thumbnail navigation; one primary workspace for narration
comparison; progressive disclosure for technical settings; explicit selected/queued/exception
states; context-specific recovery; keyboard-visible focus; responsive layout; retention of
previous media and review intents. No new dependencies or provider integrations.

- Prepare: import or edit scripts, enabled slides, source reload and folder controls.
- Narration: slide thumbnail list, filter by selection status, current slide preview and
  script, original slide editor shortcut, take controls and optional auto-advance.
  Resume stage and slide per lecture in browser localStorage; no production data migration.
- Avatars: current avatar, visual look picker, engine settings and the existing binding/cost
  review and two-stage authorization. Technical crop details are expandable.
- Production: status and exception/active/ready filters, exact existing recovery actions.
  Background polling does not move instructors away from narration, and unchanged job
  rows are retained to reduce interruption.
- Assemble: existing readiness gate, output controls, and a visual projected placement
  rectangle using the same 640x560 assumption as the existing placement calculation.
  It is a guide, not an actual composited-avatar preview or a guarantee of obstruction safety.
  Inspect the real result in PowerPoint.

## Test safely

From this branch, on Jagatron:

```powershell
Set-Location C:\LectureForge-UI
node tests/v2/Test-WorkspaceBrowser.cjs C:\LectureForge-UI-QA-Final
node tests/v2/Test-AvatarProductionUI.cjs
node tests/v2/Test-SourceRefreshUI.cjs
powershell -NoProfile -ExecutionPolicy Bypass -File tests/v2/Test-ProductionPackaging.ps1
```

Test-WorkspaceBrowser runs the actual shipped frontend in an isolated headless Edge profile
against a synthetic, loopback-only HTTP fixture. It uses synthetic thumbnails and silence
audio; it never touches live projects, live providers, or desktop PowerPoint. It produces
PNG screenshots and results.json in the requested QA directory. The explicit avatar
confirmation in this fixture records only an in-memory simulated authorization.

For an interactive, **synthetic-only preview**, run:

```powershell
Set-Location C:\LectureForge-UI
node tests/v2/Test-WorkspaceBrowser.cjs --preview
```

Open http://127.0.0.1:8871/ on Jagatron. The amber QA banner identifies the simulated
environment. Stop Studio or Ctrl+C stops only this preview. Some production-only endpoints
are deliberately not implemented by the fixture. Do not use it to produce a lecture.
The normal production Studio remains at port 8770 and uses C:\LectureForge.

## Independent verification on Jagatron

Baseline: production branch lectureforge-v2-production-studio, commit 1d150b2.
Development checked out in C:\LectureForge-UI; separate detached baseline at
C:\LectureForge-UI-Baseline. Production checkout retained its original untracked
chalkboard_snapshots directory and no tracked changes. Production health was independently
queried via Desktop Commander and reported ready, idle and the original instance.

Passed browser fixture: library, stage visibility, slide preview/3 audio controls, script
editor shortcut, selection/optional auto-next, review navigation, explicit authorization
gate, queue, exception filter, assembly blocking, placement guide, last slide/stage
restoration, polling stability, narrow viewport and zero uncaught JS errors or real provider
calls. Screenshots inspected at 1400x1000 and 430x900. Source-refresh UI, production UI,
script-import HTTP/UI, narration cues, avatar download, and packaging checks also passed.
The actual PowerShell server served the new static resources using a fresh runtime root,
with blank provider keys and without running a production worker.

Pre-existing failures reproduced on the unchanged baseline:
- Test-AvatarEngineBrowser.cjs: fixture expected recorded Avatar IV but reported legacy unknown.
- Test-HeyGenReconciliationUI.cjs: fixture did not expose the expected recovery toggle.
- Test-SourceRefresh.ps1: fixture not assembly-ready.

The reauthorization and authorization-reconciliation browser scripts require their own
isolated fixture paths; they were not run successfully without those arguments. The complete
real PowerPoint/paid provider journey is not part of this UI-only acceptance because
the user's production PowerPoint and Studio are currently open. Before release, run
the golden-path desktop PowerPoint test using copied inputs and existing approved media
at a time when desktop automation cannot interfere with production. This branch must
not be merged automatically merely because its UI tests pass.

## Real-file offline QA (port 8871)

The synthetic demo above is for browser acceptance only; it intentionally cannot import real PowerPoint files. Use `LectureForge-QA.cmd` (or `Start-LectureForge.ps1 -OfflineQA`) to run the actual redesigned Studio backend on port 8871. Stop the synthetic demo first if it is listening on that port. The launcher enforces its own `%LOCALAPPDATA%\LectureForge-UI-QA` runtime, clears both provider credentials from child process environments, creates an offline policy marker and prevents the worker from dispatching narration, avatar and assembly tasks. The server denies paid/provider and final assembly POSTs before entering handlers. The QA screen is marked REAL FILE QA. It supports native PowerPoint import, script editing, existing local file operations and thumbnail export. New projects queue thumbnails immediately. If Windows PowerPoint automation fails, the narration page displays the failure while retaining the imported source, and Refresh previews explicitly requeues a failed export. It does not close or restart an existing user PowerPoint instance.

Independent Dec 17 verification: real `/api/source-choice` and `/api/new-source` imported a two-slide synthetic test deck from a real PowerPoint package, copied it byte-for-byte and preserved the external source. The QA server rejected new narration, test narration, avatar authorization, avatar look fetch, avatar retry and assembly-create. The production server stayed healthy on its original instance. Native picker result was seeded for the automated import smoke test, not manually operated; the actual native picker is the same existing workflow. Desktop PowerPoint COM returned 0x80080005 while an existing recording deck was open, so actual preview export remains to be verified in the user's interactive session. The synthetic test still passes the redesigned UI navigation checks.

## Voice-only and regeneration QA (Dec 17, 2026)

- Regenerate confirms one take replacement; the selected slot is cleared when
  regenerated so the new audio requires instructor listening approval.
- Narration offers Assemble voice-only; Assemble has a remembered per-project
  output choice. Voice mode binds selected audio, including prepared silence,
  independently from avatar authorizations, then queues a distinct derivative.
- Test-NarrationRegeneration.ps1: mocked provider transport, all six combinations
  of selected and nonselected takes, failure/recovery, duplicate guards and
  HTTP/UI passed; no paid calls.
- Test-VoiceOnlyAssembly.ps1: 17 offline binding, package integrity, stale
  input, mode, and no-provider checks passed. Synthetic package tests verify
  exact MP3/WAV bytes and reject external or wrong-hash audio.
- Test-WorkspaceBrowser.cjs: 19 headless Edge checks passed, including direct
  voice-only navigation, persisted choice, and standard avatar readiness.
- Native PowerPoint COM save/reopen and actual audio playback remain a release
  gate. Run Test-VoiceOnlyAssembly.ps1 -Desktop while PowerPoint is closed in
  the interactive Windows session. The test refuses to use an existing user
  presentation. Do not merge/promote until native acceptance is complete.
## Setup workflow refinement (Dec 17, 2026)

- Source PowerPoint now shows filename and slide count; fingerprint and maintenance actions are collapsed.
- The single available production preset is hidden in new lecture setup. Choose the output format at creation, in Prepare, or in Assemble. Format is persisted in project.json independently of the script revision; existing approved assets and jobs are untouched. Voice-only hides required avatar stages and uses Continue to assembly. Previously authorized avatar jobs can still be monitored.
- File selection automatically imports and saves scripts. Existing scripts require replacement confirmation; cancellation and invalid files do not overwrite saved scripts. Manual paste remains available. Slide jump moved into the thumbnail navigator, and the primary continuation action follows the chosen format.
- Test-ScriptImport.ps1 (actual HTTP/UI), Test-NarrationRegeneration.ps1, Test-SourceRefreshUI.cjs, Test-VoiceOnlyAssembly.ps1, and 21 independent headless Edge workflow checks passed. No paid services called.
- Desktop Commander executed Test-VoiceOnlyAssembly.ps1 -Desktop using an isolated, three-slide editable PowerPoint created by COM (two enabled and one disabled). The first run revealed PowerPoint normalizes StopAfterSlides to zero for current-slide playback; corrected the setter and validation to match the documented semantics. Rerun passed native save, reopen, exact embedded MP3 and WAV hashes/decoding, slide count, slide structure, autoplay configuration, and no provider calls. An additional slideshow probe reported end positions on both slides without manually calling Play; incremental position timing was inconclusive, and actual audible playback was not independently listened to. The original source and user-owned decks were not modified.
### December 17: source controls and direct placement editing

- Prepare shows the two source actions (Refresh PowerPoint and Choose another file). Source integrity fingerprints remain internal; the comparison presents slide count, order and dimension compatibility. The Files menu holds both folder shortcuts.
- The raw technical avatar configuration is no longer shown by default. Main engine choices open on entering Avatars; long galleries, per-slide overrides, and numeric precision are optional disclosures. Adjust avatar placement links to the shared editor in Assemble.
- The visible slide preview supports dragging the presenter outline to move it and dragging its lower-right handle to resize it. A completed gesture saves exactly one versioned local placement override; cancelled gestures do not write. Numeric editing, discard, and reset are available. The guide preserves the physical 640:560 aspect and the existing compact-placement constraints; it does not render actual avatar footage. Voice-only projects hide it. No media generation or source changes result from placement edits.
- Desktop Commander on Jagatron: 25 real Edge checks passed, including one local write per move/resize, saved position reload, reset and voice-only routing; screenshots reviewed. Test-PlacementPersistence.ps1 passed nine actual local backend checks for durable overrides, physical ratio, stale writes, bounds, per-slide reset and original file hashes. Test-SourceRefreshUI.cjs, Test-AvatarProductionUI.cjs, and Test-VoiceOnlyAssembly.ps1 also passed. Zero paid calls; production instance remained unchanged. This revision did not perform another native final avatar assembly or listen to audio.

### December 17: integrated script editor, explicit navigation and action feedback

- Prepare combines file import and the production scope checklist with one script editor, retaining all script drafts while switching slides. Checking a slide means adding new media, not removing the original unselected slide from the output. The chosen slide is highlighted and remembered separately from Narration. Save & continue saves scope and scripts and focuses an included slide missing narration rather than proceeding silently. Choose script file automatically imports; cancellation and validation errors are explicit.
- Narration uses visible All / To review / Selected filters with counts, and a separately labeled Go to slide menu with titles. Changing a filter opens its first matching slide if the previous slide is outside the filter. Direct navigation clears an incompatible filter. An empty filter explains why the current review is outside the list.
- Explicit busy/selected/saved/no-change states for Prepare, take approval, refresh, review and readiness; offscreen notifications appear near the viewport bottom. The existing backend authorization and provider logic are unchanged; QA explains why generation is disabled.
- Independent Desktop Commander QA: 40 real Edge/CDP browser checks including a 34-slide fixture, active slide persistence, script edit/scope save, no-op toast, missing script validation, filters and direct navigation, asynchronous refresh and take selection, voice-only routing, avatar placement, desktop and narrow viewport. Actual local HTTP script-import regression, source-refresh UI and production UI passed. Zero provider calls; no user projects or production server modified. No full native final assembly or paid provider test was attempted for this UI-only revision.

### December 17: original LectureForge branding
- Both supplied designs preserved byte-for-byte (source hashes in studio/branding/README.md). The primary LF symbol is cropped/resized for the compact header and browser icon; the full hammer/slide design appears only on the library page. Existing workflow controls and themes remain intact.
- The actual QA server serves the three approved assets with exact bytes and proper MIME types. 45 independent Edge checks passed on Jagatron (including narrow layout, high-contrast hero text, local icon and asset loading, and previous workflow regression checks). Production instance remains untouched. Windows shortcut itself was not changed; the ICO is available for future shortcut use.

### December 17: four calm Studio appearance themes

- Forge Mist (default), Quiet Harbor, Warm Stone and Midnight Studio share the same layout and semantic status colors. The compact Theme dropdown is in the app header, including on narrow screens. The selection applies immediately and is remembered in local browser storage, independent of lecture/project state. Invalid saved preferences fall back to Forge Mist. The dark theme uses native dark form/audio controls. The original branding and the content of PowerPoint previews are not recolored.
- Desktop Commander on Jagatron ran Test-WorkspaceBrowser.cjs: 86 real Edge checks, including all four themes across the library and five workflow stages, rendered-text contrast checks (4.5:1 for active text and representative semantic states), narrow Midnight Studio layout, invalid preference fallback, persistence, unsaved script retention and the original end-to-end synthetic workflow. Reviewed screenshots in C:\LectureForge-UI-QA-Theme-20261217. Test-SourceRefreshUI.cjs and Test-AvatarProductionUI.cjs also passed.
- Test-ThemeLiveQA.cjs verified the actual isolated server at port 8871, switched all four themes and reloaded in a fresh Edge profile without opening a project or making API writes. Production remained on the original instance. No real paid generation or final assembly was attempted for this presentation-only change.
