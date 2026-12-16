--[[
  WeaponRack - Weapon Rack Puzzle Solver
  Usage: /lua run WeaponRack
  Requires: MQ2Nav with a mesh for the zone, only for Auto mode

  Puzzle: 4 racks, up to 4 weapons each. Types are Sword, Spear, Axe (4 of each).
  Goal: one type per rack, one rack empty.

  Moves: only the exposed weapon (lowest filled row); place on an empty rack or a matching exposed weapon; never on a full rack.

  How to use:
  1. Click Scan to read the racks automatically, or enter the layout manually.
  2. Match the dropdowns to the racks you see (Top/2nd/3rd/Bot, Rack 1-4 left to right).
  3. Leave unused slots Empty.
  4. Click Solve, then Run. The script makes every move until it is done or you click Stop.
  5. Untick Auto mode to make the moves yourself by following the steps. Clear starts over.

  Commands:
  /weaponrack       toggle the window (X closes the window; script keeps running)
  /weaponrack auto  turn Auto mode on or off (saved)
  /weaponrack scan  scan the racks
  /weaponrack solve solve the layout
  /weaponrack run   make the solved moves (Auto mode only)
  /weaponrack stop  stop the run and put the held weapon back
  /weaponrack clear reset, re-equip your weapon and unpause your automation
  /weaponrack debug toggle detailed debug messages (saved)
  /weaponrack end   exit the script
]]

local mq    = require('mq')
local ImGui = require('ImGui')
local bit   = require('bit')

if (mq.TLO.Zone.ShortName() or '') ~= 'poguile_mission' then
    printf('\ay[WeaponRack]\ax Not in the Affirmation of Zek instance. Exiting.')
    mq.exit()
end

local WEAPON_NAMES = { [0] = 'Empty', [1] = 'Sword', [2] = 'Spear', [3] = 'Axe' }
local ROW_LABELS   = { 'Top', '2nd', '3rd', 'Bot' }

local RACK_COORDS = {
    [1] = { x = 1184.89, y = -379.04, z = 172.69 },
    [2] = { x = 1184.66, y = -330.10, z = 172.68 },
    [3] = { x = 1011.02, y = -375.51, z = 172.69 },
    [4] = { x = 1010.84, y = -326.46, z = 172.69 },
}

local SWITCH_WEAPON = {
    OBJ_MANOR_SWORD = 1,
    OBJ_MANOR_SPEAR = 2,
    OBJ_MANOR_AXE   = 3,
}

local PUZZLE_ITEMS = {
    ['Manor Sword'] = 1,
    ['Manor Spear'] = 2,
    ['Manor Axe']   = 3,
}

-- Switch present on an empty rack (no weapon-specific switch exists until one is placed).
local SWITCH_PLACEMENT = 'OBJ_MANOR_WEAPONRACK_B'

local SWITCH_REACH = 10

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
local status       = nil
local runWarning   = nil
local attackWarned = false
local autoMode     = true
local autoRestart  = false
local autoAdvance  = true
local lastAutoScan = 0
local isOpen       = true
local running      = true
local busy         = false
local wantSolve    = false
local wantClear    = false
local wantScan     = false
local wantRun      = false
local stopRequested = false
local runStopped   = false
local ownWeapon    = nil
local holdsRunItem = false
local rackSwitches = nil
local rackSummaries = nil
local weaponCounts = nil
local stowOnScan   = false
local stowConfirmed = false
local pauseOnScan  = false
local pausedAutomation = nil
local wantSave     = false
local wantRefresh  = false
local debugMode    = false
local sentByCommand = false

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
    printf('\ay[WeaponRack]\ax %s', line)
end

local function logDebug(line)
    if debugMode then logMessage(line) end
end

local function reportResult(line)
    if sentByCommand and mq.TLO.Plugin('MQ2DanNet').IsLoaded() then
        mq.cmdf('/dgtell all [WeaponRack] %s', line)
    elseif sentByCommand or autoMode then
        logMessage(line)
    else
        logDebug(line)
    end
end

local function settingsFile()
    return 'WeaponRack_' .. (mq.TLO.EverQuest.Server() or 'Unknown') .. '_' .. (mq.TLO.Me.Name() or 'Unknown'):gsub("'s corpse%d*$", '') .. '.lua'
end

local function loadSettings()
    local configData, loadErr = loadfile(mq.configDir .. '/' .. settingsFile())
    if not configData then
        if not tostring(loadErr):find('cannot open', 1, true) then
            logMessage('Settings file could not be read, using defaults: ' .. tostring(loadErr))
        end
        return
    end
    local settingsOk, settings = pcall(configData)
    if not settingsOk or type(settings) ~= 'table' then
        logMessage('Settings file could not be read, using defaults: ' .. tostring(settings))
        return
    end
    autoMode      = settings.autoMode ~= false
    autoRestart   = settings.autoRestart == true
    autoAdvance   = settings.autoAdvance ~= false
    pauseOnScan   = settings.pauseOnScan == true
    stowOnScan    = settings.stowOnScan == true
    stowConfirmed = settings.stowConfirmed == true
    debugMode     = settings.debugMode == true
end

local function saveSettings()
    mq.pickle(settingsFile(), {
        autoMode      = autoMode,
        autoRestart   = autoRestart,
        autoAdvance   = autoAdvance,
        pauseOnScan   = pauseOnScan,
        stowOnScan    = stowOnScan,
        stowConfirmed = stowConfirmed,
        debugMode     = debugMode,
    })
end

local function inMission()
    return mq.TLO.EverQuest.GameState() == 'INGAME' and mq.TLO.Zone.ShortName() == 'poguile_mission'
end

local function isDead()
    return mq.TLO.Me.Hovering() or mq.TLO.Me.Dead() or false
end

local function heldPuzzleWeapon()
    local worn = mq.TLO.Me.Inventory('mainhand').Name()
    if PUZZLE_ITEMS[worn or ''] then return worn, 'in your main hand' end
    local held = mq.TLO.Cursor.Name()
    if PUZZLE_ITEMS[held or ''] then return held, 'on your cursor' end
    return nil, nil
end

local function readRackSwitch(id, found)
    local switch = mq.TLO.Switch(id)
    if not (switch and switch.ID()) then return end
    local name = switch.Name() or ''
    local weapon = SWITCH_WEAPON[name]
    if not weapon and name ~= SWITCH_PLACEMENT then return end

    local x, y, z = switch.X(), switch.Y(), switch.Z()
    if not (x and y and z) then return end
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
    if not bestRack then return end

    if weapon then
        local list = found.weapons[bestRack]
        list[#list + 1] = { id = id, name = name, weapon = weapon, z = z, dist = bestDist }
        found.count = found.count + 1
    elseif not found.placements[bestRack] or bestDist < found.placements[bestRack].dist then
        found.placements[bestRack] = { id = id, name = name, dist = bestDist }
    end
end

local function collectRackSwitches(fullScan, nearbyOnly)
    local expectedCount = heldPuzzleWeapon() and 11 or 12

    if rackSwitches and rackSwitches.count > 0 and not fullScan then
        local known = { weapons = { {}, {}, {}, {} }, placements = {}, count = 0 }
        local nearby = { weapons = { {}, {}, {}, {} }, placements = {}, count = 0 }
        local firstId, lastId = 1500, 0
        for rack = 1, 4 do
            for _, entry in ipairs(rackSwitches.weapons[rack]) do
                readRackSwitch(entry.id, known)
                firstId, lastId = math.min(firstId, entry.id), math.max(lastId, entry.id)
            end
            if rackSwitches.placements[rack] then
                readRackSwitch(rackSwitches.placements[rack].id, known)
                readRackSwitch(rackSwitches.placements[rack].id, nearby)
            end
        end
        if known.count == expectedCount then return known end

        for id = math.max(0, firstId - 50), lastId + 50 do readRackSwitch(id, nearby) end
        if nearby.count == expectedCount then
            rackSwitches = nearby
            return nearby
        end
        if nearbyOnly then return nearby end
    end

    local found = { weapons = { {}, {}, {}, {} }, placements = {}, count = 0 }
    for id = 0, 1500 do readRackSwitch(id, found) end
    rackSwitches = found
    return found
end

local function readBoardFromGame(fullScan, nearbyOnly)
    local found = collectRackSwitches(fullScan, nearbyOnly)
    if found.count == 0 then
        return nil, 'No weapons found on the racks. Start the event first.'
    end

    local board = {}
    local overfullRacks = {}
    for rack = 1, 4 do
        local list = found.weapons[rack]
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

local function distToRack(rack)
    local coord = RACK_COORDS[rack]
    local dx, dy = (mq.TLO.Me.X() or 0) - coord.x, (mq.TLO.Me.Y() or 0) - coord.y
    return math.sqrt(dx * dx + dy * dy)
end

local function warnIfAttacked()
    if attackWarned then return end
    for slot = 1, mq.TLO.Me.XTargetSlots() or 0 do
        local attacker = mq.TLO.Me.XTarget(slot)
        if attacker.TargetType() == 'Auto Hater' and (attacker.ID() or 0) > 0 and (attacker.PctAggro() or 0) >= 100 then
            attackWarned = true
            local warning = 'Warning: ' .. tostring(attacker.CleanName()) .. ' is attacking you. The run is still going, press Stop to get your weapon back.'
            runWarning = runWarning and runWarning .. '\n' .. warning or warning
            reportResult(warning)
            return
        end
    end
end

local function navActive()
    return mq.TLO.Navigation and mq.TLO.Navigation.Active() or false
end

local function waitForNav()
    local startTime = mq.gettime()
    while not navActive() and (mq.gettime() - startTime) < 1000 and not stopRequested do mq.delay(50) end
    if not mq.TLO.Navigation then return 'MQ2Nav was unloaded' end
    if not navActive() then return 'nav did not start or ended early' end

    startTime = mq.gettime()
    local lastMoveTime = startTime
    local lastX, lastY = mq.TLO.Me.X() or 0, mq.TLO.Me.Y() or 0
    while navActive() do
        if stopRequested then return 'stopped' end
        if not inMission() then return 'no longer in the mission' end
        if isDead() then return 'you died' end
        warnIfAttacked()
        if mq.gettime() - startTime > 30000 then return 'nav took longer than 30 seconds' end

        local x, y = mq.TLO.Me.X() or 0, mq.TLO.Me.Y() or 0
        if math.abs(x - lastX) + math.abs(y - lastY) > 5 then
            lastX, lastY = x, y
            lastMoveTime = mq.gettime()
        elseif mq.gettime() - lastMoveTime > 3000 then
            if mq.TLO.Navigation and mq.TLO.Navigation.Paused() then return 'nav was paused' end
            mq.cmd('/keypress jump')
            return 'got stuck on the way'
        end
        mq.delay(100)
    end
    return 'nav stopped before arriving'
end

local function navToRack(rack, waitIfStuck)
    local coord = RACK_COORDS[rack]
    local destination = string.format('locyxz %f %f %f', coord.y, coord.x, coord.z)
    local navErr = nil
    local startTime = mq.gettime()
    local waitNoted = false
    local attempt = 1
    while attempt <= 3 do
        if stopRequested then return false, 'stopped' end
        if not inMission() then return false, 'no longer in the mission' end
        if isDead() then return false, 'you died' end
        if distToRack(rack) <= SWITCH_REACH then return true end
        if not mq.TLO.Navigation then return false, 'MQ2Nav is not loaded' end
        if not mq.TLO.Navigation.MeshLoaded() then return false, 'no nav mesh is loaded for this zone' end

        local startDist = distToRack(rack)
        if mq.TLO.Navigation.PathExists(destination)() then
            mq.cmd('/nav ' .. destination .. ' log=off')
            navErr = waitForNav()
            if navActive() then mq.cmd('/nav stop') end
        else
            navErr = 'no nav path from where you are standing'
        end
        if stopRequested then return false, 'stopped' end

        local dist = distToRack(rack)
        if dist <= SWITCH_REACH then
            logDebug('reached rack ' .. rack .. ': dist=' .. dist)
            return true
        end
        logDebug('nav to rack ' .. rack .. ' try ' .. attempt .. ' of 3: ' .. navErr .. ', dist=' .. dist)
        if waitIfStuck and navErr == 'got stuck on the way' and math.abs(dist - startDist) < 1 and mq.gettime() - startTime < 45000 then
            if not waitNoted then
                waitNoted = true
                logMessage('You are not moving, you may be rooted or stunned. Trying for up to 45 seconds.')
            end
        else
            attempt = attempt + 1
        end
        mq.delay(500)
    end
    return false, navErr
end

local function findRackSwitch(rack)
    for attempt = 1, 2 do
        local found = collectRackSwitches(attempt == 2)
        local best = nil
        for _, entry in ipairs(found.weapons[rack]) do
            if not best or entry.dist < best.dist then best = entry end
        end
        best = best or found.placements[rack]
        if best then
            logDebug('rack ' .. rack .. ' switch: id ' .. best.id .. ' (' .. best.name .. ')')
            return best.id
        end
    end
    logDebug('rack ' .. rack .. ' switch: NONE FOUND')
    return nil
end

local function clickRackSwitch(rack, placing)
    local switchId = findRackSwitch(rack)
    if not switchId then return false, 'No switch found near rack ' .. rack end
    if stopRequested then return false, 'stopped' end

    mq.cmdf('/doortarget id %d', switchId)
    mq.delay(1000, function() return mq.TLO.DoorTarget.ID() == switchId end)
    if stopRequested then return false, 'stopped' end
    if not inMission() then return false, 'no longer in the mission' end
    if mq.TLO.DoorTarget.ID() ~= switchId then
        return false, 'Could not /doortarget switch ' .. switchId .. ' near rack ' .. rack
    end

    local cursorName = mq.TLO.Cursor.Name()
    if cursorName then return false, 'Cursor is not empty, it holds ' .. cursorName end
    local wornName = mq.TLO.Me.Inventory('mainhand').Name()
    if placing and not PUZZLE_ITEMS[wornName or ''] then return false, 'No puzzle weapon in the main hand to place' end
    if not placing then
        if wornName then return false, 'Main hand is not empty, it holds ' .. wornName end
        holdsRunItem = true
    end

    mq.cmd('/click left door')
    mq.delay(500)
    return true
end

local function useRack(rack, placing)
    local function finished()
        if placing then return mq.TLO.Me.Inventory('mainhand')() == nil end
        return mq.TLO.Cursor() ~= nil
    end
    for attempt = 1, 2 do
        if attempt == 2 then
            local reached, reachErr = navToRack(rack)
            if not reached then return false, 'Could not get back to rack ' .. rack .. ': ' .. reachErr end
        end
        local clicked, clickErr = clickRackSwitch(rack, placing)
        if attempt == 2 and finished() then return true end
        if not clicked then return false, clickErr end
        mq.delay(3000, finished)
        if finished() then return true end
        if isDead() then return false, 'You died' end
        logDebug('rack ' .. rack .. ' did not respond to click ' .. attempt .. ' of 2')
    end
    if placing then return false, 'Weapon did not place onto rack ' .. rack end
    return false, 'Rack ' .. rack .. ' did not give a weapon'
end

local function findFreeBagSlot(minSize, firstBag)
    for bag = firstBag or 1, mq.TLO.Me.NumBagSlots() or 0 do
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

local function findBagItem(name, itemId)
    for bag = 1, mq.TLO.Me.NumBagSlots() or 0 do
        local bagItem = mq.TLO.Me.Inventory('pack' .. bag)
        for slot = 1, bagItem.Container() or 0 do
            local inner = bagItem.Item(slot)
            if inner.Name() == name and (not itemId or inner.ID() == itemId) then return bag, slot end
        end
    end
    return nil, nil
end

local function bagCursorItem()
    local name = tostring(mq.TLO.Cursor.Name())
    local itemId = mq.TLO.Cursor.ID()
    local bag, slot = findFreeBagSlot(mq.TLO.Cursor.Size())
    if not bag then return nil, nil, 'no free bag slot large enough for ' .. name end

    while bag do
        mq.cmdf('/itemnotify in pack%d %d leftmouseup', bag, slot)
        mq.delay(3000, function() return mq.TLO.Cursor() == nil end)
        if not mq.TLO.Cursor() then
            if mq.TLO.Me.Inventory('pack' .. bag).Item(slot).ID() ~= itemId then
                bag, slot = findBagItem(name, itemId)
            end
            if not bag then return nil, nil, 'could not find ' .. name .. ' after putting it in a bag' end
            logDebug('stowed ' .. name .. ' in pack' .. bag .. ' slot ' .. slot)
            return bag, slot
        end
        logDebug('pack' .. bag .. ' did not take ' .. name .. ', trying the next bag')
        bag, slot = findFreeBagSlot(mq.TLO.Cursor.Size(), bag + 1)
    end
    return nil, nil, 'no bag would take ' .. name
end

local function pickUpMainhand()
    local name = tostring(mq.TLO.Me.Inventory('mainhand').Name())
    if mq.TLO.Cursor() then return false, 'cursor is not empty' end
    mq.cmd('/itemnotify mainhand leftmouseup')
    mq.delay(3000, function() return mq.TLO.Cursor() ~= nil end)
    if not mq.TLO.Cursor() then return false, 'could not pick up ' .. name .. ' from the main hand' end
    return true
end

local function equipFromCursor()
    local name = mq.TLO.Cursor.Name()
    if not name then return false, 'nothing on cursor to equip' end
    local worn = mq.TLO.Me.Inventory('mainhand').Name()
    if worn then return false, 'main hand already holds ' .. worn end

    mq.cmd('/itemnotify mainhand leftmouseup')
    mq.delay(3000, function() return mq.TLO.Me.Inventory('mainhand').Name() == name and mq.TLO.Cursor() == nil end)
    if mq.TLO.Me.Inventory('mainhand').Name() ~= name then return false, name .. ' did not equip to the main hand' end
    if mq.TLO.Cursor() then
        return false, 'equipping ' .. name .. ' moved ' .. tostring(mq.TLO.Cursor.Name()) .. ' to your cursor, put it away yourself'
    end
    logDebug('equipped ' .. name)
    return true
end

local function stowOwnWeapon()
    local worn = mq.TLO.Me.Inventory('mainhand')
    if not worn() then return true end
    if not findFreeBagSlot(worn.Size()) then
        return false, 'No free bag slot large enough to stow ' .. worn.Name()
    end

    ownWeapon = { id = worn.ID(), name = worn.Name() }
    local picked, pickErr = pickUpMainhand()
    if not picked then return false, pickErr end

    local bag, slot, bagErr = bagCursorItem()
    if not bag then return false, bagErr end
    ownWeapon.bag, ownWeapon.slot = bag, slot
    return true
end

local function restoreOwnWeapon()
    if not ownWeapon then return true end
    local name = ownWeapon.name
    local wornId = mq.TLO.Me.Inventory('mainhand').ID()
    if wornId == ownWeapon.id then
        ownWeapon = nil
        return true
    end
    if wornId then return false, 'main hand holds ' .. tostring(mq.TLO.Me.Inventory('mainhand').Name()) end

    if not mq.TLO.Cursor() then
        local bag, slot = ownWeapon.bag, ownWeapon.slot
        if not bag or mq.TLO.Me.Inventory('pack' .. bag).Item(slot).ID() ~= ownWeapon.id then
            bag, slot = findBagItem(name, ownWeapon.id)
        end
        if not bag then
            return false, 'could not find it in your bags'
        end
        mq.cmdf('/itemnotify in pack%d %d leftmouseup', bag, slot)
        mq.delay(3000, function() return mq.TLO.Cursor() ~= nil end)
        if not mq.TLO.Cursor() then return false, 'could not pick it up from your bags' end
    end
    if mq.TLO.Cursor.ID() ~= ownWeapon.id then return false, 'cursor holds ' .. tostring(mq.TLO.Cursor.Name()) end

    local equipped, equipErr = equipFromCursor()
    if not equipped then return false, equipErr end
    ownWeapon = nil
    return true
end

local function forgetReplacedWeapon()
    local worn = mq.TLO.Me.Inventory('mainhand')
    if not ownWeapon or not worn() or PUZZLE_ITEMS[worn.Name()] then return end
    if worn.ID() ~= ownWeapon.id then
        logMessage('You equipped a different weapon, so ' .. ownWeapon.name .. ' was left where it is')
    end
    ownWeapon = nil
end

local function unequipMainhand()
    local name = mq.TLO.Me.Inventory('mainhand').Name()
    if not name then return end
    if ownWeapon then
        logMessage('Not stowing ' .. name .. ': ' .. ownWeapon.name .. ' is already stowed; click Clear first')
        return
    end
    if PUZZLE_ITEMS[name] then
        logMessage('Not stowing ' .. name .. ': it is a puzzle weapon, put it on a rack')
        return
    end

    local stowed, stowErr = stowOwnWeapon()
    if stowed then
        logMessage('Stowed ' .. name .. ' in pack' .. ownWeapon.bag .. ' slot ' .. ownWeapon.slot)
        return
    end
    local restored, restoreErr = restoreOwnWeapon()
    logMessage('Could not stow ' .. name .. ': ' .. stowErr .. (restored and '' or '. It is not back in your main hand: ' .. restoreErr))
end

local function reequipMainhand()
    if not ownWeapon then return true end
    local name = ownWeapon.name
    local whereStowed = ownWeapon.bag and ' (in pack' .. ownWeapon.bag .. ' slot ' .. ownWeapon.slot .. ')' or ''
    local restored, restoreErr = restoreOwnWeapon()
    if restored then
        logMessage('Re-equipped ' .. name)
    else
        logMessage('Could not re-equip ' .. name .. whereStowed .. ': ' .. restoreErr)
    end
    return restored
end

local function findPuzzleItem()
    local heldName, heldPlace = heldPuzzleWeapon()
    if heldName then return heldName, heldPlace end
    for name in pairs(PUZZLE_ITEMS) do
        local bag, slot = findBagItem(name)
        if bag then return name, 'in bag ' .. bag .. ' slot ' .. slot end
    end
    return nil, nil
end

local function returnHeldWeapon(move)
    if PUZZLE_ITEMS[mq.TLO.Cursor.Name() or ''] then
        local equipped, equipErr = equipFromCursor()
        if not equipped then return false, equipErr end
    end
    local heldWeapon = PUZZLE_ITEMS[mq.TLO.Me.Inventory('mainhand').Name() or '']
    if not heldWeapon then return true end

    local board, boardErr = readBoardFromGame()
    if not board then return false, boardErr end

    local tried = {}
    local returnErr = 'no rack could take it'
    local rackOrder = move and { move.dst, move.src, 1, 2, 3, 4 } or { 1, 2, 3, 4 }
    for _, rack in ipairs(rackOrder) do
        local exposedSlot, exposedWeapon = rackTop(board, rack)
        if not tried[rack] and exposedSlot < 4 and (exposedSlot == 0 or exposedWeapon == heldWeapon) then
            tried[rack] = true
            local reached, reachErr = navToRack(rack)
            local placed, placeErr = false, reachErr
            if reached then placed, placeErr = useRack(rack, true) end
            if placed then
                logDebug('put the held weapon back on rack ' .. rack)
                return true
            end
            returnErr = placeErr
        end
    end
    return false, returnErr
end

local function cleanUpRun(move)
    if holdsRunItem and not PUZZLE_ITEMS[mq.TLO.Me.Inventory('mainhand').Name() or ''] then
        mq.delay(1500, function() return mq.TLO.Cursor() ~= nil end)
    end
    if mq.TLO.EverQuest.GameState() ~= 'INGAME' then
        mq.delay(60000, function() return mq.TLO.EverQuest.GameState() == 'INGAME' and mq.TLO.Me.Name() ~= nil end)
    end

    local problems = {}
    if holdsRunItem then
        local returnErr = 'no longer in the mission'
        if inMission() then
            stopRequested = false
            local returnOk, returned, err = pcall(returnHeldWeapon, move)
            returnErr = tostring(returnOk and err or returned)
        end
        if PUZZLE_ITEMS[mq.TLO.Me.Inventory('mainhand').Name() or ''] then pickUpMainhand() end
        if PUZZLE_ITEMS[mq.TLO.Cursor.Name() or ''] then bagCursorItem() end

        local puzzleName, puzzlePlace = findPuzzleItem()
        if puzzleName then
            local advice = inMission() and ', put it on a rack and scan again' or ''
            problems[#problems + 1] = puzzleName .. ' is ' .. puzzlePlace .. ' (' .. returnErr .. ')' .. advice
        end
        holdsRunItem = false
    end

    local ownName = ownWeapon and ownWeapon.name
    local restored, restoreErr = restoreOwnWeapon()
    if not restored then
        mq.delay(500)
        restored, restoreErr = restoreOwnWeapon()
    end
    if not restored then
        problems[#problems + 1] = ownName .. ' is not re-equipped (' .. restoreErr .. ')'
    end
    if #problems > 0 then return false, table.concat(problems, '. ') end
    return true
end

local function checkRunReady()
    if stopRequested then return false, 'Stopped' end
    if not inMission() then return false, 'Not in the mission' end
    if isDead() then return false, 'You are dead' end
    if not mq.TLO.Navigation then return false, 'MQ2Nav is not loaded, load it with /plugin mq2nav' end

    local cursorName = mq.TLO.Cursor.Name()
    if cursorName and not (ownWeapon and mq.TLO.Cursor.ID() == ownWeapon.id) then
        return false, 'Cursor is not empty, put away ' .. cursorName .. ' first'
    end
    local worn = mq.TLO.Me.Inventory('mainhand')
    local wornName = worn.Name()
    if PUZZLE_ITEMS[wornName or ''] then return false, 'You are holding ' .. wornName .. ', put it on a rack first' end
    if wornName and not findFreeBagSlot(worn.Size()) then
        return false, 'No free bag slot large enough to stow ' .. wornName
    end

    local board, boardErr = readBoardFromGame()
    if not board then return false, boardErr end
    if boardKey(board) ~= boardKey(grid) then return false, 'The racks changed since the last scan' end
    return true
end

local function waitForBoard(expectedBoard)
    local startTime = mq.gettime()
    local fullScan = false
    while not stopRequested and inMission() do
        local board = readBoardFromGame(fullScan)
        if board and boardKey(board) == boardKey(expectedBoard) then return true end
        if mq.gettime() - startTime > 5000 then return false end
        fullScan = true
        mq.delay(250)
    end
    return false
end

local function executeMoves(moves)
    forgetReplacedWeapon()
    local restored, restoreErr = restoreOwnWeapon()
    if not restored then
        return false, ownWeapon.name .. ' could not be re-equipped (' .. restoreErr .. '), equip a weapon yourself first'
    end

    local stowed, stowErr = stowOwnWeapon()
    if not stowed then return false, stowErr end

    for index, move in ipairs(moves) do
        if stopRequested then return false, 'Stopped before move ' .. index end
        if not inMission() then return false, 'No longer in the mission' end
        warnIfAttacked()

        currentStep = index
        status = 'Move ' .. index .. '/' .. #moves .. ': R' .. move.src .. ' to R' .. move.dst
        logDebug(status)

        local reachedSource, sourceErr = navToRack(move.src, true)
        if not reachedSource then return false, 'Could not reach rack ' .. move.src .. ': ' .. sourceErr, move end

        local taken, takeErr = useRack(move.src)
        if not taken then return false, takeErr, move end

        local pickedName = mq.TLO.Cursor.Name()
        logDebug('picked up ' .. tostring(pickedName) .. ' from rack ' .. move.src)
        if PUZZLE_ITEMS[pickedName or ''] ~= move.code then
            return false, 'Rack ' .. move.src .. ' gave ' .. tostring(pickedName) .. ', expected Manor ' .. WEAPON_NAMES[move.code], move
        end

        local equipped, equipErr = equipFromCursor()
        if not equipped then return false, equipErr, move end

        local reachedTarget, targetErr = navToRack(move.dst, true)
        if not reachedTarget then return false, 'Could not reach rack ' .. move.dst .. ': ' .. targetErr, move end

        local placed, placeErr = useRack(move.dst, true)
        if not placed then return false, placeErr, move end
        holdsRunItem = false

        local expectedBoard = applyMove(grid, move.src, move.dst)
        if not waitForBoard(expectedBoard) then
            return false, 'The racks do not match the plan after move ' .. index, move
        end
        grid = expectedBoard
        refreshSummaries()
        logDebug('move ' .. index .. ' complete: placed on rack ' .. move.dst)
    end
    return true
end

local function activeAutomation()
    if mq.TLO.CWTN and mq.TLO.CWTN.Paused() == false then return 'your CWTN plugin' end
    if mq.TLO.Lua.Script('rgmercs').Status() == 'RUNNING' then return 'RGMercs' end
    if mq.TLO.Macro.Paused() == false then return 'a macro' end
    return nil
end

local function pauseAutomation()
    if not mq.TLO.Plugin('mq2boxr').IsLoaded() then
        mq.cmd('/plugin mq2boxr load noauto')
        mq.delay(2000, function() return mq.TLO.Plugin('mq2boxr').IsLoaded() == true end)
        if not mq.TLO.Plugin('mq2boxr').IsLoaded() then
            logMessage('MQ2Boxr could not be loaded, so your automation was not paused')
            return false
        end
    end

    local automation = mq.TLO.Boxr.Current()
    if not automation or automation == 'noop' then
        logMessage('No automation that MQ2Boxr supports is running, so nothing was paused')
        return false
    end
    if automation ~= 'rgmercs.lua' and mq.TLO.Boxr.Paused() then return true end

    mq.cmd('/boxr pause')
    pausedAutomation = automation
    return true
end

local function resumeAutomation()
    if not pausedAutomation then return end
    local automation = pausedAutomation
    pausedAutomation = nil
    if not mq.TLO.Boxr or mq.TLO.Boxr.Current() ~= automation then
        logMessage(automation .. ' was paused by the script but is no longer what MQ2Boxr controls, so nothing was resumed')
        return
    end
    mq.cmd('/boxr unpause')
end

local function resetSolution()
    resultMoves = nil
    resultError = nil
    solvedBoard = nil
    currentStep = 1
    status = nil
end

local function scanRacks()
    resetSolution()

    local board, err = readBoardFromGame(true)
    if not board then
        resultError = err
        return false
    end

    grid = board
    refreshSummaries()
    local valid, validErr = validate(grid)
    if not valid then
        local puzzleName, puzzlePlace = findPuzzleItem()
        if puzzleName then
            validErr = validErr .. '. ' .. puzzleName .. ' is ' .. puzzlePlace .. ', put it on a rack and scan again.'
        end
        resultError = validErr
        return false
    end

    if not autoMode then
        if pauseOnScan then pauseAutomation() end
        if stowOnScan then unequipMainhand() end
    end
    return true
end

local function solveBoard()
    local board = copyBoard(grid)
    local solveOk, solveResult, solveErr = pcall(solve, board)
    if boardKey(board) ~= boardKey(grid) then
        resetSolution()
        resultError = 'The layout changed while it was being solved, click Solve again.'
        return false
    end

    currentStep = 1
    if solveOk then
        resultMoves, resultError = solveResult, solveErr
        solvedBoard = not solveErr and board or nil
    else
        resultMoves, resultError, solvedBoard = nil, 'Internal error: ' .. tostring(solveResult), nil
    end
    return resultMoves ~= nil
end

local function runSolution()
    busy = true
    local moves = resultMoves
    currentStep = 1
    runWarning = nil
    attackWarned = false
    local checkOk, ready, readyErr = pcall(checkRunReady)
    if not checkOk then readyErr = 'Internal error: ' .. tostring(ready) end
    ready = checkOk and ready
    if ready then
        local automationPaused = pauseOnScan and pauseAutomation()
        local automation = not automationPaused and activeAutomation()
        if automation then
            runWarning = 'Warning: ' .. automation .. ' is running and may move you during the run.'
            reportResult(runWarning)
        end
    else
        status = 'Not started: ' .. readyErr .. '. Scan and solve again before the next run.'
    end
    local attempt = 1
    while ready do
        local execOk, execResult, execErr, failedMove = pcall(executeMoves, moves)
        local runDone = execOk and execResult
        local failure = not execOk and 'Internal error: ' .. tostring(execResult) or 'Failed: ' .. tostring(execErr)
        if not runDone then logDebug(failure .. ', cleaning up') end

        local cleanOk, cleanResult, cleanErr = pcall(cleanUpRun, failedMove)
        if not cleanOk then cleanErr = 'Cleanup error: ' .. tostring(cleanResult) end

        if not (cleanOk and cleanResult) then
            status = (runDone and 'Puzzle moves finished, but ' or failure .. '. ') .. cleanErr
            break
        end
        if runDone then
            status = 'Done: all ' .. #moves .. ' moves executed.'
            break
        end
        if runStopped then
            status = 'Stopped. Scan and solve again before the next run.'
            break
        end
        if not execOk or not autoRestart or attempt >= 3 or isDead() then
            status = failure .. '. Scan and solve again before the next run.'
            break
        end

        attempt = attempt + 1
        status = failure .. ', auto-restarting (attempt ' .. attempt .. ' of 3)'
        reportResult(status)
        mq.delay(2000, function() return runStopped end)
        if runStopped then
            status = 'Stopped during auto-restart.'
            break
        end
        local scanOk, scanResult = pcall(scanRacks)
        if not scanOk then resultError = tostring(scanResult) end
        if not (scanOk and scanResult and solveBoard()) then
            status = 'Failed: auto-restart could not rescan and solve: ' .. tostring(resultError)
            break
        end
        moves = resultMoves
        if #moves == 0 then
            status = 'Done: puzzle solved.'
            break
        end
        checkOk, ready, readyErr = pcall(checkRunReady)
        if not (checkOk and ready) then
            status = 'Failed: could not restart: ' .. tostring(checkOk and readyErr or ready)
            break
        end
    end

    local finalStatus = status
    resetSolution()
    status = finalStatus
    if running then
        stopRequested = false
        runStopped = false
    end
    resumeAutomation()
    runWarning = nil
    busy = false
    reportResult(status)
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

    if busy then ImGui.BeginDisabled() end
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
                            resetSolution()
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

    if ImGui.Button('  Scan  ') then wantScan = true end
    ImGui.SameLine()
    if ImGui.Button('  Solve  ') then wantSolve = true end
    if autoMode then
        ImGui.SameLine()
        if ImGui.Button('  Run  ') and resultMoves and #resultMoves > 0 then wantRun = true end
    end
    ImGui.SameLine()
    if ImGui.Button('  Clear  ') then wantClear = true end

    for code = 1, 3 do
        ImGui.SameLine(0, style.ItemSpacing.x * 2)
        ImGui.AlignTextToFramePadding()
        local color = COL_GREY
        if weaponCounts[code] == 4 then color = COL_GREEN
        elseif weaponCounts[code] > 4 then color = COL_RED end
        ImGui.TextColored(color, WEAPON_NAMES[code] .. ': ' .. weaponCounts[code] .. '/4')
    end

    local autoModePressed
    autoMode, autoModePressed = ImGui.Checkbox('Auto mode (makes the moves for you)', autoMode)
    if autoModePressed then
        currentStep = 1
        status = nil
        wantSave = true
    end
    if ImGui.IsItemHovered() then
        ImGui.SetTooltip('Adds a Run button that runs to each rack and makes every move of the solution.\nYour main hand weapon goes in a bag during the run and is re-equipped when it ends.\nNeeds MQ2Nav with a mesh for this zone.')
    end
    ImGui.SameLine(0, 20)
    if autoMode then
        local restartPressed
        autoRestart, restartPressed = ImGui.Checkbox('Auto restart on failure', autoRestart)
        if restartPressed then wantSave = true end
        if ImGui.IsItemHovered() then
            ImGui.SetTooltip('Rescans, re-solves and runs again (up to 3 tries) if a run fails.')
        end
    else
        local autoAdvancePressed
        autoAdvance, autoAdvancePressed = ImGui.Checkbox('Auto-advance (reads the racks for you)', autoAdvance)
        if autoAdvancePressed then wantSave = true end
    end

    local pausePressed
    pauseOnScan, pausePressed = ImGui.Checkbox(autoMode and 'Pause my automation during Run' or 'Pause my automation on Scan', pauseOnScan)
    if pausePressed then wantSave = true end
    if ImGui.IsItemHovered() then
        local pauseTiming = autoMode and 'during Run and resumes them when it finishes.' or 'on Scan and resumes them on Clear or exit.'
        ImGui.SetTooltip('Pauses CWTN plugins or RGMercs with /boxr ' .. pauseTiming .. '\nRGMercs is resumed even if you had paused it yourself.')
    end

    if not autoMode then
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
    if busy then
        ImGui.EndDisabled()
        if ImGui.Button('  Stop  ') then
            stopRequested = true
            runStopped = true
        end
        if ImGui.IsItemHovered() then
            ImGui.SetTooltip('Stops the run, puts the held weapon back on a rack and re-equips your own weapon.')
        end
    end

    ImGui.Spacing()
    ImGui.Separator()
    ImGui.Spacing()

    if status or runWarning then
        ImGui.PushTextWrapPos(0)
        if runWarning then ImGui.TextColored(COL_RED, runWarning) end
        if status then
            local color = status:find('^Done') and COL_GREEN or (status:find('^Move') and COL_GREY or COL_RED)
            ImGui.TextColored(color, status)
        end
        ImGui.PopTextWrapPos()
        ImGui.Spacing()
    end

    if resultError then
        ImGui.PushTextWrapPos(0)
        ImGui.TextColored(ImVec4(1.00, 0.30, 0.30, 1.00), 'Error: ' .. resultError)
        ImGui.PopTextWrapPos()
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

            if autoMode then
                if not busy then ImGui.TextDisabled('Click Run and the script makes every move.') end
            else
                if currentStep > 1 then
                    if ImGui.Button('  < Back  ') then currentStep = currentStep - 1 end
                    ImGui.SameLine()
                end
                if ImGui.Button('  Done, Next step >  ') then currentStep = currentStep + 1 end
                ImGui.SameLine()
                if ImGui.Button('  Restart  ') then currentStep = 1 end
            end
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

mq.bind('/weaponrack', function(arg, value)
    arg = (arg or ''):lower()
    if arg == '' then
        isOpen = not isOpen
    elseif arg == 'end' then
        running = false
        stopRequested = true
        runStopped = true
    elseif arg == 'stop' then
        if busy then
            stopRequested = true
            runStopped = true
        elseif wantScan or wantSolve or wantRun then
            wantScan, wantSolve, wantRun = false, false, false
            logMessage('Cancelled.')
        else
            logMessage('Nothing is running.')
        end
    elseif arg == 'debug' then
        debugMode = not debugMode
        wantSave = true
        logMessage('Debug messages ' .. (debugMode and 'on' or 'off'))
    elseif arg == 'auto' or arg == 'scan' or arg == 'solve' or arg == 'run' or arg == 'clear' then
        sentByCommand = true
        if busy then
            reportResult('Already running, ignored ' .. arg .. '.')
        elseif arg == 'auto' then
            value = (value or ''):lower()
            if value ~= '' and value ~= 'on' and value ~= 'off' then
                reportResult('Use /weaponrack auto on or /weaponrack auto off.')
                return
            end
            autoMode = value == 'on' or (value == '' and not autoMode)
            currentStep = 1
            status = nil
            wantSave = true
            reportResult('Auto mode ' .. (autoMode and 'on' or 'off') .. '.')
        elseif arg == 'scan' then wantScan = true
        elseif arg == 'solve' then wantSolve = true
        elseif arg == 'clear' then wantClear = true
        else wantRun = true end
    else
        logMessage('Unknown command: ' .. arg .. '. Use auto, scan, solve, run, stop, clear, debug or end.')
    end
end)

loadSettings()
refreshSummaries()
mq.imgui.init('WeaponRackSolver', render)

while running do
    local zoneName = mq.TLO.Zone.ShortName() or ''
    if zoneName ~= '' and zoneName ~= 'poguile_mission' then
        logMessage('Left the Affirmation of Zek instance. Exiting.')
        break
    end

    if wantRefresh then
        wantRefresh = false
        refreshSummaries()
    end

    if wantClear then
        wantClear = false
        grid = { { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, { 0, 0, 0, 0 } }
        refreshSummaries()
        resetSolution()
        local reequipped = reequipMainhand()
        resumeAutomation()
        reportResult(reequipped and 'Cleared.' or 'Cleared, but your weapon could not be re-equipped.')
    end

    if wantSave then
        wantSave = false
        saveSettings()
    end

    if wantScan and inMission() then
        wantScan = false
        if scanRacks() then
            reportResult('Scan done, ready to solve.')
        else
            wantSolve = false
            wantRun = false
            reportResult('Scan failed: ' .. tostring(resultError))
        end
    end

    if wantSolve and not wantScan then
        wantSolve = false
        status = nil
        if not solveBoard() then
            wantRun = false
            reportResult('Solve failed: ' .. tostring(resultError))
        elseif #resultMoves == 0 then
            wantRun = false
            reportResult('Already solved, nothing to do.')
        else
            reportResult('Solved in ' .. #resultMoves .. ' moves.')
        end
    end

    if wantRun and not wantScan and not (autoMode and resultMoves and #resultMoves > 0) then
        wantRun = false
        reportResult(autoMode and 'Nothing to run, scan and solve first.' or 'Auto mode is off. Turn it on with /weaponrack auto on.')
    end
    if wantRun and running and inMission() then
        wantRun = false
        runSolution()
    end

    if not autoMode and autoAdvance and resultMoves and solvedBoard and currentStep <= #resultMoves
        and (mq.gettime() - lastAutoScan) >= 1000 and not heldPuzzleWeapon() then
        lastAutoScan = mq.gettime()
        local snapshotBoard, snapshotMoves, snapshotStep = solvedBoard, resultMoves, currentStep
        local actual = readBoardFromGame(false, true)
        if actual and solvedBoard == snapshotBoard and resultMoves == snapshotMoves and currentStep == snapshotStep then
            local expected = applyMoves(snapshotBoard, snapshotMoves, snapshotStep)
            if boardKey(actual) == boardKey(expected) then
                currentStep = currentStep + 1
                logDebug('Auto-advance: step ' .. (currentStep - 1) .. ' detected complete')
            end
        end
    end

    if not (wantScan or wantSolve or wantRun or wantClear) then sentByCommand = false end

    mq.delay(100)
end

reequipMainhand()
resumeAutomation()

mq.imgui.destroy('WeaponRackSolver')
mq.unbind('/weaponrack')
