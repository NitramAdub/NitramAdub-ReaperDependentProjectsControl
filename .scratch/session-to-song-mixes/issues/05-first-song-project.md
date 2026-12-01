# 05: First song project and track structure

**What to build:** I choose one song, and the tool extracts it: one channel file per channel covering exactly the song's region, in the source format (mono, or 2-channel for stereo channels). It creates that song's song project with one track per channel in channel list order, each track holding its channel file from the project start and storing its channel ID. I then build the track structure by hand in REAPER (folder tracks, bus tracks, track order), and the tool saves this project without its audio as the session template.

**Blocked by:** 03, 04

**Status:** ready-for-agent

- [ ] Channel files are written to the song's media folder in the session's sample rate and bit depth, with no conversion
- [ ] A stereo channel's file has left and right from the inputs named in the channel list
- [ ] Channel file length matches the song's region exactly, including songs that cross a chunk boundary
- [ ] The song project has one track per channel in channel list order, each with its channel ID stored on the track
- [ ] Saving the session template stores the project's tracks, structure and settings without audio items
- [ ] The song project and session template follow the session folder layout
