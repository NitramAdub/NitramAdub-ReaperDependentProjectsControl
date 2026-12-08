-- In-memory fake of the REAPER host interface (see ReaperControl/host/interface.lua).
-- Tests set up its state, run logic against it, and inspect what happened.
--
-- Files live in an in-memory folder tree. A file's bytes are either a Lua string or
-- a real file on disk (used for the X-LIVE test examples); either way, nothing on
-- disk is ever written.

local path = require("ReaperControl.path")
local wav = require("ReaperControl.wav")

local fake_host = {}

-- options.apis: list of API function names that "exist" (default: all required ones).
-- options.chosen_files: list of paths that successive choose_file calls return.
-- options.render_fault: see render_channel_files below.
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

  function host.remove_file(file)
    files[path.normalize(file)] = nil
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
      if files[file] and path.dirname(file) == dir then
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

  function host.is_project_open(file)
    return tabs[path.normalize(file)] ~= nil
  end

  -- Test helper: the user closed the project's tab.
  function host.close_tab(file)
    tabs[path.normalize(file)] = nil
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

  -- Test helper: the user edited the open project tab so that saving it writes `text`.
  -- The tab then has unsaved changes.
  function host.set_tab_text(file, text)
    file = path.normalize(file)
    tabs[file] = tabs[file] or { regions = {} }
    tabs[file].text = text
    tabs[file].dirty = true
  end

  function host.is_project_dirty(file)
    local tab = tabs[path.normalize(file)]
    return tab ~= nil and tab.dirty == true
  end

  -- A reloaded tab holds the file as it is now: saving it writes nothing new.
  host.reloaded_projects = {} -- paths reloaded through reload_project, in order

  function host.reload_project(file)
    file = path.normalize(file)
    local tab = tabs[file]
    if not tab then
      return false
    end
    host.reloaded_projects[#host.reloaded_projects + 1] = file
    tab.text, tab.dirty = nil, false
    return true
  end

  -- Each call returns the next second of 2026-12-08 12:00, or options.timestamps in turn.
  local clock = 0
  function host.timestamp()
    clock = clock + 1
    if options.timestamps and options.timestamps[clock] then
      return options.timestamps[clock]
    end
    return ("2026-12-08 12%02d%02d"):format(clock // 60, clock % 60)
  end

  host.saved_projects = {} -- paths saved through save_project, in order

  function host.save_project(file)
    file = path.normalize(file)
    local tab = tabs[file]
    if not tab then
      return false
    end
    host.saved_projects[#host.saved_projects + 1] = file
    tab.dirty = false
    if tab.text then
      host.writes[#host.writes + 1] = { op = "write_file", path = file }
      add_file(file, { content = tab.text })
    end
    return true
  end

  -- Rendering: does what REAPER's renderer should do, by copying the inputs' bytes out
  -- of the chunks. options.render_fault makes it go wrong the way a bad render setting
  -- could, so tests can check that the caller notices:
  --   "float" (32-bit float format), "short" (one frame missing), "silence",
  --   "swap" (left and right swapped), "late" (audio one frame late), "missing" (no file).
  host.render_jobs = {} -- jobs passed to render_channel_files, in order

  local function chunk_layout(chunk_path)
    local fmt = assert(wav.read_format(host, chunk_path))
    return fmt.data_offset, fmt.inputs * fmt.bit_depth // 8
  end

  local function render_file(job, file, fault)
    local bytes = job.bit_depth // 8
    local inputs = file.inputs
    if fault == "swap" and #inputs == 2 then
      inputs = { inputs[2], inputs[1] }
    end
    local parts = {}
    if fault == "late" then
      parts[1] = string.rep("\0", bytes * #inputs)
    end
    for _, segment in ipairs(job.segments) do
      local data_offset, block = chunk_layout(segment.path)
      local data = host.read_file(segment.path, data_offset + segment.offset * block, segment.frames * block)
      for f = 0, segment.frames - 1 do
        for _, input in ipairs(inputs) do
          local at = f * block + (input - 1) * bytes + 1
          parts[#parts + 1] = fault == "silence" and string.rep("\0", bytes) or data:sub(at, at + bytes - 1)
        end
      end
    end
    local frames = job.frames - ((fault == "short") and 1 or 0)
    local data = table.concat(parts):sub(1, frames * bytes * #inputs)
    local channels = #inputs
    local tag = fault == "float" and 3 or 1
    local block_align = channels * bytes
    local fmt = string.pack("<c4 I4 I2 I2 I4 I4 I2 I2", "fmt ", 16, tag, channels, job.sample_rate,
      job.sample_rate * block_align, block_align, job.bit_depth)
    local body = "WAVE" .. fmt .. string.pack("<c4 I4", "data", #data) .. data
    return string.pack("<c4 I4", "RIFF", #body) .. body
  end

  -- Rendering song projects: writes a silent stereo WAV of the job's format and length,
  -- saving an open tab first. options.project_render_fault: "missing" (no file), "short"
  -- (one frame missing), "16bit". options.loudness[file name] = { lufs_integrated,
  -- true_peak } is what the measurement returns (default -16 LUFS, -4 dBTP).
  host.project_renders = {} -- jobs passed to render_project, in order

  function host.render_project(job)
    host.project_renders[#host.project_renders + 1] = job
    if host.is_project_open(job.project) then
      host.save_project(job.project)
    end
    local fault = options.project_render_fault
    if fault ~= "missing" then
      local bits = fault == "16bit" and 16 or job.bit_depth
      local frames = job.frames - (fault == "short" and 1 or 0)
      local block_align = 2 * bits // 8
      local data = string.rep("\0", frames * block_align)
      local fmt = string.pack("<c4 I4 I2 I2 I4 I4 I2 I2", "fmt ", 16, 1, 2, job.sample_rate,
        job.sample_rate * block_align, block_align, bits)
      local body = "WAVE" .. fmt .. string.pack("<c4 I4", "data", #data) .. data
      host.write_file(job.file, string.pack("<c4 I4", "RIFF", #body) .. body)
    end
    local loudness = options.loudness and options.loudness[path.basename(job.file)]
    return loudness or { lufs_integrated = -16, true_peak = -4 }
  end

  function host.render_channel_files(job)
    host.render_jobs[#host.render_jobs + 1] = job
    for _, file in ipairs(job.files) do
      if options.render_fault ~= "missing" then
        local ok, err = host.write_file(file.path, render_file(job, file, options.render_fault))
        if not ok then
          return nil, err
        end
      end
    end
    return true
  end

  return host
end

return fake_host
