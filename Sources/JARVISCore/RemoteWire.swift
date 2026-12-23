import Foundation
import Network

/// Length-prefixed messages over one connection, shared by the Mac and the iPhone.
public enum RemoteWire {
    /// Fixed, so a phone away from home can reach the Mac over a private network such as Tailscale.
    public static let port: UInt16 = 47_811
    public static let replyLimit = 70_000

    public static func read(_ connection: NWConnection, count: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, error in
                if let error { continuation.resume(throwing: error) }
                else if let data, data.count == count { continuation.resume(returning: data) }
                else { continuation.resume(throwing: PairingError.closed) }
            }
        }
    }
    public static func write(_ data: Data, to connection: NWConnection) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }
    public static func frame(_ data: Data) -> Data {
        let length = UInt32(data.count)
        return Data([UInt8((length >> 24) & 255), UInt8((length >> 16) & 255), UInt8((length >> 8) & 255), UInt8(length & 255)]) + data
    }
    public static func readFrame(_ connection: NWConnection, limit: Int) async throws -> Data {
        let length = try await read(connection, count: 4).reduce(0) { ($0 << 8) | Int($1) }
        guard (28...limit).contains(length) else { throw PairingError.crypto }
        return try await read(connection, count: length)
    }
}
