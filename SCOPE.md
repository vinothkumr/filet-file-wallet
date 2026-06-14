# SCOPE.md — Filet (v1)

> **Filet** — *"A wallet for your files, open in any browser."*
> (name = file + wallet; App-Store-clear, bundle id `com.vinothk.Filet`)


> Personal-use-first iOS app: turns iPhone into a local web file server. Any device
> with a browser (no app, no account on client) connects over LAN, gets a file-manager
> UI to upload/download. "AirDroid Web local mode, but iOS-first, account-free, modern."
>
> Status: scope locked via grill-me interview. Next: architecture + server-lib benchmark.
> Origin: moving a 4GB file to iOS without a cable.

## Decisions (v1)

| Area | Decision |
|------|----------|
| **Purpose** | Personal-first. Code kept releasable (OSS = later flip, not rewrite). No App Store v1. |
| **Device** | iPhone-only. SwiftUI adaptive so iPad is ~free later. |
| **Core loop** | Phone = HTTP server, foreground, keep-awake on. Browser client: no app, no account. |
| **Direction** | Bidirectional via browser. |
| **Storage model** | Hierarchical / real folders. Path-addressed API (`/files/photos/trip.jpg`). `mkdir` v1. Move/rename → v2. |
| **Upload** | Arbitrary files → chosen folder in app container. Failed/partial upload → temp file deleted (no orphans). |
| **Download** | Single-file + multi-select-as-separate-files. ZIP bundle → v2. |
| **File size** | Stream everything to/from disk, constant RAM. Bound by free storage, not RAM. Target 10GB+. |
| **Resumable** | No (v1). |
| **File types** | Arbitrary / opaque bytes. No per-type special-casing. |
| **Thumbnails** | v1. QuickLook (`QLThumbnailGenerator`), app + browser. Generic icon fallback. Cached. No Photos permission. |
| **Camera Roll** | R/W deferred → v2 (needs `PHPhotoLibrary`). |
| **Files app** | Tier 2: visible under "On My iPhone" via Info.plist (`UIFileSharingEnabled` + `LSSupportsOpeningDocumentsInPlace`). File Provider extension → v2+. |
| **Network bind** | Bind all interfaces (`0.0.0.0`). |
| **IP display** | Wi-Fi IP when on Wi-Fi; hotspot IP when hotspot on; both if both active. |
| **Discovery** | Typed IP + QR code. mDNS/Bonjour → v2. |
| **Security** | HTTP + approval-tap + PIN → session cookie (model C). PIN regen per server start. Session expires on stop / timeout. |
| **TLS** | Self-signed TLS → v2 (only if untrusted-network use emerges). |
| **Eavesdropping** | Out-of-scope v1. Documented limitation. Home-LAN trust assumption. |
| **LocalSend interop** | → v2+. (Keeps mDNS + TLS deferred too.) |
| **Native UI** | Browsable file/folder list of app contents. Mandatory. |
| **Browser UI** | Two-pane file manager: left = dir/folder tree, right = file list + download. Plain served web app (NOT a service-worker PWA — secure-context requirement; works over LAN HTTP). |
| **Visual design** | Both surfaces designed by Claude design at Phase 1.5. Browser = Tailwind-via-CDN static HTML/CSS/JS; native = mockups→SwiftUI. Spec: DESIGN-BRIEF.md. |
| **Swift level** | Zero Swift experience. Agent explains idioms + does scaffolding/impl. |
| **Server lib** | Benchmark FlyingFox vs GCDWebServer on 4GB-streaming-RAM before committing. |
| **Distribution** | Free Apple ID, Xcode sideload (7-day re-sign, max 3 apps). No paid dev account. |
| **Cadence** | Ready when ready. No deadline. |

## "Done enough to ship" (v1)

- Runs on own iPhone via Xcode sideload.
- One real success: 4GB file, laptop browser → phone → laptop, home Wi-Fi, approval+PIN,
  no crash, no orphan temp file.
- Native UI lists files. Browser two-pane works. Thumbnails render. Files-app visibility works.

## Verify-don't-assume (TEST, never assert)

1. Server lib streams multi-GB request body → disk at constant RAM (FlyingFox vs GCDWebServer).
2. `QLThumbnailGenerator` behavior on arbitrary types + video-frame extraction cost on-device.
3. `UIFileSharingEnabled` + `LSSupportsOpeningDocumentsInPlace` actually surface dir in Files + allow in-place R/W.
   → VERIFIED Phase 9 on SIM: Filet under On My iPhone, live container visible at depth, folders created in
     Files land in the served Documents dir + show in-app (in-place R/W round-trip). `.tmp/` stays hidden.
     Device-only remainder: free-provisioning honoring the keys (see #5), real cross-app drag in/out.
4. Interface enumeration / reachable IP per Wi-Fi vs hotspot mode; server survives hotspot toggle + screen lock behavior.
5. Free-provisioning grants local-network permission + Files keys; jetsam (memory-kill) behavior mid-transfer.

## Deferred to v2+

ZIP download · Camera Roll R/W · File Provider extension · mDNS/Bonjour discovery ·
self-signed TLS · LocalSend protocol interop · iPad-optimized UI · resumable/chunked upload.
