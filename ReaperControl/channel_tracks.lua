-- Channel Tracks: fitting a project's text (usually the session template) to the
-- channel list.
--
-- A channel track stores its channel ID as hidden extended state (P_EXT), so it can be
-- found whatever it is renamed to or wherever it moves. Every other track is a bus
-- track and is left exactly as it is.
--
-- Fitting matches the project's channel tracks to the channels:
--   1. by channel ID;
--   2. else by name (ignoring case and surrounding spaces), for channel tracks whose ID
--      is not in the list (e.g. a template from an earlier session whose channel list
--      was not copied). Such a track gets the channel's ID.
-- A channel without a track gets a new track appended after the last track. A channel
-- track without a channel is kept as it is. Tracks are never removed or reordered,
-- because sends refer to tracks by their position in the file.
--
-- fit() makes a new project from a template (all items dropped); update() changes an
-- existing song project only where asked, leaving every other line as it is.

local rpp = require("ReaperControl.rpp")

local channel_tracks = {}

-- The P_EXT key holding a track's channel ID.
channel_tracks.CHANNEL_ID_KEY = "ReaperControl_channel_id"

local function trim(s)
  return (s:match("^%s*(.-)%s*$"))
end

local function starts_block(trimmed, name)
  return trimmed == "<" .. name or trimmed:sub(1, #name + 2) == "<" .. name .. " "
end

local function split_lines(text)
  local lines = {}
  text = text:gsub("\r\n", "\n")
  if text:sub(-1) ~= "\n" then
    text = text .. "\n"
  end
  for line in text:gmatch("([^\n]*)\n") do
    lines[#lines + 1] = line
  end
  return lines
end

-- The top-level tracks of the project: { first, last (line numbers of "<TRACK" and its
-- ">"), indent, name, channel_id, id_line, items = { { first, last, file } },
-- keys = { KEY -> line number of the track's first own line starting with KEY } }, plus
-- the line closing the project.
local function parse(lines)
  local tracks = {}
  local depth = 0
  local track, item, in_ext, project_end
  for i, line in ipairs(lines) do
    local trimmed = trim(line)
    if trimmed:sub(1, 1) == "<" then
      depth = depth + 1
      if depth == 2 and starts_block(trimmed, "TRACK") then
        track = { first = i, indent = line:match("^%s*"), items = {}, keys = {} }
        tracks[#tracks + 1] = track
      elseif track and depth == 3 and starts_block(trimmed, "EXT") then
        in_ext = true
      elseif track and depth == 3 and starts_block(trimmed, "ITEM") then
        item = { first = i }
        track.items[#track.items + 1] = item
      end
    elseif trimmed == ">" then
      if depth == 3 then
        in_ext = false
        if item then
          item.last = i
          item = nil
        end
      elseif depth == 2 and track then
        track.last = i
        track = nil
      elseif depth == 1 then
        project_end = i
      end
      depth = depth - 1
    elseif track and depth == 2 then
      local t = rpp.tokenize(line)
      if t[1] and not track.keys[t[1]] then
        track.keys[t[1]] = i
      end
      if t[1] == "NAME" and not track.name then
        track.name = t[2] or ""
      end
    elseif track and in_ext and depth == 3 then
      local t = rpp.tokenize(line)
      if t[1] == channel_tracks.CHANNEL_ID_KEY then
        track.channel_id = t[2]
        track.id_line = i
      end
    elseif item and depth >= 4 and not item.file then
      local t = rpp.tokenize(line)
      if t[1] == "FILE" then
        item.file = t[2]
      end
    end
  end
  return tracks, project_end
end

local function same_name(a, b)
  return trim(a):lower() == trim(b):lower()
end

-- Matches tracks to channels. Returns channel ID -> track, and the set of tracks
-- matched by name.
local function match(tracks, channels)
  local by_channel, by_name = {}, {}
  local known = {}
  for _, channel in ipairs(channels) do
    known[channel.id] = channel
  end
  for _, track in ipairs(tracks) do
    local id = track.channel_id
    if id and known[id] and not by_channel[id] then
      by_channel[id] = track
      track.channel = known[id]
    end
  end
  for _, track in ipairs(tracks) do
    if track.channel_id and not track.channel and not known[track.channel_id] then
      for _, channel in ipairs(channels) do
        if not by_channel[channel.id] and same_name(track.name or "", channel.name) then
          by_channel[channel.id] = track
          track.channel = channel
          by_name[track] = true
          break
        end
      end
    end
  end
  return by_channel, by_name
end

local function indented(lines, indent)
  local out = {}
  for i, line in ipairs(lines) do
    out[i] = indent .. line
  end
  return out
end

local function new_track_lines(channel)
  return {
    "<TRACK",
    "  NAME " .. rpp.quote(channel.name),
    "  NCHAN 2",
    "  <EXT",
    "    " .. channel_tracks.CHANNEL_ID_KEY .. " " .. rpp.quote(channel.id),
    "  >",
  }
end

local function append(target, lines)
  for _, line in ipairs(lines) do
    target[#target + 1] = line
  end
end

-- Rewrites `lines`: matched channel tracks get the lines of items_of(channel) (if it
-- returns any) after their items that `drop_item(file)` allows to be removed are taken
-- out, channel IDs matched by name are updated, and channels without a track get one
-- appended. `sample_rate`, if given, replaces the project's sample rate.
local function rewrite(lines, channels, items_of, drop_item, sample_rate)
  local tracks, project_end = parse(lines)
  local by_channel, by_name = match(tracks, channels)
  local report = { appended = {}, by_name = {}, unmatched = {} }

  -- Lines to insert before line n, lines to drop, and replacements of single lines.
  local before, dropped, replace = {}, {}, {}
  local function insert_before(n, new)
    before[n] = before[n] or {}
    append(before[n], new)
  end

  for _, track in ipairs(tracks) do
    local channel = track.channel
    if channel then
      if by_name[track] then
        report.by_name[#report.by_name + 1] = channel
        local line = lines[track.id_line]
        replace[track.id_line] = line:match("^%s*") .. channel_tracks.CHANNEL_ID_KEY .. " " .. rpp.quote(channel.id)
      end
      local new_items = items_of and items_of(channel)
      if new_items then
        for _, item in ipairs(track.items) do
          if drop_item(item.file) then
            for n = item.first, item.last do
              dropped[n] = true
            end
          end
        end
        insert_before(track.last, indented(new_items, track.indent .. "  "))
      end
    elseif track.channel_id then
      report.unmatched[#report.unmatched + 1] = track.name or ""
    end
  end

  local new_tracks = {}
  local indent = #tracks > 0 and tracks[#tracks].indent or "  "
  for _, channel in ipairs(channels) do
    if not by_channel[channel.id] then
      report.appended[#report.appended + 1] = channel
      append(new_tracks, indented(new_track_lines(channel), indent))
      local new_items = items_of and items_of(channel)
      if new_items then
        append(new_tracks, indented(new_items, indent .. "  "))
      end
      new_tracks[#new_tracks + 1] = indent .. ">"
    end
  end
  if #new_tracks > 0 then
    if #tracks > 0 then
      -- REAPER leaves the last folder open when its last child is the last track; the
      -- last track then closes it, so the appended tracks are at the top level.
      local open = 0
      for _, track in ipairs(tracks) do
        local n = track.keys.ISBUS
        open = open + (n and tonumber(rpp.tokenize(lines[n])[3]) or 0)
      end
      if open > 0 then
        local last = tracks[#tracks]
        local n = last.keys.ISBUS
        local delta = (n and tonumber(rpp.tokenize(lines[n])[3]) or 0) - open
        local isbus = ("ISBUS %d %d"):format(delta > 0 and 1 or (delta < 0 and 2 or 0), delta)
        if n then
          replace[n] = lines[n]:match("^%s*") .. isbus
        else
          insert_before(last.first + 1, { last.indent .. "  " .. isbus })
        end
      end
      -- Right after the last track: before whatever follows it.
      insert_before(tracks[#tracks].last + 1, new_tracks)
    else
      insert_before(project_end or (#lines + 1), new_tracks)
    end
  end

  local out = {}
  local rate_set = not sample_rate
  for n = 1, #lines + 1 do
    if before[n] then
      append(out, before[n])
    end
    local line = lines[n]
    if line and not dropped[n] then
      if replace[n] then
        line = replace[n]
      elseif not rate_set and rpp.tokenize(line)[1] == "SAMPLERATE" then
        -- The project runs at the session's sample rate; the other values stay.
        rate_set = true
        line = line:gsub("^(%s*SAMPLERATE%s+)%S+", "%1" .. sample_rate)
      end
      out[#out + 1] = line
    end
  end
  return table.concat(out, "\n") .. "\n", report
end

-- Fits project `text` (a session template) to `channels` (channel list order) for a
-- session with `sample_rate`. `items_of(channel)`, if given, returns the lines of the
-- item block(s) a channel's track gets (unindented, starting with "<ITEM"). Items
-- already in the text are removed first.
-- Returns the new text and a report:
--   { appended = { channel, ... }, by_name = { channel, ... }, unmatched = { track name, ... } }
function channel_tracks.fit(text, sample_rate, channels, items_of)
  return rewrite(split_lines(rpp.without_blocks(text, "ITEM")), channels, items_of, nil, sample_rate)
end

-- Updates an existing song project's `text` for `channels`. Only tracks for which
-- `items_of(channel)` returns lines change: their items whose source file `is_ours(file)`
-- are replaced by those lines; other items stay. Channels without a track get one
-- appended (with items_of's lines). Every other line, mix settings included, stays as
-- it is. Returns the new text and a report as fit() does.
function channel_tracks.update(text, channels, items_of, is_ours)
  return rewrite(split_lines(text), channels, items_of, function(file)
    return file ~= nil and is_ours(file)
  end)
end

-- The source files of the items on each matched channel track of project `text`:
-- channel ID -> { file, ... } (as written in the project, in track order).
function channel_tracks.media_of(text, channels)
  local tracks = parse(split_lines(text))
  local by_channel = match(tracks, channels)
  local media = {}
  for id, track in pairs(by_channel) do
    local files = {}
    for _, item in ipairs(track.items) do
      if item.file then
        files[#files + 1] = item.file
      end
    end
    media[id] = files
  end
  return media
end

-- Adding missing template tracks ----------------------------------------------------
--
-- A track of the session template that a song project lacks (a bus added later, or a
-- channel track deleted in that song) is copied into it at its template position: right
-- after the song's track that matches the template track before it. Tracks are matched
-- as Push does: channel tracks by channel, bus tracks by name (the n-th track of a name
-- with the n-th). The copy keeps the template's settings and FX but no items, receives
-- (AUXRECV) or envelopes, so no automation and no routing is copied: Push adds the sends.
-- Folders: the new track gets the template's folder depth as far as the song's own
-- folders allow; every other track keeps its depth. Sends refer to tracks by position,
-- so every AUXRECV in the song is renumbered for the inserted tracks.

-- Gives each track a key: "channel:<ID>" for a channel track of `channels`, "id:<ID>"
-- for a channel track whose channel is not in the list, "bus:<name>#<n>" otherwise.
local function track_keys(tracks, channels)
  match(tracks, channels)
  local seen = {}
  for _, track in ipairs(tracks) do
    if track.channel then
      track.key = "channel:" .. track.channel.id
    elseif track.channel_id then
      track.key = "id:" .. track.channel_id
    else
      local base = "bus:" .. trim(track.name or ""):lower()
      seen[base] = (seen[base] or 0) + 1
      track.key = base .. "#" .. seen[base]
    end
  end
end

local function slice(lines, first, last)
  local out = {}
  for n = first, last do
    out[#out + 1] = lines[n]
  end
  return out
end

-- The folder depth change of a track (ISBUS's second field), 0 if it has none.
local function depth_change(lines, track)
  local n = track.keys.ISBUS
  return n and tonumber(rpp.tokenize(lines[n])[3]) or 0
end

-- An entry of the song's track list: its lines (from "<TRACK" up to the next track),
-- the indexes of its own ISBUS and AUXRECV lines, and its folder depth change.
local function entry_of(lines, key)
  local entry = { lines = lines, key = key, aux = {}, delta = 0 }
  local depth = 0
  for i, line in ipairs(lines) do
    local trimmed = trim(line)
    if trimmed:sub(1, 1) == "<" then
      depth = depth + 1
    elseif trimmed == ">" then
      depth = depth - 1
    elseif depth == 1 then
      local t = rpp.tokenize(trimmed)
      if t[1] == "ISBUS" and not entry.isbus then
        entry.isbus = i
        entry.delta = tonumber(t[3]) or 0
      elseif t[1] == "AUXRECV" then
        entry.aux[#entry.aux + 1] = i
      end
    end
  end
  return entry
end

-- A template track's lines without items, receives and envelope blocks.
local function copy_without_routing(lines)
  local out = {}
  local depth, skip = 0, 0
  for _, line in ipairs(lines) do
    local trimmed = trim(line)
    local name = trimmed:match("^<(%S+)")
    if skip > 0 then
      if name then
        skip = skip + 1
      elseif trimmed == ">" then
        skip = skip - 1
      end
    elseif name then
      if depth >= 1 and (name == "ITEM" or name:match("ENV%d*$")) then
        skip = 1
      else
        depth = depth + 1
        out[#out + 1] = line
      end
    elseif trimmed == ">" then
      depth = depth - 1
      out[#out + 1] = line
    elseif not (depth == 1 and rpp.tokenize(trimmed)[1] == "AUXRECV") then
      out[#out + 1] = line
    end
  end
  return out
end

-- Sets an entry's folder depth change, rewriting (or adding) its ISBUS line. REAPER
-- writes "ISBUS 1 1" for a folder parent and "ISBUS 2 -n" for a track closing n folders.
local function set_delta(entry, delta)
  if delta == entry.delta then
    return
  end
  entry.delta = delta
  local flag = delta > 0 and 1 or (delta < 0 and 2 or 0)
  local indent = entry.lines[1]:match("^%s*") .. "  "
  local line = indent .. ("ISBUS %d %d"):format(flag, delta)
  if entry.isbus then
    entry.lines[entry.isbus] = entry.lines[entry.isbus]:match("^%s*") .. ("ISBUS %d %d"):format(flag, delta)
  else
    table.insert(entry.lines, 2, line)
    entry.isbus = 2
    for i, n in ipairs(entry.aux) do
      entry.aux[i] = n + 1
    end
  end
end

-- Adds the tracks of `template_text` that song project `text` lacks (see above).
-- Template channel tracks whose channel is not in `channels` are not added.
-- Returns the new text (the same text if nothing is missing) and the added tracks:
-- { { name, channel (or nil for a bus track) }, ... }.
function channel_tracks.add_missing(text, template_text, channels)
  local lines = split_lines(text)
  local tracks, project_end = parse(lines)
  local template_lines = split_lines(rpp.without_blocks(template_text, "ITEM"))
  local template_tracks = parse(template_lines)
  track_keys(tracks, channels)
  track_keys(template_tracks, channels)

  local head, tail, entries = {}, {}, {}
  if #tracks == 0 then
    local stop = project_end or (#lines + 1)
    head, tail = slice(lines, 1, stop - 1), slice(lines, stop, #lines)
  else
    head = slice(lines, 1, tracks[1].first - 1)
    for i, track in ipairs(tracks) do
      local last = tracks[i + 1] and tracks[i + 1].first - 1 or track.last
      local entry = entry_of(slice(lines, track.first, last), track.key)
      entry.old = i - 1
      entries[#entries + 1] = entry
    end
    tail = slice(lines, tracks[#tracks].last + 1, #lines)
  end

  local present = {}
  for _, entry in ipairs(entries) do
    present[entry.key] = entry
  end
  local added = {}
  local anchor -- the song entry of the template track before the current one
  local template_depth = 0 -- folder depth of the template before the current track
  for _, track in ipairs(template_tracks) do
    local entry = present[track.key]
    if entry then
      anchor = entry
    elseif not track.key:match("^id:") then
      local new = entry_of(copy_without_routing(slice(template_lines, track.first, track.last)), track.key)
      local position = 1
      if anchor then
        local before = 0 -- folder depth before the anchor
        for i, e in ipairs(entries) do
          if e == anchor then
            position = i + 1
            break
          end
          before = before + e.delta
        end
        -- The new track's depth: the template's, but at least the depth of the song's
        -- next track (so it never takes over that track's folder) and at most one
        -- deeper than the anchor (whose folder it may then open). After the last track
        -- there is no next track: REAPER leaves the last folder open when its last
        -- child is the last track, so that depth is no lower bound; the new last track
        -- closes every folder still open.
        local after = before + anchor.delta
        local is_last = entries[position] == nil
        local depth = math.min(math.max(template_depth, is_last and 0 or after), before + 1)
        set_delta(anchor, depth - before)
        set_delta(new, is_last and -depth or after - depth)
      else
        set_delta(new, 0)
      end
      table.insert(entries, position, new)
      present[track.key] = new
      anchor = new
      added[#added + 1] = { name = track.name or "", channel = track.channel }
    end
    template_depth = template_depth + depth_change(template_lines, track)
  end
  if #added == 0 then
    return text, added
  end

  -- Renumber the senders of the song's receives for the inserted tracks.
  local position_of = {}
  for i, entry in ipairs(entries) do
    if entry.old then
      position_of[entry.old] = i - 1
    end
  end
  local out = {}
  append(out, head)
  for _, entry in ipairs(entries) do
    if entry.old then
      for _, n in ipairs(entry.aux) do
        entry.lines[n] = entry.lines[n]:gsub("^(%s*AUXRECV%s+)(%d+)", function(prefix, sender)
          return prefix .. (position_of[tonumber(sender)] or sender)
        end)
      end
    end
    append(out, entry.lines)
  end
  append(out, tail)
  return table.concat(out, "\n") .. "\n", added
end

-- The lines of project `text` and its top-level tracks (as parsed above), for callers
-- that edit single lines of a track (push.lua).
function channel_tracks.read(text)
  local lines = split_lines(text)
  return lines, (parse(lines))
end

local function names(channels)
  local list = {}
  for i, channel in ipairs(channels) do
    list[i] = channel.name
  end
  return table.concat(list, ", ")
end

-- A short description of a fit report (with `added` from add_missing, if any) for the
-- user, or nil if there is nothing to say.
function channel_tracks.describe(report)
  local parts = {}
  if #report.by_name > 0 then
    parts[#parts + 1] = ("Matched by name (channel ID updated): %s."):format(names(report.by_name))
  end
  if #report.appended > 0 then
    parts[#parts + 1] = ("Channels without a track in the template, appended at the end: %s.")
      :format(names(report.appended))
  end
  if report.added and #report.added > 0 then
    local list = {}
    for i, track in ipairs(report.added) do
      list[i] = track.name ~= "" and track.name or "(unnamed)"
    end
    parts[#parts + 1] = ("Tracks of the session template added where missing: %s."):format(table.concat(list, ", "))
  end
  if #report.unmatched > 0 then
    parts[#parts + 1] = ("Template channel tracks with no channel in the channel list, kept without audio: %s.")
      :format(table.concat(report.unmatched, ", "))
  end
  if #parts == 0 then
    return nil
  end
  return table.concat(parts, " ")
end

return channel_tracks
