-- The REAPER host interface: the one seam between ReaperControl's logic and REAPER.
--
-- Logic modules receive a host object and call only the methods listed here.
-- They never touch the global `reaper` table. Two implementations exist:
--   * ReaperControl/host/reaper_host.lua : the real host, a thin wrapper over the REAPER API
--   * tests/support/fake_host.lua        : an in-memory fake used by the busted tests
--
-- The interface grows ticket by ticket (WAV format, projects, regions, track state,
-- rendering, ...). Add the method name here first; the contract test then fails until
-- both implementations provide it.

local interface = {}

interface.methods = {
  -- api_exists(name) -> boolean
  --   Whether a REAPER API function (including extension APIs such as
  --   "ImGui_GetBuiltinPath" or "CF_GetSWSVersion") is available.
  "api_exists",

  -- show_message(title, text)
  --   Shows a blocking message to the user.
  "show_message",

  -- get_stored_value(section, key) -> string | nil
  -- set_stored_value(section, key, value)
  --   Session-level stored values that persist between REAPER sessions.
  "get_stored_value",
  "set_stored_value",
}

-- Returns the names of interface methods `host` does not implement (empty if complete).
function interface.missing_methods(host)
  local missing = {}
  for _, name in ipairs(interface.methods) do
    if type(host[name]) ~= "function" then
      missing[#missing + 1] = name
    end
  end
  return missing
end

return interface
