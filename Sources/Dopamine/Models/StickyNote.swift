import Foundation
import SwiftUI
import Carbon.HIToolbox

enum ScreenEdge: String, Codable, CaseIterable, Identifiable {
    case right, left, top, bottom
    var id: String { rawValue }

    var label: String {
        switch self {
        case .right: return tr("edge.right")
        case .left: return tr("edge.left")
        case .top: return tr("edge.top")
        case .bottom: return tr("edge.bottom")
        }
    }

    var isVertical: Bool { self == .left || self == .right }

    static let sideEdges: [ScreenEdge] = [.left, .right]
}

enum NoteAccent: String, Codable, CaseIterable, Identifiable {
    case amber, cobalt, emerald, coral, slate, orchid
    var id: String { rawValue }

    var color: Color {
        switch self {
        case .amber:   return Color(red: 0.96, green: 0.67, blue: 0.22)
        case .cobalt:  return Color(red: 0.28, green: 0.56, blue: 0.98)
        case .emerald: return Color(red: 0.22, green: 0.78, blue: 0.56)
        case .coral:   return Color(red: 0.94, green: 0.42, blue: 0.36)
        case .slate:   return Color(red: 0.62, green: 0.67, blue: 0.76)
        case .orchid:  return Color(red: 0.75, green: 0.45, blue: 0.92)
        }
    }
}

enum TaskPriority: String, Codable, CaseIterable, Identifiable {
    case none, low, medium, high
    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return tr("task.priority.none")
        case .low: return tr("task.priority.low")
        case .medium: return tr("task.priority.medium")
        case .high: return tr("task.priority.high")
        }
    }

    var tint: Color {
        switch self {
        case .none: return .white.opacity(0.45)
        case .low: return Color(red: 0.42, green: 0.66, blue: 0.98)
        case .medium: return Color(red: 0.96, green: 0.67, blue: 0.22)
        case .high: return Color(red: 0.94, green: 0.42, blue: 0.36)
        }
    }

    var eventKitValue: Int {
        switch self {
        case .none: return 0
        case .low: return 9
        case .medium: return 5
        case .high: return 1
        }
    }

    init(eventKitPriority: Int) {
        switch eventKitPriority {
        case 1...4: self = .high
        case 5: self = .medium
        case 6...9: self = .low
        default: self = .none
        }
    }
}

struct TaskItem: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var isCompleted: Bool = false
    var dueDate: Date? = nil
    var ekIdentifier: String? = nil
    var priority: TaskPriority = .none

    enum CodingKeys: String, CodingKey {
        case id, title, isCompleted, dueDate, ekIdentifier, priority
    }

    init(
        id: UUID = UUID(),
        title: String,
        isCompleted: Bool = false,
        dueDate: Date? = nil,
        ekIdentifier: String? = nil,
        priority: TaskPriority = .none
    ) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.dueDate = dueDate
        self.ekIdentifier = ekIdentifier
        self.priority = priority
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        isCompleted = try container.decodeIfPresent(Bool.self, forKey: .isCompleted) ?? false
        dueDate = try container.decodeIfPresent(Date.self, forKey: .dueDate)
        ekIdentifier = try container.decodeIfPresent(String.self, forKey: .ekIdentifier)
        priority = try container.decodeIfPresent(TaskPriority.self, forKey: .priority) ?? .none
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encode(isCompleted, forKey: .isCompleted)
        try container.encodeIfPresent(dueDate, forKey: .dueDate)
        try container.encodeIfPresent(ekIdentifier, forKey: .ekIdentifier)
        try container.encode(priority, forKey: .priority)
    }

    var isDue: Bool {
        guard !isCompleted, let due = dueDate else { return false }
        return due <= Date()
    }
}

struct SyncConflict: Codable, Equatable {
    var remoteBody: String
    var detectedAt: Date = Date()
}

struct NoteViewportState: Codable, Equatable, Sendable {
    var scrollY: Double = 0
    var selectionLocation: Int = 0
    var selectionLength: Int = 0
}

struct StickyNote: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var body: String = ""
    var rtfData: Data? = nil
    var tasks: [TaskItem] = []
    var accent: NoteAccent = .cobalt
    var isPinned: Bool = false
    var isArchived: Bool = false
    var updatedAt: Date = Date()
    var savedViewport: NoteViewportState? = nil

    // Metadata Apple Notes
    var appleNoteID: String? = nil
    var lastSyncedBodyHash: String? = nil
    var lastSyncedRemoteBodyHash: String? = nil
    var lastSyncedRemoteStamp: String? = nil
    var lastSyncedTitleHash: String? = nil
    var conflict: SyncConflict? = nil

    var hasDueReminder: Bool {
        tasks.contains { $0.isDue }
    }
}

struct HotKeyBinding: Codable, Equatable, Sendable {
    var key: String
    var keyCode: UInt32?
    var carbonModifiers: UInt32

    init(key: String, keyCode: UInt32? = nil, carbonModifiers: UInt32) {
        self.key = key.lowercased()
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }

    var isOptionLetterOnly: Bool {
        let mask = carbonModifiers & UInt32(cmdKey | optionKey | controlKey | shiftKey)
        return mask == UInt32(optionKey) && key.count == 1 && key.first?.isLetter == true
    }

    var displayLabel: String {
        var parts: [String] = []
        if (carbonModifiers & UInt32(controlKey)) != 0 { parts.append("Ctrl") }
        if (carbonModifiers & UInt32(optionKey)) != 0 { parts.append("Option") }
        if (carbonModifiers & UInt32(shiftKey)) != 0 { parts.append("Shift") }
        if (carbonModifiers & UInt32(cmdKey)) != 0 { parts.append("Cmd") }
        parts.append(Self.displayKeyName(for: key))
        return parts.joined(separator: " + ")
    }

    static func displayKeyName(for key: String) -> String {
        switch key.lowercased() {
        case " ", "space": return tr("shortcut.key.space")
        case "return", "enter": return "Return"
        case "tab": return "Tab"
        case "escape", "esc": return tr("shortcut.escape")
        default: return key.uppercased()
        }
    }
}

struct ShortcutSettings: Codable, Equatable, Sendable {
    var toggleDrawer: HotKeyBinding
    var dictation: HotKeyBinding
    var newNote: HotKeyBinding

    static let `default` = ShortcutSettings(
        toggleDrawer: HotKeyBinding(key: "a", keyCode: nil, carbonModifiers: UInt32(optionKey)),
        dictation: HotKeyBinding(key: "space", keyCode: UInt32(kVK_Space), carbonModifiers: UInt32(controlKey | optionKey)),
        newNote: HotKeyBinding(key: "n", keyCode: nil, carbonModifiers: UInt32(controlKey | optionKey))
    )

    init(
        toggleDrawer: HotKeyBinding = ShortcutSettings.default.toggleDrawer,
        dictation: HotKeyBinding = ShortcutSettings.default.dictation,
        newNote: HotKeyBinding = ShortcutSettings.default.newNote
    ) {
        self.toggleDrawer = toggleDrawer
        self.dictation = dictation
        self.newNote = newNote
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        toggleDrawer = try container.decodeIfPresent(HotKeyBinding.self, forKey: .toggleDrawer) ?? Self.default.toggleDrawer
        dictation = try container.decodeIfPresent(HotKeyBinding.self, forKey: .dictation) ?? Self.default.dictation
        newNote = try container.decodeIfPresent(HotKeyBinding.self, forKey: .newNote) ?? Self.default.newNote
    }
}

enum DrawerSize: String, Codable, CaseIterable, Identifiable, Sendable {
    case compact, medium, large
    var id: String { rawValue }

    var label: String {
        switch self {
        case .compact: return tr("settings.general.drawer_size.compact")
        case .medium: return tr("settings.general.drawer_size.medium")
        case .large: return tr("settings.general.drawer_size.large")
        }
    }

    var drawerWidth: CGFloat {
        switch self {
        case .compact: return 310
        case .medium: return 344
        case .large: return 430
        }
    }

    var openPanelWidth: CGFloat {
        drawerWidth + 56
    }

    var openPanelHeight: CGFloat {
        switch self {
        case .compact: return 460
        case .medium: return 550
        case .large: return 680
        }
    }
}

enum MultiMonitorMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case outerEdges, primaryOnly, allScreens
    var id: String { rawValue }

    var label: String {
        switch self {
        case .outerEdges: return tr("settings.general.monitor_mode.outer")
        case .primaryOnly: return tr("settings.general.monitor_mode.primary")
        case .allScreens: return tr("settings.general.monitor_mode.all")
        }
    }
}

struct AppSettings: Codable {
    var edge: ScreenEdge = .right
    var syncAppleNotes: Bool = false
    var syncAppleReminders: Bool = false
    var hoverToOpen: Bool = true
    var edgeRevealDelay: Double = 0
    var edgeHideDelay: Double = 0
    var pinnedAutoHideDelay: Double = 60
    var launchAtLogin: Bool = false
    var fontSize: Double = 13.5
    var language: AppLanguage = .system
    var appleGlassStyle: Bool = false
    var shortcuts: ShortcutSettings = .default
    var drawerSize: DrawerSize = .medium
    var multiMonitorMode: MultiMonitorMode = .outerEdges

    enum CodingKeys: String, CodingKey {
        case edge, syncAppleNotes, syncAppleReminders, hoverToOpen, edgeRevealDelay, edgeHideDelay, pinnedAutoHideDelay, launchAtLogin, fontSize, language, appleGlassStyle, shortcuts, drawerSize, multiMonitorMode
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedEdge = try container.decodeIfPresent(ScreenEdge.self, forKey: .edge) ?? .right
        edge = decodedEdge.isVertical ? decodedEdge : .right
        syncAppleNotes = try container.decodeIfPresent(Bool.self, forKey: .syncAppleNotes) ?? false
        syncAppleReminders = try container.decodeIfPresent(Bool.self, forKey: .syncAppleReminders) ?? false
        hoverToOpen = try container.decodeIfPresent(Bool.self, forKey: .hoverToOpen) ?? true
        let decodedDelay = try container.decodeIfPresent(Double.self, forKey: .edgeRevealDelay) ?? 0
        edgeRevealDelay = min(max(decodedDelay, 0), 5)
        let decodedHideDelay = try container.decodeIfPresent(Double.self, forKey: .edgeHideDelay) ?? 0
        edgeHideDelay = min(max(decodedHideDelay, 0), 5)
        let decodedPinnedDelay = try container.decodeIfPresent(Double.self, forKey: .pinnedAutoHideDelay) ?? 60
        pinnedAutoHideDelay = min(max(decodedPinnedDelay, 5), 300)
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        fontSize = try container.decodeIfPresent(Double.self, forKey: .fontSize) ?? 13.5
        language = try container.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .system
        appleGlassStyle = try container.decodeIfPresent(Bool.self, forKey: .appleGlassStyle) ?? false
        shortcuts = try container.decodeIfPresent(ShortcutSettings.self, forKey: .shortcuts) ?? .default
        drawerSize = try container.decodeIfPresent(DrawerSize.self, forKey: .drawerSize) ?? .medium
        multiMonitorMode = try container.decodeIfPresent(MultiMonitorMode.self, forKey: .multiMonitorMode) ?? .outerEdges
    }
}

struct VaultPayload: Codable {
    var notes: [StickyNote]
    var settings: AppSettings
}
