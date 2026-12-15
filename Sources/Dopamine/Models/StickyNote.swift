import Foundation
import SwiftUI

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

    // Metadata Apple Notes
    var appleNoteID: String? = nil
    var lastSyncedBodyHash: String? = nil
    var lastSyncedTitleHash: String? = nil
    var conflict: SyncConflict? = nil

    var hasDueReminder: Bool {
        tasks.contains { $0.isDue }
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

    enum CodingKeys: String, CodingKey {
        case edge, syncAppleNotes, syncAppleReminders, hoverToOpen, edgeRevealDelay, edgeHideDelay, pinnedAutoHideDelay, launchAtLogin, fontSize, language, appleGlassStyle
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
    }
}

struct VaultPayload: Codable {
    var notes: [StickyNote]
    var settings: AppSettings
}
