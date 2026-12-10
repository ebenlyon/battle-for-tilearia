# Battle for Tilearia

Godot 4.7 two-player voxel strategy prototype. Owner: Neeko.

- `game/` game project. Scripts in `game/scripts/`. Tuning values in `game/data/config.json`.
- `launcher/` auto-updating Windows launcher (Godot). Bump `launcher/version.txt` when the launcher changes, so installed launchers update themselves.
- `docs/` GitHub Pages site (served from main /docs).
- Releasing: update `game/release_notes.txt` and bump `game/version.txt`, then push to main. The workflow builds Windows exports and publishes a release with `latest.json`, which the launcher reads.
- Headless smoke test: `godot --headless --fixed-fps 30 --path game -- --solo-test`
- Game rules follow Neeko's rulebook v0.1 (Critters of Calamity adaptation). Don't invent new faction abilities or units beyond it without Neeko's go-ahead.
- Smoke tests: `--solo-test` (both factions' rules), and `--host-test` + `--join-test` in two processes for networking.
