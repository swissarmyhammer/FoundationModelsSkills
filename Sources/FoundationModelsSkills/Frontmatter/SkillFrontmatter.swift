import FoundationModelsExtras
import FoundationModelsMetadataRegistry

/// A YAML scalar/collection value, used for `SkillFrontmatter.metadata`'s
/// arbitrary-typed values and for `arguments:`'s dual spelling (a
/// space-separated string or a YAML list) -- this package's own YAML-value
/// tree. This package decodes the YAML, with Yams. The
/// `FrontmatterDocumentStack` of Extras only does the textual
/// frontmatter/body split.
///
/// `indirect` because `.array`/`.dictionary` recursively contain
/// `FrontmatterValue` -- an ordinary (non-indirect) enum cannot store itself.
public indirect enum FrontmatterValue: Sendable, Equatable, Decodable {
    /// A YAML string scalar.
    case string(String)
    /// A YAML integer scalar.
    case int(Int)
    /// A YAML floating-point scalar.
    case double(Double)
    /// A YAML boolean scalar.
    case bool(Bool)
    /// A YAML sequence.
    case array([FrontmatterValue])
    /// A YAML mapping, keyed by string.
    case dictionary([String: FrontmatterValue])
    /// YAML's explicit or implicit null (`~`, `null`, or an empty scalar).
    case null

    /// Decodes a value of unknown shape by trying each case in turn --
    /// `Bool` before `Int`/`Double` so a boolean scalar is never
    /// misclassified as a number, and scalars before collections.
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([FrontmatterValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: FrontmatterValue].self) {
            self = .dictionary(value)
        } else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Could not decode FrontmatterValue: unrecognized YAML shape."))
        }
    }
}

extension FrontmatterValue {
    /// This value as a `Bool`, or `nil` if it is not `.bool`.
    var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    /// This value as a `String`, or `nil` if it is not `.string`.
    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    /// The space-separated tokens of this value: `.string` splits on
    /// whitespace; `.array` takes each `.string` element verbatim (order
    /// preserved, non-string elements skipped); anything else tokenizes to
    /// empty. Used by `arguments:`, which accepts both a space-separated
    /// string and a YAML list. `allowed-tools:` does **not**
    /// use this helper -- the spec keeps it a space-separated string only, so `allowedToolsRaw`
    /// decodes as a plain `String` and
    /// `allowedTools` tokenizes it directly rather than through
    /// `FrontmatterValue`.
    var spaceSeparatedOrListTokens: [String] {
        switch self {
        case .string(let raw):
            return raw.split(whereSeparator: \.isWhitespace).map(String.init)
        case .array(let items):
            return items.compactMap(\.stringValue)
        default:
            return []
        }
    }
}

/// Decoded frontmatter for one skill -- every agentskills.io spec field plus
/// every one of this package's Claude-compatible extension fields.
///
/// **Spec fields** (`name`, `description`, `license`, `compatibility`,
/// `allowed-tools`, `metadata`) live only at the top level, per the spec.
///
/// **Extension fields** (`preload`, `user-invocable`,
/// `disable-model-invocation`, `arguments`, `argument-hint`, and the retired
/// `partial`) are accepted **both** top-level (this package's canonical
/// spelling, #5) **and** under `metadata.*` (the spec's designated home for
/// client-defined properties, generalizing #5 into #27) -- when both are
/// present for the same field, the top-level value wins and a note is
/// recorded in `notes` (surfaced by `FrontmatterDecoder` as part of a
/// `DecodedSkill`).
///
/// Unknown top-level keys are collected into `unknownTopLevelKeys`, never
/// fatal -- lenient validation loads the skill anyway.
///
/// This type only decodes; it enforces none of the spec's own rules (required
/// `description`, `name == directoryName`, etc.) -- that is the downstream
/// validator's job, per this task's own scope note.
public struct SkillFrontmatter: Sendable, Equatable {
    // MARK: - Spec fields (top-level only)

    /// The frontmatter `name:` -- compared against the directory name by the
    /// validator; never the canonical id itself.
    public var name: String?
    /// The frontmatter `description:` -- required by the spec; its
    /// presence/length rules are enforced downstream.
    public var description: String?
    /// The frontmatter `license:` -- free text, data only.
    public var license: String?
    /// The frontmatter `compatibility:` -- free text, data only.
    public var compatibility: String?
    /// The raw, untokenized `allowed-tools:` value, exactly as authored.
    public var allowedToolsRaw: String?
    /// The `metadata:` mapping, keyed by string, values of arbitrary YAML
    /// shape -- both the spec's own client-defined-property bag and this
    /// package's fallback home for extension fields. Empty (never `nil`)
    /// when the key is absent.
    public var metadata: [String: FrontmatterValue]

    // MARK: - Extension fields (top-level canonical, resolved against metadata.*)

    /// `preload:` -- resolved: top-level wins over `metadata.preload` when
    /// both are present (a note is recorded in `notes`).
    public var preload: Bool?
    /// `user-invocable:` -- resolved the same way as `preload`.
    public var userInvocable: Bool?
    /// `disable-model-invocation:` -- resolved the same way as `preload`.
    public var disableModelInvocation: Bool?
    /// The resolved, untokenized `arguments:` value (string or YAML list) --
    /// resolved the same way as `preload`. Use `arguments` for the tokenized
    /// list.
    public var argumentsRaw: FrontmatterValue?
    /// `argument-hint:` -- resolved the same way as `preload`.
    public var argumentHint: String?
    /// The retired `partial:` flag -- resolved the
    /// same way as `preload`; still decoded (never fatal) so a diagnostic can
    /// be raised downstream.
    public var partial: Bool?

    // MARK: - The frontmatter as it is

    /// Each top-level key of the file with its value, as the author wrote it.
    ///
    /// The search reads it (`SkillMetadata.searchMetadata`). Only the decoder
    /// fills it; the direct initializer leaves it empty.
    public internal(set) var values: [String: FrontmatterValue] = [:]

    // MARK: - Diagnostics

    /// Top-level keys this decoder does not recognize, sorted for
    /// determinism -- collected, never fatal.
    public var unknownTopLevelKeys: [String]
    /// Diagnostic-worthy notes accumulated while decoding this frontmatter,
    /// of two kinds: a `metadata.*` extension value present with the wrong
    /// type (ignored -- `noteMetadataTypeMismatch`; the top-level
    /// `arguments:` shape check records the same kind), and a field present
    /// both top-level and under `metadata.*` (top-level wins --
    /// `resolvedExtensionField`). `FrontmatterDecoder` folds these into a
    /// `DecodedSkill`'s own `notes` (which may add a quoting-fallback-retry
    /// note of its own), and `SkillValidator` surfaces each one as an
    /// `.advisory` diagnostic.
    public var notes: [String]

    /// The tokenized `allowed-tools:` value -- whitespace-separated, empty
    /// when `allowedToolsRaw` is `nil`.
    public var allowedTools: [String] {
        (allowedToolsRaw ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// The tokenized `arguments:` value -- accepts both the space-separated
    /// string and YAML-list spellings, empty when
    /// `argumentsRaw` is `nil`.
    public var arguments: [String] {
        argumentsRaw?.spaceSeparatedOrListTokens ?? []
    }

    /// Creates a `SkillFrontmatter` by directly assigning every field --
    /// primarily for tests and callers building a frontmatter value by hand
    /// (e.g. `FrontmatterDecoder`'s no-frontmatter-block default). Every
    /// parameter defaults to its "absent" value (`nil`, `[:]`, or `[]`), so
    /// callers only need to specify the fields they care about.
    ///
    /// This initializer does **not** perform the top-level/`metadata.*`
    /// conflict resolution that `init(from:)` does when decoding YAML --
    /// each extension-field parameter (`preload`, `userInvocable`,
    /// `disableModelInvocation`, `argumentsRaw`, `argumentHint`, `partial`)
    /// is stored exactly as given, with no reconciliation against
    /// `metadata`.
    public init(
        name: String? = nil,
        description: String? = nil,
        license: String? = nil,
        compatibility: String? = nil,
        allowedToolsRaw: String? = nil,
        metadata: [String: FrontmatterValue] = [:],
        preload: Bool? = nil,
        userInvocable: Bool? = nil,
        disableModelInvocation: Bool? = nil,
        argumentsRaw: FrontmatterValue? = nil,
        argumentHint: String? = nil,
        partial: Bool? = nil,
        unknownTopLevelKeys: [String] = [],
        notes: [String] = []
    ) {
        self.name = name
        self.description = description
        self.license = license
        self.compatibility = compatibility
        self.allowedToolsRaw = allowedToolsRaw
        self.metadata = metadata
        self.preload = preload
        self.userInvocable = userInvocable
        self.disableModelInvocation = disableModelInvocation
        self.argumentsRaw = argumentsRaw
        self.argumentHint = argumentHint
        self.partial = partial
        self.unknownTopLevelKeys = unknownTopLevelKeys
        self.notes = notes
    }
}

extension SkillFrontmatter: Decodable {
    /// A `CodingKey` accepting any string -- lets `init(from:)` both look up
    /// known field spellings by name and enumerate every key actually
    /// present, for `unknownTopLevelKeys`.
    private struct AnyCodingKey: CodingKey {
        let stringValue: String
        let intValue: Int? = nil
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    /// The spec fields, decoded only at the top level -- the
    /// single source of truth `knownTopLevelKeys` builds from, so the two
    /// never drift.
    private static let specFieldKeys: Set<String> = [
        "name", "description", "license", "compatibility", "allowed-tools", "metadata",
    ]

    /// Every top-level key this decoder recognizes -- spec fields plus
    /// extension-field spellings. Anything else lands in
    /// `unknownTopLevelKeys`.
    ///
    /// The `enabled` key is known too. Extras reads it, and this decoder
    /// does not: the registry leaves a skill that is off out of the catalog.
    /// The keys that have one meaning in each search are known for the same
    /// reason: the metadata registry reads them.
    private static let knownTopLevelKeys: Set<String> =
        Self.specFieldKeys.union(ExtensionKey.allCases.map(\.rawValue)).union([
            FrontmatterEnablement.key, SearchMetadata.Key.tags, SearchMetadata.Key.created, SearchMetadata.Key.updated,
        ])

    /// Extension-field spellings, shared between top-level lookup and
    /// `metadata.*` lookup so the two stay in lockstep.
    ///
    /// `CaseIterable` so `knownTopLevelKeys` can derive its extension-field
    /// half from this single source rather than a second hand-maintained
    /// literal list.
    private enum ExtensionKey: String, CaseIterable {
        case preload
        case userInvocable = "user-invocable"
        case disableModelInvocation = "disable-model-invocation"
        case arguments
        case argumentHint = "argument-hint"
        case partial
    }

    /// Resolves one extension field between its top-level value and its
    /// `metadata.*` value: top-level wins on conflict, recording a note; only
    /// `metadata.*` present -> its value; neither -> `nil`.
    private static func resolvedExtensionField<T>(
        _ key: ExtensionKey, topLevel: T?, metadataValue: T?, notes: inout [String]
    ) -> T? {
        guard let topLevel else { return metadataValue }
        if metadataValue != nil {
            notes.append(
                "'\(key.rawValue)' is set both top-level and under metadata.\(key.rawValue); "
                    + "using the top-level value.")
        }
        return topLevel
    }

    /// Whether `value` is YAML's explicit or implicit null (`~`, `null`, or
    /// an empty scalar) -- a mistyped-value note would be noise for a null,
    /// which reads as "absent", not "present with the wrong type".
    private static func isNull(_ value: FrontmatterValue) -> Bool {
        if case .null = value { return true }
        return false
    }

    /// The type name reported in a mistyped-value note for every boolean
    /// extension field (`preload`, `user-invocable`,
    /// `disable-model-invocation`, `partial`) -- shared so the four call
    /// sites in `init(from:)` stay in lockstep.
    private static let booleanExtensionFieldTypeDescription = "a boolean"

    /// Whether `value` is one of the two shapes `arguments:` accepts: a
    /// space-separated string or a YAML list.
    private static func isStringOrArray(_ value: FrontmatterValue) -> Bool {
        switch value {
        case .string, .array: return true
        default: return false
        }
    }

    /// Appends an advisory note when `metadata.<key>` is present with a
    /// value that failed to coerce to `key`'s expected extension-field type
    /// -- independent of whether a top-level value also exists for the same
    /// field (that conflict, when both coerce cleanly, is
    /// `resolvedExtensionField`'s own concern), so a mistyped-but-otherwise-
    /// unused `metadata.*` entry is never silently dropped without a trace.
    ///
    /// - Parameters:
    ///   - key: The extension field being checked.
    ///   - expectedType: The type name to report in the note (e.g. "a
    ///     boolean").
    ///   - coercedValue: The already-attempted coercion of
    ///     `metadata[key.rawValue]` -- `nil` when absent, null, or the wrong
    ///     type.
    ///   - metadata: The full `metadata:` mapping, to distinguish "absent"
    ///     from "present but wrong type".
    ///   - notes: Accumulates the note, if any.
    private static func noteMetadataTypeMismatch<T>(
        _ key: ExtensionKey, expectedType: String, coercedValue: T?,
        metadata: [String: FrontmatterValue], notes: inout [String]
    ) {
        guard coercedValue == nil, let rawValue = metadata[key.rawValue], !isNull(rawValue) else {
            return
        }
        notes.append("metadata.\(key.rawValue) is present but is not \(expectedType); ignoring.")
    }

    /// Appends an advisory note and drops `topLevel` when it's present but
    /// not a string or list of strings.
    ///
    /// Every other extension field's top-level spelling decodes straight to
    /// its exact Swift type (`Bool`/`String`), so a mistyped top-level value
    /// already fails the decode outright and never reaches `init(from:)` at
    /// all. `arguments:` is the one exception -- its top-level decode target
    /// is `FrontmatterValue` itself (to accept both the string and list
    /// spellings), which decodes *any* YAML shape successfully, so a
    /// mistyped `arguments: 42` needs this explicit check to be diagnosed
    /// and dropped the same way a mistyped `metadata.arguments` already is.
    ///
    /// - Parameters:
    ///   - topLevel: The already-decoded top-level `arguments:` value.
    ///   - notes: Accumulates the note, if any.
    /// - Returns: `topLevel` unchanged when valid or absent; `nil` when
    ///   present but the wrong shape.
    private static func validatedTopLevelArguments(
        _ topLevel: FrontmatterValue?, notes: inout [String]
    ) -> FrontmatterValue? {
        guard let topLevel, !Self.isStringOrArray(topLevel) else { return topLevel }
        guard !Self.isNull(topLevel) else { return nil }
        notes.append("'arguments' is present but is not a string or list of strings; ignoring.")
        return nil
    }

    /// Resolves one extension field end-to-end: coerces `metadata[key]` via
    /// `coerce`, records a mistyped-value note when it's present but fails
    /// to coerce (`noteMetadataTypeMismatch`), then reconciles the coerced
    /// metadata value against `topLevel` (`resolvedExtensionField`) --
    /// combining all three steps so every extension field's `init(from:)`
    /// call site is one line rather than a near-duplicate three-statement
    /// block per field.
    ///
    /// Passing the *coerced* value (not the raw `FrontmatterValue`) into
    /// `resolvedExtensionField` matters: a mistyped `metadata.<key>` must
    /// actually be ignored, not merely diagnosed while still flowing
    /// through as the field's resolved value.
    ///
    /// - Parameters:
    ///   - key: The extension field being resolved.
    ///   - topLevel: The field's already-decoded top-level value.
    ///   - coerce: Converts a raw `metadata[key]` value to `T`, or `nil` if
    ///     it's the wrong shape.
    ///   - expectedType: The type name reported in a mistyped-value note.
    ///   - metadata: The full `metadata:` mapping.
    ///   - notes: Accumulates any conflict or mistyped-value note.
    /// - Returns: The resolved value, per `resolvedExtensionField`'s own
    ///   top-level-wins contract.
    private static func resolveExtensionField<T>(
        _ key: ExtensionKey, topLevel: T?, coerce: (FrontmatterValue) -> T?, expectedType: String,
        metadata: [String: FrontmatterValue], notes: inout [String]
    ) -> T? {
        let metadataValue = metadata[key.rawValue].flatMap(coerce)
        noteMetadataTypeMismatch(
            key, expectedType: expectedType, coercedValue: metadataValue, metadata: metadata, notes: &notes)
        return resolvedExtensionField(key, topLevel: topLevel, metadataValue: metadataValue, notes: &notes)
    }

    /// Decodes `SkillFrontmatter` from a YAML mapping (via Yams' `Decoder`).
    ///
    /// Spec fields (`name`, `description`, `license`, `compatibility`,
    /// `allowed-tools`, `metadata`) decode straight from their top-level
    /// keys. Extension fields (`preload`, `user-invocable`,
    /// `disable-model-invocation`, `arguments`, `argument-hint`, `partial`)
    /// are read from **both** their top-level spelling and their
    /// `metadata.*` spelling, then reconciled by
    /// `resolvedExtensionField(_:topLevel:metadataValue:notes:)`: the
    /// top-level value wins when both are present, and a conflict note is
    /// appended to `notes`. Any top-level key this decoder does not
    /// recognize is collected into `unknownTopLevelKeys` rather than
    /// failing the decode.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: AnyCodingKey.self)

        name = try container.decodeIfPresent(String.self, forKey: AnyCodingKey(stringValue: "name"))
        description = try container.decodeIfPresent(
            String.self, forKey: AnyCodingKey(stringValue: "description"))
        license = try container.decodeIfPresent(
            String.self, forKey: AnyCodingKey(stringValue: "license"))
        compatibility = try container.decodeIfPresent(
            String.self, forKey: AnyCodingKey(stringValue: "compatibility"))
        allowedToolsRaw = try container.decodeIfPresent(
            String.self, forKey: AnyCodingKey(stringValue: "allowed-tools"))
        metadata =
            try container.decodeIfPresent(
                [String: FrontmatterValue].self, forKey: AnyCodingKey(stringValue: "metadata"))
            ?? [:]

        // Local helper (rather than a `private` method) so it can close over
        // `container` -- the four extension boolean fields differ only by
        // which `ExtensionKey` they look up.
        func decodeBoolExtensionField(_ key: ExtensionKey) throws -> Bool? {
            try container.decodeIfPresent(Bool.self, forKey: AnyCodingKey(stringValue: key.rawValue))
        }

        let topLevelPreload = try decodeBoolExtensionField(.preload)
        let topLevelUserInvocable = try decodeBoolExtensionField(.userInvocable)
        let topLevelDisableModelInvocation = try decodeBoolExtensionField(.disableModelInvocation)
        let topLevelArguments = try container.decodeIfPresent(
            FrontmatterValue.self, forKey: AnyCodingKey(stringValue: ExtensionKey.arguments.rawValue))
        let topLevelArgumentHint = try container.decodeIfPresent(
            String.self, forKey: AnyCodingKey(stringValue: ExtensionKey.argumentHint.rawValue))
        let topLevelPartial = try decodeBoolExtensionField(.partial)

        var notes: [String] = []

        preload = Self.resolveExtensionField(
            .preload, topLevel: topLevelPreload, coerce: \.boolValue,
            expectedType: Self.booleanExtensionFieldTypeDescription, metadata: metadata, notes: &notes)
        userInvocable = Self.resolveExtensionField(
            .userInvocable, topLevel: topLevelUserInvocable, coerce: \.boolValue,
            expectedType: Self.booleanExtensionFieldTypeDescription, metadata: metadata, notes: &notes)
        disableModelInvocation = Self.resolveExtensionField(
            .disableModelInvocation, topLevel: topLevelDisableModelInvocation, coerce: \.boolValue,
            expectedType: Self.booleanExtensionFieldTypeDescription, metadata: metadata, notes: &notes)
        let validatedTopLevelArguments = Self.validatedTopLevelArguments(topLevelArguments, notes: &notes)
        argumentsRaw = Self.resolveExtensionField(
            .arguments, topLevel: validatedTopLevelArguments, coerce: { Self.isStringOrArray($0) ? $0 : nil },
            expectedType: "a string or list of strings", metadata: metadata, notes: &notes)
        argumentHint = Self.resolveExtensionField(
            .argumentHint, topLevel: topLevelArgumentHint, coerce: \.stringValue, expectedType: "a string",
            metadata: metadata, notes: &notes)
        partial = Self.resolveExtensionField(
            .partial, topLevel: topLevelPartial, coerce: \.boolValue,
            expectedType: Self.booleanExtensionFieldTypeDescription, metadata: metadata, notes: &notes)

        self.notes = notes
        values = try container.allKeys.reduce(into: [:]) { values, key in
            values[key.stringValue] = try container.decode(FrontmatterValue.self, forKey: key)
        }
        self.unknownTopLevelKeys =
            container.allKeys
            .map(\.stringValue)
            .filter { !Self.knownTopLevelKeys.contains($0) }
            .sorted()
    }
}
