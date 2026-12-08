local push_projects = require("tests.support.push_projects")
local session = require("ReaperControl.session")
local push = require("ReaperControl.push")
local rpp = require("ReaperControl.rpp")

local SESSION_DIR = push_projects.SESSION_DIR
local project_of = push_projects.project_of
local project_text = push_projects.project_text
local tracks_of = push_projects.tracks_of

-- The reference song's mix: Kick and Keys are channel tracks, Drums is a bus track.
local SOURCE = {
  {
    id = "aaaaaaaaaaaa",
    lines = {
      'NAME "Kick In"', "PEAKCOL 16576", "BEAT -1", "AUTOMODE 0", "PANLAWFLAGS 3",
      "VOLPAN 0.5 -0.3 -1 -1 0.8", "MUTESOLO 0 0 0", "IPHASE 1", "PLAYOFFS 0 1",
      "SHOWINMIX 1 0.6667 0.5 1 0.5 0 0 0 0", "TRACKHEIGHT 80 0 0 0 0 0 0", "NCHAN 2", "FX 1",
      'LAYOUTS "A - Big" "B - Wide"',
    },
  },
  {
    id = "bbbbbbbbbbbb",
    lines = {
      "NAME Keys", "PEAKCOL 23588553", "BEAT -1", "AUTOMODE 0", "VOLPAN 0.7 0.5 -1 -1 1",
      "MUTESOLO 0 0 0", "IPHASE 0", "TRACKHEIGHT 0 0 0 0 0 0 0", "NCHAN 2",
    },
  },
  {
    lines = { "NAME Drums", "PEAKCOL 111", "VOLPAN 1 0.9 -1 -1 1", "ISBUS 1 1", "NCHAN 2" },
  },
}

-- Another song, mixed differently: the Kick track was renamed and moved after Keys, it
-- has its own volume, mute, FX and pan automation, and no colour.
local function target_tracks()
  return {
    {
      id = "bbbbbbbbbbbb",
      lines = {
        "NAME Keys", "PEAKCOL 23588553", "BEAT -1", "AUTOMODE 0", "VOLPAN 0.9 -0.2 -1 -1 1",
        "MUTESOLO 0 0 0", "IPHASE 0", "TRACKHEIGHT 0 0 0 0 0 0 0", "NCHAN 2",
      },
    },
    {
      lines = { "NAME Drums", "PEAKCOL 222", "VOLPAN 1 -0.9 -1 -1 1", "ISBUS 1 1", "NCHAN 2" },
    },
    {
      id = "aaaaaaaaaaaa",
      lines = {
        "NAME BD", "BEAT -1", "AUTOMODE 0", "VOLPAN 1.2 0.4 -1 -1 1", "MUTESOLO 1 0 0",
        "IPHASE 0", "PLAYOFFS 0 1", "SHOWINMIX 1 0.6667 0.5 1 0.5 0 0 0 0",
        "TRACKHEIGHT 0 0 0 0 0 0 0", "NCHAN 2", "FX 1",
      },
      blocks = {
        "<FXCHAIN",
        "  SHOW 0",
        "  <VST \"VST: ReaComp (Cockos)\" reacomp.dll 0 \"\" 1919247213",
        "    ZXF1cu5e7f4AAAAA",
        "  >",
        ">",
        "<PANENV2",
        "  ACT 1 -1",
        "  PT 0 0.25 0",
        "  PT 2 -0.5 0",
        ">",
        "<VOLENV2",
        "  ACT 1 -1",
        "  PT 0 1 0",
        ">",
      },
    },
  }
end

-- A session with the songs Opener, Ballad and Closer, each with a song project:
-- Opener holds SOURCE, the others target_tracks().
local function new_session()
  return push_projects.new_session({
    ["01 - Opener"] = project_text(SOURCE),
    ["02 - Ballad"] = project_text(target_tracks()),
    ["03 - Closer"] = project_text(target_tracks()),
  })
end

local function run(t, options)
  options = options or {}
  return push.run(t.host, {
    source = options.source or project_of("01 - Opener"),
    targets = options.targets or t.projects,
    track_keys = options.track_keys or { "aaaaaaaaaaaa", "bbbbbbbbbbbb" },
  })
end

local function target(t, name)
  return tracks_of(t.host.file_content(project_of(name or "02 - Ballad")))
end

describe("the reference song", function()
  it("is not set at first", function()
    local t = new_session()
    assert.is_nil(push.reference(t.host, t.s))
  end)

  it("is stored with the session and can be changed", function()
    local t = new_session()
    assert(push.set_reference(t.host, t.s, "02 - Ballad"))
    assert(push.set_reference(t.host, t.s, "01 - Opener"))

    assert.are.equal("01 - Opener\n", t.host.file_content(SESSION_DIR .. "/ReferenceSong.txt"))
    -- Remembered when the session is loaded again.
    local again = assert(session.open(t.host, SESSION_DIR))
    assert.are.equal("01 - Opener", push.reference(t.host, again))
  end)
end)

describe("choosing what to push", function()
  it("lists the existing song projects in song order", function()
    local t = new_session()
    t.host.remove_file(project_of("02 - Ballad"))

    local names = {}
    for i, p in ipairs(push.projects(t.host, t.s, t.songs)) do
      names[i] = p.name
    end

    assert.are.same({ "01 - Opener", "03 - Closer" }, names)
  end)

  it("lists the master track, then the source's channel and bus tracks in track order", function()
    local t = new_session()
    assert.are.same({
      { key = push.MASTER, name = "Master track", kind = "master" },
      { key = "bbbbbbbbbbbb", channel_id = "bbbbbbbbbbbb", name = "Keys", kind = "channel", effects = {} },
      { key = "bus:drums", name = "Drums", kind = "bus" },
      { key = "aaaaaaaaaaaa", channel_id = "aaaaaaaaaaaa", name = "BD", kind = "channel",
        effects = { { key = "VST: ReaComp (Cockos)", name = "ReaComp (Cockos)" } } },
    }, push.tracks(t.host, project_of("02 - Ballad")))
  end)
end)

describe("pushing the basic Session Settings", function()
  it("copies pan, polarity, name, colour and layout to the track with the same channel ID", function()
    local t = new_session()
    assert(run(t))

    local kick = target(t).aaaaaaaaaaaa.lines
    assert.are.equal('NAME "Kick In"', kick.NAME)
    assert.are.equal("PEAKCOL 16576", kick.PEAKCOL)
    assert.are.equal("PANLAWFLAGS 3", kick.PANLAWFLAGS)
    assert.are.equal("VOLPAN 1.2 -0.3 -1 -1 0.8", kick.VOLPAN)
    assert.are.equal("IPHASE 1", kick.IPHASE)
    assert.are.equal("TRACKHEIGHT 80 0 0 0 0 0 0", kick.TRACKHEIGHT)
    assert.are.equal('LAYOUTS "A - Big" "B - Wide"', kick.LAYOUTS)
    -- Keys moved place in the target and still got its pan.
    assert.are.equal("VOLPAN 0.9 0.5 -1 -1 1", target(t).bbbbbbbbbbbb.lines.VOLPAN)
  end)

  it("pushes to every chosen target and reports what changed", function()
    local t = new_session()
    local results = assert(run(t))

    assert.are.equal(2, #results)
    for i, name in ipairs({ "02 - Ballad", "03 - Closer" }) do
      assert.are.equal(name, results[i].name)
      assert.is_nil(results[i].error)
      assert.are.same({ "Kick In", "Keys" }, results[i].updated)
      assert.are.same({}, results[i].missing)
      assert.are.equal('NAME "Kick In"', target(t, name).aaaaaaaaaaaa.lines.NAME)
    end
    assert.matches("Updated 2 song project", push.describe(results))
  end)

  it("never changes volume, mute, FX or automation", function()
    local t = new_session()
    local before = target(t).aaaaaaaaaaaa
    assert(run(t))

    local kick = target(t).aaaaaaaaaaaa
    assert.matches("^VOLPAN 1.2 ", kick.lines.VOLPAN)
    assert.are.equal("MUTESOLO 1 0 0", kick.lines.MUTESOLO)
    assert.are.same(before.blocks, kick.blocks)
  end)

  it("changes no other line, track or bus track", function()
    local t = new_session()
    local before_text = t.host.file_content(project_of("02 - Ballad"))
    assert(run(t))
    local after_text = t.host.file_content(project_of("02 - Ballad"))

    local pushed = { NAME = true, PEAKCOL = true, PANLAWFLAGS = true, PANMODE = true, WIDTH = true, VOLPAN = true, IPHASE = true,
      TRACKHEIGHT = true, LAYOUTS = true }
    local function others(text)
      local list = {}
      for line in text:gmatch("[^\n]+") do
        if not pushed[rpp.tokenize(line)[1]] then
          list[#list + 1] = line
        end
      end
      return list
    end
    assert.are.same(others(before_text), others(after_text))
    local before, order_before = tracks_of(before_text)
    local after, order_after = tracks_of(after_text)
    assert.are.same(before.Drums, after.Drums)
    assert.are.same(order_before, order_after)
  end)

  it("removes a setting the source track does not have, so the target gets REAPER's default", function()
    local t = new_session()
    t.host.add_file(project_of("02 - Ballad"), (t.host.file_content(project_of("02 - Ballad"))
      :gsub("NAME Keys\n", 'NAME Keys\n    LAYOUTS "A - Big" ""\n    PANLAWFLAGS 3\n')))
    assert(run(t))

    local keys = target(t).bbbbbbbbbbbb.lines
    assert.is_nil(keys.LAYOUTS)
    assert.is_nil(keys.PANLAWFLAGS)
  end)

  it("copies the pan mode with its width (stereo pan) and its left and right pan (dual pan)", function()
    local t = new_session()
    -- As REAPER writes them: stereo pan (mode 5) has a WIDTH line, dual pan (mode 6)
    -- keeps left and right in VOLPAN.
    t.host.add_file(project_of("01 - Opener"), (project_text(SOURCE)
      :gsub("VOLPAN 0.5 %-0.3 %-1 %-1 0.8", "PANMODE 5\n    WIDTH 0.4\n    VOLPAN 0.5 -0.44 -1 -1 1")
      :gsub("VOLPAN 0.7 0.5 %-1 %-1 1", "PANMODE 6\n    VOLPAN 0.7 0 -1 -0.626 0.78")))
    assert(run(t))

    local kick = target(t).aaaaaaaaaaaa.lines
    assert.are.equal("PANMODE 5", kick.PANMODE)
    assert.are.equal("WIDTH 0.4", kick.WIDTH)
    assert.are.equal("VOLPAN 1.2 -0.44 -1 -1 1", kick.VOLPAN)
    local keys = target(t).bbbbbbbbbbbb.lines
    assert.are.equal("PANMODE 6", keys.PANMODE)
    assert.is_nil(keys.WIDTH)
    assert.are.equal("VOLPAN 0.9 0 -1 -0.626 0.78", keys.VOLPAN)

    -- Back to the default pan mode: the target loses the lines again.
    t.host.add_file(project_of("01 - Opener"), project_text(SOURCE))
    assert(run(t))
    assert.is_nil(target(t).aaaaaaaaaaaa.lines.PANMODE)
    assert.is_nil(target(t).aaaaaaaaaaaa.lines.WIDTH)
  end)

  it("pushes only the chosen tracks", function()
    local t = new_session()
    local before = target(t).bbbbbbbbbbbb
    local results = assert(run(t, { track_keys = { "aaaaaaaaaaaa" } }))

    assert.are.same(before, target(t).bbbbbbbbbbbb)
    assert.are.same({ "Kick In" }, results[1].updated)
  end)

  it("fills in a track that has only a name, keeping its volume at the default", function()
    local t = new_session()
    -- As a channel added later is appended by extraction.
    t.host.add_file(project_of("02 - Ballad"), project_text({
      { id = "aaaaaaaaaaaa", lines = { 'NAME "Kick"', "NCHAN 2" } },
    }))
    assert(run(t, { track_keys = { "aaaaaaaaaaaa" } }))

    local kick = target(t).aaaaaaaaaaaa.lines
    assert.are.equal("VOLPAN 1 -0.3 -1 -1 0.8", kick.VOLPAN)
    assert.are.equal("IPHASE 1", kick.IPHASE)
    assert.are.equal("PEAKCOL 16576", kick.PEAKCOL)
    assert.are.equal('LAYOUTS "A - Big" "B - Wide"', kick.LAYOUTS)
  end)

  it("skips and reports a track that a target does not have, creating no track", function()
    local t = new_session()
    local tracks = target_tracks()
    table.remove(tracks, 3)
    t.host.add_file(project_of("02 - Ballad"), project_text(tracks))
    local results = assert(run(t))

    assert.are.same({ "Kick In" }, results[1].missing)
    assert.are.same({ "Keys" }, results[1].updated)
    local _, order = target(t)
    assert.are.same({ "bbbbbbbbbbbb", "Drums" }, order)
    assert.matches("02 %- Ballad has no track for: Kick In", push.describe(results))
  end)

  it("does not write a target that already matches", function()
    local t = new_session()
    assert(run(t))
    t.host.writes = {}
    local results = assert(run(t))

    assert.are.same({}, results[1].updated)
    assert.are.same({}, t.host.writes)
    assert.matches("Updated 0 song project%(s%); 2 already matched", push.describe(results))
  end)

  it("never pushes to the source itself", function()
    local t = new_session()
    local before = t.host.file_content(project_of("01 - Opener"))
    local results = assert(run(t))

    assert.are.equal(2, #results)
    assert.are.equal(before, t.host.file_content(project_of("01 - Opener")))
  end)

  it("pushes from any song project, not only the reference song", function()
    local t = new_session()
    assert(run(t, { source = project_of("03 - Closer"), targets = { t.projects[1] } }))

    local kick = tracks_of(t.host.file_content(project_of("01 - Opener"))).aaaaaaaaaaaa.lines
    assert.are.equal("NAME BD", kick.NAME)
    assert.are.equal("VOLPAN 0.5 0.4 -1 -1 1", kick.VOLPAN)
  end)

  it("saves the source first when it is open in REAPER, so its unsaved changes are pushed", function()
    local t = new_session()
    t.host.set_tab_text(project_of("01 - Opener"), (project_text(SOURCE):gsub("IPHASE 1", "IPHASE 0")))
    assert(run(t))

    assert.are.same({ project_of("01 - Opener") }, t.host.saved_projects)
    assert.are.equal("IPHASE 0", target(t).aaaaaaaaaaaa.lines.IPHASE)
  end)

  it("leaves a target that is open in REAPER unchanged and says so", function()
    local t = new_session()
    t.host.open_project(project_of("02 - Ballad"))
    local before = t.host.file_content(project_of("02 - Ballad"))
    local results = assert(run(t))

    assert.matches("Close the tab", results[1].error)
    assert.are.equal(before, t.host.file_content(project_of("02 - Ballad")))
    assert.is_nil(results[2].error)
    assert.matches("02 %- Ballad: not pushed", push.describe(results))
  end)

  it("fails when the source cannot be read", function()
    local t = new_session()
    local results, err = push.run(t.host, { source = project_of("09 - Gone"), targets = t.projects, track_keys = {} })
    assert.is_nil(results)
    assert.matches("Could not read", err)
  end)
end)
