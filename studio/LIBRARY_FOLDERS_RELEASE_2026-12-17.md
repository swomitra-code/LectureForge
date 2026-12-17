# Library folders release — December 17, 2026

Implemented persistent logical course and module folders in the LectureForge library. Folder organization is stored in the local runtime's `library-folders.json` catalog, not in physical project directories. Project IDs, sources, approved narration, avatars, and assembly files do not move. Catalog writes use the existing authenticated local server, a catalog-specific mutex, atomic replacement, and a version guard. User-facing operations include nested create, rename, delete empty folders only, bulk move, Unfiled, All lectures, global search, a folder selector on creation that defaults to the current folder, and Files > Move to folder inside a lecture. Existing browser-only course labels remain searchable as a fallback. No provider or assembly request is made by folder operations.

## Acceptance and initial organization
Instructor approved course folders with module subfolders, leaving unclear titles unfiled. Four root folders, eight subfolders, 43 filed lectures and one unfiled:
- Renewable Energy: 26 (3 Module 2 Solar Thermal, 4 Photovoltaics, 5 Module 4 Bioenergy, 4 Module 5 Wind, 5 Module 6 Hydro, 4 Module 7 Geothermal, 1 course-level heading).
- Hydrogen H2Skills: 12 (10 Module 1, 2 Combined Modules 1-6).
- BioDevices: 2.
- Test lectures: 3.
- Unfiled: 1, Cr Slides. Topic/module categorization inferred from the titles and known course structure; all assignments are editable.

## QA evidence
- 13 isolated real HTTP tests: create/nest, duplicate and invalid names, valid/invalid bulk moves, stale update, rename, empty-only deletion, persistence and all 161 existing QA project files byte-identical.
- 16 real Edge browser checks on Jagatron: root and module navigation, new folder defaults, rename, all/unfiled, selection and bulk move, global search, empty deletion, persistence, narrow layout, no JS exceptions and only folder writes.
- 105/105 full workspace regression after preserving existing legacy course grouping and deferring startup until all deferred scripts are loaded (fixes an initialization timing race).
- Additional real-file QA: created one new voice-only lecture from a copied valid PowerPoint, default module folder saved, exact source SHA-256 preserved, project Files > Move to folder worked. File picker result was supplied via isolated test fixture; no paid generation or final assembly performed.
- QA remains separate; code promoted from `lectureforge-library-folders` commit `8a4562f9afa0613039613738d25a28aacccd09ba` after QA pass.

## Production verification
On Jagatron, stopped idle instance only, fast-forwarded production from `8c987ef8aed4108afd7ce4386c63c6a6d4d1cdd4`, restarted through standard launcher, checked local backend fingerprint, and used the authenticated catalog API to seed the approved grouping. Eight live browser/API smoke checks passed with zero mutating requests during the smoke; visually inspected root and Renewable Energy screens. All 44 lectures remain accessible and the accepted real lecture remains assembly-ready in both modes. Before/after inventory matched all 34,709 project files by size/time and all 44 project definitions by SHA-256. New catalog exists outside the Projects directory. No new paid provider jobs submitted.

## Recovery
Backup: `C:\LF-Folders-Release\pre-folders.git.bundle` (verified) and local rollback branch `backup/lectureforge-pre-folders-20261217`; existing full prior production data backup remains at `C:\LF-Release-20261217\RuntimeBackup`. New catalog backup and initial assignment plan, project inventory and production screenshots/results are retained in `C:\LF-Folders-Release` (local only). If rollback needed, gracefully stop idle production, preserve current catalog and project data, then use old verified code. Never move or reset project directories. Folder paths will be hidden on the older UI but all lectures remain accessible; retain the catalog for restoring the feature later.
