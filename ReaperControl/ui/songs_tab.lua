-- The Songs tab: create or open the overview project, list the songs marked in it as
-- regions, create a song's project, save the session template from it (or use an earlier
-- session's), and create all song projects from it. No logic here.

local overview = require("ReaperControl.overview")
local songs = require("ReaperControl.songs")
local song_project = require("ReaperControl.song_project")
local session_template = require("ReaperControl.session_template")
local channel_tracks = require("ReaperControl.channel_tracks")
local format = require("ReaperControl.format")

local songs_tab = {}

local ERROR_COLOR = 0xFF6060FF
local NOTE_COLOR = 0x80C0FFFF

local function refresh(app)
  app.songs_for = app.session.dir
  app.songs, app.songs_error = songs.read(app.host, app.session)
  -- Which songs have a song project, and whether there is a session template, looked up
  -- once here rather than every frame.
  app.has_template = session_template.exists(app.host, app.session)
  app.song_projects = {}
  for _, song in ipairs(app.songs and app.songs.songs or {}) do
    app.song_projects[song.number] = song_project.exists(app.host, app.session, song)
  end
  if app.selected_song and not (app.songs and app.songs.songs[app.selected_song]) then
    app.selected_song = nil
  end
end

local function selected(app)
  return app.songs and app.selected_song and app.songs.songs[app.selected_song]
end

-- Long actions run one frame after the click, so their note is on screen while REAPER
-- is busy.
local function later(app, note, action)
  app.songs_error = nil
  app.songs_note = note
  app.songs_pending = { action = action, frames = 0 }
end

local function run_pending(app)
  local pending = app.songs_pending
  if not pending then
    return
  end
  pending.frames = pending.frames + 1
  if pending.frames > 1 then
    app.songs_pending = nil
    pending.action()
  end
end

local function create_song_project(app, song)
  later(app, ("Extracting the channel files of %s. REAPER may not respond for a while."):format(song_project.name(song)),
    function()
      local project, report = song_project.create(app.host, app.session, app.songs, song.number)
      refresh(app)
      if project then
        if report.from_template then
          app.songs_note = ("Created %s from the session template. %s"):format(project, channel_tracks.describe(report) or "")
        else
          app.songs_note = ("Created %s. Build the track structure in it (folder tracks, bus tracks, order), then press Save session template.")
            :format(project)
        end
      else
        local err = report
        app.songs_note = nil
        app.songs_error = err
      end
    end)
end

local function save_template(app, song)
  local replacing = session_template.exists(app.host, app.session)
  local ok, err = session_template.save(app.host, app.session, song)
  refresh(app)
  if ok then
    app.songs_error = nil
    app.songs_note = ("%s the session template %s from %s.")
      :format(replacing and "Replaced" or "Saved", app.session.paths.session_template, song_project.name(song))
  else
    app.songs_note = nil
    app.songs_error = err
  end
end

-- Creating all song projects: one song per step, so the progress note is drawn in between.
local function create_next(app, run)
  run.index = run.index + 1
  local song = run.songs[run.index]
  if not song then
    refresh(app)
    local parts = { ("Created %d of %d song projects from the session template."):format(run.created, #run.songs) }
    if run.skipped > 0 then
      parts[#parts + 1] = ("Kept %d existing."):format(run.skipped)
    end
    if run.report then
      parts[#parts + 1] = channel_tracks.describe(run.report)
    end
    app.songs_note = table.concat(parts, " ")
    app.songs_error = #run.errors > 0 and table.concat(run.errors, " ") or nil
    return
  end
  later(app, ("Creating song project %d of %d: %s. REAPER may not respond for a while.")
    :format(run.index, #run.songs, song_project.name(song)), function()
      local project, report = song_project.create(app.host, app.session, app.songs, song.number,
        { replace = run.replace, open = false })
      if project then
        run.created = run.created + 1
        run.report = run.report or report
      else
        run.errors[#run.errors + 1] = ("%s: %s"):format(song_project.name(song), report)
      end
      create_next(app, run)
    end)
end

-- replace: nil = only songs without a song project, true = all songs.
local function create_all(app, replace)
  local run = { songs = {}, index = 0, created = 0, skipped = 0, errors = {}, replace = replace }
  for _, song in ipairs(app.songs.songs) do
    if replace or not app.song_projects[song.number] then
      run.songs[#run.songs + 1] = song
    else
      run.skipped = run.skipped + 1
    end
  end
  app.songs_error = nil
  create_next(app, run)
end

local function existing_projects(app)
  local names = {}
  for _, song in ipairs(app.songs.songs) do
    if app.song_projects[song.number] then
      names[#names + 1] = song_project.name(song)
    end
  end
  return names
end

local function adopt_template(app, file)
  local report, err = session_template.adopt(app.host, app.session, file)
  refresh(app)
  if report then
    app.songs_error = nil
    app.songs_note = ("This session's template %s is now made from %s. %s")
      :format(app.session.paths.session_template, file, channel_tracks.describe(report) or "All channel tracks matched by channel ID.")
  else
    app.songs_note = nil
    app.songs_error = err
  end
end

local function choose_earlier_template(app)
  local file = app.host.choose_file("Pick the session template (SessionTemplate.rpp) of an earlier session", "", "*.rpp")
  if not file then
    return
  end
  if app.has_template then
    app.songs_confirm = { kind = "adopt", file = file }
  else
    adopt_template(app, file)
  end
end

local function create(app)
  local ok, err = overview.create(app.host, app.session)
  if ok then
    app.songs_note = "Created " .. app.session.paths.overview .. ". Mark each song as a region in it and name the region after the song."
  else
    app.songs_note = nil
  end
  refresh(app)
  if err then
    app.songs_error = err
  end
end

local function open(app)
  local ok, err = overview.open(app.host, app.session)
  if not ok then
    app.songs_error = err
  end
end

-- Called by the window whenever the tab is brought to the front.
function songs_tab.on_show(app)
  if app.session then
    refresh(app)
  end
end

local function toolbar(ImGui, ctx, app)
  if not overview.exists(app.host, app.session) then
    if ImGui.Button(ctx, "Create overview project") then
      create(app)
    end
    return
  end
  if ImGui.Button(ctx, "Open overview project") then
    open(app)
  end
  ImGui.SameLine(ctx)
  if ImGui.Button(ctx, "Refresh songs") then
    app.songs_note = nil
    refresh(app)
  end
end

-- Actions on the song selected in the table. The buttons are always there (disabled when
-- they do not apply), so nothing moves when the selection changes.
local function song_actions(ImGui, ctx, app)
  local song = selected(app)
  local has_project = song and app.song_projects[song.number]
  local busy = app.songs_pending ~= nil

  ImGui.BeginDisabled(ctx, busy or not song or has_project)
  if ImGui.Button(ctx, "Create song project") then
    create_song_project(app, song)
  end
  ImGui.EndDisabled(ctx)
  ImGui.SameLine(ctx)
  ImGui.BeginDisabled(ctx, busy or not has_project)
  if ImGui.Button(ctx, "Open song project") then
    local ok, err = song_project.open(app.host, app.session, song)
    if not ok then
      app.songs_error = err
    end
  end
  ImGui.SameLine(ctx)
  if ImGui.Button(ctx, "Save session template") then
    save_template(app, song)
  end
  ImGui.EndDisabled(ctx)
  ImGui.SameLine(ctx)
  if song then
    ImGui.Text(ctx, song_project.name(song))
  else
    ImGui.TextDisabled(ctx, "Select a song in the table.")
  end
end

-- The session template and creating every song project from it. Buttons are always
-- there (disabled when they do not apply), so nothing moves.
local function template_actions(ImGui, ctx, app)
  local busy = app.songs_pending ~= nil
  local has_template = app.has_template
  local can_create = has_template and #app.songs.songs > 0 and #app.songs.errors == 0

  ImGui.BeginDisabled(ctx, busy or not can_create)
  if ImGui.Button(ctx, "Create all song projects") then
    if #existing_projects(app) > 0 then
      app.songs_confirm = { kind = "create_all", existing = existing_projects(app) }
    else
      create_all(app)
    end
  end
  ImGui.EndDisabled(ctx)
  ImGui.SameLine(ctx)
  ImGui.BeginDisabled(ctx, busy)
  if ImGui.Button(ctx, "Use earlier session template...") then
    choose_earlier_template(app)
  end
  ImGui.EndDisabled(ctx)
  ImGui.SameLine(ctx)
  if has_template then
    ImGui.Text(ctx, "Session template saved.")
  else
    ImGui.TextDisabled(ctx, "No session template yet.")
  end
end

-- Questions asked before an action that replaces files.
local CONFIRM_TITLE = "Confirm##songs"

local function confirm_popup(ImGui, ctx, app)
  local confirm = app.songs_confirm
  if not confirm then
    return
  end
  if not ImGui.IsPopupOpen(ctx, CONFIRM_TITLE) then
    ImGui.OpenPopup(ctx, CONFIRM_TITLE)
  end
  if not ImGui.BeginPopupModal(ctx, CONFIRM_TITLE, nil, ImGui.WindowFlags_AlwaysAutoResize) then
    return
  end
  local function close()
    app.songs_confirm = nil
    ImGui.CloseCurrentPopup(ctx)
  end
  if confirm.kind == "create_all" then
    ImGui.Text(ctx, ("%d song project(s) already exist:"):format(#confirm.existing))
    ImGui.Text(ctx, "  " .. table.concat(confirm.existing, "\n  "))
    ImGui.Text(ctx, "Replacing one rewrites it from the session template: the mix in it is lost.")
    ImGui.Text(ctx, "Song projects open in REAPER are not replaced; close their tabs first.")
    if ImGui.Button(ctx, "Keep them") then
      close()
      create_all(app)
    end
    ImGui.SameLine(ctx)
    if ImGui.Button(ctx, "Replace them") then
      close()
      create_all(app, true)
    end
  else
    ImGui.Text(ctx, "This session already has a session template.")
    ImGui.Text(ctx, "Replace it with " .. confirm.file .. "?")
    if ImGui.Button(ctx, "Replace it") then
      close()
      adopt_template(app, confirm.file)
    end
  end
  ImGui.SameLine(ctx)
  if ImGui.Button(ctx, "Cancel") then
    close()
  end
  ImGui.EndPopup(ctx)
end

-- Notes and errors in an area of fixed height (scrolling if needed), so the table
-- below never moves while the user is clicking in it.
local MESSAGE_LINES = 4

local function messages(ImGui, ctx, app)
  local height = ImGui.GetTextLineHeightWithSpacing(ctx) * MESSAGE_LINES
  if not ImGui.BeginChild(ctx, "messages", 0, height) then
    return
  end
  ImGui.PushTextWrapPos(ctx, 0)
  if app.songs_error then
    ImGui.TextColored(ctx, ERROR_COLOR, app.songs_error)
  end
  if app.songs then
    for _, err in ipairs(app.songs.errors) do
      ImGui.TextColored(ctx, ERROR_COLOR, err)
    end
  end
  if app.songs_note then
    ImGui.TextColored(ctx, NOTE_COLOR, app.songs_note)
  elseif app.songs and #app.songs.songs == 0 then
    ImGui.TextColored(ctx, NOTE_COLOR, "No song regions yet. Mark each song as a region in the overview project, then press Refresh songs.")
  end
  ImGui.PopTextWrapPos(ctx)
  ImGui.EndChild(ctx)
end

function songs_tab.draw(ImGui, ctx, app)
  if not app.session then
    ImGui.TextDisabled(ctx, "Load a session on the Session tab first.")
    return
  end
  if app.songs_for ~= app.session.dir then
    app.songs_note = nil
    app.selected_song = nil
    refresh(app)
  end
  run_pending(app)

  toolbar(ImGui, ctx, app)
  if app.songs then
    song_actions(ImGui, ctx, app)
    template_actions(ImGui, ctx, app)
    confirm_popup(ImGui, ctx, app)
  end
  ImGui.Spacing(ctx)

  messages(ImGui, ctx, app)
  ImGui.Spacing(ctx)

  if not app.songs then
    return
  end
  local flags = ImGui.TableFlags_Borders | ImGui.TableFlags_RowBg | ImGui.TableFlags_ScrollY
  if ImGui.BeginTable(ctx, "songs", 6, flags) then
    ImGui.TableSetupScrollFreeze(ctx, 0, 1)
    ImGui.TableSetupColumn(ctx, "#", ImGui.TableColumnFlags_WidthFixed, 28)
    ImGui.TableSetupColumn(ctx, "Song", ImGui.TableColumnFlags_WidthStretch)
    ImGui.TableSetupColumn(ctx, "Start", ImGui.TableColumnFlags_WidthFixed, 80)
    ImGui.TableSetupColumn(ctx, "End", ImGui.TableColumnFlags_WidthFixed, 80)
    ImGui.TableSetupColumn(ctx, "Length", ImGui.TableColumnFlags_WidthFixed, 80)
    ImGui.TableSetupColumn(ctx, "Song project", ImGui.TableColumnFlags_WidthFixed, 90)
    ImGui.TableHeadersRow(ctx)
    for _, song in ipairs(app.songs.songs) do
      ImGui.TableNextRow(ctx)
      ImGui.TableNextColumn(ctx)
      -- The whole row is clickable and selects the song.
      local label = ("%02d##song%d"):format(song.number, song.number)
      if ImGui.Selectable(ctx, label, app.selected_song == song.number, ImGui.SelectableFlags_SpanAllColumns) then
        app.selected_song = song.number
      end
      ImGui.TableNextColumn(ctx)
      if song.name == "" then
        ImGui.TextColored(ctx, ERROR_COLOR, "(no name)")
      else
        ImGui.Text(ctx, song.name)
      end
      ImGui.TableNextColumn(ctx)
      ImGui.Text(ctx, format.position(song.start_seconds))
      ImGui.TableNextColumn(ctx)
      ImGui.Text(ctx, format.position(song.end_seconds))
      ImGui.TableNextColumn(ctx)
      ImGui.Text(ctx, format.duration(song.length_seconds))
      ImGui.TableNextColumn(ctx)
      if app.song_projects[song.number] then
        ImGui.Text(ctx, "yes")
      end
    end
    ImGui.EndTable(ctx)
  end
end

return songs_tab
