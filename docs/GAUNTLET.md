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

## Beeldpas (fotorealistischer)
PBR-terrein met normal maps en sporen langs de baan, luchtshader met zon en wolken, zachte schaduwen,
dennen van takkaarten, gras met wind, glans en clearcoat op de motor, roost en stof, vignet.
Gemeten vanaf de rijcamera (`tests/metrics.gd`), ergste beeld in 20 s per stand:

| Stand | Tekenopdrachten | Driehoeken | Resolutie |
|---|---|---|---|
| Laag | 384 | 288k | 62% |
| Normaal | 396 | 274k | 80% |
| Hoog | 384 | 247k | 100% |

Voor de LOD- en boomblokken was dit 655k in elke stand. Wereld bouwen: 271 ms op de bouwmachine.
Fps op de telefoon blijft onbekend tot er iemand rijdt; daarom staat de stand in het menu.

## Open wereld en stunts (versie 0.4)
| Eis | Stand |
|---|---|
| Patchranden naadloos (fijn vs grof) | groen, 0,000 m |
| Vrij vallen zet je upright terug binnen 60 m, terug op de baan geeft geen gratis ronde | groen |
| Klimweg tot de top zonder vallen (testrijder) | groen, 421 m in 95 s, steilste 26° |
| Alle 5 FMX-schansen recht aangereden: lucht en heelhuids | groen, 1,8–2,3 s |
| Canyon 770 m zonder vallen | groen |
| Duinen: springen, niet vallen; wereldrand niet te beklimmen | groen, 4 sprongen |
| Willekeurige invoer op 6 plekken, 40 s: niet door de grond | groen |
| Trucs: niet op de grond, compleet scoort, te laat is een val, combo x1,25, flip telt | groen |
| Tekenlast (Normaal, per biome) | 490–530 tekenopdrachten, 390–540k driehoeken, tegelbouw ≤ 7 ms per beeld |
| Laden | 0,6 s op de bouwmachine (521 tegels, 1660 bomen, 2600 rotsen, 7000 struiken) |

De tekenlast ligt hoger dan op de kale baan (versie 0.3: 250k). Op de telefoon onbekend; de stand Beeld
en de tegelafstanden (`World.NEAR_DIST`, `MID_DIST`) zijn de knoppen om aan te draaien.

## Keuring 2: acht bevindingen (versie 0.4.1)
Opgelost: gewone duimbewegingen op GAS startten trucs (nu snelheid over 160 ms speltijd, alleen de
gasduim, na een instelperiode; no-hander is een dubbeltik); een truc die niet meer paste in de lucht
werd gestart en eindigde in een val (nu geschat op de vlucht, korter of geweigerd); vrije respawn kon
op een klif of in een rots terugzetten (nu zoekt hij vlakke grond binnen 40 m en kijkt bergaf);
LOD-wissel liet een gat van een tegel (gelijke AABB per voetafdruk); streaming-piek 9–13 ms (nu
≤ 3,2 ms: mesh in het volgende beeld, uitsnedes vooraf berekend); whips waren gratis punten (nu alleen
als de rijder zelf rechttrekt); teleport hield een truc vast en Baan wiste de score; vijf mutaties
overleefden de suite (nu eisen voor steile grip, klif-respawn, te korte truc, late landing, whips,
dubbeltik en tegelopruiming).

## 750 en megaschans (versie 0.5)
| Eis | Stand |
|---|---|
| 750: 0–100 in 1,7–4,5 s, top 143–157 km/u, geen looping, remweg < 110 m | groen: 2,2 s, 153 km/u (6000 N, versie 0.5.1) |
| 750 rijdt 2 ronden op de baan zonder vallen (testrijder) | groen, 53,8 s per ronde |
| Megaschans met de 750: > 2,3 s lucht, top > 25 m, landt | groen: 4,1 s, 33 m (0.5.1) |
| Megaschans met kortere aanloop (80 km/u) en met de 250 landt | groen, 250: 2,2 s |
| Luchthulp richt de neus op de helling waar de vlucht eindigt (vooruitkijkend) | ingebouwd 0.5.1; alle 48 baansprongen groen |
| Vering begrensd op 6 g; alle bestaande veer- en landingseisen | groen |

Geleerd (0.5.1): een landing die de stijgende vlucht volgt is een oprit; alleen de dalende tak telt, met een
vlak dek ervoor voor korte vluchten. De vertreksnelheid verschuift bij elke vormwijziging van de schans,
dus de landing is aan de gemeten baan gekoppeld en sluit langzaam, zodat ±10 m niets uitmaakt.

Geleerd: de motor verlaat een steile schans onder ~46°, wat de hoek ook is, omdat hij de kromming niet
volgt. Eén landing past bij één snelheid; daarom is de megaschans op de 750 met vaste aanloop gebouwd,
met een heuvel achter het plateau tegen een te snelle aanloop. Luchttijd gemeten, niet berekend.

## Open
- Preload geeft hoogte, maar nauwelijks een snellere ronde (gemeten door de criticus voor de reparaties).
- Zachte blokken remmen, maar bewegen niet als je ze raakt.
