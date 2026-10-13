import AppKit
import CastPresentation
import SwiftUI

@main
struct TVCastApp: App {
    @State private var models = Composition.makeModels()

    var body: some Scene {
        MenuBarExtra("TV Cast", systemImage: "tv") {
            MenuBarView(viewModel: models.menu, settings: models.settings) { [models] in
                models.displayMatch.restore()
                NSApplication.shared.terminate(nil)
            }
            .preferredColorScheme(.dark)
        }
        .menuBarExtraStyle(.window)
    }
}
