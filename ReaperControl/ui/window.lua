-- The ReaImGui window with one tab per workflow step. It holds no logic of its own:
-- tabs only display state and call into logic modules.
--
-- Besides the host, this is the only module that touches REAPER (ReaImGui and
-- reaper.defer). It is not unit-tested.

local window = {}

window.TITLE = "ReaperControl"

window.TABS = { "Session", "Channel List", "Songs", "Push", "Render" }

local function draw_tab(ImGui, ctx, name)
  ImGui.TextDisabled(ctx, name .. ": nothing here yet.")
end

-- Opens the window and keeps it running via reaper.defer until it is closed.
function window.run()
  package.path = reaper.ImGui_GetBuiltinPath() .. "/?.lua;" .. package.path
  local ImGui = require("imgui")("0.9")

  local ctx = ImGui.CreateContext(window.TITLE)

  local function frame()
    ImGui.SetNextWindowSize(ctx, 720, 480, ImGui.Cond_FirstUseEver)
    local visible, open = ImGui.Begin(ctx, window.TITLE, true)
    if visible then
      if ImGui.BeginTabBar(ctx, "steps") then
        for _, name in ipairs(window.TABS) do
          if ImGui.BeginTabItem(ctx, name) then
            draw_tab(ImGui, ctx, name)
            ImGui.EndTabItem(ctx)
          end
        end
        ImGui.EndTabBar(ctx)
      end
      ImGui.End(ctx)
    end
    if open then
      reaper.defer(frame)
    end
  end

  reaper.defer(frame)
end

return window
