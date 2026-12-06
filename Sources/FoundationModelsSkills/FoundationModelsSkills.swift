/// The `FoundationModelsSkills` module's namespace root.
///
/// The module ships the fused FM adapter (Layer 4, `SkillsTool`) and
/// `SkillsRegistry` (Layer 3), built on the `FoundationModelsExtras`
/// substrate (Layers 1-2) and `FoundationModelsMetadataRegistry`'s
/// `MetadataSearcher<SkillMetadata>`. This
/// enum declares no members; it exists to carry the module-level
/// documentation below.
///
/// **iOS posture: unsupported, not stubbed.** The ideal is
/// a graceful iOS "unavailable on platform" stub -- `#if os(iOS)` guards
/// compiling out shell/script code paths -- but that stub is only possible
/// at the manifest level when every dependency in the graph itself declares
/// an iOS platform floor, since `Package.swift`'s `platforms:` list is
/// package-wide, not per-target. It is not possible here: the three sibling
/// dependencies of this package are macOS-only.
///
/// - `FoundationModelsExtras` declares macOS 27 only. FoundationModels v2
///   needs macOS 27, and no iOS surface is planned for the substrate that
///   package ships (slash commands, `DotfolderStack`, Stencil templating, and
///   the `Operations` `@Operation` macro fusion).
/// - `FoundationModelsMarketplaces` declares macOS 27 only, with the same floor
///   as `FoundationModelsExtras`, which it needs.
/// - `FoundationModelsMetadataRegistry` declares macOS 27 only, for the same
///   FoundationModels v2 reason, with no pre-27 or iOS fallback.
///
/// Declaring an `.iOS(...)` floor on this package's own manifest would break
/// resolution for the whole package, because no sibling can satisfy it.
/// The deviation is recorded here explicitly, rather than
/// silently dropped: **iOS is unsupported** because `FoundationModelsExtras`,
/// `FoundationModelsMarketplaces` and `FoundationModelsMetadataRegistry` are
/// macOS-only.
public enum FoundationModelsSkills {}
