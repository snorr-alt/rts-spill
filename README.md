# Riket

Sanntidsstrategi i Age of Empires-stil for Android, laget i Godot 4.3 (2D, ovenfra). Arbeidstittel.

## Installere på telefonen
1. Åpne **Releases** i dette repoet på telefonen og last ned nyeste `riket-….apk`.
2. Åpne fila og tillat installering fra denne kilden hvis Android spør.

Hver gang det pushes til `main`, bygger GitHub Actions en ny APK automatisk. Byggingen stopper hvis testen i `tests/smoke.gd` feiler.

## Spillet (versjon 0.6)
Du (blå) mot datamaskinen (rød) på et kart på 96 × 64 ruter. Kartet er speilet gjennom midten, så begge får like gode startplasser. Du vinner når fienden har mistet rådhuset og alle enhetene sine.

**Start:** rådhus, 3 arbeidere, 200 tre, 200 mat, 100 gull, 200 stein. Folketall 5.

**Ressurser:** tre (skog), mat (bærbusker og gårder), gull og stein (gruver). Ved hver base er det skog, bær, gull og stein, og mer lenger ute. Arbeiderne bærer 10 om gangen til nærmeste leveringsplass. Bytter de type, mister de lasten.

**Fog of war** (kan slås av i startmenyen): Kartet er svart der du aldri har vært. Der du har vært, ser du terreng og bygninger, men ikke soldater. Bare det enhetene og bygningene dine ser akkurat nå, er helt klart. Minikartet følger samme tåke. Fienden spiller med samme regler: den vet bare det den har sett, og leter etter deg på motsatt side av kartet til den finner deg.

**Tidsaldre:** Du starter i **mørketid**. **Føydaltid** forskes i rådhuset (500 mat, 60 s) og krever to ulike av sagbruk, gruveleir, mølle og brakker. **Borgtid** (800 mat, 200 gull, 80 s) krever to ulike av skytebane, stall og smie. En bygning kan ikke trene mens den forsker.

**Bygninger** (arbeiderne bygger, flere arbeidere bygger raskere). Byggemenyen har to sider: økonomi og militært.
| Bygning | Pris | Liv | Byggetid | Krav | Gir |
|---|---|---|---|---|---|
| Rådhus | – | 2400 | – | – | +5 folk, arbeidere, føydaltid, leveringsplass for alt |
| Hus | 25 tre | 550 | 15 s | – | +5 folk |
| Sagbruk | 100 tre | 600 | 20 s | – | leveringsplass for tre |
| Gruveleir | 100 tre | 600 | 20 s | – | leveringsplass for gull og stein |
| Mølle | 100 tre | 600 | 20 s | – | leveringsplass for mat |
| Gård | 60 tre | 300 | 10 s | mølle | 250 mat, én bonde; kan gås over. Når den er tom, må den sås på nytt (15 s) før den gir mat igjen |
| Brakker | 175 tre | 1200 | 35 s | – | sverdmann, spydmann |
| Skytebane | 175 tre | 1200 | 35 s | føydaltid, brakker | bueskytter |
| Stall | 175 tre | 1200 | 35 s | føydaltid, brakker | speider, ridder |
| Smie | 150 tre | 1200 | 35 s | føydaltid | oppgraderinger for angrep og rustning |
| Tårn | 25 tre, 125 stein | 700 | 40 s | føydaltid | skyter fiender innen 7 ruter, tar 20 % mindre skade |
| Borg | 650 stein | 4800 | 120 s | borgtid | +20 folk, skyter 3 piler innen 8 ruter, tar halv skade |
| Verksted | 200 tre | 1200 | 40 s | borgtid | rambukk |
| Palisade | 2 tre per rute | 250 | 5 s | – | mur av tre |
| Steinmur | 5 stein per rute | 1800 | 8 s | føydaltid | sterk mur, tar 40 % mindre skade |
| Port | 25 tre | 1200 | 15 s | – | dine egne går gjennom, fienden stenges ute; kan låses |

**Enheter:**
| Enhet | Pris | Liv | Angrep | Rustning (nærkamp/pil) | Fart | Spesielt |
|---|---|---|---|---|---|---|
| Arbeider | 50 mat | 25 | 3 | 0/0 | 80 | samler, bygger |
| Sverdmann | 60 mat, 20 gull | 45 | 6 | 1/1 | 72 | dobbel skade mot bygninger |
| Spydmann (føydal) | 35 mat, 25 tre | 45 | 3 | 0/0 | 74 | +12 mot ryttere |
| Bueskytter (føydal) | 25 tre, 45 gull | 30 | 4, rekkevidde 4,5 | 0/0 | 80 | +2 mot fotfolk |
| Speider (føydal) | 80 mat | 45 | 4 | 0/2 | 125 | ser 10 ruter, +3 mot bueskyttere |
| Ridder (føydal) | 60 mat, 75 gull | 100 | 10 | 2/2 | 105 | +4 mot bueskyttere |
| Rambukk (borg) | 160 tre, 75 gull | 175 | 44 mot bygninger | 0/25 | 45 | angriper bare bygninger og mur, tåler piler |

Borgtid gjør om enhetene (også de du har) når du forsker oppgraderingen: sverdmann → **langsverdmann** (60 liv, 9 angrep), bueskytter → **armbrøstskytter** (35 liv, 5 angrep, rekkevidde 5), ridder → **tung ridder** (120 liv, 12 angrep).

**Forskning:**
| Hvor | Forskning | Pris | Virkning |
|---|---|---|---|
| Rådhus | Trillebår (føydal) | 175 mat, 50 tre | arbeidere bærer 3 mer og går 10 % fortere |
| Smie | Smiing → Jernstøping (borg) | 150 mat → 220 mat, 120 gull | +1 angrep for fotfolk og ryttere per nivå |
| Smie | Skjellbrynje → Ringbrynje | 100 mat → 200 mat, 100 gull | +1 rustning (og pilrustning) for fotfolk |
| Smie | Fjærpiler → Spisse piler | 100 mat, 50 gull → 200 mat, 100 gull | +1 angrep og +1 rekkevidde for bueskyttere |
| Smie | Skjellbarding → Ringbarding | 150 mat → 250 mat, 150 gull | +1 rustning for ryttere |
| Sagbruk | Dobbeløks → Buesag (borg) | 100 mat, 50 tre → 150 mat, 100 tre | 20 % raskere vedhogst per nivå |
| Gruveleir | Gullgruvedrift, Steinbrudd | 100 mat, 75 tre hver | 15 % raskere |
| Mølle | Hestesele → Tung plog (borg) | 75 mat, 75 tre → 125 mat, 125 tre | gårdene gir 75 og 125 mer mat |
| Brakker / skytebane / stall | Langsverd, Armbrøst, Tung ridder (borg) | se spillet | oppgraderer enhetene |

**Styrketrekanten** (som i Age of Empires): bueskytter slår fotfolk, rytter slår bueskytter, spydmann slår rytter. Skade = angrep + bonus – rustning (pilrustning mot piler), minst 1.

Soldater som står i ro, angriper fiender de ser og slår tilbake når de blir angrepet. Lar de seg lokke langt hjemmefra, går de tilbake. Alle tall står i `scripts/defs.gd`.

**Mur og port:** Velg arbeidere → **Bygg → Forsvar → Palisade/Steinmur**. Trykk der muren skal starte og der den skal slutte (eller dra kartet), så vises linja grønn og rød med antall ruter og pris før du trykker **Plasser**. Ruter med trær eller bygninger hoppes over, og egen mur som alt står der, telles ikke. Arbeiderne bygger én rute om gangen langs linja. **Port**: velg Port og trykk på muren der den skal stå (den erstatter den murbiten). Porten slipper dine egne gjennom og stenger fienden ute. Den kan **låses** fra panelet, så heller ikke dine egne slipper gjennom.

**Gjennombrudd:** Finnes det ingen vei rundt fiendens mur, går soldatene løs på det svakeste stedet (palisade før steinmur, mur før port), og fortsetter mot målet når muren er nede. Det gjelder også fienden. Rambukken river mur og bygninger raskt.

**Samlingspunkt:** Velg en bygning som trener enheter og trykk på kartet. Nye enheter går dit. Står punktet på en ressurs eller gård, begynner nye arbeidere å jobbe der med en gang. Trykk på bygningen igjen for å fjerne punktet.

**Fienden** samler, bygger hus, leveringsplasser og gårder, går opp i føydaltid, bygger skytebane, stall og tårn, og trener de soldatene som slår det du har. Den angriper i bølger som blir større hver gang, forsvarer basen sin, og arbeiderne slår tilbake mot små angrep hvis den ikke har soldater hjemme.
| Vanskelighetsgrad | Samlefart | Første angrep | Første bølge | Annet |
|---|---|---|---|---|
| Lett | 80 % | ca. 9:00 | 3 soldater | ingen stall, tårn, mur eller borgtid |
| Normal | 100 % | ca. 7:00 | 5 soldater | 1 tårn, mur mot deg med én port, borgtid, 1 borg, opptil 2 rambukker |
| Vanskelig | 120 % | ca. 5:00 | 7 soldater | 2 brakker, 2 tårn, mur rundt hele basen med 4 porter (steinmur i føydaltid), borgtid, 1 borg, opptil 3 rambukker |

Fienden forsker økonomi, smie og enhetsoppgraderinger når den har nok folk eller soldater av typen det gjelder.

## Styring
| Handling | Berøring | PC |
|---|---|---|
| Velg | Trykk. En egen bygning velges også når du har enheter valgt (dobbelttrykk velger den alltid) | Venstreklikk |
| Gi ordre (gå, samle, bygge, levere, angripe) | Trykk på bakken, en ressurs, en byggeplass, en gård, en leveringsplass (når arbeiderne bærer noe) eller en fiende når noe er valgt | Venstre- eller høyreklikk |
| Velg flere | Hold fingeren stille et øyeblikk, så dra en boks (er det soldater i boksen, velges bare de) | Hold inne, så dra |
| Velg alle av samme type på skjermen | Dobbelttrykk | Dobbeltklikk |
| Flytte kartet | Dra, eller trykk/dra på minikartet | Samme |
| Zoom | Knip | Musehjul |
| Bygge | Velg arbeidere → **Bygg** → velg side (økonomi, militært, forsvar) og bygning. Byggeplassen følger midten av skjermen (dra kartet) eller stedet du trykker, og hopper til nærmeste ledige plass. Trykk **Plasser**. | Samme |
| Trene / forske | Trykk på bygningen, så på enheten eller føydaltid. **Avbryt** gir pengene tilbake. | Samme |
| Samlingspunkt | Velg en bygning som trener, trykk på kartet | Samme |
| Dyrke gård | Velg arbeider, trykk på gården | Samme |
| Ledige arbeidere | **Ledig arbeider** øverst: hvert trykk velger neste ledige arbeider og viser den, dobbelttrykk velger alle | Samme |
| Hele hæren | **Hær** øverst | Samme |
| Pause | **II** øverst eller tilbakeknappen | Esc |

## Planen videre
1. ~~Flere ressurser~~ (0.2)
2. ~~Hus og brakker~~ (0.3)
3. ~~Soldater og kamp~~ (0.3)
4. ~~Fiende-AI~~ (0.3)
5. ~~Leveringsplasser, gårder, samlingspunkt, føydaltid, skytebane, stall, tårn, spydmann, speider, ridder~~ (0.4)
6. ~~Fog of war, smie, borgtid, borg, økonomioppgraderinger~~ (0.5)
7. ~~Mur, port, gjennombrudd, verksted og rambukk~~ (0.6)

## Filer
- `scripts/defs.gd` – alle tall: priser, liv, angrep, byggetid, vanskelighetsgrader
- `scripts/map.gd` – rutenett, kartgenerering, ressurser, stifinning (AStarGrid2D: grunnkart, ett per lag der egne porter er åpne, og et gjennombruddskart per lag) og tegning i biter
- `scripts/unit.gd` – felles for alle enheter: bevegelse, angrep, liv, død
- `scripts/worker.gd` – arbeideren: samle, levere, bygge
- `scripts/building.gd` – bygninger: byggeplass, trening, liv
- `scripts/player.gd` – et lag: ressurser, enheter, bygninger, folketall
- `scripts/ai.gd` – fiende-AI-en
- `scripts/fog.gd` – fog of war: hva hvert lag har sett og ser nå, og tåkebildet
- `scripts/main.gd` – kamera, berøring, valg, ordre, bygging, seier/tap
- `scripts/hud.gd` – ressurslinje, minikart, panelet nederst, menyer
- `tests/smoke.gd` – testen som kjøres ved hver bygging (del A: alle funksjoner, del B: AI mot AI på normal med fog of war, del C: fog of war av, del D: vanskelig mot normal – mur og porter uten at egne stenges inne)
- `tools/bench.gd` – ytelsesmåling med 170 enheter i kamp

## Ytelse
Målt med `tools/bench.gd` (170 enheter, kamp og samling, PC): ca. 1,9 ms per fysikksteg i 0.4 (var 3,6 ms før optimaliseringen i 0.3). Det som ble gjort:
- enheter skyves fra hverandre med et fint rutenett (16 px), 20 ganger i sekundet
- enheter og bygninger tegnes bare på nytt når de er på skjermen
- panelet nederst og minikartet oppdateres 10 og 5 ganger i sekundet
- søk etter nærmeste ressurs leser tabellen direkte
- bakken er ett bilde, trærne er ferdigtegnede bilder, og kartet tegnes i biter på 16 × 16 ruter
- fog of war regnes ut 5 ganger i sekundet, rad for rad, og enheter på samme rute telles én gang (fra 2,8 til 0,14 ms når enhetene står samlet, ca. 1,4 ms når de er spredt over hele kartet)

Skriften er Saira Condensed (SIL Open Font License, se `fonts/OFL.txt`).
