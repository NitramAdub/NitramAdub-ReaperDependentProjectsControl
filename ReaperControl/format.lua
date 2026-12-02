-- Human-readable text for values shown in the window.

local format = {}

-- 3725.4 -> "1:02:05"
function format.duration(seconds)
  local total = math.floor(seconds + 0.5)
  return ("%d:%02d:%02d"):format(total // 3600, total % 3600 // 60, total % 60)
end

-- A position on the timeline, to a tenth of a second: 3725.44 -> "1:02:05.4"
function format.position(seconds)
  local tenths = math.floor(seconds * 10 + 0.5)
  local total = tenths // 10
  return ("%d:%02d:%02d.%d"):format(total // 3600, total % 3600 // 60, total % 60, tenths % 10)
end

-- 44100 -> "44.1 kHz", 48000 -> "48 kHz"
function format.sample_rate(rate)
  local khz = ("%.1f"):format(rate / 1000):gsub("%.0$", "")
  return khz .. " kHz"
end

-- "32 inputs, 44.1 kHz, 32-bit"
function format.audio(inputs, sample_rate, bit_depth)
  return ("%d inputs, %s, %d-bit"):format(inputs, format.sample_rate(sample_rate), bit_depth)
end

return format
