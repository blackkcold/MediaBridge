import Foundation

public struct ManifestEntry: Codable, Hashable, Sendable {
    public let relativePath: String
    public let size: Int64
    public let xxh64: String
    public let sha256: String?

    public init(relativePath: String, size: Int64, xxh64: String, sha256: String?) {
        self.relativePath = relativePath
        self.size = size
        self.xxh64 = xxh64
        self.sha256 = sha256
    }
}

public struct ImportedManifestEntry: Codable, Hashable, Sendable {
    public let relativePath: String
    public let size: Int64?
    public let hashes: [String: String]
}

public struct ImportedManifest: Codable, Sendable {
    public let sourceURL: URL
    public let version: String?
    public let entries: [ImportedManifestEntry]
}

public struct ManifestVerificationResult: Sendable {
    public let failures: [String]
    public let unsupportedAlgorithms: Set<String>
    public var isValid: Bool { failures.isEmpty }
}

public enum ManifestService {
    /// Writes a generation-oriented MHL document and immutable chain index.
    /// XXH64 is the interoperability hash; SHA-256 remains in the audit report.
    public static func writeGeneration(job: CopyJob, entries: [ManifestEntry], destination: URL) throws -> URL {
        let directory = destination.appendingPathComponent("ascmhl", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let now = Date()
        let timestamp = ISO8601DateFormatter().string(from: now)
        let sequence = nextSequence(in: directory)
        let stampFormatter = DateFormatter()
        stampFormatter.locale = Locale(identifier: "en_US_POSIX")
        stampFormatter.timeZone = TimeZone(secondsFromGMT: 0)
        stampFormatter.dateFormat = "yyyy-MM-dd_HHmmss'Z'"
        let rootName = sanitized(destination.lastPathComponent.isEmpty ? job.projectName : destination.lastPathComponent)
        let filename = String(format: "%04d_%@_%@.mhl", sequence, rootName, stampFormatter.string(from: now))
        let url = directory.appendingPathComponent(filename)
        guard !FileManager.default.fileExists(atPath: url.path) else {
            throw MediaBridgeError.pathCollision(url.path)
        }

        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        xml += "<hashlist version=\"2.0\" xmlns=\"urn:ASC:MHL:v2.0\">\n"
        xml += "  <creatorinfo>\n"
        xml += "    <creationdate>\(escape(timestamp))</creationdate>\n"
        xml += "    <hostname>\(escape(ProcessInfo.processInfo.hostName))</hostname>\n"
        xml += "    <tool version=\"0.1.0\">MediaBridge</tool>\n"
        xml += "  </creatorinfo>\n"
        xml += "  <processinfo>\n"
        xml += "    <process>transfer</process>\n"
        xml += "    <ignore><pattern>.DS_Store</pattern><pattern>ascmhl</pattern><pattern>ascmhl/</pattern><pattern>MediaBridge Reports</pattern></ignore>\n"
        xml += "  </processinfo>\n"
        xml += "  <hashes>\n"
        for entry in entries.sorted(by: { $0.relativePath < $1.relativePath }) {
            xml += "    <hash>\n"
            xml += "      <path size=\"\(entry.size)\">\(escape(entry.relativePath))</path>\n"
            xml += "      <xxh64 action=\"original\" hashdate=\"\(escape(timestamp))\">\(entry.xxh64)</xxh64>\n"
            xml += "    </hash>\n"
        }
        xml += "  </hashes>\n</hashlist>\n"
        try Data(xml.utf8).write(to: url, options: .atomic)

        try appendChainEntry(sequence: sequence, filename: filename, c4: try C4Hash.hashFile(at: url), directory: directory)
        return url
    }

    public static func verify(entries: [ManifestEntry], root: URL) throws -> [String] {
        var failures: [String] = []
        for entry in entries {
            let url = root.appendingPathComponent(entry.relativePath)
            guard FileManager.default.fileExists(atPath: url.path) else {
                failures.append("缺失：\(entry.relativePath)")
                continue
            }
            let actual = try HashPipeline.hashFile(at: url, includeSHA256: entry.sha256 != nil)
            if actual.xxh64 != entry.xxh64 || (entry.sha256 != nil && actual.sha256 != entry.sha256) {
                failures.append("变化：\(entry.relativePath)")
            }
        }
        return failures
    }

    /// Imports ASC MHL 2.x and common legacy MHL variants without rewriting them.
    public static func readGeneration(at url: URL) throws -> ImportedManifest {
        let parserDelegate = MHLParserDelegate()
        guard let parser = XMLParser(contentsOf: url) else {
            throw MediaBridgeError.io("无法打开 MHL：\(url.path)")
        }
        parser.delegate = parserDelegate
        parser.shouldProcessNamespaces = true
        guard parser.parse() else {
            throw MediaBridgeError.io("MHL XML 无效：\(parser.parserError?.localizedDescription ?? "未知错误")")
        }
        return ImportedManifest(sourceURL: url, version: parserDelegate.version, entries: parserDelegate.entries)
    }

    public static func verify(imported: ImportedManifest, root: URL) throws -> ManifestVerificationResult {
        var failures: [String] = []
        var unsupported: Set<String> = []
        for entry in imported.entries {
            let fileURL = root.appendingPathComponent(entry.relativePath)
            guard FileManager.default.fileExists(atPath: fileURL.path) else {
                failures.append("缺失：\(entry.relativePath)")
                continue
            }
            if let expectedSize = entry.size {
                let values = try fileURL.resourceValues(forKeys: [.fileSizeKey])
                if Int64(values.fileSize ?? -1) != expectedSize {
                    failures.append("大小变化：\(entry.relativePath)")
                    continue
                }
            }
            let normalized = Dictionary(uniqueKeysWithValues: entry.hashes.map { ($0.key.lowercased(), $0.value.lowercased()) })
            if normalized["xxh64"] != nil || normalized["xxhash"] != nil || normalized["sha256"] != nil {
                let actual = try HashPipeline.hashFile(at: fileURL, includeSHA256: normalized["sha256"] != nil)
                if let expected = normalized["xxh64"] ?? normalized["xxhash"], expected != actual.xxh64.lowercased() {
                    failures.append("XXH64 变化：\(entry.relativePath)")
                }
                if let expected = normalized["sha256"], expected != actual.sha256?.lowercased() {
                    failures.append("SHA-256 变化：\(entry.relativePath)")
                }
            }
            if let expected = normalized["c4"], expected != (try C4Hash.hashFile(at: fileURL)).lowercased() {
                failures.append("C4 变化：\(entry.relativePath)")
            }
            unsupported.formUnion(normalized.keys.filter { !["xxh64", "xxhash", "sha256", "c4"].contains($0) })
        }
        return ManifestVerificationResult(failures: failures, unsupportedAlgorithms: unsupported)
    }

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private static func nextSequence(in directory: URL) -> Int {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        let values = files.compactMap { name -> Int? in
            guard name.hasSuffix(".mhl"), let prefix = name.split(separator: "_").first else { return nil }
            return Int(prefix)
        }
        return (values.max() ?? 0) + 1
    }

    private static func sanitized(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-"))
        let mapped = value.unicodeScalars.map { allowed.contains($0) ? Character(String($0)) : "_" }
        return String(mapped).trimmingCharacters(in: CharacterSet(charactersIn: "_"))
    }

    private static func appendChainEntry(sequence: Int, filename: String, c4: String, directory: URL) throws {
        let chainURL = directory.appendingPathComponent("ascmhl_chain.xml")
        let entry = """
          <hashlist sequencenr="\(sequence)">
            <path>\(escape(filename))</path>
            <c4>\(c4)</c4>
          </hashlist>
        """
        let document: String
        if let data = try? Data(contentsOf: chainURL),
           var existing = String(data: data, encoding: .utf8),
           let range = existing.range(of: "</ascmhldirectory>") {
            existing.insert(contentsOf: entry + "\n", at: range.lowerBound)
            document = existing
        } else {
            document = """
            <?xml version="1.0" encoding="UTF-8"?>
            <ascmhldirectory xmlns="urn:ASC:MHL:DIRECTORY:v2.0">
            \(entry)
            </ascmhldirectory>
            """
        }
        try Data(document.utf8).write(to: chainURL, options: .atomic)
    }
}

private final class MHLParserDelegate: NSObject, XMLParserDelegate {
    private(set) var version: String?
    private(set) var entries: [ImportedManifestEntry] = []
    private var currentElement = ""
    private var text = ""
    private var currentPath: String?
    private var currentSize: Int64?
    private var currentHashes: [String: String] = [:]
    private var insideHash = false

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentElement = elementName.lowercased()
        text = ""
        if currentElement == "hashlist" { version = attributeDict["version"] }
        if currentElement == "hash" {
            insideHash = true
            currentPath = nil
            currentSize = nil
            currentHashes = [:]
        }
        if insideHash, currentElement == "path", let size = attributeDict["size"] {
            currentSize = Int64(size)
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let name = elementName.lowercased()
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard insideHash else { return }
        switch name {
        case "path", "file", "filename": currentPath = value
        case "size": currentSize = Int64(value)
        case "xxh64", "xxhash", "xxh3", "sha256", "sha1", "md5", "c4":
            if !value.isEmpty { currentHashes[name] = value }
        case "hash":
            if let currentPath, !currentPath.isEmpty {
                entries.append(.init(relativePath: currentPath, size: currentSize, hashes: currentHashes))
            }
            insideHash = false
        default: break
        }
        text = ""
    }
}
