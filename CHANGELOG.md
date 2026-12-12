# Changelog

## [1.0.1] - 2026-12-11

- Snapshot board before BFS to prevent aliasing the live UI grid
- Pass isOpen to ImGui.Begin instead of hardcoded true

## [1.0.0] - 2026-12-11

- Initial release
- BFS solver finds the shortest move sequence
- ImGui input grid with per-slot weapon dropdowns
- Rack summary and weapon count display
- Validation for gaps and weapon counts
- Solve/Clear run outside the ImGui render callback — no work on the draw thread
- X hides the window only; script keeps running
- `/weaponrack` toggles window; `/weaponrack end` exits (or `/lua stop WeaponRack`)
- Board stored as plain table — no bit-packing
- Readable variable names throughout (rack, slot, weapon, fromRack, toRack)
- Move steps shown as R1 to R2 format, no arrows
