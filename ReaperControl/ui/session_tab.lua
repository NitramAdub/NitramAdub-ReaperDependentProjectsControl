-- The Session tab: pick a session folder and show what was found. No logic here.

local session = require("ReaperControl.session")
local format = require("ReaperControl.format")

local session_tab = {}

local ERROR_COLOR = 0xFF6060FF

local function open(app, dir)
  local s, err = session.open(app.host, dir)
  app.session = s
  app.session_error = err
  if s then
    app.session_dir_input = s.dir
    app.host.set_stored_value("session", "last_dir", s.dir)
  end
end

local function browse(app)
  local initial = app.session_dir_input ~= "" and (app.session_dir_input .. "/" .. session.RECORDING_DIR .. "/") or ""
  local file = app.host.choose_file("Pick any chunk in the session's Recording folder", initial, "*.WAV")
  if not file then
    return
  end
  local dir, err = session.dir_from_chunk(file)
  if dir then
    open(app, dir)
  else
    app.session = nil
    app.session_error = err
  end
end

function session_tab.init(app)
  app.session_dir_input = app.host.get_stored_value("session", "last_dir") or ""
end

function session_tab.draw(ImGui, ctx, app)
  ImGui.Text(ctx, "Session folder (holds the chunks in Recording/):")
  ImGui.SetNextItemWidth(ctx, -160)
  local _, value = ImGui.InputText(ctx, "##session_dir", app.session_dir_input)
  app.session_dir_input = value
  ImGui.SameLine(ctx)
  if ImGui.Button(ctx, "Browse...") then
    browse(app)
  end
  ImGui.SameLine(ctx)
  if ImGui.Button(ctx, "Load") then
    open(app, app.session_dir_input)
  end

  ImGui.Spacing(ctx)

  if app.session_error then
    ImGui.PushTextWrapPos(ctx, 0)
    ImGui.TextColored(ctx, ERROR_COLOR, app.session_error)
    ImGui.PopTextWrapPos(ctx)
    return
  end

  local s = app.session
  if not s then
    ImGui.TextDisabled(ctx, "No session loaded.")
    return
  end

  ImGui.Text(ctx, "Length: " .. format.duration(s.length_seconds))
  ImGui.Text(ctx, "Format: " .. format.audio(s.inputs, s.sample_rate, s.bit_depth))
  ImGui.Text(ctx, ("Chunks: %d"):format(#s.chunks))

  ImGui.Spacing(ctx)
  if ImGui.BeginTable(ctx, "chunks", 3, ImGui.TableFlags_Borders | ImGui.TableFlags_RowBg) then
    ImGui.TableSetupColumn(ctx, "Chunk")
    ImGui.TableSetupColumn(ctx, "Starts at")
    ImGui.TableSetupColumn(ctx, "Length")
    ImGui.TableHeadersRow(ctx)
    for _, chunk in ipairs(s.chunks) do
      ImGui.TableNextRow(ctx)
      ImGui.TableNextColumn(ctx)
      ImGui.Text(ctx, chunk.name)
      ImGui.TableNextColumn(ctx)
      ImGui.Text(ctx, format.duration(chunk.offset_seconds))
      ImGui.TableNextColumn(ctx)
      ImGui.Text(ctx, format.duration(chunk.length_seconds))
    end
    ImGui.EndTable(ctx)
  end
end

return session_tab
