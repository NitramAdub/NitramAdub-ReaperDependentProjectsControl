-- The real host: a thin wrapper over the REAPER API. No logic lives here.
-- This is not unit-tested; it is checked by a manual run in REAPER.

local reaper_host = {}

local EXT_STATE_PREFIX = "ReaperControl."

-- `api` is REAPER's `reaper` table. It is passed in rather than read from the
-- global so the module can be loaded outside REAPER (the contract test does that).
function reaper_host.new(api)
  local host = {}

  function host.api_exists(name)
    return api.APIExists(name)
  end

  function host.show_message(title, text)
    api.ShowMessageBox(text, title, 0)
  end

  function host.get_stored_value(section, key)
    local full_section = EXT_STATE_PREFIX .. section
    if not api.HasExtState(full_section, key) then
      return nil
    end
    return api.GetExtState(full_section, key)
  end

  function host.set_stored_value(section, key, value)
    api.SetExtState(EXT_STATE_PREFIX .. section, key, value, true)
  end

  return host
end

return reaper_host
