-- Ticket 09a: Extract all songs adds the session template's tracks that a song project
-- lacks (channel_tracks.add_missing, used by song_project.update).

local fake_host = require("tests.support.fake_host")
local wav_bytes = require("tests.support.wav_bytes")
local session = require("ReaperControl.session")
local overview = require("ReaperControl.overview")
local songs = require("ReaperControl.songs")
local song_project = require("ReaperControl.song_project")
local channel_list = require("ReaperControl.channel_list")
local channel_tracks = require("ReaperControl.channel_tracks")
local rpp = require("ReaperControl.rpp")

local KEY = channel_tracks.CHANNEL_ID_KEY

local CHANNELS = {
  { id = "kick00000000", name = "Kick" },
  { id = "keys00000000", name = "Keys" },
}

-- A track: { name, id (channel ID), isbus = "1 1", lines = { own lines }, blocks = { ... } }.
local function track_lines(t)
  local out = { "  <TRACK {" .. t.name:upper() .. "}", '    NAME "' .. t.name .. '"' }
  for _, line in ipairs(t.lines or {}) do
    out[#out + 1] = "    " .. line
  end
  out[#out + 1] = "    ISBUS " .. (t.isbus or "0 0")
  for _, line in ipairs(t.blocks or {}) do
    out[#out + 1] = "    " .. line
  end
  if t.id then
    out[#out + 1] = "    <EXT"
    out[#out + 1] = "      " .. KEY .. " " .. t.id
    out[#out + 1] = "    >"
  end
  out[#out + 1] = "  >"
  return out
end

local function project(tracks)
  local out = { '<REAPER_PROJECT 0.1 "7.86/win64" 1796416596 0', "  SAMPLERATE 1000 0 0" }
  for _, t in ipairs(tracks) do
    for _, line in ipairs(track_lines(t)) do
      out[#out + 1] = line
    end
  end
  out[#out + 1] = "  <EXTENSIONS"
  out[#out + 1] = "  >"
  out[#out + 1] = ">"
  return table.concat(out, "\n") .. "\n"
end

-- The tracks of a project in order: { name, isbus = "a b", own = { trimmed own lines },
-- all = { trimmed lines } }.
local function tracks_of(text)
  local list, track, depth = {}, nil, 0
  for line in text:gmatch("[^\n]+") do
    local trimmed = line:match("^%s*(.-)%s*$")
    if trimmed:sub(1, 1) == "<" then
      depth = depth + 1
      if depth == 2 and trimmed:match("^<TRACK") then
        track = { own = {}, all = {} }
        list[#list + 1] = track
      elseif track then
        track.all[#track.all + 1] = trimmed
      end
    elseif trimmed == ">" then
      if depth == 2 then
        track = nil
      elseif track then
        track.all[#track.all + 1] = trimmed
      end
      depth = depth - 1
    elseif track then
      track.all[#track.all + 1] = trimmed
      if depth == 2 then
        track.own[#track.own + 1] = trimmed
        local t = rpp.tokenize(trimmed)
        if t[1] == "NAME" then
          track.name = t[2]
        elseif t[1] == "ISBUS" then
          track.isbus = t[2] .. " " .. t[3]
        end
      end
    end
  end
  return list
end

local function names(text)
  local out = {}
  for i, t in ipairs(tracks_of(text)) do
    out[i] = t.name
  end
  return out
end

local function find(lines, pattern)
  for _, line in ipairs(lines) do
    if line:match(pattern) then
      return line
    end
  end
  return nil
end

local KICK = { name = "Kick", id = "kick00000000" }
local KEYS = { name = "Keys", id = "keys00000000" }

describe("adding missing template tracks to a song project", function()
  it("copies a missing bus after the template track before it, without sends, items or automation", function()
    local reverb = {
      name = "Reverb",
      lines = { "VOLPAN 0.5 0.1 -1 -1 1", "PEAKCOL 16576", "AUXRECV 0 0 0.5 0 0 0 0 0 0 -1:U 0 -1 ''" },
      blocks = {
        "<AUXVOLENV", "  ACT 1 -1", "  PT 0 1 0", ">",
        "<VOLENV2", "  PT 0 1 0", ">",
        "<FXCHAIN", "  <VST \"VST: ReaVerbate (Cockos)\" reaverbate.dll 0 \"\" 1919252066", "    ZXZh", "  >",
        "  <PARMENV 0 0 1 0", "    PT 0 0.5 0", "  >", ">",
        "<ITEM", "  POSITION 0", ">",
      },
    }
    local template = project({ KICK, reverb, KEYS })
    local song = project({ KICK, KEYS })

    local text, added = channel_tracks.add_missing(song, template, CHANNELS)

    assert.are.same({ "Kick", "Reverb", "Keys" }, names(text))
    assert.are.equal(1, #added)
    assert.are.equal("Reverb", added[1].name)
    assert.is_nil(added[1].channel)
    local new = tracks_of(text)[2]
    assert.is_not_nil(find(new.own, "^VOLPAN 0%.5 0%.1"))
    assert.is_not_nil(find(new.own, "^PEAKCOL 16576"))
    assert.is_not_nil(find(new.all, "ReaVerbate"))
    assert.is_nil(find(new.all, "^AUXRECV"))
    assert.is_nil(find(new.all, "ENV"))
    assert.is_nil(find(new.all, "^<ITEM"))
    -- The song's own tracks are unchanged.
    local before = tracks_of(song)
    assert.are.same(before[1].all, tracks_of(text)[1].all)
    assert.are.same(before[2].all, tracks_of(text)[3].all)
  end)

  it("renumbers the senders of the song's sends for an inserted track", function()
    local bus = { name = "Bus", lines = { "AUXRECV 0 0 1 0 0 0 0 0 0 -1:U 0 -1 ''", "AUXRECV 2 0 1 0 0 0 0 0 0 -1:U 0 -1 ''" } }
    local song = project({ KICK, KEYS, { name = "Vox" }, bus })
    local template = project({ KICK, { name = "New" }, KEYS, { name = "Vox" }, bus })

    local text = channel_tracks.add_missing(song, template, CHANNELS)

    assert.are.same({ "Kick", "New", "Keys", "Vox", "Bus" }, names(text))
    local sends = {}
    for _, line in ipairs(tracks_of(text)[5].own) do
      if line:match("^AUXRECV") then
        sends[#sends + 1] = rpp.tokenize(line)[2]
      end
    end
    -- Kick stays at 0, Vox moved from 2 to 3.
    assert.are.same({ "0", "3" }, sends)
  end)

  it("puts a missing first child into the song's folder", function()
    local template = project({
      { name = "Drums", isbus = "1 1" }, { name = "Room" }, { name = "Kick", id = KICK.id, isbus = "2 -1" }, KEYS,
    })
    local song = project({ { name = "Drums", isbus = "1 1" }, { name = "Kick", id = KICK.id, isbus = "2 -1" }, KEYS })

    local text = channel_tracks.add_missing(song, template, CHANNELS)

    local tracks = tracks_of(text)
    assert.are.same({ "Drums", "Room", "Kick", "Keys" }, names(text))
    assert.are.same({ "1 1", "0 0", "2 -1", "0 0" },
      { tracks[1].isbus, tracks[2].isbus, tracks[3].isbus, tracks[4].isbus })
  end)

  it("moves the folder end to a missing last child", function()
    local template = project({
      { name = "Drums", isbus = "1 1" }, { name = "Kick", id = KICK.id }, { name = "Room", isbus = "2 -1" }, KEYS,
    })
    local song = project({ { name = "Drums", isbus = "1 1" }, { name = "Kick", id = KICK.id, isbus = "2 -1" }, KEYS })

    local text = channel_tracks.add_missing(song, template, CHANNELS)

    local tracks = tracks_of(text)
    assert.are.same({ "Drums", "Kick", "Room", "Keys" }, names(text))
    assert.are.same({ "1 1", "0 0", "2 -1", "0 0" },
      { tracks[1].isbus, tracks[2].isbus, tracks[3].isbus, tracks[4].isbus })
  end)

  it("adds a missing folder with its child, keeping the song's other tracks at their depth", function()
    local template = project({
      KICK, { name = "FX", isbus = "1 1" }, { name = "Reverb", isbus = "2 -1" }, KEYS,
    })
    local song = project({ KICK, KEYS })

    local text = channel_tracks.add_missing(song, template, CHANNELS)

    local tracks = tracks_of(text)
    assert.are.same({ "Kick", "FX", "Reverb", "Keys" }, names(text))
    assert.are.same({ "0 0", "1 1", "2 -1", "0 0" },
      { tracks[1].isbus, tracks[2].isbus, tracks[3].isbus, tracks[4].isbus })
  end)

  -- REAPER leaves the last folder open when its last child is the project's last track.
  local function open_drums(extra)
    local tracks = { KEYS, { name = "Drums", isbus = "1 1" }, { name = "Kick", id = KICK.id }, { name = "Ride" } }
    for _, t in ipairs(extra or {}) do
      tracks[#tracks + 1] = t
    end
    return tracks
  end

  local function depths(text)
    local out = {}
    for i, t in ipairs(tracks_of(text)) do
      out[i] = t.isbus
    end
    return out
  end

  it("adds a top-level track after a last folder left open, closing that folder", function()
    local template = project({ KEYS, { name = "Drums", isbus = "1 1" }, { name = "Kick", id = KICK.id },
      { name = "Ride", isbus = "2 -1" }, { name = "Reverb" } })
    local song = project(open_drums())

    local text = channel_tracks.add_missing(song, template, CHANNELS)

    assert.are.same({ "Keys", "Drums", "Kick", "Ride", "Reverb" }, names(text))
    assert.are.same({ "0 0", "1 1", "0 0", "2 -1", "0 0" }, depths(text))
  end)

  it("adds a last child into a last folder left open", function()
    local template = project(open_drums({ { name = "Room" } }))
    local song = project(open_drums())

    local text = channel_tracks.add_missing(song, template, CHANNELS)

    assert.are.same({ "Keys", "Drums", "Kick", "Ride", "Room" }, names(text))
    assert.are.same({ "0 0", "1 1", "0 0", "0 0", "2 -1" }, depths(text))
  end)

  it("adds a missing folder with its children after a last folder left open", function()
    local template = project({ KEYS, { name = "Drums", isbus = "1 1" }, { name = "Kick", id = KICK.id },
      { name = "Ride", isbus = "2 -1" }, { name = "FX", isbus = "1 1" }, { name = "Reverb" }, { name = "Delay", isbus = "2 -1" } })
    local song = project(open_drums())

    local text = channel_tracks.add_missing(song, template, CHANNELS)

    assert.are.same({ "Keys", "Drums", "Kick", "Ride", "FX", "Reverb", "Delay" }, names(text))
    assert.are.same({ "0 0", "1 1", "0 0", "2 -1", "1 1", "0 0", "2 -1" }, depths(text))
  end)

  it("appends a new channel's track at the top level after a last folder left open", function()
    local song = project(open_drums())
    local channels = { CHANNELS[1], CHANNELS[2], { id = "vox000000000", name = "Vox" } }

    local text, report = channel_tracks.update(song, channels, function() end, function() return false end)

    assert.are.equal("Vox", report.appended[1].name)
    assert.are.same({ "Keys", "Drums", "Kick", "Ride", "Vox" }, names(text))
    local d = depths(text)
    assert.are.same({ "0 0", "1 1", "0 0", "2 -1" }, { d[1], d[2], d[3], d[4] })
    assert.is_nil(d[5]) -- no ISBUS line: depth change 0
  end)

  it("puts a missing first track at the top", function()
    local template = project({ { name = "Click" }, KICK, KEYS })
    local song = project({ KICK, KEYS })

    local text = channel_tracks.add_missing(song, template, CHANNELS)

    assert.are.same({ "Click", "Kick", "Keys" }, names(text))
  end)

  it("adds a channel track deleted in the song, but not one whose channel is not in the list", function()
    local template = project({ KICK, KEYS, { name = "Old", id = "old000000000" } })
    local song = project({ KEYS })

    local text, added = channel_tracks.add_missing(song, template, CHANNELS)

    assert.are.same({ "Kick", "Keys" }, names(text))
    assert.are.equal(1, #added)
    assert.are.equal(KICK.id, added[1].channel.id)
  end)

  it("matches bus tracks by name, the n-th of a name with the n-th", function()
    local template = project({ KICK, { name = "Bus" }, { name = "Bus" }, KEYS })
    local song = project({ KICK, { name = "bus " }, KEYS })

    local text = channel_tracks.add_missing(song, template, CHANNELS)

    assert.are.same({ "Kick", "bus ", "Bus", "Keys" }, names(text))
  end)

  it("keeps tracks that exist only in the song and returns the same text if nothing is missing", function()
    local template = project({ KICK, KEYS })
    local song = project({ KICK, { name = "Song only" }, KEYS })

    local text, added = channel_tracks.add_missing(song, template, CHANNELS)

    assert.are.equal(song, text)
    assert.are.equal(0, #added)
  end)
end)

describe("Extract all songs with tracks missing in a song project", function()
  local SESSION_DIR = "D:/Gigs/2026-11-22_Wuerzburg"

  local function fixed_ids(ids)
    local i = 0
    return function()
      i = i + 1
      return ids[i]
    end
  end

  local function new_session()
    local host = fake_host.new()
    host.add_file(SESSION_DIR .. "/Recording/00000001.WAV", wav_bytes.build({ inputs = 4, sample_rate = 1000, frames = 3000 }))
    local s = assert(session.open(host, SESSION_DIR))
    local list = channel_list.new({ new_id = fixed_ids({ KICK.id, KEYS.id }) })
    channel_list.add(list, { name = "Kick", input = 1 })
    channel_list.add(list, { name = "Keys", left = 3, right = 4 })
    assert(channel_list.save(host, s.paths.channel_list, list))
    assert(overview.create(host, s))
    host.set_tab_regions(s.paths.overview, {
      { index = 1, name = "Opener", start_seconds = 0, end_seconds = 1 },
      { index = 2, name = "Ballad", start_seconds = 1, end_seconds = 2 },
    })
    return host, s, assert(songs.read(host, s))
  end

  local function project_of(s, result, number)
    return song_project.paths(s, result.songs[number]).project
  end

  it("adds a bus added to the template later to every song project, once", function()
    local host, s, result = new_session()
    host.add_file(s.paths.session_template, project({ KICK, KEYS }))
    for number = 1, 2 do
      assert(song_project.create(host, s, result, number, { open = false }))
      host.close_tab(project_of(s, result, number))
    end
    host.add_file(s.paths.session_template, project({ KICK, { name = "Reverb", lines = { "PEAKCOL 16576" } }, KEYS }))

    for number = 1, 2 do
      local _, report = assert(song_project.update(host, s, result, number))
      assert.is_true(report.changed)
      assert.are.equal("Reverb", report.added[1].name)
      assert.are.same({ "Kick", "Reverb", "Keys" }, names(host.file_content(project_of(s, result, number))))
    end
    assert.matches("Tracks of the session template added where missing: Reverb%.",
      channel_tracks.describe({ appended = {}, by_name = {}, unmatched = {}, added = { { name = "Reverb" } } }))

    local _, again = assert(song_project.update(host, s, result, 1))
    assert.is_false(again.changed)
    assert.are.equal(0, #again.added)
  end)

  it("gives a re-added channel track its channel file, rendering nothing", function()
    local host, s, result = new_session()
    host.add_file(s.paths.session_template, project({ KICK, KEYS }))
    assert(song_project.create(host, s, result, 1, { open = false }))
    local file = project_of(s, result, 1)
    host.close_tab(file)
    -- The user deleted the Kick track in this song.
    local text = host.file_content(file)
    local kept = {}
    local skip = false
    for line in text:gmatch("[^\n]+") do
      if line == "  <TRACK {KICK}" then
        skip = true
      end
      if not skip then
        kept[#kept + 1] = line
      end
      if skip and line == "  >" then
        skip = false
      end
    end
    host.add_file(file, table.concat(kept, "\n") .. "\n")
    host.render_jobs = {}

    local _, report = assert(song_project.update(host, s, result, 1))

    assert.are.equal(0, #host.render_jobs)
    assert.are.equal(0, #report.appended)
    local tracks = tracks_of(host.file_content(file))
    assert.are.same({ "Kick", "Keys" }, names(host.file_content(file)))
    assert.is_not_nil(find(tracks[1].all, "^FILE \"media/01 %- Kick%.wav\""))
  end)

  it("refuses a song project that needs the new track while it is open", function()
    local host, s, result = new_session()
    host.add_file(s.paths.session_template, project({ KICK, KEYS }))
    assert(song_project.create(host, s, result, 1, { open = true }))
    host.add_file(s.paths.session_template, project({ KICK, { name = "Reverb" }, KEYS }))

    local ok, err = song_project.update(host, s, result, 1)

    assert.is_nil(ok)
    assert.matches("Close its tab", err)
  end)
end)
