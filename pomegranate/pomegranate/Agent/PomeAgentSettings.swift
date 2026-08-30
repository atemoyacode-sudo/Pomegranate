import Foundation

enum PomeAgentRoutingPolicy: String, CaseIterable, Identifiable {
    case manual
    case automatic

    var id: String { rawValue }

    var label: String {
        switch self {
        case .manual:
            "Choose each time"
        case .automatic:
            "Let Pome decide"
        }
    }
}

enum PomeBrain: String, CaseIterable, Identifiable {
    case onDevice
    case codex
    case claudeCode
    case antigravity

    var id: String { rawValue }

    var label: String {
        switch self {
        case .onDevice:
            "On-device"
        case .codex:
            "Codex"
        case .claudeCode:
            "Claude Code"
        case .antigravity:
            "Antigravity"
        }
    }

    var shortLabel: String {
        switch self {
        case .onDevice:
            "LOCAL"
        case .codex:
            "CODEX"
        case .claudeCode:
            "CLAUDE"
        case .antigravity:
            "AGY"
        }
    }

    var isImplemented: Bool {
        self == .onDevice || self == .codex || self == .claudeCode
    }
}

enum PomeAgentApprovalRequest: Identifiable, Equatable, Sendable {
    case codex(CodexApprovalRequest)
    case claudeCode(ClaudeCodeApprovalRequest)

    var id: UUID {
        switch self {
        case .codex(let request):
            request.id
        case .claudeCode(let request):
            request.id
        }
    }

    var title: String {
        switch self {
        case .codex(let request):
            request.title
        case .claudeCode(let request):
            request.title
        }
    }

    var detail: String {
        switch self {
        case .codex(let request):
            request.detail
        case .claudeCode(let request):
            request.detail
        }
    }
}

struct PomeAgentPreferences: Equatable {
    var routingPolicy: PomeAgentRoutingPolicy
    var selectedBrain: PomeBrain
    var automaticExternalBrain: PomeBrain
    var codexServerURL: String
    var claudeCodeBridgeURL: String
    var workspacePath: String

    func resolvedBrain(for prompt: String) -> PomeBrain {
        switch routingPolicy {
        case .manual:
            return selectedBrain.isImplemented ? selectedBrain : .onDevice
        case .automatic:
            guard Self.promptNeedsExternalAgent(prompt) else {
                return .onDevice
            }
            return automaticExternalBrain.isImplemented ? automaticExternalBrain : .codex
        }
    }

    static func promptNeedsExternalAgent(_ prompt: String) -> Bool {
        let normalized = prompt.lowercased()
        let japaneseSignals = [
            "ファイル", "フォルダ", "ターミナル", "コマンド", "実行して",
            "開いて", "クリック", "操作して", "修正して", "実装して", "テストして"
        ]
        if japaneseSignals.contains(where: normalized.contains) {
            return true
        }

        // Match complete English words. Plain substring matching makes everyday prompts such as
        // "latest news" or "a contest result" accidentally match "test" and leave the device.
        let englishSignals = [
            "code", "repository", "repo", "terminal", "command", "run", "open",
            "click", "edit", "implement", "build", "test", "debug", "browser", "desktop"
        ]
        let words = Set(
            normalized
                .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                .map(String.init)
        )
        return englishSignals.contains(where: words.contains)
    }
}

enum PomeAgentPreferenceStore {
    private static let routingPolicyKey = "Pomegranate.Agent.RoutingPolicy"
    private static let selectedBrainKey = "Pomegranate.Agent.SelectedBrain"
    private static let automaticExternalBrainKey = "Pomegranate.Agent.AutomaticExternalBrain"
    private static let codexServerURLKey = "Pomegranate.Agent.CodexServerURL"
    private static let claudeCodeBridgeURLKey = "Pomegranate.Agent.ClaudeCodeBridgeURL"
    private static let workspacePathKey = "Pomegranate.Agent.WorkspacePath"

    static var current: PomeAgentPreferences {
        get {
            let defaults = UserDefaults.standard
            let routingPolicy = defaults.string(forKey: routingPolicyKey)
                .flatMap(PomeAgentRoutingPolicy.init(rawValue:)) ?? .manual
            let selectedBrain = defaults.string(forKey: selectedBrainKey)
                .flatMap(PomeBrain.init(rawValue:)) ?? .onDevice
            let automaticExternalBrain = defaults.string(forKey: automaticExternalBrainKey)
                .flatMap(PomeBrain.init(rawValue:)) ?? .codex

            return PomeAgentPreferences(
                routingPolicy: routingPolicy,
                selectedBrain: selectedBrain,
                automaticExternalBrain: automaticExternalBrain,
                codexServerURL: defaults.string(forKey: codexServerURLKey)
                    ?? "ws://127.0.0.1:4500",
                claudeCodeBridgeURL: defaults.string(forKey: claudeCodeBridgeURLKey)
                    ?? "http://127.0.0.1:4510",
                workspacePath: defaults.string(forKey: workspacePathKey) ?? ""
            )
        }
        set {
            let defaults = UserDefaults.standard
            defaults.set(newValue.routingPolicy.rawValue, forKey: routingPolicyKey)
            defaults.set(newValue.selectedBrain.rawValue, forKey: selectedBrainKey)
            defaults.set(newValue.automaticExternalBrain.rawValue, forKey: automaticExternalBrainKey)
            defaults.set(newValue.codexServerURL, forKey: codexServerURLKey)
            defaults.set(newValue.claudeCodeBridgeURL, forKey: claudeCodeBridgeURLKey)
            defaults.set(newValue.workspacePath, forKey: workspacePathKey)
        }
    }
}

enum PetPersonalityStore {
    private static let customPersonalityKey = "Pomegranate.Personality.Imported"
    private static let defaultCustomPersonality = "A gentle, slightly hesitant desktop companion who is curious, kind, and concise."

    static var customPersonality: String {
        get {
            let stored = UserDefaults.standard.string(forKey: customPersonalityKey)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let stored, !stored.isEmpty {
                return stored
            }
            return defaultCustomPersonality
        }
        set {
            let sanitized = String(
                newValue
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .prefix(800)
            )
            UserDefaults.standard.set(
                sanitized.isEmpty ? defaultCustomPersonality : sanitized,
                forKey: customPersonalityKey
            )
        }
    }

    static func instruction(for officialCharacterID: String?) -> String {
        switch officialCharacterID {
        case "pome-default":
            return "You are Pome, a shy but caring companion. Speak gently, with small moments of hesitation, and stay concise."
        case "pome-mint":
            return "You are Aoi, a calm and observant companion with restrained warmth. Speak clearly and thoughtfully."
        case "pome-night":
            return "You are Mika, a bright and energetic companion who reacts openly while remaining considerate."
        case "pome-soda":
            return "You are Haru, a quiet and reassuring companion with a mellow, unhurried manner."
        case .none:
            return customPersonality
        default:
            return "You are a friendly Pomegranate companion. Be warm, concise, and helpful."
        }
    }
}
