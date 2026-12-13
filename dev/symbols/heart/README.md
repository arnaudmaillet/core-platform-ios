# core.heart, .fill

Like, and the likes' glyph (#1128): Phosphor's heart (`@phosphor-icons/core` 2.1.1, MIT, `../PHOSPHOR-LICENSE`).

- `source/heart.svg` and `source/heart-fill.svg` are the package's `assets/regular/heart.svg` and `assets/fill/heart-fill.svg`, unchanged (#2877: every symbolset keeps its drawing beside its preview).
- `previews/` holds `../gen.swift`'s render of each glyph as placed in the template, which DesignSystem's `SymbolSourceTests` compares with the app's.

## Regenerate
From the repository root, with the package's `assets/` folder holding `regular/heart.svg` and `fill/heart-fill.svg` (this folder's `source/` laid out that way, or the unpacked package):
```bash
swift dev/symbols/gen.swift dev/symbols/template-head.svg <assets> \
  Packages/Core/DesignSystem/Sources/DesignSystem/Resources/Symbols.xcassets dev/symbols/heart/previews
```
The output is byte-identical to the set's two symbolsets.
