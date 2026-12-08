local push_projects = require("tests.support.push_projects")
local push = require("ReaperControl.push")

local project_of = push_projects.project_of
local project_text = push_projects.project_text
local tracks_of = push_projects.tracks_of
local master_of = push_projects.master_of

local KICK, KEYS = "aaaaaaaaaaaa", "bbbbbbbbbbbb"

-- One effect of an FX chain, as REAPER writes it: BYPASS, the plugin block, FXID, any
-- parameter envelopes, WAK. `custom` is the name it was renamed to ("" if not renamed).
local function effect(plugin, custom, state, envelope)
  local lines = {
    "  BYPASS 0 0 0",
    ('  <VST "VST: %s (Cockos)" %s.dll 0 "%s" 1919247729<56535472> ""'):format(plugin, plugin:lower(), custom or ""),
    "    " .. state,
    "  >",
    "  FLOATPOS 0 0 0 0",
    ("  FXID {%s-0000-0000-0000-000000000000}"):format(state),
  }
  if envelope then
    for _, line in ipairs({ "  <PARMENV 0 0 1 0.5", "    ACT 1 -1", "    PT 0 0.5 0", "  >" }) do
      lines[#lines + 1] = line
    end
  end
  lines[#lines + 1] = "  WAK 0 0"
  return lines
end

local function chain(...)
  local lines = { "<FXCHAIN", "  SHOW 0", "  LASTSEL 0", "  DOCKED 0" }
  for _, fx in ipairs({ ... }) do
    for _, line in ipairs(fx) do
      lines[#lines + 1] = line
    end
  end
  lines[#lines + 1] = ">"
  return lines
end

local function track(id, name, volume, fx_lines, extra)
  local lines = { "NAME " .. name, ("VOLPAN %s 0.1 -1 -1 1"):format(volume), "NCHAN 2" }
  if fx_lines then
    lines[#lines + 1] = extra or "FX 1"
  end
  lines[#lines + 1] = "MAINSEND 1 0"
  return { id = id, lines = lines, blocks = fx_lines }
end

-- The reference song: Kick plays through ReaEQ, ReaComp renamed "Glue" and ReaGate; Keys
-- has no FX; the Reverb bus has ReaVerbate.
local function opener_text()
  return project_text({
    track(KICK, "Kick", 0.5, chain(effect("ReaEQ", "", "EQ1"), effect("ReaComp", "Glue", "GLUE1"), effect("ReaGate", "", "GATE1"))),
    track(KEYS, "Keys", 0.7),
    track(nil, "Reverb", 0.8, chain(effect("ReaVerbate", "", "VERB1"))),
  }, { "MASTER_VOLUME 0.9 0 -1 -1 1" })
end

-- Another song: Kick has its own Glue and a ReaDelay (and its FX switched off), Keys has
-- ReaTune, Reverb has ReaDelay.
local function ballad_text()
  return project_text({
    track(KICK, "Kick", 1.2, chain(effect("ReaComp", "Glue", "GLUE2"), effect("ReaDelay", "", "DELAY2")), "FX 0"),
    track(KEYS, "Keys", 0.6, chain(effect("ReaTune", "", "TUNE2"))),
    track(nil, "Reverb", 1, chain(effect("ReaDelay", "", "DELAY2"))),
  }, { "MASTER_VOLUME 1 0 -1 -1 1" })
end

-- A song whose Kick ReaEQ is automated, and whose Keys has no FX.
local function closer_text()
  return project_text({
    track(KICK, "Kick", 1, chain(effect("ReaEQ", "", "EQ3", true), effect("ReaComp", "Glue", "GLUE3"))),
    track(KEYS, "Keys", 1),
    track(nil, "Reverb", 1),
  }, { "MASTER_VOLUME 1 0 -1 -1 1" })
end

local function new_session()
  return push_projects.new_session({
    ["01 - Opener"] = opener_text(),
    ["02 - Ballad"] = ballad_text(),
    ["03 - Closer"] = closer_text(),
  })
end

local ALL = { push.MASTER, KICK, KEYS, "bus:reverb" }

local function run(t, options)
  options = options or {}
  return assert(push.run(t.host, {
    session = t.s,
    source = project_of("01 - Opener"),
    targets = t.projects,
    track_keys = options.track_keys or ALL,
    volume = options.volume,
    channel_fx = options.channel_fx,
    effects = options.effects,
  }))
end

local function song(t, name)
  return tracks_of(t.host.file_content(project_of(name)))
end

local function volume(track)
  return track.lines.VOLPAN:match("^VOLPAN (%S+)")
end

local function master_volume(t, name)
  return table.concat(master_of(t.host.file_content(project_of(name))), "\n"):match("MASTER_VOLUME (%S+)")
end

-- The FX chain of a track as its effects' states in order (EQ1, GLUE2, ...), or nil.
local function chain_of(track)
  local states, inside = nil, false
  for _, line in ipairs(track.blocks) do
    if line == "<FXCHAIN" then
      inside, states = true, {}
    elseif inside and line:match("^FXID {") then
      states[#states + 1] = line:match("^FXID {(%w+)%-")
    end
  end
  return states
end

-- The trimmed lines of a track's FX chain, or nil.
local function chain_lines(track)
  local out, depth
  for _, line in ipairs(track.blocks) do
    if line == "<FXCHAIN" then
      depth, out = 0, {}
    end
    if depth then
      out[#out + 1] = line
      if line:sub(1, 1) == "<" then
        depth = depth + 1
      elseif line == ">" then
        depth = depth - 1
        if depth == 0 then
          return out
        end
      end
    end
  end
  return out
end

local function trimmed(lines)
  local out = {}
  for i, line in ipairs(lines) do
    out[i] = line:match("^%s*(.-)%s*$")
  end
  return out
end

describe("Song Settings", function()
  it("are not pushed unless ticked: volume and channel track FX stay", function()
    local t = new_session()
    run(t)

    local ballad = song(t, "02 - Ballad")
    assert.are.equal("1.2", volume(ballad[KICK]))
    assert.are.equal("0.6", volume(ballad[KEYS]))
    assert.are.equal("1", volume(ballad.Reverb))
    assert.are.equal("1", master_volume(t, "02 - Ballad"))
    assert.are.same({ "GLUE2", "DELAY2" }, chain_of(ballad[KICK]))
    assert.are.equal("FX 0", ballad[KICK].lines.FX)
    assert.are.same({ "TUNE2" }, chain_of(ballad[KEYS]))
    -- Bus FX are Session Settings and are always pushed.
    assert.are.same({ "VERB1" }, chain_of(ballad.Reverb))
  end)
end)

describe("pushing volume", function()
  it("copies the absolute fader value of every chosen track, master included, with the pan", function()
    local t = new_session()
    run(t, { volume = true })

    local ballad = song(t, "02 - Ballad")
    assert.are.equal("VOLPAN 0.5 0.1 -1 -1 1", ballad[KICK].lines.VOLPAN)
    assert.are.equal("0.7", volume(ballad[KEYS]))
    assert.are.equal("0.8", volume(ballad.Reverb))
    assert.are.equal("0.9", master_volume(t, "02 - Ballad"))
    assert.are.equal("0.9", master_volume(t, "03 - Closer"))
  end)

  it("leaves the volume of tracks that are not chosen", function()
    local t = new_session()
    run(t, { volume = true, track_keys = { KICK } })

    local ballad = song(t, "02 - Ballad")
    assert.are.equal("0.5", volume(ballad[KICK]))
    assert.are.equal("0.6", volume(ballad[KEYS]))
    assert.are.equal("1", volume(ballad.Reverb))
    assert.are.equal("1", master_volume(t, "02 - Ballad"))
  end)
end)

describe("pushing whole channel track FX chains", function()
  it("replaces the target track's chain and its on/off switch", function()
    local t = new_session()
    run(t, { channel_fx = "chain" })

    local ballad = song(t, "02 - Ballad")
    local source = song(t, "01 - Opener")
    assert.are.same(chain_lines(source[KICK]), chain_lines(ballad[KICK]))
    assert.are.equal("FX 1", ballad[KICK].lines.FX)
  end)

  it("removes the chain of a target track whose source track has no FX", function()
    local t = new_session()
    run(t, { channel_fx = "chain" })

    assert.is_nil(chain_of(song(t, "02 - Ballad")[KEYS]))
  end)

  it("adds the chain to a target track that has none", function()
    local t = push_projects.new_session({
      ["01 - Opener"] = opener_text(),
      ["02 - Ballad"] = project_text({ track(KICK, "Kick", 1) }),
    })
    run(t, { channel_fx = "chain" })

    assert.are.same({ "EQ1", "GLUE1", "GATE1" }, chain_of(song(t, "02 - Ballad")[KICK]))
  end)

  it("keeps a chain with automation in the target, and reports it", function()
    local t = new_session()
    local results = run(t, { channel_fx = "chain" })

    assert.are.same({ "EQ3", "GLUE3" }, chain_of(song(t, "03 - Closer")[KICK]))
    assert.is_truthy(table.concat(results[2].skipped, " "):find("Kick: FX chain kept, it has automation", 1, true))
  end)
end)

describe("pushing chosen effects", function()
  local function effects_of(t, key)
    for _, entry in ipairs(push.tracks(t.host, project_of("01 - Opener"))) do
      if entry.key == key then
        return entry.effects
      end
    end
  end

  it("lists the effects of the source's channel tracks, by their name in REAPER", function()
    local t = new_session()
    local effects = effects_of(t, KICK)

    local names = {}
    for i, e in ipairs(effects) do
      names[i] = e.name
    end
    assert.are.same({ "ReaEQ (Cockos)", "Glue", "ReaGate (Cockos)" }, names)
    assert.are.same({}, effects_of(t, KEYS))
  end)

  local function key_of(t, name)
    for _, e in ipairs(effects_of(t, KICK)) do
      if e.name == name then
        return e.key
      end
    end
  end

  it("replaces the same-named effect and leaves the rest of the chain", function()
    local t = new_session()
    local results = run(t, { channel_fx = "effects", effects = { [KICK] = { key_of(t, "Glue") } } })

    local kick = song(t, "02 - Ballad")[KICK]
    assert.are.same({ "GLUE1", "DELAY2" }, chain_of(kick))
    assert.are.equal("FX 0", kick.lines.FX)
    assert.is_truthy(table.concat(results[1].updated, ","):find("Kick", 1, true))
  end)

  it("inserts a missing effect at its position in the source chain", function()
    local t = new_session()
    run(t, { channel_fx = "effects", effects = { [KICK] = { key_of(t, "ReaEQ (Cockos)"), key_of(t, "ReaGate (Cockos)") } } })

    assert.are.same({ "EQ1", "GLUE2", "GATE1", "DELAY2" }, chain_of(song(t, "02 - Ballad")[KICK]))
  end)

  it("creates the chain of a target track that has no FX", function()
    local t = push_projects.new_session({
      ["01 - Opener"] = opener_text(),
      ["02 - Ballad"] = project_text({ track(KICK, "Kick", 1) }),
    })
    run(t, { channel_fx = "effects", effects = { [KICK] = { key_of(t, "Glue") } } })

    assert.are.same({ "GLUE1" }, chain_of(song(t, "02 - Ballad")[KICK]))
  end)

  it("keeps an effect with automation in the target and reports it, but replaces the others", function()
    local t = new_session()
    local results = run(t, { channel_fx = "effects", effects = { [KICK] = { key_of(t, "ReaEQ (Cockos)"), key_of(t, "Glue") } } })

    local kick = song(t, "03 - Closer")[KICK]
    assert.are.same({ "EQ3", "GLUE1" }, chain_of(kick))
    assert.is_truthy(table.concat(kick.blocks, "\n"):find("PARMENV", 1, true))
    assert.is_truthy(table.concat(results[2].skipped, " "):find("Kick: ReaEQ (Cockos) kept, it has automation", 1, true))
  end)

  it("pushes no effects of a track without chosen effects", function()
    local t = new_session()
    run(t, { channel_fx = "effects", effects = {} })

    assert.are.same({ "GLUE2", "DELAY2" }, chain_of(song(t, "02 - Ballad")[KICK]))
    assert.are.same({ "TUNE2" }, chain_of(song(t, "02 - Ballad")[KEYS]))
  end)

  it("keeps the effect's lines as the source has them, without its automation", function()
    local t = new_session()
    run(t, { channel_fx = "effects", effects = { [KICK] = { key_of(t, "Glue") } } })

    local lines = chain_lines(song(t, "02 - Ballad")[KICK])
    local expected = trimmed(chain(effect("ReaComp", "Glue", "GLUE1"), effect("ReaDelay", "", "DELAY2")))
    assert.are.same(expected, lines)
  end)
end)

describe("Song Settings and bus or master FX", function()
  it("do not change how bus track and master FX are pushed", function()
    local t = new_session()
    run(t, { channel_fx = "effects", effects = { ["bus:reverb"] = {} } })
    assert.are.same({ "VERB1" }, chain_of(song(t, "02 - Ballad").Reverb))

    t = new_session()
    run(t, { channel_fx = "chain", track_keys = { KICK } })
    assert.are.same({ "DELAY2" }, chain_of(song(t, "02 - Ballad").Reverb))
  end)

  it("change nothing when pushed again", function()
    local t = new_session()
    local options = { volume = true, channel_fx = "effects", effects = { [KICK] = { } } }
    for _, e in ipairs(push.tracks(t.host, project_of("01 - Opener"))[2].effects) do
      table.insert(options.effects[KICK], e.key)
    end
    run(t, options)
    local results = run(t, options)
    assert.are.same({}, results[1].updated)

    run(t, { volume = true, channel_fx = "chain" })
    results = run(t, { volume = true, channel_fx = "chain" })
    assert.are.same({}, results[1].updated)
  end)
end)
