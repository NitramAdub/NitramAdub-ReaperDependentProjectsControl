# 13: Batch render and report

**What to build:** On the Render tab, I render all songs, or selected songs, in one batch with identical settings: 24-bit WAV at the session sample rate, no normalization, from project start to end plus an adjustable tail (2 s by default). Renders are named with song number and name in the session's Renders folder. A report shows each song's integrated loudness (LUFS) and true peak, with a warning for any song above −3 dBTP.

**Blocked by:** 07

**Status:** done

- [x] All or selected songs render in one batch with the fixed settings
- [x] No normalization or level change is applied
- [x] The tail length is adjustable, 2 s by default
- [x] Renders are named "NN - <name>" in the Renders folder
- [x] The report lists LUFS and true peak per song, with a warning above −3 dBTP

## Comments

**2026-12-09 (agent):** New `render.lua`: `render.songs` (all songs with name, project, output `Renders/NN - <song>.wav`), `render.one(host, s, entry, tail)` (renders, checks format and exact length, measures), `render.unsaved`, `render.save_report` / `read_report` (`Renders/Loudness.txt`), `render.describe`, `render.settings_text`. Host method `render_project(job)` (interface, real and fake host). Render tab (`ui/render_tab.lua`) replaces the placeholder: tail input (2 s), song table with tick boxes and the last LUFS-I / true peak / render time per song (true peak above -3 dBTP in red), Render selected with a confirmation, one song per frame step with progress. Tests: `tests/render_spec.lua`; 239 tests, all passing. Version 0.13.0.
Decisions (user):
- Songs are rendered straight from their song projects; the render settings are stored in each song project, which is saved (no temporary copies). A song open with unsaved changes is saved first; the confirmation names it.
- The report is `Renders/Loudness.txt` (tab-separated: song, LUFS-I, true peak, warning, render time); rendering selected songs updates their rows and keeps the others.
- Existing renders are replaced; the confirmation says how many.
Decisions (agent):
- Render settings: master mix, stereo, 24-bit PCM WAV, session sample rate, custom time range from 0 to the song's length plus the tail (the song length from its region, in exact frames), no tail option, no normalization, no dither, not added to the project.
- Loudness and true peak are measured by SWS (`NF_AnalyzeTakeLoudness`) on the rendered file in a temporary scratch project (`Renders/ReaperControl measure.rpp`, deleted afterwards), because REAPER's render statistics are not clearly available through the API.
- A song project not open in REAPER is opened in a new tab for its render and closed again; an open one stays open (and saved). The previously active tab is selected again.
- Each render is checked: 24-bit, session rate, stereo, exact length; otherwise the song is reported as not rendered and not added to the report.
Still open (manual check in REAPER):
- Render tab: tail 2.0 s, the settings text, all songs with song projects ticked; songs without a project greyed out.
- Render two or three songs (one open with an unsaved change): the confirmation names the open one; progress shows per song; `Renders/NN - <song>.wav` are 24-bit, session rate, song length + 2 s; the open song's change is in its render; the song projects' render settings (File > Render) show these settings; no song project is left with unsaved changes; the tab you were in stays active.
- The LUFS-I and true peak in the table match REAPER's own measurement (e.g. File > Render > Dry run, or SWS loudness analysis of the render); a song above -3 dBTP is red.
- Change the tail to 0.5 s and render one song again: it is 1.5 s shorter, its row in `Renders/Loudness.txt` updates and the others stay.

**2026-12-09 (user, manual check of 0.13.0 in REAPER):** All passed: Render tab layout and settings text; a batch with one open, unsaved song (named in the confirmation, saved, its change rendered), per-song progress, 24-bit renders at the session rate and song length + 2 s, the render settings stored in the song projects, no unsaved projects left and the active tab kept; LUFS-I and true peak match REAPER's own measurement, above -3 dBTP in red, same values in Renders/Loudness.txt; a re-render with 0.5 s tail is 1.5 s shorter and updates only its row. Ticket done.
