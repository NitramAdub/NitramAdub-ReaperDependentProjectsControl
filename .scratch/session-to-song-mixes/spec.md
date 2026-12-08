# Spec: From session recording to consistent song mixes

Status: ready-for-agent

## Problem Statement

I record whole live sessions on a Behringer X32/M32 with an X-LIVE SD card. The mixer writes the session as a series of multi-channel WAV chunks, split only because of the card's 4 GB file limit. To mix the session as an album, I have to join the chunks, cut out every song, split each song into one file per channel, and build a REAPER project for every song with the same tracks in the same order. While mixing, I need the songs to sound like one performance: instruments in the same place, the same room, the same routing. Today I'd have to copy those settings between projects by hand, track by track. That's slow and error-prone, and the songs drift apart without my noticing. Finally, all songs must be rendered the same way, with no level changes per song, so mastering gets a consistent set.

## Solution

ReaperControl is a REAPER extension: Lua ReaScripts with one ReaImGui window and a tab for each step of the workflow.

1. **Session**: I pick the X-LIVE session folder. The tool reads its chunks and never modifies them.
2. **Channel List**: I define the channels: name, one input (mono) or two inputs (stereo, left and right named explicitly), and order. I can start from an earlier session's channel list.
3. **Songs**:
   - The tool builds an overview project that places the chunks back to back as the session recording.
   - I mark each song as a region.
   - The tool creates the first song project with one track per channel in channel list order. I build the track structure by hand (folders, bus tracks, order), and the tool saves it as the session template.
   - The tool creates all other song projects from the session template (this session's, or one from an earlier session) and extracts channel files for every song in the source format.
4. **Push**:
   - I choose a reference song and push its settings to other song projects.
   - Session Settings are always pushed. Song Settings (volume, channel track FX) are pushed only when I tick them.
   - Every push can be undone.
   - A drift check shows where any song project's Session Settings differ from the reference song.
5. **Render**: I render all songs in one batch with identical settings and no normalization. A report shows each song's loudness and true peak.

## User Stories

### Session

1. As a mix engineer, I want to pick an X-LIVE session folder, so that the tool knows which session I'm working on.
2. As a mix engineer, I want the tool to find all chunks in the session folder and order them by file name, so that the session recording is in the right order.
3. As a mix engineer, I want the tool to read each chunk's input count, sample rate and bit depth, so that it knows the session's format without me entering it.
4. As a mix engineer, I want a clear error if the chunks of a session differ in input count, sample rate or bit depth, so that I never build song projects from inconsistent audio.
5. As a mix engineer, I want the original chunks never to be modified, moved or renamed, so that my source recording is always safe.
6. As a mix engineer, I want the session's working files (overview project, channel list, song projects, renders) placed in a fixed layout in the session folder, so that every session is organised the same way.
7. As a mix engineer, I want to see the session's total length, input count and format once it's loaded, so that I can check it's the session I expect.

### Channel List

8. As a mix engineer, I want to define a channel list with a name and an input for each mono channel, so that each mixer input I care about becomes a named track.
9. As a mix engineer, I want to define a stereo channel from any two inputs, with left and right named explicitly, so that stereo sources stay stereo in REAPER.
10. As a mix engineer, I want to leave inputs out of the channel list, so that unused inputs don't become tracks.
11. As a mix engineer, I want to set the order of the channels, so that the tracks appear in that order in every song project.
12. As a mix engineer, I want the channel list stored as a file in the session folder, so that it persists and belongs to that session.
13. As a mix engineer, I want to start a channel list from a copy of an earlier session's list, so that I don't re-enter my band's usual input layout every time.
14. As a mix engineer, I want a clear error if a channel refers to an input the session doesn't have, so that I catch mistakes before extraction.
15. As a mix engineer, I want a clear error if one input is used by two channels, so that I don't get duplicate tracks by accident.
16. As a mix engineer, I want every channel to keep a stable identity even if I rename or reorder it, so that pushes still reach the right tracks.

### Overview project and songs

17. As a mix engineer, I want the tool to create an overview project with the chunks placed back to back, so that I can see and hear the whole session recording without a giant joined file.
18. As a mix engineer, I want the session recording to play seamlessly across chunk boundaries, so that a song crossing a boundary isn't damaged.
19. As a mix engineer, I want to mark each song as a region in the overview project, so that I decide exactly where each song starts and ends.
20. As a mix engineer, I want the region's name to become the song's name, so that I name songs in one place.
21. As a mix engineer, I want songs numbered by their position in the session, so that the song projects and renders sort in performance order.
22. As a mix engineer, I want a clear error if two song regions overlap or a region has no name, so that every song is well defined before extraction.

### Extraction and song projects

23. As a mix engineer, I want one channel file per channel per song, covering exactly the song's region, so that each song has only its own audio.
24. As a mix engineer, I want channel files in the source format, without conversion, so that extraction loses nothing.
25. As a mix engineer, I want a stereo channel's file to be a 2-channel WAV with left and right as defined, so that stereo channels stay stereo.
26. As a mix engineer, I want one song project per song, with one track per channel in channel list order, so that every song project has the same layout.
27. As a mix engineer, I want each track to hold exactly its channel file, starting at the project start, so that the song is ready to mix right away.
28. As a mix engineer, I want to build the track structure (folder tracks, bus tracks, track order) by hand in the first song project and save it as the session template, so that I define the structure once.
29. As a mix engineer, I want all other song projects created from the session template, so that every song has the same structure, buses and effect returns from the start.
29a. As a mix engineer, I want to use a session template from an earlier session, with channel tracks matched by channel ID or else by name, so that I can start a new session from a mix I already like.
30. As a mix engineer, I want re-running extraction after moving a region boundary to replace only that song's channel files, so that I can fix song edges late.
31. As a mix engineer, I want re-running extraction after adding a channel to add the missing track to every song project, so that the layout stays the same everywhere.
32. As a mix engineer, I want re-running extraction never to change any mix settings, so that I can re-extract without losing work.
33. As a mix engineer, I want to see progress while extraction runs, so that I know how long a whole session will take.

### Reference song and push

34. As a mix engineer, I want to mark one song project as the reference song, so that I have one place that defines the session's sound.
35. As a mix engineer, I want to change the reference song at any time, so that I can switch if another song turns out to be a better basis.
36. As a mix engineer, I want the reference song stored with the session, so that it's remembered between REAPER sessions.
37. As a mix engineer, I want to push from the reference song by default, but from any song project when I choose, so that I can also spread a change made elsewhere.
38. As a mix engineer, I want to choose which song projects a push goes to, so that I can try a change on a few songs before applying it to all.
39. As a mix engineer, I want to choose which tracks a push includes, so that I can push one track's change without touching the others.
40. As a mix engineer, I want every push to copy pan, so that instruments sit in the same place in every song.
41. As a mix engineer, I want every push to copy polarity, so that microphone corrections are the same in every song.
42. As a mix engineer, I want every push to copy sends and routing, including send levels, so that the buses and the room are fed the same way in every song.
43. As a mix engineer, I want every push to copy track name, colour and layout, so that every song project looks the same.
44. As a mix engineer, I want every push to copy bus track FX and master track FX, so that the shared room of the performance is the same in every song.
45. As a mix engineer, I want to tick whether a push includes volume, so that I can keep song-specific fader levels or deliberately align them.
46. As a mix engineer, I want a volume push to copy the absolute fader value, so that the result is predictable.
47. As a mix engineer, I want to tick whether a push includes channel track FX, so that effects like guitar sounds stay song-specific unless I choose otherwise.
48. As a mix engineer, I want to push a track's whole FX chain, which replaces the target's chain, so that I can align a track completely.
49. As a mix engineer, I want to push only chosen effects, replacing the same-named effect in the target or inserting it at the same position if missing, so that I can share one effect without overwriting the rest of the chain.
50. As a mix engineer, I want mute and automation never to be pushed, so that song-specific decisions are never overwritten.
51. As a mix engineer, I want tracks matched by channel between song projects, so that renamed or reordered tracks still get the right settings.
52. As a mix engineer, I want bus tracks matched by name, so that buses line up between song projects.
53. As a mix engineer, I want a push to skip and report tracks that don't exist in a target, so that a push never changes the track structure, which comes only from the session template.
54. As a mix engineer, I want each target song project backed up before a push, so that nothing is lost if the push was a mistake.
55. As a mix engineer, I want a one-click undo of the last push, so that I can recover quickly.
56. As a mix engineer, I want a summary after each push of what changed in which song projects, so that I know what happened.
57. As a mix engineer, I want a push to work on song projects that are open in REAPER tabs as well as closed ones, so that I don't have to close everything first.

### Drift check

58. As a mix engineer, I want a drift check that lists every Session Setting differing from the reference song, by song project and track, so that I see where songs have drifted apart.
59. As a mix engineer, I want to fix selected drift by pushing the reference song's value, so that I can restore consistency in one step.
60. As a mix engineer, I want the drift check to ignore Song Settings, so that intended differences don't show up as problems.

### Render

61. As a mix engineer, I want to render all song projects in one batch, so that I don't render songs one by one.
62. As a mix engineer, I want every song rendered with identical settings (24-bit WAV at the session sample rate), so that mastering receives a consistent set.
63. As a mix engineer, I want no normalization or per-song level change during rendering, so that the balance between songs stays exactly as I mixed it.
64. As a mix engineer, I want each song rendered from project start to end plus an adjustable tail (2 s by default), so that reverb and delay decay fully.
65. As a mix engineer, I want renders named with the song number and name in the session's Renders folder, so that they sort in performance order.
66. As a mix engineer, I want a render report with each song's integrated loudness (LUFS) and true peak, so that I can compare songs at a glance.
67. As a mix engineer, I want a warning for any song with a true peak above −3 dBTP, so that I keep enough headroom for mastering.
68. As a mix engineer, I want to render only selected songs again, so that I don't re-render the whole session after one fix.

### Installation

69. As a mix engineer, I want to install ReaperControl through ReaPack, so that installing and updating are easy.
70. As a mix engineer, I want a clear message if ReaImGui or SWS is missing, so that I know what to install.

## Implementation Decisions

- **Platform** (ADR-0001): Lua ReaScripts with a ReaImGui window, distributed as a ReaPack package. It depends on ReaImGui and SWS; SWS may be dropped later if REAPER's own API is enough.
- **Session recording** (ADR-0002): the session recording is never a file. The overview project places the chunks back to back on one multi-channel track. Channel files are produced by REAPER's renderer from that timeline, per song region and per channel.
- **One seam: the REAPER host interface.** All logic is plain Lua that never calls REAPER directly. Every interaction with REAPER goes through one host interface. The real host is a thin wrapper over the REAPER API, and an in-memory fake host is used in tests. The host covers:
  - reading a WAV file's format
  - creating, opening and saving projects
  - adding items and regions, and reading regions
  - reading and writing a track's full state
  - creating tracks
  - rendering a time range of chosen channels to a file
  - rendering a project and measuring its loudness and true peak
  - reading and writing session-level stored values
- **Modules above the seam** (deep modules with small interfaces):
  - **Session**: finds and orders chunks, validates that their formats match, and computes the session recording's length and chunk offsets. It owns the session folder layout.
  - **Channel List**: holds the channels with their stable channel IDs, names, inputs (mono, or stereo left and right) and order. It handles loading, saving, copying from another session and validation (unknown input, duplicate input).
  - **Songs**: reads song regions from the overview project, validates them (overlap, missing name), and numbers songs by position.
  - **Extraction**: turns session + channel list + songs into an extraction plan (which channel file to write from which time range and inputs), works out what has to change on re-runs, and fills song projects without touching mix settings. A channel added later gets its track appended at the end.
  - **Session Template**: saves a structured song project without audio as the session template, and creates song projects from it (matching its channel tracks to the channel list by channel ID, or by name when IDs differ).
  - **Push**: given a source song project, target song projects, chosen tracks and the chosen Song Settings, computes and applies the changes. Session Settings are always included. It matches tracks by channel ID and bus tracks by name, never creates or removes tracks, applies the FX chain or chosen-effect rules, and handles backup and undo.
  - **Drift**: compares Session Settings of each song project with the reference song and reports differences by song project, track and setting.
  - **Render**: plans and runs the batch render with fixed settings and the tail, and builds the loudness and true peak report with the −3 dBTP warning.
  - **UI**: the ReaImGui window with tabs Session, Channel List, Songs, Push and Render. It holds no logic of its own.
- **Settings groups** (see GLOSSARY): Session Settings are pan (including width and pan law), polarity, sends and routing including send levels, track name, colour and layout (theme layouts and track height), bus track FX and master track FX. Song Settings are track volume (absolute) and the FX of channel tracks. Mute and automation are never pushed.
- **Track identity**: each channel track stores its channel ID as hidden extended state on the track. Bus tracks are identified by name.
- **Stored per session**: the channel list (as a file in the session folder) and the reference song (`ReferenceSong.txt` in the session folder, holding its song project name).
- **Folder layout**: `Recording/` holds the original chunks and is only ever read. `Overview.rpp`, the channel list file and the session template (`SessionTemplate.rpp`) sit at the top level. Each song gets `Songs/NN - <name>/NN - <name>.rpp` with a `media/` folder for its channel files. `ReferenceSong.txt` at the top level names the reference song. `Songs.RPL` at the top level is a REAPER project list of all song projects in song order. Renders go in `Renders/`. Push backups go in `Backups/Push <date time>/`.
- **Channel files**: same sample rate and bit depth as the chunks, mono or 2-channel by channel type, covering exactly the song's region.
- **Render settings**: 24-bit WAV, session sample rate, no normalization, project start to end plus an adjustable tail (2 s by default).

## Testing Decisions

- Good tests check external behaviour through the host interface: given a session, channel list and song projects in the fake host, an action produces the expected files, tracks and settings. Tests never assert on internal data structures or helper functions.
- Tests run outside REAPER with a standard Lua test runner (busted) against the in-memory fake host.
- Modules under test: Session, Channel List, Songs, Extraction, Push, Drift and Render, each through its public interface. Push and Drift get the most cases: every settings group, ticked and unticked Song Settings, renamed and reordered tracks, missing bus tracks, the chosen-effect replace and insert rules, and backup and undo.
- Test examples: the folder `tests/fixtures/x-live/2026-11-22_Wuerzburg/` holds two real chunks from the user's 2026-11-22 session, trimmed to 3 s each: the end of `00000001.WAV` and the start of `00000002.WAV`. Both are 32 inputs, 44.1 kHz, 32-bit integer PCM. They keep the original header layout: a `fmt ` chunk, a `JUNK` chunk padding the audio data to offset 32768, then `data`. They are used to check WAV format reading, chunk ordering, and seamless playback across the chunk boundary.
- A real session folder may contain only the chunks, with no `SE_LOG.BIN`, so Session must not require one.
- The real host is not unit-tested. It is checked by a short manual run in REAPER on a small real session, covering the whole workflow from session to render.
- Prior art: none yet; this is the first code in the repo.

## Out of Scope

- **Mixer Marker import** from `SE_LOG.BIN`: deferred, because the user's mixer doesn't currently produce that file and there's no real example to build and test against. Song regions are set by hand.
- Recordings made through USB into a computer (non-X-LIVE sources).
- Other mixers than the Behringer X32/M32 with X-LIVE.
- Pushing between song projects of different sessions. Carrying a mix over between sessions happens only through a session template.
- Relative volume pushes (for example "+1 dB on vocals in every song").
- Reading channel names from an X32 scene file.
- Automatic song detection (silence or applause).
- Mastering, and any loudness normalization.
- A native C++ REAPER extension and a web or remote control interface.

## Further Notes

- Vocabulary follows `GLOSSARY.md`, and architectural decisions are in `docs/adr/0001` and `0002`.
- X-LIVE facts (from third-party sources, not official Behringer documentation): 8, 16 or 32 inputs, 44.1 or 48 kHz, 32-bit PCM. Chunks are named `00000001.WAV`, `00000002.WAV`… and split at 4 GB (roughly every 12 minutes at 32 inputs), and play back gaplessly.
- If a `SE_LOG.BIN` becomes available later, Mixer Marker import can be added as a separate feature that only creates draft regions in the overview project.
