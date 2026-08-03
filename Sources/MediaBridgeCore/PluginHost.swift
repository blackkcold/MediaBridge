import Foundation

public struct PluginManifest: Codable, Hashable, Sendable {
    public let pluginID: String
    public let name: String
    public let pluginVersion: String
    public let hostAPI: String
    public let processModel: String
    public let executable: String
    public let capabilities: [String]
    public let formats: [String]
    public let filesystemPermission: String
    public let networkAllowed: Bool
    public let gpuAllowed: Bool

    enum CodingKeys: String, CodingKey {
        case pluginID = "plugin_id"
        case name
        case pluginVersion = "plugin_version"
        case hostAPI = "host_api"
        case processModel = "process_model"
        case executable, capabilities, formats
        case filesystemPermission = "filesystem_permission"
        case networkAllowed = "network_allowed"
        case gpuAllowed = "gpu_allowed"
    }
}

public struct PluginRequest: Codable, Sendable {
    public let id: UUID
    public let method: String
    public let parameters: [String: String]

    public init(id: UUID = UUID(), method: String, parameters: [String: String]) {
        self.id = id
        self.method = method
        self.parameters = parameters
    }
}

public struct PluginResponse: Codable, Sendable {
    public let id: UUID
    public let result: [String: String]?
    public let error: String?
}

public actor PluginRegistry {
    private(set) public var manifests: [PluginManifest] = []

    public init() {}

    public func discover(in directories: [URL]) throws {
        var discovered: [PluginManifest] = []
        let decoder = JSONDecoder()
        for directory in directories {
            guard let enumerator = FileManager.default.enumerator(
                at: directory,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
            ) else { continue }
            for case let url as URL in enumerator where url.lastPathComponent == "plugin.json" {
                let manifest = try decoder.decode(PluginManifest.self, from: Data(contentsOf: url))
                guard manifest.hostAPI.hasPrefix("1."), manifest.processModel == "isolated" else { continue }
                discovered.append(manifest)
            }
        }
        manifests = discovered.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func invoke(_ manifest: PluginManifest, request: PluginRequest, grantedPaths: [URL]) throws -> PluginResponse {
        guard manifest.processModel == "isolated" else {
            throw MediaBridgeError.io("插件必须使用隔离进程模型")
        }
        let executableURL = URL(fileURLWithPath: manifest.executable)
        guard FileManager.default.isExecutableFile(atPath: executableURL.path) else {
            throw MediaBridgeError.io("插件不可执行：\(manifest.executable)")
        }
        let process = Process()
        process.executableURL = executableURL
        process.environment = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "MEDIABRIDGE_GRANTED_PATHS": grantedPaths.map(\.path).joined(separator: ":"),
            "MEDIABRIDGE_NETWORK_ALLOWED": manifest.networkAllowed ? "1" : "0"
        ]
        let input = Pipe()
        let output = Pipe()
        let errors = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        let encoder = JSONEncoder()
        var requestData = try encoder.encode(request)
        requestData.append(0x0A)
        try input.fileHandleForWriting.write(contentsOf: requestData)
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "未知插件错误"
            throw MediaBridgeError.io("插件失败：\(message)")
        }
        return try JSONDecoder().decode(PluginResponse.self, from: output.fileHandleForReading.readDataToEndOfFile())
    }
}
