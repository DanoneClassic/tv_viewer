import CastDomain
import SwiftUI

/// The menu bar popover. It renders `MenuBarViewModel` and forwards taps; it decides nothing.
public struct MenuBarView: View {
    private let viewModel: MenuBarViewModel
    private let quit: () -> Void

    public init(viewModel: MenuBarViewModel, quit: @escaping () -> Void) {
        self.viewModel = viewModel
        self.quit = quit
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            content
            Divider()
            Button(L10n.string("action.quit"), action: quit)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 300)
    }

    @ViewBuilder private var content: some View {
        switch viewModel.phase {
        case .idle:
            DeviceListView(viewModel: viewModel)
        case .failed(let failure):
            FailureView(failure: failure, dismiss: viewModel.dismissFailure)
            DeviceListView(viewModel: viewModel)
        case .connecting(let name):
            StatusView(symbol: "tv", text: L10n.string("status.connecting", name), progress: true)
            Button(L10n.string("action.disconnect"), action: viewModel.disconnect)
        case .pairing(let name, let attemptsLeft, let isChecking):
            PinPromptView(
                deviceName: name,
                attemptsLeft: attemptsLeft,
                isChecking: isChecking,
                isRejected: viewModel.pinWasRejected,
                submit: viewModel.submitPin,
                cancel: viewModel.disconnect
            )
        case .connected(let name), .streaming(let name):
            StatusView(symbol: "tv.fill", text: L10n.string("status.connected", name), progress: false)
            Button(L10n.string("action.disconnect"), action: viewModel.disconnect)
        }
    }
}

private struct StatusView: View {
    let symbol: String
    let text: String
    let progress: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.title2)
            Text(verbatim: text).font(.headline)
            Spacer()
            if progress { ProgressView().controlSize(.small) }
        }
    }
}

private struct FailureView: View {
    let failure: SessionFailure
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(verbatim: L10n.string(failure.messageKey)).font(.callout)
            Spacer()
            Button(L10n.string("action.dismiss"), action: dismiss)
        }
    }
}

private struct DeviceListView: View {
    let viewModel: MenuBarViewModel
    @State private var address = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: L10n.string("menu.devices")).font(.caption).foregroundStyle(.secondary)
            if viewModel.devices.isEmpty {
                Text(verbatim: L10n.string("menu.searching")).foregroundStyle(.secondary)
            }
            ForEach(viewModel.devices, id: \.id) { device in
                Button { viewModel.connect(to: device) } label: {
                    Label(device.name, systemImage: "tv")
                }
                .buttonStyle(.plain)
            }
            manualEntry
        }
    }

    private var manualEntry: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: L10n.string("menu.connectTo")).font(.caption).foregroundStyle(.secondary)
            HStack {
                TextField(L10n.string("menu.addressPlaceholder"), text: $address)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { viewModel.connectManually(address) }
                Button(L10n.string("menu.connect")) { viewModel.connectManually(address) }
            }
            if let error = viewModel.manualEntryError {
                Text(verbatim: L10n.string(error.messageKey)).font(.caption).foregroundStyle(.red)
            }
        }
    }
}

private struct PinPromptView: View {
    let deviceName: String
    let attemptsLeft: Int
    let isChecking: Bool
    let isRejected: Bool
    let submit: (String) -> Void
    let cancel: () -> Void
    @State private var pin = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: L10n.string("pin.title", deviceName)).font(.headline)
            TextField(L10n.string("pin.placeholder"), text: $pin)
                .textFieldStyle(.roundedBorder)
                .font(.system(.title2, design: .monospaced))
                .onSubmit { submit(pin) }
            Text(verbatim: L10n.string("pin.attempts", attemptsLeft)).font(.caption).foregroundStyle(.secondary)
            if isRejected {
                Text(verbatim: L10n.string("pin.rejected")).font(.caption).foregroundStyle(.red)
            }
            HStack {
                Button(L10n.string("action.disconnect"), action: cancel)
                Spacer()
                if isChecking {
                    ProgressView().controlSize(.small)
                    Text(verbatim: L10n.string("pin.checking")).font(.caption).foregroundStyle(.secondary)
                }
                Button(L10n.string("pin.submit")) { submit(pin) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(isChecking)
            }
        }
    }
}
