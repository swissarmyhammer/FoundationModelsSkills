---
assignees:
- claude-code
position_column: done
position_ordinal: ffbc80
title: Give the description of a marketplace from its MARKETPLACE.md in the GraphQL Marketplace type
---
From the TestudoApp coordinator (brief: swissarmyhammer/.briefs/marketplace-description/foundationmodels-skills.md).

FoundationModelsExtras copies the MARKETPLACE.md of the marketplace tree (root, or root of the `path` subfolder) to the snapshot root. The foundationmodelsextras-e7 session does that change.

In this package:
- [ ] SkillsRegistry gives the layer root of each marketplace id from its current plan: `marketplaceRoot(id:)`.
- [ ] Read `<layer root>/MARKETPLACE.md`. Parse the front matter as SKILL.md is parsed. Keep `description`.
- [ ] Add `description: String!` to the GraphQL type `Marketplace`. It is "" when there is no file or no description.
- [ ] Tests: a fixture layer root with MARKETPLACE.md gives its description; a layer root with no file gives "".
- [ ] Docs and the schema fixture.
- [ ] swift test, push, send the hash to the TestudoApp coordinator.