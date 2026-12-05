local fake_host = require("tests.support.fake_host")
local wav_bytes = require("tests.support.wav_bytes")
local rpp_reader = require("tests.support.rpp_reader")
local session = require("ReaperControl.session")
local overview = require("ReaperControl.overview")
local songs = require("ReaperControl.songs")
local song_project = require("ReaperControl.song_project")
local channel_list = require("ReaperControl.channel_list")
local extraction = require("ReaperControl.extraction")
local rpp = require("ReaperControl.rpp")

local SESSION_DIR = "D:/Gigs/2026-11-22_Wuerzburg"
local OVERVIEW = SESSION_DIR .. "/Overview.rpp"
local SONGS = SESSION_DIR .. "/Songs"
local LIST = SESSION_DIR .. "/Songs.RPL"
local KEY = song_project.CHANNEL_ID_KEY

local function dir_of(name)
  return SONGS .. "/" .. name
end

local function project_of(name)
  return ("%s/%s/%s.rpp"):format(SONGS, name, name)
end

local function media_of(name)
  return dir_of(name) .. "/media"
end

local REGIONS = {
  { "Opener", 0, 1 },
  { "Ballad", 1, 2.5 },
}

-- A session (4 inputs, 1000 Hz, 3 s) whose every sample value tells where it came
-- from, the channels Kick (1) and Keys (3/4), and the song regions `regions`.
local function new_session(regions)
  local host = fake_host.new()
  host.add_file(SESSION_DIR .. "/Recording/00000001.WAV", wav_bytes.build({
    inputs = 4, sample_rate = 1000, frames = 3000, bit_depth = 16,
    sample = function(frame, input)
      return (frame * 7 + input * 3001) % 30000
    end,
  }))
  local s = assert(session.open(host, SESSION_DIR))
  local list = channel_list.new()
  channel_list.add(list, { name = "Kick", input = 1 })
  channel_list.add(list, { name = "Keys", left = 3, right = 4 })
  assert(channel_list.save(host, s.paths.channel_list, list))
  assert(overview.create(host, s))
  local session_ = { host = host, s = s, list = list }
  function session_.set_regions(rs)
    local r = {}
    for i, region in ipairs(rs) do
      r[i] = { index = i, name = region[1], start_seconds = region[2], end_seconds = region[3] }
    end
    host.set_tab_regions(OVERVIEW, r)
  end
  function session_.songs()
    return assert(songs.read(host, s))
  end
  function session_.save_list()
    assert(channel_list.save(host, s.paths.channel_list, list))
  end
  session_.set_regions(regions or REGIONS)
  return session_
end

-- Creates the song projects of all songs, closed in REAPER as after a restart.
local function create_all(t)
  local result = t.songs()
  for number, song in ipairs(result.songs) do
    assert(song_project.create(t.host, t.s, result, number, { open = false }))
    t.host.close_tab(project_of(song_project.name(song)))
  end
  t.host.render_jobs = {}
end

local function update(t, number)
  return song_project.update(t.host, t.s, t.songs(), number)
end

-- The output files of every render since the last reset.
local function rendered(t)
  local files = {}
  for _, job in ipairs(t.host.render_jobs) do
    for _, file in ipairs(job.files) do
      files[#files + 1] = file.path
    end
  end
  return files
end

-- A song project as the user has mixed it: the Kick track got volume, pan, FX and a
-- send, and a click track with other media was added after it.
local function mixed(t, name)
  local text = t.host.file_content(project_of(name))
  text = text:gsub('(NAME "Kick"\n)', '%1    VOLPAN 0.5 -0.3 -1 -1 1\n    <FXCHAIN\n      <VST "VST: ReaComp (Cockos)" reacomp.dll 0 "" 1919247213\n        ZXF1cu5e7f4AAAAA\n      >\n    >\n', 1)
  text = text:gsub('(\n  >\n)', '%1  <TRACK\n    NAME "Click"\n    <ITEM\n      POSITION 0\n      <SOURCE WAVE\n        FILE "D:/Samples/click.wav"\n      >\n    >\n  >\n', 1)
  t.host.add_file(project_of(name), text)
  return text
end

describe("re-running extraction", function()
  it("changes nothing and renders nothing when everything is up to date", function()
    local t = new_session()
    create_all(t)
    local before = t.host.file_content(project_of("02 - Ballad"))

    local project, report = assert(update(t, 2))

    assert.are.equal(project_of("02 - Ballad"), project)
    assert.is_false(report.changed)
    assert.are.same({}, report.extracted)
    assert.are.same({}, t.host.render_jobs)
    assert.are.equal(before, t.host.file_content(project_of("02 - Ballad")))
  end)

  it("after a region change replaces only that song's channel files", function()
    local t = new_session()
    create_all(t)
    t.set_regions({ { "Opener", 0, 1 }, { "Ballad", 1.2, 2.8 } })

    assert(update(t, 1))
    local _, report = assert(update(t, 2))

    assert.are.same({ media_of("02 - Ballad") .. "/01 - Kick.wav", media_of("02 - Ballad") .. "/02 - Keys.wav" }, rendered(t))
    assert.are.equal(2, #report.extracted)
    local job = t.host.render_jobs[1]
    assert.are.same({ 1600, 1200 }, { job.frames, job.segments[1].offset })
    local tracks = rpp_reader.read(t.host.file_content(project_of("02 - Ballad"))).tracks
    assert.are.same({ { position = 0, length = 1.6, name = "01 - Kick.wav", file = "media/01 - Kick.wav" } }, tracks[1].items)
    -- The new files hold the moved region.
    local plan = extraction.plan(t.s, t.list, t.songs().songs[2], media_of("02 - Ballad"))
    assert(extraction.verify(t.host, t.s, plan, plan.files[2]))
  end)

  it("leaves every mix setting and other media as they are, replacing only the song's own items", function()
    local t = new_session()
    create_all(t)
    local before = mixed(t, "02 - Ballad")
    -- The user split the Kick item in two.
    before = before:gsub("(    <ITEM\n.-\n    >\n)", "%1%1", 1)
    t.host.add_file(project_of("02 - Ballad"), before)
    t.set_regions({ { "Opener", 0, 1 }, { "Ballad", 1.2, 2.8 } })

    assert(update(t, 2))

    local after = t.host.file_content(project_of("02 - Ballad"))
    assert.are.equal(rpp.without_blocks(before, "ITEM"), rpp.without_blocks(after, "ITEM"))
    local tracks = rpp_reader.read(after).tracks
    assert.are.equal(1, #tracks[1].items)
    assert.are.equal(1.6, tracks[1].items[1].length)
    assert.are.same({ "D:/Samples/click.wav" }, { tracks[2].items[1].file })
  end)

  it("appends a track for a newly added channel to every song project, rendering only its files", function()
    local t = new_session()
    create_all(t)
    local before = mixed(t, "01 - Opener")
    local vox = channel_list.add(t.list, { name = "Vox", input = 2 })
    t.save_list()

    local _, report1 = assert(update(t, 1))
    local _, report2 = assert(update(t, 2))

    assert.are.same({ media_of("01 - Opener") .. "/03 - Vox.wav", media_of("02 - Ballad") .. "/03 - Vox.wav" }, rendered(t))
    assert.are.same({ "Vox" }, { report1.appended[1].name })
    assert.are.same({ "Vox" }, { report2.appended[1].name })
    local after = t.host.file_content(project_of("01 - Opener"))
    local tracks = rpp_reader.read(after).tracks
    assert.are.equal("Vox", tracks[4].name)
    assert.are.equal(vox.id, tracks[4].ext[KEY])
    assert.are.equal("media/03 - Vox.wav", tracks[4].items[1].file)
    -- Everything before the new track is as it was.
    assert.are.equal(before:sub(1, -3), after:sub(1, #before - 2))
  end)

  it("re-extracts only a channel whose inputs changed, under its file name", function()
    local t = new_session()
    create_all(t)
    channel_list.update(t.list, t.list.channels[2].id, { left = 4, right = 2 })
    t.save_list()

    local _, report = assert(update(t, 1))

    assert.are.same({ media_of("01 - Opener") .. "/02 - Keys.wav" }, rendered(t))
    assert.are.same({ { 4, 2 } }, { t.host.render_jobs[1].files[1].inputs })
    assert.are.equal("Keys", report.extracted[1].name)
  end)

  it("renders nothing after a channel is renamed or moved", function()
    local t = new_session()
    create_all(t)
    channel_list.update(t.list, t.list.channels[1].id, { name = "Bass Drum" })
    channel_list.move(t.list, t.list.channels[1].id, 1)
    t.save_list()

    local _, report = assert(update(t, 1))

    assert.is_false(report.changed)
    assert.are.same({}, t.host.render_jobs)
  end)

  it("never replaces a file that belongs to another channel", function()
    local t = new_session()
    create_all(t)
    -- Kick is removed; a new channel takes its place and name (and so its track, by name).
    channel_list.remove(t.list, t.list.channels[1].id)
    channel_list.add(t.list, { name = "Kick", input = 2 })
    channel_list.move(t.list, t.list.channels[2].id, -1)
    t.save_list()

    local _, report = assert(update(t, 1))

    assert.are.same({ media_of("01 - Opener") .. "/01 - Kick (2).wav" }, rendered(t))
    assert.are.same({ "Kick" }, { report.by_name[1].name })
    assert.is_not_nil(t.host.file_content(media_of("01 - Opener") .. "/01 - Kick.wav"))
  end)

  it("recognises items whose file REAPER saved with an absolute path", function()
    local t = new_session()
    create_all(t)
    local text = t.host.file_content(project_of("01 - Opener")):gsub('FILE "media/', 'FILE "' .. media_of("01 - Opener"):gsub("/", "\\") .. '\\')
    t.host.add_file(project_of("01 - Opener"), text)
    t.set_regions({ { "Opener", 0.5, 1 }, { "Ballad", 1, 2.5 } })

    assert(update(t, 1))

    local tracks = rpp_reader.read(t.host.file_content(project_of("01 - Opener"))).tracks
    assert.are.same({ "media/01 - Kick.wav" }, { tracks[1].items[1].file })
    assert.are.equal(1, #tracks[1].items)
  end)

  it("refuses to change a song project that is open in REAPER, but checks it", function()
    local t = new_session()
    create_all(t)
    t.host.open_project(project_of("02 - Ballad"))

    assert(update(t, 2))
    t.set_regions({ { "Opener", 0, 1 }, { "Ballad", 1.2, 2.8 } })
    local ok, err = update(t, 2)

    assert.is_nil(ok)
    assert.truthy(err:find("Close its tab", 1, true))
    assert.are.same({}, t.host.render_jobs)
  end)

  it("needs the song's project", function()
    local t = new_session()

    local ok, err = update(t, 1)

    assert.is_nil(ok)
    assert.truthy(err:find("no song project", 1, true))
  end)
end)

describe("song projects made before the extraction record", function()
  it("checks the files against the chunks instead, and then records them", function()
    local t = new_session()
    create_all(t)
    local record = media_of("01 - Opener") .. "/" .. extraction.RECORD_FILE
    t.host.remove_file(record)

    local _, report = assert(update(t, 1))

    assert.is_false(report.changed)
    assert.are.same({}, t.host.render_jobs)
    assert.is_not_nil(t.host.file_content(record))
  end)

  it("re-extracts files that no longer match the region", function()
    local t = new_session()
    create_all(t)
    t.host.remove_file(media_of("02 - Ballad") .. "/" .. extraction.RECORD_FILE)
    t.set_regions({ { "Opener", 0, 1 }, { "Ballad", 1.001, 2.501 } })

    assert(update(t, 2))

    assert.are.same({ media_of("02 - Ballad") .. "/01 - Kick.wav", media_of("02 - Ballad") .. "/02 - Keys.wav" }, rendered(t))
  end)
end)

describe("the project list Songs.RPL", function()
  it("lists every existing song project in song order", function()
    local t = new_session({ { "Opener", 0, 1 }, { "Ballad", 1, 2 }, { "Encore", 2, 3 } })
    local result = t.songs()

    assert(song_project.create(t.host, t.s, result, 3, { open = false }))
    assert.are.equal(project_of("03 - Encore") .. "\n", t.host.file_content(LIST))
    assert(song_project.create(t.host, t.s, result, 1, { open = false }))

    assert.are.equal(project_of("01 - Opener") .. "\n" .. project_of("03 - Encore") .. "\n", t.host.file_content(LIST))
    assert.are.equal(LIST, t.s.paths.song_list)
  end)

  it("is rewritten when song projects are re-extracted", function()
    local t = new_session()
    create_all(t)
    t.host.add_file(LIST, "old")

    assert(update(t, 2))

    assert.are.equal(project_of("01 - Opener") .. "\n" .. project_of("02 - Ballad") .. "\n", t.host.file_content(LIST))
  end)
end)

describe("opening all song projects", function()
  it("opens every existing song project in song order", function()
    local t = new_session({ { "Opener", 0, 1 }, { "Ballad", 1, 2 }, { "Encore", 2, 3 } })
    local result = t.songs()
    assert(song_project.create(t.host, t.s, result, 3, { open = false }))
    assert(song_project.create(t.host, t.s, result, 1, { open = false }))

    local count = song_project.open_all(t.host, t.s, result)

    assert.are.equal(2, count)
    assert.are.same({ OVERVIEW, project_of("01 - Opener"), project_of("03 - Encore") }, t.host.opened_projects)
  end)
end)

describe("song project folders that match no song", function()
  it("are listed, e.g. after a song was renamed", function()
    local t = new_session()
    create_all(t)
    t.set_regions({ { "Opener", 0, 1 }, { "Slow Ballad", 1, 2.5 } })

    assert.are.same({ "02 - Ballad" }, song_project.orphans(t.host, t.s, t.songs()))
  end)
end)
