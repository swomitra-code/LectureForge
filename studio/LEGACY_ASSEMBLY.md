# Historical media in Recording PowerPoint

Recording readiness uses the selected narration and completed Avatar Ready jobs. It verifies each original immutable authorization, consumption receipt, exact authorized row/preset/cost, slide/take binding, validated audio and pause, and output hash. It also checks authorization project ownership. Engine policy for a new paid generation is not an artifact validity rule.

Recorded engines are reconciled in memory from the job, its original row, the original authorization row, and a recorded request engine when present. Conflicting explicit values block readiness. Missing values display `Unknown (legacy)`; slide number never supplies the historical engine. No job, fingerprint, receipt, selected narration, media, recovery state, or previous output is migrated or rewritten.

New generation retains the Slide 1 Avatar IV / Slides 2 onward Avatar III guards. Assembly reads narration independently of generation registry eligibility, then verifies completed-job provenance. This does not grant uncertain registry entries credit in paid authorization reviews.

Regression: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/v2/Test-LegacyAssembly.ps1`. This integration fixture defaults to local Module-4-Lecture-3 and copies it into a unique workspace directory. It exercises real readiness, immutable authorization verification, assembly request/manifest creation, and scheduler handoff, with network calls forbidden. Use `-SourceRoot` and `-ProjectId` for a different equivalent mixed project. `-SandboxFileWrites` uses a fixture-only JSON writer when the restricted Windows runner denies File.Replace. It does not run PowerPoint COM or publish a deck.
