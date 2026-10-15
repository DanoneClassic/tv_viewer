"""Reference implementation of protocol v2 encryption and generator of its golden vectors.

    python3 -m tools.vectors            # rewrite specs/vectors/secure_channel.json
    python3 -m tools.vectors --check    # exit 1 if the committed file differs from a fresh build

docs/adr/008-encrypted-channels.md is normative for the byte layouts; docs/protocol.md §2.5
summarises it. This module is written independently of the Swift and Kotlin code so that the
vectors catch a misreading shared by both. HMAC, SHA-256 and HKDF use only the standard library
(``hmac``/``hashlib``) so every proof and key can be reproduced with nothing but Python; ECDH and
AES-GCM use the ``cryptography`` package. Every input is fixed, so the output is deterministic.
"""

import base64
import hashlib
import hmac
import json
import os
import struct
import sys
from typing import Dict, List, Optional, Sequence, Tuple

from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
VECTOR_PATH = os.path.join(ROOT, "specs", "vectors", "secure_channel.json")

TRANSCRIPT_LABEL = b"tvcast v2"
TOKEN_LABEL = b"tvcast v2 token"
PIN_LABEL = b"tvcast v2 pin"
KEY_LABELS = (b"tvcast v2 c2s", b"tvcast v2 s2c", b"tvcast v2 media")
LABEL_NAMES = {b"tvcast v2 c2s": "c2s", b"tvcast v2 s2c": "s2c", b"tvcast v2 media": "media"}

SEALED_TYPE = 0x40
TAG_LEN = 16
KEY_LEN = 16
SALT_LEN = 4
MEDIA_HEADER_LEN = 16
MEDIA_COUNTER_LEN = 8
MAX_DATAGRAM = 1200
MAX_MEDIA_PAYLOAD = MAX_DATAGRAM - MEDIA_HEADER_LEN - MEDIA_COUNTER_LEN - TAG_LEN
REPLAY_WINDOW = 4096
U64_MAX = 2 ** 64 - 1

# P-256 domain parameters (SEC 2), used to validate key shares independently of the library.
P256_P = 0xffffffff00000001000000000000000000000000ffffffffffffffffffffffff
P256_B = 0x5ac635d8aa3a93e7b3ebbd55769886bc651d06b0cc53b0f63bce3c3e27d2604b
P256_N = 0xffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551

# Fixed test inputs. The private scalars are arbitrary values in [1, n-1]; they are test keys
# only and appear nowhere in production.
SENDER_SCALAR = 0xc9afa9d845ba75166b5c215767b1d6934e50c3db36e89b127b8a622b120f6721
RECEIVER_SCALAR = 0x7d7dc5f71eb29ddaf80d6214632eeae03d9058af1fb6d22ed80badb62bc1a534
OTHER_SENDER_SCALAR = 0x38f65d6dce47676044d58ce5139582d568f64bb16098d179dbab07741dd5caf5
NONCE = bytes.fromhex("a0a1a2a3a4a5a6a7a8a9aaabacadaeaf")
TOKEN = bytes(range(0x20, 0x40))
OTHER_TOKEN = bytes(range(0x21, 0x41))
SENDER_ID = "mac-9c2f"
RECEIVER_ID = "tv-8c7e"
CYRILLIC_SENDER_ID = "макбук-данила"
PIN = "1234"


class VectorError(Exception):
    """A protocol-level failure, carrying one of the stable error codes of specs/README.md."""

    def __init__(self, code: str):
        super().__init__(code)
        self.code = code


# ---------------------------------------------------------------- primitives

def b64(data: bytes) -> str:
    return base64.b64encode(data).decode("ascii")


def canonical_json(obj) -> bytes:
    return json.dumps(obj, separators=(",", ":"), sort_keys=True, ensure_ascii=False).encode("utf-8")


def hmac_sha256(key: bytes, message: bytes) -> bytes:
    return hmac.new(key, message, hashlib.sha256).digest()


def hkdf_extract(salt: bytes, ikm: bytes) -> bytes:
    return hmac_sha256(salt, ikm)


def hkdf_expand(prk: bytes, info: bytes, length: int) -> bytes:
    okm, block, counter = b"", b"", 1
    while len(okm) < length:
        block = hmac_sha256(prk, block + info + bytes([counter]))
        okm += block
        counter += 1
    return okm[:length]


def public_point(scalar: int) -> bytes:
    key = ec.derive_private_key(scalar, ec.SECP256R1())
    return key.public_key().public_bytes(
        serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint)


def validate_key_share(share: bytes) -> Tuple[int, int]:
    """Accepts only a 65-byte uncompressed point that lies on P-256."""
    if len(share) != 65 or share[0] != 0x04:
        raise VectorError("bad_key_share")
    x = int.from_bytes(share[1:33], "big")
    y = int.from_bytes(share[33:], "big")
    if x >= P256_P or y >= P256_P or (y * y - (x ** 3 - 3 * x + P256_B)) % P256_P != 0:
        raise VectorError("bad_key_share")
    return x, y


def ecdh(scalar: int, peer_share: bytes) -> bytes:
    validate_key_share(peer_share)
    private = ec.derive_private_key(scalar, ec.SECP256R1())
    peer = ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), peer_share)
    return private.exchange(ec.ECDH(), peer)


def transcript_hash(sender_share: bytes, receiver_share: bytes, nonce: bytes,
                    sender_id: str, receiver_id: str) -> bytes:
    return hashlib.sha256(TRANSCRIPT_LABEL + sender_share + receiver_share + nonce
                          + sender_id.encode("utf-8") + b"\x00"
                          + receiver_id.encode("utf-8")).digest()


def token_proof(token: bytes, sender_share: bytes, sender_id: str) -> bytes:
    return hmac_sha256(token, TOKEN_LABEL + sender_share + sender_id.encode("utf-8"))


def pin_proof(pin: str, th: bytes) -> bytes:
    return hmac_sha256(pin.encode("utf-8"), PIN_LABEL + th)


def derive_keys(shared_secret: bytes, nonce: bytes, token: Optional[bytes]) -> Dict:
    ikm = shared_secret + (token or b"")
    prk = hkdf_extract(nonce, ikm)
    labels = {}
    for label in KEY_LABELS:
        okm = hkdf_expand(prk, label, KEY_LEN + SALT_LEN)
        labels[LABEL_NAMES[label]] = {"okm": okm, "key": okm[:KEY_LEN], "salt": okm[KEY_LEN:]}
    return {"ikm": ikm, "prk": prk, "labels": labels}


def gcm_nonce(salt: bytes, counter: int) -> bytes:
    return salt + struct.pack(">Q", counter)


def seal_frame(key: bytes, salt: bytes, counter: int, plaintext: bytes, aad_override=None) -> Dict:
    length = 1 + len(plaintext) + TAG_LEN
    header = struct.pack(">IB", length, SEALED_TYPE)
    aad = header if aad_override is None else aad_override
    sealed = AESGCM(key).encrypt(gcm_nonce(salt, counter), plaintext, aad)
    return {"header": header, "nonce": gcm_nonce(salt, counter), "ciphertext": sealed[:-TAG_LEN],
            "tag": sealed[-TAG_LEN:], "frame": header + sealed}


def open_frame(key: bytes, salt: bytes, counter: int, frame: bytes) -> Tuple[int, bytes]:
    """Opens one complete outer frame at the receiver's next expected counter."""
    length, outer_type = struct.unpack(">IB", frame[:5])
    if outer_type != SEALED_TYPE:
        raise VectorError("unsealed_frame")
    payload = frame[5:5 + length - 1]
    if len(payload) < TAG_LEN:
        raise VectorError("truncated")
    try:
        plaintext = AESGCM(key).decrypt(gcm_nonce(salt, counter), payload, frame[:5])
    except InvalidTag:
        raise VectorError("auth_failed") from None
    if not plaintext:
        raise VectorError("bad_payload")
    return plaintext[0], plaintext[1:]


def media_header(stream: int, flags: int, sequence: int, frame_id: int, timestamp: int,
                 fragment_index: int, fragment_count: int) -> bytes:
    return struct.pack(">BBHIIHH", (1 << 4) | stream, flags, sequence, frame_id, timestamp,
                       fragment_index, fragment_count)


def seal_media(key: bytes, salt: bytes, header: bytes, counter: int, payload: bytes) -> Dict:
    sealed = AESGCM(key).encrypt(gcm_nonce(salt, counter), payload, header)
    counter_bytes = struct.pack(">Q", counter)
    return {"nonce": gcm_nonce(salt, counter), "ciphertext": sealed[:-TAG_LEN],
            "tag": sealed[-TAG_LEN:], "datagram": header + counter_bytes + sealed}


class MediaReceiver:
    """Authenticates datagrams and applies the replay window (ADR-008 "Media")."""

    def __init__(self, key: bytes, salt: bytes):
        self._aead = AESGCM(key)
        self._salt = salt
        self._highest: Optional[int] = None
        self._seen = set()

    def receive(self, datagram: bytes) -> Tuple[int, bytes]:
        if len(datagram) < MEDIA_HEADER_LEN + MEDIA_COUNTER_LEN + TAG_LEN:
            raise VectorError("truncated")
        header = datagram[:MEDIA_HEADER_LEN]
        (counter,) = struct.unpack(">Q", datagram[MEDIA_HEADER_LEN:MEDIA_HEADER_LEN + 8])
        try:
            payload = self._aead.decrypt(gcm_nonce(self._salt, counter),
                                         datagram[MEDIA_HEADER_LEN + 8:], header)
        except InvalidTag:
            raise VectorError("auth_failed") from None
        self._check_window(counter)
        self._accept(counter)
        return counter, payload

    def _check_window(self, counter: int) -> None:
        if self._highest is None or counter > self._highest:
            return
        if self._highest - counter >= REPLAY_WINDOW:
            raise VectorError("too_old")
        if counter in self._seen:
            raise VectorError("replayed")

    def _accept(self, counter: int) -> None:
        self._seen.add(counter)
        if self._highest is None or counter > self._highest:
            self._highest = counter
        self._seen = {c for c in self._seen if self._highest - c < REPLAY_WINDOW}


def fragment_lengths(frame_size: int) -> List[int]:
    full, rest = divmod(frame_size, MAX_MEDIA_PAYLOAD)
    return [MAX_MEDIA_PAYLOAD] * full + ([rest] if rest else [])


# ---------------------------------------------------------------- fixed session material

class Session:
    """The fixed handshake used by most cases: SENDER_SCALAR talks to RECEIVER_SCALAR."""

    def __init__(self):
        self.sender_share = public_point(SENDER_SCALAR)
        self.receiver_share = public_point(RECEIVER_SCALAR)
        self.shared = ecdh(SENDER_SCALAR, self.receiver_share)
        self.th = transcript_hash(self.sender_share, self.receiver_share, NONCE, SENDER_ID, RECEIVER_ID)
        self.untrusted = derive_keys(self.shared, NONCE, None)
        self.trusted = derive_keys(self.shared, NONCE, TOKEN)

    def keys(self, trust: str, label: str) -> Tuple[bytes, bytes]:
        entry = (self.trusted if trust == "trusted" else self.untrusted)["labels"][label]
        return entry["key"], entry["salt"]


def _case(section: str, name: str, inp: Dict, expected: Dict) -> Dict:
    return {"name": f"{section}: {name}", "section": section, "input": inp, "expected": expected}


def _flip(data: bytes, index: int) -> bytes:
    out = bytearray(data)
    out[index] ^= 0x01
    return bytes(out)


# ---------------------------------------------------------------- sections

def key_share_cases(s: Session) -> List[Dict]:
    cases = []
    for name, scalar in (("fixed sender scalar", SENDER_SCALAR),
                         ("fixed receiver scalar", RECEIVER_SCALAR),
                         ("scalar 1 gives the generator G", 1),
                         ("scalar n-1 gives -G (same x, y = p - Gy)", P256_N - 1)):
        point = public_point(scalar)
        cases.append(_case("key_shares", name, {"private_scalar_hex": f"{scalar:064x}"},
                           {"key_share_hex": point.hex(), "key_share_b64": b64(point)}))
    g = public_point(1)
    invalid = (
        ("64 bytes: uncompressed point without the 0x04 prefix", g[1:]),
        ("66 bytes: valid point with a trailing byte", g + b"\x00"),
        ("33 bytes: compressed form of G", bytes([0x02 + (g[-1] & 1)]) + g[1:33]),
        ("65 bytes with prefix 0x05 instead of 0x04", b"\x05" + g[1:]),
        ("65 bytes, point not on the curve (Gy + 1)", g[:64] + bytes([(g[64] + 1) & 0xff])),
        ("65 bytes, x = p (coordinate out of range)", b"\x04" + P256_P.to_bytes(32, "big") + g[33:]),
        ("empty key share", b""),
    )
    for name, share in invalid:
        _expect_error(validate_key_share, share)
        cases.append(_case("key_shares", f"invalid: {name}",
                           {"key_share_hex": share.hex(), "key_share_b64": b64(share)},
                           {"error": "bad_key_share"}))
    return cases


def _expect_error(fn, *args) -> str:
    try:
        fn(*args)
    except VectorError as err:
        return err.code
    raise AssertionError("expected a VectorError")


def ecdh_cases(s: Session) -> List[Dict]:
    other = public_point(OTHER_SENDER_SCALAR)
    return [
        _case("ecdh", "sender private x receiver share",
              {"private_scalar_hex": f"{SENDER_SCALAR:064x}", "peer_key_share_hex": s.receiver_share.hex()},
              {"shared_secret_hex": s.shared.hex()}),
        _case("ecdh", "receiver private x sender share (same secret)",
              {"private_scalar_hex": f"{RECEIVER_SCALAR:064x}", "peer_key_share_hex": s.sender_share.hex()},
              {"shared_secret_hex": ecdh(RECEIVER_SCALAR, s.sender_share).hex()}),
        _case("ecdh", "receiver private x a different sender share (different secret)",
              {"private_scalar_hex": f"{RECEIVER_SCALAR:064x}", "peer_key_share_hex": other.hex()},
              {"shared_secret_hex": ecdh(RECEIVER_SCALAR, other).hex()}),
    ]


def transcript_cases(s: Session) -> List[Dict]:
    def case(name, sender_share, receiver_share, nonce, sender_id, receiver_id):
        message = (TRANSCRIPT_LABEL + sender_share + receiver_share + nonce
                   + sender_id.encode("utf-8") + b"\x00" + receiver_id.encode("utf-8"))
        return _case("transcript", name,
                     {"sender_key_share_hex": sender_share.hex(), "receiver_key_share_hex": receiver_share.hex(),
                      "nonce_hex": nonce.hex(), "nonce_b64": b64(nonce),
                      "sender_device_id": sender_id, "receiver_device_id": receiver_id},
                     {"message_hex": message.hex(),
                      "th_hex": transcript_hash(sender_share, receiver_share, nonce, sender_id, receiver_id).hex()})
    other = public_point(OTHER_SENDER_SCALAR)
    return [
        case("fixed session, ascii ids", s.sender_share, s.receiver_share, NONCE, SENDER_ID, RECEIVER_ID),
        case("non-ASCII Cyrillic sender id", s.sender_share, s.receiver_share, NONCE, CYRILLIC_SENDER_ID, RECEIVER_ID),
        case("separator placement: ids 'mac-9c2ft' + 'v-8c7e' differ from 'mac-9c2f' + 'tv-8c7e'",
             s.sender_share, s.receiver_share, NONCE, SENDER_ID + "t", RECEIVER_ID[1:]),
        case("key shares swapped (order matters)", s.receiver_share, s.sender_share, NONCE, SENDER_ID, RECEIVER_ID),
        case("different sender key share", other, s.receiver_share, NONCE, SENDER_ID, RECEIVER_ID),
        case("nonce with last byte changed", s.sender_share, s.receiver_share, _flip(NONCE, 15), SENDER_ID, RECEIVER_ID),
    ]


def token_proof_cases(s: Session) -> List[Dict]:
    other = public_point(OTHER_SENDER_SCALAR)

    def case(name, token, share, sender_id, candidate=None):
        inp = {"token_hex": token.hex(), "token_b64": b64(token), "sender_key_share_hex": share.hex(),
               "sender_device_id": sender_id}
        if candidate is None:
            message = TOKEN_LABEL + share + sender_id.encode("utf-8")
            proof = token_proof(token, share, sender_id)
            return _case("token_proof", name, inp,
                         {"message_hex": message.hex(), "proof_hex": proof.hex(), "proof_b64": b64(proof)})
        inp["candidate_proof_b64"] = b64(candidate)
        return _case("token_proof", name, inp, {"verify": False})

    return [
        case("fixed token, fixed sender share, ascii id", TOKEN, s.sender_share, SENDER_ID),
        case("non-ASCII Cyrillic sender id", TOKEN, s.sender_share, CYRILLIC_SENDER_ID),
        case("wrong: proof made with a different token", TOKEN, s.sender_share, SENDER_ID,
             token_proof(OTHER_TOKEN, s.sender_share, SENDER_ID)),
        case("wrong: replayed proof from an earlier HELLO with another key share", TOKEN, s.sender_share, SENDER_ID,
             token_proof(TOKEN, other, SENDER_ID)),
        case("wrong: proof made for another device id", TOKEN, s.sender_share, SENDER_ID,
             token_proof(TOKEN, s.sender_share, CYRILLIC_SENDER_ID)),
        case("wrong: proof keyed with UTF-8 of the base64 token text instead of the raw 32 bytes",
             TOKEN, s.sender_share, SENDER_ID, token_proof(b64(TOKEN).encode("ascii"), s.sender_share, SENDER_ID)),
        case("wrong: proof without the 'tvcast v2 token' label", TOKEN, s.sender_share, SENDER_ID,
             hmac_sha256(TOKEN, s.sender_share + SENDER_ID.encode("utf-8"))),
    ]


def pin_proof_cases(s: Session) -> List[Dict]:
    def case(name, pin, th, candidate=None):
        inp = {"pin": pin, "th_hex": th.hex()}
        if candidate is None:
            proof = pin_proof(pin, th)
            return _case("pin_proof", name, inp,
                         {"message_hex": (PIN_LABEL + th).hex(), "proof_hex": proof.hex(), "proof_b64": b64(proof)})
        inp["candidate_proof_b64"] = b64(candidate)
        return _case("pin_proof", name, inp, {"verify": False})

    cyr_th = transcript_hash(s.sender_share, s.receiver_share, NONCE, CYRILLIC_SENDER_ID, RECEIVER_ID)
    return [
        case("pin 1234 over the fixed session th", PIN, s.th),
        case("pin 0000 over the fixed session th", "0000", s.th),
        case("pin 9999 over the fixed session th", "9999", s.th),
        case("pin 1234 over the Cyrillic-sender th", PIN, cyr_th),
        case("wrong: proof made with pin 1235", PIN, s.th, pin_proof("1235", s.th)),
        case("wrong: proof over another th (Cyrillic sender)", PIN, s.th, pin_proof(PIN, cyr_th)),
        case("wrong: v1-style proof HMAC(pin, nonce || senderId)", PIN, s.th,
             hmac_sha256(PIN.encode("utf-8"), NONCE + SENDER_ID.encode("utf-8"))),
        case("wrong: proof without the 'tvcast v2 pin' label", PIN, s.th, hmac_sha256(PIN.encode("utf-8"), s.th)),
    ]


def key_cases(s: Session) -> List[Dict]:
    def case(name, nonce, token):
        keys = derive_keys(s.shared, nonce, token)
        inp = {"shared_secret_hex": s.shared.hex(), "nonce_hex": nonce.hex(),
               "token_hex": token.hex() if token else None}
        labels = {}
        for label in KEY_LABELS:
            entry = keys["labels"][LABEL_NAMES[label]]
            labels[LABEL_NAMES[label]] = {"info": label.decode("ascii"), "okm_hex": entry["okm"].hex(),
                                          "key_hex": entry["key"].hex(), "salt_hex": entry["salt"].hex()}
        return _case("keys", name, inp, {"ikm_hex": keys["ikm"].hex(), "prk_hex": keys["prk"].hex(), **labels})

    return [
        case("untrusted session (ikm = shared secret)", NONCE, None),
        case("trusted session (ikm = shared secret || token)", NONCE, TOKEN),
        case("untrusted session, nonce first byte changed (the nonce is the HKDF salt)", _flip(NONCE, 0), None),
    ]


C2S_PLAINTEXTS = [
    ("PAIR_CONFIRM", 0x03, lambda s: {"proof": b64(pin_proof(PIN, s.th))}),
    ("STREAM_START", 0x10, lambda s: {"audio": {"channels": 2, "codec": "pcm", "sampleRate": 48000},
                                      "video": {"bitrate": 12000000, "codec": "h264", "fps": 60,
                                                "height": 1080, "width": 1920}}),
]
S2C_PLAINTEXTS = [
    ("PAIR_RESULT", 0x04, lambda s: {"attemptsLeft": 3, "ok": True, "pairingToken": b64(TOKEN)}),
    ("STREAM_STARTED", 0x11, lambda s: {"mediaPort": 47801}),
]


def _plaintext(type_code: int, payload: Dict) -> bytes:
    return bytes([type_code]) + canonical_json(payload)


def _sealed_case(s: Session, name: str, direction: str, trust: str, counter: int,
                 type_name: str, type_code: int, payload: Dict) -> Dict:
    key, salt = s.keys(trust, direction)
    plaintext = _plaintext(type_code, payload)
    sealed = seal_frame(key, salt, counter, plaintext)
    assert open_frame(key, salt, counter, sealed["frame"]) == (type_code, plaintext[1:])
    return _case("sealed_frames", name,
                 {"direction": direction, "keys": trust, "key_hex": key.hex(), "salt_hex": salt.hex(),
                  "counter": counter, "inner_type": type_name, "inner_type_code": type_code,
                  "inner_json": payload, "plaintext_hex": plaintext.hex()},
                 {"nonce_hex": sealed["nonce"].hex(), "aad_hex": sealed["header"].hex(),
                  "ciphertext_hex": sealed["ciphertext"].hex(), "tag_hex": sealed["tag"].hex(),
                  "hex": sealed["frame"].hex()})


def _open_error_case(name: str, key: bytes, salt: bytes, receive_counter: int, frame: bytes,
                     direction: str, trust: str) -> Dict:
    code = _expect_error(open_frame, key, salt, receive_counter, frame)
    return _case("sealed_frames", name,
                 {"direction": direction, "keys": trust, "key_hex": key.hex(), "salt_hex": salt.hex(),
                  "receive_counter": receive_counter, "hex": frame.hex()},
                 {"error": code})


def sealed_frame_cases(s: Session) -> List[Dict]:
    cases = []
    for counter, (type_name, code, payload) in enumerate(C2S_PLAINTEXTS):
        cases.append(_sealed_case(s, f"c2s {type_name} counter {counter}", "c2s", "untrusted",
                                  counter, type_name, code, payload(s)))
    for counter, (type_name, code, payload) in enumerate(S2C_PLAINTEXTS):
        cases.append(_sealed_case(s, f"s2c {type_name} counter {counter}", "s2c", "untrusted",
                                  counter, type_name, code, payload(s)))
    big = 2 ** 32
    cases.append(_sealed_case(s, f"c2s PING counter 2^32 ({big}, needs all 8 counter bytes)", "c2s",
                              "untrusted", big, "PING", 0x30, {"t": 123456}))
    cases.append(_sealed_case(s, "s2c KEYFRAME_REQUEST counter 2^64-1 (last counter)", "s2c",
                              "untrusted", U64_MAX, "KEYFRAME_REQUEST", 0x20, {}))
    cases.append(_sealed_case(s, "c2s PING counter 0, trusted keys", "c2s", "trusted", 0, "PING", 0x30,
                              {"t": 123456}))
    cases.append(_sealed_case(s, "c2s unknown inner type 0x55 counter 1, trusted keys (authentic, ignored)",
                              "c2s", "trusted", 1, "UNKNOWN", 0x55, {}))
    cases.append(_sealed_case(s, "s2c PONG counter 1, trusted keys", "s2c", "trusted", 1, "PONG", 0x31,
                              {"t": 123456}))
    cases.append(_sealed_case(s, "s2c BYE counter 0, trusted keys", "s2c", "trusted", 0, "BYE", 0x7F,
                              {"reason": "user"}))
    cases.extend(_sealed_negative_cases(s))
    return cases


def _sealed_negative_cases(s: Session) -> List[Dict]:
    key, salt = s.keys("untrusted", "c2s")
    ping = _plaintext(0x30, {"t": 123456})
    frame0 = seal_frame(key, salt, 0, ping)["frame"]
    frame1 = seal_frame(key, salt, 1, ping)["frame"]
    frame2 = seal_frame(key, salt, 2, ping)["frame"]
    s2c_key, s2c_salt = s.keys("untrusted", "s2c")
    t_key, t_salt = s.keys("trusted", "c2s")
    no_aad = seal_frame(key, salt, 0, ping, aad_override=b"")["frame"]
    trusted0 = seal_frame(t_key, t_salt, 0, ping)["frame"]
    empty = seal_frame(key, salt, 0, b"")["frame"]
    wrong_salt = seal_frame(key, s2c_salt, 0, ping)["frame"]
    other = derive_keys(s.shared, _flip(NONCE, 0), None)["labels"]["c2s"]
    other_nonce = seal_frame(other["key"], other["salt"], 0, ping)["frame"]
    short = struct.pack(">IB", 16, SEALED_TYPE) + bytes(15)
    unsealed = struct.pack(">IB", len(ping), ping[0]) + ping[1:]
    hello_ack_like = struct.pack(">IB", 3, 0x02) + b"{}"
    return [
        _open_error_case("flipped last tag byte", key, salt, 0, _flip(frame0, len(frame0) - 1), "c2s", "untrusted"),
        _open_error_case("flipped first ciphertext byte (inner type)", key, salt, 0, _flip(frame0, 5), "c2s",
                         "untrusted"),
        _open_error_case("gap: frame sealed at counter 1 arrives when 0 is expected", key, salt, 0, frame1,
                         "c2s", "untrusted"),
        _open_error_case("repeat: frame sealed at counter 0 arrives again when 1 is expected", key, salt, 1,
                         frame0, "c2s", "untrusted"),
        _open_error_case("gap: frame sealed at counter 2 arrives when 1 is expected", key, salt, 1, frame2,
                         "c2s", "untrusted"),
        _open_error_case("sealed without the 5-byte header as aad", key, salt, 0, no_aad, "c2s", "untrusted"),
        _open_error_case("c2s frame opened with the s2c key (wrong direction label)", s2c_key, s2c_salt, 0,
                         frame0, "s2c", "untrusted"),
        _open_error_case("sealed with the c2s key but the s2c nonce salt", key, salt, 0, wrong_salt, "c2s",
                         "untrusted"),
        _open_error_case("sealed with c2s keys derived from another nonce (wrong HKDF salt)", key, salt, 0,
                         other_nonce, "c2s", "untrusted"),
        _open_error_case("frame sealed with trusted keys opened with untrusted keys (token left out of ikm)",
                         key, salt, 0, trusted0, "c2s", "untrusted"),
        _open_error_case("frame sealed with untrusted keys opened with trusted keys (token added to ikm)",
                         t_key, t_salt, 0, frame0, "c2s", "trusted"),
        _open_error_case("unsealed v1 PING after HELLO_ACK", key, salt, 0, unsealed, "c2s", "untrusted"),
        _open_error_case("unsealed HELLO_ACK-typed frame after HELLO_ACK", key, salt, 0, hello_ack_like, "c2s",
                         "untrusted"),
        _open_error_case("sealed payload of 15 bytes (shorter than the tag)", key, salt, 0, short, "c2s",
                         "untrusted"),
        _open_error_case("authentic sealed frame with empty plaintext (no inner type byte)", key, salt, 0, empty,
                         "c2s", "untrusted"),
    ]


VIDEO_HEADER = dict(stream=0, flags=3, sequence=65535, frame_id=7, timestamp=90000,
                    fragment_index=0, fragment_count=2)
AUDIO_HEADER = dict(stream=1, flags=0, sequence=0, frame_id=0, timestamp=240,
                    fragment_index=0, fragment_count=1)


def _header_json(h: Dict) -> Dict:
    return {"stream": h["stream"], "flags": h["flags"], "sequence": h["sequence"], "frameId": h["frame_id"],
            "timestamp": h["timestamp"], "fragmentIndex": h["fragment_index"], "fragmentCount": h["fragment_count"]}


def _media_case(s: Session, name: str, trust: str, header: Dict, counter: int, payload: bytes) -> Dict:
    key, salt = s.keys(trust, "media")
    head = media_header(**header)
    sealed = seal_media(key, salt, head, counter, payload)
    assert MediaReceiver(key, salt).receive(sealed["datagram"]) == (counter, payload)
    return _case("media_packets", name,
                 {"keys": trust, "key_hex": key.hex(), "salt_hex": salt.hex(), "header": _header_json(header),
                  "counter": counter, "payload_hex": payload.hex()},
                 {"header_hex": head.hex(), "nonce_hex": sealed["nonce"].hex(),
                  "ciphertext_hex": sealed["ciphertext"].hex(), "tag_hex": sealed["tag"].hex(),
                  "hex": sealed["datagram"].hex(), "datagram_length": len(sealed["datagram"])})


def _datagram(s: Session, counter: int, header=None, payload=b"\xab\xcd", trust="untrusted") -> bytes:
    key, salt = s.keys(trust, "media")
    return seal_media(key, salt, media_header(**(header or AUDIO_HEADER)), counter, payload)["datagram"]


def _receive_case(s: Session, name: str, prior: Sequence[bytes], datagram: bytes) -> Dict:
    key, salt = s.keys("untrusted", "media")
    receiver = MediaReceiver(key, salt)
    prior_accepted = []
    for item in prior:
        try:
            receiver.receive(item)
            prior_accepted.append(True)
        except VectorError:
            prior_accepted.append(False)
    try:
        counter, payload = receiver.receive(datagram)
        expected = {"accepted": True, "counter": counter, "payload_hex": payload.hex()}
    except VectorError as err:
        expected = {"accepted": False, "error": err.code}
    return _case("media_packets", name,
                 {"keys": "untrusted", "key_hex": key.hex(), "salt_hex": salt.hex(),
                  "prior_hex": [p.hex() for p in prior], "prior_accepted": prior_accepted,
                  "hex": datagram.hex()}, expected)


def media_packet_cases(s: Session) -> List[Dict]:
    pcm = bytes((i * 7) & 0xff for i in range(960))
    cases = [
        _media_case(s, "video fragment, counter 0", "untrusted", VIDEO_HEADER, 0, bytes(range(32))),
        _media_case(s, "audio packet, counter 1 (one counter across both streams)", "untrusted", AUDIO_HEADER, 1, pcm),
        _media_case(s, "video fragment, counter 2^32 + 7 (needs all 8 counter bytes)", "untrusted",
                    VIDEO_HEADER, 2 ** 32 + 7, bytes(range(32))),
        _media_case(s, "video fragment with the maximum payload 1160 -> 1200-byte datagram", "untrusted",
                    VIDEO_HEADER, 3, bytes(i & 0xff for i in range(MAX_MEDIA_PAYLOAD))),
        _media_case(s, "empty payload -> 40-byte datagram (header + counter + tag)", "untrusted",
                    AUDIO_HEADER, 4, b""),
        _media_case(s, "video fragment, counter 0, trusted keys", "trusted", VIDEO_HEADER, 0, bytes(range(32))),
    ]
    d0 = _datagram(s, 0)
    d5000 = _datagram(s, 5000)
    forged_high = _flip(_datagram(s, 10000), 39)
    cases += [
        _receive_case(s, "first datagram with counter 0 is accepted", [], d0),
        _receive_case(s, "first datagram may start at any counter (5000)", [], d5000),
        _receive_case(s, "flipped last tag byte -> dropped", [], _flip(d0, len(d0) - 1)),
        _receive_case(s, "flipped header flags byte (header is aad) -> dropped", [], _flip(d0, 1)),
        _receive_case(s, "counter field changed 0 -> 1 (counter is the nonce) -> dropped", [], _flip(d0, 23)),
        _receive_case(s, "39-byte datagram (one short of header + counter + tag) -> dropped", [], d0[:39]),
        _receive_case(s, "datagram sealed with trusted media keys, session untrusted -> dropped", [],
                      _datagram(s, 0, trust="trusted")),
        _receive_case(s, "replay: counter 0 again after 0", [d0], d0),
        _receive_case(s, "replay: counter 5000 again after 5000", [d5000], d5000),
        _receive_case(s, "reordered: 4999 after 5000 is accepted", [d5000], _datagram(s, 4999)),
        _receive_case(s, "next: 5001 after 5000 is accepted", [d5000], _datagram(s, 5001)),
        _receive_case(s, "replay below the highest: 4999 again after 5000, 4999", [d5000, _datagram(s, 4999)],
                      _datagram(s, 4999)),
        _receive_case(s, "window edge: 905 (4095 behind 5000) is accepted", [d5000], _datagram(s, 905)),
        _receive_case(s, "window edge: 904 (4096 behind 5000) is too old", [d5000], _datagram(s, 904)),
        _receive_case(s, "far behind: 0 after 5000 is too old", [d5000], d0),
        _receive_case(s, "a forged datagram with counter 10000 does not move the window", [d5000, forged_high],
                      _datagram(s, 905)),
        _receive_case(s, "0 after 4095 is accepted (4095 behind, never seen)", [_datagram(s, 4095)], d0),
        _receive_case(s, "0 after 4096 is too old", [_datagram(s, 4096)], d0),
    ]
    return cases


def packetizer_cases() -> List[Dict]:
    cases = []
    for size in (0, 1, 1159, 1160, 1161, 2320, 2321):
        lengths = fragment_lengths(size)
        fragments = [{"fragmentIndex": i, "fragmentCount": len(lengths), "payloadLength": n,
                      "datagramLength": MEDIA_HEADER_LEN + MEDIA_COUNTER_LEN + n + TAG_LEN}
                     for i, n in enumerate(lengths)]
        cases.append(_case("packetizer_v2", f"frame size {size} bytes",
                           {"frameSizeBytes": size}, {"maxPayload": MAX_MEDIA_PAYLOAD, "fragments": fragments}))
    lengths = fragment_lengths(2321)
    cases.append(_case("packetizer_v2", "frame size 2321 bytes with next packet counter 7",
                       {"frameSizeBytes": 2321, "startCounter": 7},
                       {"maxPayload": MAX_MEDIA_PAYLOAD, "nextCounter": 7 + len(lengths),
                        "fragments": [{"fragmentIndex": i, "fragmentCount": len(lengths), "payloadLength": n,
                                       "counter": 7 + i} for i, n in enumerate(lengths)]}))
    return cases


# ---------------------------------------------------------------- document

SECTIONS = {
    "key_shares": (
        "keyShare encoding (ADR-008 'Key agreement'). input.private_scalar_hex is a 32-byte big-endian P-256 "
        "scalar; expected.key_share_hex is the 65-byte SEC1 uncompressed point 04||X||Y and key_share_b64 its "
        "standard padded base64 (the HELLO/HELLO_ACK 'keyShare' field). Invalid cases give a received keyShare "
        "(hex and base64) that must be rejected with error 'bad_key_share': anything other than 65 bytes, a "
        "prefix other than 0x04, a coordinate >= p, or a point not on P-256 (compressed points are not accepted)."),
    "ecdh": (
        "ECDH on P-256. expected.shared_secret_hex is the 32-byte big-endian x-coordinate of d*Q (what "
        "CryptoKit SharedSecret and JCA KeyAgreement 'ECDH' return). Rows 1 and 2 must be equal (symmetry)."),
    "transcript": (
        "th = SHA-256('tvcast v2' || senderKeyShare || receiverKeyShare || nonce || UTF8(senderDeviceId) || 0x00 "
        "|| UTF8(receiverDeviceId)). 'tvcast v2' is its 9 ASCII bytes with no terminator; key shares are the "
        "raw 65-byte points (not base64 text); nonce is the raw 16 bytes; 0x00 is ONE zero byte. Sender = the Mac "
        "(sends HELLO), receiver = the TV. expected.message_hex is the exact hash input, th_hex the digest."),
    "token_proof": (
        "HELLO.tokenProof = base64(HMAC-SHA256(key = token, 'tvcast v2 token' || senderKeyShare || "
        "UTF8(senderDeviceId))). key is the RAW 32 token bytes (base64-decoded pairingToken), not its base64 "
        "text. A positive case gives message_hex, proof_hex and proof_b64. A negative case gives "
        "input.candidate_proof_b64 which must NOT verify against input (expected.verify false; the receiver "
        "answers pairing_required)."),
    "pin_proof": (
        "PAIR_CONFIRM.proof (v2) = base64(HMAC-SHA256(key = UTF8(PIN), 'tvcast v2 pin' || th)), th the raw "
        "32-byte transcript hash. Negative cases: candidate_proof_b64 must not verify (expected.verify false)."),
    "keys": (
        "Key schedule. ikm = sharedSecret (untrusted) or sharedSecret || rawToken (trusted: HELLO_ACK status ok "
        "after a valid tokenProof); prk = HKDF-Extract(SHA-256, salt = raw 16-byte nonce, ikm). For each label a "
        "SEPARATE HKDF-Expand(prk, info = ASCII label, L = 20) (each starts at counter byte 0x01); okm[0..16) is "
        "the AES-128 key and okm[16..20) the 4-byte nonce salt. token_hex null means untrusted. A pairing session "
        "keeps its untrusted keys for its whole life (no rekey after PAIR_RESULT)."),
    "sealed_frames": (
        "Sealed control frames after HELLO_ACK. Outer frame = u32 BE length || 0x40 || ciphertext || 16-byte tag, "
        "length = 1 + len(plaintext) + 16. AES-128-GCM with key/salt of the direction label (c2s = Mac->TV, "
        "s2c = TV->Mac), nonce = salt || u64 BE counter (12 bytes), aad = the 5 outer header bytes (length || "
        "0x40), plaintext = inner type byte || inner JSON (canonical compact sorted-key UTF-8 here; exact bytes in "
        "plaintext_hex). Each direction counts its own sealed frames from 0; the counter is NOT on the wire, the "
        "receiver uses its next expected value, so a gap or a repeat surfaces as a failed tag. Positive cases: "
        "sealing plaintext_hex at counter gives expected.hex, and opening expected.hex at counter gives "
        "inner_type_code + inner JSON. Negative cases: opening input.hex with key/salt at receive_counter fails "
        "with expected.error: 'auth_failed' (tag check failed), 'unsealed_frame' (outer type is not 0x40), "
        "'truncated' (sealed payload shorter than the 16-byte tag), 'bad_payload' (authentic but empty "
        "plaintext). Every error closes the connection without BYE."),
    "media_packets": (
        "Encrypted media datagram = 16-byte v1 header (clear, ver field still 1, the whole header is the aad) || "
        "u64 BE packet counter || AES-128-GCM(media key, nonce = media salt || u64 BE counter, payload) || 16-byte "
        "tag. The counter is not in the aad; it is bound through the nonce. One counter per session across video "
        "and audio, from 0. Encoding cases: input header/counter/payload -> expected.hex. Receive cases: "
        "a fresh receiver is fed every prior_hex datagram (prior_accepted says which of them it accepts), then "
        "input.hex; expected.accepted with counter/payload, or accepted false with error 'auth_failed' (tag), "
        "'truncated' (< 40 bytes), 'replayed' (counter already accepted) or 'too_old' (highest - counter >= "
        "4096). The window covers the 4096 counters highest-4095..highest; a counter above highest is always "
        "fresh; the first accepted datagram may carry any counter; a datagram whose tag fails changes nothing. "
        "Both drop codes mean 'drop silently'."),
    "packetizer_v2": (
        "v2 fragmentation (docs/protocol.md §2.5, §3.1): maxPayload 1160 (1200 - 16 - 8 - 16); every fragment "
        "but the last carries exactly 1160 bytes; a 0-byte frame produces no packets. datagramLength = 16 + 8 + "
        "payloadLength + 16. With startCounter, each fragment's packet counter is startCounter + fragmentIndex "
        "and nextCounter is the sender's counter after the frame."),
}


def build_document() -> Dict:
    s = Session()
    cases = (key_share_cases(s) + ecdh_cases(s) + transcript_cases(s) + token_proof_cases(s)
             + pin_proof_cases(s) + key_cases(s) + sealed_frame_cases(s) + media_packet_cases(s)
             + packetizer_cases())
    return {
        "description": (
            "Protocol v2 encryption, docs/adr/008-encrypted-channels.md (normative) and docs/protocol.md §2.5. "
            "Generated by tools/vectors/secure_channel.py from fixed inputs (see 'fixtures'); do not edit by hand. "
            "All byte strings are lowercase hex; base64 is standard alphabet with padding; integers are big-endian. "
            "'cases' is one flat list (loadable by the shared GoldenVectors loaders); each case's 'section' and "
            "the 'section: ' prefix of its name pick its section, and 'sections' describes every field of each "
            "section. Error codes: bad_key_share, auth_failed, unsealed_frame, truncated, bad_payload, replayed, "
            "too_old."),
        "fixtures": {
            "sender_private_scalar_hex": f"{SENDER_SCALAR:064x}",
            "receiver_private_scalar_hex": f"{RECEIVER_SCALAR:064x}",
            "other_sender_private_scalar_hex": f"{OTHER_SENDER_SCALAR:064x}",
            "nonce_hex": NONCE.hex(), "nonce_b64": b64(NONCE),
            "token_hex": TOKEN.hex(), "token_b64": b64(TOKEN),
            "other_token_hex": OTHER_TOKEN.hex(),
            "sender_device_id": SENDER_ID, "receiver_device_id": RECEIVER_ID,
            "cyrillic_sender_device_id": CYRILLIC_SENDER_ID, "pin": PIN,
        },
        "sections": SECTIONS,
        "cases": cases,
    }


def render() -> str:
    return json.dumps(build_document(), indent=2, ensure_ascii=False) + "\n"


def main(argv: Optional[Sequence[str]] = None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    text = render()
    if args == ["--check"]:
        with open(VECTOR_PATH, encoding="utf-8") as handle:
            if handle.read() != text:
                print(f"{VECTOR_PATH} is stale; run python3 -m tools.vectors", file=sys.stderr)
                return 1
        return 0
    if args:
        print("usage: python3 -m tools.vectors [--check]", file=sys.stderr)
        return 2
    with open(VECTOR_PATH, "w", encoding="utf-8") as handle:
        handle.write(text)
    return 0
