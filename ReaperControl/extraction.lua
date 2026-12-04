-- Extraction: turns session + channel list + song into channel files, one per channel,
-- covering exactly the song's region, in the source format (ADR-0002).
--
-- REAPER's renderer writes the files (through the host). Afterwards every file is
-- checked against the chunks: format, length, and the sample values at many frames,
-- including both sides of every chunk boundary. A render that changed the audio in any
-- way (gain, dither, float, a shifted frame, swapped sides) is reported, never accepted.

local channel_list = require("ReaperControl.channel_list")
local format = require("ReaperControl.format")
local path = require("ReaperControl.path")
local wav = require("ReaperControl.wav")

local extraction = {}

extraction.MEDIA_DIR = "media"

-- Frames spread evenly over a file that are compared with the chunks, besides its
-- first and last frame and both sides of every chunk boundary.
local CHECKED_FRAMES = 32

local function round(x)
  return math.floor(x + 0.5)
end

-- "03 - Snare.wav": position in the channel list and channel name.
function extraction.channel_file_name(position, channel)
  return ("%02d - %s.wav"):format(position, path.safe_name(channel.name))
end

-- The song's stretch of the session recording, in frames, or nil and an error message.
local function song_range(s, song)
  local first = round(song.start_seconds * s.sample_rate)
  local stop = round(song.end_seconds * s.sample_rate)
  local label = ('Song %02d "%s"'):format(song.number, song.name)
  if first < 0 or stop > s.total_frames then
    return nil, ("%s (%s-%s) reaches beyond the session recording (0:00:00.0-%s). Move its region inside it.")
      :format(label, format.position(song.start_seconds), format.position(song.end_seconds),
        format.position(s.length_seconds))
  end
  if stop <= first then
    return nil, ("%s has no length. Make its region longer."):format(label)
  end
  return first, stop
end

-- The plan for extracting `song`'s channel files into `media_dir`:
-- { frames, segments = { { path, chunk, position, offset, frames } },
--   files = { { path, name, channel, inputs } } }, or nil and an error message.
function extraction.plan(s, list, song, media_dir)
  local first, stop = song_range(s, song)
  if not first then
    return nil, stop
  end
  local plan = { frames = stop - first, segments = {}, files = {} }
  for _, chunk in ipairs(s.chunks) do
    local chunk_end = chunk.offset_frames + chunk.frames
    local from, to = math.max(first, chunk.offset_frames), math.min(stop, chunk_end)
    if to > from then
      plan.segments[#plan.segments + 1] = {
        path = chunk.path,
        chunk = chunk,
        position = from - first,
        offset = from - chunk.offset_frames,
        frames = to - from,
      }
    end
  end
  for position, channel in ipairs(list.channels) do
    local name = extraction.channel_file_name(position, channel)
    plan.files[#plan.files + 1] = {
      path = path.join(media_dir, name),
      name = name,
      channel = channel,
      inputs = channel_list.inputs_of(channel),
    }
  end
  return plan
end

local function job_of(s, plan)
  local job = {
    sample_rate = s.sample_rate,
    bit_depth = s.bit_depth,
    source_inputs = s.inputs,
    frames = plan.frames,
    segments = {},
    files = {},
  }
  for i, segment in ipairs(plan.segments) do
    job.segments[i] = { path = segment.path, position = segment.position, offset = segment.offset, frames = segment.frames }
  end
  for i, file in ipairs(plan.files) do
    job.files[i] = { path = file.path, inputs = file.inputs }
  end
  return job
end

-- The frames of a file of `plan` to compare with the chunks, ascending.
local function frames_to_check(plan)
  local wanted = { [0] = true, [plan.frames - 1] = true }
  for _, segment in ipairs(plan.segments) do
    if segment.position > 0 then
      wanted[segment.position - 1] = true
      wanted[segment.position] = true
    end
  end
  for i = 1, CHECKED_FRAMES do
    wanted[(plan.frames - 1) * i // (CHECKED_FRAMES + 1)] = true
  end
  local list = {}
  for frame in pairs(wanted) do
    list[#list + 1] = frame
  end
  table.sort(list)
  return list
end

local function segment_at(plan, frame)
  for _, segment in ipairs(plan.segments) do
    if frame >= segment.position and frame < segment.position + segment.frames then
      return segment
    end
  end
end

-- Checks one rendered file against the chunks. Returns true, or nil and an error message.
local function check_file(host, s, plan, file, frames)
  local problem = function(what)
    return nil, ("Channel file %s %s. REAPER's render did not copy the audio unchanged, so it was not used.")
      :format(file.name, what)
  end
  local got, err = wav.read_format(host, file.path)
  if not got then
    if host.read_file(file.path, 0, 0) == nil then
      return problem("was not written")
    end
    return problem("cannot be read: " .. err)
  end
  local expected_channels = #file.inputs
  if got.inputs ~= expected_channels or got.sample_rate ~= s.sample_rate or got.bit_depth ~= s.bit_depth then
    return problem(("is %d-channel %s %d-bit, but should be %d-channel %s %d-bit")
      :format(got.inputs, format.sample_rate(got.sample_rate), got.bit_depth,
        expected_channels, format.sample_rate(s.sample_rate), s.bit_depth))
  end
  if got.frames ~= plan.frames then
    return problem(("has %d frames, but the song has %d"):format(got.frames, plan.frames))
  end

  local bytes = s.bit_depth // 8
  local source_block = s.inputs * bytes
  local file_block = expected_channels * bytes
  for _, frame in ipairs(frames) do
    local segment = segment_at(plan, frame)
    local chunk = segment.chunk
    local chunk_frame = segment.offset + frame - segment.position
    local source = host.read_file(chunk.path, chunk.format.data_offset + chunk_frame * source_block, source_block) or ""
    local rendered = host.read_file(file.path, got.data_offset + frame * file_block, file_block) or ""
    for k, input in ipairs(file.inputs) do
      local want = source:sub((input - 1) * bytes + 1, input * bytes)
      local have = rendered:sub((k - 1) * bytes + 1, k * bytes)
      if want ~= have then
        return problem(("differs from input %d at %s (frame %d of the song)")
          :format(input, format.position(frame / s.sample_rate), frame))
      end
    end
  end
  return true
end

-- Renders the channel files of `plan` and checks them.
-- Returns true, or nil and an error message.
function extraction.run(host, s, plan)
  local ok, err = host.render_channel_files(job_of(s, plan))
  if not ok then
    return nil, "REAPER could not render the channel files: " .. tostring(err)
  end
  local frames = frames_to_check(plan)
  for _, file in ipairs(plan.files) do
    local checked, problem = check_file(host, s, plan, file, frames)
    if not checked then
      return nil, problem
    end
  end
  return true
end

return extraction
