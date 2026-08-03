import Foundation

public struct WorkflowNode: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let type: String
    public let dependencies: [String]
    public let priority: Int
    public let configuration: [String: String]
    public let condition: String?
    public let concurrencyLimit: Int
    public let retryLimit: Int
    public let failurePolicy: WorkflowFailurePolicy

    public init(
        id: String,
        type: String,
        dependencies: [String] = [],
        priority: Int = 0,
        configuration: [String: String] = [:],
        condition: String? = nil,
        concurrencyLimit: Int = 1,
        retryLimit: Int = 0,
        failurePolicy: WorkflowFailurePolicy = .stop
    ) {
        self.id = id
        self.type = type
        self.dependencies = dependencies
        self.priority = priority
        self.configuration = configuration
        self.condition = condition
        self.concurrencyLimit = max(1, concurrencyLimit)
        self.retryLimit = max(0, retryLimit)
        self.failurePolicy = failurePolicy
    }

    private enum CodingKeys: String, CodingKey {
        case id, type, dependencies, priority, configuration
        case condition, concurrencyLimit, retryLimit, failurePolicy
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        type = try container.decode(String.self, forKey: .type)
        dependencies = try container.decodeIfPresent([String].self, forKey: .dependencies) ?? []
        priority = try container.decodeIfPresent(Int.self, forKey: .priority) ?? 0
        configuration = try container.decodeIfPresent([String: String].self, forKey: .configuration) ?? [:]
        condition = try container.decodeIfPresent(String.self, forKey: .condition)
        concurrencyLimit = max(1, try container.decodeIfPresent(Int.self, forKey: .concurrencyLimit) ?? 1)
        retryLimit = max(0, try container.decodeIfPresent(Int.self, forKey: .retryLimit) ?? 0)
        failurePolicy = try container.decodeIfPresent(WorkflowFailurePolicy.self, forKey: .failurePolicy) ?? .stop
    }
}

public enum WorkflowFailurePolicy: String, Codable, Hashable, Sendable, CaseIterable {
    case stop
    case continueWorkflow
    case retryThenStop
}

public struct WorkflowTemplate: Identifiable, Codable, Hashable, Sendable {
    public let schemaVersion: String
    public let id: String
    public let name: String
    public let version: Int
    public let nodes: [WorkflowNode]

    public init(schemaVersion: String = "1.0", id: String, name: String, version: Int, nodes: [WorkflowNode]) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.version = version
        self.nodes = nodes
    }

    public func expandedOrder() throws -> [WorkflowNode] {
        guard schemaVersion == "1.0" else {
            throw MediaBridgeError.invalidWorkflow("不支持 schema \(schemaVersion)")
        }
        let byID = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
        guard byID.count == nodes.count else {
            throw MediaBridgeError.invalidWorkflow("节点 ID 必须唯一")
        }
        for node in nodes where node.dependencies.contains(where: { byID[$0] == nil }) {
            throw MediaBridgeError.invalidWorkflow("节点 \(node.id) 引用了不存在的依赖")
        }
        for node in nodes {
            guard node.concurrencyLimit > 0, node.retryLimit >= 0 else {
                throw MediaBridgeError.invalidWorkflow("节点 \(node.id) 的并发或重试参数无效")
            }
            if let condition = node.condition,
               !Self.isSafeCondition(condition) {
                throw MediaBridgeError.invalidWorkflow("节点 \(node.id) 包含不受支持的条件表达式")
            }
        }
        var incoming = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, Set($0.dependencies)) })
        var ready = nodes.filter { incoming[$0.id]?.isEmpty == true }.sorted { $0.priority > $1.priority }
        var result: [WorkflowNode] = []
        while let node = ready.first {
            ready.removeFirst()
            result.append(node)
            for candidate in nodes where incoming[candidate.id]?.contains(node.id) == true {
                incoming[candidate.id]?.remove(node.id)
                if incoming[candidate.id]?.isEmpty == true,
                   !result.contains(where: { $0.id == candidate.id }),
                   !ready.contains(where: { $0.id == candidate.id }) {
                    ready.append(candidate)
                    ready.sort { $0.priority > $1.priority }
                }
            }
        }
        guard result.count == nodes.count else {
            throw MediaBridgeError.invalidWorkflow("工作流包含循环依赖")
        }
        return result
    }

    public var documentHash: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return HashPipeline.sha256Hex((try? encoder.encode(self)) ?? Data())
    }

    private static func isSafeCondition(_ value: String) -> Bool {
        let allowed = CharacterSet.alphanumerics.union(.whitespaces).union(CharacterSet(charactersIn: "._-!=<>&|()\"'"))
        return !value.isEmpty && value.unicodeScalars.allSatisfy(allowed.contains)
            && !value.contains(";") && !value.contains("{") && !value.contains("}")
    }

    public static let strictDualDestination = WorkflowTemplate(
        id: "dual-destination-strict",
        name: "双目标严格安全复制",
        version: 1,
        nodes: [
            .init(id: "preflight", type: "preflight", priority: 100),
            .init(id: "copy", type: "copy", dependencies: ["preflight"], priority: 100),
            .init(id: "mhl", type: "asc_mhl", dependencies: ["copy"], priority: 80),
            .init(id: "catalog", type: "media_probe", dependencies: ["copy"], priority: 50),
            .init(id: "proxies", type: "proxy", dependencies: ["catalog"], priority: 10),
            .init(id: "report", type: "report", dependencies: ["mhl"], priority: 20)
        ]
    )
}
