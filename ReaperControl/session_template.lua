-- Session Template: a song project without audio that holds the session's track
-- structure (channel tracks with their channel IDs, bus tracks, folders, order) and
-- settings. It is saved from the song project in which the user built that structure,
-- as <session>/SessionTemplate.rpp. Ticket 06 creates the other song projects from it.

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

return session_template
