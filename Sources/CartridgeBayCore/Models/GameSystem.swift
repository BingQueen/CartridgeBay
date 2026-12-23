import Foundation

/// A single launch command entry from `es_systems.xml`.
public struct EmulatorCommand: Sendable, Hashable, Identifiable {
    public var id: String
    public let label: String
    public let template: String

    public init(label: String, template: String, id: String? = nil) {
        self.label = label
        self.template = template
        self.id = id ?? (label.isEmpty ? template : "\(label)::\(template)")
    }

    /// Returns `true` when this launch command invokes a RetroArch libretro core.
    public var isRetroArchCore: Bool {
        let upper = template.uppercased()
        return upper.contains("%EMULATOR_RETROARCH%") || upper.contains("%CORE_RETROARCH%")
    }

    /// Short localized tag indicating whether this command runs through RetroArch or a standalone emulator.
    public var sourceBadgeTitle: String {
        isRetroArchCore
            ? CartridgeBayL10n.tr("emulator.source.retroarch", "RetroArch 核心")
            : CartridgeBayL10n.tr("emulator.source.standalone", "独立模拟器")
    }

    /// Human-readable label with explicit source suffix for pickers and menus (without mutating ES-DE's `label`).
    public var displayLabelWithSource: String {
        "\(label) · \(sourceBadgeTitle)"
    }
}

/// System/console definition parsed from `es_systems.xml`.
public struct GameSystem: Sendable, Hashable, Identifiable {
    public var id: String { name }
    public let name: String
    public let fullName: String
    public let romDirectory: URL
    /// Lowercased file extensions with leading dot (e.g. `.sfc`, `.chd`).
    public let extensions: Set<String>
    public let commands: [EmulatorCommand]
    public let platform: String
    public let theme: String

    public init(
        name: String,
        fullName: String,
        romDirectory: URL,
        extensions: Set<String>,
        commands: [EmulatorCommand],
        platform: String = "",
        theme: String = ""
    ) {
        self.name = name
        self.fullName = fullName.isEmpty ? name.uppercased() : fullName
        self.romDirectory = romDirectory.standardizedFileURL
        self.extensions = Set(extensions.map { ext in
            let lowered = ext.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return lowered.hasPrefix(".") ? lowered : ".\(lowered)"
        })
        self.commands = commands
        self.platform = platform
        self.theme = theme.isEmpty ? name : theme
    }

    /// Selects the preferred command matching `preferredLabel`, otherwise falls back to the first command.
    public func defaultCommand(preferredLabel: String? = nil) -> EmulatorCommand? {
        if let preferredLabel, !preferredLabel.isEmpty {
            if let exact = commands.first(where: { $0.label == preferredLabel }) {
                return exact
            }
            if let caseInsensitive = commands.first(where: {
                $0.label.caseInsensitiveCompare(preferredLabel) == .orderedSame
            }) {
                return caseInsensitive
            }
        }
        return commands.first
    }
}
