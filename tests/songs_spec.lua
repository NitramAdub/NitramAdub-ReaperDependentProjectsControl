local fake_host = require("tests.support.fake_host")
local wav_bytes = require("tests.support.wav_bytes")
local session = require("ReaperControl.session")
local overview = require("ReaperControl.overview")
local songs = require("ReaperControl.songs")
local channel_list = require("ReaperControl.channel_list")

local SESSION_DIR = "D:/Gigs/2026-11-22_Wuerzburg"
local OVERVIEW = SESSION_DIR .. "/Overview.rpp"

local function new_session()
  local host = fake_host.new()
  host.add_file(SESSION_DIR .. "/Recording/00000001.WAV", wav_bytes.build())
  local s = assert(session.open(host, SESSION_DIR))
  local list = channel_list.new()
  channel_list.add(list, { name = "Kick", input = 1 })
  assert(channel_list.save(host, s.paths.channel_list, list))
  return host, s
end

-- A session whose overview project is open in a REAPER tab holding `regions`.
local function session_with_regions(regions)
  local host, s = new_session()
  assert(overview.create(host, s))
  host.set_tab_regions(OVERVIEW, regions)
  return host, s
end

local function region(index, name, start_seconds, end_seconds)
  return { index = index, name = name, start_seconds = start_seconds, end_seconds = end_seconds }
end

local function names(result)
  local list = {}
  for i, song in ipairs(result.songs) do
    list[i] = song.number .. " " .. song.name
  end
  return list
end

describe("reading songs", function()
  it("lists regions as songs, numbered by position and named after the region", function()
    local host, s = session_with_regions({
      region(1, "Encore", 600, 800),
      region(2, "Opener", 10, 200),
      region(3, "Ballad", 250, 500),
    })

    local result = assert(songs.read(host, s))

    assert.are.same({}, result.errors)
    assert.are.same({ "1 Opener", "2 Ballad", "3 Encore" }, names(result))
    assert.are.same({ number = 1, name = "Opener", start_seconds = 10, end_seconds = 200, length_seconds = 190 },
      result.songs[1])
  end)

  it("has no songs before any region is marked", function()
    local host, s = session_with_regions({})

    local result = assert(songs.read(host, s))

    assert.are.same({}, result.songs)
    assert.are.same({}, result.errors)
  end)

  it("picks up regions changed in the overview project when read again", function()
    local host, s = session_with_regions({ region(1, "Opener", 10, 200) })
    assert.are.same({ "1 Opener" }, names(assert(songs.read(host, s))))

    host.set_tab_regions(OVERVIEW, { region(1, "Opener", 10, 200), region(2, "Intro", 0, 9) })

    assert.are.same({ "1 Intro", "2 Opener" }, names(assert(songs.read(host, s))))
  end)

  it("trims spaces around region names", function()
    local host, s = session_with_regions({ region(1, "  Opener ", 10, 200) })

    assert.are.same({ "1 Opener" }, names(assert(songs.read(host, s))))
  end)

  it("asks for the overview project when there is none", function()
    local host, s = new_session()

    local result, err = songs.read(host, s)

    assert.is_nil(result)
    assert.truthy(err:find("no overview project", 1, true))
  end)

  describe("from the saved file when the overview project is not open in REAPER", function()
    it("reads the regions saved in it, ignoring plain markers", function()
      local host, s = new_session()
      host.add_file(OVERVIEW, table.concat({
        '<REAPER_PROJECT 0.1 "7.0" 0',
        '  MARKER 1 10 "Opener" 1 0 1 R {AAA} 0',
        "  MARKER 5 20 cue 0 0 1 B {BBB} 0",
        "  MARKER 2 250 Ballad 1 0 1 R {CCC} 0",
        '  MARKER 1 200 "" 1',
        '  MARKER 2 500 "" 1',
        "  MARKER 3 600 'Say \"Hi\"' 1 0 1 R {DDD} 0",
        '  MARKER 3 800 "" 1',
        ">",
      }, "\n"))

      local result = assert(songs.read(host, s))

      assert.are.same({}, result.errors)
      assert.are.same({ '1 Opener', '2 Ballad', '3 Say "Hi"' }, names(result))
      assert.are.same({ 10, 200 }, { result.songs[1].start_seconds, result.songs[1].end_seconds })
      assert.are.same({ 250, 500 }, { result.songs[2].start_seconds, result.songs[2].end_seconds })
      assert.are.same({}, host.opened_projects)
    end)
  end)

  describe("reports regions that cannot be songs", function()
    it("a region without a name", function()
      local host, s = session_with_regions({ region(1, "Opener", 10, 200), region(7, "  ", 250, 500) })

      local result = assert(songs.read(host, s))

      assert.are.equal(1, #result.errors)
      assert.truthy(result.errors[1]:find("Region 7", 1, true))
      assert.truthy(result.errors[1]:find("no name", 1, true))
      assert.truthy(result.errors[1]:find("0:04:10.0", 1, true))
    end)

    it("two overlapping regions", function()
      local host, s = session_with_regions({ region(1, "Opener", 10, 260), region(2, "Ballad", 250, 500) })

      local result = assert(songs.read(host, s))

      assert.are.equal(1, #result.errors)
      assert.truthy(result.errors[1]:find('"Opener"', 1, true))
      assert.truthy(result.errors[1]:find('"Ballad"', 1, true))
      assert.truthy(result.errors[1]:find("overlap", 1, true))
    end)

    it("a region overlapping one that started earlier and ends later", function()
      local host, s = session_with_regions({
        region(1, "Long jam", 0, 1000),
        region(2, "Inside", 100, 200),
        region(3, "Also inside", 300, 400),
      })

      local result = assert(songs.read(host, s))

      assert.are.equal(2, #result.errors)
      assert.truthy(result.errors[1]:find('"Long jam"', 1, true) and result.errors[1]:find('"Inside"', 1, true))
      assert.truthy(result.errors[2]:find('"Long jam"', 1, true) and result.errors[2]:find('"Also inside"', 1, true))
    end)

    it("but not regions that only touch", function()
      local host, s = session_with_regions({ region(1, "Opener", 10, 250), region(2, "Ballad", 250, 500) })

      assert.are.same({}, assert(songs.read(host, s)).errors)
    end)
  end)
end)
