local fake_host = require("tests.support.fake_host")
local wav_bytes = require("tests.support.wav_bytes")
local rpp_reader = require("tests.support.rpp_reader")
local session = require("ReaperControl.session")
local overview = require("ReaperControl.overview")
local songs = require("ReaperControl.songs")
local song_project = require("ReaperControl.song_project")
local session_template = require("ReaperControl.session_template")
local channel_list = require("ReaperControl.channel_list")

local SESSION_DIR = "D:/Gigs/2026-11-22_Wuerzburg"
local OVERVIEW = SESSION_DIR .. "/Overview.rpp"
local PROJECT = SESSION_DIR .. "/Songs/01 - Opener/01 - Opener.rpp"
local TEMPLATE = SESSION_DIR .. "/SessionTemplate.rpp"

-- A session with one song "Opener"; its song project is created unless `no_project`.
local function new_session(no_project)
  local host = fake_host.new()
  host.add_file(SESSION_DIR .. "/Recording/00000001.WAV", wav_bytes.build({ inputs = 4, sample_rate = 1000, frames = 3000 }))
  local s = assert(session.open(host, SESSION_DIR))
  local list = channel_list.new()
  channel_list.add(list, { name = "Kick", input = 1 })
  channel_list.add(list, { name = "Keys", left = 3, right = 4 })
  assert(channel_list.save(host, s.paths.channel_list, list))
  assert(overview.create(host, s))
  host.set_tab_regions(OVERVIEW, { { index = 1, name = "Opener", start_seconds = 0.5, end_seconds = 2.5 } })
  local result = assert(songs.read(host, s))
  if not no_project then
    assert(song_project.create(host, s, result, 1))
  end
  return host, s, result.songs[1], list
end

-- A song project as the user might have structured it in REAPER: a folder track, the
-- channel tracks inside it (with their items), and a reverb bus with FX.
local STRUCTURED = table.concat({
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
  '    NAME "Kick"',
  "    VOLPAN 0.8 -0.2 -1 -1 1",
  "    ISBUS 2 -1",
  "    <EXT",
  "      ReaperControl_channel_id abc123abc123",
  "    >",
  "    <ITEM",
  "      POSITION 0",
  "      <SOURCE WAVE",
  '        FILE "media/01 - Kick.wav"',
  "      >",
  "    >",
  "  >",
  "  <TRACK {CCCC}",
  '    NAME "Reverb"',
  "    <FXCHAIN",
  "      <VST \"VST: ReaVerbate (Cockos)\" reaverbate.dll 0 \"\" 1919252066",
  "        ZXZhcu5e7f4AAAAAAgAAAAEAAAAAAAAAAgAAAAAAAAAC",
  "      >",
  "    >",
  "  >",
  ">",
}, "\n") .. "\n"

describe("saving the session template", function()
  it("writes <session>/SessionTemplate.rpp", function()
    local host, s, song = new_session()

    assert(session_template.save(host, s, song))

    assert.are.equal(TEMPLATE, s.paths.session_template)
    assert.is_not_nil(host.file_content(TEMPLATE))
    assert.is_true(session_template.exists(host, s))
  end)

  it("keeps the tracks with their channel IDs but no audio items", function()
    local host, s, song, list = new_session()

    assert(session_template.save(host, s, song))

    local tracks = rpp_reader.read(host.file_content(TEMPLATE)).tracks
    assert.are.equal(2, #tracks)
    for i, channel in ipairs(list.channels) do
      assert.are.equal(channel.name, tracks[i].name)
      assert.are.equal(channel.id, tracks[i].ext[song_project.CHANNEL_ID_KEY])
      assert.are.same({}, tracks[i].items)
    end
    assert.is_nil(host.file_content(TEMPLATE):find("<SOURCE", 1, true))
  end)

  it("keeps the structure and settings the user built, line for line, without the items", function()
    local host, s, song = new_session()
    host.set_tab_text(PROJECT, STRUCTURED)

    assert(session_template.save(host, s, song))

    local expected = STRUCTURED:gsub("    <ITEM\n.-\n    >\n", "")
    assert.are.equal(expected, host.file_content(TEMPLATE))
  end)

  it("saves the song project's open tab first, so unsaved changes count", function()
    local host, s, song = new_session()
    host.set_tab_text(PROJECT, STRUCTURED)

    assert(session_template.save(host, s, song))

    assert.are.same({ PROJECT }, host.saved_projects)
    assert.are.equal(STRUCTURED, host.file_content(PROJECT))
  end)

  it("reads the saved file when the song project is not open", function()
    local host, s, song = new_session(true)
    host.add_file(PROJECT, STRUCTURED)

    assert(session_template.save(host, s, song))

    assert.are.same({}, host.saved_projects)
    assert.truthy(host.file_content(TEMPLATE):find("ReaVerbate", 1, true))
  end)

  it("replaces an earlier session template", function()
    local host, s, song = new_session()
    host.add_file(TEMPLATE, "old")
    host.set_tab_text(PROJECT, STRUCTURED)

    assert(session_template.save(host, s, song))

    assert.truthy(host.file_content(TEMPLATE):find("Reverb", 1, true))
  end)

  it("needs the song's project", function()
    local host, s, song = new_session(true)

    local ok, err = session_template.save(host, s, song)

    assert.is_nil(ok)
    assert.truthy(err:find("no song project", 1, true))
    assert.is_nil(host.file_content(TEMPLATE))
  end)
end)
