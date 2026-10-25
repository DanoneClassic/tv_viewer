import CastPresentation
import Testing

/// `open TVCast.app --args --connect 127.0.0.1:47800` connects without the menu, so an emulator
/// checkpoint runs without anyone at the Mac.
@Suite struct LaunchOptionsTests {
    @Test(arguments: [
        (["/Applications/TVCast.app/Contents/MacOS/TVCast"], nil as String?),
        (["TVCast", "--connect", "127.0.0.1:47800"], "127.0.0.1:47800"),
        (["TVCast", "-NSDocumentRevisionsDebugMode", "YES", "--connect", "tv.local"], "tv.local"),
        (["TVCast", "--connect"], nil),
        (["TVCast", "--connect", ""], nil),
    ])
    func connectTargetIsTheValueAfterTheFlag(arguments: [String], target: String?) {
        #expect(LaunchOptions(arguments: arguments).connectTarget == target)
    }
}
