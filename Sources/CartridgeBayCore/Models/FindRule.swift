import Foundation

/// Rule types supported by ES-DE's `es_find_rules.xml`.
public enum FindRuleType: String, Sendable, Hashable {
    case systempath
    case staticpath
    case corepath
    case other

    public init(xmlValue: String) {
        switch xmlValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "systempath":
            self = .systempath
        case "staticpath":
            self = .staticpath
        case "corepath":
            self = .corepath
        default:
            self = .other
        }
    }
}

/// Ordered list of lookup entries inside a `<rule type="...">` node.
public struct FindRuleGroup: Sendable, Hashable {
    public let type: FindRuleType
    public let entries: [String]

    public init(type: FindRuleType, entries: [String]) {
        self.type = type
        self.entries = entries
    }
}

/// Merged emulator and core discovery rules parsed from `es_find_rules.xml`.
public struct FindRuleSet: Sendable, Equatable {
    /// Keyed by uppercase emulator name (e.g. `RETROARCH`, `DOLPHIN`).
    public var emulators: [String: [FindRuleGroup]]
    /// Keyed by uppercase core set name (e.g. `RETROARCH`).
    public var cores: [String: [FindRuleGroup]]

    public init(
        emulators: [String: [FindRuleGroup]] = [:],
        cores: [String: [FindRuleGroup]] = [:]
    ) {
        self.emulators = emulators
        self.cores = cores
    }

    public func emulatorRules(named name: String) -> [FindRuleGroup] {
        emulators[name.uppercased()] ?? []
    }

    public func coreRules(named name: String) -> [FindRuleGroup] {
        cores[name.uppercased()] ?? []
    }

    /// Merges `override` rules on top of `self`, replacing matching keys.
    public func merging(override: FindRuleSet) -> FindRuleSet {
        var merged = self
        for (key, value) in override.emulators {
            merged.emulators[key.uppercased()] = value
        }
        for (key, value) in override.cores {
            merged.cores[key.uppercased()] = value
        }
        return merged
    }
}
