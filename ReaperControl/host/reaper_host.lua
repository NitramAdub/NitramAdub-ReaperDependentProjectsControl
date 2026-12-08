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

  function host.is_project_open(file)
    return find_open_project(file) ~= nil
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

  function host.save_project(file)
    local proj = find_open_project(file)
    if not proj then
      return false
    end
    api.Main_SaveProject(proj, false)
    return true
  end

  function host.is_project_dirty(file)
    local proj = find_open_project(file)
    return proj ~= nil and api.IsProjectDirty(proj) ~= 0
  end

  function host.reload_project(file)
    local proj = find_open_project(file)
    if not proj then
      return false
    end
    local active = api.EnumProjects(-1)
    api.SelectProjectInstance(proj)
    api.Main_openProject("noprompt:" .. file) -- loads into the current (this) tab
    if active and active ~= proj then
      api.SelectProjectInstance(active)
    end
    return true
  end

  function host.timestamp()
    return os.date("%Y-%m-%d %H%M%S")
  end

  -- Rendering channel files -----------------------------------------------------
  --
  -- A temporary project in its own tab: one track holding the chunks (not sent to the
  -- master), and one track per output file receiving the file's inputs through mono
  -- sends into mono destination channels, at unity gain. Those tracks are rendered as
  -- stems: mono files from tracks carrying the input on both channels, 2-channel files
  -- from tracks carrying left on 1 and right on 2. No dither, no normalization, no tail.

  local WAV_BITS = { [16] = 16, [24] = 24, [32] = 33 } -- 32 = 32-bit float, 33 = 32-bit PCM

  local function wav_format(bit_depth)
    local code = WAV_BITS[bit_depth]
    if not code then
      return nil
    end
    return "evaw" .. string.char(code, 0, 0)
  end

  local function base64(data)
    local chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    local out = {}
    for i = 1, #data, 3 do
      local a, b, c = data:byte(i, i + 2)
      local n = (a << 16) | ((b or 0) << 8) | (c or 0)
      out[#out + 1] = chars:sub((n >> 18) + 1, (n >> 18) + 1)
        .. chars:sub(((n >> 12) & 63) + 1, ((n >> 12) & 63) + 1)
        .. (b and chars:sub(((n >> 6) & 63) + 1, ((n >> 6) & 63) + 1) or "=")
        .. (c and chars:sub((n & 63) + 1, (n & 63) + 1) or "=")
    end
    return table.concat(out)
  end

  local function split_path(file)
    local dir, name = file:match("^(.*)[/\\]([^/\\]+)$")
    return dir, name:gsub("%.[Ww][Aa][Vv]$", "")
  end

  local function add_source_track(proj, job)
    api.InsertTrackAtIndex(0, false)
    local track = api.GetTrack(proj, 0)
    api.SetMediaTrackInfo_Value(track, "I_NCHAN", job.source_inputs + job.source_inputs % 2)
    api.SetMediaTrackInfo_Value(track, "B_MAINSEND", 0)
    local rate = job.sample_rate
    for _, segment in ipairs(job.segments) do
      local item = api.AddMediaItemToTrack(track)
      local take = api.AddTakeToMediaItem(item)
      api.SetMediaItemTake_Source(take, api.PCM_Source_CreateFromFile(segment.path))
      api.SetMediaItemInfo_Value(item, "D_POSITION", segment.position / rate)
      api.SetMediaItemInfo_Value(item, "D_LENGTH", segment.frames / rate)
      api.SetMediaItemInfo_Value(item, "B_LOOPSRC", 0)
      api.SetMediaItemInfo_Value(item, "D_FADEINLEN", 0)
      api.SetMediaItemInfo_Value(item, "D_FADEOUTLEN", 0)
      api.SetMediaItemInfo_Value(item, "D_FADEINLEN_AUTO", 0)
      api.SetMediaItemInfo_Value(item, "D_FADEOUTLEN_AUTO", 0)
      api.SetMediaItemTakeInfo_Value(take, "D_STARTOFFS", segment.offset / rate)
    end
    return track
  end

  local function add_file_track(proj, source, file)
    local index = api.CountTracks(proj)
    api.InsertTrackAtIndex(index, false)
    local track = api.GetTrack(proj, index)
    local _, name = split_path(file.path)
    api.GetSetMediaTrackInfo_String(track, "P_NAME", name, true)
    api.SetMediaTrackInfo_Value(track, "I_NCHAN", 2)
    api.SetMediaTrackInfo_Value(track, "D_VOL", 1)
    api.SetMediaTrackInfo_Value(track, "D_PAN", 0)
    api.SetMediaTrackInfo_Value(track, "D_PANLAW", 1) -- 0 dB: no change at centre
    -- Mono file: the input on both channels. Stereo file: left on 1, right on 2.
    local routes = #file.inputs == 1 and { { file.inputs[1], 0 }, { file.inputs[1], 1 } }
      or { { file.inputs[1], 0 }, { file.inputs[2], 1 } }
    for _, route in ipairs(routes) do
      local send = api.CreateTrackSend(source, track)
      api.SetTrackSendInfo_Value(source, 0, send, "I_SRCCHAN", 1024 + route[1] - 1) -- mono source
      api.SetTrackSendInfo_Value(source, 0, send, "I_DSTCHAN", 1024 + route[2]) -- mono destination
      api.SetTrackSendInfo_Value(source, 0, send, "D_VOL", 1)
      api.SetTrackSendInfo_Value(source, 0, send, "D_PAN", 0)
      api.SetTrackSendInfo_Value(source, 0, send, "I_SENDMODE", 0)
    end
    return track
  end

  local function render_stems(proj, job, dir, tracks, channels)
    for i = 0, api.CountTracks(proj) - 1 do
      api.SetTrackSelected(api.GetTrack(proj, i), false)
    end
    for _, track in ipairs(tracks) do
      api.SetTrackSelected(track, true)
    end
    api.GetSetProjectInfo_String(proj, "RENDER_FILE", dir, true)
    api.GetSetProjectInfo_String(proj, "RENDER_PATTERN", "$track", true)
    api.GetSetProjectInfo_String(proj, "RENDER_FORMAT", base64(wav_format(job.bit_depth)), true)
    -- Source "Stems (selected tracks)" is stored as 3 (checked in REAPER; 1 is "Master mix +
    -- stems", and 2 also rendered the master although the API docs call it "stems only").
    api.GetSetProjectInfo(proj, "RENDER_SETTINGS", 3, true)
    api.GetSetProjectInfo(proj, "RENDER_CHANNELS", channels, true)
    api.GetSetProjectInfo(proj, "RENDER_SRATE", job.sample_rate, true)
    api.GetSetProjectInfo(proj, "RENDER_BOUNDSFLAG", 0, true) -- custom time range
    api.GetSetProjectInfo(proj, "RENDER_STARTPOS", 0, true)
    -- A quarter frame more, so neither rounding nor truncation loses the last frame.
    api.GetSetProjectInfo(proj, "RENDER_ENDPOS", (job.frames + 0.25) / job.sample_rate, true)
    api.GetSetProjectInfo(proj, "RENDER_TAILFLAG", 0, true)
    api.GetSetProjectInfo(proj, "RENDER_DITHER", 0, true)
    api.GetSetProjectInfo(proj, "RENDER_NORMALIZE", 0, true)
    api.GetSetProjectInfo(proj, "RENDER_ADDTOPROJ", 0, true)
    api.Main_OnCommand(42230, 0) -- File: Render project, using the most recent render settings, auto-close render dialog
  end

  function host.render_channel_files(job)
    if not wav_format(job.bit_depth) then
      return nil, ("REAPER cannot write %d-bit PCM WAV files"):format(job.bit_depth)
    end
    local by_dir = {} -- dir -> { mono = { file, ... }, stereo = { file, ... } }
    local dirs = {}
    for _, file in ipairs(job.files) do
      local dir = split_path(file.path)
      if not by_dir[dir] then
        by_dir[dir] = { mono = {}, stereo = {} }
        dirs[#dirs + 1] = dir
      end
      local kind = #file.inputs == 1 and "mono" or "stereo"
      table.insert(by_dir[dir][kind], file)
      os.remove(file.path) -- REAPER would otherwise ask or rename
    end

    -- The render project lives in a scratch file from the start, so it can be saved
    -- without a file dialog and its tab closed without REAPER asking about changes.
    local scratch = dirs[1] .. "/ReaperControl render.rpp"
    local f = io.open(scratch, "wb")
    if not f then
      return nil, "cannot write " .. scratch
    end
    f:write('<REAPER_PROJECT 0.1 "7.0" 0\n>\n')
    f:close()

    local previous = api.EnumProjects(-1)
    api.Main_OnCommand(41929, 0) -- File: New project tab (ignore default template)
    api.Main_openProject("noprompt:" .. scratch)
    local proj = api.EnumProjects(-1)
    api.GetSetProjectInfo(proj, "PROJECT_SRATE", job.sample_rate, true)
    api.GetSetProjectInfo(proj, "PROJECT_SRATE_USE", 1, true)
    local source = add_source_track(proj, job)

    for _, dir in ipairs(dirs) do
      for _, kind in ipairs({ "mono", "stereo" }) do
        local files = by_dir[dir][kind]
        if #files > 0 then
          local tracks = {}
          for _, file in ipairs(files) do
            tracks[#tracks + 1] = add_file_track(proj, source, file)
          end
          render_stems(proj, job, dir, tracks, kind == "mono" and 1 or 2)
        end
      end
    end

    api.Main_SaveProject(proj, false) -- to the scratch file, no dialog
    api.Main_OnCommand(40860, 0) -- File: Close current project tab
    os.remove(scratch)
    os.remove(scratch .. "-bak") -- in case REAPER keeps backups when saving over a file
    if previous then
      api.SelectProjectInstance(previous)
    end

    -- If REAPER wrote other files than asked for, say what it wrote.
    for _, file in ipairs(job.files) do
      local f = io.open(file.path, "rb")
      if not f then
        local dir = split_path(file.path)
        local found = enumerate(api.EnumerateFiles, dir)
        table.sort(found)
        return nil, ("it did not write %s. The folder holds: %s"):format(
          file.path, #found > 0 and table.concat(found, ", ") or "nothing")
      end
      f:close()
    end
    return true
  end

  -- Rendering song projects ---------------------------------------------------------

  -- Integrated loudness and true peak of a WAV file, measured by SWS in a temporary
  -- project (opened from a scratch file so it closes without asking about changes).
  local function measure(file)
    local dir = split_path(file)
    local scratch = dir .. "/ReaperControl measure.rpp"
    local f = io.open(scratch, "wb")
    if not f then
      return nil, "cannot write " .. scratch
    end
    f:write('<REAPER_PROJECT 0.1 "7.0" 0\n>\n')
    f:close()
    local previous = api.EnumProjects(-1)
    api.Main_OnCommand(41929, 0) -- File: New project tab (ignore default template)
    api.Main_openProject("noprompt:" .. scratch)
    local proj = api.EnumProjects(-1)
    api.InsertTrackAtIndex(0, false)
    local track = api.GetTrack(proj, 0)
    local item = api.AddMediaItemToTrack(track)
    local take = api.AddTakeToMediaItem(item)
    local source = api.PCM_Source_CreateFromFile(file)
    api.SetMediaItemTake_Source(take, source)
    local length = api.GetMediaSourceLength(source)
    api.SetMediaItemInfo_Value(item, "D_POSITION", 0)
    api.SetMediaItemInfo_Value(item, "D_LENGTH", length)
    api.UpdateItemInProject(item)
    local ok, lufs, _, true_peak = api.NF_AnalyzeTakeLoudness(take, true)
    api.Main_SaveProject(proj, false)
    api.Main_OnCommand(40860, 0) -- File: Close current project tab
    os.remove(scratch)
    os.remove(scratch .. "-bak")
    if previous then
      api.SelectProjectInstance(previous)
    end
    if not ok then
      return nil, "SWS could not measure its loudness"
    end
    return { lufs_integrated = lufs, true_peak = true_peak }
  end

  function host.render_project(job)
    if not wav_format(job.bit_depth) then
      return nil, ("REAPER cannot write %d-bit PCM WAV files"):format(job.bit_depth)
    end
    if not api.NF_AnalyzeTakeLoudness then
      return nil, "SWS is needed to measure loudness (NF_AnalyzeTakeLoudness is missing)"
    end
    local previous = api.EnumProjects(-1)
    local proj = find_open_project(job.project)
    local opened = false
    if proj then
      api.Main_SaveProject(proj, false) -- what is heard is rendered
      api.SelectProjectInstance(proj) -- actions work on the active project
    else
      api.Main_OnCommand(40859, 0) -- File: New project tab
      api.Main_openProject("noprompt:" .. job.project)
      proj = api.EnumProjects(-1)
      opened = true
    end
    local dir, name = split_path(job.file)
    os.remove(job.file) -- REAPER would otherwise ask or rename
    api.GetSetProjectInfo_String(proj, "RENDER_FILE", dir, true)
    api.GetSetProjectInfo_String(proj, "RENDER_PATTERN", name, true)
    api.GetSetProjectInfo_String(proj, "RENDER_FORMAT", base64(wav_format(job.bit_depth)), true)
    api.GetSetProjectInfo(proj, "RENDER_SETTINGS", 0, true) -- master mix
    api.GetSetProjectInfo(proj, "RENDER_CHANNELS", 2, true)
    api.GetSetProjectInfo(proj, "RENDER_SRATE", job.sample_rate, true)
    api.GetSetProjectInfo(proj, "RENDER_BOUNDSFLAG", 0, true) -- custom time range
    api.GetSetProjectInfo(proj, "RENDER_STARTPOS", 0, true)
    -- A quarter frame more, so neither rounding nor truncation loses the last frame.
    api.GetSetProjectInfo(proj, "RENDER_ENDPOS", (job.frames + 0.25) / job.sample_rate, true)
    api.GetSetProjectInfo(proj, "RENDER_TAILFLAG", 0, true)
    api.GetSetProjectInfo(proj, "RENDER_DITHER", 0, true)
    api.GetSetProjectInfo(proj, "RENDER_NORMALIZE", 0, true)
    api.GetSetProjectInfo(proj, "RENDER_ADDTOPROJ", 0, true)
    api.Main_OnCommand(42230, 0) -- File: Render project, using the most recent render settings, auto-close render dialog
    api.Main_SaveProject(proj, false) -- the render settings stay with the song project
    if opened then
      api.Main_OnCommand(40860, 0) -- File: Close current project tab
    end
    if previous and previous ~= proj then
      api.SelectProjectInstance(previous)
    end
    local f = io.open(job.file, "rb")
    if not f then
      return nil, ("it did not write %s"):format(job.file)
    end
    f:close()
    return measure(job.file)
  end

  return host
end

return reaper_host
