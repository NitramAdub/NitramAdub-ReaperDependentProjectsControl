local fake_host = require("tests.support.fake_host")
local dependencies = require("ReaperControl.dependencies")

describe("dependency check", function()
  it("passes silently when ReaImGui and SWS are installed", function()
    local host = fake_host.new()

    assert.is_true(dependencies.ensure(host))
    assert.are.equal(0, #host.messages)
  end)

  it("names ReaImGui when it is missing", function()
    local host = fake_host.new({ apis = { "CF_GetSWSVersion" } })

    assert.is_false(dependencies.ensure(host))
    assert.are.equal(1, #host.messages)
    assert.truthy(host.messages[1].text:find("ReaImGui", 1, true))
    assert.falsy(host.messages[1].text:find("SWS", 1, true))
  end)

  it("names SWS when it is missing", function()
    local host = fake_host.new({ apis = { "ImGui_GetBuiltinPath" } })

    assert.is_false(dependencies.ensure(host))
    assert.truthy(host.messages[1].text:find("SWS", 1, true))
    assert.falsy(host.messages[1].text:find("ReaImGui", 1, true))
  end)

  it("names both when both are missing, and says how to install them", function()
    local host = fake_host.new({ apis = {} })

    assert.is_false(dependencies.ensure(host))
    local text = host.messages[1].text
    assert.truthy(text:find("ReaImGui", 1, true))
    assert.truthy(text:find("SWS", 1, true))
    assert.truthy(text:find("ReaPack", 1, true))
  end)
end)
