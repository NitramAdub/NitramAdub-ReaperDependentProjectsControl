-- @description ReaperControl: from X32/M32 X-LIVE session recording to consistent song mixes
-- @author ReaperControl
-- @version 0.13.0
-- @provides
--   [nomain] ReaperControl/channel_list.lua
--   [nomain] ReaperControl/channel_tracks.lua
--   [nomain] ReaperControl/dependencies.lua
--   [nomain] ReaperControl/drift.lua
--   [nomain] ReaperControl/extraction.lua
--   [nomain] ReaperControl/format.lua
--   [nomain] ReaperControl/overview.lua
--   [nomain] ReaperControl/path.lua
--   [nomain] ReaperControl/push.lua
--   [nomain] ReaperControl/render.lua
--   [nomain] ReaperControl/rpp.lua
--   [nomain] ReaperControl/session.lua
--   [nomain] ReaperControl/session_template.lua
--   [nomain] ReaperControl/song_project.lua
--   [nomain] ReaperControl/songs.lua
--   [nomain] ReaperControl/wav.lua
--   [nomain] ReaperControl/host/interface.lua
--   [nomain] ReaperControl/host/reaper_host.lua
--   [nomain] ReaperControl/ui/channel_list_tab.lua
--   [nomain] ReaperControl/ui/drift_tab.lua
--   [nomain] ReaperControl/ui/push_tab.lua
--   [nomain] ReaperControl/ui/render_tab.lua
--   [nomain] ReaperControl/ui/session_tab.lua
--   [nomain] ReaperControl/ui/songs_tab.lua
--   [nomain] ReaperControl/ui/window.lua
-- @about
--   Turns a multi-channel live recording from a Behringer X32/M32 (X-LIVE card)
--   into one REAPER project per song and keeps those song mixes consistent.
--   Requires ReaImGui (0.9 or newer) and SWS.

local script_dir = debug.getinfo(1, "S").source:match("^@?(.*[\\/])") or ""
package.path = script_dir .. "?.lua;" .. package.path

local reaper_host = require("ReaperControl.host.reaper_host")
local dependencies = require("ReaperControl.dependencies")

local host = reaper_host.new(reaper)

if dependencies.ensure(host) then
  require("ReaperControl.ui.window").run(host)
end
