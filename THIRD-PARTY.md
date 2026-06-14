# Third-party software & assets

Filet bundles or depends on the following. Each is the property of its respective
authors and is used under the license noted.

## Swift package dependency
- **FlyingFox** — embedded HTTP server (the production `HttpServing` adapter).
  https://github.com/swhitty/FlyingFox · MIT License.
  Resolved via Swift Package Manager (see `app/project.yml`); not vendored into the repo.

## Vendored web assets (served by the phone at `/vendor/*`, so the browser UI works offline)
- **Tailwind CSS** (Play CDN runtime, `app/Web/vendor/tailwind.js`) — https://tailwindcss.com · MIT License.
- **Hanken Grotesk** (`app/Web/vendor/*.woff2`, latin subset) — by Alfredo Marco Pradil ·
  SIL Open Font License 1.1.
- **JetBrains Mono** (`app/Web/vendor/*.woff2`, latin subset) — by JetBrains ·
  SIL Open Font License 1.1.

The SIL Open Font License permits bundling and redistribution of the font files with the
software. Full license text: https://openfontlicense.org

## Notes
- All other code, the design system (`design/`), and the app icon are original to this
  project and covered by the repository's MIT `LICENSE`.
