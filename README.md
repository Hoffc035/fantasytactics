# Fantasy Tactics (working title)

A Fire Emblem-style fantasy hex tactics prototype for **Godot 4.7** (GDScript, GL Compatibility renderer).
The hex grid, movement and turn rules are rebuilt from Frontline Tactics (see `docs/frontline_tactics_notes.md`).

## Open and run

1. Install Godot 4.7 (standard build, not .NET). Anything from 4.4 up should also work.
2. In the Project Manager choose **Import**, pick this folder's `project.godot`, then **Import & Edit**.
3. Press **F5** (Run Project). The world map opens.

### World map
- The world map is a 3D island. Click a place to see it in the side panel. Drag to pan, mouse wheel to zoom.
- **Travel**: your party (blue flag) walks along the roads. A red battle blocks the road past it
  until you win it; the places beyond show as **?** until then. Green battles are cleared and can be replayed
  (repeat clears pay a quarter of the gold).
- **Battles** (palisades with a banner: red = open, green = cleared, grey = locked): stand on one and press **Enter battle**, or use **Travel and fight**. You fight
  with your party; units keep XP, levels and skill points.
- **Towns** (clusters of houses, tagged [recruit]): hire new units for gold. Later towns hire higher-level units.
- **Training Grounds** (tents and a target): the test maps, with preset units. Nothing is saved there.
- **Landmarks** (shrines with a glowing gem): pay out a one-time gold find.
- **Party (P)**: tick up to 6 units to deploy (tick order = deploy order), see stats and the **skill tree**,
  and spend skill points.

The map has 12 places: the main road (Bandits, Narrow Pass, Ford, Gate, Ardent Keep) and two optional
battles (Raid the Hideout, Greywood Ambush).

### Battle controls
- The board is 3D. **Q / E** rotate the camera, **mouse wheel** zooms, **middle-drag** orbits, **WASD** pans, **R** resets the view.
- Left-click a blue unit to show its move range (blue) and attack range (red).
- Left-click a blue hex to move there, then choose **Attack**, an **ability**, or **Wait**. Click the unit's own hex to act without moving.
- Abilities used instead of moving (Blink) appear as soon as you select the unit.
- In Attack mode, hover an enemy for the combat forecast, click to attack.
- Right-click or Esc cancels (and undoes a move you haven't confirmed).
- **Enemy range** toggles the danger zone. **End turn** hands over to the enemy (it also ends by itself once every unit has acted).

### Smoke test
`godot --headless --path . res://tools/smoke_test.tscn` plays every map AI-vs-AI and checks hex math,
skill trees, XP, save/load, and every ability (`tools/ability_tests.gd`). It prints `SMOKE TEST PASSED`.

### Balance simulator
`godot --headless --path . res://tools/balance_sim.tscn` (add `-- quick` for a faster, noisier run) prints
class stat curves, duel and 3v3 squad win-rate matrices and level-gap checks. Re-run it after changing
`data/classes.json`, `data/weapons.json` or `data/rules.json`. The reasoning behind the current numbers is in
[docs/balance.md](docs/balance.md).

## Layout

```
data/                      All tuning lives here (JSON + .tres), no code changes needed
  rules.json               weapon triangle, doubling, crits, XP curve, permadeath flag
  weapons.json             might / hit / crit / physical-or-magic per weapon
  terrain.json             terrain types, map symbols, defense / avoid / heal, move costs
  classes.json             the six classes: stats, growths, caps, move, range, traits
  skill_trees/<class>.tres per-class skill tree resources (edit in the Inspector)
  maps/*.json + index.json map rows (one character per hex), spawns, enemy units and AI modes
  challenges.json          world challenges, unlock chain, enemy level bonus, rewards
  world_map.json           world map places, roads, recruit costs, loot, decor (placeholder art)
  abilities.json           every skill tree ability: kind, effect and its numbers
scripts/core/              HexGrid (odd-r offset hex math), Pathfinder (Dijkstra move range, AI distance field)
scripts/data/              TerrainDef, UnitClassDef, SkillTree, SkillNode resources
scripts/battle/            BattleState (rules), Combat, Abilities, EnemyAI, BattleUnit, BoardView (3D board, camera, picking), battle_scene (UI)
scripts/render3d/          procedural low-poly art: UnitModels (the six classes), TerrainModels (hex tiles + props), LowPoly helpers
scripts/meta/              UnitRecord (persistent unit), WorldState, WorldMap (map rules), SaveSystem, CoopSession (stub)
scripts/autoload/          GameData (loads data/), Session (world + scene flow + autosave)
scripts/world/             world map screen, WorldMapView (3D island, pan/zoom), PartyScreen (roster, party, skill trees)
```

## Rules in brief

- **Hex grid**: pointy-top hexes, odd rows shifted right ("odd-r"), cube-coordinate distance. Same layout as Frontline Tactics.
- **Movement**: each terrain has a cost per move type (`foot`, `mounted`); missing = impassable. Units pass through allies but not enemies (the Thief can).
- **Combat**: damage = Str or Mag + weapon might (+1 triangle) - Def or Res - terrain defense. Hit = weapon hit + Skl x2 + Lck/2 (±15 triangle) - (Spd x2 + Lck + terrain avoid). Crit x3. Doubling at +4 Spd. Defender counters if the attacker is within its range. "True hit" (average of two rolls) is on.
- **Weapon triangle**: sword > axe > lance > sword. Bow, tome and dagger are neutral.
- **Classes**: Warrior (axe, high HP/Str), Mage (fire tome, range 1-2, magic vs Res), Archer (bow, range 2 only, no adjacent counter), Spearman (lance, effective vs mounted), Cavalry (sword, 7 move, mounted terrain limits), Thief (dagger, very fast, moves through enemies).
- **Turns**: player phase, then enemy phase. Forts, villages and the gate heal at the start of your phase.
- **XP**: 10 per hit, 30 per kill, adjusted by level difference; 100 XP per level; growths rolled per stat; 1 skill point per level.
- **Enemy AI** modes per unit: `aggressive` (advance and attack), `guard` (attack only what it can reach), `hold` (never moves).

## Abilities

Skill tree nodes either boost stats or grant an ability. Abilities are defined in `data/abilities.json`:
`kind` is `passive` (always on) or `active` (a battle menu command), `effect` picks the code that runs it,
and the remaining keys are that effect's numbers (damage %, range, uses per battle...). To add a new ability,
add an entry that reuses an effect and point a `SkillNode.ability` at its id. The effects are listed at the top
of `scripts/battle/abilities.gd`.

| Class | Abilities |
|---|---|
| Warrior | Cleave (50% splash on neighbours), Rampage (act again after a kill, once per turn), Stand Firm (+2 Def/Res while unmoved), Last Stand (survive one lethal hit) |
| Spearman | Brace (strike first vs mounted), Guardian (swap in to take a hit for an adjacent ally), Javelin (range 1-2), Impale (ignore half Def, once) |
| Archer | Longshot (range 2-3), Volley (one shot at two targets, no counters), Close Quarters (range 1), Camouflage (in forest only adjacent foes can target it) |
| Mage | Fireball (splash, no counter), Meteor (range 3-5, +5 might, once), Heal (8 + Mag/2 to an adjacent ally), Blink (teleport 4 instead of moving) |
| Cavalry | Canto (move again with leftover movement), Trample (+1 damage per hex moved, max 5), Rescue / Drop (carry an ally), Forester (forest costs 1) |
| Thief | Poison Blade (3 HP a turn for 3 turns, never lethal), Assassinate (5% + Skl/2 instant kill per hit), Steal (60 gold + disarm a slower foe), Lockpick (doors and chests) |

Gold from Steal and chests is added to the world purse after the battle. Map files can also hand abilities
straight to a unit with `"abilities": ["canto", ...]` (the **Ability Sandbox** test map gives your side all 24).
The enemy AI uses passives, attack abilities (Impale and Meteor only when they should kill), Heal, Blink and Canto;
it never uses Rescue, Steal or Lockpick.

## What is placeholder

- **Art** is first-pass 3D, all built in code from Godot primitive meshes (no imported assets, so no licences to track):
  low-poly figures per class with the team colour on the hex base, tunic, cape and shield (blue = yours, red = enemy),
  hex prism tiles with height per terrain plus props (trees, rocks, houses, towers, bridges), and a low-poly island
  world map generated from `world_map.json` (mountains, rivers, lake, forests). Tile heights are in `TerrainModels.HEIGHTS`.
  Height is visual only; it does not change the rules. Swapping in real models later means replacing `UnitModels.build()`.
- All UI is built in code with the default theme. No sound. Animations are simple tweens (walk hops, lunges, arrows, fireballs, flinches).
- The world map's day counter only moves after battles.
- `tools/screenshot.tscn` saves screenshots of the world map, a battle and a class lineup (needs a display, so not `--headless`).
- **Co-op** is a stub (`CoopSession`). The battle code is shaped for lockstep: every input is a plain action Dictionary through `BattleState.apply_action()`, battles take an RNG seed, and units carry an `owner` slot so several players can share a team. On the world map, parties are stored per player slot
  (`WorldState.parties`) and all map rules are pure functions in `WorldMap`, so a host can run them for everyone.
- No items, inventories, weapon durability, promotions, fog of war, or flying units yet. Defeated roster units recover after the battle (`permadeath` is off in `rules.json`).
- Numbers (stats, growths, maps) are first-pass and untuned.

## Saves

Saved as JSON at `user://saves/slot_0.json` (Godot's user folder, e.g. `%APPDATA%\Godot\app_userdata\Fantasy Tactics (working title)` on Windows).
It autosaves after every challenge, trip, hire and skill learned, and when you change the party. `WorldState.VERSION` + `SaveSystem._migrate()` handle format changes.

## Exporting

JSON files are not Godot resources, so in the export preset's **Resources** tab add `*.json` to "Filters to export non-resource files".
