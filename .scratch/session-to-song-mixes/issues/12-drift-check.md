# 12: Drift check

**What to build:** The Push tab offers a drift check: it lists every Session Setting in any song project that differs from the reference song, by song project, track and setting. I can select entries and fix them by pushing the reference song's value. Song Settings are ignored.

**Blocked by:** 09

**Status:** done

- [x] Every Session Setting that differs from the reference song is listed, by song project, track and setting
- [x] Song Settings (volume, channel track FX) never show up as drift
- [x] Selected entries can be fixed by pushing the reference song's value
- [x] An empty result clearly says the session is consistent

## Comments

**2026-12-08 (agent):** New `drift.lua`: `drift.check(host, s, songs_result)` returns `{ reference, source, checked, entries = { { project, song, track_key, track, setting } }, notes }`; `drift.describe(report)`; `drift.fix(host, s, report, entries)`. The check is a dry run of a push from the reference song (all tracks and the master, no Song Settings), so drift and push agree on what a Session Setting is and how tracks match. `push.run` got `dry_run` (nothing saved, written or backed up) and `settings` (push only some settings per target and track; labels as in the push summary); changes carry their track `key`. New window tab "Drift" (`ui/drift_tab.lua`) between Push and Render. Tests: `tests/drift_spec.lua`; 228 tests, all passing. Version 0.12.0.
Decisions (user):
- The drift check has its own top-level tab "Drift" (not inside the Push tab). The reference song is shown there and chosen on the Push tab.
- An entry names the setting only (name, colour, pan, polarity, layout, master send, sends, hardware outputs, FX chain, FX on/off); the values are seen in the song project.
Decisions (agent):
- Song projects are compared as last saved; the check saves nothing. It runs whenever the Drift tab is shown, and on "Check again". Ticks of entries still there are kept; entries start unticked.
- Drift a push cannot fix goes in a separate "Not fixable by a push" area: tracks missing in a song (Extract all songs adds them), FX chains or sends kept because of automation, unreadable song projects.
- "Fix selected" is one push of only the chosen settings, so it is backed up and undone with "Undo last push" on the Push tab, whose Last push box shows it. Open song projects are saved, fixed and reloaded as in ticket 11.
- "pan" covers VOLPAN without volume, pan law, pan mode and width; fixing it fixes all of them.
Still open (manual check in REAPER):
- Drift tab: the reference song is shown; with all song projects pushed from the reference, it says the session is consistent.
- In two song projects change a pan, a colour, a send level and a bus FX, plus a volume and a channel FX; save. The Drift tab lists exactly the four Session Settings per song and track, not volume or channel FX.
- Tick some entries, Fix selected: only those are fixed (open a song to see), the list shrinks to the rest; the Push tab's Last push box shows the fix, and Undo last push brings the drift back.
- Remove a bus track from one song, or automate a bus FX parameter there and change that FX: it shows under "Not fixable by a push".

**2026-12-08 (user, manual check of 0.12.0 in REAPER):** All passed: the Drift tab shows the reference song and says the session is consistent after a full push; changed pan, colour, send level and bus FX are listed per song and track, volume and channel FX are not; Fix selected fixes only the ticked entries, the Push tab's Last push box shows the fix and Undo last push brings the drift back; a missing bus track and an automated bus FX chain show under "Not fixable by a push". Ticket done.
