--[[
  WeaponRack - Weapon Rack Puzzle Solver
  Usage: /lua run WeaponRack

  Puzzle: 4 racks, up to 4 weapons each. Types are Sword, Spear, Axe (4 of each).
  Goal: one type per rack, one rack empty.

  Moves: only the top weapon; place on empty rack or same-type top; never on a full rack.

  How to use:
  1. Match the dropdowns to the racks you see (Top/2nd/3rd/Bot, Rack 1-4 left to right).
  2. Leave unused slots Empty.
  3. Click Solve and follow the steps, or Clear to start over.

  Commands:
  /weaponrack       toggle the window (X closes the window; script keeps running)
  /weaponrack end   exit the script
]]

local mq    = require('mq')
local ImGui = require('ImGui')
local bit   = require('bit')

if (mq.TLO.Zone.ShortName() or '') ~= 'poguile_mission' then
    print('\ar[WeaponRack]\ax Not in the Affirmation of Zek instance. Exiting.')
    mq.exit()
end

local WEAPON_NAMES = { [0] = 'Empty', [1] = 'Sword', [2] = 'Spear', [3] = 'Axe' }
local ROW_LABELS   = { 'Top', '2nd', '3rd', 'Bot' }

local COL_GREY  = ImVec4(0.60, 0.60, 0.60, 1.00)
local COL_GREEN = ImVec4(0.40, 1.00, 0.40, 1.00)
local COL_RED   = ImVec4(1.00, 0.40, 0.40, 1.00)
local W_COLORS  = {
    [0] = ImVec4(0.45, 0.45, 0.45, 0.70),
    [1] = ImVec4(0.55, 0.75, 1.00, 1.00),
    [2] = ImVec4(0.35, 0.90, 0.45, 1.00),
    [3] = ImVec4(1.00, 0.60, 0.20, 1.00),
}

-- grid[rack][slot]: rack 1-4 left to right, slot 1=bottom .. 4=top
local grid = {}
for rack = 1, 4 do
    grid[rack] = { 0, 0, 0, 0 }
end

local resultMoves = nil
local resultError = nil
local isOpen      = true
local running     = true
local wantSolve   = false
local wantClear   = false

local function copyBoard(board)
    local copy = {}
    for rack = 1, 4 do
        copy[rack] = { board[rack][1], board[rack][2], board[rack][3], board[rack][4] }
    end
    return copy
end

local function boardKey(board)
    return table.concat(board[1], ',') .. '|'
        .. table.concat(board[2], ',') .. '|'
        .. table.concat(board[3], ',') .. '|'
        .. table.concat(board[4], ',')
end

-- Returns topSlot, topWeapon (or 0, 0 if empty). Slot 4 is the top of the rack.
local function rackTop(board, rack)
    for slot = 4, 1, -1 do
        local weapon = board[rack][slot]
        if weapon ~= 0 then return slot, weapon end
    end
    return 0, 0
end

local function isGoal(board)
    local emptyCount, seen = 0, {}
    for rack = 1, 4 do
        local bottom = board[rack][1]
        if bottom == 0 then
            if board[rack][2] ~= 0 or board[rack][3] ~= 0 or board[rack][4] ~= 0 then
                return false
            end
            emptyCount = emptyCount + 1
        else
            for slot = 2, 4 do
                if board[rack][slot] ~= bottom then return false end
            end
            if seen[bottom] then return false end
            seen[bottom] = true
        end
    end
    return emptyCount == 1 and seen[1] and seen[2] and seen[3]
end

local function validate(board)
    local counts = { [1] = 0, [2] = 0, [3] = 0 }
    for rack = 1, 4 do
        local sawEmpty = false
        for slot = 1, 4 do
            local weapon = board[rack][slot]
            if weapon == 0 then
                sawEmpty = true
            elseif sawEmpty then
                return nil, 'Rack ' .. rack .. ' has empty slot below a weapon. Stack from the bottom.'
            elseif weapon >= 1 and weapon <= 3 then
                counts[weapon] = counts[weapon] + 1
            end
        end
    end
    for weapon = 1, 3 do
        if counts[weapon] ~= 4 then
            return nil, WEAPON_NAMES[weapon] .. ': have ' .. counts[weapon] .. ', need exactly 4'
        end
    end
    return true
end

local function applyMove(board, fromRack, toRack)
    local nextBoard = copyBoard(board)
    local fromSlot, weapon = rackTop(nextBoard, fromRack)
    local toSlot = rackTop(nextBoard, toRack)
    nextBoard[fromRack][fromSlot] = 0
    nextBoard[toRack][toSlot + 1] = weapon
    return nextBoard, weapon
end

local function solve(board)
    local valid, validErr = validate(board)
    if not valid then return nil, validErr end
    if isGoal(board) then return {}, nil end

    local startKey = boardKey(board)
    local visited = { [startKey] = { parent = startKey } }
    local queue = { board }
    local keys = { startKey }
    local head = 1

    while head <= #queue do
        local current = queue[head]
        local currentKey = keys[head]
        head = head + 1

        for fromRack = 1, 4 do
            local fromSlot, fromWeapon = rackTop(current, fromRack)
            if fromSlot > 0 then
                for toRack = 1, 4 do
                    if toRack ~= fromRack then
                        local toSlot, toWeapon = rackTop(current, toRack)
                        local canPlace = toSlot < 4 and (toSlot == 0 or toWeapon == fromWeapon)
                        if canPlace then
                            local nextBoard, weapon = applyMove(current, fromRack, toRack)
                            local nextKey = boardKey(nextBoard)
                            if not visited[nextKey] then
                                visited[nextKey] = {
                                    parent = currentKey,
                                    fromRack = fromRack,
                                    toRack = toRack,
                                    weapon = weapon,
                                }
                                if isGoal(nextBoard) then
                                    local moves = {}
                                    local node = nextKey
                                    while true do
                                        local info = visited[node]
                                        if info.parent == node then break end
                                        moves[#moves + 1] = {
                                            src = info.fromRack,
                                            dst = info.toRack,
                                            code = info.weapon,
                                        }
                                        node = info.parent
                                    end
                                    local left, right = 1, #moves
                                    while left < right do
                                        moves[left], moves[right] = moves[right], moves[left]
                                        left = left + 1
                                        right = right - 1
                                    end
                                    return moves, nil
                                end
                                queue[#queue + 1] = nextBoard
                                keys[#keys + 1] = nextKey
                            end
                        end
                    end
                end
            end
        end
    end

    return nil, 'No solution found. Double-check the rack layout in-game.'
end

local function rackSummary(rack)
    local firstWeapon, weaponCount, mixed = 0, 0, false
    local sawEmpty, hasGap = false, false
    for slot = 1, 4 do
        local weapon = grid[rack][slot]
        if weapon == 0 then
            sawEmpty = true
        else
            if sawEmpty then hasGap = true end
            weaponCount = weaponCount + 1
            if firstWeapon == 0 then
                firstWeapon = weapon
            elseif weapon ~= firstWeapon then
                mixed = true
            end
        end
    end
    if hasGap then return 'Gap!' end
    if weaponCount == 0 then return 'Empty' end
    if mixed then return 'Mixed' end
    if weaponCount == 4 then return WEAPON_NAMES[firstWeapon] .. ' [done]' end
    return WEAPON_NAMES[firstWeapon] .. ' (' .. weaponCount .. '/4)'
end

local function render()
    if not isOpen then return end

    ImGui.SetNextWindowSize(ImVec2(590, 520), ImGuiCond.FirstUseEver)
    local open, draw = ImGui.Begin('Weapon Rack Solver##WRS', isOpen)
    if not open then
        isOpen = false
        ImGui.End()
        return
    end
    if not draw then ImGui.End() return end

    local style = ImGui.GetStyle()
    local labelWidth = ImGui.CalcTextSize('Bot') + style.CellPadding.x * 2
    local headerWidth = ImGui.CalcTextSize('Rack 1')
    local comboWidth = ImGui.CalcTextSize('Empty') + style.FramePadding.x * 2 + ImGui.GetFrameHeight()
    local rackWidth = math.max(headerWidth, comboWidth) + style.CellPadding.x * 2

    ImGui.Text('Enter rack contents (match what you see in game)')
    ImGui.Spacing()

    if ImGui.BeginTable('##input', 5, bit.bor(ImGuiTableFlags.Borders, ImGuiTableFlags.SizingFixedFit)) then
        ImGui.TableSetupColumn('', ImGuiTableColumnFlags.WidthFixed, labelWidth)
        for rack = 1, 4 do
            ImGui.TableSetupColumn('Rack ' .. rack, ImGuiTableColumnFlags.WidthFixed, rackWidth)
        end
        ImGui.TableHeadersRow()

        for displayRow = 0, 3 do
            local slot = 4 - displayRow
            ImGui.TableNextRow()
            ImGui.TableNextColumn()
            ImGui.TextDisabled(ROW_LABELS[displayRow + 1])

            for rack = 1, 4 do
                ImGui.TableNextColumn()
                local weapon = grid[rack][slot]
                local label = '##r' .. rack .. 's' .. slot

                ImGui.PushStyleColor(ImGuiCol.Text, W_COLORS[weapon])
                ImGui.SetNextItemWidth(-1)
                if ImGui.BeginCombo(label, WEAPON_NAMES[weapon]) then
                    ImGui.PopStyleColor()
                    for code = 0, 3 do
                        ImGui.PushStyleColor(ImGuiCol.Text, W_COLORS[code])
                        local _, pressed = ImGui.Selectable(WEAPON_NAMES[code], weapon == code)
                        if pressed and code ~= weapon then
                            grid[rack][slot] = code
                            resultMoves = nil
                            resultError = nil
                        end
                        if weapon == code then ImGui.SetItemDefaultFocus() end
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

    ImGui.Spacing()
    for rack = 1, 4 do
        if rack > 1 then ImGui.SameLine(0, style.ItemSpacing.x * 2) end
        local summary = rackSummary(rack)
        local color = COL_GREY
        if summary:find('%[done%]') then color = COL_GREEN end
        if summary == 'Mixed' or summary == 'Gap!' then color = COL_RED end
        ImGui.TextColored(color, 'R' .. rack .. ': ' .. summary)
    end

    ImGui.Spacing()
    ImGui.Separator()
    ImGui.Spacing()

    if ImGui.Button('  Solve  ') then wantSolve = true end
    ImGui.SameLine()
    if ImGui.Button('  Clear  ') then wantClear = true end

    local counts = { [1] = 0, [2] = 0, [3] = 0 }
    for rack = 1, 4 do
        for slot = 1, 4 do
            local weapon = grid[rack][slot]
            if weapon >= 1 and weapon <= 3 then counts[weapon] = counts[weapon] + 1 end
        end
    end
    for code = 1, 3 do
        ImGui.SameLine(0, style.ItemSpacing.x * 2)
        ImGui.AlignTextToFramePadding()
        local color = COL_GREY
        if counts[code] == 4 then color = COL_GREEN
        elseif counts[code] > 4 then color = COL_RED end
        ImGui.TextColored(color, WEAPON_NAMES[code] .. ': ' .. counts[code] .. '/4')
    end

    ImGui.Spacing()
    ImGui.Separator()
    ImGui.Spacing()

    if resultError then
        ImGui.TextColored(ImVec4(1.00, 0.30, 0.30, 1.00), 'Error: ' .. resultError)
    elseif resultMoves then
        if #resultMoves == 0 then
            ImGui.TextColored(COL_GREEN, 'Already solved!')
        else
            local plural = #resultMoves == 1 and '' or 's'
            ImGui.Text('Solution: ' .. #resultMoves .. ' move' .. plural)
            ImGui.Spacing()
            for index, move in ipairs(resultMoves) do
                local line = index .. '.  R' .. move.src .. ' to R' .. move.dst
                    .. '    (' .. WEAPON_NAMES[move.code] .. ')'
                ImGui.TextColored(W_COLORS[move.code], line)
            end
        end
    else
        ImGui.TextDisabled('Enter the rack layout above, then click Solve.')
    end

    ImGui.End()
end

mq.bind('/weaponrack', function(arg)
    if arg == 'end' then
        running = false
        return
    end
    isOpen = not isOpen
end)

mq.imgui.init('WeaponRackSolver', render)

while running do
    local zoneName = mq.TLO.Zone.ShortName() or ''
    if zoneName ~= '' and zoneName ~= 'poguile_mission' then
        print('\ar[WeaponRack]\ax Left the Affirmation of Zek instance. Exiting.')
        running = false
    end

    if wantSolve then
        wantSolve = false
        local board = copyBoard(grid)
        local solveOk, solveResult, solveErr = pcall(solve, board)
        if boardKey(board) == boardKey(grid) then
            if solveOk then
                resultMoves, resultError = solveResult, solveErr
            else
                resultMoves, resultError = nil, 'Internal error: ' .. tostring(solveResult)
            end
        end
    end

    if wantClear then
        wantClear = false
        for rack = 1, 4 do
            for slot = 1, 4 do grid[rack][slot] = 0 end
        end
        resultMoves = nil
        resultError = nil
    end

    mq.delay(100)
end

mq.imgui.destroy('WeaponRackSolver')
mq.unbind('/weaponrack')
