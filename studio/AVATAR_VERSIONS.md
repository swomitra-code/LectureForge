# Avatar versions and current avatar names

From Avatars > Change avatar > Refresh my avatars, the presenter picker fetches the private looks catalog and group catalog. Group names can change independently of look names: show both when they differ. A fresh group request failing leaves the look catalog available with an explicit notice. The immutable avatar identity and existing authorization labels are not rewritten.

Before authorization, selecting a compatible look updates the project as before. After authorization or when prior recordings exist, the picker allows a different compatible look to create a separate avatar version. The original project, approvals, provider job history and output stay untouched. The new version copies the exact PowerPoint, scripts, enabled slides, placement and narration settings; only current verified ready takes and selected-take mappings are copied, with SHA-256 checked before and after copying. It inherits the source lecture's logical folder when available. Old avatar videos are retained in the original project, not reused under the new avatar identity. The new version is published atomically only after copies pass verification. The new project uses the selected avatar's approved crop or legacy crop fallback and resets engine overrides to supported defaults.

Choose only the slides to regenerate in Prepare. Review the generation plan and explicitly confirm its costs before starting production; version creation cannot submit provider jobs. Existing recordings are never deleted or overwritten. Excluded slides remain editable without new avatar media in that version. For a new uncalibrated look, verify framing and lip-sync on a one-slide test before committing a full batch.

## Verification (2026-12-17)

- Isolated worktree: real four-slide fixture copied into temporary QA runtime.
- Backend tests: source and selected narration byte hashes, original inventory untouched, stale version rejection, no inherited authorization/jobs/assembly, one-slide plan and explicit local queue gate, tampered audio rollback.
- Live authenticated catalog GET test: 10 looks, group labels, unconfirmed version rejected, real alternative selected in separate test runtime; no worker or paid calls.
- DOM-handler test: group + look label, available locked-project alternatives, separate version endpoint, direct selection for unlocked projects, no authorization requests.
- Paid video generation and subjective visual lip-sync/crop verification are not performed by these tests.
