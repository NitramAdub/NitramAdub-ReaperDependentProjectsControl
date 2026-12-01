local fake_host = require("tests.support.fake_host")
local channel_list = require("ReaperControl.channel_list")

local SESSION_FILE = "D:/Gigs/2026-11-22_Wuerzburg/ChannelList.txt"
local EARLIER_FILE = "D:/Gigs/2026-10-03_Bamberg/ChannelList.txt"

local function names(list)
  local result = {}
  for i, channel in ipairs(list.channels) do
    result[i] = channel.name
  end
  return result
end

local function ids(list)
  local result = {}
  for i, channel in ipairs(list.channels) do
    result[i] = channel.id
  end
  return result
end

-- A typical band layout: kick, snare, keys (stereo on 7/8), vocals.
local function band_list()
  local list = channel_list.new()
  channel_list.add(list, { name = "Kick", input = 1 })
  channel_list.add(list, { name = "Snare", input = 2 })
  channel_list.add(list, { name = "Keys", left = 7, right = 8 })
  channel_list.add(list, { name = "Vocals", input = 12 })
  return list
end

describe("channel list", function()
  describe("editing", function()
    it("adds mono and stereo channels in order", function()
      local list = band_list()

      assert.are.same({ "Kick", "Snare", "Keys", "Vocals" }, names(list))
      assert.are.same({ 1 }, channel_list.inputs_of(list.channels[1]))
      assert.is_true(channel_list.is_stereo(list.channels[3]))
      assert.are.same({ 7, 8 }, channel_list.inputs_of(list.channels[3]))
    end)

    it("gives every channel a distinct channel ID", function()
      local list = band_list()
      local seen = {}
      for _, id in ipairs(ids(list)) do
        assert.is_nil(seen[id])
        seen[id] = true
      end
    end)

    it("keeps channel IDs when channels are renamed and reordered", function()
      local list = band_list()
      local keys = list.channels[3]
      local keys_id = keys.id

      channel_list.update(list, keys_id, { name = "Piano" })
      channel_list.move(list, keys_id, -2)

      assert.are.same({ "Piano", "Kick", "Snare", "Vocals" }, names(list))
      assert.are.equal(keys_id, list.channels[1].id)
    end)

    it("moves channels down and stops at the ends", function()
      local list = band_list()
      local kick_id = list.channels[1].id

      channel_list.move(list, kick_id, 1)
      assert.are.same({ "Snare", "Kick", "Keys", "Vocals" }, names(list))

      channel_list.move(list, kick_id, 10)
      assert.are.same({ "Snare", "Keys", "Vocals", "Kick" }, names(list))
    end)

    it("switches a channel between mono and stereo, keeping its ID", function()
      local list = band_list()
      local snare = list.channels[2]
      local id = snare.id

      channel_list.update(list, id, { left = 2, right = 3 })
      assert.is_true(channel_list.is_stereo(channel_list.find(list, id)))
      assert.are.same({ 2, 3 }, channel_list.inputs_of(channel_list.find(list, id)))

      channel_list.update(list, id, { input = 2 })
      assert.is_false(channel_list.is_stereo(channel_list.find(list, id)))
      assert.are.same({ 2 }, channel_list.inputs_of(channel_list.find(list, id)))
    end)

    it("removes channels, leaving their inputs unused", function()
      local list = band_list()

      channel_list.remove(list, list.channels[2].id)

      assert.are.same({ "Kick", "Keys", "Vocals" }, names(list))
      local unused = channel_list.unused_inputs(list, 12)
      assert.are.same({ 2, 3, 4, 5, 6, 9, 10, 11 }, unused)
    end)
  end)

  describe("validation against the session", function()
    it("accepts a list that leaves inputs out", function()
      assert.are.same({}, channel_list.validate(band_list(), 32))
    end)

    it("reports a channel using an input the session doesn't have", function()
      local list = band_list()
      channel_list.add(list, { name = "Talkback", input = 33 })

      local errors = channel_list.validate(list, 32)

      assert.are.equal(1, #errors)
      assert.truthy(errors[1]:find("'Talkback'", 1, true))
      assert.truthy(errors[1]:find("33", 1, true))
      assert.truthy(errors[1]:find("1 to 32", 1, true))
    end)

    it("reports a stereo side outside the session's inputs", function()
      local list = channel_list.new()
      channel_list.add(list, { name = "Ambience", left = 16, right = 17 })

      local errors = channel_list.validate(list, 16)

      assert.are.equal(1, #errors)
      assert.truthy(errors[1]:find("17", 1, true))
    end)

    it("reports an input used by two channels", function()
      local list = band_list()
      channel_list.add(list, { name = "Keys Mono", input = 8 })

      local errors = channel_list.validate(list, 32)

      assert.are.equal(1, #errors)
      assert.truthy(errors[1]:find("Input 8", 1, true))
      assert.truthy(errors[1]:find("'Keys'", 1, true))
      assert.truthy(errors[1]:find("'Keys Mono'", 1, true))
    end)

    it("reports a stereo channel using the same input for left and right", function()
      local list = channel_list.new()
      channel_list.add(list, { name = "Keys", left = 7, right = 7 })

      local errors = channel_list.validate(list, 32)

      assert.are.equal(1, #errors)
      assert.truthy(errors[1]:find("both left and right", 1, true))
    end)

    it("reports a channel without a name", function()
      local list = band_list()
      channel_list.add(list, { name = "  ", input = 20 })

      local errors = channel_list.validate(list, 32)

      assert.are.equal(1, #errors)
      assert.truthy(errors[1]:find("Channel 5 has no name", 1, true))
    end)
  end)

  describe("file", function()
    local host

    before_each(function()
      host = fake_host.new()
      host.add_dir("D:/Gigs/2026-11-22_Wuerzburg")
      host.add_dir("D:/Gigs/2026-10-03_Bamberg")
    end)

    it("is saved in the session folder and loads back with IDs, order and inputs", function()
      local list = band_list()

      assert(channel_list.save(host, SESSION_FILE, list))
      local loaded = assert(channel_list.load(host, SESSION_FILE))

      assert.are.same(names(list), names(loaded))
      assert.are.same(ids(list), ids(loaded))
      assert.are.same({ 7, 8 }, channel_list.inputs_of(loaded.channels[3]))
      assert.are.same({ 12 }, channel_list.inputs_of(loaded.channels[4]))
    end)

    it("keeps a reordered, renamed list as edited", function()
      local list = band_list()
      local vocals_id = list.channels[4].id
      channel_list.move(list, vocals_id, -3)
      channel_list.update(list, vocals_id, { name = "Lead Vox" })

      channel_list.save(host, SESSION_FILE, list)
      local loaded = channel_list.load(host, SESSION_FILE)

      assert.are.same({ "Lead Vox", "Kick", "Snare", "Keys" }, names(loaded))
      assert.are.equal(vocals_id, loaded.channels[1].id)
    end)

    it("keeps names with tabs or line breaks on one line", function()
      local list = channel_list.new()
      channel_list.add(list, { name = "Gtr\tLeft\nAmp", input = 3 })

      channel_list.save(host, SESSION_FILE, list)

      assert.are.same({ "Gtr Left Amp" }, names(channel_list.load(host, SESSION_FILE)))
    end)

    it("reports a missing file as no list, not as an error", function()
      local list, err = channel_list.load(host, SESSION_FILE)

      assert.is_nil(list)
      assert.is_nil(err)
    end)

    it("reports a damaged file with the line number", function()
      host.add_file(SESSION_FILE, "version\t1\nmono\tabc\tKick\tone\n")

      local list, err = channel_list.load(host, SESSION_FILE)

      assert.is_nil(list)
      assert.truthy(err:find("Line 2", 1, true))
      assert.truthy(err:find("'one'", 1, true))
    end)
  end)

  describe("copying from an earlier session", function()
    local host

    before_each(function()
      host = fake_host.new()
      host.add_dir("D:/Gigs/2026-11-22_Wuerzburg")
      host.add_dir("D:/Gigs/2026-10-03_Bamberg")
    end)

    it("starts the new list with the earlier channels and their IDs", function()
      local earlier = band_list()
      channel_list.save(host, EARLIER_FILE, earlier)

      local copy = assert(channel_list.copy_from(host, EARLIER_FILE))

      assert.are.same(names(earlier), names(copy))
      assert.are.same(ids(earlier), ids(copy))
    end)

    it("leaves the earlier session's file untouched when the copy is edited and saved", function()
      channel_list.save(host, EARLIER_FILE, band_list())
      local before = host.file_content(EARLIER_FILE)

      local copy = channel_list.copy_from(host, EARLIER_FILE)
      channel_list.add(copy, { name = "Choir", input = 20 })
      channel_list.save(host, SESSION_FILE, copy)

      assert.are.equal(before, host.file_content(EARLIER_FILE))
      assert.are.same({ "Kick", "Snare", "Keys", "Vocals", "Choir" }, names(channel_list.load(host, SESSION_FILE)))
    end)

    it("gives new channels added to the copy fresh IDs", function()
      channel_list.save(host, EARLIER_FILE, band_list())
      local copy = channel_list.copy_from(host, EARLIER_FILE)

      local choir = channel_list.add(copy, { name = "Choir", input = 20 })

      for i = 1, 4 do
        assert.are_not.equal(copy.channels[i].id, choir.id)
      end
    end)

    it("reports a missing file", function()
      local copy, err = channel_list.copy_from(host, EARLIER_FILE)

      assert.is_nil(copy)
      assert.truthy(err:find(EARLIER_FILE, 1, true))
    end)
  end)
end)
