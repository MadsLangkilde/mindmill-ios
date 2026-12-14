import Foundation

/// A factory that opens pull requests but leaves completing them to the user asks for a review of each open one
/// (`waits.kind: review`), answered with `factory.review`. Only on Macs with `factoryReview`.
public enum FactoryReview {
    public static let kind = "review"
    public static let action = "factory.review"

    public enum Decision: String, CaseIterable, Sendable {
        case approve, changes, claude, others

        public var title: String {
            switch self {
            case .approve: return "Approve and complete"
            case .changes: return "Ask for changes"
            case .claude: return "Review with Claude"
            case .others: return "Someone else reviews it"
            }
        }

        /// What shows in place of the buttons while the Mac hasn't answered.
        public var pendingText: String {
            switch self {
            case .approve: return "Approving…"
            case .changes: return "Sending your changes…"
            case .claude: return "Starting a review with Claude…"
            case .others: return "Leaving it to someone else…"
            }
        }
    }

    public static func available(_ features: Set<String>) -> Bool { features.contains(MacFeature.factoryReview) }

    /// Whether the card's wait gets the review buttons; without `factoryReview` only its text shows.
    public static func answerable(_ waits: FactoryBoard.Waits?, features: Set<String>) -> Bool {
        waits?.isReview == true && available(features)
    }

    /// Ask for changes needs a line saying what should change.
    public static func canSend(note: String) -> Bool { !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// What `factory.review` gets; nil for changes without a note.
    public static func params(factory: String, workItem: Int, decision: Decision, note: String? = nil) -> JSONObject? {
        var p = jsonOf(("factory", factory), ("work_item", workItem), ("decision", decision.rawValue))
        if decision == .changes {
            let n = (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !n.isEmpty else { return nil }
            p["note"] = .string(n)
        }
        return p
    }

    /// The review session a `claude` decision started, to open.
    public static func session(_ outcome: ActionOutcome) -> String? {
        guard outcome.ok, let s = outcome.data.text("session"), !s.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return s
    }
}
