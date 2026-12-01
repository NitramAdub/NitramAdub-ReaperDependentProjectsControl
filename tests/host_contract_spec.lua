local interface = require("ReaperControl.host.interface")
local reaper_host = require("ReaperControl.host.reaper_host")
local fake_host = require("tests.support.fake_host")

describe("host interface", function()
  it("is fully implemented by the real host", function()
    assert.are.same({}, interface.missing_methods(reaper_host.new({})))
  end)

  it("is fully implemented by the fake host", function()
    assert.are.same({}, interface.missing_methods(fake_host.new()))
  end)

  it("fake host keeps stored values per section", function()
    local host = fake_host.new()

    assert.is_nil(host.get_stored_value("session", "reference_song"))
    host.set_stored_value("session", "reference_song", "03 - Intro")

    assert.are.equal("03 - Intro", host.get_stored_value("session", "reference_song"))
    assert.is_nil(host.get_stored_value("other", "reference_song"))
  end)
end)
