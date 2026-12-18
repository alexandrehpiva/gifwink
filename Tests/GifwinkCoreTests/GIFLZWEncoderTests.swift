import Testing

@testable import GifwinkCore

@Suite("LZW encoder")
struct GIFLZWEncoderTests {
    /// The 10x10 sample image from the GIF89a specification appendix.
    static let specIndices: [UInt8] = {
        let rows: [([UInt8], Int)] = [
            ([1, 1, 1, 1, 1, 2, 2, 2, 2, 2], 3),
            ([1, 1, 1, 0, 0, 0, 0, 2, 2, 2], 2),
            ([2, 2, 2, 0, 0, 0, 0, 1, 1, 1], 2),
            ([2, 2, 2, 2, 2, 1, 1, 1, 1, 1], 3),
        ]
        var indices = [UInt8]()
        for (row, repeats) in rows {
            for _ in 0..<repeats { indices += row }
        }
        return indices
    }()

    static let specCompressed: [UInt8] = [
        0x8C, 0x2D, 0x99, 0x87, 0x2A, 0x1C, 0xDC, 0x33, 0xA0, 0x02, 0x75, 0xEC, 0x95, 0xFA, 0xA8, 0xDE,
        0x60, 0x8C, 0x04, 0x91, 0x4C, 0x01,
    ]

    private func roundTrip(_ indices: [UInt8], minimumCodeSize: Int) -> [UInt8]? {
        let packed = LZWEncoder.compress(indices, minimumCodeSize: minimumCodeSize)
        return ReferenceLZW.decode(packed, minimumCodeSize: minimumCodeSize)
    }

    @Test(
        "Given the specification stream, when decoded by the reference decoder, then it yields the sample indices"
    )
    func referenceDecoderMatchesSpecVector() {
        #expect(ReferenceLZW.decode(Self.specCompressed, minimumCodeSize: 2) == Self.specIndices)
    }

    @Test("Given the specification sample, when compressed, then the bytes equal the specification stream")
    func encoderMatchesSpecVector() {
        #expect(LZWEncoder.compress(Self.specIndices, minimumCodeSize: 2) == Self.specCompressed)
    }

    @Test("Given the specification sample, when compressed and decoded, then indices survive")
    func specRoundTrip() {
        #expect(roundTrip(Self.specIndices, minimumCodeSize: 2) == Self.specIndices)
    }

    @Test("Given a single colour image, when compressed and decoded, then indices survive")
    func singleColourRoundTrip() {
        let indices = [UInt8](repeating: 5, count: 5000)
        #expect(roundTrip(indices, minimumCodeSize: 3) == indices)
    }

    @Test("Given one and two pixel inputs, when compressed and decoded, then indices survive")
    func tinyInputs() {
        #expect(roundTrip([3], minimumCodeSize: 2) == [3])
        #expect(roundTrip([1, 1], minimumCodeSize: 2) == [1, 1])
        #expect(roundTrip([], minimumCodeSize: 2) == [])
    }

    @Test(
        "Given long pseudo-random data, when compressed, then the 4096 entry table resets and data survives")
    func tableResetRoundTrip() {
        for minimumCodeSize in [2, 4, 8] {
            let alphabet = 1 << minimumCodeSize
            var state: UInt64 = 0x1234_5678
            let indices: [UInt8] = (0..<200_000).map { _ in
                state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return UInt8(truncatingIfNeeded: Int(state >> 33) % alphabet)
            }
            let packed = LZWEncoder.compress(indices, minimumCodeSize: minimumCodeSize)
            let clearCount = clearCodeCount(in: packed, minimumCodeSize: minimumCodeSize)
            #expect(clearCount > 1, "table never reset for min code size \(minimumCodeSize)")
            #expect(ReferenceLZW.decode(packed, minimumCodeSize: minimumCodeSize) == indices)
        }
    }

    @Test("Given structured data with long runs, when compressed, then it is smaller and survives")
    func structuredRoundTrip() {
        let indices: [UInt8] = (0..<60_000).map { UInt8(($0 / 37 + $0 / 1000) % 16) }
        let packed = LZWEncoder.compress(indices, minimumCodeSize: 4)
        #expect(packed.count < indices.count / 4)
        #expect(ReferenceLZW.decode(packed, minimumCodeSize: 4) == indices)
    }

    @Test(
        "Given a stream over 255 bytes, when framed, then sub-blocks hold at most 255 bytes and end with zero"
    )
    func subBlockFraming() {
        let payload = (0..<700).map { UInt8($0 % 251) }
        let framed = LZWEncoder.subBlocks(of: payload)
        var cursor = 0
        var rebuilt = [UInt8]()
        var lengths = [Int]()
        while framed[cursor] != 0 {
            let length = Int(framed[cursor])
            lengths.append(length)
            rebuilt += framed[cursor + 1..<cursor + 1 + length]
            cursor += 1 + length
        }
        #expect(lengths == [255, 255, 190])
        #expect(rebuilt == payload)
        #expect(cursor == framed.count - 1)
    }

    /// Counts clear codes by replaying the stream, independent of the encoder internals.
    private func clearCodeCount(in data: [UInt8], minimumCodeSize: Int) -> Int {
        let clearCode = 1 << minimumCodeSize
        let endCode = clearCode + 1
        var codeSize = minimumCodeSize + 1
        var tableCount = clearCode + 2
        var first = true
        var clears = 0
        var bitPosition = 0
        while bitPosition + codeSize <= data.count * 8 {
            var code = 0
            for bit in 0..<codeSize {
                let position = bitPosition + bit
                if data[position / 8] >> UInt8(position % 8) & 1 == 1 { code |= 1 << bit }
            }
            bitPosition += codeSize
            if code == clearCode {
                clears += 1
                tableCount = clearCode + 2
                codeSize = minimumCodeSize + 1
                first = true
                continue
            }
            if code == endCode { break }
            if !first && tableCount < 4096 { tableCount += 1 }
            first = false
            if tableCount == 1 << codeSize && codeSize < 12 { codeSize += 1 }
        }
        return clears
    }
}
