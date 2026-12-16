# Changelog

## [1.1.0] - 2026-12-16

- New "Auto mode" checkbox (on by default, saved): adds a Run button that runs to each rack with MQ2Nav and makes every move of the solution. Untick it to get the step-by-step directions, auto-advance and stow option back
- Stop puts the carried weapon back on a rack and re-equips your own; "Auto restart on failure" (off by default) tries up to 3 times
- New commands: `/weaponrack auto`, `scan`, `solve`, `run`, `stop` and `clear`, with results sent to your DanNet peers
- The pause checkbox pauses during Run instead of on Scan while Auto mode is on
- Buttons are now in the order you use them: Scan, Solve, Run, Clear
- An unknown `/weaponrack` command now prints an error instead of toggling the window
- README: added Auto mode, the new commands, and a note that solving the racks may block Empty Armory

## [1.0.8] - 2026-12-15

- Fixed "Pause my automation on Scan" never unpausing RGMercs Lua on Clear, exit, or leaving the zone
- Fixed MQ2Boxr error spam on Scan when no supported automation is running
- MQ2Boxr is loaded with `noauto` if it isn't already loaded
- Automation is paused only after the racks are read and the layout is valid, so a failed Scan no longer pauses it
- Bag searches use the character's actual number of bag slots instead of a fixed 12
- When a weapon switch disappears, auto-advance rechecks only the IDs near the known rack switches; the full 0-1500 scan is no longer repeated after Scan has found the racks
- Re-equip only looks in your bags, so it can't take a same-named item from a worn slot
- Settings file name now includes the server (`WeaponRack_<server>_<name>.lua`); checkboxes start at their defaults once after updating
- Rack summaries and weapon counts are calculated in the main loop instead of the draw callback

## [1.0.7] - 2026-12-13

- New opt-in "Pause my automation on Scan" checkbox: pauses CWTN plugins, RGMercs and others through MQ2Boxr, and unpauses them on Clear or exit (only if the script was the one that paused them)
- Checkbox settings (auto-advance, pause, stow, and the stow confirmation) are now saved per character to `WeaponRack_<name>.lua` in your MQ config folder
- Stowing your weapon on Scan is now an opt-in checkbox (off by default) with a one-time confirmation
- Scan now reads and validates the racks before touching your inventory, and never stows a puzzle weapon as your own
- Stow and re-equip check that the cursor is empty first, pick a bag large enough for the weapon, and confirm the move landed
- Your stowed weapon is re-equipped on `/weaponrack end` and when leaving the zone, not just on Clear
- Restored the check that rejects a manually entered rack with an empty slot above a weapon
- Removed the debug log file and the per-switch Scan output
- Detailed messages (scan and solve errors, auto-advance steps) are now off by default; `/weaponrack debug` turns them on and the choice is saved
- Auto-advance now rechecks only the weapon switches found by the last full scan instead of scanning every switch ID each second, and falls back to a full scan if any of them changed or fewer than 12 are found
- Re-equip no longer swaps out something already in your main hand, and a failed stow puts your weapon back in your hand instead of leaving it on the cursor
- If re-equip can't run (for example you are holding a puzzle weapon), the script keeps track of your stowed weapon so Clear can try again, and tells you which bag slot it is in
- Re-equip takes your weapon from the exact bag slot it was stowed in, so a same-named item elsewhere isn't picked up instead
- A second Scan no longer stows a different weapon over one that is already stowed
- Item moves now wait for the cursor or main hand to update instead of a fixed delay, so a slow server doesn't cause false failures
- Auto-advance skips reading the racks while you carry a puzzle weapon, so it no longer does a full switch scan every second mid-move
- Held-weapon checks match the exact Manor Sword, Manor Spear and Manor Axe names
- Rack summaries and weapon counts are only recalculated when the layout changes, not every frame
- README: documented saved settings and `/weaponrack debug`, and noted that `/lua stop` skips re-equip and unpause, so `/weaponrack end` is the way to exit

## [1.0.6] - 2026-12-13

- Updated rack coordinates to the more precise map-sourced values
- Fixed bag-slot scan to check all 12 bag slots instead of only the first 10

## [1.0.5] - 2026-12-13

- Added a rack-locations reference map and P-line coordinates for all 4 racks to the README, with instructions for adding them to a `poguile*.txt` map file so they show up on the in-game map

## [1.0.4] - 2026-12-13

- Scan now reads the rack layout live from the game instead of relying only on the manual dropdowns
- Added a step-by-step solution view: current step shown large, with Back / Done, Next step / Restart controls and the full move list below
- Added Auto-advance: periodically rescans the racks and advances the current step automatically when it detects the step is complete
- Snapshot the solution and current step before each auto-advance rescan, and only apply the advance if neither changed during the scan, to avoid a crash if the board is edited mid-scan
- Scan now stows your currently equipped weapon so you can start the puzzle immediately; Clear re-equips it
- A validation failure now names the weapon you're holding in mainhand/cursor, if any, instead of just reporting the count mismatch

## [1.0.3] - 2026-12-12

- Discard the solution if the rack layout changes while it is being solved
- Print a message when the script exits because the player left the zone

## [1.0.2] - 2026-12-11

- Exit at startup if not in the Affirmation of Zek instance (`poguile_mission`)
- Exit cleanly if the player leaves the zone mid-session
- Improved "no solution found" message to suggest double-checking the rack layout in-game

## [1.0.1] - 2026-12-11

- Snapshot board before BFS to prevent aliasing the live UI grid
- Pass isOpen to ImGui.Begin instead of hardcoded true

## [1.0.0] - 2026-12-11

- Initial release
- BFS solver finds the shortest move sequence
- ImGui input grid with per-slot weapon dropdowns
- Rack summary and weapon count display
- Validation for gaps and weapon counts
- Solve/Clear run outside the ImGui render callback; no work on the draw thread
- X hides the window only; script keeps running
- `/weaponrack` toggles window; `/weaponrack end` exits (or `/lua stop WeaponRack`)
- Board stored as plain table; no bit-packing
- Readable variable names throughout (rack, slot, weapon, fromRack, toRack)
- Move steps shown as R1 to R2 format, no arrows
