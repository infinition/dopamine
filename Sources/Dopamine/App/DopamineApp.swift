import SwiftUI
import AppKit
import Carbon.HIToolbox

@main
@MainActor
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

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = DopamineStore()
    private let observerBag = NotificationObserverBag()
    private var edgeController: EdgePanelController?
    private var searchWindow: NSWindow?
    private var newNoteWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var edgeLeftItem: NSMenuItem?
    private var edgeRightItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        setupMenuBar()
        edgeController = EdgePanelController(
            store: store,
            openSearchWindow: { [weak self] in self?.showSearchWindow() },
            openNewNotePicker: { [weak self] in self?.showNewNotePickerWindow() }
        )
        registerGlobalHotKeys()
        store.refreshLaunchAtLoginStatus()

        let langToken = NotificationCenter.default.addObserver(
            forName: .dopamineLanguageDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.setupMainMenu()
                self?.setupMenuBar()
                self?.newNoteWindow?.title = tr("picker.title")
            }
        }
        observerBag.add(langToken)

        let shortcutToken = NotificationCenter.default.addObserver(
            forName: .dopamineShortcutsDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.registerGlobalHotKeys()
                self?.setupMenuBar()
            }
        }
        observerBag.add(shortcutToken)

        let layoutToken = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.registerGlobalHotKeys()
            }
        }
        observerBag.add(layoutToken, to: DistributedNotificationCenter.default())
    }

    func applicationWillTerminate(_ notification: Notification) {
        GlobalHotKeyManager.shared.unregisterAll()
        store.flushPersist()
    }

    private func registerGlobalHotKeys() {
        let hk = GlobalHotKeyManager.shared
        let shortcuts = store.settings.shortcuts

        hk.register(id: 1, binding: shortcuts.toggleDrawer) { [weak self] in
            self?.store.toggleDrawer()
        }

        hk.register(id: 2, binding: shortcuts.dictation) { [weak self] in
            self?.store.triggerGlobalDictation()
        }

        hk.register(id: 3, binding: shortcuts.newNote) { [weak self] in
            self?.showNewNotePickerWindow()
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

        let shortcuts = store.settings.shortcuts
        let menu = NSMenu()
        let toggleItem = NSMenuItem(
            title: tr("menu.toggle_drawer", shortcuts.toggleDrawer.displayLabel),
            action: #selector(toggleAction),
            keyEquivalent: ""
        )
        toggleItem.target = self
        menu.addItem(toggleItem)
        let newNoteItem = NSMenuItem(
            title: tr("menu.new_note", shortcuts.newNote.displayLabel),
            action: #selector(newNoteAction),
            keyEquivalent: ""
        )
        newNoteItem.target = self
        menu.addItem(newNoteItem)
        let searchItem = NSMenuItem(title: tr("menu.search_settings"), action: #selector(openSearchAction), keyEquivalent: ",")
        searchItem.target = self
        menu.addItem(searchItem)

        let edgeItem = NSMenuItem(title: tr("menu.edge"), action: nil, keyEquivalent: "")
        let edgeMenu = NSMenu(title: tr("menu.edge"))
        let leftItem = NSMenuItem(title: tr("edge.left"), action: #selector(selectEdgeAction(_:)), keyEquivalent: "")
        leftItem.target = self
        leftItem.tag = 0
        let rightItem = NSMenuItem(title: tr("edge.right"), action: #selector(selectEdgeAction(_:)), keyEquivalent: "")
        rightItem.target = self
        rightItem.tag = 1
        edgeMenu.addItem(leftItem)
        edgeMenu.addItem(rightItem)
        edgeItem.submenu = edgeMenu
        menu.addItem(edgeItem)
        menu.delegate = self
        edgeLeftItem = leftItem
        edgeRightItem = rightItem
        updateEdgeMenuState()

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
        showNewNotePickerWindow()
    }

    @objc private func openSearchAction() {
        showSearchWindow()
    }

    @objc private func selectEdgeAction(_ sender: NSMenuItem) {
        let edge: ScreenEdge = sender.tag == 0 ? .left : .right
        store.setEdge(edge)
        edgeController?.edgeDidChange()
    }

    func menuWillOpen(_ menu: NSMenu) {
        updateEdgeMenuState()
    }

    private func updateEdgeMenuState() {
        edgeLeftItem?.state = store.settings.edge == .left ? .on : .off
        edgeRightItem?.state = store.settings.edge == .right ? .on : .off
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }


    private func showNewNotePickerWindow() {
        newNoteWindow?.close()
        let view = NewNotePickerView(store: store) { [weak self] in
            self?.newNoteWindow?.close()
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = tr("picker.title")
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        let closeToken = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { [weak self, weak window] _ in
            MainActor.assumeIsolated {
                if self?.newNoteWindow === window {
                    self?.newNoteWindow = nil
                }
            }
        }
        observerBag.add(closeToken)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        newNoteWindow = window
    }

    private func showSearchWindow() {
        if let existing = searchWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }

        let view = SearchWindowView(store: store) { [weak self] in
            self?.edgeController?.edgeDidChange()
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
        NSApp.activate()
        searchWindow = window
    }
}
