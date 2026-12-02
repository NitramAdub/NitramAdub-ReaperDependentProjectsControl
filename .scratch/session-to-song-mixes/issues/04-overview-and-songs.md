# 04: Overview project and songs

**What to build:** The tool creates the overview project, with the chunks placed back to back as the session recording, playing seamlessly across chunk boundaries (ADR-0002). I mark songs as regions by hand. The Songs tab reads the regions as songs, uses each region's name as the song name, numbers songs by position, and reports overlapping or unnamed regions.

**Blocked by:** 02

**Status:** done

- [x] The overview project places every chunk at its offset with no gaps or overlaps
- [x] Playback across a chunk boundary is seamless (checked manually in REAPER with the real session)
- [x] Regions are listed as songs, numbered by position, named after the region
- [x] Overlapping regions and regions without a name produce a clear error
- [x] Re-opening the Songs tab picks up regions changed in the overview project

## Comments

**2026-12-02 (agent):** Built `ReaperControl/overview.lua`, `songs.lua`, `rpp.lua` and `ui/songs_tab.lua`. The host interface gained `open_project` and `project_regions`. Tests: `tests/overview_spec.lua`, `tests/songs_spec.lua`; the whole suite is 68 tests, all passing.
Decisions:
- The overview project is written as `.rpp` text by Lua and then opened in REAPER in a new project tab. It has one track "Session recording" with one channel per input, and one item per chunk at the chunk's offset, with no fades and no looping. The project sample rate is set to the session's, so nothing is resampled. Chunks are referenced relative to the session folder (`Recording/00000001.WAV`), so the session folder can be moved.
- An existing `Overview.rpp` is never overwritten, because it holds the song regions. Once it exists, the tab offers "Open overview project" (switches to its tab if it is already open) and "Refresh songs".
- Regions are read from the overview project's open tab, so unsaved edits count. If it is not open in any tab, they are read from the saved file, and no tab is opened just to read them. The Songs tab re-reads every time it is brought to the front, and on "Refresh songs".
- Songs are sorted by start and numbered 1, 2, 3, ... Region names are trimmed. Errors: a region with no name, and a region starting before an earlier one ends (regions that only touch are fine). Songs are still listed when there are errors; later steps must refuse them.
- Plain markers are ignored.
Still open:
- Manual check in REAPER with the real session: create the overview project, check playback across a chunk boundary is seamless, mark and name regions, check the Songs tab (numbering, errors, refresh after editing regions, unsaved edits, closed overview project).
- ~~Listening: the track has one channel per input, but REAPER sends only channels 1/2 of it to the speakers by default. If that is not enough to find song edges, say so and we can add a listening mix.~~

**2026-12-02 (user):** Song list updates when the tab is shown again and after reopening the window; overlaps are reported correctly. Not OK: song edges can't be heard on inputs 1/2 alone; asked for the listening mix. Chose one track per channel, and to recreate `Overview.rpp` rather than add the mix to an existing one.
**2026-12-02 (agent):** Added the listening mix. The session recording track no longer sends to the master. After it comes one track per channel of the saved channel list, in order and named after the channel, each receiving its input(s) from the session recording track at unity gain: mono centred, stereo as two mono receives panned hard left and right (a single REAPER send can only take neighbouring channel pairs). Inputs left out of the channel list are not heard. Creating the overview project now needs a saved channel list with at least one channel and no errors; otherwise the Songs tab shows why. 77 tests, all passing.
Still open: delete the old `Overview.rpp`, create it again, and check in REAPER that all channels are heard (stereo channels left/right), that playback across a chunk boundary is seamless, and that the project sample rate is the session's.

**2026-12-02 (user):** Recreated the overview project. Chunks play seamlessly, every channel is audible and song edges are easy to find, project sample rate is 44.1 kHz. Ticket done.
