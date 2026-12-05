# 06: Song projects from the session template

**What to build:** The tool creates a song project for every song from the session template, so all song projects share its track structure, bus tracks and settings. I can also choose a session template from an earlier session. The template's channel tracks are matched to the channel list by channel ID, or by channel name when the IDs differ (for example when the channel list wasn't copied from that session).

**Blocked by:** 05

**Status:** done

- [x] One song project per song is created from the session template, named with song number and name
- [x] All song projects have the same tracks, structure and settings as the session template
- [x] A session template from an earlier session can be chosen
- [x] Channel tracks are matched by channel ID, falling back to channel name; unmatched channels are reported
- [x] Existing song projects are not overwritten without asking

## Comments

**2026-12-05 (agent):** Built `ReaperControl/channel_tracks.lua` (fits a project's channel tracks to the channel list), `session_template.adopt`, and template support in `song_project.create`. The Songs tab gained the buttons Create all song projects and Use earlier session template.... The host interface gained `is_project_open`. Tests: `tests/song_projects_from_template_spec.lua`; the whole suite is 129 tests, all passing. Version 0.6.0.
Decisions (user):
- Creating from the template also extracts each song's channel files, so every song project is ready to mix. Ticket 07 adds re-runs and appending channels to existing song projects.
- Create all song projects asks first when some song projects already exist: Keep them / Replace them / Cancel. Replacing rewrites the project from the template (its mix is lost) and re-extracts its channel files.
- An earlier session's template becomes this session's `SessionTemplate.rpp` (asking first if one exists), with its channel tracks matched to this channel list. Later steps only use this session's template.
- A channel with no template track gets a track appended after the last track. A template channel track with no channel is kept, without audio. Both are reported. Tracks are never removed, because sends refer to tracks by position.
Decisions (agent):
- Once `SessionTemplate.rpp` exists, every song project is made from it, including one made with the single-song Create song project button. Without a template, song projects are made as in ticket 05.
- A song project is the template text with each channel file's `<ITEM>` added to its matched track and `SAMPLERATE` set to the session's. Everything else is kept line for line, including track names, so a track keeps the name it has in the template.
- Matching: first by channel ID. Then, only for channel tracks whose ID is not in the channel list, by name, ignoring case and surrounding spaces; such a track gets the channel's ID. Tracks without a channel ID are bus tracks and never match, even when named like a channel. If two tracks share an ID (a duplicated track), the first gets the audio and the second is reported.
- A song project open in a REAPER tab is not replaced, because REAPER holds its channel files: the error asks to close its tab. Create all song projects does not open the projects it creates. It makes one project per UI frame, and the note shows "Creating song project N of M".
- Use earlier session template refuses this session's own template, files that are not REAPER projects, and a missing or invalid channel list. Items in the picked file are dropped.
Still open (manual check in REAPER):
- Save the session template from song 01 (with a folder, a bus with FX and a send), then press Create all song projects and choose Keep them. Every other song project should have the same tracks, structure, FX and sends, with its own audio on the channel tracks.
- Press Create all song projects again and choose Replace them with 01 open: 01 should be refused (close its tab), the others replaced.
- Use earlier session template: pick another session's `SessionTemplate.rpp`, check the note about name matches and appended channels, then create a song project and check that the audio sits on the right tracks.

**2026-12-05 (user):** Version 0.6.0 installed through ReaPack; everything works as expected. Ticket done.
