import Foundation

/// What changing a call's type does (`refile.py plan`): shown before anything changes.
struct RefilePlan: Decodable, Equatable {
    struct Choice: Decodable, Hashable { var value: String; var label: String }
    var ok: Bool
    var error: String
    var needsChoice: Bool
    var choices: [Choice]
    /// none, type (only its type), move, trash, file (filed again from the start)
    var action: String
    var lines: [String]
    var warning: String

    static func failed(_ why: String) -> RefilePlan {
        RefilePlan(ok: false, error: why, needsChoice: false, choices: [], action: "none", lines: [], warning: "")
    }
}

/// The owner picked a new type for a call on Home: the confirm card's state.
struct RefileAsk: Identifiable, Equatable {
    var id = UUID()
    let call: CallItem
    let type: String
    /// "shared" or "private" for a type that asks where it goes.
    var choice: String?
    var plan: RefilePlan?
}
