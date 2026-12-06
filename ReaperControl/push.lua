-- Push: copying Session Settings of chosen tracks from one song project (the source,
-- usually the reference song) to other song projects of the session (the targets).
--
-- Tracks are matched by the channel ID stored on each channel track (P_EXT), so renamed
-- or reordered tracks still match. A push never creates or removes tracks: a chosen track
-- that a target lacks is skipped and reported.
--
-- A push edits the target's project text line by line, like re-extraction does: only the
-- lines holding the pushed settings change, every other line stays as it is. Pushed so
-- far (ticket 08), on channel tracks:
--   name      NAME
--   colour    PEAKCOL
--   pan       VOLPAN without its first field (the volume, a Song Setting), PANLAWFLAGS,
--             PANMODE and WIDTH: pan, pan law, pan mode, dual pan (in VOLPAN) and the
--             width of stereo pan mode (WIDTH, written only in that mode)
--   polarity  IPHASE
--   layout    LAYOUTS (theme layouts of track panel and mixer) and TRACKHEIGHT (height,
--             folder compact state)
-- A line the source track lacks (REAPER's default) is removed from the target track.
-- Mute (MUTESOLO), volume and automation (envelope blocks) are never changed.
--
-- The reference song is stored with the session as the name of its song project
-- (NN - <song>) in <session>/ReferenceSong.txt.

local channel_tracks = require("ReaperControl.channel_tracks")
local song_project = require("ReaperControl.song_project")

local push = {}

-- What every push copies, for the user.
push.SETTINGS = "pan, polarity, track name, colour and layout"

-- Lines copied whole from the source track.
local WHOLE_LINES = { "NAME", "PEAKCOL", "PANLAWFLAGS", "PANMODE", "WIDTH", "IPHASE", "LAYOUTS", "TRACKHEIGHT" }

-- The order REAPER writes a track's own lines in. A line the target lacks is inserted
-- after the nearest earlier line of this list that the target has.
local ORDER = {
  "NAME", "PEAKCOL", "BEAT", "AUTOMODE", "PANLAWFLAGS", "PANMODE", "WIDTH", "VOLPAN", "MUTESOLO",
  "IPHASE", "PLAYOFFS", "ISBUS", "BUSCOMP", "SHOWINMIX", "FIXEDLANES", "SEL", "REC", "VU",
  "TRACKHEIGHT", "INQ", "NCHAN", "FX", "TRACKID", "PERF", "LAYOUTS",
}

local function trim(s)
  return (s:match("^%s*(.-)%s*$"))
end

-- Reference song ----------------------------------------------------------------

-- The name of the reference song's project (NN - <song>), or nil if none is set.
function push.reference(host, s)
  local text = host.read_file(s.paths.reference_song, 0, math.maxinteger)
  if not text then
    return nil
  end
  local name = trim(text:match("^[^\r\n]*"))
  return name ~= "" and name or nil
end

-- Makes the song project `name` (NN - <song>) the reference song.
-- Returns true, or nil and an error message.
function push.set_reference(host, s, name)
  local ok, err = host.write_file(s.paths.reference_song, name .. "\n")
  if not ok then
    return nil, ("Could not write %s: %s"):format(s.paths.reference_song, tostring(err))
  end
  return true
end

-- Song projects and their tracks ------------------------------------------------

-- The existing song projects of the session's songs, in song order:
-- { { name = "NN - <song>", project = path, song = song }, ... }
function push.projects(host, s, songs_result)
  local list = {}
  for _, song in ipairs(songs_result.songs) do
    if song_project.exists(host, s, song) then
      list[#list + 1] = { name = song_project.name(song), project = song_project.paths(s, song).project, song = song }
    end
  end
  return list
end

-- The channel tracks of a project's text, in track order, each channel ID once.
local function channel_tracks_of(text)
  local lines, tracks = channel_tracks.read(text)
  local list, by_id = {}, {}
  for _, track in ipairs(tracks) do
    local id = track.channel_id
    if id and not by_id[id] then
      by_id[id] = track
      list[#list + 1] = track
    end
  end
  return lines, list, by_id
end

local function read_project(host, project)
  local text = host.read_file(project, 0, math.maxinteger)
  if not text then
    return nil, ("Could not read %s."):format(project)
  end
  return text
end

-- The channel tracks of song project `project` as last saved, in track order:
-- { { channel_id, name }, ... }, or nil and an error message.
function push.tracks(host, project)
  local text, err = read_project(host, project)
  if not text then
    return nil, err
  end
  local _, list = channel_tracks_of(text)
  local tracks = {}
  for i, track in ipairs(list) do
    tracks[i] = { channel_id = track.channel_id, name = track.name or "" }
  end
  return tracks
end

-- Pushing -----------------------------------------------------------------------

-- The source track's value of each pushed line (trimmed), or false if it lacks the line.
-- VOLPAN is kept apart: the target keeps its own first field (volume).
local function wanted_lines(lines, track)
  local wanted = {}
  for _, key in ipairs(WHOLE_LINES) do
    local n = track.keys[key]
    wanted[key] = n and trim(lines[n]) or false
  end
  local n = track.keys.VOLPAN
  wanted.VOLPAN = n and trim(lines[n]) or false
  return wanted
end

-- The VOLPAN line for a target whose current line is `current` (nil if it has none):
-- the source's pan fields with the target's volume.
local function volpan_line(source_line, current)
  local volume = current and trim(current):match("^VOLPAN%s+(%S+)") or "1"
  return (source_line:gsub("^(VOLPAN%s+)%S+", function(prefix)
    return prefix .. volume
  end))
end

-- Changes target track `track` (of `lines`) to the source's `wanted` lines. Records the
-- edits in `edit` (replace / drop / after, by line number). Returns whether anything
-- changes.
local function edit_track(lines, track, wanted, edit)
  local changed = false
  local own_indent
  for _, n in pairs(track.keys) do
    own_indent = lines[n]:match("^%s*")
    break
  end
  own_indent = own_indent or (track.indent .. "  ")

  local inserts = {}
  for _, key in ipairs(ORDER) do
    local want = wanted[key]
    if want ~= nil then
      local n = track.keys[key]
      if key == "VOLPAN" and want then
        want = volpan_line(want, n and lines[n])
      end
      if n then
        if not want then
          edit.drop[n] = true
          changed = true
        elseif trim(lines[n]) ~= want then
          edit.replace[n] = lines[n]:match("^%s*") .. want
          changed = true
        end
      elseif want then
        inserts[#inserts + 1] = { key = key, line = own_indent .. want }
        changed = true
      end
    end
  end

  for _, insert in ipairs(inserts) do
    -- After the nearest earlier line in REAPER's order, else right after "<TRACK".
    local at = track.first
    for i = #ORDER, 1, -1 do
      if ORDER[i] == insert.key then
        for j = i - 1, 1, -1 do
          local n = track.keys[ORDER[j]]
          if n then
            at = n
            break
          end
        end
        break
      end
    end
    edit.after[at] = edit.after[at] or {}
    local list = edit.after[at]
    list[#list + 1] = insert.line
  end
  return changed
end

local function apply(lines, edit)
  local out = {}
  for n, line in ipairs(lines) do
    if not edit.drop[n] then
      out[#out + 1] = edit.replace[n] or line
    end
    for _, extra in ipairs(edit.after[n] or {}) do
      out[#out + 1] = extra
    end
  end
  return table.concat(out, "\n") .. "\n"
end

-- Pushes one target. Returns { project, name, updated = { track name, ... },
-- missing = { track name, ... }, error = message | nil }.
local function push_target(host, target, source_lines, chosen)
  local result = { project = target.project, name = target.name, updated = {}, missing = {} }
  if host.is_project_open(target.project) then
    -- REAPER keeps an open project in memory: its tab would not show the push, and its
    -- next save would overwrite it. Pushing to open projects comes with ticket 11.
    result.error = "It is open in a REAPER tab, which would not show the push and would undo it when saved."
      .. " Close the tab (saving it is not enough) and push again."
    return result
  end
  local text, err = read_project(host, target.project)
  if not text then
    result.error = err
    return result
  end
  local lines, _, by_id = channel_tracks_of(text)
  local edit = { replace = {}, drop = {}, after = {} }
  for _, source_track in ipairs(chosen) do
    local track = by_id[source_track.channel_id]
    if not track then
      result.missing[#result.missing + 1] = source_track.name or ""
    elseif edit_track(lines, track, wanted_lines(source_lines, source_track), edit) then
      result.updated[#result.updated + 1] = source_track.name or ""
    end
  end
  if #result.updated > 0 then
    local ok, write_err = host.write_file(target.project, apply(lines, edit))
    if not ok then
      result.error = ("Could not write %s: %s"):format(target.project, tostring(write_err))
      result.updated = {}
    end
  end
  return result
end

-- Pushes the Session Settings of the chosen tracks from song project `job.source` to the
-- song projects `job.targets`.
--   job.source      project path of the source song project
--   job.targets     { { name, project }, ... } (from push.projects); the source is skipped
--   job.channel_ids the channel IDs of the source tracks to push
-- If the source is open in REAPER, its tab is saved first, so what is heard is pushed.
-- A target open in REAPER is not changed (reported as its error).
-- Returns { { project, name, updated, missing, error }, ... } in target order, or nil and
-- an error message if the source cannot be read.
function push.run(host, job)
  host.save_project(job.source)
  local text, err = read_project(host, job.source)
  if not text then
    return nil, err
  end
  local source_lines, _, by_id = channel_tracks_of(text)
  local chosen = {}
  for _, id in ipairs(job.channel_ids) do
    if by_id[id] then
      chosen[#chosen + 1] = by_id[id]
    end
  end
  local results = {}
  for _, target in ipairs(job.targets) do
    if target.project ~= job.source then
      results[#results + 1] = push_target(host, target, source_lines, chosen)
    end
  end
  return results
end

-- A short summary of push.run's results for the user.
function push.describe(results)
  local parts = {}
  local updated, current = 0, 0
  for _, r in ipairs(results) do
    if r.error then
      parts[#parts + 1] = ("%s: not pushed. %s"):format(r.name, r.error)
    else
      if #r.updated > 0 then
        updated = updated + 1
      else
        current = current + 1
      end
      if #r.missing > 0 then
        parts[#parts + 1] = ("%s has no track for: %s (skipped)."):format(r.name, table.concat(r.missing, ", "))
      end
    end
  end
  table.insert(parts, 1, ("Updated %d song project(s); %d already matched."):format(updated, current))
  return table.concat(parts, " ")
end

return push
