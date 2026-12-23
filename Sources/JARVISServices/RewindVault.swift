import CryptoKit
import Foundation
import JARVISCore
import Security

/// Encrypted files on this Mac, one per day. The key lives in the Keychain and never leaves this device.
public actor RewindVault {
    private let directory: URL
    private let loadKey: @Sendable () throws -> SymmetricKey
    private var key: SymmetricKey?

    public init(directory: URL? = nil, key: (@Sendable () throws -> SymmetricKey)? = nil) {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        self.directory = directory ?? root.appendingPathComponent("JARVIS/Rewind", isDirectory: true)
        loadKey = key ?? { try RewindKey.load() }
    }

    private func secret() throws -> SymmetricKey {
        if let key { return key }
        let loaded = try loadKey()
        key = loaded
        return loaded
    }
    private func prepare() throws {
        guard !FileManager.default.fileExists(atPath: directory.path) else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Deleted days must not live on in a backup.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = directory
        try? url.setResourceValues(values)
    }
    private func file(_ day: String) -> URL { directory.appendingPathComponent(day + ".day") }
    private var bookFile: URL { directory.appendingPathComponent("book") }

    private func seal(_ moment: RewindMoment, day: String) throws -> Data {
        let box = try AES.GCM.seal(JSONEncoder().encode(moment), using: secret(), authenticating: Data(day.utf8))
        guard let data = box.combined else { throw CocoaError(.coderInvalidValue) }
        var length = UInt32(data.count).bigEndian
        return Data(bytes: &length, count: 4) + data
    }

    public func append(_ moment: RewindMoment, day: String) throws {
        guard RewindTimeline.date(day) != nil else { return }
        try prepare()
        let record = try seal(moment, day: day), url = file(day)
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: record)
    }

    public func moments(_ day: String) throws -> [RewindMoment] {
        guard RewindTimeline.date(day) != nil, let data = try? Data(contentsOf: file(day)) else { return [] }
        let key = try secret()
        var result: [RewindMoment] = [], offset = 0
        while offset + 4 <= data.count {
            let length = data[offset..<(offset + 4)].reduce(0) { $0 << 8 | Int($1) }
            offset += 4
            // A crash can leave half a record at the end.
            guard length > 0, offset + length <= data.count else { break }
            if let box = try? AES.GCM.SealedBox(combined: data.subdata(in: offset..<(offset + length))),
               let plain = try? AES.GCM.open(box, using: key, authenticating: Data(day.utf8)),
               let moment = try? JSONDecoder().decode(RewindMoment.self, from: plain) { result.append(moment) }
            offset += length
        }
        return RewindTimeline.merge(result)
    }

    public func days() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
            .filter { $0.hasSuffix(".day") }.map { String($0.dropLast(4)) }.filter { RewindTimeline.date($0) != nil }.sorted()
    }

    public func moments(from interval: DateInterval?) throws -> [RewindMoment] {
        var result: [RewindMoment] = []
        for day in days() {
            if let interval, let start = RewindTimeline.date(day), start >= interval.end || start.addingTimeInterval(26 * 3600) <= interval.start { continue }
            result += try moments(day).filter { moment in interval.map { moment.at < $0.end && moment.until >= $0.start } ?? true }
        }
        return result
    }

    public func remove(_ matching: @Sendable (RewindMoment) -> Bool, day: String) throws {
        let kept = try moments(day).filter { !matching($0) }
        guard !kept.isEmpty else { try removeDay(day); return }
        var data = Data()
        for moment in kept { data.append(try seal(moment, day: day)) }
        try data.write(to: file(day), options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file(day).path)
    }
    public func removeDay(_ day: String) throws {
        guard FileManager.default.fileExists(atPath: file(day).path) else { return }
        try FileManager.default.removeItem(at: file(day))
    }
    public func prune(keeping: Int, now: Date) {
        for day in RewindTimeline.expired(days(), keeping: keeping, now: now) { try? removeDay(day) }
    }
    public func removeAll() throws {
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
    }

    /// Nil means there is no book yet. An unreadable one throws, so it is never overwritten by mistake.
    public func book() throws -> RewindBook? {
        guard FileManager.default.fileExists(atPath: bookFile.path) else { return nil }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: bookFile))
        return try JSONDecoder().decode(RewindBook.self, from: AES.GCM.open(box, using: secret(), authenticating: Data("book".utf8)))
    }
    public func save(_ book: RewindBook) throws {
        try prepare()
        guard let data = try AES.GCM.seal(JSONEncoder().encode(book), using: secret(), authenticating: Data("book".utf8)).combined else { return }
        try data.write(to: bookFile, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: bookFile.path)
    }
}

enum RewindKey {
    private struct Problem: LocalizedError {
        let status: OSStatus
        var errorDescription: String? { "The Rewind key could not be read from the Keychain (OSStatus \(status))." }
    }
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.jarvis.native.rewind", kSecAttrAccount as String: "timeline-key"]
    }
    static func load() throws -> SymmetricKey {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecSuccess, let data = item as? Data, data.count == 32 { return SymmetricKey(data: data) }
        // Only a missing key is replaced. A locked Keychain must not cost the user their history.
        guard status == errSecItemNotFound else { throw Problem(status: status) }
        let key = SymmetricKey(size: .bits256)
        var new = query
        new[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        new[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let added = SecItemAdd(new as CFDictionary, nil)
        guard added == errSecSuccess else { throw Problem(status: added) }
        return key
    }
}
