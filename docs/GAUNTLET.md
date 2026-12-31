# Gauntlet: stand na fase 2

Gebouwd en daarna gekeurd door een aparte criticus met een verse blik. Meten met `tests/run_all.sh` en
`tests/input_test.gd`; elke regel drukt het gemeten getal af.

| Eis | Stand |
|---|---|
| Fysica herhaalbaar, niet door de grond | groen |
| Testrijder rijdt ronden, ook slordig en met een zakkende duim | groen |
| Alle grote sprongen, elk preload-moment | groen, 48 combinaties |
| Touch: twee duimen, rem wint van gas, pauze, terugknop | groen |
| APK onder 200 MB | groen, 28 MB |
| 60 fps, laadtijd, warmte, 30 minuten zonder crash | **niet gemeten, telefoon nodig** |
| Rijgevoel minstens een 7 | **oordeel van de eigenaar** |

## Keuring 1: acht bevindingen
Opgelost: hulp viel weg bij een zakkende duim; goed getimede preload gaf een val op de tweede sprong; rem
werkte niet naast een liggende gasvinger; ronde verviel zonder melding bij wijd rijden; sturen in de lucht
gaf altijd een val; te milde tests; bomen en blokken zonder botsing; geen pauze bij focusverlies.
De criticus heeft de reparaties niet opnieuw gekeurd; ze zijn gedekt door tests.

## Mutaties
Elke garantie is uitgezet om te zien of een test rood wordt: preload, valregels, loop-hulp, grondblokkering,
rondecontrole, demping, veer, grip, afsnijden, straf na val, hulp in de lucht, gewicht, opslaan. Alle gevangen.

## Open
- Preload geeft hoogte, maar nauwelijks een snellere ronde (gemeten door de criticus voor de reparaties).
- Zachte blokken remmen, maar bewegen niet als je ze raakt.
