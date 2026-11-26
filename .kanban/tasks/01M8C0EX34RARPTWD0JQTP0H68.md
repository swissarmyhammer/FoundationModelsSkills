---
assignees:
- claude-code
position_column: done
position_ordinal: '80'
title: 'Skills endpoint: Skill.path gives the absolute path of the SKILL.md'
---
## Problem

TestudoApp card ^gnk3rh8: the user inspects a skill, and the inspector shows the file with Reveal in Finder. The `Skill` type of the `skills` endpoint gives `source` and `marketplace`, but no path of the file.

## Work

- Add `path: String!` to `Skill` (SkillsGraphSkill): the absolute path of the winning SKILL.md, for each layer (defaults, user, project, marketplace).
- Update the golden schema file.
- Tests first: one skill in each layer gives its path; a skill in two layers gives the path of the winning layer.
- Then update the Skills pin in FoundationModelsACPAgent.