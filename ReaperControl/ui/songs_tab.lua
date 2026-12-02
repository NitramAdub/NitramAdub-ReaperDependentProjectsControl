-- The Songs tab: create or open the overview project and list the songs marked in it
-- as regions. No logic here.

local overview = require("ReaperControl.overview")
local songs = require("ReaperControl.songs")
local format = require("ReaperControl.format")

local songs_tab = {}

local ERROR_COLOR = 0xFF6060FF
local NOTE_COLOR = 0x80C0FFFF

local function refresh(app)
  app.songs_for = app.session.dir
  app.songs, app.songs_error = songs.read(app.host, app.session)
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
    refresh(app)
  end

  toolbar(ImGui, ctx, app)
  ImGui.Spacing(ctx)

  messages(ImGui, ctx, app)
  ImGui.Spacing(ctx)

  if not app.songs then
    return
  end
  local flags = ImGui.TableFlags_Borders | ImGui.TableFlags_RowBg | ImGui.TableFlags_ScrollY
  if ImGui.BeginTable(ctx, "songs", 5, flags) then
    ImGui.TableSetupScrollFreeze(ctx, 0, 1)
    ImGui.TableSetupColumn(ctx, "#", ImGui.TableColumnFlags_WidthFixed, 28)
    ImGui.TableSetupColumn(ctx, "Song", ImGui.TableColumnFlags_WidthStretch)
    ImGui.TableSetupColumn(ctx, "Start", ImGui.TableColumnFlags_WidthFixed, 80)
    ImGui.TableSetupColumn(ctx, "End", ImGui.TableColumnFlags_WidthFixed, 80)
    ImGui.TableSetupColumn(ctx, "Length", ImGui.TableColumnFlags_WidthFixed, 80)
    ImGui.TableHeadersRow(ctx)
    for _, song in ipairs(app.songs.songs) do
      ImGui.TableNextRow(ctx)
      ImGui.TableNextColumn(ctx)
      ImGui.Text(ctx, ("%02d"):format(song.number))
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
    end
    ImGui.EndTable(ctx)
  end
end

return songs_tab
