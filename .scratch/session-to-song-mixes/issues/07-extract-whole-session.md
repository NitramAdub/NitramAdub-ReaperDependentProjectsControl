# 07: Extract the whole session, and re-run extraction

**What to build:** The tool extracts channel files for every song and places them on the matching tracks of every song project, showing progress. Running extraction again after I move a region boundary replaces only that song's channel files. After I add a channel, its track is appended at the end of every song project. Re-running never changes any mix settings. The tool also keeps a project list `<session>/Songs.RPL` of all song projects in song order, so I can open every song of the session in its own tab in one step.

**Blocked by:** 06

**Status:** ready-for-agent

- [ ] Every song project gets its channel files on the tracks matched by channel ID
- [ ] Progress is shown while extraction runs
- [ ] After a region change, only the affected song's channel files are replaced
- [ ] A newly added channel gets a track appended at the end of every song project
- [ ] Re-running leaves all mix settings (volume, pan, FX, sends and so on) unchanged
- [ ] `<session>/Songs.RPL` lists every existing song project in song order and is rewritten whenever song projects are created, replaced or re-extracted; opening it in REAPER opens all song projects in tabs

## Comments

**2026-12-05 (user):** Add the project list `Songs.RPL` to this ticket. (Agent note: an `.RPL` file is REAPER's project list, a plain text file with one project path per line; REAPER opens each listed project in its own tab. Check in REAPER whether relative paths work, otherwise write absolute paths.)
