-- The REAPER host interface: the one seam between ReaperControl's logic and REAPER.
--
-- Logic modules receive a host object and call only the methods listed here.
-- They never touch the global `reaper` table. Two implementations exist:
--   * ReaperControl/host/reaper_host.lua : the real host, a thin wrapper over the REAPER API
--   * tests/support/fake_host.lua        : an in-memory fake used by the busted tests
--
-- The interface grows ticket by ticket (WAV format, projects, regions, track state,
-- rendering, ...). Add the method name here first; the contract test then fails until
-- both implementations provide it.

local interface = {}

interface.methods = {
  -- api_exists(name) -> boolean
  --   Whether a REAPER API function (including extension APIs such as
  --   "ImGui_GetBuiltinPath" or "CF_GetSWSVersion") is available.
  "api_exists",

  -- show_message(title, text)
  --   Shows a blocking message to the user.
  "show_message",

  -- get_stored_value(section, key) -> string | nil
  -- set_stored_value(section, key, value)
  --   Session-level stored values that persist between REAPER sessions.
  "get_stored_value",
  "set_stored_value",

  -- list_files(dir) -> { name, ... }
  -- list_dirs(dir)  -> { name, ... }
  --   Names (not paths) of the files / subfolders directly in `dir`, in no particular
  --   order. Empty if `dir` does not exist.
  "list_files",
  "list_dirs",

  -- read_file(path, offset, length) -> string | nil
  --   Up to `length` bytes of the file starting at byte `offset` (0-based).
  --   Shorter at the end of the file; nil if the file cannot be opened.
  --   `length` may be math.maxinteger to read to the end.
  "read_file",

  -- write_file(path, content) -> true | nil, error message
  --   Creates or replaces the file with `content`.
  "write_file",

  -- create_dir(path)
  --   Creates the folder and any missing parents. Does nothing if it exists.
  "create_dir",

  -- choose_file(title, initial_path, extension) -> path | nil
  --   Lets the user pick an existing file. nil if cancelled.
  "choose_file",

  -- open_project(path)
  --   Shows the project file in REAPER: switches to its tab if it is already open,
  --   otherwise opens it in a new project tab.
  "open_project",

  -- is_project_open(path) -> boolean
  --   Whether the project file is open in any REAPER tab.
  "is_project_open",

  -- project_regions(path) -> { { index, name, start_seconds, end_seconds }, ... } | nil
  --   The regions of the project file as they are in its open REAPER tab, including
  --   unsaved changes. nil if the project is not open in any tab.
  "project_regions",

  -- save_project(path) -> boolean
  --   If the project file is open in a REAPER tab, saves that tab to it and returns true.
  --   Returns false (and does nothing) if it is not open in any tab.
  "save_project",

  -- is_project_dirty(path) -> boolean
  --   Whether the project file is open in a REAPER tab that has unsaved changes.
  --   false if it is not open in any tab.
  "is_project_dirty",

  -- reload_project(path) -> boolean
  --   If the project file is open in a REAPER tab, loads the file into that tab again
  --   (discarding the tab's unsaved changes and its undo history) and returns true. The
  --   tab that was active stays active. Returns false if it is not open in any tab.
  "reload_project",

  -- timestamp() -> string
  --   The current local date and time as "YYYY-MM-DD HHMMSS".
  "timestamp",

  -- render_channel_files(job) -> true | nil, error message
  --   Renders a stretch of the session recording, channel by channel, with REAPER's
  --   renderer (ADR-0002). Each output file is created or replaced. The job:
  --     sample_rate, bit_depth   format of the chunks and of every output file
  --     source_inputs            number of inputs in each chunk
  --     frames                   length of every output file, in frames
  --     segments = { { path, position, offset, frames }, ... }
  --       chunk `path` plays its frames offset .. offset + frames - 1 at output
  --       frames position .. position + frames - 1; together they cover 0 .. frames - 1
  --     files = { { path, inputs = { n } | { left, right } }, ... }
  --       a 1- or 2-channel PCM WAV holding exactly those inputs of the chunks, unchanged
  --   The caller checks the result; the host only has to make REAPER render it.
  "render_channel_files",

  -- render_project(job) -> { lufs_integrated, true_peak } | nil, error message
  --   Renders the master mix of the song project file `job.project` with REAPER's renderer
  --   and measures the written file. The job:
  --     project       the song project file
  --     file          the WAV file to write (replaced if it exists)
  --     sample_rate   its sample rate
  --     bit_depth     its bit depth (PCM)
  --     frames        its length in frames, from the project start
  --   Stereo, no normalization, no dither, no tail beyond `frames`. The render settings
  --   are stored in the project, which is saved: a project open in a tab is saved before
  --   rendering (so its unsaved changes are rendered) and stays open; one not open is
  --   opened in a new tab and closed again. Returns the file's integrated loudness (LUFS)
  --   and true peak (dBTP).
  "render_project",
}

-- Returns the names of interface methods `host` does not implement (empty if complete).
function interface.missing_methods(host)
  local missing = {}
  for _, name in ipairs(interface.methods) do
    if type(host[name]) ~= "function" then
      missing[#missing + 1] = name
    end
  end
  return missing
end

return interface
