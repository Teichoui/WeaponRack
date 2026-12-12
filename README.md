# WeaponRack

FoF Weapon Rack Solver - Savior of Averness, Plane of Guile: Affirmation of Zek

![Weapon Rack Solver](https://raw.githubusercontent.com/Teichoui/WeaponRack/master/.docs/screenshot.png)

## Features

- Shortest solution via Breadth-First Search
- ImGui grid with color-coded dropdowns for each rack slot
- Per-rack status (Empty / Sword 2/4 / Mixed / Gap! / done)
- Live weapon counts and input validation before solving

## Requirements

- MacroQuest with Lua support
- Must be run from inside the Affirmation of Zek mission instance — the script exits automatically if you are not in the correct zone

## Install

Extract the zip into your `MQ/lua/` directory:

```
MQ/lua/WeaponRack/init.lua
```

## Usage

```
/lua run WeaponRack
```

The solver window opens automatically. Close the window with X to hide it (the script keeps running). Use `/lua stop WeaponRack` or `/weaponrack end` to exit.

### Commands

| Command | Description |
|---|---|
| `/weaponrack` | Toggle the solver window open/closed |
| `/weaponrack end` | Exit the script |

### How to solve a rack

1. Look at your in-game weapon racks.
2. Set each dropdown to match what you see: rows are Top / 2nd / 3rd / Bot, columns are Rack 1-4 left to right.
3. Leave slots Empty for any positions that have no weapon.
4. Click **Solve**. The move list appears below.
5. Follow the numbered steps (each line is Rack X to Rack Y).
6. Click **Clear** to reset and enter a new puzzle.

## How it works

The puzzle has 4 racks, each holding up to 4 weapons. There are 4 Swords, 4 Spears, and 4 Axes. Sort them so each rack holds only one type, with one rack empty.

Move rules:
- Only the top weapon can be picked up.
- Place it on an empty rack or on a matching top weapon.
- You cannot place on a full rack.

## Credits

- [Neclub/FoF-WeaponRack-Solver](https://github.com/Neclub/FoF-WeaponRack-Solver) - the original out-of-game solver this was inspired by

## Notes

- Pure UI tool - no automation, no movement, no game interaction
- This script was written with Claude (Anthropic). Every line has been reviewed by the author before submission.
