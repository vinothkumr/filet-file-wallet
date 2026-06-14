# ARCHITECTURE.md — iOS Local File Transfer App (v1)

> Companion to SCOPE.md. Intentionally THIN until the server-lib benchmark (Phase 0)
> returns a real 4GB-constant-RAM result. The winning lib's streaming API dictates the
> upload/download handler shape — don't over-design the handler layer before that number exists.

## 0. Build sequence (gates)

```
Phase 0  DONE → FlyingFox 0.26.2 (7MB peak / 4GB raw PUT). GCDWebServer DQ'd (no SPM). See PHASE-0-RESULTS.md.
Phase 1  DONE → SwiftUI app, ServerController (8080 +1), NetInfo IP display, keep-awake,
         HttpServing port + FlyingFox adapter. Verified on sim:
           - start binds 0.0.0.0; host curl on LAN IP + localhost → "Filet server OK"
           - stop → connection refused
           - port-conflict: 8080 occupied → app bound 8081, UI showed :8081, served OK
             (bind-failure detection ~2-3s, not instant, but no hang)
         App "Filet" at app/ (XcodeGen → Filet.xcodeproj, scheme Filet, id com.vinothk.Filet).
         Sim build: xcodebuild -scheme Filet ... CODE_SIGNING_ALLOWED=NO.
         ⚠ device re-verify (sim can't show): keep-awake effect (isIdleTimerDisabled),
           local-network permission prompt, free-provisioning, hotspot-IP (bridge*) branch.
Phase 1.5 DONE → Claude design delivered (Filet.zip). Browser artifact app/Web/index.html
         (Tailwind-CDN, vanilla JS, all states via #hash, stub api.* + commented real fetch).
         Hooks in design/HOOKS.md, tokens design/TOKENS.md, native mockups design/native/*.png.
         Constraints verified: Tailwind CDN, no React/build. Wallet aesthetic, on-brand.
Phase 2  DONE → index.html bundled as app resource, served at GET / (text/html). Verified:
         curl / → 38KB page; sim Safari rendered login + two-pane file manager, Tailwind styled.
         ⚠ Tailwind+Google-Fonts via CDN need WAN — fails on hotspot/air-gapped LAN (unstyled).
           Fix later: vendor Tailwind+fonts into bundle, phone serves them. (home-Wi-Fi OK now.)
         ⚠ Strip #devbar (dev state switcher) before production.
  RESPONSIVE: delivered index.html was desktop-only (no media queries, fixed 238px tree).
    Added a responsive layer (app/Web/index.html): <768px → tree collapses to a slide-in
    drawer w/ hamburger + backdrop; toolbar wraps; list goes full-width. VERIFIED via CDP
    device emulation @390px (closed=single-pane+hamburger; open=drawer+backdrop; folder tap closes).
Phase 3  Security — AuthService (actor), model C (PIN-first + rate-limit + Allow tap).
  BACKEND VERIFIED via curl: GET / open; /api/ping no-cookie→401 & pending-cookie→401 (default-deny);
    wrong pin→401; correct→{pending}+crypto pending cookie; status pending; Allow→{approved}+session
    cookie (HttpOnly;SameSite=Strict;Path=/); /api/ping w/session→200; 5 wrong→423 lock; correct-
    while-locked→423; regenerate→new pin+unlock. PIN=4-digit (5-attempt cap makes it safe).
  NATIVE UI VERIFIED: PIN display, approval prompt (Allow/Deny), regenerate. (remoteIP nil→"A device".)
  WEB WIRING: VERIFIED end-to-end in real Chrome (claude-in-chrome ext + JS injection):
    PIN entry→submit→#login-wait (pin-form hidden, waiting shown)→poll /auth/status→approve on
    phone→#files (file manager renders: tree + list). pending+session cookies confirmed HttpOnly
    (JS can't read them; browser holds/sends). Earlier sim-tap "failure" was an automation artifact.
    ⚠ Strip #devbar (dev state switcher) before production.
  All protected file routes (Phase 4+) MUST register via ServerController.protectedRoute (default-deny).
Phase 4  DONE → Download path. FileStore (deep, new): container root = Documents, resolve([segments])
         is the security boundary — split-then-decode (never decode-then-split, so encoded %2F
         can't smuggle a separator), reject "."/".."/empty/contains-"/"/NUL per segment + lexical
         standardized-prefix containment check. NO symlink resolve (HTTP API never creates symlinks;
         avoids /var→/private/var alias). resolver TESTED standalone before any route shipped
         (valid paths pass + every traversal vector rejected). HttpServing port grew a body enum
         (.data / .file(url,range)) so .file streams from disk (4KB chunks) via FlyingFox
         HTTPBodySequence(file:range:) — only the adapter touches the lib. (constant-RAM at scale
         architecturally sound but not benchmarked this phase — see ⚠ below.) Routes via
         protectedRoute (default-deny): GET /api/list?path= → JSON {path,folders[],files[]} (path=""
         at root; UTType MIME; hasThumb always false till P7); GET /files/* → split+decode, stream,
         Range (inclusive→half-open; 206+Content-Range, suffix bytes=-N, 416 unsatisfiable, malformed
         →200; Content-Disposition attachment; Content-Length auto-derived by FlyingFox, never set).
         Web (index.html): LISTING now `let`, api.list real fetch, loadListing('/') on approve + on
         entering #files; header (breadcrumb/title/count) reflects listing (root → "Filet"). Folder-
         tree nav left for P6. VERIFIED: curl (default-deny 401, list JSON, byte-exact 2 MB
         streamed download w/ md5 match, all Range cases, traversal %2e%2e/%2F→403 & ..→404, legit
         200, missing 404) + real Chrome (claude-in-chrome): login→approve→#files renders real seeded
         files, download link → real bytes to disk + Range via authenticated session.
         ⚠ NOT measured this phase: response-path constant-RAM at large sizes. Phase 0 proved the
           REQUEST/upload path (7MB peak / 4GB PUT); download is the RESPONSE path (HTTPBodySequence(file:)
           → encoder pulls 4KB chunks, Content-Length from count w/o reading → architecturally streams,
           but 2 MB wouldn't reveal buffering). Phase 10 owns the real 4GB constant-RAM download test.
         ⚠ Folder rows (Documents/Photos) render a chevron but are INERT — tree/folder navigation is
           Phase 6; list-pane folder clicks do nothing by design this phase.
         ⚠ Strip #devbar before production (still present).
Phase 5  DONE → Upload path (raw PUT, NOT multipart). FileStore.store(dest:name:write:) — TDD'd
         red-green (6 cycles, app/tests/FileStoreTests.swift): writes via a temp under hidden
         container/.tmp/ (dotfile → invisible to list()), atomic-moves into place ONLY after write
         completes; on write-throw or move-fail deletes temp (no orphan, no partial in dest). `name`
         resolved as a path segment too (rejects ../slash/empty/NUL — not just dest). Collision policy
         = SUFFIX " (n)" (a.txt→a (2).txt; never overwrites; returns final name). Missing/file dest →
         clean notFound/notADirectory (route→404). HttpServing port gained streamBody(sink)/streamBody(to:)
         — FlyingFox req.bodySequence iterated chunk-by-chunk (readBody now accumulates for small auth
         JSON). Route via protectedRoute (default-deny): PUT /upload?path=&name= → store, returns
         {"name":<final>}; 400 missing name, 403 traversal, 404 bad dest, 401 no session. Web: real
         uploadFiles() wired to file-picker + drag-drop (was stub QUEUE) → api.upload per file w/ live
         progress dock → loadListing() refresh. VERIFIED: curl (default-deny 401, byte-exact upload,
         collision→" (2)" w/ original intact, traversal 403, missing-name 400, missing-dest 404, .tmp
         clean) + **CONSTANT-RAM MEASURED**: 400MB upload, app RSS peak +25MB over 90MB baseline (body
         streamed, never buffered) — this is the upload/REQUEST path the invariant most cares about,
         now a measured fact not an inference. Real Chrome: browser upload → server → disk byte-exact
         → listing auto-refreshes + renders new file (driven through the real uploadFiles→api.upload→PUT
         code path via an injected File — the OS file-picker dialog itself can't be automated).
         ABORT MID-STREAM VERIFIED over the wire (throttled PUT, client killed ~3s into 50MB): NO partial
         committed at dest, .tmp empty (no orphan), server recovers (next upload+list OK). → FlyingFox's
         body iterator THROWS on client disconnect, so store's catch deletes the temp — the dangerous
         silent-partial-commit branch does NOT occur.
         ⚠ Strip #devbar before production (still present).
         Name-collision policy [was OPEN] → RESOLVED: suffix " (n)".
Phase 6  DONE → Folders: mkdir + navigate (full expandable tree) + multi-select download.
         FileStore.mkdir(path) — TDD'd red-green (4 cycles, app/tests/FileStoreTests.swift): creates
         leaf dir; collision → suffix " (n)" (reuses nonColliding, consistent w/ upload); parent must
         exist+be dir → clean notFound/notADirectory; empty path REJECTED (TDD caught a real bug — an
         empty segment list would have suffixed the root → created a "<root> (2)" SIBLING OUTSIDE the
         container). Route POST /api/mkdir {path} via protectedRoute → {"name":<final>}; 400 bad-json,
         403 traversal/empty, 404 bad parent, 401 no session. Web (full rewrite of nav): cwd state +
         lazily-expanded treeRoot model replacing the stub TREE; navigateTo(path) refreshes listing +
         reveals/expands the path in the tree; list-pane folder rows (data-nav) descend; breadcrumb
         rebuilt as clickable trail (Filet / seg / seg) — each segment navigates; left tree carets
         (data-toggle) lazy-load + expand/collapse via api.list; createFolder→api.mkdir→refresh;
         delegated [data-nav]/[data-toggle] click handler. Collision = suffix " (n)" (chosen). Nav scope
         = full expandable lazy tree (chosen). VERIFIED: curl (mkdir 401/create/collision→" (2)"/traversal
         403/missing-parent 404/empty 403/no-leak-outside-container) + real Chrome: lazy tree expand
         (real folders), descend via list row + via tree, clickable breadcrumb up+down (verified at
         DEPTH 2: Filet/Photos/Trips, middle segment navigates back), mkdir via UI (folder appears on
         disk + listing + tree). Fixed a reveal bug found in-browser: navigating now pre-loads the
         current folder's children so the tree shows it expanded with contents.
         ⚠ Multi-select download NOT auto-verified: downloadSelected() fires N separate <a download>
           clicks (staggered 350ms — Chrome silently drops rapid synchronous bursts). The URLs are
           correct (/files/<path>, same endpoint as the Phase-4-verified single download), but browser
           downloads are USER-GESTURE-gated: a programmatic call from automation has no gesture (got
           0–1 of 2 files — an automation artifact, not real behavior). Real use also hits Chrome's
           one-time "allow multiple downloads?" prompt (inherent to ZIP-less multi-file; ZIP=v2).
           → MANUALLY CONFIRMED (Phase 7 session): Select 2 → Download → Chrome "allow multiple" →
             Allow → both files landed on disk. Multi-select download now VERIFIED.
         ⚠ Browser nav driven via real delegated-click code paths (dispatched in-page); native PIN-typing
           in Chrome was flaky this session so login was scripted via doLogin() — the auth flow itself is
           Phase-3-verified, not re-litigated here.
         ✓ #devbar + dead stub TREE/QUEUE/showDock REMOVED (post-restyle, user-requested). go() kept
           (disconnect() uses it). Verified in real Chrome: devbar gone, no console errors, app functions.
Phase 7  DONE → Thumbnails. Split into a PURE cache + an actor that owns QuickLook.
         ThumbCache (deep, new, pure Foundation — TDD'd red-green, app/tests/ThumbCacheTests.swift,
           14 checks): deterministic LRU bounded by TOTAL BYTE BUDGET (not NSCache — exact, not
           OS-mood eviction). Entry = .image(Data) | .none; the .none NEGATIVE entry remembers a
           generation FAILURE so an unthumbnailable file isn't re-attempted on every grid scroll,
           and carries a NOMINAL cost so the byte-budget still evicts it (zero-cost would pile up).
           Key = path|mtime|size so the SERVER misses a stale thumb when a file is replaced (verified
           at the key() unit level only). NB browser-side, /thumb/<path> carries Cache-Control max-age=300
           → a same-URL in-place content change shows stale for ≤5 min. MOOT in v1 (nothing overwrites in
           place: upload suffixes " (n)", no rename/move/delete, Files-app not yet exposed). REVISIT at
           Phase 9 (Files-app in-place edits make the window reachable → content-version the URL ?v=mtime|size).
           [Resolves §5 cache-eviction open item.]
         ThumbService (deep, new, actor — iOS-only, QuickLookThumbnailing + UIKit): thumbnail(forSegments:)
           → FileStore.file() (THE boundary; ThumbService builds no paths) → QLThumbnailGenerator
           .generateBestRepresentation → UIImage(cgImage:).pngData() → ThumbCache. CONCURRENCY FACT
           (corrected a wrong design assumption): Swift actors are REENTRANT — `await generate`
           releases isolation, so generations run CONCURRENTLY; the actor does NOT serialize them and
           does NOT by itself bound RAM. What it gives: race-free cache + an inFlight [key:Task] map
           that ASYNC-MEMOIZES (concurrent callers for one file await ONE generation — inflight set
           synchronously before the first await, so joiners reliably see it; INSPECTION-verified, the
           same-key race path isn't behaviorally tested — iOS-only). Budget 32MB.
         Route GET /thumb/* via protectedRoute (default-deny) → image/png 200 (Cache-Control
           private,max-age=300) or 404. Reuses streamFile's split-then-decode (now shared helper
           decodedSegments(_:dropping:)). Any resolve failure (incl. traversal) → nil → 404 (no leak;
           404 not 403 because /thumb collapses all failures to "no thumbnail" — security-equivalent).
         Web (index.html gridHTML): hasThumb → <img src=/thumb loading=lazy onerror→type-icon>; the
           hidden icon sibling is revealed on error. FileStore.list now sets REAL hasThumb via
           mightHaveThumb(mime) HINT (image/* | video/* | application/pdf — conservative; text omitted
           on purpose). hasThumb is a hint only; the 404/onerror path is the safety net.
         VERIFY-DON'T-ASSUME #2 (real files seeded in container/ThumbTest, curl over authed session):
           QL type-support — jpg/png OK, pdf OK (first page), TEXT OK (QL renders a preview — but the
           heuristic still says false → icon, by choice), octet-stream → nil → 404 → icon. VIDEO (.mov):
           functionally WORKED even on Simulator (frame extracted, 400x258 PNG) — but per SCOPE #2 the
           on-device COST stays unmeasured (sim runs on Mac CPU/GPU; a nil on a hw-less sim would have
           been inconclusive — here it was non-nil, so viability is shown, cost is not).
           PEAK RSS under CONCURRENT grid load (30 distinct 5.6MB images fired at once) = +5MB over a
           128MB baseline → QL self-limits/streams; NO spike → no max-in-flight gate needed for v1 image
           loads (the actor gives no RAM bound, so this was MEASURED not assumed). Cache: repeat req
           md5-stable; negative (blob.bin) stays 404; traversal %2e%2e → rejected.
         Real Chrome (claude-in-chrome): grid renders REAL thumbnails (photo/pdf-page/video-frame load
           with real naturalWidth), icons for blob.bin/notes.txt, and onerror fallback proven with a
           corrupt .jpg (hasThumb hint true → /thumb 404 → img hidden → JPG icon shown). NOTE: lazy
           <img> only loads when its card scrolls into view — in automation the first query saw them
           "unloaded"; that's the lazy attribute working, not a bug.
         ⚠ container/ThumbTest left as a real-type thumbnail FIXTURE (photo.jpg/pic.png/doc.pdf/
           notes.txt/blob.bin/clip.mov) — handy for future phases; delete on a clean reseed.
         ⚠ On-device TODO: video-frame extraction COST/latency at real sizes (284MB .mov) — sim number
           is a non-representative lower bound, not a resolution of SCOPE #2.
         ⚠ Strip #devbar before production (still present).
Phase 8  DONE → Native UI: browsable file list + QR. (Keep-awake toggle already shipped Phase 1.)
         BrowserLocation (deep-ish, new, PURE — TDD'd red-green, app/tests/BrowserLocationTests.swift,
           10 checks): Hashable value = folder segments[]; derives apiPath (drives FileStore.list —
           tested against the REAL list() at root + depth, not just a string assert, since list reports
           path "" at root), title (root→"Filet", else last segment), breadcrumb (["Filet"]+segments).
           Single source of truth: header derives from segments, NOT listing.path. Being Hashable it
           DOUBLES as the SwiftUI navigationDestination value → no separate path state in the View.
         QRCoder (new, PURE CoreImage, returns CGImage — no UIKit so it unit-tests standalone — TDD'd
           red-green, app/tests/QRCoderTests.swift): CIQRCodeGenerator → scale via CGAffineTransform
           BEFORE rasterizing (CIContext.createCGImage) → crisp modules (the classic iOS QR blur bug =
           scaling a ~1px-per-module image with smoothing). VERIFIED by DECODE ROUND-TRIP (CIDetector
           messageString == input), not by eye.
         FileBrowserView (new, SwiftUI, iOS): read-only native browse of the container (SCOPE mandatory).
           Loads via .task store.list(location.apiPath) into @State (not sync in body). Folders →
           NavigationLink(value: location.child(name)); files → row w/ SF-Symbol type icon + size·date.
           FileStore stays the boundary (names come from list(), go back via child() — no untrusted path
           handling in the view). navigationDestination(for: BrowserLocation.self) lives ONCE on
           ContentView's stack → clean recursion. ContentView also gained a "Browse files" link + a QR
           (Image(decorative: cg).interpolation(.none); encodes the PRIMARY Wi-Fi address, falls back to
           first; one URL per QR — Wi-Fi-primary chosen for the 2-address case).
         VERIFIED on sim (xcodebuildmcp taps + screenshots): Browse → root list (folders w/ item counts,
           files w/ size·date), drill to DEPTH 2 (Filet→Photos→NewAlbum (2)), inline folder title + back
           nav, type icons (sunset.jpg→photo vs doc/doc.text), EMPTY-folder state. QR: rendered on the sim,
           screenshotted, and DECODED back via CIDetector → "http://192.168.1.33:8080" (exact connect URL)
           — RENDER-PATH scannability proven (generates a QR that decodes to the URL); a physical-camera
           scan of a physical screen (glare/focus/contrast) is device-only, NOT tested (sim), like keep-awake.
         BY DESIGN (decisions, not omissions — don't "fix" without scope): native list is READ-ONLY —
           tapping a FILE row does nothing (no preview/share/download in native v1; folders navigate only),
           and the list is a ONE-SHOT snapshot loaded on appear (no live refresh if a browser uploads into
           the folder you're viewing). Mirrors the Phase-4 "inert by design" precedent.
         QR is rendered once per URL + cached in a QRView (.task(id:url)) — the controller's 400ms refresh
           loop re-evaluates ContentView's body ~2.5x/sec; without the cache CoreImage would re-render each tick.
         ⚠ Keep-awake EFFECT (isIdleTimerDisabled) still device-only re-verify (sim can't show) — Phase 1 ⚠.
         ⚠ Native thumbnails NOT added (SCOPE thumbnails = "app + browser"); ARCHITECTURE Phase 8 scope is
           the list only. Native rows show type icons. Native QuickLook thumbs = easy follow-up, deferred.
Phase 9  DONE → Files-app visibility (Info.plist flags) + in-place R/W. Config phase — NO TDD unit
         (two plist booleans have no behavior to red-green; the rigor is in verification).
         PLIST: UIFileSharingEnabled + LSSupportsOpeningDocumentsInPlace. GOTCHA — UIFileSharingEnabled
         has NO allowlisted INFOPLIST_KEY_ build setting (LSSupportsOpeningDocumentsInPlace DOES), so the
         GENERATE_INFOPLIST_FILE path SILENTLY DROPPED it (built plist had only the LS key). Fix: switched
         the target to an EXPLICIT Info.plist via xcodegen `info:` properties (path Filet/Info.plist),
         replicating the generator's scene-manifest + launch-screen as dicts. VERIFIED via `plutil -p` on
         the BUILT plist: both keys present as boolean `true` (not the string "YES").
         THUMB-STALENESS (Phase-7 deferral landed here): in-place edits are now reachable, so the web grid
         <img> gained ?v=<mtime>|<size> — an edit changes mtime → new URL → browser bypasses its own
         Cache-Control:max-age=300 and the server (ThumbCache keys on mtime) regenerates. Server ignores
         the query (route is /thumb/*). BROWSER-VERIFIED (real Chrome): grid <img> src carries
         ?v=<mtime>|<size>, /thumb 200s image/png with the query appended (FlyingFox separates query from
         path → route still matches, decodedSegments never sees ?v=), onerror→icon fallback still fires.
         (End-to-end edit→new-thumb is mechanism-verified via ThumbCache mtime key + ?v=, not exercised by
         editing image bytes through Files — left as reasoned inference.)
         PLIST-SWAP REGRESSION CAUGHT: moving off GENERATE_INFOPLIST_FILE dropped the MARKETING_VERSION
         link (CFBundleShortVersionString defaulted to 1.0, not 0.1) and LSRequiresIPhoneOS. Both re-added
         explicitly ($(MARKETING_VERSION)/$(CURRENT_PROJECT_VERSION)/LSRequiresIPhoneOS) + re-verified via
         plutil. Sim build/launch is lenient about these — they'd have bitten only at device sideload.
         VERIFIED on SIM (Files app driven via xcodebuildmcp taps + snapshot-ui for exact coords):
           - Filet appears under Files ▸ Browse ▸ On My iPhone (folder + app icon, "5 items").
           - Opening it shows the LIVE container at depth (browser-upload.txt/Documents/Photos/readme.txt/
             ThumbTest) — same set the server serves → in-place READ.
           - Created folders IN the Files app → they land in the served Documents dir on disk AND show in
             the app's own FileBrowserView → in-place WRITE, full round-trip (Files → served dir → listing).
           - `.tmp/` upload scratch does NOT surface (dotfile; "5 items" excludes it). Nothing else in
             Documents is internal-only.
         ⚠ DEVICE-ONLY (flag, not claimed — sim proves the keys + Files behavior, not these): free-provisioning
           honoring the Files keys on a sideloaded build (SCOPE #5), real cross-app drag in/out, jetsam mid-edit.
NATIVE RESTYLE (between P9 and P10, on user request "app doesn't feel like the web") → DONE.
         The native UI was a plain grouped SwiftUI Form; rebuilt to the wallet design (design/native/
         01–08 + TOKENS.md) so app + web read as ONE product. NEW pure-ish modules:
           - Theme.swift: Color(hex:) + the full TOKENS palette (paper/surface/ink/leather/tan/good/bad/
             amber…), Font helpers (SF Pro + system monospaced — Hanken/JetBrains not bundled, brief
             allows substitute), FileKind→chip-color mirroring the web's kindOf()/KINDS, .card() modifier.
           - WalletComponents.swift: WalletMark (stitched-wallet brand), PocketFolder, ExtChip, StatusDot.
         ContentView rewritten: paper ScrollView (not Form), wallet header, Browse card (pocket + "N files
           · X stored" via a recursive container summary), state-tinted status card (stopped/starting/
           running/no-network/error), connect card (mono IP chip + Copy + cached QRView + caption),
           PAIRING PIN digit boxes, keep-awake card, leather Start / red-outline Stop / tan Starting
           button, and an Allow/Deny approval as a bottom .sheet (design/native/04).
         ServerController gained isStarting (drives the Starting button) + a live keepAwake didSet
           (toggling while running applies isIdleTimerDisabled now). FileBrowserView rewritten: pocket
           folder rows, extension chips, mono meta, wallet empty-state, bottom server-status bar.
         COHESION VERIFIED against the LIVE web (not just mockups): native Theme hex == web CSS vars
           (--paper #F6F1E8, --leather #8A5A3C live-confirmed; all 7 chip colors exact). 5 native states
           screenshot-matched to mockups 1/3/4/6/8.
         GOTCHA logged: the live web rendered DARK during the check — NOT a discrepancy. Site --paper var
           is still light (#f6f1e8) while body computes rgb(24,26,27): Chrome Auto-Dark-Mode force-darkening
           a light-by-design site (0 prefers-color-scheme in index.html; OS dark mode was on). Both surfaces
           are light-by-design → consistent. Did NOT add a native dark theme (would chase Chrome's auto
           inversion + diverge; TOKENS dark values remain a future-enhancement note for BOTH surfaces).
         DECISIONS (not omissions): Starting state coded but not screenshot-able (start() too fast to catch);
           mockup-5 pre-start no-Wi-Fi screen scoped out (NetInfo is start-time only — we show a running+
           no-address variant instead); mockup-7 native select/share scoped out (native browse is read-only
           per Phase 8). Tint chip bg = color.opacity(0.12) (web uses hand-tuned `t` values) — visually equal.
         ⚠ Nav: FileBrowserView keeps the nav bar PRESENT (back button hidden + custom toolbar items) after
           a confirmed regression where navigationBarHidden killed interactive pop. The explicit "‹ <parent>"
           BACK BUTTON is the nav mechanism + is verified working (pops correctly). EDGE-SWIPE-back is
           UNVERIFIED — automation can't drive UIKit's screen-edge pan, and navigationBarBackButtonHidden
           can itself gate it; confirm on device (Phase 10) or add a gesture-delegate workaround if it matters.

Phase 10 IN PROGRESS → ship gate. The real gate (4GB laptop↔phone↔laptop, home Wi-Fi, device-only
         items) lives in PHASE-10-DEVICE-CHECKLIST.md — can't be done off a physical iPhone. Done this
         session (sim + decisions the user made):
         - DOWNLOAD constant-RAM AT SCALE [Phase-4 deferral CLOSED]: 4GB file streamed via authed curl,
           peak app-process RSS 111MB (baseline 52) vs 4096MB → response path streams (HTTPBodySequence
           (file:)), does not buffer. md5 byte-exact. Range at offset 3,000,000,000 → 206 + correct
           Content-Range + exact marker (no 32-bit truncation; the >2³¹ path a 2MB test couldn't reach).
           NB loopback ≠ Wi-Fi — this closes the RAM sub-question only, NOT the device gate.
         - SESSION TIMEOUT [§5 open item RESOLVED]: 30-min IDLE (sliding) timeout. New pure SessionStore
           (TDD'd red-green, app/tests/SessionStoreTests.swift, 8 checks: create/validate/unknown/idle-
           expire+drop/sliding-refresh/remove; time is an explicit now: param → deterministic). Replaced
           AuthService's old 12h absolute cap; validate() refreshes last-seen. Survives backgrounding while
           the process+server live and within the window (no bg entitlement → a killed app drops sessions
           anyway). Smoke-tested over the wire: validate 200, sliding 200, logout→401.
         - VENDORED Tailwind + fonts [CDN-WAN caveat RESOLVED]: index.html no longer hits cdn.tailwindcss
           .com / fonts.googleapis.com. tailwind Play JS (407KB) + Hanken/JetBrains latin woff2 (variable
           fonts → 1 file each covers all weights) bundled under Web/vendor/, served by an OPEN GET /vendor/*
           route (Bundle lookup by filename; rejects ".."). VERIFIED in real Chrome: page load made 5
           requests, ALL localhost:8080 (page+tailwind+css+2 woff2), ZERO external; login page fully styled.
         - CLEAN SHIP SEED: container wiped to empty (removed all verification clutter incl ThumbTest/.tmp).
         - FUNCTIONAL ROUND TRIP on the SIM via the REAL browser client (closest sim analog to Section A):
           browser→sim 1GB upload (api.upload PUT, progress 100%, md5 byte-exact vs 1GB-zeros, .tmp empty =
           no orphan, app RSS ~50MB constant) THEN sim→browser 1GB download (full 1,073,741,824 bytes, app
           RSS constant). Proves correctness + no-orphan + constant-RAM end-to-end through the web UI (Phase
           5 only did one-way 400MB upload). 4GB-in-browser skipped (Blob OOM risk); device gate owns 4GB +
           Wi-Fi throughput. Container re-cleaned after.
         - 401-AFTER-IDLE FIX (the idle timeout created a NEW failure path the web client never hit when
           sessions lasted 12h): navigateTo()'s catch now routes a 401 → sessionExpired() → go('session')
           (the "pair again" banner that already existed but was only reachable via the now-removed devbar).
           VERIFIED in real Chrome: invalidate session → folder nav → routes to #session + expired banner +
           pin form, manager hidden (not a silent broken view). Vendored MANAGER surface also confirmed
           styled (not just login) + zero console errors.
         DECISION: vendored fonts are LATIN-only woff2 (8 @font-face → 2 variable files). Non-latin file
           names (accented/CJK) fall back to the system font for those glyphs — graceful degradation, not a
           break; add the latin-ext subset later if needed.
         ⚠ STILL DEVICE-ONLY (the actual gate — see checklist): 4GB Wi-Fi round trip + no-orphan-.tmp,
           local-network prompt, keep-awake effect, hotspot-IP, free-provisioning honoring Files keys,
           jetsam, QR camera scan, edge-swipe-back, Files-edit→thumb refresh.

Phase 10 device gate → PHASE-10-DEVICE-CHECKLIST.md (run on real iPhone; ship when Section A passes).

DEVICE FEEDBACK (post-Phase-10, app sideloaded + run on a real iPhone) → all addressed + sim-verified:
  - APP ICON added (Assets.xcassets/AppIcon.appiconset; source design/icon-gen.swift): a document with a
    folded corner peeking out of a stitched leather card-sleeve, warm gradient bg, drop shadows. Iterated
    to taste (v3). The SAME motif is now the brand mark EVERYWHERE for consistency: native header (FiletMark
    Canvas), web login + manager header (inline SVG glyph), and the web favicon/apple-touch-icon
    (/vendor/icon-180.png; serveVendor gained image/png). One geometry, 0–100 y-down, across icon+native+web.
  - STORAGE SUMMARY was stale ("0 files · Zero KB" after uploads) — it was a one-shot load. Now ContentView
    polls containerSummary every 3s (off-main) so it tracks uploads while foregrounded. VERIFIED: seeded
    files → card updated to "3 files · 5.6 MB" within 3s.
  - NATIVE MULTI-SELECT + SHARE (supersedes the earlier "read-only/inert" decision): Select mode (Cancel /
    N selected / All), per-file selection, bottom Share → iOS share sheet (UIActivityViewController) with the
    selected files' real URLs (via FileStore). LONG-PRESS a single file → shares it directly. VERIFIED on sim
    (share sheet presents; its activity list is empty only because the Simulator has no share targets — full
    on a real device).
```

Each "verify-don't-assume" item (SCOPE §Verify) is tested in the phase that first needs it, NOT assumed earlier.

## 1. Components

```
┌─────────────────────────── iPhone (the app) ───────────────────────────┐
│                                                                          │
│  SwiftUI App (native UI)                                                  │
│   - server start/stop toggle, keep-awake toggle                          │
│   - shows reachable URL(s) + QR                                          │
│   - approval prompts (per-client "Allow?")                               │
│   - browsable file/folder list of container                             │
│        │                                                                 │
│        ▼                                                                 │
│  ServerController (Swift)                                                 │
│   - owns lifecycle, idle-timer disable (keep-awake)                      │
│   - binds 0.0.0.0:<port> (8080, +1 until free); asks AuthService         │
│   - delegates IP display to NetInfo; holds NO auth state                 │
│        │                                                                 │
│        ▼                                                                 │
│  HttpServing port  ── adapters ──▶ [FlyingFox] [GCDWebServer] [in-mem]   │
│   - route → request(stream-to-disk body) → response                     │
│   - winning lib (Phase 0) is one adapter; loser deleted, not rewritten  │
│        │                                                                 │
│        ▼                                                                 │
│  Deep handler core: list / stream / upload / mkdir / auth               │
│        │                                                                 │
│        ▼                                                                 │
│  FileStore (deep)             ThumbService (generate + cache)            │
│   - app container root        - reads bytes VIA FileStore (no path leak) │
│   - resolves untrusted paths  AuthService (deep): approval SM · PIN ·    │
│   - rejects ../ traversal        session validate/expiry — sole owner    │
│   - atomic temp→final move    NetInfo: getifaddrs → reachableAddresses() │
└──────────────────────────────────────────────────────────────────────────┘
        ▲ HTTP (LAN)
        │
┌───────┴──────── Browser client (laptop/any device) ────────┐
│  Plain served web app (NOT service-worker PWA)              │
│   - login page (PIN entry)                                  │
│   - two-pane: left dir tree / right file list + download    │
│   - drag-drop / <input file> upload, multi-select download  │
│   - thumbnails via <img src=/thumb/...>                     │
└────────────────────────────────────────────────────────────┘
```

## 2. HTTP API (path-addressed, hierarchical)

All routes except auth require a valid session cookie.

```
POST /auth/request                 → client announces; phone shows Allow prompt; returns pending id
POST /auth/verify   {pin}          → on approved+correct PIN → Set-Cookie session; else 401/403
POST /auth/logout                  → invalidate session server-side + expire cookie (client Disconnect)
GET  /api/list?path=/photos        → JSON: folders + files (name, size, mtime, isDir, type)
GET  /files/<path>                 → stream file out; supports Range; Content-Disposition
GET  /thumb/<path>                 → cached thumbnail (image) or 404 → client shows icon
POST /api/mkdir     {path}         → create folder
PUT  /upload?path=/dest&name=f.bin → raw body (NOT multipart) → temp file → atomic move; cleanup on abort
                                     multi-file = N PUTs. Browser: fetch(url,{method:'PUT',body:file}).
GET  /                             → static web client
```

Path safety: every `<path>` resolved against container root, reject `..` traversal / symlink escape. (Verify-test the resolver.)

## 3. Key data flows

**Upload (the hard path):**
```
browser PUT raw body → FlyingFox request.bodySequence streams chunks → temp file in container/.tmp/
  → on complete: fsync, atomic rename → container/<dest>/<name>
  → on disconnect/error/cancel: delete temp file (no orphan)
Constant RAM: never hold full body. VERIFIED Phase 0 — 7MB peak for 4GB raw PUT.
Multi-file = N PUTs (no multipart; FlyingFox has no multipart parser).
Name collision policy: TBD — suffix " (2)" vs overwrite vs prompt. [OPEN]
```

**Auth (model C):**
```
client GET / → no cookie → login page
client POST /auth/request → phone native UI shows "Device <ip> wants to connect — Allow?"
  user taps Allow → client POST /auth/verify{pin} → match → Set-Cookie (session)
PIN: regenerated each server start. Session: invalid on server stop or timeout.
```

**IP display:**
```
NetInfo enumerates interfaces → en0 (Wi-Fi) / bridge100 (hotspot)
  Wi-Fi up → show Wi-Fi IP. Hotspot up → show hotspot IP. Both → show both.
```

## 4. Constraints baked in

- **Keep-awake** = `UIApplication.isIdleTimerDisabled = true` while server runs. No background entitlement (server only runs foregrounded — documented limitation).
- **Constant RAM** is the non-negotiable invariant. Any code path that could buffer a whole file is a bug.
- **No service worker** in client (HTTP LAN = no secure context).
- **Free provisioning**: no paid-tier entitlements used. 7-day re-sign accepted.

## 4a. Module shapes (deepening review — all 4 adopted)

- **HttpServing port** — handlers depend on a port, not a lib's request types. FlyingFox +
  GCDWebServer = two adapters (the benchmark is the second), so the seam is real. Port's
  request type MUST expose body as stream-to-disk handle, not `Data`. Loser deleted, not rewritten.
- **FileStore (deep)** — only module that touches raw container paths. Takes untrusted path
  strings, rejects `..` traversal, owns atomic temp→move + cleanup. 4 handlers call it; none
  build a `URL`. Tested against a temp-dir stand-in.
- **AuthService (deep)** — sole owner of model-C flow: `requestApproval(ip)`, `verify(pin)`,
  `validate(cookie)`. ServerController holds no PIN/session state. Pure in-process → tested without a server.
  Session bookkeeping delegated to **SessionStore** (Phase 10, pure, TDD'd) — sliding 30-min idle timeout,
  explicit `now:` param (deterministic), held as an actor var so it needs no locking of its own.
- **ThumbService** — actor; resolves untrusted paths via FileStore (no container-path
  knowledge), owns QuickLook generation + in-flight async-memoization. Eviction lives in
  the pure ThumbCache (deterministic byte-budget LRU). DONE Phase 7. NB actors are
  reentrant → generation is concurrent, not serialized; the actor bounds no RAM (measured).
- **NetInfo** — kept as-is; already deep (hides `getifaddrs` C-interop behind small interface).
- **BrowserLocation** (Phase 8, pure) — folder-segments value; derives apiPath/title/breadcrumb,
  Hashable so it doubles as the SwiftUI navigationDestination value. No SwiftUI/FileStore inside.
- **QRCoder** (Phase 8, pure CoreImage) — URL → scaled CGImage; no UIKit (standalone-testable).
- **FileBrowserView** (Phase 8, SwiftUI; extended post-ship) — native browse; folders navigate, files
  multi-select + share via iOS share sheet (UIActivityViewController), long-press a file = share it
  directly. Uses FileStore + BrowserLocation, no path handling of its own.
- **FiletMark** (brand mark) — SwiftUI Canvas drawing the SAME motif as the app icon + web SVG glyph
  (document peeking from a stitched leather sleeve), in a shared 0–100 y-down space. Replaced WalletMark.
- **Theme** (native restyle) — Color(hex:) + wallet tokens + Font helpers + FileKind→chip-color
  (mirrors web KINDS/kindOf) + .card(). Single source so native == web visually.
- **WalletComponents** (native restyle) — WalletMark, PocketFolder, ExtChip, StatusDot SwiftUI shapes
  (the brand iconography, not stock SF Symbols).
- **App icon** (Assets.xcassets/AppIcon.appiconset, single 1024 universal) — a file (folded-corner
  document + text lines) peeping out of a stitched leather wallet, on a warm paper→canvas gradient.
  Rendered vector via CoreGraphics — source at design/icon-gen.swift (re-run to tweak art:
  `swiftc design/icon-gen.swift -o /tmp/mk && /tmp/mk app/Assets.xcassets/AppIcon.appiconset/icon-1024.png`).
  Wired via ASSETCATALOG_COMPILER_APPICON_NAME=AppIcon; Xcode injects CFBundleIcons into the explicit
  Info.plist at build. Verified showing on the sim home screen / App Library.

## 5. Open items (resolve when phase reaches them)

- [x] **Phase 0 winner → HttpServing port shape: FlyingFox; body = .data/.file(url,range) enum. DONE.**
- [x] **Upload name-collision policy → SUFFIX " (n)" (Phase 5). Never overwrites; returns final name.**
- [x] **Session timeout → 30-min IDLE (sliding), SessionStore. Survives backgrounding within window + while server lives. Phase 10.**
- [x] **Port: 8080; if occupied, +1 until free. Display the chosen port in UI + QR.**
- [x] **Thumbnail cache eviction → ThumbCache: deterministic LRU, total-byte-budget (32MB), key=path|mtime|size, negative entries with nominal cost. Phase 7.**
- [x] Path-traversal resolver → lives in FileStore (candidate 2). Write + test before any file route ships.
