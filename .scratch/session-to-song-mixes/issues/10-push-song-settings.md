# 10: Pushing Song Settings

**What to build:** The Push tab gets tick boxes for the Song Settings. Volume copies the absolute fader value. Channel track FX can be pushed as the whole chain, which replaces the target's chain, or as chosen effects: each replaces the same-named effect in the target, or is inserted at the same position if the target has none.

**Blocked by:** 08

**Status:** ready-for-agent

- [ ] Volume and FX are not pushed unless ticked
- [ ] A volume push copies the absolute fader value
- [ ] A whole-chain FX push replaces the target track's chain
- [ ] A chosen-effect push replaces the same-named effect, or inserts it at the source position if missing
- [ ] FX on bus tracks and the master track are not affected by these options (they are Session Settings, see 09)
