local push_projects = require("tests.support.push_projects")
local push = require("ReaperControl.push")

local project_of = push_projects.project_of
local project_text = push_projects.project_text
local tracks_of = push_projects.tracks_of

local KICK, KEYS = "aaaaaaaaaaaa", "bbbbbbbbbbbb"
local BACKUPS = push_projects.SESSION_DIR .. "/Backups"

local function opener()
  return project_text({
    { id = KICK, lines = { 'NAME "Kick In"', "VOLPAN 0.5 0.3 -1 -1 1", "MUTESOLO 0 0 0", "IPHASE 1" } },
    { id = KEYS, lines = { "NAME Keys", "VOLPAN 0.7 0 -1 -1 1", "MUTESOLO 0 0 0" } },
  })
end

local function other(kick_name)
  return project_text({
    { id = KICK, lines = { "NAME " .. kick_name, "VOLPAN 1 0 -1 -1 1", "MUTESOLO 0 0 0" } },
    { id = KEYS, lines = { "NAME Keys", "VOLPAN 0.6 0 -1 -1 1", "MUTESOLO 0 0 0" } },
  })
end

local function new_session()
  return push_projects.new_session({
    ["01 - Opener"] = opener(),
    ["02 - Ballad"] = other("BD"),
    ["03 - Closer"] = other("Bass Drum"),
  })
end

local function run(t, options)
  options = options or {}
  return assert(push.run(t.host, {
    session = t.s,
    source = project_of("01 - Opener"),
    targets = options.targets or t.projects,
    track_keys = options.track_keys or { push.MASTER, KICK, KEYS },
    volume = options.volume,
  }))
end

local function content(t, name)
  return t.host.file_content(project_of(name))
end

describe("backing up a push", function()
  it("backs up each target song project before changing it", function()
    local t = new_session()
    local ballad, closer = content(t, "02 - Ballad"), content(t, "03 - Closer")
    local results = run(t)

    local dir = BACKUPS .. "/Push 2026-12-08 120001"
    assert.are.equal(dir, results.backup)
    assert.are.equal(ballad, t.host.file_content(dir .. "/02 - Ballad.rpp"))
    assert.are.equal(closer, t.host.file_content(dir .. "/03 - Closer.rpp"))
    assert.are_not.equal(ballad, content(t, "02 - Ballad"))
  end)

  it("backs up only the targets that change, and makes no backup if nothing changes", function()
    local t = new_session()
    run(t, { targets = { t.projects[2] } })
    local results = run(t)

    assert.is_nil(t.host.file_content(results.backup .. "/02 - Ballad.rpp"))
    assert.is_truthy(t.host.file_content(results.backup .. "/03 - Closer.rpp"))

    local again = run(t)
    assert.is_nil(again.backup)
    local names = t.host.list_dirs(BACKUPS)
    table.sort(names)
    assert.are.same({ "Push 2026-12-08 120001", "Push 2026-12-08 120002" }, names)
  end)

  it("never uses the same backup folder twice", function()
    local t = push_projects.new_session({
      ["01 - Opener"] = opener(),
      ["02 - Ballad"] = other("BD"),
    })
    local first = run(t)
    t.host.add_file(project_of("02 - Ballad"), other("BD"))
    -- The fake clock gives a new second each push; a folder of that name may exist anyway.
    t.host.create_dir(BACKUPS .. "/Push 2026-12-08 120002")
    local second = run(t)

    assert.are_not.equal(first.backup, second.backup)
    assert.are.equal(BACKUPS .. "/Push 2026-12-08 120002 (2)", second.backup)
  end)
end)

describe("the push summary", function()
  it("lists what changed per song project and track", function()
    local t = new_session()
    local results = run(t, { volume = true })

    local summary = push.summary(results)
    assert.are.equal(table.concat({
      "02 - Ballad",
      "  Kick In: name, volume, pan, polarity",
      "  Keys: volume",
      "03 - Closer",
      "  Kick In: name, volume, pan, polarity",
      "  Keys: volume",
      "",
    }, "\n"), summary)
    assert.matches("^Updated 2 song project%(s%); 0 already matched%.", push.describe(results))
  end)

  it("says which song projects already matched", function()
    local t = new_session()
    run(t, { targets = { t.projects[2] } })
    local summary = push.summary(run(t))

    assert.matches("02 %- Ballad: already matched%.", summary)
  end)

  it("is kept with the backup", function()
    local t = new_session()
    local results = run(t)

    assert.are.equal(push.summary(results), push.last(t.host, t.s).summary)
  end)
end)

describe("pushing to song projects open in REAPER", function()
  it("saves an open target first, keeping its unsaved changes, then pushes and reloads its tab", function()
    local t = new_session()
    local file = project_of("02 - Ballad")
    -- In the open tab, the user muted Keys and has not saved.
    local edited = other("BD"):gsub("(NAME Keys\n%s*VOLPAN [^\n]*\n%s*)MUTESOLO 0 0 0", "%1MUTESOLO 1 0 0")
    t.host.set_tab_text(file, edited)
    assert.are.same({ "02 - Ballad" }, push.open_targets(t.host, t.projects))

    local results = run(t)

    assert.is_true(results[1].reloaded)
    assert.is_nil(results[1].error)
    assert.are.same({ file }, t.host.reloaded_projects)
    local tracks = tracks_of(content(t, "02 - Ballad"))
    assert.are.equal("MUTESOLO 1 0 0", tracks[KEYS].lines.MUTESOLO)
    assert.are.equal('NAME "Kick In"', tracks[KICK].lines.NAME)
    assert.are.equal(edited, t.host.file_content(results.backup .. "/02 - Ballad.rpp"))
    assert.matches("02 %- Ballad %(open tab: saved, pushed and reloaded%)", push.summary(results))
    -- The reloaded tab holds the pushed file: saving it later keeps the push.
    t.host.save_project(file)
    assert.are.equal('NAME "Kick In"', tracks_of(content(t, "02 - Ballad"))[KICK].lines.NAME)
  end)

  it("does not reload a closed target", function()
    local t = new_session()
    run(t)
    assert.are.same({}, t.host.reloaded_projects)
  end)
end)

describe("undoing the last push", function()
  it("restores all targets of the last push and marks it undone", function()
    local t = new_session()
    local ballad, closer = content(t, "02 - Ballad"), content(t, "03 - Closer")
    run(t)

    local last = push.last(t.host, t.s)
    assert.are.equal("2026-12-08 120001", last.time)
    assert.are.equal("01 - Opener", last.source)
    local results = push.undo(t.host, t.s, last)

    assert.are.equal(ballad, content(t, "02 - Ballad"))
    assert.are.equal(closer, content(t, "03 - Closer"))
    assert.are.equal(2, #results)
    assert.is_nil(results[1].error)
    assert.is_nil(push.last(t.host, t.s))
    assert.matches("Undid the push of 2026%-12%-08 12:00:01: restored 02 %- Ballad, 03 %- Closer%.",
      push.describe_undo(results, last))
  end)

  it("undoes the newest push first, then the one before", function()
    local t = new_session()
    local original = content(t, "02 - Ballad")
    run(t, { track_keys = { KICK } })
    local after_first = content(t, "02 - Ballad")
    run(t, { volume = true })

    push.undo(t.host, t.s, push.last(t.host, t.s))
    assert.are.equal(after_first, content(t, "02 - Ballad"))
    push.undo(t.host, t.s, push.last(t.host, t.s))
    assert.are.equal(original, content(t, "02 - Ballad"))
    assert.is_nil(push.last(t.host, t.s))
  end)

  it("tells which targets were changed after the push", function()
    local t = new_session()
    run(t)
    assert.is_false(push.last(t.host, t.s).targets[1].changed)

    t.host.add_file(project_of("02 - Ballad"), content(t, "02 - Ballad") .. "\n")
    t.host.set_tab_text(project_of("03 - Closer"), content(t, "03 - Closer"))
    local last = push.last(t.host, t.s)
    assert.are.equal("02 - Ballad", last.targets[1].name)
    assert.is_true(last.targets[1].changed)
    assert.is_true(last.targets[2].changed)
  end)

  it("reloads a target that is open in REAPER", function()
    local t = new_session()
    local original = content(t, "02 - Ballad")
    run(t)
    t.host.open_project(project_of("02 - Ballad"))
    local results = push.undo(t.host, t.s, push.last(t.host, t.s))

    assert.is_true(results[1].reloaded)
    assert.are.same({ project_of("02 - Ballad") }, t.host.reloaded_projects)
    assert.are.equal(original, content(t, "02 - Ballad"))
    assert.matches("02 %- Ballad %(tab reloaded%)", push.describe_undo(results, { time = "x" }))
  end)
end)
