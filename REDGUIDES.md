# WeaponRack

Lua script for solving the Fists of Fu Weapon Rack puzzle in EverQuest.

## Usage
/lua run WeaponRack

## Commands
/weaponrack — toggle the solver window open or closed

## LLM Disclosure
This script was written with Claude (Anthropic). Every line has been reviewed by the author before submission.

## Notes
- Pure UI tool, no automation or movement
- Forward BFS solver always finds the shortest move sequence
- No external dependencies beyond standard MQ Lua (mq, ImGui, bit)
