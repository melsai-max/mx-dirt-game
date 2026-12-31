# MX Dirt

Motocross voor Android, gemaakt met Godot 4.8. Een open freeride-wereld van 2 × 2 km met een MX-baan,
duinen, een canyon, mesa's, een berg met klimweg en een FMX-park, plus stunts met score.

| Wat | Commando |
|---|---|
| Spelen op pc | `godot --path .` (WASD, pijltjes voor gewicht, R = terugzetten, 1–5 = trucs) |
| Alle eisen | `tests/run_all.sh` (weigert te starten als een script niet compileert) |
| Aanraaktest | `godot --headless --fixed-fps 60 --script tests/input_test.gd` |
| Tekenlast per biome | `xvfb-run godot --script tests/metrics.gd` |
| Wereld bakken | `python3 tools/bake_world.py` en daarna `godot --headless --script tools/bake_track.gd` |
| Texturen maken | `python3 tools/make_textures.py` (numpy, Pillow) |
| APK bouwen | `tools/build_apk.sh` geeft `build/mx-dirt.apk` |

## Besturing
- Links schuiven = sturen; rechts GAS en REM; op GAS omhoog/omlaag vegen = gewicht (preload, flips).
- In de lucht: snel op GAS naar rechts vegen = Superman, naar links = Heelclicker, dubbeltikken = No-hander.
  Een truc start alleen als hij nog in de resterende lucht past; een korte sprong krijgt een kortere pose.
  Gamepad: X, Y, LB, RB (Nac-nac), L3 (Can-can). Toetsen 1–5.
- Pauze → **Ga naar**: Baan, FMX-park, Duinen, Canyon, Berg.

## Opbouw
- `tools/bake_world.py`: de wereld als hoogtekaart van 2 m (`data/world.bin`) plus het FMX-park als fijne
  patch van 0,5 m. `tools/bake_track.gd` legt de baan er als tweede fijne patch op (`data/track1.bin`).
- `scripts/track_data.gd`: alle hoogtedata, patches, ondergrond per biome, obstakels, scenery-plaatsing.
- `scripts/bike_sim.gd`: fysica, 120 stappen per seconde, deterministisch; ook trucs en score.
- `scripts/world.gd`: tegels van 128 m in drie detailniveaus; de nabije tegels worden rond de rijder
  opgebouwd binnen een tijdbudget per beeld. Patches worden uit de tegels gesneden.
- `data/*.gdshader`: terrein (zand, gras, baan, rots, sneeuw), lucht, gebladerte, vignet.
- `textures/`: procedureel gemaakt, dus rechtenvrij; VRAM-gecomprimeerd geïmporteerd.

Het menu heeft een stand **Beeld**: Laag (62% resolutie, geen gras, geen gloed), Normaal (80%), Hoog (100%).
`android/test.keystore` is een testsleutel; gebruik voor de Play Store een eigen sleutel buiten de repo.
Zie `docs/GAUNTLET.md` voor de eisen en hun stand.

## Eerlijk over de modellen
Motor en rijder zijn uit vormen opgebouwd met procedurele texturen. Dat is netter dan het was, maar geen
fotorealisme. Daarvoor zijn echte 3D-modellen met animaties nodig (gekocht of gemaakt); de code houdt
motor en rijder bij elkaar in `bike_visual.gd`, zodat die later te vervangen zijn.
