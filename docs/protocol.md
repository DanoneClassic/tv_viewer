# TV Cast Wire Protocol v1

This is the contract between the Mac **sender** and the TV **receiver**. The golden vectors in `specs/vectors/` pin every byte-level rule below, and both implementations are tested against them. Any change here needs a version bump or an ADR, plus updated vectors, in the same branch.

All multi-byte integers are **big-endian**. Sequence numbers are unsigned and wrap around.

## 1. Discovery (mDNS / DNS-SD)

The receiver advertises `_tvcast._tcp.local.` on its control port. The default control port is **47800**, and any free port is allowed.

TXT record:

| key | example | meaning |
|---|---|---|
| `v` | `1` | protocol version |
| `id` | `8c7e…` (UUID, lowercase) | stable receiver id (persisted on the TV) |
| `nm` | `Living Room TV` | human name |
| `md` | `Sony BRAVIA` | model (optional) |
| `res` | `3840x2160` | display mode the receiver announces (see below) |
| `vc` | `h264,hevc` | supported video codecs |
| `ac` | `pcm` | supported audio codecs |

**Announced display mode** (`res` here and `HELLO_ACK.display`; T8.2): the panel's **physical** mode (not the UI size), if its hardware H.264 decoder accepts that size; otherwise the largest of 2160/1440/1080/720 lines with the panel's shape and an even width that the decoder accepts; otherwise 1280x720. A panel that reports no size is announced as 1920x1080, one that reports no refresh rate as 60 Hz (rounded to whole Hz).

The sender also supports **manual entry** `host:port`, which is used when mDNS is blocked and on the emulator.

## 2. Control channel (TCP)

The sender connects to `receiver:controlPort`. `TCP_NODELAY` is set on both sides. One control connection = one session.

### 2.1 Framing

```
+----------------+--------+---------------------+
| length: u32 BE | type:u8| payload (length-1)  |
+----------------+--------+---------------------+
```
- `length` counts the type byte plus the payload, so `length ≥ 1`.
- `length > 65536` is a protocol error. The receiver of such a frame closes the connection with `BYE{reason:"protocol_error"}`.
- The payload is UTF-8 JSON (an object). Unknown fields MUST be ignored. Missing required fields are a protocol error.
- A decoder must handle partial reads: one TCP read may contain half a frame or several frames.

### 2.2 Message types

| code | name | dir | payload |
|---|---|---|---|
| `0x01` | `HELLO` | S→R | `{"protocolVersion":1,"deviceId":str,"deviceName":str,"pairingToken":str?,"intent":"user"\|"reconnect"?}` (`intent`: ADR-007; missing = `"user"`) |
| `0x02` | `HELLO_ACK` | R→S | `{"protocolVersion":1,"deviceId":str,"deviceName":str,"status":"ok"\|"pairing_required"\|"version_mismatch","nonce":str?,"display":{"width":int,"height":int,"refreshHz":int},"videoCodecs":[str],"audioCodecs":[str]}` |
| `0x03` | `PAIR_CONFIRM` | S→R | `{"proof":str}` (base64) |
| `0x04` | `PAIR_RESULT` | R→S | `{"ok":bool,"pairingToken":str?,"attemptsLeft":int}` |
| `0x10` | `STREAM_START` | S→R | `{"video":{"codec":"h264","width":int,"height":int,"fps":int,"bitrate":int},"audio":{"codec":"pcm","sampleRate":48000,"channels":2}\|null}` |
| `0x11` | `STREAM_STARTED` | R→S | `{"mediaPort":int}` (UDP port the receiver listens on) |
| `0x12` | `STREAM_STOP` | both | `{}` |
| `0x20` | `KEYFRAME_REQUEST` | R→S | `{}` |
| `0x21` | `RECEIVER_REPORT` | R→S | `{"received":int,"lost":int,"lateFrames":int,"jitterMs":int,"decodeMs":int}` (since the previous report; see §4.8) |
| `0x22` | `STREAM_RECONFIGURE` | S→R | same as `STREAM_START.video` (bitrate/resolution change without restart) |
| `0x30` | `PING` | both | `{"t":int}` (sender monotonic ms) |
| `0x31` | `PONG` | both | `{"t":int}` (echo) |
| `0x7F` | `BYE` | both | `{"reason":"user"\|"protocol_error"\|"timeout"\|"version_mismatch"\|"pairing_failed"\|"busy"}` |

Unknown message types are ignored (forward compatibility), except inside the handshake. See 2.3.

### 2.3 Session flow

```
S: HELLO ──────────────────────────────▶ R
R: HELLO_ACK(status=ok | pairing_required{nonce})
   └─ pairing_required: R shows a 4-digit PIN on screen
S: PAIR_CONFIRM{proof} ────────────────▶ R        (user typed the PIN on the Mac)
R: PAIR_RESULT{ok, pairingToken}                  (attemptsLeft decreases; 0 → BYE pairing_failed)
S: STREAM_START ───────────────────────▶ R
R: STREAM_STARTED{mediaPort}
   … UDP media S→R, RECEIVER_REPORT every 1 s, KEYFRAME_REQUEST on loss …
either: STREAM_STOP / BYE
```
- `protocolVersion` mismatch → `HELLO_ACK{status:"version_mismatch"}`, then `BYE`.
- The receiver accepts **one** active session. A second sender gets `BYE{reason:"busy"}`, but not at once: it is **parked** for a **reconnect grace of 500 ms**, counted from the moment its TCP connection is accepted (exactly 500 ms is still in time).
  - While it is parked the receiver does not read from it, so nothing reaches the session. Frames it sends stay unread in the socket: if it is admitted they are processed as the first frames of a fresh connection (so a `HELLO` sent at once is answered, no resend is needed), and if it is rejected or closed they are discarded.
  - If the active sender leaves within the grace (`BYE` or a dropped connection), the parked sender is admitted and proceeds as a fresh connection (handshaking: `HELLO` → `HELLO_ACK`).
  - If the grace expires first, the parked sender gets `BYE{reason:"busy"}` and is closed.
  - Only one sender can be parked. A **third** concurrent connection gets `BYE{reason:"busy"}` at once.
  - The active sender's heartbeat and timeouts keep running while a sender is parked. If the receiver stops, the parked sender is closed without a reply.
  - **Same sender back (T8.8).** While parked, the receiver reads only the newcomer's first frame. If it is a `HELLO` whose `deviceId` equals the active session's sender, the active session is the same Mac's dead connection (it reconnected after a network change or a sleep before the receiver's 3 s heartbeat noticed): the receiver ends the active session at once (teardown and close, no `BYE`, no notice) and serves the newcomer, answering that `HELLO` normally. Any other first frame, or another `deviceId`, keeps the rules above. `deviceId` is chosen by the sender, so this can only replace a session with one from the same claimed identity; a trusted session still needs its token, so an impostor gets `pairing_required` and the real Mac simply reconnects.
  - Reason: a Mac that sends `BYE` and reconnects immediately can have its new connection accepted before the receiver has seen the old one end. A Mac reconnecting right after `BYE` may therefore wait up to 500 ms before `HELLO_ACK`.
- **Keepalive:** each side sends `PING` every 1 s. If no frame of any type arrives for **3 s**, the peer is considered gone.
- **Handshake timeout:** 5 s without `HELLO` after connecting → close (receiver). The sender also waits at most 5 s for `HELLO_ACK` after sending `HELLO`, then fails with `timeout` and does not retry automatically. The wait for the PIN is exempt from timeouts. It lasts up to 120 s.

### 2.4 Pairing

- The PIN has 4 decimal digits, `0000`–`9999`, drawn uniformly from a CSPRNG. It is regenerated for each pairing attempt window.
- `nonce` is 16 random bytes, base64 (standard, padded).
- `proof = base64( HMAC-SHA256( key = UTF8(PIN), message = nonceBytes ‖ UTF8(senderDeviceId) ) )`.
- The receiver verifies the proof with a constant-time comparison and allows **3 attempts** per nonce.
- **Back-off** (ADR-006). Wrong proofs are counted **receiver-wide**, not per window (`senderId` is chosen by the sender, so it is not used): a window that ends early (disconnect, `BYE`, protocol error, PIN timeout) keeps its wrong proofs, and the next window starts with `3 − w` attempts, where `w` is the number of wrong proofs carried over. Every 3rd wrong proof is a **failure**: the receiver sends `BYE{reason:"pairing_failed"}`, closes, and sets `w` to 0. The receiver keeps one counter `n` of consecutive failures. After the n-th failure it opens no new pairing window for `min(30 s · 2^(n−1), 15 min)` counted from that failure (30 s, 1 min, 2 min, 4 min, 8 min, then 15 min); exactly at the limit is still locked. While locked, an untrusted `HELLO` gets `BYE{reason:"pairing_failed"}` and the connection is closed: no `HELLO_ACK`, no PIN shown. The checks on `HELLO` run in this order: `protocolVersion` (a mismatch gets `HELLO_ACK version_mismatch` even while locked; it opens no window), then a valid pairing token (never affected by the lock), then the lock, then a new window. A window with no wrong proof costs nothing. `w` and `n` reset to 0 on a successful pairing, and when the last wrong proof is more than 1 h old (exactly 1 h still counts). The counters live in memory only; a receiver restart clears them.
- On success the receiver issues `pairingToken` = 32 random bytes, base64. The receiver stores `(senderDeviceId → token)` and the sender stores `(receiverId → token)` in the Keychain. A later `HELLO` with a known token gets `status:"ok"` right away, like reconnecting an already paired iPad.

### 2.5 Encryption (protocol v2, ADR-008)

Protocol v2 encrypts everything after `HELLO`/`HELLO_ACK`; ADR-008 is normative for the byte layouts, and `specs/vectors/secure_channel.json` pins them.
- `HELLO` adds `keyShare` (base64, 65-byte uncompressed P-256 point) and replaces `pairingToken` with `tokenProof` (base64, 32 bytes). `HELLO_ACK` always carries `nonce` and adds `keyShare`. Both stay unsealed.
- Every later control frame is outer type `0x40 SEALED` (the only binary, non-JSON payload); its plaintext is the v1 inner type byte plus the v1 JSON payload, unchanged.
- `PAIR_CONFIRM.proof` binds the PIN to the transcript hash `th`; `PAIR_RESULT` and its token travel sealed.
- Media datagrams gain an 8-byte packet counter after the header and a 16-byte tag at the end; the maximum payload is **1160** bytes, so all fragments except the last carry exactly 1160 bytes (§3.1 changes accordingly in v2).
- Any authentication failure is a protocol error; on the control channel the connection is closed without `BYE`, on the media channel the datagram is dropped.

## 3. Media channel (UDP, sender → receiver only)

The receiver sends all feedback over TCP. That keeps NAT and emulator setups simple, because a single UDP redirect is enough.

### 3.1 Packet

```
 0               1               2               3
+-------+-------+---------------+-------------------------------+
|ver(4) |strm(4)|    flags      |        sequence (u16)         |
+-------+-------+---------------+-------------------------------+
|                         frameId (u32)                         |
+---------------------------------------------------------------+
|                        timestamp (u32)                        |
+-------------------------------+-------------------------------+
|       fragmentIndex (u16)     |       fragmentCount (u16)     |
+-------------------------------+-------------------------------+
|                        payload …                              |
```
- Header = **16 bytes**. `ver` = `1`. `strm`: `0` = video, `1` = audio. Other values are dropped.
- `flags`: bit0 `KEYFRAME`, bit1 `CODEC_CONFIG` (the payload starts with SPS/PPS), bits 2–7 reserved (sent as 0, ignored).
- `sequence`: per stream, +1 per packet, wraps at 65536.
- `frameId`: per stream, +1 per frame (access unit), wraps at 2³².
- `timestamp`: a **90 kHz** clock for video. For audio it is the **sample index** at the sample rate.
- `fragmentIndex < fragmentCount`, `fragmentCount ≥ 1`. A packet that violates this is dropped.
- The maximum datagram is **1200 bytes**, so the maximum payload is **1184 bytes**. All fragments except the last carry exactly 1184 bytes.
- A datagram shorter than 16 bytes is dropped.
- An empty frame (0 bytes) produces **no packets**. The packetizer returns an empty list and `frameId` is not advanced.

### 3.2 Video payload

H.264 Annex-B (`00 00 00 01` start codes), one access unit per frame. On every keyframe the sender puts SPS and PPS before the IDR and sets `KEYFRAME|CODEC_CONFIG` on all of that frame's fragments. The encoder runs in real time with no B-frames (no reordering). A keyframe comes every **60 s** and also on request (a periodic IDR is the largest frame of the stream and, on a LAN, pure cost; recovery from loss does not wait for it but for `KEYFRAME_REQUEST`, §4.3). The sender asks its encoder to cap the bytes of any 100 ms window at twice the average bitrate, which bounds an IDR where the encoder honours it; the receiver must not rely on that cap. A frame's datagrams are handed to the network in batches of at most 64, one after the other with no pause: a sleep between batches is stretched by the OS timer to 10-20 ms and stalls the picture.

**Colour.** The stream is BT.709 primaries, BT.709 transfer, BT.709 matrix, **limited (video) range**. The SPS carries this in its VUI (`video_full_range_flag = 0`, `colour_description_present_flag = 1`, primaries/transfer/matrix = 1). The receiver also configures its decoder explicitly with BT.709 / limited range / SDR video, so a decoder that ignores the VUI does not show limited range as full range (washed-out blacks).

**AVCC to Annex-B conversion** (VideoToolbox emits AVCC; vectors `specs/vectors/annexb.json`, scenarios `specs/features/sender/annexb_conversion.feature`):
- An AVCC access unit is a sequence of NALs, each preceded by a **big-endian** length field of `nalLengthSize` bytes. `nalLengthSize` is **1..4** (the encoder reports it, normally 4). Any other value is the error `unsupported_length_size`, checked before any data is read.
- Each NAL is written as `00 00 00 01` followed by its payload, byte for byte, in the original order.
- On keyframes the SPS and PPS (in this order) are written first, each behind a start code, before all NALs. Non-keyframes get none.
- A NAL whose length field is 0 is **not** an error: it produces a bare start code (`00 00 00 01`, no payload).
- A length field cut short by the end of the data, or a declared length larger than the remaining bytes, is the error `truncated` (also after valid NALs). No partial output is returned.
- An empty access unit converts to empty output.

### 3.3 Audio payload

PCM signed 16-bit little-endian, interleaved, 48 kHz, 2 channels. There are **5 ms per packet** (240 frames = 960 bytes), so `fragmentCount = 1`. The sender converts Float32 samples by clipping to [-1, 1], multiplying by 32767 and rounding half away from zero (NaN → 0; −32768 is never produced); `specs/vectors/pcm_convert.json` pins this. The first audio packet of a stream has `timestamp` 0. The sender fills capture holes of up to 100 ms with silence, so the sample index stays continuous; after a longer gap it restarts the index with a jump (the receiver treats that as a discontinuity, §4.6).

## 4. Receiver rules (the latency-first policy)

1. **Reassembly:** a frame is complete when all `fragmentCount` fragments have arrived. Duplicates are ignored.
2. **Freshness beats completeness:** when frame N completes, every incomplete frame older than N is discarded and counted as `lateFrames`. A frame is never held back to wait for an older one.
3. **Decodability:** after a discarded or lost frame, P-frames are not decodable. The receiver drops frames until the next `KEYFRAME` and sends `KEYFRAME_REQUEST`. It sends at most **one request per 250 ms**. The interval is inclusive: a new request is allowed once `now − lastRequest ≥ 250 ms`.
4. **Loss accounting:** sequence gaps are computed modulo 2¹⁶ per stream. A packet that is more than 32768 behind the highest sequence seen is treated as a wrap-around, not as a reordered packet.
5. **Stale limit:** an incomplete frame that received no fragment for **100 ms** (measured from its last received fragment) is discarded. A keyframe arrives as many fragments and may legitimately take longer than 100 ms in total, so the clock restarts at every fragment.
6. **Audio jitter buffer:** the target depth is 40 ms. Playback starts once 40 ms is buffered. If depth > 120 ms, drop the oldest packets until it is back at 40 ms (catch-up). On underrun, play silence and re-buffer. Packets are placed by sample index (modulo 2³², signed): the next 240-sample step is in order; a gap of up to 40 ms (8 packets) is filled with silence; a duplicate or a packet up to 40 ms late is dropped; any larger jump either way is a discontinuity and is queued as is. An audio datagram whose payload is not exactly 960 bytes or whose `fragmentCount` is not 1 is dropped. If STREAM_START carries an audio format the receiver cannot play, it plays video only (no error).
7. **Video render:** a decoded frame is rendered immediately. It is not scheduled by timestamp. The picture keeps the stream's aspect ratio: it is fitted into the screen and centred, with black bars where the aspect ratios differ (a 16:10 Mac on a 16:9 TV gets bars left and right). It is never stretched or cropped.
8. **RECEIVER_REPORT** is sent every 1 s while streaming, over TCP. Counts cover the video stream since the previous report. `received` counts distinct packets (duplicates are not counted), `lost` counts sequence gaps (§4.4). `lateFrames` = frames discarded by freshness (§4.2) **plus** frames discarded by the stale limit (§4.5) **plus** complete frames the decoder declined while there was a surface to render to (a frame declined without a surface is not counted, §4.9). Without the last term the sender would see a clean link while the receiver keeps asking for keyframes. `jitterMs` is the mean absolute deviation of video frame inter-arrival times (arrival of a frame's last fragment) from the frame interval implied by their 90 kHz timestamps, over the report period, rounded to ms. `decodeMs` is the mean time from a frame's last fragment arriving to its output buffer being released for render, over frames rendered in the period, rounded to ms. Both are `0` when no frame was rendered in the period. No report is sent while not streaming.
9. **No video surface:** while the receiver has nowhere to render (for example the app is in the background), declined frames are **not** losses and trigger no `KEYFRAME_REQUEST`. When a surface appears, the receiver sends one `KEYFRAME_REQUEST` at once (still subject to the 250 ms limit).
10. **Latency metrics (T7.1).** No wire change: each side measures **RTT** from its own `PING` and the matching `PONG` (`now − t`), smoothed as an EWMA with α = 1/8. The TV estimates one-way network delay as RTT/2. The TV debug HUD (toggled by a long press of DPAD center while streaming, hidden by default, never shown to a casual viewer) shows RTT, `decodeMs`, `jitterMs`, rendered fps, received bitrate, loss % and the estimated frame age at render = RTT/2 + receive→render time. The Mac shows the smoothed RTT as a quiet caption in the menu while streaming. The HUD also shows **stalls** (frames whose arrival gap after the previous completed frame exceeds 100 ms in the period; exactly 100 ms is not a stall) and the **max frame gap** in ms. A static Mac screen sends no frames, so long gaps there are expected and not a fault.

## 5. Sender rules

1. **Adaptive bitrate (AIMD)** driven by `RECEIVER_REPORT`: a stream **starts at min(profile max, 12 Mbps)** and climbs from there (a receiver that is handed 50 Mbps at once drops thousands of packets a second before AIMD can react). If loss > 10 %, multiply the bitrate by 0.5; otherwise if loss > 2 % or `lateFrames` > 0, multiply it by 0.8; never below 2 Mbps (loss of exactly 10 % is still 0.8). If loss is 0 and `lateFrames` is 0 for 3 reports in a row, add 1 Mbps, up to the profile max. Any other report resets that streak. `loss = lost / (received + lost)`. A report with `received + lost = 0` carries no information: it is ignored and neither changes the bitrate nor resets the streak. Changes go through `STREAM_RECONFIGURE` plus an encoder property update. The encoder is never restarted.

   **Pixel-rate adaptation.** A receiver whose decoder cannot keep up gets fewer pixels a second, not only fewer bits. Rung 0 is the negotiated stream (rules 2–3); rung 1 is the same resolution at 30 fps; rung 2 is the largest even resolution with the TV's aspect ratio whose height is ≤ 720, at 30 fps (1280×720 on a 16:9 TV). A rung that would not lower `width × height × fps` below the rung above it is left out (a 30 fps stream has no rung 1, a stream ≤ 720 lines tall has no rung 2), and there is nothing below rung 2. A rung's AIMD ceiling is the negotiated profile max × (rung pixel rate / negotiated pixel rate), but not below 2 Mbps; the rung starts at min(that ceiling, 12 Mbps) and AIMD continues from there. The sender judges each `RECEIVER_REPORT`: the receiver is **overloaded** when `lateFrames > 0` in at least 3 of the last 5 reports, or when `decodeMs ≥ 2 ×` the lowest `decodeMs` of this stream for 3 reports in a row (the lowest is taken over reports with `received > 0` and `decodeMs > 0`; a report with `decodeMs = 0` breaks the run). On overload the sender steps one rung down by restarting the stream on the same control connection (`STREAM_STOP`, then a new `STREAM_START` with the lower `fps`/`resolution` and the same audio), starts its window again, and takes no further step for 10 s (a step is allowed again once `now − lastStep ≥ 10 s`). It never steps back up during a stream. The sender remembers the rung per receiver (keyed by its HELLO_ACK `deviceId`), so the next stream to that TV starts there; choosing another quality profile forgets the remembered rungs. No wire change: the receiver sees ordinary stream restarts.
2. **Profiles:** `lowLatency` (1080p60, max 12 Mbps, default), `balanced` (1080p60, 20 Mbps), `quality` (resolution limit 3840×2160 at 30 fps, 50 Mbps). The TV display size still caps it through rule 3. The profile max is the AIMD ceiling; the stream starts at min(profile max, 12 Mbps) (rule 1), so `STREAM_START.video.bitrate` is at most 12 Mbps.
3. **Resolution:** the stream has the TV's aspect ratio (ADR-009): the largest rectangle of that shape that fits the smallest of (the TV display, the Mac display, the profile limit) on each side, with even dimensions. How the Mac picture fills it (the whole display stretched, or its centre cropped) is the sender's choice and is not on the wire.
4. **KEYFRAME_REQUEST:** the next encoded frame is forced to be an IDR. The sender holds off a KEYFRAME_REQUEST that arrives within 600 ms after it sent an IDR and forces the keyframe when the hold-off ends; further requests inside the hold-off collapse into that one.
