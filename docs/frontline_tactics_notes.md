# What was recovered from FrontlineTactics.apk

- Engine: **Godot 4.7.2** (GL Compatibility renderer), version 7.24 of the game. Scripts ship as compiled GDScript
  (`.gdc`, tokenizer format 101, zstd). They were decoded back to readable GDScript: 21 scripts, about 17,000 lines
  (`grid.gd`, `game.gd`, `data.gd`, `ai.gd`, `skills.gd`, `board.gd`, `hexboard3d.gd`, `conquest.gd`, `world_model.gd`, `main.gd`, ...).
  The decoded source is not included in this project; ask if you want it as a separate folder.

## Systems and how they map into this project

| Frontline Tactics | Here |
|---|---|
| `grid.gd`: pointy-top hexes, odd-r offset rows (plus a board-parity shift), cube distance, `within`, `cell_at`, `ROW_H = 0.866` | `scripts/core/hex_grid.gd` (same maths, parity trick dropped) |
| `game.gd reachable()`: bucketed Dijkstra over per-move-type terrain costs, blocked by enemies, passes allies | `scripts/core/pathfinder.gd reachable()` |
| `game.gd goal_distance()`: reverse distance field used by the AI | `Pathfinder.distance_field()` |
| `data.gd`: 16 terrains with defense stars and a `MOVE_COST[move_type][terrain]` table; maps as character rows | `data/terrain.json`, `data/maps/*.json` (same idea, fantasy terrain) |
| Damage = (base + luck) x HP/10 x (100 - stars x HP)/100, counters only by direct-fire units in range, forecast card | Fire Emblem stat formula in `combat.gd`; kept terrain defense, counter-if-in-range and the forecast |
| Units gain XP from damage dealt (+40 on kill), 100 XP per level, pick an upgrade per level | `UnitRecord.add_xp()` with growth rolls and skill points |
| `skills.gd`: commander trees, 3 branches x 5 tiers, pick one of two nodes per tier, tier needs the previous tier, point costs | `SkillTree` / `SkillNode` resources use the same pair-per-tier rule, per unit instead of per commander |
| Turn flow: start-of-turn heal on owned bases, `done` flags reset, day counter, winner check | `BattleState.start_phase()/end_phase()/check_winner()` |
| `ai.gd`: scores every (destination, target) pair, threat maps, focus fire | `EnemyAI` keeps the scoring idea, much simpler |
| Conquest / World War: persistent hex world, armies keep veterancy between battles, server-synced state | Groundwork only: `WorldState`, `UnitRecord`, `SaveSystem`, `CoopSession` stub |
