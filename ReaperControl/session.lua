-- Session: finds and orders the chunks of an X-LIVE session, checks that their formats
-- match, computes the session recording's length and chunk offsets, and owns the
-- session folder layout. The chunks in Recording/ are only ever read.
--
--   <session>/
--     Recording/          the original chunks (00000001.WAV, ...), never modified
--     Overview.rpp        the overview project
--     ChannelList.txt     the channel list
--     SessionTemplate.rpp the session template (a song project without audio)
--     Songs.RPL           project list of all song projects (opens them all in tabs)
--     ReferenceSong.txt   the reference song's project name (NN - <song>)
--     Songs/              one folder per song project:
--       NN - <song>/NN - <song>.rpp, with its channel files and their extraction
--       record in media/
--     Renders/            rendered songs

local path = require("ReaperControl.path")
local wav = require("ReaperControl.wav")

local session = {}

session.RECORDING_DIR = "Recording"
session.OVERVIEW_FILE = "Overview.rpp"
session.CHANNEL_LIST_FILE = "ChannelList.txt"
session.SESSION_TEMPLATE_FILE = "SessionTemplate.rpp"
session.SONG_LIST_FILE = "Songs.RPL"
session.REFERENCE_SONG_FILE = "ReferenceSong.txt"
session.SONGS_DIR = "Songs"
session.RENDERS_DIR = "Renders"
session.BACKUPS_DIR = "Backups"

local CHUNK_PATTERN = "^%d%d%d%d%d%d%d%d%.[Ww][Aa][Vv]$"

local COMPARED = {
  { key = "inputs", label = "input count", show = tostring },
  { key = "sample_rate", label = "sample rate", show = function(v) return v .. " Hz" end },
  { key = "bit_depth", label = "bit depth", show = function(v) return v .. "-bit" end },
}

local function chunk_names(names)
  local chunks = {}
  for _, name in ipairs(names) do
    if name:match(CHUNK_PATTERN) then
      chunks[#chunks + 1] = name
    end
  end
  table.sort(chunks)
  return chunks
end

local function find_dir(names, wanted)
  for _, name in ipairs(names) do
    if name:lower() == wanted:lower() then
      return name
    end
  end
end

local function format_mismatch(chunk, first)
  for _, prop in ipairs(COMPARED) do
    local value, expected = chunk.format[prop.key], first.format[prop.key]
    if value ~= expected then
      return ("Chunk %s has %s %s, but chunk %s has %s. All chunks of a session must have the same input count, sample rate and bit depth.")
        :format(chunk.name, prop.label, prop.show(value), first.name, prop.show(expected))
    end
  end
end

-- Given the path of a chunk picked in a file dialog, returns the session folder
-- (the parent of its Recording folder), or nil and an error message.
function session.dir_from_chunk(file)
  local recording = path.dirname(file)
  if not recording or path.basename(recording):lower() ~= session.RECORDING_DIR:lower() then
    return nil, ("The picked file is not inside a %s folder. Put the chunks in <session folder>/%s/ and pick one of them.")
      :format(session.RECORDING_DIR, session.RECORDING_DIR)
  end
  return path.dirname(recording)
end

-- Opens the session in `dir`: reads and checks the chunks, then creates the working
-- folders. Returns the session, or nil and an error message (nothing is created then).
function session.open(host, dir)
  dir = path.normalize(dir)
  if dir == "" then
    return nil, "Pick a session folder."
  end

  local recording_name = find_dir(host.list_dirs(dir), session.RECORDING_DIR)
  if not recording_name then
    if #chunk_names(host.list_files(dir)) > 0 then
      return nil, ("The chunks must be in a folder named %s inside the session folder. Create %s and move the chunks there.")
        :format(session.RECORDING_DIR, path.join(dir, session.RECORDING_DIR))
    end
    return nil, ("%s has no %s folder. A session folder holds the chunks in %s/.")
      :format(dir, session.RECORDING_DIR, session.RECORDING_DIR)
  end
  local recording_dir = path.join(dir, recording_name)

  local names = chunk_names(host.list_files(recording_dir))
  if #names == 0 then
    return nil, ("No chunks (files named like 00000001.WAV) found in %s."):format(recording_dir)
  end

  local chunks = {}
  local offset = 0
  for i, name in ipairs(names) do
    local file = path.join(recording_dir, name)
    local format, err = wav.read_format(host, file)
    if not format then
      return nil, ("Chunk %s cannot be used: %s."):format(name, err)
    end
    local chunk = { name = name, path = file, format = format }
    if i > 1 then
      local mismatch = format_mismatch(chunk, chunks[1])
      if mismatch then
        return nil, mismatch
      end
    end
    local rate = format.sample_rate
    chunk.frames = format.frames
    chunk.offset_frames = offset
    chunk.offset_seconds = offset / rate
    chunk.length_seconds = format.frames / rate
    chunks[i] = chunk
    offset = offset + format.frames
  end

  local first = chunks[1].format
  local result = {
    dir = dir,
    recording_dir = recording_dir,
    chunks = chunks,
    inputs = first.inputs,
    sample_rate = first.sample_rate,
    bit_depth = first.bit_depth,
    total_frames = offset,
    length_seconds = offset / first.sample_rate,
    paths = {
      overview = path.join(dir, session.OVERVIEW_FILE),
      channel_list = path.join(dir, session.CHANNEL_LIST_FILE),
      session_template = path.join(dir, session.SESSION_TEMPLATE_FILE),
      song_list = path.join(dir, session.SONG_LIST_FILE),
      reference_song = path.join(dir, session.REFERENCE_SONG_FILE),
      songs = path.join(dir, session.SONGS_DIR),
      renders = path.join(dir, session.RENDERS_DIR),
      backups = path.join(dir, session.BACKUPS_DIR),
    },
  }

  host.create_dir(result.paths.songs)
  host.create_dir(result.paths.renders)

  return result
end

return session
