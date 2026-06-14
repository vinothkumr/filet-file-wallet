# Filet

Domain language for Filet — the iOS local file-transfer app — an iPhone-hosted HTTP file
server that browser-only clients connect to over the LAN. Terms here name the
deep modules and concepts the architecture is built around. See SCOPE.md for
product decisions, ARCHITECTURE.md for module shapes.

## Language

**HttpServing port**:
The seam between the deep handler core and whatever HTTP library serves it. Exposes a
route → request (with a stream-to-disk body) → response contract. FlyingFox and GCDWebServer
are adapters behind it.
_Avoid_: web framework, server layer, router.

**Handler core**:
The deep module holding all request logic — list, stream, upload, mkdir, auth — written
once against the HttpServing port, independent of the chosen library.
_Avoid_: controller, endpoints, routes.

**FileStore**:
The sole module that touches raw container paths. Takes untrusted path strings, rejects
`..` traversal, performs atomic temp→final move, cleans up partial uploads.
_Avoid_: filesystem, repository, storage layer.

**AuthService**:
Sole owner of the approval flow (model C): per-client approval state machine, PIN
lifecycle (regenerated per server start), and session validation/expiry.
_Avoid_: auth layer, login, security module.

**ThumbService**:
Generates and caches QuickLook thumbnails. Reads file bytes via FileStore — never resolves
container paths itself.
_Avoid_: thumbnail generator, image service.

**NetInfo**:
Hides `getifaddrs` C-interop behind `reachableAddresses()` — returns the IP(s) a client can
actually reach (Wi-Fi and/or hotspot).
_Avoid_: network utils, IP helper.

**ServerController**:
Owns server lifecycle, keep-awake (idle-timer), and binding (port 8080, +1 until free).
Holds no auth state — delegates to AuthService and NetInfo.
_Avoid_: server manager, app controller.

**Approval flow (model C)**:
A client connecting must be (1) approved by a tap on the phone AND (2) supply the displayed
PIN, before receiving a session cookie. Two factors: physical tap + secret.
_Avoid_: pairing, handshake, login flow.

**Keep-awake**:
Disabling the iOS idle timer while the server runs, so the app isn't suspended mid-transfer.
The server only runs foregrounded — a documented limitation, not a background mode.
_Avoid_: background mode, stay-alive.
