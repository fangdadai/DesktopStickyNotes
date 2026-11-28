import AppKit
import SwiftUI

@main
struct DesktopStickyNotesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Settings { Text("Notes save automatically on this Mac.").padding() }
            .commands {
                CommandGroup(replacing: .newItem) {
                    Button("New Note") { delegate.manager.newNote() }.keyboardShortcut("n")
                }
                NoteCommands(store: delegate.store, manager: delegate.manager)
            }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = NoteStore()
    lazy var manager = WindowManager(store: store)
    func applicationDidFinishLaunching(_ notification: Notification) {
        let timer = Timer(timeInterval: 15, repeats: true) { [weak store] _ in
            MainActor.assumeIsolated { store?.refreshRecurringNotes() }
        }
        RunLoop.main.add(timer, forMode: .common)
        manager.restoreAtStartup()
        manager.showLibrary()
        if let error = store.errorMessage {
            let alert = NSAlert()
            alert.messageText = "Notes need attention"
            alert.informativeText = error
            alert.runModal()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) { store.refreshRecurringNotes() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        manager.showLibrary()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        store.flush()
        guard let error = store.errorMessage else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Notes could not be saved"
        alert.informativeText = error
        alert.addButton(withTitle: "Keep Open")
        alert.addButton(withTitle: "Quit Anyway")
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }
}

struct NoteCommands: Commands {
    @ObservedObject var store: NoteStore
    let manager: WindowManager

    var body: some Commands {
        CommandMenu("Notes") {
            Button("Manage Notes") { manager.showLibrary() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Calendar") { manager.showCalendar() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            Divider()
            let current = store.currentNotes
            Button(current.count == store.notes.count ? "Show All Notes" : "Show Current Notes") {
                for note in current { manager.restore(note.id) }
            }.disabled(current.isEmpty)
            Button("Hide All Notes") {
                for note in store.notes { manager.hide(note.id) }
            }.disabled(store.notes.isEmpty)
            Divider()
            ForEach(current) { note in
                Button((note.isVisible ? "" : "Show: ") + note.displayTitle) { manager.restore(note.id) }
            }
            if store.notes.isEmpty { Text("No Notes — use ⌘N to create one") }
            Divider()
            Button("Retry Save") { store.flush() }.disabled(store.errorMessage == nil)
        }
    }
}
