-- The real host: a thin wrapper over the REAPER API. No logic lives here.
-- This is not unit-tested; it is checked by a manual run in REAPER.

local reaper_host = {}

local EXT_STATE_PREFIX = "ReaperControl."

-- `api` is REAPER's `reaper` table. It is passed in rather than read from the
-- global so the module can be loaded outside REAPER (the contract test does that).
function reaper_host.new(api)
  local host = {}

  function host.api_exists(name)
    return api.APIExists(name)
  end

  function host.show_message(title, text)
    api.ShowMessageBox(text, title, 0)
  end

  function host.get_stored_value(section, key)
    local full_section = EXT_STATE_PREFIX .. section
    if not api.HasExtState(full_section, key) then
      return nil
    end
    return api.GetExtState(full_section, key)
  end

  function host.set_stored_value(section, key, value)
    api.SetExtState(EXT_STATE_PREFIX .. section, key, value, true)
  end

  -- REAPER caches folder listings; index -1 forces a rescan first.
  local function enumerate(fn, dir)
    local names = {}
    fn(dir, -1)
    local i = 0
    while true do
      local name = fn(dir, i)
      if not name then
        break
      end
      names[#names + 1] = name
      i = i + 1
    end
    return names
  end

  function host.list_files(dir)
    return enumerate(api.EnumerateFiles, dir)
  end

  function host.list_dirs(dir)
    return enumerate(api.EnumerateSubdirectories, dir)
  end

  function host.read_file(path, offset, length)
    local f = io.open(path, "rb")
    if not f then
      return nil
    end
    -- f:read(n) allocates n bytes up front, so never ask for more than is there.
    local size = f:seek("end")
    length = math.min(length, math.max(0, size - offset))
    f:seek("set", offset)
    local data = length > 0 and f:read(length) or ""
    f:close()
    return data
  end

  function host.write_file(path, content)
    local f, err = io.open(path, "wb")
    if not f then
      return nil, err
    end
    local ok, write_err = f:write(content)
    f:close()
    if not ok then
      return nil, write_err
    end
    return true
  end

  function host.create_dir(path)
    api.RecursiveCreateDirectory(path, 0)
  end

  function host.choose_file(title, initial_path, extension)
    local ok, file = api.GetUserFileNameForRead(initial_path or "", title, extension or "")
    if ok then
      return file
    end
    return nil
  end

  local function same_file(a, b)
    return a:gsub("\\", "/"):lower() == b:gsub("\\", "/"):lower()
  end

  -- The open project tab showing `file`, or nil.
  local function find_open_project(file)
    local i = 0
    while true do
      local proj, proj_file = api.EnumProjects(i)
      if not proj then
        return nil
      end
      if proj_file and proj_file ~= "" and same_file(proj_file, file) then
        return proj
      end
      i = i + 1
    end
  end

  function host.open_project(file)
    local proj = find_open_project(file)
    if proj then
      api.SelectProjectInstance(proj)
      return
    end
    api.Main_OnCommand(40859, 0) -- File: New project tab
    api.Main_openProject(file)
  end

  function host.project_regions(file)
    local proj = find_open_project(file)
    if not proj then
      return nil
    end
    local regions = {}
    local i = 0
    while true do
      local found, is_region, pos, region_end, name, index = api.EnumProjectMarkers2(proj, i)
      if found == 0 then
        break
      end
      if is_region then
        regions[#regions + 1] = { index = index, name = name, start_seconds = pos, end_seconds = region_end }
      end
      i = i + 1
    end
    return regions
  end

  return host
end

return reaper_host
