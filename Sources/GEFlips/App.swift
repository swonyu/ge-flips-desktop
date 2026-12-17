import SwiftUI
import ExchangeCore

@main
struct GEFlipsApp: App {
    @NSApplicationDelegateAdaptor(DesktopDelegate.self) private var delegate
    @StateObject private var state = Board()

    var body: some Scene {
        Window("GE Flips", id: "market") {
            MarketWindow().environmentObject(state)
        }
        .defaultSize(width: 1210, height: 796)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu(state.text("Exchange", "التداول")) {
                Button(state.text.tab(.market)) { state.page = .market }.keyboardShortcut("1")
                Button(state.text.tab(.watch)) { state.page = .watch }.keyboardShortcut("2")
                Button(state.text.tab(.plan)) { state.page = .plan }.keyboardShortcut("3")
                Divider()
                Button(state.loading ? state.text("Cancel request", "إلغاء الطلب") :
                        state.isSample ? state.text("Get prices", "جلب الأسعار") : state.text("Refresh", "تحديث")) {
                    NotificationCenter.default.post(name: .toggleMarketRequest, object: nil)
                }.keyboardShortcut("r").disabled(state.waitForMarket > 0 && !state.loading)
            }
            CommandGroup(replacing: .appSettings) {
                Button(state.text("Filters and tax…", "الفلاتر والضريبة…")) {
                    NotificationCenter.default.post(name: .toggleMarketSettings, object: nil)
                }.keyboardShortcut(",")
            }
            CommandGroup(after: .textEditing) {
                Button(state.text("Find item", "البحث عن غرض")) {
                    NotificationCenter.default.post(name: .focusItemSearch, object: nil)
                }.keyboardShortcut("f", modifiers: .command)
            }
            CommandGroup(replacing: .help) {
                Button(state.text("How it works", "طريقة الاستخدام")) {
                    NotificationCenter.default.post(name: .openInstructions, object: nil)
                }.keyboardShortcut("/", modifiers: .command)
            }
        }
    }
}

final class DesktopDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
