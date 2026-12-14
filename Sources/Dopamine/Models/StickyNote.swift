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

struct TaskItem: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var isCompleted: Bool = false
    var dueDate: Date? = nil
    var ekIdentifier: String? = nil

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
    var fontSize: Double = 13.5
    var language: AppLanguage = .system

    enum CodingKeys: String, CodingKey {
        case edge, syncAppleNotes, syncAppleReminders, hoverToOpen, fontSize, language
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        edge = try container.decodeIfPresent(ScreenEdge.self, forKey: .edge) ?? .right
        syncAppleNotes = try container.decodeIfPresent(Bool.self, forKey: .syncAppleNotes) ?? false
        syncAppleReminders = try container.decodeIfPresent(Bool.self, forKey: .syncAppleReminders) ?? false
        hoverToOpen = try container.decodeIfPresent(Bool.self, forKey: .hoverToOpen) ?? true
        fontSize = try container.decodeIfPresent(Double.self, forKey: .fontSize) ?? 13.5
        language = try container.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .system
    }
}

struct VaultPayload: Codable {
    var notes: [StickyNote]
    var settings: AppSettings
}
