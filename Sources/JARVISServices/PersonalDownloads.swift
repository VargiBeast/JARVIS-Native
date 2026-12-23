import Foundation
import JARVISCore

/// Only regular, top-level files in the explicitly reviewed Downloads folder.
public enum PersonalDownloads {
    public struct Item: Equatable, Sendable {
        public let name: String
        public let group: String
        public let bytes: UInt64
        public let modified: Date
    }
    public struct Plan: Sendable {
        public let folder: URL
        public let items: [Item]
    }
    private static var manager: FileManager { .default }
    private static func attributes(_ url: URL) throws -> [FileAttributeKey: Any] {
        try manager.attributesOfItem(atPath: url.path)
    }
    private static func realDirectory(_ url: URL) throws {
        guard try attributes(url)[.type] as? FileAttributeType == .typeDirectory,
              url.standardizedFileURL.resolvingSymlinksInPath() == url.standardizedFileURL else {
            throw CocoaError(.fileReadNoPermission)
        }
    }
    private static func file(_ url: URL, group: String) throws -> Item? {
        let a = try attributes(url)
        guard a[.type] as? FileAttributeType == .typeRegular,
              let modified = a[.modificationDate] as? Date,
              let size = a[.size] as? NSNumber else { return nil }
        return Item(name: url.lastPathComponent, group: group, bytes: size.uint64Value, modified: modified)
    }
    public static func preview(folder: URL) async throws -> Plan {
        let root = folder.standardizedFileURL
        try realDirectory(root)
        let urls = try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        var items: [Item] = []
        for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }).prefix(2000) {
            try Task.checkCancellation()
            guard let group = DownloadsGrouping.category(url.lastPathComponent),
                  let item = try? file(url, group: group) else { continue }
            items.append(item)
            if items.count == 100 { break }
        }
        return Plan(folder: root, items: items)
    }
    public static func apply(_ plan: Plan) async throws -> [String] {
        let root = plan.folder
        try realDirectory(root)
        guard plan.items.count <= 100 else { throw CocoaError(.fileWriteNoPermission) }
        // A new dedicated folder for each batch prevents collisions with user folders.
        let destination = root.appendingPathComponent("JARVIS Organized " + String(UUID().uuidString.prefix(8)), isDirectory: true)
        try manager.createDirectory(at: destination, withIntermediateDirectories: false)
        var outcomes = ["Folder: " + destination.lastPathComponent]
        for item in plan.items {
            if Task.isCancelled { outcomes.append("Cancelled; remaining files stayed in Downloads."); break }
            do {
                guard DownloadsGrouping.category(item.name) == item.group else { throw CocoaError(.fileWriteNoPermission) }
                let source = root.appendingPathComponent(item.name)
                guard try file(source, group: item.group) == item else {
                    outcomes.append("Skipped changed file: " + item.name); continue
                }
                try realDirectory(root); try realDirectory(destination)
                let group = destination.appendingPathComponent(item.group, isDirectory: true)
                if !manager.fileExists(atPath: group.path) { try manager.createDirectory(at: group, withIntermediateDirectories: false) }
                try realDirectory(group)
                let target = group.appendingPathComponent(item.name)
                guard !manager.fileExists(atPath: target.path) else { outcomes.append("Skipped existing: " + item.name); continue }
                try manager.moveItem(at: source, to: target) // never overwrite or delete
                outcomes.append("Moved " + item.name + " → " + item.group)
            } catch { outcomes.append("Skipped " + item.name + ": " + error.localizedDescription) }
        }
        return outcomes
    }
    public static func containsFile(folder: URL, name: String) async throws -> Bool {
        guard PersonalJob.safeFilename(name) else { return false }
        try realDirectory(folder.standardizedFileURL)
        let candidate = folder.appendingPathComponent(name)
        do { return try attributes(candidate)[.type] as? FileAttributeType == .typeRegular }
        catch let error as NSError where error.domain == NSCocoaErrorDomain && (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError) { return false }
    }
}
