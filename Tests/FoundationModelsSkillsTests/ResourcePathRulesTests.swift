import Testing

@testable import FoundationModelsSkills

/// Tests for `ResourcePathRules`, the rules of a resource path that need no
/// file: the hidden-component check.
struct ResourcePathRulesTests {
    // MARK: - The hidden-component check, as a table

    /// Each path that holds a hidden component: a hidden file at the top, a
    /// hidden file in a folder, a hidden folder above a file, and a hidden
    /// folder deep in the path.
    @Test(arguments: [".env", "references/.secret.md", ".git/config", "assets/.cache/icons/logo.png"])
    func aPathWithAHiddenComponentIsHidden(path: String) {
        #expect(ResourcePathRules.hasHiddenComponent(path))
    }

    /// Each path that holds no hidden component, also a path with a full stop
    /// that is not at the start of a component.
    @Test(arguments: ["SKILL.md", "references/rules.md", "scripts/build.sh", "assets/icons/logo.v2.png"])
    func aPathWithNoHiddenComponentIsNotHidden(path: String) {
        #expect(!ResourcePathRules.hasHiddenComponent(path))
    }
}
