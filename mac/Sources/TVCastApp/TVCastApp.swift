import AppKit
import CastPresentation
import SwiftUI

@main
struct TVCastApp: App {
    @State private var viewModel = Composition.makeViewModel()

    var body: some Scene {
        MenuBarExtra("TV Cast", systemImage: "tv") {
            MenuBarView(viewModel: viewModel) {
                NSApplication.shared.terminate(nil)
            }
            .preferredColorScheme(.dark)
        }
        .menuBarExtraStyle(.window)
    }
}
