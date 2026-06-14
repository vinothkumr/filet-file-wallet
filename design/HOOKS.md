# Filet — Integration hooks (Surface 1, browser)

`index.html` ships the markup, styling and interaction shell with **fake/stub data**.
Every dynamic node carries a stable `data-role` or `id`. Swap the stub for `fetch()`
against the routes below — all data-fetching lives in the `api.*` object at the bottom
of `index.html` (the only place that talks to the phone server).

Base URL = the page's own origin, `http://<phone-ip>:8080`. All routes except `/` and
`/auth/*` require the session cookie set by `/auth/verify`.

---

## Hooks → what they hold → API

| Hook | Element | Holds / does | API call |
|---|---|---|---|
| `id="pin-form"` | `<form>` on the login screen | 4 PIN inputs (`data-role="pin-input"`); submit pairs the device | `POST /auth/request` then `POST /auth/verify {pin}` |
| `data-role="pin-input"` | wrapper around the 4 `.pin-box` inputs | the typed PIN; concatenate `.value`s | — |
| `data-role="folder-tree"` | left pane `<aside>` body | nested folder tree; rows rendered by `renderTree()` | `GET /api/list?path=` per expanded node |
| `data-role="breadcrumb-current"` | toolbar breadcrumb leaf | current folder name | reflects `?path` |
| `data-role="folder-title"` / `data-role="folder-count"` | content header | folder name + "N folders · M files" | from `/api/list` payload |
| `data-role="file-list"` | right pane scroll area | folders + files of the current path; `renderContent()` paints loading / empty / list / grid | `GET /api/list?path=<path>` |
| `data-role="view-toggle"` (`data-view="list\|grid"`) | toolbar segmented control | switches list/grid (client-only) | — |
| `data-role="select-toggle"` | "Select" button | enters multi-select mode | — |
| `data-role="download-selected"` | "Download N" button | fires **N** separate downloads (no ZIP in v1) | `GET /files/<path>` × N |
| `a[title="Download"]` (per row) | row download affordance | single file download | `GET /files/<path>` (Range supported) |
| `data-role="new-folder-button"` | toolbar "New folder" | opens mkdir modal | — |
| `data-role="mkdir-input"` | input in mkdir modal | new folder name; "Create folder" submits | `POST /api/mkdir {path}` |
| `data-role="upload-button"` | toolbar "Upload" | opens the file picker (`#filePicker`) | triggers uploads (below) |
| `data-role="dropzone"` | overlay on the content pane | drag-and-drop target; drop = upload to current folder | triggers uploads (below) |
| `data-role="upload-progress"` | bottom-right dock | per-file queue with %, size, speed, cancel; `showDock()` | one `PUT /upload` per file |
| `data-role="storage-text"` | tree footer | "12.4 / 64 GB" | from server status (optional) |

---

## Thumbnails

Image/video/pdf rows show a thumbnail; everything else shows the type chip.
Build the URL with `api.thumbUrl(path)` → `GET /thumb/<path>`. On `404` (or
`hasThumb:false` in the listing) fall back to the colored extension chip (the
`kindOf()` → `KINDS` map already does this). Lazy-load these.

---

## Upload — raw PUT per file (NOT multipart)

`api.upload(file, destPath, onProgress)` in `index.html` is the reference impl:

```js
PUT /upload?path=<dest>&name=<file.name>
// body = the raw File bytes (xhr.send(file)), no FormData
xhr.upload.onprogress → drives the dock bars
```

Multi-file = N independent PUTs queued in the dock. A 4 GB upload reads clearly
(MB/GB, %, speed). Wire `#filePicker` `change` and the `dropzone` `drop` events to
enqueue real PUTs (both already call `showDock()` with stub data today).

---

## States reachable for QA

Use the dev switcher (bottom-left) or the URL hash:

`#login` · `#login-wait` · `#login-error` · `#session` · `#files` · `#grid` ·
`#empty` · `#loading` · `#dragdrop` · `#uploading` · `#upload-done` · `#select` ·
`#mkdir` · `#offline`

The dev switcher is the `#devbar` element — delete that one block for production.
