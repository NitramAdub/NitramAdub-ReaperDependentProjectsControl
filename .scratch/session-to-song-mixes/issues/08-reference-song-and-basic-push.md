# 08: Reference song and pushing the basic Session Settings

**What to build:** On the Push tab, I mark one song project as the reference song; it is stored with the session and can be changed at any time. I choose a source (the reference song by default), target song projects and tracks, and push. This ticket covers the basic Session Settings: pan, polarity, trim, track name, colour and layout. Tracks are matched by channel ID. A push never creates or removes tracks; tracks missing in a target are skipped and reported.

**Blocked by:** 06

**Status:** ready-for-agent

- [ ] The reference song can be set and changed, and is remembered for the session
- [ ] Source, targets and tracks can be chosen; the source defaults to the reference song
- [ ] Pan, polarity, trim, name, colour and layout are copied to matched tracks
- [ ] Tracks are matched by channel ID, so renamed or reordered tracks still match
- [ ] Mute and automation are never changed
- [ ] Tracks missing in a target are skipped and reported
