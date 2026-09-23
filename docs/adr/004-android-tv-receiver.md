# ADR-004: Android TV / Google TV is the receiver platform

- Status: accepted (2026-09-23)
- Context: The receiver has to run on common smart TVs. Apple TV already supports AirPlay. Tizen and webOS web apps have no low-latency access to hardware decoders.
- Decision: The receiver is a Kotlin Android TV app with MediaCodec (`KEY_LOW_LATENCY`) and AudioTrack in low-latency mode. minSdk is 28.
- Consequences: It runs on Sony, TCL, Philips, Xiaomi, Hisense (Google TV) and Chromecast with Google TV. Samsung and LG TVs are not supported.
