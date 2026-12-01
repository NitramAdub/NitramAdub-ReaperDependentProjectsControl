# 06: Song projects from the session template

**What to build:** The tool creates a song project for every song from the session template, so all song projects share its track structure, bus tracks and settings. I can also choose a session template from an earlier session. The template's channel tracks are matched to the channel list by channel ID, or by channel name when the IDs differ (for example when the channel list wasn't copied from that session).

**Blocked by:** 05

**Status:** ready-for-agent

- [ ] One song project per song is created from the session template, named with song number and name
- [ ] All song projects have the same tracks, structure and settings as the session template
- [ ] A session template from an earlier session can be chosen
- [ ] Channel tracks are matched by channel ID, falling back to channel name; unmatched channels are reported
- [ ] Existing song projects are not overwritten without asking
