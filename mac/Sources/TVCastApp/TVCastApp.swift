import SwiftUI
import AppKit

@main
struct TVCastApp: App {
    var body: some Scene {
        MenuBarExtra("TV Cast", systemImage: "tv") {
            Text("TV Cast")
            Divider()
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
        }
    }
}
