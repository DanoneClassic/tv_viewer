import CastDomain
import SwiftUI

/// The menu bar popover. It renders `MenuBarViewModel` and `SettingsViewModel` and forwards taps;
/// it decides nothing. Calm and dark, few controls: one primary action at a time.
public struct MenuBarView: View {
    private let viewModel: MenuBarViewModel
    private let settings: SettingsViewModel
    private let quit: () -> Void
    @State private var showsSettings = false

    public init(viewModel: MenuBarViewModel, settings: SettingsViewModel, quit: @escaping () -> Void) {
        self.viewModel = viewModel
        self.settings = settings
        self.quit = quit
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            content
            if viewModel.audioLost { AudioNoticeView() }
            Divider()
            settingsToggle
            if showsSettings { SettingsView(viewModel: settings) }
            Divider()
            Button(L10n.string("action.quit"), action: quit)
                .buttonStyle(MenuRowButtonStyle())
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 300)
    }

    private var settingsToggle: some View {
        Button { showsSettings.toggle() } label: {
            Label(L10n.string("settings.title"), systemImage: "gearshape")
        }
        .buttonStyle(MenuRowButtonStyle())
        .foregroundStyle(.secondary)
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
            Button(L10n.string("action.cancel"), action: viewModel.disconnect)
        case .pairing(let name, let attemptsLeft, let isChecking):
            PinPromptView(
                deviceName: name,
                attemptsLeft: attemptsLeft,
                isChecking: isChecking,
                isRejected: viewModel.pinWasRejected,
                submit: viewModel.submitPin,
                cancel: viewModel.disconnect
            )
        case .connected(let name):
            StatusView(symbol: "tv", text: L10n.string("status.connected", name), progress: false)
            Button(L10n.string("action.startMirroring"), action: viewModel.startMirroring)
                .buttonStyle(.borderedProminent)
            Button(L10n.string("action.disconnect"), action: viewModel.disconnect)
        case .streaming(let name):
            StatusView(symbol: "tv.fill", text: L10n.string("status.streaming", name), progress: false, checked: true)
            if let roundTripMs = viewModel.roundTripMs {
                Text(verbatim: L10n.string("status.roundTrip", roundTripMs))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button(L10n.string("action.stop"), action: viewModel.disconnect)
        case .reconnecting(let name):
            StatusView(symbol: "tv", text: L10n.string("status.reconnecting", name), progress: true)
            Button(L10n.string("action.cancel"), action: viewModel.disconnect)
        }
    }
}

private struct StatusView: View {
    let symbol: String
    let text: String
    let progress: Bool
    var checked = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.title2)
            Text(verbatim: text).font(.headline)
            Spacer()
            if progress { ProgressView().controlSize(.small) }
            if checked { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
        }
    }
}

/// The sound stopped but the picture goes on: a quiet note, not an alert.
private struct AudioNoticeView: View {
    var body: some View {
        Label(L10n.string("status.noAudio"), systemImage: "speaker.slash")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

private struct FailureView: View {
    let failure: SessionFailure
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Label(L10n.string(failure.messageKey), systemImage: "exclamationmark.triangle")
                .font(.callout)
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
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(verbatim: L10n.string("menu.searching")).foregroundStyle(.secondary)
                }
            }
            ForEach(viewModel.devices, id: \.id) { device in
                Button { viewModel.connect(to: device) } label: {
                    Label(device.name, systemImage: "tv")
                }
                .buttonStyle(MenuRowButtonStyle())
            }
            if viewModel.isAddingTV {
                manualEntry
            } else {
                Button(L10n.string("menu.addTV"), action: viewModel.beginAddingTV)
                    .buttonStyle(MenuRowButtonStyle())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var manualEntry: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField(L10n.string("menu.addressPlaceholder"), text: $address)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { viewModel.connectManually(address) }
                Button(L10n.string("menu.connect")) { viewModel.connectManually(address) }
            }
            if let error = viewModel.manualEntryError {
                Text(verbatim: L10n.string(error.messageKey)).font(.caption).foregroundStyle(.red)
            }
            Button(L10n.string("action.cancel"), action: viewModel.cancelAddingTV)
                .buttonStyle(MenuRowButtonStyle())
                .foregroundStyle(.secondary)
        }
    }
}

/// Choices as rows with a check mark, the way system menus do it; no pickers or switches.
private struct SettingsView: View {
    let viewModel: SettingsViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            section("settings.profile")
            ForEach(viewModel.profiles, id: \.self) { profile in
                CheckRow(title: L10n.string(profile.titleKey), isOn: viewModel.profile == profile) {
                    viewModel.selectProfile(profile)
                }
            }
            CheckRow(title: L10n.string("settings.audio"), isOn: viewModel.audioEnabled) {
                viewModel.setAudioEnabled(!viewModel.audioEnabled)
            }
            CheckRow(title: L10n.string("settings.matchTV"), isOn: viewModel.matchTV) {
                viewModel.setMatchTV(!viewModel.matchTV)
            }
            CheckRow(title: L10n.string("settings.fillScreen"), isOn: viewModel.fillScreen) {
                viewModel.setFillScreen(!viewModel.fillScreen)
            }
            if viewModel.offersDisplayChoice { displays }
            CheckRow(title: L10n.string("settings.launchAtLogin"), isOn: viewModel.launchAtLogin) {
                viewModel.setLaunchAtLogin(!viewModel.launchAtLogin)
            }
            if viewModel.launchAtLoginFailed {
                Text(verbatim: L10n.string("settings.launchAtLogin.failed")).font(.caption).foregroundStyle(.red)
            }
            Text(verbatim: L10n.string("settings.appliesNext")).font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { viewModel.refreshDisplays() }
    }

    @ViewBuilder private var displays: some View {
        section("settings.display")
        ForEach(Array(viewModel.displays.enumerated()), id: \.element.id) { index, option in
            CheckRow(title: title(of: option, at: index), isOn: viewModel.selectedDisplay?.id == option.id) {
                viewModel.selectDisplay(option)
            }
        }
    }

    private func section(_ key: String) -> some View {
        Text(verbatim: L10n.string(key)).font(.caption).foregroundStyle(.secondary)
    }

    private func title(of option: DisplayOption, at index: Int) -> String {
        let size = option.size
        return option.isMain
            ? L10n.string("settings.display.main", size.width, size.height)
            : L10n.string("settings.display.item", index + 1, size.width, size.height)
    }
}

private struct CheckRow: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(verbatim: title)
                Spacer()
                if isOn { Image(systemName: "checkmark") }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(MenuRowButtonStyle())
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
                Button(L10n.string("action.cancel"), action: cancel)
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
