# WeaponRack

Puzzle solver for the Fists of Fu Weapon Rack encounter in Savior of Averness (Plane of Guile: Affirmation of Zek).

## Features

- Finds the shortest possible solution using Breadth-First Search — guaranteed optimal move count
- ImGui input grid with color-coded dropdowns for each rack slot
- Per-rack status summary (Empty / Sword 2/4 / Mixed / Gap! / done)
- Weapon count tracker shows how many of each type you have entered
- Validates input before solving: catches gaps and wrong weapon counts with clear error messages

## Requirements

- MacroQuest with Lua support

## Install

Extract the zip into your `MQ/lua/` directory. It will create:

```
MQ/lua/WeaponRack/init.lua
```

## Usage

```
/lua run WeaponRack
```

The solver window opens automatically.

### Commands

| Command | Description |
|---|---|
| `/weaponrack` | Toggle the solver window open/closed |

### How to solve a rack

1. Look at your in-game weapon racks.
2. Set each dropdown to match what you see — rows are Top / 2nd / 3rd / Bot, columns are Rack 1–4 left to right.
3. Leave slots Empty for any positions that have no weapon.
4. Click **Solve**. The move list appears below.
5. Follow the numbered steps — each line is "Rack X → Rack Y".
6. Click **Clear** to reset and enter a new puzzle.

## How it works

The puzzle has 4 racks, each holding up to 4 weapons stacked vertically. There are 4 Swords, 4 Spears, and 4 Axes (12 total). The goal is to sort them so each rack holds only one weapon type, with one rack left completely empty.

Move rules:
- You can only pick up the top weapon from a rack.
- You can only place it on another rack if that rack is empty or the top weapon there is the same type.
- You cannot place a weapon on a full rack.

The board state is packed into a single 32-bit integer so visited-state lookup is a fast hash table comparison with no string building.

## Credits

- [Neclub/FoF-WeaponRack-Solver](https://github.com/Neclub/FoF-WeaponRack-Solver) — the original out-of-game solver this was inspired by

## Notes

- Pure UI tool — no automation, no movement, no game interaction
- This script was written with Claude (Anthropic). Every line has been reviewed by the author before submission.
