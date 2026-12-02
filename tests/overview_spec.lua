local fake_host = require("tests.support.fake_host")
local wav_bytes = require("tests.support.wav_bytes")
local rpp_reader = require("tests.support.rpp_reader")
local session = require("ReaperControl.session")
local overview = require("ReaperControl.overview")
local channel_list = require("ReaperControl.channel_list")

local FIXTURES = "tests/fixtures/x-live/2026-11-22_Wuerzburg/"
local SESSION_DIR = "D:/Gigs/2026-11-22_Wuerzburg"
local RECORDING = SESSION_DIR .. "/Recording"
local OVERVIEW = SESSION_DIR .. "/Overview.rpp"

-- Saves a channel list made of `channels` (fields as for channel_list.add) for session `s`.
local function save_channels(host, s, channels)
  local list = channel_list.new()
  for _, fields in ipairs(channels) do
    channel_list.add(list, fields)
  end
  assert(channel_list.save(host, s.paths.channel_list, list))
end

local DEFAULT_CHANNELS = { { name = "Kick", input = 1 } }

-- The real example chunks, with a saved channel list (`channels` or a single channel).
local function real_session(channels)
  local host = fake_host.new()
  host.add_disk_file(RECORDING .. "/00000001.WAV", FIXTURES .. "00000001.WAV")
  host.add_disk_file(RECORDING .. "/00000002.WAV", FIXTURES .. "00000002.WAV")
  local s = assert(session.open(host, SESSION_DIR))
  save_channels(host, s, channels or DEFAULT_CHANNELS)
  return host, s
end

local function read_overview(host)
  return rpp_reader.read(assert(host.file_content(OVERVIEW)))
end

describe("creating the overview project", function()
  it("places the real example chunks back to back on one track", function()
    local host, s = real_session()

    assert(overview.create(host, s))

    local project = read_overview(host)
    local items = project.tracks[1].items
    assert.are.equal(2, #items)
    assert.are.same({ position = 0, length = 3, name = "00000001.WAV", file = "Recording/00000001.WAV" }, items[1])
    assert.are.same({ position = 3, length = 3, name = "00000002.WAV", file = "Recording/00000002.WAV" }, items[2])
  end)

  it("puts the session recording on the first track, with no items on other tracks", function()
    local host, s = real_session()

    assert(overview.create(host, s))

    local tracks = read_overview(host).tracks
    assert.are.equal("Session recording", tracks[1].name)
    for i = 2, #tracks do
      assert.are.same({}, tracks[i].items)
    end
  end)

  it("places every chunk at its offset with no gaps or overlaps", function()
    local host = fake_host.new()
    -- Odd frame counts at 48 kHz, so positions are not round numbers.
    host.add_file(RECORDING .. "/00000001.WAV", wav_bytes.build({ sample_rate = 48000, frames = 48001 }))
    host.add_file(RECORDING .. "/00000002.WAV", wav_bytes.build({ sample_rate = 48000, frames = 1237 }))
    host.add_file(RECORDING .. "/00000003.WAV", wav_bytes.build({ sample_rate = 48000, frames = 999 }))
    local s = assert(session.open(host, SESSION_DIR))
    save_channels(host, s, DEFAULT_CHANNELS)

    assert(overview.create(host, s))

    -- Compared in frames; far below one sample is exact enough for REAPER.
    local function frames(seconds)
      return seconds * 48000
    end
    local TOLERANCE = 1e-6

    local items = read_overview(host).tracks[1].items
    assert.are.equal(3, #items)
    assert.are.equal(0, items[1].position)
    for i, item in ipairs(items) do
      local chunk = s.chunks[i]
      assert.near(chunk.offset_frames, frames(item.position), TOLERANCE)
      assert.near(chunk.frames, frames(item.length), TOLERANCE)
      if i > 1 then
        local previous = items[i - 1]
        assert.near(frames(previous.position + previous.length), frames(item.position), TOLERANCE)
      end
    end
    local last = items[#items]
    assert.near(s.total_frames, frames(last.position + last.length), TOLERANCE)
  end)

  it("gives the track one channel per input and uses the session sample rate", function()
    local host, s = real_session()

    assert(overview.create(host, s))

    local project = read_overview(host)
    assert.are.equal(32, project.tracks[1].channels)
    assert.are.equal("Session recording", project.tracks[1].name)
    assert.are.equal(44100, project.sample_rate)
    assert.is_true(project.use_sample_rate)
  end)

  it("refers to the chunks in Recording/ relative to the session folder", function()
    local host, s = real_session()

    assert(overview.create(host, s))

    for _, item in ipairs(read_overview(host).tracks[1].items) do
      assert.is_not_nil(host.read_file(SESSION_DIR .. "/" .. item.file, 0, 4), item.file)
    end
  end)

  it("opens the new overview project in REAPER", function()
    local host, s = real_session()

    assert(overview.create(host, s))

    assert.are.same({ OVERVIEW }, host.opened_projects)
  end)

  it("writes only the overview project file", function()
    local host, s = real_session()
    local before = #host.writes

    assert(overview.create(host, s))

    assert.are.same({ { op = "write_file", path = OVERVIEW } }, { table.unpack(host.writes, before + 1) })
  end)

  it("never overwrites an existing overview project", function()
    local host, s = real_session()
    host.add_file(OVERVIEW, "my regions")

    local ok, err = overview.create(host, s)

    assert.is_nil(ok)
    assert.truthy(err:find("already exists", 1, true))
    assert.are.equal("my regions", host.file_content(OVERVIEW))
    assert.are.same({}, host.opened_projects)
  end)

  it("knows whether it exists", function()
    local host, s = real_session()
    assert.is_false(overview.exists(host, s))

    assert(overview.create(host, s))

    assert.is_true(overview.exists(host, s))
  end)
end)

describe("the overview project's listening mix", function()
  local CHANNELS = {
    { name = "Kick", input = 1 },
    { name = "Keys", left = 7, right = 12 },
    { name = "Vocals", input = 32 },
  }

  local function tracks_after_create(channels)
    local host, s = real_session(channels)
    assert(overview.create(host, s))
    return read_overview(host).tracks
  end

  it("does not send the session recording track to the master, which would play only inputs 1/2", function()
    local tracks = tracks_after_create(CHANNELS)

    assert.is_false(tracks[1].master_send)
  end)

  it("has one track per channel, in channel list order, named after the channel", function()
    local tracks = tracks_after_create(CHANNELS)

    assert.are.equal(1 + #CHANNELS, #tracks)
    assert.are.same({ "Kick", "Keys", "Vocals" }, { tracks[2].name, tracks[3].name, tracks[4].name })
    for i = 2, #tracks do
      assert.is_true(tracks[i].master_send)
      assert.are.equal(2, tracks[i].channels)
    end
  end)

  it("feeds a mono channel its input from the session recording, centred, at unity gain", function()
    local tracks = tracks_after_create(CHANNELS)

    assert.are.same({ { from_track = 1, input = 1, pan = 0, volume = 1, to_channels = 0 } }, tracks[2].receives)
    assert.are.same({ { from_track = 1, input = 32, pan = 0, volume = 1, to_channels = 0 } }, tracks[4].receives)
  end)

  it("feeds a stereo channel its left and right inputs, panned hard left and right", function()
    local tracks = tracks_after_create(CHANNELS)

    assert.are.same({
      { from_track = 1, input = 7, pan = -1, volume = 1, to_channels = 0 },
      { from_track = 1, input = 12, pan = 1, volume = 1, to_channels = 0 },
    }, tracks[3].receives)
  end)

  it("keeps channel names with quotes intact", function()
    local tracks = tracks_after_create({ { name = 'Vox "lead"', input = 3 } })

    assert.are.equal('Vox "lead"', tracks[2].name)
  end)

  it("needs a saved channel list", function()
    local host = fake_host.new()
    host.add_disk_file(RECORDING .. "/00000001.WAV", FIXTURES .. "00000001.WAV")
    local s = assert(session.open(host, SESSION_DIR))

    local ok, err = overview.create(host, s)

    assert.is_nil(ok)
    assert.truthy(err:find("channel list", 1, true))
    assert.is_nil(host.file_content(OVERVIEW))
    assert.are.same({}, host.opened_projects)
  end)

  it("needs a channel list with at least one channel", function()
    local host, s = real_session({})

    local ok, err = overview.create(host, s)

    assert.is_nil(ok)
    assert.truthy(err:find("channel list", 1, true))
    assert.is_nil(host.file_content(OVERVIEW))
  end)

  it("refuses an invalid channel list and names the problem", function()
    local host, s = real_session({ { name = "Kick", input = 1 }, { name = "Snare", input = 99 } })

    local ok, err = overview.create(host, s)

    assert.is_nil(ok)
    assert.truthy(err:find("input 99", 1, true))
    assert.is_nil(host.file_content(OVERVIEW))
  end)
end)

describe("opening the overview project", function()
  it("opens the existing file in REAPER", function()
    local host, s = real_session()
    host.add_file(OVERVIEW, "")

    assert(overview.open(host, s))

    assert.are.same({ OVERVIEW }, host.opened_projects)
  end)

  it("asks to create it first when it does not exist", function()
    local host, s = real_session()

    local ok, err = overview.open(host, s)

    assert.is_nil(ok)
    assert.truthy(err:find("Create it first", 1, true))
    assert.are.same({}, host.opened_projects)
  end)
end)
