local push_projects = require("tests.support.push_projects")
local push = require("ReaperControl.push")

local project_of = push_projects.project_of
local project_text = push_projects.project_text
local tracks_of = push_projects.tracks_of
local master_of = push_projects.master_of

local KICK, KEYS = "aaaaaaaaaaaa", "bbbbbbbbbbbb"

local function send(from, rest)
  return ("AUXRECV %d %s"):format(from, rest)
end

local REVERB_CHAIN = {
  "<FXCHAIN",
  "  SHOW 0",
  "  BYPASS 0 0 0",
  '  <VST "VST: ReaVerbate (Cockos)" reaverbate.dll 0 "" 1919252066',
  "    ZXZicu5e7f4AAAAA",
  "  >",
  "  FXID {11111111-1111-1111-1111-111111111111}",
  "  <PARMENV 0 0 1 0.5",
  "    ACT 1 -1",
  "    PT 0 0.5 0",
  "  >",
  "  WAK 0 0",
  ">",
}

local MASTER = {
  "MASTER_FX 1",
  "<MASTERFXLIST",
  "  SHOW 0",
  '  <VST "VST: ReaLimit (Cockos)" realimit.dll 0 "" 1919250540',
  "    bGltaQAAAAA",
  "  >",
  "  FXID {22222222-2222-2222-2222-222222222222}",
  "  WAK 0 0",
  ">",
}

-- The reference song: Kick (0), Keys (1), the buses Drums (2) and Reverb (3). Kick sends
-- to Drums and (pre-fader, muted) to Reverb, Keys to Reverb.
local function source_text()
  return project_text({
    { id = KICK, lines = { 'NAME "Kick In"', "VOLPAN 0.5 0 -1 -1 1", "NCHAN 2", "FX 1", "MAINSEND 0 0",
      "HWOUT 2 0 0.5 0 0 0 0 -1:U -1" } },
    { id = KEYS, lines = { "NAME Keys", "VOLPAN 0.7 0 -1 -1 1", "NCHAN 2", "MAINSEND 1 0" } },
    { lines = { "NAME Drums", "VOLPAN 1 0 -1 -1 1", "ISBUS 0 0", "NCHAN 2", "MAINSEND 1 0",
      send(0, "0 0.5 0.1 0 0 0 0 0 -1:U 0 -1 ''") } },
    { lines = { "NAME Reverb", "PEAKCOL 33517460", "VOLPAN 1 0 -1 -1 1", "NCHAN 2", "FX 1", "MAINSEND 1 0",
      send(0, "3 0.25 0 1 0 0 0 0 -1:U 0 -1 ''"), send(1, "0 0.3 0 0 0 0 0 0 -1:U 0 -1 ''") },
      blocks = REVERB_CHAIN },
  }, MASTER)
end

-- Another song, mixed differently and with its tracks in another order: Reverb (0),
-- Keys (1), Kick (2), Drums (3). Kick sends to Drums only, Keys to Drums and (with
-- automation) to Reverb; Reverb has another FX chain; no master FX; Kick has FX.
local function ballad_text()
  return project_text({
    { lines = { "NAME Reverb", "VOLPAN 0.8 0 -1 -1 1", "NCHAN 2", "FX 0", "MAINSEND 1 0",
      send(1, "0 0.9 0 0 0 0 0 0 -1:U 0 -1 ''") },
      blocks = {
        "<AUXVOLENV", "  ACT 1 -1", "  PT 0 0.9 0", ">",
        "<FXCHAIN", "  SHOW 0", '  <VST "VST: ReaDelay (Cockos)" readelay.dll 0 "" 1919247468', "    ZGVsYQAAAAA", "  >", ">",
      } },
    { id = KEYS, lines = { "NAME Keys", "VOLPAN 0.6 0 -1 -1 1", "NCHAN 2", "MAINSEND 1 0" } },
    { id = KICK, lines = { "NAME BD", "VOLPAN 1.2 0 -1 -1 1", "NCHAN 2", "FX 1", "MAINSEND 1 0" },
      blocks = { "<FXCHAIN", "  SHOW 0", '  <VST "VST: ReaEQ (Cockos)" reaeq.dll 0 "" 1919247729', "    ZXFlcgAAAAA", "  >", ">" } },
    { lines = { "NAME Drums", "VOLPAN 1 0 -1 -1 1", "ISBUS 0 0", "NCHAN 2", "MAINSEND 1 0",
      send(2, "0 0.8 0 0 0 0 0 0 -1:U 0 -1 ''"), send(1, "0 1 0 0 0 0 0 0 -1:U 0 -1 ''") } },
  })
end

-- A song without the Reverb bus, whose automation must survive the push: Drums has an
-- automated FX chain and an automated send from Keys, and the master FX are automated.
local function closer_text()
  return project_text({
    { id = KICK, lines = { "NAME Kick", "VOLPAN 1 0 -1 -1 1", "NCHAN 2", "MAINSEND 1 0" } },
    { id = KEYS, lines = { "NAME Keys", "VOLPAN 1 0 -1 -1 1", "NCHAN 2", "MAINSEND 1 0" } },
    { lines = { "NAME Drums", "VOLPAN 1 0 -1 -1 1", "ISBUS 0 0", "NCHAN 2", "FX 1", "MAINSEND 1 0",
      send(1, "0 1 0 0 0 0 0 0 -1:U 0 -1 ''") },
      blocks = {
        "<AUXVOLENV", "  ACT 1 -1", "  PT 0 1 0", ">",
        "<FXCHAIN", "  SHOW 0", '  <VST "VST: ReaComp (Cockos)" reacomp.dll 0 "" 1919247213', "    ZXF1cgAAAAA", "  >",
        "  <PARMENV 1 0 1 0.5", "    ACT 1 -1", "    PT 0 0.2 0", "  >", ">",
      } },
  }, {
    "MASTER_FX 1",
    "<MASTERFXLIST", "  SHOW 0", '  <VST "VST: ReaEQ (Cockos)" reaeq.dll 0 "" 1919247729', "    ZXFlcgAAAAA", "  >",
    "  <PARMENV 0 0 1 0.5", "    ACT 1 -1", "    PT 0 0.5 0", "  >", ">",
  })
end

local function new_session()
  return push_projects.new_session({
    ["01 - Opener"] = source_text(),
    ["02 - Ballad"] = ballad_text(),
    ["03 - Closer"] = closer_text(),
  })
end

local ALL = { KICK, KEYS, "bus:drums", "bus:reverb", push.MASTER }

local function run(t, keys, targets)
  return assert(push.run(t.host, {
    session = t.s,
    source = project_of("01 - Opener"),
    targets = targets or t.projects,
    track_keys = keys or ALL,
  }))
end

local function song(t, name)
  return tracks_of(t.host.file_content(project_of(name)))
end

-- The AUXRECV lines of a track, sorted (their order does not matter to REAPER: each
-- names its sending track).
local function sends(track)
  local list = {}
  for _, line in ipairs(track.own) do
    if line:match("^AUXRECV ") then
      list[#list + 1] = line
    end
  end
  table.sort(list)
  return list
end

-- The lines of the first block named `name` in a list of trimmed lines (as tracks_of's
-- `all` or master_of give them), or nil.
local function block(lines, name)
  local out, depth
  for _, line in ipairs(lines) do
    if not depth and line == "<" .. name or (not depth and line:match("^<" .. name .. " ")) then
      depth = 0
    end
    if depth then
      out = out or {}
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

-- REVERB_CHAIN without its automation, as a push copies it.
local function chain_without_envelope()
  local out = {}
  for _, line in ipairs(trimmed(REVERB_CHAIN)) do
    out[#out + 1] = line
  end
  table.remove(out, 8) -- "<PARMENV ..."
  table.remove(out, 8) -- "ACT"
  table.remove(out, 8) -- "PT"
  table.remove(out, 8) -- ">"
  return out
end

describe("pushing routing", function()
  it("copies a send's level, pan and mute, pointing at the matching track of the target", function()
    local t = new_session()
    run(t)

    local ballad = song(t, "02 - Ballad")
    -- Kick is track 2 in this song (track 0 in the source).
    assert.are.same({ send(2, "0 0.5 0.1 0 0 0 0 0 -1:U 0 -1 ''") }, sends(ballad["bus:drums"] or ballad.Drums))
  end)

  it("adds a send the target lacks and removes one the source does not have", function()
    local t = new_session()
    run(t)

    local ballad = song(t, "02 - Ballad")
    assert.are.same({
      send(1, "0 0.3 0 0 0 0 0 0 -1:U 0 -1 ''"),
      send(2, "3 0.25 0 1 0 0 0 0 -1:U 0 -1 ''"),
    }, sends(ballad.Reverb))
    -- Keys sent to Drums only in this song: gone.
    assert.are.same({ send(2, "0 0.5 0.1 0 0 0 0 0 -1:U 0 -1 ''") }, sends(ballad.Drums))
  end)

  it("keeps the automation of a send whose level changes", function()
    local t = new_session()
    run(t)

    local reverb = song(t, "02 - Ballad").Reverb.all
    -- The send from Keys, then its envelope, as before.
    local at
    for i, line in ipairs(reverb) do
      if line == send(1, "0 0.3 0 0 0 0 0 0 -1:U 0 -1 ''") then
        at = i
      end
    end
    assert.is_number(at)
    assert.are.same({ "<AUXVOLENV", "ACT 1 -1", "PT 0 0.9 0", ">" }, { reverb[at + 1], reverb[at + 2], reverb[at + 3], reverb[at + 4] })
  end)

  it("copies the master / parent send and the hardware outputs", function()
    local t = new_session()
    run(t)

    local kick = song(t, "02 - Ballad")[KICK]
    assert.are.equal("MAINSEND 0 0", kick.lines.MAINSEND)
    assert.are.equal("HWOUT 2 0 0.5 0 0 0 0 -1:U -1", kick.lines.HWOUT)
  end)

  it("pushes the sends of the chosen tracks only", function()
    local t = new_session()
    run(t, { KEYS })

    local ballad = song(t, "02 - Ballad")
    -- Kick's send to Drums is as it was; Keys' sends are pushed.
    assert.are.same({ send(2, "0 0.8 0 0 0 0 0 0 -1:U 0 -1 ''") }, sends(ballad.Drums))
    assert.are.same({ send(1, "0 0.3 0 0 0 0 0 0 -1:U 0 -1 ''") }, sends(ballad.Reverb))
  end)

  it("skips and reports sends to a track the target lacks", function()
    local t = new_session()
    local results = run(t)

    local closer = results[2]
    assert.are.equal("03 - Closer", closer.name)
    assert.are.same({ "Reverb" }, closer.missing)
    assert.is_truthy(table.concat(closer.skipped, " "):find("Kick In: send to Reverb not pushed", 1, true))
    assert.is_truthy(table.concat(closer.skipped, " "):find("Keys: send to Reverb not pushed", 1, true))
  end)

  it("keeps a send with automation that the source does not have, and reports it", function()
    local t = new_session()
    local results = run(t)

    local drums = song(t, "03 - Closer").Drums
    assert.are.same({ send(0, "0 0.5 0.1 0 0 0 0 0 -1:U 0 -1 ''"), send(1, "0 1 0 0 0 0 0 0 -1:U 0 -1 ''") },
      sends(drums))
    assert.is_truthy(table.concat(results[2].skipped, " "):find("Keys: send to Drums: kept, it has automation", 1, true))
  end)
end)

describe("pushing bus track FX and master FX", function()
  it("matches bus tracks by name and copies their FX chain, without the source's automation", function()
    local t = new_session()
    run(t)

    local reverb = song(t, "02 - Ballad").Reverb
    assert.are.same(chain_without_envelope(), block(reverb.all, "FXCHAIN"))
    assert.are.equal("FX 1", reverb.lines.FX)
    assert.are.equal("PEAKCOL 33517460", reverb.lines.PEAKCOL)
  end)

  it("never changes the FX of channel tracks", function()
    local t = new_session()
    local before = block(song(t, "02 - Ballad")[KICK].all, "FXCHAIN")
    run(t)

    assert.are.same(before, block(song(t, "02 - Ballad")[KICK].all, "FXCHAIN"))
  end)

  it("keeps an FX chain with automation in the target, and reports it", function()
    local t = new_session()
    local before = block(song(t, "03 - Closer").Drums.all, "FXCHAIN")
    local results = run(t)

    assert.are.same(before, block(song(t, "03 - Closer").Drums.all, "FXCHAIN"))
    assert.is_truthy(table.concat(results[2].skipped, " "):find("Drums: FX chain kept, it has automation", 1, true))
  end)

  it("copies the master FX when the master track is chosen", function()
    local t = new_session()
    local results = run(t)

    local master = master_of(t.host.file_content(project_of("02 - Ballad")))
    assert.are.same(trimmed({ table.unpack(MASTER, 2) }), block(master, "MASTERFXLIST"))
    assert.is_truthy(table.concat(master, "\n"):find("MASTER_FX 1", 1, true))
    assert.is_truthy(table.concat(results[1].updated, ","):find("Master track", 1, true))
    -- Automated master FX stay.
    assert.is_truthy(table.concat(results[2].skipped, " "):find("Master track: FX chain kept", 1, true))
  end)

  it("leaves the master FX alone when the master track is not chosen", function()
    local t = new_session()
    local before = master_of(t.host.file_content(project_of("02 - Ballad")))
    run(t, { KICK, KEYS, "bus:drums", "bus:reverb" })

    assert.are.same(before, master_of(t.host.file_content(project_of("02 - Ballad"))))
  end)

  it("changes nothing when pushed again", function()
    local t = new_session()
    run(t)
    local results = run(t)

    assert.are.same({}, results[1].updated)
    assert.are.same({}, results[2].updated)
  end)
end)
