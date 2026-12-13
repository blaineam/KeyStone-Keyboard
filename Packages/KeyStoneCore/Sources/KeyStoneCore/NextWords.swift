// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// The words that most often follow a word. Reads lines of "previous<TAB>next next next" sorted by the previous word in byte
/// order. The file is searched in place, never parsed into a dictionary, so it costs no launch time and almost no memory.
public struct NextWords: Sendable {
    private let data: Data
    public init(data: Data = Data()) { self.data = data }
    public init(text: String) { self.data = Data(text.utf8) }

    public func next(after word: String) -> [String] {
        let key = Array(word.lowercased().utf8)
        guard !key.isEmpty, !data.isEmpty else { return [] }
        return data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) -> [String] in
            let n = buf.count
            func lineStart(_ i: Int) -> Int { var j = i; while j > 0, buf[j - 1] != 10 { j -= 1 }; return j }
            /// <0 when the line's word sorts before the key, 0 on a match, >0 after. Also returns where the line ends.
            func compare(_ start: Int) -> (Int, Int) {
                var i = start, k = 0, order = 0
                while i < n, buf[i] != 9, buf[i] != 10 {
                    if order == 0 { order = k < key.count ? Int(buf[i]) - Int(key[k]) : 1 }
                    i += 1; k += 1
                }
                if order == 0, k < key.count { order = -1 }
                let tab = i
                while i < n, buf[i] != 10 { i += 1 }
                return (order, order == 0 ? tab : i)
            }
            var lo = 0, hi = n
            while lo < hi {
                let start = lineStart(lo + (hi - lo) / 2)
                let (order, at) = compare(start)
                if order == 0 {
                    var end = at; while end < n, buf[end] != 10 { end += 1 }
                    guard at < end else { return [] }
                    let line = String(decoding: UnsafeRawBufferPointer(rebasing: buf[(at + 1)..<end]), as: UTF8.self)
                    return line.split(separator: " ").map(String.init)
                }
                if order < 0 { lo = at + 1 } else { hi = start }
            }
            return []
        }
    }
}
