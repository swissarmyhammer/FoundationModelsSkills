---
assignees:
- claude-code
position_column: done
position_ordinal: ffcd80
title: One text for each parameter that has one meaning in the skills tool
---
## What

A fused tool gives the model only the text of the first operation for a parameter whose text differs between operations. `tool.parameterTextDifferences` of Extras (cbc4509) gives these parameters. The `skills` tool has 3 of 15, and `id` has 10 different texts.

Where one sentence is true for each operation with no loss of meaning, use one text from one constant in each operation. Keep different texts only where the meaning differs. Never use a text that is false for one operation.

## Tests

- A golden of the remaining entries of `parameterTextDifferences`, each with a reason of one line.

## Report

The count before and after, and the commit id, to the coordinator.