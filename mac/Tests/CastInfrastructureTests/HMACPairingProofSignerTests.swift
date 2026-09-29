import CastDomain
import Foundation
import Testing
import TestSupport
import CastInfrastructure

private func positiveCases() throws -> [GoldenCase] {
    try GoldenVectors.load("pairing_proof").filter { $0.expected["proof_b64"] != nil }
}

@Suite struct HMACPairingProofSignerTests {
    @Test(arguments: try positiveCases())
    func signerProducesTheGoldenProof(golden: GoldenCase) throws {
        let signer: any PairingProofSigner = HMACPairingProofSigner()
        let nonce = try #require(Data(base64Encoded: try golden.input.string("nonce_b64")))

        let proof = signer.proof(
            pin: try golden.input.string("pin"),
            nonce: nonce,
            senderDeviceId: try golden.input.string("sender_device_id")
        )

        #expect(proof == (try golden.expected.string("proof_b64")))
    }
}
