local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Lighting = game:GetService("Lighting")
-- SlopUI behind the small window/tab/section API the rest of the script uses.
local Lib = (function()
    -- Matcha's loadstring drops the chunk's return value, so capture it in a global
    local source = game:HttpGet("https://raw.githubusercontent.com/TheToxicDog/SlopUI/main/SlopUI.lua")
    -- Drawing has no clipping: an open dropdown would paint its full height past the window bottom.
    source = source:gsub("Size = V2%(w, totalH%)", "Size = V2(w, math.min(totalH, clipBot - y))")
    loadstring("_G.SOLAR_SlopUI = (function() " .. source .. "\nend)()")()
    local slop = _G.SOLAR_SlopUI
    if _G.SOLAR_Window then pcall(function() _G.SOLAR_Window:Destroy() end) end
    _G.__mcp_session = nil -- a reload leaves MCP Support off, like the toggle's default

    -- toggles that start something are never saved, so a reload stays idle
    local SAVED_TOGGLES = { ["Auto Cast"] = true, ["Auto Shake"] = true, ["Auto Reel"] = true, ["Health Guard"] = true, ["Fast Insta Cycle"] = true,
        ["Giant"] = true, ["Big"] = true, ["Small"] = true, ["Tiny"] = true, ["Shiny"] = true, ["Sparkling"] = true, ["Glitched"] = true }
    local lib, window = {}, nil

    -- Every control is registered by name so _G.SOLAR_API can drive the whole UI from outside.
    local controls, order = {}, {}
    local function reg(name, kind, el, callback)
        local key, n = name, 2
        while controls[key] do key, n = name .. "#" .. n, n + 1 end
        controls[key] = { kind = kind, el = el, callback = callback }
        order[#order + 1] = key
    end
    local function valueText(c)
        if c.kind == "button" then return "" end
        local ok, v = pcall(function() return c.el:Get() end)
        if not ok then return "?" end
        return type(v) == "table" and table.concat(v, ",") or tostring(v)
    end
    _G.SOLAR_API = {
        list = function(filter)
            local out = {}
            for _, key in ipairs(order) do
                if not filter or key:lower():find(filter:lower(), 1, true) then
                    out[#out + 1] = key .. " [" .. controls[key].kind .. "] " .. valueText(controls[key])
                end
            end
            return table.concat(out, "\n")
        end,
        get = function(name) return controls[name] and valueText(controls[name]) end,
        options = function(name)
            local c = controls[name]
            return c and c.kind == "dropdown" and table.concat(c.el.options, " | ") or nil
        end,
        set = function(name, value)
            local c = controls[name]
            if not c or c.kind == "button" then return false, "no such control: " .. tostring(name) end
            local ok, err = pcall(function() c.el:Set(value) end)
            return ok, ok and valueText(c) or tostring(err)
        end,
        press = function(name)
            local c = controls[name]
            if not c or c.kind ~= "button" then return false, "no such button: " .. tostring(name) end
            task.spawn(function() pcall(c.callback) end)
            return true
        end,
    }

    local function makeSection(tab)
        local section = {}
        function section:Toggle(name, default, callback)
            local el = tab:CreateToggle({ name = name, currentValue = default, flag = SAVED_TOGGLES[name] and name or nil, callback = callback })
            reg(name, "toggle", el, callback)
            local row = {}
            function row:Get() return el.CurrentValue end
            function row:Set(value) el.CurrentValue = value and true or false end -- visual only
            function row:AddKeybind(key)
                tab:CreateKeybind({ name = name .. " key", currentKeybind = key, flag = name .. " key",
                    callback = function() el:Set(not el.CurrentValue) end })
                return row
            end
            return row
        end
        function section:Slider(name, default, step, min, max, suffix, callback)
            reg(name, "slider", tab:CreateSlider({ name = name, range = { min, max }, increment = step, currentValue = default, suffix = suffix, flag = name, callback = callback }), callback)
        end
        function section:Dropdown(name, default, choices, multi, callback)
            local el = tab:CreateDropdown({ name = name, options = choices, currentOption = default[1], multipleOptions = multi,
                flag = name ~= "Player" and not name:find("^Mutations ") and name or nil, callback = function(value) callback(multi and value or { value }) end })
            reg(name, "dropdown", el, callback)
            local row = {}
            function row:UpdateChoices(list) el:Refresh(list) end
            function row:Set(value) el:Set(value, true) end
            return row
        end
        function section:Button(name, callback) reg(name, "button", tab:CreateButton({ name = name, callback = callback }), callback) end
        return section
    end

    -- Matcha has no wheel input: a wheel step zooms the camera (x0.79), so read that as scroll and
    -- send the steps back once the wheel rests. Method from panikew/astral_lib.
    -- shortcut: no wheel in first person or at max zoom; drag the scrollbar or use PageUp/PageDown.
    local function wheelLoop(win)
        local player = game:GetService("Players").LocalPlayer
        local mouse = player:GetMouse()
        local prev, rest, pending, lastAt, muteUntil, lastTime = nil, 0, 0, 0, 0, os.clock()
        while not win.destroyed do
            local now, tab = os.clock(), win.activeTab
            local over = win.visible and not win.minimized and tab and tab.maxScroll > 2
                and mouse.X >= win.x and mouse.X <= win.x + win.w and mouse.Y >= win.y and mouse.Y <= win.y + win.h
            if pending ~= 0 and (not over or now - lastAt > 0.8) then
                mousescroll(-pending)
                pending, rest, muteUntil = 0, 0, now + 0.35
            end
            local head = over and player.Character and player.Character:FindFirstChild("Head")
            -- the camera is re-read every pass: Roblox replaces it on respawn, and a stale one killed this thread
            local distance
            if head then
                local okD, d = pcall(function() return (workspace.CurrentCamera.Position - head.Position).Magnitude end)
                if okD then distance = d end
            end
            if not distance or distance < 1.5 then
                prev, rest = nil, 0
            else
                if prev and now >= muteUntil then
                    local change = math.log(distance / prev)
                    rest = math.abs(change) > 0.7 and 0 or rest * math.exp((lastTime - now) / 0.25) + change
                    local step = 0
                    if rest <= -0.139 then step, rest = 1, rest + 0.231
                    elseif rest >= 0.139 then step, rest = -1, rest - 0.231 end
                    if step ~= 0 then
                        tab.targetScrollY = math.max(0, math.min(tab.maxScroll, tab.targetScrollY - step * 48))
                        pending, lastAt = pending + step, now
                    end
                end
                prev = distance
            end
            lastTime = now
            task.wait()
        end
        if pending ~= 0 then mousescroll(-pending) end
    end

    function lib:CreateWindow(o)
        window = slop:CreateWindow({ name = o.title, subtitle = o.subtitle, toggleKey = o.menuKey, size = Vector2.new(620, 450), showWelcome = false,
            configuration = { autoSave = true, autoLoad = false, folderName = "SOLAR", fileName = "fisch" } })
        _G.SOLAR_Window = window
        if type(mousescroll) == "function" then task.spawn(function() wheelLoop(window) end) end
        local win = {}
        function win:Tab(tabName)
            local tab = window:CreateTab({ name = tabName })
            local tabApi = {}
            function tabApi:Section(title) tab:CreateSection(title) return makeSection(tab) end
            return tabApi
        end
        -- called by us: SlopUI's own autoLoad uses task.defer, which Matcha never runs
        function win:Load() window:LoadConfiguration() end
        return win
    end

    function lib:Notify(title, content, duration, kind)
        window:Notify({ title = title, content = content, duration = duration, type = kind })
    end

    return lib
end)()

-- ==========================================
-- SECTION 1: SYSTEM CONTROLLERS & THREAD TERMINATOR
-- ==========================================
if _G.SOLAR_Kill then
    pcall(function() return _G.SOLAR_Kill() end)
end

local MAIN, Macro, TUNE, OFFSETS, VK, Phases, Controller, controller, controllerR
local ROD, ROD_KIND, DreambreakerActive, mouseHeld, mouse2Held, KILL
local tapKey, reliableScreenClick, enableRobloxInput, InstaCatch, FastCatch, WaterWalk, AutoTotem
local startMacroCycle, stopMacroCycle, clearMacroPhaseCache, macroTick, restoreInstaCatch, fishingMinigameActive, macroHeartbeatConnection
local playerAddedConnection, playerRemovingConnection

KILL = false
_G.SOLAR_Kill = function()
    KILL = true
    if Macro then Macro.cycleEnabled = false end
    if type(restoreInstaCatch) == "function" then pcall(restoreInstaCatch, true) end
    if FastCatch and type(FastCatch.restore) == "function" then pcall(FastCatch.restore, true) end
    if WaterWalk then WaterWalk.enabled = false; WaterWalk.levelY = nil end
    if AutoTotem then AutoTotem.enabled = false; AutoTotem.generation = (AutoTotem.generation or 0) + 1 end
    if macroHeartbeatConnection then pcall(function() macroHeartbeatConnection:Disconnect() end); macroHeartbeatConnection = nil end
    if playerAddedConnection then pcall(function() playerAddedConnection:Disconnect() end); playerAddedConnection = nil end
    if playerRemovingConnection then pcall(function() playerRemovingConnection:Disconnect() end); playerRemovingConnection = nil end
    if mouseHeld and type(mouse1release) == "function" then pcall(mouse1release) end
    if mouse2Held and type(mouse2release) == "function" then pcall(mouse2release) end
    mouseHeld, mouse2Held = false, false
end

-- ==========================================
-- SECTION 2: INITIALIZATION OF STATES
-- ==========================================
MAIN = {
    auto_cast_enabled = true, cast_mode = "perfect", auto_shake_enabled = true, auto_reel_enabled = true,
    tracker_mode = "predict", cast_timeout_ms = 15000, pre_cast_delay_ms = 0, post_cast_delay_ms = 150, cast_on_timeout = true,
    completion_threshold = 99.7, shake_interval_ms = 25, watchdog_enabled = true, watchdog_stall_sec = 12, lullaby_mode = "prismatic",
    minimum_cast_power = 5, health_check_enabled = true, health_threshold = 30, perfect_tolerance = 0.6,
    fast_catch_enabled = false, fast_catch_power = 1.2, fast_catch_threshold = 99.4, fast_catch_grace_ms = 300,
    fast_catch_suppress_ms = 900, fast_catch_recast_delay_ms = 250,
    requiem_rhythm_ms = 450,
    lemonade_rhythm_ms = 500,
}

AutoTotem = {
    enabled = false,
    busy = false,
    generation = 0,
    dayTotem = "Sundial Totem",
    nightTotem = "Aurora Totem",
    lastCycleWasDay = nil,
    lastUseAt = 0,
    lastMissingNoticeAt = 0,
}

Macro = {
    phase = "OFF", powerPercent = "", progressPercent = "", castThreshold = 96.0, randomThreshold = nil, castWaitTimeoutMs = 15000, fishingEndGraceMs = 100,
    castStartedAt = 0, castReleasedAt = 0, castBarSeen = false, fishingLostAt = 0, completionReached = false, outcomeResolved = false, fishCaughtCount = 0,
    fishLostCount = 0, castTimeoutCount = 0, shakingIntervalMs = 25, lastShakedAt = 0, ActivatedUiNav = false, cycleEnabled = false, wdSig = "", wdSignalAt = 0,
    wdRecoveryAt = 0, wdRecoveryStage = 0, wdRodCheckAt = 0, wdRodStreak = 0, wdRodEquipAt = 0, fhHoldStartedAt = 0, fhMotionAt = 0,
    fhLastFish = nil, fhLastBar = nil, fhLastProg = nil, completionReachedAt = 0, suppressMinigameUntil = 0, nextCycleAt = 0, tickErrorStreak = 0,
    shakeStartedAt = 0, shakeSeenAt = 0, reelWaitStartedAt = 0, lowHealthNotified = false,
    hadMetricsLastTick = false, fishInputReadyAt = 0, startupActive = false, startupStartedAt = 0, startupStartFish = nil, reelBar = nil,
    fishInst = nil, playerbar = nil, reelVerifiedAt = 0, castChargeLastPct = nil, castChargeMotionAt = 0,
}

TUNE = {
    predict = {
        Kp = 1.25, Ki = 0.06, Kd = 1.85, PdClamp = 34.0, IntegralClamp = 130.0, BarRatioFromSide = 0.6, CenterZoneRatio = 0.05,
        CenterPulsePeriodS = 0.032, CenterPulseHoldS = 0.012, CenterReleaseBlipS = 0.012, CenterWeakPeriodS = 0.032, CenterWeakHoldS = 0.008,
        OnThreshold = 7.0, UsePrediction = true, FishPredT = 0.165, BarPredT = 0.028, RightMoveLeadT = 0.085,
        FishVelAlpha = 0.82, BarVelAlpha = 0.78, PositionAlpha = 0.9, ControlAlpha = 0.94,
        InputReadyMs = 0, TickMs = 20
    },
    hybrid = {
        EdgeBoundary = 0.1, CloseThreshold = 0.0055, PredictionStrength = 13.0, Resilience = 0.0, EnableHardCorrection = true,
        Kp = 2.7, Ki = 0.08, Kd = 3.6, PdClamp = 48.0, IntegralClamp = 130.0, BarRatioFromSide = 0.6, CenterZoneRatio = 0.05,
        CenterPulsePeriodS = 0.016, CenterPulseHoldS = 0.013, CenterReleaseBlipS = 0.006, CenterWeakPeriodS = 0.017, CenterWeakHoldS = 0.01,
        OnThreshold = 3.5, UsePrediction = false, FishPredT = 0.23, BarPredT = 0.045, RightMoveLeadT = 0.16,
        HoldAcceleration = 0.62, ReleaseAcceleration = -0.3, MaxVelocity = 1.05, FishVelAlpha = 0.9, BarVelAlpha = 0.86, PositionAlpha = 0.98, ControlAlpha = 0.99
    },
    spam = { CloseThreshold = 0.01, DerivativeGain = 0.55, EdgeBoundary = 0.1, NeutralDutyCycle = 0.5, PredictionStrength = 7.5, ProportionalGain = 0.42, Resilience = 0.0, VelocityDamping = 38 }
}

-- Instance offsets measured in live memory (Fisch, Matcha 1.0.0). A Roblox update can move them.
-- 2026-12-15: FrameSizeX and FramePositionX re-checked against AbsoluteSize/AbsolutePosition.
OFFSETS = {
    FrameVisible               = 0xF1C,
    ScreenGuiEnabled           = 0x404,
    FramePositionX             = 0x2A8,
    FrameSizeX                 = 0x2C8,
    GuiObjectRotation          = 0xD0,
}

-- Offset auto-update: every load pulls offsets.hpp and overwrites the defaults
-- below. Third-party data: if it is down or unparsable the defaults stay, and a
-- new Size/Position offset must match AbsoluteSize in live memory first.
local OFFSETS_URL = "https://getvexor.fyi/offsets.hpp"

local function parseOffset(source, namespace, field)
    local block = source:match("namespace%s+" .. namespace .. "%s*{(.-)\n%s*}")
    if not block then return nil end
    local value = block:match("%f[%w_]" .. field .. "%s*=%s*(0x%x+)") or block:match("%f[%w_]" .. field .. "%s*=%s*(%d+)")
    value = value and tonumber(value) or nil
    return (value and value > 0 and value < 0x2000) and value or nil
end

local function loadOffsetsFromUrl()
    if type(game.HttpGet) ~= "function" then return end
    local ok, body = pcall(function() return game:HttpGet(OFFSETS_URL) end)
    if not ok or type(body) ~= "string" or #body == 0 then
        warn("[SOLAR] Failed to fetch offsets from " .. OFFSETS_URL .. ", using built-in defaults.")
        return
    end

    local parsed = {
        FramePositionX    = parseOffset(body, "GuiObject", "Position"),
        FrameSizeX        = parseOffset(body, "GuiObject", "Size"),
        GuiObjectRotation = parseOffset(body, "GuiObject", "Rotation"),
        ScreenGuiEnabled  = parseOffset(body, "GuiObject", "ScreenGui_Enabled"),
        FrameVisible      = parseOffset(body, "GuiObject", "Visible"),
    }

    local function sizeMatches(offset)
        local checked, good = 0, 0
        for _, frame in ipairs(Players.LocalPlayer.PlayerGui:GetDescendants()) do
            pcall(function()
                if checked >= 100 or frame.ClassName ~= "Frame" or frame.Parent.ClassName ~= "Frame" then return end
                local address, size, parentSize = tonumber(frame.Address), frame.AbsoluteSize, frame.Parent.AbsoluteSize
                if size.X <= 0 then return end
                checked = checked + 1
                local expected = parentSize.X * memory_read("float", address + offset) + memory_read("int", address + offset + 4)
                if math.abs(expected - size.X) <= 2 then good = good + 1 end
            end)
        end
        return checked >= 10 and good >= checked * 0.8
    end
    local sizeChanged = parsed.FrameSizeX and parsed.FrameSizeX ~= OFFSETS.FrameSizeX
    local positionChanged = parsed.FramePositionX and parsed.FramePositionX ~= OFFSETS.FramePositionX
    if (sizeChanged or positionChanged) and not sizeMatches(parsed.FrameSizeX or OFFSETS.FrameSizeX) then
        warn("[SOLAR] Remote Size/Position offsets failed the live check, keeping built-in defaults.")
        parsed.FrameSizeX, parsed.FramePositionX = nil, nil
    end

    local count = 0
    for key, value in pairs(parsed) do
        OFFSETS[key] = value
        count = count + 1
    end
    if count > 0 then
        print("[SOLAR] Loaded " .. count .. " offset(s) for " .. (body:match("Roblox Version%s*:%s*(version%-%x+)") or "unknown version"))
    else
        warn("[SOLAR] No usable offsets at " .. OFFSETS_URL .. ", using built-in defaults.")
    end
end
pcall(loadOffsetsFromUrl)

VK = {
    Enter = 0x0D,
    Backslash = 0xDC,
    Shift = 0x10,
}

local KNOWN_RODS = {
    "Pinion's Aria", "Onirifalx", "Wind Elemental", "Tranquility Rod", "Rod Of The Depths", "Rod Of Time", "Flimsy Rod", "Training Rod",
    "Plastic Rod", "Steady Rod", "Tryhard Rod", "Reinforced Rod", "Phoenix Rod",
    "Mythical Rod", "No-Life Rod", "Sunken Rod", "Trident Rod",
    "Kings Rod", "Wisdom Rod", "Toxinburst Rod", "The Lost Rod",
    "Riptide Rod", "Lucid Rod", "Celestial Rod", "Seasons Rod",
    "Krampus's Rod", "Precision Rod", "Resourceful Rod", "Toxic Spire Rod",
    "Gardenkeeper Rod", "Plaguereaver", "Lemonade Serenade", "Voyager Rod", "Vineweaver Rod", "Dreambreaker Rod",
    "Bellona's Waraxe", "Masterline Rod", "Requiem", "Splitbranch Twig", "MiguRod",
    "Lullaby", "Ruinous Oath", "Olympian Godbreaker", "Noiseform", "Hades' Soul-Scythe",
    "Hades Soul-Scythe", "Hades' Soul Scythe", "Duskwire", "Darkheart",
    "Bloomspire", "Bloomspire: Blooming Splendor"
}

local LullabyBoxes = {
    prismatic = { {-10, 10}, {110, 130}, {230, 250} },
}
local Pinion = { notesCaught = 0, noteCounted = false, resonanceActive = false }
local Lullaby = { inside = { false, false, false }, lastClickAt = 0 }
local Migu = { wasVisible = false, fired = false, fireAt = 0 }
local Split = { lastClickAt = 0 }
local Requiem = { holding = false, phaseUntil = 0, active = false }
local Lemonade = { holding = false, phaseUntil = 0 }
local Noiseform = {
    bar = nil, baseline = {}, baselineUntil = 0, nextScanAt = 0,
    warningSignature = nil, warningAt = 0, targetX = nil, targetUntil = 0,
    zonesVisible = false,
}
ROD, ROD_KIND, DreambreakerActive, mouseHeld, mouse2Held = "", "default", false, false, false

-- ==========================================
-- SECTION 3: CORE UTILITIES & CHARACTER HELPERS
-- ==========================================
local function getLP() return Players.LocalPlayer end
local function getWorkspaceRoot() return Workspace end
local function getPlayerGui() local lp = getLP() return lp and (lp:FindFirstChildOfClass("PlayerGui") or lp:FindFirstChild("PlayerGui")) end

local function findChild(parent, name)
    if not parent then return nil end
    local ok, v = pcall(function() return parent:FindFirstChild(name) end)
    return ok and v or nil
end

local function findDesc(root, name, depth)
    if not root or (depth or 0) > 8 then return nil end
    local ok, ch = pcall(function() return root:GetChildren() end)
    if not ok or not ch then return nil end
    for _, c in ipairs(ch) do if c.Name == name then return c end end
    for _, c in ipairs(ch) do
        local d = findDesc(c, name, (depth or 0) + 1)
        if d then return d end
    end
end

local function isDescendantOf(inst, parent)
    if not inst or not parent then return false end
    local ok, result = pcall(function() return inst:IsDescendantOf(parent) end)
    return ok and result == true
end

local function getCharacterModel() local lp = getLP() if not lp then return nil end local ws = getWorkspaceRoot() return ws and findChild(ws, lp.Name) or lp.Character end
local function getHotbarGui() local pg = getPlayerGui() if not pg then return nil end local bp = findChild(pg, "backpack") return bp and findChild(bp, "hotbar") or nil end

local function getEquippedToolName()
    local char = getCharacterModel(); if not char then return "" end
    local ok, kids = pcall(function() return char:GetChildren() end)
    if not ok or not kids then return "" end
    for _, c in ipairs(kids) do if c.ClassName == "Tool" then return c.Name end end
    return ""
end

local function isAnythingEquipped() return getEquippedToolName() ~= "" end

-- ==========================================
-- SECTION 4: SAFE MEMORY PRIMITIVES
-- ==========================================
local function instAddr(inst) if not inst then return nil end local ok, a = pcall(function() return inst.Address end) return (ok and a) and tonumber(a) or nil end

local function readMemoryTyped(memType, addr, fallback)
    if not addr or addr <= 4096 or type(memory_read) ~= "function" then return fallback end
    -- pcall(memory_read, ...) instead of pcall(function() ... end): the closure
    -- form allocated a new function on every read, thousands of times a second.
    local ok, v = pcall(memory_read, memType, addr)
    return (ok and v) or fallback
end

local function readFloat(addr) return readMemoryTyped("float", addr, 0.0) end
local function readInt(addr) return readMemoryTyped("int", addr, 0) end
local function readByte(addr) return readMemoryTyped("byte", addr, 0) end

-- ==========================================
-- SECTION 5: GUI READERS & POSITION ANALYZERS
-- ==========================================
local function readUDim2Offset(frame, baseOffset)
    local a = instAddr(frame); if not a then return 0, 0, 0, 0 end
    local b = a + baseOffset
    return readFloat(b), readInt(b+4), readFloat(b+8), readInt(b+12)
end

-- Every caller except readNotePosition uses only the X scale, but the full
-- UDim2 read costs 4 native memory reads. During the reel minigame that ran
-- ~20 reads per tick at 100Hz, which is what stalls Matcha's native bridge.
local function readUDim2ScaleX(frame, baseOffset)
    local a = instAddr(frame); if not a then return 0 end
    return readFloat(a + baseOffset)
end
local function readFramePos(frame) return readUDim2ScaleX(frame, OFFSETS.FramePositionX) end
local function readFrameSize(frame) return readUDim2ScaleX(frame, OFFSETS.FrameSizeX) end

local function readBoolProperty(inst, propertyName, offset)
    if not inst then return false end
    local ok, v = pcall(function() return inst[propertyName] end)
    if ok and type(v) == "boolean" then return v end
    local a = instAddr(inst); if not a then return true end
    return readByte(a + offset) ~= 0
end

local function isScreenGuiEnabled(gui) return readBoolProperty(gui, "Enabled", OFFSETS.ScreenGuiEnabled) end
local function isGuiVisible(inst) return readBoolProperty(inst, "Visible", OFFSETS.FrameVisible) end

local function readGuiText(inst)
    if not inst then return "" end
    local ok, v = pcall(function() return inst.Text end)
    if ok and type(v) == "string" and v ~= "" then return v end
    local ok2, v2 = pcall(function() return inst.Value end)
    return (ok2 and type(v2) == "string") and v2 or ""
end

local function readAbsCenter(inst)
    if not inst then return nil end
    local okP, pos = pcall(function() return inst.AbsolutePosition end)
    local okS, size = pcall(function() return inst.AbsoluteSize end)
    if not (okP and pos and okS and size) then return nil end
    if size.X <= 1 or size.Y <= 1 then return nil end
    return math.floor(pos.X + size.X / 2 + 0.5), math.floor(pos.Y + size.Y / 2 + 0.5)
end

-- ==========================================
-- SECTION 6: INVENTORY & TOOL CONTROL
-- ==========================================
local function normalizeRodText(s) s = s or ""; s = s:gsub("\r", "\n"):gsub("<[^>]+>", ""):gsub("<[^>]*$", ""):gsub("[ \t]+", " "):gsub("\n+", "\n") return (s:gsub("^%s*(.-)%s*$", "%1")) end

local function extractPureRodName(text)
    text = normalizeRodText(text); if text == "" then return "" end
    for _, r in ipairs(KNOWN_RODS) do if text:find(r, 1, true) then return r end end
    for line in text:gmatch("[^\n]+") do
        line = line:gsub("^%s*(.-)%s*$", "%1")
        if line:lower():find("%f[%w]rod%f[%W]") or line == "Pinion's Aria" then return line end
    end
    return ""
end

local function getHotbarRodName()
    local hotbar = getHotbarGui(); if not hotbar then return "" end
    local fallback = ""
    local ok, kids = pcall(function() return hotbar:GetChildren() end)
    if not ok or not kids then return "" end
    for _, slot in ipairs(kids) do
        if slot.ClassName == "ImageButton" and slot.Name == "ItemTemplate" then
            local nameInst = findChild(slot, "ItemName")
            if nameInst then
                local t = normalizeRodText(readGuiText(nameInst))
                local pure = extractPureRodName(t)
                if pure ~= "" then return pure end
                if t ~= "" and fallback == "" then fallback = t end
            end
        end
    end
    return fallback
end

local function isTranquilityRod(t) return (t or ""):lower():find("tranquility", 1, true) ~= nil end
local function isTryhardRod(t) return (t or ""):lower():find("tryhard rod", 1, true) ~= nil end

local function classifyRod(text)
    text = (text or ""):lower(); if text == "" then return "default" end
    if text:find("bellona", 1, true) and text:find("waraxe", 1, true) then return "bellona" end
    if text:find("bloomspire", 1, true) and text:find("blooming splendor", 1, true) then return "blooming_splendor" end
    if text:find("masterline",   1, true) then return "masterline" end
    if text:find("tranquility",  1, true) then return "tranquility" end
    if text:find("pinion",       1, true) then return "pinion" end
    if text:find("onirifalx",    1, true) then return "onirifalx" end
    if text:find("wind elemental", 1, true) then return "wind_elemental" end
    if text:find("dreambreaker", 1, true) then return "dreambreaker" end
    if text:find("plaguereaver", 1, true) then return "plaguereaver" end
    if text:find("lemonade serenade", 1, true) then return "lemonade_serenade" end
    if text:find("requiem",      1, true) then return "requiem" end
    if text:find("splitbranch",  1, true) and text:find("twig", 1, true) then return "splitbranch" end
    if text:find("migu",         1, true) then return "migu" end
    if text:find("lullaby",      1, true) then return "lullaby" end
    if text:find("noiseform",    1, true) then return "noiseform" end
    if text:find("ruinous",      1, true) then return "ruinous" end
    if text:find("hades", 1, true) and (text:find("soul-scythe", 1, true) or text:find("soul scythe", 1, true)) then return "hades_soul_scythe" end
    return "default"
end

local function toolNameLooksLikeRod(name)
    name = (name or ""):lower(); if name == "" then return false end
    if name:find("rod", 1, true) or name:find("oath", 1, true) or name:find("noiseform", 1, true) then return true end
    for _, r in ipairs(KNOWN_RODS) do
        if name == r:lower() then return true end
    end
    return false
end

local function isRodTool(tool)
    return tool:FindFirstChild("rodClient") ~= nil or toolNameLooksLikeRod(tool.Name)
end

local function equipFishingRod()
    local player = getLP()
    local char = player and player.Character; if not char then return nil end
    local held = char:FindFirstChildOfClass("Tool")
    if held and isRodTool(held) then return held end
    -- A failed search walks the hotbar and sorts it through the native bridge; the 10 ms macro tick
    -- must not repeat that, so a failure backs off for a second.
    if os.clock() < (Macro.equipRetryAt or 0) then return nil end
    Macro.equipRetryAt = os.clock() + 1
    -- Matcha has no Humanoid:EquipTool, so press the rod's hotbar number key.
    local hotbar = getHotbarGui(); if not hotbar then return nil end
    local backpack = player:FindFirstChildOfClass("Backpack"); if not backpack then return nil end
    local rods = {}
    for _, tool in ipairs(backpack:GetChildren()) do
        if tool.ClassName == "Tool" and isRodTool(tool) then rods[#rods + 1] = tool.Name end
    end
    local slots = {}
    for _, slot in ipairs(hotbar:GetChildren()) do
        if slot.ClassName == "ImageButton" and slot.Name == "ItemTemplate" then slots[#slots + 1] = slot end
    end
    table.sort(slots, function(x, y) return x.AbsolutePosition.X < y.AbsolutePosition.X end)
    for i, slot in ipairs(slots) do
        local label = readGuiText(findChild(slot, "ItemName"))
        for _, rod in ipairs(rods) do
            -- the label carries mutations, e.g. "Menacing Spirit Onirifalx"
            if i <= 9 and label:find(rod, 1, true) then
                tapKey(0x30 + i, 80)
                task.wait(0.35)
                local tool = char:FindFirstChildOfClass("Tool")
                if tool and isRodTool(tool) then Macro.equipRetryAt = 0 return tool end
                return nil
            end
        end
    end
    return nil
end

local function ensureRodEquipped() return equipFishingRod() ~= nil end

-- ==========================================
-- SECTION 7: MINIGAME DETECTORS & PINION
-- ==========================================
local function getShakeGui()
    local pg = getPlayerGui(); if not pg then return nil end
    local gui = findChild(pg, "shakeui")
    if not gui or not isScreenGuiEnabled(gui) then return nil end
    return gui
end

local function shakeButtonInst()
    local gui = getShakeGui(); if not gui then return nil end
    local safe = findChild(gui, "safezone"); if not safe then return nil end
    local ok, kids = pcall(function() return safe:GetChildren() end)
    if not ok or not kids then return nil end
    for _, c in ipairs(kids) do
        if c.ClassName == "ImageButton" then return c end
    end
    return nil
end

local function shakeButtonVisible() return shakeButtonInst() ~= nil end

local function resolvePowerBar()
    local char = getCharacterModel(); if not char then return nil end
    local hrp  = findChild(char, "HumanoidRootPart"); if not hrp then return nil end
    local powerGui = findChild(hrp, "power"); if not powerGui then return nil end
    local queue = { powerGui }
    while #queue > 0 do
        local cur = table.remove(queue, 1)
        local ok, children = pcall(function() return cur:GetChildren() end)
        if ok and children then
            for _, c in ipairs(children) do
                if c.Name == "bar" and c.ClassName == "Frame" then return c end
                table.insert(queue, c)
            end
        end
    end
    return nil
end

local function readPowerBarPercent(frame)
    local a = instAddr(frame); if not a then return nil end
    local scaleY = readFloat(a + OFFSETS.FrameSizeX + 0x8)
    if scaleY ~= scaleY or scaleY < -0.05 or scaleY > 1.5 then return nil end
    return math.max(0.0, math.min(100.0, scaleY * 100.0))
end

local function getReelGui()
    local pg = getPlayerGui(); if not pg then return nil end
    return findChild(pg, "reel")
end

local function reelGuiVisible(reel)
    reel = reel or getReelGui()
    return reel and isScreenGuiEnabled(reel) or false
end

local function getReelProgressContext()
    local reel = getReelGui(); if not reel then Macro.progressCtx = nil return nil end
    -- Four FindFirstChild calls per tick hit the native bridge 50-100 times a second; reuse the
    -- result and re-verify it twice a second.
    local cached, nowMs = Macro.progressCtx, tick() * 1000
    if cached and nowMs - Macro.progressCtxAt < 500 then return cached end
    Macro.progressCtx = nil
    local controlBar = Macro.reelBar
    if not isDescendantOf(controlBar, reel) then controlBar = findChild(reel, "bar") end
    if not controlBar then return nil end
    local progressFrame = findChild(controlBar, "progress"); if not progressFrame then return nil end
    local progressBar   = findChild(progressFrame, "bar");   if not progressBar then return nil end
    Macro.progressCtx = { reel = reel, controlBar = controlBar, progressBar = progressBar }
    Macro.progressCtxAt = nowMs
    return Macro.progressCtx
end

local function readProgressBarPercent(frame) local x = readFrameSize(frame); if x ~= x or x < -0.05 or x > 1.5 then return nil end return math.max(0.0, math.min(100.0, x * 100.0)) end

local function getTranquilityGui() local pg = getPlayerGui() return pg and findChild(pg, "TranquilityRodRhythmGame") or nil end
local function getTranquilityRoot() local g = getTranquilityGui() return g and findChild(g, "RhythmGame") or nil end
local function getTranquilityLaneContainer(root) root = root or getTranquilityRoot() return root and findChild(root, "LaneContainer") or nil end
local function getTranquilityHealthFill(root) root = root or getTranquilityRoot(); if not root then return nil end local hb = findChild(root, "HealthBar") return hb and findChild(hb, "Fill") or nil end
local function readTranquilityProgressPercent(root) local fill = getTranquilityHealthFill(root); return fill and readProgressBarPercent(fill) or nil end
local function readNotePosition(frame) local x, ox, y, oy = readUDim2Offset(frame, OFFSETS.FramePositionX) return { sx = x, ox = ox, sy = y, oy = oy } end
local function getFishingCompletionPercent() local ctx = getReelProgressContext(); return (ctx and ctx.progressBar) and readProgressBarPercent(ctx.progressBar) or nil end

local function getReelBarContext()
    local reel = getReelGui()
    if not reel or not isScreenGuiEnabled(reel) then
        Macro.reelBar = nil; Macro.fishInst = nil; Macro.playerbar = nil
        Macro.reelVerifiedAt = 0
        return nil
    end
    if Macro.reelBar and Macro.fishInst and Macro.playerbar then
        local nowMs = tick() * 1000
        if nowMs - Macro.reelVerifiedAt >= 500 then
            local ok, cacheValid = pcall(function()
                return Macro.reelBar.Name == "bar"
                    and Macro.fishInst.Name == "fish"
                    and Macro.playerbar.Name == "playerbar"
                    and isDescendantOf(Macro.reelBar, reel)
                    and isDescendantOf(Macro.fishInst, Macro.reelBar)
                    and isDescendantOf(Macro.playerbar, Macro.reelBar)
            end)
            if ok and cacheValid then
                Macro.reelVerifiedAt = nowMs
            else
                Macro.reelBar = nil; Macro.fishInst = nil; Macro.playerbar = nil
            end
        end
        if Macro.reelBar then
            return { bar = Macro.reelBar, fish = Macro.fishInst, playerbar = Macro.playerbar }
        end
    end
    local barFrame = findChild(reel, "bar"); if not barFrame then return nil end
    Macro.reelBar   = barFrame
    Macro.fishInst  = findChild(barFrame, "fish")
    Macro.playerbar = findChild(barFrame, "playerbar")
    if not (Macro.fishInst and Macro.playerbar) then
        Macro.reelBar = nil; return nil
    end
    Macro.reelVerifiedAt = tick() * 1000
    return { bar = barFrame, fish = Macro.fishInst, playerbar = Macro.playerbar }
end

local function hasActiveFishingContext(ctx)
    ctx = ctx or getReelBarContext()
    return ctx and ctx.fish and ctx.playerbar and true or false
end

local function reelMetricsSane(ctx)
    if not ctx or not ctx.fish or not ctx.playerbar then return false end
    -- No isGuiVisible here: Matcha has no Visible property and neither known offset holds it on
    -- version-c1f9d027352b4852 (the fish reads 0 while on screen), which blocked every reel input.
    local fw = readFrameSize(ctx.fish)
    local fc = (readFramePos(ctx.fish)) + fw / 2.0
    local bc = (readFramePos(ctx.playerbar))
    local bw = (readFrameSize(ctx.playerbar))
    if fc ~= fc or fc < -0.5 or fc > 1.5 then return false end
    if bc ~= bc or bc < -0.5 or bc > 1.5 then return false end
    if fw ~= fw or fw < 0.001 or fw > 1.0 then return false end
    if bw ~= bw or bw < 0.001 or bw > 1.0 then return false end
    return true
end

local function getAllReelContexts()
    local pg = getPlayerGui(); if not pg then return {} end
    local out = {}
    local ok, kids = pcall(function() return pg:GetChildren() end)
    if not ok or not kids then return out end
    for _, ch in ipairs(kids) do
        if ch.Name == "reel" and isScreenGuiEnabled(ch) then
            local bar = findChild(ch, "bar")
            if bar and isGuiVisible(bar) then
                local fish = findChild(bar, "fish")
                local pbar = findChild(bar, "playerbar")
                if fish and pbar and isGuiVisible(fish) and isGuiVisible(pbar) then
                    local x = 0
                    local okP, pos = pcall(function() return bar.AbsolutePosition end)
                    if okP and pos then x = pos.X end
                    table.insert(out, { bar = bar, fish = fish, playerbar = pbar, x = x })
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.x < b.x end)
    return out
end

local function handleMiguShift()
    if ROD_KIND ~= "migu" then
        Migu.wasVisible = false; Migu.fired = false; Migu.fireAt = 0
        return
    end
    local reel = getReelGui()
    local ca = reel and findChild(reel, "counterAttack") or nil
    local visible = (ca and isGuiVisible(ca)) and true or false
    local now = tick() * 1000
    if visible and not Migu.wasVisible then
        Migu.wasVisible = true; Migu.fired = false; Migu.fireAt = now + 480
        return
    end
    if (not visible) and Migu.wasVisible then
        Migu.wasVisible = false; Migu.fired = false; Migu.fireAt = 0
        return
    end
    if not visible then return end
    if (not Migu.fired) and Migu.fireAt ~= 0 and now >= Migu.fireAt then
        tapKey(VK.Shift, 30)
        Migu.fired = true
    end
end

local function findSplitbranchTarget()
    local pg = getPlayerGui(); if not pg then return nil end
    local fs = findChild(pg, "FishSelection"); if not fs then return nil end
    local queue = { fs }
    while #queue > 0 do
        local cur = table.remove(queue, 1)
        if cur.ClassName:find("Button", 1, true) and isGuiVisible(cur) then
            local ok, desc = pcall(function() return cur:GetDescendants() end)
            if ok and desc then
                for _, d in ipairs(desc) do
                    if d.ClassName:find("Text", 1, true) then
                        local t = (readGuiText(d) or ""):gsub("%s+", "")
                        if t ~= "" then return cur end
                    end
                end
            end
        end
        local ok2, ch = pcall(function() return cur:GetChildren() end)
        if ok2 and ch then for _, c in ipairs(ch) do table.insert(queue, c) end end
    end
    return nil
end

local function handleSplitbranch()
    if ROD_KIND ~= "splitbranch" then return end
    local now = tick() * 1000
    if now - Split.lastClickAt < 700 then return end
    local target = findSplitbranchTarget(); if not target then return end
    local cx, cy = readAbsCenter(target); if not cx then return end
    reliableScreenClick(cx, cy)
    Split.lastClickAt = now
end

local function readRotation(inst)
    local a = instAddr(inst); if not a then return nil end
    local ok, v = pcall(function() return memory_read("float", a + OFFSETS.GuiObjectRotation) end)
    return (ok and type(v) == "number") and v or nil
end

local function getMetronomeTicker()
    local reel = getReelGui();            if not reel then return nil end
    local bar = findChild(reel, "bar");   if not bar then return nil end
    local det = findChild(bar, "Details");if not det then return nil end
    local met = findChild(det, "Metronome"); if not met then return nil end
    return findChild(met, "Ticker")
end

local function handleLullaby()
    local ticker = getMetronomeTicker()
    if not ticker then
        Lullaby.inside[1] = false; Lullaby.inside[2] = false; Lullaby.inside[3] = false
        return
    end
    local r = readRotation(ticker); if not r then return end
    local boxes = LullabyBoxes[MAIN.lullaby_mode] or LullabyBoxes.prismatic
    local now = tick() * 1000
    for i = 1, 3 do
        local b = boxes[i]
        if b then
            local inside = (r >= b[1] and r <= b[2])
            if inside and not Lullaby.inside[i] and (now - Lullaby.lastClickAt) >= 90 then
                mouse1press(); task.wait(0.03); mouse1release()
                Lullaby.lastClickAt = tick() * 1000
            end
            Lullaby.inside[i] = inside
        else
            Lullaby.inside[i] = false
        end
    end
end

-- ==========================================
-- SECTION 8: PERIPHERAL & DIRECT EMULATORS
-- ==========================================
tapKey = function(vk, holdMs)
    if type(keypress) == "function" and type(keyrelease) == "function" then
        local pressOk = pcall(function() return keypress(vk) end)
        task.wait((holdMs or 30) / 1000)
        local releaseOk = pcall(function() return keyrelease(vk) end)
        return pressOk and releaseOk
    end
    return false
end

local function sendEnter() return tapKey(VK.Enter, 20) end

local function holdMouse(force)
    if mouseHeld then return end
    if type(mouse1press) == "function" then
        local ok = pcall(mouse1press)
        if ok then mouseHeld = true end
    end
end

local function releaseMouse(force)
    if not mouseHeld then return end
    if type(mouse1release) == "function" then
        local ok = pcall(mouse1release)
        if ok then mouseHeld = false end
    end
end

local function holdMouse2()
    if mouse2Held then return end
    if type(mouse2press) == "function" then
        local ok = pcall(mouse2press)
        if ok then mouse2Held = true end
    end
end

local function releaseMouse2()
    if not mouse2Held then return end
    if type(mouse2release) == "function" then
        local ok = pcall(mouse2release)
        if ok then mouse2Held = false end
    end
end

local function clickOnce()
    if type(mouse1click) == "function" then
        pcall(mouse1click)
    elseif type(mouse1press) == "function" and type(mouse1release) == "function" then
        pcall(mouse1press)
        task.wait(0.04)
        pcall(mouse1release)
    end
end

reliableScreenClick = function(x, y)
    if type(mousemoveabs) == "function" then
        pcall(function() return mousemoveabs(math.floor(x + 0.5), math.floor(y + 0.5)) end)
    end
    task.wait(0.03)
    clickOnce()
end

local function triggerShake(button)
    if sendEnter() then return true end
    local x, y = readAbsCenter(button)
    if x and y then
        reliableScreenClick(x, y)
        return true
    else
        return false
    end
end

local function forceReequipFishingRod()
    releaseMouse(true)
    releaseMouse2()
    local player = getLP()
    local character = player and player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if humanoid then
        pcall(function() return humanoid:UnequipTools() end)
        task.wait(0.15)
    end
    return equipFishingRod()
end

local AVAILABLE_TOTEMS = {
    "None", "Sundial Totem", "Meteor Totem", "Smokescreen Totem",
    "Windset Totem", "Tempest Totem", "Eclipse Totem", "Avalanche Totem",
    "Aurora Totem", "Starfall Totem", "Cursed Storm Totem", "Blue Moon Totem",
    "Blizzard Totem", "Frost Moon Totem", "Poseidon's Wrath Totem",
    "Zeus's Storm Totem", "Clear Cast Totem",
}

do
    local player = getLP()
    local backpack = player and player:FindFirstChildOfClass("Backpack")
    local known = {}
    for _, name in ipairs(AVAILABLE_TOTEMS) do known[name] = true end
    for _, tool in ipairs(backpack and backpack:GetChildren() or {}) do
        if tool.Name:find("Totem", 1, true) and not known[tool.Name] then
            known[tool.Name] = true
            AVAILABLE_TOTEMS[#AVAILABLE_TOTEMS + 1] = tool.Name
        end
    end
end

local HOTBAR_NUMBER_KEYS = {
    [1] = 0x31, [2] = 0x32, [3] = 0x33, [4] = 0x34, [5] = 0x35,
    [6] = 0x36, [7] = 0x37, [8] = 0x38, [9] = 0x39,
}

local function getGameClock()
    local ok, hour, label = pcall(function()
        local world = findChild(ReplicatedStorage, "world")
        local cycle = world and findChild(world, "cycle")
        if cycle then
            local cycleText = readGuiText(cycle):lower()
            if cycleText == "day" then return 12, "Day" end
            if cycleText == "night" then return 0, "Night" end
        end
        local clockTime = Lighting.ClockTime
        if type(clockTime) == "number" then
            local h = math.floor(clockTime)
            local m = math.floor((clockTime - h) * 60)
            return clockTime, string.format("%02d:%02d", h, m)
        end
        local timeOfDay = Lighting.TimeOfDay
        if type(timeOfDay) == "string" and timeOfDay ~= "" then
            local h, m = timeOfDay:match("^(%d+):(%d+)")
            if h then return tonumber(h) + (tonumber(m) or 0) / 60, string.format("%02d:%02d", h, m) end
        end
        local minutes = Lighting:GetMinutesAfterMidnight()
        if type(minutes) == "number" then return minutes / 60, tostring(minutes) end
        return nil, "Unknown"
    end)
    if ok and hour ~= nil then return hour, label end
    return nil, "Unknown"
end

local function isDaytime()
    local hour = getGameClock()
    if hour == nil then return true end
    return hour >= 6 and hour < 18
end

local function totemSearchToken(totemName)
    return normalizeRodText(totemName or ""):gsub(" [Tt]otem", ""):lower()
end

local function isMatchingTotemName(itemName, totemName)
    local token = totemSearchToken(totemName)
    local item = normalizeRodText(itemName or ""):lower()
    return token ~= "" and item:find(token, 1, true) ~= nil
end

local function findTotemToolIn(parent, totemName)
    if not parent then return nil end
    local ok, children = pcall(function() return parent:GetChildren() end)
    if not ok or not children then return nil end
    for _, child in ipairs(children) do
        if child.ClassName == "Tool" and isMatchingTotemName(child.Name, totemName) then return child end
    end
    return nil
end

local function findTotemTool(totemName)
    local player = getLP()
    local character = getCharacterModel()
    local equipped = findTotemToolIn(character, totemName)
    if equipped then return equipped, true end
    local backpack = player and player:FindFirstChildOfClass("Backpack") or nil
    return findTotemToolIn(backpack, totemName), false
end

local function findTotemHotbarSlot(totemName)
    if not totemName or totemName == "None" then return nil end
    local hotbar = getHotbarGui(); if not hotbar then return nil end
    local ok, children = pcall(function() return hotbar:GetChildren() end)
    if not ok or not children then return nil end

    local buttons = {}
    for order, button in ipairs(children) do
        if button.ClassName == "ImageButton" and button.Name == "ItemTemplate" then
            local visible = true
            pcall(function() visible = button.Visible ~= false end)
            if visible then
                local entry = { button = button, fallback = order, x = 0, y = 0, hasPosition = false, layout = order }
                pcall(function()
                    local position = button.AbsolutePosition
                    entry.x, entry.y, entry.hasPosition = position.X, position.Y, true
                end)
                pcall(function()
                    if type(button.LayoutOrder) == "number" then entry.layout = button.LayoutOrder end
                end)
                buttons[#buttons + 1] = entry
            end
        end
    end

    table.sort(buttons, function(a, b)
        if a.hasPosition and b.hasPosition and (a.x ~= b.x or a.y ~= b.y) then
            if math.abs(a.y - b.y) > 4 then return a.y < b.y end
            return a.x < b.x
        end
        if a.layout ~= b.layout then return a.layout < b.layout end
        return a.fallback < b.fallback
    end)

    for slot, entry in ipairs(buttons) do
        local label = findChild(entry.button, "ItemName")
        if isMatchingTotemName(readGuiText(label), totemName) then return slot end
    end
    return nil
end

local function useAutoTotem(totemName)
    if not totemName or totemName == "None" then return false, "No totem selected" end
    local slot = findTotemHotbarSlot(totemName)
    local key = slot and HOTBAR_NUMBER_KEYS[slot] or nil
    local tool = findTotemTool(totemName)
    if not key and not tool then return false, totemName .. " was not found in the hotbar or Backpack" end
    if type(mouse1press) ~= "function" or type(mouse1release) ~= "function" then return false, "Mouse input is unavailable" end

    local wasMacroEnabled = Macro and Macro.cycleEnabled == true
    AutoTotem.busy = true
    releaseMouse(true)
    releaseMouse2()
    if wasMacroEnabled and type(stopMacroCycle) == "function" then stopMacroCycle("OFF") end
    task.wait(0.5)

    local ok, err = pcall(function()
        enableRobloxInput()
        local equippedTool = findTotemToolIn(getCharacterModel(), totemName)
        if not equippedTool and key and type(keypress) == "function" and type(keyrelease) == "function" then
            if not tapKey(key, 150) then assert(false, "could not equip hotbar slot " .. tostring(slot)) end
            task.wait(0.45)
            equippedTool = findTotemToolIn(getCharacterModel(), totemName)
        end
        if not equippedTool then
            assert(false, totemName .. " did not equip" .. (slot and (" from slot " .. tostring(slot)) or "; put it in the hotbar"))
        end
        mouse1press()
        task.wait(0.15)
        mouse1release()
        task.wait(2.0)
    end)
    pcall(mouse1release)
    local rodEquipped = true
    if wasMacroEnabled then rodEquipped = equipFishingRod() ~= nil end
    AutoTotem.busy = false

    if wasMacroEnabled and Macro.cycleEnabled and type(startMacroCycle) == "function" then
        startMacroCycle(false, false)
    end
    if not ok then return false, tostring(err) end
    AutoTotem.lastUseAt = os.clock()
    if wasMacroEnabled and not rodEquipped then
        Lib:Notify("Auto Totem", "Totem used, but the fishing rod could not be re-equipped.", 4, "warning")
    end
    return true
end

local function startAutoTotemThread()
    AutoTotem.generation = AutoTotem.generation + 1
    local generation = AutoTotem.generation
    task.spawn(function()
        while not KILL and AutoTotem.enabled and generation == AutoTotem.generation do
            local okLoop, errLoop = pcall(function()
                local day = isDaytime()
                if AutoTotem.lastCycleWasDay == nil or AutoTotem.lastCycleWasDay ~= day then
                    local selected = day and AutoTotem.dayTotem or AutoTotem.nightTotem
                    if not selected or selected == "None" then
                        AutoTotem.lastCycleWasDay = day
                    else
                        local used, reason = useAutoTotem(selected)
                        if used then
                            AutoTotem.lastCycleWasDay = day
                            Lib:Notify("Auto Totem", selected .. " used for the " .. (day and "day" or "night") .. " cycle.", 3, "success")
                        elseif os.clock() - AutoTotem.lastMissingNoticeAt >= 20 then
                            AutoTotem.lastMissingNoticeAt = os.clock()
                            Lib:Notify("Auto Totem", reason or (selected .. " could not be used."), 4, "warning")
                        end
                    end
                end
            end)
            if not okLoop then
                warn("[SOLAR auto-totem]", errLoop)
            end
            task.wait(5)
        end
    end)
end

local function robloxActive()
    if type(isrbxactive) ~= "function" then return true end
    local ok, v = pcall(isrbxactive)
    return (not ok) or (v ~= false)
end

enableRobloxInput = function()
    if type(setrobloxinput) == "function" then
        pcall(function() return setrobloxinput(true) end)
    end
end

WaterWalk = {
    enabled = false,
    levelY = nil,
    heightOffset = 2.0,
}

local function captureWaterWalkLevel()
    local character = getCharacterModel()
    local root = findChild(character, "HumanoidRootPart")
    if not root then return false end
    local ok, position = pcall(function() return root.Position end)
    if not ok or not position then return false end
    WaterWalk.levelY = position.Y + WaterWalk.heightOffset
    return true
end

task.spawn(function()
    while not KILL do
        local waitTime = WaterWalk.enabled and 0.01 or 0.10
        local okLoop, errLoop = pcall(function()
            if WaterWalk.enabled and robloxActive() then
                if WaterWalk.levelY == nil then captureWaterWalkLevel() end
                local character = getCharacterModel()
                local root = findChild(character, "HumanoidRootPart")
                if root and WaterWalk.levelY then
                    pcall(function()
                        local position = root.Position
                        local velocity = root.AssemblyLinearVelocity
                        if position.Y <= WaterWalk.levelY + 0.15 and velocity.Y <= 0 then
                            root.Position = Vector3.new(position.X, WaterWalk.levelY, position.Z)
                            root.AssemblyLinearVelocity = Vector3.new(velocity.X, 0, velocity.Z)
                        end
                    end)
                end
            end
        end)
        if not okLoop then
            warn("[SOLAR water-walk]", errLoop)
            waitTime = 0.25
        end
        task.wait(waitTime)
    end
end)

local function clampn(v, lo, hi) if v < lo then return lo elseif v > hi then return hi else return v end end
local function posmod(v, m) m = math.max(0.001, m); local r = v % m return r < 0 and r + m or r end

local function getNoteContainer() local ctx = getReelBarContext() return (ctx and ctx.bar) and findChild(ctx.bar, "noteContainer") or nil end

local function getActiveNoteTarget()
    local nc = getNoteContainer(); if not nc then return nil end
    local best, bestY = nil, -999999.0
    for _, nm in ipairs({"note1", "note2"}) do
        local n = findChild(nc, nm)
        if n then
            local p = readNotePosition(n)
            if p.sy <= 0.55 and p.sy >= -30 and p.sy > bestY then bestY = p.sy; best = { sx = p.sx, sy = p.sy } end
        end
    end
    return best
end

local function pinionAdjust(fishCenter, barCenter, barWidth)
    local note = getActiveNoteTarget(); if not note or note.sy < -19.5 then return fishCenter end
    if not Pinion.noteCounted and note.sy >= -0.8 and note.sy <= 0.53 then
        local hw = barWidth / 2
        if note.sx >= barCenter - hw - 0.1 and note.sx <= barCenter + hw + 0.1 then
            Pinion.noteCounted = true; Pinion.notesCaught = Pinion.notesCaught + 1
        else
            Pinion.noteCounted = true; Pinion.notesCaught = 0; Pinion.resonanceActive = false
        end
    end
    if note.sy < -8 then Pinion.noteCounted = false end
    if Pinion.notesCaught >= 7 then Pinion.resonanceActive = true end
    if Pinion.resonanceActive then return note.sx end
    return (math.abs(note.sx - fishCenter) > barWidth) and note.sx or (fishCenter + note.sx) / 2
end

-- GuiObject.AnchorPoint isn't documented for Matcha; read it defensively and
-- assume center-anchored (0.5) when it's unavailable, since that's how the
-- reel's fish/playerbar frames are laid out.
local function anchorX(inst)
    local ok, ap = pcall(function() return inst.AnchorPoint end)
    if ok and ap then
        local okX, ax = pcall(function() return ap.X end)
        if okX and type(ax) == "number" and ax == ax then
            return ax
        end
    end
    return 0.5
end

-- Fish/bar center + bar width, normalized 0-1 across ctx.bar's width.
-- AbsolutePosition/AbsoluteSize are documented Matcha properties and reflect
-- the real on-screen layout, so they're tried first. Matcha can return them
-- zeroed for some frames; the raw UDim2 scale read via memory offsets is the
-- fallback for those cases.
local function readNormalizedReelMetrics(ctx)
    if not ctx or not ctx.bar or not ctx.fish or not ctx.playerbar then
        return nil
    end

    local okB, barPos = pcall(function() return ctx.bar.AbsolutePosition end)
    local okB2, barSize = pcall(function() return ctx.bar.AbsoluteSize end)
    local okF, fishPos = pcall(function() return ctx.fish.AbsolutePosition end)
    local okF2, fishSize = pcall(function() return ctx.fish.AbsoluteSize end)
    local okP, playerPos = pcall(function() return ctx.playerbar.AbsolutePosition end)
    local okP2, playerSize = pcall(function() return ctx.playerbar.AbsoluteSize end)

    if okB and okB2 and okF and okF2 and okP and okP2
        and barPos and barSize and fishPos and fishSize and playerPos and playerSize
        and barSize.X > 1
    then
        local fishCenter = ((fishPos.X + fishSize.X * 0.5) - barPos.X) / barSize.X
        local barCenter = ((playerPos.X + playerSize.X * 0.5) - barPos.X) / barSize.X
        local barWidth = playerSize.X / barSize.X
        if fishCenter == fishCenter and barCenter == barCenter and barWidth == barWidth and barWidth > 0 then
            return fishCenter, barCenter, barWidth
        end
    end

    local fishPX = readFramePos(ctx.fish)
    local fishSX = readFrameSize(ctx.fish)
    local playerPX = readFramePos(ctx.playerbar)
    local playerSX = readFrameSize(ctx.playerbar)
    if fishPX ~= fishPX or fishSX ~= fishSX or playerPX ~= playerPX or playerSX ~= playerSX then
        return nil
    end
    local fishCenter = fishPX + ((0.5 - anchorX(ctx.fish)) * fishSX)
    local barCenter = playerPX + ((0.5 - anchorX(ctx.playerbar)) * playerSX)
    local barWidth = playerSX
    if barWidth <= 0 then
        return nil
    end
    return fishCenter, barCenter, barWidth
end

local function resetNoiseformState()
    Noiseform.bar = nil
    Noiseform.baseline = {}
    Noiseform.baselineUntil = 0
    Noiseform.nextScanAt = 0
    Noiseform.warningSignature = nil
    Noiseform.warningAt = 0
    Noiseform.targetX = nil
    Noiseform.targetUntil = 0
    Noiseform.zonesVisible = false
end

local NOISEFORM_SHAPE_NAMES = {
    "circle", "square", "triangle", "diamond", "cross", "star",
    "hexagon", "pentagon", "rectangle", "heart",
}

local function noiseformShapeName(name)
    name = (name or ""):lower()
    for _, shape in ipairs(NOISEFORM_SHAPE_NAMES) do
        if name:find(shape, 1, true) then return shape end
    end
    return ""
end

-- Noiseform flashes the correct shape and then places three differently shaped
-- zones over the reel. Match the rendered image (or its geometric name) rather
-- than hard-coding asset IDs, since rod skins use the same mechanic with
-- different art.
local function noiseformVisualSignature(inst)
    if not inst then return nil end
    local className = tostring(inst.ClassName or "")
    local shapeName = noiseformShapeName(inst.Name)
    if className == "ImageLabel" or className == "ImageButton" then
        local okImage, image = pcall(function() return inst.Image end)
        if okImage and type(image) == "string" and image ~= "" then
            local rectOffset, rectSize, imageColor, rotation = "", "", "", 0
            pcall(function() rectOffset = tostring(inst.ImageRectOffset) end)
            pcall(function() rectSize = tostring(inst.ImageRectSize) end)
            pcall(function() imageColor = tostring(inst.ImageColor3) end)
            pcall(function() rotation = tonumber(inst.Rotation) or 0 end)
            rotation = math.floor((rotation % 360) / 5 + 0.5) * 5
            return table.concat({ "image", image, rectOffset, rectSize, imageColor, tostring(rotation) }, "|")
        end
    end
    if className:find("Text", 1, true) or className == "TextButton" then
        local text = normalizeRodText(readGuiText(inst)):lower()
        local textShape = noiseformShapeName(text)
        if textShape ~= "" then return "shape|" .. textShape end
    end
    if shapeName ~= "" then return "shape|" .. shapeName end
    return nil
end

local function noiseformVisualVisible(inst, reel)
    local className = tostring(inst.ClassName or "")
    local transparencyProperty = (className == "ImageLabel" or className == "ImageButton") and "ImageTransparency"
        or (className:find("Text", 1, true) and "TextTransparency" or nil)
    if transparencyProperty then
        local okTransparency, transparency = pcall(function() return inst[transparencyProperty] end)
        if okTransparency and type(transparency) == "number" and transparency >= 0.98 then return false end
    end
    local current = inst
    for _ = 1, 16 do
        if not current then return false end
        if tostring(current.ClassName or "") == "CanvasGroup" then
            local okGroup, groupTransparency = pcall(function() return current.GroupTransparency end)
            if okGroup and type(groupTransparency) == "number" and groupTransparency >= 0.98 then return false end
        end
        local okVisible, visible = pcall(function() return current.Visible end)
        if okVisible and type(visible) == "boolean" and not visible then return false end
        if current == reel then return isScreenGuiEnabled(reel) end
        local okParent, parent = pcall(function() return current.Parent end)
        if not okParent then return false end
        current = parent
    end
    return false
end

local function noiseformIgnoredVisual(inst, ctx, reel)
    if inst == ctx.fish or inst == ctx.playerbar then return true end
    local current = inst
    for _ = 1, 12 do
        if not current or current == reel then break end
        if current == ctx.fish or current == ctx.playerbar then return true end
        local name = (current.Name or ""):lower()
        if name == "progress" or name == "notecontainer" then return true end
        local okParent, parent = pcall(function() return current.Parent end)
        if not okParent then break end
        current = parent
    end
    return false
end

local function noiseformRelativeBounds(inst, ctx)
    local okB, barPosition = pcall(function() return ctx.bar.AbsolutePosition end)
    local okBS, barSize = pcall(function() return ctx.bar.AbsoluteSize end)
    local okP, position = pcall(function() return inst.AbsolutePosition end)
    local okS, size = pcall(function() return inst.AbsoluteSize end)
    if not (okB and okBS and okP and okS and barPosition and barSize and position and size) then return nil end
    if barSize.X <= 1 or barSize.Y <= 1 or size.X <= 0 or size.Y <= 0 then return nil end
    return {
        x = ((position.X + size.X * 0.5) - barPosition.X) / barSize.X,
        y = ((position.Y + size.Y * 0.5) - barPosition.Y) / barSize.Y,
        w = size.X / barSize.X,
        h = size.Y / barSize.Y,
        area = size.X * size.Y,
    }
end

local function noiseformInsideZoneBand(bounds)
    return bounds
        and bounds.x >= -0.05 and bounds.x <= 1.05
        and bounds.y >= -1.25 and bounds.y <= 2.25
        and bounds.w >= 0.005 and bounds.w <= 0.25
        and bounds.h >= 0.05 and bounds.h <= 4.0
end

local function noiseformDistinctZoneCenters(entries)
    local centers = {}
    for _, entry in ipairs(entries) do centers[#centers + 1] = entry.bounds.x end
    table.sort(centers)
    local count, previous = 0, nil
    for _, center in ipairs(centers) do
        if previous == nil or math.abs(center - previous) >= 0.045 then
            count, previous = count + 1, center
        end
    end
    return count
end

local function scanNoiseformZones(ctx, nowMs)
    local reel = getReelGui()
    if not reel or not ctx or not ctx.bar then return end
    if Noiseform.bar ~= ctx.bar then
        resetNoiseformState()
        Noiseform.bar = ctx.bar
        Noiseform.baselineUntil = nowMs + 450
    end

    local ok, descendants = pcall(function() return reel:GetDescendants() end)
    if not ok or not descendants then return end

    local visible = {}
    for _, inst in ipairs(descendants) do
        local signature = noiseformVisualSignature(inst)
        if signature
            and noiseformVisualVisible(inst, reel)
            and not noiseformIgnoredVisual(inst, ctx, reel)
        then
            local bounds = noiseformRelativeBounds(inst, ctx)
            visible[#visible + 1] = { inst = inst, signature = signature, bounds = bounds }
        end
    end

    if nowMs <= Noiseform.baselineUntil then
        for _, entry in ipairs(visible) do Noiseform.baseline[entry.inst] = true end
        return
    end

    local dynamic, zoneBand = {}, {}
    for _, entry in ipairs(visible) do
        if not Noiseform.baseline[entry.inst] then
            dynamic[#dynamic + 1] = entry
            if noiseformInsideZoneBand(entry.bounds) then zoneBand[#zoneBand + 1] = entry end
        end
    end

    local signatures = {}
    for _, entry in ipairs(zoneBand) do signatures[entry.signature] = true end
    local signatureCount = 0
    for _ in pairs(signatures) do signatureCount = signatureCount + 1 end
    local looksLikeZones = signatureCount >= 3 and noiseformDistinctZoneCenters(zoneBand) >= 3
    local warningIsFresh = Noiseform.warningSignature and nowMs - Noiseform.warningAt <= 4000

    if looksLikeZones and warningIsFresh and signatures[Noiseform.warningSignature] then
        local match
        for _, entry in ipairs(zoneBand) do
            if entry.signature == Noiseform.warningSignature
                and (not match or entry.bounds.area < match.bounds.area)
            then
                match = entry
            end
        end
        if match then
            Noiseform.targetX = clampn(match.bounds.x, 0, 1)
            Noiseform.targetUntil = nowMs + 450
            Noiseform.zonesVisible = true
            return
        end
    end

    if Noiseform.zonesVisible then
        Noiseform.warningSignature = nil
        Noiseform.warningAt = 0
    end
    Noiseform.zonesVisible = false

    -- Between zone waves there is only one correct-shape warning (flashed
    -- three times). Star-beam arrows share one signature too, but cannot match
    -- any of the three distinct zone signatures and are therefore harmless.
    local dynamicSignatures, dynamicSignatureCount = {}, 0
    for _, entry in ipairs(dynamic) do
        if not dynamicSignatures[entry.signature] then
            dynamicSignatures[entry.signature] = true
            dynamicSignatureCount = dynamicSignatureCount + 1
        end
    end
    if dynamicSignatureCount > 0 and dynamicSignatureCount <= 2 and not looksLikeZones then
        local warning
        for _, entry in ipairs(dynamic) do
            local area = entry.bounds and entry.bounds.area or 0
            if not warning or area > warning.area then
                warning = { signature = entry.signature, area = area }
            end
        end
        if warning then
            Noiseform.warningSignature = warning.signature
            Noiseform.warningAt = nowMs
        end
    end
end

local function noiseformAdjust(fishCenter, barCenter, barWidth, ctx)
    if ROD_KIND ~= "noiseform" then return fishCenter end
    local nowMs = tick() * 1000
    if nowMs >= Noiseform.nextScanAt then
        Noiseform.nextScanAt = nowMs + 35
        scanNoiseformZones(ctx, nowMs)
    end
    if Noiseform.targetX and nowMs <= Noiseform.targetUntil then
        local halfWidth = math.max(0.001, barWidth or 0) * 0.5
        return clampn(Noiseform.targetX, halfWidth, 1 - halfWidth)
    end
    return fishCenter
end

Controller = {}
Controller.__index = Controller
Controller.new = function()
    return setmetatable({
        lastPlayerbarPos = nil, lastFishPos = nil, pwmAccumulator = 0.0, button = "lmb", hasLastFrame = false, lastTime = 0.0, prevFishX = 0.0,
        prevBarCenter = 0.0, fishVelEma = 0.0, barVelEma = 0.0, smoothFishX = 0.0, smoothBarCenter = 0.0, smoothControl = 0.0, errorIntegral = 0.0,
        centerPulseReleaseUntil = 0.0, wasInStableZone = false, stableHybridUntil = 0.0, trackingWarmupUntil = 0.0, lastBarRaw = nil,
        lastDirectFish = nil,
        obsFish = nil, obsBar = nil,
    }, Controller)
end

Controller.Reset = function(self)
    self.lastPlayerbarPos = nil
    self.lastFishPos = nil
    self.pwmAccumulator = 0.0
    self.hasLastFrame = false
    self.lastTime = 0.0
    self.prevFishX = 0.0
    self.prevBarCenter = 0.0
    self.fishVelEma = 0.0
    self.barVelEma = 0.0
    self.smoothFishX = 0.0
    self.smoothBarCenter = 0.0
    self.smoothControl = 0.0
    self.errorIntegral = 0.0
    self.centerPulseReleaseUntil = 0.0
    self.wasInStableZone = false
    self.stableHybridUntil = 0.0
    self.trackingWarmupUntil = os.clock() + 0.2
    self.lastBarRaw = nil
    self.lastDirectFish = nil
    self.obsFish = nil
    self.obsBar = nil
end

Controller.GetFishPosition = function(self, ctx)
    ctx = ctx or getReelBarContext(); if not ctx then return nil end
    local fishCenter, barCenter, barWidth = readNormalizedReelMetrics(ctx)
    if not fishCenter then return nil end
    if ROD_KIND == "pinion" then
        fishCenter = pinionAdjust(fishCenter, barCenter, math.max(0.001, barWidth))
    elseif ROD_KIND == "noiseform" then
        fishCenter = noiseformAdjust(fishCenter, barCenter, barWidth, ctx)
    end
    return fishCenter
end

Controller.GetPlayerbarPosition = function(self, ctx)
    ctx = ctx or getReelBarContext()
    local _, barCenter = readNormalizedReelMetrics(ctx)
    return barCenter
end
Controller.IsInverted = function(self) if not DreambreakerActive then return false end local p = getFishingCompletionPercent() return p and p >= 40.0 or false end

Controller.Hold = function(self)
    local inv = self:IsInverted()
    if self.button == "rmb" then if inv then releaseMouse2() else holdMouse2() end else if inv then releaseMouse() else holdMouse() end end
end

Controller.Release = function(self)
    local inv = self:IsInverted()
    if self.button == "rmb" then if inv then holdMouse2() else releaseMouse2() end else if inv then holdMouse() else releaseMouse() end end
end

-- Method 2 deliberately bypasses rod-specific inversion and reads the same raw
-- UDim2 scale values used by the discovered script.
Controller.SpamHold = function(self)
    if self.button == "rmb" then holdMouse2() else holdMouse() end
end

Controller.SpamRelease = function(self)
    if self.button == "rmb" then releaseMouse2() else releaseMouse() end
end

Controller.GetSpamPositions = function(self, ctx)
    ctx = ctx or getReelBarContext()
    if not (ctx and ctx.fish and ctx.playerbar) then return nil end
    if ROD_KIND == "noiseform" then
        local fishCenter, barCenter, barWidth = readNormalizedReelMetrics(ctx)
        if not fishCenter then return nil end
        return noiseformAdjust(fishCenter, barCenter, barWidth, ctx), barCenter
    end
    local fishPosition = readFramePos(ctx.fish)
    local fishSize = readFrameSize(ctx.fish)
    local playerbarPosition = readFramePos(ctx.playerbar)
    local function finite(value)
        return type(value) == "number" and value == value and value > -math.huge and value < math.huge
    end
    if not (finite(fishPosition) and finite(fishSize) and finite(playerbarPosition)) then return nil end
    return fishPosition + fishSize * 0.5, playerbarPosition
end

Controller.UpdateSpam = function(self, ctx)
    local fishPos, playerbarPos = self:GetSpamPositions(ctx)
    if not (fishPos and playerbarPos) then self:SpamRelease(); return end
    self.obsFish, self.obsBar = fishPos, playerbarPos
    if self.lastPlayerbarPos == nil then self.lastPlayerbarPos = playerbarPos end
    if self.lastFishPos == nil then self.lastFishPos = fishPos end
    local playerbarVel = playerbarPos - self.lastPlayerbarPos
    local fishVel = fishPos - self.lastFishPos
    self.lastPlayerbarPos, self.lastFishPos = playerbarPos, fishPos
    local err, edge = fishPos - playerbarPos, TUNE.spam.EdgeBoundary
    if playerbarPos < edge then self:SpamHold(); return elseif playerbarPos > 1 - edge then self:SpamRelease(); return end
    local predicted = playerbarPos + (playerbarVel * (TUNE.spam.PredictionStrength * (1.0 - TUNE.spam.Resilience)))
    local predictedErr, close = fishPos - predicted, TUNE.spam.CloseThreshold
    local remaining = math.max(0.0, math.abs(err) - close)
    local brake = math.abs(playerbarVel) * 8
    local needsPreSlow = (err * playerbarVel) > 0 and (brake >= remaining)
    if math.abs(err) > close and (err * predictedErr) > 0 then
        if err > 0 then self:SpamHold() else self:SpamRelease() end
        return
    end
    local neutral, targetDuty = TUNE.spam.NeutralDutyCycle
    if needsPreSlow and brake > 0 then
        local urgency = 1.0 - math.min(1.0, remaining / brake)
        targetDuty = err > 0 and (neutral * (1.0 - urgency)) or (neutral + ((1.0 - neutral) * urgency))
    else
        local adj = (TUNE.spam.ProportionalGain * err) + (TUNE.spam.DerivativeGain * fishVel) - (TUNE.spam.VelocityDamping * playerbarVel)
        targetDuty = math.max(0.0, math.min(1.0, neutral + adj))
    end
    self.pwmAccumulator = self.pwmAccumulator + targetDuty
    if self.pwmAccumulator >= 1.0 then
        self.pwmAccumulator = self.pwmAccumulator - 1.0
        self:SpamHold()
    else
        self:SpamRelease()
    end
end

Controller._metrics = function(self, ctx)
    ctx = ctx or getReelBarContext()
    local fishCenter, barCenter, barWidth = readNormalizedReelMetrics(ctx)
    if not fishCenter then return nil end
    barWidth = (barWidth ~= barWidth or barWidth < 0.001) and 0.001 or barWidth
    if ROD_KIND == "pinion" then
        fishCenter = pinionAdjust(fishCenter, barCenter, barWidth)
    elseif ROD_KIND == "noiseform" then
        fishCenter = noiseformAdjust(fishCenter, barCenter, barWidth, ctx)
    end
    self.obsFish, self.obsBar = fishCenter, barCenter
    return fishCenter, barCenter, barWidth
end

Controller._resetPredictionOnJump = function(self, fishCenter, barCenter, barWidth01, now)
    local jumpThreshold = math.max(0.12, barWidth01 * 1.50)
    local teleported = self.lastDirectFish ~= nil and math.abs(fishCenter - self.lastDirectFish) >= jumpThreshold
    self.lastDirectFish = fishCenter
    if not teleported then return false end

    self.hasLastFrame = false
    self.fishVelEma, self.barVelEma = 0.0, 0.0
    self.smoothControl, self.errorIntegral = 0.0, 0.0
    self.centerPulseReleaseUntil = 0.0
    self.wasInStableZone = false
    self.lastBarRaw = barCenter
    self.trackingWarmupUntil = now + 0.08
    return true
end

Controller.UpdatePredict = function(self, ctx)
    ctx = ctx or getReelBarContext(); local fishCenter, barCenter, barWidth01 = self:_metrics(ctx); if not fishCenter then self:Release(); return end
    local s, now = TUNE.predict, os.clock()
    self:_resetPredictionOnJump(fishCenter, barCenter, barWidth01, now)
    local dt = self.hasLastFrame and math.max(0.001, now - self.lastTime) or 0.016
    local fishX, bar, barWidth = fishCenter * 1000.0, barCenter * 1000.0, math.max(1.0, barWidth01 * 1000.0)
    if not self.hasLastFrame then
        self.smoothFishX, self.smoothBarCenter, self.prevFishX, self.prevBarCenter, self.lastTime, self.hasLastFrame = fishX, bar, fishX, bar, now, true
    else
        local alpha = clampn(s.PositionAlpha, 0.2, 0.92)
        self.smoothFishX = alpha * fishX + (1.0 - alpha) * self.smoothFishX
        self.smoothBarCenter = alpha * bar + (1.0 - alpha) * self.smoothBarCenter
    end
    local fishVel = (self.smoothFishX - self.prevFishX) / dt
    local barVel  = (self.smoothBarCenter - self.prevBarCenter) / dt
    self.fishVelEma = s.FishVelAlpha * fishVel + (1.0 - s.FishVelAlpha) * self.fishVelEma
    self.barVelEma  = s.BarVelAlpha  * barVel  + (1.0 - s.BarVelAlpha)  * self.barVelEma
    self.prevFishX, self.prevBarCenter, self.lastTime = self.smoothFishX, self.smoothBarCenter, now
    local err
    if s.UsePrediction then
        local baseError = self.smoothFishX - self.smoothBarCenter
        local fishLead = clampn(self.fishVelEma * s.FishPredT, -math.max(2.0, barWidth * 0.18), math.max(2.0, barWidth * 0.18))
        local barLead  = clampn(self.barVelEma  * s.BarPredT,  -math.max(2.0, barWidth * 0.12), math.max(2.0, barWidth * 0.12))
        local predictedError = self.smoothFishX + 0.5 * fishLead - (self.smoothBarCenter + 0.35 * barLead)
        err = 0.65 * baseError + 0.35 * predictedError
    else
        err = self.smoothFishX - self.smoothBarCenter
    end
    if self.fishVelEma > 0 and err > -barWidth * 0.1 then err = err + clampn(self.fishVelEma * s.RightMoveLeadT, 0, math.max(2.0, barWidth * 0.22)) end
    err = err + clampn(barWidth * 0.035, 1.5, 5.0)
    self.errorIntegral = clampn(self.errorIntegral + err * dt, -s.IntegralClamp, s.IntegralClamp)
    local sideMargin, clampV = barWidth * s.BarRatioFromSide, math.max(s.PdClamp > 0 and s.PdClamp or 30.0, s.OnThreshold + 1.0)
    local rawControl
    if self.smoothFishX < sideMargin then rawControl = -clampV elseif self.smoothFishX > 1000.0 - sideMargin then rawControl = clampV
    else rawControl = s.Kp * err + s.Ki * self.errorIntegral + s.Kd * (self.fishVelEma - self.barVelEma)
        if s.PdClamp > 0 then rawControl = clampn(rawControl, -s.PdClamp, s.PdClamp) end
    end
    self.smoothControl = s.ControlAlpha * rawControl + (1.0 - s.ControlAlpha) * self.smoothControl
    local control, hold = self.smoothControl, false
    local centerZone = math.max(2.0, barWidth * s.CenterZoneRatio)
    if math.abs(err) <= centerZone then
        if now < self.centerPulseReleaseUntil then hold = false
        elseif control > s.OnThreshold then
            hold = posmod(now, s.CenterPulsePeriodS) < math.max(0.001, s.CenterPulseHoldS)
            if hold then self.centerPulseReleaseUntil = now + math.max(0, s.CenterReleaseBlipS) end
        elseif control < -s.OnThreshold then hold = false
        elseif control > 0 then hold = posmod(now, s.CenterWeakPeriodS) < math.max(0.001, s.CenterWeakHoldS)
        else hold = false end
    else hold = control > s.OnThreshold end
    if hold then self:Hold() else self:Release() end
end

Controller._hybridEma = function(self, fishCenter, barCenter, now, s)
    local fishX, barC, dt = fishCenter * 1000.0, barCenter * 1000.0, self.hasLastFrame and math.max(0.001, now - self.lastTime) or 0.016
    if not self.hasLastFrame then
        self.smoothFishX, self.smoothBarCenter, self.prevFishX, self.prevBarCenter, self.lastTime, self.hasLastFrame = fishX, barC, fishX, barC, now, true
        return
    end
    local alpha = clampn(s.PositionAlpha, 0.2, 0.92)
    self.smoothFishX = alpha * fishX + (1.0 - alpha) * self.smoothFishX
    self.smoothBarCenter = alpha * barC  + (1.0 - alpha) * self.smoothBarCenter
    local fishVel = (self.smoothFishX - self.prevFishX) / dt
    local barVel  = (self.smoothBarCenter - self.prevBarCenter) / dt
    self.fishVelEma = s.FishVelAlpha * fishVel + (1.0 - s.FishVelAlpha) * self.fishVelEma
    self.barVelEma  = s.BarVelAlpha  * barVel  + (1.0 - s.BarVelAlpha)  * self.barVelEma
    local maxv = math.max(1.0, s.MaxVelocity * 1000.0)
    self.barVelEma = clampn(self.barVelEma, -maxv, maxv)
    self.prevFishX, self.prevBarCenter, self.lastTime = self.smoothFishX, self.smoothBarCenter, now
end

Controller._hybridComputeFine = function(self, fishCenter, barCenter, barWidth01, now, s)
    local fishX, barC, barWidth = fishCenter * 1000.0, barCenter * 1000.0, math.max(1.0, barWidth01 * 1000.0)
    local dt = self.hasLastFrame and math.max(0.001, now - self.lastTime) or 0.016
    if not self.hasLastFrame then
        self.smoothFishX, self.smoothBarCenter, self.prevFishX, self.prevBarCenter, self.lastTime, self.hasLastFrame = fishX, barC, fishX, barC, now, true
    else
        local alpha = clampn(s.PositionAlpha, 0.2, 0.92)
        self.smoothFishX = alpha * fishX + (1.0 - alpha) * self.smoothFishX
        self.smoothBarCenter = alpha * barC  + (1.0 - alpha) * self.smoothBarCenter
    end
    local fishVelRaw = (self.smoothFishX - self.prevFishX) / dt
    local barVelRaw  = (self.smoothBarCenter - self.prevBarCenter) / dt
    self.fishVelEma = s.FishVelAlpha * fishVelRaw + (1.0 - s.FishVelAlpha) * self.fishVelEma
    self.barVelEma  = s.BarVelAlpha  * barVelRaw  + (1.0 - s.BarVelAlpha)  * self.barVelEma
    local maxv = math.max(1.0, s.MaxVelocity * 1000.0)
    self.barVelEma = clampn(self.barVelEma, -maxv, maxv)
    self.prevFishX, self.prevBarCenter, self.lastTime = self.smoothFishX, self.smoothBarCenter, now
    local err
    if s.UsePrediction then
        local baseError = self.smoothFishX - self.smoothBarCenter
        local fishLead = clampn(self.fishVelEma * s.FishPredT, -math.max(2.0, barWidth * 0.18), math.max(2.0, barWidth * 0.18))
        local predictedBarVel = clampn(self.barVelEma + (self.smoothControl > 0 and s.HoldAcceleration or s.ReleaseAcceleration) * 1000.0 * s.BarPredT, -maxv, maxv)
        local barLead = clampn(predictedBarVel * s.BarPredT, -math.max(2.0, barWidth * 0.12), math.max(2.0, barWidth * 0.12))
        err = 0.65 * baseError + 0.35 * (self.smoothFishX + 0.25 * fishLead - (self.smoothBarCenter + 0.175 * barLead))
    else err = self.smoothFishX - self.smoothBarCenter end
    if self.fishVelEma > 0 and err > -barWidth * 0.1 then err = err + clampn(self.fishVelEma * s.RightMoveLeadT, 0, math.max(2.0, barWidth * 0.22)) end
    err = err + clampn(barWidth * 0.035, 1.5, 5.0)
    self.errorIntegral = clampn(self.errorIntegral + err * dt, -s.IntegralClamp, s.IntegralClamp)
    local sideMargin, clampV = barWidth * s.BarRatioFromSide, math.max(s.PdClamp > 0 and s.PdClamp or 30.0, s.OnThreshold + 1.0)
    local rawControl
    if self.smoothFishX < sideMargin then rawControl = -clampV elseif self.smoothFishX > 1000.0 - sideMargin then rawControl = clampV
    else rawControl = s.Kp * err + s.Ki * self.errorIntegral + s.Kd * (self.fishVelEma - self.barVelEma)
        if s.PdClamp > 0 then rawControl = clampn(rawControl, -s.PdClamp, s.PdClamp) end
    end
    self.smoothControl = s.ControlAlpha * rawControl + (1.0 - s.ControlAlpha) * self.smoothControl
    local control, centerZone, desiredHold = self.smoothControl, math.max(2.0, barWidth * s.CenterZoneRatio), false
    if math.abs(err) <= centerZone then
        local enteringStable = not self.wasInStableZone; self.wasInStableZone = true
        if enteringStable then self.stableHybridUntil = now + 3.0 end
        if now < self.stableHybridUntil then desiredHold = control > s.OnThreshold
        else
            if now < self.centerPulseReleaseUntil then desiredHold = false
            elseif control > s.OnThreshold then
                local h = posmod(now, s.CenterPulsePeriodS) < math.max(0.001, s.CenterPulseHoldS)
                if h then self.centerPulseReleaseUntil = now + math.max(0, s.CenterReleaseBlipS) end
                desiredHold = h
            elseif control < -s.OnThreshold then desiredHold = false
            else desiredHold = (control > 0) and (posmod(now, s.CenterWeakPeriodS) < math.max(0.001, s.CenterWeakHoldS)) end
        end
    else self.wasInStableZone = false; desiredHold = control > s.OnThreshold end
    return desiredHold
end

Controller.UpdateHybrid = function(self, ctx)
    ctx = ctx or getReelBarContext(); local fishCenter, barCenter, barWidth01 = self:_metrics(ctx); if not fishCenter then self:Release(); return end
    local s, now = TUNE.hybrid, os.clock()
    self:_resetPredictionOnJump(fishCenter, barCenter, barWidth01, now)
    if self.lastBarRaw == nil then self.lastBarRaw = barCenter end
    local playerbarVelocity = barCenter - self.lastBarRaw; self.lastBarRaw = barCenter
    local err = fishCenter - barCenter
    if now < self.trackingWarmupUntil then self:_hybridEma(fishCenter, barCenter, now, s); if err > math.max(0.015, barWidth01 * 0.04) then self:Hold() else self:Release() end return end
    if barCenter < s.EdgeBoundary then self:_hybridEma(fishCenter, barCenter, now, s); self:Hold(); return end
    if barCenter > 1.0 - s.EdgeBoundary then self:_hybridEma(fishCenter, barCenter, now, s); self:Release(); return end
    if s.EnableHardCorrection and math.abs(err) > s.CloseThreshold then
        local remaining = math.max(0.0, math.abs(err) - s.CloseThreshold)
        if (err * (fishCenter - (barCenter + playerbarVelocity * s.PredictionStrength * (1.0 - s.Resilience)))) > 0 and not ((err * playerbarVelocity) > 0 and (math.abs(playerbarVelocity) * 8.0 >= remaining)) then
            self:_hybridEma(fishCenter, barCenter, now, s); if err > 0 then self:Hold() else self:Release() end return
        end
    end
    local hold = self:_hybridComputeFine(fishCenter, barCenter, barWidth01, now, s); if hold then self:Hold() else self:Release() end
end

Controller.Update = function(self, ctx)
    local mode = MAIN.tracker_mode
    if mode == "predict" then return self:UpdatePredict(ctx) elseif mode == "hybrid" then return self:UpdateHybrid(ctx) end
    return self:UpdateSpam(ctx)
end

controller = Controller.new()
controllerR = Controller.new()
controllerR.button = "rmb"

-- Requiem grants +5% progress on the START and the END of every input while
-- the fish is on the bar, but snaps the line outright if inputs come too fast.
-- Its 0.1 control also makes the player bar ~40% of the whole reel, so there
-- is a lot of room to work with.
--
-- Holding moves the bar right and releasing lets it drift left, so the rhythm
-- is also the steering. Instead of a blind 50/50 metronome (which oscillates
-- around the fish and eventually loses it), each half-cycle is stretched or
-- shortened by the current tracking error: fish to the right -> longer hold,
-- fish to the left -> longer release. Every phase still respects the minimum
-- spacing, so it farms both +5% edges without ever spamming.
--
-- No public source documents the exact snap threshold in ms and players report
-- it shifts with ping, so the spacing is a user-tunable slider rather than a
-- guessed constant. ponytail: fixed asymmetry curve; make it a PID if the
-- simple linear duty ever proves too coarse.
local REQUIEM_MAX_PHASE_MS = 900
-- Only fall back to the normal PID chase when the fish is genuinely near the
-- bar edge; inside that the rhythm above does the steering itself.
local REQUIEM_EXIT_MARGIN = 0.88
local REQUIEM_ENTER_MARGIN = 0.70
local BLOOMING_SPLENDOR_FINISH_THRESHOLD = 100.0
local BLOOMING_SPLENDOR_FINISH_GRACE_MS = 3200
local BLOOMING_SPLENDOR_SUPPRESS_MS = 4500

local function isBloomingSplendorRod()
    return ROD_KIND == "blooming_splendor"
end

local function resetRhythmState(state)
    state.holding = false
    state.phaseUntil = 0
    if state.active ~= nil then state.active = false end
    -- Las gotas rastreadas quedan colgadas de instancias ya destruidas.
    if state.drops then state.drops = {} end
end

-- Cada gota de Lemonade es un ImageLabel dentro de juiceContainer, colgando de
-- reel_bar. El passive la anima asi:
--     Position.X = lerp(origen, destino, t)
--     Rotation   = lerp(0, +-180, t)
-- De ahi t = |Rotation| / 180, exacto. La Y no sirve para sacar t porque vale
-- 1 - sin(t*pi) y se repite en la subida y en la bajada.
-- Como X es lineal en t, dos muestras dan la pendiente y el destino se
-- extrapola a t = 1. Aterrizar dentro de la barra suma DropsProgressOnBar (5)
-- contra DropsProgressOffBar (1), asi que apuntar ahi vale 5x por gota.
-- Va como campo de Lemonade y no como local: el chunk esta al limite de 200.
Lemonade.drops = {}

function Lemonade.adjust(fishCenter, barCenter, barWidth, ctx)
    local container = ctx and ctx.bar and findChild(ctx.bar, "juiceContainer") or nil
    if not container then
        if next(Lemonade.drops) then Lemonade.drops = {} end
        return fishCenter
    end
    local ok, children = pcall(function() return container:GetChildren() end)
    if not ok or not children then return fishCenter end

    local seen, landing, soonest = {}, nil, -1
    for _, drop in ipairs(children) do
        local okRotation, rotation = pcall(function() return drop.Rotation end)
        if okRotation and type(rotation) == "number" and rotation == rotation then
            local progress = math.abs(rotation) / 180
            -- Fuera de (0,1) la gota todavia no arranco o ya aterrizo.
            if progress > 0.02 and progress < 1.0 then
                local x = readFramePos(drop)
                seen[drop] = true
                local first = Lemonade.drops[drop]
                if not first then
                    Lemonade.drops[drop] = { t = progress, x = x }
                elseif progress - first.t >= 0.08 then
                    -- Base suficiente para que el ruido no domine la pendiente.
                    local slope = (x - first.x) / (progress - first.t)
                    if progress > soonest then
                        soonest = progress
                        landing = clampn(x + slope * (1 - progress), 0, 1)
                    end
                end
            end
        end
    end
    for drop in pairs(Lemonade.drops) do
        if not seen[drop] then Lemonade.drops[drop] = nil end
    end

    if not landing then return fishCenter end
    -- La barra tiene que contener el punto de aterrizaje, no rozarlo.
    local halfWidth = math.max(0.001, barWidth or 0) * 0.5
    return clampn(landing, halfWidth, 1 - halfWidth)
end

local function readRhythmMetrics(ctx)
    local fishCenter, barCenter, barWidth = readNormalizedReelMetrics(ctx)
    if not fishCenter then return nil end
    if ROD_KIND == "noiseform" then
        fishCenter = noiseformAdjust(fishCenter, barCenter, barWidth, ctx)
    elseif ROD_KIND == "lemonade_serenade" then
        fishCenter = Lemonade.adjust(fishCenter, barCenter, barWidth, ctx)
    end
    return fishCenter, barCenter, barWidth
end

local function runMetronomeReel(ctx, state, minPhaseMs, maxPhaseMs)
    local fishCenter, barCenter, barWidth = readRhythmMetrics(ctx)
    if not fishCenter then
        resetRhythmState(state)
        releaseMouse()
        return false
    end

    local halfBar = math.max(0.001, barWidth) * 0.5
    local err = fishCenter - barCenter
    local nowMs = tick() * 1000
    if nowMs >= state.phaseUntil then
        state.holding = not state.holding
        -- duty = share of the cycle spent holding; 0.5 when perfectly centered.
        local duty = clampn(0.5 + clampn(err / halfBar, -1, 1) * 0.5, 0.15, 0.85)
        local cycle = minPhaseMs * 2
        local share = state.holding and duty or (1 - duty)
        state.phaseUntil = nowMs + clampn(cycle * share, minPhaseMs, maxPhaseMs)
    end
    if state.holding then holdMouse() else releaseMouse() end
    return true
end

local function handleRequiemReel(ctx)
    local fishCenter, barCenter, barWidth = readRhythmMetrics(ctx)
    if not fishCenter then
        resetRhythmState(Requiem)
        releaseMouse()
        return
    end
    local halfBar = math.max(0.001, barWidth) * 0.5
    local err = fishCenter - barCenter
    local offset = math.abs(err) / halfBar
    if Requiem.active then
        if offset > REQUIEM_EXIT_MARGIN then Requiem.active = false end
    elseif offset <= REQUIEM_ENTER_MARGIN then
        Requiem.active = true
    end
    if not Requiem.active then
        Requiem.holding = false
        Requiem.phaseUntil = 0
        controller:Update(ctx)
        return
    end
    runMetronomeReel(ctx, Requiem, MAIN.requiem_rhythm_ms, REQUIEM_MAX_PHASE_MS)
end

local function resolveCastThreshold()
    local mode = MAIN.cast_mode
    if mode == "perfect" then return 100.0
    elseif mode == "minimum" then return clampn(MAIN.minimum_cast_power or 5, 1, 30)
    elseif mode == "random" then
        if not Macro.randomThreshold then Macro.randomThreshold = math.random(30, 95) end
        return Macro.randomThreshold
    end
    return 96.0
end

startMacroCycle = function(preserveSuppression, adoptExistingMinigame)
    enableRobloxInput()
    DreambreakerActive = (ROD_KIND == "dreambreaker")
    releaseMouse(true)
    releaseMouse2()
    controller:Reset()
    controllerR:Reset()
    clearMacroPhaseCache()
    if not preserveSuppression then Macro.suppressMinigameUntil = 0 end
    local existingMinigame = adoptExistingMinigame and type(fishingMinigameActive) == "function"
        and fishingMinigameActive() or nil
    Pinion.notesCaught = 0
    Pinion.noteCounted = false
    Pinion.resonanceActive = false
    resetRhythmState(Requiem)
    resetRhythmState(Lemonade)
    resetNoiseformState()
    local nowMs = tick() * 1000
    Macro.powerPercent = ""
    Macro.progressPercent = ""
    Macro.castStartedAt = nowMs
    Macro.castReleasedAt = 0
    Macro.castBarSeen = false
    Macro.hadMetricsLastTick = false
    Macro.fishInputReadyAt = 0
    Macro.startupActive = false
    Macro.startupStartedAt = 0
    Macro.startupStartFish = nil
    Macro.fishingLostAt = 0
    Macro.completionReached = false
    Macro.completionReachedAt = 0
    Macro.outcomeResolved = false
    Macro.lastShakedAt = 0
    Macro.shakeStartedAt = 0
    Macro.shakeSeenAt = 0
    Macro.reelWaitStartedAt = 0
    Macro.castChargeLastPct = nil
    Macro.castChargeMotionAt = 0
    Macro.castThreshold = resolveCastThreshold()
    Macro.randomThreshold = nil
    Macro.castWaitTimeoutMs = math.max(5000, MAIN.cast_timeout_ms)
    Macro.fishingEndGraceMs = 100
    Macro.shakingIntervalMs = MAIN.shake_interval_ms
    Macro.fhHoldStartedAt = 0
    Macro.fhMotionAt = 0
    Macro.fhLastFish = nil
    Macro.fhLastBar = nil
    Macro.fhLastProg = nil
    Macro.reelInsaneStreak = 0
    Macro.bellonaMidX = nil
    Macro.wdSig = ""
    Macro.wdSignalAt = nowMs
    Macro.wdRecoveryStage = 0
    Macro.nextCycleAt = 0
    Macro.phase = existingMinigame or (not MAIN.auto_cast_enabled and "REELWATCH" or "CASTING")
end

stopMacroCycle = function(nextPhase)
    releaseMouse(true)
    releaseMouse2()
    controller:Reset()
    controllerR:Reset()
    Macro.powerPercent = ""
    Macro.progressPercent = ""
    Macro.castStartedAt = 0
    Macro.castReleasedAt = 0
    Macro.castBarSeen = false
    Macro.fishingLostAt = 0
    Macro.completionReached = false
    Macro.completionReachedAt = 0
    Macro.outcomeResolved = false
    Macro.lastShakedAt = 0
    Macro.hadMetricsLastTick = false
    resetRhythmState(Requiem)
    resetRhythmState(Lemonade)
    resetNoiseformState()
    clearMacroPhaseCache()
    Macro.phase = nextPhase or "OFF"
end

clearMacroPhaseCache = function() Macro.reelBar, Macro.fishInst, Macro.playerbar, Macro.progressCtx = nil, nil, nil, nil end

local function finishMinigame(caught, suppressMs, cycleDelayMs)
    if not Macro.outcomeResolved then
        Macro.outcomeResolved = true
        if caught then
            Macro.fishCaughtCount = Macro.fishCaughtCount + 1
        else
            Macro.fishLostCount = Macro.fishLostCount + 1
        end
    end
    if suppressMs and suppressMs > 0 then
        local nowMs = tick() * 1000
        Macro.suppressMinigameUntil = nowMs + suppressMs
        Macro.nextCycleAt = nowMs + (cycleDelayMs or math.min(2500, suppressMs * 0.5))
    else
        Macro.nextCycleAt = 0
    end
    stopMacroCycle("DONE")
end

local function resetFishingControl(nowMs)
    releaseMouse(true)
    releaseMouse2()
    controller:Reset()
    controllerR:Reset()
    clearMacroPhaseCache()
    Macro.hadMetricsLastTick = false
    Macro.fishInputReadyAt = 0
    Macro.startupActive = false
    Macro.fhHoldStartedAt = 0
    Macro.fhMotionAt = nowMs or tick() * 1000
    Macro.fhLastFish = nil
    Macro.fhLastBar = nil
    Macro.fhLastProg = nil
end

local function fastCatchActive()
    return MAIN.fast_catch_enabled == true
        and FastCatch and FastCatch.active == true
        and not (InstaCatch and InstaCatch.active)
end

local function resolveCompletionThreshold()
    -- Blooming Splendor checks its slash passive every 2 seconds, so ending the
    -- reel early at 99.x progress cuts off part of the rod's value. Let the
    -- game resolve the catch naturally unless it truly reaches 100%.
    if isBloomingSplendorRod() then
        return BLOOMING_SPLENDOR_FINISH_THRESHOLD
    end
    if fastCatchActive() then
        return math.min(MAIN.completion_threshold or 99.7, MAIN.fast_catch_threshold or 99.4)
    end
    return MAIN.completion_threshold
end

local function resolveCatchFinishTiming()
    if isBloomingSplendorRod() then
        return BLOOMING_SPLENDOR_FINISH_GRACE_MS, BLOOMING_SPLENDOR_SUPPRESS_MS, nil
    end
    if InstaCatch and InstaCatch.active and InstaCatch.fastCycle then
        return InstaCatch.completionGraceMs, InstaCatch.staleSuppressMs, InstaCatch.recastDelayMs
    end
    if fastCatchActive() then
        return MAIN.fast_catch_grace_ms, MAIN.fast_catch_suppress_ms, MAIN.fast_catch_recast_delay_ms
    end
    return 2500, 4000, nil
end

Phases = {
    Casting = function()
        Macro.progressPercent = ""
        if math.max(0, MAIN.pre_cast_delay_ms) > 0 and (tick()*1000 - Macro.castStartedAt) < MAIN.pre_cast_delay_ms then return end
        if not equipFishingRod() then Macro.powerPercent = "Equip Rod" return end
        holdMouse()
        if Macro.castStartedAt == 0 then Macro.castStartedAt = tick() * 1000 end
        local bar = resolvePowerBar(); if not bar then local t0 = tick()*1000 repeat task.wait(0.002); bar = resolvePowerBar() until bar or (tick()*1000 - t0) >= 12 end
        if not bar then
            Macro.powerPercent = "---"; local castAgeMs = tick()*1000 - Macro.castStartedAt
            if not Macro.castBarSeen and castAgeMs >= 2000 then Macro.castTimeoutCount = Macro.castTimeoutCount + 1; if MAIN.cast_on_timeout then startMacroCycle() else stopMacroCycle("OFF") end return end
            if castAgeMs >= Macro.castWaitTimeoutMs then Macro.castTimeoutCount = Macro.castTimeoutCount + 1; if MAIN.cast_on_timeout then startMacroCycle() else stopMacroCycle("OFF") end end
            return
        end
        Macro.castBarSeen = true; local percent = readPowerBarPercent(bar)
        local releaseAt = Macro.castThreshold - (Macro.castThreshold >= 99.9 and MAIN.perfect_tolerance or 0)
        if percent and percent < releaseAt and percent >= releaseAt - 15 then
            local t0, peak = tick() * 1000, percent
            repeat task.wait(0.002); local p = readPowerBarPercent(bar); if p then percent = p; if p > peak then peak = p end; if p >= releaseAt or p <= peak - 3 then break end end until (tick()*1000 - t0) >= 45
        end
        local nowMs = tick() * 1000
        if percent then Macro.powerPercent = string.format("%.1f", percent); if percent >= releaseAt then releaseMouse(); Macro.castReleasedAt = tick() * 1000; Macro.phase = "CASTED"; return end else Macro.powerPercent = "---" end
        local moved = (percent ~= nil) and (Macro.castChargeLastPct == nil or math.abs(percent - Macro.castChargeLastPct) >= 0.5)
        if moved then Macro.castChargeMotionAt = nowMs end
        Macro.castChargeLastPct = percent
        if Macro.castChargeMotionAt == 0 then Macro.castChargeMotionAt = nowMs end
        if Macro.castBarSeen and (nowMs - Macro.castChargeMotionAt) >= 1200 then Macro.castTimeoutCount = Macro.castTimeoutCount + 1; if MAIN.cast_on_timeout then startMacroCycle() else stopMacroCycle("OFF") end return end
        if (nowMs - Macro.castStartedAt) >= Macro.castWaitTimeoutMs then Macro.castTimeoutCount = Macro.castTimeoutCount + 1; if MAIN.cast_on_timeout then startMacroCycle() else stopMacroCycle("OFF") end end
    end,

    Casted = function()
        Macro.powerPercent, Macro.progressPercent = "", ""; releaseMouse(true)
        if Macro.castReleasedAt == 0 then Macro.castReleasedAt = tick() * 1000 end
        local postCastDelay = MAIN.post_cast_delay_ms
        if InstaCatch and InstaCatch.active and InstaCatch.fastCycle then postCastDelay = math.min(postCastDelay, 50) end
        if (tick()*1000 - Macro.castReleasedAt) < postCastDelay then return end
        Macro.lastShakedAt = 0
        Macro.shakeStartedAt = tick() * 1000
        Macro.shakeSeenAt = 0
        Macro.reelWaitStartedAt = 0
        Macro.phase = "SHAKE"
    end,

    Shake = function()
        local nowMs = tick() * 1000
        Macro.powerPercent, Macro.progressPercent = "", ""; releaseMouse(true)
        if Macro.shakeStartedAt == 0 then Macro.shakeStartedAt = nowMs end
        if isTranquilityRod(ROD) and getTranquilityLaneContainer() then Macro.lastShakedAt, Macro.fishingLostAt, Macro.phase = 0, 0, "TRANQUILITY" return end
        if hasActiveFishingContext() then Macro.lastShakedAt, Macro.fishingLostAt, Macro.phase = 0, 0, "FISHING" return end
        local shakeGui = getShakeGui()
        local button = shakeButtonInst()
        if shakeGui then
            Macro.shakeSeenAt = nowMs
            Macro.reelWaitStartedAt = 0
            Macro.wdSignalAt = nowMs
            if MAIN.auto_shake_enabled and (Macro.lastShakedAt == 0 or nowMs - Macro.lastShakedAt >= Macro.shakingIntervalMs) then
                if button then triggerShake(button) else sendEnter() end
                Macro.lastShakedAt = tick() * 1000
            end
            return
        end
        if Macro.shakeSeenAt == 0 and MAIN.auto_shake_enabled and (Macro.lastShakedAt == 0 or nowMs - Macro.lastShakedAt >= Macro.shakingIntervalMs) then
            sendEnter()
            Macro.lastShakedAt = tick() * 1000
            Macro.wdSignalAt = Macro.lastShakedAt
        end
        if Macro.shakeSeenAt > 0 and nowMs - Macro.shakeSeenAt >= 350 then
            Macro.reelWaitStartedAt = nowMs
            Macro.phase = "WAIT_REEL"
            return
        end
        local shakeTimeoutMs = isTryhardRod(ROD) and 18000 or 30000
        if nowMs - Macro.shakeStartedAt >= shakeTimeoutMs then
            forceReequipFishingRod()
            startMacroCycle()
        end
    end,

    WaitReel = function()
        local nowMs = tick() * 1000
        Macro.powerPercent, Macro.progressPercent = "", ""
        releaseMouse(true)
        releaseMouse2()
        if isTranquilityRod(ROD) and getTranquilityLaneContainer() then Macro.fishingLostAt, Macro.phase = 0, "TRANQUILITY" return end
        if hasActiveFishingContext() then Macro.fishingLostAt, Macro.phase = 0, "FISHING" return end
        local shakeGui = getShakeGui()
        if shakeGui then
            Macro.shakeSeenAt = nowMs
            Macro.phase = "SHAKE"
            return
        end
        if Macro.reelWaitStartedAt == 0 then Macro.reelWaitStartedAt = nowMs end
        local reelWaitTimeoutMs = isTryhardRod(ROD) and 9000 or 5000
        if nowMs - Macro.reelWaitStartedAt >= reelWaitTimeoutMs then
            Macro.suppressMinigameUntil = nowMs + 1500
            forceReequipFishingRod()
            startMacroCycle(true)
        end
    end,

    ReelWatch = function()
        Macro.powerPercent, Macro.progressPercent = "", ""; releaseMouse()
    end,

    Fishing = function()
        local nowMs = tick() * 1000
        Macro.powerPercent = ""; local visible = reelGuiVisible(); local ctx = visible and getReelBarContext() or nil; local prog = getFishingCompletionPercent()
        Macro.progressPercent = prog and tostring(math.floor(prog + 0.5)) or ""
        if prog and prog >= resolveCompletionThreshold() and not Macro.completionReached then
            Macro.completionReached = true
            Macro.completionReachedAt = nowMs
        end
        if Macro.completionReached then
            releaseMouse(true)
            releaseMouse2()
            controller:Reset()
            controllerR:Reset()
            local completionGraceMs, suppressMs, cycleDelayMs = resolveCatchFinishTiming()
            if not visible then
                finishMinigame(true)
            elseif nowMs - Macro.completionReachedAt >= completionGraceMs then
                finishMinigame(true, suppressMs, cycleDelayMs)
            end
            return
        end
        if ctx and ROD_KIND ~= "bellona" then
            if reelMetricsSane(ctx) then Macro.reelInsaneStreak = 0 else Macro.reelInsaneStreak = (Macro.reelInsaneStreak or 0) + 1; if Macro.reelInsaneStreak >= 2 then Macro.reelBar, Macro.fishInst, Macro.playerbar, Macro.reelVerifiedAt, ctx = nil, nil, nil, 0, nil end end
        else Macro.reelInsaneStreak = 0 end
        if ctx then
            Macro.fishingLostAt = 0
            if MAIN.auto_reel_enabled then
                if ROD_KIND == "lullaby" then handleLullaby() return end
                if ROD_KIND == "requiem" then handleRequiemReel(ctx) return end
                -- Lemonade Serenade carga mientras la barra va a la derecha y dispara
                -- floor(currentCharge) gotas al soltar. Con el PID normal la carga nunca
                -- llega a 1 y el rod no dispara ni una gota, por eso necesita fases largas.
                -- Cada gota cae en un destino aleatorio 0.1-0.9: dentro de la barra suma
                -- DropsProgressOnBar (5), fuera solo DropsProgressOffBar (1). Cargar achica
                -- la barra hasta -MaxControlLoss (0.3), de ahi el techo de 1200ms.
                -- Constante y handler van inline: el chunk esta al limite de 200 locals.
                if ROD_KIND == "lemonade_serenade" then
                    runMetronomeReel(ctx, Lemonade, MAIN.lemonade_rhythm_ms, 1200)
                    return
                end
                if ROD_KIND == "bellona" then
                    local reels = getAllReelContexts()
                    if #reels >= 2 then Macro.bellonaMidX = (reels[1].x + reels[#reels].x) / 2; controller:Update(reels[1]); controllerR:Update(reels[#reels])
                    elseif #reels == 1 then local r = reels[1]; if Macro.bellonaMidX and r.x > Macro.bellonaMidX then controllerR:Update(r); releaseMouse(); controller:Reset() else controller:Update(r); releaseMouse2(); controllerR:Reset() end
                    else releaseMouse(); releaseMouse2() end
                    return
                end
                if hasActiveFishingContext(ctx) then
                    if not Macro.hadMetricsLastTick then
                        Macro.hadMetricsLastTick, Macro.fishInputReadyAt, Macro.startupActive, Macro.startupStartedAt, Macro.startupStartFish = true, nowMs + (TUNE.predict.InputReadyMs or 0), (MAIN.tracker_mode == "predict"), nowMs, controller:GetFishPosition(ctx)
                        controller:Reset()
                    end
                    if nowMs < Macro.fishInputReadyAt then releaseMouse() return end
                    if Macro.startupActive then
                        local fc = controller:GetFishPosition(ctx)
                        if (Macro.startupStartFish and fc and math.abs(fc - Macro.startupStartFish) >= 0.0125) or (nowMs - Macro.startupStartedAt) >= 800 then Macro.startupActive = false; controller:Reset() else controller:UpdateSpam(ctx) return end
                    end
                    controller:Update(ctx)
                    local f, b = controller.obsFish, controller.obsBar
                    local metricsMoved =
                        (f ~= nil and (Macro.fhLastFish == nil or math.abs(f - Macro.fhLastFish) >= 0.0015))
                        or (b ~= nil and (Macro.fhLastBar == nil or math.abs(b - Macro.fhLastBar) >= 0.0015))
                        or (prog ~= nil and (Macro.fhLastProg == nil or math.abs(prog - Macro.fhLastProg) >= 1.0))
                    if metricsMoved then Macro.fhMotionAt = nowMs end
                    Macro.fhLastFish, Macro.fhLastBar, Macro.fhLastProg = f, b, prog
                    if not mouseHeld then Macro.fhHoldStartedAt = 0
                    else
                        if Macro.fhHoldStartedAt == 0 then Macro.fhHoldStartedAt = nowMs end
                        if Macro.fhMotionAt == 0 then Macro.fhMotionAt = nowMs end
                        if (nowMs - Macro.fhHoldStartedAt) >= 1200 and (nowMs - Macro.fhMotionAt) >= 3000 then
                            resetFishingControl(nowMs)
                            return
                        end
                    end
                    if Macro.fhMotionAt > 0 and (nowMs - Macro.fhMotionAt) >= 5000 then
                        resetFishingControl(nowMs)
                        return
                    end
                else releaseMouse() end
            else releaseMouse(); releaseMouse2() end
            return
        end
        releaseMouse(); releaseMouse2(); controller:Reset(); controllerR:Reset(); Macro.hadMetricsLastTick = false
        if Macro.fishingLostAt == 0 then Macro.fishingLostAt = tick() * 1000 end
        if (tick()*1000 - Macro.fishingLostAt) >= (Macro.completionReached and Macro.fishingEndGraceMs or 2500) then
            finishMinigame(Macro.completionReached)
        end
    end,

    Tranquility = function()
        local nowMs = tick() * 1000
        Macro.powerPercent = ""; local root = getTranquilityRoot(); local prog = readTranquilityProgressPercent(root)
        Macro.progressPercent = prog and tostring(math.floor(prog + 0.5)) or ""
        if prog and prog >= resolveCompletionThreshold() and not Macro.completionReached then
            Macro.completionReached = true
            Macro.completionReachedAt = nowMs
        end
        local container = root and getTranquilityLaneContainer(root) or nil
        if Macro.completionReached then
            local completionGraceMs, suppressMs, cycleDelayMs = resolveCatchFinishTiming()
            if not container then
                finishMinigame(true)
            elseif nowMs - Macro.completionReachedAt >= completionGraceMs then
                finishMinigame(true, suppressMs, cycleDelayMs)
            end
            return
        end
        if container then
            Macro.fishingLostAt = 0
            if MAIN.auto_reel_enabled then
                local lanes, fallbackKeys = { "Lane1", "Lane2", "Lane3", "Lane4" }, { "A", "S", "D", "F" }
                for i, name in ipairs(lanes) do
                    local lane = findChild(container, name)
                    if lane and isGuiVisible(lane) then
                        local key = fallbackKeys[i]; local kl = root and findChild(root, "KeyLabel" .. i) or nil
                        if kl then local t = (readGuiText(kl) or ""):gsub("^%s*(.-)%s*$", "%1"); if #t == 1 then key = t:upper() end end
                        local ok, kids = pcall(function() return lane:GetChildren() end)
                        if ok and kids then
                            for _, n in ipairs(kids) do
                                if n.Name == "Note" and n.ClassName == "ImageLabel" and isGuiVisible(n) then
                                    local p = readNotePosition(n); if p.sy >= 0.78 and p.sy <= 0.90 then local vk = key:byte(); if vk then tapKey(vk, 20) end end
                                end
                            end
                        end
                    end
                end
            end
            return
        end
        if Macro.fishingLostAt == 0 then Macro.fishingLostAt = tick() * 1000 end
        if (tick()*1000 - Macro.fishingLostAt) >= Macro.fishingEndGraceMs then
            finishMinigame(Macro.completionReached)
        end
    end
}

fishingMinigameActive = function()
    if tick() * 1000 < Macro.suppressMinigameUntil then return nil end
    if isTranquilityRod(ROD) and getTranquilityLaneContainer() then return "TRANQUILITY" end
    if reelGuiVisible() and hasActiveFishingContext() then return "FISHING" end
    return nil
end

local function metricSignature(value)
    if type(value) ~= "number" or value ~= value then return "-" end
    return tostring(math.floor(value * 500 + 0.5))
end

local function healthSafeToFish()
    if not MAIN.health_check_enabled then return true end
    local char = getCharacterModel(); if not char then return true end
    local hum = findChild(char, "Humanoid") or char:FindFirstChildOfClass("Humanoid"); if not hum then return true end
    local okH, health = pcall(function() return hum.Health end)
    local okM, maxHealth = pcall(function() return hum.MaxHealth end)
    if not (okH and okM) or type(health) ~= "number" or type(maxHealth) ~= "number" or maxHealth <= 0 then return true end
    local pct = (health / maxHealth) * 100
    if pct <= MAIN.health_threshold then
        if not Macro.lowHealthNotified then
            Macro.lowHealthNotified = true
            Lib:Notify("Health Guard", string.format("HP %.0f%% - pausing until it recovers.", pct), 4, "warning")
        end
        return false
    end
    if Macro.lowHealthNotified then
        Macro.lowHealthNotified = false
        Lib:Notify("Health Guard", "HP recovered - resuming macro.", 2, "success")
    end
    return true
end

macroTick = function()
    if not robloxActive() then releaseMouse(true); releaseMouse2(); return end
    if Macro.cycleEnabled and not healthSafeToFish() then
        releaseMouse(true)
        releaseMouse2()
        return
    end
    if Macro.cycleEnabled then
        local ph = Macro.phase
        if ph == "CASTING" or ph == "CASTED" or ph == "SHAKE" or ph == "WAIT_REEL" or ph == "REELWATCH" then
            local mg = fishingMinigameActive()
            if mg and mg ~= ph then
                resetFishingControl(tick() * 1000)
                Macro.lastShakedAt = 0
                Macro.fishingLostAt = 0
                Macro.completionReached = false
                Macro.completionReachedAt = 0
                Macro.outcomeResolved = false
                Macro.phase = mg
            elseif (ph == "CASTING" or ph == "CASTED") and shakeButtonVisible() then
                local nowMs = tick() * 1000
                releaseMouse(true)
                Macro.lastShakedAt = 0
                Macro.fishingLostAt = 0
                Macro.shakeStartedAt = nowMs
                Macro.shakeSeenAt = nowMs
                Macro.reelWaitStartedAt = 0
                Macro.phase = "SHAKE"
            end
        end
    end
    if Macro.cycleEnabled then handleMiguShift(); handleSplitbranch() end
    if MAIN.watchdog_enabled and Macro.cycleEnabled then
        local wp = Macro.phase
        if wp ~= "OFF" and wp ~= "REELWATCH" then
            local wnow = tick() * 1000
            local sig = table.concat({
                wp,
                tostring(Macro.powerPercent),
                tostring(Macro.progressPercent),
                tostring(Macro.fishCaughtCount),
                tostring(Macro.fishLostCount),
                metricSignature(controller.obsFish),
                metricSignature(controller.obsBar),
                metricSignature(controllerR.obsFish),
                metricSignature(controllerR.obsBar),
            }, "|")
            if sig ~= Macro.wdSig then
                Macro.wdSig = sig
                Macro.wdSignalAt = wnow
                if Macro.wdRecoveryStage > 0 and (wnow - Macro.wdRecoveryAt) >= 3000 then
                    Macro.wdRecoveryStage = 0
                end
            end
            if Macro.wdSignalAt == 0 then Macro.wdSignalAt = wnow end
            if (wp == "CASTING" or wp == "CASTED" or wp == "SHAKE" or wp == "WAIT_REEL") and wnow - Macro.wdRodCheckAt >= 1200 then
                Macro.wdRodCheckAt = wnow
                if not isAnythingEquipped() then
                    Macro.wdRodStreak = Macro.wdRodStreak + 1
                    if Macro.wdRodStreak >= 3 and wnow - Macro.wdRodEquipAt >= 1500 then ensureRodEquipped(); Macro.wdRodEquipAt = wnow end
                else Macro.wdRodStreak = 0 end
            end
            if (wnow - Macro.wdSignalAt) >= math.max(8, MAIN.watchdog_stall_sec) * 1000 and (wnow - Macro.wdRecoveryAt) >= 10000 then
                Macro.wdRecoveryAt, Macro.wdSignalAt = wnow, wnow
                local activeMinigame = (wp == "FISHING" or wp == "TRANQUILITY") and fishingMinigameActive()
                if activeMinigame and Macro.wdRecoveryStage == 0 then
                    Macro.wdRecoveryStage = 1
                    resetFishingControl(wnow)
                    Lib:Notify("Watchdog", "Fishing controller reset after a stall.", 3, "warning")
                else
                    Macro.suppressMinigameUntil = wnow + 6000
                    Macro.nextCycleAt = wnow + 3000
                    resetFishingControl(wnow)
                    forceReequipFishingRod()
                    stopMacroCycle("DONE")
                    Lib:Notify("Watchdog", "Fishing cycle restarted after a stall.", 3, "warning")
                end
                return
            end
        end
    end
    local p = Macro.phase
    if     p == "CASTING"     then if type(Phases.Casting) == "function" then Phases.Casting() end
    elseif p == "CASTED"      then if type(Phases.Casted) == "function" then Phases.Casted() end
    elseif p == "SHAKE"       then if type(Phases.Shake) == "function" then Phases.Shake() end
    elseif p == "WAIT_REEL"   then if type(Phases.WaitReel) == "function" then Phases.WaitReel() end
    elseif p == "REELWATCH"   then if type(Phases.ReelWatch) == "function" then Phases.ReelWatch() end
    elseif p == "FISHING"     then if type(Phases.Fishing) == "function" then Phases.Fishing() end
    elseif p == "TRANQUILITY" then if type(Phases.Tranquility) == "function" then Phases.Tranquility() end
    elseif p == "DONE"        then
        if not Macro.cycleEnabled then
            stopMacroCycle("OFF")
        elseif tick() * 1000 >= Macro.nextCycleAt then
            startMacroCycle(true)
        end
    end
end

local macroTickBusy = false
local function runMacroTickProtected()
    if macroTickBusy or KILL then return end
    macroTickBusy = true
    local ok, err = pcall(macroTick)
    if ok then
        Macro.tickErrorStreak = 0
    else
        Macro.tickErrorStreak = Macro.tickErrorStreak + 1
        warn("[SOLAR tick]", err)
        -- kept in the workspace because the Matcha console cannot be read over MCP
        pcall(writefile, "solar_err.txt", tostring(Macro.phase) .. " " .. tostring(err))
        if Macro.tickErrorStreak >= 5 then
            pcall(function()
                local nowMs = tick() * 1000
                Macro.suppressMinigameUntil = nowMs + 5000
                Macro.nextCycleAt = nowMs + 2500
                resetFishingControl(nowMs)
                if Macro.cycleEnabled then
                    forceReequipFishingRod()
                    stopMacroCycle("DONE")
                end
            end)
            Macro.tickErrorStreak = 0
        end
    end
    macroTickBusy = false
end

-- Method 2 controls the reel once per Heartbeat. Casting, perfect-charge,
-- shaking, and every non-reel phase stay on the normal macro loop.
-- Capped at 20 ms: an uncapped Heartbeat fires every frame (240+ Hz with an unlocked FPS) and floods Matcha's native bridge.
macroHeartbeatConnection = RunService.Heartbeat:Connect(function()
    if MAIN.tracker_mode == "spam" and Macro.phase == "FISHING" and os.clock() - (Macro.hbAt or 0) >= 0.02 then
        Macro.hbAt = os.clock()
        runMacroTickProtected()
    end
end)

task.spawn(function()
    while not KILL do
        local mode = MAIN.tracker_mode
        if mode ~= "spam" or Macro.phase ~= "FISHING" then
            runMacroTickProtected()
        end
        -- Every tick costs ~15-25 native bridge calls, and the bridge stalls when hammered at 100 Hz.
        -- Only the phases that need fast input run at TickMs; waiting phases only watch for the next one.
        local phase = Macro.phase
        -- Breadcrumb for crashes: if Matcha dies, solar_trace.txt holds the last phase and time it saw.
        if type(writefile) == "function" and os.clock() - (Macro.traceAt or 0) >= 1 then
            if not Macro.traceKept then
                -- a reload must not erase the line written just before a crash
                Macro.traceKept = true
                pcall(function() if isfile("solar_trace.txt") then writefile("solar_trace_prev.txt", readfile("solar_trace.txt")) end end)
            end
            Macro.traceAt = os.clock()
            pcall(writefile, "solar_trace.txt", string.format("phase=%s mode=%s caught=%d lost=%d clock=%.1f", tostring(phase), tostring(mode), Macro.fishCaughtCount, Macro.fishLostCount, os.clock()))
        end
        local hot = phase == "FISHING" or phase == "TRANQUILITY" or phase == "CASTING"
            or (phase == "SHAKE" and MAIN.auto_shake_enabled)
        local interval = hot and ((mode == "predict") and (TUNE.predict.TickMs or 20) or 20) / 1000
            or ((phase == "OFF" and not Macro.cycleEnabled) and 0.1 or 0.04)
        task.wait(interval)
    end
end)

task.spawn(function()
    while not KILL do
        local okLoop, errLoop = pcall(function()
            local okR, r = pcall(getHotbarRodName); if okR and type(r) == "string" and r ~= "" then ROD = r end
            local kind, okT, toolName = "default", pcall(getEquippedToolName)
            if okT and toolName and toolName ~= "" then local okK, k = pcall(classifyRod, toolName); if okK and k then kind = k end end
            if kind == "default" then local okH, k2 = pcall(classifyRod, ROD); if okH and k2 then kind = k2 end end
            if kind == "masterline" then
                local pg = getPlayerGui(); local hud = pg and findChild(pg, "hud"); local sf = hud and (findChild(hud, "Frame") and findChild(findChild(hud, "Frame"), "safezone") or findChild(hud, "safezone"))
                local statuses, mline = sf and findChild(sf, "statuses") or nil, nil
                if statuses then
                    local ok, kids = pcall(function() return statuses:GetChildren() end)
                    if ok and kids then for _, c in ipairs(kids) do if c.Name:lower():sub(1, 10) == "masterline" then mline = c; break end end end
                end
                if mline then
                    local tooltip = findChild(mline, "tooltip")
                    local text = normalizeRodText(readGuiText(tooltip))
                    for line in text:gmatch("[^\n]+") do
                        line = line:gsub("^%s*(.-)%s*$", "%1")
                        local k = classifyRod(line); if k ~= "default" and k ~= "masterline" then kind = k break end
                    end
                end
            end
            ROD_KIND, DreambreakerActive = kind, (kind == "dreambreaker")
        end)
        if not okLoop then
            warn("[SOLAR rod-detector]", errLoop)
        end
        task.wait(1.5)
    end
end)

FastCatch = {
    cache = nil,
    originals = nil,
    active = false,
    activationPending = false,
    activationGeneration = 0,
    power = MAIN.fast_catch_power,
    suppressToggleCallback = false,
}

local win = Lib:CreateWindow({ title = "Fisch Automated", subtitle = "SOLAR v1.7", size = Vector2.new(500, 420), menuKey = "p" })
local mainTab = win:Tab("Main Options", "target")
local mainSec = mainTab:Section("Fisch Controls", "Left", "Master macro settings")

mainSec:Toggle("Start Macroing", false, function(state)
    if state then
        enableRobloxInput()
        if type(mouse1press) ~= "function" or type(mouse1release) ~= "function" then
            Lib:Notify("Warning", "Matcha mouse input is unavailable; Auto Fish cannot cast or reel.", 4, "warning")
            return
        end
        if not equipFishingRod() then Lib:Notify("Warning", "No fishing rod detected in hand or inventory.", 3, "warning") end
        Macro.cycleEnabled = true; startMacroCycle(false, true); Lib:Notify("Status", "Automation started", 2, "success")
    else Macro.cycleEnabled = false; stopMacroCycle("OFF"); Lib:Notify("Status", "Automation stopped", 2, "info") end
end):AddKeybind("f3", "Toggle")

mainSec:Toggle("Auto Cast", true, function(state)
    MAIN.auto_cast_enabled = state
    if Macro.cycleEnabled then if state then if Macro.phase == "REELWATCH" then Macro.phase = "CASTING" end else if Macro.phase == "CASTING" then releaseMouse(true); Macro.phase = "REELWATCH" end end end
end)

mainSec:Dropdown("Cast Mode", {"Perfect (100%)"}, {"Perfect (100%)", "Random", "Minimum (Fast)"}, false, function(v)
    local selected = v[1]
    if selected == "Perfect (100%)" then
        MAIN.cast_mode = "perfect"
    elseif selected == "Minimum (Fast)" then
        MAIN.cast_mode = "minimum"
    else
        MAIN.cast_mode = "random"
    end
end)

mainSec:Slider("Minimum Cast Power", 5, 1, 1, 30, "%", function(value)
    MAIN.minimum_cast_power = value
end)

mainSec:Slider("Perfect Cast Tolerance", 0.6, 0.1, 0, 3, "%", function(value)
    MAIN.perfect_tolerance = value
end)

mainSec:Toggle("Auto Shake", true, function(state) MAIN.auto_shake_enabled = state end)

mainSec:Toggle("Auto Reel", true, function(state) MAIN.auto_reel_enabled = state end)

FastCatch.toggle = mainSec:Toggle("Fast Catch", false, function(state)
    if FastCatch and FastCatch.suppressToggleCallback then return end
    MAIN.fast_catch_enabled = state
    if state then
        if type(getgc) ~= "function" or type(applygc) ~= "function" then
            Lib:Notify("Warning", "getgc/applygc are required for real Fast Catch.", 3, "warning")
            if FastCatch and type(FastCatch.setToggleVisual) == "function" then FastCatch.setToggleVisual(false) end
            return
        end
        if FastCatch and type(FastCatch.activateAsync) == "function" then
            FastCatch.activateAsync()
        end
    elseif FastCatch and type(FastCatch.deactivate) == "function" then
        FastCatch.deactivate(false)
    end
end)

mainSec:Slider("Fast Catch Power", 1.2, 0.05, 1, 2, "x", function(value)
    value = clampn(tonumber(value) or 1.2, 1, 2)
    MAIN.fast_catch_power = value
    if FastCatch then FastCatch.power = value end
    if FastCatch and FastCatch.active and type(FastCatch.applyPower) == "function" then
        FastCatch.applyPower()
    end
end)

mainSec:Slider("Fast Catch Threshold", 99.4, 0.1, 98.5, 99.7, "%", function(value)
    MAIN.fast_catch_threshold = value
end)

mainSec:Slider("Fast Catch Grace", 300, 50, 100, 1200, "ms", function(value)
    MAIN.fast_catch_grace_ms = value
end)

mainSec:Dropdown("Fishing Method", {"Method 1 - Predict"}, {"Method 1 - Predict", "Method 2 - PWM"}, false, function(value)
    local selected = value[1]
    MAIN.tracker_mode = selected == "Method 2 - PWM" and "spam" or "predict"
    releaseMouse(true)
    releaseMouse2()
    controller:Reset()
    controllerR:Reset()
    Macro.hadMetricsLastTick = false
    Macro.fishInputReadyAt = 0
    Macro.startupActive = false
end)

-- The Requiem snap threshold is ping-dependent and undocumented: start high,
-- lower it until the line starts snapping, then back off a step.
mainSec:Slider("Requiem Rhythm", 450, 25, 150, 800, "ms", function(value)
    MAIN.requiem_rhythm_ms = value
end)

-- Minimo por fase = cuanto se mantiene el click cargando. A DropsPerSecond 2-3,
-- 500ms ~ 1 gota por ciclo y 1000ms ~ 2-3. Subir suma gotas por disparo pero
-- achica mas la barra mientras cargas; bajar de ~350ms no dispara ninguna.
mainSec:Slider("Lemonade Rhythm", 500, 25, 250, 1500, "ms", function(value)
    MAIN.lemonade_rhythm_ms = value
end)

mainSec:Toggle("Health Guard", true, function(state)
    MAIN.health_check_enabled = state
    Macro.lowHealthNotified = false
end)

mainSec:Slider("Health Guard Threshold", 30, 5, 5, 90, "%", function(value)
    MAIN.health_threshold = value
end)

-- Keep these helper locals scoped so the large Matcha chunk stays below Lua's
-- 200 local-register limit.
do
local instaSec = mainTab:Section("Insta Catch", "Right", "GC speed and fast-cycle settings")

-- The warm cache holds raw addresses from an earlier getgc scan. It is not carried across script reloads
-- and expires after 90 s, because applygc on stale addresses writes into freed memory.
InstaCatch = {
    cache = nil,
    originals = nil,
    warmCache = nil,
    warmOriginals = nil,
    warmGroups = nil,
    warmAt = 0,
    active = false,
    activationPending = false,
    activationGeneration = 0,
    power = 2500,
    fastCycle = true,
    completionGraceMs = 450,
    recastDelayMs = 250,
    staleSuppressMs = 900,
    suppressToggleCallback = false,
}

local function applyInstaCatchPower()
    if not InstaCatch.cache or type(applygc) ~= "function" then return false, 0 end
    local ok, changed = pcall(function()
        return applygc(InstaCatch.cache, {
            progressefficiency = InstaCatch.power,
            progressLossMultiplier = -InstaCatch.power,
        })
    end)
    return ok and type(changed) == "number" and changed > 0, changed or 0
end

instaSec:Slider("Insta Catch Power", 2500, 100, 100, 5000, "x", function(value)
    InstaCatch.power = value
    if InstaCatch.active then applyInstaCatchPower() end
end)

instaSec:Toggle("Fast Insta Cycle", true, function(state)
    InstaCatch.fastCycle = state
end)

instaSec:Slider("Insta GUI Grace", 450, 50, 250, 2500, "ms", function(value)
    InstaCatch.completionGraceMs = value
end)

instaSec:Slider("Insta Recast Delay", 250, 50, 100, 2000, "ms", function(value)
    InstaCatch.recastDelayMs = value
    InstaCatch.staleSuppressMs = math.max(700, value + 500)
end)

local instaCatchToggle
local INSTA_CATCH_KEYS = { "progressefficiency", "progressLossMultiplier" }

local function saveInstaCatchWarmState(cache, originals, groups)
    InstaCatch.warmCache, InstaCatch.warmOriginals, InstaCatch.warmGroups = cache, originals, groups
    InstaCatch.warmAt = os.clock()
end

local function clearInstaCatchWarmState()
    InstaCatch.warmCache, InstaCatch.warmOriginals, InstaCatch.warmGroups = nil, nil, nil
end

local function clearInstaCatchRestoreState()
    InstaCatch.cache, InstaCatch.originals, InstaCatch.groups = nil, nil, nil
    _G.SOLAR_InstaCatchRestore = nil
end

local function scanInstaCatchState()
    local ok, cache = pcall(function() return getgc(INSTA_CATCH_KEYS) end)
    if not ok or type(cache) ~= "table" or #cache == 0 then
        return nil, nil, "Insta Catch found no matching values."
    end

    local originals = {}
    for _, entry in ipairs(cache) do
        if entry.type == "number" and originals[entry.key] == nil then
            originals[entry.key] = entry.value
        end
    end
    if originals.progressefficiency == nil or originals.progressLossMultiplier == nil then
        return nil, nil, "Insta Catch found incompatible values; no changes were made."
    end
    if math.abs(originals.progressefficiency) >= 100 or math.abs(originals.progressLossMultiplier) >= 100 then
        return nil, nil, "Extreme GC values already exist. Rejoin once before enabling Insta Catch so OFF can restore safely."
    end
    return cache, originals, nil
end

local function applyInstaCatchValues(cache, values)
    if not cache or not values or type(applygc) ~= "function" then return false, 0 end
    local ok, changed = pcall(function()
        return applygc(cache, values)
    end)
    return ok and type(changed) == "number" and changed > 0, changed or 0
end

-- applygc writes ONE value to every entry sharing a key, so the flat
-- originals[key] map cannot restore a game that stores different values per
-- rod/fish: turning the toggle off stamped the first entry's value onto all of
-- them. Snapshot the pre-change entries grouped by their own value and restore
-- each group with its own applygc call, using the group's own sub-cache.
InstaCatch.snapshotGroups = function(cache)
    local groups, byId = {}, {}
    for _, entry in ipairs(cache or {}) do
        if entry.type == "number" then
            local id = entry.key .. "\0" .. tostring(entry.value)
            local group = byId[id]
            if not group then
                group = { key = entry.key, value = entry.value, cache = {} }
                byId[id] = group
                groups[#groups + 1] = group
            end
            group.cache[#group.cache + 1] = entry
        end
    end
    return groups
end

InstaCatch.restoreGroups = function(groups)
    if type(groups) ~= "table" or #groups == 0 then return false, 0 end
    local total = 0
    for _, group in ipairs(groups) do
        local _, changed = applyInstaCatchValues(group.cache, { [group.key] = group.value })
        total = total + changed
    end
    return total > 0, total
end

FastCatch.applyPower = function()
    if not FastCatch or not FastCatch.cache or type(applygc) ~= "function" then return false, 0 end
    local power = clampn(tonumber(FastCatch.power or MAIN.fast_catch_power) or 1.2, 1, 2)
    local originals = FastCatch.originals or {}
    local baseProgress = tonumber(originals.progressefficiency) or 1
    local baseLoss = tonumber(originals.progressLossMultiplier) or 1
    local ok, changed = pcall(function()
        return applygc(FastCatch.cache, {
            progressefficiency = baseProgress * power,
            progressLossMultiplier = baseLoss,
        })
    end)
    return ok and type(changed) == "number" and changed > 0, changed or 0
end

FastCatch.clearRestoreState = function()
    if FastCatch then
        FastCatch.cache, FastCatch.originals, FastCatch.groups = nil, nil, nil
    end
    _G.SOLAR_FastCatchRestore = nil
end

FastCatch.setToggleVisual = function(state)
    task.spawn(function()
        if not FastCatch.toggle or FastCatch.toggle:Get() == state then return end
        if FastCatch then FastCatch.suppressToggleCallback = true end
        FastCatch.toggle:Set(state)
        if FastCatch then FastCatch.suppressToggleCallback = false end
    end)
end

FastCatch.activationWanted = function(generation)
    return not KILL
        and FastCatch
        and FastCatch.activationGeneration == generation
        and FastCatch.toggle
        and FastCatch.toggle:Get() == true
        and not (InstaCatch and (InstaCatch.active or InstaCatch.activationPending))
end

FastCatch.restore = function(silent)
    local saved = type(_G.SOLAR_FastCatchRestore) == "table" and _G.SOLAR_FastCatchRestore or nil
    local cache = FastCatch and (FastCatch.cache or (saved and saved.cache)) or nil
    local originals = FastCatch and (FastCatch.originals or (saved and saved.originals)) or nil
    if not cache or not originals then
        if FastCatch then FastCatch.active = false end
        return false, 0
    end

    local groups = FastCatch.groups or (saved and saved.groups)
    local restored, changed = InstaCatch.restoreGroups(groups)
    if not restored then restored, changed = applyInstaCatchValues(cache, originals) end
    if not restored and type(getgc) == "function" then
        local ok, freshCache = pcall(function()
            return getgc(INSTA_CATCH_KEYS)
        end)
        if ok and type(freshCache) == "table" and #freshCache > 0 then
            restored, changed = applyInstaCatchValues(freshCache, originals)
        end
    end

    if restored then
        FastCatch.active = false
        FastCatch.activationPending = false
        MAIN.fast_catch_enabled = false
        FastCatch.clearRestoreState()
        if not silent then
            Lib:Notify("Fast Catch", string.format("Disabled (%d original values restored)", changed), 2, "info")
        end
        return true, changed
    end

    FastCatch.active = true
    if not silent then
        Lib:Notify("Warning", "Fast Catch could not restore its original values. Rejoin once to reset them.", 4, "warning")
    end
    return false, changed or 0
end

FastCatch.deactivate = function(silent)
    if FastCatch and FastCatch.activationPending and not FastCatch.active then
        FastCatch.activationGeneration = FastCatch.activationGeneration + 1
        FastCatch.activationPending = false
        MAIN.fast_catch_enabled = false
        if not silent then Lib:Notify("Fast Catch", "Activation cancelled.", 2, "info") end
        return true
    end
    local hadSavedState = FastCatch and (FastCatch.cache ~= nil or type(_G.SOLAR_FastCatchRestore) == "table")
    local restored = FastCatch.restore(silent)
    if not restored and not hadSavedState then
        if FastCatch then FastCatch.active = false end
        if not silent then Lib:Notify("Fast Catch", "Disabled.", 2, "info") end
        return true
    elseif not restored then
        MAIN.fast_catch_enabled = true
        FastCatch.setToggleVisual(true)
        return false
    end
    FastCatch.setToggleVisual(false)
    return true
end

FastCatch.finishActivation = function(cache, originals, generation)
    if not FastCatch.activationWanted(generation) then return false end
    local groups = InstaCatch.snapshotGroups(cache)
    FastCatch.cache, FastCatch.originals, FastCatch.groups = cache, originals, groups
    _G.SOLAR_FastCatchRestore = { cache = cache, originals = originals, groups = groups }
    local applied, changed = FastCatch.applyPower()
    if not applied then
        FastCatch.clearRestoreState()
        return false
    end

    FastCatch.active = true
    FastCatch.activationPending = false
    MAIN.fast_catch_enabled = true
    Lib:Notify("Fast Catch", string.format("Enabled (%d values changed)", changed), 2, "success")
    return true
end

FastCatch.activateAsync = function()
    if not FastCatch then return end
    if InstaCatch and (InstaCatch.active or InstaCatch.activationPending) then
        Lib:Notify("Fast Catch", "Disable Insta Catch first; both use the same GC values.", 4, "warning")
        MAIN.fast_catch_enabled = false
        FastCatch.setToggleVisual(false)
        return
    end
    if FastCatch.active or FastCatch.activationPending then return end

    FastCatch.activationGeneration = FastCatch.activationGeneration + 1
    local generation = FastCatch.activationGeneration
    FastCatch.activationPending = true

    task.spawn(function()
        if Macro.cycleEnabled and (Macro.phase == "FISHING" or Macro.phase == "TRANQUILITY") then
            Lib:Notify("Fast Catch", "Queued until the current catch finishes to avoid a GC hitch.", 3, "info")
            repeat
                task.wait(0.05)
            until not FastCatch.activationWanted(generation)
                or not Macro.cycleEnabled
                or (Macro.phase ~= "FISHING" and Macro.phase ~= "TRANQUILITY")
        end
        if not FastCatch.activationWanted(generation) then
            FastCatch.activationPending = false
            return
        end

        local cache, originals, scanError = scanInstaCatchState()
        if not FastCatch.activationWanted(generation) then
            FastCatch.activationPending = false
            return
        end
        if not cache then
            FastCatch.activationPending = false
            MAIN.fast_catch_enabled = false
            Lib:Notify("Warning", (scanError or "Fast Catch could not scan its values."):gsub("Insta Catch", "Fast Catch"), 4, "warning")
            FastCatch.setToggleVisual(false)
            return
        end

        if not FastCatch.finishActivation(cache, originals, generation) then
            FastCatch.activationPending = false
            MAIN.fast_catch_enabled = false
            Lib:Notify("Warning", "Fast Catch could not apply its values.", 3, "warning")
            FastCatch.setToggleVisual(false)
        end
    end)
end

restoreInstaCatch = function(silent)
    local saved = type(_G.SOLAR_InstaCatchRestore) == "table" and _G.SOLAR_InstaCatchRestore or nil
    local cache = InstaCatch.cache or (saved and saved.cache)
    local originals = InstaCatch.originals or (saved and saved.originals)
    if not cache or not originals then return false, 0 end

    local groups = InstaCatch.groups or (saved and saved.groups)
    local restored, changed = InstaCatch.restoreGroups(groups)
    if not restored then restored, changed = applyInstaCatchValues(cache, originals) end

    -- Cached GC addresses can become stale after a respawn or rod change. A
    -- fresh cache holds the boosted values, so it cannot seed the warm state:
    -- drop it and let the next enable rescan the restored originals.
    if not restored and originals and type(getgc) == "function" then
        local ok, freshCache = pcall(function()
            return getgc({ "progressefficiency", "progressLossMultiplier" })
        end)
        if ok and type(freshCache) == "table" and #freshCache > 0 then
            restored, changed = applyInstaCatchValues(freshCache, originals)
            if restored then groups, cache = nil, nil end
        end
    end

    if restored then
        InstaCatch.active = false
        if groups and cache then
            saveInstaCatchWarmState(cache, originals, groups)
        else
            clearInstaCatchWarmState()
        end
        clearInstaCatchRestoreState()
        if not silent then
            Lib:Notify("Insta Catch", string.format("Disabled (%d original values restored)", changed), 2, "info")
        end
        return true, changed
    end

    if cache and originals then InstaCatch.active = true end
    if not silent then
        Lib:Notify("Warning", "Insta Catch could not restore its original values. Rejoin once to reset them.", 4, "warning")
    end
    return false, changed or 0
end

local function setInstaCatchToggleVisual(state)
    task.spawn(function()
        if not instaCatchToggle or instaCatchToggle:Get() == state then return end
        InstaCatch.suppressToggleCallback = true
        instaCatchToggle:Set(state)
        InstaCatch.suppressToggleCallback = false
    end)
end

local function instaCatchActivationWanted(generation)
    return not KILL
        and InstaCatch.activationGeneration == generation
        and instaCatchToggle
        and instaCatchToggle:Get() == true
end

local function finishInstaCatchActivation(cache, originals, generation, groups)
    if not instaCatchActivationWanted(generation) then return false end
    groups = groups or InstaCatch.snapshotGroups(cache)
    InstaCatch.cache, InstaCatch.originals, InstaCatch.groups = cache, originals, groups
    _G.SOLAR_InstaCatchRestore = { cache = cache, originals = originals, groups = groups }
    local applied, changed = applyInstaCatchPower()
    if not applied then
        clearInstaCatchRestoreState()
        return false
    end

    InstaCatch.active = true
    InstaCatch.activationPending = false
    saveInstaCatchWarmState(cache, originals, groups)
    Lib:Notify("Insta Catch", string.format("Enabled (%d values changed)", changed), 2, "success")
    return true
end

local function activateInstaCatchAsync()
    InstaCatch.activationGeneration = InstaCatch.activationGeneration + 1
    local generation = InstaCatch.activationGeneration
    InstaCatch.activationPending = true

    task.spawn(function()
        local cache, originals = InstaCatch.warmCache, InstaCatch.warmOriginals
        local scanError
        if cache and originals and os.clock() - InstaCatch.warmAt < 90 then
            if finishInstaCatchActivation(cache, originals, generation, InstaCatch.warmGroups) then return end
            clearInstaCatchWarmState()
            if not instaCatchActivationWanted(generation) then
                InstaCatch.activationPending = false
                return
            end
        end

        if Macro.cycleEnabled and (Macro.phase == "FISHING" or Macro.phase == "TRANQUILITY") then
            Lib:Notify("Insta Catch", "Queued until the current catch finishes to avoid a GC hitch.", 3, "info")
            repeat
                task.wait(0.05)
            until not instaCatchActivationWanted(generation)
                or not Macro.cycleEnabled
                or (Macro.phase ~= "FISHING" and Macro.phase ~= "TRANQUILITY")
        end
        if not instaCatchActivationWanted(generation) then
            InstaCatch.activationPending = false
            return
        end

        task.wait()
        if not instaCatchActivationWanted(generation) then
            InstaCatch.activationPending = false
            return
        end
        cache, originals, scanError = scanInstaCatchState()
        if not instaCatchActivationWanted(generation) then
            InstaCatch.activationPending = false
            return
        end
        if not cache then
            InstaCatch.activationPending = false
            Lib:Notify("Warning", scanError or "Insta Catch could not scan its values.", 4, "warning")
            setInstaCatchToggleVisual(false)
            return
        end

        if not finishInstaCatchActivation(cache, originals, generation) then
            InstaCatch.activationPending = false
            Lib:Notify("Warning", "Insta Catch could not apply its values.", 3, "warning")
            setInstaCatchToggleVisual(false)
        end
    end)
end

instaCatchToggle = instaSec:Toggle("Insta Catch", false, function(state)
    if InstaCatch.suppressToggleCallback then return end
    if state then
        if type(getgc) ~= "function" or type(applygc) ~= "function" then
            Lib:Notify("Warning", "getgc/applygc are required for reversible Insta Catch.", 3, "warning")
            setInstaCatchToggleVisual(false)
            return
        end
        if FastCatch and (FastCatch.active or FastCatch.activationPending) and type(FastCatch.deactivate) == "function" then
            local restored = FastCatch.deactivate(true)
            if not restored then
                Lib:Notify("Warning", "Disable Fast Catch first; its GC values could not be restored.", 4, "warning")
                setInstaCatchToggleVisual(false)
                return
            end
        end
        if InstaCatch.active or InstaCatch.activationPending then return end
        activateInstaCatchAsync()
    else
        if InstaCatch.activationPending and not InstaCatch.active then
            InstaCatch.activationGeneration = InstaCatch.activationGeneration + 1
            InstaCatch.activationPending = false
            Lib:Notify("Insta Catch", "Activation cancelled.", 2, "info")
            return
        end
        local hadSavedState = InstaCatch.cache ~= nil or type(_G.SOLAR_InstaCatchRestore) == "table"
        local restored = restoreInstaCatch(false)
        if not restored and not hadSavedState then
            Lib:Notify("Warning", "No saved Insta Catch state. Rejoin once to reset old changes.", 3, "warning")
        elseif not restored then
            setInstaCatchToggleVisual(true)
        end
    end
end)
instaCatchToggle:AddKeybind("f4", "Toggle")
end

do
local spearSec = mainTab:Section("Spearfishing", "Right", "Spear minigame")
local autoStab, instaStab, generation = false, false, 0
local nextRight, boosted = false, false
local followFish, followRun, lastStabAt = false, 0, 0

local function nearestRoamingFish(root)
    local active = workspace:FindFirstChild("active")
    local folder = active and active:FindFirstChild("roamingFish")
    local best, bestDistance = nil, 150 -- farther fish belong to another zone
    for _, part in ipairs(folder and folder:GetDescendants() or {}) do
        if part.Name == "Hitbox" and part:GetAttribute("UID") then
            local distance = (part.Position - root.Position).Magnitude
            if distance < bestDistance then best, bestDistance = part, distance end
        end
    end
    return best
end

local function heldSpear(character)
    for _, tool in ipairs(character and character:GetChildren() or {}) do
        if tool.ClassName == "Tool" and tool:FindFirstChild("spearClient") then return tool end
    end
end

-- Its own loop: it has to hold you in the air every frame, clicking or not, focused or not.
-- With no fish left it keeps the last spot; unequipping the spear releases you.
local function followLoop(mine)
    local anchor, nextScanAt = nil, 0
    while mine == followRun and not KILL do
        local character = getCharacterModel()
        local root = character and character:FindFirstChild("HumanoidRootPart")
        if root and heldSpear(character) then
            local gui = game:GetService("Players").LocalPlayer:FindFirstChild("PlayerGui")
            if os.clock() >= nextScanAt and not (gui and gui:FindFirstChild("stab")) then
                nextScanAt = os.clock() + 0.1
                local fish = nearestRoamingFish(root)
                if fish then anchor = fish.Position + Vector3.new(0, 0, 3) end
            end
            if anchor and (root.Position - anchor).Magnitude > 200 then anchor = nil end -- you teleported away
            if anchor then
                root.Position = anchor
                root.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
            end
            task.wait()
        else
            anchor = nil
            task.wait(0.2)
        end
    end
end

local function stabClick(right)
    if not right then clickOnce() return end
    if type(mouse2click) == "function" then pcall(mouse2click)
    elseif type(mouse2press) == "function" and type(mouse2release) == "function" then
        pcall(mouse2press)
        task.wait(0.02)
        pcall(mouse2release)
    end
end

local function spearStep()
    local player = game:GetService("Players").LocalPlayer
    local gui = player and player:FindFirstChild("PlayerGui")
    if not gui then return 0.5 end
    local character = getCharacterModel()
    if gui:FindFirstChild("stab") then
        -- BaseClickGain lives on the per-minigame object, so it is patched again for every fish
        if instaStab and not boosted and type(setgc) == "function" then
            local ok, changed = pcall(setgc, "BaseClickGain", 1000)
            boosted = ok and (tonumber(changed) or 0) > 0
        end
        if not autoStab then return 0.1 end
        -- the game expects left, right, left...; a wrong side does not advance, so it resyncs itself
        stabClick(nextRight)
        nextRight = not nextRight
        return 0.06
    end
    nextRight, boosted = false, false
    if not autoStab then return 0.1 end
    if heldSpear(character) then
        if os.clock() - lastStabAt >= 1.5 then
            lastStabAt = os.clock()
            clickOnce() -- stabs the nearest fish in range
        end
        return 0.1
    end
    return 0.5
end

local function restartSpearLoop()
    generation = generation + 1
    if not (autoStab or instaStab) then return end
    enableRobloxInput()
    local mine = generation
    task.spawn(function()
        while mine == generation and not KILL do
            local delaySec = 0.3
            if robloxActive() and not Macro.cycleEnabled then delaySec = spearStep() end
            task.wait(delaySec)
        end
    end)
end

spearSec:Toggle("Auto Spear", false, function(state)
    autoStab = state
    restartSpearLoop()
end):AddKeybind("f7", "Toggle")

spearSec:Toggle("Follow Flying Fish", false, function(state)
    followFish, followRun = state, followRun + 1
    if state then
        local mine = followRun
        task.spawn(function() followLoop(mine) end)
    end
end)

spearSec:Toggle("Insta Spear", false, function(state)
    instaStab, boosted = state, false
    if state and type(setgc) ~= "function" then
        Lib:Notify("Warning", "setgc is required for Insta Spear.", 3, "warning")
    end
    restartSpearLoop()
end)
end

local totemTab = win:Tab("Totems & TP", "map-pin")
local totemSec = totemTab:Section("Automatic Totems", "Left", "Uses one totem when the day/night cycle changes")

totemSec:Dropdown("Day Totem", {"Sundial Totem"}, AVAILABLE_TOTEMS, false, function(value)
    AutoTotem.dayTotem = value[1] or "None"
    if AutoTotem.enabled then AutoTotem.lastCycleWasDay = nil end
end)

totemSec:Dropdown("Night Totem", {"Aurora Totem"}, AVAILABLE_TOTEMS, false, function(value)
    AutoTotem.nightTotem = value[1] or "None"
    if AutoTotem.enabled then AutoTotem.lastCycleWasDay = nil end
end)

totemSec:Toggle("Auto Totem", false, function(state)
    AutoTotem.enabled = state
    AutoTotem.lastCycleWasDay = nil
    if state then
        startAutoTotemThread()
        Lib:Notify("Auto Totem", "Watching for day/night changes.", 2, "success")
    else
        AutoTotem.generation = AutoTotem.generation + 1
        Lib:Notify("Auto Totem", "Disabled.", 2, "info")
    end
end)

local WARP_LOCATIONS = {
    {Name = "Moosewood",           Position = Vector3.new(500, 161, 235),        Cat = "Surface"},
    {Name = "Roslit Bay",          Position = Vector3.new(-1720, 148, 733),      Cat = "Surface"},
    {Name = "Mushgrove",           Position = Vector3.new(2459, 131, -646),      Cat = "Surface"},
    {Name = "Snowcap",             Position = Vector3.new(2649, 156, 2402),      Cat = "Surface"},
    {Name = "Terrapin",            Position = Vector3.new(-223, 155, 1996),      Cat = "Surface"},
    {Name = "Ancient Isle",        Position = Vector3.new(5965, 259, 225),       Cat = "Surface"},
    {Name = "Lost Jungle",         Position = Vector3.new(-2717, 154, -2026),    Cat = "Surface"},
    {Name = "Forsaken Shores",     Position = Vector3.new(-2810, 211, 1539),     Cat = "Surface"},
    {Name = "Sunstone",            Position = Vector3.new(-930, 226, -993),      Cat = "Surface"},
    {Name = "Northern Expedition", Position = Vector3.new(19939, 1212, 5277),    Cat = "Surface"},
    {Name = "Boreal Pines",        Position = Vector3.new(21577, 135, 4136),     Cat = "Surface"},
    {Name = "Treasure Island",     Position = Vector3.new(8197, 230, -17186),    Cat = "Surface"},
    {Name = "Castaway Cliffs",     Position = Vector3.new(549, 310, -2037),      Cat = "Surface"},
    {Name = "Scoria Reach",        Position = Vector3.new(-5095, 146, -1500),    Cat = "Surface"},
    {Name = "Grand Reef",          Position = Vector3.new(-3591, 146, 494),      Cat = "Surface"},
    {Name = "Clouds",              Position = Vector3.new(1495, 2601, -1727),    Cat = "Surface"},
    {Name = "Everturn Forest",     Position = Vector3.new(2530, 185, -2619),     Cat = "Surface"},

    {Name = "The Depths",          Position = Vector3.new(946, -711, 1232),      Cat = "Deep"},
    {Name = "Atlantis",            Position = Vector3.new(-4301, -603, 1816),    Cat = "Deep"},
    {Name = "Tidefall",            Position = Vector3.new(2877, -1100, -50),     Cat = "Deep"},
    {Name = "Keepers Altar",       Position = Vector3.new(1350, -805, -62),      Cat = "Deep"},
    {Name = "Desolate Deep",       Position = Vector3.new(-1658, -214, -2847),   Cat = "Deep"},
    {Name = "Crystal Cove",        Position = Vector3.new(1349, -596, 2331),     Cat = "Deep"},
    {Name = "Mineshaft",           Position = Vector3.new(-739, -864, -158),     Cat = "Deep"},
    {Name = "Vertigo",             Position = Vector3.new(-126, -515, 1143),     Cat = "Deep"},
    {Name = "Luminescent Cavern",  Position = Vector3.new(-1093, -336, -4128),   Cat = "Deep"},
    {Name = "Toxic Grove",         Position = Vector3.new(-2516, -276, -2354),   Cat = "Deep"},
    {Name = "Living Garden",       Position = Vector3.new(-2387, -316, -2769),   Cat = "Deep"},

    {Name = "Forgotten Temple",    Position = Vector3.new(-4862, -1792, -10114), Cat = "Special"},
    {Name = "Calm Zone",           Position = Vector3.new(-4221, -11175, 3874),  Cat = "Special"},
    {Name = "Abyssal Zenith",      Position = Vector3.new(-13454, -11035, 197),  Cat = "Special"},
    {Name = "Veil of Forsaken",    Position = Vector3.new(-2528, -11220, 6943),  Cat = "Special"},
    {Name = "Challenger's Deep",   Position = Vector3.new(-759, -3283, -665),    Cat = "Special"},
    {Name = "Cultist Lair",        Position = Vector3.new(4468, -2687, -4675),   Cat = "Special"},
    {Name = "Volcanic Vents",      Position = Vector3.new(-3474, -2257, 3847),   Cat = "Special"},
    {Name = "The Void",            Position = Vector3.new(-32096, 9997, -23304), Cat = "Special"},
}

local function teleportRootTo(root, position)
    if not root or not position then return false end
    local target = Vector3.new(position.X, position.Y, position.Z)
    local moved = pcall(function() root.Position = target end)
    if not moved then moved = pcall(function() root.CFrame = CFrame.new(target) end) end
    if moved then
        pcall(function() root.AssemblyLinearVelocity = Vector3.new(0, 0, 0) end)
    end
    return moved
end

local function warpTo(position)
    local character = getCharacterModel()
    local root = findChild(character, "HumanoidRootPart")
    if not root then
        Lib:Notify("Warp", "Character was not found.", 2, "warning")
        return false
    end
    if teleportRootTo(root, position) then
        Lib:Notify("Warp", "Teleported successfully.", 2, "success")
        return true
    end
    Lib:Notify("Warp", "The HumanoidRootPart position could not be changed.", 3, "warning")
    return false
end

local NO_PLAYER_CHOICE = "No other players"
local selectedPlayerName = nil
local playerDropdown

local function getPlayerChoices(excludedName)
    local choices = {}
    local localPlayer = getLP()
    local ok, playerList = pcall(function() return Players:GetPlayers() end)
    if ok and playerList then
        for _, player in ipairs(playerList) do
            if player ~= localPlayer and player.Name ~= excludedName then choices[#choices + 1] = player.Name end
        end
    end
    table.sort(choices, function(a, b) return a:lower() < b:lower() end)
    if #choices == 0 then choices[1] = NO_PLAYER_CHOICE end
    return choices
end

local function refreshPlayerDropdown(excludedName)
    if KILL or not playerDropdown then return end
    local okRefresh, errRefresh = pcall(function()
        local choices = getPlayerChoices(excludedName)
        local selectedStillExists = selectedPlayerName and selectedPlayerName ~= excludedName
            and Players:FindFirstChild(selectedPlayerName) ~= nil
        if not selectedStillExists then
            selectedPlayerName = choices[1] ~= NO_PLAYER_CHOICE and choices[1] or nil
        end
        playerDropdown:UpdateChoices(choices)
        playerDropdown:Set({selectedPlayerName or NO_PLAYER_CHOICE})
    end)
    if not okRefresh then
        warn("[SOLAR player-dropdown]", errRefresh)
    end
end

local playerTpSec = totemTab:Section("Teleports", "Right", "Players and saved places")
local initialPlayerChoices = getPlayerChoices()
playerDropdown = playerTpSec:Dropdown("Player", {initialPlayerChoices[1]}, initialPlayerChoices, false, function(value)
    local selected = value[1]
    selectedPlayerName = selected ~= NO_PLAYER_CHOICE and selected or nil
end, "Select a player from the current server", true)

playerTpSec:Button("Teleport to Player", function()
    local targetPlayer = selectedPlayerName and Players:FindFirstChild(selectedPlayerName) or nil
    if not targetPlayer then
        Lib:Notify("Player TP", "Select a player who is still in the server.", 3, "warning")
        refreshPlayerDropdown()
        return
    end
    local targetCharacter = targetPlayer.Character or findChild(Workspace, targetPlayer.Name)
    local targetRoot = findChild(targetCharacter, "HumanoidRootPart")
    local localRoot = findChild(getCharacterModel(), "HumanoidRootPart")
    if not targetRoot or not localRoot then
        Lib:Notify("Player TP", "One of the characters has no HumanoidRootPart.", 3, "warning")
        return
    end
    local ok, targetPosition = pcall(function() return targetRoot.Position end)
    if ok and targetPosition and teleportRootTo(localRoot, targetPosition + Vector3.new(0, 3, 0)) then
        Lib:Notify("Player TP", "Teleported to " .. targetPlayer.Name .. ".", 2, "success")
    else
        Lib:Notify("Player TP", "Could not teleport to " .. targetPlayer.Name .. ".", 3, "warning")
    end
end)

pcall(function()
    local signal = Players.PlayerAdded
    if signal then
        playerAddedConnection = signal:Connect(function()
            task.spawn(function()
                pcall(refreshPlayerDropdown)
            end)
        end)
    end
end)

pcall(function()
    local signal = Players.PlayerRemoving
    if signal then
        playerRemovingConnection = signal:Connect(function(player)
            pcall(function()
                if selectedPlayerName == player.Name then selectedPlayerName = nil end
                refreshPlayerDropdown(player.Name)
            end)
        end)
    end
end)

task.spawn(function()
    local previousSignature = table.concat(initialPlayerChoices, "\0")
    while not KILL do
        local okLoop, errLoop = pcall(function()
            local choices = getPlayerChoices()
            local signature = table.concat(choices, "\0")
            if signature ~= previousSignature then
                previousSignature = signature
                refreshPlayerDropdown()
            end
        end)
        if not okLoop then
            warn("[SOLAR player-poll]", errLoop)
        end
        task.wait(1)
    end
end)

local placeChoices, placeByLabel = {}, {}
for _, location in ipairs(WARP_LOCATIONS) do
    local label = location.Name .. " (" .. location.Cat .. ")"
    placeChoices[#placeChoices + 1] = label
    placeByLabel[label] = location
end

local selectedPlaceLabel = placeChoices[1]
playerTpSec:Dropdown("Place", {selectedPlaceLabel}, placeChoices, false, function(value)
    selectedPlaceLabel = value[1]
end, "Search surface, deep, and special locations", true)

playerTpSec:Button("Teleport to Place", function()
    local location = selectedPlaceLabel and placeByLabel[selectedPlaceLabel] or nil
    if not location then
        Lib:Notify("Place TP", "Select a valid place.", 3, "warning")
        return
    end
    warpTo(location.Position)
end)

local waterSec = totemTab:Section("Walk on Water", "Left", "Locks a reusable height plane")

waterSec:Slider("Height Offset", 2, 0.25, -2, 6, " studs", function(value)
    WaterWalk.heightOffset = value
end)

waterSec:Toggle("Walk on Water", false, function(state)
    WaterWalk.enabled = state
    WaterWalk.levelY = nil
    if state then
        if captureWaterWalkLevel() then
            Lib:Notify("Walk on Water", "Height captured. Jumping remains enabled.", 3, "success")
        else
            Lib:Notify("Walk on Water", "Waiting for HumanoidRootPart.", 3, "warning")
        end
    else
        Lib:Notify("Walk on Water", "Disabled.", 2, "info")
    end
end)

waterSec:Button("Recapture Current Height", function()
    WaterWalk.levelY = nil
    if captureWaterWalkLevel() then
        Lib:Notify("Walk on Water", "Current height captured.", 2, "success")
    else
        Lib:Notify("Walk on Water", "Character was not found.", 2, "warning")
    end
end)

-- Auto Appraise (ported from Shoobie-code/fisch): clicks wherever the cursor is until the held
-- fish matches every selected filter. Its own function: the main chunk is near 200 locals.
;(function()
    local SIZES = { "Giant", "Big", "Small", "Tiny" }
    local QUALITIES = { "Shiny", "Sparkling", "Glitched" }
    local MUTATIONS = { "Albino", "Darkened", "Negative", "Glossy", "Bioluminescent", "Lunar", "Translucent",
        "Electric", "Hexed", "Silver", "Entrenched", "Frozen", "Mosaic", "Scorched", "Amber", "Abyssal",
        "Coral", "Decayed", "Poisoned", "Fossilized", "Vined", "Crimson", "Honey", "Midas", "Boreal",
        "Fallen", "Greedy", "Spirit", "Mourned", "Mythical", "Shrouded", "Beached", "Paradise", "Tanned",
        "Tropica", "Super-Tanned", "Petrified" }
    local sizes, qualities, mutations = {}, {}, {}
    local interval, settle = 0.5, 1.5
    local enabled, generation, rolls = false, 0, 0

    -- Label of the held fish ("Shiny Big Albino Salmon") and its weight text, read from the
    -- "fishinfo" billboard over the fish. The hotbar GUI reads as empty in Matcha while appraising.
    local function heldLabel()
        local character = getCharacterModel()
        local tool = character and character:FindFirstChildOfClass("Tool")
        if not tool then return nil, "no fish in hand" end
        local billboard = findChild(character, "fishinfo")
        local name, weight, words = nil, nil, {}
        for _, label in ipairs(billboard and billboard:GetDescendants() or {}) do
            -- no ClassName test: Matcha reads an empty ClassName for the "_Name" label
            local text = readGuiText(label):gsub("<[^>]+>", "")
            if label.Name == "_Name" then name = text
            elseif label.Name == "Weight" then weight = text
            elseif label.Name ~= "Author" and label.Name ~= "Serial" and text ~= "" then words[#words + 1] = text end
        end
        if not (name and name:find(tool.Name, 1, true) and weight) then return nil, "waiting for the fish info over " .. tool.Name end
        words[#words + 1] = name
        return table.concat(words, " "), tool.Name:lower(), weight
    end

    -- Pure: does label satisfy the filters? Size and mutation: any selected. Quality: all selected.
    local function matchesFilters(label, species)
        local words = (label:lower():sub(1, #label - #species)):gsub("\226\128\153", "'")
        local size, quality, rest = nil, {}, {}
        for word in words:gmatch("%S+") do
            if word == "giant" or word == "big" or word == "small" or word == "tiny" then size = word
            elseif word == "shiny" or word == "sparkling" or word == "glitched" then quality[word] = true
            else rest[#rest + 1] = word end
        end
        if next(sizes) and not (size and sizes[size]) then return false end
        for wanted in pairs(qualities) do if not quality[wanted] then return false end end
        if next(mutations) then
            local mutation = " " .. table.concat(rest, " ") .. " "
            for wanted in pairs(mutations) do
                if mutation:find(" " .. wanted .. " ", 1, true) then return true end
            end
            return false
        end
        return true
    end

    local function mouseOverMenu()
        local w, mouse = _G.SOLAR_Window, getLP():GetMouse()
        return w and w.visible and mouse.X >= w.x and mouse.X <= w.x + w.w and mouse.Y >= w.y and mouse.Y <= w.y + w.h
    end

    local toggle
    local function stop(title, message)
        enabled = false
        if toggle then toggle:Set(false) end
        if title then Lib:Notify(title, message, 8, title == "Got it" and "success" or "warning") end
        if title then print("[Appraise] " .. title .. ": " .. message) end
    end

    local function run(mine)
        local lastRolled, clickedAt, lastReason, pending = nil, 0, nil, nil
        -- say why nothing is being clicked, once per change
        local function waiting(reason)
            if reason == lastReason then return end
            lastReason = reason
            Lib:Notify("Appraise", reason, 6, "warning")
            print("[Appraise] waiting: " .. reason)
        end
        while enabled and mine == generation and not KILL do
            local ok, err = pcall(function()
                if Macro.cycleEnabled then return stop("Appraise", "Turn off Start Macroing first.") end
                if not (next(sizes) or next(qualities) or next(mutations)) then
                    return stop("Appraise", "Select at least one filter first.")
                end
                if type(isrbxactive) == "function" and not isrbxactive() then return waiting("Roblox window is not focused.") end
                if mouseOverMenu() then return waiting("Cursor is over the menu (press P to hide it).") end
                local label, species, weight = heldLabel()
                if not label then return waiting(species) end
                if matchesFilters(label, species) then
                    return stop("Got it", label .. " (" .. rolls .. " clicks)")
                end
                -- click only on a reading seen twice: a half-built billboard must not roll past a hit
                local roll = label .. " " .. weight
                if roll ~= pending then pending = roll return end
                -- same fish and weight shortly after a click: the roll has not shown up yet
                if roll == lastRolled and os.clock() - clickedAt < settle then return end
                lastRolled = roll
                print("[Appraise] click " .. (rolls + 1) .. ": " .. label)
                mouse1press()
                task.wait(0.05)
                mouse1release()
                clickedAt, rolls = os.clock(), rolls + 1
            end)
            if not ok then
                pcall(mouse1release)
                stop("Appraise", "Error: " .. tostring(err))
            end
            task.wait(interval)
        end
    end

    local tab = win:Tab("Appraise")
    local section = tab:Section("Auto Appraise")
    toggle = section:Toggle("Run Appraise", false, function(state)
        enabled, generation = state, generation + 1
        if state then
            rolls = 0
            enableRobloxInput()
            local wanted = {}
            for _, set in ipairs({ mutations, sizes, qualities }) do
                for name in pairs(set) do wanted[#wanted + 1] = name end
            end
            local filterText = "Filters: " .. (#wanted > 0 and table.concat(wanted, ", ") or "none")
            print("[Appraise] " .. filterText)
            Lib:Notify("Appraise", filterText .. ". Hold the fish, cursor on the appraise option.", 5, "info")
            local mine = generation
            task.spawn(function() run(mine) end)
        end
    end):AddKeybind("f6")
    section:Slider("Appraise Interval", 0.5, 0.05, 0.35, 3, "s", function(value) interval = math.max(0.35, value) end)
    section:Slider("Appraise Settle", 1.5, 0.1, 1.0, 5, "s", function(value) settle = math.max(1.0, value) end)
    -- SlopUI hides an element taller than the view, so the list is split into short dropdowns.
    table.sort(MUTATIONS)
    local picked = {}
    local mutationSection = tab:Section("Mutations")
    for first = 1, #MUTATIONS, 8 do
        local chunk = { unpack(MUTATIONS, first, math.min(first + 7, #MUTATIONS)) }
        local title = "Mutations " .. chunk[1] .. " - " .. chunk[#chunk]
        mutationSection:Dropdown(title, {}, chunk, true, function(list)
            picked[first] = list
            mutations = {}
            for _, names in pairs(picked) do
                for _, name in ipairs(names) do mutations[name:lower()] = true end
            end
        end)
    end
    local filters = tab:Section("Size and Quality")
    for _, group in ipairs({ { SIZES, function() return sizes end }, { QUALITIES, function() return qualities end } }) do
        for _, name in ipairs(group[1]) do
            filters:Toggle(name, false, function(state) group[2]()[name:lower()] = state or nil end)
        end
    end
end)()

-- MCP Support: off by default and never saved. Off means no request ever leaves for 127.0.0.1.
do
    local row
    row = win:Tab("MCP"):Section("MCP Support"):Toggle("MCP Support", false, function(state)
        if not state then _G.__mcp_session = nil return end
        local source
        for _, path in ipairs({ "client.lua", "matcha-mcp/client.lua" }) do
            local okF, text = pcall(function() return isfile(path) and readfile(path) end)
            if okF and type(text) == "string" and #text > 0 then source = text break end
        end
        local started = false
        if source then
            started = pcall(function() loadstring(source)() end)
        end
        if started then
            Lib:Notify("MCP Support", "Client running. Turn this off to stop it.", 4, "success")
        else
            row:Set(false)
            Lib:Notify("MCP Support", source and "client.lua failed to start." or "client.lua not found in the Matcha workspace.", 5, "warning")
        end
    end)
end

_G.SOLAR_API.status = function()
    return { phase = Macro.phase, macroEnabled = Macro.cycleEnabled, rod = ROD, autoShake = MAIN.auto_shake_enabled, autoReel = MAIN.auto_reel_enabled }
end

win:Load()

if type(setrobloxinput) == "function" then
    pcall(function() return setrobloxinput(true) end)
end

ROD = getHotbarRodName()
print(string.format("[SOLAR Fisch] Successfully initialized with SlopUI. Detected Rod: %s", ROD ~= "" and ROD or "None"))
