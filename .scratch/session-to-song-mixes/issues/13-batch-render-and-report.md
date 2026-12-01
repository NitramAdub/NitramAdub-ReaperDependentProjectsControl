# 13: Batch render and report

**What to build:** On the Render tab, I render all songs, or selected songs, in one batch with identical settings: 24-bit WAV at the session sample rate, no normalization, from project start to end plus an adjustable tail (2 s by default). Renders are named with song number and name in the session's Renders folder. A report shows each song's integrated loudness (LUFS) and true peak, with a warning for any song above −3 dBTP.

**Blocked by:** 07

**Status:** ready-for-agent

- [ ] All or selected songs render in one batch with the fixed settings
- [ ] No normalization or level change is applied
- [ ] The tail length is adjustable, 2 s by default
- [ ] Renders are named "NN - <name>" in the Renders folder
- [ ] The report lists LUFS and true peak per song, with a warning above −3 dBTP
