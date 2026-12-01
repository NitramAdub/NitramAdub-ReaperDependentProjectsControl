# Design grilling: progress

Status: Round 4 answered on 2026-11-30, and Round 5 asked.

Round 4 answers: Q1 is that pan is **not** grouped with volume. Pan, sends and routing, name, colour and layout, and master FX are always pushed (Session Settings). Volume and track FX are optional (Song Settings). Q2–Q8 accepted as recommended, and Q4 is "exactly the region".
Terms settled so far are in `GLOSSARY.md`.

## Goal (user's own description)

Manage all songs from one live session recorded on a Behringer X32/M32, so every song gets a mix that is consistent with the others:
1. Join the chunks (multi-channel WAV files split by the mixer's file size limit) into one continuous recording.
2. Split that recording into songs.
3. Extract each channel of each song into its own WAV file.
4. Create one REAPER project per song, one track per channel, in the same channel order everywhere.
5. Mix, pushing track settings (or parts of them) between song projects to keep them consistent.
6. Render all songs at the same level for mastering.

## Decisions so far

- It's a REAPER extension on the REAPER computer, not a web remote. It's built as Lua ReaScripts with a ReaImGui window, and REAPER's own renderer does steps 1–3.
- The source is the X32/M32 with an X-LIVE SD card: 8, 16 or 32 inputs, 44.1/48 kHz, 32-bit PCM. Files are named `00000001.WAV`… and split at 4 GB, and `SE_LOG.BIN` holds the Mixer Markers.
- The session recording is virtual: chunks are placed back to back in the overview project and never joined into one file.
- Song regions are set by hand in the overview project. Mixer Markers from `SE_LOG.BIN` are offered as draft regions.
- There's one channel list per session. Stereo channels stay stereo (any two inputs, with left and right named explicitly), giving a 2-channel channel file and a stereo track.
- Channel files keep the source format exactly (no conversion).
- Folder layout: `<Session>/Recording/` (originals, never modified), `Overview.rpp`, the channel list file, `Songs/NN - <name>/NN - <name>.rpp` + `media/`, and `Renders/`.
- Song projects include bus tracks, and a push creates any that are missing.
- A push goes from any song project to any chosen others, usually outward from the reference song.
- Tracks are matched by a hidden channel ID; bus tracks are matched by name.
- The push contents (Q8 in Round 3) were answered "everything except volume and FX, which are selectable". How to read that is still open (Round 4, Q1).
- Rendering is a batch with identical settings: 24-bit WAV at the session sample rate, no normalization, and a report of LUFS and true peak per song that warns above −3 dBTP.

## Round 4 (open, repost on resume)

Q1. **What "except Volume and FX, selectable" means**: every push always copies sends and routing, name, colour and layout, and master track FX; volume and FX are tick-box options per push, and FX can be the whole chain or chosen effects. Unclear: does pan go with volume? Is master track FX optional? Should name and colour always be overwritten?
→ Recommended: yes, with pan grouped with volume, master track FX counted as FX (optional), and name, colour and layout always copied.

Q2. **Editing and reusing the channel list**: edit it in the window, store it as a file in the session folder, and allow starting from a copy of an earlier session's list. Reading names from an X32 scene file comes later.
→ Recommended: yes.

Q3. **Changes after the song projects exist**: running extraction again replaces only the affected channel files and adds missing tracks, never changing mix settings.
→ Recommended: yes.

Q4. **Song edges**: channel files cover exactly the region, with fades done in the song project. No automatic extra seconds.
→ Recommended: yes.

Q5. **Safety net for a push**: back up each target `.rpp` before every push, plus a one-click "undo last push".
→ Recommended: yes.

Q6. **Render range**: from project start to end plus an adjustable tail (2 s by default).
→ Recommended: yes.

Q7. **Dependencies and installation**: require ReaImGui and SWS through ReaPack, and offer the tool as a ReaPack package.
→ Recommended: yes, dropping SWS later if it isn't needed.

Q8. **More than one session**: one session at a time, with pushes only within a session, plus an optional song project template carried over from an earlier session.
→ Recommended: yes.

## Round 5 (open, repost on resume)

Q1. **Consistency check**: a view listing every place where a song project's Session Settings differ from the reference song. → Recommended: yes.
Q2. **Settings not yet assigned to a group**: polarity and trim count as Session Settings; mute and automation are never pushed. → Recommended: yes.
Q3. **Pushing volume**: absolute fader values only, with no relative offsets. → Recommended: absolute only for now.
Q4. **Pushing chosen effects**: the same-named effect in the target is replaced; if there is none, the effect is inserted at the same position. → Recommended: yes.
Q5. **Bus track FX**: counts as a Session Setting, like master FX. → Recommended: yes.
Q6. **Send levels**: part of Session Settings, so a reverb send can't vary per song. → Recommended: yes.

Round 5 answers (2026-11-30): all six accepted as recommended.

## Round 6 (open, repost on resume)

Q1. **Choosing the reference song**: it is set and stored per session, can be changed at any time, and is the default source for pushes and the drift check. → Recommended: yes.
Q2. **Window layout**: one window with a tab per step (Session, Channel List, Songs, Push, Render). → Recommended: yes.
Q3. **ADRs**: record two decisions, Lua ReaScript over a native C++ extension, and a virtual session recording over a joined file. → Recommended: yes, both.

Round 6 answers (2026-11-30): all accepted. ADRs 0001 and 0002 written to `docs/adr/`.

## Status: finished. The user confirmed a shared understanding, and the spec was written to `.scratch/session-to-song-mixes/spec.md` (2026-11-30).

## (Earlier plan)

- Offer ADRs for: Lua ReaScript over a native C++ extension, and a virtual session recording over a joined file.
- Confirm shared understanding before acting on anything.
