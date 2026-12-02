-- Overview Project: the REAPER project holding the whole session recording (ADR-0002).
-- One track with as many channels as the session has inputs; the chunks are placed back
-- to back on it at their offsets, so the session recording plays without gaps.
--
-- That track is not sent to the master (it would only play inputs 1/2). Instead a
-- listening mix follows it: one track per channel of the saved channel list, in order,
-- receiving the channel's input(s) from the session recording track. Mono channels are
-- centred; stereo channels get their left and right input panned hard left and right.
--
-- The project file is written as text and then opened in REAPER. It refers to the chunks
-- relative to the session folder, so the session folder can be moved. An existing
-- overview project is never overwritten: it holds the song regions.

local path = require("ReaperControl.path")
local rpp = require("ReaperControl.rpp")
local channel_list = require("ReaperControl.channel_list")

local overview = {}

overview.TRACK_NAME = "Session recording"

-- REAPER send source channel for a single (mono) input: 1024 marks "mono", plus the
-- 0-based channel index.
local function mono_source(input)
  return 1024 + input - 1
end

-- An AUXRECV line receiving one input from the session recording track (track 0) into
-- channels 1/2 of the receiving track, at unity gain, post-fader, panned by `pan`.
local function receive_line(input, pan)
  return ("    AUXRECV 0 0 1 %s 0 0 0 %d 0 -1 0 -1 ''"):format(rpp.number(pan), mono_source(input))
end

local function listening_track_lines(channel)
  local lines = {
    "  <TRACK",
    "    NAME " .. rpp.quote(channel.name),
    "    NCHAN 2",
  }
  if channel_list.is_stereo(channel) then
    lines[#lines + 1] = receive_line(channel.left, -1)
    lines[#lines + 1] = receive_line(channel.right, 1)
  else
    lines[#lines + 1] = receive_line(channel.input, 0)
  end
  lines[#lines + 1] = "  >"
  return lines
end

function overview.exists(host, s)
  return host.read_file(s.paths.overview, 0, 0) ~= nil
end

local function relative_to_session(s, file)
  local prefix = s.dir .. "/"
  if file:sub(1, #prefix) == prefix then
    return file:sub(#prefix + 1)
  end
  return file
end

local function item_lines(s, chunk)
  return {
    "    <ITEM",
    "      POSITION " .. rpp.number(chunk.offset_frames / s.sample_rate),
    "      LENGTH " .. rpp.number(chunk.frames / s.sample_rate),
    "      LOOP 0",
    "      FADEIN 1 0 0 1 0 0 0",
    "      FADEOUT 1 0 0 1 0 0 0",
    "      NAME " .. rpp.quote(chunk.name),
    "      <SOURCE WAVE",
    "        FILE " .. rpp.quote(relative_to_session(s, path.normalize(chunk.path))),
    "      >",
    "    >",
  }
end

local function append(lines, more)
  for _, line in ipairs(more) do
    lines[#lines + 1] = line
  end
end

-- The text of the overview project file for session `s` and channel list `list`.
local function project_text(s, list)
  -- REAPER tracks have an even number of channels.
  local channels = s.inputs + s.inputs % 2
  local lines = {
    '<REAPER_PROJECT 0.1 "7.0" 0',
    -- Project sample rate = session sample rate, so chunks play without resampling.
    "  SAMPLERATE " .. s.sample_rate .. " 1 0",
    "  <TRACK",
    "    NAME " .. rpp.quote(overview.TRACK_NAME),
    "    NCHAN " .. channels,
    "    MAINSEND 0 0", -- heard only through the listening mix
  }
  for _, chunk in ipairs(s.chunks) do
    append(lines, item_lines(s, chunk))
  end
  lines[#lines + 1] = "  >"
  for _, channel in ipairs(list.channels) do
    append(lines, listening_track_lines(channel))
  end
  lines[#lines + 1] = ">"
  return table.concat(lines, "\n") .. "\n"
end

-- The saved channel list, if it can be used for the listening mix; else nil and an error.
local function usable_channel_list(host, s)
  local list, err = channel_list.load(host, s.paths.channel_list)
  if err then
    return nil, "The channel list cannot be read: " .. err
  end
  if not list or #list.channels == 0 then
    return nil, "Save a channel list on the Channel List tab first. The overview project's listening mix has one track per channel."
  end
  local errors = channel_list.validate(list, s.inputs)
  if #errors > 0 then
    return nil, "Fix the channel list on the Channel List tab first: " .. table.concat(errors, " ")
  end
  return list
end

-- Creates the overview project file and opens it in REAPER.
-- Returns true, or nil and an error message. Refuses if the file already exists or the
-- saved channel list is missing or invalid.
function overview.create(host, s)
  if overview.exists(host, s) then
    return nil, ("%s already exists. It is never overwritten, because it holds the song regions."):format(s.paths.overview)
  end
  local list, list_err = usable_channel_list(host, s)
  if not list then
    return nil, list_err
  end
  local ok, err = host.write_file(s.paths.overview, project_text(s, list))
  if not ok then
    return nil, ("Could not write %s: %s"):format(s.paths.overview, tostring(err))
  end
  host.open_project(s.paths.overview)
  return true
end

-- Opens the existing overview project in REAPER (or switches to its tab).
function overview.open(host, s)
  if not overview.exists(host, s) then
    return nil, "There is no overview project yet. Create it first."
  end
  host.open_project(s.paths.overview)
  return true
end

return overview
