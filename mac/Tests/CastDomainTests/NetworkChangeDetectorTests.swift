import CastDomain
import Foundation
import Testing
import TestSupport

private let wifi = NetworkPath(isSatisfied: true, interfaces: ["en0"])
private let ethernet = NetworkPath(isSatisfied: true, interfaces: ["en1"])
private let offline = NetworkPath(isSatisfied: false, interfaces: [])

/// The path monitor reports every small change and a burst of them during a switch. Only a path
/// that differs from the last settled one, and holds for the debounce time, is a network change.
@Suite struct NetworkChangeDetectorTests {
    /// Feeds `updates` (time, path) and returns the times among `checks` at which a change settled.
    private func changes(_ updates: [(Int64, NetworkPath)], checks: [Int64]) -> [Int64] {
        var detector = NetworkChangeDetector()
        var pending = updates
        var settled: [Int64] = []
        for now in checks {
            while let next = pending.first, next.0 <= now {
                detector.observe(next.1, at: next.0)
                pending.removeFirst()
            }
            if detector.settle(at: now) { settled.append(now) }
        }
        return settled
    }

    @Test func theFirstPathIsTheStartNotAChange() {
        #expect(changes([(0, wifi)], checks: [0, 1_000, 5_000]).isEmpty)
    }

    /// One second is the debounce; exactly one second is enough.
    @Test func aNewPathThatHoldsForASecondIsOneChange() {
        #expect(changes([(0, wifi), (100, ethernet)], checks: [1_099, 1_100, 2_000, 9_000]) == [1_100])
    }

    @Test func aPathThatFlapsBackInTimeIsNoChange() {
        #expect(changes([(0, wifi), (100, ethernet), (500, wifi)], checks: [1_100, 2_000]).isEmpty)
    }

    @Test func eachDifferentPathRestartsTheWait() {
        #expect(changes([(0, wifi), (100, offline), (800, ethernet)], checks: [1_100, 1_799, 1_800]) == [1_800])
    }

    /// The monitor repeats a path when only details (cost, DNS) change; that is not a new start.
    @Test func aRepeatedPathKeepsItsWait() {
        #expect(changes([(0, wifi), (100, ethernet), (900, ethernet)], checks: [1_100]) == [1_100])
    }

    @Test func wifiTurnedOffAndOnAgainIsTwoChanges() {
        #expect(changes([(0, wifi), (10, offline), (5_000, wifi)], checks: [1_010, 3_000, 6_000]) == [1_010, 6_000])
    }

    /// Both interfaces stay up, but the other one is now preferred (Wi-Fi to Ethernet).
    @Test func anotherPreferredInterfaceIsAChange() {
        let both = NetworkPath(isSatisfied: true, interfaces: ["en0", "en1"])
        let swapped = NetworkPath(isSatisfied: true, interfaces: ["en1", "en0"])

        #expect(changes([(0, both), (100, swapped)], checks: [1_100]) == [1_100])
    }

    @Test func anUnsatisfiedPathHasNoInterfacesToCompare() {
        #expect(NetworkPath(isSatisfied: false, interfaces: ["en0"]) == offline)
    }

    @Test func aCustomDebounceIsHonoured() {
        var detector = NetworkChangeDetector(debounceMs: 200)
        detector.observe(wifi, at: 0)
        detector.observe(ethernet, at: 0)

        let early = detector.settle(at: 199)
        let due = detector.settle(at: 200)

        #expect(!early)
        #expect(due)
    }
}

/// specs/features/session/sender_reconnect.feature "the path monitor's updates and the 1 s debounce".
@Suite struct NetworkChangeDetectorFeatureTests {
    /// "100:en1+en0" is the path reported at 100 ms over en1 then en0; "off" is unsatisfied.
    private func update(_ text: Substring) throws -> (Int64, NetworkPath) {
        let parts = text.split(separator: ":")
        let time = try #require(Int64(parts[0]), "bad time in \(text)")
        let interfaces = parts[1] == "off" ? [] : parts[1].split(separator: "+").map(String.init)
        return (time, NetworkPath(isSatisfied: parts[1] != "off", interfaces: interfaces))
    }

    @Test(arguments: try ExamplesTable.load(
        feature: "session/sender_reconnect", outline: "the path monitor's updates and the 1 s debounce"))
    func changesSettleAsTheFeatureSays(row: ExampleRow) throws {
        var detector = NetworkChangeDetector()
        for text in try row.string("paths").split(separator: " ") {
            let (time, path) = try update(text)
            detector.observe(path, at: time)
        }

        let changed = detector.settle(at: Int64(try row.int("checkMs")))

        #expect(changed == (try row.string("changed") == "yes"))
    }
}
