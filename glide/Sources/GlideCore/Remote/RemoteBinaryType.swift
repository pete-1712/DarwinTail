import Foundation

/// Active binary WebSocket frame tags between Glide Mac host and remote PWA.
/// Legacy tile-diff tags (`0x01` fullJPEG, `0x02` tilePatch) are archived in git (`dictate-p4-verified`).
public enum RemoteBinaryType: UInt8, Sendable {
    case videoConfig = 0x03
    case videoChunk = 0x04
    case clientPCM16 = 0x10
    case macAudioOut = 0x11
    case clientPCM16Seq = 0x12
}

extension Data {
    mutating func appendBE(_ value: UInt16) {
        var be = value.bigEndian
        Swift.withUnsafeBytes(of: &be) { append(contentsOf: $0) }
    }

    mutating func appendBE(_ value: UInt32) {
        var be = value.bigEndian
        Swift.withUnsafeBytes(of: &be) { append(contentsOf: $0) }
    }
}
