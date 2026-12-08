-- Drift: Session Settings of song projects that differ from the reference song.
--
-- The drift check is a push from the reference song to every other song project, with all
-- tracks and the master track and no Song Settings, worked out but not done (a dry run):
-- whatever that push would change has drifted. So drift and push always agree on what a
-- Session Setting is and how tracks are matched. Song projects are compared as last saved.
--
-- Fixing drift is that push for the chosen entries only, so it is backed up and can be
-- undone like any other push.

local push = require("ReaperControl.push")

local drift = {}

-- Checks every song project against the reference song. Returns
-- { reference = name, source = project path, checked = number of song projects,
--   entries = { { project, song, track_key, track, setting }, ... } (in song, track and
--   setting order),
--   notes = { message, ... } (drift a push cannot fix: missing tracks, automated FX or
--   sends, unreadable song projects) },
-- or nil and an error message.
function drift.check(host, s, songs_result)
  local reference = push.reference(host, s)
  if not reference then
    return nil, "No reference song is set. Choose it on the Push tab."
  end
  local projects = push.projects(host, s, songs_result)
  local source
  for _, project in ipairs(projects) do
    if project.name == reference then
      source = project.project
    end
  end
  if not source then
    return nil, ("The reference song %s has no song project."):format(reference)
  end
  local tracks, err = push.tracks(host, source)
  if not tracks then
    return nil, err
  end
  local keys = {}
  for i, track in ipairs(tracks) do
    keys[i] = track.key
  end
  local results
  results, err = push.run(host, { session = s, source = source, targets = projects, track_keys = keys, dry_run = true })
  if not results then
    return nil, err
  end

  local report = { reference = reference, source = source, checked = #results, entries = {}, notes = {} }
  for _, r in ipairs(results) do
    if r.error then
      report.notes[#report.notes + 1] = ("%s: not checked. %s"):format(r.name, r.error)
    else
      for _, change in ipairs(r.changes) do
        for _, setting in ipairs(change.settings) do
          report.entries[#report.entries + 1] = {
            project = r.project, song = r.name, track_key = change.key, track = change.track, setting = setting,
          }
        end
      end
      if #r.missing > 0 then
        report.notes[#report.notes + 1] = ("%s has no track for: %s. Extract all songs adds tracks of the session template.")
          :format(r.name, table.concat(r.missing, ", "))
      end
      for _, message in ipairs(r.skipped) do
        report.notes[#report.notes + 1] = ("%s, %s"):format(r.name, message)
      end
    end
  end
  return report
end

-- A short description of a check for the user.
function drift.describe(report)
  if #report.entries == 0 and #report.notes == 0 then
    return ("Consistent: all %d song project(s) have the Session Settings of the reference song %s.")
      :format(report.checked, report.reference)
  end
  if #report.entries == 0 then
    return ("No setting that a push can fix differs from the reference song %s; see the notes.")
      :format(report.reference)
  end
  local songs, seen = 0, {}
  for _, e in ipairs(report.entries) do
    if not seen[e.project] then
      seen[e.project] = true
      songs = songs + 1
    end
  end
  return ("%d setting(s) differ from the reference song %s, in %d of %d song project(s).")
    :format(#report.entries, report.reference, songs, report.checked)
end

-- Fixes the chosen `entries` (from drift.check's report) by pushing the reference song's
-- values of just those settings. Returns push.run's results (backed up, undoable), or nil
-- and an error message.
function drift.fix(host, s, report, entries)
  local settings, targets, keys = {}, {}, {}
  local seen_target, seen_key = {}, {}
  for _, e in ipairs(entries) do
    settings[e.project] = settings[e.project] or {}
    settings[e.project][e.track_key] = settings[e.project][e.track_key] or {}
    settings[e.project][e.track_key][e.setting] = true
    if not seen_target[e.project] then
      seen_target[e.project] = true
      targets[#targets + 1] = { name = e.song, project = e.project }
    end
    if not seen_key[e.track_key] then
      seen_key[e.track_key] = true
      keys[#keys + 1] = e.track_key
    end
  end
  return push.run(host, {
    session = s, source = report.source, targets = targets, track_keys = keys, settings = settings,
  })
end

return drift
