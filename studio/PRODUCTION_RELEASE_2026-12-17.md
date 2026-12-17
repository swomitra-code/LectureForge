# LectureForge Studio — production release, 2026-12-17

**Released after instructor acceptance.** The instructor confirmed that the two delivered native PowerPoint playback files worked well (voice only and avatar + narration). This closes the human playback gate recorded in [REAL_LECTURE_ACCEPTANCE_2026-12-17.md](REAL_LECTURE_ACCEPTANCE_2026-12-17.md). The earlier report is preserved as evidence from before acceptance.

## Promotion
- Jagatron production path: `C:\LectureForge`; production branch: `lectureforge-v2-production-studio`; accepted redesign code: `2076b37e9c0989ef7c70764f6b8c878ea586bb11`, fast-forward from `1d150b2ce4beec303ffb71727b469df1bbed4d9d`.
- Pre-release regression: 105 browser assertions, 13 real-file QA checks, native voice and avatar assembly and independent integrity checks; instructor then verified playback.
- Captured backup prior to restart, stopped only the idle production server and worker, synchronized and verified the backup, fast-forwarded the branch, and restarted through the standard launcher. QA remained online, unchanged, and offline-provider restricted throughout.
- Production instance `1a43bea45821` ready, worker idle, production (not offline QA), correct runtime root; local backend fingerprint `7E335C1C548179233871795A7A515F0D5D21F63D8E597D5204019D545482B1D1` matches running server. QA fingerprint differs because Git checkout line endings differed (20 PowerShell files); independent newline-normalized file comparison showed zero content differences, and both worktrees were on the exact accepted commit with clean tracked files.
- Production desktop shortcut **LectureForge** targets `C:\LectureForge\LectureForge.cmd` and the new branded favicon as its icon. **LectureForge QA** unchanged.

## Backup / integrity
- `C:\LF-Release-20261217\RuntimeBackup` contains the complete pre-release local runtime including project media, state, source backups, and logs. After graceful stop, final no-difference inventory: 35,349 files, approximately 56.6 GB, zero mismatch/failure/extra. Backup stays local, not committed.
- Git rollback bundle `C:\LF-Release-20261217\pre-release.git.bundle` verified; local rollback branch `backup/lectureforge-production-pre-20261217` points at the old commit.
- After promotion and smoke: all 44 lecture IDs/names/slide counts match; SHA-256 of all 44 project definitions matches backup; all 34,709 project files match backup inventory (size and timestamps, not a full hash of all 34,709 files). All 155 files in the actual acceptance lecture independently verified byte-identical by SHA-256, count unchanged.
- Existing untracked chalkboard snapshots left in place; no local project or source asset added to Git.

## Post-release smoke
- Native production read-only API: real lecture has 4 slides (3 included), 3 approved narrations, 3 ready avatar jobs, and both voice and avatar assembly readiness true.
- Actual Edge browser via Desktop Commander: 9/9 checks passed, zero uncaught JS errors. New branding, clean-browser Forge Mist default, 44 lecture library, search, lecture open/scope, saved narration, historical authorization, ready jobs, and enabled assembly all validated. All mutating HTTP calls from this test were intercepted before reaching the server; the automatic thumbnail request was stubbed to avoid changing production data. Static screenshots reviewed. This smoke was not a second production assembly or fresh paid generation.
- No new paid provider calls submitted. Provider generation remains available in production under normal existing authorization gates.
- Evidence (local): `release-health.json`, `browser-smoke.json`, browser screenshots, backup and inventory logs, `shortcuts.json` in release root.

## Operating and rollback instructions
Use the **LectureForge** shortcut or http://127.0.0.1:8770/ on Jagatron. Refresh any old browser tab to load the new interface. Use **LectureForge QA** or http://127.0.0.1:8871/ for isolated UI testing.

If a demonstrated production problem requires rollback: stop only the production server/worker when idle through the normal Stop Studio control; verify both have exited. Preserve current project data and any work created since release. Switch `C:\LectureForge` to the verified local rollback ref (detached checkout of `backup/lectureforge-production-pre-20261217`) and restart the standard launcher. Verify port 8770 and the original library. Restore selected project data from the local backup only if data damage is established and only after preserving current work; do not blindly overwrite projects with the snapshot. Keep QA separate. Do not force-push a rollback to GitHub; follow the normal reviewed release process.

**Decision:** Production release accepted. Use normally; make further changes only in QA for demonstrated issues or requested enhancements.
