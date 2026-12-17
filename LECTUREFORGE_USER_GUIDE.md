# LectureForge V2: instructor guide

## Before you start

Use Windows while signed in to your normal desktop account. Desktop PowerPoint,
FFmpeg/FFprobe, and the `ELEVENLABS_API_KEY` and `HEYGEN_API_KEY` Windows environment
variables must already be configured. LectureForge checks presence without showing
keys. Keep API keys out of scripts, lecture files, and browser fields.

## Workspace navigation (UI redesign branch)

Choose the lecture format when creating a lecture, or change it in Prepare or Assemble. Avatar + narration uses five stages; voice-only uses Prepare, Narration and Assemble, with no avatar authorization required. Studio remembers your most recently viewed stage and
slide in each browser workspace. Prepare has a slide checklist and one script editor. Check a slide to include it in media production; excluded slides remain in the original and output PowerPoint without newly inserted media. Click a title to edit its script. Save changes or Save & continue (which checks that every included slide has a script before navigating). In Narration, the All, To review and Selected buttons filter the thumbnail list. Go to slide opens the chosen slide directly and clears an incompatible filter. Optional auto-advance moves to the next slide only after a selection is saved. Edit this script opens the matching Prepare editor. Buttons show progress and action feedback, including when there is nothing to save or refresh is requested. Ctrl+S invokes
Save Changes. Main engine choices open when entering Avatars; the avatar gallery, per-slide overrides and precise numeric placement stay expandable. Production
filters isolate exceptions; the existing local retry and paid authorization rules
are unchanged. Avatar placement is visible in Assemble (or use Adjust avatar placement from Avatars). Drag the guide or its lower-right corner; releasing saves the per-slide position or size automatically. Reset restores the project default. Use Precise position and size for numeric entry or keyboard access. The placement rectangle is a guide: verify the real avatar crop in PowerPoint. See studio/WORKSPACE_UI.md for isolated QA and preview instructions.

## Quick start

1. Double-click **LectureForge.cmd** in the LectureForge folder. The Studio opens
   in your default browser. Launching it again returns to the running instance.
2. Choose **New Lecture** and enter a project name.
3. Select your PowerPoint. LectureForge copies it; the original stays unchanged.
4. Choose **Avatar + narration** or **Voice-only narration**. Choose the script file using headings like `## Slide 1`; it imports and saves automatically. Confirm replacement only if scripts already exist. Pasting remains available. Edit scripts and enabled slides as needed, then **Save Changes**. Optional
   silence after speech must be set before generating and reviewing candidates.
5. Click **GENERATE 3 TAKES** and confirm the displayed number of new generations.
6. **Review Narration**, play the three takes, and select your preference. Use
   **Previous Slide**, **Next Slide**, or the slide selector to move quickly.
7. For voice-only, click **Continue to assembly**, skipping steps 8-9. For avatars, click **Review avatar plan** and check every mapping and any prepared pause.
8. Click **GENERATE AVATARS FOR SELECTED TAKES**, inspect the exact summary and
   new-job count, then **CONFIRM GENERATE FOR THESE SELECTIONS**.
9. Watch the dashboard until every enabled slide is **Avatar Ready**.
10. Click **Check Readiness** if needed, choose an output folder (or leave it blank
    for project output), then **CREATE RECORDING POWERPOINT**. Optional placement
    changes affect insertion only; **RESET TO PROJECT DEFAULT** restores the preset.
11. When ready, click **OPEN RECORDING POWERPOINT**.
12. In PowerPoint, use **Record** to add cursor, laser pointer, ink, and teaching emphasis.
13. Export your final lecture from PowerPoint.

## Regenerate one take or assemble narration only

In Narration, each generated audio candidate has **Regenerate**. Confirm one
ElevenLabs generation for that take only; other takes and prior audio bytes are
retained. If that slot was selected, the selection is cleared so you can listen
to the replacement and approve it explicitly. A failed replacement can restore
the previous audio without another provider call; listen and select it again.

For a lecture without a presenter video, select the approved narration for each
enabled slide. Select **Voice-only narration** at new-lecture setup or under Lecture format in Prepare; click **Continue to assembly** in Narration. You can also switch output type in Assemble. The output choice is saved on the project, not just the browser. Avatar generation and video
readiness are not required. Existing separately authorized provider jobs are
not cancelled. Select **Create voice-only PowerPoint** to create a separate
*_VOICE_ONLY.pptx derivative. It embeds the exact approved MP3 or prepared WAV
on each enabled slide, with automatic playback on entry and stop on leaving
the slide; the audio object is off-slide, so content remains unobstructed.
Disabled slides receive no new audio. Slide transitions and timing remain as
in your source; advance manually or use PowerPoint's recording/export workflow.

The original source, approved takes, existing avatar assets and prior published
decks remain intact. Slides with existing media are blocked rather than risking
ambiguous playback. Choose Avatar + narration to return to the standard workflow.
The isolated QA preview permits readiness checks but intentionally blocks real
generation and final assembly. Native PowerPoint voice-only assembly must pass
the desktop fixture test before promotion. Refresh and replacement actions are visible in Prepare; the **Files** menu in the project header holds the two folder shortcuts.

## Reload an edited source PowerPoint

Use **Files > Open source folder** to find the external PPTX. Edit it in PowerPoint, save
and close it, then click **Refresh PowerPoint** in LectureForge. Review the
slide count, slide order and dimension compatibility. File fingerprints are checked internally, not shown as routine UI. Confirm
the refresh when they are compatible. If the file moved, use **Choose another file**. Older projects ask for the source location on their first
reload; new imports remember the location selected in the native file picker.

Reload preserves narration, selected takes, avatar outputs, placements,
authorizations, and recovery history. It never starts provider generation or
assembly. It rebuilds all slide previews and moves prior assembly status into
history; use **Create Recording PowerPoint** to assemble the edited source with
the existing compatible avatars. Review existing narration yourself if the
instructional meaning of a slide changed.

Changed slide counts, ordered identities, or dimensions stop the reload; no slide
state is automatically remapped. Pending provider work, assembly, or preview
export also blocks replacement. A verified complete backup is retained under
`%LOCALAPPDATA%\LectureForge\SourceBackups\<project-id>\<transaction-id>\project`.
Backups include media and can be large. Failed commits roll back automatically;
an interrupted commit rolls back on the next project read.

**Open Project Folder** opens the internal project directory. Folder actions show
the resolved path or an actionable error instead of silently returning.

## Selections and costs

Selecting or changing a narration take saves your preference only. **Change
Selection** clears that preference without deleting audio. The **CHANGE** action
in the summary returns to that slide. Neither action calls HeyGen.

Narration generation and confirmed new avatar jobs use provider credits. After
avatar confirmation, background production proceeds without another approval.
Exact compatible approved avatars can be reused with zero new jobs. Changing a
bound script, take, or pause makes an old authorization stale; review and confirm
again. A replacement that needs new media requires new explicit authorization.
Historical assets are retained. Never use a generic retry to replace an uncertain
paid submission.

## Return later or handle a failure

Use **Stop LectureForge** at the top of Studio for a clean stop. Already-submitted
provider jobs are not cancelled. Double-click the launcher to return, then use
**Open Existing Lecture** if the previous project does not reopen automatically.
Selections, authorizations, provider IDs, completed media, and outputs are saved.

For an exception, open **View Details** and use the action matching the failed
stage. Local validation and **RETRY ASSEMBLY** reuse existing media. A known
provider job can resume without submitting a replacement. If submission is
uncertain, reconcile its existing ID before any replacement; get technical help
if the ID is unavailable. Successful slides do not need another approval.

## Files and shortcut

Projects live in `%LOCALAPPDATA%\LectureForge\Projects\<project-id>\`.
Use **Open Project Folder** or **OPEN OUTPUT FOLDER** instead of managing internal
files. Final outputs can go to your chosen folder; existing recordings are
preserved through revision-safe filenames. Keep runtime projects in the short
local location even when source/final files are in Dropbox.

Optional shortcut: right-click `LectureForge.cmd`, choose **Show more options**
if needed, then **Send to > Desktop (create shortcut)**. Keep the LectureForge
folder in place. No installer or Windows service is required.

## V2.0 limits

- Internet access and provider credits are needed for new production; existing
  verified assets can be reused. Routine production does not require Codex.
- Desktop PowerPoint must run in your interactive Windows session. Final
  assembly is serialized; leave it time to finish.
- Output folder paths are limited to 160 characters. Explicit paths are tested;
  native folder-dialog selection has not been manually accepted.
- Technical checks verify media, bindings, and native content preservation.
  They do not judge teaching quality, pronunciation, or visual obstruction.
- The avatar is a separate editable video object. This is not a timeline editor;
  the final cursor/laser/ink pass and export happen in PowerPoint.
