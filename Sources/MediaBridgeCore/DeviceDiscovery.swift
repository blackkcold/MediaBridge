import Foundation

public enum DeviceDiscovery {
    public static func mountedVolumes() -> [StorageVolume] {
        let keys: [URLResourceKey] = [
            .volumeNameKey, .volumeIdentifierKey, .volumeIsReadOnlyKey,
            .volumeIsRemovableKey, .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey
        ]
        return (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys) ?? [])
            .compactMap { try? volume(for: $0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public static func volume(for url: URL) throws -> StorageVolume {
        let resolved = url.resolvingSymlinksInPath()
        let values = try resolved.resourceValues(forKeys: [
            .volumeNameKey, .volumeIdentifierKey, .volumeIsReadOnlyKey,
            .volumeIsRemovableKey, .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey
        ])
        let diskInfo = diskInformation(for: resolved)
        let mountPath = diskInfo["MountPoint"] as? String ?? resolved.path
        let fileSystemAttributes = try? FileManager.default.attributesOfFileSystem(forPath: resolved.path)
        let importantCapacity = values.volumeAvailableCapacityForImportantUsage
        let fallbackCapacity = (fileSystemAttributes?[.systemFreeSize] as? NSNumber)?.int64Value
        let availableCapacity = if let importantCapacity, importantCapacity > 0 {
            Int64(importantCapacity)
        } else {
            fallbackCapacity
        }
        let removable = values.volumeIsRemovable ?? boolValue(diskInfo["RemovableMedia"]) ?? false
        let ejectable = boolValue(diskInfo["Ejectable"]) ?? removable
        let isExternal = boolValue(diskInfo["Internal"]).map(!)
            ?? (removable || mountPath.hasPrefix("/Volumes/"))
        return StorageVolume(
            name: values.volumeName ?? URL(fileURLWithPath: mountPath).lastPathComponent,
            mountPath: mountPath,
            volumeIdentifier: values.volumeIdentifier.map(String.init(describing:)),
            physicalDevice: parentPhysicalDevice(from: diskInfo),
            fileSystem: diskInfo["FilesystemType"] as? String,
            availableBytes: availableCapacity,
            totalBytes: values.volumeTotalCapacity.map { Int64($0) },
            isReadOnly: values.volumeIsReadOnly ?? false,
            isRemovable: removable,
            isExternal: isExternal,
            isEjectable: ejectable,
            connectionType: diskInfo["BusProtocol"] as? String
        )
    }

    private static func diskInformation(for url: URL) -> [String: Any] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        process.arguments = ["info", "-plist", url.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return [:] }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return (try PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] ?? [:]
        } catch {
            return [:]
        }
    }

    private static func parentPhysicalDevice(from info: [String: Any]) -> String? {
        if let whole = info["ParentWholeDisk"] as? String { return whole }
        if let identifier = info["DeviceIdentifier"] as? String {
            let trimmed = identifier.replacingOccurrences(of: #"s\d+$"#, with: "", options: .regularExpression)
            return trimmed
        }
        return nil
    }

    private static func boolValue(_ value: Any?) -> Bool? {
        if let value = value as? Bool { return value }
        if let value = value as? NSNumber { return value.boolValue }
        return nil
    }
}
