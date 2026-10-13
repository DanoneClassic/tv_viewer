import CastDomain
import Foundation
import Testing
import TestSupport

/// "1440x900@2x/60" → looks like 1440×900, 2880×1800 pixels, 60 Hz; `id` is its place in the list.
func displayMode(_ text: String, id: Int32 = 0) throws -> DisplayModeOption {
    let parts = text.split(whereSeparator: { "x@/".contains($0) }).map(String.init)
    guard parts.count == 4, let width = Int(parts[0]), let height = Int(parts[1]),
          let scale = Int(parts[2].dropLast()), let hz = Double(parts[3]) else { throw HarnessError.unknownState(text) }
    return DisplayModeOption(
        id: id, size: Resolution(width: width, height: height),
        pixelSize: Resolution(width: width * scale, height: height * scale), refreshHz: hz)
}

func displayModes(_ text: String) throws -> [DisplayModeOption] {
    try text.split(separator: " ").enumerated().map { try displayMode(String($0.element), id: Int32($0.offset)) }
}

private func resolution(_ text: String) throws -> Resolution {
    let parts = text.split(separator: "x").compactMap { Int($0) }
    guard parts.count == 2 else { throw HarnessError.unknownState(text) }
    return Resolution(width: parts[0], height: parts[1])
}

private func label(_ mode: DisplayModeOption?) -> String {
    guard let mode else { return "none" }
    let scale = mode.pixelSize.width / mode.size.width
    return "\(mode.size.width)x\(mode.size.height)@\(scale)x/\(Int(mode.refreshHz))"
}

/// specs/features/sender/display_mode_match.feature.
@Suite struct DisplayModeChooserTests {
    @Test(arguments: try ExamplesTable.load(feature: "sender/display_mode_match", outline: "which mode is chosen"))
    func theModeIsChosenAsTheFeatureSays(row: ExampleRow) throws {
        let modes = try displayModes(try row.string("modes"))

        let chosen = DisplayModeChooser.choose(
            from: modes, current: modes.first,
            tv: try resolution(try row.string("tv")), limit: try resolution(try row.string("limit")))

        #expect(label(chosen) == (try row.string("chosen")))
    }

    @Test func aModeIsHiDpiWhenItHasMorePixelsThanPoints() throws {
        #expect(try displayMode("1440x900@2x/60").isHiDPI)
        #expect(!(try displayMode("1920x1080@1x/60").isHiDPI))
    }

    @Test func withoutACurrentModeAnyRefreshRateWill() throws {
        let modes = try displayModes("1920x1080@1x/50")

        #expect(DisplayModeChooser.choose(
            from: modes, current: nil, tv: Resolution(width: 1920, height: 1080), limit: Resolution(width: 1920, height: 1080))
            == modes[0])
    }

    @Test func aTvWithoutASizeKeepsTheCurrentMode() throws {
        let modes = try displayModes("1440x900@2x/60 1920x1080@1x/60")

        #expect(DisplayModeChooser.choose(
            from: modes, current: modes[0], tv: Resolution(width: 0, height: 0), limit: Resolution(width: 1920, height: 1080))
            == nil)
    }
}
