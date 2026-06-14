# Phase 10 — Device ship gate (run on a real iPhone)

> This is the actual "done-enough to ship" gate (SCOPE). It can ONLY be done on a physical
> iPhone sideloaded from Xcode — the Simulator cannot exercise real Wi-Fi throughput, the
> local-network permission prompt, free-provisioning, jetsam, or a camera scan.
>
> What was already closed on the Simulator (NOT a substitute for this gate):
> - Upload constant-RAM: 400 MB → +25 MB RSS (Phase 5).
> - **Download constant-RAM: 4 GB streamed, peak app RSS 111 MB (baseline 52), md5 byte-exact,
>   Range at offset 3,000,000,000 correct (no 32-bit truncation)** (Phase 10, this session).
> - Loopback ≠ Wi-Fi. The numbers below are what proves the product.

## Setup
1. Xcode → run on the physical iPhone (free Apple ID signing; 7-day re-sign accepted).
2. Phone + laptop on the SAME home Wi-Fi.
3. Tap **Start server** → note the PIN + the `http://<ip>:8080` shown.

---

## A. THE gate (SCOPE "one real success")
**4 GB round trip, laptop browser → phone → laptop, home Wi-Fi, approval + PIN, no crash, no orphan temp.**

> SIM-PREVERIFIED (real browser → iPhone-17 sim → host, this session): the FUNCTIONAL round trip
> at 1 GB through the actual web client — upload 1 GB (PUT, progress→100%, md5 byte-exact vs source,
> `.tmp/` empty = no orphan, app RSS constant ~50 MB) then download 1 GB back (full 1,073,741,824 bytes,
> app RSS constant). So correctness + no-orphan + constant-RAM end-to-end are already shown. The DEVICE
> run is what adds: real **4 GB** scale, real **Wi-Fi throughput/stability** (loopback ≠ Wi-Fi), and the
> permission/jetsam items below. (4 GB wasn't run in-browser — a 4 GB Blob risks OOM-ing the tab; the
> server's 4 GB response path was separately curl-verified at 111 MB peak RSS.)

- [ ] Laptop browser → `http://<phone-ip>:8080` → enter PIN → tap **Allow** on phone → file manager loads.
- [ ] **Upload** a real ~4 GB file (drag-drop or picker). Watch progress to 100%.
      PASS: file appears in the listing at full byte size; phone app did not crash; phone RAM did not balloon.
- [ ] **Download** it back to the laptop. PASS: byte-identical (compare size or md5 to the original).
- [ ] **No orphan temp**: after the upload, the container has the file but NO leftover in `.tmp/`
      (Files app ▸ On My iPhone ▸ Filet — `.tmp` is hidden; if you can inspect, it should be empty).
- [ ] Repeat the upload but **cancel mid-transfer** (close the browser tab ~halfway).
      PASS: no partial file committed to the folder, no orphan in `.tmp/`, next upload still works.

## B. Network / lifecycle (SCOPE verify #4, Phase 1 ⚠)
- [ ] **Local-network permission prompt** appears on first server start; tap Allow.
      PASS: after allowing, the laptop can reach the server. (Deny → document the failure mode.)
- [ ] **Keep-screen-awake**: with the toggle ON and a transfer running, the phone screen does NOT
      sleep/lock. Toggle OFF → screen sleeps normally. (Verifies `isIdleTimerDisabled`.)
- [ ] **Hotspot mode**: turn on Personal Hotspot, connect the laptop to it. App shows the hotspot
      IP (bridge interface). PASS: laptop reaches the server at that IP. (Verifies the bridge branch.)
- [ ] **Screen lock mid-transfer** (keep-awake OFF): does the server survive a brief lock, or drop?
      Document the behavior.

## C. Free provisioning + Files (SCOPE verify #3, #5)
- [ ] On the sideloaded (free-provisioned) build, **Files ▸ On My iPhone ▸ Filet** shows the container.
      (Sim confirmed the plist keys work; this confirms free provisioning honors them.)
- [ ] Create/edit a file in the Files app → it appears in the web listing and the native browser
      (in-place R/W on a real device).

## D. Memory pressure (SCOPE verify #5)
- [ ] **Jetsam**: during a large transfer, open several heavy apps to pressure memory.
      PASS (acceptable v1): if iOS kills Filet, the transfer fails cleanly with no orphan/corruption;
      restart + retry works. Document what actually happens.

## E. UI items that need real hardware
- [ ] **QR scan**: scan the on-screen QR with another phone's camera → it opens `http://<ip>:8080`.
      (Sim proved the rendered QR decodes; this proves a real camera reads the real screen.)
- [ ] **Edge-swipe-back** in the native file browser: swipe from the left edge → pops to the parent.
      (UNVERIFIED on sim — `navigationBarBackButtonHidden` may gate it. The "‹ <parent>" button works
      regardless. If edge-swipe is dead, add a UINavigationController gesture-delegate workaround.)
- [ ] **Files-edit → thumbnail refresh**: edit an image's bytes in place (Files), reload the web grid.
      PASS: the grid shows the NEW thumbnail (the `?v=<mtime>` cache-bust + mtime-keyed ThumbCache).
      (Mechanism verified; the end-to-end edit→new-thumb chain was never exercised.)

## Known v1 limitations (NOT failures — don't re-test as bugs)
- This gate runs on home Wi-Fi (has WAN). **Tailwind/fonts are now VENDORED** (served by the phone),
  so the UI is styled even with no internet — but if you want to confirm the air-gapped case, run it
  on a hotspot with cellular data OFF and check the UI is still styled.
- No background entitlement: the server only runs while the app is foregrounded.
- Eavesdropping out of scope (HTTP on trusted home LAN); TLS is v2.
- Session expires after 30 min idle (or on server stop); re-enter PIN after.

---
**Ship when Section A passes on a real device with no crash and no orphan temp.**
