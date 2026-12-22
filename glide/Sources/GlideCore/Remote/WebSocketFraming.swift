import CryptoKit
import Foundation

public struct RemoteHTTPRequest: Sendable {
    public var method: String
    public var target: String
    public var path: String
    public var query: [String: String]
    public var headers: [String: String]
    public var body: Data

    public func header(_ name: String) -> String? {
        headers[name.lowercased()]
    }

    public func queryItem(_ name: String) -> String? {
        query[name]
    }
}

public enum RemoteHTTPCodec {
    public static let maxHeaderBytes = 32 * 1024
    public static let maxBodyBytes = 2 * 1024 * 1024
    public static let defaultCSP = "default-src 'self'; script-src 'self' 'unsafe-inline' blob:; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; worker-src 'self' blob:; connect-src 'self' ws: wss:; base-uri 'none'; frame-ancestors 'none'; object-src 'none'; form-action 'self'"
    private static let wsMagicGUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

    public static func parse(_ data: Data) -> (request: RemoteHTTPRequest, consumed: Int)? {
        let sep = Data("\r\n\r\n".utf8)
        guard let range = data.range(of: sep) else {
            return nil
        }
        guard range.lowerBound <= maxHeaderBytes else { return nil }
        let headerData = data[..<range.lowerBound]
        guard let headerStr = String(data: headerData, encoding: .utf8) else { return nil }
        let lines = headerStr.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ", maxSplits: 2)
        guard parts.count >= 2 else { return nil }

        let method = String(parts[0]).uppercased()
        let target = String(parts[1])

        var path = target
        var query: [String: String] = [:]
        if let qIdx = target.firstIndex(of: "?") {
            path = String(target[..<qIdx])
            let rawQ = String(target[target.index(after: qIdx)...])
            for pair in rawQ.split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                let k = String(kv[0]).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? String(kv[0])
                let v = kv.count > 1
                    ? (String(kv[1]).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? String(kv[1]))
                    : ""
                query[k] = v
            }
        }

        var headers: [String: String] = [:]
        var contentLengthCount = 0
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let k = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if k == "transfer-encoding" {
                return nil
            }
            if k == "content-length" {
                contentLengthCount += 1
                if contentLengthCount > 1 { return nil }
                guard !v.isEmpty, v.utf8.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) else { return nil }
            }
            headers[k] = v
        }

        let contentLength: Int
        if let rawCL = headers["content-length"] {
            guard let parsedCL = Int(rawCL), parsedCL >= 0, parsedCL <= maxBodyBytes else { return nil }
            contentLength = parsedCL
        } else {
            contentLength = 0
        }
        let bodyStart = range.upperBound
        guard data.count >= bodyStart + contentLength else { return nil }
        let body = contentLength > 0 ? Data(data[bodyStart..<(bodyStart + contentLength)]) : Data()

        let req = RemoteHTTPRequest(method: method, target: target, path: path, query: query, headers: headers, body: body)
        return (req, bodyStart + contentLength)
    }

    public static func hasBadFraming(_ buffer: Data) -> String? {
        let sep = Data("\r\n\r\n".utf8)
        guard let range = buffer.range(of: sep), range.lowerBound <= maxHeaderBytes else {
            return nil
        }
        guard let headerStr = String(data: buffer[..<range.lowerBound], encoding: .utf8) else {
            return "Invalid HTTP header encoding."
        }
        let lines = headerStr.components(separatedBy: "\r\n")
        guard let requestLine = lines.first,
              requestLine.split(separator: " ", maxSplits: 2).count >= 2 else {
            return "Malformed HTTP request line."
        }
        var contentLengthCount = 0
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let k = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if k == "transfer-encoding" {
                return "Transfer-Encoding is not supported."
            }
            if k == "content-length" {
                contentLengthCount += 1
                if contentLengthCount > 1 {
                    return "Duplicate Content-Length header."
                }
                guard !v.isEmpty, v.utf8.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }),
                      Int(v) != nil else {
                    return "Invalid Content-Length header."
                }
            }
        }
        return nil
    }

    public static func isPayloadTooLarge(_ buffer: Data) -> Bool {
        if buffer.count > maxHeaderBytes + maxBodyBytes {
            return true
        }
        let sep = Data("\r\n\r\n".utf8)
        guard let range = buffer.range(of: sep) else {
            return buffer.count > maxHeaderBytes
        }
        if range.lowerBound > maxHeaderBytes {
            return true
        }
        guard let headerStr = String(data: buffer[..<range.lowerBound], encoding: .utf8) else {
            return false
        }
        for line in headerStr.components(separatedBy: "\r\n").dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let k = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            if k == "content-length" {
                let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                if !v.isEmpty, v.utf8.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) {
                    guard let len = Int(v) else { return true }
                    if len > maxBodyBytes { return true }
                }
            }
        }
        return false
    }

    public static func matchesETag(header: String?, etag: String) -> Bool {
        guard let header, !header.isEmpty else { return false }
        let normalizedTarget = normalizeETag(etag)
        for rawPart in header.split(separator: ",") {
            let token = rawPart.trimmingCharacters(in: .whitespaces)
            if token == "*" { return true }
            if normalizeETag(token) == normalizedTarget { return true }
        }
        return false
    }

    private static func normalizeETag(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("W/") || s.hasPrefix("w/") {
            s = String(s.dropFirst(2))
        }
        return s
    }

    public static func response(
        status: Int,
        statusText: String? = nil,
        contentType: String = "application/json; charset=utf-8",
        cacheControl: String = "no-store",
        extraHeaders: [(String, String)] = [],
        body: Data = Data()
    ) -> Data {
        let reason = statusText ?? defaultReason(for: status)
        var head = "HTTP/1.1 \(status) \(reason)\r\n"
        if status == 304 {
            // RFC 9110 §15.4.5: 304 MUST NOT contain a message body, Content-Type, or Content-Length.
            head += "Cache-Control: \(cacheControl)\r\n"
            head += "X-Content-Type-Options: nosniff\r\n"
            head += "X-Frame-Options: DENY\r\n"
            head += "Referrer-Policy: no-referrer\r\n"
            head += "Content-Security-Policy: \(defaultCSP)\r\n"
            head += "Connection: close\r\n"
            for (k, v) in extraHeaders {
                head += "\(k): \(v)\r\n"
            }
            head += "\r\n"
            return Data(head.utf8)
        }
        head += "Content-Type: \(contentType)\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Cache-Control: \(cacheControl)\r\n"
        head += "X-Content-Type-Options: nosniff\r\n"
        head += "X-Frame-Options: DENY\r\n"
        head += "Referrer-Policy: no-referrer\r\n"
        head += "Content-Security-Policy: \(defaultCSP)\r\n"
        head += "Connection: close\r\n"
        for (k, v) in extraHeaders {
            head += "\(k): \(v)\r\n"
        }
        head += "\r\n"
        var out = Data(head.utf8)
        out.append(body)
        return out
    }

    public static func websocketAcceptKey(for clientKey: String) -> String {
        let digest = Insecure.SHA1.hash(data: Data((clientKey.trimmingCharacters(in: .whitespaces) + wsMagicGUID).utf8))
        return Data(digest).base64EncodedString()
    }

    public static func websocketUpgradeResponse(acceptKey: String) -> Data {
        let head = [
            "HTTP/1.1 101 Switching Protocols",
            "Upgrade: websocket",
            "Connection: Upgrade",
            "Sec-WebSocket-Accept: \(acceptKey)",
            "",
            "",
        ].joined(separator: "\r\n")
        return Data(head.utf8)
    }

    private static func defaultReason(for status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 204: return "No Content"
        case 304: return "Not Modified"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 413: return "Payload Too Large"
        case 415: return "Unsupported Media Type"
        case 429: return "Too Many Requests"
        case 501: return "Not Implemented"
        default: return "Error"
        }
    }
}

public enum RemoteWSOpcode: UInt8, Sendable {
    case continuation = 0x0
    case text = 0x1
    case binary = 0x2
    case close = 0x8
    case ping = 0x9
    case pong = 0xA
}

public struct RemoteWSFrame: Sendable, Equatable {
    public var fin: Bool
    public var opcode: RemoteWSOpcode
    public var payload: Data
}

public enum RemoteWSCodec {
    public static let maxFrameBytes = 8 * 1024 * 1024

    public enum DecodeResult: Sendable {
        case frame(RemoteWSFrame)
        case incomplete
        case invalid
    }

    /// Decodes a single RFC 6455 WebSocket frame from `buffer` starting at `offset`, advancing `offset` on success.
    /// Does not mutate or compact `buffer`, avoiding O(n²) copies when draining bursts of frames.
    public static func decode(_ buffer: inout Data, offset: inout Int, requireMask: Bool = false) -> DecodeResult {
        guard offset >= 0, offset <= buffer.count else { return .invalid }
        let available = buffer.count - offset
        guard available >= 2 else { return .incomplete }
        let base = buffer.startIndex + offset
        let b0 = buffer[base]
        let b1 = buffer[base + 1]
        // RFC 6455 §5.2: RSV1/2/3 must be 0 when no extension is negotiated.
        guard (b0 & 0x70) == 0 else { return .invalid }
        let fin = (b0 & 0x80) != 0
        guard let opcode = RemoteWSOpcode(rawValue: b0 & 0x0F) else { return .invalid }
        let masked = (b1 & 0x80) != 0
        if requireMask && !masked { return .invalid }
        var length = UInt64(b1 & 0x7F)
        var headerLen = 2

        if length == 126 {
            guard available >= 4 else { return .incomplete }
            length = (UInt64(buffer[base + 2]) << 8) | UInt64(buffer[base + 3])
            headerLen = 4
        } else if length == 127 {
            guard available >= 10 else { return .incomplete }
            var val: UInt64 = 0
            for i in 0..<8 {
                val = (val << 8) | UInt64(buffer[base + 2 + i])
            }
            length = val
            headerLen = 10
        }

        // RFC 6455 §5.5: Control frames must not be fragmented and payload must be <= 125 bytes.
        let isControl = (opcode.rawValue & 0x08) != 0
        if isControl && (!fin || length > 125) { return .invalid }

        guard length <= UInt64(maxFrameBytes) else { return .invalid }
        let maskLen = masked ? 4 : 0
        let total = headerLen + maskLen + Int(length)
        guard available >= total else { return .incomplete }

        var payload = Data(buffer[(base + headerLen + maskLen)..<(base + total)])
        if masked {
            let m0 = buffer[base + headerLen]
            let m1 = buffer[base + headerLen + 1]
            let m2 = buffer[base + headerLen + 2]
            let m3 = buffer[base + headerLen + 3]
            var maskBytes: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) = (m0, m1, m2, m3, m0, m1, m2, m3)
            var mask64: UInt64 = 0
            memcpy(&mask64, &maskBytes, 8)
            let count = payload.count
            payload.withUnsafeMutableBytes { raw in
                guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return }
                var i = 0
                while i + 8 <= count {
                    var word: UInt64 = 0
                    memcpy(&word, ptr + i, 8)
                    word ^= mask64
                    memcpy(ptr + i, &word, 8)
                    i += 8
                }
                while i < count {
                    let mb: UInt8
                    switch i & 3 {
                    case 0: mb = m0
                    case 1: mb = m1
                    case 2: mb = m2
                    default: mb = m3
                    }
                    ptr[i] ^= mb
                    i += 1
                }
            }
        }
        offset += total
        return .frame(RemoteWSFrame(fin: fin, opcode: opcode, payload: payload))
    }

    /// Decodes a single RFC 6455 WebSocket frame from the start of `buffer`, removing consumed bytes on success.
    public static func decode(_ buffer: inout Data, requireMask: Bool = false) -> DecodeResult {
        var offset = 0
        let result = decode(&buffer, offset: &offset, requireMask: requireMask)
        if case .frame = result, offset > 0 {
            buffer.removeSubrange(buffer.startIndex..<(buffer.startIndex + offset))
        }
        return result
    }

    /// Encodes an unmasked server-to-client RFC 6455 frame.
    public static func encode(opcode: RemoteWSOpcode, payload: Data = Data()) -> Data {
        let len = payload.count
        var out = Data(capacity: len + 10)
        out.append(0x80 | opcode.rawValue)
        if len < 126 {
            out.append(UInt8(len))
        } else if len <= Int(UInt16.max) {
            out.append(126)
            out.appendBE(UInt16(len))
        } else {
            out.append(127)
            var be = UInt64(len).bigEndian
            Swift.withUnsafeBytes(of: &be) { out.append(contentsOf: $0) }
        }
        out.append(payload)
        return out
    }
}
