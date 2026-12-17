# LectureForge Faculty 1.0 RC5 - clean startup acceptance

Date: 2026-12-17. Branch: lectureforge-faculty-pilot. Tested independently via Desktop Commander on Jagatron, from a fresh extracted ZIP and isolated installation/store. No changes to the existing personal LectureForge, previous QA shortcuts, or API credentials.

## Implementation
- The distributable Install-LectureForge.cmd opens a graphical setup window using the Windows host in hidden-window mode. The GUI calls the existing integrity-checked installer, shows success/failure, and provides Open LectureForge.
- Desktop and Start menu shortcuts use the installed Launch-Faculty.ps1, the branded icon, and hidden-window startup. The wrapper handles initialization errors with friendly guidance and guards against multiple onboarding editors per profile store.
- Existing profile selection, local readiness, separate account keys, and Studio backend remain unchanged. Studio startup is already hidden and reuses its active server. Fresh test install uses an explicitly isolated practice-only store.
- No new unsigned native executable, additional runtime dependency, security policy change, or paid generation.

## Independent acceptance results
- Clean startup suite: 18/18 assertions. Ran actual extracted installer CMD entry point and native setup Install button; fresh version files verified against release manifest. Installer-generated Desktop shortcut opened onboarding; native UI actions saved practice profile, tested connections without network/provider calls, opened Studio twice and reused one instance. HTTP independently verified exact practice profile and served web UI. Reinstall preserved the profile and restored ordinary practice shortcut. All existing desktop icons unchanged.
- Computer readiness regression: 39/39 assertions.
- Installer/profile error pressure regression: 37/37 assertions.
- Additional independent checks: ordinary installed Start menu shortcut displayed the native onboarding window (then closed that specific QA window); GUI tampered-launcher package rejection showed integrity error and created neither installation nor shortcut; normal practice browser-open path displayed exact loopback QA Studio address, independently read from the browser UI via Windows UI Automation. The practice browser tab/Studio can be reviewed, with no provider generation.
- Total: 94 automated assertions and 3 supplementary successful checks. Zero final test failures. Initial UI Automation attempt to invoke the Close titlebar control did not support InvokePattern; targeted WindowPattern.Close subsequently succeeded. The automated onboarding test suppressed browser creation; the normal browser-open path was separately tested through the installed profile module.
- Visual review: setup initial/success/integrity-error and onboarding/Studio-ready native captures at C:\LF-Version1-QA\RC5-Clean-Startup. No truncated controls in reviewed images.
- Production/legacy QA/RC2 health IDs unchanged: 8770 ac3d4416b920; 8871 8b4f40519ddf; 8801 f64aa3c29e8a.

## Release and remaining validation
- Candidate installer: C:\LF-Version1-QA\LectureForge-Faculty-1.0.0-rc5.zip.
- Review shortcut: LectureForge Faculty RC5 QA (Desktop/Start menu), isolated practice-only.
- Windows PowerShell is still the background host (a brief console flash may occur); no manual command required. Digitally signed installer/native launcher and external clean faculty device acceptance remain outstanding. No real paid provider test was performed. The installer requires existing licensed desktop PowerPoint and FFmpeg/ffprobe, with guidance in readiness wizard.
- Do not distribute broadly until clean-device acceptance and live provider validation and the signing/distribution policy are addressed. RC5 is a candidate, not the final 1.0 release.
