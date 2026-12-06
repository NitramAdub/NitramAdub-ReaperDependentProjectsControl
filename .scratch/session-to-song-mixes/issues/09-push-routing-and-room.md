# 09: Pushing routing and the room

**What to build:** Every push now also copies the remaining Session Settings: sends and routing including send levels, bus track FX and master track FX. Bus tracks are matched by name.

**Blocked by:** 08

**Status:** done

- [x] Sends, routing and send levels are copied, pointing to the matching tracks in the target
- [x] Bus track FX and master track FX are copied
- [x] Bus tracks are matched by name; missing ones are skipped and reported
- [x] These settings are always included, with no option to untick them

## Comments

**2026-12-06 (agent):** Extended `push.lua`: bus tracks (no channel ID) are matched by name (`bus:<name>`, `#n` for repeated names), the master track is `push.MASTER`. `push.tracks` now lists channel tracks, bus tracks and the master track (`{ key, name, kind, channel_id }`); `push.run` takes `track_keys`; results have `skipped` messages. The Tracks list on the Push tab shows bus tracks ("(bus)") and Master track. Tests: `tests/push_routing_spec.lua` (helpers in `tests/support/push_projects.lua`, now also used by `push_spec.lua`); 177 tests, all passing. Tried on copies of two real Würzburg song projects (all tracks and master): only the expected lines changed. Version 0.9.0.
Decisions (user):
- A ticked track pushes its own outputs: its sends to other tracks (level, pan, mute, mode, channels), its master / parent send (`MAINSEND`) and its hardware outputs (`HWOUT`). A bus's receives come with the tracks that send to it.
- Master FX are pushed through a "Master track" entry in the Tracks list (ticked by default).
- Where a push would delete the target's automation (an FX chain with parameter envelopes, a send or hardware output with envelopes that the source does not have), that part stays as it is and the summary names it.
- Send mute is copied with the send.
Decisions (agent):
- REAPER stores a send as `AUXRECV <sending track position> ...` on the receiving track. A pushed send keeps all its fields except the position, which becomes the matching track's position in the target. A track's sends to one receiver are paired in order; extra ones are added after the receiver's last send (and its envelopes), missing ones removed. A send's envelope blocks (`AUXVOLENV` ...) stay with its line, so changing a send's level keeps its automation.
- Bus FX: the bus track's `<FXCHAIN>` block and `FX` switch; master: `<MASTERFXLIST>` and `MASTER_FX`. A chain is copied without the source's envelope blocks (`PARMENV` ...), so automation is never pushed. A chain that differs only in automation counts as equal. Channel track FX are not touched (ticket 10).
- Bus tracks also get the basic Session Settings of ticket 08 (pan, polarity, colour, layout).
- Sends to a track the target lacks are skipped and reported; folder structure (`ISBUS`) is never pushed.
Still open (manual check in REAPER):
- Push tab: the Tracks list shows the bus tracks marked "(bus)" and "Master track".
- In the reference song, add sends from two channel tracks to a reverb bus (different levels, one pre-fader, one muted), a hardware output on one track, an FX on a bus track and on the master. Push to closed songs, open one: the sends arrive on the right tracks (check in the routing window that the source track names are right, also when the track order differs), with level, pan, mute and mode; bus and master FX are there; channel track FX are as before.
- Automate a send level and a bus FX parameter in a target, then push a different level and FX: the send gets the new level but keeps its envelope; the automated FX chain stays and the summary says so.
- Untick Master track and change the master FX in the source: the targets' master FX stay.
- Push to a song without one of the buses: the summary names the bus and the sends to it.

**2026-12-06 (user):** A new bus made only in the reference song is missing in the targets, so its sends are skipped (as specified). Decision: Extract all songs will add missing template tracks (new ticket 09a); Push stays settings-only. For the checks here, the bus is added by hand (empty track, same name) to the target songs.

**2026-12-06 (user, manual check of 0.9.0 in REAPER):** All passed: track list with "(bus)" and Master track; sends arrive on the right bus from the right tracks with level, pan, mute and mode; hardware output, master send, bus FX and master FX arrive, channel FX unchanged; automated send keeps its envelope with the new level, automated bus FX chain kept and reported; unticked Master track keeps the targets' master FX; a missing bus and its sends are reported. Ticket done.
Hint for later (user): "Master track" should be at the head of the Tracks list, not at the end.
