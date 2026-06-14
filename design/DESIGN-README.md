# Filet — design handoff

Warm, tactile "wallet for your files" — one token system across two surfaces.

## Contents

```
index.html            Surface 1 — browser file manager (Tailwind CDN, vanilla JS,
                      no build). Every state reachable via the dev switcher
                      (bottom-left) or URL hash. Stub data; api.* = fetch points.
native-mockups.html   Surface 2 — iPhone app (SwiftUI spec). Live page; renders all
                      8 screens. Open window.solo('<id>') to isolate one.
native/01..08-ios.png Exported PNG per native screen/state.
HOOKS.md              data-role / id hooks → what they hold → API route.
TOKENS.md             Shared palette (light + dark), type, spacing, radius, icons.
```

## Native screens (PNGs)

01 stopped · 02 starting · 03 running (URL+QR+PIN+keep-awake+Stop) ·
04 approve-a-device · 05 no-network · 06 file browser · 07 select & share ·
08 empty. Each control screen leads with **Browse files**, then server status,
then the start/stop action.

## API conformance (matches the brief's contract)

- `GET /api/list?path=` → `{ path, folders:[{name}], files:[{name,size,mtime,type,hasThumb}] }`.
  Stub `LISTING` uses exactly this shape; sizes are **bytes**, formatted client-side
  (`fmtSize` → KB/MB/GB).
- `GET /files/<path>` → download (one per file; multi-select fires N of these, no ZIP).
- `GET /thumb/<path>` → thumbnail, **404 falls back** to the extension chip.
- `POST /auth/request` → `{pending:true}`; `POST /auth/verify {pin}` → 200 + cookie / 401 / 403.
- `POST /api/mkdir {path}` → 200.
- `PUT /upload?path=&name=` → **raw file body (not multipart)**, one PUT per file,
  XHR `upload.onprogress` drives the dock. See `api.upload()` in `index.html`.

## Notes for build

- Remove the `#devbar` block from `index.html` for production.
- Tailwind is the Play CDN (`cdn.tailwindcss.com`) — no config file, no npm, no PWA.
- Fonts: Hanken Grotesk + JetBrains Mono via Google Fonts CDN.
- `native-mockups.html` is a spec, not shipping code — translate to SwiftUI per TOKENS.md.
