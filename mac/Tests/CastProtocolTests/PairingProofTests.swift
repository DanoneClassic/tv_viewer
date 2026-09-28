import Foundation
import Testing
import TestSupport
@testable import CastProtocol

private func cases(positive: Bool) throws -> [GoldenCase] {
    try GoldenVectors.load("pairing_proof").filter { ($0.expected["proof_b64"] != nil) == positive }
}

private func nonce(_ golden: GoldenCase) throws -> Data {
    try #require(Data(base64Encoded: try golden.input.string("nonce_b64")))
}

@Suite struct PairingProofTests {
    @Test(arguments: try cases(positive: true))
    func proofMatchesGoldenVector(golden: GoldenCase) throws {
        let proof = PairingProof.make(
            pin: try golden.input.string("pin"),
            nonce: try nonce(golden),
            senderDeviceId: try golden.input.string("sender_device_id")
        )

        #expect(proof == (try golden.expected.string("proof_b64")))
    }

    @Test(arguments: try cases(positive: true))
    func verifyAcceptsTheCorrectProof(golden: GoldenCase) throws {
        let accepted = PairingProof.verify(
            try golden.expected.string("proof_b64"),
            pin: try golden.input.string("pin"),
            nonce: try nonce(golden),
            senderDeviceId: try golden.input.string("sender_device_id")
        )

        #expect(accepted)
    }

    @Test(arguments: try cases(positive: false))
    func verifyRejectsProofMadeWithAnotherPin(golden: GoldenCase) throws {
        let accepted = PairingProof.verify(
            try golden.input.string("candidate_proof_b64"),
            pin: try golden.input.string("pin"),
            nonce: try nonce(golden),
            senderDeviceId: try golden.input.string("sender_device_id")
        )

        #expect(accepted == (try golden.expected.bool("verify")))
    }

    @Test(arguments: ["", "not base64!", "AAAA"])
    func verifyRejectsMalformedOrShortProofs(candidate: String) {
        let accepted = PairingProof.verify(
            candidate, pin: "0000", nonce: Data(repeating: 1, count: 16), senderDeviceId: "mac"
        )

        #expect(!accepted)
    }

    @Test func proofDependsOnNonceAndDeviceId() {
        let base = PairingProof.make(pin: "1234", nonce: Data([1]), senderDeviceId: "a")

        #expect(base != PairingProof.make(pin: "1234", nonce: Data([2]), senderDeviceId: "a"))
        #expect(base != PairingProof.make(pin: "1234", nonce: Data([1]), senderDeviceId: "b"))
    }
}
