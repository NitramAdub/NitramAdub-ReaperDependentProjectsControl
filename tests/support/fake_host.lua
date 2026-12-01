-- In-memory fake of the REAPER host interface (see ReaperControl/host/interface.lua).
-- Tests set up its state, run logic against it, and inspect what happened.

local fake_host = {}

-- options.apis: list of API function names that "exist" (default: all required ones).
function fake_host.new(options)
  options = options or {}

  local apis = {}
  for _, name in ipairs(options.apis or { "ImGui_GetBuiltinPath", "CF_GetSWSVersion" }) do
    apis[name] = true
  end

  local stored = {}

  local host = {
    -- Messages shown to the user, in order: { title = ..., text = ... }.
    messages = {},
  }

  function host.api_exists(name)
    return apis[name] == true
  end

  function host.show_message(title, text)
    host.messages[#host.messages + 1] = { title = title, text = text }
  end

  function host.get_stored_value(section, key)
    return stored[section] and stored[section][key]
  end

  function host.set_stored_value(section, key, value)
    stored[section] = stored[section] or {}
    stored[section][key] = value
  end

  return host
end

return fake_host
