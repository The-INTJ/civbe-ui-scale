# civbe-ui-scale

Scaling **Sid Meier's Civilization: Beyond Earth**'s UI for 4K, and putting it back for 1080p.

Beyond Earth has no UI scaling option and no engine-level scale lever. Its interface is
authored in literal pixels against a ~1080p canvas, so on a 3840×2160 display the entire
UI — panels, buttons, and especially text — renders at roughly half its intended physical
size. This repo rewrites the authored geometry, reversibly.

This README is deliberately a **lab notebook**, not just usage docs. The point is that the
next person (or the next Claude session) doesn't have to re-derive any of it.

---

## Quick usage

```powershell
cd E:\Coding\civbe-ui-scale
```

Going to 4K:

```powershell
.\Set-CivBEDisplay.ps1 -Display 4k
```

Coming home to the 1080p panel:

```powershell
.\Set-CivBEDisplay.ps1 -Display 1080p
```

`1080p` restores the stock files byte-for-byte from the pristine backup. `4k` re-applies the
2× sweep. Both are idempotent and can be run any number of times in any order. **Close the
game first** — the UI is parsed once at startup.

Finer control:

```powershell
.\CivBE-UIScale.ps1 -Scale 1.75            # gentler full sweep
.\CivBE-UIScale.ps1 -Mode Fonts -Scale 1.5 # fonts only, leave geometry stock
.\CivBE-UIScale.ps1 -Restore               # back to stock
```

---

## Paths (this machine)

| What | Where |
|---|---|
| Game install | `C:\Program Files (x86)\Steam\steamapps\common\Sid Meier's Civilization Beyond Earth` |
| Steam AppID | `65980` |
| UI tree | `<game>\Assets\UI` — 535 files, ~80 MB, 178 XML + 219 Lua |
| Global stylesheet | `<game>\Assets\UI\Styles.xml` (2050 lines) |
| Font definitions | `Styles.xml` lines **1844–1859** |
| Bundled fonts | `<game>\assets\UI\LanguageSpecific\en_US\{n023014t,p0_bgt45}.ttf` |
| User config | `C:\Users\dreww\OneDrive\Documents\My Games\Sid Meier's Civilization Beyond Earth` |
| Resolution setting | `GraphicsSettings.ini` → `[ScreenSettings] WindowResX / WindowResY` |
| Pristine backup | `./backup-ui-pristine/` (gitignored — Firaxis assets, never commit) |

Note `Documents` is OneDrive-redirected on this machine, so `%USERPROFILE%\Documents\My Games`
does **not** exist; the real path is under `OneDrive\`.

Writing to the game folder does **not** require elevation here (verified).

---

## How Beyond Earth's UI actually works

### Fonts are indirected through named styles

Nearly every control references a style name rather than a size:

```xml
<Label Style="FontNormal18" ... />
```

Those names resolve in `Styles.xml`. Note the consistent −2 offset between the *name* and the
actual size — `FontNormal18` is really 16px:

```xml
<FontNormal14 Font="n023014t.ttf" FontSize="12"/>
<FontNormal18 Font="n023014t.ttf" FontSize="16"/>
<FontNormal36 Font="n023014t.ttf" FontSize="36"/>   <!-- the one 1:1 mapping -->
<FontTitle    Font="p0_bgt45.ttf" FontSize="18"/>
```

Full stock table (used by the scripts):

| Style | px | | Style | px |
|---|---|---|---|---|
| FontNormal14 | 12 | | FontNormal24 | 22 |
| FontNormal15 | 13 | | FontNormal25 | 23 |
| FontNormal16 | 14 | | FontNormal26 | 24 |
| FontNormal17 | 15 | | FontNormal28 | 26 |
| FontNormal18 | 16 | | FontNormal36 | 36 |
| FontNormal20 | 18 | | FontTitle | 18 |
| FontNormal22 | 20 | | | |

### There is a supported per-language stylesheet override

**This is the key discovery.** Don't edit `Styles.xml` — you don't have to.

Firaxis ships `Assets\UI\LanguageSpecific\zh_Hans_CN\LanguageSpecificStyles.xml`, which
redefines *only* the font block and is merged **over** `Styles.xml`. String-scanning the
executable confirms this is a generic mechanism with an explicit en_US slot:

```
CivilizationBE_DX11.exe:
  utf-16 : "LanguageSpecificStyles.xml"
  ascii  : "Assets\UI\LanguageSpecific\%s"
  ascii  : "Assets\UI\LanguageSpecific\en_US"      <-- hardcoded en_US path
  ascii  : "Assets/UI/Styles.xml"
```

So creating `Assets\UI\LanguageSpecific\en_US\LanguageSpecificStyles.xml` overrides font
sizes while touching **nothing Firaxis shipped**. Deleting that one file fully reverts fonts.
A partial override is fine — it merges, it does not replace.

Language is selected in `config.ini` → `[User Settings] Language = en_US`.

### There is no UI scale lever

Scanned the exe for `UIScale`, `ScaleUI`, `ScreenScale`, `DPIScale`, `SetUIScale`. The only
hit is `ForgeUI_UIManager::GetScreenSizeVal` — a *query*, not a scale. Rewriting geometry is
the only route. (The UI framework is "ForgeUI".)

---

## Measurements that informed the design

Gathered before changing anything:

- **959** text-bearing sized controls. Height distribution: p5 = 24px, p10 = 27px,
  p25 = 32px, **median 35px**. Dominant bucket 30–35px (343 controls).
- Most body text is `FontNormal18` = 16px. In a 32–35px row, 16px has room to roughly
  double. **This is why fonts-only caps out around 1.5×** — at 2× a 32px glyph is flush with
  a 32px container and clips.
- Largest common panel is **1024×700**; there are **no** 1920×1080 fingerprints. Panels are
  anchored dialogs, not full-screen hardcodes — so a uniform 2× does not produce
  3840-wide panels. This is what makes the full sweep safe.
- **14,473** geometry attributes across the XML; the sweep touches 9,670 of them.

---

## What gets scaled, and what must not

The single most important correctness question. Screen-space values scale; **texture-space
values describe the source `.dds` and must not.**

### Scaled (screen space)

`Size` `Offset` `Padding` `WrapWidth` `LeadingOffset` `FontSize` `TextOffset` `TruncateWidth`
`StackPadding` `SpaceForScroll` `ScrollThreshold` `Length` `StepSize` `ButtonSize` `CheckSize`
`EndOffset` `Gutter` `SizePadding` `AutoSizePadding` `ReduceWidth`

- `Length` is the **ScrollBar** length — confirmed screen geometry:
  `<ScrollBar Style="VertSlider" Length="620" />`

### Never scaled (texture space)

| Attribute | Why |
|---|---|
| `TextureOffset` | sprite-atlas coordinate |
| `StateOffsetIncrement` | button hover/press states live N px apart **in the texture** — e.g. `DLCButton.dds` uses `StateOffsetIncrement="0,64"` with `SliceTextureSize="64,64"` |
| `SliceCorner`, `SliceSize`, `SliceTextureSize`, `SliceStart` | 9-slice source rects |
| `*TexStart` family (`CTexStart`, `LCTexStart`, `ULTexStart`, …) | texture source coords |
| cap-size family (`CSize`, `LSize`, `LCSize`, `URSize`, …) | paired with the `*TexStart` values; describe the texture, not the screen |

### Also deliberately untouched

- `Style` — contains digits (`FontNormal18`) and would be corrupted by a naive numeric sweep.
- `Speed`, `Pause`, `AlphaStart`, `AlphaEnd`, `Start`, `End`, `FrameCount` — animation.
- `MaxLength`, `Columns`, `WheelSteps` — counts, not pixels.
- `Width` — only `<Line>` stroke thickness, and only on the test screen.
- **`Assets\UI\FontIcons\FontIcons.xml` — skipped wholesale.** Its `Size` attribute is
  simultaneously the atlas source rect *and* the draw size:
  ```xml
  <Icon Name="CULTURE" Start="0,0" Size="22,22" Advance="22" Baseline="0,4" />
  ```
  Doubling `Size` would sample neighbouring icons out of `FontIcons.dds`.

---

## The regexes

### XML attribute match

Attribute names are alternated and guarded by a negative lookbehind:

```
(?<![\w-])(Size|Offset|Padding|WrapWidth|...)="([^"]*)"
```

**The lookbehind is load-bearing.** Without it, `Offset` matches inside `TextureOffset` and
`StateOffsetIncrement`, which silently corrupts every sprite atlas in the game.

### Value rewriting

Values are not plain integers. Observed formats, by frequency:

```
11016  N,N            216  Parent,Parent      47  parent-N,N
 1241  N               93  -N                 39  Parent-N,Parent-N
  533  N,-N            83  Full,Full          29  N,Parent
  469  N.N             77  parent,N           21  Full,N
  335  -N,N           133  -N,-N              15  N, N
```

So the rewrite scales **each numeric token** and leaves keywords (`parent`, `Parent`, `Full`)
alone:

```
-?\d+(?:\.\d+)?
```

This handles the relative forms correctly by construction: `parent-40,505` → `parent-80,1010`
(the `-40` is captured including its sign, so "parent minus 40" becomes "parent minus 80").

`N.N` (469 occurrences) is mostly a shipped typo for `N,N` — e.g. `Size="32.64"` clearly means
`32,64`. It's scaled as a decimal, which lands in the same place either way.

### Lua layout calls

```
(?<!\w)(SetSizeVal|SetOffsetVal)\s*\(\s*(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)\s*\)
(?<!\w)(SetSizeX|SetSizeY|SetOffsetX|SetOffsetY|SetWrapWidth)\s*\(\s*(-?\d+(?:\.\d+)?)\s*\)
```

> ### ⚠️ Gotcha that cost a debugging round
>
> The lookbehind must be `(?<!\w)` and **not** `(?<![\w:.])`. Lua method calls are written
> `Controls.Foo:SetSizeVal(10, 20)` — the character immediately before the method name is `:`
> or `.`. Excluding those matches **nothing**: the first run reported
> `lua 0 files, 0 layout calls scaled`. With `(?<!\w)` it correctly finds 57.

`SetTextureOffsetVal` is excluded by construction — the substring `SetOffsetVal` does not
occur inside `SetTextureOffsetVal` (it reads `Set` + `TextureOffsetVal`). Verified unchanged
after the sweep. `SetPercent` is excluded too: its args are 0..1 fractions.

---

## Results of the 2× sweep

```
xml     170 files,   9670 values scaled
lua      16 files,     57 layout calls scaled
fonts  LanguageSpecificStyles.xml written (en_US override)
```

### Validation performed

- **XML well-formedness** across the whole tree, with the pristine backup as a control:
  4 parse failures before, 4 after — i.e. **zero new failures**. (Four files ship malformed;
  that's stock behaviour, not something the sweep introduced.)
- Spot-checked that `StateOffsetIncrement="0,64"`, `SliceCorner="10,30"`,
  `SliceTextureSize="64,64"` and `FontIcons.xml`'s `Size="22,22"` are all unchanged.
- Spot-checked that `Style="FontNormal18"` was not renumbered.

### Not yet validated

**In-game rendering has not been visually confirmed.** The checks above prove the files are
structurally intact and semantically plausible, not that every screen lays out correctly.

---

## Known limitations

1. **89 Lua call sites with computed arguments are skipped.** The regex deliberately matches
   only pure-literal arguments, because blanket-scaling numbers inside expressions is wrong:

   ```lua
   Controls.SelectedCategoryTab:SetOffsetVal(49 * (m_selectedCategory - 1), 0)
   ```

   Here `49` *should* scale but the `1` must **not**. Similar shapes:
   `SetSizeY(screenSizeY - 149)`, `SetWrapWidth(screenWidth - (DIALOG_BUFFER_IN_PIXELS * 3))`.

   A plausible future heuristic: inside layout-setter expressions, scale only literals ≥ 8
   (pixel magnitudes) and leave small literals (indices, multipliers) alone. Named pixel
   constants like `DIALOG_BUFFER_IN_PIXELS` would need scaling at their definition instead.
   Most affected screen: **Civilopedia** (category tabs, panel heights).

2. **Inline text icons stay 22px.** The energy/science/culture glyphs that appear *inside*
   sentences come from `FontIcons.dds` and can't scale without regenerating the atlas at 2×
   and doubling every `Start`/`Size`/`Advance`/`Baseline`. They will look small next to 2× text.

3. **9-slice borders keep their authored corner thickness**, so panel frames read
   proportionally thinner against the larger panels.

4. **Background textures are upscaled by the engine** and will be correspondingly softer.
   Unavoidable without higher-resolution source art.

---

## Design notes on the scripts

- **Pristine backup, taken once.** `backup-ui-pristine/` is a byte-for-byte copy of
  `Assets\UI` from before any modification. It is created on first run and never overwritten.
- **Every sweep re-derives from pristine**, never from already-patched output. So re-running
  at a different scale composes from stock rather than compounding (running 1.5× then 2×
  gives 2×, not 3×).
- **Restore is a copy-back plus deleting the added override file** — no reverse-transform, so
  it cannot drift.
- Files are written **UTF-8 without BOM**, matching the shipped encoding.
- The script refuses to run while `CivilizationBE_DX11` / `CivilizationBE_Mantle` is running.

### Why the backup is gitignored

`backup-ui-pristine/` is ~80 MB of Firaxis-owned game assets. It stays local. This repo
contains only original scripts and notes.

---

## Steam caveat

"Verify integrity of game files" will revert the patched files (and may remove the added
`LanguageSpecificStyles.xml`). Just re-run `Set-CivBEDisplay.ps1 -Display 4k` afterwards.
Beyond Earth is EOL and no longer patched, so this should otherwise stay stable.

If the pristine backup is ever lost, Steam's verify **is** the recovery path — it restores
stock files. The added override file must be deleted by hand.
