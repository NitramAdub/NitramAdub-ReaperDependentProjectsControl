-- Session Template: a song project without audio that holds the session's track
-- structure (channel tracks with their channel IDs, bus tracks, folders, order) and
-- settings. It is saved from the song project in which the user built that structure,
-- as <session>/SessionTemplate.rpp, or adopted from an earlier session's template.
-- song_project.create makes every song project from it.

local channel_list = require("ReaperControl.channel_list")
local channel_tracks = require("ReaperControl.channel_tracks")
local path = require("ReaperControl.path")
local rpp = require("ReaperControl.rpp")
local song_project = require("ReaperControl.song_project")

local session_template = {}

function session_template.exists(host, s)
  return host.read_file(s.paths.session_template, 0, 0) ~= nil
end

-- Saves the song project of `song` as the session template, without its audio items.
-- If the song project is open in REAPER, its tab is saved first, so unsaved changes to
-- the structure count. An existing session template is replaced.
-- Returns true, or nil and an error message.
function session_template.save(host, s, song)
  if not song_project.exists(host, s, song) then
    return nil, "This song has no song project yet. Create it first and build the track structure in it."
  end
  local project = song_project.paths(s, song).project
  host.save_project(project)
  local text = host.read_file(project, 0, math.maxinteger)
  if not text then
    return nil, ("Could not read %s."):format(project)
  end
  local ok, err = host.write_file(s.paths.session_template, rpp.without_blocks(text, "ITEM"))
  if not ok then
    return nil, ("Could not write %s: %s"):format(s.paths.session_template, tostring(err))
  end
  return true
end

-- Makes the session template `file` of an earlier session this session's template: its
-- channel tracks are matched to this session's channel list (by channel ID, else by
-- name, which then updates the track's channel ID), channels without a track get one
-- appended, and the project gets this session's sample rate. An existing session
-- template is replaced (the caller asks first).
-- Returns the fit report (see channel_tracks.fit), or nil and an error message.
function session_template.adopt(host, s, file)
  if path.normalize(file):lower() == path.normalize(s.paths.session_template):lower() then
    return nil, "That is this session's own session template. Pick the SessionTemplate.rpp of an earlier session."
  end
  local list, list_err = channel_list.load_valid(host, s.paths.channel_list, s.inputs,
    "The template's channel tracks are matched to the channel list.")
  if not list then
    return nil, list_err
  end
  local text = host.read_file(file, 0, math.maxinteger)
  if not text then
    return nil, ("Could not read %s."):format(file)
  end
  if not text:match("^%s*<REAPER_PROJECT") then
    return nil, ("%s is not a REAPER project."):format(file)
  end
  local fitted, report = channel_tracks.fit(text, s.sample_rate, list.channels)
  local ok, err = host.write_file(s.paths.session_template, fitted)
  if not ok then
    return nil, ("Could not write %s: %s"):format(s.paths.session_template, tostring(err))
  end
  return report
end

return session_template
