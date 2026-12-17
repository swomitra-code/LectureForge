# LectureForge Faculty 1.0 RC4 - computer readiness QA

Date: 2026-12-17. Branch: lectureforge-faculty-pilot. Tested on Jagatron using Desktop Commander, from the extracted ZIP and side-by-side installed files, not merely the source tree.

## Results
- Readiness suite: 39 assertions passed, zero final failures.
- Regression pressure suite: 37 passed, zero failures (profile isolation, credentials, install integrity, malformed PPTX recovery, project retention, mocked provider error handling, production/QA instance continuity).
- Live local probe: Windows 11 x64, RAM 31.4 GiB, 24 physical CPU cores, approximately 398 GiB free on workspace volume, desktop PowerPoint registered, both FFmpeg utilities responding, standard browser detected, local network available. Nine ready, zero blocked, zero advice.
- Simulated low-spec: 4 GiB RAM, 2 cores, 6 GiB free, disconnected network; four advisories, Open Studio enabled.
- Simulated missing PowerPoint and FFmpeg, failed ffprobe, and critically low storage: four blockers; Open Studio disabled but profile setup and readiness recheck remain enabled.
- Unknown readings are not reported as ready; tested thresholds and native UI recheck. Actual command results were cross-checked independently from the wizard.
- Native screenshots reviewed for actual/advisory/blocked dialog and blocked onboarding. RC3 draft had unclear header/disabled button formatting; polished in RC4. A strict disk cross-check initially failed with concurrent disk activity; fixed the test to bracket readings and allow normal volume changes, then reran all 39 successfully.
- Evidence: C:\LF-Version1-QA\RC4-Readiness-Evidence. Installer: C:\LF-Version1-QA\LectureForge-Faculty-1.0.0-rc4.zip.

## Release limitations
Hardware recommendations are provisional, not measured on multiple lower-end machines. Office COM registration is not Office license activation. Network status is not internet reachability. Account connections tested separately; provider regression uses mocks, no real API credentials or paid generation. Windows 11 x64 only tested; older Windows and ARM not validated. No code signing or clean independent faculty laptop acceptance yet. The readiness dialog scrolls for longer explanations. Existing production and QA instance IDs remained unchanged. No production shortcut, lecture store, or API key changes. RC4 is a candidate, not the public release.
