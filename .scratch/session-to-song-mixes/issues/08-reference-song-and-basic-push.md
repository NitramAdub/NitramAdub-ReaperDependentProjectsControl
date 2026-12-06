# 08: Reference song and pushing the basic Session Settings

**What to build:** On the Push tab, I mark one song project as the reference song; it is stored with the session and can be changed at any time. I choose a source (the reference song by default), target song projects and tracks, and push. This ticket covers the basic Session Settings: pan, polarity, track name, colour and layout. Tracks are matched by channel ID. A push never creates or removes tracks; tracks missing in a target are skipped and reported.

**Blocked by:** 06

**Status:** done

- [x] The reference song can be set and changed, and is remembered for the session
- [x] Source, targets and tracks can be chosen; the source defaults to the reference song
- [x] Pan, polarity, name, colour and layout are copied to matched tracks
- [x] Tracks are matched by channel ID, so renamed or reordered tracks still match
- [x] Mute and automation are never changed
- [x] Tracks missing in a target are skipped and reported

## Comments

**2026-12-06 (agent):** Built `push.lua` (`reference` / `set_reference`, `projects`, `tracks`, `run`, `describe`) and the Push tab (`ui/push_tab.lua`): reference song and source pickers, tick lists of target song projects and tracks (All / None), Push with a confirmation. `channel_tracks.read(text)` gives push the lines of each track. Tests: `tests/push_spec.lua`; the whole suite is 163 tests, all passing. Also tried on copies of two real Würzburg song projects: only the pushed lines changed. Version 0.8.0.
Decisions (user):
- Trim is dropped: a REAPER track has no static trim, only the Trim Volume envelope, which is automation. Removed from this ticket, the spec and the glossary.
- Layout means the theme layouts (`LAYOUTS`) and the track height (`TRACKHEIGHT`, which also holds the folder compact state). Visibility in mixer and track panel (`SHOWINMIX`) stays per song.
- The reference song is stored in `<session>/ReferenceSong.txt` as its song project name (`NN - <song>`), so it moves with the session folder.
- If the source is open in REAPER, its tab is saved before the push, so what you hear is pushed.
Decisions (agent):
- A push edits the target's project text line by line: `NAME`, `PEAKCOL`, `VOLPAN` without its first field (volume stays the target's), `PANLAWFLAGS`, `PANMODE`, `IPHASE`, `LAYOUTS`, `TRACKHEIGHT`. A line the source track lacks (REAPER's default) is removed from the target; a line the target lacks is inserted where REAPER writes it. Every other line stays, so mute, volume, FX, sends and envelopes never change.
- Only channel tracks are offered and matched (by channel ID, no name fallback); bus tracks come with ticket 09.
- A target open in a REAPER tab is not changed; the summary says "close its tab". Pushing to open projects is ticket 11. There is no backup or undo yet (ticket 11), which the confirmation says.
- Targets default to all song projects except the source, tracks to all channel tracks; unticked ones stay unticked while the window is open. When the reference song changes, a source that was the reference follows it.
- A target that already matches is not written.
Still open (manual check in REAPER):
- Push tab: set the reference song, close and reopen ReaperControl: it is still set (and `ReferenceSong.txt` exists).
- In the reference song, change pan, polarity, name, colour, track height and the track layout (Track > Layout) of a few tracks, plus a volume, a mute and an FX. Push to a few closed song projects with some tracks unticked. Open them: only the ticked tracks got pan, polarity, name, colour, height and layout; volume, mute, FX and automation are as before.
- Width and pan mode: set a track to stereo pan with width < 100 % and another to dual pan, push, and check the targets. If they did not arrive, save the source and tell me, so I can check which lines REAPER writes for them.
- Leave one target open in a tab: it is reported as not pushed, and its file is unchanged.
- Remove a track from one song project (or push from a song made before a channel was added): the summary names the skipped track.
**2026-12-06 (user):** Check 2: a single track cannot be unticked in the Tracks list.
**2026-12-06 (agent):** Fixed: ReaImGui's `BeginDisabled(ctx, nil)` disables (the argument defaults to true), and track entries had no `disabled` value, so every track tick box was disabled. Now a real boolean is passed. Version 0.8.1. All manual checks are still open.
**2026-12-06 (user):** Checked in REAPER, version 0.8.1. Passed: reference song remembered and followed by the source; basic push (only ticked tracks and the pushed settings changed; volume, mute, FX and automation stayed); open source saved first and open target reported and left unchanged; missing track skipped and reported; pushing again changes nothing. Failed partly: everything arrived except the width in Stereo pan mode. The "close its tab" message is irritating: isn't saving the target enough?
**2026-12-06 (agent):** REAPER writes the width of stereo pan mode (`PANMODE 5`) on a separate `WIDTH` line (seen in `01 - Ich  bin Josef.rpp`); dual pan (`PANMODE 6`) keeps its values in VOLPAN. Push now copies `WIDTH` too (test added; 164 tests, all passing). Saving an open target is not enough: REAPER keeps the open project in memory, so its tab would not show the push and its next save would undo it. The message now says so. Pushing to open projects is ticket 11. Version 0.8.2.
Still open: check 3 again with 0.8.2 (stereo pan width arrives in the targets).
**2026-12-06 (user):** Check 3 passed with 0.8.2: the width of stereo pan mode arrives in the targets. All manual checks passed.
**2026-12-06 (agent):** Ticket done.
