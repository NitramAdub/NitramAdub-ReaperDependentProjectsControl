# Lua ReaScripts with ReaImGui instead of a native C++ extension

ReaperControl is built as Lua ReaScripts with a ReaImGui window and distributed through ReaPack, not as a native C++ REAPER extension. A native extension would have to be compiled for each platform and REAPER version and is much more work to build. The heavy audio work (joining chunks, cutting songs, writing channel files, rendering) is done by REAPER's own engine through the overview project and its renderer, not by our code, so the speed of Lua doesn't matter.
