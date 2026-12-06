import FoundationModelsExtras

/// The content of one skill that loads, as `SkillsRegistry.skillContents()`
/// gives it: what a host sees of the skill, and the `SKILL.md` it comes from.
///
/// Two values are equal when the skill did not change between two catalog
/// generations. The `changes` subscription of the `skills` endpoint compares
/// them, thus an edit of any part of the `SKILL.md` — a frontmatter key that
/// no record shows, the body, or the `enabled` key — changes the skill. A
/// change of only the diagnostics, for example a new copy in a lower layer,
/// changes the skill too, because `Skill.diagnostics` then gives another
/// value.
struct SkillContent: Sendable, Equatable {
    /// The record of the skill, the skills that are off included.
    let record: SkillRecord

    /// The parsed frontmatter of the winning `SKILL.md`.
    ///
    /// Read by the synthesized `Equatable` conformance; periphery sees no caller.
    // periphery:ignore
    let frontmatter: SkillFrontmatter

    /// The body of the winning `SKILL.md`, not rendered.
    ///
    /// Read by the synthesized `Equatable` conformance; periphery sees no caller.
    // periphery:ignore
    let body: String

    /// The absolute path of the winning `SKILL.md`.
    let path: String

    /// The absolute path of the root folder of the layer that gives the
    /// winning `SKILL.md`.
    let layerRoot: String

    /// The diagnostics of the skill, from the same catalog generation, in the
    /// shape that the endpoint gives. That shape holds no layer index, thus a
    /// new layer that does not touch the skill does not change it.
    let diagnostics: [CatalogDiagnostic]
}
