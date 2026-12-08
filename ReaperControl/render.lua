-- Render: rendering song projects in one batch with identical settings, and the loudness
-- report.
--
-- Every song is rendered the same way: the master mix as a 24-bit stereo WAV at the
-- session sample rate, from the project start to the song's end plus a tail (2 s by
-- default), with no normalization and no dither. The render goes to
-- <session>/Renders/NN - <song>.wav, replacing an earlier one. The render settings are
-- stored in the song project (the host saves it); a song project open in REAPER is saved
-- first, so what is heard is rendered.
--
-- Each render is checked (format and length) and measured: integrated loudness (LUFS)
-- and true peak (dBTP), with a warning above -3 dBTP. The report is kept in
-- <session>/Renders/Loudness.txt: one tab-separated line per song, updated for the songs
-- rendered and kept for the others.

local path = require("ReaperControl.path")
local wav = require("ReaperControl.wav")
local song_project = require("ReaperControl.song_project")

local render = {}

render.TAIL_SECONDS = 2
render.BIT_DEPTH = 24
render.WARN_TRUE_PEAK = -3 -- dBTP
render.REPORT_FILE = "Loudness.txt"

-- The settings every song is rendered with, for the user.
function render.settings_text(s, tail)
  return ("%d-bit WAV, %d Hz, stereo master mix, song plus %.1f s tail, no normalization, no dither")
    :format(render.BIT_DEPTH, s.sample_rate, tail)
end

-- The songs of the session, in song order, as the Render tab offers them:
-- { { song, name = "NN - <song>", project, has_project, output, rendered }, ... }
-- `rendered` tells whether the output file exists.
function render.songs(host, s, songs_result)
  local list = {}
  for _, song in ipairs(songs_result.songs) do
    local name = song_project.name(song)
    local output = path.join(s.paths.renders, name .. ".wav")
    list[#list + 1] = {
      song = song,
      name = name,
      project = song_project.paths(s, song).project,
      has_project = song_project.exists(host, s, song),
      output = output,
      rendered = host.read_file(output, 0, 0) ~= nil,
    }
  end
  return list
end

-- The names of the entries (from render.songs) open in REAPER with unsaved changes.
function render.unsaved(host, entries)
  local names = {}
  for _, e in ipairs(entries) do
    if host.is_project_dirty(e.project) then
      names[#names + 1] = e.name
    end
  end
  return names
end

-- Renders one song (an entry of render.songs) with a tail of `tail` seconds, then checks
-- and measures the render. Returns { name, output, lufs, true_peak, warning, time,
-- error }.
function render.one(host, s, entry, tail)
  local result = { name = entry.name, output = entry.output }
  if not entry.has_project then
    result.error = "It has no song project yet. Create it on the Songs tab."
    return result
  end
  local frames = math.floor((entry.song.length_seconds + tail) * s.sample_rate + 0.5)
  local measured, err = host.render_project({
    project = entry.project, file = entry.output, sample_rate = s.sample_rate,
    bit_depth = render.BIT_DEPTH, frames = frames,
  })
  if not measured then
    result.error = ("REAPER could not render it: %s."):format(tostring(err))
    return result
  end
  local fmt, problem = wav.read_format(host, entry.output)
  if not fmt then
    result.error = ("The render cannot be read: %s."):format(problem)
    return result
  end
  if fmt.bit_depth ~= render.BIT_DEPTH or fmt.sample_rate ~= s.sample_rate or fmt.inputs ~= 2 then
    result.error = ("The render is %d-bit, %d Hz, %d channel(s), not %d-bit, %d Hz, stereo.")
      :format(fmt.bit_depth, fmt.sample_rate, fmt.inputs, render.BIT_DEPTH, s.sample_rate)
    return result
  end
  if fmt.frames ~= frames then
    result.error = ("The render is %.3f s long, not %.3f s."):format(fmt.frames / s.sample_rate, frames / s.sample_rate)
    return result
  end
  result.lufs = measured.lufs_integrated
  result.true_peak = measured.true_peak
  result.warning = measured.true_peak > render.WARN_TRUE_PEAK
  result.time = host.timestamp()
  return result
end

-- The report -------------------------------------------------------------------

local HEADER = "# Loudness of the renders: song, integrated loudness (LUFS), true peak (dBTP), "
  .. "warning (true peak above -3 dBTP), rendered. Tab-separated."

-- The report as last saved: { { name, lufs, true_peak, warning, time }, ... } by name.
function render.read_report(host, s)
  local text = host.read_file(path.join(s.paths.renders, render.REPORT_FILE), 0, math.maxinteger)
  local rows = {}
  for line in (text or ""):gmatch("[^\r\n]+") do
    if line:sub(1, 1) ~= "#" then
      local name, lufs, peak, _, time = line:match("^([^\t]+)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)$")
      if name and tonumber(lufs) and tonumber(peak) then
        rows[#rows + 1] = {
          name = name, lufs = tonumber(lufs), true_peak = tonumber(peak),
          warning = tonumber(peak) > render.WARN_TRUE_PEAK, time = time,
        }
      end
    end
  end
  return rows
end

-- Adds the successful `results` (of render.one) to the report, replacing the rows of the
-- same songs, and saves it. Returns the rows, or nil and an error message.
function render.save_report(host, s, results)
  local by_name, rows = {}, {}
  for _, row in ipairs(render.read_report(host, s)) do
    by_name[row.name] = row
  end
  for _, r in ipairs(results) do
    if not r.error then
      by_name[r.name] = { name = r.name, lufs = r.lufs, true_peak = r.true_peak, warning = r.warning, time = r.time }
    end
  end
  for _, row in pairs(by_name) do
    rows[#rows + 1] = row
  end
  table.sort(rows, function(a, b)
    return a.name < b.name
  end)
  local lines = { HEADER }
  for _, row in ipairs(rows) do
    lines[#lines + 1] = ("%s\t%.1f\t%.1f\t%s\t%s"):format(row.name, row.lufs, row.true_peak,
      row.warning and "above -3 dBTP" or "", row.time or "")
  end
  local file = path.join(s.paths.renders, render.REPORT_FILE)
  local ok, err = host.write_file(file, table.concat(lines, "\n") .. "\n")
  if not ok then
    return nil, ("Could not write %s: %s"):format(file, tostring(err))
  end
  return rows
end

-- A short description of a batch's results for the user.
function render.describe(results)
  local done, warned, parts = 0, {}, {}
  for _, r in ipairs(results) do
    if r.error then
      parts[#parts + 1] = ("%s: not rendered. %s"):format(r.name, r.error)
    else
      done = done + 1
      if r.warning then
        warned[#warned + 1] = r.name
      end
    end
  end
  local text = ("Rendered %d of %d song(s) to the Renders folder."):format(done, #results)
  if #warned > 0 then
    text = text .. (" True peak above -3 dBTP: %s."):format(table.concat(warned, ", "))
  end
  if #parts > 0 then
    text = text .. " " .. table.concat(parts, " ")
  end
  return text
end

return render
