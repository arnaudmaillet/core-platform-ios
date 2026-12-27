# Animated icons (#3179)

`Packages/Core/DesignSystem/Sources/DesignSystem/Resources/IconMotions/*.json`: the owner's animations, at the app's line weight, as DesignSystem draws them (`Components/AnimatedIcon/`). One file per icon, only for the icons the app animates.

The owner's library (`icones-famille`) draws a 5-unit line, the app 3.4 to 4.5 of the same units. So the motions are not scaled: the owner's own generators run again on the app's outlines.

1. **The app's outlines on the owner's 64 grid.** Every recipe of `dev/symbols` writes them with `GRID=<folder>`; the symbols it writes beside them stay the shipped ones, byte for byte.
2. **`source/regenerate.py <grid> <copy of icones-famille>`** puts those outlines in the copy's SVGs, then runs the owner's `animer.py`, `etats.py`, `passages.py` and the modules that draw the plain motions. Work on a copy: the folder is written to.
3. **`source/bake.py <copy> <grid> <IconMotions>`** samples each Lottie file at its own 60 images a second into polygons and where each stands at each image; a piece whose points move by themselves has its points at each image.

A profile's tab (`posts`, `liked`, `saved`, `reposts`, `tagged`, `activity`, `channels`) has two motions, `tap` for the fill and `tapOutline` for the outline: the selector fades one into the other, so both move alike.

A line the owner's file takes off a shape (the camera's arrows) is baked as one of the layer's `cuts`: DesignSystem draws it clear, at its width.

## Regenerate

From `dev/symbols`, `T` being an empty folder and `L` a copy of `icones-famille` (its SVGs and `sources/`):

```sh
export GRID=$T/grid; R=$PWD/owner-trace/run.sh; H=$PWD/template-head.svg; D=$PWD; mkdir -p $T/xc $T/previews; cp -R $D $T/symbols
$R family/source/gen-family.swift $H $T/xc $T/symbols core.heart core.star core.bell core.location \
  core.comment.open core.settings core.posts core.repost core.tag core.activity core.megaphone \
  core.bookmark core.qrcode core.link core.camera.flip
(cd comment/source && $R gen-comment.swift $H $T/xc $T/previews)
(cd tabs/home/source && $R gen-home.swift $H $T/xc $T/previews corner)
(cd tabs/message/source && NAME=core.tab.message $R gen-message.swift $H $T/xc $T/previews set)
python3 -B animated/source/regenerate.py $GRID $L
python3 -B animated/source/bake.py $L $GRID ../../Packages/Core/DesignSystem/Sources/DesignSystem/Resources/IconMotions
```

`AnimatedIconFitTests` holds the first and the last image on the symbol, at every size a site draws; with `TEST_RUNNER_BOARD_DIR=<dir>` it writes them overlaid.

⚠️ `message-trait-pli` is the FILLED bubble and `message-trait-pli-contour` its outline: the reverse of every other pair.
