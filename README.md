# MX Dirt

Motocrossspel voor Android, gemaakt met Godot 4.8. Fase 1 (app op de telefoon) en fase 2 (rijgevoel).

| Wat | Commando |
|---|---|
| Spelen op pc | `godot --path .` (WASD, pijltjes voor gewicht, R = terugzetten) |
| Fysica-eisen | `tests/run_all.sh` |
| Aanraaktest | `godot --headless --fixed-fps 60 --script tests/input_test.gd` |
| Baan opnieuw maken | `godot --headless --script tools/bake_track.gd` |
| Texturen opnieuw maken | `python3 tools/make_textures.py` (numpy, Pillow) |
| Tekenlast meten | `xvfb-run godot --script tests/metrics.gd` |
| APK bouwen | `tools/build_apk.sh` geeft `build/mx-dirt.apk` |

## Opbouw
- `scripts/bike_sim.gd`: alle fysica en afstelling, 120 stappen per seconde, zonder engine-physics.
- `scripts/track_data.gd`: hoogtekaart van de baan. Fysica en beeld lezen dezelfde data.
- `scripts/autopilot.gd`: testrijder, basis voor de AI in fase 3.
- `scripts/world.gd`, `bike_visual.gd`, `controls.gd`, `hud.gd`, `main.gd`: beeld, besturing, menu.
- `data/*.gdshader`: terrein (splat, sporen, normal maps), lucht (zon, wolken), gebladerte (wind), vignet.
- `textures/`: alle texturen zijn procedureel gemaakt, dus rechtenvrij. Ze worden VRAM-gecomprimeerd geïmporteerd.

Het menu heeft een stand **Beeld**: Laag (62% resolutie, geen gras, geen gloed), Normaal (80%), Hoog (100%).

`android/test.keystore` is alleen een testsleutel, zodat updates over elkaar installeren. Gebruik voor de
Play Store een eigen sleutel die niet in de repo staat. Overstappen vraagt eenmalig opnieuw installeren.
Zie `docs/GAUNTLET.md` voor de eisen en hun stand.
