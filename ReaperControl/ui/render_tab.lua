-- The Render tab: render all or selected songs in one batch with identical settings, and
-- see each song's loudness (LUFS) and true peak. No logic here.

local songs = require("ReaperControl.songs")
local render = require("ReaperControl.render")
local push = require("ReaperControl.push")

local render_tab = {}

local ERROR_COLOR = 0xFF6060FF
local NOTE_COLOR = 0x80C0FFFF

-- The state of this tab: app.render = { for_dir, entries (render.songs), rows (report
-- rows by song name), unticked = { name -> true }, tail, note, error, confirm, batch }.
local function state(app)
  app.render = app.render or { unticked = {}, tail = render.TAIL_SECONDS, entries = {}, rows = {} }
  return app.render
end

local function refresh(app)
  local p = state(app)
  p.for_dir = app.session.dir
  p.error = nil
  local result, err = songs.read(app.host, app.session)
  p.entries = result and render.songs(app.host, app.session, result) or {}
  if not result then
    p.error = err
  end
  p.rows = {}
  for _, row in ipairs(render.read_report(app.host, app.session)) do
    p.rows[row.name] = row
  end
end

-- Called by the window whenever the tab is brought to the front.
function render_tab.on_show(app)
  if app.session and not (app.render and app.render.batch) then
    refresh(app)
  end
end

local function ticked(p)
  local list = {}
  for _, e in ipairs(p.entries) do
    if e.has_project and not p.unticked[e.name] then
      list[#list + 1] = e
    end
  end
  return list
end

-- The batch renders one song per frame step, so its progress is on screen while REAPER
-- is busy: batch = { entries, index, results, frames }.
local function start_batch(app, entries)
  local p = state(app)
  p.error = nil
  p.batch = { entries = entries, index = 1, results = {}, frames = 0, tail = p.tail }
  p.note = ("Rendering 1 of %d: %s..."):format(#entries, entries[1].name)
end

local function run_batch(app)
  local p = state(app)
  local batch = p.batch
  if not batch then
    return
  end
  batch.frames = batch.frames + 1
  if batch.frames < 2 then
    return
  end
  batch.frames = 0
  local entry = batch.entries[batch.index]
  batch.results[#batch.results + 1] = render.one(app.host, app.session, entry, batch.tail)
  batch.index = batch.index + 1
  if batch.index <= #batch.entries then
    p.note = ("Rendering %d of %d: %s..."):format(batch.index, #batch.entries, batch.entries[batch.index].name)
    return
  end
  p.batch = nil
  local _, err = render.save_report(app.host, app.session, batch.results)
  refresh(app)
  p.note = render.describe(batch.results)
  p.error = err
end

local function settings_rows(ImGui, ctx, app)
  local p = state(app)
  ImGui.Text(ctx, "Tail (s):")
  ImGui.SameLine(ctx)
  ImGui.SetNextItemWidth(ctx, 110)
  ImGui.BeginDisabled(ctx, p.batch ~= nil)
  local changed, value = ImGui.InputDouble(ctx, "##tail", p.tail, 0.5, 1, "%.1f")
  if changed then
    p.tail = math.max(0, value)
  end
  ImGui.EndDisabled(ctx)
  ImGui.SameLine(ctx)
  ImGui.TextDisabled(ctx, render.settings_text(app.session, p.tail))

  local list = ticked(p)
  ImGui.BeginDisabled(ctx, p.batch ~= nil or #list == 0)
  if ImGui.Button(ctx, ("Render selected (%d)"):format(#list)) then
    local existing = 0
    for _, e in ipairs(list) do
      if e.rendered then
        existing = existing + 1
      end
    end
    p.confirm = { entries = list, existing = existing, unsaved = render.unsaved(app.host, list) }
  end
  ImGui.EndDisabled(ctx)
  ImGui.SameLine(ctx)
  ImGui.TextDisabled(ctx, ("Renders go to %s; existing ones are replaced."):format(app.session.paths.renders))
end

local CONFIRM_TITLE = "Render##render"

local function confirm_popup(ImGui, ctx, app)
  local p = state(app)
  local confirm = p.confirm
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
    p.confirm = nil
    ImGui.CloseCurrentPopup(ctx)
  end
  ImGui.Text(ctx, ("Render %d song(s)?"):format(#confirm.entries))
  ImGui.Text(ctx, render.settings_text(app.session, p.tail) .. ".")
  ImGui.Text(ctx, "The render settings are stored in each song project, which is saved.")
  if confirm.existing > 0 then
    ImGui.Text(ctx, ("%d existing render(s) will be replaced."):format(confirm.existing))
  end
  if #confirm.unsaved > 0 then
    ImGui.TextColored(ctx, NOTE_COLOR, ("Open with unsaved changes: %s. They are saved first, so what you hear is rendered.")
      :format(table.concat(confirm.unsaved, ", ")))
  end
  if ImGui.Button(ctx, "Render") then
    close()
    start_batch(app, confirm.entries)
  end
  ImGui.SameLine(ctx)
  if ImGui.Button(ctx, "Cancel") then
    close()
  end
  ImGui.EndPopup(ctx)
end

-- Notes and errors in an area of fixed height, so the list below never moves.
local MESSAGE_LINES = 3

local function messages(ImGui, ctx, app)
  local p = state(app)
  if not ImGui.BeginChild(ctx, "messages", 0, ImGui.GetTextLineHeightWithSpacing(ctx) * MESSAGE_LINES) then
    return
  end
  ImGui.PushTextWrapPos(ctx, 0)
  if p.error then
    ImGui.TextColored(ctx, ERROR_COLOR, p.error)
  end
  if p.note then
    ImGui.TextColored(ctx, NOTE_COLOR, p.note)
  elseif #p.entries == 0 then
    ImGui.TextColored(ctx, NOTE_COLOR, "No songs yet. Mark them as regions in the overview project (Songs tab).")
  end
  ImGui.PopTextWrapPos(ctx)
  ImGui.EndChild(ctx)
end

local LIST_LINES = 16

local function song_list(ImGui, ctx, app)
  local p = state(app)
  ImGui.Text(ctx, "Songs")
  ImGui.SameLine(ctx)
  ImGui.BeginDisabled(ctx, p.batch ~= nil)
  if ImGui.SmallButton(ctx, "All") then
    p.unticked = {}
  end
  ImGui.SameLine(ctx)
  if ImGui.SmallButton(ctx, "None") then
    for _, e in ipairs(p.entries) do
      p.unticked[e.name] = true
    end
  end
  ImGui.EndDisabled(ctx)
  ImGui.SameLine(ctx)
  ImGui.TextDisabled(ctx, "Loudness from the last render of each song (Renders/Loudness.txt).")

  local height = ImGui.GetFrameHeightWithSpacing(ctx) * LIST_LINES
  local flags = ImGui.TableFlags_Borders | ImGui.TableFlags_RowBg | ImGui.TableFlags_ScrollY
  if ImGui.BeginTable(ctx, "songs", 5, flags, 0, height) then
    ImGui.TableSetupScrollFreeze(ctx, 0, 1)
    ImGui.TableSetupColumn(ctx, "", ImGui.TableColumnFlags_WidthFixed, ImGui.GetFrameHeight(ctx))
    ImGui.TableSetupColumn(ctx, "Song")
    ImGui.TableSetupColumn(ctx, "LUFS-I", ImGui.TableColumnFlags_WidthFixed, 70)
    ImGui.TableSetupColumn(ctx, "True peak", ImGui.TableColumnFlags_WidthFixed, 150)
    ImGui.TableSetupColumn(ctx, "Rendered", ImGui.TableColumnFlags_WidthFixed, 150)
    ImGui.TableHeadersRow(ctx)
    for i, e in ipairs(p.entries) do
      ImGui.TableNextRow(ctx)
      ImGui.TableNextColumn(ctx)
      ImGui.PushID(ctx, i)
      -- BeginDisabled disables when its argument is nil, so pass a real boolean.
      ImGui.BeginDisabled(ctx, p.batch ~= nil or not e.has_project)
      local changed, value = ImGui.Checkbox(ctx, "##tick", e.has_project and not p.unticked[e.name])
      if changed then
        p.unticked[e.name] = not value or nil
      end
      ImGui.EndDisabled(ctx)
      ImGui.PopID(ctx)
      ImGui.TableNextColumn(ctx)
      if e.has_project then
        ImGui.Text(ctx, e.name)
      else
        ImGui.TextDisabled(ctx, e.name .. " (no song project)")
      end
      local row = p.rows[e.name]
      ImGui.TableNextColumn(ctx)
      ImGui.Text(ctx, row and ("%.1f"):format(row.lufs) or "")
      ImGui.TableNextColumn(ctx)
      if row and row.warning then
        ImGui.TextColored(ctx, ERROR_COLOR, ("%.1f dBTP (above -3)"):format(row.true_peak))
      elseif row then
        ImGui.Text(ctx, ("%.1f dBTP"):format(row.true_peak))
      end
      ImGui.TableNextColumn(ctx)
      ImGui.Text(ctx, row and row.time and push.time_text(row.time) or "")
    end
    ImGui.EndTable(ctx)
  end
end

function render_tab.draw(ImGui, ctx, app)
  if not app.session then
    ImGui.TextDisabled(ctx, "Load a session on the Session tab first.")
    return
  end
  local p = state(app)
  if p.for_dir ~= app.session.dir and not p.batch then
    app.render = nil
    p = state(app)
    refresh(app)
  end
  run_batch(app)

  settings_rows(ImGui, ctx, app)
  confirm_popup(ImGui, ctx, app)
  ImGui.Spacing(ctx)
  messages(ImGui, ctx, app)
  ImGui.Spacing(ctx)
  song_list(ImGui, ctx, app)
end

return render_tab
