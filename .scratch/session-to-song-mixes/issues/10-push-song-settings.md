# 10: Pushing Song Settings

**What to build:** The Push tab gets tick boxes for the Song Settings. Volume copies the absolute fader value. Channel track FX can be pushed as the whole chain, which replaces the target's chain, or as chosen effects: each replaces the same-named effect in the target, or is inserted at the same position if the target has none.

**Blocked by:** 08

**Status:** done

- [x] Volume and FX are not pushed unless ticked
- [x] A volume push copies the absolute fader value
- [x] A whole-chain FX push replaces the target track's chain
- [x] A chosen-effect push replaces the same-named effect, or inserts it at the source position if missing
- [x] FX on bus tracks and the master track are not affected by these options (they are Session Settings, see 09)

## Comments

**2026-12-08 (agent):** `push.run` takes `volume`, `channel_fx` (nil, "chain" or "effects") and `effects` (`{ track key -> { effect key, ... } }`); `push.tracks` lists the master track first (follow-up from 09) and gives channel tracks their `effects` (`{ key, name }` in chain order). The Push tab has an "Also push" row (Volume; Channel track FX: no / whole chain / chosen effects) and a third list "Effects" with the effects of the ticked channel tracks (ticked only in chosen-effects mode). Tests: `tests/push_song_settings_spec.lua`; 209 tests, all passing. Version 0.10.0.
Decisions (user):
- Effects are chosen in a third list "Effects" beside Tracks ("Track: Effect").
- Volume applies to every ticked track: channel tracks, bus tracks and, with "Master track" ticked, the master volume (`MASTER_VOLUME` field 1; the master's pan stays).
Decisions (agent):
- Volume = VOLPAN field 1 (the rest of VOLPAN is pan, always pushed). Volume envelopes are not touched.
- An effect is an FX chain entry from its `BYPASS` line to the next one (plugin block, `FLOATPOS`, `FXID`, its `PARMENV`s, `WAK`). "Same name" = the name REAPER shows: the name it was renamed to, else the plugin's name (`VST: ReaEQ (Cockos)`). Effects with the same name pair in order (`#n` keys).
- A chosen effect is inserted at its position in the source chain (or at the end if the target chain is shorter); several are inserted in source order. A target without a chain gets a new one with the source chain's header lines.
- As in 09: an effect or whole chain with automation in the target stays and is reported; the source's envelopes are never copied. Whole chain also copies the FX on/off switch (`FX`); chosen effects leave it.
- A whole-chain push with a source track without FX removes the target track's chain (it "replaces" it with an empty one).
- Song Settings start unticked whenever the window opens.
Still open (manual check in REAPER):
- Push tab: "Master track" is at the head of the Tracks list; the "Also push" row and the Effects list are there; Effects are greyed out unless "chosen effects" is selected.
- Nothing ticked: change a channel track's volume and FX in the reference song, push: the targets keep their volume and channel FX.
- Volume: tick Volume, push: channel, bus and master faders in the targets match the source exactly.
- Whole chain: push a channel track's chain to songs with a different chain: the targets' chains are replaced (also the FX on/off button).
- Chosen effects: tick one effect that the target also has (same name, different settings) and one it lacks: the first is replaced in place, the second inserted at its source position, the rest of the target chain stays. Also try a renamed effect.
- Automate an FX parameter on a channel track in one target, push that effect (or the whole chain): it stays and the summary says so.
- Bus and master FX still follow the Session Settings rules whichever option is chosen.

**2026-12-08 (user, manual check of 0.10.0 in REAPER):** All passed: Master track at the head of the Tracks list, the Also push row and the Effects list (greyed out unless chosen effects); nothing ticked keeps volume and channel FX; Volume matches channel, bus and master faders with pan unchanged; whole chain replaces the chain and its on/off switch; chosen effects replace in place or insert at the source position, also renamed ones; automated channel FX are kept and reported; bus and master FX are pushed as before. Ticket done.
