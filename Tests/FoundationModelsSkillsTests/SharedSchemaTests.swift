import Foundation
import FoundationModelsExtras
import Synchronization
import Testing

@testable import FoundationModelsSkills

/// GraphQLSwift never frees the types of a built schema, so the `skills`
/// endpoint builds one schema for each mode and shares it: a schema for each
/// tool would leak for each session.
struct SharedSchemaTests {
    /// The tools of one mode hold one schema object.
    @Test func toolsOfOneModeShareOneSchema() throws {
        let graphs = try (0..<5).map { _ in try Self.makeGraph(mode: .sandboxed) }
        let first = graphs[0].api.schema
        #expect(graphs.allSatisfy { $0.api.schema === first })
    }

    /// The schema-only group takes the shared schema: with the cache warm,
    /// it builds none.
    @Test(arguments: [ToolMode.open, .sandboxed])
    func theSchemaOnlyGroupBuildsNoSchema(mode: ToolMode) throws {
        _ = try SkillsGraphAPI.sharedSchema(mode: mode)
        let before = SkillsGraphAPI.schemaBuildCount(mode: mode)
        _ = try SkillsGraph.schemaOnlyGroup(mode: mode)
        #expect(SkillsGraphAPI.schemaBuildCount(mode: mode) == before)
    }

    /// The tools of a mode hold the schema that the process shares.
    @Test func theToolsHoldTheSharedSchema() throws {
        let graph = try Self.makeGraph(mode: .open)
        #expect(try SkillsGraphAPI.sharedSchema(mode: .open) === graph.api.schema)
    }

    /// Another mode gives another schema: only the open mode has `runScript`.
    @Test func anotherModeHasAnotherSchema() throws {
        let open = try Self.makeGraph(mode: .open)
        let sandboxed = try Self.makeGraph(mode: .sandboxed)
        #expect(open.api.schema !== sandboxed.api.schema)
    }

    /// Callers that ask a fresh cache for one key at the same time, all
    /// waiting inside the first build, get one build and one object.
    @Test func concurrentFirstUseBuildsOnce() {
        let callers = 8
        let gate = Gate(callers: callers)
        let cache = OncePerKeyCache<ToolMode, Box> { _ in
            gate.builds.withLock { $0 += 1 }
            gate.waitForAllCallers()
            return Box()
        }
        let results = Mutex<[ObjectIdentifier]>([])
        let finished = DispatchGroup()
        for _ in 0..<callers {
            DispatchQueue.global().async(group: finished) {
                gate.arrived.withLock { $0 += 1 }
                if let box = try? cache.value(for: .open) {
                    results.withLock { $0.append(ObjectIdentifier(box)) }
                }
            }
        }
        finished.wait()
        #expect(gate.builds.withLock { $0 } == 1)
        #expect(results.withLock { Set($0).count == 1 && $0.count == callers })
    }

    /// Makes the endpoint of a tool over an empty registry.
    private static func makeGraph(mode: ToolMode) throws -> SkillsGraph {
        let root = try HotReloadTestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let registry = SkillsRegistry(roots: [root], mode: mode, watch: .none)
        let tool = try SkillsTool.make(context: FixtureLibrary.makeSkillsToolContext(registry: registry))
        return try #require(tool.graphQLEndpoints.first as? SkillsGraph)
    }

    /// A value that a cache builds.
    private final class Box: Sendable {}

    /// Holds a build until every caller has started its call.
    private final class Gate: Sendable {
        /// The count of the callers that have started.
        let arrived = Mutex(0)

        /// The count of the builds.
        let builds = Mutex(0)

        /// The count of the callers to wait for.
        private let callers: Int

        init(callers: Int) {
            self.callers = callers
        }

        /// Blocks until every caller has started, or a time limit passes so a
        /// fault fails the test and does not hang it.
        func waitForAllCallers() {
            let deadline = Date().addingTimeInterval(10)
            while arrived.withLock({ $0 }) < callers && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.005)
            }
        }
    }
}
