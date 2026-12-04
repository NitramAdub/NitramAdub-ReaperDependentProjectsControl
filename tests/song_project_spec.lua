local fake_host = require("tests.support.fake_host")
local wav_bytes = require("tests.support.wav_bytes")
local rpp_reader = require("tests.support.rpp_reader")
local session = require("ReaperControl.session")
local overview = require("ReaperControl.overview")
local songs = require("ReaperControl.songs")
local song_project = require("ReaperControl.song_project")
local channel_list = require("ReaperControl.channel_list")
local wav = require("ReaperControl.wav")

local FIXTURES = "tests/fixtures/x-live/2026-11-22_Wuerzburg/"
local SESSION_DIR = "D:/Gigs/2026-11-22_Wuerzburg"
local RECORDING = SESSION_DIR .. "/Recording"
local OVERVIEW = SESSION_DIR .. "/Overview.rpp"

-- Synthetic chunks: RATE frames per second, every sample value tells where it came
-- from, so a channel file can be compared with what it must hold.
local RATE = 1000
local INPUTS = 8
local CHUNK_FRAMES = { 1000, 1500, 700 }

-- The sample value of `input` at frame `frame` of the session recording: different for
-- every input and neighbouring frame, and small enough for 16-bit files.
local function value(frame, input)
  return (frame * 37 + input * 1000) % 60000 - 30000
end

local function chunk_file(first_frame, frames, bit_depth)
  return wav_bytes.build({
    inputs = INPUTS,
    sample_rate = RATE,
    bit_depth = bit_depth or 32,
    frames = frames,
    junk = 20,
    sample = function(frame, input)
      return value(first_frame + frame, input)
    end,
  })
end

local DEFAULT_CHANNELS = {
  { name = "Kick", input = 1 },
  { name = "Keys", left = 7, right = 3 },
  { name = "Vox", input = 8 },
}

-- A session with the synthetic chunks, a saved channel list, and an overview project
-- open in a tab holding `regions` ({ name, start_seconds, end_seconds }).
local function new_session(options)
  options = options or {}
  local host = fake_host.new({ render_fault = options.render_fault })
  local first = 0
  for i, frames in ipairs(CHUNK_FRAMES) do
    host.add_file(("%s/%08d.WAV"):format(RECORDING, i), chunk_file(first, frames, options.bit_depth))
    first = first + frames
  end
  local s = assert(session.open(host, SESSION_DIR))
  local list = channel_list.new()
  for _, fields in ipairs(options.channels or DEFAULT_CHANNELS) do
    channel_list.add(list, fields)
  end
  assert(channel_list.save(host, s.paths.channel_list, list))
  assert(overview.create(host, s))
  local regions = {}
  for i, r in ipairs(options.regions or { { "Opener", 0.25, 1.75 } }) do
    regions[i] = { index = i, name = r[1], start_seconds = r[2], end_seconds = r[3] }
  end
  host.set_tab_regions(OVERVIEW, regions)
  return host, s, list
end

local function read_songs(host, s)
  return assert(songs.read(host, s))
end

local function create(host, s, number)
  return song_project.create(host, s, read_songs(host, s), number or 1)
end

-- The samples of a channel file: { { left, right? }, ... } per frame, and its format.
local function channel_file_samples(host, file)
  local fmt = assert(wav.read_format(host, file))
  local bytes = fmt.bit_depth // 8
  local data = host.read_file(file, fmt.data_offset, fmt.frames * fmt.inputs * bytes)
  local frames = {}
  local pos = 1
  for f = 1, fmt.frames do
    local frame = {}
    for c = 1, fmt.inputs do
      frame[c], pos = string.unpack("<i" .. bytes, data, pos)
    end
    frames[f] = frame
  end
  return frames, fmt
end

-- What a channel file of `inputs` must hold for session frames first .. first + count - 1.
local function expected_samples(first, count, inputs)
  local frames = {}
  for f = 1, count do
    local frame = {}
    for c, input in ipairs(inputs) do
      frame[c] = value(first + f - 1, input)
    end
    frames[f] = frame
  end
  return frames
end

local SONG_DIR = SESSION_DIR .. "/Songs/01 - Opener"
local PROJECT = SONG_DIR .. "/01 - Opener.rpp"
local MEDIA = SONG_DIR .. "/media"

describe("creating a song project", function()
  it("follows the session folder layout: Songs/NN - <song>/NN - <song>.rpp with media/", function()
    local host, s = new_session()

    local project = assert(create(host, s))

    assert.are.equal(PROJECT, project)
    assert.is_not_nil(host.file_content(PROJECT))
    assert.is_true(host.has_dir(MEDIA))
    assert.is_not_nil(host.file_content(MEDIA .. "/01 - Kick.wav"))
    assert.is_not_nil(host.file_content(MEDIA .. "/02 - Keys.wav"))
    assert.is_not_nil(host.file_content(MEDIA .. "/03 - Vox.wav"))
  end)

  it("writes channel files in the session's sample rate and bit depth, mono or 2-channel", function()
    for _, bit_depth in ipairs({ 16, 24, 32 }) do
      local host, s = new_session({ bit_depth = bit_depth })

      assert(create(host, s))

      local _, kick = channel_file_samples(host, MEDIA .. "/01 - Kick.wav")
      local _, keys = channel_file_samples(host, MEDIA .. "/02 - Keys.wav")
      assert.are.same({ 1, RATE, bit_depth }, { kick.inputs, kick.sample_rate, kick.bit_depth })
      assert.are.same({ 2, RATE, bit_depth }, { keys.inputs, keys.sample_rate, keys.bit_depth })
    end
  end)

  it("asks REAPER to render the song's stretch of every chunk it touches, with the session format", function()
    local host, s = new_session({ regions = { { "Opener", 0.25, 1.75 } } })

    assert(create(host, s))

    local job = host.render_jobs[1]
    assert.are.same({ RATE, 32, INPUTS, 1500 }, { job.sample_rate, job.bit_depth, job.source_inputs, job.frames })
    assert.are.same({
      { path = RECORDING .. "/00000001.WAV", position = 0, offset = 250, frames = 750 },
      { path = RECORDING .. "/00000002.WAV", position = 750, offset = 0, frames = 750 },
    }, job.segments)
    assert.are.same({
      { path = MEDIA .. "/01 - Kick.wav", inputs = { 1 } },
      { path = MEDIA .. "/02 - Keys.wav", inputs = { 7, 3 } },
      { path = MEDIA .. "/03 - Vox.wav", inputs = { 8 } },
    }, job.files)
  end)

  it("gives each channel file exactly the song's region of its input, across a chunk boundary", function()
    local host, s = new_session({ regions = { { "Opener", 0.25, 1.75 } } })

    assert(create(host, s))

    local kick = channel_file_samples(host, MEDIA .. "/01 - Kick.wav")
    assert.are.equal(1500, #kick)
    assert.are.same(expected_samples(250, 1500, { 1 }), kick)
  end)

  it("gives a stereo channel's file left and right from the inputs named in the channel list", function()
    local host, s = new_session()

    assert(create(host, s))

    assert.are.same(expected_samples(250, 1500, { 7, 3 }), channel_file_samples(host, MEDIA .. "/02 - Keys.wav"))
  end)

  it("covers a song spanning three chunks", function()
    local host, s = new_session({ regions = { { "Long", 0.9, 2.6 } } })

    assert(create(host, s))

    assert.are.same({ 900, 1500, 100 }, {
      host.render_jobs[1].segments[1].offset,
      host.render_jobs[1].segments[2].frames,
      host.render_jobs[1].segments[3].frames,
    })
    local vox = channel_file_samples(host, SESSION_DIR .. "/Songs/01 - Long/media/03 - Vox.wav")
    assert.are.same(expected_samples(900, 1700, { 8 }), vox)
  end)

  it("rounds region edges to the nearest frame", function()
    local host, s = new_session({ regions = { { "Opener", 0.2504, 0.7496 } } })

    assert(create(host, s))

    assert.are.same(expected_samples(250, 500, { 1 }), channel_file_samples(host, MEDIA .. "/01 - Kick.wav"))
  end)

  it("cuts the real example chunks across their boundary", function()
    local host = fake_host.new()
    host.add_disk_file(RECORDING .. "/00000001.WAV", FIXTURES .. "00000001.WAV")
    host.add_disk_file(RECORDING .. "/00000002.WAV", FIXTURES .. "00000002.WAV")
    local s = assert(session.open(host, SESSION_DIR))
    local list = channel_list.new()
    channel_list.add(list, { name = "Vocals", input = 1 })
    channel_list.add(list, { name = "Room", left = 31, right = 32 })
    assert(channel_list.save(host, s.paths.channel_list, list))
    assert(overview.create(host, s))
    host.set_tab_regions(OVERVIEW, { { index = 1, name = "Opener", start_seconds = 2.5, end_seconds = 3.5 } })

    assert(create(host, s))

    local job = host.render_jobs[1]
    assert.are.equal(44100, job.frames)
    assert.are.same({ 22050, 22050 }, { job.segments[1].frames, job.segments[2].frames })
    local _, room = channel_file_samples(host, MEDIA .. "/02 - Room.wav")
    assert.are.same({ 2, 44100, 32, 44100 }, { room.inputs, room.sample_rate, room.bit_depth, room.frames })
  end)

  it("gives the song project one track per channel in channel list order, storing its channel ID", function()
    local host, s, list = new_session()

    assert(create(host, s))

    local tracks = rpp_reader.read(host.file_content(PROJECT)).tracks
    assert.are.equal(3, #tracks)
    for i, channel in ipairs(list.channels) do
      assert.are.equal(channel.name, tracks[i].name)
      assert.are.equal(channel.id, tracks[i].ext[song_project.CHANNEL_ID_KEY])
    end
  end)

  it("puts each channel file on its track from the project start, referenced relative to the project", function()
    local host, s = new_session()

    assert(create(host, s))

    local project = rpp_reader.read(host.file_content(PROJECT))
    assert.are.equal(RATE, project.sample_rate)
    assert.are.same({ { position = 0, length = 1.5, name = "02 - Keys.wav", file = "media/02 - Keys.wav" } },
      project.tracks[2].items)
  end)

  it("makes song and channel names safe as file names", function()
    local host, s = new_session({
      channels = { { name = 'AC/DC "Gtr"?', input = 1 } },
      regions = { { "Who? What: Why.", 0, 1 } },
    })

    local project = assert(create(host, s))

    assert.are.equal(SESSION_DIR .. "/Songs/01 - Who_ What_ Why/01 - Who_ What_ Why.rpp", project)
    local tracks = rpp_reader.read(host.file_content(project)).tracks
    assert.are.equal('AC/DC "Gtr"?', tracks[1].name)
    assert.are.equal("media/01 - AC_DC _Gtr__.wav", tracks[1].items[1].file)
  end)

  it("numbers the song project after the song's position in the session", function()
    local host, s = new_session({ regions = { { "Encore", 2, 3 }, { "Opener", 0, 1 } } })

    local project = assert(create(host, s, 2))

    assert.are.equal(SESSION_DIR .. "/Songs/02 - Encore/02 - Encore.rpp", project)
  end)

  it("opens the new song project in REAPER", function()
    local host, s = new_session()

    assert(create(host, s))

    assert.are.equal(PROJECT, host.opened_projects[#host.opened_projects])
  end)

  it("never overwrites an existing song project", function()
    local host, s = new_session()
    host.add_file(PROJECT, "my mix")

    local ok, err = create(host, s)

    assert.is_nil(ok)
    assert.truthy(err:find("already exists", 1, true))
    assert.are.equal("my mix", host.file_content(PROJECT))
    assert.are.same({}, host.render_jobs)
  end)

  it("refuses while the song regions have errors", function()
    local host, s = new_session({ regions = { { "Opener", 0, 1 }, { "", 2, 3 } } })

    local ok, err = create(host, s)

    assert.is_nil(ok)
    assert.truthy(err:find("no name", 1, true))
    assert.are.same({}, host.render_jobs)
  end)

  it("refuses an invalid channel list", function()
    local host, s = new_session()
    local list = channel_list.new()
    channel_list.add(list, { name = "Kick", input = 99 })
    assert(channel_list.save(host, s.paths.channel_list, list))

    local ok, err = create(host, s)

    assert.is_nil(ok)
    assert.truthy(err:find("input 99", 1, true))
    assert.are.same({}, host.render_jobs)
  end)

  it("refuses a region reaching beyond the session recording", function()
    local host, s = new_session({ regions = { { "Encore", 2.5, 3.5 } } })

    local ok, err = create(host, s)

    assert.is_nil(ok)
    assert.truthy(err:find("beyond the session recording", 1, true))
    assert.are.same({}, host.render_jobs)
  end)
end)

describe("checking REAPER's render", function()
  local FAULTS = {
    float = "not PCM",
    short = "has 1499 frames",
    silence = "differs from input 1",
    swap = "differs from input 7",
    late = "differs from input 1",
    missing = "was not written",
  }

  for fault, message in pairs(FAULTS) do
    it(("reports a render that went wrong (%s) and writes no song project"):format(fault), function()
      local host, s = new_session({ render_fault = fault })

      local ok, err = create(host, s)

      assert.is_nil(ok)
      assert.truthy(err:find(message, 1, true), err)
      assert.truthy(err:find("not used", 1, true), err)
      assert.is_nil(host.file_content(PROJECT))
      assert.are.same({ OVERVIEW }, host.opened_projects)
    end)
  end
end)
