import CastProtocol
import Foundation
import Network
import Testing
@testable import CastInfrastructure

private let ping = ControlMessage.ping(PingPayload(t: 7))
private let pong = ControlMessage.pong(PongPayload(t: 7))
private let failure = NWError.posix(.ECONNRESET)

private func frame(_ message: ControlMessage) -> Data { ControlFrameCodec.encode(message) }

private func openLink() -> ControlLink {
    var link = ControlLink()
    _ = link.stateChanged(.ready)
    return link
}

@Suite struct ControlLinkConnectingTests {
    @Test func readyReportsConnectedAndStartsReading() {
        var link = ControlLink()

        #expect(link.stateChanged(.ready) == [.emit(.connected), .receive])
    }

    @Test(arguments: [
        NWConnection.State.waiting(.posix(.ECONNREFUSED)),
        .failed(.posix(.EHOSTUNREACH)),
    ])
    func refusedOrFailedBeforeReadyReportsConnectFailedAndCancels(state: NWConnection.State) {
        var link = ControlLink()

        #expect(link.stateChanged(state) == [.emit(.connectFailed), .cancel])
    }

    @Test(arguments: [NWConnection.State.setup, .preparing])
    func intermediateStatesDoNothing(state: NWConnection.State) {
        var link = ControlLink()

        #expect(link.stateChanged(state) == [])
    }

    @Test func cancelledFinishesTheStream() {
        var link = ControlLink()

        #expect(link.stateChanged(.cancelled) == [.finish])
    }

    @Test func aFailureAfterConnectFailedIsNotReportedTwice() {
        var link = ControlLink()
        _ = link.stateChanged(.waiting(.posix(.ECONNREFUSED)))

        #expect(link.stateChanged(.failed(.posix(.ECONNREFUSED))) == [])
        #expect(link.stateChanged(.cancelled) == [.finish])
    }
}

@Suite struct ControlLinkOpenTests {
    @Test func aWholeFrameIsReceivedAndReadingGoesOn() {
        var link = openLink()

        #expect(link.received(frame(ping), isComplete: false, error: nil) == [.emit(.received(ping)), .receive])
    }

    @Test func severalFramesInOneReadArriveInOrder() {
        var link = openLink()

        let actions = link.received(frame(ping) + frame(pong), isComplete: false, error: nil)

        #expect(actions == [.emit(.received(ping)), .emit(.received(pong)), .receive])
    }

    @Test(arguments: [1, 3, 4, 5, 9])
    func aFrameSplitAcrossReadsArrivesOnceComplete(splitAt: Int) {
        var link = openLink()
        let bytes = frame(ping)

        let first = link.received(bytes.prefix(splitAt), isComplete: false, error: nil)
        let second = link.received(bytes.dropFirst(splitAt), isComplete: false, error: nil)

        #expect(first == [.receive])
        #expect(second == [.emit(.received(ping)), .receive])
    }

    @Test(arguments: [
        (Data([0x00, 0x01, 0x00, 0x01]), ControlFrameError.oversize),
        (Data([0x00, 0x00, 0x00, 0x00]), .badLength),
        (Data([0x00, 0x00, 0x00, 0x03, 0x30, 0x7B, 0x7D]), .badPayload),
    ])
    func aMalformedFrameIsReportedAndReadingStops(bytes: Data, error: ControlFrameError) {
        var link = openLink()

        #expect(link.received(bytes + frame(ping), isComplete: false, error: nil) == [.emit(.malformed(error))])
    }

    @Test func framesBeforeAMalformedOneAreStillDelivered() {
        var link = openLink()

        let actions = link.received(frame(ping) + Data([0x00, 0x00, 0x00, 0x00]), isComplete: false, error: nil)

        #expect(actions == [.emit(.received(ping)), .emit(.malformed(.badLength))])
    }

    @Test func nothingIsDeliveredAfterAMalformedFrame() {
        var link = openLink()
        _ = link.received(Data([0x00, 0x00, 0x00, 0x00]), isComplete: false, error: nil)

        #expect(link.received(frame(ping), isComplete: true, error: nil) == [])
    }

    @Test func endOfStreamAfterTheLastFrameReportsPeerClosed() {
        var link = openLink()

        let actions = link.received(frame(ping), isComplete: true, error: nil)

        #expect(actions == [.emit(.received(ping)), .emit(.disconnected(.peerClosed)), .cancel])
    }

    @Test func aReadErrorReportsFailedEvenWithEndOfStream() {
        var link = openLink()

        #expect(link.received(nil, isComplete: true, error: failure) == [.emit(.disconnected(.failed)), .cancel])
    }

    @Test func aConnectionFailureAfterReadyReportsFailed() {
        var link = openLink()

        #expect(link.stateChanged(.failed(failure)) == [.emit(.disconnected(.failed)), .cancel])
    }

    @Test func aDisconnectIsReportedOnce() {
        var link = openLink()
        _ = link.received(nil, isComplete: true, error: nil)

        #expect(link.stateChanged(.failed(failure)) == [])
        #expect(link.received(nil, isComplete: true, error: failure) == [])
    }

    @Test func anEmptyReadWithoutEndKeepsReading() {
        var link = openLink()

        #expect(link.received(nil, isComplete: false, error: nil) == [.receive])
    }

    @Test func readyAgainIsIgnored() {
        var link = openLink()

        #expect(link.stateChanged(.ready) == [])
    }
}

@Suite struct ControlLinkClosingTests {
    /// A connection that never became ready has nothing to flush, so it is simply cancelled.
    @Test(arguments: [(true, ControlLinkAction.closeGracefully), (false, .cancel)])
    func closingOnPurposeIsNotADisconnect(connected: Bool, closing: ControlLinkAction) {
        var link = connected ? openLink() : ControlLink()

        #expect(link.closeRequested() == [closing])
        #expect(link.received(nil, isComplete: true, error: nil) == [])
        #expect(link.stateChanged(.failed(failure)) == [])
        #expect(link.stateChanged(.cancelled) == [.finish])
    }

    @Test func closingTwiceClosesOnce() {
        var link = openLink()
        _ = link.closeRequested()

        #expect(link.closeRequested() == [])
    }

    @Test func closingAfterThePeerLeftDoesNothingMore() {
        var link = openLink()
        _ = link.received(nil, isComplete: true, error: nil)

        #expect(link.closeRequested() == [])
    }
}
