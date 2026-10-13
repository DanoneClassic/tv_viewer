import base64
import hashlib
import hmac
import json
import re

import pytest
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF, HKDFExpand

from tools.vectors import secure_channel as sc

ERROR_CODES = {"bad_key_share", "auth_failed", "unsealed_frame", "truncated", "bad_payload", "replayed",
               "too_old"}


@pytest.fixture(scope="module")
def document():
    with open(sc.VECTOR_PATH, encoding="utf-8") as handle:
        return json.load(handle)


def section(document, name):
    return [case for case in document["cases"] if case["section"] == name]


def by_name(document, name):
    return next(case for case in document["cases"] if case["name"] == name)


def hexb(text):
    return bytes.fromhex(text)


# ---------------------------------------------------------------- drift and shape

def test_committed_vectors_match_a_fresh_build():
    with open(sc.VECTOR_PATH, encoding="utf-8") as handle:
        assert handle.read() == sc.render()


def test_check_mode_passes_on_the_committed_file():
    assert sc.main(["--check"]) == 0


def test_check_mode_fails_when_the_committed_file_drifts(tmp_path, monkeypatch):
    stale = tmp_path / "secure_channel.json"
    stale.write_text(sc.render().replace("auth_failed", "tag_failed", 1), encoding="utf-8")
    monkeypatch.setattr(sc, "VECTOR_PATH", str(stale))
    assert sc.main(["--check"]) == 1


def test_unknown_arguments_are_a_usage_error():
    assert sc.main(["--bogus"]) == 2


def test_two_builds_are_identical():
    assert sc.render() == sc.render()


def test_every_case_follows_the_shared_schema(document):
    assert isinstance(document["description"], str)
    for case in document["cases"]:
        assert set(case) == {"name", "section", "input", "expected"}
        assert case["name"].startswith(case["section"] + ": ")
        assert case["section"] in document["sections"]


def test_case_names_are_unique(document):
    names = [case["name"] for case in document["cases"]]
    assert len(names) == len(set(names))


def test_every_section_has_cases(document):
    for name in document["sections"]:
        assert section(document, name), name


def test_hex_fields_are_lowercase_without_separators(document):
    def walk(node, key=""):
        if isinstance(node, dict):
            for k, v in node.items():
                walk(v, k)
        elif isinstance(node, list):
            for v in node:
                walk(v, key)
        elif key.endswith("_hex") and node is not None:
            assert re.fullmatch(r"(?:[0-9a-f]{2})*", node), (key, node)
    walk(document)


def test_error_codes_are_the_documented_ones(document):
    codes = {case["expected"]["error"] for case in document["cases"] if "error" in case["expected"]}
    assert codes == ERROR_CODES
    for code in ERROR_CODES:
        assert code in document["description"]


# ---------------------------------------------------------------- primitives against references

def test_hkdf_matches_rfc5869_test_case_1():
    prk = sc.hkdf_extract(hexb("000102030405060708090a0b0c"), hexb("0b" * 22))
    assert prk.hex() == "077709362c2e32df0ddc3f0dc47bba6390b6c73bb50f9c3122ec844ad7c2b3e5"
    okm = sc.hkdf_expand(prk, hexb("f0f1f2f3f4f5f6f7f8f9"), 42)
    assert okm.hex() == ("3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf"
                         "34007208d5b887185865")


def test_key_expansions_match_the_cryptography_hkdf(document):
    for case in section(document, "keys"):
        ikm = hexb(case["expected"]["ikm_hex"])
        salt = hexb(case["input"]["nonce_hex"])
        prk = hexb(case["expected"]["prk_hex"])
        for label in ("c2s", "s2c", "media"):
            info = case["expected"][label]["info"].encode("ascii")
            okm = HKDF(hashes.SHA256(), 20, salt, info).derive(ikm)
            assert okm == HKDFExpand(hashes.SHA256(), 20, info).derive(prk)
            assert okm.hex() == case["expected"][label]["okm_hex"]
            assert case["expected"][label]["key_hex"] + case["expected"][label]["salt_hex"] == okm.hex()


def test_ikm_appends_the_raw_token_only_when_trusted(document):
    untrusted, trusted = section(document, "keys")[:2]
    assert untrusted["expected"]["ikm_hex"] == untrusted["input"]["shared_secret_hex"]
    assert trusted["expected"]["ikm_hex"] == trusted["input"]["shared_secret_hex"] + trusted["input"]["token_hex"]
    assert untrusted["expected"]["c2s"]["key_hex"] != trusted["expected"]["c2s"]["key_hex"]


def test_every_label_gives_different_keys(document):
    for case in section(document, "keys"):
        keys = {case["expected"][label]["okm_hex"] for label in ("c2s", "s2c", "media")}
        assert len(keys) == 3


def test_ecdh_is_symmetric(document):
    first, second, other = section(document, "ecdh")
    assert first["expected"]["shared_secret_hex"] == second["expected"]["shared_secret_hex"]
    assert other["expected"]["shared_secret_hex"] != first["expected"]["shared_secret_hex"]


def test_generator_key_share_is_the_sec2_base_point(document):
    case = by_name(document, "key_shares: scalar 1 gives the generator G")
    assert case["expected"]["key_share_hex"] == (
        "04" "6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296"
        "4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5")


def test_key_share_base64_is_standard_padded_encoding_of_the_hex(document):
    for case in section(document, "key_shares"):
        data = case["expected"] if "key_share_b64" in case["expected"] else case["input"]
        assert base64.b64decode(data["key_share_b64"], validate=True).hex() == data["key_share_hex"]


def test_valid_key_shares_pass_validation_and_invalid_ones_fail(document):
    for case in section(document, "key_shares"):
        if "error" in case["expected"]:
            with pytest.raises(sc.VectorError):
                sc.validate_key_share(hexb(case["input"]["key_share_hex"]))
        else:
            sc.validate_key_share(hexb(case["expected"]["key_share_hex"]))


def test_transcript_digest_is_sha256_of_the_message(document):
    digests = set()
    for case in section(document, "transcript"):
        message = hexb(case["expected"]["message_hex"])
        assert hashlib.sha256(message).hexdigest() == case["expected"]["th_hex"]
        assert message.startswith(b"tvcast v2" + hexb(case["input"]["sender_key_share_hex"]))
        digests.add(case["expected"]["th_hex"])
    assert len(digests) == len(section(document, "transcript"))


def test_proofs_reproduce_with_the_standard_hmac_module(document):
    for case in section(document, "token_proof") + section(document, "pin_proof"):
        if "proof_hex" not in case["expected"]:
            continue
        key = hexb(case["input"]["token_hex"]) if "token_hex" in case["input"] else case["input"]["pin"].encode()
        proof = hmac.new(key, hexb(case["expected"]["message_hex"]), hashlib.sha256).digest()
        assert proof.hex() == case["expected"]["proof_hex"]
        assert base64.b64encode(proof).decode() == case["expected"]["proof_b64"]


def test_wrong_proofs_differ_from_the_correct_proof(document):
    for name in ("token_proof", "pin_proof"):
        cases = section(document, name)
        correct = cases[0]["expected"]["proof_b64"]
        for case in cases:
            if case["expected"].get("verify") is False:
                assert case["input"]["candidate_proof_b64"] != correct


# ---------------------------------------------------------------- sealed frames and media

def test_sealed_frames_decrypt_to_their_plaintext(document):
    for case in section(document, "sealed_frames"):
        if "error" in case["expected"]:
            continue
        inp, exp = case["input"], case["expected"]
        frame = hexb(exp["hex"])
        nonce = hexb(inp["salt_hex"]) + inp["counter"].to_bytes(8, "big")
        assert nonce.hex() == exp["nonce_hex"]
        assert frame[:5].hex() == exp["aad_hex"]
        assert int.from_bytes(frame[:4], "big") == len(frame) - 4
        assert frame[4] == 0x40
        plaintext = AESGCM(hexb(inp["key_hex"])).decrypt(nonce, frame[5:], frame[:5])
        assert plaintext.hex() == inp["plaintext_hex"]
        assert plaintext[0] == inp["inner_type_code"]
        assert json.loads(plaintext[1:].decode("utf-8")) == inp["inner_json"]


def test_sealed_frame_keys_come_from_the_keys_section(document):
    keys = {("untrusted" if c["input"]["token_hex"] is None else "trusted"): c["expected"]
            for c in section(document, "keys")[:2]}
    for case in section(document, "sealed_frames"):
        inp = case["input"]
        label = keys[inp["keys"]][inp["direction"]]
        assert (inp["key_hex"], inp["salt_hex"]) == (label["key_hex"], label["salt_hex"])


def test_every_sealed_negative_case_fails_to_open(document):
    for case in section(document, "sealed_frames"):
        if "error" not in case["expected"]:
            continue
        inp = case["input"]
        with pytest.raises(sc.VectorError) as err:
            sc.open_frame(hexb(inp["key_hex"]), hexb(inp["salt_hex"]), inp["receive_counter"], hexb(inp["hex"]))
        assert err.value.code == case["expected"]["error"]


def test_media_datagrams_decrypt_with_the_header_as_aad(document):
    for case in section(document, "media_packets"):
        if "header" not in case["input"]:
            continue
        inp, exp = case["input"], case["expected"]
        datagram = hexb(exp["hex"])
        assert datagram[:16].hex() == exp["header_hex"]
        assert int.from_bytes(datagram[16:24], "big") == inp["counter"]
        assert len(datagram) == exp["datagram_length"] == 40 + len(hexb(inp["payload_hex"]))
        nonce = hexb(inp["salt_hex"]) + datagram[16:24]
        payload = AESGCM(hexb(inp["key_hex"])).decrypt(nonce, datagram[24:], datagram[:16])
        assert payload.hex() == inp["payload_hex"]


def test_media_header_keeps_the_v1_layout(document):
    case = by_name(document, "media_packets: video fragment, counter 0")
    assert case["expected"]["header_hex"] == "1003ffff0000000700015f9000000002"


def test_media_receive_cases_replay_through_the_reference_receiver(document):
    for case in section(document, "media_packets"):
        if "prior_hex" not in case["input"]:
            continue
        inp = case["input"]
        receiver = sc.MediaReceiver(hexb(inp["key_hex"]), hexb(inp["salt_hex"]))
        for item, accepted in zip(inp["prior_hex"], inp["prior_accepted"]):
            try:
                receiver.receive(hexb(item))
                assert accepted
            except sc.VectorError:
                assert not accepted
        try:
            counter, _ = receiver.receive(hexb(inp["hex"]))
            assert case["expected"] == {"accepted": True, "counter": counter,
                                        "payload_hex": case["expected"]["payload_hex"]}
        except sc.VectorError as err:
            assert case["expected"] == {"accepted": False, "error": err.code}


def _receiver_after(*counters):
    key, salt = bytes(16), bytes(4)
    receiver = sc.MediaReceiver(key, salt)
    header = sc.media_header(1, 0, 0, 0, 0, 0, 1)
    for counter in counters:
        receiver.receive(sc.seal_media(key, salt, header, counter, b"x")["datagram"])

    def send(counter):
        return receiver.receive(sc.seal_media(key, salt, header, counter, b"x")["datagram"])
    return send


@pytest.mark.parametrize("highest,counter,error", [
    (5000, 5000, "replayed"),
    (5000, 904, "too_old"),
    (5000, 905, None),
    (4096, 0, "too_old"),
    (4095, 0, None),
    (5000, 5001, None),
])
def test_replay_window_boundaries(highest, counter, error):
    send = _receiver_after(highest)
    if error is None:
        assert send(counter)[0] == counter
    else:
        with pytest.raises(sc.VectorError) as err:
            send(counter)
        assert err.value.code == error


def test_window_forgets_counters_that_fall_out_of_it_as_too_old_not_replayed():
    send = _receiver_after(0, 10000)
    with pytest.raises(sc.VectorError) as err:
        send(0)
    assert err.value.code == "too_old"


# ---------------------------------------------------------------- packetizer

@pytest.mark.parametrize("size,lengths", [
    (0, []), (1, [1]), (1159, [1159]), (1160, [1160]), (1161, [1160, 1]), (2320, [1160, 1160]),
    (2321, [1160, 1160, 1]),
])
def test_packetizer_v2_fragments(document, size, lengths):
    case = by_name(document, f"packetizer_v2: frame size {size} bytes")
    assert case["expected"]["maxPayload"] == 1160
    assert [f["payloadLength"] for f in case["expected"]["fragments"]] == lengths
    assert all(f["datagramLength"] <= 1200 for f in case["expected"]["fragments"])
