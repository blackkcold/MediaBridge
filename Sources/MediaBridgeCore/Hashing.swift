@preconcurrency import CryptoKit
import Foundation

public struct HashPipeline: Sendable {
    private var xxh64 = XXH64()
    private var sha256 = SHA256()
    private let includeSHA256: Bool

    public init(includeSHA256: Bool = true) {
        self.includeSHA256 = includeSHA256
    }

    public mutating func update(_ data: Data) {
        xxh64.update(data)
        if includeSHA256 { sha256.update(data: data) }
    }

    public mutating func finalize() -> ChecksumSet {
        let xxh = String(format: "%016llx", xxh64.finalize())
        let sha = includeSHA256 ? sha256.finalize().map { String(format: "%02x", $0) }.joined() : nil
        return ChecksumSet(xxh64: xxh, sha256: sha)
    }

    public static func hashFile(
        at url: URL,
        includeSHA256: Bool = true,
        chunkSize: Int = 4 * 1_024 * 1_024,
        onBytes: ((Int) throws -> Void)? = nil
    ) throws -> ChecksumSet {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var pipeline = HashPipeline(includeSHA256: includeSHA256)
        while true {
            try Task.checkCancellation()
            guard let data = try handle.read(upToCount: chunkSize), !data.isEmpty else { break }
            pipeline.update(data)
            try onBytes?(data.count)
        }
        return pipeline.finalize()
    }

    public static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// Streaming XXH64 compatible with xxHash 0.8.x, seed 0.
public struct XXH64: Sendable {
    private static let p1: UInt64 = 11_400_714_785_074_694_791
    private static let p2: UInt64 = 14_029_467_366_897_019_727
    private static let p3: UInt64 = 1_609_587_929_392_839_161
    private static let p4: UInt64 = 9_650_029_242_287_828_579
    private static let p5: UInt64 = 2_870_177_450_012_600_261

    private var totalLength: UInt64 = 0
    private var v1 = Self.p1 &+ Self.p2
    private var v2 = Self.p2
    private var v3: UInt64 = 0
    private var v4 = UInt64.zero &- Self.p1
    private var buffer = Data()

    public init() {}

    public mutating func update(_ data: Data) {
        totalLength &+= UInt64(data.count)
        buffer.append(data)
        var index = 0
        while buffer.count - index >= 32 {
            v1 = Self.round(v1, Self.read64(buffer, index))
            v2 = Self.round(v2, Self.read64(buffer, index + 8))
            v3 = Self.round(v3, Self.read64(buffer, index + 16))
            v4 = Self.round(v4, Self.read64(buffer, index + 24))
            index += 32
        }
        if index > 0 { buffer.removeSubrange(0..<index) }
    }

    public mutating func finalize() -> UInt64 {
        var hash: UInt64
        if totalLength >= 32 {
            hash = Self.rotateLeft(v1, 1) &+ Self.rotateLeft(v2, 7)
                &+ Self.rotateLeft(v3, 12) &+ Self.rotateLeft(v4, 18)
            hash = Self.mergeRound(hash, v1)
            hash = Self.mergeRound(hash, v2)
            hash = Self.mergeRound(hash, v3)
            hash = Self.mergeRound(hash, v4)
        } else {
            hash = Self.p5
        }
        hash &+= totalLength

        var index = 0
        while buffer.count - index >= 8 {
            let k1 = Self.round(0, Self.read64(buffer, index))
            hash ^= k1
            hash = Self.rotateLeft(hash, 27) &* Self.p1 &+ Self.p4
            index += 8
        }
        if buffer.count - index >= 4 {
            hash ^= UInt64(Self.read32(buffer, index)) &* Self.p1
            hash = Self.rotateLeft(hash, 23) &* Self.p2 &+ Self.p3
            index += 4
        }
        while index < buffer.count {
            hash ^= UInt64(buffer[index]) &* Self.p5
            hash = Self.rotateLeft(hash, 11) &* Self.p1
            index += 1
        }
        hash ^= hash >> 33
        hash &*= Self.p2
        hash ^= hash >> 29
        hash &*= Self.p3
        hash ^= hash >> 32
        return hash
    }

    private static func round(_ accumulator: UInt64, _ input: UInt64) -> UInt64 {
        rotateLeft(accumulator &+ input &* p2, 31) &* p1
    }

    private static func mergeRound(_ accumulator: UInt64, _ value: UInt64) -> UInt64 {
        (accumulator ^ round(0, value)) &* p1 &+ p4
    }

    private static func rotateLeft(_ value: UInt64, _ count: UInt64) -> UInt64 {
        (value << count) | (value >> (64 - count))
    }

    private static func read64(_ data: Data, _ offset: Int) -> UInt64 {
        var result: UInt64 = 0
        for shift in 0..<8 { result |= UInt64(data[offset + shift]) << UInt64(shift * 8) }
        return result
    }

    private static func read32(_ data: Data, _ offset: Int) -> UInt32 {
        var result: UInt32 = 0
        for shift in 0..<4 { result |= UInt32(data[offset + shift]) << UInt32(shift * 8) }
        return result
    }
}

public enum C4Hash {
    private static let alphabet = Array("123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz")

    public static func hash(_ data: Data) -> String {
        base58(Array(SHA512.hash(data: data)))
    }

    public static func hashFile(at url: URL, chunkSize: Int = 1_024 * 1_024) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA512()
        while true {
            guard let data = try handle.read(upToCount: chunkSize), !data.isEmpty else { break }
            hasher.update(data: data)
        }
        return base58(Array(hasher.finalize()))
    }

    private static func base58(_ digest: [UInt8]) -> String {
        var number = digest
        var encoded: [Character] = []
        while number.contains(where: { $0 != 0 }) {
            var quotient: [UInt8] = []
            var remainder = 0
            for byte in number {
                let accumulator = remainder * 256 + Int(byte)
                let digit = accumulator / 58
                remainder = accumulator % 58
                if !quotient.isEmpty || digit != 0 { quotient.append(UInt8(digit)) }
            }
            encoded.append(alphabet[remainder])
            number = quotient.isEmpty ? [0] : quotient
        }
        let payload = String(encoded.reversed())
        return "c4" + String(repeating: "1", count: max(0, 88 - payload.count)) + payload
    }
}
