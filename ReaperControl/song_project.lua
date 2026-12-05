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
  if #songs_result.errors > 0 then
    return nil, "Fix the song regions first: " .. table.concat(songs_result.errors, " ")
  end
  local song = songs_result.songs[number]
  if not song then
    return nil, "Choose a song."
  end
  local paths = song_project.paths(s, song)
  if song_project.exists(host, s, song) then
    if not options.replace then
      return nil, ("%s already exists. It is never overwritten, because it holds your mix."):format(paths.project)
    end
    if host.is_project_open(paths.project) then
      return nil, ("%s is open in REAPER. Close its tab to replace it."):format(song_project.name(song))
    end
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
  if options.open ~= false then
    host.open_project(paths.project)
  end
  return paths.project, report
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
