---
assignees:
- claude-code
position_column: done
position_ordinal: ffd180
title: Mark the read operations, and name the worst effect of each other operation
---
## What

Extras 413f458 has `isReadOnly` on an operation. A later Extras puts the first sentence of each operation with no mark into the `op` text of the schema.

- Mark each operation that only reads. The mark is correct only when a call changes nothing that the user, another session or a later call can see. With a doubt, set no mark.
- Forward `isReadOnly` in the wrapper of `PlainTextOperations.swift`.
- The first sentence of each other operation names its worst effect.
- A fact of a read operation, for example that `show skill` with no id gives the list, is in a parameter text.

## Tests

- `OperationMarkCheck.operationsWithNoFirstSentence(in:)` is empty.
- `OperationMarkCheck.readOnlyOperationsWithWriteVerb(in:)` is equal to a list with a reason for each entry.
- A golden of the op string and the first sentence of each operation with no mark.