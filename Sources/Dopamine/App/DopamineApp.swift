import SwiftUI
import AppKit
import Carbon.HIToolbox

@main
struct DopamineMain {
    private static var delegate: AppDelegate?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        Self.delegate = delegate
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
        setupMainMenu()
        setupMenuBar()
        edgeController = EdgePanelController(
            store: store,
            openSearchWindow: { [weak self] in self?.showSearchWindow() }
        )
        registerGlobalHotKeys()
        NotificationCenter.default.addObserver(
            forName: .dopamineLanguageDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.setupMainMenu()
            self?.setupMenuBar()
        }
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

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        let quitItem = NSMenuItem(title: tr("menu.quit"), action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        appMenu.addItem(quitItem)
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: tr("menu.edit"))
        editMenu.addItem(NSMenuItem(title: tr("menu.undo"), action: Selector(("undo:")), keyEquivalent: "z"))
        let redoItem = NSMenuItem(title: tr("menu.redo"), action: Selector(("redo:")), keyEquivalent: "z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: tr("menu.cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: tr("menu.copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: tr("menu.paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: tr("menu.select_all"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: tr("menu.window"))
        windowMenu.addItem(NSMenuItem(title: tr("menu.close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }

    private func setupMenuBar() {
        if let existing = statusItem {
            NSStatusBar.system.removeStatusItem(existing)
            statusItem = nil
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item
        if let button = item.button {
            let image = NSImage(systemSymbolName: "rectangle.righthalf.inset.filled", accessibilityDescription: "Dopamine")
            image?.isTemplate = true
            button.image = image
        }

        let menu = NSMenu()
        let toggleItem = NSMenuItem(title: tr("menu.toggle_drawer"), action: #selector(toggleAction), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)
        let newNoteItem = NSMenuItem(title: tr("menu.new_note"), action: #selector(newNoteAction), keyEquivalent: "n")
        newNoteItem.target = self
        menu.addItem(newNoteItem)
        let searchItem = NSMenuItem(title: tr("menu.search_settings"), action: #selector(openSearchAction), keyEquivalent: ",")
        searchItem.target = self
        menu.addItem(searchItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: tr("menu.quit"), action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        item.menu = menu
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
