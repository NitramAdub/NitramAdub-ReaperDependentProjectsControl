local format = require("ReaperControl.format")

describe("display format", function()
  it("shows durations as h:mm:ss", function()
    assert.are.equal("0:00:06", format.duration(6.0))
    assert.are.equal("1:02:05", format.duration(3725.4))
  end)

  it("shows the session's audio format", function()
    assert.are.equal("32 inputs, 44.1 kHz, 32-bit", format.audio(32, 44100, 32))
    assert.are.equal("16 inputs, 48 kHz, 32-bit", format.audio(16, 48000, 32))
  end)
end)
