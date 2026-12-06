# ReaperControl

A REAPER extension (Lua ReaScripts + ReaImGui) that turns a multi-channel live recording from a Behringer X32/M32 X-LIVE card into one REAPER project per song and keeps those song mixes consistent. See `.scratch/session-to-song-mixes/spec.md`, `GLOSSARY.md` and `docs/adr/`.

## Install in REAPER

ReaperControl needs two REAPER extensions, both installed through [ReaPack](https://reapack.com):

- **ReaImGui** 0.9 or newer (in the *ReaTeam Extensions* repository, which ReaPack includes by default)
- **SWS/S&M** (www.sws-extension.org)

If either is missing, ReaperControl shows a message naming what to install instead of opening its window.

### Through ReaPack

1. *Extensions > ReaPack > Import repositories...* and paste `https://raw.githubusercontent.com/NitramAdub/ReaperDependentProjectsControl/main/index.xml`.
2. *Extensions > ReaPack > Browse packages*, find **ReaperControl**, install it.
3. Run *Script: ReaperControl.lua* from the Actions list.

### By hand (development)

*Actions > Show action list > New action > Load ReaScript...* and pick `ReaperControl.lua` from this folder. REAPER runs it in place, so edits apply the next time you run it.

## Session folder

Pick the session folder in the Session tab (type/paste the path, or *Browse...* and pick any chunk). The chunks copied from the X-LIVE card must be in its `Recording/` subfolder, which ReaperControl only ever reads:

```
<session>/
  Recording/        00000001.WAV, 00000002.WAV, ... (never modified)
  Overview.rpp      overview project
  ChannelList.txt   channel list
  ReferenceSong.txt name of the reference song
  Songs/            song projects
  Renders/          rendered songs
```

## Usage

1. **Session** tab: pick the session folder and press *Load*.
2. **Channel List** tab: name the channels and assign their inputs (*Add mono*, *Add stereo*, or *Copy from earlier session...*), then save.
3. **Songs** tab: *Create overview project*, mark each song as a region in it, then press *Refresh songs*.
4. Make one song project (*Create song project*), mix it, and *Save session template*.
5. *Extract all songs* creates the missing song projects from the session template and updates the existing ones. *Open all song projects* opens every song in its own tab; the *Open* button in a song's row (or a double-click on the row) opens just that one.
6. **Push** tab: choose the reference song, then push its pan, polarity, track names, colours, layout, sends and routing, bus FX and master FX to the other song projects (close their tabs first). Volume, mute, channel track FX and automation are never changed.

After you change regions in the overview project (move a boundary, add or rename a song), press *Refresh songs* before *Extract all songs*. Extract all songs works on the song list shown in the Songs tab, and that list is read again only when you press Refresh songs or switch to the Songs tab from another tab. After you add a channel to the channel list, *Extract all songs* appends its track to every song project. To add a track to every song (for example a new bus), add it in the reference song, *Save session template* from it, then *Extract all songs*: each song project that lacks the track gets a copy at its place in the track order and folders, with the template's settings and FX but without sends or automation; then push to add the sends. A track you deleted in one song comes back this way too. Re-running extraction never changes a mix.

## Code layout

| Path | What it is |
| --- | --- |
| `ReaperControl.lua` | Entry script: checks dependencies, opens the window. Carries the ReaPack header. |
| `ReaperControl/host/interface.lua` | The REAPER host interface: the list of methods logic may call. |
| `ReaperControl/host/reaper_host.lua` | Real host, a thin wrapper over the REAPER API. |
| `ReaperControl/ui/window.lua` | The ReaImGui window with the tabs Session, Channel List, Songs, Push, Render. |
| `ReaperControl/ui/*_tab.lua` | One module per tab; display only. |
| `ReaperControl/*.lua` | Logic modules (`session`, `wav`, `path`, `format`, ...). They receive a host and never touch `reaper` directly. |
| `tests/support/fake_host.lua` | In-memory fake host for tests (in-memory folders; can serve real fixture files read-only). |
| `tests/support/wav_bytes.lua` | Builds synthetic WAV files for tests. |
| `tests/*_spec.lua` | busted tests. |
| `index.xml` | ReaPack repository index. |

Only the host and the UI call REAPER. When a logic module needs something new from REAPER, add the method name to `interface.lua`; the contract test fails until both `reaper_host.lua` and `fake_host.lua` implement it.

## Running the tests

The tests run outside REAPER with [busted](https://lunarmodules.github.io/busted/) on Lua 5.4 (the version REAPER embeds).

```sh
luarocks install busted
busted            # from the repo root; config is in .busted
```

On Windows without Lua installed, one way to get both into a local, gitignored folder (needs Python and a C compiler, e.g. Visual Studio's C++ tools):

```sh
pip install hererocks
hererocks .tools/lua -l 5.4 -r latest
.tools/lua/bin/luarocks install busted
.tools/lua/bin/busted
```

## Releasing through ReaPack

1. Bump `@version` in `ReaperControl.lua` and the `<version name>` in `index.xml`; list any new files in both.
2. Push to `main` on https://github.com/NitramAdub/ReaperDependentProjectsControl; ReaPack reads `index.xml` and the files from there.
3. Once it is on Git, [`reapack-index`](https://github.com/cfillion/reapack-index) can regenerate `index.xml` from the script headers.
