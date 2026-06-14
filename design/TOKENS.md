# Filet — Design tokens (shared across browser + iPhone app)

One token set drives both surfaces so the web UI and the SwiftUI app read as one
product. Warm, tactile, "leather wallet"-adjacent; clarity over literalism.

In `index.html` these are CSS custom properties on `:root`. In SwiftUI, mirror them
as a `Color`/`Font` namespace (suggested names in the last column).

---

## Color — Light (primary)

| Token | Hex | Use | SwiftUI |
|---|---|---|---|
| canvas | `#E7DDCD` | app backdrop / showcase canvas | `Color.canvas` |
| paper | `#F6F1E8` | screen background | `Color.paper` |
| surface | `#FFFDF9` | cards, rows, sheets | `Color.surface` |
| tree | `#F0E8DA` | sidebar / grouped background | `Color.tree` |
| ink | `#2B2722` | primary text | `Color.ink` |
| muted | `#8C8275` | secondary text | `Color.muted` |
| faint | `#A99D8A` | tertiary text, meta, captions | `Color.faint` |
| line | `#E3DAC9` | borders, dividers | `Color.line` |
| hair | `#ECE4D4` | hairline row separators | `Color.hair` |
| **leather** | `#8A5A3C` | **primary brand / actions** | `Color.leather` |
| leatherDeep | `#6F4730` | pressed / hover of leather | `Color.leatherDeep` |
| tan | `#C98A5E` | folders (pockets), secondary accent | `Color.tan` |
| tanSoft | `#E7C9A8` | folder inner / soft fills | `Color.tanSoft` |
| stitch | `#CBB088` | dashed "stitching" detail | `Color.stitch` |
| tint | `#F1E6D4` | selected / leather wash | `Color.tint` |
| good | `#5F7F53` | running / success | `Color.good` |
| bad | `#A8432F` | stop / error / destructive | `Color.bad` |
| amber | `#B07A2E` | warning / starting | `Color.amber` |

## Color — Dark (note for SwiftUI dark mode)

| Token | Hex |
|---|---|
| canvas | `#1A1714` |
| surface | `#241F1B` |
| ink | `#EDE5D6` |
| line | `#3A322B` |
| leather (raise lightness on dark) | `#C08A5E` |

Keep leather as the action color; on dark, lift it to `#C08A5E` for contrast.
Success/danger/amber stay the same hues.

---

## Type

- **UI / text:** Hanken Grotesk (neutral grotesk). SwiftUI: register the font, or
  substitute the system font (SF Pro) — metrics are close.
- **Technical:** JetBrains Mono — IPs, ports, PIN, file sizes, dates, code-like values.

| Role | Size / weight | Notes |
|---|---|---|
| Display | 26 / 800, tracking −1.5% | onboarding, doc titles |
| Title | 21 / 800 | screen titles ("Filet", "Photos") |
| Section | 18 / 800 | folder name, modal titles |
| Body | 14–15 / 400–600 | rows, descriptions |
| Caption | 12–13 / 400 | meta, secondary |
| Mono | 11–13 / 700 | `192.168.1.42:8080`, PIN, sizes |

## Spacing & radius

- **Spacing scale:** `4 · 8 · 12 · 16 · 24` (px / pt).
- **Radius:** controls/rows `8–10`, cards `13–16`, sheets/modals `16`, phone-screen
  cards up to `18`. Pills fully rounded.
- **Touch targets:** ≥ 44pt on the native app.

## Iconography (the system, not stock icons)

- **Files = colored extension chips.** A rounded square tinted with the file's
  kind color, the 3-letter extension in JetBrains Mono. Kind → color:
  image `#B07A2E`, video `#B35A3C`, pdf `#A23B2E`, doc/text `#5B6B7A`,
  archive `#8A6A3C`, design `#7D5A86`, disk `#4F7A82` (each on a ~10%-tint background).
- **Folders = pockets.** A rounded "sleeve" shape with a small tab, in `tan`.
- **Brand mark = a stitched wallet.** Leather body, `tanSoft` card peeking out, a
  `leatherDeep` flap with a `stitch` dashed top edge.
- Avoid literal/stock glyphs where a chip or pocket reads better. No emoji.

## Shadow

Soft, warm, low: `0 20px 44px -22px rgba(60,40,20,.45)` for floating cards/sheets;
`0 1px 3px rgba(60,40,20,.16)` for raised toolbar elements.
