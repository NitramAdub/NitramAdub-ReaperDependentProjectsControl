-- In-memory fake of the REAPER host interface (see ReaperControl/host/interface.lua).
-- Tests set up its state, run logic against it, and inspect what happened.
--
-- Files live in an in-memory folder tree. A file's bytes are either a Lua string or
-- a real file on disk (used for the X-LIVE test examples); either way, nothing on
-- disk is ever written.

local path = require("ReaperControl.path")

local fake_host = {}

-- options.apis: list of API function names that "exist" (default: all required ones).
-- options.chosen_files: list of paths that successive choose_file calls return.
function fake_host.new(options)
  options = options or {}

  local apis = {}
  for _, name in ipairs(options.apis or { "ImGui_GetBuiltinPath", "CF_GetSWSVersion" }) do
    apis[name] = true
  end

  local stored = {}
  local files = {} -- path -> { content = string } | { disk_path = string }
  local file_order = {}
  local dirs = {} -- path -> true
  local dir_order = {}
  local chosen_files = options.chosen_files or {}

  local host = {
    -- Messages shown to the user, in order: { title = ..., text = ... }.
    messages = {},
    -- Every change made through the host, in order: { op = "create_dir", path = ... }.
    writes = {},
  }

  local function add_dir(dir)
    dir = path.normalize(dir)
    if dirs[dir] then
      return
    end
    local parent = path.dirname(dir)
    if parent and parent ~= "" then
      add_dir(parent)
    end
    dirs[dir] = true
    dir_order[#dir_order + 1] = dir
  end

  local function add_file(file, entry)
    file = path.normalize(file)
    add_dir(path.dirname(file))
    if not files[file] then
      file_order[#file_order + 1] = file
    end
    files[file] = entry
  end

  -- Test setup (not part of the host interface) -------------------------------

  function host.add_file(file, content)
    add_file(file, { content = content or "" })
  end

  function host.add_disk_file(file, disk_path)
    add_file(file, { disk_path = disk_path })
  end

  function host.add_dir(dir)
    add_dir(dir)
  end

  function host.has_dir(dir)
    return dirs[path.normalize(dir)] == true
  end

  -- Host interface -------------------------------------------------------------

  function host.api_exists(name)
    return apis[name] == true
  end

  function host.show_message(title, text)
    host.messages[#host.messages + 1] = { title = title, text = text }
  end

  function host.get_stored_value(section, key)
    return stored[section] and stored[section][key]
  end

  function host.set_stored_value(section, key, value)
    stored[section] = stored[section] or {}
    stored[section][key] = value
  end

  function host.list_files(dir)
    dir = path.normalize(dir)
    local names = {}
    for _, file in ipairs(file_order) do
      if path.dirname(file) == dir then
        names[#names + 1] = path.basename(file)
      end
    end
    return names
  end

  function host.list_dirs(dir)
    dir = path.normalize(dir)
    local names = {}
    for _, d in ipairs(dir_order) do
      if path.dirname(d) == dir then
        names[#names + 1] = path.basename(d)
      end
    end
    return names
  end

  function host.read_file(file, offset, length)
    local entry = files[path.normalize(file)]
    if not entry then
      return nil
    end
    if entry.content then
      return entry.content:sub(offset + 1, offset + math.min(length, #entry.content))
    end
    local f = assert(io.open(entry.disk_path, "rb"))
    local size = f:seek("end")
    length = math.min(length, math.max(0, size - offset))
    f:seek("set", offset)
    local data = length > 0 and f:read(length) or ""
    f:close()
    return data
  end

  -- Test helper: the current content of an in-memory file, or nil.
  function host.file_content(file)
    local entry = files[path.normalize(file)]
    return entry and entry.content
  end

  function host.write_file(file, content)
    file = path.normalize(file)
    if not dirs[path.dirname(file)] then
      return nil, "folder does not exist: " .. path.dirname(file)
    end
    host.writes[#host.writes + 1] = { op = "write_file", path = file }
    add_file(file, { content = content })
    return true
  end

  function host.create_dir(dir)
    host.writes[#host.writes + 1] = { op = "create_dir", path = path.normalize(dir) }
    add_dir(dir)
  end

  function host.choose_file()
    return table.remove(chosen_files, 1)
  end

  -- Project tabs: path -> { regions = {...} }. A tab opened through open_project has no
  -- regions until the test sets them with set_tab_regions (as if the user drew them).
  local tabs = {}
  host.opened_projects = {} -- paths passed to open_project, in order

  function host.set_tab_regions(file, regions)
    tabs[path.normalize(file)] = { regions = regions }
  end

  function host.open_project(file)
    file = path.normalize(file)
    host.opened_projects[#host.opened_projects + 1] = file
    tabs[file] = tabs[file] or { regions = {} }
  end

  function host.project_regions(file)
    local tab = tabs[path.normalize(file)]
    if not tab then
      return nil
    end
    local copy = {}
    for i, r in ipairs(tab.regions) do
      copy[i] = { index = r.index, name = r.name, start_seconds = r.start_seconds, end_seconds = r.end_seconds }
    end
    return copy
  end

  return host
end

return fake_host
