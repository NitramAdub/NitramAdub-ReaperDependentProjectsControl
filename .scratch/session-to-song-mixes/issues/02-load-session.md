# 02: Load a session

**What to build:** On the Session tab, I pick a session folder. The tool finds the chunks, orders them by file name, reads each chunk's input count, sample rate and bit depth, and checks that they all match. It shows the session's total length, input count and format. It creates the session's working layout (overview project location, channel list file, Songs and Renders folders) without ever modifying, moving or renaming the chunks. A session folder may contain only chunks, with no `SE_LOG.BIN`.

**Blocked by:** 01

**Status:** ready-for-agent

- [ ] Chunks are found and ordered by file name
- [ ] Format is read from the WAV headers, including chunks with a `JUNK` chunk before `data` (as in the test examples)
- [ ] Chunks with differing input count, sample rate or bit depth produce a clear error
- [ ] Total length and each chunk's offset in the session recording are computed
- [ ] The tab shows length, input count and format
- [ ] Original chunks are only read; tests confirm nothing is written next to or over them
- [ ] Tests use the real trimmed examples in `tests/fixtures/x-live/2026-11-22_Wuerzburg/` (32 inputs, 44.1 kHz, 32-bit)
