# LectureForge Faculty pilot QA — 2026-12-17

**Status:** isolated Windows pilot; not approved for broad distribution. Existing personal production and existing QA unchanged. Built from production commit 4613253 in separate branch lectureforge-faculty-pilot.

## Package
- LectureForge-Faculty-0.1.3-pilot.zip
- SHA256 B65D4633FD53BC376C0A19CE0A23164687410A04452A4546FE96056A586DE93A
- Windows per-user, side-by-side version directories and separate profile store. Manifest verifies payload integrity (not publisher authenticity). No private media, project archives, personal provider identifiers, actual API keys, or developer/test files included. Existing PowerPoint and FFmpeg/ffprobe dependencies are checked.
- The distribution is unsigned; a code-signed installer/updater and fresh-laptop verification are prerequisites for broader distribution.

## Independent Desktop Commander verification on Jagatron
- Installed the package into a distinct test installation. Three prior iterations were not release-ready and remain test-only.
- 23 successful test assertions on final v0.1.3: unique instructor identities and ports; separate credential flags; public metadata excludes ciphertext; two dummy credentials encrypted at rest using Windows DPAPI; test roots cannot launch live generation; correct per-instructor voice/default format; no keys in bootstrap; switching and editing active profile blocked; PowerPoint upload to profile A; library preserved; narration, avatar authorization and assembly requests rejected in practice; B's library empty; B's voice distinct; B cannot open A's project ID; switch back retains A's lecture; existing production/QA instance IDs unchanged.
- Four real browser assertions on final package: active profile and practice banner; default voice-only; actionable simulated 401 error; privacy-safe report; no JS errors or blocked/paid requests. Native WinForms profile screen and browser library/support modal screenshots visually inspected.
- 105 existing Studio browser checks passed on the preceding v0.1.2 code; final build had minor profile-only UX and shutdown safety changes; targeted tests repeated on final release.
- No live provider credentials entered, no paid calls made; dummy DPAPI keys intentionally never sent to provider APIs. No live narration/video render or clean laptop tested. No new shortcut installed on the user's personal desktop during QA. Only test-profile Studio used.

## Remaining acceptance
- One collaborator on a separate Windows laptop with PowerPoint and FFmpeg; personally enter their own ElevenLabs key and voice ID; verify read-only connection, voice-only one-slide generation and final assembled PPTX playback.
- Optional HeyGen: personally enter key, select verified owned avatar, check one-slide crop/placement and playback before any batch. Faculty pilot currently supports Avatar III/IV only; V/VI remain personal-production-specific pending independent qualification.
- Exercise actual expired/revoked keys, quota, rate limits, offline recovery and support reporting with safe, mocked or explicitly approved real-account tests.
- Local profiles are organizational separation, not a security boundary when people share the same Windows identity. DPAPI is Windows-user-bound; instructor must enter their own keys; don't send API keys via email or copy a profile to another user/machine.
- Manual verified-package updates currently supported; signed distribution and authenticated automatic updates are not implemented.
