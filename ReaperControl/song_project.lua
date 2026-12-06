-- Song Project: the REAPER project for one song, in <session>/Songs/NN - <song>/.
--
-- Creating one extracts the song's channel files into its media/ folder, then writes the
-- project: a copy of the session template if the session has one (so every song project
-- shares its tracks, structure and settings), otherwise one track per channel in channel
-- list order. Either way the channel tracks are fitted to the channel list
-- (channel_tracks.lua): each holds its channel file from the project start and stores its
-- channel ID as hidden extended state (P_EXT).

local channel_list = require("ReaperControl.channel_list")
local channel_tracks = require("ReaperControl.channel_tracks")
local extraction = require("ReaperControl.extraction")
local path = require("ReaperControl.path")
local rpp = require("ReaperControl.rpp")

local song_project = {}

-- The P_EXT key holding a track's channel ID.
song_project.CHANNEL_ID_KEY = channel_tracks.CHANNEL_ID_KEY

-- "01 - Opener"
function song_project.name(song)
  return ("%02d - %s"):format(song.number, path.safe_name(song.name))
end

-- { dir, project, media } for `song` of session `s`.
function song_project.paths(s, song)
  local name = song_project.name(song)
  local dir = path.join(s.paths.songs, name)
  return {
    dir = dir,
    project = path.join(dir, name .. ".rpp"),
    media = path.join(dir, extraction.MEDIA_DIR),
  }
end

function song_project.exists(host, s, song)
  return host.read_file(song_project.paths(s, song).project, 0, 0) ~= nil
end

local function item_lines(s, plan, file)
  return {
    "<ITEM",
    "  POSITION 0",
    "  LENGTH " .. rpp.number(plan.frames / s.sample_rate),
    "  LOOP 0",
    "  FADEIN 1 0 0 1 0 0 0",
    "  FADEOUT 1 0 0 1 0 0 0",
    "  NAME " .. rpp.quote(file.name),
    "  <SOURCE WAVE",
    "    FILE " .. rpp.quote(extraction.MEDIA_DIR .. "/" .. file.name),
    "  >",
    ">",
  }
end

-- A project with no tracks, used when the session has no session template yet.
local function empty_project(s)
  return table.concat({
    '<REAPER_PROJECT 0.1 "7.0" 0',
    "  SAMPLERATE " .. s.sample_rate .. " 1 0",
    ">",
  }, "\n") .. "\n"
end

-- The session template's text, a project with no tracks if there is none yet, or nil and
-- an error message.
local function base_text(host, s)
  local text = host.read_file(s.paths.session_template, 0, math.maxinteger)
  if not text then
    return empty_project(s), false
  end
  if not text:match("^%s*<REAPER_PROJECT") then
    return nil, ("%s is not a REAPER project. Save the session template again."):format(s.paths.session_template)
  end
  return text, true
end

-- The checks every action on a song's project starts with. Returns the song, its paths,
-- the channel list and the extraction plan, or nil and an error message.
local function prepare(host, s, songs_result, number)
  if #songs_result.errors > 0 then
    return nil, "Fix the song regions first: " .. table.concat(songs_result.errors, " ")
  end
  local song = songs_result.songs[number]
  if not song then
    return nil, "Choose a song."
  end
  local paths = song_project.paths(s, song)
  local list, list_err = channel_list.load_valid(host, s.paths.channel_list, s.inputs,
    "A song project has one track per channel.")
  if not list then
    return nil, list_err
  end
  local plan, plan_err = extraction.plan(s, list, song, paths.media)
  if not plan then
    return nil, plan_err
  end
  return song, paths, list, plan
end

-- The name of a channel file in the song's media folder that an item plays, or nil if
-- the item plays some other file. REAPER may write the path relative or absolute.
local function own_file(paths, file)
  file = path.normalize(file or "")
  local dir, name = path.dirname(file), path.basename(file)
  if not dir or name == "" then
    return nil
  end
  if dir:lower() == extraction.MEDIA_DIR:lower() or dir:lower() == paths.media:lower() then
    return name
  end
  return nil
end

local function finish(host, s, songs_result)
  song_project.write_list(host, s, songs_result)
end

-- Creates the song project of song number `number` from `songs_result` (as returned by
-- songs.read): extracts its channel files, writes the project and opens it in REAPER.
-- options:
--   replace  replace an existing song project (its mix is lost); refused while it is
--            open in a REAPER tab, which holds its channel files
--   open     open the new project in REAPER (default true)
-- Returns the project path and the fit report (see channel_tracks.fit, plus
-- from_template), or nil and an error message. Refuses while the songs or the saved
-- channel list have errors, and never overwrites an existing song project unless asked.
function song_project.create(host, s, songs_result, number, options)
  options = options or {}
  local song, paths, list, plan = prepare(host, s, songs_result, number)
  if not song then
    return nil, paths
  end
  if song_project.exists(host, s, song) then
    if not options.replace then
      return nil, ("%s already exists. It is never overwritten, because it holds your mix."):format(paths.project)
    end
    if host.is_project_open(paths.project) then
      return nil, ("%s is open in REAPER. Close its tab to replace it."):format(song_project.name(song))
    end
  end
  local base, from_template = base_text(host, s)
  if not base then
    return nil, from_template
  end
  local files = {}
  for _, file in ipairs(plan.files) do
    files[file.channel.id] = file
  end
  local text, report = channel_tracks.fit(base, s.sample_rate, list.channels, function(channel)
    return item_lines(s, plan, files[channel.id])
  end)
  report.from_template = from_template

  host.create_dir(paths.media)
  local extracted, extract_err = extraction.run(host, s, plan)
  if not extracted then
    return nil, extract_err
  end
  local ok, err = host.write_file(paths.project, text)
  if not ok then
    return nil, ("Could not write %s: %s"):format(paths.project, tostring(err))
  end
  extraction.write_record(host, paths.media, plan, plan.files)
  finish(host, s, songs_result)
  if options.open ~= false then
    host.open_project(paths.project)
  end
  return paths.project, report
end

-- Brings an existing song project up to date with the song's region and the channel
-- list, without touching its mix:
--   * a channel file whose song range or inputs changed is extracted again, and the
--     items on its track that play the song's channel files are replaced by one item
--     from the project start (other items stay);
--   * a track of the session template that the project lacks is copied in at its
--     template position (without items, receives or automation; see
--     channel_tracks.add_missing); an added channel track gets its file;
--   * a channel still without a track gets one appended after the last track, with its file;
--   * nothing else in the project changes. A file still right is not rendered again.
-- What each channel file holds is kept in the media folder's extraction record; for a
-- song project made before there was one, the file its track plays is checked against
-- the chunks instead.
-- Returns the project path and a report: the fit report (see channel_tracks.update) plus
-- added (see channel_tracks.add_missing), extracted = { channel, ... } and changed
-- (whether anything changed), or nil and an
-- error message. Refused while changes are needed and the project is open in REAPER.
function song_project.update(host, s, songs_result, number)
  local song, paths, list, plan = prepare(host, s, songs_result, number)
  if not song then
    return nil, paths
  end
  local text = host.read_file(paths.project, 0, math.maxinteger)
  if not text then
    return nil, ("%s has no song project yet."):format(song_project.name(song))
  end
  -- Tracks of the session template that this song project lacks are added first.
  local work, added = text, {}
  local template, from_template = base_text(host, s)
  if not template then
    return nil, from_template
  end
  if from_template then
    work, added = channel_tracks.add_missing(text, template, list.channels)
  end
  local added_channel = {}
  for _, track in ipairs(added) do
    if track.channel then
      added_channel[track.channel.id] = true
    end
  end
  local record = extraction.read_record(host, paths.media)
  local media = channel_tracks.media_of(work, list.channels)

  -- Which files are still right, and which must be extracted (keeping their names).
  local kept, todo, used = {}, {}, {}
  for _, file in ipairs(plan.files) do
    local channel = file.channel
    local current, previous
    if record then
      local entry = record.files[channel.id]
      previous = entry and entry.name
      if previous and extraction.recorded(record, plan, channel, file.inputs)
        and host.read_file(path.join(paths.media, previous), 0, 0) then
        current = previous
      end
    else
      for _, played in ipairs(media[channel.id] or {}) do
        local name = own_file(paths, played)
        if name then
          previous = name
          local candidate = { path = path.join(paths.media, name), name = name, inputs = file.inputs }
          if extraction.verify(host, s, plan, candidate) then
            current = name
          end
          break
        end
      end
    end
    local entry = { channel = channel, inputs = file.inputs, name = current or previous or file.name, previous = previous }
    if current then
      kept[#kept + 1] = entry
      used[current:lower()] = true
    else
      todo[#todo + 1] = entry
    end
  end
  -- A file is only ever replaced by the same channel's file: a new name never takes
  -- one that exists (it may belong to a removed channel whose track is kept).
  local function taken(entry)
    local key = entry.name:lower()
    if used[key] then
      return true
    end
    if entry.previous and entry.previous:lower() == key then
      return false
    end
    return host.read_file(path.join(paths.media, entry.name), 0, 0) ~= nil
  end
  for _, entry in ipairs(todo) do
    local base, n = (entry.name:gsub("%.[Ww][Aa][Vv]$", "")), 1
    while taken(entry) do
      n = n + 1
      entry.name = ("%s (%d).wav"):format(base, n)
    end
    used[entry.name:lower()] = true
    entry.path = path.join(paths.media, entry.name)
  end

  local redo = {}
  for _, entry in ipairs(todo) do
    redo[entry.channel.id] = entry
  end
  local all = {}
  for _, entry in ipairs(kept) do
    all[entry.channel.id] = entry
  end
  for id, entry in pairs(redo) do
    all[id] = entry
  end
  local new_text, report = channel_tracks.update(work, list.channels, function(channel)
    if redo[channel.id] or not media[channel.id] or added_channel[channel.id] then
      return item_lines(s, plan, all[channel.id])
    end
  end, function(file)
    return own_file(paths, file) ~= nil
  end)
  report.added = added
  report.extracted = {}
  for _, entry in ipairs(todo) do
    report.extracted[#report.extracted + 1] = entry.channel
  end
  report.changed = #todo > 0 or new_text ~= text

  if report.changed then
    if host.is_project_open(paths.project) then
      return nil, ("%s is open in REAPER and needs changes. Close its tab, then extract again.")
        :format(song_project.name(song))
    end
    if #todo > 0 then
      host.create_dir(paths.media)
      local sub = { first = plan.first, stop = plan.stop, frames = plan.frames, segments = plan.segments, files = todo }
      local extracted, extract_err = extraction.run(host, s, sub)
      if not extracted then
        return nil, extract_err
      end
    end
    if new_text ~= text then
      local ok, err = host.write_file(paths.project, new_text)
      if not ok then
        return nil, ("Could not write %s: %s"):format(paths.project, tostring(err))
      end
    end
  end
  if report.changed or not record then
    local files = {}
    for _, file in ipairs(plan.files) do
      files[#files + 1] = all[file.channel.id]
    end
    extraction.write_record(host, paths.media, plan, files)
  end
  finish(host, s, songs_result)
  return paths.project, report
end

-- Writes <session>/Songs.RPL, REAPER's project list of every existing song project in
-- song order: opening it in REAPER opens them all in tabs.
function song_project.write_list(host, s, songs_result)
  local lines = {}
  for _, song in ipairs(songs_result.songs) do
    if song_project.exists(host, s, song) then
      lines[#lines + 1] = song_project.paths(s, song).project
    end
  end
  return host.write_file(s.paths.song_list, table.concat(lines, "\n") .. (#lines > 0 and "\n" or ""))
end

-- Opens every existing song project in REAPER, in song order, each in its own tab (an
-- open one is only brought to the front). Returns how many were opened.
function song_project.open_all(host, s, songs_result)
  local count = 0
  for _, song in ipairs(songs_result.songs) do
    if song_project.exists(host, s, song) then
      host.open_project(song_project.paths(s, song).project)
      count = count + 1
    end
  end
  return count
end

-- Folders in Songs/ that belong to no current song (e.g. after a song was renamed or
-- renumbered), sorted.
function song_project.orphans(host, s, songs_result)
  local current = {}
  for _, song in ipairs(songs_result.songs) do
    current[song_project.name(song):lower()] = true
  end
  local orphans = {}
  for _, name in ipairs(host.list_dirs(s.paths.songs)) do
    if not current[name:lower()] then
      orphans[#orphans + 1] = name
    end
  end
  table.sort(orphans)
  return orphans
end

-- Opens the song's existing project in REAPER (or switches to its tab).
function song_project.open(host, s, song)
  if not song_project.exists(host, s, song) then
    return nil, "This song has no song project yet."
  end
  host.open_project(song_project.paths(s, song).project)
  return true
end

return song_project
