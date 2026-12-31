# Plunder Tides — Grossplan

**Ziel:** Ein ausgereiftes, mobiles Piratenspiel (Godot 4.7, GL Compatibility) mit
unendlicher prozeduraler Karte, Fahndung, Häfen, Crew, Rationen, Upgrades, Schatzsuche,
Meermonstern/Sirenen, Positionskampf, Plündern, Marinejagd und Aufstieg vom Fischerboot
zum Piratenlord.

**Plattform:** iPad/Mobile zuerst (Touch), Desktop/Kiosk second. 1280x800 Basis,
`canvas_items` Stretch, Landscape, GL Compatibility (läuft auch im Web-Export).

**Sprache:** Code/Kommentare/UI englisch, Gespräche deutsch.

---

## 1. Säulen (Design-Pillars)

1. **Pseudo-2D, echte Höhe.** Top-down Kamera (~58° Neigung), 3D-Schiffe, Inseln mit
   Höhe, Masten/Billboards ragen aus der Ebene. Nicht 2D-Sprites.
2. **Das Schiff ist eine Maschine.** Rumpf, Segel, Lecks, Wasser, Pumpen, Munition.
   Jede Kanone ein Objekt mit Cooldown. Ein Schlick aus Holz und Eisen, kein Magiebalken.
3. **Die See gehört niemandem.** Unendliche Chunk-Karte: Regionen mit Gefahr, Häfen,
   Monster, Sirenen, Wracks. Kein festes Level.
4. **Macht hat einen Preis.** Ruhm öffnet Schiffe, Heat öffnet die Marine. Jeder Raub
   erhöht die Hitze der Region und deinen Wanted-Level.

## 2. Systeme

### 2.1 Welt (unendlich, deterministisch)
- 256 m Chunks, alles aus Seed + Chunk-Koordinate (hash). `WorldGen` (Wave 1).
- Ebenen: Tiefsee, Untiefen, Riffe, Inseln (sand/jungle/rock/swamp), Wracks.
- Regionen 3x3 Chunks (768 m): Name, Gefahr 0..1, Fraktion. Heat pro Region in `Game`.
- Häfen pro Chunk deterministisch: Handel, naval, village, pirate **Haven** (ab ~3000 m
  Abstand, kein Governor, Black Market).
- Hazards: Meermonster, Sirenen, Sturm, Riffe.

### 2.2 Fahndung & Marine
- `wanted` 0..100 global, `region_heat` pro Region. Raub +8..25, Plünderung +4,
  Handel +0. Wärme kühlt 0.35/min pro Region ab, in Häfen gar nicht.
- Stufen: 0 unbemerkt, 20 Wache, 45 Kaperer, 70 Jagdschiff, 90 Flottille, 100 Admiral.
- Marine schickt Schiffe bei Heat > 30; Schutzflotte bei > 60; Admiral (Boss) bei 100.
- Gefangen: bei Battle-Loss wird das Schiff beschlagnahmt → *Nachschiff* Screen
  (Buschtaube / Versteck / Beute), Wanted sinkt, Ruhm leidet.
- Marine kann auch Handelsschiffe eskortieren: mehr Schütze, mehr Beute, mehr Heat.

### 2.3 Schiffe
- Tiers 0..6: Skiff (Start) → Sloop → Brig → Galeone → Fregatte → Linienschiff → Lord-Flagge.
- Jede Tierstufe: mind. 2 Varianten; Skiff kann nur Fischerboote (Tier 0) angreifen,
  kann aber auch andere (verliert dann).
- Upgrades: Rumpfverstärkung, Masten, Kanonen, Hold, Segel, Kupferboden, Schwenkkanonen,
  Bilge Pumpen, Kreischer's Nest? (Nein: "Krag"), Schiffsarzt, Galley.
- Schiffskauf nur im Shipyard (Hafen), Preis + Ruhm-Gate.

### 2.4 Crew
- Einzelne Personen (prozedural, M/W, Namen, Look, Skills, traits), Lohn täglich.
- Stationen: idle/helm/cannons/pump/lookout/carpenter/cook/board.
- Morale abhängt von Rationen, Siegen, Loot, Beuteverteilung. Desertion bei <0.15.
- Crew-Kapazität = Schiff. Anheuern in Tavem; Piraten-Hafen hat schwarze Markt-Crew
  (Billig, hohe Skills, loyalität schwankend, Traits wie "cutthroat", "drunkard").

### 2.5 Rationen
- Täglich: 0.12 Rationen + 0.15 Wasser pro Mann. Hungern → Morale -/s, Desertion.
- Einkauf in Häfen; Proviantvon Fischerbooten/Cargo.

### 2.6 Schaden & Sinken (Kernmechanik)
- Rumpf, Segel-HP, Lecks (size 0.02..1.0), Wasser 0..1.
- Leak > 0.35 → **nicht** zudichtbar; nur Pumpen (Crew-Station `pump`) hält Wasser.
- Wasser >= 1.0 → Sinken (25 s), Rettung von Crew in Booten? (später).

### 2.7 Kampf
- Zielen mit Tastatur/Touch (Lineal), Kanonen links/rechts/Bord/Stern.
- Kanonentypen: Round, Chain, Grape, Heated, Mortar, Swivel.
- Treffer: Rumpf, Segel, Crew, Fire. Yaw/Speed: Ruder, Segel 0-100%.
- **Enter:** wenn Schiff zusammengedreht (Speed < 1.5, Abstand < 40 m) → Boarding-Push:
  Stärke = Crew-Fighter + Moral + Überzahl; Lösung in 10-40 s.
- Plündern: Cargo rauben, Gold, Karten; Schiff kann als Price übernommen werden.

### 2.8 Schatz
- Karten aus Wracks/NPC-Kauf/Plünderung: Ziel = Insel-Spot (Digit-Symbol auf Karte).
- Landen + graben → Truhe: Gold, Seltenheit 1..3, seltene Items/Charts.

### 2.9 Abenteuer (eigene Idee)
**"Die Kaiserin von Salzmund"** — Legende: Das kaiserliche Flaggschiff *Kaiserin Adria*
versank 1741 mit dem *Fluch der Krone* (ein Flintenschloss/die Krone). 3 Kartenfragmente
führen zur verlorenen Insel *Schattenholm*; dort liegt die **Verloschene Bucht**, der
Piratenhavn. Wer alle 3 Fragmente + Ruhm 3200 + Lord-Flagge hat, kann den *Piratenlord*
Titel beanspruchen und den Admiral-Boss *Kaiser Voss* jagen. Ende: Titel, Flagge,
Legendäre Kanone "Adria's Wrath" + Siegestor.
- Zusätzlich: Handelsroutes (Preisunterschiede), 3 biss 5 Aufträge (Bounty, Eskorte,
  Schmuggel) und waagerechte Nebenabenteuer (Sirenen-SRK, Monsterjagd).

### 2.10 Piratenhavn (sicherer Ort)
- Kein Wanted-Abbau nötig: Heat still, Marine greift nicht an, Ihnen bleibt.
- Tavem (Crew + Gerüchte + Karten), Black Market (Schmuggelware, geheime Crew, Änderungen),
  Shipyard (alle Schiffe + Upgrades), Ankerplatz (Schiff wechseln, Upgrades),
  Piratenrat (Titel, Lord-Flagge, Königliche Verklärung?).

## 3. Tech-Architektur

```
plunder-tides/
  project.godot          autoloads DB, Bus, Game, Save
  main.tscn              Root Main (Node3D) + scripts/main.gd
  scripts/
    db.gd                lädt scripts/data/*.gd (section()/get_defs())
    bus.gd               Signalbus
    game.gd              Spielzustand, Save/Load, Region-Heat
    save_lib.gd          JSON, Vector2-Roundtrip
    data/*.gd            Ships, cannons, goods, crew_archetypes, upgrades, crew_names
    world/               WorldGen (chunk, islands, ports, hazards)
    crew/                CrewGen (procedural persons)
    combat/              ShipSim, Boarding, Projectile
    render/              ship_mesh, water, camera, fx, icons
    ai/                  merchant, navy, monster, siren, storm
    ui/                  hud, port, tavern, shipyard, touch_controls
    quest/               treasure, imperial legend, contracts
  tests/                 test_*.gd (headless, SceneTree)
```

Regeln: Blatt-Module rein (keine Autoload-Referenzen, kein `class_name`, nur `preload`),
`scripts/data/*.gd` von DB auto-geladen, `tests/run_all.sh` fährt alles.

## 4. Wellen

| Welle | Wer | Dateien | Abnahme |
|---|---|---|---|
| 0 | Orchestrator | Skeleton, Autoloads, Save, Contract | `test_selftest` grün |
| 1 | world | `world/world_gen.gd` | `test_world_gen`: Determinismus, Seed-Varianz, Port erreichbar, Chunk-Grenzen |
| 1 | data | `data/*.gd` | `test_data`: 7+ Schiffe, 10+ Kanonen, 16+ Waren, 10+ Archetypen, Referenzen valid |
| 1 | crew | `crew/crew_gen.gd` | `test_crew_gen`: M/W, Skills im Def-Bereich, Look-Validität, 1000er Pool |
| 1 | combat | `combat/ship_sim.gd`, `boarding.gd` | `test_combat`: Leck→Wasser→Sinken, Pumpen, Seal-Limit, Kanonen-Cooldown |
| 2 | rend | `render/*` (Orchestrator) | Screenshot mit Wasser, Schiffen, Kamera |
| 2 | ai | `ai/*` | Tests: Merchant flieht, Navy verfolgt, Monster greift an |
| 2 | ui | `ui/*` | Tests: Touch-Hitflächen >= 48px, HUD-Zustand, Portreise |
| 2 | quest | `quest/*` | Tests: Karten 3/3 → Insel, Titel-Verleihung |
| 3 | integration | Orchestrator | `run_all.sh` grün, Screenshot-sequenz, Perf-Budget |

## 5. Entscheidungen (selbst getroffen)

- Kamera: feste Nord-up-Perspektive, 58° Neigung, Orthografie-nah ~Perspektive 40° FOV,
  Zoom per Pinch. Bewegung = Welt bewegt, Kamera folgt weich.
- Schiffe: prozedurale Low-Poly-Meshes (Hull aus Querschnitten), Masten, Segel;
  keine externen Assets (Repo-bleibt leicht, iPad-Perf).
- Wasser: Plane+Shader (Gerstner 3 Wellen, normals, foam) — kein Mesh.
- Figuren: Low-Poly procedural humanoids auf Decks, prozi aus `look` (Farbe, Kopfbedeckung, Größe).
- UI: 2D CanvasLayer, Custom `_draw` für Karten/Kanonen-Zieler, Buttons 56px.
- Kein Audio-Asset: prozedurale SFX später (Synth) — now optional.

## 6. Risiken / Fallbacks

- Pi 4 Core + 5.3 GB Disk → keine Parallel-Godot-Runs in Tests, eine Welle maximal 3
  *gleiche* Arbeit. Render-/Perf-Tests auf 20 fps llvmpipe akzeptieren, echte Messung
  im Desktop-Browser.
- Kind-Tests, die hängen → `timeout 300`.
- Wenn Wave-1-Modul nicht grün wird: ich integriere nicht, ich fixe selbst, Kind beendet.
- Wenn Kosten/Sat duerft nicht: Design bleibt, Balance wird in Wave 2/3 per Messung
  nachgezogen (Einkaufs-/Verkaufspreise, Kanonen-Werte, Ruhm-Gates).

## 7. Abnahme Abends (Orchestrator)

1. `bash tests/run_all.sh` → `ALL SUITES OK`
2. 3+ Screenshots (Karte, Port, Kampf) von Godot-MCP (`godot_view`) angesehen, Fehler
   benannt und gefixt
3. `godot_errors` leer oder erklärt
4. Flight check: 5 Minuten Auto-Pilot (Skiff raubt Fischerboot, Heat > 30, Navy kommt)
5. AGENT.md + Skill `plunder-tides` aktualisiert
