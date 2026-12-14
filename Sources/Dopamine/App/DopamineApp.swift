import SwiftUI
import AppKit
import Carbon.HIToolbox

@main
struct DopamineMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = DopamineStore()
    private var edgeController: EdgePanelController?
    private var searchWindow: NSWindow?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenuBar()
        edgeController = EdgePanelController(
            store: store,
            openSearchWindow: { [weak self] in self?.showSearchWindow() }
        )
        registerGlobalHotKeys()
    }

    private func registerGlobalHotKeys() {
        let hk = GlobalHotKeyManager.shared

        // Option + A : Toggle drawer
        hk.register(id: 1, keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(optionKey)) { [weak self] in
            self?.store.toggleDrawer()
        }

        // Ctrl + Option + Space : Dictee vocale locale
        hk.register(id: 2, keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey)) { [weak self] in
            self?.store.triggerGlobalDictation()
        }

        // Option + N : Nouvelle note
        hk.register(id: 3, keyCode: UInt32(kVK_ANSI_N), modifiers: UInt32(optionKey)) { [weak self] in
            self?.store.createNote()
        }
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem?.button {
            button.image = NSImage(systemSymbolName: "rectangle.righthalf.inset.filled", accessibilityDescription: "Dopamine")
        }

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Ouvrir / Fermer (Option+A)", action: #selector(toggleAction), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Nouvelle note (Option+N)", action: #selector(newNoteAction), keyEquivalent: "n"))
        menu.addItem(NSMenuItem(title: "Rechercher & Reglages...", action: #selector(openSearchAction), keyEquivalent: ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quitter Dopamine", action: #selector(quitAction), keyEquivalent: "q"))
        statusItem?.menu = menu
    }

    @objc private func toggleAction() {
        store.toggleDrawer()
    }

    @objc private func newNoteAction() {
        store.createNote()
    }

    @objc private func openSearchAction() {
        showSearchWindow()
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }

    private func showSearchWindow() {
        if let existing = searchWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let view = SearchWindowView(store: store) { [weak self] in
            self?.edgeController?.reposition(animated: true)
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 500),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Dopamine"
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        searchWindow = window
    }
}
