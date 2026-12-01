# 01: Skeleton: window, host interface and test setup

**What to build:** An installable ReaperControl script that opens one ReaImGui window with the five tabs Session, Channel List, Songs, Push and Render, all still empty. If ReaImGui or SWS is missing, it shows a clear message naming what to install. Behind it sit the REAPER host interface (the only place that calls the REAPER API), an in-memory fake host, and a busted test setup that runs outside REAPER. It can be installed through ReaPack. See ADR-0001 and the spec's Implementation and Testing sections.

**Blocked by:** None (can start immediately)

**Status:** done

- [x] Running the script in REAPER opens the window with the five tabs
- [x] A missing ReaImGui or SWS produces a clear message instead of an error
- [x] The host interface exists with a real implementation (REAPER API) and a fake implementation (in memory); logic modules depend only on the interface
- [x] One example test runs with busted against the fake host and passes
- [x] The tool is installable through a ReaPack repository index
- [x] A short README explains installing and running the tests

## Comments

**2026-12-01 (agent):** Skeleton code written: `ReaperControl.lua` (entry, ReaPack header), `ReaperControl/host/{interface,reaper_host}.lua`, `ReaperControl/dependencies.lua`, `ReaperControl/ui/window.lua`, `tests/support/fake_host.lua`, `tests/{dependencies,host_contract}_spec.lua`, `.busted`, `index.xml`, `README.md`.
Tests: busted (local `.tools/lua`) runs 7 tests, all pass.
Still open:
- Not yet run in REAPER: ReaImGui and SWS are not installed there yet.
- `index.xml` points at `main` of github.com/NitramAdub/ReaperDependentProjectsControl; pushed, so it should install through ReaPack now (not yet tried).

**2026-12-01 (user):** Ran ReaperControl.lua in REAPER; the window opens with the five tabs. Ticket done.
