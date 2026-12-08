-- The Push tab: set the reference song, choose a source song project (the reference song
-- by default), target song projects and tracks, tick the Song Settings (volume, channel
-- track FX as whole chains or chosen effects), and push. Below the lists, the last push's
-- summary and "Undo last push". No logic here.

local songs = require("ReaperControl.songs")
local push = require("ReaperControl.push")

local push_tab = {}

local ERROR_COLOR = 0xFF6060FF
local NOTE_COLOR = 0x80C0FFFF

-- The state of this tab: app.push = { for_dir, projects, reference, source (project
-- path), tracks, unticked_targets = { project -> true }, unticked_tracks = { track key -> true },
-- volume, channel_fx ("off" | "chain" | "effects"), ticked_effects = { track key ->
-- { effect key -> true } }, note, error, confirm, undo_confirm, pending, summary (of the
-- last push or undo in this window), last (push.last) }. Song Settings start unticked.
local function state(app)
  app.push = app.push or { unticked_targets = {}, unticked_tracks = {}, ticked_effects = {}, channel_fx = "off" }
  return app.push
end

local function project_named(p, name)
  for _, project in ipairs(p.projects) do
    if project.name == name then
      return project
    end
  end
  return nil
end

local function project_at(p, file)
  for _, project in ipairs(p.projects) do
    if project.project == file then
      return project
    end
  end
  return nil
end

local function load_tracks(app)
  local p = state(app)
  p.tracks = {}
  if p.source then
    local tracks, err = push.tracks(app.host, p.source)
    if tracks then
      p.tracks = tracks
    else
      p.error = err
    end
  end
end

local function refresh(app)
  local p = state(app)
  p.for_dir = app.session.dir
  p.error = nil
  local result, err = songs.read(app.host, app.session)
  p.projects = result and push.projects(app.host, app.session, result) or {}
  if not result then
    p.error = err
  end
  p.reference = push.reference(app.host, app.session)
  -- The source stays as chosen while its song project exists; else it is the reference
  -- song.
  if not (p.source and project_at(p, p.source)) then
    local reference = p.reference and project_named(p, p.reference)
    p.source = reference and reference.project or nil
  end
  p.last = push.last(app.host, app.session)
  load_tracks(app)
end

-- Called by the window whenever the tab is brought to the front.
function push_tab.on_show(app)
  if app.session then
    refresh(app)
  end
end

local function set_reference(app, project)
  local p = state(app)
  local old = p.reference and project_named(p, p.reference)
  local ok, err = push.set_reference(app.host, app.session, project.name)
  if not ok then
    p.error = err
    return
  end
  p.reference = project.name
  p.error = nil
  p.note = ("%s is now the reference song."):format(project.name)
  -- A source that followed the reference song keeps following it.
  if not p.source or (old and p.source == old.project) then
    p.source = project.project
    load_tracks(app)
  end
end

local function ticked_targets(p)
  local list = {}
  for _, project in ipairs(p.projects) do
    if project.project ~= p.source and not p.unticked_targets[project.project] then
      list[#list + 1] = project
    end
  end
  return list
end

local function ticked_tracks(p)
  local ids = {}
  for _, track in ipairs(p.tracks) do
    if not p.unticked_tracks[track.key] then
      ids[#ids + 1] = track.key
    end
  end
  return ids
end

-- The chosen effects of the ticked channel tracks, as push.run takes them, and their count.
local function ticked_effects(p)
  local map, count = {}, 0
  for _, track in ipairs(p.tracks) do
    local ticked = p.ticked_effects[track.key]
    if track.effects and ticked and not p.unticked_tracks[track.key] then
      local list = {}
      for _, effect in ipairs(track.effects) do
        if ticked[effect.key] then
          list[#list + 1] = effect.key
        end
      end
      if #list > 0 then
        map[track.key] = list
        count = count + #list
      end
    end
  end
  return map, count
end

-- What the push copies besides the Session Settings, for the user.
local function song_settings_text(p)
  local parts = {}
  if p.volume then
    parts[#parts + 1] = "volume"
  end
  if p.channel_fx == "chain" then
    parts[#parts + 1] = "whole channel track FX chains"
  elseif p.channel_fx == "effects" then
    local _, count = ticked_effects(p)
    parts[#parts + 1] = ("%d chosen channel track effect(s)"):format(count)
  end
  return table.concat(parts, " and ")
end

local function stays_text(p)
  local stays = { "mute" }
  if not p.volume then
    table.insert(stays, 1, "volume")
  end
  if p.channel_fx == "off" then
    stays[#stays + 1] = "channel track FX"
  end
  stays[#stays + 1] = "automation"
  local text = table.concat(stays, ", ")
  return (text:gsub("^%l", string.upper):gsub(", automation$", " and automation")) .. " stay."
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
  if not pending then
    return
  end
  pending.frames = pending.frames + 1
  if pending.frames > 1 then
    p.pending = nil
    pending.action()
  end
end

local function run_push(app)
  local p = state(app)
  local targets, ids = ticked_targets(p), ticked_tracks(p)
  local effects = ticked_effects(p)
  local job = {
    session = app.session, source = p.source, targets = targets, track_keys = ids, volume = p.volume == true,
    channel_fx = p.channel_fx ~= "off" and p.channel_fx or nil, effects = effects,
  }
  later(p, ("Pushing to %d song project(s)..."):format(#targets), function()
    local results, err = push.run(app.host, job)
    if results then
      p.note = push.describe(results)
      p.summary = push.summary(results)
    else
      p.note = nil
      p.error = err
    end
    p.last = push.last(app.host, app.session)
    load_tracks(app)
  end)
end

local function run_undo(app, last)
  local p = state(app)
  later(p, "Undoing the last push...", function()
    local results = push.undo(app.host, app.session, last)
    p.note = push.describe_undo(results, last)
    p.summary = p.note
    p.last = push.last(app.host, app.session)
    load_tracks(app)
  end)
end

local function reference_row(ImGui, ctx, app)
  local p = state(app)
  ImGui.Text(ctx, "Reference song:")
  ImGui.SameLine(ctx)
  local preview = p.reference or "(none)"
  if p.reference and not project_named(p, p.reference) then
    preview = p.reference .. " (no song project)"
  end
  ImGui.SetNextItemWidth(ctx, 260)
  if ImGui.BeginCombo(ctx, "##reference", preview) then
    for _, project in ipairs(p.projects) do
      if ImGui.Selectable(ctx, project.name, project.name == p.reference) then
        set_reference(app, project)
      end
    end
    ImGui.EndCombo(ctx)
  end

  ImGui.SameLine(ctx)
  ImGui.Text(ctx, "Push from:")
  ImGui.SameLine(ctx)
  local source = p.source and project_at(p, p.source)
  local source_label = source and source.name or "(choose)"
  if source and source.name == p.reference then
    source_label = source_label .. " (reference)"
  end
  ImGui.SetNextItemWidth(ctx, 260)
  if ImGui.BeginCombo(ctx, "##source", source_label) then
    for _, project in ipairs(p.projects) do
      local label = project.name .. (project.name == p.reference and " (reference)" or "")
      if ImGui.Selectable(ctx, label, project.project == p.source) then
        p.source = project.project
        load_tracks(app)
      end
    end
    ImGui.EndCombo(ctx)
  end
end

-- A list of tick boxes in a child area of fixed height, with All / None buttons above.
local LIST_LINES = 12

local function tick_list(ImGui, ctx, id, title, entries, width)
  -- entries = { { label, ticked, set = function(ticked) end, disabled }, ... }
  ImGui.BeginGroup(ctx)
  ImGui.Text(ctx, title)
  ImGui.SameLine(ctx)
  if ImGui.SmallButton(ctx, "All##" .. id) then
    for _, e in ipairs(entries) do
      if not e.disabled then
        e.set(true)
      end
    end
  end
  ImGui.SameLine(ctx)
  if ImGui.SmallButton(ctx, "None##" .. id) then
    for _, e in ipairs(entries) do
      if not e.disabled then
        e.set(false)
      end
    end
  end
  local height = ImGui.GetFrameHeightWithSpacing(ctx) * LIST_LINES
  if ImGui.BeginChild(ctx, id, width, height, ImGui.ChildFlags_Border) then
    for i, e in ipairs(entries) do
      ImGui.PushID(ctx, i)
      -- BeginDisabled disables when its argument is nil, so pass a real boolean.
      ImGui.BeginDisabled(ctx, e.disabled == true)
      local changed, value = ImGui.Checkbox(ctx, e.label, e.ticked)
      if changed then
        e.set(value)
      end
      ImGui.EndDisabled(ctx)
      ImGui.PopID(ctx)
    end
    if #entries == 0 then
      ImGui.TextDisabled(ctx, "(none)")
    end
    ImGui.EndChild(ctx)
  end
  ImGui.EndGroup(ctx)
end

local function lists(ImGui, ctx, app)
  local p = state(app)
  local width = (ImGui.GetContentRegionAvail(ctx) - 2 * ImGui.GetStyleVar(ctx, ImGui.StyleVar_ItemSpacing)) / 3

  local targets = {}
  for _, project in ipairs(p.projects) do
    local is_source = project.project == p.source
    targets[#targets + 1] = {
      label = project.name .. (is_source and " (source)" or ""),
      ticked = not is_source and not p.unticked_targets[project.project],
      disabled = is_source,
      set = function(ticked)
        p.unticked_targets[project.project] = not ticked or nil
      end,
    }
  end
  tick_list(ImGui, ctx, "targets", "To song projects", targets, width)

  ImGui.SameLine(ctx)
  local tracks = {}
  for _, track in ipairs(p.tracks) do
    tracks[#tracks + 1] = {
      label = (track.name ~= "" and track.name or "(unnamed)") .. (track.kind == "bus" and " (bus)" or ""),
      ticked = not p.unticked_tracks[track.key],
      set = function(ticked)
        p.unticked_tracks[track.key] = not ticked or nil
      end,
    }
  end
  tick_list(ImGui, ctx, "tracks", "Tracks", tracks, width)

  -- The effects of the ticked channel tracks, for "chosen effects".
  ImGui.SameLine(ctx)
  local choosing = p.channel_fx == "effects"
  local effects = {}
  for _, track in ipairs(p.tracks) do
    if track.effects and not p.unticked_tracks[track.key] then
      for _, effect in ipairs(track.effects) do
        local ticked = p.ticked_effects[track.key] or {}
        effects[#effects + 1] = {
          label = ("%s: %s"):format(track.name ~= "" and track.name or "(unnamed)", effect.name),
          ticked = ticked[effect.key] == true,
          disabled = not choosing,
          set = function(value)
            p.ticked_effects[track.key] = p.ticked_effects[track.key] or {}
            p.ticked_effects[track.key][effect.key] = value or nil
          end,
        }
      end
    end
  end
  tick_list(ImGui, ctx, "effects", "Effects", effects, width)
end

local function push_row(ImGui, ctx, app)
  local p = state(app)
  local targets, ids = ticked_targets(p), ticked_tracks(p)
  ImGui.BeginDisabled(ctx, p.pending ~= nil or not p.source or #targets == 0 or #ids == 0)
  if ImGui.Button(ctx, "Push") then
    p.confirm = { targets = #targets, tracks = #ids, open = push.open_targets(app.host, targets) }
  end
  ImGui.EndDisabled(ctx)
  ImGui.SameLine(ctx)
  local extra = song_settings_text(p)
  ImGui.TextDisabled(ctx, ("Copies %s%s. %s"):format(push.SETTINGS, extra ~= "" and (", " .. extra) or "", stays_text(p)))
end

-- The Song Settings: pushed only when ticked.
local function song_settings_row(ImGui, ctx, app)
  local p = state(app)
  ImGui.Text(ctx, "Also push:")
  ImGui.SameLine(ctx)
  local changed, value = ImGui.Checkbox(ctx, "Volume", p.volume == true)
  if changed then
    p.volume = value
  end
  ImGui.SameLine(ctx)
  ImGui.Text(ctx, "   Channel track FX:")
  for _, option in ipairs({ { "off", "no" }, { "chain", "whole chain" }, { "effects", "chosen effects (tick them under Effects)" } }) do
    ImGui.SameLine(ctx)
    if ImGui.RadioButton(ctx, option[2] .. "##channel_fx", p.channel_fx == option[1]) then
      p.channel_fx = option[1]
    end
  end
end

local CONFIRM_TITLE = "Confirm##push"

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
  local source = project_at(p, p.source)
  local extra = song_settings_text(p)
  ImGui.Text(ctx, ("Push %s%s of %d track(s)"):format(push.SETTINGS, extra ~= "" and (", " .. extra) or "", confirm.tracks))
  ImGui.Text(ctx, ("from %s to %d song project(s)?"):format(source and source.name or "?", confirm.targets))
  ImGui.Text(ctx, "Each song project is backed up before it is changed; Undo last push restores them.")
  ImGui.Text(ctx, "The source is saved first if it is open in REAPER.")
  if #confirm.open > 0 then
    ImGui.TextColored(ctx, NOTE_COLOR, ("Open in REAPER: %s."):format(table.concat(confirm.open, ", ")))
    ImGui.TextColored(ctx, NOTE_COLOR, "They are saved first (keeping your unsaved changes), pushed and reloaded in their tabs,")
    ImGui.TextColored(ctx, NOTE_COLOR, "which clears their REAPER undo history.")
  end
  if ImGui.Button(ctx, "Push") then
    close()
    run_push(app)
  end
  ImGui.SameLine(ctx)
  if ImGui.Button(ctx, "Cancel") then
    close()
  end
  ImGui.EndPopup(ctx)
end

local UNDO_TITLE = "Undo last push##push"

local function undo_popup(ImGui, ctx, app)
  local p = state(app)
  local last = p.undo_confirm
  if not last then
    return
  end
  if not ImGui.IsPopupOpen(ctx, UNDO_TITLE) then
    ImGui.OpenPopup(ctx, UNDO_TITLE)
  end
  if not ImGui.BeginPopupModal(ctx, UNDO_TITLE, nil, ImGui.WindowFlags_AlwaysAutoResize) then
    return
  end
  local function close()
    p.undo_confirm = nil
    ImGui.CloseCurrentPopup(ctx)
  end
  local names, changed = {}, {}
  for _, target in ipairs(last.targets) do
    names[#names + 1] = target.name
    if target.changed then
      changed[#changed + 1] = target.name
    end
  end
  ImGui.Text(ctx, ("Undo the push of %s from %s?"):format(push.time_text(last.time), last.source or "?"))
  ImGui.Text(ctx, ("Restores %s as they were before it."):format(table.concat(names, ", ")))
  ImGui.Text(ctx, "Song projects open in REAPER are reloaded in their tabs.")
  if #changed > 0 then
    ImGui.TextColored(ctx, ERROR_COLOR, ("Changed since the push: %s."):format(table.concat(changed, ", ")))
    ImGui.TextColored(ctx, ERROR_COLOR, "Those later changes (saved or unsaved) will be lost.")
  end
  if ImGui.Button(ctx, "Undo push") then
    close()
    run_undo(app, last)
  end
  ImGui.SameLine(ctx)
  if ImGui.Button(ctx, "Cancel") then
    close()
  end
  ImGui.EndPopup(ctx)
end

-- The last push's summary in an area of fixed height (scrolling), with Undo last push.
local SUMMARY_LINES = 8

local function last_push(ImGui, ctx, app)
  local p = state(app)
  ImGui.Text(ctx, "Last push")
  ImGui.SameLine(ctx)
  ImGui.BeginDisabled(ctx, p.pending ~= nil or p.last == nil)
  if ImGui.SmallButton(ctx, "Undo last push") then
    -- Read again, so "changed since the push" is current.
    p.undo_confirm = push.last(app.host, app.session)
  end
  ImGui.EndDisabled(ctx)
  ImGui.SameLine(ctx)
  if p.last then
    ImGui.TextDisabled(ctx, ("(can undo the push of %s)"):format(push.time_text(p.last.time)))
  else
    ImGui.TextDisabled(ctx, "(nothing to undo)")
  end
  local height = ImGui.GetTextLineHeightWithSpacing(ctx) * SUMMARY_LINES
  if ImGui.BeginChild(ctx, "summary", 0, height, ImGui.ChildFlags_Border) then
    ImGui.PushTextWrapPos(ctx, 0)
    local text = p.summary or (p.last and p.last.summary)
    if text and text ~= "" then
      ImGui.Text(ctx, text)
    else
      ImGui.TextDisabled(ctx, "(no push yet)")
    end
    ImGui.PopTextWrapPos(ctx)
    ImGui.EndChild(ctx)
  end
end

-- Notes and errors in an area of fixed height (scrolling if needed), so the lists below
-- never move while the user is clicking in them.
local MESSAGE_LINES = 4

local function messages(ImGui, ctx, app)
  local p = state(app)
  local height = ImGui.GetTextLineHeightWithSpacing(ctx) * MESSAGE_LINES
  if not ImGui.BeginChild(ctx, "messages", 0, height) then
    return
  end
  ImGui.PushTextWrapPos(ctx, 0)
  if p.error then
    ImGui.TextColored(ctx, ERROR_COLOR, p.error)
  end
  if p.note then
    ImGui.TextColored(ctx, NOTE_COLOR, p.note)
  elseif #p.projects == 0 then
    ImGui.TextColored(ctx, NOTE_COLOR, "No song projects yet. Create them on the Songs tab.")
  elseif not p.reference then
    ImGui.TextColored(ctx, NOTE_COLOR, "Choose the reference song: the song whose settings the others follow.")
  end
  ImGui.PopTextWrapPos(ctx)
  ImGui.EndChild(ctx)
end

function push_tab.draw(ImGui, ctx, app)
  if not app.session then
    ImGui.TextDisabled(ctx, "Load a session on the Session tab first.")
    return
  end
  local p = state(app)
  if p.for_dir ~= app.session.dir then
    app.push = nil
    refresh(app)
    p = state(app)
  end
  run_pending(p)

  reference_row(ImGui, ctx, app)
  song_settings_row(ImGui, ctx, app)
  push_row(ImGui, ctx, app)
  confirm_popup(ImGui, ctx, app)
  undo_popup(ImGui, ctx, app)
  ImGui.Spacing(ctx)
  messages(ImGui, ctx, app)
  ImGui.Spacing(ctx)
  lists(ImGui, ctx, app)
  ImGui.Spacing(ctx)
  last_push(ImGui, ctx, app)
end

return push_tab
