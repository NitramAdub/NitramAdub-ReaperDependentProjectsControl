-- Checks that the REAPER extensions ReaperControl needs are installed.

local dependencies = {}

-- Each required extension, the API function that proves it is present,
-- and what to tell the user when it is missing.
dependencies.required = {
  {
    name = "ReaImGui",
    probe = "ImGui_GetBuiltinPath", -- available since ReaImGui 0.9
    install = "ReaImGui: ReaTeam Extensions (version 0.9 or newer)",
  },
  {
    name = "SWS",
    probe = "CF_GetSWSVersion",
    install = "SWS/S&M extension (www.sws-extension.org)",
  },
}

-- Returns the list of missing extensions (each with `name` and `install`).
function dependencies.missing(host)
  local missing = {}
  for _, dep in ipairs(dependencies.required) do
    if not host.api_exists(dep.probe) then
      missing[#missing + 1] = { name = dep.name, install = dep.install }
    end
  end
  return missing
end

-- Builds the message shown when extensions are missing, or nil if none are.
function dependencies.message(missing)
  if #missing == 0 then
    return nil
  end
  local lines = {
    "ReaperControl needs the following REAPER extensions, which are not installed:",
    "",
  }
  for _, dep in ipairs(missing) do
    lines[#lines + 1] = "  - " .. dep.install
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "Install them with ReaPack (Extensions > ReaPack > Browse packages),"
  lines[#lines + 1] = "restart REAPER, then run ReaperControl again."
  return table.concat(lines, "\n")
end

-- Shows the message if anything is missing. Returns true when all are present.
function dependencies.ensure(host)
  local text = dependencies.message(dependencies.missing(host))
  if text then
    host.show_message("ReaperControl: missing extensions", text)
    return false
  end
  return true
end

return dependencies
