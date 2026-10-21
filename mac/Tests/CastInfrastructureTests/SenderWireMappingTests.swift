import CastDomain
import CastProtocol
import Foundation
import Testing
import CastInfrastructure

private let display = DisplayInfo(width: 3840, height: 2160, refreshHz: 60)
private let nonceBytes = Data((0..<16).map { UInt8($0) })

private func ackPayload(_ status: CastProtocol.HelloAckStatus, nonce: String? = nil) -> HelloAckPayload {
    HelloAckPayload(
        protocolVersion: 1, deviceId: "tv-1", deviceName: "Living Room", status: status, nonce: nonce,
        display: display, videoCodecs: ["h264", "hevc"], audioCodecs: ["pcm"]
    )
}

private let receiver = ReceiverInfo(
    deviceId: "tv-1", deviceName: "Living Room",
    display: DisplayMode(width: 3840, height: 2160, refreshHz: 60),
    videoCodecs: ["h264", "hevc"], audioCodecs: ["pcm"]
)

private let video = StreamConfig(
    codec: "h264", resolution: Resolution(width: 1920, height: 1080), fps: 60, bitrate: 12_000_000, maxBitrate: 20_000_000
)
private let wireVideo = VideoConfig(codec: "h264", width: 1920, height: 1080, fps: 60, bitrate: 12_000_000)

@Suite struct SenderWireMappingEventTests {
    @Test(arguments: [
        (ControlChannelEvent.connected, SenderEvent.connectionEstablished),
        (.connectFailed, .connectionFailed),
        (.disconnected(.peerClosed), .disconnected),
        (.disconnected(.failed), .disconnected),
        (.malformed(.oversize), .protocolErrorReceived),
        (.malformed(.badLength), .protocolErrorReceived),
        (.malformed(.badPayload), .protocolErrorReceived),
    ])
    func channelLifecycleEventsMapToSessionEvents(event: ControlChannelEvent, expected: SenderEvent) {
        #expect(SenderWireMapping.event(for: event) == expected)
    }

    @Test(arguments: [
        (CastProtocol.HelloAckStatus.ok, CastDomain.HelloAckStatus.ok),
        (.pairingRequired, .pairingRequired),
        (.versionMismatch, .versionMismatch),
    ])
    func helloAckCarriesStatusAndReceiver(status: CastProtocol.HelloAckStatus, expected: CastDomain.HelloAckStatus) {
        let event = SenderWireMapping.event(for: .received(.helloAck(ackPayload(status))))

        #expect(event == .helloAckReceived(HelloAck(status: expected, receiver: receiver, nonce: nil)))
    }

    @Test func helloAckNonceIsDecodedFromBase64() {
        let event = SenderWireMapping.event(
            for: .received(.helloAck(ackPayload(.pairingRequired, nonce: nonceBytes.base64EncodedString())))
        )

        #expect(event == .helloAckReceived(HelloAck(status: .pairingRequired, receiver: receiver, nonce: nonceBytes)))
    }

    @Test(arguments: ["not base64!", "AAE", "****"])
    func aNonceThatIsNotBase64IsAProtocolError(nonce: String) {
        let event = SenderWireMapping.event(for: .received(.helloAck(ackPayload(.pairingRequired, nonce: nonce))))

        #expect(event == .protocolErrorReceived)
    }

    @Test(arguments: [
        (PairResultPayload(ok: true, pairingToken: "tok", attemptsLeft: 3), PairResult(ok: true, pairingToken: "tok", attemptsLeft: 3)),
        (PairResultPayload(ok: false, pairingToken: nil, attemptsLeft: 1), PairResult(ok: false, pairingToken: nil, attemptsLeft: 1)),
    ])
    func pairResultIsPassedThrough(payload: PairResultPayload, expected: PairResult) {
        #expect(SenderWireMapping.event(for: .received(.pairResult(payload))) == .pairResultReceived(expected))
    }

    @Test(arguments: [
        (ControlMessage.streamStarted(StreamStartedPayload(mediaPort: 47801)), SenderEvent.streamStartedReceived(mediaPort: 47801)),
        (.streamStop(EmptyPayload()), .streamStopReceived),
        (.keyframeRequest(EmptyPayload()), .keyframeRequestReceived),
        (
            .receiverReport(ReceiverReportPayload(received: 100, lost: 2, lateFrames: 1, jitterMs: 4, decodeMs: 7)),
            .receiverReportReceived(ReceiverReport(received: 100, lost: 2, lateFrames: 1, jitterMs: 4, decodeMs: 7))
        ),
        (.ping(PingPayload(t: 123_456)), .pingReceived(t: 123_456)),
        (.pong(PongPayload(t: 5)), .pongReceived(t: 5)),
        (.unknown(type: 0x55, payload: Data("{}".utf8)), .unknownMessageReceived),
    ])
    func receiverMessagesMapToSessionEvents(message: ControlMessage, expected: SenderEvent) {
        #expect(SenderWireMapping.event(for: .received(message)) == expected)
    }

    @Test(arguments: [
        (CastProtocol.ByeReason.user, CastDomain.ByeReason.user),
        (.protocolError, .protocolError),
        (.timeout, .timeout),
        (.versionMismatch, .versionMismatch),
        (.pairingFailed, .pairingFailed),
        (.busy, .busy),
    ])
    func byeReasonsMapOneToOne(reason: CastProtocol.ByeReason, expected: CastDomain.ByeReason) {
        #expect(SenderWireMapping.event(for: .received(.bye(ByePayload(reason: reason)))) == .byeReceived(expected))
    }

    /// Sender-to-receiver types coming back are not defined by docs/protocol.md; they
    /// only prove the receiver is alive.
    @Test(arguments: [
        ControlMessage.hello(HelloPayload(protocolVersion: 1, deviceId: "x", deviceName: "x")),
        .pairConfirm(PairConfirmPayload(proof: "p")),
        .streamStart(StreamStartPayload(video: wireVideo)),
        .streamReconfigure(wireVideo),
    ])
    func senderOnlyMessagesFromTheReceiverAreJustFrames(message: ControlMessage) {
        #expect(SenderWireMapping.event(for: .received(message)) == .frameReceived)
    }
}

@Suite struct SenderWireMappingEffectTests {
    @Test(arguments: [nil, "tok"])
    func helloCarriesIdentityAndToken(token: String?) {
        let effect = SenderEffect.sendHello(HelloRequest(protocolVersion: 1, deviceId: "mac-1", deviceName: "Mac", pairingToken: token))

        #expect(SenderWireMapping.message(for: effect) == .hello(HelloPayload(
            protocolVersion: 1, deviceId: "mac-1", deviceName: "Mac", pairingToken: token, intent: .user)))
    }

    /// ADR-007: the TV comes to the foreground only for `user`; a retry says `reconnect`.
    @Test(arguments: [(CastDomain.HelloIntent.user, CastProtocol.HelloIntent.user), (.reconnect, .reconnect)])
    func helloSaysWhyItIsSent(intent: CastDomain.HelloIntent, wire: CastProtocol.HelloIntent) {
        let effect = SenderEffect.sendHello(
            HelloRequest(protocolVersion: 1, deviceId: "mac-1", deviceName: "Mac", pairingToken: "tok", intent: intent))

        guard case .hello(let hello)? = SenderWireMapping.message(for: effect) else { Issue.record("not a HELLO"); return }
        #expect(hello.intent == wire)
    }

    @Test(arguments: [
        (SenderEffect.sendPairConfirm(proof: "cHJvb2Y="), ControlMessage.pairConfirm(PairConfirmPayload(proof: "cHJvb2Y="))),
        (.sendPing(t: 9_000_000_000), .ping(PingPayload(t: 9_000_000_000))),
        (.sendPong(t: 17), .pong(PongPayload(t: 17))),
        (.sendStreamReconfigure(video), .streamReconfigure(wireVideo)),
        (.sendStreamStop, .streamStop(EmptyPayload())),
        (.sendStreamStart(StreamStart(video: video, audio: nil)), .streamStart(StreamStartPayload(video: wireVideo, audio: nil))),
        (
            .sendStreamStart(StreamStart(video: video, audio: CastDomain.AudioConfig(codec: "pcm", sampleRate: 48_000, channels: 2))),
            .streamStart(StreamStartPayload(video: wireVideo, audio: CastProtocol.AudioConfig(codec: "pcm", sampleRate: 48_000, channels: 2)))
        ),
    ])
    func wireEffectsBecomeControlMessages(effect: SenderEffect, expected: ControlMessage) {
        #expect(SenderWireMapping.message(for: effect) == expected)
    }

    @Test(arguments: [
        (CastDomain.ByeReason.user, CastProtocol.ByeReason.user),
        (.protocolError, .protocolError),
        (.timeout, .timeout),
        (.versionMismatch, .versionMismatch),
        (.pairingFailed, .pairingFailed),
        (.busy, .busy),
    ])
    func byeReasonsGoOutOneToOne(reason: CastDomain.ByeReason, expected: CastProtocol.ByeReason) {
        #expect(SenderWireMapping.message(for: .sendBye(reason)) == .bye(ByePayload(reason: expected)))
    }

    @Test(arguments: [
        SenderEffect.openConnection(.hostPort(host: "h", port: 1)),
        .showPinPrompt(attemptsLeft: 3),
        .hidePinPrompt,
        .storeTrust(receiverId: "r", pairingToken: "t"),
        .stopMirroring,
        .closeConnection,
        .reportFailure(.timeout),
        .rejectMalformedPin,
        .startMirroring(StreamStart(video: video, audio: nil), mediaPort: 1),
        .forceKeyframe,
        .applyReceiverReport(ReceiverReport(received: 1, lost: 0, lateFrames: 0)),
    ])
    func effectsThatAreNotFramesHaveNoMessage(effect: SenderEffect) {
        #expect(SenderWireMapping.message(for: effect) == nil)
    }
}
