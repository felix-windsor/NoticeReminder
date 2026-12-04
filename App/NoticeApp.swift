import SwiftUI
#if os(macOS)
import AppKit
final class NoticeDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
#endif

@main
struct NoticeApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(NoticeDelegate.self) var delegate
    #endif
    var body: some Scene {
        WindowGroup("通知夹") {
            NoticeView()
                #if os(macOS)
                .frame(minWidth: 470, minHeight: 480)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 590, height: 710)
        #endif
    }
}
