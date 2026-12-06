# 09a: Extract all songs adds missing template tracks

**What to build:** When a track (e.g. a new bus) is added to the session template, re-running Extract all songs adds it to every song project that lacks it, as a copy of the template's track (FX and settings included, no sends), at its template position: after the template track before it, inside the same folder. Push stays settings-only and never creates tracks; it adds the sends afterwards.

**Blocked by:** 07

**Status:** done

- [x] A template track missing in a song project is added by Extract all songs (channel tracks by channel ID, bus tracks by name)
- [x] It is placed after the preceding template track that exists in the song, in the same folder; folder depths (`ISBUS`) of the neighbours stay correct
- [x] The added track is the template's track without items, sends or automation
- [x] Tracks that exist only in the song project are never removed
- [x] Re-running extraction changes nothing more
- [x] Songs tab: each song row has an "Open" button that opens its song project (disabled while the song has none); double-clicking a row opens it too

## Comments

**2026-12-06 (user decision):** Came up during the ticket 09 checks: a bus added in the reference song does not exist in the targets, so Push skips it (spec: Push never creates tracks). Options weighed: add by hand, Push creates, Push asks, Extract adds from the template. Chosen: Extract adds from the template, so the template owns the track structure and Push only copies settings. Workflow: add the bus in the reference song, save it as the session template, Extract all songs, then push. For the ticket 09 checks the user adds the bus by hand in a few songs meanwhile.

**2026-12-06 (user request):** Convenience on the Songs tab: the "Open song project" button in the panel head is easy to miss. Add an "Open" button to every song row, which opens that song's project directly. The rows are a table with spanning Selectables (`ui/songs_tab.lua`), so both an extra button column and a double-click on the row (`IsMouseDoubleClicked` on the Selectable) are easy; build both. Keep the head button.

**2026-12-06 (agent):** Built `channel_tracks.add_missing(text, template_text, channels)`, called by `song_project.update` (so by Extract all songs > Update them) before the channel files are placed. Report: `added = { { name, channel } }`, shown in the Extract all songs summary ("Tracks of the session template added where missing: ..."). Songs tab: the "Song project" column shows an Open button (or "none"); a double-click on a row opens the song project too (Selectable with AllowOverlap and AllowDoubleClick); the head button stays. Push's summary, when a target lacks tracks, now ends with "To add missing tracks: Save session template ..., then Extract all songs, then push again." Tests: `tests/template_tracks_spec.lua`; 189 tests, all passing. Smoke test on copies of three real song projects: every track that is not a folder parent, deleted one at a time (the folder end moved to the track before it, as REAPER does), was added back byte-identical to the original. Version 0.9.1.
Decisions (agent):
- Tracks are matched as Push matches them: channel tracks by channel (ID, else name), bus tracks by name, the n-th of a name with the n-th. A template channel track whose channel is not in the channel list is not added.
- The copy is the template's track without items, receives (`AUXRECV`) and envelope blocks (`...ENV`, including `PARMENV` in its FX chain), so no routing and no automation are copied; hardware outputs, master send and FX stay. Push adds the sends.
- Position: right after the song's track that matches the template track before it (or at the top). Folder depth: the template's, but at least the depth of the song's next track (so it never takes over a following folder's tracks) and at most one deeper than the track before it; the track before it gets its `ISBUS` adjusted (e.g. a new last child takes over the folder end). Every other track keeps its depth.
- Every `AUXRECV` in the song is renumbered for the inserted tracks, since sends refer to the sending track's position.
- An added channel track gets its channel file (rendered only if it is not up to date).
- A track deleted in one song on purpose comes back on the next Extract all songs (as long as the template has it).
Still open (manual check in REAPER):
- Add a bus with an FX in the reference song (e.g. as the last track inside a folder), save it, Save session template from it, close the other songs, Extract all songs > Update them: every song gets the bus at the same place and folder, with its FX, without sends; the summary names it; the folder structure is intact.
- Push from the reference song: the sends to the new bus arrive everywhere, with no missing-track message.
- Extract all songs again: nothing changes.
- Delete a channel track in one song (save, close), Extract all songs: it comes back at its place, with its audio, nothing rendered.
- Songs tab: the Open button in a row opens that song; a double-click on a row opens it; a single click only selects; rows without a song project show "none".
- Push to a song lacking a bus: the summary ends with the hint to Save session template and Extract all songs.

**2026-12-06 (user, manual check of 0.9.1 in REAPER):** Check 1 failed: the new buses were not placed in the template's folder structure but added as children of the last folder, not on the top level. The same happened with channel tracks appended in ticket 07 (not noticed then). Checks 2 (push sends to the new bus), 3 (re-run changes nothing) and 4 (deleted channel track comes back with its audio, nothing rendered) passed.
**2026-12-06 (agent):** Cause: REAPER leaves the last folder open when its last child is the project's last track (`ISBUS 0 0` on that track, folder depth never back to 0). A track added after it inherits that open folder. In the user's songs, the Drums folder is open at the end, so "Jenny Vox" and "Second Alternative A-Guitar" (appended in ticket 07) are inside it. Fixes: a template track added after the song's last track no longer treats the open depth as a lower bound; it gets the template's depth and closes every folder still open. Channel tracks appended for new channels (07) are now on the top level: the last track gets an `ISBUS` that closes the open folders. Tracks already misplaced are not moved: delete them in the song (and in the template, fixing it in the reference song first) and run Extract all songs, which adds them back at the template position (then push for the sends). 4 new tests (193 in all). Version 0.9.2.
Still open: check 1 again with 0.9.2, plus the Songs tab check and the push hint check.

**2026-12-06 (user, manual check of 0.9.2 in REAPER):** All passed: check 1 again (the bus lands at its template place and folder level, with its FX, folders intact, named in the summary), the Songs tab Open button / double-click / single click / "none", and the push hint for missing tracks. Ticket done.
