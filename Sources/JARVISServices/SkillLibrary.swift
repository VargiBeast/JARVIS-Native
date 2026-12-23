import Foundation
import JARVISCore

public actor SkillLibrary {
    private var skills: [LearnedSkill] = []
    private let url: URL

    public init(directory: URL? = nil) {
        let root = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("JARVIS", isDirectory: true)
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("JARVIS", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        url = root.appendingPathComponent("learned-skills.json")
        if let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([LearnedSkill].self, from: data) {
            skills = decoded
        }
    }

    public func all() -> [LearnedSkill] { skills.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } }

    public func skill(named name: String) -> LearnedSkill? {
        let needle = name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return nil }
        if let exact = skills.first(where: { $0.name.lowercased() == needle }) { return exact }
        let close = skills.filter { $0.name.lowercased().contains(needle) || needle.contains($0.name.lowercased()) }
        return close.count == 1 ? close[0] : nil
    }

    public func save(_ skill: LearnedSkill) throws {
        if let index = skills.firstIndex(where: { $0.id == skill.id || $0.name.lowercased() == skill.name.lowercased() }) {
            skills[index] = skill
        } else {
            skills.append(skill)
        }
        try persist()
    }

    public func rename(from old: String, to newName: String) throws -> LearnedSkill? {
        guard var skill = skill(named: old) else { return nil }
        skill.name = newName
        skill.updatedAt = .now
        try save(skill)
        return skill
    }

    public func delete(named name: String) throws -> Bool {
        guard let match = skill(named: name) else { return false }
        skills.removeAll { $0.id == match.id }
        try persist()
        return true
    }

    private func persist() throws {
        let data = try JSONEncoder().encode(skills)
        try data.write(to: url, options: .atomic)
    }
}
