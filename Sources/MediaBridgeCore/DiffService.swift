import Foundation

public enum AssetDiffKind: String, Codable, Sendable, CaseIterable {
    case added
    case missing
    case changed
    case renamed
    case unknown
}

public struct AssetDiff: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let kind: AssetDiffKind
    public let oldPath: String?
    public let newPath: String?
    public let oldChecksum: String?
    public let newChecksum: String?
    public let detail: String

    public init(
        id: UUID = UUID(),
        kind: AssetDiffKind,
        oldPath: String? = nil,
        newPath: String? = nil,
        oldChecksum: String? = nil,
        newChecksum: String? = nil,
        detail: String
    ) {
        self.id = id
        self.kind = kind
        self.oldPath = oldPath
        self.newPath = newPath
        self.oldChecksum = oldChecksum
        self.newChecksum = newChecksum
        self.detail = detail
    }
}

public enum DiffService {
    public static func compare(old: [TransferRecord], new: [TransferRecord]) -> [AssetDiff] {
        let oldFiles = canonicalFiles(old)
        let newFiles = canonicalFiles(new)
        let oldPaths = Set(oldFiles.keys)
        let newPaths = Set(newFiles.keys)
        var result: [AssetDiff] = []

        for path in oldPaths.intersection(newPaths).sorted() {
            guard let oldFile = oldFiles[path], let newFile = newFiles[path] else { continue }
            let oldDigest = digest(oldFile)
            let newDigest = digest(newFile)
            if oldDigest == nil || newDigest == nil {
                result.append(.init(
                    kind: .unknown,
                    oldPath: path,
                    newPath: path,
                    oldChecksum: oldDigest,
                    newChecksum: newDigest,
                    detail: "缺少可比对的校验摘要"
                ))
            } else if oldDigest != newDigest || oldFile.size != newFile.size {
                result.append(.init(
                    kind: .changed,
                    oldPath: path,
                    newPath: path,
                    oldChecksum: oldDigest,
                    newChecksum: newDigest,
                    detail: "相同路径的内容摘要或大小发生变化"
                ))
            }
        }

        var missing = oldPaths.subtracting(newPaths)
        var added = newPaths.subtracting(oldPaths)
        for oldPath in missing.sorted() {
            guard let oldFile = oldFiles[oldPath], let oldDigest = digest(oldFile) else { continue }
            let candidates = added.filter { path in
                guard let candidate = newFiles[path] else { return false }
                return candidate.size == oldFile.size && digest(candidate) == oldDigest
            }
            if candidates.count == 1, let newPath = candidates.first {
                result.append(.init(
                    kind: .renamed,
                    oldPath: oldPath,
                    newPath: newPath,
                    oldChecksum: oldDigest,
                    newChecksum: oldDigest,
                    detail: "内容摘要与大小一致，推断为重命名"
                ))
                missing.remove(oldPath)
                added.remove(newPath)
            }
        }
        result += missing.sorted().map { path in
            .init(
                kind: .missing,
                oldPath: path,
                oldChecksum: oldFiles[path].flatMap(digest),
                detail: "新任务中缺失"
            )
        }
        result += added.sorted().map { path in
            .init(
                kind: .added,
                newPath: path,
                newChecksum: newFiles[path].flatMap(digest),
                detail: "新任务中新增"
            )
        }
        return result.sorted {
            ($0.newPath ?? $0.oldPath ?? "").localizedStandardCompare($1.newPath ?? $1.oldPath ?? "") == .orderedAscending
        }
    }

    private static func canonicalFiles(_ records: [TransferRecord]) -> [String: TransferRecord] {
        var result: [String: TransferRecord] = [:]
        for record in records where record.phase == .committed {
            if result[record.relativePath] == nil { result[record.relativePath] = record }
        }
        return result
    }

    private static func digest(_ record: TransferRecord) -> String? {
        record.destinationChecksums?.sha256 ?? record.destinationChecksums?.xxh64
    }
}
