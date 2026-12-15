--[[
  WeaponRack - Weapon Rack Puzzle Solver
  Usage: /lua run WeaponRack

  Puzzle: 4 racks, up to 4 weapons each. Types are Sword, Spear, Axe (4 of each).
  Goal: one type per rack, one rack empty.

  Moves: only the exposed weapon (lowest filled row); place on an empty rack or a matching exposed weapon; never on a full rack.

  How to use:
  1. Click Scan to read the racks automatically, or enter the layout manually.
  2. Match the dropdowns to the racks you see (Top/2nd/3rd/Bot, Rack 1-4 left to right).
  3. Leave unused slots Empty.
  4. Click Solve and follow the steps, or Clear to start over.

  Commands:
  /weaponrack       toggle the window (X closes the window; script keeps running)
  /weaponrack end   exit the script
  /weaponrack debug toggle detailed debug messages (saved)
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

local RACK_COORDS = {
    [1] = { x = 1184.89, y = -379.04 },
    [2] = { x = 1184.66, y = -330.10 },
    [3] = { x = 1011.02, y = -375.51 },
    [4] = { x = 1010.84, y = -326.46 },
}

local SWITCH_WEAPON = {
    OBJ_MANOR_SWORD = 1,
    OBJ_MANOR_SPEAR = 2,
    OBJ_MANOR_AXE   = 3,
}

local COL_GREY  = ImVec4(0.60, 0.60, 0.60, 1.00)
local COL_GREEN = ImVec4(0.40, 1.00, 0.40, 1.00)
local COL_RED   = ImVec4(1.00, 0.40, 0.40, 1.00)
local W_COLORS  = {
    [0] = ImVec4(0.45, 0.45, 0.45, 0.70),
    [1] = ImVec4(0.55, 0.75, 1.00, 1.00),
    [2] = ImVec4(0.35, 0.90, 0.45, 1.00),
    [3] = ImVec4(1.00, 0.60, 0.20, 1.00),
}

-- grid[rack][slot]: rack 1-4 left to right, slot 1=top .. 4=bottom (bottom is exposed/accessible)
local grid = {}
for rack = 1, 4 do
    grid[rack] = { 0, 0, 0, 0 }
end

local resultMoves  = nil
local resultError  = nil
local solvedBoard  = nil
local currentStep  = 1
local autoAdvance  = true
local lastAutoScan = 0
local isOpen       = true
local running      = true
local wantSolve    = false
local wantClear    = false
local wantScan     = false
local stowedWeapon = nil
local stowedBag    = nil
local stowedSlot   = nil
local rackSummaries = nil
local weaponCounts = nil
local stowOnScan   = false
local stowConfirmed = false
local weaponSwitchIds = nil
local pauseOnScan  = false
local pausedByScript = false
local wantSave     = false
local wantRefresh  = false
local debugMode    = false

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

-- Returns topSlot, topWeapon (or 0, 0 if empty). Slot 4 is the exposed/accessible one.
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
            else
                if sawEmpty then
                    return nil, 'Rack ' .. rack .. ' has an empty slot above a weapon'
                end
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

local function applyMoves(board, moves, count)
    local result = board
    for index = 1, count do
        result = applyMove(result, moves[index].src, moves[index].dst)
    end
    return result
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

local function refreshSummaries()
    local summaries = {}
    local counts = { [1] = 0, [2] = 0, [3] = 0 }
    for rack = 1, 4 do
        summaries[rack] = rackSummary(rack)
        for slot = 1, 4 do
            local weapon = grid[rack][slot]
            if weapon >= 1 and weapon <= 3 then counts[weapon] = counts[weapon] + 1 end
        end
    end
    rackSummaries = summaries
    weaponCounts = counts
end

local function logMessage(line)
    print(line)
end

local function logDebug(line)
    if debugMode then print(line) end
end

local function settingsFile()
    return 'WeaponRack_' .. (mq.TLO.EverQuest.Server() or 'Unknown') .. '_' .. (mq.TLO.Me.Name() or 'Unknown') .. '.lua'
end

local function loadSettings()
    local configData = loadfile(mq.configDir .. '/' .. settingsFile())
    if not configData then return end
    local settings = configData()
    if type(settings) ~= 'table' then return end
    autoAdvance   = settings.autoAdvance ~= false
    pauseOnScan   = settings.pauseOnScan == true
    stowOnScan    = settings.stowOnScan == true
    stowConfirmed = settings.stowConfirmed == true
    debugMode     = settings.debugMode == true
end

local function saveSettings()
    mq.pickle(settingsFile(), {
        autoAdvance   = autoAdvance,
        pauseOnScan   = pauseOnScan,
        stowOnScan    = stowOnScan,
        stowConfirmed = stowConfirmed,
        debugMode     = debugMode,
    })
end

local function addWeaponSwitch(switch, rackWeapons)
    local weapon = SWITCH_WEAPON[switch.Name() or '']
    if not weapon then return false end

    local x, y, z = switch.X(), switch.Y(), switch.Z()
    local bestRack, bestDist = nil, 10 * 10
    for rack = 1, 4 do
        local coord = RACK_COORDS[rack]
        local dx, dy = x - coord.x, y - coord.y
        local dist = dx * dx + dy * dy
        if dist < bestDist then
            bestDist = dist
            bestRack = rack
        end
    end
    if not bestRack then return false end

    local list = rackWeapons[bestRack]
    list[#list + 1] = { weapon = weapon, z = z }
    return true
end

local function scanSwitches(firstId, lastId)
    local rackWeapons = { {}, {}, {}, {} }
    local foundIds = {}
    for id = firstId, lastId do
        local switch = mq.TLO.Switch(id)
        if switch and switch.ID() and addWeaponSwitch(switch, rackWeapons) then
            foundIds[#foundIds + 1] = id
        end
    end
    if #foundIds > 0 then weaponSwitchIds = foundIds end
    return rackWeapons
end

local function collectRackWeapons()
    if not weaponSwitchIds then return scanSwitches(0, 1500) end

    if #weaponSwitchIds == 12 then
        local rackWeapons = { {}, {}, {}, {} }
        local cacheValid = true
        for _, id in ipairs(weaponSwitchIds) do
            local switch = mq.TLO.Switch(id)
            if not (switch and switch.ID() and addWeaponSwitch(switch, rackWeapons)) then
                cacheValid = false
                break
            end
        end
        if cacheValid then return rackWeapons end
    end

    return scanSwitches(math.max(0, weaponSwitchIds[1] - 50), weaponSwitchIds[#weaponSwitchIds] + 50)
end

local function readBoardFromGame()
    local rackWeapons = collectRackWeapons()
    local foundAny = #rackWeapons[1] + #rackWeapons[2] + #rackWeapons[3] + #rackWeapons[4] > 0

    if not foundAny then
        return nil, 'No weapons found on the racks. Start the event first.'
    end

    local board = {}
    local overfullRacks = {}
    for rack = 1, 4 do
        local list = rackWeapons[rack]
        table.sort(list, function(first, second) return first.z > second.z end)
        if #list > 4 then
            overfullRacks[#overfullRacks + 1] = rack
        else
            board[rack] = { 0, 0, 0, 0 }
            for slot = 1, #list do
                board[rack][slot] = list[slot].weapon
            end
        end
    end

    if #overfullRacks > 0 then
        return nil, 'More than 4 weapons on rack ' .. table.concat(overfullRacks, ', ') .. '.'
    end

    return board
end

-- Looks at mainhand/cursor for a puzzle weapon, so a validate() count mismatch can name it.
local function describeHeldWeapon()
    local held = mq.TLO.Me.Inventory('mainhand')
    local heldName = held and held() and held.Name()
    if not heldName then
        local cursor = mq.TLO.Cursor
        heldName = cursor and cursor() and cursor.Name()
    end
    if not heldName then return nil end

    for weapon = 1, 3 do
        if heldName == 'Manor ' .. WEAPON_NAMES[weapon] then
            return heldName, WEAPON_NAMES[weapon]
        end
    end
    return nil
end

local function findFreeBagSlot(minSize)
    for bag = 1, mq.TLO.Me.NumBagSlots() or 0 do
        local bagItem = mq.TLO.Me.Inventory('pack' .. bag)
        if bagItem and bagItem() then
            local capacity = bagItem.SizeCapacity()
            if not minSize or (capacity and capacity >= minSize) then
                local size = bagItem.Container()
                if size and size > 0 then
                    for slot = 1, size do
                        local inner = bagItem.Item(slot)
                        if not inner or not inner() then return bag, slot end
                    end
                end
            end
        end
    end
    return nil, nil
end

local function findBagItem(name)
    for bag = 1, mq.TLO.Me.NumBagSlots() or 0 do
        local bagItem = mq.TLO.Me.Inventory('pack' .. bag)
        for slot = 1, bagItem.Container() or 0 do
            if bagItem.Item(slot).Name() == name then return bag, slot end
        end
    end
    return nil, nil
end

local function unequipMainhand()
    local inv = mq.TLO.Me.Inventory('mainhand')
    if not inv or not inv() then return end
    local name = inv.Name()
    local size = inv.Size()

    if stowedWeapon then
        logMessage('[WeaponRack] not stowing ' .. name .. ': ' .. stowedWeapon .. ' is already stowed; click Clear first')
        return
    end
    if describeHeldWeapon() then
        logMessage('[WeaponRack] not stowing ' .. name .. ': it is a puzzle weapon, put it on a rack')
        return
    end
    if mq.TLO.Cursor() then
        logMessage('[WeaponRack] could not stow ' .. name .. ': cursor is not empty')
        return
    end

    local freeBag, freeSlot = findFreeBagSlot(size)
    if not freeBag then
        logMessage('[WeaponRack] could not stow ' .. name .. ': no free bag slot large enough')
        return
    end

    mq.cmd('/itemnotify mainhand leftmouseup')
    mq.delay(2000, function() return mq.TLO.Cursor() ~= nil end)
    if not mq.TLO.Cursor() then
        logMessage('[WeaponRack] failed to pick up ' .. name .. ' from your main hand')
        return
    end

    mq.cmdf('/itemnotify in pack%d %d leftmouseup', freeBag, freeSlot)
    mq.delay(2000, function() return mq.TLO.Cursor() == nil end)
    if mq.TLO.Cursor() then
        mq.cmd('/itemnotify mainhand leftmouseup')
        mq.delay(2000, function() return mq.TLO.Cursor() == nil end)
        if mq.TLO.Cursor() then
            logMessage('[WeaponRack] failed to stow ' .. name .. '; it is still on your cursor')
        else
            logMessage('[WeaponRack] failed to stow ' .. name .. '; put it back in your main hand')
        end
        return
    end
    logMessage('[WeaponRack] stowed ' .. name .. ' in pack' .. freeBag .. ' slot ' .. freeSlot)
    stowedWeapon = name
    stowedBag = freeBag
    stowedSlot = freeSlot
end

local function reequipMainhand()
    if not stowedWeapon then return end
    local name = stowedWeapon
    local whereStowed = ' (in pack' .. stowedBag .. ' slot ' .. stowedSlot .. ')'
    if mq.TLO.Cursor() then
        logMessage('[WeaponRack] cannot re-equip ' .. name .. whereStowed .. ': cursor is not empty')
        return
    end
    local worn = mq.TLO.Me.Inventory('mainhand')
    if worn and worn() then
        logMessage('[WeaponRack] cannot re-equip ' .. name .. whereStowed .. ': main hand holds ' .. tostring(worn.Name()))
        return
    end

    local stowedItem = mq.TLO.Me.Inventory('pack' .. stowedBag).Item(stowedSlot)
    if stowedItem and stowedItem.Name() == name then
        mq.cmdf('/itemnotify in pack%d %d leftmouseup', stowedBag, stowedSlot)
    else
        local bag, slot = findBagItem(name)
        if not bag then
            logMessage('[WeaponRack] could not find ' .. name .. ' in your bags to re-equip')
            return
        end
        mq.cmdf('/itemnotify in pack%d %d leftmouseup', bag, slot)
    end
    mq.delay(2000, function() return mq.TLO.Cursor() ~= nil end)
    if not mq.TLO.Cursor() then
        logMessage('[WeaponRack] failed to pick up ' .. name .. whereStowed .. ' to re-equip')
        return
    end

    mq.cmd('/itemnotify mainhand leftmouseup')
    mq.delay(2000, function() return mq.TLO.Me.Inventory('mainhand').Name() == name end)
    local wornName = mq.TLO.Me.Inventory('mainhand').Name()
    if wornName == name then
        logMessage('[WeaponRack] re-equipped ' .. name)
        stowedWeapon = nil
        stowedBag = nil
        stowedSlot = nil
    else
        logMessage('[WeaponRack] re-equip did not take; main hand shows ' .. tostring(wornName or 'empty') .. ', expected ' .. name)
    end
end

local function pauseAutomation()
    if not mq.TLO.Plugin('mq2boxr').IsLoaded() then
        mq.cmd('/plugin mq2boxr load noauto')
        mq.delay(2000, function() return mq.TLO.Plugin('mq2boxr').IsLoaded() == true end)
        if not mq.TLO.Plugin('mq2boxr').IsLoaded() then
            logMessage('[WeaponRack] MQ2Boxr could not be loaded, so your automation was not paused')
            return
        end
    end

    local automation = mq.TLO.Boxr.Current()
    if not automation or automation == 'noop' then
        logMessage('[WeaponRack] no automation that MQ2Boxr supports is running, so nothing was paused')
        return
    end
    if automation ~= 'rgmercs.lua' and mq.TLO.Boxr.Paused() then return end

    mq.cmd('/boxr pause')
    pausedByScript = true
end

local function resumeAutomation()
    if not pausedByScript then return end
    pausedByScript = false
    mq.cmd('/boxr unpause')
end

local function scanRacks()
    resultMoves = nil
    resultError = nil
    solvedBoard = nil
    currentStep = 1
    weaponSwitchIds = nil

    local board, err = readBoardFromGame()
    if not board then
        resultError = err
        logDebug('[WeaponRack] ' .. err)
        return
    end

    grid = board
    refreshSummaries()
    local valid, validErr = validate(grid)
    if not valid then
        local heldName, heldType = describeHeldWeapon()
        if heldType then
            validErr = validErr .. '. You appear to be holding ' .. heldName
                .. ' (' .. heldType .. '); place it on a rack and scan again.'
        end
        resultError = validErr
        logDebug('[WeaponRack] validate failed: ' .. validErr)
        return
    end

    if pauseOnScan then pauseAutomation() end
    if stowOnScan then unequipMainhand() end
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
            local slot = displayRow + 1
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
                            wantRefresh = true
                            resultMoves = nil
                            resultError = nil
                            solvedBoard = nil
                            currentStep = 1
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
        local summary = rackSummaries[rack]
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
    ImGui.SameLine()
    if ImGui.Button('  Scan  ') then wantScan = true end
    ImGui.SameLine(0, 20)
    local autoAdvancePressed
    autoAdvance, autoAdvancePressed = ImGui.Checkbox('Auto-advance (reads the racks for you)', autoAdvance)
    if autoAdvancePressed then wantSave = true end

    for code = 1, 3 do
        ImGui.SameLine(0, style.ItemSpacing.x * 2)
        ImGui.AlignTextToFramePadding()
        local color = COL_GREY
        if weaponCounts[code] == 4 then color = COL_GREEN
        elseif weaponCounts[code] > 4 then color = COL_RED end
        ImGui.TextColored(color, WEAPON_NAMES[code] .. ': ' .. weaponCounts[code] .. '/4')
    end

    local pausePressed
    pauseOnScan, pausePressed = ImGui.Checkbox('Pause my automation on Scan', pauseOnScan)
    if pausePressed then wantSave = true end
    if ImGui.IsItemHovered() then
        ImGui.SetTooltip('Pauses CWTN plugins or RGMercs with /boxr on Scan and resumes them on Clear or exit.')
    end
    ImGui.SameLine(0, 20)

    local stowChecked = ImGui.Checkbox('Stow my weapon on Scan', stowOnScan)
    if stowChecked and not stowOnScan then
        if stowConfirmed then
            stowOnScan = true
            wantSave = true
        else
            ImGui.OpenPopup('Stow weapon on Scan?##WRSStow')
        end
    elseif not stowChecked and stowOnScan then
        stowOnScan = false
        wantSave = true
    end

    if ImGui.BeginPopupModal('Stow weapon on Scan?##WRSStow', nil, ImGuiWindowFlags.AlwaysAutoResize) then
        ImGui.Text('Scan will take the weapon out of your main hand and put it in a free bag slot,')
        ImGui.Text('so your hand is empty for the puzzle. Clear, /weaponrack end, or leaving the')
        ImGui.Text('zone puts it back.')
        ImGui.Spacing()
        if ImGui.Button('  Enable  ') then
            stowOnScan = true
            stowConfirmed = true
            wantSave = true
            ImGui.CloseCurrentPopup()
        end
        ImGui.SameLine()
        if ImGui.Button('  Cancel  ') then
            ImGui.CloseCurrentPopup()
        end
        ImGui.EndPopup()
    end

    ImGui.Spacing()
    ImGui.Separator()
    ImGui.Spacing()

    if resultError then
        ImGui.TextColored(ImVec4(1.00, 0.30, 0.30, 1.00), 'Error: ' .. resultError)
    elseif resultMoves then
        if #resultMoves == 0 then
            ImGui.TextColored(COL_GREEN, 'Already solved!')
        elseif currentStep > #resultMoves then
            ImGui.TextColored(COL_GREEN, 'All ' .. #resultMoves .. ' moves done!')
            ImGui.Spacing()
            if ImGui.Button('  Restart  ') then currentStep = 1 end
        else
            local move = resultMoves[currentStep]
            ImGui.Text('Step ' .. currentStep .. ' of ' .. #resultMoves .. ':')
            ImGui.SetWindowFontScale(1.5)
            ImGui.TextColored(W_COLORS[move.code],
                'Take ' .. WEAPON_NAMES[move.code] .. ' off Rack ' .. move.src .. ', put on Rack ' .. move.dst)
            ImGui.SetWindowFontScale(1.0)
            ImGui.Spacing()

            if currentStep > 1 then
                if ImGui.Button('  < Back  ') then currentStep = currentStep - 1 end
                ImGui.SameLine()
            end
            if ImGui.Button('  Done, Next step >  ') then currentStep = currentStep + 1 end
            ImGui.SameLine()
            if ImGui.Button('  Restart  ') then currentStep = 1 end
        end

        ImGui.Spacing()
        ImGui.Separator()
        ImGui.Spacing()
        ImGui.TextDisabled('Full list (current step marked):')
        for index, move in ipairs(resultMoves) do
            local line = index .. '.  R' .. move.src .. ' to R' .. move.dst
                .. '    (' .. WEAPON_NAMES[move.code] .. ')'
            if index < currentStep then
                ImGui.TextDisabled(line .. '  [done]')
            elseif index == currentStep then
                ImGui.TextColored(COL_GREEN, '>>  ' .. line)
            else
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
    if arg == 'debug' then
        debugMode = not debugMode
        wantSave = true
        print('[WeaponRack] debug messages ' .. (debugMode and 'on' or 'off'))
        return
    end
    isOpen = not isOpen
end)

loadSettings()
refreshSummaries()
mq.imgui.init('WeaponRackSolver', render)

while running do
    local zoneName = mq.TLO.Zone.ShortName() or ''
    if zoneName ~= '' and zoneName ~= 'poguile_mission' then
        print('\ar[WeaponRack]\ax Left the Affirmation of Zek instance. Exiting.')
        running = false
    end

    if wantRefresh then
        wantRefresh = false
        refreshSummaries()
    end

    if wantSolve then
        wantSolve = false
        local board = copyBoard(grid)
        local solveOk, solveResult, solveErr = pcall(solve, board)
        if boardKey(board) == boardKey(grid) then
            if solveOk then
                resultMoves, resultError = solveResult, solveErr
                solvedBoard = not solveErr and board or nil
                currentStep = 1
                if solveErr then logDebug('[WeaponRack] solve failed: ' .. solveErr) end
            else
                resultMoves, resultError, solvedBoard = nil, 'Internal error: ' .. tostring(solveResult), nil
                logDebug('[WeaponRack] ' .. resultError)
            end
        end
    end

    if wantClear then
        wantClear = false
        for rack = 1, 4 do
            for slot = 1, 4 do grid[rack][slot] = 0 end
        end
        refreshSummaries()
        resultMoves = nil
        resultError = nil
        solvedBoard = nil
        currentStep = 1
        reequipMainhand()
        resumeAutomation()
    end

    if wantSave then
        wantSave = false
        saveSettings()
    end

    if wantScan then
        wantScan = false
        scanRacks()
    end

    if autoAdvance and resultMoves and solvedBoard and currentStep <= #resultMoves
        and (mq.gettime() - lastAutoScan) >= 1000 and not describeHeldWeapon() then
        lastAutoScan = mq.gettime()
        local snapshotBoard, snapshotMoves, snapshotStep = solvedBoard, resultMoves, currentStep
        local actual = readBoardFromGame()
        if actual and solvedBoard == snapshotBoard and resultMoves == snapshotMoves and currentStep == snapshotStep then
            local expected = applyMoves(snapshotBoard, snapshotMoves, snapshotStep)
            if boardKey(actual) == boardKey(expected) then
                currentStep = currentStep + 1
                logDebug('[WeaponRack] auto-advance: step ' .. (currentStep - 1) .. ' detected complete')
            end
        end
    end

    mq.delay(100)
end

reequipMainhand()
resumeAutomation()

mq.imgui.destroy('WeaponRackSolver')
mq.unbind('/weaponrack')
