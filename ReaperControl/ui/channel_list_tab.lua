-- The Channel List tab: edit the session's channel list. No logic here.

local channel_list = require("ReaperControl.channel_list")

local channel_list_tab = {}

local ERROR_COLOR = 0xFF6060FF
local NOTE_COLOR = 0x80C0FFFF
local TYPES = "Mono\0Stereo\0"

local function set_list(app, list)
  app.channels = list
  app.channels_dirty = false
end

local function load_for_session(app)
  app.channels_for = app.session.dir
  app.channels_error = nil
  app.channels_note = nil
  local list, err = channel_list.load(app.host, app.session.paths.channel_list)
  if list then
    set_list(app, list)
  else
    set_list(app, channel_list.new())
    app.channels_error = err
    if not err then
      app.channels_note = "No channel list saved for this session yet. Add channels or copy an earlier session's list."
    end
  end
end

local function save(app)
  local ok, err = channel_list.save(app.host, app.session.paths.channel_list, app.channels)
  if ok then
    app.channels_dirty = false
    app.channels_error = nil
    app.channels_note = "Saved to " .. app.session.paths.channel_list
  else
    app.channels_error = "Could not save the channel list: " .. tostring(err)
  end
end

local function copy_from_other_session(app)
  local file = app.host.choose_file("Pick the channel list (ChannelList.txt) of an earlier session", "", "*.txt")
  if not file then
    return
  end
  local list, err = channel_list.copy_from(app.host, file)
  if list then
    app.channels = list
    app.channels_dirty = true
    app.channels_error = nil
    app.channels_note = ("Copied %d channels from %s. Save to keep them."):format(#list.channels, file)
  else
    app.channels_error = err
  end
end

local function first_unused(app)
  return channel_list.unused_inputs(app.channels, app.session.inputs)[1] or 1
end

local function toolbar(ImGui, ctx, app)
  if ImGui.Button(ctx, "Add mono") then
    local input = first_unused(app)
    channel_list.add(app.channels, { name = "Input " .. input, input = input })
    app.channels_dirty = true
  end
  ImGui.SameLine(ctx)
  if ImGui.Button(ctx, "Add stereo") then
    local unused = channel_list.unused_inputs(app.channels, app.session.inputs)
    local left = unused[1] or 1
    local right = unused[2] or left + 1
    channel_list.add(app.channels, { name = ("Inputs %d/%d"):format(left, right), left = left, right = right })
    app.channels_dirty = true
  end
  ImGui.SameLine(ctx)
  if ImGui.Button(ctx, "Copy from earlier session...") then
    copy_from_other_session(app)
  end
  ImGui.SameLine(ctx)
  ImGui.BeginDisabled(ctx, not app.channels_dirty)
  if ImGui.Button(ctx, app.channels_dirty and "Save *" or "Save") then
    save(app)
  end
  ImGui.SameLine(ctx)
  if ImGui.Button(ctx, "Revert") then
    load_for_session(app)
  end
  ImGui.EndDisabled(ctx)
end

local function input_field(ImGui, ctx, id, value)
  ImGui.SetNextItemWidth(ctx, 90)
  local changed, new_value = ImGui.InputInt(ctx, id, value or 1)
  return changed, new_value
end

-- Draws one row. Returns an action to apply after the loop ("up", "down", "remove") or nil.
local function channel_row(ImGui, ctx, app, position, channel)
  local list = app.channels
  local action
  ImGui.TableNextRow(ctx)
  ImGui.PushID(ctx, channel.id)

  ImGui.TableNextColumn(ctx)
  ImGui.Text(ctx, tostring(position))
  ImGui.SetItemTooltip(ctx, "Channel ID " .. channel.id)

  ImGui.TableNextColumn(ctx)
  ImGui.SetNextItemWidth(ctx, -1)
  local name_changed, name = ImGui.InputText(ctx, "##name", channel.name)
  if name_changed then
    channel_list.update(list, channel.id, { name = name })
    app.channels_dirty = true
  end

  ImGui.TableNextColumn(ctx)
  ImGui.SetNextItemWidth(ctx, -1)
  local stereo = channel_list.is_stereo(channel)
  local type_changed, type_index = ImGui.Combo(ctx, "##type", stereo and 1 or 0, TYPES)
  if type_changed then
    if type_index == 1 and not stereo then
      channel_list.update(list, channel.id, { left = channel.input, right = channel.input + 1 })
    elseif type_index == 0 and stereo then
      channel_list.update(list, channel.id, { input = channel.left })
    end
    app.channels_dirty = true
  end

  ImGui.TableNextColumn(ctx)
  if channel_list.is_stereo(channel) then
    local l_changed, left = input_field(ImGui, ctx, "L##left", channel.left)
    if l_changed then
      channel_list.update(list, channel.id, { left = left })
      app.channels_dirty = true
    end
    ImGui.SameLine(ctx)
    local r_changed, right = input_field(ImGui, ctx, "R##right", channel.right)
    if r_changed then
      channel_list.update(list, channel.id, { right = right })
      app.channels_dirty = true
    end
  else
    local changed, input = input_field(ImGui, ctx, "##input", channel.input)
    if changed then
      channel_list.update(list, channel.id, { input = input })
      app.channels_dirty = true
    end
  end

  ImGui.TableNextColumn(ctx)
  if ImGui.SmallButton(ctx, "Up") then
    action = "up"
  end
  ImGui.SameLine(ctx)
  if ImGui.SmallButton(ctx, "Down") then
    action = "down"
  end
  ImGui.SameLine(ctx)
  if ImGui.SmallButton(ctx, "Remove") then
    action = "remove"
  end

  ImGui.PopID(ctx)
  return action
end

-- Notes, errors and left-out inputs, in an area of fixed height (scrolling if needed),
-- so the table below never moves while the user is clicking in it.
local MESSAGE_LINES = 4

local function messages(ImGui, ctx, app)
  local height = ImGui.GetTextLineHeightWithSpacing(ctx) * MESSAGE_LINES
  if not ImGui.BeginChild(ctx, "messages", 0, height) then
    return
  end
  ImGui.PushTextWrapPos(ctx, 0)
  if app.channels_error then
    ImGui.TextColored(ctx, ERROR_COLOR, app.channels_error)
  elseif app.channels_note then
    ImGui.TextColored(ctx, NOTE_COLOR, app.channels_note)
  end
  for _, err in ipairs(channel_list.validate(app.channels, app.session.inputs)) do
    ImGui.TextColored(ctx, ERROR_COLOR, err)
  end
  local unused = channel_list.unused_inputs(app.channels, app.session.inputs)
  if #unused > 0 then
    local shown = {}
    for i, input in ipairs(unused) do
      shown[i] = tostring(input)
    end
    ImGui.TextDisabled(ctx, "Inputs left out: " .. table.concat(shown, ", "))
  end
  ImGui.PopTextWrapPos(ctx)
  ImGui.EndChild(ctx)
end

function channel_list_tab.draw(ImGui, ctx, app)
  if not app.session then
    ImGui.TextDisabled(ctx, "Load a session on the Session tab first.")
    return
  end
  if app.channels_for ~= app.session.dir then
    load_for_session(app)
  end

  toolbar(ImGui, ctx, app)
  ImGui.Spacing(ctx)

  messages(ImGui, ctx, app)
  ImGui.Spacing(ctx)

  local pending
  local flags = ImGui.TableFlags_Borders | ImGui.TableFlags_RowBg | ImGui.TableFlags_ScrollY
  if ImGui.BeginTable(ctx, "channels", 5, flags) then
    ImGui.TableSetupScrollFreeze(ctx, 0, 1)
    ImGui.TableSetupColumn(ctx, "#", ImGui.TableColumnFlags_WidthFixed, 28)
    ImGui.TableSetupColumn(ctx, "Name", ImGui.TableColumnFlags_WidthStretch)
    ImGui.TableSetupColumn(ctx, "Type", ImGui.TableColumnFlags_WidthFixed, 80)
    ImGui.TableSetupColumn(ctx, "Input(s)", ImGui.TableColumnFlags_WidthFixed, 230)
    ImGui.TableSetupColumn(ctx, "", ImGui.TableColumnFlags_WidthFixed, 150)
    ImGui.TableHeadersRow(ctx)
    for position, channel in ipairs(app.channels.channels) do
      local action = channel_row(ImGui, ctx, app, position, channel)
      if action then
        pending = { action = action, id = channel.id }
      end
    end
    ImGui.EndTable(ctx)
  end

  if pending then
    if pending.action == "remove" then
      channel_list.remove(app.channels, pending.id)
    else
      channel_list.move(app.channels, pending.id, pending.action == "up" and -1 or 1)
    end
    app.channels_dirty = true
  end
end

return channel_list_tab
