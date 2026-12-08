-- The Drift tab: checks every song project against the reference song and lists the
-- Session Settings that differ, by song project, track and setting. Chosen entries can be
-- fixed by pushing the reference song's value. No logic here.

local songs = require("ReaperControl.songs")
local drift = require("ReaperControl.drift")
local push = require("ReaperControl.push")

local drift_tab = {}

local ERROR_COLOR = 0xFF6060FF
local NOTE_COLOR = 0x80C0FFFF

-- The state of this tab: app.drift = { for_dir, report, ticked = { entry id -> true },
-- note, error, confirm, pending }.
local function state(app)
  app.drift = app.drift or { ticked = {} }
  return app.drift
end

local function entry_id(e)
  return e.project .. "|" .. e.track_key .. "|" .. e.setting
end

local function run_check(app)
  local p = state(app)
  p.for_dir = app.session.dir
  p.error = nil
  local result, err = songs.read(app.host, app.session)
  if not result then
    p.report, p.error = nil, err
    return
  end
  p.report, err = drift.check(app.host, app.session, result)
  if not p.report then
    p.error = err
    return
  end
  -- Keep the ticks of entries that are still there.
  local ticked = {}
  for _, e in ipairs(p.report.entries) do
    if p.ticked[entry_id(e)] then
      ticked[entry_id(e)] = true
    end
  end
  p.ticked = ticked
end

-- Called by the window whenever the tab is brought to the front.
function drift_tab.on_show(app)
  if app.session then
    local p = state(app)
    p.note = nil
    run_check(app)
  end
end

local function ticked_entries(p)
  local list = {}
  for _, e in ipairs(p.report and p.report.entries or {}) do
    if p.ticked[entry_id(e)] then
      list[#list + 1] = e
    end
  end
  return list
end

local function song_count(entries)
  local seen, count = {}, 0
  for _, e in ipairs(entries) do
    if not seen[e.project] then
      seen[e.project] = true
      count = count + 1
    end
  end
  return count
end

-- Long actions run one frame after the click, so their note is on screen while REAPER
-- is busy.
local function later(p, note, action)
  p.error = nil
  p.note = note
  p.pending = { action = action, frames = 0 }
end

local function run_pending(p)
  local pending = p.pending
  if pending then
    pending.frames = pending.frames + 1
    if pending.frames > 1 then
      p.pending = nil
      pending.action()
    end
  end
end

local function run_fix(app, entries)
  local p = state(app)
  later(p, ("Fixing %d setting(s)..."):format(#entries), function()
    local results, err = drift.fix(app.host, app.session, p.report, entries)
    if not results then
      p.note, p.error = nil, err
      return
    end
    -- The Push tab's Last push box shows this push.
    if app.push then
      app.push.summary = push.summary(results)
    end
    run_check(app)
    p.note = push.describe(results):gsub(" Details under Last push%.", " Details and Undo last push are on the Push tab.")
  end)
end

local function top_rows(ImGui, ctx, app)
  local p = state(app)
  local reference = p.report and p.report.reference or push.reference(app.host, app.session)
  ImGui.Text(ctx, ("Reference song: %s"):format(reference or "(none)"))
  ImGui.SameLine(ctx)
  ImGui.TextDisabled(ctx, "(choose it on the Push tab)")

  ImGui.BeginDisabled(ctx, p.pending ~= nil)
  if ImGui.Button(ctx, "Check again") then
    p.note = nil
    run_check(app)
  end
  ImGui.EndDisabled(ctx)
  ImGui.SameLine(ctx)
  local chosen = ticked_entries(p)
  ImGui.BeginDisabled(ctx, p.pending ~= nil or #chosen == 0)
  if ImGui.Button(ctx, ("Fix selected (%d)"):format(#chosen)) then
    p.confirm = { entries = chosen }
  end
  ImGui.EndDisabled(ctx)
  ImGui.SameLine(ctx)
  ImGui.TextDisabled(ctx, "Compares the song projects as last saved. Volume and channel track FX are not checked.")
end

local CONFIRM_TITLE = "Fix drift##drift"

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
  local targets, seen = {}, {}
  for _, e in ipairs(confirm.entries) do
    if not seen[e.project] then
      seen[e.project] = true
      targets[#targets + 1] = { name = e.song, project = e.project }
    end
  end
  ImGui.Text(ctx, ("Push the reference song's value of %d setting(s) to %d song project(s)?")
    :format(#confirm.entries, #targets))
  ImGui.Text(ctx, "Each song project is backed up first; Undo last push on the Push tab restores them.")
  local open = push.open_targets(app.host, targets)
  if #open > 0 then
    ImGui.TextColored(ctx, NOTE_COLOR, ("Open in REAPER: %s. They are saved first, fixed and reloaded in their tabs.")
      :format(table.concat(open, ", ")))
  end
  if ImGui.Button(ctx, "Fix") then
    close()
    run_fix(app, confirm.entries)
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
  end
  if p.report and not p.pending then
    ImGui.TextColored(ctx, NOTE_COLOR, drift.describe(p.report))
  end
  ImGui.PopTextWrapPos(ctx)
  ImGui.EndChild(ctx)
end

local LIST_LINES = 14

local function entry_list(ImGui, ctx, app)
  local p = state(app)
  local entries = p.report and p.report.entries or {}
  ImGui.Text(ctx, "Differs from the reference song")
  ImGui.SameLine(ctx)
  if ImGui.SmallButton(ctx, "All") then
    for _, e in ipairs(entries) do
      p.ticked[entry_id(e)] = true
    end
  end
  ImGui.SameLine(ctx)
  if ImGui.SmallButton(ctx, "None") then
    p.ticked = {}
  end
  ImGui.SameLine(ctx)
  ImGui.TextDisabled(ctx, ("%d selected in %d song project(s)"):format(#ticked_entries(p), song_count(ticked_entries(p))))

  local height = ImGui.GetFrameHeightWithSpacing(ctx) * LIST_LINES
  local flags = ImGui.TableFlags_Borders | ImGui.TableFlags_RowBg | ImGui.TableFlags_ScrollY
  if ImGui.BeginTable(ctx, "entries", 4, flags, 0, height) then
    ImGui.TableSetupScrollFreeze(ctx, 0, 1)
    ImGui.TableSetupColumn(ctx, "", ImGui.TableColumnFlags_WidthFixed, ImGui.GetFrameHeight(ctx))
    ImGui.TableSetupColumn(ctx, "Song project")
    ImGui.TableSetupColumn(ctx, "Track")
    ImGui.TableSetupColumn(ctx, "Setting")
    ImGui.TableHeadersRow(ctx)
    for i, e in ipairs(entries) do
      ImGui.TableNextRow(ctx)
      ImGui.TableNextColumn(ctx)
      ImGui.PushID(ctx, i)
      local id = entry_id(e)
      local changed, value = ImGui.Checkbox(ctx, "##tick", p.ticked[id] == true)
      if changed then
        p.ticked[id] = value or nil
      end
      ImGui.PopID(ctx)
      ImGui.TableNextColumn(ctx)
      ImGui.Text(ctx, e.song)
      ImGui.TableNextColumn(ctx)
      ImGui.Text(ctx, e.track)
      ImGui.TableNextColumn(ctx)
      ImGui.Text(ctx, e.setting)
    end
    ImGui.EndTable(ctx)
  end
end

-- Drift a push cannot fix, in an area of fixed height.
local NOTE_LINES = 5

local function notes(ImGui, ctx, app)
  local p = state(app)
  ImGui.Text(ctx, "Not fixable by a push")
  local height = ImGui.GetTextLineHeightWithSpacing(ctx) * NOTE_LINES
  if ImGui.BeginChild(ctx, "notes", 0, height, ImGui.ChildFlags_Border) then
    ImGui.PushTextWrapPos(ctx, 0)
    local list = p.report and p.report.notes or {}
    for _, note in ipairs(list) do
      ImGui.Text(ctx, note)
    end
    if #list == 0 then
      ImGui.TextDisabled(ctx, "(none)")
    end
    ImGui.PopTextWrapPos(ctx)
    ImGui.EndChild(ctx)
  end
end

function drift_tab.draw(ImGui, ctx, app)
  if not app.session then
    ImGui.TextDisabled(ctx, "Load a session on the Session tab first.")
    return
  end
  local p = state(app)
  if p.for_dir ~= app.session.dir then
    app.drift = nil
    p = state(app)
    run_check(app)
  end
  run_pending(p)

  top_rows(ImGui, ctx, app)
  confirm_popup(ImGui, ctx, app)
  ImGui.Spacing(ctx)
  messages(ImGui, ctx, app)
  ImGui.Spacing(ctx)
  entry_list(ImGui, ctx, app)
  ImGui.Spacing(ctx)
  notes(ImGui, ctx, app)
end

return drift_tab
