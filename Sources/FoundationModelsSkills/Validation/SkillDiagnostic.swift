import Foundation

/// One diagnostic-worthy finding `SkillValidator` raised while applying
/// lenient domain validation to a discovered skill -- never fatal to the
/// surrounding load in isolation; the practical
/// consequence (load anyway, exclude from a surface, hide entirely, or skip)
/// is a property of which rule raised it, not of this type.
public struct SkillDiagnostic: Sendable, Equatable {
    /// How serious a diagnostic is, from least to most consequential.
    ///
    /// `advisory` findings never change how a skill loads (a shadowed id, an
    /// oversized body, unknown top-level keys, a decoder note such as a
    /// mistyped `metadata.*` value). `warning` findings accompany
    /// a rule violation whose skill still loads, possibly with changed
    /// visibility (`name` irregularities, an over-limit `description` or
    /// `compatibility`, a missing `description`, the retired `partial: true`
    /// flag). `skip` means the skill did not load at all (unparseable YAML),
    /// or that it loads and each call of it fails (a body with a wrong template).
    public enum Severity: String, Sendable, Equatable, CaseIterable {
        case advisory
        case warning
        case skip
    }

    /// Where a diagnostic's skill was loaded from -- the discovery layer
    /// that won full-replace precedence, carried
    /// so a diagnostic surface can report provenance even for a skill that
    /// failed to decode at all.
    public struct Provenance: Sendable, Equatable {
        /// The winning root's position in the roots list `SkillDiscovery`
        /// was given, lowest precedence first.
        public var rootIndex: Int
        /// The winning root itself.
        public var root: URL
        /// The marketplace the winning root came from, or `nil` for a local
        /// layer.
        public var marketplace: MarketplaceProvenance?

        /// Creates a `Provenance` by directly assigning every field.
        ///
        /// - Parameters:
        ///   - rootIndex: The winning root's position in the roots list,
        ///     lowest precedence first.
        ///   - root: The winning root itself.
        ///   - marketplace: The marketplace the winning root came from.
        ///     Defaults to `nil`, a local layer.
        public init(rootIndex: Int, root: URL, marketplace: MarketplaceProvenance? = nil) {
            self.rootIndex = rootIndex
            self.root = root
            self.marketplace = marketplace
        }

        /// Creates a `Provenance` from the layer that won a `DiscoveredSkill`
        /// -- its own `rootIndex`/`root`, never one of its shadowed
        /// candidates'.
        ///
        /// - Parameters:
        ///   - discovered: The discovered skill to take provenance from.
        ///   - marketplace: The marketplace the winning root came from.
        ///     Defaults to `nil`, a local layer.
        public init(discovered: DiscoveredSkill, marketplace: MarketplaceProvenance? = nil) {
            self.init(rootIndex: discovered.rootIndex, root: discovered.root, marketplace: marketplace)
        }
    }

    /// What this diagnostic is about.
    public var code: Code
    /// How serious this diagnostic is.
    public var severity: Severity
    /// The canonical id (directory name) of the skill this diagnostic is
    /// about.
    public var skillID: String
    /// Where the skill was loaded from -- the winning layer's provenance.
    public var provenance: Provenance
    /// Human-readable diagnostic text.
    public var message: String

    /// The absolute path of the `SKILL.md` this diagnostic is about: the
    /// winning copy, in the layer of `provenance`.
    public var path: String {
        SkillDiscovery.skillFileURL(in: provenance.root.appendingPathComponent(skillID, isDirectory: true)).path
    }

    /// Creates a `SkillDiagnostic` by directly assigning every field.
    ///
    /// - Parameters:
    ///   - code: What this diagnostic is about.
    ///   - severity: How serious this diagnostic is.
    ///   - skillID: The canonical id (directory name) of the skill this
    ///     diagnostic is about.
    ///   - provenance: Where the skill was loaded from.
    ///   - message: Human-readable diagnostic text.
    public init(code: Code, severity: Severity, skillID: String, provenance: Provenance, message: String) {
        self.code = code
        self.severity = severity
        self.skillID = skillID
        self.provenance = provenance
        self.message = message
    }

    /// Creates a `SkillDiagnostic` that names no code.
    ///
    /// The code is ``Code/decodeNote``: a finding that only its message
    /// describes. This package always gives a code. This initializer stays
    /// for a host that makes a diagnostic with no code.
    ///
    /// - Parameters:
    ///   - severity: How serious this diagnostic is.
    ///   - skillID: The canonical id (directory name) of the skill this
    ///     diagnostic is about.
    ///   - provenance: Where the skill was loaded from.
    ///   - message: Human-readable diagnostic text.
    public init(severity: Severity, skillID: String, provenance: Provenance, message: String) {
        self.init(
            code: .decodeNote, severity: severity, skillID: skillID, provenance: provenance, message: message)
    }
}

extension SkillDiagnostic: CustomStringConvertible {
    /// A single-line rendering: severity, skill id, provenance root, and
    /// message.
    ///
    /// The one consistent format every diagnostic surface (CLI, demo,
    /// host-written logging) renders through, e.g.
    /// `"[warning] deploy (/repo/.skills): description exceeds 1024 characters."`
    public var description: String {
        "[\(severity.rawValue)] \(skillID) (\(provenance.root.path)): \(message)"
    }
}
