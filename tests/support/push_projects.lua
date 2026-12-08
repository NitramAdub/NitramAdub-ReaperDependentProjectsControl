-- Test helper for push tests: a session with three songs whose song projects are written
-- from hand-made track lists, and a reader for the pushed projects.

local fake_host = require("tests.support.fake_host")
local wav_bytes = require("tests.support.wav_bytes")
local session = require("ReaperControl.session")
local overview = require("ReaperControl.overview")
local songs = require("ReaperControl.songs")
local song_project = require("ReaperControl.song_project")
local channel_list = require("ReaperControl.channel_list")
local push = require("ReaperControl.push")
local rpp = require("ReaperControl.rpp")

local push_projects = {}

push_projects.SESSION_DIR = "D:/Gigs/2026-11-22_Wuerzburg"
push_projects.SONGS = { "01 - Opener", "02 - Ballad", "03 - Closer" }

local KEY = song_project.CHANNEL_ID_KEY

function push_projects.project_of(name)
  return ("%s/Songs/%s/%s.rpp"):format(push_projects.SESSION_DIR, name, name)
end

-- A song project's text. `tracks` is a list of { lines = { ... } (own lines),
-- id = channel ID or nil, blocks = { ... } (lines of nested blocks after the own lines) };
-- `master` lists project lines for the master track (e.g. MASTER_FX, <MASTERFXLIST ...).
function push_projects.project_text(tracks, master)
  local out = { '<REAPER_PROJECT 0.1 "7.86/win64" 1796416596 0', "  SAMPLERATE 1000 0 0",
    "  MASTER_NCH 2 2", "  MASTER_TRACKID {2B666C96-C2F3-484E-B460-E9F9D8F2E777}", "  MASTER_SEL 0" }
  for _, line in ipairs(master or {}) do
    out[#out + 1] = "  " .. line
  end
  for _, t in ipairs(tracks) do
    out[#out + 1] = "  <TRACK"
    for _, line in ipairs(t.lines) do
      out[#out + 1] = "    " .. line
    end
    for _, line in ipairs(t.blocks or {}) do
      out[#out + 1] = "    " .. line
    end
    if t.id then
      out[#out + 1] = "    <EXT"
      out[#out + 1] = "      " .. KEY .. " " .. t.id
      out[#out + 1] = "    >"
    end
    out[#out + 1] = "  >"
  end
  out[#out + 1] = ">"
  return table.concat(out, "\n") .. "\n"
end

-- The tracks of a project, by channel ID (or by name for bus tracks), and their order.
-- Each: { lines = { KEY -> first trimmed own line with KEY }, own = { trimmed own line, ... },
-- blocks = { trimmed line of nested blocks, ... }, all = { trimmed line, ... } (own lines
-- and blocks in file order) }.
function push_projects.tracks_of(text)
  local result, order = {}, {}
  local track, depth = nil, 0
  for line in text:gmatch("[^\n]+") do
    local trimmed = line:match("^%s*(.-)%s*$")
    if trimmed:sub(1, 1) == "<" then
      depth = depth + 1
      if depth == 2 then
        -- Project-level blocks (such as <MASTERFXLIST) are not tracks.
        local is_track = trimmed == "<TRACK" or trimmed:match("^<TRACK ") ~= nil
        track = is_track and { lines = {}, own = {}, blocks = {}, all = {} } or nil
      elseif track then
        track.blocks[#track.blocks + 1] = trimmed
        track.all[#track.all + 1] = trimmed
      end
    elseif trimmed == ">" then
      if depth == 2 and track then
        local key = track.id or rpp.tokenize(track.lines.NAME)[2]
        result[key] = track
        order[#order + 1] = key
        track = nil
      elseif track then
        track.blocks[#track.blocks + 1] = trimmed
        track.all[#track.all + 1] = trimmed
      end
      depth = depth - 1
    elseif track and depth == 2 then
      local k = rpp.tokenize(trimmed)[1]
      track.lines[k] = track.lines[k] or trimmed
      track.own[#track.own + 1] = trimmed
      track.all[#track.all + 1] = trimmed
    elseif track then
      local tokens = rpp.tokenize(trimmed)
      if tokens[1] == KEY then
        track.id = tokens[2]
      end
      track.blocks[#track.blocks + 1] = trimmed
      track.all[#track.all + 1] = trimmed
    end
  end
  return result, order
end

-- The project's own lines before its first track (trimmed, nested blocks included),
-- where the master track's settings are.
function push_projects.master_of(text)
  local out = {}
  local first = true
  for line in text:gmatch("[^\n]+") do
    local trimmed = line:match("^%s*(.-)%s*$")
    if trimmed == "<TRACK" or trimmed:match("^<TRACK ") then
      break
    end
    if not first then
      out[#out + 1] = trimmed
    end
    first = false
  end
  return out
end

-- A session with the songs Opener, Ballad and Closer; `texts` maps a song project name
-- (push_projects.SONGS) to the text of its song project; `options` are the fake host's.
-- Returns { host, s, songs, projects (push.projects) }.
function push_projects.new_session(texts, options)
  local dir = push_projects.SESSION_DIR
  local host = fake_host.new(options)
  host.add_file(dir .. "/Recording/00000001.WAV", wav_bytes.build({
    inputs = 4, sample_rate = 1000, frames = 3000, bit_depth = 16,
  }))
  local s = assert(session.open(host, dir))
  local list = channel_list.new()
  channel_list.add(list, { name = "Kick", input = 1 })
  channel_list.add(list, { name = "Keys", left = 3, right = 4 })
  assert(channel_list.save(host, s.paths.channel_list, list))
  assert(overview.create(host, s))
  host.set_tab_regions(s.paths.overview, {
    { index = 1, name = "Opener", start_seconds = 0, end_seconds = 1 },
    { index = 2, name = "Ballad", start_seconds = 1, end_seconds = 2 },
    { index = 3, name = "Closer", start_seconds = 2, end_seconds = 3 },
  })
  for _, name in ipairs(push_projects.SONGS) do
    if texts[name] then
      host.add_file(push_projects.project_of(name), texts[name])
    end
  end
  local t = { host = host, s = s }
  t.songs = assert(songs.read(host, s))
  t.projects = push.projects(host, s, t.songs)
  return t
end

return push_projects
