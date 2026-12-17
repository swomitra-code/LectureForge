# LectureForge Studio — real-lecture acceptance (2026-12-17)

**Decision: ready for final playback acceptance; do not promote to production yet.** Native assembly and media integrity passed in both modes. Continuous audiovisual playback across every produced slide remains a release gate.

## Scope and isolation
- Device: Jagatron, independently exercised through Desktop Commander; branch `lectureforge-studio-ui-redesign`, baseline `b5335cb273adab4bb34024bddadea80c70bce0fd`.
- Real lecture: Hydrogen-M1-Update-Section4a, four slides, slide 1 excluded and slides 2–4 included; three existing selected/approved narrations and avatar assets.
- Separate acceptance root: `C:\LF-Accept-20261217`. QA browser used a separate copied lecture and copied PowerPoint in the QA data root. The QA project is named **QA Acceptance - Hydrogen M1 Section 4a**; open http://127.0.0.1:8871/ on Jagatron.
- Provider generation and final assembly remain disabled in the real-file QA UI by design. Native assembler was run separately on the isolated acceptance root with provider access disabled and existing approved assets only. No new paid work or authorization.
- Original production project: independently verified 155 files, all byte-identical and file count unchanged. Production port 8770 and QA port 8871 remained ready with idle workers; their instance IDs and backend revisions did not change.

## Workflow and regression pressure tests
- Workspace browser regression: **105/105 passed**, including the new label regression coverage; targeted AvatarProductionUI test passed.
- Real-file browser acceptance: **13/13 passed**, no uncaught browser errors or paid calls.
- Confirmed Forge Mist default; actual thumbnails and preview; preserved excluded slide and scope; approved narration metadata and decoding; ready presenter and three existing avatar jobs; assembly readiness; voice-only bypasses avatar step and hides placement while retaining avatar jobs; switching back preserves inputs.
- Visually reviewed the actual QA pages, including desktop and smaller laptop layout. QA writes were confined to thumbnail preparation and isolated workflow-mode changes.
- Defect caught during real-file testing: consumed avatar plans incorrectly described ready existing jobs as new paid generation and displayed prospective cost. Fixed existing/consumed authorization labels, concealed irrelevant paid confirmation, and labeled ready-job costs as historical estimates. The authorization guard and new-job flow remain intact. Reran regression and real-file tests after the correction.

## Actual native PowerPoint output
Both assemblies ran together in approximately 223.5 seconds. Files were saved and reopened in native desktop PowerPoint.
| Mode | Output | Result |
| --- | --- | --- |
| Voice only | Output\\voice\\Hydrogen-M1-Update-Section4a_VOICE_ONLY.pptx (16.1 MiB) | Four slides; three embedded approved audio takes |
| Avatar + narration | Output\\avatar\\Hydrogen-M1-Update-Section4a_RECORDING.pptx (42.6 MiB) | Four slides; three embedded approved avatar videos |

For all six produced media instances, an independent ZIP SHA-256 check matched embedded bytes to approved source assets; all six decoded in full and had native autoplay enabled. Native original slide content and underlying rendered slide images matched the source for all four slides in both modes. The excluded opening slide was unchanged, including its existing avatar illustration. The output hashes remained unchanged after reopening.
- Voice SHA-256: `8EA518063A6FE4FB248A1DDDE27F1139FBA3070141CA6E17971E2FD017D025FE`.
- Avatar SHA-256: `BFEC2C47E30ADA25871F881C1D285DF4B2373E5201F748B29EB2C3DDC016AC2E`.
- Native PowerPoint exported all eight actual output slides read-only. Visual contact sheets confirm avatar placement at lower right clear of the slide content on slides 2–4; no newly inserted avatar in voice-only. These are static exports, not live video observation.
- Native slideshow playback without invoking Play confirmed actual autonomous player-position advance on slide 2 in each deck: voice +1,861 ms; avatar +1,858 ms. Advancing to slide 3 made the COM slideshow player unavailable to the automated observation. No evidence of media corruption was found, but uninterrupted audiovisual playback across all slides, audible sound quality and actual live avatar motion have not been verified. Do not conflate static visuals, decoding, or autoplay flags with acoustic or continuous-playback acceptance.

## Evidence retained on Jagatron
Inside the acceptance root: `source-before.json`, `independent-integrity.json`, `voice-result.json`, `avatar-result.json`, `QA-Browser-Final\results.json` and screenshots, `Native-Output-Visual\` (all native output export PNGs and both contact sheets), and the two PowerPoint outputs above. Evidence files contain actual private lecture/project data and are retained locally rather than committed.

## Release recommendation
1. One bounded final native slideshow acceptance for both decks, with audible playback and visible avatar motion on all produced slides; check transitions and final slide completion. The remote slideshow automation limitation prevents certifying that criterion today.
2. If accepted, review the branch diff and promote through a reversible release process (backup, rollback, health check and smoke test). Do not merge/deploy production solely on the strength of this report.
3. No additional redesign iteration is recommended before this gate. Production is still untouched.
