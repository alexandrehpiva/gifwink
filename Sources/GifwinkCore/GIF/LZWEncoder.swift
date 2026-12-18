import Foundation

/// Variable-width LZW as used by GIF: codes grow from `minimumCodeSize + 1` up to 12 bits,
/// the table is reset with a clear code when it fills, and bits are packed least significant first.
public enum LZWEncoder {
    public static let maximumCodeBits = 12
    public static let minimumCodeSizeRange = 2...8
    public static let maximumSubBlockLength = 255

    private static let tableCapacity = 1 << maximumCodeBits
    private static let hashBits = 13
    private static let emptySlot = UInt32.max

    /// Packed code stream, without sub-block framing. Starts with a clear code and ends with an end code.
    public static func compress(_ indices: [UInt8], minimumCodeSize: Int) -> [UInt8] {
        indices.withUnsafeBufferPointer { compress($0, minimumCodeSize: minimumCodeSize) }
    }

    public static func compress(_ indices: UnsafeBufferPointer<UInt8>, minimumCodeSize: Int) -> [UInt8] {
        precondition(minimumCodeSizeRange.contains(minimumCodeSize), "minimum code size must be 2...8")
        let clearCode = 1 << minimumCodeSize
        let endCode = clearCode + 1
        let firstFreeCode = clearCode + 2

        var packer = BitPacker(capacity: indices.count / 2 + 16)
        var codeBits = minimumCodeSize + 1
        var nextCode = firstFreeCode

        let slotCount = 1 << hashBits
        let keys = UnsafeMutablePointer<UInt32>.allocate(capacity: slotCount)
        let values = UnsafeMutablePointer<UInt16>.allocate(capacity: slotCount)
        defer {
            keys.deallocate()
            values.deallocate()
        }
        keys.initialize(repeating: emptySlot, count: slotCount)
        values.initialize(repeating: 0, count: slotCount)

        packer.put(clearCode, bits: codeBits)
        guard let first = indices.first else {
            packer.put(endCode, bits: codeBits)
            return packer.finish()
        }

        var prefix = Int(first)
        let slotMask = slotCount - 1
        for position in 1..<indices.count {
            let byte = Int(indices[position])
            let key = UInt32(prefix << 8 | byte)
            var slot = Int((key &* 0x9E37_79B1) >> UInt32(32 - hashBits))
            var found = false
            while keys[slot] != emptySlot {
                if keys[slot] == key {
                    found = true
                    break
                }
                slot = (slot + 1) & slotMask
            }
            if found {
                prefix = Int(values[slot])
                continue
            }

            packer.put(prefix, bits: codeBits)
            keys[slot] = key
            values[slot] = UInt16(nextCode)
            let addedCode = nextCode
            nextCode += 1
            // The decoder lags one entry behind, so the width grows once the entry that
            // needs it has been added, not when it is first emitted.
            if addedCode == 1 << codeBits && codeBits < maximumCodeBits {
                codeBits += 1
            }
            prefix = byte

            if nextCode == tableCapacity {
                packer.put(clearCode, bits: codeBits)
                keys.update(repeating: emptySlot, count: slotCount)
                codeBits = minimumCodeSize + 1
                nextCode = firstFreeCode
            }
        }

        packer.put(prefix, bits: codeBits)
        // The decoder adds one more entry after this code, which may widen the end code.
        if nextCode == 1 << codeBits && codeBits < maximumCodeBits {
            codeBits += 1
        }
        packer.put(endCode, bits: codeBits)
        return packer.finish()
    }

    /// Splits `bytes` into GIF data sub-blocks (length byte plus payload) and appends the zero terminator.
    public static func subBlocks(of bytes: [UInt8]) -> [UInt8] {
        var result = [UInt8]()
        result.reserveCapacity(bytes.count + bytes.count / maximumSubBlockLength + 2)
        var offset = 0
        while offset < bytes.count {
            let length = min(maximumSubBlockLength, bytes.count - offset)
            result.append(UInt8(length))
            result.append(contentsOf: bytes[offset..<offset + length])
            offset += length
        }
        result.append(0)
        return result
    }

    /// The image data section of a frame: minimum code size byte followed by framed LZW data.
    public static func imageData(_ indices: UnsafeBufferPointer<UInt8>, minimumCodeSize: Int) -> [UInt8] {
        [UInt8(minimumCodeSize)] + subBlocks(of: compress(indices, minimumCodeSize: minimumCodeSize))
    }

    private struct BitPacker {
        private var bytes = [UInt8]()
        private var buffer: UInt32 = 0
        private var bufferedBits = 0

        init(capacity: Int) {
            bytes.reserveCapacity(capacity)
        }

        @inline(__always)
        mutating func put(_ code: Int, bits: Int) {
            buffer |= UInt32(code) << UInt32(bufferedBits)
            bufferedBits += bits
            while bufferedBits >= 8 {
                bytes.append(UInt8(truncatingIfNeeded: buffer))
                buffer >>= 8
                bufferedBits -= 8
            }
        }

        mutating func finish() -> [UInt8] {
            if bufferedBits > 0 {
                bytes.append(UInt8(truncatingIfNeeded: buffer))
                buffer = 0
                bufferedBits = 0
            }
            return bytes
        }
    }
}
