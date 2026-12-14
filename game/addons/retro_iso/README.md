# RetroIso

Pre-rendered isometric toolkit for Godot 4.3+ with a late-90s look
(Diablo / Fallout / Baldur's Gate era): Blender turntable renderer,
palette-quantising sprite baker, paperdoll actors, ground-projected banded
lighting, palette-LUT post-process, palette cycling and dithered occlusion.

1. Enable the plugin (Project Settings > Plugins).
2. Project > Tools > "RetroIso: Configure Project" for pixel-perfect 2D.
3. Render with `blender/render_iso_sprites.py`, bake with the RetroIso dock
   (or `cli/retro_iso_cli.gd`), then use `IsoActor`, `IsoProp`,
   `RetroLight`, `RetroCycleSprite` and one `RetroScreen` in your scene.

Full documentation (Chinese) and a demo project: see the repository README
and docs/WORKFLOW.md. MIT licensed.
