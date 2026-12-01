# 03: Channel List

**What to build:** On the Channel List tab, I create and edit the session's channel list: each channel has a name and either one input (mono) or two inputs (stereo, left and right named explicitly, any two inputs). I can reorder channels and leave inputs out. Each channel has a stable channel ID that survives renaming and reordering. The list is saved as a file in the session folder, and I can start a new list from a copy of an earlier session's list.

**Blocked by:** 02

**Status:** ready-for-agent

- [ ] Mono and stereo channels can be added, edited, removed and reordered
- [ ] Each channel keeps a stable channel ID across renames and reorders
- [ ] The list is saved to and loaded from a file in the session folder
- [ ] A list can be started from a copy of another session's channel list
- [ ] A channel using an input the session doesn't have produces a clear error
- [ ] An input used by two channels produces a clear error
