-- Builds WAV file bytes for tests: a header plus `frames` frames of audio (silence
-- unless options.sample gives the values).

local wav_bytes = {}

-- options: inputs (32), sample_rate (44100), bit_depth (32), frames (100),
--          junk (bytes of JUNK padding before data, default none),
--          sample (function(frame, input) -> integer sample value; frame from 0, input from 1)
function wav_bytes.build(options)
  options = options or {}
  local inputs = options.inputs or 32
  local rate = options.sample_rate or 44100
  local bits = options.bit_depth or 32
  local frames = options.frames or 100
  local block_align = inputs * bits // 8

  local fmt = string.pack("<c4 I4 I2 I2 I4 I4 I2 I2", "fmt ", 16, 1, inputs, rate, rate * block_align, block_align, bits)
  local junk = ""
  if options.junk then
    junk = string.pack("<c4 I4", "JUNK", options.junk) .. string.rep("\0", options.junk)
  end
  local data_size = frames * block_align
  local samples
  if options.sample then
    local parts = {}
    local pattern = "<i" .. (bits // 8)
    for frame = 0, frames - 1 do
      for input = 1, inputs do
        parts[#parts + 1] = string.pack(pattern, options.sample(frame, input))
      end
    end
    samples = table.concat(parts)
  else
    samples = string.rep("\0", data_size)
  end
  local data = string.pack("<c4 I4", "data", data_size) .. samples
  local body = "WAVE" .. fmt .. junk .. data
  return string.pack("<c4 I4", "RIFF", #body) .. body
end

return wav_bytes
