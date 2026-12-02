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

  -- project_regions(path) -> { { index, name, start_seconds, end_seconds }, ... } | nil
  --   The regions of the project file as they are in its open REAPER tab, including
  --   unsaved changes. nil if the project is not open in any tab.
  "project_regions",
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
