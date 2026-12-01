# 11: Push backup, undo and summary

**What to build:** Before every push, the tool backs up each target song project. After the push, it shows a summary of what changed in which song projects and tracks. One click undoes the last push by restoring the backups. Pushes work on song projects that are open in REAPER tabs as well as closed ones.

**Blocked by:** 08

**Status:** ready-for-agent

- [ ] Each target song project is backed up before it is changed
- [ ] A summary lists changes per song project and track
- [ ] "Undo last push" restores all targets of the last push
- [ ] Pushing to a song project open in a REAPER tab works and never silently loses its unsaved changes (they're saved, or I'm asked first)
