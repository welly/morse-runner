// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, you can obtain one at https://mozilla.org/MPL/2.0/.
import Foundation

/// Writes 16-bit mono sound to a file as it is made.
public final class WavWriter {
    private let file: FileHandle
    public let url: URL
    private var byteCount = 0

    public init(url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.header(bytes: 0).write(to: url)
        self.url = url
        file = try FileHandle(forWritingTo: url)
        try file.seekToEnd()
    }

    private static func header(bytes: Int) -> Data {
        var data = Data()
        func add(_ text: String) { data.append(contentsOf: text.utf8) }
        func add32(_ value: Int) { withUnsafeBytes(of: UInt32(value).littleEndian) { data.append(contentsOf: $0) } }
        func add16(_ value: Int) { withUnsafeBytes(of: UInt16(value).littleEndian) { data.append(contentsOf: $0) } }
        add("RIFF"); add32(36 + bytes); add("WAVEfmt "); add32(16); add16(1); add16(1)
        add32(Audio.sampleRate); add32(Audio.sampleRate * 2); add16(2); add16(16); add("data"); add32(bytes)
        return data
    }

    public func write(_ samples: [Float]) throws {
        let values = samples.map { Int16(max(-1, min(1, $0)) * 32767).littleEndian }
        let data = values.withUnsafeBytes { Data($0) }
        try file.write(contentsOf: data)
        byteCount += data.count
    }

    /// Fills in the length and closes the file.
    public func finish() throws {
        try file.seek(toOffset: 0)
        try file.write(contentsOf: Self.header(bytes: byteCount))
        try file.close()
    }
}
