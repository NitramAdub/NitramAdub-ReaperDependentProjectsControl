-- Test helper: reads back what a test needs from an .rpp file's text (tracks and items).

local rpp = require("ReaperControl.rpp")

local rpp_reader = {}

-- Returns { sample_rate, use_sample_rate, tracks = { {
--   name, channels, master_send (false if MAINSEND 0),
--   receives = { { from_track (1-based), input (1-based, mono source), pan, volume } },
--   ext = { key = value } (the track's P_EXT values),
--   items = { { position, length, name, file } } } } }.
function rpp_reader.read(text)
  local project = { tracks = {} }
  local track, item, in_ext
  for line in text:gmatch("[^\r\n]+") do
    local t = rpp.tokenize(line)
    local key = t[1]
    if in_ext then
      if key == ">" then
        in_ext = false
      else
        track.ext[key] = t[2]
      end
    elseif track and not item and key == "<EXT" then
      in_ext = true
    elseif key == "SAMPLERATE" then
      project.sample_rate = tonumber(t[2])
      project.use_sample_rate = t[3] == "1"
    elseif key == "<TRACK" then
      track = { items = {}, receives = {}, ext = {}, master_send = true }
      project.tracks[#project.tracks + 1] = track
      item = nil
    elseif track and not item and key == "MAINSEND" then
      track.master_send = t[2] ~= "0"
    elseif track and not item and key == "AUXRECV" then
      local source = tonumber(t[9])
      assert(source & 1024 == 1024, "only mono-source receives are expected")
      track.receives[#track.receives + 1] = {
        from_track = tonumber(t[2]) + 1,
        volume = tonumber(t[4]),
        pan = tonumber(t[5]),
        input = (source & 1023) + 1,
        to_channels = tonumber(t[10]),
      }
    elseif key == "<ITEM" then
      item = {}
      track.items[#track.items + 1] = item
    elseif item and key == "POSITION" then
      item.position = tonumber(t[2])
    elseif item and key == "LENGTH" then
      item.length = tonumber(t[2])
    elseif item and key == "NAME" then
      item.name = t[2]
    elseif item and key == "FILE" then
      item.file = t[2]
    elseif track and not item and key == "NAME" then
      track.name = t[2]
    elseif track and not item and key == "NCHAN" then
      track.channels = tonumber(t[2])
    end
  end
  return project
end

return rpp_reader
