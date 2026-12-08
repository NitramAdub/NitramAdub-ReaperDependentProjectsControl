local push_projects = require("tests.support.push_projects")
local push = require("ReaperControl.push")
local drift = require("ReaperControl.drift")

local project_of = push_projects.project_of
local project_text = push_projects.project_text
local tracks_of = push_projects.tracks_of

local KICK, KEYS = "aaaaaaaaaaaa", "bbbbbbbbbbbb"

local function chain(name, envelope)
  local lines = { "<FXCHAIN", "  SHOW 0", "  BYPASS 0 0 0", ('  <VST "VST: %s (Cockos)" x.dll 0 "" 1<56> ""'):format(name),
    "    AAAA", "  >", ("  FXID {%s}"):format(name) }
  if envelope then
    for _, line in ipairs({ "  <PARMENV 0 0 1 0.5", "    ACT 1 -1", "    PT 0 0.5 0", "  >" }) do
      lines[#lines + 1] = line
    end
  end
  lines[#lines + 1] = "  WAK 0 0"
  lines[#lines + 1] = ">"
  return lines
end

-- A song project. `o` changes it from the reference song's mix: kick_name, volume,
-- kick_fx (channel FX), reverb_fx, reverb_automated, no_send, no_keys.
local function song(o)
  o = o or {}
  local tracks = {
    { id = KICK, lines = { "NAME " .. (o.kick_name or '"Kick In"'), ("VOLPAN %s 0.3 -1 -1 1"):format(o.volume or 0.5),
      "IPHASE 1", "FX 1", "MAINSEND 1 0" }, blocks = chain(o.kick_fx or "ReaEQ") },
  }
  if not o.no_keys then
    tracks[#tracks + 1] = { id = KEYS, lines = { "NAME Keys", ("VOLPAN %s 0 -1 -1 1"):format(o.volume or 0.7), "MAINSEND 1 0" } }
  end
  local reverb = { lines = { "NAME Reverb", "VOLPAN 1 0 -1 -1 1", "FX 1", "MAINSEND 1 0" },
    blocks = chain(o.reverb_fx or "ReaVerbate", o.reverb_automated) }
  if not o.no_send then
    table.insert(reverb.lines, "AUXRECV 0 0 0.5 0 0 0 0 0 0 -1:U 0 -1 ''")
  end
  tracks[#tracks + 1] = reverb
  return project_text(tracks, { "MASTER_VOLUME " .. (o.volume or 1) .. " 0 -1 -1 1", "MASTER_FX 1" })
end

local function new_session(texts, reference)
  local t = push_projects.new_session(texts)
  if reference ~= false then
    assert(push.set_reference(t.host, t.s, reference or "01 - Opener"))
  end
  return t
end

local function check(t)
  return assert(drift.check(t.host, t.s, t.songs))
end

local function brief(entries)
  local out = {}
  for i, e in ipairs(entries) do
    out[i] = ("%s | %s | %s"):format(e.song, e.track, e.setting)
  end
  return out
end

describe("the drift check", function()
  it("lists every Session Setting that differs from the reference song, by song project, track and setting", function()
    local t = new_session({
      ["01 - Opener"] = song(),
      ["02 - Ballad"] = song({ kick_name = "BD", no_send = true, reverb_fx = "ReaDelay" }),
      ["03 - Closer"] = song({ kick_name = "BD" }),
    })
    local report = check(t)

    assert.are.same({
      "02 - Ballad | Kick In | name",
      "02 - Ballad | Kick In | sends",
      "02 - Ballad | Reverb | FX chain",
      "03 - Closer | Kick In | name",
    }, brief(report.entries))
    assert.are.equal("01 - Opener", report.reference)
    assert.matches("4 setting%(s%) differ from the reference song 01 %- Opener, in 2 of 2 song project%(s%)",
      drift.describe(report))
  end)

  it("never lists Song Settings: volume and channel track FX", function()
    local t = new_session({
      ["01 - Opener"] = song(),
      ["02 - Ballad"] = song({ volume = 0.9, kick_fx = "ReaComp" }),
    })
    local report = check(t)

    assert.are.same({}, report.entries)
    assert.are.same({}, report.notes)
  end)

  it("clearly says when the session is consistent", function()
    local t = new_session({ ["01 - Opener"] = song(), ["02 - Ballad"] = song(), ["03 - Closer"] = song() })

    assert.are.equal("Consistent: all 2 song project(s) have the Session Settings of the reference song 01 - Opener.",
      drift.describe(check(t)))
  end)

  it("notes drift a push cannot fix: missing tracks and automated FX", function()
    local t = new_session({
      ["01 - Opener"] = song(),
      ["02 - Ballad"] = song({ no_keys = true, reverb_fx = "ReaDelay", reverb_automated = true }),
    })
    local report = check(t)

    local notes = table.concat(report.notes, "\n")
    assert.matches("02 %- Ballad has no track for: Keys", notes)
    assert.matches("02 %- Ballad, Reverb: FX chain kept, it has automation", notes)
    assert.are.same({}, brief(report.entries))
    assert.matches("^No setting that a push can fix differs", drift.describe(report))
  end)

  it("changes, saves and backs up nothing", function()
    local t = new_session({ ["01 - Opener"] = song(), ["02 - Ballad"] = song({ kick_name = "BD" }) })
    t.host.set_tab_text(project_of("02 - Ballad"), song())
    t.host.writes = {}
    check(t)

    assert.are.same({}, t.host.writes)
    assert.are.same({}, t.host.saved_projects)
    assert.is_nil(push.last(t.host, t.s))
  end)

  it("needs a reference song", function()
    local t = new_session({ ["01 - Opener"] = song() }, false)
    local report, err = drift.check(t.host, t.s, t.songs)
    assert.is_nil(report)
    assert.matches("No reference song", err)
  end)
end)

describe("fixing drift", function()
  it("pushes the reference song's value of the chosen entries only, backed up for undo", function()
    local t = new_session({
      ["01 - Opener"] = song(),
      ["02 - Ballad"] = song({ kick_name = "BD", no_send = true, reverb_fx = "ReaDelay" }),
      ["03 - Closer"] = song({ kick_name = "BD" }),
    })
    local report = check(t)
    local chosen = { report.entries[1], report.entries[3] } -- Ballad: Kick name, Reverb FX chain
    local results = assert(drift.fix(t.host, t.s, report, chosen))

    assert.are.equal(1, #results)
    local ballad = tracks_of(t.host.file_content(project_of("02 - Ballad")))
    assert.are.equal('NAME "Kick In"', ballad[KICK].lines.NAME)
    assert.is_truthy(table.concat(ballad.Reverb.blocks, "\n"):find("ReaVerbate", 1, true))
    assert.is_nil(ballad.Reverb.lines.AUXRECV)
    assert.are.equal("NAME BD", tracks_of(t.host.file_content(project_of("03 - Closer")))[KICK].lines.NAME)

    assert.are.same({ "02 - Ballad | Kick In | sends", "03 - Closer | Kick In | name" }, brief(check(t).entries))
    assert.is_truthy(push.last(t.host, t.s))
  end)

  it("fixes everything when all entries are chosen", function()
    local t = new_session({
      ["01 - Opener"] = song(),
      ["02 - Ballad"] = song({ kick_name = "BD", no_send = true, reverb_fx = "ReaDelay", volume = 0.9 }),
    })
    local report = check(t)
    assert(drift.fix(t.host, t.s, report, report.entries))

    assert.are.same({}, check(t).entries)
    -- Song Settings stay.
    assert.are.equal("VOLPAN 0.9 0.3 -1 -1 1", tracks_of(t.host.file_content(project_of("02 - Ballad")))[KICK].lines.VOLPAN)
  end)
end)
