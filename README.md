# WeaponRack

FoF Weapon Rack Solver - Savior of Averness, Plane of Guile: Affirmation of Zek

![Weapon Rack Solver](https://raw.githubusercontent.com/Teichoui/WeaponRack/master/.docs/screenshot.png)

## Features

- **Auto mode** (on by default) makes every move for you when you click Run; untick it to solve by hand with step-by-step directions
- Shortest solution via Breadth-First Search
- Scan reads the rack layout straight from the game, or enter it manually with the dropdowns
- ImGui grid with color-coded dropdowns for each rack slot
- Per-rack status (Empty / Sword 2/4 / Mixed / Gap! / done)
- Live weapon counts and input validation before solving
- With Auto mode off, a step-by-step walkthrough (current step, Back/Next/Restart) with optional auto-advance that detects completed steps from the live racks
- Optional "Pause my automation on Scan" uses MQ2Boxr to pause CWTN plugins, RGMercs, KissAssist and similar while you work the puzzle, and unpauses them on Clear, `/weaponrack end`, or leaving the zone. In Auto mode it pauses when you click Run and unpauses when the run ends. RGMercs Lua doesn't report whether it is paused, so if you paused it yourself before Scan, it gets unpaused too
- With Auto mode off, optional "Stow my weapon on Scan" (off by default, asks once before enabling) empties your main hand for the puzzle; Clear, `/weaponrack end`, or leaving the zone hands it back
- Checkbox choices are saved per character to `WeaponRack_<server>_<name>.lua` in your MQ `config` folder
- With Auto mode off, only messages about your weapon or automation are printed; `/weaponrack debug` turns on detailed messages

## Requirements

- MacroQuest with Lua support
- MQ2Nav with a mesh for Plane of Guile (`poguile.navmesh`) and a free bag slot big enough for your main hand weapon, only for Auto mode
- MQ2DanNet, only if you want the results of commands sent to your other toons
- MQ2Boxr, only if you use the "Pause my automation" option (loaded for the session if it isn't already)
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
| `/weaponrack auto` | Turn Auto mode on or off (saved). `auto on` and `auto off` also work |
| `/weaponrack scan` | Scan the racks |
| `/weaponrack solve` | Solve the layout |
| `/weaponrack run` | Make the solved moves (Auto mode only) |
| `/weaponrack stop` | Stop the run, put the held weapon back and re-equip your own |
| `/weaponrack clear` | Reset, re-equip your weapon and unpause your automation |
| `/weaponrack end` | Stop any run and exit the script |
| `/weaponrack debug` | Toggle detailed debug messages in the MQ window (off by default, saved) |

### Solving by hand

Untick **Auto mode** first.

1. Click **Scan** to read the racks automatically, or set the dropdowns manually: rows are Top / 2nd / 3rd / Bot, columns are Rack 1-4 left to right, leaving Empty for any slot with no weapon. Tick **Pause my automation on Scan** if your CWTN plugin or RGMercs might move you or fight while you work the racks, and **Stow my weapon on Scan** if you want Scan to also move your main hand weapon into a bag so your hand is free.
2. Click **Solve**. The current step is shown large, with the full move list below it.
3. Follow the step shown (Rack X to Rack Y), then click **Done, Next step** (or let **Auto-advance** detect it from a rescan and move on for you; it waits while you are carrying a weapon). **Back** and **Restart** are available if you need to re-check a step.
4. Click **Clear** to reset. If a weapon was stowed or your automation was paused on Scan, Clear re-equips it and unpauses (so does `/weaponrack end` or leaving the zone). If your hand or cursor isn't empty at that point, the script tells you which bag slot your weapon is in and Clear can try again.

### Auto mode

1. Stand near the racks with nothing on your cursor. **Auto mode** is ticked by default.
2. Click **Scan**, then **Solve**, then **Run**.

The script bags your main hand weapon, runs to each rack, makes every move, and re-equips your weapon when it finishes. It checks the racks before it starts and after every move, and stops if they don't match the plan.

- **Stop** puts the weapon you are carrying back on a rack and re-equips your own.
- **Auto restart on failure** (off by default) rescans, solves and runs again, up to 3 tries in total.
- If a run could not re-equip your weapon, **Clear** tries again.
- The run keeps going if a mob attacks you; it only warns you. If you are rooted or stunned it keeps trying for up to 45 seconds. If you die, the run ends.

To run it from another toon, start the script on the toon at the racks and send the commands from any toon:

```
/dex Toonname /weaponrack scan
/dex Toonname /weaponrack solve
/dex Toonname /weaponrack run
```

If you turned Auto mode off on that toon, send `/dex Toonname /weaponrack auto on` first. Results of these commands go to all of your DanNet peers.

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

- With Auto mode off, the script never navigates or clicks the racks for you; you make every puzzle move yourself
- Solving the racks may block the Empty Armory achievement, even if you kill every weapon. If you want Empty Armory, do it in a separate run and leave the racks alone
