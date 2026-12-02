-- Songs: reads the song regions from the overview project, numbers the songs by position
-- and reports regions that cannot be songs (no name, overlapping another region).
--
-- Regions come from the overview project's open tab in REAPER when it is open, so
-- unsaved edits count; otherwise from the saved project file.

local format = require("ReaperControl.format")
local overview = require("ReaperControl.overview")
local rpp = require("ReaperControl.rpp")

local songs = {}

local function read_regions(host, s)
  local live = host.project_regions(s.paths.overview)
  if live then
    return live
  end
  local text = host.read_file(s.paths.overview, 0, math.maxinteger)
  return rpp.regions(text or "")
end

local function span(region)
  return ("%s-%s"):format(format.position(region.start_seconds), format.position(region.end_seconds))
end

local function describe(region)
  if region.name ~= "" then
    return ('"%s" (%s)'):format(region.name, span(region))
  end
  return ("Region %d (%s)"):format(region.index, span(region))
end

-- Reads the songs of session `s`.
-- Returns { songs = { { number, name, start_seconds, end_seconds, length_seconds }, ... },
--           errors = { message, ... } },
-- or nil and an error message if there is no overview project yet.
-- Songs are listed even when there are errors; later steps must refuse to use them then.
function songs.read(host, s)
  if not overview.exists(host, s) then
    return nil, "There is no overview project yet. Create it, then mark each song as a region in it."
  end

  local regions = {}
  for _, r in ipairs(read_regions(host, s)) do
    regions[#regions + 1] = {
      index = r.index,
      name = (r.name or ""):match("^%s*(.-)%s*$"),
      start_seconds = r.start_seconds,
      end_seconds = r.end_seconds,
    }
  end
  table.sort(regions, function(a, b)
    if a.start_seconds ~= b.start_seconds then
      return a.start_seconds < b.start_seconds
    end
    return a.end_seconds < b.end_seconds
  end)

  local result = { songs = {}, errors = {} }
  local latest -- the region seen so far that ends last
  for number, region in ipairs(regions) do
    if region.name == "" then
      result.errors[#result.errors + 1] = ("Region %d (%s) has no name. Name it after the song.")
        :format(region.index, span(region))
    end
    if latest and region.start_seconds < latest.end_seconds then
      result.errors[#result.errors + 1] = ("%s and %s overlap. Song regions must not overlap.")
        :format(describe(latest), describe(region))
    end
    if not latest or region.end_seconds > latest.end_seconds then
      latest = region
    end
    result.songs[number] = {
      number = number,
      name = region.name,
      start_seconds = region.start_seconds,
      end_seconds = region.end_seconds,
      length_seconds = region.end_seconds - region.start_seconds,
    }
  end
  return result
end

return songs
