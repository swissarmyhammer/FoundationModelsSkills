---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m96t5fjkrfkfk4rk94xccm6c
  text: |-
    Design point, sent to the coordinator. No code before the answer.

    - The folder is an optional value of the session on `MountSite` of Extras, and a tool reads it from `ToolContext.current`, the same as `modelTextBudget`. An argument of `SkillsTool.make` is not sufficient, because a child run gets a copy of the tool of its parent.
    - The host selects the folder and removes it. This package makes the folder (0700) and the file (0600).
    - With no folder of the host, the shared tool context owns one folder in the temporary folder of the user, and deletes it when the context is released. After a crash the folder stays.

    Open: the decision, the name of the value, and who does the parts of Extras and Router.
  timestamp: 2026-12-06T23:14:00.915422+00:00
- actor: claude-code
  id: 01m96v1gsyejv8kcp6q4dgef6x
  text: |-
    ### implement — changed
    - The output files go to `ToolContext.toolOutputFolder`, and the host removes that folder. With no folder of the host, the tool context owns a temporary folder, and its release deletes the folder. After a crash that folder stays; `docs/security.md` says so.
    - `ToolOutputFile.newPath` of Extras makes the folder (0700), and `ProcessRunner` makes the file (0600).
    - A run with no cut, a run that cannot start and a cancel leave no file.
    - evidence: `swift test`, 960 tests passed with Extras 842c5b4. Commits 3c26912, f11fda4 and the commit of this comment.
    - review: not done yet.
  timestamp: 2026-12-06T23:29:19.678683+00:00
position_column: done
position_ordinal: ffc980
title: The host owns the folder of the full output of `run script`
---
## Context

When the output of `run script` does not fit in the context of the model, the result names a temporary file with the full output (c0176b8). The file stays on the disk, and nothing deletes it. The output of a script can have secrets, and files with no owner grow with no end.

Order of the coordinator (2026-12-06): do this before ^tjbe5cx, and send the design point of the host argument to the coordinator before the code, because ACPAgent must give the folder.

## What

- The file has the mode 0600, and its folder has the mode 0700.
- The folder comes from the host: a place that belongs to the session, thus the host removes it when the session ends. With no folder of the host, the default is a folder in the temporary folder of the user.
- The documents say who removes the file in each case.
- No removal by age or by count with a number that has no source.

## Tests

- The modes of the file and of the folder, with a folder of the host and with the default.
- A cut result names a file in the folder of the host.
- A result with no cut, an error and a cancel leave no file.