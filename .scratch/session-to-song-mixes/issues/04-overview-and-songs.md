# 04: Overview project and songs

**What to build:** The tool creates the overview project, with the chunks placed back to back as the session recording, playing seamlessly across chunk boundaries (ADR-0002). I mark songs as regions by hand. The Songs tab reads the regions as songs, uses each region's name as the song name, numbers songs by position, and reports overlapping or unnamed regions.

**Blocked by:** 02

**Status:** ready-for-agent

- [ ] The overview project places every chunk at its offset with no gaps or overlaps
- [ ] Playback across a chunk boundary is seamless (checked manually in REAPER with the real session)
- [ ] Regions are listed as songs, numbered by position, named after the region
- [ ] Overlapping regions and regions without a name produce a clear error
- [ ] Re-opening the Songs tab picks up regions changed in the overview project
