# 07: Extract the whole session, and re-run extraction

**What to build:** The tool extracts channel files for every song and places them on the matching tracks of every song project, showing progress. Running extraction again after I move a region boundary replaces only that song's channel files. After I add a channel, its track is appended at the end of every song project. Re-running never changes any mix settings. The tool also keeps a project list `<session>/Songs.RPL` of all song projects in song order, so I can open every song of the session in its own tab in one step.

**Blocked by:** 06

**Status:** done

- [x] Every song project gets its channel files on the tracks matched by channel ID
- [x] Progress is shown while extraction runs
- [x] After a region change, only the affected song's channel files are replaced
- [x] A newly added channel gets a track appended at the end of every song project
- [x] Re-running leaves all mix settings (volume, pan, FX, sends and so on) unchanged
- [x] `<session>/Songs.RPL` lists every existing song project in song order and is rewritten whenever song projects are created, replaced or re-extracted; opening it in REAPER opens all song projects in tabs

## Comments

**2026-12-05 (user):** Add the project list `Songs.RPL` to this ticket. (Agent note: an `.RPL` file is REAPER's project list, a plain text file with one project path per line; REAPER opens each listed project in its own tab. Check in REAPER whether relative paths work, otherwise write absolute paths.)

**2026-12-05 (agent):** Built `song_project.update`, the extraction record (`extraction.read_record` / `write_record` / `recorded` / `verify`), `channel_tracks.update` / `media_of`, `song_project.write_list` (Songs.RPL) and `song_project.orphans`. On the Songs tab, Create all song projects became Extract all songs, with a progress bar. Tests: `tests/extraction_rerun_spec.lua`; the whole suite is 144 tests, all passing. Version 0.7.0.
Decisions (user):
- A renamed or renumbered song gets a new song project; folders in `Songs/` that belong to no song are listed as a warning after Extract all songs. Renaming song projects automatically is left for a later ticket.
- When a channel file is extracted again, the items on its track that play the song's channel files are replaced by one fresh item from the project start (edits to them are lost; the audio moved anyway). Items playing other media stay.
- One button, Extract all songs: it creates missing song projects from the session template and brings existing ones up to date. If some exist it asks Update them / Replace them / Cancel.
Decisions (agent):
- Each song's `media/extraction.txt` records the song's frame range and, per channel ID, its inputs and file name. A file is up to date when the range and inputs match and the file exists; only the others are rendered. For a song project made before 0.7.0 (no record), the file its track plays is checked against the chunks as after a render (`extraction.verify`); if it passes it is kept and the record is written.
- File names stay as they were first extracted: renaming or moving a channel renders nothing. A new channel's file gets `NN - <name>.wav`; a new file never replaces an existing one that is not the same channel's (it becomes `... (2).wav`).
- Updating changes a project only by replacing the song's own items on re-extracted tracks, appending tracks for new channels and updating a channel ID matched by name; every other line stays, so no mix setting changes. Items are recognised by their file being in the song's `media/` folder, written relative or absolute.
- A song project that needs changes while it is open in REAPER is refused ("close its tab"); one that is up to date is only checked.
- `Songs.RPL` is rewritten after every create or update: absolute paths (with forward slashes) of the existing song projects in song order.
Still open (manual check in REAPER):
- Open `Songs.RPL` (File > Open project): all song projects should open in tabs. If REAPER does not accept it, note what happens (forward slashes may be the cause).
- Move one region boundary, press Extract all songs, choose Update them: only that song should render, its items should match the new length, and its mix should be unchanged.
- Add a channel to the channel list, Extract all songs: every song project gets the new track at the end with its audio; the rest renders nothing.
- Song projects from 0.6.0 have no record yet: the first Extract all songs should check them and render nothing if the regions did not change.

**2026-12-05 (user):** `Songs.RPL` is not a file type REAPER's Open project dialog knows; opened with the action SWS: Open projects from list it works (all song projects open in tabs). Add an Open all song projects button to this ticket.
**2026-12-05 (agent):** `.RPL` project lists are an SWS feature, not REAPER core. Added `song_project.open_all` and the Songs tab button Open all song projects (opens every existing song project in song order, each in its own tab; an open one is brought to the front). The note after Extract all songs now points to the button and to the SWS action. 145 tests, all passing. Version 0.7.1.
Still open: the manual checks above (region move, new channel, 0.6.0 projects), and the new button.

**2026-12-06 (user):** Checked in REAPER, version 0.7.1: all manual checks passed. Region move: only that song rendered, its items have the new length, and its mix is unchanged. Refresh songs has to be pressed after moving the region and before Extract all songs; that is intended, but should be mentioned in the usage description. New channel: appended with its audio in every song project, nothing else rendered. Song projects from 0.6.0: checked, record written, nothing rendered. Open all song projects: all songs open in tabs in song order.
**2026-12-06 (agent):** Added a Usage section to `README.md`, with the note that regions are read again only on Refresh songs (or when you switch to the Songs tab). Ticket done.
