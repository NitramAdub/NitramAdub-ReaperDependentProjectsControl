-- Channel List: the per-session definition of which channels exist, their names,
-- their inputs (mono: one input; stereo: a left and a right input) and their order.
--
-- Every channel has a channel ID that never changes, whatever is renamed or reordered.
-- IDs are random so that channels from unrelated sessions never share one; a list
-- copied from an earlier session keeps its IDs, so that session's template still matches.
--
-- A channel is { id = string, name = string, input = n } (mono)
--            or { id = string, name = string, left = n, right = n } (stereo).
-- Inputs are numbered from 1, as on the mixer.
--
-- File format (UTF-8 text, tab-separated, one channel per line, in order):
--   # comment
--   version	1
--   mono	<id>	<name>	<input>
--   stereo	<id>	<name>	<left>	<right>

local channel_list = {}

local FILE_VERSION = "1"

local function random_id()
  return ("%06x%06x"):format(math.random(0, 0xFFFFFF), math.random(0, 0xFFFFFF))
end

-- Creates an empty list. options.new_id replaces the random ID generator (for tests).
function channel_list.new(options)
  options = options or {}
  return { channels = {}, new_id = options.new_id or random_id }
end

function channel_list.is_stereo(channel)
  return channel.left ~= nil
end

-- The inputs a channel uses, in order (left before right).
function channel_list.inputs_of(channel)
  if channel_list.is_stereo(channel) then
    return { channel.left, channel.right }
  end
  return { channel.input }
end

local function index_of(list, id)
  for i, channel in ipairs(list.channels) do
    if channel.id == id then
      return i
    end
  end
end

function channel_list.find(list, id)
  local i = index_of(list, id)
  return i and list.channels[i]
end

local function apply_inputs(channel, fields)
  if fields.left ~= nil or fields.right ~= nil then
    channel.left = fields.left or channel.left or channel.input
    channel.right = fields.right or channel.right
    channel.input = nil
  elseif fields.input ~= nil then
    channel.input = fields.input
    channel.left, channel.right = nil, nil
  end
end

-- Appends a channel. fields: name, and either input or left + right. Returns it.
function channel_list.add(list, fields)
  local channel = { id = list.new_id(), name = fields.name or "" }
  apply_inputs(channel, fields)
  list.channels[#list.channels + 1] = channel
  return channel
end

-- Changes a channel's name and/or inputs. Passing input makes it mono; passing
-- left/right makes it stereo. The ID is kept.
function channel_list.update(list, id, fields)
  local channel = assert(channel_list.find(list, id), "unknown channel " .. tostring(id))
  if fields.name ~= nil then
    channel.name = fields.name
  end
  apply_inputs(channel, fields)
end

function channel_list.remove(list, id)
  local i = index_of(list, id)
  if i then
    table.remove(list.channels, i)
  end
end

-- Moves a channel by `delta` positions (negative = up), clamped to the list.
function channel_list.move(list, id, delta)
  local from = assert(index_of(list, id), "unknown channel " .. tostring(id))
  local to = math.max(1, math.min(#list.channels, from + delta))
  if to ~= from then
    table.insert(list.channels, to, table.remove(list.channels, from))
  end
end

local function label(channel, position)
  if channel.name ~= "" then
    return ("'%s'"):format(channel.name)
  end
  return ("Channel %d"):format(position)
end

-- Checks the list against a session with `input_count` inputs.
-- Returns a list of error messages (empty when the list is valid).
function channel_list.validate(list, input_count)
  local errors = {}
  local users = {} -- input -> label of the first channel using it
  for position, channel in ipairs(list.channels) do
    local name = label(channel, position)
    if channel.name:match("^%s*$") then
      errors[#errors + 1] = ("Channel %d has no name."):format(position)
    end
    if channel_list.is_stereo(channel) and channel.left == channel.right then
      errors[#errors + 1] = ("%s uses input %d for both left and right."):format(name, channel.left)
    end
    local seen_here = {}
    for _, input in ipairs(channel_list.inputs_of(channel)) do
      if math.type(input) ~= "integer" or input < 1 or input > input_count then
        errors[#errors + 1] = ("%s uses input %s, but the session has inputs 1 to %d only.")
          :format(name, tostring(input), input_count)
      elseif not seen_here[input] then
        seen_here[input] = true
        if users[input] then
          errors[#errors + 1] = ("Input %d is used by both %s and %s."):format(input, users[input], name)
        else
          users[input] = name
        end
      end
    end
  end
  return errors
end

-- Inputs 1..input_count that no channel uses.
function channel_list.unused_inputs(list, input_count)
  local used = {}
  for _, channel in ipairs(list.channels) do
    for _, input in ipairs(channel_list.inputs_of(channel)) do
      used[input] = true
    end
  end
  local unused = {}
  for input = 1, input_count do
    if not used[input] then
      unused[#unused + 1] = input
    end
  end
  return unused
end

-- File ----------------------------------------------------------------------------

local function clean(text)
  return (text:gsub("[\t\r\n]", " "))
end

function channel_list.serialize(list)
  local lines = {
    "# ReaperControl channel list: one channel per line, in order (kind, channel ID, name, inputs)",
    "version\t" .. FILE_VERSION,
  }
  for _, channel in ipairs(list.channels) do
    if channel_list.is_stereo(channel) then
      lines[#lines + 1] = table.concat(
        { "stereo", channel.id, clean(channel.name), tostring(channel.left), tostring(channel.right) }, "\t")
    else
      lines[#lines + 1] = table.concat({ "mono", channel.id, clean(channel.name), tostring(channel.input) }, "\t")
    end
  end
  return table.concat(lines, "\n") .. "\n"
end

local function split_tabs(line)
  local fields = {}
  for field in (line .. "\t"):gmatch("([^\t]*)\t") do
    fields[#fields + 1] = field
  end
  return fields
end

-- Parses file text. Returns the list, or nil and an error message naming the line.
function channel_list.parse(text, options)
  local list = channel_list.new(options)
  local ids = {}
  local line_number = 0
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do
    line_number = line_number + 1
    line = line:gsub("\r$", "")
    local fields = split_tabs(line)
    local kind = fields[1]
    local function bad(why)
      return nil, ("Line %d of the channel list file: %s."):format(line_number, why)
    end
    if line:match("^%s*$") or line:match("^#") then
      -- blank or comment
    elseif kind == "version" then
      if fields[2] ~= FILE_VERSION then
        return bad("unsupported version " .. tostring(fields[2]))
      end
    elseif kind == "mono" or kind == "stereo" then
      local id, name = fields[2], fields[3]
      if not id or id == "" then
        return bad("missing channel ID")
      end
      if ids[id] then
        return bad("channel ID " .. id .. " appears twice")
      end
      ids[id] = true
      local expected = kind == "mono" and 4 or 5
      if #fields ~= expected then
        return bad(("a %s channel needs %d fields, found %d"):format(kind, expected, #fields))
      end
      local channel = { id = id, name = name }
      local inputs = {}
      for i = 4, expected do
        inputs[#inputs + 1] = math.tointeger(tonumber(fields[i]))
        if not inputs[#inputs] then
          return bad(("'%s' is not an input number"):format(fields[i]))
        end
      end
      if kind == "mono" then
        channel.input = inputs[1]
      else
        channel.left, channel.right = inputs[1], inputs[2]
      end
      list.channels[#list.channels + 1] = channel
    else
      return bad(("unknown entry '%s'"):format(kind or ""))
    end
  end
  return list
end

function channel_list.save(host, file, list)
  return host.write_file(file, channel_list.serialize(list))
end

-- Loads the list in `file`. Returns the list; or nil and nil if the file does not
-- exist; or nil and an error message if it cannot be read.
function channel_list.load(host, file, options)
  local text = host.read_file(file, 0, math.maxinteger)
  if not text then
    return nil, nil
  end
  local list, err = channel_list.parse(text, options)
  if not list then
    return nil, err
  end
  return list
end

-- Loads the saved list for a step that needs a usable one: it must exist, have at least
-- one channel and no errors for a session with `input_count` inputs. `why` is added to
-- the message when there is no list yet. Returns the list, or nil and an error message.
function channel_list.load_valid(host, file, input_count, why)
  local list, err = channel_list.load(host, file)
  if err then
    return nil, "The channel list cannot be read: " .. err
  end
  if not list or #list.channels == 0 then
    return nil, "Save a channel list on the Channel List tab first." .. (why and (" " .. why) or "")
  end
  local errors = channel_list.validate(list, input_count)
  if #errors > 0 then
    return nil, "Fix the channel list on the Channel List tab first: " .. table.concat(errors, " ")
  end
  return list
end

-- Loads another session's channel list as the start of a new one. Channel IDs are kept.
-- Returns the list, or nil and an error message.
function channel_list.copy_from(host, other_file, options)
  local list, err = channel_list.load(host, other_file, options)
  if not list then
    return nil, err or ("%s does not exist."):format(other_file)
  end
  return list
end

return channel_list
