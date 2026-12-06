# ReaperControl

Turns a multi-channel live recording from a Behringer X32/M32 mixer into one REAPER project per song, and keeps those song mixes consistent with each other.

## Recording

**Session**:
One live performance recorded in full on the mixer, from which all its songs come.
_Avoid_: Gig, show, recording

**Chunk**:
One of the multi-channel WAV files the mixer writes for a session, split only because of the mixer's file size limit.
_Avoid_: Part, segment, take

**Session Recording**:
The continuous multi-channel audio of the whole session, obtained by joining its chunks in order; a virtual timeline, never a file of its own.
_Avoid_: Merged file, full file

**Input**:
One mono signal recorded by the mixer, i.e. one channel of the chunks' WAV data.
_Avoid_: Mixer channel, source

**Mixer Marker**:
A point in time marked on the mixer during the session, used as a suggestion for where a song starts.
_Avoid_: Cue, bookmark

## Songs

**Channel**:
One entry of the channel list: either a single input (mono) or a pair of inputs (stereo), which becomes exactly one track.
_Avoid_: Input, track

**Channel List**:
The per-session definition of which channels exist, their names, their inputs and their order.
_Avoid_: Patch list, track list, input list

**Overview Project**:
The REAPER project holding the whole session recording, in which the songs are marked as regions.
_Avoid_: Master project, session project

**Song**:
One piece of music within a session, occupying a contiguous time range of the session recording.
_Avoid_: Track, title, cut

**Channel File**:
A WAV file holding one channel's audio for one song, mono or stereo as the channel is.
_Avoid_: Stem, single, split file

**Song Project**:
The REAPER project for one song, with one track per channel in channel list order.
_Avoid_: Mix, project file

**Session Template**:
A song project without audio that holds the session's track structure (channel tracks, bus tracks, folders, order) and settings, from which all song projects of a session are created.
_Avoid_: Project template, track template

**Track**:
A track in a song project, holding the channel file of exactly one channel.
_Avoid_: Channel (a channel is the channel list side)

**Bus Track**:
A track in a song project that does not hold a channel file, such as a bus, folder or effect return, present identically in every song project.
_Avoid_: Aux, group track, helper track

**Push**:
Copying chosen track settings from one song project to other song projects of the same session.
_Avoid_: Sync, copy, propagate

**Session Settings**:
The settings that are identical in every song project of a session because they define the shared sound of the performance: pan, polarity, sends and routing including send levels, track name, colour and layout (theme layouts and track height), bus track FX and master track FX. Every push copies them.
_Avoid_: Global settings, fixed settings

**Song Settings**:
The settings that may differ between song projects and are pushed only when chosen: track volume and the FX of tracks that hold a channel.
_Avoid_: Local settings, optional settings

**Drift**:
A session setting in a song project that differs from the reference song.
_Avoid_: Mismatch, deviation, inconsistency

**Reference Song**:
The song mixed first, whose track settings are usually pushed to the other song projects.
_Avoid_: Template song, master song
