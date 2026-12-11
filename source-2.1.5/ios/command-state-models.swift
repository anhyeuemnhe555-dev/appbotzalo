import Foundation

@main
struct CommandStateModelChecks {
    static func main() throws {
        let payload = """
        {"groups":[
          {"id":"1","name":"Nhóm A","states":[
            {"key":"chantuc","label":"Chặn lời tục","enabled":true},
            {"key":".kick","label":"Báo khi kick","enabled":false},
            {"key":"future","label":"Lệnh mới","enabled":true}]},
          {"id":"2","states":[{"key":"chantuc","label":"Chặn lời tục","enabled":false}]},
          {"id":"3","name":"   ","states":[]}
        ]}
        """
        let decoder = JSONDecoder()
        let decoded = try decoder.decode(CommandStateSnapshot.self, from: Data(payload.utf8))
        precondition(decoded.groups.count == 3)
        let first = decoded.groups[0], second = decoded.groups[1], third = decoded.groups[2]
        precondition(first.title == "Nhóm A")
        precondition(first.enabledCount == 2 && second.enabledCount == 0)
        precondition(first.visibleStates(enabledOnly: true).map(\.id) == ["chantuc", "future"])
        precondition(first.visibleStates(enabledOnly: false).map(\.command) == [".chantuc", ".kick", ".future"])
        precondition(first.states[1].title == "Báo khi kick")
        precondition(second.title == "Nhóm 2" && third.title == "Nhóm 3" && third.states.isEmpty)
        let on = payload.replacingOccurrences(of: "\"enabled\":false", with: "\"enabled\":true")
        let refreshed = try decoder.decode(CommandStateSnapshot.self, from: Data(on.utf8))
        precondition(refreshed.groups[0].enabledCount == 3 && refreshed.groups[1].enabledCount == 1)
        let empty = try decoder.decode(CommandStateSnapshot.self, from: Data(#"{"groups":[]}"#.utf8))
        precondition(empty.groups.isEmpty)
        for invalid in [
            "{}",
            payload.replacingOccurrences(of: "\"enabled\":true", with: "\"enable\":true"),
            payload.replacingOccurrences(of: "\"enabled\":true", with: "\"enabled\":\"true\""),
            payload.replacingOccurrences(of: "\"future\"", with: "\"!CHANTUC\""),
            payload.replacingOccurrences(of: "\"3\"", with: "\"1\"")
        ] {
            precondition((try? decoder.decode(CommandStateSnapshot.self, from: Data(invalid.utf8))) == nil)
        }
        print("COMMAND_STATE_MODEL_CHECKS_OK")
    }
}
