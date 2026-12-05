local fake_host = require("tests.support.fake_host")
local wav_bytes = require("tests.support.wav_bytes")
local rpp_reader = require("tests.support.rpp_reader")
local session = require("ReaperControl.session")
local overview = require("ReaperControl.overview")
local songs = require("ReaperControl.songs")
local song_project = require("ReaperControl.song_project")
local session_template = require("ReaperControl.session_template")
local channel_list = require("ReaperControl.channel_list")
local channel_tracks = require("ReaperControl.channel_tracks")
local rpp = require("ReaperControl.rpp")

local SESSION_DIR = "D:/Gigs/2026-11-22_Wuerzburg"
local OVERVIEW = SESSION_DIR .. "/Overview.rpp"
local TEMPLATE = SESSION_DIR .. "/SessionTemplate.rpp"
local EARLIER = "D:/Gigs/2026-10-03_Bamberg/SessionTemplate.rpp"
local KEY = song_project.CHANNEL_ID_KEY

local function project_path(name)
  return ("%s/Songs/%s/%s.rpp"):format(SESSION_DIR, name, name)
end

-- Channel IDs are fixed so the template texts below can refer to them.
local function fixed_ids(ids)
  local i = 0
  return function()
    i = i + 1
    return ids[i]
  end
end

-- A session (4 inputs, 1000 Hz) with three songs and the channels Kick (1), Keys (3/4),
-- IDs "kick00000000" and "keys00000000".
local function new_session(channels)
  local host = fake_host.new()
  host.add_file(SESSION_DIR .. "/Recording/00000001.WAV", wav_bytes.build({ inputs = 4, sample_rate = 1000, frames = 3000 }))
  local s = assert(session.open(host, SESSION_DIR))
  local list = channel_list.new({ new_id = fixed_ids({ "kick00000000", "keys00000000", "vox000000000" }) })
  for _, fields in ipairs(channels or { { name = "Kick", input = 1 }, { name = "Keys", left = 3, right = 4 } }) do
    channel_list.add(list, fields)
  end
  assert(channel_list.save(host, s.paths.channel_list, list))
  assert(overview.create(host, s))
  host.set_tab_regions(OVERVIEW, {
    { index = 1, name = "Opener", start_seconds = 0, end_seconds = 1 },
    { index = 2, name = "Ballad", start_seconds = 1, end_seconds = 2.5 },
    { index = 3, name = "Encore", start_seconds = 2.5, end_seconds = 3 },
  })
  return host, s, assert(songs.read(host, s)), list
end

-- A session template as the user might build it: a drum folder holding Kick, the Keys
-- track moved behind a reverb bus, master FX, and a send from Keys to the reverb.
local function template(ids)
  ids = ids or {}
  return table.concat({
    '<REAPER_PROJECT 0.1 "7.2/win64" 1733300000',
    "  SAMPLERATE 1000 1 0",
    "  <MASTERFXLIST",
    "    <VST \"VST: ReaEQ (Cockos)\" reaeq.dll 0 \"\" 1919247729",
    "      ZXF1cu5e7f4AAAAAAgAAAAEAAAAAAAAAAgAAAAAAAAAC",
    "    >",
    "  >",
    "  <TRACK {AAAA}",
    '    NAME "Drums"',
    "    ISBUS 1 1",
    "  >",
    "  <TRACK {BBBB}",
    '    NAME "' .. (ids.kick_name or "Kick") .. '"',
    "    VOLPAN 0.8 -0.2 -1 -1 1",
    "    ISBUS 2 -1",
    "    <EXT",
    "      " .. KEY .. " " .. (ids.kick or "kick00000000"),
    "    >",
    "  >",
    "  <TRACK {CCCC}",
    '    NAME "Reverb"',
    "    <FXCHAIN",
    "      <VST \"VST: ReaVerbate (Cockos)\" reaverbate.dll 0 \"\" 1919252066",
    "        ZXZhcu5e7f4AAAAAAgAAAAEAAAAAAAAAAgAAAAAAAAAC",
    "      >",
    "    >",
    "    AUXRECV 3 0 0.5 0 0 0 0 0 0 -1:U 0 -1 ''",
    "  >",
    "  <TRACK {DDDD}",
    '    NAME "' .. (ids.keys_name or "Piano") .. '"',
    "    NCHAN 2",
    "    <EXT",
    "      " .. KEY .. " " .. (ids.keys or "keys00000000"),
    "    >",
    "  >",
    "  <EXTENSIONS",
    "  >",
    ">",
  }, "\n") .. "\n"
end

local function create(host, s, result, number, options)
  return song_project.create(host, s, result, number, options)
end

local function tracks_of(host, file)
  return rpp_reader.read(host.file_content(file)).tracks
end

describe("creating song projects from the session template", function()
  it("creates each song's project from the template, named with song number and name", function()
    local host, s, result = new_session()
    host.add_file(TEMPLATE, template())

    for number = 1, 3 do
      local project, report = assert(create(host, s, result, number))
      assert.are.equal(project_path(song_project.name(result.songs[number])), project)
      assert.is_true(report.from_template)
    end

    assert.is_not_nil(host.file_content(project_path("01 - Opener")))
    assert.is_not_nil(host.file_content(project_path("02 - Ballad")))
    assert.is_not_nil(host.file_content(project_path("03 - Encore")))
  end)

  it("gives every song project the template's tracks, structure and settings, line for line, plus its audio", function()
    local host, s, result = new_session()
    host.add_file(TEMPLATE, template())

    for number = 1, 3 do
      local project = assert(create(host, s, result, number))
      assert.are.equal(template(), rpp.without_blocks(host.file_content(project), "ITEM"))
    end
  end)

  it("puts each channel file on the template track with its channel ID, wherever it was moved and whatever it was renamed to", function()
    local host, s, result = new_session()
    host.add_file(TEMPLATE, template())

    local project = assert(create(host, s, result, 2))

    local tracks = tracks_of(host, project)
    assert.are.same({ "Drums", "Kick", "Reverb", "Piano" }, { tracks[1].name, tracks[2].name, tracks[3].name, tracks[4].name })
    assert.are.same({}, tracks[1].items)
    assert.are.same({}, tracks[3].items)
    assert.are.same({ { position = 0, length = 1.5, name = "01 - Kick.wav", file = "media/01 - Kick.wav" } }, tracks[2].items)
    assert.are.same({ { position = 0, length = 1.5, name = "02 - Keys.wav", file = "media/02 - Keys.wav" } }, tracks[4].items)
    assert.is_not_nil(host.file_content(SESSION_DIR .. "/Songs/02 - Ballad/media/02 - Keys.wav"))
  end)

  it("sets the project to the session's sample rate", function()
    local host, s, result = new_session()
    host.add_file(TEMPLATE, (template():gsub("SAMPLERATE 1000 1 0", "SAMPLERATE 48000 1 0")))

    local project = assert(create(host, s, result, 1))

    assert.are.equal(1000, rpp_reader.read(host.file_content(project)).sample_rate)
  end)

  it("matches channel tracks by name when their IDs differ, and gives them the channel's ID", function()
    local host, s, result = new_session()
    host.add_file(TEMPLATE, template({ kick = "old000000001", keys = "old000000002", keys_name = "keys " }))

    local project, report = assert(create(host, s, result, 1))

    local tracks = tracks_of(host, project)
    assert.are.equal("kick00000000", tracks[2].ext[KEY])
    assert.are.equal("keys00000000", tracks[4].ext[KEY])
    assert.are.equal("media/02 - Keys.wav", tracks[4].items[1].file)
    assert.are.same({ "Kick", "Keys" }, { report.by_name[1].name, report.by_name[2].name })
    assert.truthy(channel_tracks.describe(report):find("Matched by name", 1, true))
  end)

  it("prefers the channel ID over the name", function()
    local host, s, result = new_session()
    -- The track named "Kick" holds the Keys channel's ID, and the other way round.
    host.add_file(TEMPLATE, template({ kick = "keys00000000", keys = "kick00000000", keys_name = "Keys" }))

    local project, report = assert(create(host, s, result, 1))

    local tracks = tracks_of(host, project)
    assert.are.equal("media/02 - Keys.wav", tracks[2].items[1].file)
    assert.are.equal("media/01 - Kick.wav", tracks[4].items[1].file)
    assert.are.same({}, report.by_name)
  end)

  it("never matches a bus track, even one named like a channel", function()
    local host, s, result = new_session({ { name = "Kick", input = 1 }, { name = "Keys", left = 3, right = 4 }, { name = "Reverb", input = 2 } })
    host.add_file(TEMPLATE, template())

    local project = assert(create(host, s, result, 1))

    local tracks = tracks_of(host, project)
    assert.are.same({}, tracks[3].items)
    assert.are.equal(5, #tracks)
  end)

  it("appends a track for a channel the template has no track for, and reports it", function()
    local host, s, result = new_session({ { name = "Kick", input = 1 }, { name = "Keys", left = 3, right = 4 }, { name = "Vox", input = 2 } })
    host.add_file(TEMPLATE, template())

    local project, report = assert(create(host, s, result, 1))

    local tracks = tracks_of(host, project)
    assert.are.equal(5, #tracks)
    assert.are.equal("Vox", tracks[5].name)
    assert.are.equal("vox000000000", tracks[5].ext[KEY])
    assert.are.equal("media/03 - Vox.wav", tracks[5].items[1].file)
    -- After the last track, before the blocks that follow the tracks.
    assert.truthy(host.file_content(project):find("ReaperControl_channel_id \"vox000000000\"\n.-<EXTENSIONS"))
    assert.are.equal("Vox", report.appended[1].name)
    assert.truthy(channel_tracks.describe(report):find("appended at the end: Vox", 1, true))
  end)

  it("keeps a template channel track that matches no channel, without audio, and reports it", function()
    local host, s, result = new_session({ { name = "Kick", input = 1 } })
    host.add_file(TEMPLATE, template())

    local project, report = assert(create(host, s, result, 1))

    local tracks = tracks_of(host, project)
    assert.are.equal(4, #tracks)
    assert.are.equal("Piano", tracks[4].name)
    assert.are.same({}, tracks[4].items)
    assert.are.same({ "Piano" }, report.unmatched)
    assert.truthy(channel_tracks.describe(report):find("kept without audio: Piano", 1, true))
  end)

  it("gives a duplicated channel track no audio and reports it", function()
    local host, s, result = new_session()
    local text = template():gsub('NAME "Reverb"', 'NAME "Reverb"\n    <EXT\n      ' .. KEY .. ' kick00000000\n    >')
    host.add_file(TEMPLATE, text)

    local project, report = assert(create(host, s, result, 1))

    local tracks = tracks_of(host, project)
    assert.are.equal(1, #tracks[2].items)
    assert.are.same({}, tracks[3].items)
    assert.are.same({ "Reverb" }, report.unmatched)
  end)

  it("reports nothing when every channel track matches by ID", function()
    local host, s, result = new_session()
    host.add_file(TEMPLATE, template())

    local _, report = assert(create(host, s, result, 1))

    assert.is_nil(channel_tracks.describe(report))
  end)

  it("refuses a session template that is not a REAPER project", function()
    local host, s, result = new_session()
    host.add_file(TEMPLATE, "garbage")

    local ok, err = create(host, s, result, 1)

    assert.is_nil(ok)
    assert.truthy(err:find("not a REAPER project", 1, true))
    assert.are.same({}, host.render_jobs)
  end)

  it("does not open the project when asked not to", function()
    local host, s, result = new_session()

    assert(create(host, s, result, 1, { open = false }))

    assert.are.same({ OVERVIEW }, host.opened_projects)
  end)
end)

describe("replacing existing song projects", function()
  it("never replaces one unless asked", function()
    local host, s, result = new_session()
    host.add_file(project_path("01 - Opener"), "my mix")

    local ok, err = create(host, s, result, 1)

    assert.is_nil(ok)
    assert.truthy(err:find("already exists", 1, true))
    assert.are.equal("my mix", host.file_content(project_path("01 - Opener")))
  end)

  it("replaces one from the template when asked", function()
    local host, s, result = new_session()
    host.add_file(project_path("01 - Opener"), "my mix")
    host.add_file(TEMPLATE, template())

    assert(create(host, s, result, 1, { replace = true }))

    assert.are.equal(template(), rpp.without_blocks(host.file_content(project_path("01 - Opener")), "ITEM"))
  end)

  it("refuses to replace one that is open in REAPER", function()
    local host, s, result = new_session()
    assert(create(host, s, result, 1))
    local before = host.file_content(project_path("01 - Opener"))

    local ok, err = create(host, s, result, 1, { replace = true })

    assert.is_nil(ok)
    assert.truthy(err:find("Close its tab", 1, true))
    assert.are.equal(before, host.file_content(project_path("01 - Opener")))
    assert.are.equal(1, #host.render_jobs)

    host.close_tab(project_path("01 - Opener"))
    assert(create(host, s, result, 1, { replace = true }))
  end)
end)

describe("using a session template from an earlier session", function()
  it("makes it this session's template, matched to this channel list", function()
    local host, s, result = new_session({ { name = "Kick", input = 1 }, { name = "Keys", left = 3, right = 4 }, { name = "Vox", input = 2 } })
    host.add_file(EARLIER, template({ kick = "old000000001", keys = "old000000002", keys_name = "Keys" }))

    local report = assert(session_template.adopt(host, s, EARLIER))

    local tracks = rpp_reader.read(host.file_content(TEMPLATE)).tracks
    assert.are.same({ "Drums", "Kick", "Reverb", "Keys", "Vox" },
      { tracks[1].name, tracks[2].name, tracks[3].name, tracks[4].name, tracks[5].name })
    assert.are.same({ "kick00000000", "keys00000000", "vox000000000" }, { tracks[2].ext[KEY], tracks[4].ext[KEY], tracks[5].ext[KEY] })
    for _, track in ipairs(tracks) do
      assert.are.same({}, track.items)
    end
    assert.are.equal(2, #report.by_name)
    assert.are.equal("Vox", report.appended[1].name)
    assert.truthy(host.file_content(TEMPLATE):find("ReaVerbate", 1, true))
    -- The earlier session's file is only read.
    assert.are.equal(template({ kick = "old000000001", keys = "old000000002", keys_name = "Keys" }), host.file_content(EARLIER))

    -- Song projects created afterwards match everything by ID.
    local _, song_report = assert(create(host, s, result, 1))
    assert.is_nil(channel_tracks.describe(song_report))
  end)

  it("drops audio items and sets this session's sample rate", function()
    local host, s = new_session()
    local text = template():gsub("SAMPLERATE 1000", "SAMPLERATE 48000")
      :gsub("(    ISBUS 2 %-1\n)", "%1    <ITEM\n      POSITION 0\n    >\n")
    host.add_file(EARLIER, text)

    assert(session_template.adopt(host, s, EARLIER))

    local project = rpp_reader.read(host.file_content(TEMPLATE))
    assert.are.equal(1000, project.sample_rate)
    assert.are.same({}, project.tracks[2].items)
  end)

  it("replaces this session's template", function()
    local host, s = new_session()
    host.add_file(TEMPLATE, "old")
    host.add_file(EARLIER, template())

    assert(session_template.adopt(host, s, EARLIER))

    assert.are.equal(template(), host.file_content(TEMPLATE))
  end)

  it("refuses this session's own template", function()
    local host, s = new_session()
    host.add_file(TEMPLATE, template())

    local ok, err = session_template.adopt(host, s, (TEMPLATE:gsub("/", "\\")))

    assert.is_nil(ok)
    assert.truthy(err:find("own session template", 1, true))
  end)

  it("refuses a file that is not a REAPER project", function()
    local host, s = new_session()
    host.add_file(EARLIER, "hello")

    local ok, err = session_template.adopt(host, s, EARLIER)

    assert.is_nil(ok)
    assert.truthy(err:find("not a REAPER project", 1, true))
    assert.is_nil(host.file_content(TEMPLATE))
  end)

  it("needs a valid channel list", function()
    local host, s = new_session()
    host.add_file(EARLIER, template())
    local list = channel_list.new()
    channel_list.add(list, { name = "Kick", input = 99 })
    assert(channel_list.save(host, s.paths.channel_list, list))

    local ok, err = session_template.adopt(host, s, EARLIER)

    assert.is_nil(ok)
    assert.truthy(err:find("input 99", 1, true))
    assert.is_nil(host.file_content(TEMPLATE))
  end)
end)
