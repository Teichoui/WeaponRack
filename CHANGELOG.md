# Changelog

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
