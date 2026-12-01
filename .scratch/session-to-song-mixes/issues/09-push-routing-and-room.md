# 09: Pushing routing and the room

**What to build:** Every push now also copies the remaining Session Settings: sends and routing including send levels, bus track FX and master track FX. Bus tracks are matched by name.

**Blocked by:** 08

**Status:** ready-for-agent

- [ ] Sends, routing and send levels are copied, pointing to the matching tracks in the target
- [ ] Bus track FX and master track FX are copied
- [ ] Bus tracks are matched by name; missing ones are skipped and reported
- [ ] These settings are always included, with no option to untick them
