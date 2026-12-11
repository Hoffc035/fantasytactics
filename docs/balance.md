# Class balance

How the six classes are tuned, and how to check it. All numbers live in `data/classes.json`,
`data/weapons.json` and `data/rules.json`; `tools/balance_sim.tscn` measures them:

```
godot --headless --path . res://tools/balance_sim.tscn          # ~50 s
godot --headless --path . res://tools/balance_sim.tscn -- quick  # ~15 s, noisier
```

The simulator uses the real `Combat` and `EnemyAI` code with average-growth stats (the enemy formula).
It does not include skill tree bonuses or abilities yet.

## Roles and counters

Every class beats two classes, loses to two, and is close to even with the last one. The weapon
triangle (sword > axe > lance > sword) carries the melee loop; magic vs Resistance, range and
speed carry the rest.

| Class | Role | Beats | Loses to |
|---|---|---|---|
| Warrior (axe) | Bruiser: most HP and Str, slow, poor Res | Spearman, Archer | Cavalry, Mage |
| Spearman (lance) | Anchor: best Def, effective vs mounted | Cavalry, Thief, Archer | Warrior, Mage |
| Cavalry (sword) | Striker: 7 move, runs down soft targets | Warrior, Mage, Thief | Spearman (hard counter) |
| Mage (tome, 1-2) | Armor breaker: hits Res | Warrior, Spearman | Archer, Thief, Cavalry |
| Archer (bow, 2) | Safe chip damage, high hit, mage hunter | Mage | Spearman, Warrior up close |
| Thief (dagger) | Fast, evasive, slips past lines, doubles | Mage, Archer | Spearman |

Archers come out lowest in 1v1 duels on purpose: in a duel nobody can be shielded, and an archer
can never counter an adjacent attacker. In real battles they shoot first from behind a line, and
their squad numbers (about 41 to 44%) show they hold up there.

## What changed and why

The prototype's placeholder numbers made the Mage win about 93% of all duels and 91% of squad fights.
Physical classes had 1 to 2 Res, so Fire did 12 damage to anything with 90 base hit. Archers and Thieves
did too little damage to matter (22% and 18% of duels).

Weapons (`weapons.json`):
- Fire Tome: might 5 to 4, hit 90 to 75. Magic still ignores armor, but it no longer outdamages and outhits everything.
- Iron Bow: might 6 to 8, crit 0 to 5. Archers can now kill a Mage in two shots.
- Steel Dagger: might 3 to 5. Thieves double almost everyone, so each point counts twice.
- Iron Axe: hit 70 to 75. Warriors still miss evasive units, but not so often that Thieves farm them.
- Iron Sword: hit 90 to 85, so Cavalry doesn't erase Thieves.

Classes (`classes.json`):
- Warrior: HP 24 to 26, Skl 4 to 6, Def 5 to 4, HP growth 95, Str growth 60. It is the HP and damage pool, but it is easy to hit and weak to magic.
- Mage: Mag 8 kept with the weaker tome. Res growth stays high (45) so it stays the magic tank.
- Archer: Str 7, Skl 9, HP 20. Good growth in Skl, average elsewhere.
- Spearman: Spd 5 to 4, Res 1 to 0, Def growth 50. It is the wall against physical damage and the softest target for magic.
- Cavalry: Str 8, HP 23, Def 4, Skl 5. It hits hard on the charge, but is not a tank.
- Thief: Spd 10, Res 3, Lck 5, Str growth 40. It is evasive and fairly magic-resistant, but light on damage.
- Added per-class stat caps (they were all 30, or 60 for HP). They keep identity at the top end
  (a Warrior's Spd cap is 20, a Thief's is 30) and matter more if the level cap is raised later.
- Descriptions now state each class's job and counters, since they show in game.

`rules.json` is unchanged: triangle +15 hit and +1 damage, doubling at +4 Spd, 2x effective might.

## Results (level 10, average win % against the other five classes)

| Class | Duels before | Duels after | 3v3 squads before | 3v3 squads after |
|---|---|---|---|---|
| Warrior | 48 | 56 | 23 | 46 |
| Mage | 93 | 57 | 91 | 42 |
| Archer | 22 | 33 | 38 | 44 |
| Spearman | 62 | 59 | 61 | 56 |
| Cavalry | 60 | 60 | 57 | 59 |
| Thief | 18 | 43 | 30 | 54 |

Squads now sit between 41 and 59% at both level 1 and level 10. Duel averages stay inside 41 to 65% at
every level band (archers aside, see above). The counters in the table above all show up as 70% or more
in the duel or squad matrices.

Hard counters that were kept on purpose:
- Spearman vs Cavalry is about 100%: effective damage plus the triangle. Cavalry must go around Spearmen.
- Warrior vs Spearman and Cavalry vs Warrior are 90 to 100%. The triangle should decide fights.
- Spearman vs Thief climbs to 98% at level 20, because daggers can't get through high Def.

## Growth and levels

- Growth totals are kept within 275 to 295% for every class, so no class pulls ahead with levels. They are
  spread by role instead (Thief Spd 55, Spearman Def 50, Warrior HP 95).
- Physical classes have Res growth of 20 to 25 so Mages fall off slightly late (85% vs Warriors at level 20,
  down from 100%). Fragile classes have low Def growth so physical classes keep their answer to them.
- Levels matter: a unit 3 levels above the same class wins about 90% of duels, and 5 levels about 95%.
  A 10-level gap is a guaranteed win. That makes a veteran roster feel strong. It also means the challenge
  `enemy_level_bonus` is a big difficulty dial: +1 or +2 is a noticeable step.
- At 100 XP per level, with 30 XP per kill and 10 per hit, a unit reaches the level 20 cap in roughly 40
  battles. After that, the skill tree is the only growth. Raising `max_level` later is safe because the
  caps stop stats from running away.

## Not covered yet

- Skill tree stat bonuses and abilities (Canto, Heal and others) are not in the simulator. Re-run it once they land.
- The AI does not protect its backline, so squad numbers understate Archers and Mages in a mixed army.
- Terrain changes matchups a lot (forest slows Cavalry and gives +20 avoid to Thieves). The squad map has
  some forest and mountains, but no rivers or forts.
