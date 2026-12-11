--[[
  WeaponRack/init.lua — Fists of Fu Weapon Rack Puzzle Solver
  Usage: /lua run WeaponRack

  THE PUZZLE
  ----------
  You have 4 weapon racks, each holding up to 4 weapons stacked vertically.
  The 3 weapon types are Sword, Spear, and Axe (4 of each = 12 total).
  Goal: sort all weapons so each rack holds only one type, and one rack is
  left completely empty.

  MOVE RULES
  ----------
  - You can only pick up the TOP weapon from a rack.
  - You can only place it on another rack if that rack is empty OR the top
    weapon there is the SAME type as the one you are moving.
  - You cannot place a weapon on a full rack (all 4 slots occupied).

  HOW TO USE
  ----------
  1. Look at your in-game weapon racks.
  2. Set each dropdown to match what you see — rows are Top/2nd/3rd/Bot,
     columns are Rack 1–4 from left to right.
  3. Leave slots Empty for any rack positions that have no weapon.
  4. Click Solve. The move list appears below.
  5. Follow the numbered steps: each line is "Move the top weapon from
     Rack X to Rack Y".
  6. Click Clear to reset and enter a new puzzle.

  COMMANDS
  --------
  /weaponrack — toggle the window open/closed. Closing with the X button exits the script.

  VALIDATION ERRORS
  -----------------
  The solver checks your input before running:
  - Each weapon type must appear exactly 4 times total.
  - Weapons in a rack must be stacked from the bottom — no gaps between
    weapons with empty slots below them (that is not physically possible
    in game).

  SOLVER
  ------
  Uses Breadth-First Search (BFS), which always finds the shortest possible
  solution. The board state is packed into a single 32-bit integer (4 racks
  × 8 bits, each rack = 4 slots × 2 bits) so visited-state lookup is a fast
  hash table key comparison with no string building.
]]

local mq    = require('mq')
local ImGui = require('ImGui')
local bit   = require('bit')

-- ── Constants ──────────────────────────────────────────────────────────────
-- Each weapon is stored as a 2-bit code in the board integer.
-- 0=Empty  1=Sword  2=Spear  3=Axe
local WEAPON_NAMES = { [0]='Empty', [1]='Sword', [2]='Spear', [3]='Axe' }

-- Bit masks for extracting a single rack (8 bits) or slot (2 bits).
local RACK_MASK = 0xFF
local SLOT_MASK = 0x3

-- A fully sorted rack has the same 2-bit code in all four 2-bit positions.
-- FULL_SW = 01010101b = 0x55 (Sword=1 in slots 0,1,2,3)
-- FULL_SP = 10101010b = 0xAA (Spear=2 in slots 0,1,2,3)
-- FULL_AX = 11111111b = 0xFF (Axe=3  in slots 0,1,2,3)
local FULL_SW = 0x55
local FULL_SP = 0xAA
local FULL_AX = 0xFF

-- ── Bit helpers ────────────────────────────────────────────────────────────
-- Shorter aliases for the LuaJIT bitop library functions used throughout.
local band, bor, bnot, lshift, rshift =
    bit.band, bit.bor, bit.bnot, bit.lshift, bit.rshift

-- Board layout (packed into one uint32):
--   Rack 0 occupies bits  0.. 7
--   Rack 1 occupies bits  8..15
--   Rack 2 occupies bits 16..23
--   Rack 3 occupies bits 24..31
-- Within each 8-bit rack value:
--   Slot 0 (bottom) = bits 0..1
--   Slot 1          = bits 2..3
--   Slot 2          = bits 4..5
--   Slot 3 (top)    = bits 6..7

-- Read a single slot's weapon code (0–3) from a rack's 8-bit value.
local function getSlot(rack, s)
    return band(rshift(rack, s * 2), SLOT_MASK)
end

-- Return a new rack value with slot s set to weapon code v.
local function setSlot(rack, s, v)
    return bor(band(rack, bnot(lshift(SLOT_MASK, s * 2))), lshift(v, s * 2))
end

-- Read one rack's 8-bit value from the full 32-bit board integer.
local function getRack(board, r)
    return band(rshift(board, r * 8), RACK_MASK)
end

-- Return a new board integer with rack r replaced by the given 8-bit value.
local function setRack(board, r, rack)
    return bor(band(board, bnot(lshift(RACK_MASK, r * 8))),
               lshift(band(rack, RACK_MASK), r * 8))
end

-- Find the topmost occupied slot in a rack.
-- Returns (slot_index, weapon_code), or (-1, 0) if the rack is empty.
-- Slot 3 is checked first because it is the highest position.
local function rackTop(rack)
    for s = 3, 0, -1 do
        local w = getSlot(rack, s)
        if w ~= 0 then return s, w end
    end
    return -1, 0
end

-- ── Pack/unpack ────────────────────────────────────────────────────────────
-- The UI stores weapons in a plain 2D Lua table (grid[rack][slot]).
-- These helpers convert between that table and the packed board integer
-- used by the solver.

-- grid[r][s]: r = 0..3 (rack index), s = 0..3 (slot; 0=bottom, 3=top)
-- weapon value at each cell: 0=Empty, 1=Sword, 2=Spear, 3=Axe

local function gridToBoard(grid)
    local b = 0
    for r = 0, 3 do
        local rack = 0
        for s = 0, 3 do
            rack = bor(rack, lshift(grid[r][s], s * 2))
        end
        b = bor(b, lshift(rack, r * 8))
    end
    return b
end

-- ── Goal check ─────────────────────────────────────────────────────────────
-- The puzzle is solved when:
--   - Exactly 1 rack is completely empty (all 4 slots = 0)
--   - The other 3 racks are each filled with one weapon type only
--     (one full Sword rack, one full Spear rack, one full Axe rack)
-- "seen" is a 3-bit flags integer: bit 0=Sword present, bit 1=Spear, bit 2=Axe.
-- All three must be set (seen == 7) with exactly one empty rack.
local function isGoal(board)
    local nEmpty, seen = 0, 0
    for r = 0, 3 do
        local rack = getRack(board, r)
        if     rack == 0       then nEmpty = nEmpty + 1
        elseif rack == FULL_SW then seen = bor(seen, 1)
        elseif rack == FULL_SP then seen = bor(seen, 2)
        elseif rack == FULL_AX then seen = bor(seen, 4)
        else   return false   -- rack has mixed or partial weapons — not solved
        end
    end
    return nEmpty == 1 and seen == 7
end

-- ── Validation ─────────────────────────────────────────────────────────────
-- Called before the solver runs. Returns (true) or (nil, error_string).
-- Two rules:
--   1. Each weapon type must appear exactly 4 times across all racks.
--   2. Within each rack, weapons must be contiguous from the bottom
--      (no empty slot under a weapon — that is physically impossible).
local function validate(grid)
    local counts = { [1]=0, [2]=0, [3]=0 }
    for r = 0, 3 do
        local sawEmpty = false
        -- Scan bottom-to-top (slot 0→3): if a weapon appears after an empty slot,
        -- there is a gap beneath it which is physically impossible in-game.
        for s = 0, 3 do
            local w = grid[r][s]
            if w == 0 then
                sawEmpty = true
            elseif sawEmpty then
                return nil, string.format(
                    'Rack %d has empty slot below a weapon. Weapons must be stacked from the bottom.', r + 1)
            end
            if w >= 1 and w <= 3 then counts[w] = counts[w] + 1 end
        end
    end
    for w = 1, 3 do
        if counts[w] ~= 4 then
            return nil, string.format('%s: have %d, need exactly 4', WEAPON_NAMES[w], counts[w])
        end
    end
    return true
end

-- ── Solver (forward BFS) ───────────────────────────────────────────────────
-- BFS explores board states level by level (one move at a time), so the
-- first path it finds to a goal state is guaranteed to be the shortest.
--
-- State representation: a single 32-bit integer (see board layout above).
-- visited table: maps board integer → { parent board, src rack, dst rack, weapon }
--   The parent chain lets us reconstruct the full move sequence at the end.
--
-- A move is legal when:
--   - src rack has at least one weapon (rack is not empty)
--   - dst rack is either empty OR its top weapon matches src's top weapon type
--   - dst rack has at least one empty slot (is not full)
local function solve(grid)
    local ok, err = validate(grid)
    if not ok then return nil, err end

    local start = gridToBoard(grid)
    if isGoal(start) then return {}, nil end   -- already solved, no moves needed

    -- visited[state] = { parent=board_int, src=1-based rack, dst=1-based rack, code=weapon }
    -- The start state's parent points to itself — that is the loop-termination sentinel.
    local visited = { [start] = { parent = start } }
    local queue   = { start }
    local head, tail = 1, 2    -- head = next to dequeue, tail = next write position

    while head < tail do
        local cur = queue[head]; head = head + 1

        for src = 0, 3 do
            local srcRack          = getRack(cur, src)
            local srcTop, srcCode = rackTop(srcRack)
            if srcTop >= 0 then   -- src rack has weapons to move
                for dst = 0, 3 do
                    if dst ~= src then
                        local dstRack          = getRack(cur, dst)
                        local dstTop, dstCode = rackTop(dstRack)

                        -- Determine which slot the incoming weapon would land in.
                        local dstPlace
                        if dstTop < 0 then
                            dstPlace = 0          -- empty rack: lands at slot 0 (bottom)
                        elseif dstTop < 3 then
                            dstPlace = dstTop + 1  -- stack on top of existing weapons
                        else
                            dstPlace = -1         -- rack is full — cannot place
                        end

                        -- Move is legal only if destination has room AND type matches (or is empty).
                        if dstPlace >= 0 and (dstTop < 0 or dstCode == srcCode) then
                            -- Build the new board state after this move.
                            local newSrc = setSlot(srcRack, srcTop, 0)       -- remove from src
                            local newDst = setSlot(dstRack, dstPlace, srcCode) -- place on dst
                            local nxt     = setRack(cur, src, newSrc)
                            nxt           = setRack(nxt, dst, newDst)

                            if not visited[nxt] then
                                visited[nxt] = { parent=cur, src=src+1, dst=dst+1, code=srcCode }
                                if isGoal(nxt) then
                                    -- Walk the parent chain backward, appending moves, then reverse.
                                    local moves = {}
                                    local node = nxt
                                    while true do
                                        local info = visited[node]
                                        if info.parent == node then break end
                                        table.insert(moves, { src=info.src, dst=info.dst, code=info.code })
                                        node = info.parent
                                    end
                                    -- reverse in place (BFS traces back from goal to start)
                                    local lo, hi = 1, #moves
                                    while lo < hi do
                                        moves[lo], moves[hi] = moves[hi], moves[lo]
                                        lo = lo + 1
                                        hi = hi - 1
                                    end
                                    return moves, nil
                                end
                                queue[tail] = nxt; tail = tail + 1
                            end
                        end
                    end
                end
            end
        end
    end

    return nil, 'No solution found'
end

-- ── UI State ───────────────────────────────────────────────────────────────
-- grid[r][s]: r=0..3 rack (left=0, right=3), s=0..3 slot (bottom=0, top=3)
-- All slots start as Empty (0).
local grid = {}
for r = 0, 3 do
    grid[r] = { [0]=0, [1]=0, [2]=0, [3]=0 }
end

local resultMoves = nil   -- table of {src, dst, code} once solved; {} if already solved
local resultError = nil   -- string if validation or solver failed
local isOpen      = true  -- controls whether the window is visible
local running     = true  -- controls the main loop; set false to exit cleanly

-- Cached ImGui constants (avoids per-frame userdata allocations in render()).
local WIN_SIZE   = ImVec2(590, 520)
local TBL_FLAGS  = bor(ImGuiTableFlags.Borders, ImGuiTableFlags.SizingFixedFit)
local COL_GREY   = ImVec4(0.60, 0.60, 0.60, 1.00)
local COL_GREEN  = ImVec4(0.40, 1.00, 0.40, 1.00)
local COL_RED    = ImVec4(1.00, 0.40, 0.40, 1.00)
local COL_ERR    = ImVec4(1.00, 0.30, 0.30, 1.00)

-- Display colors for each weapon type (used for text in combos and move list).
local W_COLORS = {
    [0] = ImVec4(0.45, 0.45, 0.45, 0.70),  -- Empty: grey
    [1] = ImVec4(0.55, 0.75, 1.00, 1.00),  -- Sword: blue
    [2] = ImVec4(0.35, 0.90, 0.45, 1.00),  -- Spear: green
    [3] = ImVec4(1.00, 0.60, 0.20, 1.00),  -- Axe:   orange
}

-- Row labels displayed in the leftmost column of the input table.
-- displayRow 0 = top of rack (slot 3), displayRow 3 = bottom (slot 0).
local ROW_LABELS = { 'Top', '2nd', '3rd', 'Bot' }

-- ── Rack summary ───────────────────────────────────────────────────────────
-- Returns a one-line status string for rack r shown beneath the input grid.
-- Examples: "Empty", "Sword (2/4)", "Sword [done]", "Mixed"
local function rackSummary(r)
    local first, count, mixed = -1, 0, false
    local sawEmpty, hasGap = false, false
    for s = 0, 3 do
        local w = grid[r][s]
        if w == 0 then
            sawEmpty = true
        else
            if sawEmpty then hasGap = true end
            count = count + 1
            if first < 0 then first = w
            elseif w ~= first then mixed = true end
        end
    end
    if hasGap then return 'Gap!'
    elseif count == 0 then return 'Empty'
    elseif mixed  then return 'Mixed'
    elseif count == 4 then return WEAPON_NAMES[first] .. ' [done]'
    else return WEAPON_NAMES[first] .. ' (' .. count .. '/4)'
    end
end

-- ── Render ─────────────────────────────────────────────────────────────────
-- Called by MQ every frame. Draws the ImGui window.
local function render()
    if not isOpen then return end

    ImGui.SetNextWindowSize(WIN_SIZE, ImGuiCond.FirstUseEver)
    local open, draw = ImGui.Begin('Weapon Rack Solver##WRS', true)
    if not open then
        isOpen = false
        running = false
        ImGui.End()
        return
    end

    if not draw then ImGui.End() return end

    local style = ImGui.GetStyle()
    local labelWidth = ImGui.CalcTextSize('Bot') + style.CellPadding.x * 2
    local headerWidth = ImGui.CalcTextSize('Rack 1')
    local comboWidth = ImGui.CalcTextSize('Empty') + style.FramePadding.x * 2 + ImGui.GetFrameHeight()
    local rackWidth = math.max(headerWidth, comboWidth) + style.CellPadding.x * 2

    -- ── Input grid ──
    -- The table has 5 columns: a row-label column plus one per rack.
    -- Rows run Top → Bottom so the display matches how the racks look in game.
    ImGui.Text('Enter rack contents (match what you see in game)')
    ImGui.Spacing()

    if ImGui.BeginTable('##input', 5, TBL_FLAGS) then
        ImGui.TableSetupColumn('', ImGuiTableColumnFlags.WidthFixed, labelWidth)
        for r = 1, 4 do
            ImGui.TableSetupColumn('Rack ' .. r, ImGuiTableColumnFlags.WidthFixed, rackWidth)
        end
        ImGui.TableHeadersRow()

        -- displayRow 0 → slot 3 (top of rack), displayRow 3 → slot 0 (bottom)
        for displayRow = 0, 3 do
            local s = 3 - displayRow
            ImGui.TableNextRow()

            ImGui.TableNextColumn()
            ImGui.TextDisabled(ROW_LABELS[displayRow + 1])

            for r = 0, 3 do
                ImGui.TableNextColumn()
                local w = grid[r][s]
                local lbl = string.format('##r%ds%d', r, s)

                -- The combo preview text is colored by weapon type for quick scanning.
                ImGui.PushStyleColor(ImGuiCol.Text, W_COLORS[w])
                ImGui.SetNextItemWidth(-1)
                if ImGui.BeginCombo(lbl, WEAPON_NAMES[w]) then
                    ImGui.PopStyleColor()
                    for code = 0, 3 do
                        ImGui.PushStyleColor(ImGuiCol.Text, W_COLORS[code])
                        local _, pressed = ImGui.Selectable(WEAPON_NAMES[code], w == code)
                        if pressed and code ~= w then
                            grid[r][s] = code
                            resultMoves = nil
                            resultError = nil
                        end
                        if w == code then ImGui.SetItemDefaultFocus() end
                        ImGui.PopStyleColor()
                    end
                    ImGui.EndCombo()
                else
                    ImGui.PopStyleColor()
                end
            end
        end
        ImGui.EndTable()
    end

    -- ── Rack summaries ──
    -- One-line status per rack shown beneath the grid.
    -- Grey = unknown/partial, Green = complete, Red = mixed types.
    ImGui.Spacing()
    for r = 0, 3 do
        if r > 0 then ImGui.SameLine(0, style.ItemSpacing.x * 2) end
        local summary = rackSummary(r)
        local col = COL_GREY
        if summary:find('%[done%]') then col = COL_GREEN end
        if summary == 'Mixed' or summary == 'Gap!' then col = COL_RED end
        ImGui.TextColored(col, string.format('R%d: %s', r + 1, summary))
    end

    ImGui.Spacing()
    ImGui.Separator()
    ImGui.Spacing()

    -- ── Buttons ──
    -- Solve: validates input, runs BFS, stores result.
    -- Clear: resets all slots to Empty and clears any displayed result.
    if ImGui.Button('  Solve  ') then
        local ok, a, b = pcall(solve, grid)
        if ok then
            resultMoves, resultError = a, b
        else
            resultMoves, resultError = nil, 'Internal error: ' .. tostring(a)
        end
    end
    ImGui.SameLine()
    if ImGui.Button('  Clear  ') then
        for r = 0, 3 do
            for s = 0, 3 do grid[r][s] = 0 end
        end
        resultMoves = nil
        resultError = nil
    end

    local counts = { [1]=0, [2]=0, [3]=0 }
    for r = 0, 3 do
        for s = 0, 3 do
            local w = grid[r][s]
            if w >= 1 and w <= 3 then counts[w] = counts[w] + 1 end
        end
    end
    for code = 1, 3 do
        ImGui.SameLine(0, style.ItemSpacing.x * 2)
        ImGui.AlignTextToFramePadding()
        local col = COL_GREY
        if counts[code] == 4 then col = COL_GREEN
        elseif counts[code] > 4 then col = COL_RED end
        ImGui.TextColored(col, string.format('%s: %d/4', WEAPON_NAMES[code], counts[code]))
    end

    ImGui.Spacing()
    ImGui.Separator()
    ImGui.Spacing()

    -- ── Results ──
    -- Three states: error (red), solved with 0 moves, solved with N moves.
    -- Each move line is colored by the weapon type being moved.
    if resultError then
        ImGui.TextColored(COL_ERR, 'Error: ' .. resultError)

    elseif resultMoves then
        if #resultMoves == 0 then
            ImGui.TextColored(COL_GREEN, 'Already solved!')
        else
            ImGui.Text(string.format('Solution: %d move%s',
                #resultMoves, #resultMoves == 1 and '' or 's'))
            ImGui.Spacing()
            for i, move in ipairs(resultMoves) do
                local col  = W_COLORS[move.code]
                local line = string.format('%2d.  R%d  ->  R%d    (%s)',
                    i, move.src, move.dst, WEAPON_NAMES[move.code])
                ImGui.TextColored(col, line)
            end
        end

    else
        ImGui.TextDisabled('Enter the rack layout above, then click Solve.')
    end

    ImGui.End()
end

-- ── Main ───────────────────────────────────────────────────────────────────
-- Register the render function with MQ's ImGui system, then spin in a 100ms
-- loop. The loop keeps the script alive; /weaponrack toggles the window.
-- Closing the window via the X button also exits the loop cleanly.
mq.bind('/weaponrack', function()
    isOpen = not isOpen
end)

mq.imgui.init('WeaponRackSolver', render)

while running do
    mq.delay(100)
end

mq.imgui.destroy('WeaponRackSolver')
mq.unbind('/weaponrack')
