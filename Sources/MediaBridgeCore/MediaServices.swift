import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import QuickLookThumbnailing

public enum MediaProbeService {
    private static let videoExtensions: Set<String> = [
        "mov", "mp4", "m4v", "mxf", "r3d", "braw", "crm", "nev", "ari", "arx"
    ]
    private static let audioExtensions: Set<String> = ["wav", "bwf", "aif", "aiff", "mp3", "m4a"]
    private static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "tif", "tiff", "dng", "dpx", "exr", "heic", "heif", "avif", "arw", "nef", "cr3"
    ]

    public static func probe(
        url: URL,
        jobID: UUID,
        relativePath: String,
        size: Int64,
        createdAt: Date? = nil,
        modifiedAt: Date? = nil
    ) async -> MediaAsset {
        let ext = url.pathExtension.lowercased()
        let kind: String
        if videoExtensions.contains(ext) { kind = "video" }
        else if audioExtensions.contains(ext) { kind = "audio" }
        else if imageExtensions.contains(ext) { kind = "image" }
        else { kind = "file" }
        var result = MediaAsset(
            jobID: jobID,
            relativePath: relativePath,
            absolutePath: url.path,
            size: size,
            createdAt: createdAt,
            modifiedAt: modifiedAt,
            mediaKind: kind
        )
        guard kind == "video" || kind == "audio" else { return result }
        let asset = AVURLAsset(url: url)
        do {
            let duration = try await asset.load(.duration)
            result.duration = duration.seconds.isFinite ? duration.seconds : nil
            if kind == "video", let track = try await asset.loadTracks(withMediaType: .video).first {
                let dimensions = try await track.load(.naturalSize)
                let transform = try await track.load(.preferredTransform)
                let transformed = dimensions.applying(transform)
                result.width = Int(abs(transformed.width))
                result.height = Int(abs(transformed.height))
                let descriptions = try await track.load(.formatDescriptions)
                if let description = descriptions.first {
                    let code = CMFormatDescriptionGetMediaSubType(description)
                    result.codec = fourCC(code)
                }
            }
        } catch {
            // Probe failures are intentionally isolated from copy safety.
        }
        return result
    }

    private static func fourCC(_ value: FourCharCode) -> String {
        let bytes: [UInt8] = [
            UInt8((value >> 24) & 0xff), UInt8((value >> 16) & 0xff),
            UInt8((value >> 8) & 0xff), UInt8(value & 0xff)
        ]
        return String(bytes: bytes, encoding: .ascii) ?? String(format: "0x%08x", value)
    }
}

public actor ThumbnailService {
    private let cacheDirectory: URL

    public init(cacheDirectory: URL) throws {
        self.cacheDirectory = cacheDirectory
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    public func thumbnail(for asset: MediaAsset, size: CGSize = .init(width: 640, height: 360)) async throws -> URL {
        let key = HashPipeline.sha256Hex(Data("\(asset.absolutePath)|\(asset.checksum ?? "")|\(Int(size.width))x\(Int(size.height))".utf8))
        let output = cacheDirectory.appendingPathComponent(key).appendingPathExtension("png")
        if FileManager.default.fileExists(atPath: output.path) { return output }
        let request = QLThumbnailGenerator.Request(
            fileAt: URL(fileURLWithPath: asset.absolutePath),
            size: size,
            scale: 2,
            representationTypes: .thumbnail
        )
        let representation = try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil) else {
            throw MediaBridgeError.io("无法创建缩略图缓存")
        }
        CGImageDestinationAddImage(destination, representation.cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw MediaBridgeError.io("无法写入缩略图缓存")
        }
        return output
    }
}

public actor ProxyService {
    public init() {}

    public func generate1080pProxy(for source: URL, output: URL) async throws -> URL {
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        let temporary = output.appendingPathExtension("partial")
        if FileManager.default.fileExists(atPath: temporary.path) { try FileManager.default.removeItem(at: temporary) }
        let asset = AVURLAsset(url: source)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1920x1080) else {
            throw MediaBridgeError.io("当前素材不能生成 1080p 代理")
        }
        session.outputURL = temporary
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = false
        await session.export()
        if let error = session.error { throw error }
        guard session.status == .completed else { throw MediaBridgeError.io("代理生成未完成") }
        if FileManager.default.fileExists(atPath: output.path) { throw MediaBridgeError.pathCollision(output.path) }
        try FileManager.default.moveItem(at: temporary, to: output)
        return output
    }
}

public struct LUTAsset: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let name: String
    public let path: String
    public let contentHash: String
    public let cubeSize: Int
    public let values: [Float]

    public init(id: UUID = UUID(), name: String, path: String, contentHash: String, cubeSize: Int, values: [Float]) {
        self.id = id
        self.name = name
        self.path = path
        self.contentHash = contentHash
        self.cubeSize = cubeSize
        self.values = values
    }

    public static func load(from url: URL) throws -> LUTAsset {
        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) else {
            throw MediaBridgeError.io("LUT 不是 UTF-8 文本")
        }
        var size = 0
        var values: [Float] = []
        for rawLine in text.split(whereSeparator: { $0.isNewline }) {
            let line = rawLine.trimmingCharacters(in: CharacterSet.whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            let components = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            if components.first == "LUT_3D_SIZE", components.count == 2 {
                size = Int(components[1]) ?? 0
            } else if components.count == 3, let r = Float(components[0]), let g = Float(components[1]), let b = Float(components[2]) {
                values.append(contentsOf: [r, g, b, 1])
            }
        }
        guard size > 1, values.count == size * size * size * 4 else {
            throw MediaBridgeError.io("无效的 .cube LUT 数据")
        }
        return LUTAsset(
            name: url.deletingPathExtension().lastPathComponent,
            path: url.path,
            contentHash: HashPipeline.sha256Hex(data),
            cubeSize: size,
            values: values
        )
    }
}

public struct ColorPipeline: Codable, Hashable, Sendable {
    public let inputColorSpace: String?
    public let workingColorSpace: String
    public let display: String
    public let view: String
    public let lutHashes: [String]

    public init(
        inputColorSpace: String?,
        workingColorSpace: String = "ACEScg",
        display: String = "sRGB",
        view: String = "ACES 1.0 SDR-video",
        lutHashes: [String] = []
    ) {
        self.inputColorSpace = inputColorSpace
        self.workingColorSpace = workingColorSpace
        self.display = display
        self.view = view
        self.lutHashes = lutHashes
    }
}
