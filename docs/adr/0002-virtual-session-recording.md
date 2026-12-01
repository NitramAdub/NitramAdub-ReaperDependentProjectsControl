# The session recording is virtual, never a joined file

The chunks from the X-LIVE card are never joined into one continuous WAV. Instead they are placed back to back on the timeline of the overview project, and channel files are rendered from there for each song's region. A joined file would duplicate many gigabytes of audio (32 inputs at 32-bit fill a 4 GB chunk roughly every 12 minutes) just to be cut up again. Chunks are gapless, so a song that crosses a chunk boundary still comes out seamless, and the original chunks stay untouched as the only source.
