# 11: Push backup, undo and summary

**What to build:** Before every push, the tool backs up each target song project. After the push, it shows a summary of what changed in which song projects and tracks. One click undoes the last push by restoring the backups. Pushes work on song projects that are open in REAPER tabs as well as closed ones.

**Blocked by:** 08

**Status:** done

- [x] Each target song project is backed up before it is changed
- [x] A summary lists changes per song project and track
- [x] "Undo last push" restores all targets of the last push
- [x] Pushing to a song project open in a REAPER tab works and never silently loses its unsaved changes (they're saved, or I'm asked first)

## Comments

**2026-12-08 (agent):** `push.run` now needs `job.session`; it backs up every target it changes, pushes to open targets and returns `results.backup`. New: `push.summary(results)` (per song project and track, e.g. `Kick: name, volume, pan`), `push.last(host, s)`, `push.undo(host, s, last)`, `push.describe_undo`, `push.open_targets`, `push.time_text`. Host methods added: `is_project_dirty`, `reload_project`, `timestamp`. Push tab: the confirmation names open targets; a fixed-height "Last push" box under the lists shows the summary, with "Undo last push" and its own confirmation. Default window size is now 820 x 680. Tests: `tests/push_backup_undo_spec.lua`; 220 tests, all passing. Version 0.11.0.
Decisions (user):
- An open target is saved (keeping its unsaved changes), pushed, and reloaded in its tab; the push confirmation names the open targets. The reload clears that tab's REAPER undo history.
- All backups are kept: `<session>/Backups/Push <YYYY-MM-DD HHMMSS>/`. Undo last push restores the newest push not yet undone, so pressing it again undoes the push before.
- Undo restores all targets; the confirmation names targets changed since the push (saved differently, or open with unsaved changes) and says those changes will be lost.
- The summary is in a fixed-height "Last push" box under the lists; the message area keeps a short note.
Decisions (agent):
- Only targets that change are backed up; a push that changes nothing makes no backup folder. A backup folder holds `<song>.rpp` (before), `<song>.pushed` (as pushed, to detect later changes), `push.txt` (time, source, targets, `undone <time>`) and `summary.txt`. Song projects are found by name under `Songs/`, so the session folder can move.
- Summary labels: name, colour, volume, pan, polarity, layout, master send, FX on/off, sends, hardware outputs, FX chain, `FX: <effect names>`.
- Real host: `reload_project` selects the tab, loads the file into it with `Main_openProject("noprompt:...")` and selects the previously active tab again.
Still open (manual check in REAPER):
- Push tab: the confirmation text mentions backups; the "Last push" box with "Undo last push" is under the lists, and nothing moves while you click.
- Push to closed songs: `Backups/Push <date time>/` holds the songs as they were; the summary lists the changes per song and track.
- Open a target, change something there without saving (e.g. mute a track), push: the confirmation names it; afterwards its tab shows the pushed settings and still has your change; the active tab stays the one you were in.
- Undo last push: the targets are back as before (also an open one, reloaded). Press again: the push before is undone.
- After a push, change and save one target, then Undo last push: the confirmation warns about that song.

**2026-12-08 (user, manual check of 0.11.0 in REAPER):** All passed: backups before the push and the per-song, per-track summary in the Last push box, with a stable layout; an open target is named in the confirmation, saved with its unsaved change, pushed and reloaded, and the active tab stays; Undo last push restores all targets (an open one reloaded), steps back through earlier pushes and greys out when nothing is left; a target changed after the push is named in the undo warning. Ticket done.
