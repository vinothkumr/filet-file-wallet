# Phase 0 — Server lib benchmark results

> Question: does the candidate stream a large upload body to disk at **constant RAM**?
> Method: macOS SPM harness (`bench/`). Server writes PUT /upload body to disk.
> External RSS sampler polls server PID during a real 4GB `curl -T` upload; report peak RSS.
> Env: macOS arm64, Swift 6.3.2, Xcode 26.5. Streaming is a property of the lib, not iOS —
> device re-confirm deferred to Phase 1.

## FlyingFox — ✅ PASS (verified)

| metric | value |
|--------|-------|
| streaming API | `request.bodySequence` (async chunk iteration) |
| bytes sent / written | 4,294,967,296 / 4,294,967,296 — integrity OK |
| baseline RSS | 7 MB |
| **peak RSS during 4GB upload** | **7 MB** (flat) |
| duration | 8 s |
| verdict | **STREAMS** to disk at constant RAM |
| packaging | SPM-native, builds in ~9s, pure Swift, actively maintained |

Constant RAM regardless of file size — the non-negotiable invariant holds.

## GCDWebServer — ⛔ NOT BENCHMARKED (disqualifying integration finding)

- **No SPM support upstream.** `Package.swift` returns 404 on `master` and is absent from
  every tag. `from: "3.5.4"` and `branch: "master"` both fail:
  `the package manifest at '/Package.swift' cannot be accessed`.
- Last release **3.5.4, 2019**. Obj-C. CocoaPods/Carthage-only.
- To benchmark/use it in our SPM iOS app: vendor its Obj-C sources (umbrella header + module
  map) or introduce CocoaPods. Both add real integration friction to a from-scratch Swift app.
- Its streaming path *exists* (`GCDWebServerFileRequest` writes body to a temp file; WebDAV PUT
  likewise), so it would likely PASS the RAM test — but that doesn't offset no-SPM + 2019 + Obj-C.

## Decision

**FlyingFox wins.** It satisfies the hard constraint (constant-RAM streaming, verified at 7 MB
for 4 GB) AND every soft axis: SPM-native, modern async/await (matches the Swift handler-core
design), actively maintained, maps cleanly onto the **HttpServing port** with an async/await adapter.

GCDWebServer is not worth the vendoring/CocoaPods cost given the winner already passes.

### Open (kept honest)
- macOS ≠ iOS. Re-confirm constant-RAM streaming on a real device in Phase 1 (jetsam differs).
- If a head-to-head GCD RAM number is wanted anyway: vendor sources into an ObjC SPM target. Deferred.

## Upload encoding — DECIDED: raw PUT (option A)
- Benchmark used `curl -T` = raw PUT body. App client matches: `fetch(url,{method:'PUT',body:file})`.
- So the 7MB constant-RAM result transfers directly to the app's real upload path. ✅
- FlyingFox has **no multipart parser** (`grep multipart` = nothing) → multipart would mean
  hand-rolling a streaming boundary parser (unproven, re-benchmark). Avoided.
- Multi-file upload = N PUTs. Also removes any v2 ZIP-of-uploads concern.

## HttpServing port — implication for design
FlyingFox's `appendRoute` + `request.bodySequence` is the production adapter. The port's request
type exposes the body as a chunk async-sequence (stream-to-disk), NOT `Data`. In-memory test
adapter feeds a synthetic sequence. Pin the port contract to this shape. FlyingFox pinned exact 0.26.2 (pre-1.0).
