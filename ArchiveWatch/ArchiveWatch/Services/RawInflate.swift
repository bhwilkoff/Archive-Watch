import Compression
import Foundation

/// A raw-DEFLATE file unpacked to disk: the catalog and the Studio's indices.
enum RawInflate {
    /// Inflate a raw-DEFLATE file to `dst`, streaming in ~64 KB chunks so peak
    /// memory stays small. The Compression framework advances `src_ptr`/
    /// `src_size` through a STABLE source buffer as it consumes input; we only
    /// refill once a chunk is fully consumed. (Re-binding the source every
    /// iteration silently corrupts well-compressing data — verified against the
    /// real 96 MB DB: byte-identical + PRAGMA integrity_check ok.)
    ///
    /// Every read and write throws (the older `readData` and `write(_:)` raise an
    /// exception Swift cannot catch when the disk is full), and a failure leaves
    /// no file at `dst`.
    static func inflate(src: URL, dst: URL) throws {
        // The published databases unpack to under four times their size.
        let packed = (try FileManager.default.attributesOfItem(atPath: src.path)[.size] as? Int) ?? 0
        let free = try FileManager.default.attributesOfFileSystem(
            forPath: dst.deletingLastPathComponent().path)[.systemFreeSize] as? Int
        if let free, free / 4 < packed { throw CocoaError(.fileWriteOutOfSpace) }

        let input = try FileHandle(forReadingFrom: src)
        FileManager.default.createFile(atPath: dst.path, contents: nil)
        let output = try FileHandle(forWritingTo: dst)
        var finished = false
        defer {
            try? input.close(); try? output.close()
            if !finished { try? FileManager.default.removeItem(at: dst) }
        }

        var stream = compression_stream(
            dst_ptr: UnsafeMutablePointer<UInt8>(bitPattern: -1)!, dst_size: 0,
            src_ptr: UnsafePointer<UInt8>(bitPattern: -1)!, src_size: 0, state: nil)
        guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
                == COMPRESSION_STATUS_OK else {
            throw CocoaError(.fileReadCorruptFile)
        }
        defer { compression_stream_destroy(&stream) }

        let cap = 65_536
        let srcBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: cap)
        let dstBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: cap)
        defer { srcBuf.deallocate(); dstBuf.deallocate() }

        stream.src_size = 0
        var atEOF = false
        var status = COMPRESSION_STATUS_OK
        repeat {
            if stream.src_size == 0 && !atEOF {
                let chunk = try input.read(upToCount: cap) ?? Data()
                if chunk.isEmpty {
                    atEOF = true
                } else {
                    chunk.copyBytes(to: srcBuf, count: chunk.count)
                    stream.src_ptr = UnsafePointer(srcBuf)
                    stream.src_size = chunk.count
                }
            }
            stream.dst_ptr = dstBuf
            stream.dst_size = cap
            status = compression_stream_process(&stream, atEOF ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0)
            let produced = cap - stream.dst_size
            if produced > 0 { try output.write(contentsOf: Data(bytes: dstBuf, count: produced)) }
            if status == COMPRESSION_STATUS_END { break }
            guard status == COMPRESSION_STATUS_OK else { throw CocoaError(.fileReadCorruptFile) }
        } while true
        try output.close()
        finished = true
    }
}
