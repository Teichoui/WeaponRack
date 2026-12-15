# WeaponRack

FoF Weapon Rack Solver - Savior of Averness, Plane of Guile: Affirmation of Zek

![Weapon Rack Solver](https://raw.githubusercontent.com/Teichoui/WeaponRack/master/.docs/screenshot.png)

## Features

- Shortest solution via Breadth-First Search
- Scan reads the rack layout straight from the game, or enter it manually with the dropdowns
- ImGui grid with color-coded dropdowns for each rack slot
- Per-rack status (Empty / Sword 2/4 / Mixed / Gap! / done)
- Live weapon counts and input validation before solving
- Step-by-step walkthrough (current step, Back/Next/Restart) with optional auto-advance that detects completed steps from the live racks
- Optional "Pause my automation on Scan" uses MQ2Boxr to pause CWTN plugins, RGMercs, KissAssist and similar while you work the puzzle, and unpauses them on Clear, `/weaponrack end`, or leaving the zone. RGMercs Lua doesn't report whether it is paused, so if you paused it yourself before Scan, it gets unpaused too
- Optional "Stow my weapon on Scan" (off by default, asks once before enabling) empties your main hand for the puzzle; Clear, `/weaponrack end`, or leaving the zone hands it back
- Checkbox choices are saved per character to `WeaponRack_<server>_<name>.lua` in your MQ `config` folder
- Quiet by default: only messages about your weapon or automation are printed; `/weaponrack debug` turns on detailed messages

## Requirements

- MacroQuest with Lua support
- MQ2Boxr, only if you use the "Pause my automation on Scan" option (loaded for the session if it isn't already)
- Must be run from inside the Affirmation of Zek mission instance; the script exits automatically if you are not in the correct zone

## Install

Extract the zip into your `MQ/lua/` directory:

```
MQ/lua/WeaponRack/init.lua
```

## Usage

```
/lua run WeaponRack
```

The solver window opens automatically. Close the window with X to hide it (the script keeps running). Use `/weaponrack end` to exit. `/lua stop WeaponRack` also exits, but skips handing back a stowed weapon and unpausing your automation.

### Commands

| Command | Description |
|---|---|
| `/weaponrack` | Toggle the solver window open/closed |
| `/weaponrack end` | Exit the script |
| `/weaponrack debug` | Toggle detailed debug messages in the MQ window (off by default, saved) |

### How to solve a rack

1. Click **Scan** to read the racks automatically, or set the dropdowns manually: rows are Top / 2nd / 3rd / Bot, columns are Rack 1-4 left to right, leaving Empty for any slot with no weapon. Tick **Pause my automation on Scan** if your CWTN plugin or RGMercs might move you or fight while you work the racks, and **Stow my weapon on Scan** if you want Scan to also move your main hand weapon into a bag so your hand is free.
2. Click **Solve**. The current step is shown large, with the full move list below it.
3. Follow the step shown (Rack X to Rack Y), then click **Done, Next step** (or let **Auto-advance** detect it from a rescan and move on for you; it waits while you are carrying a weapon). **Back** and **Restart** are available if you need to re-check a step.
4. Click **Clear** to reset. If a weapon was stowed or your automation was paused on Scan, Clear re-equips it and unpauses (so does `/weaponrack end` or leaving the zone). If your hand or cursor isn't empty at that point, the script tells you which bag slot your weapon is in and Clear can try again.

## How it works

The puzzle has 4 racks, each holding up to 4 weapons. There are 4 Swords, 4 Spears, and 4 Axes. Sort them so each rack holds only one type, with one rack empty.

Move rules:
- Only the exposed weapon (the lowest filled row in the grid) can be picked up.
- Place it on an empty rack or on a rack whose exposed weapon matches.
- You cannot place on a full rack.

## Rack locations

![Rack locations](https://raw.githubusercontent.com/Teichoui/WeaponRack/master/.docs/rack-locations.png)

To see the 4 racks marked on your in-game map, add these lines to one of your `poguile*.txt` map files (e.g. `poguile_1.txt`) in your EverQuest `maps` folder, then leave and re-enter the zone so the map reloads:

```
P -1184.89, 379.04, 172.69,  0, 0, 240,  2,  Weapon_Rack_1
P -1184.66, 330.10, 172.68,  0, 0, 240,  2,  Weapon_Rack_2
P -1011.02, 375.51, 172.69,  0, 0, 240,  2,  Weapon_Rack_3
P -1010.84, 326.46, 172.69,  0, 0, 240,  2,  Weapon_Rack_4
```

## Credits

- [Neclub/FoF-WeaponRack-Solver](https://github.com/Neclub/FoF-WeaponRack-Solver) - the original out-of-game solver this was inspired by

## Notes

- Reads the racks and, only if you enable it, manages your own main hand weapon (stow on Scan, re-equip on Clear or exit); it never navigates or clicks the rack switches for you - you still do every puzzle move yourself
