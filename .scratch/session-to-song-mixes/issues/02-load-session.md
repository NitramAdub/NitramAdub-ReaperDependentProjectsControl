# 02: Load a session

**What to build:** On the Session tab, I pick a session folder. The tool finds the chunks, orders them by file name, reads each chunk's input count, sample rate and bit depth, and checks that they all match. It shows the session's total length, input count and format. It creates the session's working layout (overview project location, channel list file, Songs and Renders folders) without ever modifying, moving or renaming the chunks. A session folder may contain only chunks, with no `SE_LOG.BIN`.

**Blocked by:** 01

**Status:** done

- [x] Chunks are found and ordered by file name
- [x] Format is read from the WAV headers, including chunks with a `JUNK` chunk before `data` (as in the test examples)
- [x] Chunks with differing input count, sample rate or bit depth produce a clear error
- [x] Total length and each chunk's offset in the session recording are computed
- [x] The tab shows length, input count and format
- [x] Original chunks are only read; tests confirm nothing is written next to or over them
- [x] Tests use the real trimmed examples in `tests/fixtures/x-live/2026-11-22_Wuerzburg/` (32 inputs, 44.1 kHz, 32-bit)

## Comments

**2026-12-01 (agent):** Built `ReaperControl/session.lua`, `wav.lua`, `path.lua`, `format.lua` and `ui/session_tab.lua`. The host interface gained `list_files`, `list_dirs`, `read_file`, `create_dir` and `choose_file`. Tests: `tests/session_spec.lua` and `format_spec.lua`; the whole suite is 27 tests, all passing.
Decisions (user, 2026-12-01):
- You pick the session folder, and the chunks must be in `<session>/Recording/`. Chunks sitting directly in the picked folder give an error saying to move them into Recording/.
- The folder is chosen by typing or pasting a path, or with Browse..., where you pick any chunk with REAPER's file dialog. No js_ReaScriptAPI.
Deviation from spec: the host reads bytes (`read_file`) and WAV header parsing is pure Lua (`wav.lua`), so it is tested against the real example chunks. The spec had a host method for "reading a WAV file's format".
The channel list file name `ChannelList.txt` is provisional; ticket 03 may change it.
Version bumped to 0.2.0 (`ReaperControl.lua` header and `index.xml`).
Still open: check the Session tab manually in REAPER.

**2026-12-01 (user):** Loaded a full real recording folder via Browse...; the Session tab showed the expected length, format and chunks. Ticket done.
