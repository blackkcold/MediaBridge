import Foundation

public struct PreflightEngine: Sendable {
    public init() {}

    public func evaluate(
        _ request: CopyRequest,
        allowingExistingCommittedPaths: Set<String> = []
    ) -> PreflightResult {
        var issues: [PreflightIssue] = []
        let files: [SourceFile]
        do {
            files = try scanSource(
                request.source,
                includedTopLevelFolders: request.policy.includedSourceFolders.map(Set.init)
            )
        } catch {
            issues.append(.init(
                code: "source.unreadable",
                severity: .blocking,
                title: "无法读取源介质",
                detail: error.localizedDescription,
                recoverySuggestion: "重新连接源介质并确认读取权限。"
            ))
            return .init(sourceFiles: [], issues: issues, destinationDevices: [])
        }

        if files.isEmpty {
            issues.append(.init(
                code: "source.empty",
                severity: .blocking,
                title: "源目录为空",
                detail: request.source.path,
                recoverySuggestion: "选择包含素材的相机卡或目录。"
            ))
        }

        if request.destinations.count < request.policy.requiredDestinationCount {
            issues.append(.init(
                code: "destination.count",
                severity: .blocking,
                title: "目标数量不足",
                detail: "安全策略要求至少 \(request.policy.requiredDestinationCount) 个目标，当前为 \(request.destinations.count) 个。",
                recoverySuggestion: "添加独立目标盘或修改工作流策略。"
            ))
        }

        let sourceStandard = request.source.standardizedFileURL.path
        var volumes: [StorageVolume] = []
        for destination in request.destinations {
            let destinationStandard = destination.standardizedFileURL.path
            if destinationStandard == sourceStandard || destinationStandard.hasPrefix(sourceStandard + "/") {
                issues.append(.init(
                    code: "destination.inside-source",
                    severity: .blocking,
                    title: "目标位于源介质内",
                    detail: destination.path,
                    recoverySuggestion: "选择源介质之外的目标目录。"
                ))
            }
            do {
                let volume = try DeviceDiscovery.volume(for: destination)
                volumes.append(volume)
                if volume.isReadOnly {
                    issues.append(.init(
                        code: "destination.read-only",
                        severity: .blocking,
                        title: "目标为只读",
                        detail: destination.path,
                        recoverySuggestion: "选择可写目标或修复卷权限。"
                    ))
                }
                if let available = volume.availableBytes, available < files.reduce(0, { $0 + $1.size }) {
                    issues.append(.init(
                        code: "destination.capacity",
                        severity: .blocking,
                        title: "目标空间不足",
                        detail: "\(volume.name) 可用空间不足以容纳源素材。",
                        recoverySuggestion: "释放空间或更换容量更大的目标盘。"
                    ))
                }
            } catch {
                issues.append(.init(
                    code: "destination.unavailable",
                    severity: .blocking,
                    title: "无法访问目标",
                    detail: destination.path,
                    recoverySuggestion: "重新连接目标盘并确认目录存在。"
                ))
            }

            for file in files {
                let finalURL = destination.appendingPathComponent(file.relativePath)
                if FileManager.default.fileExists(atPath: finalURL.path),
                   !allowingExistingCommittedPaths.contains(file.relativePath) {
                    issues.append(.init(
                        code: "destination.collision",
                        severity: .blocking,
                        title: "目标存在同名文件",
                        detail: finalURL.path,
                        recoverySuggestion: "选择新的交付目录；MediaBridge 不会覆盖已有素材。"
                    ))
                    break
                }
            }
        }

        let normalizedDestinations = Set(request.destinations.map { $0.standardizedFileURL.path })
        if normalizedDestinations.count != request.destinations.count {
            issues.append(.init(
                code: "destination.duplicate",
                severity: .blocking,
                title: "目标目录重复",
                detail: "同一个目录不能计算为多份备份。",
                recoverySuggestion: "为每份备份选择不同的物理目标盘。"
            ))
        }

        if request.policy.requireIndependentDestinations {
            let devices = volumes.compactMap(\.physicalDevice)
            if devices.count == volumes.count, Set(devices).count != devices.count {
                issues.append(.init(
                    code: "destination.same-physical-device",
                    severity: .blocking,
                    title: "目标不在独立物理设备上",
                    detail: "至少两个目标属于同一物理磁盘。",
                    recoverySuggestion: "选择连接到不同物理磁盘的目标目录。"
                ))
            } else if devices.count != volumes.count {
                issues.append(.init(
                    code: "destination.device-unknown",
                    severity: .warning,
                    title: "无法确认全部目标的物理独立性",
                    detail: "系统未返回完整设备拓扑，请人工核对目标盘。"
                ))
            }
        }

        if request.projectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(.init(
                code: "project.name-empty",
                severity: .blocking,
                title: "项目名称为空",
                detail: "项目名称会写入历史和报告。",
                recoverySuggestion: "填写项目名称。"
            ))
        }

        do {
            _ = try request.workflow.expandedOrder()
        } catch {
            issues.append(.init(
                code: "workflow.invalid",
                severity: .blocking,
                title: "工作流无效",
                detail: error.localizedDescription
            ))
        }

        return .init(sourceFiles: files, issues: issues, destinationDevices: volumes)
    }

    public func scanSource(
        _ source: URL,
        includedTopLevelFolders: Set<String>? = nil
    ) throws -> [SourceFile] {
        let keys: [URLResourceKey] = [
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .fileSizeKey,
            .creationDateKey,
            .contentModificationDateKey
        ]
        guard let enumerator = FileManager.default.enumerator(
            at: source,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            throw MediaBridgeError.io("无法枚举源目录：\(source.path)")
        }
        var files: [SourceFile] = []
        for case let url as URL in enumerator {
            let values = try url.resourceValues(forKeys: Set(keys))
            guard values.isRegularFile == true, values.isSymbolicLink != true else { continue }
            let prefix = source.standardizedFileURL.path + "/"
            let path = url.standardizedFileURL.path
            guard path.hasPrefix(prefix) else { continue }
            let relativePath = String(path.dropFirst(prefix.count))
            let topLevelFolder = SourceFile.topLevelFolderKey(for: relativePath)
            guard includedTopLevelFolders?.contains(topLevelFolder) != false else { continue }
            files.append(.init(
                relativePath: relativePath,
                size: Int64(values.fileSize ?? 0),
                createdAt: values.creationDate,
                modifiedAt: values.contentModificationDate ?? .distantPast
            ))
        }
        return files.sorted { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
    }
}
