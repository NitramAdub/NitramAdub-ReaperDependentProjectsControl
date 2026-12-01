# 07: Extract the whole session, and re-run extraction

**What to build:** The tool extracts channel files for every song and places them on the matching tracks of every song project, showing progress. Running extraction again after I move a region boundary replaces only that song's channel files. After I add a channel, its track is appended at the end of every song project. Re-running never changes any mix settings.

**Blocked by:** 06

**Status:** ready-for-agent

- [ ] Every song project gets its channel files on the tracks matched by channel ID
- [ ] Progress is shown while extraction runs
- [ ] After a region change, only the affected song's channel files are replaced
- [ ] A newly added channel gets a track appended at the end of every song project
- [ ] Re-running leaves all mix settings (volume, pan, FX, sends and so on) unchanged
