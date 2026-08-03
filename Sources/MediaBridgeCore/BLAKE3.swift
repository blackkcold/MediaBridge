import Foundation

/// Portable BLAKE3 implementation used for restart checkpoints and cache identities.
/// The final delivery proof remains the full-file XXH64/SHA-256 destination readback.
public struct BLAKE3: Sendable {
    private static let outputLength = 32
    private static let blockLength = 64
    private static let chunkLength = 1_024
    private static let chunkStart: UInt32 = 1
    private static let chunkEnd: UInt32 = 2
    private static let parent: UInt32 = 4
    private static let root: UInt32 = 8
    private static let iv: [UInt32] = [
        0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
        0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19
    ]
    private static let messagePermutation = [2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8]

    private var chunkState = ChunkState(chunkCounter: 0)
    private var cvStack: [[UInt32]] = []

    public init() {}

    public mutating func update(_ data: Data) {
        var offset = 0
        while offset < data.count {
            if chunkState.length == Self.chunkLength {
                let chunkCV = chunkState.output().chainingValue()
                let totalChunks = chunkState.chunkCounter + 1
                addChunkChainingValue(chunkCV, totalChunks: totalChunks)
                chunkState = ChunkState(chunkCounter: totalChunks)
            }
            let wanted = min(Self.chunkLength - chunkState.length, data.count - offset)
            chunkState.update(data.subdata(in: offset..<(offset + wanted)))
            offset += wanted
        }
    }

    public mutating func finalize() -> Data {
        var output = chunkState.output()
        for leftCV in cvStack.reversed() {
            output = Self.parentOutput(left: leftCV, right: output.chainingValue())
        }
        return output.rootBytes(count: Self.outputLength)
    }

    public static func hash(_ data: Data) -> Data {
        var hasher = BLAKE3()
        hasher.update(data)
        return hasher.finalize()
    }

    public static func hex(_ data: Data) -> String {
        hash(data).map { String(format: "%02x", $0) }.joined()
    }

    public static func hashFile(at url: URL, chunkSize: Int = 4 * 1_024 * 1_024) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = BLAKE3()
        while true {
            guard let data = try handle.read(upToCount: chunkSize), !data.isEmpty else { break }
            hasher.update(data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private mutating func addChunkChainingValue(_ newCV: [UInt32], totalChunks: UInt64) {
        var cv = newCV
        var chunks = totalChunks
        while chunks & 1 == 0 {
            cv = Self.parentOutput(left: cvStack.removeLast(), right: cv).chainingValue()
            chunks >>= 1
        }
        cvStack.append(cv)
    }

    private static func parentOutput(left: [UInt32], right: [UInt32]) -> Output {
        Output(inputCV: iv, blockWords: left + right, counter: 0, blockLength: UInt32(blockLength), flags: parent)
    }

    private struct ChunkState: Sendable {
        var chainingValue = BLAKE3.iv
        let chunkCounter: UInt64
        var block = Data()
        var blocksCompressed = 0

        var length: Int { blocksCompressed * BLAKE3.blockLength + block.count }
        var startFlag: UInt32 { blocksCompressed == 0 ? BLAKE3.chunkStart : 0 }

        mutating func update(_ input: Data) {
            var offset = 0
            while offset < input.count {
                if block.count == BLAKE3.blockLength {
                    let words = BLAKE3.words(from: block)
                    chainingValue = Array(BLAKE3.compress(
                        chainingValue: chainingValue,
                        blockWords: words,
                        counter: chunkCounter,
                        blockLength: UInt32(BLAKE3.blockLength),
                        flags: startFlag
                    ).prefix(8))
                    blocksCompressed += 1
                    block.removeAll(keepingCapacity: true)
                }
                let wanted = min(BLAKE3.blockLength - block.count, input.count - offset)
                block.append(input.subdata(in: offset..<(offset + wanted)))
                offset += wanted
            }
        }

        func output() -> Output {
            Output(
                inputCV: chainingValue,
                blockWords: BLAKE3.words(from: block),
                counter: chunkCounter,
                blockLength: UInt32(block.count),
                flags: startFlag | BLAKE3.chunkEnd
            )
        }
    }

    private struct Output: Sendable {
        let inputCV: [UInt32]
        let blockWords: [UInt32]
        let counter: UInt64
        let blockLength: UInt32
        let flags: UInt32

        func chainingValue() -> [UInt32] {
            Array(BLAKE3.compress(
                chainingValue: inputCV,
                blockWords: blockWords,
                counter: counter,
                blockLength: blockLength,
                flags: flags
            ).prefix(8))
        }

        func rootBytes(count: Int) -> Data {
            var result = Data()
            var outputBlockCounter: UInt64 = 0
            while result.count < count {
                let words = BLAKE3.compress(
                    chainingValue: inputCV,
                    blockWords: blockWords,
                    counter: outputBlockCounter,
                    blockLength: blockLength,
                    flags: flags | BLAKE3.root
                )
                for word in words {
                    var littleEndian = word.littleEndian
                    withUnsafeBytes(of: &littleEndian) { result.append(contentsOf: $0) }
                }
                outputBlockCounter += 1
            }
            return result.prefix(count)
        }
    }

    private static func words(from data: Data) -> [UInt32] {
        var padded = data
        if padded.count < blockLength { padded.append(Data(repeating: 0, count: blockLength - padded.count)) }
        var result: [UInt32] = []
        result.reserveCapacity(16)
        for offset in stride(from: 0, to: blockLength, by: 4) {
            let byte0 = UInt32(padded[offset])
            let byte1 = UInt32(padded[offset + 1]) << 8
            let byte2 = UInt32(padded[offset + 2]) << 16
            let byte3 = UInt32(padded[offset + 3]) << 24
            result.append(byte0 | byte1 | byte2 | byte3)
        }
        return result
    }

    private static func compress(
        chainingValue: [UInt32],
        blockWords: [UInt32],
        counter: UInt64,
        blockLength: UInt32,
        flags: UInt32
    ) -> [UInt32] {
        var state = chainingValue + Array(iv.prefix(4)) + [
            UInt32(truncatingIfNeeded: counter), UInt32(truncatingIfNeeded: counter >> 32), blockLength, flags
        ]
        var message = blockWords
        for _ in 0..<7 {
            round(&state, message)
            message = messagePermutation.map { message[$0] }
        }
        for index in 0..<8 {
            state[index] ^= state[index + 8]
            state[index + 8] ^= chainingValue[index]
        }
        return state
    }

    private static func round(_ state: inout [UInt32], _ message: [UInt32]) {
        g(&state, 0, 4, 8, 12, message[0], message[1])
        g(&state, 1, 5, 9, 13, message[2], message[3])
        g(&state, 2, 6, 10, 14, message[4], message[5])
        g(&state, 3, 7, 11, 15, message[6], message[7])
        g(&state, 0, 5, 10, 15, message[8], message[9])
        g(&state, 1, 6, 11, 12, message[10], message[11])
        g(&state, 2, 7, 8, 13, message[12], message[13])
        g(&state, 3, 4, 9, 14, message[14], message[15])
    }

    private static func g(
        _ state: inout [UInt32], _ a: Int, _ b: Int, _ c: Int, _ d: Int, _ x: UInt32, _ y: UInt32
    ) {
        state[a] = state[a] &+ state[b] &+ x
        state[d] = rotateRight(state[d] ^ state[a], 16)
        state[c] = state[c] &+ state[d]
        state[b] = rotateRight(state[b] ^ state[c], 12)
        state[a] = state[a] &+ state[b] &+ y
        state[d] = rotateRight(state[d] ^ state[a], 8)
        state[c] = state[c] &+ state[d]
        state[b] = rotateRight(state[b] ^ state[c], 7)
    }

    private static func rotateRight(_ value: UInt32, _ count: UInt32) -> UInt32 {
        (value >> count) | (value << (32 - count))
    }
}
