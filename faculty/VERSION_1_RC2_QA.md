# LectureForge 1.0 release candidate 2 — independent pressure test, Dec 17, 2026

**Recommendation:** Candidate passes the defined offline/local release gate; not yet the general-availability 1.0.0 release.

## Installation and evidence
- Package: C:\LF-Version1-QA\LectureForge-Faculty-1.0.0-rc2.zip
- SHA-256: CD47D589D6E86271BB1558010F67CEED33094775C9D9F46057E742EC3E532E82
- Separate installed root: %LOCALAPPDATA%\Programs\LectureForgeFaculty-Test-V1\versions\1.0.0-rc2
- Practice-only review: desktop shortcut **LectureForge 1.0 QA**, port 8801. Two fictitious instructors, one synthetic lecture. No live provider requests, no production shortcut changes. Original production and earlier QA instances remained unchanged.
- Evidence directory: C:\LF-Version1-QA (pressure JSON, browser screenshots and regression logs). Example native playback fixture under VoiceNativeRC2\36a19d67\out\Voice Fixture_VOICE_ONLY.pptx uses synthetic tones, not real speech.

## Tests
| Scope | Outcome |
|---|---|
| Expanded fault and profile-isolation pressure suite | 37/37 pass, final RC2 |
| Installed two-profile test | Pass (fresh test store, both voice/format bindings, A's lecture inaccessible from B, A retained after switching, provider generation blocked in practice) |
| Actual installed Studio assets: browser workflow/themes, laptop layout, 34-slide navigation | 105/105 pass |
| Real faculty browser/API: active instructor, default voice mode, version, privacy-safe support reports, eight error classes | 14/14 pass |
| Actual native PowerPoint assembly against installed RC2 | Pass; 3 source slides, 2 selected audio tracks, no avatar, saved and reopened; native shapes preserved; autoplay verified, approved audio hashes verified, original source unchanged |
| Narration cues/settings/regeneration, script import, source refresh and avatar production UI | Targeted suites passed after updating obsolete synthetic fixtures; no live paid requests |
| Integrity, reinstall, previous-version coexistence | Pass; modified, missing, unlisted and incomplete payload manifests rejected; profile bytes unchanged |
| Session credentials and origin | Pass; missing and stale tokens and cross-origin mutations rejected |
| Provider connection errors | Pass against mocked GET transport (401, 402, 403, 404, 429, 503); positive responses use each profile's own dummy keys; malformed HeyGen response rejected |

## Problems detected and resolved
- RC1 accepted an empty release manifest. RC2 requires key runtime files, verifies each file hash and matches installed release-version metadata.
- RC1 could report HeyGen connection success for a malformed 200 response. RC2 checks the expected list shape and declines to mark the account connected when unverifiable.
- Test harness used Invoke-RestMethod exception text, which hid actual token errors. Direct curl response JSON in RC2 confirms rejection for missing/stale token and wrong origin; no authentication logic weakened.
- Older VM browser tests lacked a DOMContentLoaded registration stub; the avatar UI fixture expected a personal avatar name; the synthetic source-refresh authorization fixture omitted engine/cost/project binding fields. Test fixtures now model the current contracts; app production validation remains intact.
- Installed RC2 shows release version in native profile window and Studio view, and includes it in privacy-safe report.

## Remaining production release gate
- On a clean colleague Windows laptop, check prerequisites (licensed PowerPoint, FFmpeg/ffprobe) and installation; perform live read-only provider connectivity and one-slide narration/avatar runs with that colleague's personally entered keys and explicit billing authorization.
- Separately qualify actual avatar generation/crop/placement and assembled video playback; prior candidate supports Avatar III/IV only. Live avatar acceptance remains unverified. Native voice test used synthetic audio, not ElevenLabs speech.
- Sign installer/distribution; approved secure update channel. Current ZIP is unsigned and manual; hashes are integrity checks, not authenticated publisher identity.
- Existing personal production app has not been migrated to multi-profile version. No automatic merge or upgrade authorized.
- Review practice-only UI without actual API keys. It has intentionally disabled paid generation and final assembly even though isolated native fixture tests can assemble offline.
