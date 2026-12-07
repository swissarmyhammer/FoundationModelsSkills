---
assignees:
- claude-code
position_column: done
position_ordinal: ffcf80
title: Spaces after the opening fence of a command block do not change its meaning
---
## What

A fenced command block does not run when spaces follow the opening marker "```!", but spaces after the closing fence are permitted. CommonMark removes the spaces and tabs around the info string. Make the opening fence obey that rule.

If the skill specification says something else about the marker, obey it and tell the coordinator the place.

The change has an effect on when a command runs. Name it in the commit message.

## Tests

- A block with spaces, and one with a tab, after the opening marker runs. The test fails before the change.
- A block with another info string, for example "```!bash", behaves as before.