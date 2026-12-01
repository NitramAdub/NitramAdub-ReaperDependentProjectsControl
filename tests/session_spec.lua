local fake_host = require("tests.support.fake_host")
local wav_bytes = require("tests.support.wav_bytes")
local session = require("ReaperControl.session")

local FIXTURES = "tests/fixtures/x-live/2026-11-22_Wuerzburg/"
local SESSION_DIR = "D:/Gigs/2026-11-22_Wuerzburg"
local RECORDING = SESSION_DIR .. "/Recording"

-- A fake host holding the real trimmed X-LIVE example chunks in the session's Recording folder.
local function host_with_real_chunks()
  local host = fake_host.new()
  host.add_disk_file(RECORDING .. "/00000001.WAV", FIXTURES .. "00000001.WAV")
  host.add_disk_file(RECORDING .. "/00000002.WAV", FIXTURES .. "00000002.WAV")
  return host
end

describe("opening a session", function()
  describe("with the real X-LIVE example chunks", function()
    local s

    before_each(function()
      s = assert(session.open(host_with_real_chunks(), SESSION_DIR))
    end)

    it("reads the format from the headers, past the JUNK chunk", function()
      assert.are.equal(32, s.inputs)
      assert.are.equal(44100, s.sample_rate)
      assert.are.equal(32, s.bit_depth)
    end)

    it("orders the chunks and places them back to back", function()
      assert.are.equal(2, #s.chunks)
      assert.are.equal("00000001.WAV", s.chunks[1].name)
      assert.are.equal("00000002.WAV", s.chunks[2].name)
      assert.are.equal(0, s.chunks[1].offset_frames)
      assert.are.equal(132300, s.chunks[1].frames) -- 3 s at 44.1 kHz
      assert.are.equal(132300, s.chunks[2].offset_frames)
      assert.are.equal(3.0, s.chunks[2].offset_seconds)
    end)

    it("computes the session recording's total length", function()
      assert.are.equal(264600, s.total_frames)
      assert.are.equal(6.0, s.length_seconds)
    end)

    it("works without SE_LOG.BIN", function()
      assert.are.equal(RECORDING, s.recording_dir)
    end)
  end)

  it("orders chunks by file name, not by listing order", function()
    local host = fake_host.new()
    host.add_file(RECORDING .. "/00000003.WAV", wav_bytes.build({ frames = 30 }))
    host.add_file(RECORDING .. "/00000001.WAV", wav_bytes.build({ frames = 10 }))
    host.add_file(RECORDING .. "/00000002.WAV", wav_bytes.build({ frames = 20 }))

    local s = assert(session.open(host, SESSION_DIR))

    assert.are.same({ "00000001.WAV", "00000002.WAV", "00000003.WAV" },
      { s.chunks[1].name, s.chunks[2].name, s.chunks[3].name })
    assert.are.same({ 0, 10, 30 }, { s.chunks[1].offset_frames, s.chunks[2].offset_frames, s.chunks[3].offset_frames })
    assert.are.equal(60, s.total_frames)
  end)

  it("ignores files that are not chunks", function()
    local host = fake_host.new()
    host.add_file(RECORDING .. "/00000001.WAV", wav_bytes.build())
    host.add_file(RECORDING .. "/SE_LOG.BIN", "not audio")
    host.add_file(RECORDING .. "/notes.wav", "not a chunk")

    local s = assert(session.open(host, SESSION_DIR))

    assert.are.equal(1, #s.chunks)
  end)

  it("accepts a Windows path with backslashes and a trailing separator", function()
    local s = assert(session.open(host_with_real_chunks(), "D:\\Gigs\\2026-11-22_Wuerzburg\\"))

    assert.are.equal(SESSION_DIR, s.dir)
  end)

  describe("rejects chunks whose formats differ", function()
    local cases = {
      { "input count", { inputs = 16 }, "input count 16" },
      { "sample rate", { sample_rate = 48000 }, "sample rate 48000 Hz" },
      { "bit depth", { bit_depth = 24 }, "bit depth 24%-bit" },
    }
    for _, case in ipairs(cases) do
      local label, options, expected = case[1], case[2], case[3]
      it("in " .. label, function()
        local host = fake_host.new()
        host.add_file(RECORDING .. "/00000001.WAV", wav_bytes.build())
        host.add_file(RECORDING .. "/00000002.WAV", wav_bytes.build(options))

        local s, err = session.open(host, SESSION_DIR)

        assert.is_nil(s)
        assert.truthy(err:find("00000002.WAV", 1, true))
        assert.truthy(err:find(expected))
        assert.are.same({}, host.writes)
      end)
    end
  end)

  it("reports a chunk that is not a WAV file", function()
    local host = fake_host.new()
    host.add_file(RECORDING .. "/00000001.WAV", "garbage bytes")

    local s, err = session.open(host, SESSION_DIR)

    assert.is_nil(s)
    assert.truthy(err:find("00000001.WAV", 1, true))
    assert.truthy(err:find("not a WAV file", 1, true))
  end)

  it("tells the user to move chunks into Recording/ when they sit in the session folder", function()
    local host = fake_host.new()
    host.add_file(SESSION_DIR .. "/00000001.WAV", wav_bytes.build())

    local s, err = session.open(host, SESSION_DIR)

    assert.is_nil(s)
    assert.truthy(err:find(RECORDING, 1, true))
    assert.are.same({}, host.writes)
  end)

  it("reports a session folder without a Recording folder", function()
    local host = fake_host.new()
    host.add_dir(SESSION_DIR)

    local s, err = session.open(host, SESSION_DIR)

    assert.is_nil(s)
    assert.truthy(err:find("Recording", 1, true))
  end)

  it("reports a Recording folder without chunks", function()
    local host = fake_host.new()
    host.add_dir(RECORDING)

    local s, err = session.open(host, SESSION_DIR)

    assert.is_nil(s)
    assert.truthy(err:find("No chunks", 1, true))
  end)

  describe("working layout", function()
    it("creates the Songs and Renders folders in the session folder", function()
      local host = host_with_real_chunks()

      local s = assert(session.open(host, SESSION_DIR))

      assert.is_true(host.has_dir(SESSION_DIR .. "/Songs"))
      assert.is_true(host.has_dir(SESSION_DIR .. "/Renders"))
      assert.are.equal(SESSION_DIR .. "/Overview.rpp", s.paths.overview)
      assert.are.equal(SESSION_DIR .. "/ChannelList.txt", s.paths.channel_list)
      assert.are.equal(SESSION_DIR .. "/Songs", s.paths.songs)
      assert.are.equal(SESSION_DIR .. "/Renders", s.paths.renders)
    end)

    it("never writes into the Recording folder", function()
      local host = host_with_real_chunks()

      assert(session.open(host, SESSION_DIR))
      assert(session.open(host, SESSION_DIR)) -- opening again is harmless too

      assert.is_true(#host.writes > 0)
      for _, write in ipairs(host.writes) do
        assert.falsy(write.path:find(RECORDING, 1, true), write.op .. " " .. write.path)
      end
      assert.are.same({ "00000001.WAV", "00000002.WAV" }, host.list_files(RECORDING))
    end)
  end)
end)

describe("finding the session folder from a picked chunk", function()
  it("is the parent of the Recording folder", function()
    assert.are.equal(SESSION_DIR, session.dir_from_chunk(RECORDING .. "/00000002.WAV"))
    assert.are.equal(SESSION_DIR, session.dir_from_chunk("D:\\Gigs\\2026-11-22_Wuerzburg\\Recording\\00000001.WAV"))
  end)

  it("rejects a file outside a Recording folder", function()
    local dir, err = session.dir_from_chunk(SESSION_DIR .. "/00000001.WAV")

    assert.is_nil(dir)
    assert.truthy(err:find("Recording", 1, true))
  end)
end)
