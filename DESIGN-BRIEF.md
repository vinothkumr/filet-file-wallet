# DESIGN-BRIEF.md — Filet UI/UX

> **App name: Filet.** Tagline: *"A wallet for your files, open in any browser."*
> Theme cue for the designer: a personal pocket wallet/holder for files — you place files
> in and pull them out via any browser. Calm, private, trustworthy.


> For Claude design (or any designer). Produces the visual artifacts for two surfaces.
> Read SCOPE.md (product) + ARCHITECTURE.md (modules/API) for full context.
> This brief is the contract: design against the **API shape** and the **state inventory**
> below, or the result won't wire up. Pretty mockups that ignore the data shape = rework.

## What the app is (one paragraph)

**Filet** turns an iPhone into a personal *wallet for files*. The phone runs a local web
file server; other devices on the same Wi-Fi (laptop, Android, locked-down work PC, iPad)
open a **browser only** — no app, no account — and get a file-manager to upload/download
files over the LAN. The iPhone owner controls the server from a small native app. You place
files in and pull them out, like a wallet you reach through any browser. Personal-use,
privacy-respecting, account-free.

## Brand & tone

- **Name:** Filet. **Tagline:** "A wallet for your files, open in any browser."
- **Metaphor:** a personal pocket wallet/holder — put things in, take things out. Lean into
  this in iconography, empty states, and microcopy (e.g. "Your wallet is empty", not "No files").
- **Tone:** modern, calm, trustworthy, fast. Privacy-respecting (nothing leaves the LAN).
  Not corporate-dashboard; not toy; not "enterprise."
- **Designer chooses the palette/type**, but propose a cohesive token set used across BOTH
  the browser UI and the native app so they read as one product. A warm, tactile, "leather/
  wallet"-adjacent feel is welcome but not mandatory — prioritize clarity over literalism.

---

## SURFACE 1 — Browser file manager (PRIORITY)

The web UI served by the phone, opened in any browser. **This is the main visual surface.**

### Hard constraints (non-negotiable — design within these)
- **Tailwind via CDN.** Single `<script src="https://cdn.tailwindcss.com">` tag. NO build step,
  NO npm, NO React. Plain HTML + Tailwind utility classes + vanilla JS.
- **Plain web app, NOT a PWA.** No service worker (served over HTTP on a LAN IP — secure
  context unavailable). No offline/installable assumptions.
- **Served over HTTP** from `http://<phone-ip>:8080`. All assets self-contained or CDN.
- **Responsive**: must work on a desktop browser (primary) AND a phone/tablet browser
  (secondary). Two-pane collapses to single-pane + drawer on narrow screens.
- Self-contained deliverable: a few static files the phone serves verbatim.

### Screens & states to design (complete inventory)

1. **Login / pairing**
   - PIN entry field (the phone displays a PIN; user types it here).
   - "Waiting for the phone owner to approve this device…" state (after submitting, before approval).
   - Rejected / wrong-PIN error state.
2. **Main file manager** (after auth)
   - **Two-pane**: left = folder tree (collapsible, nested), right = contents of selected folder.
   - File row: icon/thumbnail, name, size, modified date, download affordance.
   - Folder row (in right pane): navigates in.
   - Breadcrumb of current path.
   - **Empty folder** state.
   - **Loading** state (fetching list).
3. **Upload**
   - Drag-and-drop zone (drop files anywhere on the right pane → uploads to current folder).
   - Classic "choose files" button fallback.
   - **Per-file upload progress** (multiple concurrent), with cancel.
   - Upload success / upload-failed states.
4. **Download**
   - Single-file download.
   - **Multi-select** mode: checkboxes, select-many, "Download selected" → fires N separate
     downloads (no ZIP in v1).
5. **Create folder** — small modal / inline (mkdir).
6. **Errors / edge** — server went away (phone locked / app closed) → reconnect message.
   Session expired → back to login.

### Interaction notes
- Thumbnails: image/video/pdf show a thumbnail; everything else a type icon. Lazy-load.
- Big-file friendly: progress must read clearly for a 4 GB upload (MB/GB, %, maybe speed).
- Keyboard: enter-to-submit PIN; basic focus states.
- Accessible: real `<button>`s, labels, sufficient contrast.

### How it wires (so design is buildable)
- Design provides the **markup + styling + interaction shell**. We own data-fetching.
- Mark dynamic hooks clearly: e.g. `data-role="file-list"`, `data-role="folder-tree"`,
  `data-role="upload-progress"`, `id="pin-form"`. A short list of these hooks > clever JS.
- JS may be stubbed with fake data; we replace stubs with `fetch()` to the API below.

---

## SURFACE 2 — Native iPhone app (SwiftUI)

The phone owner's control app. **Format: visual spec / mockups (PNG/Figma-style or annotated
HTML mockup).** NOT Tailwind — this becomes SwiftUI, hand-translated. Give layout, hierarchy,
color, type, spacing, iconography, states. We implement in SwiftUI.

### Screens & states
1. **Server control** (exists today, plain — needs restyle)
   - Start/Stop server (prominent primary action; clear running/stopped state).
   - The connect-URL(s) + port, big and copyable; **QR code** of the URL.
   - The **current PIN** display (large, legible).
   - **Approval prompts**: "Device at 192.168.1.42 wants to connect — Allow / Deny."
     (May be a sheet/alert; design the approve interaction.)
   - Keep-screen-awake toggle.
   - States: stopped, starting, running (with addresses), no-network, error.
2. **Native file browser** (Phase 8)
   - Browsable file/folder list of the app's contents (what got uploaded).
   - File/folder rows with thumbnails, size, date. Navigate folders.
   - Empty state.

### Native constraints
- iPhone only (iOS 17+). Portrait primary. SwiftUI-friendly (standard components welcome).
- Match the visual language of Surface 1 so web + app feel like one product.

---

## API CONTRACT (design must match these shapes)

Base: `http://<phone-ip>:8080`. All routes except `/` and `/auth/*` require a session cookie.

```
GET  /                              → the web app (this design)

POST /auth/request                 → { "pending": true }   // phone now shows Allow prompt
POST /auth/verify   {pin:"1234"}   → 200 + Set-Cookie session  |  401 wrong pin  |  403 not approved

GET  /api/list?path=/photos        → {
                                        "path": "/photos",
                                        "folders": [ {"name":"trips"} ],
                                        "files":   [ {"name":"a.jpg","size":1048576,
                                                      "mtime":"2026-06-13T20:00:00Z",
                                                      "type":"image/jpeg","hasThumb":true} ]
                                      }
GET  /files/<path>                 → file bytes (download; Content-Disposition; Range supported)
GET  /thumb/<path>                 → thumbnail image  |  404 (→ show type icon)
POST /api/mkdir     {path:"/x"}    → 200
PUT  /upload?path=/dest&name=f.bin → raw file body (NOT multipart); progress via XHR/fetch;
                                      multi-file = N PUTs. → 200 | 4xx
```

Notes for design:
- Upload is **raw PUT per file** (one request per file). Multi-file UI = queue of PUTs.
- Sizes are bytes (format client-side: KB/MB/GB).
- `hasThumb:false` or `/thumb` 404 → render a type-based icon.

---

## Deliverables expected back

**Surface 1 (browser):**
- `index.html` (+ optional `app.js`, `app.css`) — Tailwind via CDN, all states reachable
  (use a state switcher or fake data so every screen is viewable).
- The list of `data-role`/`id` hooks used.

**Surface 2 (native):**
- Mockups for each screen/state above + a short token sheet (colors, type scale, spacing,
  corner radius, icon style) so SwiftUI implementation matches.

**Shared:** one short design-token note (palette, type, spacing) used across both so the
web UI and the app read as the same product.

---

## Out of scope for design v1 (don't spend effort here)
ZIP-download bundles · Camera Roll UI · File Provider / Files-app screens · self-signed-TLS
warnings · LocalSend peer UI · iPad-optimized layout · mDNS discovery UI. (All deferred — SCOPE.)
