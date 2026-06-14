<div align="center">

<img src="docs/screenshots/icon.png" width="120" alt="Filet icon" />

# Filet

**A wallet for your files, open in any browser.**

Turn an iPhone into a private, account-free file server on your local network.
Any device with a browser — laptop, Android, a locked-down work PC, another iPhone —
connects over Wi-Fi to upload and download files. No app, no account on the other device.

</div>

---

## What it is

Your iPhone runs a small local web server. You control it from a native app (start/stop,
PIN, approve devices, browse files). Anyone on the same Wi-Fi opens `http://<phone-ip>:8080`
in a browser and gets a file manager. Files never leave your network.

Born from a simple need: moving a 4 GB file onto an iPhone without a cable.

<div align="center">
<img src="docs/screenshots/pc-browser.png" alt="The browser file manager on a laptop" />
<br/><em>The browser file manager — open in any browser on the same Wi-Fi.</em>
</div>

<div align="center">
<img src="docs/screenshots/control-running.png" width="240" alt="Server control" />
&nbsp;&nbsp;
<img src="docs/screenshots/native-browser.png" width="240" alt="Native file browser" />
<br/><em>The native control app and in-app file browser.</em>
</div>

## Features

- **Bidirectional transfer** over LAN — upload and download through any browser.
- **Big files, constant RAM** — everything streams to/from disk; a 4 GB transfer holds ~tens
  of MB, not gigabytes. Bound by free storage, not memory.
- **Approval + PIN security** — PIN regenerates each server start; the phone owner taps
  *Allow* per device; sessions are HttpOnly cookies that expire after 30 min idle.
- **Real folders** — hierarchical, path-addressed (`/files/photos/trip.jpg`); create folders.
- **Thumbnails** — images, PDFs, video frames via QuickLook; cached, with type-icon fallback.
- **Native file browser** — browse, multi-select, and share files via the iOS share sheet
  (long-press a file to share it directly).
- **Discovery** — typed IP **and** an on-screen QR code.
- **Files-app integration** — the container shows under *Files ▸ On My iPhone ▸ Filet*.
- **Works offline** — Tailwind + fonts are vendored, so the web UI is styled even on an
  air-gapped/hotspot network with no internet.
- **One warm wallet design** across the native app and the browser UI.

## Security model

Home-LAN trust assumption. HTTP over the local network; **no TLS in v1** (deferred). Access is
gated by: a per-start 4-digit PIN, an explicit per-device *Allow* tap on the phone (rate-limited,
locks after 5 wrong PINs), and a session cookie. Every file route is default-deny. Path traversal
is rejected at a single boundary (`FileStore.resolve`). Not intended for untrusted networks —
see [SCOPE.md](SCOPE.md).

## Build & run

**Requirements:** macOS with Xcode 16+ (iOS 17 SDK), and [XcodeGen](https://github.com/yonaskolb/XcodeGen)
(`brew install xcodegen`). The Xcode project is generated from `app/project.yml` — that YAML is the
source of truth, the `.xcodeproj` is not committed.

```bash
cd app
xcodegen generate          # writes Filet.xcodeproj from project.yml
open Filet.xcodeproj        # set your Signing Team, pick your iPhone, Run
```

Sideloading with a **free Apple ID** works (7-day re-sign). Change the bundle identifier
(`PRODUCT_BUNDLE_IDENTIFIER` in `app/project.yml`, currently `com.vinothk.Filet`) and signing
team to your own.

Build for the Simulator from the command line:

```bash
xcodebuild -project app/Filet.xcodeproj -scheme Filet \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -derivedDataPath app/.build CODE_SIGNING_ALLOWED=NO build
```

## Tests

The pure logic (path safety, thumbnail cache, session expiry, navigation, QR) is split into
Foundation-only types that compile and run **standalone** — no XCTest target, no simulator:

```bash
swiftc app/Sources/Server/FileStore.swift app/tests/FileStoreTests.swift -o /tmp/t && /tmp/t
swiftc app/Sources/Server/ThumbCache.swift app/tests/ThumbCacheTests.swift -o /tmp/t && /tmp/t
swiftc app/Sources/Server/SessionStore.swift app/tests/SessionStoreTests.swift -o /tmp/t && /tmp/t
swiftc app/Sources/Server/FileStore.swift app/Sources/BrowserLocation.swift app/tests/BrowserLocationTests.swift -o /tmp/t && /tmp/t
swiftc app/Sources/QRCoder.swift app/tests/QRCoderTests.swift -o /tmp/t && /tmp/t
```

Exit code 0 = all pass.

## Architecture

A thin port (`HttpServing`) separates the handler core from the HTTP library (FlyingFox is the
production adapter, chosen after a 4 GB constant-RAM benchmark — see [PHASE-0-RESULTS.md](PHASE-0-RESULTS.md)).
Deep modules own one concern each: `FileStore` (the only code that touches container paths +
the traversal boundary), `AuthService` (model-C auth), `ThumbService`/`ThumbCache`, `NetInfo`.
Full design + per-phase build notes: [ARCHITECTURE.md](ARCHITECTURE.md). Domain language:
[CONTEXT.md](CONTEXT.md). UI spec + tokens: [DESIGN-BRIEF.md](DESIGN-BRIEF.md), [design/](design/).

## Limitations (v1)

- HTTP only on a trusted LAN (no TLS); eavesdropping is out of scope.
- Server runs only while the app is foregrounded (no background entitlement).
- Download is single-file or multi-select-as-separate-files (no ZIP bundle yet).
- Real-device ship checklist: [PHASE-10-DEVICE-CHECKLIST.md](PHASE-10-DEVICE-CHECKLIST.md).

## Roadmap (deferred to v2+)

ZIP download · Camera Roll read/write · File Provider extension · mDNS/Bonjour discovery ·
self-signed TLS · LocalSend interop · resumable uploads · iPad-optimized layout.

## How this was built

Filet was built from scratch with **Claude Opus 4.8** (via Claude Code) as an
experiment in AI-assisted development: an experienced integration engineer with no
prior Swift/iOS experience directing the build — ~9 hours of work within a day. The
human role was scoping, sequencing, "verify-don't-assume" discipline, design-point
review, and on-device verification; Claude wrote essentially all of the code. The
visual design (the "wallet" system across the native app and browser UI) was also
produced with Claude's design capability and implemented to match.

Engineering practices followed [Matt Pocock's skills](https://github.com/mattpocock/skills)
— test-driven development (`engineering/tdd`), context handoffs (`productivity/handoff`),
and architecture review (`engineering/improve-codebase-architecture`). The handoff
step was used deliberately between phases: agents tend to degrade past ~40% of their
context window — around 100k tokens ([Matt Pocock](https://youtu.be/-QFHIoCo-Ko?si=hu26ri165E4-CeXe&t=244)).
Phase-by-phase delivery plus a terse "caveman" interaction mode kept each phase under
that 100k mark, and compressing state into a short handoff between sessions kept the
model in its sharper range.

There's a longer write-up on the process and where the human judgment mattered:
[*A working iOS app in a day, and the parts AI didn't do for me*](https://blog.vinothk.com).

## License

[MIT](LICENSE) © 2026 Vinoth Kumar Kasi. Third-party components: [THIRD-PARTY.md](THIRD-PARTY.md).
