-- Reading and writing the text of REAPER project files (.rpp), as far as ReaperControl needs it.
--
-- An .rpp line is a keyword followed by space-separated values. A value containing spaces
-- or quotes is wrapped in ", ' or ` (whichever it does not contain).

local rpp = {}

-- Quotes a string value so REAPER reads it back unchanged.
function rpp.quote(value)
  value = tostring(value)
  if not value:find('"', 1, true) then
    return '"' .. value .. '"'
  elseif not value:find("'", 1, true) then
    return "'" .. value .. "'"
  elseif not value:find("`", 1, true) then
    return "`" .. value .. "`"
  end
  -- Contains all three quote characters: REAPER itself replaces ` with ' then.
  return "`" .. value:gsub("`", "'") .. "`"
end

-- A number with full precision, so positions round-trip exactly.
function rpp.number(value)
  if value == math.floor(value) and math.abs(value) < 2 ^ 53 then
    return ("%d"):format(value)
  end
  return ("%.17g"):format(value)
end

-- Splits one line into its values, removing quotes. Leading indentation is ignored.
function rpp.tokenize(line)
  local tokens = {}
  local i, n = 1, #line
  while i <= n do
    local c = line:sub(i, i)
    if c:match("%s") then
      i = i + 1
    elseif c == '"' or c == "'" or c == "`" then
      local close = line:find(c, i + 1, true) or (n + 1)
      tokens[#tokens + 1] = line:sub(i + 1, close - 1)
      i = close + 1
    else
      local stop = (line:find("%s", i) or (n + 1)) - 1
      tokens[#tokens + 1] = line:sub(i, stop)
      i = stop + 1
    end
  end
  return tokens
end

-- The regions saved in a project file's text: { { index, name, start_seconds, end_seconds }, ... }
-- in file order. A region is stored as two MARKER lines with the same index and the
-- region flag set: the first holds the start and name, the second the end.
function rpp.regions(text)
  local regions = {}
  local open = {} -- region index -> region still waiting for its end line
  for line in text:gmatch("[^\r\n]+") do
    local t = rpp.tokenize(line)
    if t[1] == "MARKER" then
      local index, position, flags = tonumber(t[2]), tonumber(t[3]), tonumber(t[5])
      if index and position and flags and flags & 1 == 1 then
        local region = open[index]
        if region then
          region.end_seconds = position
          open[index] = nil
        else
          region = { index = index, name = t[4] or "", start_seconds = position }
          open[index] = region
          regions[#regions + 1] = region
        end
      end
    end
  end
  for i = #regions, 1, -1 do
    if not regions[i].end_seconds then
      table.remove(regions, i)
    end
  end
  return regions
end

-- The project text with every block of kind `name` (e.g. "ITEM") removed, nested blocks
-- included. A block starts with a line "<NAME ..." and ends with its matching ">" line;
-- every other line is kept exactly as it is.
function rpp.without_blocks(text, name)
  local kept = {}
  local depth = 0 -- > 0 while inside a removed block
  for line in (text:gsub("\r\n", "\n") .. (text:sub(-1) == "\n" and "" or "\n")):gmatch("([^\n]*)\n") do
    local trimmed = line:match("^%s*(.-)%s*$")
    if depth > 0 then
      if trimmed:sub(1, 1) == "<" then
        depth = depth + 1
      elseif trimmed == ">" then
        depth = depth - 1
      end
    elseif trimmed == "<" .. name or trimmed:sub(1, #name + 2) == "<" .. name .. " " then
      depth = 1
    else
      kept[#kept + 1] = line
    end
  end
  return table.concat(kept, "\n") .. "\n"
end

return rpp
