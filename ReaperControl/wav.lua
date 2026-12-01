-- Reads the format of a WAV file from its header, through the host's byte reader.
-- Walks the RIFF chunks, so padding chunks such as X-LIVE's `JUNK` before `data` are skipped.

local wav = {}

local FORMAT_PCM = 1
local FORMAT_EXTENSIBLE = 0xFFFE

-- Returns { inputs, sample_rate, bit_depth, frames, data_offset } or nil, error message.
function wav.read_format(host, file)
  local header = host.read_file(file, 0, 12)
  if not header or #header < 12 then
    return nil, "the file cannot be read"
  end
  local riff, _, wave = string.unpack("<c4 I4 c4", header)
  if riff ~= "RIFF" or wave ~= "WAVE" then
    return nil, "it is not a WAV file"
  end

  local fmt
  local pos = 12
  while true do
    local chunk_header = host.read_file(file, pos, 8)
    if not chunk_header or #chunk_header < 8 then
      return nil, "it has no audio data (no `data` chunk)"
    end
    local id, size = string.unpack("<c4 I4", chunk_header)

    if id == "fmt " then
      local body = host.read_file(file, pos + 8, math.min(size, 40))
      if not body or #body < 16 then
        return nil, "its format header is damaged"
      end
      local tag, channels, rate, _, block_align, bits = string.unpack("<I2 I2 I4 I4 I2 I2", body)
      if tag == FORMAT_EXTENSIBLE and #body >= 26 then
        tag = string.unpack("<I2", body, 25) -- first two bytes of the sub-format GUID
      end
      if tag ~= FORMAT_PCM then
        return nil, "it is not PCM audio"
      end
      fmt = {
        inputs = channels,
        sample_rate = rate,
        bit_depth = bits,
        block_align = block_align,
      }
    elseif id == "data" then
      if not fmt then
        return nil, "its audio data comes before the format header"
      end
      return {
        inputs = fmt.inputs,
        sample_rate = fmt.sample_rate,
        bit_depth = fmt.bit_depth,
        frames = size // fmt.block_align,
        data_offset = pos + 8,
      }
    end

    pos = pos + 8 + size + (size % 2)
  end
end

return wav
