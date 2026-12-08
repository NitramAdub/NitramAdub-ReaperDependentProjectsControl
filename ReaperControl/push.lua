-- Push: copying Session Settings of chosen tracks from one song project (the source,
-- usually the reference song) to other song projects of the session (the targets).
--
-- Tracks are matched between song projects by the channel ID stored on each channel
-- track (P_EXT), so renamed or reordered tracks still match; bus tracks (tracks without a
-- channel ID) are matched by name. A push never creates or removes tracks: a chosen track
-- that a target lacks is skipped and reported.
--
-- A push edits the target's project text line by line, like re-extraction does: only the
-- lines holding the pushed settings change, every other line stays as it is. For each
-- chosen track:
--   name      NAME
--   colour    PEAKCOL
--   pan       VOLPAN without its first field (the volume, a Song Setting), PANLAWFLAGS,
--             PANMODE and WIDTH: pan, pan law, pan mode, dual pan (in VOLPAN) and the
--             width of stereo pan mode (WIDTH, written only in that mode)
--   polarity  IPHASE
--   layout    LAYOUTS (theme layouts of track panel and mixer) and TRACKHEIGHT (height,
--             folder compact state)
--   routing   MAINSEND (master / parent send), HWOUT (hardware outputs) and the track's
--             sends: REAPER stores a send as an AUXRECV line on the receiving track,
--             naming the sending track by its position. The target's sends from the
--             track are made the same as the source's (level, pan, mute, mode, channels),
--             each pointing at the matching receiving track of the target.
--   bus FX    on bus tracks only: the FX chain (<FXCHAIN>) and its on/off switch (FX)
-- The master track (chosen as "master") gets the master FX chain (<MASTERFXLIST>) and its
-- switch (MASTER_FX).
-- A line or block the source lacks (REAPER's default) is removed from the target.
--
-- Song Settings are pushed only when chosen (job.volume, job.channel_fx):
--   volume    the absolute fader value: VOLPAN field 1 of every chosen track, and
--             MASTER_VOLUME field 1 when the master track is chosen
--   channel FX on channel tracks only, either the whole chain ("chain": <FXCHAIN> and FX,
--             replacing the target's chain), or chosen effects ("effects"): each replaces
--             the effect of the same name in the target's chain (the name it shows in
--             REAPER, renamed or not; repeated names pair in order), or is inserted at its
--             position in the source chain if the target has none.
--
-- Mute (MUTESOLO) and automation are never changed, nor volume and channel track FX
-- unless chosen. Envelopes
-- are not copied from the source; where a push would delete the target's automation (an
-- FX chain or effect with parameter envelopes, a send or hardware output with envelopes
-- that the source does not have), that part of the target stays as it is and is reported.
--
-- Every target is backed up before it changes (<session>/Backups/Push <date time>/), and
-- push.undo restores the backups of the last push. A target open in a REAPER tab is saved
-- first (keeping its unsaved changes), pushed, and reloaded in its tab.
--
-- The reference song is stored with the session as the name of its song project
-- (NN - <song>) in <session>/ReferenceSong.txt.

local channel_tracks = require("ReaperControl.channel_tracks")
local rpp = require("ReaperControl.rpp")
local song_project = require("ReaperControl.song_project")

local push = {}

-- What every push copies, for the user.
push.SETTINGS = "pan, polarity, name, colour, layout, sends and routing, and bus and master FX"

-- The key of the master track in push.tracks and job.track_keys.
push.MASTER = "master"
push.MASTER_NAME = "Master track"

-- Lines copied whole from the source track.
local WHOLE_LINES = {
  "NAME", "PEAKCOL", "PANLAWFLAGS", "PANMODE", "WIDTH", "IPHASE", "LAYOUTS", "TRACKHEIGHT", "MAINSEND",
}

-- The order REAPER writes a track's own lines in. A line the target lacks is inserted
-- after the nearest earlier line of this list that the target has.
local ORDER = {
  "NAME", "PEAKCOL", "BEAT", "AUTOMODE", "PANLAWFLAGS", "PANMODE", "WIDTH", "VOLPAN", "MUTESOLO",
  "IPHASE", "PLAYOFFS", "ISBUS", "BUSCOMP", "SHOWINMIX", "FIXEDLANES", "SEL", "REC", "VU",
  "TRACKHEIGHT", "INQ", "NCHAN", "FX", "TRACKID", "PERF", "LAYOUTS", "MIDIOUT", "MAINSEND",
}

local function trim(s)
  return (s:match("^%s*(.-)%s*$"))
end

local function append(list, items)
  for _, item in ipairs(items) do
    list[#list + 1] = item
  end
end

-- Reference song ----------------------------------------------------------------

-- The name of the reference song's project (NN - <song>), or nil if none is set.
function push.reference(host, s)
  local text = host.read_file(s.paths.reference_song, 0, math.maxinteger)
  if not text then
    return nil
  end
  local name = trim(text:match("^[^\r\n]*"))
  return name ~= "" and name or nil
end

-- Makes the song project `name` (NN - <song>) the reference song.
-- Returns true, or nil and an error message.
function push.set_reference(host, s, name)
  local ok, err = host.write_file(s.paths.reference_song, name .. "\n")
  if not ok then
    return nil, ("Could not write %s: %s"):format(s.paths.reference_song, tostring(err))
  end
  return true
end

-- Reading a project -------------------------------------------------------------

-- The name of the block a line opens ("<FXCHAIN" -> "FXCHAIN"), or nil.
local function block_name(line)
  return trim(line):match("^<(%S+)")
end

-- The line closing the block opened on line n.
local function block_end(lines, n)
  local depth = 0
  for i = n, #lines do
    local t = trim(lines[i])
    if t:sub(1, 1) == "<" then
      depth = depth + 1
    elseif t == ">" then
      depth = depth - 1
      if depth == 0 then
        return i
      end
    end
  end
  return #lines
end

-- Envelopes (automation) are blocks named ...ENV, such as VOLENV2, AUXVOLENV, PARMENV.
local function is_envelope(name)
  return name ~= nil and name:match("ENV%d*$") ~= nil
end

local function has_envelope(lines, first, last)
  for i = first + 1, last - 1 do
    if is_envelope(block_name(lines[i])) then
      return true
    end
  end
  return false
end

-- The lines of the block first..last without envelope blocks, each without the block's
-- own indentation, so blocks of different projects compare equal.
local function block_lines(lines, first, last)
  local base = lines[first]:match("^%s*")
  local out = {}
  local i = first
  while i <= last do
    if i > first and is_envelope(block_name(lines[i])) then
      i = block_end(lines, i) + 1
    else
      local line = lines[i]
      if line:sub(1, #base) == base then
        line = line:sub(#base + 1)
      end
      out[#out + 1] = (line:gsub("%s+$", ""))
      i = i + 1
    end
  end
  return out
end

-- Effects in an FX chain -----------------------------------------------------------
--
-- REAPER writes each effect of a chain as BYPASS, the plugin block (<VST, <JS, <CLAP ...),
-- then lines such as FLOATPOS and FXID, its parameter envelopes and WAK. Lines before the
-- first effect (SHOW, LASTSEL, DOCKED ...) belong to the chain.

-- The name an effect shows in REAPER, from its plugin block's first line: the name it was
-- renamed to, else the plugin's name. Returns the name to match by and the one to show.
local function effect_name(line)
  local tokens = rpp.tokenize(trim(line))
  local format = tokens[1]:sub(2)
  local plugin = tokens[2] or format
  local custom = format == "VST" and tokens[5] or format == "JS" and tokens[3]
    or format == "CLAP" and tokens[4] or nil
  if custom and custom ~= "" then
    return custom, custom
  end
  return plugin, (plugin:gsub("^%w+:%s*", ""))
end

-- The effects of the chain block `chain` ({ first, last }): { header = { first, last }
-- (lines before the first effect), entries = { { first, last, key, name }, ... } }. An
-- effect's key is its name to match by, with "#n" for the n-th effect of the same name.
local function read_chain(lines, chain)
  -- Each effect starts at its BYPASS line; in a chain without any, at its plugin block.
  local by_bypass = false
  for i = chain.first + 1, chain.last - 1 do
    if trim(lines[i]):match("^BYPASS%s") then
      by_bypass = true
      break
    end
  end
  local entries = {}
  local entry
  local i = chain.first + 1
  while i < chain.last do
    local name = block_name(lines[i])
    local plugin = name ~= nil and not is_envelope(name)
    local starts
    if by_bypass then
      starts = name == nil and trim(lines[i]):match("^BYPASS%s") ~= nil
    else
      starts = plugin
    end
    if starts then
      if entry then
        entry.last = i - 1
      end
      entry = { first = i }
      entries[#entries + 1] = entry
    end
    if name then
      if entry and plugin and not entry.name then
        entry.match, entry.name = effect_name(lines[i])
      end
      i = block_end(lines, i) + 1
    else
      i = i + 1
    end
  end
  if entry then
    entry.last = chain.last - 1
  end
  local count = {}
  for _, e in ipairs(entries) do
    e.match = e.match or ""
    e.name = e.name or "(unknown effect)"
    count[e.match] = (count[e.match] or 0) + 1
    e.key = e.match .. (count[e.match] > 1 and ("#" .. count[e.match]) or "")
  end
  local header_last = entries[1] and entries[1].first - 1 or chain.last - 1
  return { header = { first = chain.first + 1, last = header_last }, entries = entries }
end

-- The lines first..last without envelope blocks, without the indentation `base`.
local function plain_lines(lines, first, last, base)
  local out = {}
  local i = first
  while i <= last do
    if is_envelope(block_name(lines[i])) then
      i = block_end(lines, i) + 1
    else
      local line = lines[i]
      if line:sub(1, #base) == base then
        line = line:sub(#base + 1)
      end
      out[#out + 1] = (line:gsub("%s+$", ""))
      i = i + 1
    end
  end
  return out
end

local function same_lines(a, b)
  if #a ~= #b then
    return false
  end
  for i = 1, #a do
    if a[i] ~= b[i] then
      return false
    end
  end
  return true
end

local function indented(list, indent)
  local out = {}
  for i, line in ipairs(list) do
    out[i] = indent .. line
  end
  return out
end

-- What a push needs of a track beyond its own lines (track.keys): its sends received
-- (AUXRECV), hardware outputs (HWOUT), each with the envelope blocks right after it, its
-- FX chain, and its last own line.
local function scan_track(lines, track)
  track.aux, track.hwout = {}, {}
  track.last_own = track.first
  local entry
  local i = track.first + 1
  while i < track.last do
    local line = lines[i]
    local name = block_name(line)
    if name then
      local last = block_end(lines, i)
      if entry and is_envelope(name) and (name:match("^AUX") or name:match("^HW")) then
        entry.last = last
      else
        entry = nil
        if name == "FXCHAIN" and not track.fxchain then
          track.fxchain = { first = i, last = last }
        end
      end
      i = last + 1
    else
      local tokens = rpp.tokenize(line)
      if tokens[1] then
        track.last_own = i
      end
      if tokens[1] == "AUXRECV" then
        entry = { line = i, last = i, from = tonumber(tokens[2]) }
        track.aux[#track.aux + 1] = entry
      elseif tokens[1] == "HWOUT" then
        entry = { line = i, last = i }
        track.hwout[#track.hwout + 1] = entry
      else
        entry = nil
      end
      i = i + 1
    end
  end
end

-- The master track's lines in the project: { keys = { KEY -> line }, fxchain = { first,
-- last }, first_track = line of the first "<TRACK" }.
local function scan_master(lines)
  local master = { keys = {} }
  local depth = 0
  local i = 1
  while i <= #lines do
    local line = lines[i]
    local name = block_name(line)
    if name then
      depth = depth + 1
      if depth == 2 then
        if name == "TRACK" then
          master.first_track = master.first_track or i
        elseif name == "MASTERFXLIST" and not master.fxchain then
          master.fxchain = { first = i, last = block_end(lines, i) }
        end
        i = block_end(lines, i)
        depth = depth - 1
      end
    elseif trim(line) == ">" then
      depth = depth - 1
    elseif depth == 1 then
      local key = rpp.tokenize(line)[1]
      if key and not master.keys[key] then
        master.keys[key] = i
      end
    end
    i = i + 1
  end
  return master
end

-- Reads a project's text: its lines and tracks, each with `index` (0-based position),
-- `kind` ("channel" or "bus") and `key` (the channel ID, or "bus:<name>" with "#n" for
-- the n-th bus track of the same name), plus by_key.
local function read_project_text(text)
  local lines, tracks = channel_tracks.read(text)
  local by_key, bus_count = {}, {}
  for i, track in ipairs(tracks) do
    track.index = i - 1
    track.display = track.name or ""
    scan_track(lines, track)
    local key
    if track.channel_id then
      track.kind = "channel"
      key = track.channel_id
    else
      track.kind = "bus"
      local name = trim(track.name or ""):lower()
      bus_count[name] = (bus_count[name] or 0) + 1
      key = "bus:" .. name .. (bus_count[name] > 1 and ("#" .. bus_count[name]) or "")
    end
    if not by_key[key] then
      track.key = key
      by_key[key] = track
    end
  end
  return { lines = lines, tracks = tracks, by_key = by_key, master = scan_master(lines) }
end

local function read_project(host, project)
  local text = host.read_file(project, 0, math.maxinteger)
  if not text then
    return nil, ("Could not read %s."):format(project)
  end
  return read_project_text(text)
end

-- Song projects and their tracks ------------------------------------------------

-- The existing song projects of the session's songs, in song order:
-- { { name = "NN - <song>", project = path, song = song }, ... }
function push.projects(host, s, songs_result)
  local list = {}
  for _, song in ipairs(songs_result.songs) do
    if song_project.exists(host, s, song) then
      list[#list + 1] = { name = song_project.name(song), project = song_project.paths(s, song).project, song = song }
    end
  end
  return list
end

-- The tracks a push can include from song project `project` as last saved: the master
-- track, then its channel and bus tracks in track order:
-- { { key, name, kind = "channel" | "bus" | "master", channel_id, effects }, ... }, or nil
-- and an error message. Channel tracks list their effects in chain order, for pushing
-- chosen effects: effects = { { key, name }, ... }.
function push.tracks(host, project)
  local p, err = read_project(host, project)
  if not p then
    return nil, err
  end
  local list = { { key = push.MASTER, name = push.MASTER_NAME, kind = "master" } }
  for _, track in ipairs(p.tracks) do
    if track.key then
      local entry = { key = track.key, name = track.display, kind = track.kind, channel_id = track.channel_id }
      if track.kind == "channel" then
        entry.effects = {}
        if track.fxchain then
          for _, e in ipairs(read_chain(p.lines, track.fxchain).entries) do
            entry.effects[#entry.effects + 1] = { key = e.key, name = e.name }
          end
        end
      end
      list[#list + 1] = entry
    end
  end
  return list
end

-- Editing -----------------------------------------------------------------------
--
-- Edits are collected by line number of the target's original lines and applied at the
-- end: edit.replace[n] (a line, or a list of lines), edit.drop[n], edit.after[n] (lines
-- inserted after line n).

local function new_edit()
  return { replace = {}, drop = {}, after = {} }
end

local function insert_after(edit, n, list)
  edit.after[n] = edit.after[n] or {}
  append(edit.after[n], list)
end

local function drop_range(edit, first, last)
  for n = first, last do
    edit.drop[n] = true
  end
end

local function replace_block(edit, first, last, list)
  edit.replace[first] = list
  drop_range(edit, first + 1, last)
end

local function apply(lines, edit)
  local out = {}
  for n, line in ipairs(lines) do
    local replacement = edit.replace[n]
    if type(replacement) == "table" then
      append(out, replacement)
    elseif not edit.drop[n] then
      out[#out + 1] = replacement or line
    end
    append(out, edit.after[n] or {})
  end
  return table.concat(out, "\n") .. "\n"
end

-- The indentation of a track's own lines.
local function own_indent(lines, track)
  for _, n in pairs(track.keys) do
    return lines[n]:match("^%s*")
  end
  return track.indent .. "  "
end

-- Whether the push copies a track's whole FX chain (and its FX switch): always for bus
-- tracks, for channel tracks when job.channel_fx is "chain".
local function pushes_chain(track, job)
  return track.kind == "bus" or (track.kind == "channel" and job.channel_fx == "chain")
end

-- The source track's value of each pushed own line (trimmed), or false if it lacks it.
-- VOLPAN is kept apart: unless job.volume, the target keeps its own first field (volume).
local function wanted_lines(lines, track, job)
  local wanted = {}
  local keys = { "VOLPAN" }
  append(keys, WHOLE_LINES)
  if pushes_chain(track, job) then
    keys[#keys + 1] = "FX"
  end
  for _, key in ipairs(keys) do
    local n = track.keys[key]
    wanted[key] = n and trim(lines[n]) or false
  end
  return wanted
end

-- The `key` line (VOLPAN, MASTER_VOLUME) for a target whose current line is `current`
-- (nil if it has none): the source's fields with the target's volume (field 1).
local function keep_volume(key, source_line, current)
  local volume = current and trim(current):match("^" .. key .. "%s+(%S+)") or "1"
  return (source_line:gsub("^(" .. key .. "%s+)%S+", function(prefix)
    return prefix .. volume
  end))
end

-- What a changed own line is, for the summary.
local LABELS = {
  NAME = "name", PEAKCOL = "colour", PANLAWFLAGS = "pan", PANMODE = "pan", WIDTH = "pan",
  IPHASE = "polarity", LAYOUTS = "layout", TRACKHEIGHT = "layout", MAINSEND = "master send",
  FX = "FX on/off",
}

-- Adds `label` to the list `changes` unless it is there.
local function note(changes, label)
  for _, c in ipairs(changes) do
    if c == label then
      return
    end
  end
  changes[#changes + 1] = label
end

-- What changes from VOLPAN line `old` (nil if none) to `new` (false if removed).
local function note_volpan(changes, old, new)
  local a = rpp.tokenize(old and trim(old) or "VOLPAN 1 0 -1 -1 1")
  local b = rpp.tokenize(new or "VOLPAN 1 0 -1 -1 1")
  if a[2] ~= b[2] then
    note(changes, "volume")
  end
  for i = 3, math.max(#a, #b) do
    if a[i] ~= b[i] then
      note(changes, "pan")
      break
    end
  end
end

-- Makes the target's own lines `keys` (KEY -> line number, in a block starting on line
-- `first`) the `wanted` ones; VOLPAN keeps the target's volume unless `volume`. Adds what
-- changes to `changes`.
local function edit_own_lines(lines, keys, first, indent, wanted, edit, volume, changes)
  local inserts = {}
  for _, key in ipairs(ORDER) do
    local want = wanted[key]
    if want ~= nil then
      local n = keys[key]
      if key == "VOLPAN" and want and not volume then
        want = keep_volume("VOLPAN", want, n and lines[n])
      end
      local changed = false
      if n then
        if not want then
          edit.drop[n] = true
          changed = true
        elseif trim(lines[n]) ~= want then
          edit.replace[n] = lines[n]:match("^%s*") .. want
          changed = true
        end
      elseif want then
        inserts[#inserts + 1] = { key = key, line = indent .. want }
        changed = true
      end
      if changed then
        if key == "VOLPAN" then
          note_volpan(changes, n and lines[n], want)
        else
          note(changes, LABELS[key] or key)
        end
      end
    end
  end
  for _, insert in ipairs(inserts) do
    -- After the nearest earlier line in REAPER's order, else right after the block start.
    local at = first
    for i = #ORDER, 1, -1 do
      if ORDER[i] == insert.key then
        for j = i - 1, 1, -1 do
          local n = keys[ORDER[j]]
          if n then
            at = n
            break
          end
        end
        break
      end
    end
    insert_after(edit, at, { insert.line })
  end
end

-- Where new routing lines and blocks go on a target track: after its sends, hardware
-- outputs and their envelopes, else after its master send, else after its last own line.
local function routing_anchor(track)
  local last = track.keys.MAINSEND or track.last_own
  for _, list in ipairs({ track.aux, track.hwout }) do
    for _, entry in ipairs(list) do
      if entry.last > last then
        last = entry.last
      end
    end
  end
  return last
end

-- Makes the target's `have` entries (AUXRECV / HWOUT lines with their envelopes) the
-- source's `want` lines, pairing them in order. A target entry with envelopes is never
-- removed: its `label` is reported instead. Returns whether anything changes.
local function sync_entries(lines, have, want, anchor, indent, edit, label, skipped)
  local changed = false
  local count = math.max(#have, #want)
  local new = {}
  for i = 1, count do
    local h, w = have[i], want[i]
    if h and w then
      if trim(lines[h.line]) ~= w then
        edit.replace[h.line] = lines[h.line]:match("^%s*") .. w
        changed = true
      end
    elseif w then
      new[#new + 1] = indent .. w
    elseif h.last > h.line then
      skipped[#skipped + 1] = ("%s: kept, it has automation in this song."):format(label)
    else
      edit.drop[h.line] = true
      changed = true
    end
  end
  if #new > 0 then
    insert_after(edit, anchor, new)
    changed = true
  end
  return changed
end

-- The sends from track `s` of the source, made those from track `t` of the target.
local function sync_sends(src, s, dst, t, edit, skipped)
  local wanted = {} -- receiving target track -> { AUXRECV line, ... }
  for _, receiver in ipairs(src.tracks) do
    for _, entry in ipairs(receiver.aux) do
      if entry.from == s.index then
        local target_receiver = receiver.key and dst.by_key[receiver.key]
        if target_receiver then
          wanted[target_receiver] = wanted[target_receiver] or {}
          local line = trim(src.lines[entry.line]):gsub("^(AUXRECV%s+)%S+", "%1" .. t.index)
          table.insert(wanted[target_receiver], line)
        else
          skipped[#skipped + 1] = ("%s: send to %s not pushed, this song has no such track.")
            :format(s.display, receiver.display)
        end
      end
    end
  end
  local changed = false
  for _, receiver in ipairs(dst.tracks) do
    local have = {}
    for _, entry in ipairs(receiver.aux) do
      if entry.from == t.index then
        have[#have + 1] = entry
      end
    end
    local want = wanted[receiver] or {}
    if #have > 0 or #want > 0 then
      local label = ("%s: send to %s"):format(s.display, receiver.display)
      if sync_entries(dst.lines, have, want, routing_anchor(receiver), own_indent(dst.lines, receiver), edit, label, skipped) then
        changed = true
      end
    end
  end
  return changed
end

local function sync_hwout(src, s, dst, t, edit, skipped)
  local want = {}
  for i, entry in ipairs(s.hwout) do
    want[i] = trim(src.lines[entry.line])
  end
  local label = ("%s: hardware output"):format(s.display)
  return sync_entries(dst.lines, t.hwout, want, routing_anchor(t), own_indent(dst.lines, t), edit, label, skipped)
end

-- Makes the target's FX chain block `have` (or none) the source's `want`, inserting a
-- new block after line `anchor`. Returns whether anything changes.
local function sync_chain(src, want, dst, have, anchor, indent, edit, label, skipped)
  local wanted = want and block_lines(src.lines, want.first, want.last)
  if have then
    local current = block_lines(dst.lines, have.first, have.last)
    if wanted and same_lines(current, wanted) then
      return false
    end
    if has_envelope(dst.lines, have.first, have.last) then
      skipped[#skipped + 1] = ("%s: FX chain kept, it has automation in this song."):format(label)
      return false
    end
    if wanted then
      replace_block(edit, have.first, have.last, indented(wanted, dst.lines[have.first]:match("^%s*")))
    else
      drop_range(edit, have.first, have.last)
    end
    return true
  elseif wanted then
    insert_after(edit, anchor, indented(wanted, indent))
    return true
  end
  return false
end

-- Pushes the chosen effects (`chosen` = { effect key -> true }) of source track `s` to
-- target track `t`: each replaces the target's effect of the same key, or is inserted at
-- its position in the source chain. A target effect with automation stays and is
-- reported. Returns the names of the effects that change (empty if none).
local function sync_effects(src, s, dst, t, chosen, edit, skipped)
  local names = {}
  if not (chosen and s.fxchain) then
    return names
  end
  local src_base = src.lines[s.fxchain.first]:match("^%s*")
  local src_chain = read_chain(src.lines, s.fxchain)
  local have = t.fxchain and read_chain(dst.lines, t.fxchain)
  local dst_base = have and dst.lines[t.fxchain.first]:match("^%s*") or own_indent(dst.lines, t)
  local items, by_key = {}, {}
  for i, e in ipairs(have and have.entries or {}) do
    items[i] = { entry = e }
    by_key[e.key] = items[i]
  end
  local changed = false
  for position, e in ipairs(src_chain.entries) do
    if chosen[e.key] then
      local want = plain_lines(src.lines, e.first, e.last, src_base)
      local item = by_key[e.key]
      if not item then
        table.insert(items, math.min(position, #items + 1), { lines = want })
        names[#names + 1] = e.name
        changed = true
      elseif not same_lines(plain_lines(dst.lines, item.entry.first, item.entry.last, dst_base), want) then
        if has_envelope(dst.lines, item.entry.first - 1, item.entry.last + 1) then
          skipped[#skipped + 1] = ("%s: %s kept, it has automation in this song."):format(s.display, e.name)
        else
          item.lines = want
          names[#names + 1] = e.name
          changed = true
        end
      end
    end
  end
  if not changed then
    return names
  end
  local out = {}
  for _, item in ipairs(items) do
    if item.lines then
      append(out, indented(item.lines, dst_base))
    else
      for n = item.entry.first, item.entry.last do
        out[#out + 1] = dst.lines[n]
      end
    end
  end
  if have then
    local first, last = have.header.last + 1, t.fxchain.last - 1
    if last >= first then
      replace_block(edit, first, last, out)
    else
      insert_after(edit, have.header.last, out)
    end
  else
    local block = indented({ "<FXCHAIN" }, dst_base)
    append(block, indented(plain_lines(src.lines, src_chain.header.first, src_chain.header.last, src_base), dst_base))
    append(block, out)
    block[#block + 1] = dst_base .. ">"
    insert_after(edit, routing_anchor(t), block)
  end
  return names
end

-- Makes the target's master volume (MASTER_VOLUME field 1) the source's.
local function push_master_volume(src, dst, edit)
  local s, n = src.master.keys.MASTER_VOLUME, dst.master.keys.MASTER_VOLUME
  if not (s and n) then
    return false
  end
  local volume = trim(src.lines[s]):match("^MASTER_VOLUME%s+(%S+)")
  local line = dst.lines[n]:gsub("^(%s*MASTER_VOLUME%s+)%S+", function(prefix)
    return prefix .. volume
  end)
  if line == dst.lines[n] then
    return false
  end
  edit.replace[n] = line
  return true
end

-- Whether setting `label` is pushed: always, unless `only` (a set of labels) leaves it out.
local function allowed(only, label)
  return only == nil or only[label] == true
end

-- `wanted` (from wanted_lines) without the lines whose setting `only` leaves out.
local function only_wanted(wanted, only)
  if only then
    for key in pairs(wanted) do
      if not only[key == "VOLPAN" and "pan" or (LABELS[key] or key)] then
        wanted[key] = nil
      end
    end
  end
  return wanted
end

-- Pushes the master track (only the settings in `only`, if given). Adds what changes to
-- `changes`.
local function push_master(src, dst, edit, skipped, job, changes, only)
  local wanted = { MASTER_FX = src.master.keys.MASTER_FX and trim(src.lines[src.master.keys.MASTER_FX]) or false }
  local keys = dst.master.keys
  if job.volume and allowed(only, "volume") and push_master_volume(src, dst, edit) then
    note(changes, "volume")
  end
  local changed = false
  local n = keys.MASTER_FX
  if not allowed(only, "FX on/off") then
    n, wanted.MASTER_FX = nil, false
  end
  if n and not wanted.MASTER_FX then
    edit.drop[n] = true
    changed = true
  elseif n and trim(dst.lines[n]) ~= wanted.MASTER_FX then
    edit.replace[n] = dst.lines[n]:match("^%s*") .. wanted.MASTER_FX
    changed = true
  end
  local anchor = keys.MASTER_SEL or keys.MASTER_TRACKID or keys.MASTER_FX
    or (dst.master.first_track and dst.master.first_track - 1) or 1
  local indent = (keys.MASTER_SEL and dst.lines[keys.MASTER_SEL]:match("^%s*")) or "  "
  if not n and wanted.MASTER_FX then
    insert_after(edit, anchor, { indent .. wanted.MASTER_FX })
    changed = true
  end
  if changed then
    note(changes, "FX on/off")
  end
  if allowed(only, "FX chain")
      and sync_chain(src, src.master.fxchain, dst, dst.master.fxchain, anchor, indent, edit, push.MASTER_NAME, skipped) then
    note(changes, "FX chain")
  end
end

-- Pushing -----------------------------------------------------------------------

-- Pushes one target. Returns its result { project, name, updated = { track name, ... },
-- changes = { { track, key, settings = { label, ... } }, ... }, missing = { track name, ... },
-- skipped = { message, ... }, error = message | nil }, and, if it changes, its text
-- before and after the push. A target open in a REAPER tab is saved first, so its unsaved
-- changes are kept.
local function push_target(host, target, src, chosen, job)
  local result = { project = target.project, name = target.name, updated = {}, changes = {}, missing = {}, skipped = {} }
  result.open = host.is_project_open(target.project)
  if result.open and not job.dry_run then
    host.save_project(target.project)
  end
  local only_target = job.settings and (job.settings[target.project] or {})
  local text = host.read_file(target.project, 0, math.maxinteger)
  if not text then
    result.error = ("Could not read %s."):format(target.project)
    return result
  end
  local dst = read_project_text(text)
  local edit = new_edit()
  for _, s in ipairs(chosen) do
    local changes = {}
    local display
    local key = s == push.MASTER and push.MASTER or s.key
    local only = only_target and only_target[key]
    if only_target and not only then
      -- This track has nothing to push to this target.
    elseif s == push.MASTER then
      display = push.MASTER_NAME
      push_master(src, dst, edit, result.skipped, job, changes, only)
    else
      display = s.display ~= "" and s.display or "(unnamed)"
      local t = dst.by_key[s.key]
      if not t then
        result.missing[#result.missing + 1] = display
      else
        edit_own_lines(dst.lines, t.keys, t.first, own_indent(dst.lines, t),
          only_wanted(wanted_lines(src.lines, s, job), only), edit, job.volume, changes)
        if allowed(only, "sends") and sync_sends(src, s, dst, t, edit, result.skipped) then
          note(changes, "sends")
        end
        if allowed(only, "hardware outputs") and sync_hwout(src, s, dst, t, edit, result.skipped) then
          note(changes, "hardware outputs")
        end
        if pushes_chain(s, job) then
          if allowed(only, "FX chain") and sync_chain(src, s.fxchain, dst, t.fxchain, routing_anchor(t), own_indent(dst.lines, t),
              edit, display, result.skipped) then
            note(changes, "FX chain")
          end
        elseif s.kind == "channel" and job.channel_fx == "effects" then
          local names = sync_effects(src, s, dst, t, job.effects[s.key], edit, result.skipped)
          if #names > 0 then
            note(changes, "FX: " .. table.concat(names, ", "))
          end
        end
      end
    end
    if #changes > 0 then
      result.updated[#result.updated + 1] = display
      result.changes[#result.changes + 1] = { track = display, key = key, settings = changes }
    end
  end
  if #result.updated > 0 then
    return result, text, apply(dst.lines, edit)
  end
  return result
end

-- Backups -----------------------------------------------------------------------
--
-- Every push that changes song projects gets a backup folder <session>/Backups/Push
-- <date time>/ holding, per changed target, `<name>.rpp` (the song project as it was
-- before the push) and `<name>.pushed` (as the push wrote it, to see later changes),
-- plus push.txt (time, source, targets, and "undone <time>" once undone) and summary.txt.

local MANIFEST, SUMMARY = "push.txt", "summary.txt"

local function backup_file(dir, name, extension)
  return dir .. "/" .. name .. extension
end

-- The song project name of a project path (".../NN - <song>.rpp" -> "NN - <song>").
local function path_name(file)
  return ((file:match("([^/\\]+)$") or file):gsub("%.[Rr][Pp][Pp]$", ""))
end

local function project_of(s, name)
  local dir = s.paths.songs .. "/" .. name
  return dir .. "/" .. name .. ".rpp"
end

-- A new, unused backup folder name for a push at `time`.
local function new_backup_dir(host, s, time)
  local taken = {}
  for _, name in ipairs(host.list_dirs(s.paths.backups)) do
    taken[name] = true
  end
  local name = "Push " .. time
  local n = 1
  while taken[name] do
    n = n + 1
    name = ("Push %s (%d)"):format(time, n)
  end
  return s.paths.backups .. "/" .. name
end

-- Pushes the Session Settings of the chosen tracks from song project `job.source` to the
-- song projects `job.targets`, and the chosen Song Settings.
--   job.session     the session (session.open), for the backup folder
--   job.source      project path of the source song project
--   job.targets     { { name, project }, ... } (from push.projects); the source is skipped
--   job.track_keys  the keys (from push.tracks) of the source tracks to push, push.MASTER
--                   for the master track
--   job.volume      true to push the volume of the chosen tracks
--   job.channel_fx  nil (channel track FX stay), "chain" (whole chains) or "effects"
--   job.effects     for "effects": { track key -> { effect key (from push.tracks), ... } }
--   job.settings    optional, to push only some settings: { target project -> { track key
--                   -> { setting label (as in push.summary) -> true } } }; a target or
--                   track it does not name gets nothing
--   job.dry_run     true to only work out what would change: nothing is saved, written,
--                   backed up or reloaded
-- If the source is open in REAPER, its tab is saved first, so what is heard is pushed. A
-- target open in REAPER is saved first (keeping its unsaved changes), pushed, and reloaded
-- in its tab. Every target is backed up before it is changed.
-- Returns { { project, name, updated, changes, missing, skipped, reloaded, error }, ... }
-- in target order, with `backup` (the backup folder, nil if nothing changed); or nil and
-- an error message if the source cannot be read.
function push.run(host, job)
  local s = job.session
  if not job.dry_run then
    host.save_project(job.source)
  end
  local src, err = read_project(host, job.source)
  if not src then
    return nil, err
  end
  local chosen = {}
  for _, key in ipairs(job.track_keys) do
    if key == push.MASTER then
      chosen[#chosen + 1] = push.MASTER
    elseif src.by_key[key] then
      chosen[#chosen + 1] = src.by_key[key]
    end
  end
  local options = {
    volume = job.volume == true, channel_fx = job.channel_fx, effects = {}, dry_run = job.dry_run,
    settings = job.settings,
  }
  for key, list in pairs(job.effects or {}) do
    options.effects[key] = {}
    for _, effect in ipairs(list) do
      options.effects[key][effect] = true
    end
  end

  local time = host.timestamp()
  local dir -- the backup folder, made at the first changed target
  local backed_up = {}
  local results = {}
  for _, target in ipairs(job.targets) do
    if target.project ~= job.source then
      local result, before, after = push_target(host, target, src, chosen, options)
      results[#results + 1] = result
      if after and not job.dry_run then
        dir = dir or new_backup_dir(host, s, time)
        host.create_dir(dir)
        local ok, write_err = host.write_file(backup_file(dir, target.name, ".rpp"), before)
        if ok then
          ok, write_err = host.write_file(target.project, after)
        end
        if ok then
          host.write_file(backup_file(dir, target.name, ".pushed"), after)
          backed_up[#backed_up + 1] = target.name
          if result.open then
            result.reloaded = host.reload_project(target.project)
          end
        else
          result.error = ("Could not write %s: %s"):format(target.project, tostring(write_err))
          result.updated, result.changes = {}, {}
        end
      end
    end
  end

  if #backed_up > 0 then
    local lines = { "time " .. rpp.quote(time), "source " .. rpp.quote(path_name(job.source)) }
    for _, name in ipairs(backed_up) do
      lines[#lines + 1] = "target " .. rpp.quote(name)
    end
    host.write_file(dir .. "/" .. MANIFEST, table.concat(lines, "\n") .. "\n")
    host.write_file(dir .. "/" .. SUMMARY, push.summary(results))
    results.backup = dir
  end
  return results
end

-- The last push that can be undone: the newest backup folder not undone yet, or nil:
-- { dir, time, source, summary, targets = { { name, project, changed }, ... } }. A
-- target is `changed` if it was changed after the push: saved differently, or open in a
-- REAPER tab with unsaved changes.
function push.last(host, s)
  local names = {}
  for _, name in ipairs(host.list_dirs(s.paths.backups)) do
    if name:match("^Push ") then
      names[#names + 1] = name
    end
  end
  table.sort(names, function(a, b)
    return a > b
  end)
  for _, name in ipairs(names) do
    local dir = s.paths.backups .. "/" .. name
    local text = host.read_file(dir .. "/" .. MANIFEST, 0, math.maxinteger)
    if text then
      local last = { dir = dir, targets = {} }
      local undone = false
      for line in text:gmatch("[^\r\n]+") do
        local tokens = rpp.tokenize(line)
        if tokens[1] == "time" then
          last.time = tokens[2]
        elseif tokens[1] == "source" then
          last.source = tokens[2]
        elseif tokens[1] == "target" and tokens[2] then
          local project = project_of(s, tokens[2])
          local pushed = host.read_file(backup_file(dir, tokens[2], ".pushed"), 0, math.maxinteger)
          local now = host.read_file(project, 0, math.maxinteger)
          last.targets[#last.targets + 1] = {
            name = tokens[2], project = project,
            changed = host.is_project_dirty(project) or (pushed ~= nil and now ~= pushed),
          }
        elseif tokens[1] == "undone" then
          undone = true
        end
      end
      if not undone then
        last.summary = host.read_file(dir .. "/" .. SUMMARY, 0, math.maxinteger)
        return last
      end
    end
  end
  return nil
end

-- Undoes the push `last` (from push.last): every target gets its backup back; one open in
-- a REAPER tab is reloaded (losing its unsaved changes). The backup folder stays and is
-- marked undone. Returns { { name, project, reloaded, error }, ... }.
function push.undo(host, s, last)
  local results = {}
  for _, target in ipairs(last.targets) do
    local result = { name = target.name, project = target.project }
    results[#results + 1] = result
    local before = host.read_file(backup_file(last.dir, target.name, ".rpp"), 0, math.maxinteger)
    if not before then
      result.error = ("Could not read its backup in %s."):format(last.dir)
    else
      local ok, err = host.write_file(target.project, before)
      if not ok then
        result.error = ("Could not write %s: %s"):format(target.project, tostring(err))
      elseif host.is_project_open(target.project) then
        result.reloaded = host.reload_project(target.project)
      end
    end
  end
  local manifest = host.read_file(last.dir .. "/" .. MANIFEST, 0, math.maxinteger) or ""
  host.write_file(last.dir .. "/" .. MANIFEST, manifest .. "undone " .. rpp.quote(host.timestamp()) .. "\n")
  return results
end

-- A short description of push.undo's results for the user.
function push.describe_undo(results, last)
  local restored, parts = {}, {}
  for _, r in ipairs(results) do
    if r.error then
      parts[#parts + 1] = ("%s: not restored. %s"):format(r.name, r.error)
    else
      restored[#restored + 1] = r.name .. (r.reloaded and " (tab reloaded)" or "")
    end
  end
  table.insert(parts, 1, ("Undid the push of %s: restored %s."):format(push.time_text(last.time),
    #restored > 0 and table.concat(restored, ", ") or "nothing"))
  return table.concat(parts, " ")
end

-- "2026-12-08 140312" -> "2026-12-08 14:03:12".
function push.time_text(time)
  local date, h, m, sec = (time or ""):match("^(%S+) (%d%d)(%d%d)(%d%d)$")
  if not date then
    return time or "?"
  end
  return ("%s %s:%s:%s"):format(date, h, m, sec)
end

-- The names of the song projects of `targets` that are open in REAPER tabs.
function push.open_targets(host, targets)
  local names = {}
  for _, target in ipairs(targets) do
    if host.is_project_open(target.project) then
      names[#names + 1] = target.name
    end
  end
  return names
end

-- What a push changed, per song project and track, for the user: one line per song
-- project, then one indented line per changed track and per message.
function push.summary(results)
  local lines = {}
  local any_missing = false
  for _, r in ipairs(results) do
    if r.error then
      lines[#lines + 1] = ("%s: not pushed. %s"):format(r.name, r.error)
    elseif #r.updated == 0 then
      lines[#lines + 1] = ("%s: already matched."):format(r.name)
    else
      lines[#lines + 1] = r.name .. (r.reloaded and " (open tab: saved, pushed and reloaded)" or "")
      for _, c in ipairs(r.changes or {}) do
        lines[#lines + 1] = ("  %s: %s"):format(c.track, table.concat(c.settings, ", "))
      end
    end
    if not r.error then
      if #r.missing > 0 then
        any_missing = true
        lines[#lines + 1] = ("  No track for: %s (skipped)."):format(table.concat(r.missing, ", "))
      end
      for _, message in ipairs(r.skipped or {}) do
        lines[#lines + 1] = "  " .. message
      end
    end
  end
  if any_missing then
    lines[#lines + 1] = "To add missing tracks: Save session template from the song that has them, then Extract all songs, then push again."
  end
  return table.concat(lines, "\n") .. "\n"
end

-- A short note on push.run's results for the user (the details are in push.summary).
function push.describe(results)
  local updated, current, failed = 0, 0, {}
  for _, r in ipairs(results) do
    if r.error then
      failed[#failed + 1] = r.name
    elseif #r.updated > 0 then
      updated = updated + 1
    else
      current = current + 1
    end
  end
  local text = ("Updated %d song project(s); %d already matched."):format(updated, current)
  if #failed > 0 then
    text = text .. (" Not pushed: %s."):format(table.concat(failed, ", "))
  end
  return text .. " Details under Last push."
end

return push
