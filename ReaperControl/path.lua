-- Path helpers. Paths are kept with forward slashes, which REAPER accepts on every platform.

local path = {}

function path.normalize(p)
  p = (p or ""):gsub("\\", "/")
  if not p:match("^%a:/$") and p ~= "/" then
    p = p:gsub("/+$", "")
  end
  return p
end

function path.join(dir, name)
  dir = path.normalize(dir)
  if dir:sub(-1) == "/" then
    return dir .. name
  end
  return dir .. "/" .. name
end

-- Parent folder of `p`, or nil if it has none.
function path.dirname(p)
  return path.normalize(p):match("^(.*)/[^/]*$")
end

function path.basename(p)
  return path.normalize(p):match("([^/]*)$")
end

-- `name` made usable as a file or folder name on every platform: characters Windows
-- forbids become "_", and trailing dots and spaces are dropped.
function path.safe_name(name)
  local safe = name:gsub('[<>:"/\\|%?%*%c]', "_"):gsub("[%. ]+$", "")
  if safe == "" then
    return "_"
  end
  return safe
end

return path
