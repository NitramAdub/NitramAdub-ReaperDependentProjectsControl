# 03: Channel List

**What to build:** On the Channel List tab, I create and edit the session's channel list: each channel has a name and either one input (mono) or two inputs (stereo, left and right named explicitly, any two inputs). I can reorder channels and leave inputs out. Each channel has a stable channel ID that survives renaming and reordering. The list is saved as a file in the session folder, and I can start a new list from a copy of an earlier session's list.

**Blocked by:** 02

**Status:** done

- [x] Mono and stereo channels can be added, edited, removed and reordered
- [x] Each channel keeps a stable channel ID across renames and reorders
- [x] The list is saved to and loaded from a file in the session folder
- [x] A list can be started from a copy of another session's channel list
- [x] A channel using an input the session doesn't have produces a clear error
- [x] An input used by two channels produces a clear error

## Comments

**2026-12-01 (agent):** Built `ReaperControl/channel_list.lua` and `ui/channel_list_tab.lua`. The host interface gained `write_file`. Tests: `tests/channel_list_spec.lua`; the whole suite is 48 tests, all passing.
Decisions:
- Channel IDs are random 12-hex-digit strings, not counters, so channels from unrelated sessions never share an ID. Ticket 06 relies on this: it matches template tracks by ID, falling back to name. Copying a list from an earlier session keeps its IDs; channels added afterwards get new ones.
- The file is `<session>/ChannelList.txt`: tab-separated text, one channel per line in order (`mono <id> <name> <input>` / `stereo <id> <name> <left> <right>`), with a `version 1` line.
- Validation (unknown input, input used twice, stereo with the same input on both sides, empty name) is shown live in the tab. Saving is allowed while there are errors, so work in progress isn't lost; later steps such as extraction must refuse an invalid list.
- Edits are kept in memory until Save. Revert reloads the saved file. Copying from an earlier session replaces the edited list but writes nothing until Save.
Still open: check the tab manually in REAPER (add, edit, reorder, remove, save and reload, copy).

**2026-12-01 (user):** Manual check in REAPER passed. Found a problem: a validation error appearing pushed the table down, so the next click on a + button hit the row above.
**2026-12-01 (agent):** Fixed. Notes, errors and "Inputs left out" now sit in a fixed-height area of four lines that scrolls if there are more, so the table never moves.

**2026-12-01 (user):** Layout fix confirmed. Ticket done.
