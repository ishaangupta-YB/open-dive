import Foundation

/// Server-sent events, decoded as bytes arrive. Any split is fine, including inside a character.
struct SSEParser {
    private var line: [UInt8] = []
    private var data: [UInt8] = []
    private var hasData = false
    private var afterCR = false

    /// Returns the data of each event completed by these bytes. The event name is dropped: every
    /// provider repeats it inside the data.
    mutating func read(_ bytes: Data) -> [Data] {
        var events: [Data] = []
        for byte in bytes {
            defer { afterCR = byte == 0x0D }
            if byte == 0x0A, afterCR { continue }
            guard byte == 0x0A || byte == 0x0D else { line.append(byte); continue }
            if line.isEmpty {
                if hasData { events.append(Data(data)) }
                data = []
                hasData = false
            } else if line.starts(with: Array("data:".utf8)) {
                var value = line.dropFirst(5)
                if value.first == 0x20 { value = value.dropFirst() }
                if hasData { data.append(0x0A) }
                data += value
                hasData = true
            }
            line = []
        }
        return events
    }
}
