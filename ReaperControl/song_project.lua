-- Song Project: the REAPER project for one song, in <session>/Songs/NN - <song>/.
--
-- Creating one extracts the song's channel files into its media/ folder, then writes a
-- project with one track per channel in channel list order. Each track holds its
-- channel file from the project start and stores its channel ID as hidden extended
-- state (P_EXT), so pushes can find it whatever it is renamed to or wherever it moves.

local channel_list = require("ReaperControl.channel_list")
local extraction = require("ReaperControl.extraction")
local path = require("ReaperControl.path")
local rpp = require("ReaperControl.rpp")

local song_project = {}

-- The P_EXT key holding a track's channel ID.
song_project.CHANNEL_ID_KEY = "ReaperControl_channel_id"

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

local function track_lines(s, plan, file)
  return {
    "  <TRACK",
    "    NAME " .. rpp.quote(file.channel.name),
    "    NCHAN 2",
    "    <EXT",
    "      " .. song_project.CHANNEL_ID_KEY .. " " .. rpp.quote(file.channel.id),
    "    >",
    "    <ITEM",
    "      POSITION 0",
    "      LENGTH " .. rpp.number(plan.frames / s.sample_rate),
    "      LOOP 0",
    "      FADEIN 1 0 0 1 0 0 0",
    "      FADEOUT 1 0 0 1 0 0 0",
    "      NAME " .. rpp.quote(file.name),
    "      <SOURCE WAVE",
    "        FILE " .. rpp.quote(extraction.MEDIA_DIR .. "/" .. file.name),
    "      >",
    "    >",
    "  >",
  }
end

local function project_text(s, plan)
  local lines = {
    '<REAPER_PROJECT 0.1 "7.0" 0',
    "  SAMPLERATE " .. s.sample_rate .. " 1 0",
  }
  for _, file in ipairs(plan.files) do
    for _, line in ipairs(track_lines(s, plan, file)) do
      lines[#lines + 1] = line
    end
  end
  lines[#lines + 1] = ">"
  return table.concat(lines, "\n") .. "\n"
end

-- Creates the song project of song number `number` from `songs_result` (as returned by
-- songs.read): extracts its channel files, writes the project and opens it in REAPER.
-- Returns the project path, or nil and an error message. Refuses while the songs or
-- the saved channel list have errors, and never overwrites an existing song project.
function song_project.create(host, s, songs_result, number)
  if #songs_result.errors > 0 then
    return nil, "Fix the song regions first: " .. table.concat(songs_result.errors, " ")
  end
  local song = songs_result.songs[number]
  if not song then
    return nil, "Choose a song."
  end
  local paths = song_project.paths(s, song)
  if song_project.exists(host, s, song) then
    return nil, ("%s already exists. It is never overwritten, because it holds your mix."):format(paths.project)
  end
  local list, list_err = channel_list.load_valid(host, s.paths.channel_list, s.inputs,
    "A song project has one track per channel.")
  if not list then
    return nil, list_err
  end
  local plan, plan_err = extraction.plan(s, list, song, paths.media)
  if not plan then
    return nil, plan_err
  end

  host.create_dir(paths.media)
  local extracted, extract_err = extraction.run(host, s, plan)
  if not extracted then
    return nil, extract_err
  end
  local ok, err = host.write_file(paths.project, project_text(s, plan))
  if not ok then
    return nil, ("Could not write %s: %s"):format(paths.project, tostring(err))
  end
  host.open_project(paths.project)
  return paths.project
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
