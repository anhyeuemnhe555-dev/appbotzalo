import Foundation

struct CommandStateSnapshot: Decodable, Equatable {
    let groups: [CommandStateGroup]

    private enum CodingKeys: String, CodingKey { case groups }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        groups = try container.decode([CommandStateGroup].self, forKey: .groups)
        guard Set(groups.map(\.id)).count == groups.count else {
            throw DecodingError.dataCorruptedError(forKey: .groups, in: container, debugDescription: "Duplicate group identifiers")
        }
    }
}

struct CommandStateGroup: Decodable, Equatable, Identifiable {
    let id: String
    let name: String?
    let states: [CommandToggleState]

    private enum CodingKeys: String, CodingKey { case id, name, states }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        states = try container.decode([CommandToggleState].self, forKey: .states)
        guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: container, debugDescription: "Empty group identifier")
        }
        guard Set(states.map(\.id)).count == states.count, states.allSatisfy({ !$0.id.isEmpty }) else {
            throw DecodingError.dataCorruptedError(forKey: .states, in: container, debugDescription: "Invalid or duplicate command keys")
        }
    }

    var title: String {
        let providedName = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return providedName.isEmpty ? "Nhóm \(id)" : providedName
    }

    var enabledCount: Int { states.filter(\.enabled).count }
    func visibleStates(enabledOnly: Bool) -> [CommandToggleState] {
        enabledOnly ? states.filter(\.enabled) : states
    }
}

struct CommandToggleState: Decodable, Equatable, Identifiable {
    let key: String
    let label: String
    let enabled: Bool

    var id: String {
        String(key.trimmingCharacters(in: .whitespacesAndNewlines)
            .drop(while: { $0 == "." || $0 == "!" })).lowercased()
    }

    var command: String { "." + id }
    var title: String {
        let value = label.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? command : value
    }
}
