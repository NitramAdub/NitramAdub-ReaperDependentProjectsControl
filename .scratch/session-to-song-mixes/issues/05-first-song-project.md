# 05: First song project and track structure

**What to build:** I choose one song, and the tool extracts it: one channel file per channel covering exactly the song's region, in the source format (mono, or 2-channel for stereo channels). It creates that song's song project with one track per channel in channel list order, each track holding its channel file from the project start and storing its channel ID. I then build the track structure by hand in REAPER (folder tracks, bus tracks, track order), and the tool saves this project without its audio as the session template.

**Blocked by:** 03, 04

**Status:** ready-for-agent

- [x] Channel files are written to the song's media folder in the session's sample rate and bit depth, with no conversion
- [x] A stereo channel's file has left and right from the inputs named in the channel list
- [x] Channel file length matches the song's region exactly, including songs that cross a chunk boundary
- [x] The song project has one track per channel in channel list order, each with its channel ID stored on the track
- [x] Saving the session template stores the project's tracks, structure and settings without audio items
- [x] The song project and session template follow the session folder layout

## Comments

**2026-12-04 (agent):** Built `ReaperControl/extraction.lua`, `song_project.lua`, `session_template.lua`, and on the Songs tab a selectable song table with the actions Create song project, Open song project and Save session template. The host interface gained `render_channel_files` and `save_project`. Tests: `tests/song_project_spec.lua`, `tests/session_template_spec.lua`; the whole suite is 107 tests, all passing.
Decisions (user):
- Session template: `<session>/SessionTemplate.rpp`. Channel files: `media/NN - <channel>.wav` (NN = position in the channel list). The song is chosen by selecting its row in the Songs table. Save session template saves the song project's open tab first, so unsaved structure changes count.
- Channel files are rendered by REAPER (ADR-0002), and every file is then checked automatically against the chunks: format (channels, sample rate, bit depth, PCM), exact length in frames, and the sample bytes at 34+ frames (first, last, both sides of every chunk boundary, evenly spread). Any difference is an error naming the file, the input and the time; then no song project is written.
Decisions (agent):
- Region edges are rounded to the nearest frame. A region reaching beyond the session recording is refused. Song and channel names are made safe for file names (characters Windows forbids become `_`, trailing dots and spaces dropped); track names keep the original names.
- Creating a song project refuses while the song regions have errors or the saved channel list is missing or invalid, and never overwrites an existing song project file.
- Each track stores its channel ID as P_EXT `ReaperControl_channel_id` (written as an `<EXT>` block in the .rpp). Items reference `media/...` relative to the project, starting at 0, no fades, no looping. The project sample rate is the session's.
- The session template is the song project's text with every `<ITEM>` block removed; everything else (tracks, folders, FX, sends, master FX, project settings) is kept line for line. Saving again replaces it.
- Real host rendering: a temporary project in a new tab (ignoring the default template): one track holding the chunk segments (no fades, not sent to the master), and one track per channel file receiving its inputs through mono sends into mono destination channels at unity gain, pan law 0 dB. Mono files: the input goes to both channels of its track and is rendered as a mono stem; stereo files: left to 1, right to 2, rendered as 2-channel stems. WAV format code 33 = 32-bit PCM (from the Ultraschall API docs, not verified), no dither, no normalization, no tail. The tab is saved to a scratch file, closed, and the scratch file deleted.
Still open (manual check in REAPER, real session):
- Create a song project for a song that crosses a chunk boundary. If the automatic check reports an error, note the message: the likely causes are the 32-bit PCM format code, or how REAPER downmixes the mono stems (if it sums both channels instead of averaging them, mono files come out 6 dB louder and the check reports "differs from input").
- Check that the song project opens with one track per channel in order, each with its channel file from the start, and that playback sounds right (stereo channels left/right).
- Build a structure (folder, bus track with FX), press Save session template, and check `SessionTemplate.rpp` opens in REAPER with that structure and no items.

**2026-12-04 (user):** Creating the first song project made REAPER ask "File already exists: ...\media\Master.wav".
**2026-12-04 (agent):** The new render tab starts with the master track selected, so it was rendered as a stem too ($track → "Master.wav") in the mono pass and again in the stereo pass. The real host now deselects the master track before each render. Version 0.5.1. Still open: the manual check above; delete the song's folder from the failed attempt first.
