# Fantasy Tactics (working title)

A Fire Emblem-style fantasy hex tactics prototype for **Godot 4.7** (GDScript, GL Compatibility renderer).
The hex grid, movement and turn rules are rebuilt from Frontline Tactics (see `docs/frontline_tactics_notes.md`).

## Open and run

1. Install Godot 4.7 (standard build, not .NET). Anything from 4.4 up should also work.
2. In the Project Manager choose **Import**, pick this folder's `project.godot`, then **Import & Edit**.
3. Press **F5** (Run Project). The world hub opens.

From the hub you can:
- **Test maps**: preset units on each map, nothing is saved. Good for trying classes and terrain.
- **Challenges**: fight with your saved roster. Units keep XP, levels and skill points; clearing one unlocks the next.
- Click a roster unit to see its stats and **skill tree**, and spend skill points.

### Battle controls
- Left-click a blue unit to show its move range (blue) and attack range (red).
- Left-click a blue hex to move there, then choose **Attack** or **Wait**.
- In Attack mode, hover an enemy for the combat forecast, click to attack.
- Right-click or Esc cancels (and undoes a move you haven't confirmed).
- **Enemy range** toggles the danger zone. **End turn** hands over to the enemy (it also ends by itself once every unit has acted).

### Smoke test
`godot --headless --path . res://tools/smoke_test.tscn` plays every map AI-vs-AI and checks hex math,
skill trees, XP and save/load. It prints `SMOKE TEST PASSED`.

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
scripts/core/              HexGrid (odd-r offset hex math), Pathfinder (Dijkstra move range, AI distance field)
scripts/data/              TerrainDef, UnitClassDef, SkillTree, SkillNode resources
scripts/battle/            BattleState (rules), Combat, EnemyAI, BattleUnit, BoardView (drawing), battle_scene (UI)
scripts/meta/              UnitRecord (persistent unit), WorldState, SaveSystem, CoopSession (stub)
scripts/autoload/          GameData (loads data/), Session (world + scene flow + autosave)
scripts/world/             world hub UI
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

## What is placeholder

- All art: units are coloured shapes with a class letter (blue = yours, red = enemy); terrain is flat coloured hexes with simple glyphs.
- All UI is built in code with the default theme. No sound, no animations beyond sliding units and floating numbers.
- **Skill trees are stubs**: stat-boost nodes work and change stats in battle; ability nodes (Cleave, Canto, Heal, Steal, ...) are recorded but do nothing yet.
- **World map** is a menu (roster + challenge list). `WorldState` has a day counter, gold and flags ready for a real map.
- **Co-op** is a stub (`CoopSession`). The battle code is shaped for lockstep: every input is a plain action Dictionary through `BattleState.apply_action()`, battles take an RNG seed, and units carry an `owner` slot so several players can share a team.
- No items, inventories, weapon durability, promotions, fog of war, or flying units yet. Defeated roster units recover after the battle (`permadeath` is off in `rules.json`).
- Numbers (stats, growths, maps) are first-pass and untuned.

## Saves

Saved as JSON at `user://saves/slot_0.json` (Godot's user folder, e.g. `%APPDATA%\Godot\app_userdata\Fantasy Tactics (working title)` on Windows).
It autosaves after every challenge and when you learn a skill. `WorldState.VERSION` + `SaveSystem._migrate()` handle format changes.

## Exporting

JSON files are not Godot resources, so in the export preset's **Resources** tab add `*.json` to "Filters to export non-resource files".
