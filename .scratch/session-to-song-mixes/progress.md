# Progress: session-to-song-mixes

Handoff notes for whoever picks up the next ticket. The ticket files under `issues/` hold the details, decisions and comments; this file is the short overview.

## Status (2026-12-09): all tickets of the spec done

| Ticket | Status |
| --- | --- |
| 01 Skeleton | done |
| 02 Load a session | done |
| 03 Channel List | done |
| 04 Overview project and songs | done |
| 05 First song project | done |
| 06 Song projects from the session template | done |
| 07 Extract the whole session | done |
| 08 Reference song and basic push | done |
| 09 Push routing and room | done (follow-up done in 0.10.0: Master track at the head of the Tracks list) |
| 09a Extract adds missing template tracks | done |
| 10 Push Song Settings | done (0.10.0) |
| 11 Push backup, undo and summary | done (0.11.0) |
| 12 Drift check | done (0.12.0) |
| 13 Batch render and report | done (0.13.0) |

Version in `ReaperControl.lua` / `index.xml`: 0.13.0.

## How we work

1. Read the ticket, the spec (`spec.md`), `GLOSSARY.md` and `docs/adr/`.
2. Ask the user only about decisions the spec doesn't settle (e.g. folder layout, pickers).
3. Logic goes in plain Lua modules under `ReaperControl/`, which reach REAPER only through the host interface (`ReaperControl/host/interface.lua`). New host methods are added to the interface, the real host (`reaper_host.lua`) and the fake host (`tests/support/fake_host.lua`); the contract test enforces this.
4. Tests in `tests/*_spec.lua` go through the fake host. Run them from the repo root with `.tools\lua\bin\busted.bat` (local Lua 5.4 + busted, gitignored).
5. UI modules (`ReaperControl/ui/*_tab.lua`) only display state and call logic. Messages go in a fixed-height area so controls never shift under the mouse (see `ui/channel_list_tab.lua`).
6. For every new file: add it to `@provides` in `ReaperControl.lua` and to `index.xml`, and bump the version in both.
7. Tick the checklist items that tests verify and add a `## Comments` entry to the ticket. The user checks the UI in REAPER, then the ticket gets `Status: done`.
8. The user commits and pushes. ReaPack installs from `main` on github.com/NitramAdub/ReaperDependentProjectsControl.

## Facts established so far

- Session folder: the user picks `<session>/`; the chunks must be in `<session>/Recording/` and are only ever read. `Overview.rpp`, `ChannelList.txt`, `Songs/` and `Renders/` sit at the top level (`session.lua`).
- `session.open(host, dir)` returns the chunks with `offset_frames` / `offset_seconds` / `length_seconds`, plus `inputs`, `sample_rate`, `bit_depth`, `total_frames` and `paths.{overview, channel_list, songs, renders}`. Ticket 04 places chunks using these offsets.
- WAV headers are parsed in pure Lua (`wav.lua`) through `host.read_file`; this departs from the spec's "host reads WAV format".
- Channel IDs are random 12-hex-digit strings. A copied channel list keeps its IDs. An invalid channel list can be saved, but later steps (extraction) must refuse it.
- The shared UI state is the `app` table in `ui/window.lua` (`app.host`, `app.session`, `app.channels`, ...).
- The overview project is `.rpp` text written by `overview.lua` (session recording track with one item per chunk and relative chunk paths, not sent to the master; then a listening mix of one track per channel receiving its inputs) and opened with `host.open_project`. Creating it needs a saved, valid channel list. It is never overwritten.
- `songs.read(host, session)` returns `{ songs = { number, name, start_seconds, end_seconds, length_seconds }, errors }`. Regions come live from the open overview tab (`host.project_regions`), else from the saved file (`rpp.regions`). Ticket 05 uses these songs and must refuse them while `errors` is not empty.
- `rpp.lua` has `quote`, `number`, `tokenize` and `regions` for reading and writing `.rpp` text; `tests/support/rpp_reader.lua` reads tracks and items back in tests.
- A UI tab can define `on_show(app)`; the window calls it when the tab is brought to the front.
- `song_project.create(host, s, songs_result, number)` extracts one song and writes `Songs/NN - <song>/NN - <song>.rpp` with `media/NN - <channel>.wav`; `song_project.paths(s, song)` gives `{ dir, project, media }`. Tracks store the channel ID as P_EXT `ReaperControl_channel_id` (`song_project.CHANNEL_ID_KEY`).
- `extraction.plan(s, list, song, media_dir)` computes frame-exact segments per chunk and the files; `extraction.run(host, s, plan)` renders through `host.render_channel_files` and then checks every file against the chunks (format, length, sample bytes). Ticket 07 builds on these for all songs and re-runs.
- `session_template.save(host, s, song)` writes `<session>/SessionTemplate.rpp` (`s.paths.session_template`): the song project without `<ITEM>` blocks (`rpp.without_blocks`).
- `channel_list.load_valid(host, file, inputs, why)` is the shared "need a usable channel list" check.
- The fake host's `render_channel_files` really copies the inputs' bytes out of the chunks; `fake_host.new({ render_fault = ... })` simulates a bad render. `wav_bytes.build{ sample = fn }` writes known sample values.
- REAPER render facts (checked by the user): render source "Stems (selected tracks)" is RENDER_SETTINGS 3 (1 = master mix + stems, 0 = master mix; the API docs' "&2 = stems only" alone still rendered the master). A temporary project closes without a save prompt only if it was opened from a file and saved with Main_SaveProject; Main_SaveProjectEx (save a copy) leaves it unsaved. WAV format code 33 (32-bit PCM) passed the automatic check. Ticket 13 (render) reuses this.
- `channel_tracks.fit(text, sample_rate, channels, items_of)` fits project text to the channel list: it matches channel tracks by ID, else by name for unknown IDs (and rewrites the ID), appends missing channels after the last track, keeps unmatched channel tracks, never removes or reorders tracks (sends use track positions), strips `<ITEM>`s, adds `items_of(channel)` lines and sets SAMPLERATE. It returns `text, { appended, by_name, unmatched }`, and `channel_tracks.describe(report)` turns that into a message. Ticket 07 (re-runs, added channels) should build on it.
- `song_project.create(host, s, songs_result, number, { replace, open })` uses `SessionTemplate.rpp` when it exists and returns `project, report` (`report.from_template`). It refuses to replace a project that is open in a tab (`host.is_project_open`). `session_template.adopt(host, s, file)` turns an earlier session's template into this one's.
- Confirmations in the UI are an ImGui modal (`app.songs_confirm`, `confirm_popup` in `ui/songs_tab.lua`). Long multi-step actions chain `later(...)` one step per frame to show progress (`create_next`).
- `song_project.update(host, s, songs_result, number)` brings an existing song project up to date without touching its mix (re-extracts changed channel files, replaces only the song's own items on those tracks, appends tracks for new channels). It returns `project, report` (`report.extracted`, `report.changed`, plus the fit report). What each channel file holds is in `media/extraction.txt` (`extraction.read_record` / `write_record`).
- `channel_tracks.update(text, channels, items_of, is_ours)` edits a song project's text in place; `channel_tracks.media_of(text, channels)` lists the files each channel track plays. Push (ticket 08 onward) should edit project text in the same line-preserving way.
- `<session>/Songs.RPL` (`s.paths.song_list`) is rewritten by `song_project.create` and `update`; it is an SWS project list (opened with the action SWS: Open projects from list, not with File > Open project). `song_project.open_all` opens all song projects in tabs (Songs tab button). `song_project.orphans` lists folders in `Songs/` that match no song.
- `push.lua` (ticket 08): `push.reference(host, s)` / `set_reference(host, s, name)` read and write `<session>/ReferenceSong.txt` (`s.paths.reference_song`, the song project name). `push.projects(host, s, songs_result)` lists existing song projects `{ name, project, song }`; `push.tracks(host, project)` the channel tracks `{ channel_id, name }`. `push.run(host, { source, targets, channel_ids })` saves an open source tab first, refuses open targets, and returns per target `{ project, name, updated, missing, error }`; `push.describe(results)` summarises. Ticket 09 (sends, bus tracks by name, bus/master FX), 10 (volume, FX) and 11 (backup, undo, open targets) extend `push.run`.
- A push edits target text line by line (`channel_tracks.read(text)` returns lines and tracks with `keys = { KEY -> line }`). Pushed lines: NAME, PEAKCOL, VOLPAN fields 2+ (field 1 is volume), PANLAWFLAGS, PANMODE, WIDTH, IPHASE, LAYOUTS, TRACKHEIGHT; a line missing in the source is removed in the target, one missing in the target is inserted in REAPER's line order. "Trim" was dropped from Session Settings (user decision); "layout" = LAYOUTS + TRACKHEIGHT, not SHOWINMIX.
- Real song projects (REAPER 7.86) are written with LF line endings; a default track has `VOLPAN <vol> 0 -1 -1 1` and no LAYOUTS line. Pan modes (checked in REAPER 7.86): `PANMODE 5` = stereo pan, which writes its width on a separate `WIDTH` line; `PANMODE 6` = dual pan, whose left/right pans are VOLPAN fields 4 and 5. Items also have VOLPAN lines (depth 3): never confuse them with the track's.
- ReaImGui gotcha: `ImGui.BeginDisabled(ctx, x)` disables when `x` is nil (the argument defaults to true). Always pass a real boolean.
- Ticket 09: `push.tracks` returns `{ key, name, kind = channel | bus | master, channel_id }`; keys are the channel ID, `bus:<lower name>` (`#n` for repeats) or `push.MASTER`; `push.run` takes `track_keys`, results carry `skipped` messages. Sends are `AUXRECV <sender position> mode vol pan mute mono phase srcch dstch panlaw midi automode name` on the receiver, followed by their envelope blocks (`AUXVOLENV` ...); push rewrites the position and keeps the envelopes. FX chains are copied without envelope blocks; anything that would delete target automation is skipped and reported. Push test helpers: `tests/support/push_projects.lua`. Ticket 10 (volume, channel FX) can reuse `sync_chain` / `block_lines` in push.lua.
- Track structure has one owner: the session template. Push never creates tracks; Extract all songs copies template tracks a song lacks (`channel_tracks.add_missing`), placed after the template track before it, with folder depths fitted and every `AUXRECV` sender renumbered (ticket 09a). Folder depth is `ISBUS <flag> <change>`: `1 1` opens a folder, `2 -n` closes n folders, `0 0` otherwise.
- ReaImGui table rows: a spanning Selectable needs `SelectableFlags_AllowOverlap` for a button in the same row to get clicks.
- REAPER leaves the last folder open when its last child is the project's last track (folder depth never returns to 0). Any track added at the end must close it on the track before (09a fix), or it lands in that folder.
- Ticket 10: `push.run` job also takes `volume`, `channel_fx` (nil | "chain" | "effects") and `effects` (`{ track key -> { effect key } }`); `push.tracks` puts the master first and gives channel tracks `effects = { { key, name } }`. An FX chain entry runs from `BYPASS` to the next `BYPASS` (`read_chain` in push.lua); effect key = renamed name, else the plugin name from the plugin line (VST custom name is token 5, JS token 3, CLAP token 4), `#n` for repeats. Master volume is `MASTER_VOLUME` field 1.
- Ticket 11: `push.run` needs `job.session` and backs up each changed target to `<session>/Backups/Push <date time>/` (`s.paths.backups`; `<song>.rpp` before, `<song>.pushed` after, `push.txt`, `summary.txt`). Open targets are saved, pushed and reloaded (`host.reload_project`). `push.last` / `push.undo` undo the newest push not yet undone; `push.summary(results)` lists changes per song and track. Host: `is_project_dirty`, `reload_project`, `timestamp`; the fake host's `set_tab_text` makes a tab dirty and its clock gives 2026-12-08 120001, 120002, ...
- Ticket 12: `drift.check` is a dry run of a push from the reference song (`push.run{ dry_run = true }`), entries are the push's change labels per song and track; `drift.fix` is `push.run{ settings = { project -> { track key -> { label -> true } } } }`. Drift has its own window tab ("Drift", `ui/drift_tab.lua`); after a fix it sets `app.push.summary` so the Push tab's Last push box shows it.
- Ticket 13: `host.render_project(job)` renders a song project's master mix (settings stored in the project, which is saved; opened in a tab and closed again if it was not open) and measures LUFS-I / true peak with SWS `NF_AnalyzeTakeLoudness` in a scratch project. `render.one` checks the render (24-bit, rate, stereo, exact frames). The report is `Renders/Loudness.txt` (TSV). The fake host's `render_project` writes a silent WAV; `options.loudness[file name]` and `options.project_render_fault` steer it; `push_projects.new_session(texts, options)` passes host options.
