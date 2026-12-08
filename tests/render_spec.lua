local push_projects = require("tests.support.push_projects")
local render = require("ReaperControl.render")
local wav = require("ReaperControl.wav")

local project_of = push_projects.project_of
local RENDERS = push_projects.SESSION_DIR .. "/Renders"

local function text()
  return push_projects.project_text({ { id = "aaaaaaaaaaaa", lines = { "NAME Kick" } } })
end

-- A session of three 1 s songs at 1000 Hz; Opener and Ballad have song projects.
-- `options` are the fake host's.
local function new_session(options)
  local t = push_projects.new_session({ ["01 - Opener"] = text(), ["02 - Ballad"] = text() }, options)
  t.entries = render.songs(t.host, t.s, t.songs)
  return t
end

local function render_all(t, tail)
  local results = {}
  for _, e in ipairs(t.entries) do
    if e.has_project then
      results[#results + 1] = render.one(t.host, t.s, e, tail or render.TAIL_SECONDS)
    end
  end
  return results
end

describe("the songs to render", function()
  it("are all songs in song order, named NN - <song> in the Renders folder", function()
    local t = new_session()
    local names, outputs, projects = {}, {}, {}
    for i, e in ipairs(t.entries) do
      names[i], outputs[i], projects[i] = e.name, e.output, e.has_project
    end
    assert.are.same({ "01 - Opener", "02 - Ballad", "03 - Closer" }, names)
    assert.are.same({ RENDERS .. "/01 - Opener.wav", RENDERS .. "/02 - Ballad.wav", RENDERS .. "/03 - Closer.wav" }, outputs)
    assert.are.same({ true, true, false }, projects)
  end)
end)

describe("rendering a song", function()
  it("renders the song project with the fixed settings: 24-bit, session rate, song plus the 2 s tail", function()
    local t = new_session()
    local result = render.one(t.host, t.s, t.entries[1], render.TAIL_SECONDS)

    assert.is_nil(result.error)
    assert.are.same({
      project = project_of("01 - Opener"), file = RENDERS .. "/01 - Opener.wav",
      sample_rate = 1000, bit_depth = 24, frames = 3000,
    }, t.host.project_renders[1])
    local fmt = assert(wav.read_format(t.host, RENDERS .. "/01 - Opener.wav"))
    assert.are.equal(24, fmt.bit_depth)
    assert.are.equal(3000, fmt.frames)
  end)

  it("uses the tail it is given", function()
    local t = new_session()
    render.one(t.host, t.s, t.entries[2], 0.5)
    assert.are.equal(1500, t.host.project_renders[1].frames)
  end)

  it("reports the loudness and true peak, warning above -3 dBTP", function()
    local t = new_session({ loudness = {
      ["01 - Opener.wav"] = { lufs_integrated = -14.25, true_peak = -2.5 },
      ["02 - Ballad.wav"] = { lufs_integrated = -18, true_peak = -3 },
    } })
    local results = render_all(t)

    assert.are.equal(-14.25, results[1].lufs)
    assert.are.equal(-2.5, results[1].true_peak)
    assert.is_true(results[1].warning)
    assert.is_false(results[2].warning)
    assert.are.equal("Rendered 2 of 2 song(s) to the Renders folder. True peak above -3 dBTP: 01 - Opener.",
      render.describe(results))
  end)

  it("saves a song project open in REAPER first, so its unsaved changes are rendered", function()
    local t = new_session()
    t.host.set_tab_text(project_of("01 - Opener"), text() .. "\n")
    assert.are.same({ "01 - Opener" }, render.unsaved(t.host, t.entries))
    render.one(t.host, t.s, t.entries[1], 2)

    assert.are.same({ project_of("01 - Opener") }, t.host.saved_projects)
  end)

  it("refuses a song without a song project", function()
    local t = new_session()
    local result = render.one(t.host, t.s, t.entries[3], 2)
    assert.matches("no song project", result.error)
    assert.are.same({}, t.host.project_renders)
  end)

  for fault, message in pairs({ missing = "cannot be read", short = "long, not", ["16bit"] = "16%-bit" }) do
    it("notices a bad render (" .. fault .. ")", function()
      local t = new_session({ project_render_fault = fault })
      local result = render.one(t.host, t.s, t.entries[1], 2)
      assert.matches(message, result.error)
      assert.matches("01 %- Opener: not rendered", render.describe({ result }))
    end)
  end
end)

describe("the loudness report", function()
  it("is saved in the Renders folder, one line per song", function()
    local t = new_session({ loudness = { ["01 - Opener.wav"] = { lufs_integrated = -14.25, true_peak = -2.5 } } })
    assert(render.save_report(t.host, t.s, render_all(t)))

    local text = t.host.file_content(RENDERS .. "/Loudness.txt")
    assert.matches("\n01 %- Opener\t%-14%.2?\t%-2%.5\tabove %-3 dBTP\t2026%-12%-08 120001\n", text)
    local rows = render.read_report(t.host, t.s)
    assert.are.equal(2, #rows)
    assert.are.equal("02 - Ballad", rows[2].name)
    assert.are.equal(-16, rows[2].lufs)
    assert.is_false(rows[2].warning)
    assert.is_true(rows[1].warning)
  end)

  it("keeps the rows of songs not rendered again and replaces the others", function()
    local t = new_session()
    render.save_report(t.host, t.s, render_all(t))
    local again = render.one(t.host, t.s, t.entries[2], 2)
    again.lufs = -20
    render.save_report(t.host, t.s, { again, { name = "03 - Closer", error = "x" } })

    local rows = render.read_report(t.host, t.s)
    assert.are.equal(2, #rows)
    assert.are.equal("2026-12-08 120001", rows[1].time)
    assert.are.equal(-20, rows[2].lufs)
  end)
end)
