import SwiftUI
import AppKit

struct NewNotePickerView: View {
    @Bindable var store: DopamineStore
    var onClose: () -> Void

    @State private var notes: [AppleNoteSummary] = []
    @State private var selectedID: String?
    @State private var query = ""
    @State private var isLoading = false
    @State private var loadFailed = false
    @State private var previewText = ""
    @State private var previewLoading = false
    @State private var importingID: String?
    @State private var importFailed = false
    @State private var hasLoadedOnce = false

    private var filteredNotes: [AppleNoteSummary] {
        guard !query.isEmpty else { return notes }
        return notes.filter {
            $0.title.localizedCaseInsensitiveContains(query) ||
            $0.folder.localizedCaseInsensitiveContains(query)
        }
    }

    private var selectedNote: AppleNoteSummary? {
        guard let selectedID else { return nil }
        return notes.first { $0.id == selectedID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            blankNoteRow
            Divider()
            existingNotesSection
        }
        .frame(minWidth: 640, minHeight: 520)
        .preferredColorScheme(.dark)
        .task {
            let notesRunning = await store.isAppleNotesRunning()
            if store.settings.syncAppleNotes || notesRunning {
                await reload()
            }
        }
        .task(id: selectedID) { await loadPreview() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tr("picker.title"))
                .font(.system(size: 18, weight: .semibold))
            Text(tr("picker.subtitle"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }

    private var blankNoteRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "plus.circle.fill")
                .font(.system(size: 20))
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("picker.blank"))
                    .font(.system(size: 13, weight: .semibold))
                Text(tr("picker.blank_detail"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(tr("picker.blank")) {
                store.createNote()
                onClose()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var existingNotesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(tr("picker.existing_section"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    Task { await reload() }
                } label: {
                    Label(tr("picker.refresh"), systemImage: "arrow.clockwise")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .disabled(isLoading)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(tr("picker.search_placeholder"), text: $query)
                    .textFieldStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(.horizontal, 16)

            if isLoading {
                ProgressView(tr("picker.loading"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !hasLoadedOnce {
                VStack(spacing: 10) {
                    Image(systemName: "note.text")
                        .font(.system(size: 22))
                        .foregroundStyle(.secondary)
                    Text(tr("picker.load_hint"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 360)
                    Button(tr("picker.load_button")) {
                        Task { await reload() }
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(20)
            } else if loadFailed {
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 22))
                        .foregroundStyle(.orange)
                    Text(tr("picker.error"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 360)
                    Button(tr("picker.retry")) {
                        Task { await reload() }
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(20)
            } else if notes.isEmpty {
                Text(tr("picker.empty"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HSplitView {
                    List(filteredNotes, selection: $selectedID) { note in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(note.title.isEmpty ? tr("note.untitled") : note.title)
                                .font(.system(size: 12.5, weight: .medium))
                                .lineLimit(1)
                            if !note.folder.isEmpty {
                                Text(tr("picker.in_folder", note.folder))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.vertical, 2)
                        .tag(note.id)
                    }
                    .frame(minWidth: 240, idealWidth: 280)
                    .listStyle(.inset)

                    previewPane
                        .frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private var previewPane: some View {
        if let selectedNote {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(selectedNote.title.isEmpty ? tr("note.untitled") : selectedNote.title)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(2)
                    if !selectedNote.folder.isEmpty {
                        Text(tr("picker.in_folder", selectedNote.folder))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(14)
                Divider()
                ScrollView {
                    if previewLoading {
                        ProgressView()
                            .frame(maxWidth: .infinity, minHeight: 120)
                    } else {
                        Text(previewText.isEmpty ? tr("picker.preview_empty") : previewText)
                            .font(.system(size: 12.5))
                            .foregroundStyle(previewText.isEmpty ? .secondary : .primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    if importFailed {
                        Text(tr("picker.import_error"))
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                    }
                    HStack {
                        Spacer()
                        Button {
                            Task { await importSelected(selectedNote) }
                        } label: {
                            if importingID == selectedNote.id {
                                ProgressView()
                                    .controlSize(.small)
                                    .frame(width: 16, height: 16)
                            } else {
                                Label(tr("picker.import"), systemImage: "pin")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(importingID != nil)
                    }
                }
                .padding(14)
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "note.text")
                    .font(.system(size: 24))
                    .foregroundStyle(.secondary)
                Text(tr("picker.preview_placeholder"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func reload() async {
        hasLoadedOnce = true
        isLoading = true
        loadFailed = false
        let loaded = await store.listAppleNotesForPicker()
        if let loaded {
            notes = loaded
            if let selectedID, !loaded.contains(where: { $0.id == selectedID }) {
                self.selectedID = nil
            }
        } else {
            notes = []
            loadFailed = true
        }
        isLoading = false
    }

    private func loadPreview() async {
        importFailed = false
        guard let id = selectedID else {
            previewText = ""
            previewLoading = false
            return
        }
        previewLoading = true
        let text = await store.previewAppleNote(id: id)
        guard selectedID == id else { return }
        previewText = text ?? ""
        previewLoading = false
    }

    private func importSelected(_ summary: AppleNoteSummary) async {
        importingID = summary.id
        importFailed = false
        let imported = await store.importAppleNote(summary)
        importingID = nil
        if imported {
            onClose()
        } else {
            importFailed = true
        }
    }
}
