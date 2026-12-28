// Copyright (C) 2026 YAi. All rights reserved.
import Foundation
import zlib

enum Gzip {
    static func decompress(_ data: Data) throws -> Data {
        guard data.count >= 2, data[data.startIndex] == 0x1F, data[data.startIndex + 1] == 0x8B else {
            return data
        }
        guard data.count <= Int(UInt32.max) else { throw URLError(.dataLengthExceedsMaximum) }
        var stream = z_stream()
        var status = inflateInit2_(&stream, 15 + 32, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard status == Z_OK else { throw URLError(.cannotDecodeContentData) }
        defer { inflateEnd(&stream) }

        var output = Data()
        let chunk = 64 * 1024
        try data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: Bytef.self).baseAddress else {
                throw URLError(.cannotDecodeContentData)
            }
            stream.next_in = UnsafeMutablePointer(mutating: base)
            stream.avail_in = uInt(data.count)
            var buffer = [UInt8](repeating: 0, count: chunk)
            repeat {
                let produced: Int = buffer.withUnsafeMutableBytes { out in
                    stream.next_out = out.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(chunk)
                    status = inflate(&stream, Z_NO_FLUSH)
                    return chunk - Int(stream.avail_out)
                }
                if produced > 0 {
                    guard output.count + produced <= 256 * 1024 * 1024 else { throw URLError(.dataLengthExceedsMaximum) }
                    output.append(contentsOf: buffer.prefix(produced))
                }
                if status == Z_STREAM_END { break }
                if status != Z_OK { throw URLError(.cannotDecodeContentData) }
            } while stream.avail_out == 0 || stream.avail_in > 0
        }
        guard status == Z_STREAM_END else { throw URLError(.cannotDecodeContentData) }
        return output
    }
}
