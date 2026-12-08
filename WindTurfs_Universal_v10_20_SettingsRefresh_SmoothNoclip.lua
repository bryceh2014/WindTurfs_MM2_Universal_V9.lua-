-- LANDSCAPE GAME-MODE / COMPACT MENU
-- SMALL MENU / MENU-ONLY WALLPAPER PATCH
--[[
    WINDTURF UNIVERSAL SCRIPT - SUPPORTED GAMES BUILD
]]

--[[
    WINDTURF'S MM2 / UNIVERSAL SCRIPT
    Android Landscape UI • Galaxy Startup Loading Only
    Rebuilt version

    IMPORTANT:
    • This file is client-side and depends on the executor/runtime exposing
      normal Roblox Lua APIs.
    • The MM2 role/combat routines use Tool:Activate and camera aiming rather
      than assuming private RemoteEvent names, because those names can change.
    • Premium names are local UI gating, not secure server authorization.

    Main features:
      Combat       - Anti-Fling, Fly, Noclip, Sheriff Auto-Shoot, Murderer Kill All
      MM2 Coin ESP - Visual coin highlights and distance labels (no auto-collection)
      Hunter       - Suspicious movement, chat repeat detector, target tracking
      Visuals      - ESP, distance, FPS, ping
      Settings     - animations, safe mode, compactness, auto-stop
      Misc         - recenter, reset, emergency stop, unload
      Troll        - Prison Life safe movement / trolling tools
]]

--//==============================================================
--// SERVICES
--//==============================================================
-- Holds rarely-hot helpers/state so the main chunk stays under Luau's
-- 200-local limit (exceeding it makes the whole script fail to compile).
local _WT = {}

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local PathfindingService = game:GetService("PathfindingService")
_WT.Camera = workspace.CurrentCamera
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
_WT.TeleportService = game:GetService("TeleportService")
local StatsService = game:GetService("Stats")
local HttpService = game:GetService("HttpService")
local LocalPlayer = Players.LocalPlayer

--//==============================================================
--// EXECUTOR / ENVIRONMENT GUARDS
--//==============================================================
local function getGlobal()
    local ok, env = pcall(function()
        return getgenv()
    end)
    return ok and env or _G
end

local ENV = getGlobal()

-- Startup recovery: only a GUI marked complete counts as a running copy.
-- Earlier builds set the global flag before creating the menu. If startup then
-- stopped, the invisible ScreenGui blocked every later execution.
local function windTurfGuiParents()
    local parents = {}
    local ok, hui = pcall(function()
        if gethui then return gethui() end
        return nil
    end)
    if ok and hui then table.insert(parents, hui) end
    local core = game:GetService("CoreGui")
    if core and (not hui or core ~= hui) then table.insert(parents, core) end
    return parents
end

local existingCompleteGui = false
for _, holder in ipairs(windTurfGuiParents()) do
    local oldGui = holder:FindFirstChild("WindTurfMM2_Rebuilt")
    if oldGui then
        local complete = false
        pcall(function()
            complete = oldGui:GetAttribute("WindTurfStartupComplete") == true
        end)
        if complete then
            existingCompleteGui = true
        else
            pcall(function() oldGui:Destroy() end)
        end
    end
end

if existingCompleteGui then
    pcall(function()
        game:GetService("StarterGui"):SetCore("SendNotification", {
            Title = "WindTurf",
            Text = "The menu is already running.",
            Duration = 3
        })
    end)
    return
end

-- Do not set the loaded flag here. It is set only after the UI has finished
-- building and the main window is ready to display.

--//==============================================================
--// CONFIGURATION
--//==============================================================
_WT.SOURCE_REVISION = "Universal_v10_19_SearchCleanup"

local CONFIG = {
    ScriptName = "WindTurf's Universal Script",
    Version = "v10.19 Search + UI Cleanup",

    -- Landscape Android layout for 1604x720-class screens:
    -- long sides run left-to-right (like =), short sides run top-to-bottom (like | |).
    MobileWidth = 500,
    MobileHeight = 330,

    DesktopWidth = 760,
    DesktopHeight = 540,

    Accent = Color3.fromRGB(75, 155, 255),
    AccentBright = Color3.fromRGB(120, 195, 255),
    Purple = Color3.fromRGB(155, 90, 255),
    Red = Color3.fromRGB(255, 75, 90),
    Green = Color3.fromRGB(75, 220, 150),

    Background = Color3.fromRGB(5, 7, 17),

    -- MM2's known root place. This is used only as the default destination
    -- for the 40-coin lobby routine; the game may still reject client
    -- teleports, depending on Roblox's current teleport restrictions.
    MM2PlaceId = 142823291,

    CoinGoal = 40,
    CoinSearchRadius = 175,

    -- Suggestions: paste your Discord webhook URL here, or (safer) the URL of a
    -- small relay you control that holds the real webhook. Leave "" to disable
    -- sending; the Copy Suggestion button keeps working either way.
    SuggestionWebhookUrl = "",

    PremiumUsers = {
        ["windturf"] = true,
        ["lvliaqqt"] = true,
    }
}

--//==============================================================
--// DEVICE DETECTION
--//==============================================================
local TouchEnabled = UserInputService.TouchEnabled
local KeyboardEnabled = UserInputService.KeyboardEnabled
local IsMobile = TouchEnabled and not KeyboardEnabled

local MENU_WIDTH = IsMobile and CONFIG.MobileWidth or CONFIG.DesktopWidth
local MENU_HEIGHT = IsMobile and CONFIG.MobileHeight or CONFIG.DesktopHeight

--//==============================================================
--// STATE
--//==============================================================
local State = {
    MenuOpen = true,
    CurrentTab = "Home",
    LaunchNormalStrength = 65,
    LaunchMiniStrength = 130,
    RapidBounce = false,
    BounceRate = 3,
    BouncePower = 34,
    Roll = false,
    RollSpeed = 10,
    
    -- Prison Life safe movement / trolling
    PLWalkSpeed = false,
    PLWalkSpeedValue = 28,
    PLInfiniteJump = false,
    PLSpin = false,
    PLCrouchSpeed = false,
    PLFly = false,
    PLWalkSpeedMax = 200,
    PLSpinSpeed = 720,
    NDSWalkSpeed = false,
    NDSWalkSpeedValue = 32,
    NDSInfiniteJump = false,
    NDSNoclip = false,
    NDSSpin = false,
    NDSSpinSpeed = 45,
    NDSLowGravity = false,

    -- Combat
    AntiFling = true,
    Fly = false,
    BasicFly = false,
    PremiumFly = false,
    Noclip = false,
    TrollNoclip = false,
    SheriffAutoShoot = false,
    MurdererKillAll = false,

    -- MM2 coin tracking and pathfinding autofarm
    CoinESP = false,
    CoinESPDistance = true,
    CoinESPMaxDistance = 0,

    -- Coin farm state and tuning. The farm uses pathfinding and verifies collection.
    AutoFarm = false,
    AutoCollect = false,
    AutoReturnAt40 = true,
    AutoGunPickup = false,
    AutoGunShoot = false,
    CoinCount = 0,
    CoinGoal = CONFIG.CoinGoal,

    -- Hunter
    HunterEnabled = true,
    HackerAlerts = true,
    SuspiciousMovement = true,
    ChatMonitor = true,
    AutoLockSuspicious = false,

    -- Visuals
    ESP = false,
    Distance = false,
    FPS = true,
    Ping = false,

    -- Settings
    Animations = true,
    SafeMode = true,
    Compact = false,
    RejoinAfterDeath = false,

    -- Crosshair
    CrosshairEnabled = false,
    CrosshairSpin = true,
    CrosshairSize = 22,
    CrosshairColor = "Cyan",
    CrosshairDesign = 1,

    -- Live path-map diagram
    PathDiagram = true,
    PathDiagramCoins = true,
    PathDiagramDanger = true,
    PathDiagramObstacles = true,
    PathDiagramPlayers = true,

    -- Persistent local profile
    LifetimeCoins = 0,
    Sessions = 0,
    FarmDangerRadius = 65,
    FarmSafeRadius = 72,
    FarmCandidateLimit = 8,
    FarmPreferShortPath = true,
    FarmTeleportDelay = 1,
    FarmTeleportStepLimit = 45,
    HolidayBackgroundEnabled = false,
    ImprovedMenuUI = true,
    MenuStyle = "Modern",
    PLProximityAlerts = false,
    PLProximityRadius = 80,
    MenuOpacity = 94,
    MenuScale = 100,
    MenuCornerRadius = 12,
    MenuTheme = "Red",
    MenuBgHex = "080A12",
    MenuPanelHex = "0D101B",
    MenuSidebarHex = "05070D",
    MenuTextHex = "EDEFF8",
    MenuAccentHex = "FF294F",
    MenuFont = "Gotham",
    MenuTitle = "WINDTURF",
    MenuSubtitle = "U N I V E R S A L",
    ScreenResolution = "1604x720",
    MenuWidthOverride = 0,
    MenuHeightOverride = 0,
    SavedLocations = {},
    DetectionHistory = {},
    CustomFontAssetId = 0,
}

--//==============================================================
--// LOCAL PERSISTENCE
--//==============================================================
-- Executor file APIs are used when available. Roblox DataStoreService is
-- server-only, so a client/executor script cannot use Roblox DataStores
-- for its own persistent settings or badges.
local SAVE_FILE = "WindTurf_MM2_PathFarm_Settings.json"

local PERSIST_KEYS = {
    "AntiFling", "Fly", "Noclip", "SheriffAutoShoot", "MurdererKillAll",
    "CoinESP", "CoinESPDistance", "CoinESPMaxDistance",
    "HunterEnabled", "HackerAlerts", "SuspiciousMovement", "ChatMonitor",
    "AutoLockSuspicious", "ESP", "Distance", "FPS", "Ping",
    "Animations", "SafeMode", "Compact", "RejoinAfterDeath",
    "CrosshairEnabled", "CrosshairSpin", "CrosshairSize",
    "CrosshairColor", "CrosshairDesign",
    "PathDiagram", "PathDiagramCoins", "PathDiagramDanger", "PathDiagramObstacles", "PathDiagramPlayers",
    "LifetimeCoins", "Sessions", "FarmDangerRadius", "FarmSafeRadius", "FarmCandidateLimit", "FarmPreferShortPath", "FarmTeleportDelay", "FarmTeleportStepLimit", "HolidayBackgroundEnabled", "ImprovedMenuUI", "PLProximityAlerts", "PLProximityRadius", "MenuOpacity", "MenuScale", "MenuCornerRadius",
    "MenuTheme", "MenuStyle", "MenuBgHex", "MenuPanelHex", "MenuSidebarHex", "MenuTextHex", "MenuAccentHex", "MenuFont", "MenuTitle", "MenuSubtitle", "ScreenResolution",
    "MenuWidthOverride", "MenuHeightOverride", "SavedLocations", "DetectionHistory", "CustomFontAssetId",
    "PLWalkSpeed", "PLWalkSpeedValue", "PLInfiniteJump", "PLSpin", "PLCrouchSpeed", "PLFly", "PLSpinSpeed",
    "NDSWalkSpeed", "NDSWalkSpeedValue", "NDSInfiniteJump", "NDSNoclip", "NDSSpin", "NDSSpinSpeed", "NDSLowGravity",
}

local BadgesUnlocked = {}
local BadgeRows = {}
local savePersistentData
local unlockBadge
local refreshBadgeRows

local function loadPersistentData()
    local raw

    -- First try the executor's persistent file.
    local ok = pcall(function()
        if readfile and isfile and isfile(SAVE_FILE) then
            raw = readfile(SAVE_FILE)
        elseif readfile then
            -- Some runtimes return an error for a missing file.
            raw = readfile(SAVE_FILE)
        end
    end)

    if (not ok or type(raw) ~= "string" or raw == "") then
        local fallback = ENV.WindTurfMM2_PersistentProfile
        if type(fallback) == "table" then
            local savedState = fallback.State
            if type(savedState) == "table" then
                for _, key in ipairs(PERSIST_KEYS) do
                    if savedState[key] ~= nil then
                        State[key] = savedState[key]
                    end
                end
            end
            if type(fallback.Badges) == "table" then
                for badgeId, unlocked in pairs(fallback.Badges) do
                    BadgesUnlocked[tostring(badgeId)] = unlocked == true
                end
            end
        end
        return
    end

    local decoded
    local decodedOk = pcall(function()
        decoded = HttpService:JSONDecode(raw)
    end)

    if not decodedOk or type(decoded) ~= "table" then
        return
    end

    local savedState = decoded.State
    if type(savedState) == "table" then
        for _, key in ipairs(PERSIST_KEYS) do
            if savedState[key] ~= nil and State[key] ~= nil then
                State[key] = savedState[key]
            end
        end
    end

    if type(decoded.Badges) == "table" then
        for badgeId, unlocked in pairs(decoded.Badges) do
            if unlocked == true then
                BadgesUnlocked[tostring(badgeId)] = true
            end
        end
    end
end

savePersistentData = function()
    local payload = {
        Version = 5,
        State = {},
        Badges = {},
    }

    for _, key in ipairs(PERSIST_KEYS) do
        payload.State[key] = State[key]
    end

    for badgeId, unlocked in pairs(BadgesUnlocked) do
        if unlocked then
            payload.Badges[tostring(badgeId)] = true
        end
    end

    local encoded
    local encodeOk = pcall(function()
        encoded = HttpService:JSONEncode(payload)
    end)

    if not encodeOk or type(encoded) ~= "string" then
        return false
    end

    local writeOk = pcall(function()
        if writefile then
            writefile(SAVE_FILE, encoded)
        else
            error("writefile unavailable")
        end
    end)

    -- Also keep a session fallback if the runtime has no file API.
    local envOk = pcall(function()
        local env = getGlobal()
        env.WindTurfMM2_PersistentProfile = payload
    end)

    return writeOk or envOk
end

loadPersistentData()
if State.MenuStyle == nil then State.MenuStyle = "Modern" end
State.ImprovedMenuUI = State.MenuStyle == "Modern"
-- v9.5 used 3 as the minimum delay; migrate that old default to v9.6's faster 1-step setting.
if tonumber(State.FarmTeleportDelay) == 3 then State.FarmTeleportDelay = 1 end

State.Sessions = (tonumber(State.Sessions) or 0) + 1

unlockBadge = function(badgeId)
    badgeId = tostring(badgeId)

    if BadgesUnlocked[badgeId] then
        return false
    end

    BadgesUnlocked[badgeId] = true

    if refreshBadgeRows then
        pcall(refreshBadgeRows)
    end

    pcall(savePersistentData)
    return true
end


local Destroyed = false
local Connections = {}
local Character
local Humanoid
local RootPart
local MainGui
local Main
local ReopenButton
--[[ _WT.Content (forward decl removed) ]]
local Sidebar
local Pages
local StatsLabel
local CoinLabel
local RoundCurrencyBaseline = nil
local RoundStarted = false
local LobbyTeleportStarted = false
local NoclipOriginalCollision = {}
local TrollNoclipOriginalCollision = {}
local RoleLabel
local StatusLabel
--[[ _WT.FarmDebugPanel (forward decl removed) ]]
local FarmDebugStatus
--[[ _WT.FarmDebugCoins (forward decl removed) ]]
--[[ _WT.FarmDebugTarget (forward decl removed) ]]
--[[ _WT.FarmDebugTargetDistance (forward decl removed) ]]
--[[ _WT.FarmDebugThreatDistance (forward decl removed) ]]
local FarmDebugPhase
local scanCoins

-- Live Path Map UI / data
local PathMapCanvas
local PathMapInputSurface
local PathMapFullscreenOverlay
local PathMapStatus
local PathMapTarget
local PathMapPinStatus
local HolidayBackgroundImage
local HolidayBackgroundOverlay
local TeleportPinPosition = nil
local LivePathWaypoints = nil
local LivePathTarget = nil
local LivePathTimestamp = 0
local PathMapPanAnchor = nil
local PathMapRoundResetToken = 0

local function schedulePathMapRoundReset(reason)
    if game.PlaceId ~= 142823291 then return end
    PathMapRoundResetToken += 1
    local token = PathMapRoundResetToken
    task.delay(30, function()
        if Destroyed or token ~= PathMapRoundResetToken then return end
        LivePathWaypoints = nil
        LivePathTarget = nil
        LivePathTimestamp = 0
        TeleportPinPosition = nil
        if PathMapPinStatus then
            PathMapPinStatus.Text = "ROUND RESET • WAITING FOR NEXT PATH"
        end
        if PathMapStatus then PathMapStatus.Text = "WAITING FOR SAFE PATH" end
        if PathMapTarget then PathMapTarget.Text = "Target: none" end
    end)
end

--//==============================================================
--// CONNECTION HELPERS
--//==============================================================
local function disconnect(name)
    local connection = Connections[name]
    if connection then
        pcall(function()
            connection:Disconnect()
        end)
        Connections[name] = nil
    end
end

local function connect(name, signal, callback)
    disconnect(name)
    local ok, connection = pcall(function()
        return signal:Connect(callback)
    end)
    if ok then
        Connections[name] = connection
        return connection
    end
    return nil
end

local function disconnectAll()
    for name in pairs(Connections) do
        disconnect(name)
    end
end

--//==============================================================
--// SAFE UTILITY HELPERS
--//==============================================================
local function notify(title, text, duration)
    pcall(function()
        game:GetService("StarterGui"):SetCore("SendNotification", {
            Title = tostring(title),
            Text = tostring(text),
            Duration = duration or 3
        })
    end)
end

local function tween(instance, duration, properties, style, direction)
    if not instance or not instance.Parent then
        return nil
    end

    if not State.Animations then
        for property, value in pairs(properties) do
            pcall(function()
                instance[property] = value
            end)
        end
        return nil
    end

    local ok, result = pcall(function()
        return TweenService:Create(
            instance,
            TweenInfo.new(
                duration or 0.25,
                style or Enum.EasingStyle.Quad,
                direction or Enum.EasingDirection.Out
            ),
            properties
        )
    end)

    if ok and result then
        result:Play()
        return result
    end

    return nil
end

local function isAlive()
    return Character
        and Character.Parent
        and Humanoid
        and Humanoid.Parent
        and Humanoid.Health > 0
        and RootPart
        and RootPart.Parent
end

local function getOriginalNoclipCollision(object)
    -- Preserve the true/original value when multiple local noclip toggles overlap.
    local original = NoclipOriginalCollision[object]
    if original ~= nil then return original end
    original = TrollNoclipOriginalCollision[object]
    if original ~= nil then return original end
    return object.CanCollide
end

local function restoreTrollNoclipCollision()
    for object, original in pairs(TrollNoclipOriginalCollision) do
        if object and object.Parent
            and not State.Noclip and not State.NDSNoclip then
            pcall(function() object.CanCollide = original end)
        end
        TrollNoclipOriginalCollision[object] = nil
    end
end

local function refreshCharacter(char)
    restoreTrollNoclipCollision()
    for object, original in pairs(NoclipOriginalCollision or {}) do
        if object and object.Parent then
            pcall(function() object.CanCollide = original end)
        end
    end
    table.clear(NoclipOriginalCollision or {})

    Character = char
    Humanoid = nil
    RootPart = nil

    if not char then
        return
    end

    Humanoid = char:FindFirstChildOfClass("Humanoid")
    RootPart = char:FindFirstChild("HumanoidRootPart")

    if Humanoid and game.PlaceId == 142823291 then
        local trackedHumanoid = Humanoid
        connect("PathMapRoundDeath", trackedHumanoid.Died, function()
            schedulePathMapRoundReset("character died")
        end)
    end

    if not Humanoid then
        pcall(function()
            Humanoid = char:WaitForChild("Humanoid", 8)
        end)
    end

    if not RootPart then
        pcall(function()
            RootPart = char:WaitForChild("HumanoidRootPart", 8)
        end)
    end
end

refreshCharacter(LocalPlayer.Character)

connect("CharacterAdded", LocalPlayer.CharacterAdded, function(char)
    refreshCharacter(char)
    RoundCurrencyBaseline = nil
    RoundStarted = false
    LobbyTeleportStarted = false
    State.CoinCount = 0
    _WT.updateCoinLabel()

    task.delay(0.4, function()
        if State.RejoinAfterDeath and isAlive() then
            -- Rejoin-after-death is deliberately disabled after one attempt.
            State.RejoinAfterDeath = false
        end
    end)
end)

--//==============================================================
--// PREMIUM CHECK
--//==============================================================
local function isPremium()
    return CONFIG.PremiumUsers[string.lower(LocalPlayer.Name)] == true
end

local PREMIUM = isPremium()

-- Legacy flight was persisted by older builds. Never auto-enable a premium-only
-- flight state from an old settings file for a standard account.
if not PREMIUM then
    State.Fly = false
    State.PremiumFly = false
end

-- Persistent starter badges.
unlockBadge("1") -- Welcome to WindTurf
unlockBadge("13") -- First Load
unlockBadge("15") -- Galaxy Traveler

if PREMIUM then
    unlockBadge("20") -- Welcome to Premium
end

if (tonumber(State.Sessions) or 0) >= 5 then
    unlockBadge("18") -- Loyal Player
end

--//==============================================================
--// GUI ROOT
--//==============================================================
pcall(function()
    local parent = game:GetService("CoreGui")
    local old = parent:FindFirstChild("WindTurfMM2_Rebuilt")
    if old then
        old:Destroy()
    end
end)

local function getGuiParent()
    local parent = game:GetService("CoreGui")

    local ok, hui = pcall(function()
        if gethui then
            return gethui()
        end
        return nil
    end)

    if ok and hui then
        return hui
    end

    return parent
end

MainGui = Instance.new("ScreenGui")
MainGui.Name = "WindTurfMM2_Rebuilt"
MainGui.ResetOnSpawn = false
MainGui.IgnoreGuiInset = true
MainGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
MainGui.DisplayOrder = 999
MainGui.Parent = getGuiParent()

--//==============================================================
--// MAIN WINDOW / WINDTURF RED-GALAXY UI
--//==============================================================
Main = Instance.new("Frame")
Main.Name = "MainWindow"
Main.Size = UDim2.fromOffset(MENU_WIDTH, MENU_HEIGHT)
Main.Position = UDim2.new(0.5, -MENU_WIDTH / 2, 0.5, -MENU_HEIGHT / 2)
Main.BackgroundColor3 = Color3.fromRGB(4, 5, 10)
Main.BorderSizePixel = 0
Main.ClipsDescendants = true
Main.Visible = false
Main.ZIndex = 100
Main.Parent = MainGui

_WT.MainCorner = Instance.new("UICorner")
_WT.MainCorner.CornerRadius = UDim.new(0, 15)
_WT.MainCorner.Parent = Main

_WT.MainStroke = Instance.new("UIStroke")
_WT.MainStroke.Color = Color3.fromRGB(255, 28, 58)
_WT.MainStroke.Thickness = 1.5
_WT.MainStroke.Transparency = 0.05
_WT.MainStroke.Parent = Main

-- Subtle red/black galaxy field inside the menu.
_WT.GalaxyField = Instance.new("Frame")
_WT.GalaxyField.Name = "GalaxyField"
_WT.GalaxyField.Size = UDim2.new(1,-2,1,-2)
_WT.GalaxyField.Position = UDim2.fromOffset(1,1)
_WT.GalaxyField.ClipsDescendants = true
local galaxyCorner=Instance.new("UICorner"); galaxyCorner.CornerRadius=UDim.new(0,14); galaxyCorner.Parent=_WT.GalaxyField
_WT.GalaxyField.BackgroundColor3 = Color3.fromRGB(4, 5, 11)
_WT.GalaxyField.BorderSizePixel = 0
_WT.GalaxyField.ZIndex = 100
_WT.GalaxyField.Parent = Main

HolidayBackgroundImage = Instance.new("ImageLabel")
HolidayBackgroundImage.Name = "HolidayBackground"
HolidayBackgroundImage.Size = UDim2.new(1, 0, 1, 0)
HolidayBackgroundImage.Position = UDim2.fromOffset(0, 0)
HolidayBackgroundImage.BackgroundTransparency = 1
HolidayBackgroundImage.Image = ""
HolidayBackgroundImage.ImageTransparency = 0.12
HolidayBackgroundImage.ScaleType = Enum.ScaleType.Crop
HolidayBackgroundImage.Visible = false
HolidayBackgroundImage.ZIndex = 100
HolidayBackgroundImage.Parent = _WT.GalaxyField

HolidayBackgroundOverlay = Instance.new("Frame")
HolidayBackgroundOverlay.Name = "HolidayBackgroundOverlay"
HolidayBackgroundOverlay.Size = UDim2.new(1, 0, 1, 0)
HolidayBackgroundOverlay.BackgroundColor3 = Color3.fromRGB(3, 9, 6)
HolidayBackgroundOverlay.BackgroundTransparency = 0.48
HolidayBackgroundOverlay.BorderSizePixel = 0
HolidayBackgroundOverlay.Visible = false
HolidayBackgroundOverlay.ZIndex = 101
HolidayBackgroundOverlay.Parent = _WT.GalaxyField

_WT.GalaxyGradient = Instance.new("UIGradient")
_WT.GalaxyGradient.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(12, 4, 13)),
    ColorSequenceKeypoint.new(0.35, Color3.fromRGB(5, 5, 12)),
    ColorSequenceKeypoint.new(0.72, Color3.fromRGB(14, 3, 9)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(3, 4, 9)),
})
_WT.GalaxyGradient.Rotation = 12
_WT.GalaxyGradient.Parent = _WT.GalaxyField

for i = 1, 42 do
    local star = Instance.new("Frame")
    star.Name = "Star" .. i
    local size = (i % 7 == 0) and 2 or 1
    star.Size = UDim2.fromOffset(size, size)
    star.Position = UDim2.new((i * 37 % 97) / 100, 0, (i * 61 % 91) / 100, 0)
    star.BackgroundColor3 = (i % 5 == 0)
        and Color3.fromRGB(255, 90, 115)
        or Color3.fromRGB(150, 165, 205)
    star.BackgroundTransparency = (i % 4 == 0) and 0.2 or 0.55
    star.BorderSizePixel = 0
    star.ZIndex = 101
    star.Parent = _WT.GalaxyField
end

local Header = Instance.new("Frame")
Header.Name = "Header"
Header.Size = UDim2.new(1, 0, 0, 54)
Header.ClipsDescendants=true
local headerCorner=Instance.new("UICorner"); headerCorner.CornerRadius=UDim.new(0,14); headerCorner.Parent=Header
Header.BackgroundColor3 = Color3.fromRGB(8, 5, 11)
Header.BackgroundTransparency = 0.03
Header.BorderSizePixel = 0
Header.ZIndex = 110
Header.Parent = Main

_WT.HeaderGradient = Instance.new("UIGradient")
_WT.HeaderGradient.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(18, 3, 9)),
    ColorSequenceKeypoint.new(0.48, Color3.fromRGB(5, 4, 10)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(23, 3, 11)),
})
_WT.HeaderGradient.Rotation = 0
_WT.HeaderGradient.Parent = Header

_WT.HeaderLine = Instance.new("Frame")
_WT.HeaderLine.Size = UDim2.new(1, 0, 0, 1)
_WT.HeaderLine.Position = UDim2.new(0, 0, 1, -1)
_WT.HeaderLine.BackgroundColor3 = Color3.fromRGB(255, 24, 53)
_WT.HeaderLine.BorderSizePixel = 0
_WT.HeaderLine.ZIndex = 111
_WT.HeaderLine.Parent = Header

local Title = Instance.new("TextLabel")
Title.Size = UDim2.fromOffset(185, 27)
Title.Position = UDim2.fromOffset(13, 3)
Title.BackgroundTransparency = 1
Title.Text = "WINDTURF"
Title.TextColor3 = Color3.fromRGB(255, 35, 61)
Title.Font = Enum.Font.GothamBlack
Title.TextSize = IsMobile and 22 or 26
Title.TextXAlignment = Enum.TextXAlignment.Left
Title.ZIndex = 112
Title.Parent = Header

_WT.UniversalLabel = Instance.new("TextLabel")
_WT.UniversalLabel.Size = UDim2.fromOffset(150, 15)
_WT.UniversalLabel.Position = UDim2.fromOffset(38, 29)
_WT.UniversalLabel.BackgroundTransparency = 1
_WT.UniversalLabel.Text = "U N I V E R S A L"
_WT.UniversalLabel.TextColor3 = Color3.fromRGB(235, 235, 242)
_WT.UniversalLabel.Font = Enum.Font.GothamBold
_WT.UniversalLabel.TextSize = 8
_WT.UniversalLabel.TextXAlignment = Enum.TextXAlignment.Left
_WT.UniversalLabel.ZIndex = 112
_WT.UniversalLabel.Parent = Header

_WT.CreatorLabel = Instance.new("TextLabel")
_WT.CreatorLabel.Size = UDim2.fromOffset(140, 20)
_WT.CreatorLabel.Position = UDim2.new(0.5, -70, 0, 16)
_WT.CreatorLabel.BackgroundTransparency = 1
_WT.CreatorLabel.Text = "Made by WindTurf"
_WT.CreatorLabel.TextColor3 = Color3.fromRGB(190, 195, 215)
_WT.CreatorLabel.Font = Enum.Font.GothamSemibold
_WT.CreatorLabel.TextSize = 9
_WT.CreatorLabel.TextXAlignment = Enum.TextXAlignment.Center
_WT.CreatorLabel.ZIndex = 112
_WT.CreatorLabel.Parent = Header

_WT.MinimizeButton = Instance.new("TextButton")
_WT.MinimizeButton.Name = "Minimize"
_WT.MinimizeButton.Size = UDim2.fromOffset(30, 30)
_WT.MinimizeButton.Position = UDim2.new(1, -72, 0, 12)
_WT.MinimizeButton.BackgroundTransparency = 1
_WT.MinimizeButton.Text = "—"
_WT.MinimizeButton.TextColor3 = Color3.fromRGB(255, 38, 62)
_WT.MinimizeButton.Font = Enum.Font.GothamBold
_WT.MinimizeButton.TextSize = 23
_WT.MinimizeButton.AutoButtonColor = false
_WT.MinimizeButton.ZIndex = 113
_WT.MinimizeButton.Parent = Header

local CloseButton = Instance.new("TextButton")
CloseButton.Name = "Close"
CloseButton.Size = UDim2.fromOffset(32, 32)
CloseButton.Position = UDim2.new(1, -38, 0, 11)
CloseButton.BackgroundColor3 = Color3.fromRGB(17, 5, 11)
CloseButton.BorderSizePixel = 0
CloseButton.Text = "×"
CloseButton.TextColor3 = Color3.fromRGB(255, 40, 63)
CloseButton.Font = Enum.Font.GothamBold
CloseButton.TextSize = 24
CloseButton.AutoButtonColor = false
CloseButton.ZIndex = 113
CloseButton.Parent = Header

_WT.CloseCorner = Instance.new("UICorner")
_WT.CloseCorner.CornerRadius = UDim.new(0, 8)
_WT.CloseCorner.Parent = CloseButton
_WT.CloseStroke = Instance.new("UIStroke")
_WT.CloseStroke.Color = Color3.fromRGB(255, 25, 55)
_WT.CloseStroke.Transparency = 0.2
_WT.CloseStroke.Parent = CloseButton

local StatusStrip = Instance.new("Frame")
StatusStrip.Name = "StatusStrip"
StatusStrip.Size = UDim2.new(1, -108, 0, 22)
StatusStrip.Position = UDim2.fromOffset(99, 59)
StatusStrip.BackgroundColor3 = Color3.fromRGB(7, 8, 15)
StatusStrip.BorderSizePixel = 0
StatusStrip.ZIndex = 108
StatusStrip.Parent = Main
_WT.StatusCorner = Instance.new("UICorner")
_WT.StatusCorner.CornerRadius = UDim.new(0, 7)
_WT.StatusCorner.Parent = StatusStrip
_WT.StatusStroke = Instance.new("UIStroke")
_WT.StatusStroke.Color = Color3.fromRGB(75, 22, 37)
_WT.StatusStroke.Transparency = 0.2
_WT.StatusStroke.Parent = StatusStrip

StatusLabel = Instance.new("TextLabel")
StatusLabel.Size = UDim2.new(1, -85, 1, 0)
StatusLabel.Position = UDim2.fromOffset(8, 0)
StatusLabel.BackgroundTransparency = 1
StatusLabel.Text = "READY • scanning role..."
StatusLabel.TextColor3 = Color3.fromRGB(185, 192, 215)
StatusLabel.Font = Enum.Font.GothamSemibold
StatusLabel.TextSize = 7
StatusLabel.TextXAlignment = Enum.TextXAlignment.Left
StatusLabel.ZIndex = 109
StatusLabel.Parent = StatusStrip

CoinLabel = Instance.new("TextLabel")
CoinLabel.Size = UDim2.fromOffset(72, 22)
CoinLabel.Position = UDim2.new(1, -78, 0, 0)
CoinLabel.BackgroundTransparency = 1
CoinLabel.Text = "COIN ESP OFF"
CoinLabel.TextColor3 = Color3.fromRGB(255, 48, 74)
CoinLabel.Font = Enum.Font.GothamBold
CoinLabel.TextSize = 7
CoinLabel.TextXAlignment = Enum.TextXAlignment.Right
CoinLabel.ZIndex = 109
CoinLabel.Parent = StatusStrip

-- Sidebar: same compact width/overall menu size, but styled like the reference.
Sidebar = Instance.new("ScrollingFrame")
Sidebar.Name = "Sidebar"
Sidebar.Size = UDim2.new(0, 82, 1, -72)
Sidebar.Position = UDim2.fromOffset(9, 62)
Sidebar.BackgroundColor3 = Color3.fromRGB(5, 7, 13)
Sidebar.BackgroundTransparency = 0.08
Sidebar.BorderSizePixel = 0
Sidebar.ScrollBarThickness = 2
Sidebar.ScrollBarImageColor3 = Color3.fromRGB(255, 35, 60)
Sidebar.ScrollingDirection = Enum.ScrollingDirection.Y
Sidebar.AutomaticCanvasSize = Enum.AutomaticSize.Y
Sidebar.CanvasSize = UDim2.new()
Sidebar.ZIndex = 107
Sidebar.Parent = Main
_WT.SidebarCorner = Instance.new("UICorner")
_WT.SidebarCorner.CornerRadius = UDim.new(0, 11)
_WT.SidebarCorner.Parent = Sidebar
_WT.SidebarStroke = Instance.new("UIStroke")
_WT.SidebarStroke.Color = Color3.fromRGB(58, 19, 31)
_WT.SidebarStroke.Transparency = 0.25
_WT.SidebarStroke.Parent = Sidebar
_WT.SidebarLayout = Instance.new("UIListLayout")
_WT.SidebarLayout.Padding = UDim.new(0, 4)
_WT.SidebarLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
_WT.SidebarLayout.SortOrder = Enum.SortOrder.LayoutOrder
_WT.SidebarLayout.Parent = Sidebar
_WT.SidebarPadding = Instance.new("UIPadding")
_WT.SidebarPadding.PaddingTop = UDim.new(0, 5)
_WT.SidebarPadding.PaddingLeft = UDim.new(0, 4)
_WT.SidebarPadding.PaddingRight = UDim.new(0, 4)
_WT.SidebarPadding.PaddingBottom = UDim.new(0, 5)
_WT.SidebarPadding.Parent = Sidebar

_WT.SidebarBrand = Instance.new("TextLabel")
_WT.SidebarBrand.Size = UDim2.new(1, -8, 0, 17)
_WT.SidebarBrand.BackgroundTransparency = 1
_WT.SidebarBrand.Text = "W  /  v10.20"
_WT.SidebarBrand.TextColor3 = Color3.fromRGB(255, 55, 78)
_WT.SidebarBrand.Font = Enum.Font.GothamBlack
_WT.SidebarBrand.TextSize = 8
_WT.SidebarBrand.LayoutOrder = -1
_WT.SidebarBrand.ZIndex = 108
_WT.SidebarBrand.Parent = Sidebar

Pages = {}
local TabButtons = {}

local TabInfo = {
    {"Combat", "⌂", "HOME"},
    {"Universal", "◈", "UNIVERSAL"},
    {"Map", "⌖", "MAP / TELEPORT"},
    {"Hunter", "●", "PLAYER"},
    {"Launch", "➤", "MOVEMENT"},
    {"Coins", "◉", "COIN ESP"},
    {"Autofarm", "◈", "AUTOFARM"},
    {"Visuals", "◉", "VISUALS"},
    {"Troll", "☠", "TROLL"},
    {"Emotes", "☺", "EMOTES"},
    {"GameTools", "♣", "GAME TOOLS"},
    {"PrisonLife", "♜", "PRISON LIFE"},
    {"NaturalDisasterSurvival", "☂", "NATURAL DISASTER"},
    {"MiniGames", "♙", "MINI GAMES"},
    {"Spawner", "▣", "SPAWNER"},
    {"Customization", "✦", "CUSTOMIZE"},
    {"Crosshairs", "+", "CROSSHAIR"},
    {"DetectionHistory", "≋", "HISTORY"},
    {"Badges", "★", "BADGES"},
    {"Settings", "⚙", "SETTINGS"},
    {"Misc", "☷", "MISC"},
    {"Premium", "★", "PREMIUM"},
    {"Notes", "▤", "NOTES"},
    {"Suggestions", "✎", "SUGGESTIONS"},
}

local PageArea = Instance.new("Frame")
PageArea.Name = "PageArea"
PageArea.Size = UDim2.new(1, -101, 1, -91)
PageArea.Position = UDim2.fromOffset(95, 86)
PageArea.BackgroundTransparency = 1
PageArea.ZIndex = 106
PageArea.Parent = Main

local function createPage(name)
    local page = Instance.new("ScrollingFrame")
    page.Name = name
    page.Size = UDim2.fromScale(1, 1)
    page.BackgroundTransparency = 1
    page.BorderSizePixel = 0
    page.ScrollBarThickness = 4
page.Active = true
page.ScrollingEnabled = true
    page.ScrollBarImageColor3 = Color3.fromRGB(255, 34, 60)
    page.AutomaticCanvasSize = Enum.AutomaticSize.Y
    page.CanvasSize = UDim2.new()
    page.Visible = false
    page.ZIndex = 106
    page.Parent = PageArea

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 6)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = page

    local padding = Instance.new("UIPadding")
    padding.PaddingTop = UDim.new(0, 1)
    padding.PaddingBottom = UDim.new(0, 8)
    padding.PaddingRight = UDim.new(0, 4)
    padding.Parent = page

    Pages[name] = page
    return page
end

for _, info in ipairs(TabInfo) do
    createPage(info[1])
end

local function section(page, text)
    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, -5, 0, 24)
    label.BackgroundColor3 = Color3.fromRGB(9, 8, 15)
    label.BackgroundTransparency = 0.12
    label.Text = "  " .. string.upper(text)
    label.TextColor3 = Color3.fromRGB(255, 60, 82)
    label.Font = Enum.Font.GothamBlack
    label.TextSize = 8
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.BorderSizePixel = 0
    label.Parent = page
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 7)
    c.Parent = label
    local st = Instance.new("UIStroke")
    st.Color = Color3.fromRGB(83, 21, 37)
    st.Transparency = 0.35
    st.Parent = label
    return label
end

local ToggleRefreshers = {}

local function toggle(page, name, description, stateKey, callback, premiumOnly)
    local holder = Instance.new("TextButton")
    holder.Size = UDim2.new(1, -5, 0, 45)
    holder.BackgroundColor3 = Color3.fromRGB(8, 10, 17)
    holder.BackgroundTransparency = 0.03
    holder.BorderSizePixel = 0
    holder.Text = ""
    holder.AutoButtonColor = false
    holder.Parent = page

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 8)
    corner.Parent = holder
    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(49, 22, 34)
    stroke.Transparency = 0.15
    stroke.Parent = holder

    local accent = Instance.new("Frame")
    accent.Size = UDim2.fromOffset(3, 25)
    accent.Position = UDim2.fromOffset(6, 10)
    accent.BackgroundColor3 = Color3.fromRGB(255, 35, 60)
    accent.BorderSizePixel = 0
    accent.Parent = holder
    local ac = Instance.new("UICorner")
    ac.CornerRadius = UDim.new(1, 0)
    ac.Parent = accent

    local nameLabel = Instance.new("TextLabel")
    nameLabel.Size = UDim2.new(1, -67, 0, 18)
    nameLabel.Position = UDim2.fromOffset(15, 5)
    nameLabel.BackgroundTransparency = 1
    nameLabel.Text = name
    nameLabel.TextColor3 = Color3.fromRGB(235, 238, 248)
    nameLabel.Font = Enum.Font.GothamSemibold
    nameLabel.TextSize = 9
    nameLabel.TextXAlignment = Enum.TextXAlignment.Left
    nameLabel.Parent = holder

    local descLabel = Instance.new("TextLabel")
    descLabel.Size = UDim2.new(1, -67, 0, 16)
    descLabel.Position = UDim2.fromOffset(15, 23)
    descLabel.BackgroundTransparency = 1
    descLabel.Text = description
    descLabel.TextColor3 = Color3.fromRGB(128, 137, 162)
    descLabel.Font = Enum.Font.Gotham
    descLabel.TextSize = 6.5
    descLabel.TextXAlignment = Enum.TextXAlignment.Left
    descLabel.TextWrapped = true
    descLabel.Parent = holder

    local switch = Instance.new("Frame")
    switch.Size = UDim2.fromOffset(34, 19)
    switch.Position = UDim2.new(1, -44, 0.5, -9)
    switch.BackgroundColor3 = Color3.fromRGB(24, 29, 43)
    switch.BorderSizePixel = 0
    switch.Parent = holder
    local switchCorner = Instance.new("UICorner")
    switchCorner.CornerRadius = UDim.new(1, 0)
    switchCorner.Parent = switch
    local switchStroke = Instance.new("UIStroke")
    switchStroke.Color = Color3.fromRGB(67, 75, 96)
    switchStroke.Transparency = 0.25
    switchStroke.Parent = switch

    local knob = Instance.new("Frame")
    knob.Size = UDim2.fromOffset(13, 13)
    knob.Position = UDim2.fromOffset(3, 3)
    knob.BackgroundColor3 = Color3.fromRGB(155, 170, 198)
    knob.BorderSizePixel = 0
    knob.Parent = switch
    local knobCorner = Instance.new("UICorner")
    knobCorner.CornerRadius = UDim.new(1, 0)
    knobCorner.Parent = knob

    local function refresh()
        local enabled = State[stateKey] == true
        if premiumOnly and not PREMIUM then
            switch.BackgroundColor3 = Color3.fromRGB(43, 19, 48)
            knob.BackgroundColor3 = Color3.fromRGB(175, 90, 190)
            knob.Position = UDim2.fromOffset(3, 3)
            descLabel.Text = "★ Premium feature"
            descLabel.TextColor3 = Color3.fromRGB(214, 120, 225)
            return
        end
        switch.BackgroundColor3 = enabled and Color3.fromRGB(215, 23, 48) or Color3.fromRGB(24, 29, 43)
        knob.BackgroundColor3 = enabled and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(155, 170, 198)
        tween(knob, 0.12, {Position = enabled and UDim2.fromOffset(18, 3) or UDim2.fromOffset(3, 3)})
    end

    ToggleRefreshers[page.Name .. "_" .. stateKey .. "_" .. name] = refresh

    connect("Toggle_" .. page.Name .. "_" .. stateKey .. "_" .. name, holder.MouseButton1Click, function()
        if premiumOnly and not PREMIUM then
            notify("Premium", "Premium access required.", 3)
            return
        end
        State[stateKey] = not State[stateKey]
        if callback then pcall(callback, State[stateKey]) end
        for _, refreshToggle in pairs(ToggleRefreshers) do pcall(refreshToggle) end
        pcall(savePersistentData)
        refresh()
    end)
    refresh()
    return holder
end

local function slider(page, name, description, stateKey, minValue, maxValue, stepValue, callback)
    local holder = Instance.new("Frame")
    holder.Size = UDim2.new(1, -5, 0, 57)
    holder.BackgroundColor3 = Color3.fromRGB(8, 10, 17)
    holder.BorderSizePixel = 0
    holder.Parent = page
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 8)
    corner.Parent = holder
    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(49, 22, 34)
    stroke.Transparency = 0.15
    stroke.Parent = holder

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -70, 0, 17)
    title.Position = UDim2.fromOffset(12, 4)
    title.BackgroundTransparency = 1
    title.Text = name
    title.TextColor3 = Color3.fromRGB(238, 240, 250)
    title.Font = Enum.Font.GothamSemibold
    title.TextSize = 8.5
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Parent = holder

    local valueLabel = Instance.new("TextLabel")
    valueLabel.Size = UDim2.fromOffset(55, 17)
    valueLabel.Position = UDim2.new(1, -65, 0, 4)
    valueLabel.BackgroundTransparency = 1
    valueLabel.TextColor3 = Color3.fromRGB(255, 48, 72)
    valueLabel.Font = Enum.Font.GothamBold
    valueLabel.TextSize = 8
    valueLabel.TextXAlignment = Enum.TextXAlignment.Right
    valueLabel.Parent = holder

    local desc = Instance.new("TextLabel")
    desc.Size = UDim2.new(1, -20, 0, 12)
    desc.Position = UDim2.fromOffset(12, 20)
    desc.BackgroundTransparency = 1
    desc.Text = description
    desc.TextColor3 = Color3.fromRGB(125, 135, 160)
    desc.Font = Enum.Font.Gotham
    desc.TextSize = 6
    desc.TextXAlignment = Enum.TextXAlignment.Left
    desc.Parent = holder

    local minLabel = Instance.new("TextLabel")
    minLabel.Size = UDim2.fromOffset(22, 12)
    minLabel.Position = UDim2.fromOffset(12, 42)
    minLabel.BackgroundTransparency = 1
    minLabel.Text = tostring(minValue)
    minLabel.TextColor3 = Color3.fromRGB(180, 188, 208)
    minLabel.Font = Enum.Font.Gotham
    minLabel.TextSize = 6
    minLabel.TextXAlignment = Enum.TextXAlignment.Left
    minLabel.Parent = holder

    local maxLabel = minLabel:Clone()
    maxLabel.Position = UDim2.new(1, -34, 0, 42)
    maxLabel.Text = tostring(maxValue)
    maxLabel.TextXAlignment = Enum.TextXAlignment.Right
    maxLabel.Parent = holder

    local bar = Instance.new("TextButton")
    bar.Size = UDim2.new(1, -62, 0, 6)
    bar.Position = UDim2.fromOffset(34, 45)
    bar.BackgroundColor3 = Color3.fromRGB(30, 34, 50)
    bar.BorderSizePixel = 0
    bar.Text = ""
    bar.AutoButtonColor = false
    bar.Parent = holder
    local barCorner = Instance.new("UICorner")
    barCorner.CornerRadius = UDim.new(1, 0)
    barCorner.Parent = bar

    local fill = Instance.new("Frame")
    fill.BackgroundColor3 = Color3.fromRGB(255, 30, 57)
    fill.BorderSizePixel = 0
    fill.Parent = bar
    local fillCorner = Instance.new("UICorner")
    fillCorner.CornerRadius = UDim.new(1, 0)
    fillCorner.Parent = fill

    local knob = Instance.new("Frame")
    knob.Size = UDim2.fromOffset(11, 11)
    knob.AnchorPoint = Vector2.new(0.5, 0.5)
    knob.Position = UDim2.new(0, 0, 0.5, 0)
    knob.BackgroundColor3 = Color3.fromRGB(255, 48, 74)
    knob.BorderSizePixel = 0
    knob.Parent = bar
    local knobCorner = Instance.new("UICorner")
    knobCorner.CornerRadius = UDim.new(1, 0)
    knobCorner.Parent = knob

    local dragging = false
    local function setValue(value, fire)
        value = math.clamp(tonumber(value) or minValue, minValue, maxValue)
        local step = stepValue or 1
        value = math.floor((value - minValue) / step + 0.5) * step + minValue
        value = math.clamp(value, minValue, maxValue)
        State[stateKey] = value
        local ratio = (value - minValue) / math.max(maxValue - minValue, 1)
        fill.Size = UDim2.new(ratio, 0, 1, 0)
        knob.Position = UDim2.new(ratio, 0, 0.5, 0)
        valueLabel.Text = tostring(math.floor(value))
        if fire and callback then pcall(callback, value) end
    end
    local function fromInput(input)
        local x = input.Position.X
        local left = bar.AbsolutePosition.X
        local width = math.max(bar.AbsoluteSize.X, 1)
        setValue(minValue + (maxValue - minValue) * math.clamp((x - left) / width, 0, 1), true)
        pcall(savePersistentData)
    end
    bar.MouseButton1Down:Connect(function() dragging = true end)
    connect("SliderInputEnded_" .. page.Name .. stateKey, UserInputService.InputEnded, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then dragging = false end
    end)
    connect("SliderInputChanged_" .. page.Name .. stateKey, UserInputService.InputChanged, function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then fromInput(input) end
    end)
    connect("SliderTouch_" .. page.Name .. stateKey, bar.TouchTap, function(touchPositions)
        local pos = touchPositions and touchPositions[1]
        if pos then fromInput({Position = pos}) end
    end)
    setValue(State[stateKey], false)
    return holder
end

local function button(page, name, description, callback, premiumOnly)
    local holder = Instance.new("TextButton")
    holder.Size = UDim2.new(1, -5, 0, 40)
    holder.BackgroundColor3 = Color3.fromRGB(8, 10, 17)
    holder.BorderSizePixel = 0
    holder.Text = ""
    holder.AutoButtonColor = false
    holder.Parent = page
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 8)
    corner.Parent = holder
    local stroke = Instance.new("UIStroke")
    stroke.Color = premiumOnly and Color3.fromRGB(130, 36, 135) or Color3.fromRGB(49, 22, 34)
    stroke.Transparency = 0.15
    stroke.Parent = holder
    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -20, 0, 16)
    title.Position = UDim2.fromOffset(10, 3)
    title.BackgroundTransparency = 1
    title.Text = name
    title.TextColor3 = Color3.fromRGB(235, 238, 248)
    title.Font = Enum.Font.GothamSemibold
    title.TextSize = 8.5
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Parent = holder
    local desc = Instance.new("TextLabel")
    desc.Size = UDim2.new(1, -20, 0, 14)
    desc.Position = UDim2.fromOffset(10, 21)
    desc.BackgroundTransparency = 1
    desc.Text = description
    desc.TextColor3 = Color3.fromRGB(125, 135, 160)
    desc.Font = Enum.Font.Gotham
    desc.TextSize = 6
    desc.TextXAlignment = Enum.TextXAlignment.Left
    desc.Parent = holder
    holder.MouseButton1Click:Connect(function()
        if premiumOnly and not PREMIUM then notify("Premium", "Premium access required.", 3); return end
        if callback then pcall(callback) end
    end)
    return holder
end

--//==============================================================
--// COMBAT PAGE
--//==============================================================
--//==============================================================
do
    local page = Pages.Combat

    section(page, "COMBAT / MOVEMENT")

    toggle(
        page,
        "Anti-Fling",
        "Stabilize your character if extreme physics velocity is detected.",
        "AntiFling"
    )

    toggle(
        page,
        "Noclip",
        "Disable character collisions while the toggle is enabled.",
        "Noclip"
    )

    toggle(
        page,
        "Sheriff Auto-Shoot",
        "Aim toward the detected murderer and activate the equipped gun.",
        "SheriffAutoShoot",
        nil,
        true
    )

    toggle(
        page,
        "Murderer Kill All",
        "Move toward living players and activate the equipped knife.",
        "MurdererKillAll",
        nil,
        true
    )

    button(
        page,
        "Emergency Stop",
        "Immediately stop combat, coin tracking and automated targeting.",
        function()
            State.Fly = false
            State.BasicFly = false
            State.PremiumFly = false
            State.PLFly = false
            State.Noclip = false
            State.NDSNoclip = false
            State.NDSLowGravity = false
            State.PLSpin = false
            State.NDSSpin = false
            State.SheriffAutoShoot = false
            State.MurdererKillAll = false
            State.AutoFarm = false
            State.AutoCollect = false
            notify("WindTurf", "Emergency stop activated.", 3)
        end
    )

    button(
        page,
        "Recenter Character",
        "Stop automated movement and return control to the player.",
        function()
            if Humanoid then
                Humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
            end
            notify("Movement", "Character control restored.", 2)
        end
    )
end

--//==============================================================
--//==============================================================
--//==============================================================
--// LAUNCH PAGE • SELF-LAUNCH + MOVEMENT
--//==============================================================
do
    local page = Pages.Launch
    section(page, "LAUNCH / MOVEMENT")

    local note = Instance.new("TextLabel")
    note.Size = UDim2.new(1, -5, 0, 43)
    note.BackgroundColor3 = Color3.fromRGB(8, 13, 27)
    note.BorderSizePixel = 0
    note.Text = "Movement tools for your own avatar. Roll follows your movement; Rapid Bounce repeatedly jumps. Self Launch sends your avatar in the camera direction."
    note.TextColor3 = Color3.fromRGB(165, 180, 210)
    note.Font = Enum.Font.Gotham
    note.TextSize = 7
    note.TextWrapped = true
    note.Parent = page
    local noteCorner = Instance.new("UICorner")
    noteCorner.CornerRadius = UDim.new(0, 8)
    noteCorner.Parent = note

    toggle(
        page,
        "Roll",
        "Tumble your own avatar as you move. Turn off to restore normal movement.",
        "Roll",
        function(enabled)
            if not enabled then
                if RootPart then pcall(function() RootPart.AssemblyAngularVelocity = Vector3.zero end) end
                if Humanoid and _WT.RollOriginalAutoRotate ~= nil then
                    pcall(function() Humanoid.AutoRotate = _WT.RollOriginalAutoRotate end)
                end
                _WT.RollOriginalAutoRotate = nil
                _WT.RollAngularActive = false
            end
        end
    )
    slider(page, "Roll Speed", "Lower speed keeps the whole avatar rolling smoothly instead of spinning wildly.", "RollSpeed", 2, 8, 1)

    toggle(
        page,
        "Rapid Bounce",
        "Launch high into the air, land naturally, then launch again.",
        "RapidBounce",
        function(enabled)
            _WT.NextBounceAt = enabled and 0 or nil
            _WT.BounceAirborne = false
        end
    )
    slider(page, "Landing Delay", "Seconds to wait after landing before the next launch.", "BounceRate", 1, 5, 1)
    slider(page, "Bounce Height", "Higher values launch you much farther into the air.", "BouncePower", 90, 165, 5)

    section(page, "SELF-LAUNCH")
    slider(page, "Normal Avatar Strength", "Launch speed for a standard-sized avatar.", "LaunchNormalStrength", 40, 100, 5)
    slider(page, "Mini Avatar Strength", "Separate launch speed for a small avatar.", "LaunchMiniStrength", 80, 150, 5)

    button(page, "Fling / Self Launch", "Launch only your own character in the direction your camera is facing.", function()
        if not isAlive() then
            notify("Self Launch", "Your character is not ready.", 3)
            return
        end
        if RootPart.Anchored then
            notify("Self Launch", "Your character is anchored; launch cancelled.", 3)
            return
        end

        local camera = workspace.CurrentCamera
        local direction = camera and camera.CFrame.LookVector or RootPart.CFrame.LookVector
        if direction.Magnitude < 0.001 then
            notify("Self Launch", "Could not read the camera direction.", 3)
            return
        end
        direction = direction.Unit

        local miniAvatar = false
        local sizeOk, extents = pcall(function()
            return Character:GetExtentsSize()
        end)
        if sizeOk and extents and extents.Y <= 3.5 then
            miniAvatar = true
        end

        local strength = miniAvatar
            and math.clamp(tonumber(State.LaunchMiniStrength) or 130, 80, 150)
            or math.clamp(tonumber(State.LaunchNormalStrength) or 65, 40, 100)

        local currentVelocity = RootPart.AssemblyLinearVelocity
        local launchVelocity = direction * strength + Vector3.new(0, 8, 0)
        local combinedVelocity = currentVelocity * 0.2 + launchVelocity
        if combinedVelocity.Magnitude > 150 then
            combinedVelocity = combinedVelocity.Unit * 150
        end

        RootPart.AssemblyLinearVelocity = combinedVelocity
        pcall(function()
            RootPart.AssemblyAngularVelocity = Vector3.new(0, 6.5, 0)
            Humanoid:ChangeState(Enum.HumanoidStateType.Freefall)
        end)

        local launchRoot = RootPart
        task.delay(0.35, function()
            if launchRoot and launchRoot.Parent and RootPart == launchRoot then
                pcall(function()
                    local angular = launchRoot.AssemblyAngularVelocity
                    if math.abs(angular.Y - 6.5) < 3 and angular.Magnitude < 12 then
                        launchRoot.AssemblyAngularVelocity = Vector3.zero
                    end
                end)
            end
        end)

        notify("Self Launch", (miniAvatar and "Mini" or "Normal") .. " self-launch fired.", 3)
    end)
end

--// MM2 COIN ESP PAGE (VISUAL ONLY)
--//==============================================================
do
    local page = Pages.Coins

    section(page, "MM2 COIN ESP")

    local info = Instance.new("TextLabel")
    info.Size = UDim2.new(1, -5, 0, 48)
    info.BackgroundColor3 = Color3.fromRGB(8, 13, 27)
    info.BackgroundTransparency = 0.04
    info.BorderSizePixel = 0
    info.Text = "Highlights detected MM2 coins around the map. This is visual tracking only: it does not move your character or collect coins."
    info.TextColor3 = Color3.fromRGB(165, 180, 210)
    info.Font = Enum.Font.Gotham
    info.TextSize = 8
    info.TextWrapped = true
    info.Parent = page
    local infoCorner = Instance.new("UICorner")
    infoCorner.CornerRadius = UDim.new(0, 9)
    infoCorner.Parent = info

    local CoinESPStatus = Instance.new("TextLabel")
    CoinESPStatus.Name = "CoinESPStatus"
    CoinESPStatus.Size = UDim2.new(1, -5, 0, 25)
    CoinESPStatus.BackgroundColor3 = Color3.fromRGB(8, 10, 17)
    CoinESPStatus.BorderSizePixel = 0
    CoinESPStatus.Text = "COINS FOUND: 0"
    CoinESPStatus.TextColor3 = CONFIG.AccentBright
    CoinESPStatus.Font = Enum.Font.GothamBold
    CoinESPStatus.TextSize = 9
    CoinESPStatus.Parent = page
    local statusCorner = Instance.new("UICorner")
    statusCorner.CornerRadius = UDim.new(0, 7)
    statusCorner.Parent = CoinESPStatus
    ENV.WindTurfCoinESPStatus = CoinESPStatus

    toggle(
        page,
        "Coin ESP",
        "Highlight all detected coin objects across the current map.",
        "CoinESP"
    )

    toggle(
        page,
        "Distance Labels",
        "Show each coin's distance from your character.",
        "CoinESPDistance"
    )

    slider(
        page,
        "Maximum ESP Distance",
        "0 = unlimited; otherwise only show coins within this many studs.",
        "CoinESPMaxDistance",
        0,
        2000,
        50
    )

    button(
        page,
        "Refresh Coin Scan",
        "Rescan the map now and refresh coin markers.",
        function()
            scanCoins()
            notify("Coin ESP", "Coin scan refreshed.", 2)
        end
    )

    button(
        page,
        "Clear Coin Markers",
        "Remove current markers without changing your ESP settings.",
        function()
            State.CoinESP = false
            notify("Coin ESP", "Coin markers cleared.", 2)
        end
    )
end

--// HUNTER PAGE
--//==============================================================
do
    local page = Pages.Hunter

    section(page, "HACKER HUNTER")

    toggle(
        page,
        "Hunter Enabled",
        "Enable the suspicious movement monitoring system.",
        "HunterEnabled"
    )

    toggle(
        page,
        "Suspicious Movement",
        "Flag unusually high character velocity.",
        "SuspiciousMovement"
    )

    toggle(
        page,
        "Hacker Alerts",
        "Notify when a player is locally flagged.",
        "HackerAlerts"
    )

    toggle(
        page,
        "Chat Monitor",
        "Detect repeated identical chat messages from one player.",
        "ChatMonitor"
    )

    toggle(
        page,
        "Auto Lock Suspicious",
        "Keep the latest suspicious player as the current target.",
        "AutoLockSuspicious",
        nil,
        true
    )

    button(
        page,
        "Clear Hunter Flags",
        "Clear the local suspicious-player list.",
        function()
            for player in pairs(_WT.SuspiciousPlayers or {}) do
                _WT.SuspiciousPlayers[player] = nil
            end
            _WT.CurrentSuspiciousTarget = nil
            notify("Hunter", "Local hunter flags cleared.", 2)
        end
    )
end

--//==============================================================
--// PREMIUM PAGE
--//==============================================================
do
    local page = Pages.Premium

    section(page, "★ PREMIUM CONTROL CENTER")

    button(
        page,
        PREMIUM and "Premium Verified" or "Premium Locked",
        PREMIUM
            and ("Account: " .. LocalPlayer.Name)
            or "Only WindTurf / lvliaqqt have local premium access.",
        function()
            notify(
                "Premium",
                PREMIUM
                    and "Premium access is active."
                    or "This account is not on the premium list.",
                3
            )
        end
    )

    toggle(
        page,
        "Premium Fly",
        "Enhanced camera-relative flight with dedicated vertical controls.",
        "PremiumFly",
        function(enabled) if enabled then State.BasicFly = false; State.Fly = false end end,
        true
    )

    toggle(
        page,
        "Premium Noclip",
        "Collision bypass for movement.",
        "Noclip",
        nil,
        true
    )

    toggle(
        page,
        "Sheriff Auto-Shoot",
        "Automatically aim and activate the sheriff weapon.",
        "SheriffAutoShoot",
        nil,
        true
    )

    toggle(
        page,
        "Murderer Kill All",
        "Automatically approach living targets and activate the knife.",
        "MurdererKillAll",
        nil,
        true
    )

    toggle(
        page,
        "Auto Lock Suspicious",
        "Lock onto a hunter-detected suspicious player.",
        "AutoLockSuspicious",
        nil,
        true
    )
end

--//==============================================================
--//==============================================================
--// BADGES PAGE
--// Roblox-inspired visual badge cards. These are local WindTurf badges,
--// not official Roblox platform badges.
--//==============================================================
do
    local page = Pages.Badges

    section(page, "WINDTURF BADGE COLLECTION")

    local badgeNames = {
        "Welcome to WindTurf",
        "Coin Collector",
        "40 Coin Run",
        "Pathfinder",
        "Map Explorer",
        "Quick Reflexes",
        "Sheriff Ready",
        "Murder Mystery",
        "Hunter",
        "Chat Watcher",
        "Safe Route",
        "Round Survivor",
        "First Load",
        "UI Explorer",
        "Galaxy Traveler",
        "Night Watch",
        "Precision",
        "Loyal Player",
        "WindTurf Veteran",
        "Welcome to Premium",
    }

    local badgeIcons = {
        "W",
        "C",
        "40",
        "P",
        "M",
        "Q",
        "S",
        "MM",
        "H",
        "CH",
        "R",
        "★",
        "1",
        "UI",
        "✦",
        "N",
        "◎",
        "L",
        "V",
        "★",
    }

    local badgeDescription = Instance.new("TextLabel")
    badgeDescription.Size = UDim2.new(1, -5, 0, 32)
    badgeDescription.BackgroundTransparency = 1
    badgeDescription.Text =
        "Roblox-inspired circular badge cards • saved locally between sessions."
    badgeDescription.TextColor3 = Color3.fromRGB(145, 158, 188)
    badgeDescription.Font = Enum.Font.Gotham
    badgeDescription.TextSize = 8
    badgeDescription.TextWrapped = true
    badgeDescription.TextXAlignment = Enum.TextXAlignment.Left
    badgeDescription.Parent = page

    local BadgeGrid = Instance.new("Frame")
    BadgeGrid.Name = "BadgeGrid"
    BadgeGrid.Size = UDim2.new(1, -5, 0, math.ceil(#badgeNames / 2) * 94)
    BadgeGrid.BackgroundTransparency = 1
    BadgeGrid.Parent = page

    local Grid = Instance.new("UIGridLayout")
    Grid.CellSize = UDim2.new(0.5, -5, 0, 84)
    Grid.CellPadding = UDim2.fromOffset(8, 8)
    Grid.SortOrder = Enum.SortOrder.LayoutOrder
    Grid.Parent = BadgeGrid

    local function makeBadge(index, badgeName)
        local card = Instance.new("Frame")
        card.Name = "Badge_" .. tostring(index)
        card.BackgroundColor3 = Color3.fromRGB(11, 16, 32)
        card.BorderSizePixel = 0
        card.LayoutOrder = index
        card.Parent = BadgeGrid

        local cardCorner = Instance.new("UICorner")
        cardCorner.CornerRadius = UDim.new(0, 12)
        cardCorner.Parent = card

        local cardStroke = Instance.new("UIStroke")
        cardStroke.Color = Color3.fromRGB(55, 72, 112)
        cardStroke.Transparency = 0.45
        cardStroke.Parent = card

        -- Circular badge icon, matching the general Roblox badge presentation.
        local icon = Instance.new("Frame")
        icon.Size = UDim2.fromOffset(54, 54)
        icon.Position = UDim2.fromOffset(7, 15)
        icon.BackgroundColor3 = Color3.fromRGB(28, 42, 75)
        icon.BorderSizePixel = 0
        icon.Parent = card

        local iconCorner = Instance.new("UICorner")
        iconCorner.CornerRadius = UDim.new(1, 0)
        iconCorner.Parent = icon

        local iconStroke = Instance.new("UIStroke")
        iconStroke.Color = CONFIG.AccentBright
        iconStroke.Thickness = 1.5
        iconStroke.Parent = icon

        local iconText = Instance.new("TextLabel")
        iconText.Size = UDim2.fromScale(1, 1)
        iconText.BackgroundTransparency = 1
        iconText.Text = badgeIcons[index] or "★"
        iconText.TextColor3 = Color3.fromRGB(235, 242, 255)
        iconText.Font = Enum.Font.GothamBold
        iconText.TextSize = (#(badgeIcons[index] or "") > 1) and 11 or 18
        iconText.Parent = icon

        local name = Instance.new("TextLabel")
        name.Size = UDim2.new(1, -72, 0, 31)
        name.Position = UDim2.fromOffset(68, 10)
        name.BackgroundTransparency = 1
        name.Text = badgeName
        name.TextColor3 = Color3.fromRGB(238, 243, 255)
        name.Font = Enum.Font.GothamBold
        name.TextSize = 9
        name.TextWrapped = true
        name.TextXAlignment = Enum.TextXAlignment.Left
        name.TextYAlignment = Enum.TextYAlignment.Center
        name.Parent = card

        local status = Instance.new("TextLabel")
        status.Size = UDim2.new(1, -72, 0, 22)
        status.Position = UDim2.fromOffset(68, 45)
        status.BackgroundTransparency = 1
        status.Font = Enum.Font.GothamSemibold
        status.TextSize = 8
        status.TextXAlignment = Enum.TextXAlignment.Left
        status.Parent = card

        BadgeRows[tostring(index)] = {
            Card = card,
            Icon = icon,
            IconStroke = iconStroke,
            IconText = iconText,
            Name = name,
            Status = status,
            Premium = index == 20,
        }

        return card
    end

    for index, badgeName in ipairs(badgeNames) do
        makeBadge(index, badgeName)
    end

    refreshBadgeRows = function()
        for index, row in pairs(BadgeRows) do
            local unlocked = BadgesUnlocked[tostring(index)] == true
            local premiumBadge = row.Premium

            if unlocked then
                row.Card.BackgroundColor3 = Color3.fromRGB(13, 23, 43)
                row.Icon.BackgroundColor3 = premiumBadge
                    and Color3.fromRGB(86, 46, 112)
                    or Color3.fromRGB(28, 55, 92)
                row.IconStroke.Color = premiumBadge
                    and Color3.fromRGB(220, 135, 255)
                    or CONFIG.AccentBright
                row.IconText.TextColor3 = Color3.fromRGB(255, 255, 255)
                row.Status.Text = "✓ UNLOCKED"
                row.Status.TextColor3 = premiumBadge
                    and Color3.fromRGB(220, 145, 255)
                    or CONFIG.Green
            else
                row.Card.BackgroundColor3 = Color3.fromRGB(9, 12, 23)
                row.Icon.BackgroundColor3 = Color3.fromRGB(35, 37, 44)
                row.IconStroke.Color = Color3.fromRGB(85, 88, 98)
                row.IconText.TextColor3 = Color3.fromRGB(105, 108, 118)
                row.Status.Text = "🔒 LOCKED"
                row.Status.TextColor3 = Color3.fromRGB(120, 125, 140)
            end
        end
    end

    refreshBadgeRows()

    button(
        page,
        "Save Profile Now",
        "Immediately save badges and settings to the local profile file.",
        function()
            if savePersistentData() then
                notify("WindTurf", "Badges and settings saved.", 3)
            else
                notify("WindTurf", "File saving is unavailable in this executor.", 3)
            end
        end
    )
end

--//==============================================================
--// VISUALS PAGE
--//==============================================================
do
    local page = Pages.Visuals

    section(page, "VISUALS / HUD")

    toggle(
        page,
        "Player ESP",
        "Highlight nearby players. Suspicious targets are highlighted differently.",
        "ESP"
    )

    toggle(
        page,
        "Distance",
        "Display approximate player distance in the HUD.",
        "Distance"
    )

    toggle(
        page,
        "FPS Counter",
        "Display client FPS in the lower status area.",
        "FPS"
    )

    toggle(
        page,
        "Ping Display",
        "Display estimated network latency when available.",
        "Ping"
    )
end

--//==============================================================
--// CROSSHAIRS PAGE
--// Visual overlay only. It stays centered on the screen and does not
--// change the game's camera or targeting logic.
--//==============================================================
do
    local page = Pages.Crosshairs

    section(page, "CROSSHAIR")

    local CrosshairLayer = Instance.new("Frame")
    CrosshairLayer.Name = "CrosshairLayer"
    CrosshairLayer.Size = UDim2.fromScale(1, 1)
    CrosshairLayer.BackgroundTransparency = 1
    CrosshairLayer.Visible = false
    CrosshairLayer.ZIndex = 900
    CrosshairLayer.Parent = MainGui

    local CrosshairHolder = Instance.new("Frame")
    CrosshairHolder.Name = "Crosshair"
    CrosshairHolder.Size = UDim2.fromOffset(80, 80)
    CrosshairHolder.Position = UDim2.fromScale(0.5, 0.5)
    CrosshairHolder.AnchorPoint = Vector2.new(0.5, 0.5)
    CrosshairHolder.BackgroundTransparency = 1
    CrosshairHolder.ZIndex = 901
    CrosshairHolder.Parent = CrosshairLayer

    local CrosshairDrawing = Instance.new("TextLabel")
    CrosshairDrawing.Size = UDim2.fromScale(1, 1)
    CrosshairDrawing.BackgroundTransparency = 1
    CrosshairDrawing.Text = "✚"
    CrosshairDrawing.TextScaled = false
    CrosshairDrawing.TextSize = 30
    CrosshairDrawing.Font = Enum.Font.GothamBold
    CrosshairDrawing.TextColor3 = Color3.fromRGB(0, 255, 255)
    CrosshairDrawing.TextStrokeTransparency = 0.25
    CrosshairDrawing.ZIndex = 902
    CrosshairDrawing.Parent = CrosshairHolder

    local crosshairColors = {
        Red = Color3.fromRGB(255, 70, 70),
        Blue = Color3.fromRGB(80, 150, 255),
        Yellow = Color3.fromRGB(255, 225, 70),
        Green = Color3.fromRGB(75, 230, 130),
        Magenta = Color3.fromRGB(255, 70, 220),
        Purple = Color3.fromRGB(175, 100, 255),
        Pink = Color3.fromRGB(255, 120, 190),
        Cyan = Color3.fromRGB(0, 255, 255),
        White = Color3.fromRGB(255, 255, 255),
    }

    local designs = {
        "✚",
        "✕",
        "⊙",
        "◇",
        "╋",
    }

    local function refreshCrosshair()
        CrosshairLayer.Visible = State.CrosshairEnabled
        CrosshairDrawing.Text = designs[math.clamp(State.CrosshairDesign, 1, #designs)]
        CrosshairDrawing.TextColor3 =
            crosshairColors[State.CrosshairColor] or crosshairColors.Cyan
        CrosshairDrawing.TextSize = math.clamp(State.CrosshairSize, 12, 60)
    end

    toggle(
        page,
        "Show Crosshair",
        "Display the crosshair in the exact center of the screen.",
        "CrosshairEnabled",
        refreshCrosshair
    )

    toggle(
        page,
        "Spin Crosshair",
        "Continuously rotate the crosshair while it is visible.",
        "CrosshairSpin",
        refreshCrosshair
    )

    button(page, "Change Color", "Cycle red, blue, yellow, green, magenta, purple, pink, cyan and white.",
        function()
            local order = {"Red","Blue","Yellow","Green","Magenta","Purple","Pink","Cyan","White"}
            local current = 1
            for i, name in ipairs(order) do
                if name == State.CrosshairColor then
                    current = i
                    break
                end
            end
            State.CrosshairColor = order[(current % #order) + 1]
            refreshCrosshair()
            notify("Crosshair", "Color: " .. State.CrosshairColor, 2)
        end
    )

    button(page, "Change Design", "Cycle 5 different crosshair designs.",
        function()
            State.CrosshairDesign = (State.CrosshairDesign % #designs) + 1
            refreshCrosshair()
            notify("Crosshair", "Design " .. tostring(State.CrosshairDesign), 2)
        end
    )

    button(page, "Change Size", "Cycle through compact, medium and large sizes.",
        function()
            local sizes = {16, 22, 30, 40, 50}
            local current = 1
            for i, size in ipairs(sizes) do
                if size == State.CrosshairSize then
                    current = i
                    break
                end
            end
            State.CrosshairSize = sizes[(current % #sizes) + 1]
            refreshCrosshair()
            notify("Crosshair", "Size: " .. tostring(State.CrosshairSize), 2)
        end
    )

    connect("CrosshairSpin", RunService.RenderStepped, function(dt)
        if State.CrosshairEnabled and State.CrosshairSpin and CrosshairHolder.Visible ~= false then
            CrosshairHolder.Rotation = (CrosshairHolder.Rotation + dt * 180) % 360
        end
    end)

    refreshCrosshair()
end

--//==============================================================
--// SETTINGS PAGE
--//==============================================================
do
    local page = Pages.Settings

    section(page, "CONTROL CENTER  /  PREFERENCES")

    local settingsIntro = Instance.new("Frame")
    settingsIntro.Name = "SettingsOverview"
    settingsIntro.Size = UDim2.new(1, -5, 0, 58)
    settingsIntro.BackgroundColor3 = Color3.fromRGB(13, 18, 31)
    settingsIntro.BorderSizePixel = 0
    settingsIntro.Parent = page
    local settingsIntroCorner = Instance.new("UICorner")
    settingsIntroCorner.CornerRadius = UDim.new(0, 10)
    settingsIntroCorner.Parent = settingsIntro
    local settingsIntroStroke = Instance.new("UIStroke")
    settingsIntroStroke.Color = Color3.fromRGB(75, 92, 135)
    settingsIntroStroke.Transparency = 0.45
    settingsIntroStroke.Parent = settingsIntro
    local settingsEyebrow = Instance.new("TextLabel")
    settingsEyebrow.Size = UDim2.new(1, -20, 0, 16)
    settingsEyebrow.Position = UDim2.fromOffset(10, 7)
    settingsEyebrow.BackgroundTransparency = 1
    settingsEyebrow.Text = "WINDTURF  /  SYSTEM PREFERENCES"
    settingsEyebrow.TextColor3 = Color3.fromRGB(145, 164, 205)
    settingsEyebrow.Font = Enum.Font.GothamBold
    settingsEyebrow.TextSize = 7
    settingsEyebrow.TextXAlignment = Enum.TextXAlignment.Left
    settingsEyebrow.Parent = settingsIntro
    local settingsHeadline = Instance.new("TextLabel")
    settingsHeadline.Size = UDim2.new(1, -20, 0, 24)
    settingsHeadline.Position = UDim2.fromOffset(10, 24)
    settingsHeadline.BackgroundTransparency = 1
    settingsHeadline.Text = "Tune how the script behaves"
    settingsHeadline.TextColor3 = Color3.fromRGB(240, 244, 255)
    settingsHeadline.Font = Enum.Font.GothamSemibold
    settingsHeadline.TextSize = 11
    settingsHeadline.TextXAlignment = Enum.TextXAlignment.Left
    settingsHeadline.Parent = settingsIntro

    section(page, "GENERAL EXPERIENCE")

    toggle(
        page,
        "Animations",
        "Enable menu fades and switches.",
        "Animations"
    )

    toggle(
        page,
        "Safe Mode",
        "Use conservative movement distances and avoid unknown remotes.",
        "SafeMode"
    )

    toggle(
        page,
        "Compact Mode",
        "Reduce some spacing for smaller screens.",
        "Compact"
    )

    toggle(
        page,
        "Rejoin After Death",
        "Attempt one client-side rejoin after a death event.",
        "RejoinAfterDeath"
    )

    section(page, "SESSION & RECOVERY")

    button(
        page,
        "Reset Settings",
        "Restore the main toggles to their default state.",
        function()
            State.AntiFling = true
            State.Fly = false
            State.BasicFly = false
            State.PremiumFly = false
            State.Noclip = false
            State.SheriffAutoShoot = false
            State.MurdererKillAll = false
            State.CoinESP = false
            State.CoinESPDistance = true
            State.CoinESPMaxDistance = 0
            State.HunterEnabled = true
            State.HackerAlerts = true
            State.SuspiciousMovement = true
            State.ChatMonitor = true
            State.AutoLockSuspicious = false
            State.ESP = false
            State.Distance = false
            State.FPS = true
            State.Ping = false
            State.Animations = true
            State.SafeMode = true
            State.Compact = false
            State.RejoinAfterDeath = false
            State.CrosshairEnabled = false
            State.CrosshairSpin = true
            State.CrosshairSize = 22
            State.CrosshairColor = "Cyan"
            State.CrosshairDesign = 1
            State.PathDiagram = true
            State.PathDiagramCoins = true
            State.PathDiagramDanger = true
            State.PathDiagramObstacles = true
            State.PathDiagramPlayers = true
            LivePathWaypoints = nil
            LivePathTarget = nil
            pcall(savePersistentData)
            notify("Settings", "Defaults restored and saved.", 3)
        end
    )
end

--//==============================================================
--// MISC PAGE
--//==============================================================
do
    local page = Pages.Misc

    section(page, "UNIVERSAL / MISC")

    button(
        page,
        "Recenter Menu",
        "Return the landscape menu to the center of the screen.",
        function()
            Main.Position = UDim2.new(
                0.5,
                -MENU_WIDTH / 2,
                0.5,
                -MENU_HEIGHT / 2
            )
        end
    )

    button(
        page,
        "Reset Reopen Icon",
        "Put the movable tornado button back on the left side.",
        function()
            if ReopenButton then
                ReopenButton.Position = UDim2.new(0, 18, 0.5, -29)
            end
        end
    )

    button(
        page,
        "About",
        "WindTurf's Supported Games Script • Android landscape build.",
        function()
            notify(
                "WindTurf",
                CONFIG.Version .. " • " .. (PREMIUM and "Premium" or "Standard"),
                3
            )
        end
    )

    button(
        page,
        "Unload Script",
        "Remove the interface and stop every loop.",
        function()
            pcall(savePersistentData)
            Destroyed = true
            if _WT.CleanupFly then pcall(_WT.CleanupFly) end
            if _WT.CleanupMiniGame then pcall(_WT.CleanupMiniGame) end
            disconnectAll()

            if MainGui then
                MainGui:Destroy()
            end

            ENV.WindTurfCoinESPStatus = nil
            ENV.WindTurfMM2_CoinESP_RebuiltLoaded = nil
        end
    )
end

--//==============================================================
--// SUPPORTED GAME PAGES: PRISON LIFE + NATURAL DISASTER SURVIVAL
--//==============================================================
do
    local pl = Pages.PrisonLife
    section(pl,"PRISON LIFE • MOVEMENT")
    toggle(pl,"WalkSpeed","Use the WalkSpeed slider below.","PLWalkSpeed",function(enabled) if not enabled and Humanoid then Humanoid.WalkSpeed=16 end end)
    slider(pl,"WalkSpeed","Adjust local Prison Life WalkSpeed from 1 to 200.","PLWalkSpeedValue",1,200,1)
    toggle(pl,"Infinite Jump","Repeat ordinary jump requests while enabled.","PLInfiniteJump",function() _WT.setupPrisonLifeInfiniteJump() end)
    toggle(pl,"Noclip","Local character collision toggle; no anti-cheat bypass is included.","Noclip")
    toggle(pl,"Spinbot","Rotate your own character locally.","PLSpin")
    slider(pl,"Spinbot Speed","Adjust local spin speed from 1 to 200.","PLSpinSpeed",1,200,1)
    toggle(pl,"Crouch Speed","Use the detectable crouch movement speed when available.","PLCrouchSpeed")
    slider(pl,"Nearby Alert Radius","Distance used by the optional nearby-player warning.","PLProximityRadius",25,250,5)
    toggle(pl,"Nearby Player Alerts","Notify when another player enters the selected radius.","PLProximityAlerts")
    local plStatus=Instance.new("TextLabel")
    plStatus.Name="PrisonLifeTrackerStatus"; plStatus.Size=UDim2.new(1,-5,0,56); plStatus.BackgroundColor3=Color3.fromRGB(8,13,24)
    plStatus.BorderSizePixel=0; plStatus.Text="PLAYER TRACKER • Tap scan to list nearby players and teams."
    plStatus.TextColor3=Color3.fromRGB(170,195,225); plStatus.Font=Enum.Font.Gotham; plStatus.TextSize=8
    plStatus.TextWrapped=true; plStatus.Parent=pl
    button(pl,"Scan Nearby Players","Show player names, teams and approximate distance from you.",function()
        local rows={}
        for _,p in ipairs(Players:GetPlayers()) do
            if p~=LocalPlayer and p.Character then
                local pr=p.Character:FindFirstChild("HumanoidRootPart")
                if pr and RootPart then
                    table.insert(rows,{name=p.Name,team=p.Team and p.Team.Name or "No team",distance=(pr.Position-RootPart.Position).Magnitude})
                end
            end
        end
        table.sort(rows,function(a,b) return a.distance<b.distance end)
        local out={}
        for n=1,math.min(4,#rows) do local row=rows[n]; table.insert(out,string.format("%s • %s • %dst",row.name,row.team,math.floor(row.distance))) end
        plStatus.Text=#out>0 and ("NEARBY PLAYERS\n"..table.concat(out,"\n")) or "No other players found nearby."
        notify("Prison Life",#rows.." players detected.",2)
    end)
    button(pl,"Reset Prison Life Movement","Restore default movement values.",function()
        State.PLWalkSpeed=false; State.PLInfiniteJump=false; State.Noclip=false; State.PLSpin=false; State.PLCrouchSpeed=false; State.PLProximityAlerts=false
        if Humanoid then Humanoid.WalkSpeed=16; Humanoid.AutoRotate=true end
        pcall(savePersistentData); notify("Prison Life","Movement reset.",2)
    end)
    section(pl,"TEAM / ROUND INFORMATION")
    button(pl,"Team Overview","Refresh your team and current player count.",function()
        local counts={}
        for _,p in ipairs(Players:GetPlayers()) do local t=p.Team and p.Team.Name or "No team"; counts[t]=(counts[t] or 0)+1 end
        local out={}; for team,count in pairs(counts) do table.insert(out,team..": "..count) end; table.sort(out)
        plStatus.Text="TEAM OVERVIEW\n"..table.concat(out,"\n")
        notify("Prison Life",#Players:GetPlayers().." players in server.",2)
    end)
    connect("PLProximityAlerts",RunService.Heartbeat,function()
        if not State.PLProximityAlerts or not RootPart then return end
        local now=os.clock()
        if now-(_WT.LastPLProximityNotice or 0)<2.5 then return end
        local radius=math.clamp(tonumber(State.PLProximityRadius) or 80,25,250)
        for _,p in ipairs(Players:GetPlayers()) do
            if p~=LocalPlayer and p.Character then
                local pr=p.Character:FindFirstChild("HumanoidRootPart")
                if pr and (pr.Position-RootPart.Position).Magnitude<=radius then
                    _WT.LastPLProximityNotice=now; notify("Nearby Player",p.Name.." is within "..radius.." studs.",2); break
                end
            end
        end
    end)

    local nds=Pages.NaturalDisasterSurvival
    section(nds,"NATURAL DISASTER SURVIVAL • MOVEMENT")
    toggle(nds,"Infinite Jump","Repeat normal jump requests for traversal.","NDSInfiniteJump",function() _WT.setupNaturalDisasterInfiniteJump() end)
    toggle(nds,"Noclip","Local collision toggle for moving around map geometry.","NDSNoclip")
    toggle(nds,"WalkSpeed","Use the NDS movement speed slider below.","NDSWalkSpeed",function(enabled) if not enabled and Humanoid then Humanoid.WalkSpeed=16 end end)
    slider(nds,"NDS WalkSpeed","Adjust local movement speed from 1 to 200.","NDSWalkSpeedValue",1,200,1)
    toggle(nds,"Spin","Rotate your own character locally.","NDSSpin")
    slider(nds,"NDS Spin Speed","Control local spin speed from 1 to 200.","NDSSpinSpeed",1,200,1)
    toggle(nds,"Low Gravity","Lower local workspace gravity while enabled; restores the original value when disabled.","NDSLowGravity")
    button(nds,"Reset NDS Movement","Restore normal movement settings.",function()
        State.NDSWalkSpeed=false; State.NDSInfiniteJump=false; State.NDSNoclip=false; State.NDSSpin=false; State.NDSLowGravity=false
        if Humanoid then Humanoid.WalkSpeed=16; Humanoid.AutoRotate=true end
        pcall(savePersistentData); notify("NDS","Movement reset.",2)
    end)
    section(nds,"SURVIVAL INFORMATION")
    local ndsStatus=Instance.new("TextLabel")
    ndsStatus.Name="NDSStatus"; ndsStatus.Size=UDim2.new(1,-5,0,58); ndsStatus.BackgroundColor3=Color3.fromRGB(8,13,24)
    ndsStatus.BorderSizePixel=0; ndsStatus.Text="SURVIVAL SCANNER • Scan the current map for named hazard and shelter clues."
    ndsStatus.TextColor3=Color3.fromRGB(170,195,225); ndsStatus.Font=Enum.Font.Gotham; ndsStatus.TextSize=8
    ndsStatus.TextWrapped=true; ndsStatus.Parent=nds
    button(nds,"Scan Hazard / Shelter Clues","Look for map objects with names commonly associated with hazards or shelter.",function()
        local hazards,shelters={},{}; local scanned=0
        for _,obj in ipairs(workspace:GetDescendants()) do
            scanned+=1; if scanned>3500 then break end
            local n=string.lower(obj.Name or "")
            if n:find("tornado") or n:find("flood") or n:find("lava") or n:find("storm") or n:find("disaster") or n:find("fire") then
                hazards[obj.Name]=(hazards[obj.Name] or 0)+1
            elseif n:find("shelter") or n:find("house") or n:find("roof") or n:find("building") then
                shelters[obj.Name]=(shelters[obj.Name] or 0)+1
            end
        end
        local h,safe=0,0; for _,v in pairs(hazards) do h+=v end; for _,v in pairs(shelters) do safe+=v end
        ndsStatus.Text=string.format("MAP CLUE SCAN\nHazard-like names: %d\nShelter-like names: %d\nObjects checked: %d\nNames are clues, not confirmed safe zones.",h,safe,scanned)
        notify("NDS Scanner","Found "..h.." hazard clues and "..safe.." shelter clues.",3)
    end)
    button(nds,"Count Living Players","Count players whose characters currently have health above zero.",function()
        local alive,dead=0,0
        for _,p in ipairs(Players:GetPlayers()) do local hum=p.Character and p.Character:FindFirstChildOfClass("Humanoid"); if hum and hum.Health>0 then alive+=1 else dead+=1 end end
        ndsStatus.Text=string.format("PLAYER SURVIVAL CHECK\nAlive: %d\nDead / not spawned: %d\nServer players: %d",alive,dead,#Players:GetPlayers())
        notify("NDS","Alive: "..alive.." • Dead / not spawned: "..dead,3)
    end)
end

--//==============================================================
--// UNIVERSAL TOOLS
--//==============================================================
do
    local page=Pages.Universal
    section(page,"UNIVERSAL PLAYER / DEVICE TOOLS")
    toggle(page,"Anti-Fling","Reduce extreme local character velocity when possible.","AntiFling")
    toggle(page,"Noclip","Local collision toggle; game servers may override it.","Noclip")
    toggle(page,"Player ESP","Highlight other players locally where the experience permits it.","ESP")
    toggle(page,"Show Distance","Display distance labels when the ESP system supports them.","Distance")
    toggle(page,"FPS Counter","Show the local frame-rate counter.","FPS")
    toggle(page,"Ping Display","Show network ping when Roblox exposes it.","Ping")
    section(page,"UNIVERSAL UTILITIES")
    button(page,"Refresh Player Count","Display the number of players in this server.",function() notify("Universal",tostring(#Players:GetPlayers()).." players in this server.",2) end)
    button(page,"Emergency Stop","Disable local movement toggles and stop automated routines.",function()
        State.BasicFly=false; State.Fly=false; State.PremiumFly=false; State.Noclip=false; State.PLProximityAlerts=false
        State.PLWalkSpeed=false; State.PLInfiniteJump=false; State.PLSpin=false; State.NDSWalkSpeed=false; State.NDSInfiniteJump=false
        if Humanoid then Humanoid.WalkSpeed=16; Humanoid.AutoRotate=true end
        pcall(savePersistentData); notify("Universal","Movement toggles stopped.",2)
    end)
end

--//==============================================================
--// TROLL PAGE
--// Local-only fun movement tools. No combat automation, player fling,
--// wall attacks, or anti-cheat bypasses are included here.
--//==============================================================
do
    local page = Pages.Troll
    section(page, "SHARED TARGET LOCK")
    local trollTargetStatus = Instance.new("TextLabel")
    trollTargetStatus.Name = "TrollSharedTargetStatus"
    trollTargetStatus.Size = UDim2.new(1, -5, 0, 34)
    trollTargetStatus.BackgroundColor3 = Color3.fromRGB(7, 10, 18)
    trollTargetStatus.BorderSizePixel = 0
    trollTargetStatus.Text = "No shared target selected. Use Target Tracker on the Map tab."
    trollTargetStatus.TextColor3 = Color3.fromRGB(155, 185, 220)
    trollTargetStatus.Font = Enum.Font.Gotham
    trollTargetStatus.TextSize = 8
    trollTargetStatus.TextWrapped = true
    trollTargetStatus.Parent = page
    local ttCorner = Instance.new("UICorner")
    ttCorner.CornerRadius = UDim.new(0, 8)
    ttCorner.Parent = trollTargetStatus
    connect("TrollSharedTargetRefresh", RunService.Heartbeat, function()
        local target = _WT.SelectedTrackedPlayer
        if target and target.Parent then
            trollTargetStatus.Text = "SHARED TARGET: @" .. target.Name
        elseif _WT.LastTrackedPlayerName then
            trollTargetStatus.Text = "LAST TARGET: @" .. tostring(_WT.LastTrackedPlayerName) .. " • left server"
        else
            trollTargetStatus.Text = "No shared target selected. Use Target Tracker on the Map tab."
        end
    end)
    section(page, "TROLL / FUN MOVEMENT")

    toggle(
        page,
        "Infinite Jump",
        "Repeat ordinary jump requests for a bouncy movement effect.",
        "PLInfiniteJump",
        function()
            _WT.setupPrisonLifeInfiniteJump()
        end
    )

    toggle(
        page,
        "Local Spin",
        "Rotate your own character locally. High values can be unstable.",
        "PLSpin"
    )

    slider(
        page,
        "Spin Speed",
        "Control local rotation speed from 1 to 16000 degrees per second.",
        "PLSpinSpeed",
        1,
        16000,
        1
    )

    toggle(
        page,
        "WalkSpeed",
        "Adjust your own normal Humanoid movement speed.",
        "PLWalkSpeed",
        function(enabled)
            if not enabled and Humanoid then
                Humanoid.WalkSpeed = 16
            end
        end
    )

    slider(
        page,
        "WalkSpeed Value",
        "Control your own WalkSpeed from 1 to 200.",
        "PLWalkSpeedValue",
        1,
        200,
        1
    )

    toggle(
        page,
        "Local Noclip",
        "Disable your character's local collisions. No anti-cheat bypass is used.",
        "TrollNoclip",
        function(enabled)
            if not enabled then
                restoreTrollNoclipCollision()
            end
        end
    )

    toggle(
        page,
        "Crouch Speed",
        "Use the detected Prison Life crouch movement speed when crouching.",
        "PLCrouchSpeed"
    )

    button(
        page,
        "Sit / Stand",
        "Toggle your own Humanoid sitting state.",
        function()
            if Humanoid and Humanoid.Parent then
                Humanoid.Sit = not Humanoid.Sit
            end
        end
    )

    button(
        page,
        "Reset Fun Movement",
        "Turn off local troll movement and restore ordinary movement.",
        function()
            State.PLWalkSpeed = false
            State.PLInfiniteJump = false
            State.PLSpin = false
            State.PLCrouchSpeed = false
            State.TrollNoclip = false
            if Humanoid then
                Humanoid.WalkSpeed = 16
                Humanoid.AutoRotate = true
                Humanoid.Sit = false
            end
            pcall(savePersistentData)
            notify("Troll", "Fun movement reset.", 2)
        end
    )

    section(page, "SAFETY")
    button(
        page,
        "Movement Only",
        "These tools affect your own character only; no kill aura, player fling, or combat automation.",
        function()
            notify("WindTurf", "Local movement tools only.", 3)
        end
    )
end

--//==============================================================
--// EMOTES PAGE
--// Uses Roblox Humanoid:PlayEmote where the current avatar/game exposes
--// the requested emote. Availability depends on the avatar and game.
--//==============================================================
do
    local page = Pages.Emotes
    section(page, "EMOTES / ROBLOX + CATALOG")

    local emoteContainer = Instance.new("Frame")
    emoteContainer.Name = "CatalogEmoteContainer"
    emoteContainer.Size = UDim2.new(1, -5, 0, 290)
emoteContainer.AutomaticSize = Enum.AutomaticSize.Y
    emoteContainer.BackgroundTransparency = 1
    emoteContainer.Parent = page

    local emoteGrid = Instance.new("UIGridLayout")
    emoteGrid.CellSize = UDim2.new(0.5, -5, 0, 48)
    emoteGrid.CellPadding = UDim2.fromOffset(7, 7)
    emoteGrid.SortOrder = Enum.SortOrder.LayoutOrder
    emoteGrid.Parent = emoteContainer
emoteGrid:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
    emoteContainer.Size = UDim2.new(1, -5, 0, math.max(290, emoteGrid.AbsoluteContentSize.Y))
end)

    local emoteButtons = {}
    local emoteOrder = {}

    local function playNamedEmote(name)
        if not Humanoid or not Humanoid.Parent then
            notify("Emotes", "Character is not ready.", 2)
            return
        end

        local ok, played = pcall(function()
            if Humanoid.PlayEmoteAsync then
                return Humanoid:PlayEmoteAsync(name)
            end
            return Humanoid:PlayEmote(name)
        end)

        if not ok or played == false then
            notify("Emotes", name .. " is unavailable here.", 2)
        end
    end

    local function addEmoteButton(name, assetId)
        name = tostring(name)
        if emoteButtons[name] then
            return
        end

        local holder = Instance.new("TextButton")
        holder.Name = "Emote_" .. name:gsub("[^%w_]", "_")
        holder.Size = UDim2.new(0, 1, 0, 1)
        holder.BackgroundColor3 = Color3.fromRGB(13, 15, 24)
        holder.BorderSizePixel = 0
        holder.Text = ""
        holder.AutoButtonColor = false
        holder.LayoutOrder = #emoteOrder + 1
        holder.Parent = emoteContainer

        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(0, 9)
        c.Parent = holder

        local s = Instance.new("UIStroke")
        s.Color = Color3.fromRGB(74, 25, 42)
        s.Transparency = 0.15
        s.Parent = holder

        local title = Instance.new("TextLabel")
        title.Size = UDim2.new(1, -12, 0, 20)
        title.Position = UDim2.fromOffset(7, 4)
        title.BackgroundTransparency = 1
        title.Text = name
        title.TextColor3 = Color3.fromRGB(245, 240, 246)
        title.Font = Enum.Font.GothamSemibold
        title.TextSize = 9
        title.TextXAlignment = Enum.TextXAlignment.Left
        title.TextTruncate = Enum.TextTruncate.AtEnd
        title.Parent = holder

        local idText = Instance.new("TextLabel")
        idText.Size = UDim2.new(1, -12, 0, 15)
        idText.Position = UDim2.fromOffset(7, 25)
        idText.BackgroundTransparency = 1
        idText.Text = assetId and ("CATALOG • " .. tostring(assetId)) or "ROBLOX / AVATAR"
        idText.TextColor3 = Color3.fromRGB(155, 135, 150)
        idText.Font = Enum.Font.Gotham
        idText.TextSize = 7
        idText.TextXAlignment = Enum.TextXAlignment.Left
        idText.TextTruncate = Enum.TextTruncate.AtEnd
        idText.Parent = holder

        holder.MouseButton1Click:Connect(function()
            playNamedEmote(name)
        end)

        emoteButtons[name] = holder
        table.insert(emoteOrder, name)
    end

    -- Roblox's built-in emotes are included as convenient shortcuts.
    local defaultEmotes = {
        {"Wave", "wave"}, {"Point", "point"}, {"Cheer", "cheer"},
        {"Laugh", "laugh"}, {"Dance", "dance"}, {"Dance 2", "dance2"},
        {"Dance 3", "dance3"}, {"Salute", "salute"},
    }

    for _, item in ipairs(defaultEmotes) do
        addEmoteButton(item[1], nil)
    end

    local function refreshCatalogEmotes()
        if not Humanoid or not Humanoid.Parent then
            notify("Emotes", "Character is not ready.", 2)
            return
        end

        local description
        local okDescription = pcall(function()
            description = Humanoid:FindFirstChildOfClass("HumanoidDescription")
                or Humanoid.HumanoidDescription
        end)

        if not okDescription or not description then
            notify("Emotes", "This avatar does not expose a HumanoidDescription.", 3)
            return
        end

        local emoteTable
        local ok = pcall(function()
            emoteTable = description:GetEmotes()
        end)

        if not ok or type(emoteTable) ~= "table" then
            notify("Emotes", "No catalog emotes are available to this avatar.", 3)
            return
        end

        local added = 0
        for name, ids in pairs(emoteTable) do
            local assetId
            if type(ids) == "table" then
                assetId = ids[1]
            else
                assetId = ids
            end

            if not emoteButtons[tostring(name)] then
                addEmoteButton(name, assetId)
                added += 1
            end
        end

        notify(
            "Emotes",
            added > 0
                and ("Loaded " .. tostring(added) .. " avatar/catalog emotes.")
                or "All currently available avatar/catalog emotes are already loaded.",
            3
        )
    end

    button(
        page,
        "Load My Catalog Emotes",
        "Reads the emotes currently exposed by your avatar, including user-created Marketplace emotes you have equipped.",
        refreshCatalogEmotes
    )

    button(
        page,
        "Refresh Catalog Emotes",
        "Refresh the list after changing equipped avatar emotes.",
        refreshCatalogEmotes
    )

    button(
        page,
        "Stop Emote",
        "Stop currently playing animation tracks on your character.",
        function()
            if Humanoid then
                pcall(function()
                    for _, track in ipairs(Humanoid:GetPlayingAnimationTracks()) do
                        track:Stop(0.15)
                    end
                end)
            end
        end
    )

    section(page, "CATALOG / AVATAR NOTE")
    button(
        page,
        "Why Not Every Marketplace Emote?",
        "Roblox only exposes emotes that the current avatar/game makes available. This loader does not pretend it can play arbitrary catalog animation IDs.",
        function()
            notify("Emotes", "Only emotes exposed to your avatar can be played.", 4)
        end
    )
end


--//==============================================================

--// MINI GAMES: isolated fullscreen overlay; existing menu styling/layout is preserved.
local MiniGameOverlay, MiniGameIconGui, MiniGameExit, MiniGameActive = nil, nil, nil, false
do
    local page = Pages.MiniGames
    section(page, "MINI GAMES")

    local intro = Instance.new("TextLabel")
    intro.Size = UDim2.new(1, -5, 0, 42)
    intro.BackgroundColor3 = Color3.fromRGB(8, 10, 17)
    intro.BorderSizePixel = 0
    intro.Text = "Choose a fullscreen mini game."
    intro.TextColor3 = Color3.fromRGB(175, 185, 205)
    intro.Font = Enum.Font.Gotham
    intro.TextSize = 9
    intro.Parent = page

    -- Page-scoped helpers are shared by the game choices and overlay.
    local function miniGameText(parent, value, size, pos, fontSize, color)
        local label = Instance.new("TextLabel")
        label.Size, label.Position = size, pos
        label.BackgroundTransparency = 1
        label.Text, label.TextColor3 = value, color or Color3.fromRGB(245,245,250)
        label.Font, label.TextSize, label.TextWrapped = Enum.Font.GothamBold, fontSize or 14, true
        label.Parent = parent
        return label
    end

    local function miniGameButton(parent, value, pos, size, fn, muted)
        local button = Instance.new("TextButton")
        button.Size, button.Position = size, pos
        button.BackgroundColor3 = muted and Color3.fromRGB(65,65,70) or Color3.fromRGB(220,12,40)
        button.BorderSizePixel = 0
        button.Text, button.TextColor3 = value, Color3.new(1,1,1)
        button.Font, button.TextSize = Enum.Font.GothamBold, 14
        button.AutoButtonColor = true
        button.Parent = parent
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0,8)
        corner.Parent = button
        local stroke = Instance.new("UIStroke")
        stroke.Color = muted and Color3.fromRGB(115,125,145) or Color3.fromRGB(255,75,95)
        stroke.Thickness = 1
        stroke.Transparency = 0.25
        stroke.Parent = button
        local grad=Instance.new("UIGradient")
        grad.Color=muted and ColorSequence.new(Color3.fromRGB(85,92,108),Color3.fromRGB(43,48,61))
            or ColorSequence.new(Color3.fromRGB(255,62,91),Color3.fromRGB(132,5,31))
        grad.Rotation=90; grad.Parent=button
        if type(fn)=="function" then button.MouseButton1Click:Connect(function()
            local original=button.Size
            pcall(function()
                TweenService:Create(button,TweenInfo.new(0.07),{Size=original+UDim2.fromOffset(-3,-2)}):Play()
                task.delay(0.08,function() if button and button.Parent then TweenService:Create(button,TweenInfo.new(0.1,Enum.EasingStyle.Back),{Size=original}):Play() end end)
            end)
            fn()
        end) end
        return button
    end

    local function addCorner(parent, radius)
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, radius or 10)
        corner.Parent = parent
        return corner
    end

    local function addStroke(parent, color, thickness, transparency)
        local stroke = Instance.new("UIStroke")
        stroke.Color = color or Color3.fromRGB(245,35,55)
        stroke.Thickness = thickness or 1
        stroke.Transparency = transparency or 0
        stroke.Parent = parent
        return stroke
    end

    local function playSafeCorrectClick()
        -- Roblox's bundled short electronic ping avoids relying on a third-party asset ID.
        local sound
        local ok = pcall(function()
            sound = Instance.new("Sound")
            sound.Name = "WindTurfSafeCorrectClick"
            sound.SoundId = "rbxasset://sounds/electronicpingshort.wav"
            sound.Volume = 0.55
            sound.PlaybackSpeed = 1.08
            sound.Parent = game:GetService("SoundService")
            sound:Play()
        end)
        if not ok then
            if sound then pcall(function() sound:Destroy() end) end
            return
        end
        sound.Ended:Connect(function()
            if sound then pcall(function() sound:Destroy() end) end
        end)
        task.delay(2.5, function()
            if sound and sound.Parent then pcall(function() sound:Destroy() end) end
        end)
    end

    local function overlay(gameName)
        if MiniGameOverlay then pcall(function() MiniGameOverlay:Destroy() end) end

        local gui = Instance.new("ScreenGui")
        gui.Name = "WindTurfsMiniGame"
        gui.IgnoreGuiInset = true
        gui.ResetOnSpawn = false
        gui.DisplayOrder = 2000
        gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
        gui.Parent = getGuiParent()
        MiniGameOverlay, MiniGameActive = gui, true
        Main.Visible = false

        if ReopenButton then
            MiniGameIconGui = Instance.new("ScreenGui")
            MiniGameIconGui.Name = "WindTurfsMiniGameIcon"
            MiniGameIconGui.IgnoreGuiInset = true
            MiniGameIconGui.ResetOnSpawn = false
            MiniGameIconGui.DisplayOrder = 2100
            MiniGameIconGui.Parent = getGuiParent()
            ReopenButton.Parent = MiniGameIconGui
            ReopenButton.Visible = true
            ReopenButton.ZIndex = 2100
        end

        local bg = Instance.new("Frame")
        bg.Name = "Backdrop"
        bg.Size = UDim2.fromScale(1, 1)
        bg.BackgroundColor3 = Color3.fromRGB(7, 8, 14)
        bg.BorderSizePixel = 0
        bg.Parent = gui

        local bgGrad = Instance.new("UIGradient")
        bgGrad.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, Color3.fromRGB(35, 13, 24)),
            ColorSequenceKeypoint.new(0.48, Color3.fromRGB(12, 13, 22)),
            ColorSequenceKeypoint.new(1, Color3.fromRGB(3, 5, 10))
        })
        bgGrad.Rotation = 28
        bgGrad.Parent = bg

        local function panel(size, pos)
            local f = Instance.new("Frame")
            f.Size, f.Position = size, pos
            f.BackgroundColor3 = Color3.fromRGB(14, 16, 24)
            f.BorderSizePixel = 0
            f.Parent=bg; addCorner(f,13)
            local g=Instance.new("UIGradient"); g.Color=ColorSequence.new(Color3.fromRGB(28,31,45),Color3.fromRGB(8,10,18)); g.Rotation=35; g.Parent=f
            addStroke(f,Color3.fromRGB(220,32,58),1.6,0.08)
            return f
        end

        local function closeGame()
            if MiniGameOverlay then
                pcall(function() MiniGameOverlay:Destroy() end)
                MiniGameOverlay = nil
            end
            if ReopenButton then
                ReopenButton.Parent = MainGui
                ReopenButton.Visible = true
                ReopenButton.ZIndex = 900
            end
            if MiniGameIconGui then
                pcall(function() MiniGameIconGui:Destroy() end)
                MiniGameIconGui = nil
            end
            MiniGameActive = false
            Main.Visible = false
        end

        MiniGameExit = closeGame

        local x = miniGameButton(bg, "X", UDim2.new(1,-58,0,16), UDim2.fromOffset(42,42), closeGame)
        x.TextSize, x.ZIndex = 22, 2100
        x.Name = "MiniGameClose"

        local warning = panel(UDim2.new(0.78,0,0.55,0), UDim2.new(0.11,0,0.22,0))
        miniGameText(warning, "⚠  WARNING", UDim2.new(1,-30,0,42), UDim2.fromOffset(18,10), 25, Color3.fromRGB(255,55,75))
        miniGameText(warning,
            "this minigame feature is untested and could fuck up your screen if it does please leave and rejoin and remember to report any issues you find to me in the suggestions tab",
            UDim2.new(1,-40,1,-115), UDim2.fromOffset(20,58), 16)

        miniGameButton(warning, "CONTINUE", UDim2.new(0.05,0,1,-58), UDim2.new(0.45,-8,0,40), function()
            warning:Destroy()
            local game = panel(UDim2.new(0.94,0,0.82,0), UDim2.new(0.03,0,0.09,0))
            game.Name = "MiniGamePanel"

            miniGameText(game,
                gameName == "Safe Cracking" and "SAFE CRACKING" or "LOCK PICKING",
                UDim2.new(0.7,0,0,40), UDim2.fromOffset(18,10), 23)
            miniGameButton(game, "EXIT", UDim2.fromOffset(18,0), UDim2.fromOffset(100,38), closeGame)

            if gameName == "Safe Cracking" then
                local value, stage, target = 0, 1, math.random(0,99)

                local info = miniGameText(game,
                    "Rotate the dial and stop on the correct number.\nTumblers: 1 / 3",
                    UDim2.new(0.40,0,0,86), UDim2.fromOffset(18,65), 14,
                    Color3.fromRGB(205,215,232))

                local status = miniGameText(game, "TURN THE DIAL",
                    UDim2.new(0.40,0,0,28), UDim2.fromOffset(18,151), 12,
                    Color3.fromRGB(255,105,125))

                local dialFace = Instance.new("Frame")
                dialFace.Name = "SafeDial"
                dialFace.Size = UDim2.new(0.43,0,0.68,0)
                dialFace.Position = UDim2.new(0.53,0,0.19,0)
                dialFace.BackgroundColor3 = Color3.fromRGB(32,36,45)
                dialFace.BorderSizePixel = 0
                dialFace.Parent = game
                addCorner(dialFace, 999)
                addStroke(dialFace, Color3.fromRGB(185,195,210), 5, 0.05)
                local aspect = Instance.new("UIAspectRatioConstraint")
                aspect.AspectRatio = 1
                aspect.Parent = dialFace

                local inner = Instance.new("Frame")
                inner.Name = "InnerMetalRing"
                inner.Size = UDim2.fromScale(0.88,0.88)
                inner.Position = UDim2.fromScale(0.06,0.06)
                inner.BackgroundColor3 = Color3.fromRGB(15,19,27)
                inner.BorderSizePixel = 0
                inner.Parent = dialFace
                addCorner(inner, 999)
                addStroke(inner, Color3.fromRGB(95,108,128), 2, 0.05)

                local faceGradient = Instance.new("UIGradient")
                faceGradient.Color = ColorSequence.new(
                    Color3.fromRGB(61,70,83),
                    Color3.fromRGB(15,18,27))
                faceGradient.Rotation = 45
                faceGradient.Parent = inner

                -- Fine minute marks and larger indexed marks give the dial a real safe-lock face.
                for i = 0, 39 do
                    local angle = math.rad(i * 9 - 90)
                    local major = i % 5 == 0
                    local mark = Instance.new("Frame")
                    mark.Name = major and "MajorDialMark" or "DialMark"
                    mark.AnchorPoint = Vector2.new(0.5,0.5)
                    mark.Size = UDim2.fromOffset(major and 4 or 2, major and 12 or 6)
                    mark.Position = UDim2.new(
                        0.5 + math.cos(angle) * 0.43, 0,
                        0.5 + math.sin(angle) * 0.43, 0)
                    mark.Rotation = i * 9
                    mark.BackgroundColor3 = major and Color3.fromRGB(245,205,135) or Color3.fromRGB(150,165,185)
                    mark.BorderSizePixel = 0
                    mark.Parent = dialFace
                    addCorner(mark, 2)
                end

                for i = 0, 9 do
                    local angle = math.rad(i * 36 - 90)
                    local number = miniGameText(dialFace, tostring(i * 10),
                        UDim2.fromOffset(34,18),
                        UDim2.new(0.5 + math.cos(angle) * 0.34,0,
                                  0.5 + math.sin(angle) * 0.34,0),
                        9, Color3.fromRGB(235,220,190))
                    number.AnchorPoint = Vector2.new(0.5,0.5)
                    number.TextXAlignment = Enum.TextXAlignment.Center
                end

                local needle = Instance.new("Frame")
                needle.Name = "DialNeedle"
                needle.AnchorPoint = Vector2.new(0.5,1)
                needle.Size = UDim2.new(0,3,0.31,0)
                needle.Position = UDim2.fromScale(0.5,0.5)
                needle.BackgroundColor3 = Color3.fromRGB(255,75,95)
                needle.BorderSizePixel = 0
                needle.ZIndex = 5
                needle.Parent = dialFace
                addCorner(needle, 3)

                local hub = Instance.new("Frame")
                hub.Name = "DialHub"
                hub.Size = UDim2.fromOffset(18,18)
                hub.AnchorPoint = Vector2.new(0.5,0.5)
                hub.Position = UDim2.fromScale(0.5,0.5)
                hub.BackgroundColor3 = Color3.fromRGB(235,190,115)
                hub.BorderSizePixel = 0
                hub.ZIndex = 6
                hub.Parent = dialFace
                addCorner(hub, 999)
                addStroke(hub, Color3.fromRGB(255,230,180), 1, 0)

                local numberReadout = miniGameText(dialFace, "00",
                    UDim2.new(0.42,0,0,34), UDim2.new(0.29,0,0.58,0), 25,
                    Color3.fromRGB(255,255,255))
                numberReadout.TextXAlignment = Enum.TextXAlignment.Center
                numberReadout.ZIndex = 7

                local function refresh()
                    numberReadout.Text = string.format("%02d",value)
                    if needle and needle.Parent then
                        needle.Rotation = (value % 100) * 3.6
                    end
                    info.Text = "Rotate the dial and stop on the correct number.\nTumblers: " .. stage .. " / 3"
                end

                miniGameButton(game,"◀",UDim2.new(0.05,0,0.49,0),UDim2.fromOffset(64,46),function()
                    value = (value - 1) % 100
                    status.Text = "DIAL TURNED"
                    status.TextColor3 = Color3.fromRGB(255,105,125)
                    refresh()
                end,true)
                miniGameButton(game,"▶",UDim2.new(0.25,0,0.49,0),UDim2.fromOffset(64,46),function()
                    value = (value + 1) % 100
                    status.Text = "DIAL TURNED"
                    status.TextColor3 = Color3.fromRGB(255,105,125)
                    refresh()
                end,true)

                miniGameButton(game,"SET POSITION",UDim2.new(0.05,0,0.68,0),
                    UDim2.new(0.37,0,0,44),function()
                        local diff = math.min((value-target)%100,(target-value)%100)
                        if diff <= 2 then
                            playSafeCorrectClick()
                            stage += 1
                            status.Text = "✓  CORRECT NUMBER"
                            status.TextColor3 = Color3.fromRGB(80,235,155)
                            if stage > 3 then
                                info.Text = "All three tumblers are aligned."
                                status.Text = "SAFE UNLOCKED"
                                numberReadout.Text = "OPEN"
                                numberReadout.TextColor3 = Color3.fromRGB(80,235,155)
                                needle.BackgroundColor3 = Color3.fromRGB(80,235,155)
                                inner.BackgroundColor3 = Color3.fromRGB(17,65,48)
                            else
                                target = math.random(0,99)
                                refresh()
                                status.Text = "NEXT TUMBLER"
                            end
                        else
                            status.Text = "✕  NOT QUITE — TRY AGAIN"
                            status.TextColor3 = Color3.fromRGB(255,105,125)
                        end
                    end)

                refresh()
            else
                local count, values, targets = 5, {}, {}
                local info = miniGameText(game,
                    "Tap each pin to raise it until it matches its target height.",
                    UDim2.new(0.31,0,0,88), UDim2.fromOffset(18,65), 13,
                    Color3.fromRGB(205,215,232))

                local targetLine = "Target heights: "
                local pinCards = {}

                for i = 1,count do
                    targets[i] = math.random(1,4)
                    values[i] = 0
                    targetLine ..= tostring(targets[i]) .. (i<count and "  •  " or "")

                    local pin = Instance.new("TextButton")
                    pin.Name = "Pin" .. tostring(i)
                    pin.Size = UDim2.new(0.105,0,0.55,0)
                    pin.Position = UDim2.new(0.36+(i-1)*0.118,0,0.25,0)
                    pin.BackgroundColor3 = Color3.fromRGB(24,29,40)
                    pin.Text = ""
                    pin.AutoButtonColor = true
                    pin.BorderSizePixel = 0
                    pin.Parent=game; addCorner(pin,8)
                    local pg=Instance.new("UIGradient"); pg.Color=ColorSequence.new(Color3.fromRGB(42,53,73),Color3.fromRGB(13,18,29)); pg.Rotation=90; pg.Parent=pin
                    addStroke(pin,Color3.fromRGB(100,115,140),1.2,0.12)

                    local pinTitle = miniGameText(pin, "PIN "..i,
                        UDim2.new(1,0,0,24), UDim2.fromOffset(0,5), 11,
                        Color3.fromRGB(235,240,250))
                    pinTitle.TextXAlignment = Enum.TextXAlignment.Center

                    local track = Instance.new("Frame")
                    track.Name = "PinTrack"
                    track.Size = UDim2.new(0.48,0,0.57,0)
                    track.Position = UDim2.new(0.26,0,0.29,0)
                    track.BackgroundColor3 = Color3.fromRGB(8,11,18)
                    track.BorderSizePixel = 0
                    track.Parent = pin
                    addCorner(track, 5)
                    addStroke(track, Color3.fromRGB(75,90,115), 1, 0)

                    local fill = Instance.new("Frame")
                    fill.Name = "PinHeight"
                    fill.AnchorPoint = Vector2.new(0,1)
                    fill.Size = UDim2.new(1,0,0,0)
                    fill.Position = UDim2.new(0,0,1,0)
                    fill.BackgroundColor3 = Color3.fromRGB(80,155,245)
                    fill.BorderSizePixel = 0
                    fill.Parent = track
                    addCorner(fill, 4)

                    local targetMark = Instance.new("Frame")
                    targetMark.Name = "TargetMark"
                    targetMark.Size = UDim2.new(1,0,0,3)
                    targetMark.Position = UDim2.new(0,0,1-targets[i]/4,0)
                    targetMark.BackgroundColor3 = Color3.fromRGB(255,190,85)
                    targetMark.BorderSizePixel = 0
                    targetMark.ZIndex = 3
                    targetMark.Parent = track

                    local level = miniGameText(pin, "0 / "..targets[i],
                        UDim2.new(1,0,0,25), UDim2.new(0,1,-30), 10,
                        Color3.fromRGB(180,195,215))
                    level.TextXAlignment = Enum.TextXAlignment.Center

                    pinCards[i] = {
                        Button = pin,
                        Fill = fill,
                        Level = level,
                        Stroke = pin:FindFirstChildOfClass("UIStroke")
                    }

                    pin.MouseButton1Click:Connect(function()
                        if info.Text == "LOCK OPENED! All pins are aligned." then return end
                        values[i] = (values[i] % 4) + 1
                        local card = pinCards[i]
                        card.Fill:TweenSize(
                            UDim2.new(1,0,values[i]/4,0),
                            Enum.EasingDirection.Out,
                            Enum.EasingStyle.Quad,
                            0.12,true)
                        card.Level.Text = tostring(values[i]) .. " / " .. tostring(targets[i])
                        local matched = values[i] == targets[i]
                        pin.BackgroundColor3 = matched and Color3.fromRGB(20,75,55) or Color3.fromRGB(24,29,40)
                        if card.Stroke then
                            card.Stroke.Color = matched and Color3.fromRGB(65,220,145) or Color3.fromRGB(100,115,140)
                        end

                        local all = true
                        for n=1,count do
                            if values[n] ~= targets[n] then all = false break end
                        end
                        if all then
                            info.Text = "LOCK OPENED! All pins are aligned."
                            info.TextColor3 = Color3.fromRGB(80,235,155)
                        end
                    end)
                end

                info.Text = "Tap each pin to match its target height.\n"..targetLine
            end
        end)

        miniGameButton(warning, "LEAVE", UDim2.new(0.52,0,1,-58),
            UDim2.new(0.43,-8,0,40), closeGame, true)
    end

    local function choice(title, desc)
        local card = Instance.new("Frame")
        card.Size = UDim2.new(1,-5,0,82)
        card.BackgroundColor3 = Color3.fromRGB(12,13,20)
        card.BorderSizePixel = 0
        card.Parent = page
        addCorner(card, 9)
        addStroke(card, Color3.fromRGB(100,25,42), 1, 0.1)
        miniGameText(card,title,UDim2.new(1,-115,0,25),UDim2.fromOffset(12,9),14)
        miniGameText(card,desc,UDim2.new(1,-115,0,38),UDim2.fromOffset(12,37),9,Color3.fromRGB(160,170,190))
        miniGameButton(card,"PLAY",UDim2.new(1,-100,0.5,-19),UDim2.fromOffset(88,38),function()
            overlay(title)
        end)
    end

    choice("Safe Cracking","Turn a detailed metal dial and align three randomized tumblers.")
    choice("Lock Picking","Raise five lock pins and line each one up with its target.")
end

_WT.CleanupMiniGame = function()
    if MiniGameOverlay then pcall(function() MiniGameOverlay:Destroy() end); MiniGameOverlay = nil end
    if MiniGameIconGui then pcall(function() MiniGameIconGui:Destroy() end); MiniGameIconGui = nil end
    MiniGameActive = false
    MiniGameExit = nil
    if ReopenButton and MainGui then
        pcall(function() ReopenButton.Parent = MainGui; ReopenButton.Visible = false end)
    end
end

--// MM2 VISUAL-ONLY SPAWNER
do
 local page=Pages.Spawner; section(page,"MM2 VISUAL ITEM SPAWNER")
 local intro=Instance.new("TextLabel"); intro.Size=UDim2.new(1,-5,0,36); intro.BackgroundColor3=Color3.fromRGB(9,12,22); intro.Text="Visual preview only • No real inventory changes"; intro.TextColor3=Color3.fromRGB(190,205,228); intro.Font=Enum.Font.GothamSemibold; intro.TextSize=9; intro.Parent=page
 if game.PlaceId~=142823291 then
  local msg=Instance.new("TextLabel"); msg.Size=UDim2.new(1,-5,0,55); msg.BackgroundTransparency=1; msg.Text="This tab is available only inside Murder Mystery 2."; msg.TextColor3=Color3.fromRGB(255,120,130); msg.Font=Enum.Font.GothamBold; msg.TextSize=10; msg.Parent=page
 else
  local raw={{"Seer","Godly","Knife"},{"Red Seer","Godly","Knife"},{"Blue Seer","Godly","Knife"},{"Purple Seer","Godly","Knife"},{"Orange Seer","Godly","Knife"},{"Yellow Seer","Godly","Knife"},{"Chroma Seer","Chroma Godly","Knife"},{"Gemstone","Godly","Knife"},{"Heartblade","Godly","Knife"},{"Luger","Godly","Gun"},{"Darkbringer","Godly","Gun"},{"Lightbringer","Godly","Gun"},{"Laser","Godly","Gun"},{"Shark","Godly","Gun"},{"Deathshard","Godly","Knife"},{"Fang","Godly","Knife"},{"Saw","Godly","Knife"},{"Slasher","Godly","Knife"},{"Tides","Godly","Knife"},{"Heat","Godly","Knife"},{"Nightblade","Godly","Knife"},{"Pixel","Godly","Knife"},{"Clockwork","Godly","Knife"},{"Virtual","Godly","Knife"},{"Blaster","Godly","Gun"},{"Amerilaser","Godly","Gun"},{"Old Glory","Godly","Knife"},{"Eternal","Godly","Knife"},{"Eternal II","Godly","Knife"},{"Eternal III","Godly","Knife"},{"Eternal IV","Godly","Knife"},{"Candy","Godly","Knife"},{"Sugar","Godly","Gun"},{"Chill","Godly","Knife"},{"Iceblaster","Godly","Gun"},{"Elderwood Blade","Godly","Knife"},{"Elderwood Revolver","Godly","Gun"},{"Candleflame","Godly","Knife"},{"Alienbeam","Godly","Knife","2025 Halloween"},{"Raygun","Godly","Gun","2025 Halloween"},{"Xenoknife","Godly","Knife","2025 Halloween"},{"Beachy","Godly","Knife","2026 Summer"},{"Sands","Godly","Gun","2026 Summer"},{"Icecream","Godly","Knife","2026 Summer"},{"Mortal","Godly","Knife","2026 Halloween"},{"Immortal","Godly","Gun","2026 Halloween"},{"Embersickle","Godly","Knife","2026 Halloween"},{"Batwing","Ancient","Knife"},{"Icewing","Ancient","Knife"},{"Hallowscythe","Ancient","Knife"},{"Harvester","Ancient","Gun"},{"Icepiercer","Ancient","Gun"},{"Nik's Scythe","Unique","Knife"}}
  local items={}; for _,v in ipairs(raw) do table.insert(items,{Name=v[1],Rarity=v[2],Type=v[3],Added=v[4]}) end
  local images={}
  local imageFields={image=true,imageid=true,icon=true,iconid=true,image_id=true,icon_id=true,texture=true,textureid=true,assetid=true,imageasset=true,imageassetid=true,iconasset=true,iconassetid=true,iconimage=true,thumbnail=true,thumbnailid=true,thumb=true,imageurl=true}
  local function normalizeImage(value)
   if type(value)=="number" then if value>0 then return "rbxassetid://"..tostring(math.floor(value)) end; return nil end
   if type(value)~="string" then return nil end
   local v=value:gsub("^%s+",""):gsub("%s+$","")
   if v:match("^%d+$") then return "rbxassetid://"..v end
   if v:match("^rbxassetid://%d+") or v:match("^rbxthumb://") then return v end
   local id=v:match("[?&]id=(%d+)") or v:match("asset/(%d+)")
   if id then return "rbxassetid://"..id end
   return nil
  end
  local function assignItemImage(name,value)
   local image=normalizeImage(value); if not image then return end
   local wanted=string.lower(tostring(name or ""))
   for _,it in ipairs(items) do if string.lower(it.Name)==wanted and not images[it.Name] then images[it.Name]=image; return end end
  end
   local function imageFromRecord(record,depth,seen)
    if type(record)~="table" then return normalizeImage(record) end
    depth=depth or 0
    seen=seen or {}
    if depth>5 or seen[record] then return nil end
    seen[record]=true
    for key,value in pairs(record) do
     if type(key)=="string" and imageFields[string.lower(key)] then
      local image=normalizeImage(value)
      if image then return image end
     elseif type(value)=="table" then
      local nested=imageFromRecord(value,depth+1,seen)
      if nested then return nested end
     end
    end
    return nil
   end
   local function scan(t,depth,seen)
   if type(t)~="table" or depth>9 or seen[t] then return end
   seen[t]=true
   for key,value in pairs(t) do
    if type(key)=="string" then
     local keyLower=string.lower(key)
     for _,it in ipairs(items) do
      if keyLower==string.lower(it.Name) then
       local found=imageFromRecord(value)
       if found then assignItemImage(it.Name,found) elseif type(value)=="string" or type(value)=="number" then assignItemImage(it.Name,value) end
       break
      end
     end
    end
    if type(value)=="table" then
     local itemName=value.ItemName or value.Name or value.name or value.DisplayName or value.Item
     if itemName then local found=imageFromRecord(value); if found then assignItemImage(itemName,found) end end
     scan(value,depth+1,seen)
    end
   end
  end
  pcall(function()
   local replicated=game:GetService("ReplicatedStorage")
   local moduleNames={itemmodule=true,itemdata=true,itemdatamodule=true,inventorymodule=true,iteminfo=true}
   for _,module in ipairs(replicated:GetDescendants()) do
    if module:IsA("ModuleScript") and moduleNames[string.lower(module.Name)] then
     local ok,data=pcall(require,module)
     if ok and type(data)=="table" then scan(data,0,{}) end
    end
   end
  end)
  pcall(function()
   local playerGui=LocalPlayer:FindFirstChildOfClass("PlayerGui"); if not playerGui then return end
   for _,imageObject in ipairs(playerGui:GetDescendants()) do
    if imageObject:IsA("ImageLabel") or imageObject:IsA("ImageButton") then
     local image=normalizeImage(imageObject.Image)
     if image then
      local pathText=string.lower(imageObject:GetFullName()):gsub("[^%w]","")
      for _,it in ipairs(items) do local key=string.lower(it.Name):gsub("[^%w]",""); if key~="" and pathText:find(key,1,true) then assignItemImage(it.Name,image) end end
     end
    end
   end
  end)
   local lastLiveIconScan=0
   local function refreshLiveInventoryImages()
    if os.clock()-lastLiveIconScan<1.5 then return end
    lastLiveIconScan=os.clock()
    pcall(function()
     local playerGui=LocalPlayer:FindFirstChildOfClass("PlayerGui")
     if not playerGui then return end
     for _,imageObject in ipairs(playerGui:GetDescendants()) do
      if imageObject:IsA("ImageLabel") or imageObject:IsA("ImageButton") then
       local image=normalizeImage(imageObject.Image)
       if image then
        local parts={}
        local node=imageObject
        local depth=0
        while node and node~=playerGui and depth<10 do
         table.insert(parts,string.lower(node.Name))
         if node:IsA("TextLabel") or node:IsA("TextButton") or node:IsA("TextBox") then table.insert(parts,string.lower(tostring(node.Text or ""))) end
         node=node.Parent
         depth+=1
        end
        local pathText=table.concat(parts," "):gsub("[^%w]","")
        for _,it in ipairs(items) do
         local key=string.lower(it.Name):gsub("[^%w]","")
         if key~="" and pathText:find(key,1,true) then assignItemImage(it.Name,image) end
        end
       end
      end
     end
    end)
   end
   local lastItemCardScan=0
   local function scanItemCardImages()
    if os.clock()-lastItemCardScan<1.5 then return end
    lastItemCardScan=os.clock()
    pcall(function()
     local playerGui=LocalPlayer:FindFirstChildOfClass("PlayerGui")
     if not playerGui then return end
     for _,container in ipairs(playerGui:GetDescendants()) do
      if container:IsA("ImageButton") or container:IsA("TextButton") or container:IsA("Frame") then
       local context=string.lower(container.Name)
       local candidateImages={}
       for _,child in ipairs(container:GetChildren()) do
        if child:IsA("TextLabel") or child:IsA("TextButton") then context=context.." "..string.lower(tostring(child.Text or "")) end
        if child:IsA("ImageLabel") or child:IsA("ImageButton") then
         local image=normalizeImage(child.Image)
         if image then table.insert(candidateImages,image) end
        end
       end
       local normalizedContext=context:gsub("[^%w]","")
       for _,it in ipairs(items) do
        local key=string.lower(it.Name):gsub("[^%w]","")
        if key~="" and normalizedContext:find(key,1,true) and #candidateImages>0 then assignItemImage(it.Name,candidateImages[1]) end
       end
      end
     end
    end)
   end
   local imageCount=0
   for _,it in ipairs(items) do if images[it.Name] then imageCount+=1 end end
   intro.Text="Visual-only preview • "..tostring(imageCount).."/"..tostring(#items).." item icons found"
   local function updateIconStatus()
    local count=0
    for _,item in ipairs(items) do if images[item.Name] then count+=1 end end
    intro.Text="Visual-only preview • "..tostring(count).."/"..tostring(#items).." item icons found"
   end
     local search=Instance.new("TextBox"); search.Size=UDim2.new(1,-5,0,32); search.BackgroundColor3=Color3.fromRGB(12,16,27); search.PlaceholderText="Search Godly, Ancient, or Unique items"; search.Text=""; search.ClearTextOnFocus=false; search.TextColor3=Color3.new(1,1,1); search.Font=Enum.Font.Gotham; search.TextSize=10; search.Parent=page
  local list=Instance.new("ScrollingFrame"); list.Size=UDim2.new(1,-5,0,175); list.BackgroundColor3=Color3.fromRGB(7,10,18); list.BorderSizePixel=0; list.ScrollBarThickness=5; list.AutomaticCanvasSize=Enum.AutomaticSize.Y; list.CanvasSize=UDim2.new(); list.Parent=page
  local grid=Instance.new("UIGridLayout"); grid.CellSize=UDim2.new(.48,0,0,68); grid.CellPadding=UDim2.fromOffset(5,5); grid.Parent=list
  local detail=Instance.new("Frame"); detail.Size=UDim2.new(1,-5,0,105); detail.BackgroundColor3=Color3.fromRGB(12,16,27); detail.Visible=false; detail.Parent=page
  local pic=Instance.new("ImageLabel"); pic.Size=UDim2.fromOffset(68,68); pic.Position=UDim2.fromOffset(8,18); pic.BackgroundTransparency=1; pic.ScaleType=Enum.ScaleType.Fit; pic.Parent=detail
  local fallback=Instance.new("TextLabel"); fallback.Size=pic.Size; fallback.Position=pic.Position; fallback.BackgroundColor3=Color3.fromRGB(34,20,35); fallback.Text="MM2"; fallback.TextColor3=Color3.fromRGB(255,100,130); fallback.Font=Enum.Font.GothamBlack; fallback.TextSize=15; fallback.Parent=detail
  local info=Instance.new("TextLabel"); info.Size=UDim2.new(1,-88,0,54); info.Position=UDim2.fromOffset(82,6); info.BackgroundTransparency=1; info.TextColor3=Color3.new(1,1,1); info.Font=Enum.Font.GothamBold; info.TextSize=9; info.TextWrapped=true; info.Parent=detail
  local add=Instance.new("TextButton"); add.Size=UDim2.new(1,-90,0,28); add.Position=UDim2.new(0,82,1,-34); add.BackgroundColor3=Color3.fromRGB(185,12,43); add.Text="ADD TO VISUAL INVENTORY"; add.TextColor3=Color3.new(1,1,1); add.Font=Enum.Font.GothamBold; add.TextSize=8; add.Parent=detail
  local invTitle=Instance.new("TextLabel"); invTitle.Size=UDim2.new(1,-5,0,20); invTitle.BackgroundTransparency=1; invTitle.Text="VISUAL INVENTORY PREVIEW • 0 ITEMS"; invTitle.TextColor3=Color3.fromRGB(255,90,125); invTitle.Font=Enum.Font.GothamBlack; invTitle.TextSize=8; invTitle.Parent=page
  local inv=Instance.new("ScrollingFrame"); inv.Name="VisualInventoryList"; inv.Size=UDim2.new(1,-5,0,88); inv.BackgroundColor3=Color3.fromRGB(7,10,18); inv.BorderSizePixel=0; inv.Active=true; inv.ScrollingEnabled=true; inv.ScrollBarThickness=5; inv.AutomaticCanvasSize=Enum.AutomaticSize.Y; inv.CanvasSize=UDim2.new(); inv.Parent=page
  local layout=Instance.new("UIListLayout"); layout.Padding=UDim.new(0,3); layout.SortOrder=Enum.SortOrder.LayoutOrder; layout.Parent=inv
  local selected,added=nil,{}
  local function findMM2InventoryHost()
   local playerGui=LocalPlayer:FindFirstChildOfClass("PlayerGui")
   if not playerGui then return nil end
   local candidates={}
   for _,obj in ipairs(playerGui:GetDescendants()) do
    if obj:IsA("ScrollingFrame") or obj:IsA("Frame") then
     local name=string.lower(obj.Name); local score=0; local ancestor=obj.Parent; local depth=0; local hasInventoryAncestor=name:find("inventory",1,true)~=nil
     while ancestor and ancestor~=playerGui and depth<8 do
      local ancestorName=string.lower(ancestor.Name)
      if ancestorName:find("inventory",1,true) then score+=18; hasInventoryAncestor=true end
      if ancestorName:find("item",1,true) or ancestorName:find("weapon",1,true) then score+=5 end
      ancestor=ancestor.Parent; depth+=1
     end
     if name=="items" or name=="itemlist" or name=="itemcontainer" or name=="inventoryitems" then score+=24 end
     if name:find("inventory",1,true) then score+=12 end
     if name:find("item",1,true) or name:find("weapon",1,true) then score+=8 end
     if obj:IsA("ScrollingFrame") then score+=8 end
     if obj:FindFirstChildOfClass("UIGridLayout") then score+=25 end
     local buttonCount=0
     for _,child in ipairs(obj:GetChildren()) do if child:IsA("ImageButton") or child:IsA("TextButton") then buttonCount+=1 end end
     score+=math.min(buttonCount,12)
     local hasItemLayout=obj:FindFirstChildOfClass("UIGridLayout")~=nil or buttonCount>0
     if hasInventoryAncestor and hasItemLayout and obj.Visible and obj.AbsoluteSize.X>40 and obj.AbsoluteSize.Y>30 and score>0 then table.insert(candidates,{Object=obj,Score=score}) end
    end
   end
   table.sort(candidates,function(a,b) return a.Score>b.Score end)
   return candidates[1] and candidates[1].Object or nil
  end
  local function addToMM2InventoryPreview(it)
   local host=findMM2InventoryHost()
   if not host then return false,"Open MM2's Inventory first; no inventory item grid was found" end
   local key="WindTurfVisual_"..tostring(it.Name):gsub("%W","_")
   if host:FindFirstChild(key) then return true,"Already shown in MM2 inventory" end
   local grid=host:FindFirstChildOfClass("UIGridLayout")
   local tile=Instance.new("ImageButton")
   tile.Name=key
   tile.AutoButtonColor=false
   tile.BackgroundColor3=Color3.fromRGB(24,27,39)
   tile.BorderSizePixel=0
   tile.Image=images[it.Name] or ""
   tile.ImageTransparency=0
   tile.Visible=true
   tile.Parent=host
   if grid then
    tile.Size=grid.CellSize
    tile.LayoutOrder=100000+#host:GetChildren()
   else
    local template
    for _,child in ipairs(host:GetChildren()) do
     if child:IsA("GuiButton") and child.Visible then template=child break end
    end
    tile.Size=template and template.Size or UDim2.new(0,76,0,86)
   end
   local corner=Instance.new("UICorner")
   corner.CornerRadius=UDim.new(0,6)
   corner.Parent=tile
   if images[it.Name] then
    local image=Instance.new("ImageLabel")
    image.Name="WindTurfVisualIcon"
    image.Size=UDim2.new(1,-8,1,-28)
    image.Position=UDim2.fromOffset(4,4)
    image.BackgroundTransparency=1
    image.Image=images[it.Name]
    image.ImageTransparency=0
    image.Visible=true
    image.ScaleType=Enum.ScaleType.Fit
    image.Parent=tile
   else
    local fallback=Instance.new("TextLabel")
    fallback.Size=UDim2.new(1,-6,1,-28)
    fallback.Position=UDim2.fromOffset(3,3)
    fallback.BackgroundTransparency=1
    fallback.Text=it.Type=="Gun" and "GUN" or "KNIFE"
    fallback.TextColor3=Color3.fromRGB(255,105,135)
    fallback.Font=Enum.Font.GothamBlack
    fallback.TextSize=13
    fallback.Parent=tile
   end
   local label=Instance.new("TextLabel")
   label.Name="WindTurfVisualName"
   label.Size=UDim2.new(1,-4,0,24)
   label.Position=UDim2.new(0,2,1,-25)
   label.BackgroundColor3=Color3.fromRGB(8,10,18)
   label.BackgroundTransparency=0.12
   label.Text=it.Name
   label.TextColor3=Color3.new(1,1,1)
   label.Font=Enum.Font.GothamBold
   label.TextSize=8
   label.TextWrapped=true
   label.Parent=tile
   if host:IsA("ScrollingFrame") then
    local contentLayout=host:FindFirstChildOfClass("UIGridLayout")
        or host:FindFirstChildOfClass("UIListLayout")
    if contentLayout then
     host.CanvasSize=UDim2.new(0,math.max(host.AbsoluteSize.X,contentLayout.AbsoluteContentSize.X+8),0,
        math.max(host.AbsoluteSize.Y,contentLayout.AbsoluteContentSize.Y+8))
    end
   end
   return true,"Visual-only tile added to MM2's open inventory"
  end
   local function choose(it)
    refreshLiveInventoryImages()
    scanItemCardImages()
    updateIconStatus()
    selected=it
    detail.Visible=true
    info.Text=it.Name.."\n"..it.Rarity.." • "..it.Type..(it.Added and ("\nAdded: "..it.Added) or "")
    pic.Image=images[it.Name] or ""
    pic.ImageTransparency=0
    pic.Visible=images[it.Name]~=nil
    fallback.Visible=images[it.Name]==nil
   end
local function rebuild()
    refreshLiveInventoryImages()
    scanItemCardImages()
    updateIconStatus()
   for _,v in ipairs(list:GetChildren()) do if v:IsA("GuiButton") or v.Name=="NoMatch" then v:Destroy() end end
   local q=string.lower(search.Text); local count=0
   for _,it in ipairs(items) do if q=="" or string.find(string.lower(it.Name),q,1,true) or string.find(string.lower(it.Rarity),q,1,true) then count+=1
    local b=Instance.new("TextButton"); b.BackgroundColor3=Color3.fromRGB(15,18,29); b.Text=""; b.LayoutOrder=count; b.Parent=list
    local im=Instance.new("ImageLabel"); im.Size=UDim2.fromOffset(42,42); im.Position=UDim2.fromOffset(5,13); im.BackgroundTransparency=1; im.ScaleType=Enum.ScaleType.Fit; im.Image=images[it.Name] or ""; im.ImageTransparency=0; im.Visible=images[it.Name]~=nil; im.Parent=b
    local ph=Instance.new("TextLabel"); ph.Size=im.Size; ph.Position=im.Position; ph.BackgroundColor3=Color3.fromRGB(34,20,35); ph.Text=it.Type=="Gun" and "GUN" or "KNIFE"; ph.TextColor3=Color3.fromRGB(255,100,130); ph.Font=Enum.Font.GothamBlack; ph.TextSize=8; ph.Visible=images[it.Name]==nil; ph.Parent=b
    local nm=Instance.new("TextLabel"); nm.Size=UDim2.new(1,-52,0,32); nm.Position=UDim2.fromOffset(52,5); nm.BackgroundTransparency=1; nm.Text=it.Name; nm.TextColor3=Color3.new(1,1,1); nm.Font=Enum.Font.GothamBold; nm.TextSize=8; nm.TextWrapped=true; nm.Parent=b
    local rr=Instance.new("TextLabel"); rr.Size=UDim2.new(1,-52,0,18); rr.Position=UDim2.fromOffset(52,42); rr.BackgroundTransparency=1; rr.Text=it.Rarity.." • "..it.Type; rr.TextColor3=Color3.fromRGB(225,105,185); rr.Font=Enum.Font.Gotham; rr.TextSize=7; rr.Parent=b
    b.MouseButton1Click:Connect(function() choose(it) end)
   end end
   list.CanvasPosition=Vector2.zero
   if count==0 then local e=Instance.new("TextLabel"); e.Name="NoMatch"; e.Size=UDim2.new(1,-8,0,30); e.BackgroundTransparency=1; e.Text="No matching items"; e.TextColor3=Color3.new(1,1,1); e.Parent=list end
  end
   add.MouseButton1Click:Connect(function()
    if not selected then return end
    local alreadyPreviewed=added[selected.Name]==true
    local callOk,addedToMM2,detailMessage=pcall(addToMM2InventoryPreview,selected)
    local ok=callOk and addedToMM2==true
    if not callOk then detailMessage="MM2 inventory preview error: "..tostring(addedToMM2) end
    if alreadyPreviewed then
     if ok then
      notify("Spawner","Visual item also added to the open MM2 inventory. Real inventory unchanged.",4)
     else
      notify("Spawner",tostring(detailMessage or "Open the MM2 inventory panel and try again."),4)
     end
     return
    end
    added[selected.Name]=true
    local row=Instance.new("TextLabel")
    row.Name="PreviewItem_"..tostring(selected.Name):gsub("%W","_")
    row.Size=UDim2.new(1,-8,0,31)
    row.BackgroundColor3=Color3.fromRGB(16,20,31)
    row.BorderSizePixel=0
    row.LayoutOrder=#inv:GetChildren()+1
    row.Text="  "..selected.Name.."  •  "..selected.Rarity.."  •  "..selected.Type.."  •  VISUAL ONLY"
    row.TextColor3=Color3.new(1,1,1)
    row.Font=Enum.Font.GothamSemibold
    row.TextSize=8
    row.TextXAlignment=Enum.TextXAlignment.Left
    row.Parent=inv
    if images[selected.Name] then
     row.Text="     "..selected.Name.."  •  "..selected.Rarity.."  •  "..selected.Type.."  •  VISUAL ONLY"
     local rowIcon=Instance.new("ImageLabel")
     rowIcon.Name="VisualPreviewIcon"
     rowIcon.Size=UDim2.fromOffset(25,25)
     rowIcon.Position=UDim2.fromOffset(3,3)
     rowIcon.BackgroundTransparency=1
     rowIcon.Image=images[selected.Name]
     rowIcon.ImageTransparency=0
     rowIcon.ScaleType=Enum.ScaleType.Fit
     rowIcon.Parent=row
    end
    local rowCorner=Instance.new("UICorner")
    rowCorner.CornerRadius=UDim.new(0,5)
    rowCorner.Parent=row
    local n=0
    for _ in pairs(added) do n+=1 end
    invTitle.Text="VISUAL INVENTORY PREVIEW • "..n.." ITEMS"
    task.defer(function()
     if inv and inv.Parent then
      inv.CanvasPosition=Vector2.new(0,math.max(0,inv.AbsoluteCanvasSize.Y-inv.AbsoluteSize.Y))
     end
    end)
    notify("Spawner",ok and (detailMessage..". Real inventory unchanged.") or ("Added to WindTurf visual preview. "..tostring(detailMessage or "MM2 inventory panel was unavailable")..". Real inventory unchanged."),4)
   end)
   search:GetPropertyChangedSignal("Text"):Connect(rebuild); rebuild()
 end
end

--// NOTES / PATCH NOTES PAGE
--//==============================================================
do
    local page = Pages.Notes
    section(page, "WINDTURF / NOTES & CREDITS")

    local function noteCard(heading, body, height)
        local card = Instance.new("Frame")
        card.Size = UDim2.new(1, -5, 0, height)
        card.BackgroundColor3 = Color3.fromRGB(8, 13, 27)
        card.BorderSizePixel = 0
        card.Parent = page
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 8)
        corner.Parent = card

        local title = Instance.new("TextLabel")
        title.Size = UDim2.new(1, -18, 0, 20)
        title.Position = UDim2.fromOffset(9, 5)
        title.BackgroundTransparency = 1
        title.Text = heading
        title.TextColor3 = CONFIG.AccentBright
        title.Font = Enum.Font.GothamBold
        title.TextSize = 9
        title.TextXAlignment = Enum.TextXAlignment.Left
        title.Parent = card

        local content = Instance.new("TextLabel")
        content.Size = UDim2.new(1, -18, 1, -31)
        content.Position = UDim2.fromOffset(9, 26)
        content.BackgroundTransparency = 1
        content.Text = body
        content.TextColor3 = Color3.fromRGB(190, 199, 220)
        content.Font = Enum.Font.Gotham
        content.TextSize = 8
        content.TextWrapped = true
        content.TextYAlignment = Enum.TextYAlignment.Top
        content.TextXAlignment = Enum.TextXAlignment.Left
        content.Parent = card
    end

    noteCard(
        "THANK YOU / TESTERS",
        "Thank you to the following users for testing this script: WindTurf and lvliaqqt.",
        62
    )
    noteCard(
        "DEVELOPMENT NOTICE",
        "Thank you for testing the script. It is still being developed, so some features may be slow or may not work as expected. I appreciate your patience. Use the Suggestions tab to share feature requests or report issues.",
        104
    )
    noteCard(
        "ROLL / FEEDBACK",
        "the roll could override your current animation pack if it does I am still currently setting up the suggestions with a discord webhook so feel free to tell me if you find any issues",
        82
    )
    noteCard(
        "SPAWNER / IMPORTANT",
        "The spawner adds selected item previews to the script visual inventory only. It cannot grant, equip, trade, or change real MM2 inventory items.",
        82
    )
    noteCard(
        "CURRENT BUILD",
        "v9.7 Blue UI • Supported Games + Home Teleport\nThe Coins tab marks detected MM2 coins visually. The Spawner tab is a visual preview only; it does not grant, remove, trade, or equip real items. Some features depend on the game and executor APIs and may not work in every experience.",
        91
    )
end

--//==============================================================
--// SUGGESTIONS PAGE
--//==============================================================
do
    local page = Pages.Suggestions
    section(page, "SEND A FEATURE SUGGESTION")

    local explanation = Instance.new("TextLabel")
    explanation.Size = UDim2.new(1, -5, 0, 52)
    explanation.BackgroundColor3 = Color3.fromRGB(8, 13, 27)
    explanation.BorderSizePixel = 0
    explanation.Text = "Write your idea below, then tap Send Suggestion to post it to WindTurf (shares your text, username, UserId and game), or Copy Suggestion to send it yourself. Nothing is sent until you tap Send."
    explanation.TextColor3 = Color3.fromRGB(170, 185, 215)
    explanation.Font = Enum.Font.Gotham
    explanation.TextSize = 8
    explanation.TextWrapped = true
    explanation.Parent = page
    local explanationCorner = Instance.new("UICorner")
    explanationCorner.CornerRadius = UDim.new(0, 8)
    explanationCorner.Parent = explanation

    local suggestionBox = Instance.new("TextBox")
    suggestionBox.Name = "SuggestionInput"
    suggestionBox.Size = UDim2.new(1, -5, 0, 112)
    suggestionBox.BackgroundColor3 = Color3.fromRGB(7, 10, 20)
    suggestionBox.BorderSizePixel = 0
    suggestionBox.ClearTextOnFocus = false
    suggestionBox.MultiLine = true
    suggestionBox.TextWrapped = true
    suggestionBox.TextXAlignment = Enum.TextXAlignment.Left
    suggestionBox.TextYAlignment = Enum.TextYAlignment.Top
    suggestionBox.PlaceholderText = "Type your feature idea or bug report here..."
    suggestionBox.PlaceholderColor3 = Color3.fromRGB(105, 115, 140)
    suggestionBox.Text = ""
    suggestionBox.TextColor3 = Color3.fromRGB(235, 240, 255)
    suggestionBox.Font = Enum.Font.Gotham
    suggestionBox.TextSize = 9
    suggestionBox.Parent = page
    local suggestionCorner = Instance.new("UICorner")
    suggestionCorner.CornerRadius = UDim.new(0, 8)
    suggestionCorner.Parent = suggestionBox
    local suggestionPadding = Instance.new("UIPadding")
    suggestionPadding.PaddingTop = UDim.new(0, 8)
    suggestionPadding.PaddingBottom = UDim.new(0, 8)
    suggestionPadding.PaddingLeft = UDim.new(0, 8)
    suggestionPadding.PaddingRight = UDim.new(0, 8)
    suggestionPadding.Parent = suggestionBox

    local status = Instance.new("TextLabel")
    status.Size = UDim2.new(1, -5, 0, 28)
    status.BackgroundTransparency = 1
    status.Text = "STATUS: READY"
    status.TextColor3 = CONFIG.AccentBright
    status.Font = Enum.Font.GothamBold
    status.TextSize = 8
    status.TextXAlignment = Enum.TextXAlignment.Left
    status.Parent = page

    local function copySuggestion()
        local message = tostring(suggestionBox.Text or "")
        message = message:gsub("^%s+", ""):gsub("%s+$", "")
        if message == "" then
            status.Text = "STATUS: TYPE A SUGGESTION FIRST"
            notify("Suggestions", "Type a suggestion before copying it.", 3)
            return
        end

        local payload = "[WindTurf Suggestion]\nFrom: " .. tostring(LocalPlayer.Name)
            .. "\nUserId: " .. tostring(LocalPlayer.UserId)
            .. "\nGame: " .. tostring(game.Name)
            .. "\nPlaceId: " .. tostring(game.PlaceId)
            .. "\n\n" .. message

        local copied = false
        local clipboardFunctions = { "setclipboard", "toclipboard", "set_clipboard" }
        for _, functionName in ipairs(clipboardFunctions) do
            local clipboardFunction = ENV[functionName] or _G[functionName]
            if type(clipboardFunction) == "function" then
                local ok = pcall(clipboardFunction, payload)
                if ok then
                    copied = true
                    break
                end
            end
        end

        if copied then
            status.Text = "STATUS: COPIED — PASTE AND SEND TO WINDTURF"
            notify("Suggestions", "Suggestion copied. Paste it into a message to WindTurf.", 4)
        else
            status.Text = "STATUS: CLIPBOARD API UNAVAILABLE — SELECT AND COPY THE TEXT MANUALLY"
            suggestionBox.Text = payload
            notify("Suggestions", "Clipboard is unavailable. Your formatted suggestion is in the text box; copy it manually.", 5)
        end
    end

    button(
        page,
        "Copy Suggestion",
        "Copy your suggestion with your username and game details.",
        copySuggestion
    )

    local lastSend = 0
    local SEND_COOLDOWN = 30
    local MAX_CHARS = 1800

    local function getRequestFunction()
        return (syn and syn.request) or (http and http.request) or http_request
            or request or (fluxus and fluxus.request)
    end

    local function sendSuggestion()
        local message = tostring(suggestionBox.Text or "")
        message = message:gsub("^%s+", ""):gsub("%s+$", "")
        if message == "" then
            status.Text = "STATUS: TYPE A SUGGESTION FIRST"
            notify("Suggestions", "Type a suggestion before sending it.", 3)
            return
        end

        local url = tostring(CONFIG.SuggestionWebhookUrl or "")
        if url == "" then
            status.Text = "STATUS: SENDING NOT SET UP — USE COPY SUGGESTION"
            notify("Suggestions", "Sending isn't set up in this build. Use Copy Suggestion instead.", 4)
            return
        end

        local waitLeft = SEND_COOLDOWN - (os.clock() - lastSend)
        if lastSend > 0 and waitLeft > 0 then
            status.Text = "STATUS: PLEASE WAIT " .. math.ceil(waitLeft) .. "s BEFORE SENDING AGAIN"
            return
        end

        local requestFunction = getRequestFunction()
        if not requestFunction then
            status.Text = "STATUS: THIS EXECUTOR HAS NO HTTP REQUEST FUNCTION — USE COPY"
            notify("Suggestions", "Your executor can't send web requests. Use Copy Suggestion instead.", 5)
            return
        end

        -- Keep the text within Discord's limits without cutting a character in half.
        if #message > MAX_CHARS then
            local okCut, cut = pcall(utf8.offset, message, MAX_CHARS + 1)
            message = message:sub(1, (okCut and cut or (MAX_CHARS + 1)) - 1) .. "…"
        end

        lastSend = os.clock()
        status.Text = "STATUS: SENDING..."

        task.spawn(function()
            local okBody, body = pcall(function()
                return HttpService:JSONEncode({
                    username = "WindTurf Suggestions",
                    allowed_mentions = { parse = {} },
                    embeds = {{
                        title = "New Suggestion",
                        description = message,
                        color = 0xFF1C3A,
                        fields = {
                            { name = "From", value = tostring(LocalPlayer.Name), inline = true },
                            { name = "UserId", value = tostring(LocalPlayer.UserId), inline = true },
                            { name = "PlaceId", value = tostring(game.PlaceId), inline = true },
                            { name = "Game", value = string.sub(tostring(game.Name), 1, 200), inline = false },
                        },
                        timestamp = (pcall(os.date, "!%Y-%m-%dT%H:%M:%SZ") and os.date("!%Y-%m-%dT%H:%M:%SZ")) or nil,
                    }},
                })
            end)

            if not okBody then
                status.Text = "STATUS: COULD NOT BUILD THE MESSAGE — USE COPY SUGGESTION"
                lastSend = 0
                return
            end

            local okReq, response = pcall(requestFunction, {
                Url = url,
                Method = "POST",
                Headers = { ["Content-Type"] = "application/json" },
                Body = body,
            })

            local code = okReq and type(response) == "table" and tonumber(response.StatusCode) or nil
            local success = okReq and type(response) == "table"
                and (response.Success == true or (code ~= nil and code >= 200 and code < 300))

            if success then
                status.Text = "STATUS: SENT — THANK YOU!"
                notify("Suggestions", "Suggestion sent to WindTurf. Thank you!", 4)
                suggestionBox.Text = ""
            else
                lastSend = 0
                status.Text = "STATUS: SEND FAILED" .. (code and (" (HTTP " .. code .. ")") or "") .. " — USE COPY SUGGESTION"
                notify("Suggestions", "Couldn't send it. Use Copy Suggestion instead.", 5)
            end
        end)
    end

    button(
        page,
        "Send Suggestion",
        "Send your suggestion straight to WindTurf (includes your username, UserId and game).",
        sendSuggestion
    )
    button(
        page,
        "Clear Suggestion",
        "Clear the suggestion text box.",
        function()
            suggestionBox.Text = ""
            status.Text = "STATUS: READY"
        end
    )
end


--//==============================================================
local DANGER_RADIUS, SAFE_COIN_RADIUS
local DetectionHistory = type(State.DetectionHistory)=="table" and State.DetectionHistory or {}

--// v9.4 ADDITIONS: SMART FARM / DETECTION HISTORY / CUSTOMIZATION
--//==============================================================
do
    local page = Pages.Autofarm
    section(page, "SMART AUTOFARM")
    local farmInfo = Instance.new("TextLabel")
    farmInfo.Size = UDim2.new(1,-5,0,42)
    farmInfo.BackgroundTransparency = 1
    farmInfo.Text = "Uses safe path waypoints with short local PivotTo steps instead of MoveTo walking. Server authority may still reject or correct client movement."
    farmInfo.TextColor3 = Color3.fromRGB(155,168,194)
    farmInfo.Font = Enum.Font.Gotham
    farmInfo.TextSize = 8
    farmInfo.TextWrapped = true
    farmInfo.TextXAlignment = Enum.TextXAlignment.Left
    farmInfo.Parent = page
    toggle(page,"Auto Farm Coins","Walk to verified safe coin targets while Innocent.","AutoFarm",function(enabled)
        if not enabled and Humanoid and RootPart then
            pcall(function() Humanoid:MoveTo(RootPart.Position); Humanoid:Move(Vector3.zero) end)
        end
    end)
    slider(page,"Threat Avoidance Radius","Pause farming when a detected threat is within this distance.","FarmDangerRadius",35,140,5,function(v) DANGER_RADIUS=v end)
    slider(page,"Safe Route Clearance","Reject routes passing too close to threats.","FarmSafeRadius",40,160,5,function(v) SAFE_COIN_RADIUS=v end)
    slider(page,"Candidate Routes","Maximum coin candidates considered per selection.","FarmCandidateLimit",2,20,1,function(v) _WT.FARM_CANDIDATE_LIMIT=v end)
    slider(page,"Teleport Step Delay","Pause between local waypoint teleports (lower is faster).","FarmTeleportDelay",1,30,1,function(v) State.FarmTeleportDelay=v end)
    slider(page,"Maximum Teleport Step","Recalculate if path waypoints are unusually far apart.","FarmTeleportStepLimit",5,120,5,function(v) State.FarmTeleportStepLimit=v end)
    toggle(page,"Prefer Shortest Safe Route","Choose the shortest safe path instead of relying on the default coin scoring.","FarmPreferShortPath")
    button(page,"Pause Autofarm","Stop movement immediately without clearing saved settings.",function()
        State.AutoFarm=false
        if Humanoid and RootPart then pcall(function() Humanoid:MoveTo(RootPart.Position); Humanoid:Move(Vector3.zero) end) end
        pcall(savePersistentData)
        notify("Autofarm","Paused.",2)
    end)
    button(page,"Reset Farm Tuning","Restore conservative default path and threat settings.",function()
        State.FarmDangerRadius=65; State.FarmSafeRadius=72; State.FarmCandidateLimit=8; State.FarmPreferShortPath=true; State.FarmTeleportDelay=1; State.FarmTeleportStepLimit=45
        DANGER_RADIUS=65; SAFE_COIN_RADIUS=72; _WT.FARM_CANDIDATE_LIMIT=8
        pcall(savePersistentData)
        notify("Autofarm","Farm tuning reset.",2)
    end)
end

do
    local page = Pages.DetectionHistory
    section(page,"DETECTION HISTORY")
    local info = Instance.new("TextLabel")
    info.Size=UDim2.new(1,-5,0,34); info.BackgroundTransparency=1
    info.Text="Local-only record of Hacker Hunter flags. A detection is a suspicion signal, not proof of cheating."
    info.TextColor3=Color3.fromRGB(150,165,192); info.Font=Enum.Font.Gotham; info.TextSize=8
    info.TextWrapped=true; info.TextXAlignment=Enum.TextXAlignment.Left; info.Parent=page
    local list = Instance.new("Frame")
    list.Name="DetectionHistoryList"; list.Size=UDim2.new(1,-5,0,10); list.AutomaticSize=Enum.AutomaticSize.Y
    list.BackgroundTransparency=1; list.Parent=page
    local layout=Instance.new("UIListLayout"); layout.Padding=UDim.new(0,5); layout.SortOrder=Enum.SortOrder.LayoutOrder; layout.Parent=list
    local function refreshHistory()
        for _,child in ipairs(list:GetChildren()) do if child:IsA("GuiObject") and child~=layout then child:Destroy() end end
        if #DetectionHistory==0 then
            local empty=Instance.new("TextLabel"); empty.Size=UDim2.new(1,0,0,32); empty.BackgroundTransparency=1
            empty.Text="No detections recorded this session."; empty.TextColor3=Color3.fromRGB(135,145,168)
            empty.Font=Enum.Font.Gotham; empty.TextSize=8; empty.Parent=list
            return
        end
        for i=1,math.min(#DetectionHistory,60) do
            local item=DetectionHistory[i]
            local row=Instance.new("TextLabel"); row.Name="Detection_"..i
            row.Size=UDim2.new(1,0,0,42); row.BackgroundColor3=Color3.fromRGB(10,13,23)
            row.BorderSizePixel=0; row.TextXAlignment=Enum.TextXAlignment.Left; row.TextYAlignment=Enum.TextYAlignment.Center
            local stamp=os.date("%H:%M:%S",tonumber(item.Timestamp) or os.time())
            row.Text=string.format("  %s  •  %s\n  %s | %s | %d%% confidence",stamp,tostring(item.Name),tostring(item.Source),tostring(item.Reason),math.floor((tonumber(item.Confidence) or 0)*100))
            row.TextColor3=Color3.fromRGB(218,225,240); row.Font=Enum.Font.Gotham; row.TextSize=7; row.Parent=list
            local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,7); c.Parent=row
        end
    end
    _WT.RefreshDetectionHistory=refreshHistory
    button(page,"Refresh History","Rebuild the local detection list.",refreshHistory)
    button(page,"Clear History","Clear all locally recorded detections.",function()
        table.clear(DetectionHistory); refreshHistory(); notify("Detection History","History cleared.",2)
    end)
    refreshHistory()
end

do
    local page=Pages.Customization
    section(page,"MENU APPEARANCE")
    local note=Instance.new("TextLabel"); note.Size=UDim2.new(1,-5,0,38); note.BackgroundTransparency=1
    note.Text="Changes apply only inside the WindTurf menu. No full-screen wallpaper or gameplay overlay is created."
    note.TextColor3=Color3.fromRGB(150,165,192); note.Font=Enum.Font.Gotham; note.TextSize=8; note.TextWrapped=true
    note.TextXAlignment=Enum.TextXAlignment.Left; note.Parent=page

    local function makeInput(title,placeholder,defaultText,callback)
        local holder=Instance.new("Frame"); holder.Size=UDim2.new(1,-5,0,48); holder.BackgroundColor3=Color3.fromRGB(9,12,21); holder.BorderSizePixel=0; holder.Parent=page
        local label=Instance.new("TextLabel"); label.Size=UDim2.new(.42,0,1,0); label.Position=UDim2.fromOffset(9,0); label.BackgroundTransparency=1
        label.Text=title; label.TextColor3=Color3.fromRGB(220,226,240); label.Font=Enum.Font.GothamSemibold; label.TextSize=8; label.TextXAlignment=Enum.TextXAlignment.Left; label.Parent=holder
        local box=Instance.new("TextBox"); box.Size=UDim2.new(.54,-8,0,30); box.Position=UDim2.new(.44,0,.5,-15); box.BackgroundColor3=Color3.fromRGB(20,24,37)
        box.BorderSizePixel=0; box.Text=defaultText or ""; box.PlaceholderText=placeholder or ""; box.TextColor3=Color3.fromRGB(245,247,255)
        box.PlaceholderColor3=Color3.fromRGB(120,130,150); box.Font=Enum.Font.Gotham; box.TextSize=8; box.ClearTextOnFocus=false; box.Parent=holder
        local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,6); c.Parent=box
        box.FocusLost:Connect(function(enter) if enter and callback then callback(box.Text) end end)
        return box
    end
    local function hexColor(value)
        local h=tostring(value or ""):gsub("#",""):gsub("%s","")
        if #h~=6 or not h:match("^%x%x%x%x%x%x$") then return nil end
        local n=tonumber(h,16); return Color3.fromRGB(math.floor(n/65536),math.floor(n/256)%256,n%256),string.upper(h)
    end
    local HOLIDAY_IMAGE_URL = "https://images.unsplash.com/photo-1749571378053-1bb2a96613bc?auto=format&fit=crop&fm=jpg&ixlib=rb-4.1.0&q=68&w=1600"
    local HOLIDAY_IMAGE_FILE = "WindTurf_Holiday_Foliage.jpg"
    local function loadHolidayBackground()
        if not HolidayBackgroundImage then return false end
        local assetGetter = getcustomasset or getsynasset
        if type(assetGetter) ~= "function" then
            notify("Holiday Background","This executor does not expose getcustomasset/getsynasset.",4)
            return false
        end
        local fileReady=false
        if type(isfile)=="function" then pcall(function() fileReady=isfile(HOLIDAY_IMAGE_FILE) end) end
        if not fileReady and type(readfile)=="function" then pcall(function() local cached=readfile(HOLIDAY_IMAGE_FILE); fileReady=type(cached)=="string" and #cached>1000 end) end
        if not fileReady then
            if type(writefile)~="function" then notify("Holiday Background","This executor needs writefile plus getcustomasset/getsynasset for photo backgrounds.",4); return false end
            local body
            local requestFunction=request or http_request
            if not requestFunction and type(syn)=="table" then requestFunction=syn.request end
            if type(requestFunction)=="function" then
                local ok,response=pcall(requestFunction,{Url=HOLIDAY_IMAGE_URL,Method="GET"})
                if ok and type(response)=="table" and type(response.Body)=="string" then body=response.Body end
            end
            if not body then local ok,result=pcall(function() return game:HttpGet(HOLIDAY_IMAGE_URL) end); if ok and type(result)=="string" then body=result end end
            if not body or #body<1000 then notify("Holiday Background","Photo download failed. Check executor HTTP permissions and connection.",4); return false end
            local wrote=pcall(function() writefile(HOLIDAY_IMAGE_FILE,body) end)
            if not wrote then notify("Holiday Background","Could not save the photo in executor storage.",4); return false end
        end
        local ok, asset = pcall(function() return assetGetter(HOLIDAY_IMAGE_FILE) end)
        if not ok or type(asset) ~= "string" then
            notify("Holiday Background","The downloaded photo could not be loaded as a local image.",4)
            return false
        end
        HolidayBackgroundImage.Image = asset
        HolidayBackgroundImage.ImageTransparency = 0.04
        HolidayBackgroundImage.ZIndex = 100
        HolidayBackgroundImage.Visible = State.HolidayBackgroundEnabled == true
        if HolidayBackgroundOverlay then HolidayBackgroundOverlay.Visible = State.HolidayBackgroundEnabled == true end
        return true
    end
    local function applyAppearance()
        local bg=hexColor(State.MenuBgHex) or Color3.fromRGB(8,10,18)
        local panel=hexColor(State.MenuPanelHex) or Color3.fromRGB(13,16,27)
        local side=hexColor(State.MenuSidebarHex) or Color3.fromRGB(5,7,13)
        local fg=hexColor(State.MenuTextHex) or Color3.fromRGB(237,239,248)
        local accent=hexColor(State.MenuAccentHex) or Color3.fromRGB(255,41,79)
        if State.ImprovedMenuUI then
            bg=Color3.fromRGB(8,10,19); panel=Color3.fromRGB(17,22,37); side=Color3.fromRGB(10,13,25)
            fg=Color3.fromRGB(226,235,250); accent=Color3.fromRGB(116,92,255)
        end
        if Main then
            Main.BackgroundColor3=bg
            Main.BackgroundTransparency=1-math.clamp((tonumber(State.MenuOpacity) or 94)/100,0.55,1)
            local scaleObject=Main:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
            scaleObject.Scale=math.clamp((tonumber(State.MenuScale) or 100)/100,0.65,1.35)
            scaleObject.Parent=Main
            local mainCorner=Main:FindFirstChildOfClass("UICorner")
            if mainCorner then mainCorner.CornerRadius=UDim.new(0,State.ImprovedMenuUI and 16 or math.clamp(tonumber(State.MenuCornerRadius) or 12,0,28)) end
            if _WT.MainStroke then _WT.MainStroke.Thickness=State.ImprovedMenuUI and 2 or 1.5 end
        end
        if HolidayBackgroundImage then
            HolidayBackgroundImage.Visible = State.HolidayBackgroundEnabled == true and HolidayBackgroundImage.Image ~= ""
            if HolidayBackgroundOverlay then HolidayBackgroundOverlay.Visible = HolidayBackgroundImage.Visible end
        end
        if _WT.GalaxyField then
            _WT.GalaxyField.BackgroundColor3=bg
            if _WT.GalaxyGradient then _WT.GalaxyGradient.Enabled=false end
            for _,star in ipairs(_WT.GalaxyField:GetChildren()) do if star:IsA("Frame") and star.Name:match("^Star") then star.Visible=false end end
        end
        if _WT.MainStroke then _WT.MainStroke.Color=accent end
        if Header then Header.BackgroundColor3=panel end
        if StatusStrip then StatusStrip.BackgroundColor3=panel end
        if _WT.HeaderLine then _WT.HeaderLine.BackgroundColor3=accent end
        if Sidebar then Sidebar.BackgroundColor3=side; Sidebar.ScrollBarImageColor3=accent end
        for tabName,tabButton in pairs(TabButtons) do tabButton.BackgroundColor3=(tabName==State.CurrentTab) and accent or panel end
        if Title then Title.Text=tostring(State.MenuTitle or "WINDTURF"):sub(1,28); Title.TextColor3=accent end
        for _,obj in ipairs(MainGui:GetDescendants()) do
            if obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox") then
                if obj~=Title and obj.Name~="Close" and obj.Name~="Minimize" then
                    obj.TextColor3=fg
                end
                local fontName=tostring(State.MenuFont or "Gotham")
                local customId=tonumber(State.CustomFontAssetId) or 0
                if customId>0 then
                    local ok,font=pcall(function() return Font.fromId(customId) end)
                    if ok and font then pcall(function() obj.FontFace=font end) end
                else
                    local enumFont=Enum.Font[fontName]
                    if enumFont then obj.Font=enumFont end
                end
            elseif obj:IsA("UIStroke") and obj.Parent~= _WT.MainStroke then
                if obj.Name~="PathMapStroke" then obj.Color=accent end
            end
        end
        if _WT.UniversalLabel then _WT.UniversalLabel.Text=tostring(State.MenuSubtitle or "U N I V E R S A L"):sub(1,36) end
    end
    local function addChoice(title,choices,apply)
        local index=1
        button(page,title,"Tap to cycle: "..table.concat(choices," / "),function()
            index=index%#choices+1; apply(choices[index]); pcall(savePersistentData)
            notify("Customization",title..": "..tostring(choices[index]),2)
        end)
    end
    button(page,"Classic Red Menu (Original)","Restore the original red galaxy menu design.",function()
        State.MenuStyle="Classic"; State.ImprovedMenuUI=false; State.MenuTheme="Red"; State.MenuBgHex="080A12"; State.MenuPanelHex="0D101B"; State.MenuSidebarHex="05070D"; State.MenuTextHex="EDEFF8"; State.MenuAccentHex="FF294F"; applyAppearance(); pcall(savePersistentData); notify("Customization","Original menu restored.",3)
    end)
    button(page,"Modern Violet Menu","Use the refreshed violet and graphite appearance.",function()
        State.MenuStyle="Modern"; State.ImprovedMenuUI=true; applyAppearance(); pcall(savePersistentData); notify("Customization","Modern menu enabled.",3)
    end)
    button(page,"Blue Theme","Apply a blue accent palette while keeping the same menu layout.",function()
        State.MenuTheme="Blue"; State.MenuBgHex="080D18"; State.MenuPanelHex="101B2B"; State.MenuSidebarHex="07111F"; State.MenuTextHex="EAF3FF"; State.MenuAccentHex="4B9BFF"; applyAppearance(); pcall(savePersistentData)
    end)
    makeInput("Menu background HEX","Example: 080A12",State.MenuBgHex,function(v) local _,h=hexColor(v); if not h then notify("Customization","Use exactly 6 hexadecimal characters.",3); return end; State.MenuBgHex=h; State.MenuTheme="Custom"; applyAppearance(); pcall(savePersistentData) end)
    makeInput("Panel color HEX","Example: 0D101B",State.MenuPanelHex,function(v) local _,h=hexColor(v); if not h then notify("Customization","Use exactly 6 hexadecimal characters.",3); return end; State.MenuPanelHex=h; applyAppearance(); pcall(savePersistentData) end)
    makeInput("Sidebar color HEX","Example: 05070D",State.MenuSidebarHex,function(v) local _,h=hexColor(v); if not h then notify("Customization","Use exactly 6 hexadecimal characters.",3); return end; State.MenuSidebarHex=h; applyAppearance(); pcall(savePersistentData) end)
    makeInput("Text color HEX","Example: EDEFF8",State.MenuTextHex,function(v) local _,h=hexColor(v); if not h then notify("Customization","Use exactly 6 hexadecimal characters.",3); return end; State.MenuTextHex=h; applyAppearance(); pcall(savePersistentData) end)
    makeInput("Accent color HEX","Example: FF294F",State.MenuAccentHex,function(v) local _,h=hexColor(v); if not h then notify("Customization","Use exactly 6 hexadecimal characters.",3); return end; State.MenuAccentHex=h; applyAppearance(); pcall(savePersistentData) end)
    makeInput("Menu title","Up to 28 characters",State.MenuTitle,function(v) State.MenuTitle=tostring(v):sub(1,28); applyAppearance(); pcall(savePersistentData) end)
    makeInput("Universal subtitle","Up to 36 characters",State.MenuSubtitle,function(v) State.MenuSubtitle=tostring(v):sub(1,36); applyAppearance(); pcall(savePersistentData) end)
    makeInput("Screen resolution","Width x height",State.ScreenResolution,function(v)
        local w,h=tostring(v):match("^(%d+)%s*[xX]%s*(%d+)$"); w,h=tonumber(w),tonumber(h)
        if not w or not h or w<320 or h<240 or w>7680 or h>4320 then notify("Screen Size","Enter a valid size, e.g. 1604x720.",3); return end
        State.ScreenResolution=tostring(w).."x"..tostring(h)
        local scale=math.min(w/1604,h/720)
        MENU_WIDTH=math.clamp(math.floor((IsMobile and 500 or 760)*scale),320,1100)
        MENU_HEIGHT=math.clamp(math.floor((IsMobile and 330 or 540)*scale),220,850)
        Main.Size=UDim2.fromOffset(MENU_WIDTH,MENU_HEIGHT)
        Main.Position=UDim2.new(.5,-MENU_WIDTH/2,.5,-MENU_HEIGHT/2)
        pcall(savePersistentData); notify("Screen Size","Menu resized to fit "..State.ScreenResolution..".",3)
    end)
    addChoice("Built-in Font",{"Gotham","GothamBlack","GothamBold","GothamSemibold","Arial","ArialBold","Code","Cartoon","Fantasy","SciFi","Antique","Arcade","Bodoni","Creepster","DenkOne","Fondamento","FredokaOne","GrenzeGotisch","Highway","IndieFlower","JosefinSans","Jura","Michroma","Nunito","Oswald","PatrickHand","PermanentMarker","RobotoMono","Sarpanch","SpecialElite"},function(v) State.MenuFont=v; applyAppearance() end)
    addChoice("Extra Theme Palette",{"Purple","Emerald","Amber","Ice","Monochrome"},function(v)
        State.MenuTheme=v
        local palettes={
            Purple={"100B1B","1A1230","0B0715","F2EAFE","A978FF"},
            Emerald={"071711","0D241B","04100B","E8FFF2","39D98A"},
            Amber={"1A1206","2A1C0A","100B04","FFF4D9","FFB52E"},
            Ice={"07131B","102431","061019","EAFBFF","55D9F5"},
            Monochrome={"101010","202020","080808","F4F4F4","B8B8B8"}
        }
        local p=palettes[v]
        if p then State.MenuBgHex=p[1]; State.MenuPanelHex=p[2]; State.MenuSidebarHex=p[3]; State.MenuTextHex=p[4]; State.MenuAccentHex=p[5] end
        applyAppearance()
    end)
    button(page,"Improved Menu UI","Toggle the refreshed violet/graphite menu or restore the classic red menu.",function()
        State.ImprovedMenuUI=not State.ImprovedMenuUI
        State.MenuStyle=State.ImprovedMenuUI and "Modern" or "Classic"
        if not State.ImprovedMenuUI then
            State.MenuTheme="Red"; State.MenuBgHex="080A12"; State.MenuPanelHex="0D101B"
            State.MenuSidebarHex="05070D"; State.MenuTextHex="EDEFF8"; State.MenuAccentHex="FF294F"
        end
        applyAppearance(); pcall(savePersistentData)
        notify("Improved Menu UI",State.ImprovedMenuUI and "Modern violet interface enabled." or "Classic red interface restored.",3)
    end)
    button(page,"Holiday Background","Toggle a real evergreen foliage photograph behind the menu panels.",function()
        State.HolidayBackgroundEnabled = not State.HolidayBackgroundEnabled
        if State.HolidayBackgroundEnabled then
            task.spawn(function()
                local ok = loadHolidayBackground()
                if ok then
                    applyAppearance()
                    pcall(savePersistentData)
                    notify("Holiday Background","Holiday foliage background enabled.",3)
                else
                    State.HolidayBackgroundEnabled = false
                    applyAppearance()
                    pcall(savePersistentData)
                end
            end)
        else
            applyAppearance()
            pcall(savePersistentData)
            notify("Holiday Background","Holiday foliage background disabled.",3)
        end
    end)
    addChoice("Menu Opacity",{"100","96","92","88","84","78"},function(v) State.MenuOpacity=tonumber(v); applyAppearance() end)
    addChoice("Menu Scale",{"70","80","90","100","110","120","130"},function(v) State.MenuScale=tonumber(v); applyAppearance() end)
    addChoice("Corner Roundness",{"0","6","10","14","18","24","28"},function(v) State.MenuCornerRadius=tonumber(v); applyAppearance() end)
    makeInput("Roblox font asset ID","Numeric uploaded font asset ID","",function(v)
        local id=tonumber(v)
        if not id or id<1 then notify("Custom Font","Enter a valid Roblox font asset ID. A raw TTF file cannot be loaded directly.",4); return end
        local ok,font=pcall(function() return Font.fromId(id) end)
        if not ok or not font then notify("Custom Font","This runtime could not create a FontFace from that asset ID.",4); return end
        State.CustomFontAssetId=id
        applyAppearance(); pcall(savePersistentData)
        notify("Custom Font","Applied Roblox font asset.",3)
    end)
    button(page,"Reset Menu Size","Restore the default landscape menu dimensions.",function()
        MENU_WIDTH=IsMobile and CONFIG.MobileWidth or CONFIG.DesktopWidth
        MENU_HEIGHT=IsMobile and CONFIG.MobileHeight or CONFIG.DesktopHeight
        Main.Size=UDim2.fromOffset(MENU_WIDTH,MENU_HEIGHT); Main.Position=UDim2.new(.5,-MENU_WIDTH/2,.5,-MENU_HEIGHT/2)
        State.ScreenResolution="1604x720"; pcall(savePersistentData)
    end)
    _WT.ApplyMenuAppearance=applyAppearance
    applyAppearance()
    if State.HolidayBackgroundEnabled then
        task.spawn(function() if loadHolidayBackground() then applyAppearance() end end)
    end
end

--//==============================================================
--// SAVED TELEPORT LOCATIONS
 do
    local page=Pages.Map
    section(page,"SAVED LOCATIONS")
    local nameBox=Instance.new("TextBox"); nameBox.Size=UDim2.new(1,-5,0,34); nameBox.BackgroundColor3=Color3.fromRGB(10,13,23)
    nameBox.BorderSizePixel=0; nameBox.PlaceholderText="Location name"; nameBox.Text=""; nameBox.TextColor3=Color3.fromRGB(235,240,250)
    nameBox.PlaceholderColor3=Color3.fromRGB(125,135,155); nameBox.Font=Enum.Font.Gotham; nameBox.TextSize=9; nameBox.ClearTextOnFocus=false; nameBox.Parent=page
    local list=Instance.new("Frame"); list.Name="SavedLocationList"; list.Size=UDim2.new(1,-5,0,10); list.AutomaticSize=Enum.AutomaticSize.Y; list.BackgroundTransparency=1; list.Parent=page
    local layout=Instance.new("UIListLayout"); layout.Padding=UDim.new(0,4); layout.Parent=list
    local function refresh()
        for _,v in ipairs(list:GetChildren()) do if v:IsA("GuiObject") and v~=layout then v:Destroy() end end
        local locations=type(State.SavedLocations)=="table" and State.SavedLocations or {}
        for i,loc in ipairs(locations) do
            if type(loc)=="table" then
                local row=Instance.new("Frame"); row.Size=UDim2.new(1,0,0,34); row.BackgroundColor3=Color3.fromRGB(10,13,23); row.BorderSizePixel=0; row.Parent=list
                local label=Instance.new("TextLabel"); label.Size=UDim2.new(.48,0,1,0); label.Position=UDim2.fromOffset(7,0); label.BackgroundTransparency=1; label.Text=tostring(loc.Name or ("Location "..i)); label.TextColor3=Color3.fromRGB(225,230,242); label.Font=Enum.Font.GothamSemibold; label.TextSize=8; label.TextXAlignment=Enum.TextXAlignment.Left; label.Parent=row
                local go=Instance.new("TextButton"); go.Size=UDim2.new(.18,-3,0,25); go.Position=UDim2.new(.48,0,.5,-12); go.Text="GO"; go.TextColor3=Color3.new(1,1,1); go.BackgroundColor3=Color3.fromRGB(38,105,175); go.Font=Enum.Font.GothamBold; go.TextSize=8; go.Parent=row
                go.MouseButton1Click:Connect(function()
                    if not isAlive() or not RootPart or not Humanoid then notify("Saved Location","Character is not ready.",3); return end
                    local pos=Vector3.new(tonumber(loc.X) or 0,tonumber(loc.Y) or 0,tonumber(loc.Z) or 0)
                    local params=RaycastParams.new(); params.FilterType=Enum.RaycastFilterType.Exclude; params.FilterDescendantsInstances=Character and {Character} or {}; params.RespectCanCollide=true
                    local hit=workspace:Raycast(pos+Vector3.new(0,12,0),Vector3.new(0,-500,0),params)
                    if not hit or math.abs(hit.Position.Y-pos.Y)>25 then notify("Saved Location","No nearby floor was found at this saved spot.",3); return end
                    local dest=Vector3.new(pos.X,hit.Position.Y+Humanoid.HipHeight+RootPart.Size.Y*.5+.1,pos.Z)
                    pcall(function() Character:PivotTo(CFrame.new(dest)*RootPart.CFrame.Rotation); RootPart.AssemblyLinearVelocity=Vector3.zero; RootPart.AssemblyAngularVelocity=Vector3.zero end)
                    notify("Saved Location","Move attempted. The server may reject client-side movement.",3)
                end)
                local rename=Instance.new("TextButton"); rename.Size=UDim2.new(.16,-3,0,25); rename.Position=UDim2.new(.67,0,.5,-12); rename.Text="EDIT"; rename.TextColor3=Color3.new(1,1,1); rename.BackgroundColor3=Color3.fromRGB(60,82,125); rename.Font=Enum.Font.GothamBold; rename.TextSize=8; rename.Parent=row
                rename.MouseButton1Click:Connect(function() local newName=tostring(nameBox.Text or ""):gsub("^%s+",""):gsub("%s+$",""); if newName=="" then notify("Saved Location","Enter a new name first.",2); return end; loc.Name=newName:sub(1,32); pcall(savePersistentData); refresh() end)
                local del=Instance.new("TextButton"); del.Size=UDim2.new(.14,-3,0,25); del.Position=UDim2.new(.84,0,.5,-12); del.Text="DEL"; del.TextColor3=Color3.new(1,1,1); del.BackgroundColor3=Color3.fromRGB(130,35,48); del.Font=Enum.Font.GothamBold; del.TextSize=8; del.Parent=row
                del.MouseButton1Click:Connect(function() table.remove(State.SavedLocations,i); pcall(savePersistentData); refresh() end)
            end
        end
    end
    button(page,"Save Current Position","Save your current world position under the name above.",function()
        if not isAlive() or not RootPart then notify("Saved Location","Character is not ready.",3); return end
        State.SavedLocations=type(State.SavedLocations)=="table" and State.SavedLocations or {}
        if #State.SavedLocations>=20 then notify("Saved Location","Limit reached: 20 saved positions.",3); return end
        local name=tostring(nameBox.Text or ""):gsub("^%s+",""):gsub("%s+$","")
        if name=="" then name="Location "..tostring(#State.SavedLocations+1) end
        local p=RootPart.Position
        table.insert(State.SavedLocations,{Name=name:sub(1,32),X=p.X,Y=p.Y,Z=p.Z})
        pcall(savePersistentData); refresh(); notify("Saved Location","Saved "..name..".",2)
    end)
    button(page,"Refresh Saved Locations","Rebuild the saved location list.",refresh)
    refresh()
end

--// SIDEBAR BUTTONS
--//==============================================================
do
    local k,p="WindTurf_SpawnerNotice_fixed11","WindTurf/SpawnerNotice_fixed11.txt"
    local seen=ENV[k]==true
    if not seen then pcall(function() local f,g=ENV.isfile or isfile,ENV.readfile or readfile; if type(f)=="function" and type(g)=="function" and f(p) and g(p)=="seen" then seen=true end end) end
    local function save() seen=true; ENV[k]=true; local m,w=ENV.makefolder or makefolder,ENV.writefile or writefile; if type(m)=="function" then pcall(m,"WindTurf") end; if type(w)=="function" then pcall(w,p,"seen") end end
    local function showNotes()
        for _,info in ipairs(TabInfo) do local n=info[1]; if Pages[n] then Pages[n].Visible=n=="Notes" end end
        for n,b in pairs(TabButtons) do local a=n=="Notes"; b.BackgroundColor3=a and Color3.fromRGB(198,13,39) or Color3.fromRGB(9,11,18); local l=b:FindFirstChildOfClass("TextLabel"); if l then l.TextColor3=a and Color3.new(1,1,1) or Color3.fromRGB(205,212,232) end end
        State.CurrentTab="Notes"
    end
    _WT.SpawnerNoticeAlreadySeen=function() return seen end
    _WT.OpenSpawnerDisclaimer=function()
        if seen then return end
        local m=Instance.new("Frame"); m.Size=UDim2.new(.82,0,.7,0); m.Position=UDim2.new(.09,0,.15,0); m.BackgroundColor3=Color3.fromRGB(10,12,21); m.ZIndex=1500; m.Parent=Main
        local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,12); c.Parent=m
        local h=Instance.new("TextLabel"); h.Size=UDim2.new(1,-20,0,36); h.Position=UDim2.fromOffset(10,8); h.BackgroundTransparency=1; h.Text="BEFORE OPENING THE SPAWNER"; h.TextColor3=Color3.fromRGB(255,75,100); h.Font=Enum.Font.GothamBlack; h.TextSize=12; h.ZIndex=1501; h.Parent=m
        local t=Instance.new("TextLabel"); t.Size=UDim2.new(1,-24,1,-100); t.Position=UDim2.fromOffset(12,45); t.BackgroundTransparency=1; t.Text="Please look at the Notes page for more details on this tab. The spawner is a visual preview only and does not grant real MM2 items."; t.TextColor3=Color3.fromRGB(210,218,235); t.Font=Enum.Font.Gotham; t.TextSize=11; t.TextWrapped=true; t.ZIndex=1501; t.Parent=m
        local function button(txt,x,fn) local b=Instance.new("TextButton"); b.Size=UDim2.new(.44,0,0,38); b.Position=UDim2.new(x,0,1,-48); b.BackgroundColor3=Color3.fromRGB(190,12,42); b.Text=txt; b.TextColor3=Color3.new(1,1,1); b.Font=Enum.Font.GothamBold; b.TextSize=10; b.ZIndex=1502; b.Parent=m; b.MouseButton1Click:Connect(fn) end
        button("CONTINUE",.04,function() save(); m:Destroy(); for n,v in pairs(Pages) do v.Visible=n=="Spawner" end; State.CurrentTab="Spawner" end)
        button("NOTES",.52,function() save(); m:Destroy(); showNotes() end)
    end
end

for index, info in ipairs(TabInfo) do
    local tabName = info[1]
    local icon = info[2]
    local displayName = info[3] or tabName

    local buttonObject = Instance.new("TextButton")
    buttonObject.Name = tabName .. "Tab"
    buttonObject.Size = UDim2.new(1, 0, 0, 33)
    buttonObject.BackgroundColor3 = Color3.fromRGB(9, 11, 18)
    buttonObject.BackgroundTransparency = 0.05
    buttonObject.BorderSizePixel = 0
    buttonObject.Text = ""
    buttonObject.AutoButtonColor = false
    buttonObject.LayoutOrder = index
    buttonObject.ZIndex = 109
    buttonObject.Parent = Sidebar

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 7)
    corner.Parent = buttonObject
    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(42, 24, 34)
    stroke.Transparency = 0.25
    stroke.Parent = buttonObject

    local iconLabel = Instance.new("TextLabel")
    iconLabel.Size = UDim2.fromOffset(22, 30)
    iconLabel.Position = UDim2.fromOffset(3, 1)
    iconLabel.BackgroundTransparency = 1
    iconLabel.Text = icon
    iconLabel.TextColor3 = Color3.fromRGB(190, 199, 220)
    iconLabel.Font = Enum.Font.GothamBold
    iconLabel.TextSize = 13
    iconLabel.ZIndex = 110
    iconLabel.Parent = buttonObject

    local nameLabel = Instance.new("TextLabel")
    nameLabel.Size = UDim2.new(1, -28, 1, 0)
    nameLabel.Position = UDim2.fromOffset(27, 0)
    nameLabel.BackgroundTransparency = 1
    nameLabel.Text = displayName
    nameLabel.TextColor3 = Color3.fromRGB(205, 212, 232)
    nameLabel.Font = Enum.Font.GothamSemibold
    nameLabel.TextSize = 6.5
    nameLabel.TextXAlignment = Enum.TextXAlignment.Left
    nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
    nameLabel.ZIndex = 110
    nameLabel.Parent = buttonObject

    TabButtons[tabName] = buttonObject

    buttonObject.MouseButton1Click:Connect(function()
        if tabName=="Spawner" and _WT.OpenSpawnerDisclaimer and not _WT.SpawnerNoticeAlreadySeen() then
            for _,v in pairs(Pages) do v.Visible=false end
            for n,b in pairs(TabButtons) do local a=n=="Spawner"; b.BackgroundColor3=a and Color3.fromRGB(198,13,39) or Color3.fromRGB(9,11,18); local l=b:FindFirstChildOfClass("TextLabel"); if l then l.TextColor3=a and Color3.new(1,1,1) or Color3.fromRGB(205,212,232) end end
            State.CurrentTab="Spawner"; _WT.OpenSpawnerDisclaimer(); return
        end
        for _, info in ipairs(TabInfo) do
            local name=info[1]
            local page=Pages[name]
            if page then page.Visible = name == tabName end
        end
        for name, tabButton in pairs(TabButtons) do
            local active = name == tabName
            tabButton.BackgroundColor3 = active and Color3.fromRGB(198, 13, 39) or Color3.fromRGB(9, 11, 18)
            local label = tabButton:FindFirstChildOfClass("TextLabel")
            if label then label.TextColor3 = active and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(205, 212, 232) end
        end
        State.CurrentTab = tabName
        if _WT.PremiumLockOverlay then _WT.PremiumLockOverlay.Visible = (tabName == "Premium" and not PREMIUM) end
    end)
end

-- Premium lock overlay: client-side visual gating only.
do
 local o=Instance.new("Frame"); o.Name="PremiumLockOverlay"; o.Size=PageArea.Size; o.Position=PageArea.Position
 o.BackgroundColor3=Color3.fromRGB(8,7,16); o.BorderSizePixel=0; o.Visible=not PREMIUM; o.ZIndex=300; o.Parent=Main
 _WT.PremiumLockOverlay=o
 local t=Instance.new("TextLabel"); t.Size=UDim2.new(1,-20,0,90); t.Position=UDim2.new(0,10,.5,-65)
 t.BackgroundTransparency=1; t.Text="🔒  ⛓\nPREMIUM LOCKED"; t.TextColor3=Color3.fromRGB(220,170,235)
 t.Font=Enum.Font.GothamBlack; t.TextSize=18; t.TextWrapped=true; t.ZIndex=301; t.Parent=o
 local h=Instance.new("TextLabel"); h.Size=UDim2.new(1,-20,0,35); h.Position=UDim2.new(0,10,.5,22)
 h.BackgroundTransparency=1; h.Text="Premium features are locked on this account."; h.TextColor3=Color3.fromRGB(165,155,185)
 h.Font=Enum.Font.Gotham; h.TextSize=9; h.ZIndex=301; h.Parent=o
 local b=Instance.new("TextButton"); b.Size=UDim2.fromOffset(145,32); b.AnchorPoint=Vector2.new(.5,0)
 b.Position=UDim2.new(.5,0,.5,62); b.BackgroundColor3=Color3.fromRGB(92,43,112); b.BorderSizePixel=0
 b.Text="PREMIUM ACCESS"; b.TextColor3=Color3.new(1,1,1); b.Font=Enum.Font.GothamBold; b.TextSize=9; b.ZIndex=302; b.Parent=o
 b.MouseButton1Click:Connect(function() notify("Premium","Premium access is managed by the script owner.",4) end)
end

-- Search panel in the upper corner. Legacy patch dates are only shown when known.
do
 local open=Instance.new("TextButton"); open.Name="WindTurfSearchButton"; open.Size=UDim2.fromOffset(30,28)
 open.Position=UDim2.new(1,-108,0,8); open.BackgroundColor3=Color3.fromRGB(34,24,48); open.BorderSizePixel=0
 open.Text="⌕"; open.TextColor3=Color3.fromRGB(245,235,255); open.Font=Enum.Font.GothamBlack; open.TextSize=19; open.ZIndex=180; open.Parent=Main
 local panel=Instance.new("Frame"); panel.Name="WindTurfSearchPanel"; panel.Size=UDim2.new(.76,0,.78,0)
 panel.Position=UDim2.new(.22,0,.14,0); panel.BackgroundColor3=Color3.fromRGB(10,12,22); panel.BorderSizePixel=0
 panel.Visible=false; panel.ZIndex=220; panel.Parent=Main
 local q=Instance.new("TextBox"); q.Size=UDim2.new(1,-18,0,30); q.Position=UDim2.fromOffset(9,8)
 q.BackgroundColor3=Color3.fromRGB(22,25,40); q.BorderSizePixel=0; q.PlaceholderText="Search features or settings..."
 q.Text=""; q.ClearTextOnFocus=false; q.TextColor3=Color3.fromRGB(240,240,250); q.Font=Enum.Font.Gotham; q.TextSize=9; q.ZIndex=222; q.Parent=panel
 local close=Instance.new("TextButton"); close.Size=UDim2.fromOffset(24,24); close.Position=UDim2.new(1,-30,0,10)
 close.BackgroundColor3=Color3.fromRGB(115,28,48); close.BorderSizePixel=0; close.Text="X"; close.TextColor3=Color3.new(1,1,1)
 close.ZIndex=223; close.Parent=panel
 local results=Instance.new("ScrollingFrame"); results.Size=UDim2.new(1,-18,1,-50); results.Position=UDim2.fromOffset(9,42)
 results.BackgroundTransparency=1; results.BorderSizePixel=0; results.ScrollBarThickness=3; results.AutomaticCanvasSize=Enum.AutomaticSize.Y
 results.CanvasSize=UDim2.new(); results.ZIndex=221; results.Parent=panel
 local layout=Instance.new("UIListLayout"); layout.Padding=UDim.new(0,4); layout.Parent=results
 local patch={["Teleport to Selected Player"]="v10.19",["Target Tracker"]="v10.15",["Fullscreen Live Map"]="v10.1",["Self Launch"]="v10.2"}
 local function search()
  for _,c in ipairs(results:GetChildren()) do if c:IsA("TextButton") or c.Name=="NoResults" then c:Destroy() end end
  local term=string.lower((q.Text or ""):gsub("^%s+",""):gsub("%s+$","")); if term=="" then return end
  local hits={}
  for _,tab in ipairs(TabInfo) do
   local page=Pages[tab[1]]
   if page then for _,control in ipairs(page:GetDescendants()) do
    if control:IsA("TextButton") or control:IsA("Frame") then
     local labels={}; for _,c in ipairs(control:GetChildren()) do if c:IsA("TextLabel") and c.Text~="" then table.insert(labels,c.Text) end end
     local name=labels[1] or control.Text or control.Name; local desc=labels[2] or ""
     if string.find(string.lower(tostring(name).." "..tostring(desc)),term,1,true) then table.insert(hits,{tab=tab[1],name=tostring(name)}) end
    end
   end end
  end
  table.sort(hits,function(a,b) return a.name<b.name end)
  for i=1,math.min(#hits,30) do
   local item=hits[i]; local row=Instance.new("TextButton"); row.Size=UDim2.new(1,-4,0,38); row.BackgroundColor3=Color3.fromRGB(18,21,34)
   row.BorderSizePixel=0; row.Text=item.name.." • "..item.tab.."\nAdded: "..(patch[item.name] or "Legacy — exact patch not recorded")
   row.TextColor3=Color3.fromRGB(230,230,245); row.Font=Enum.Font.Gotham; row.TextSize=7; row.TextWrapped=true
   row.TextXAlignment=Enum.TextXAlignment.Left; row.LayoutOrder=i; row.ZIndex=223; row.Parent=results
   row.MouseButton1Click:Connect(function()
    for _,t in ipairs(TabInfo) do if Pages[t[1]] then Pages[t[1]].Visible=(t[1]==item.tab) end end
    for n,bt in pairs(TabButtons) do local active=n==item.tab; bt.BackgroundColor3=active and Color3.fromRGB(198,13,39) or Color3.fromRGB(9,11,18) end
    State.CurrentTab=item.tab; if _WT.PremiumLockOverlay then _WT.PremiumLockOverlay.Visible=(item.tab=="Premium" and not PREMIUM) end
    panel.Visible=false
   end)
  end
  if #hits==0 then local none=Instance.new("TextLabel"); none.Name="NoResults"; none.Size=UDim2.new(1,-4,0,28); none.BackgroundTransparency=1; none.Text="No matching features found."; none.TextColor3=Color3.fromRGB(160,165,185); none.ZIndex=223; none.Parent=results end
 end
 q:GetPropertyChangedSignal("Text"):Connect(search)
 open.MouseButton1Click:Connect(function() panel.Visible=not panel.Visible; if panel.Visible then q:CaptureFocus(); search() end end)
 close.MouseButton1Click:Connect(function() panel.Visible=false end)
end

if _WT.ApplyMenuAppearance then pcall(_WT.ApplyMenuAppearance) end
Pages.Combat.Visible = true
TabButtons.Combat.BackgroundColor3 = Color3.fromRGB(198, 13, 39)
if _WT.PremiumLockOverlay then _WT.PremiumLockOverlay.Visible=false end

--//==============================================================
--// DRAG SYSTEM
--//==============================================================
--//==============================================================
-- Keep draggable UI inside the active viewport. Coordinates are recalculated
-- from AbsolutePosition so scale-based starting positions are handled safely.
-- Keep the complete draggable surface inside the visible screen area.
-- Track movement globally so Android touch movement remains active after the
-- finger leaves the original header/icon hitbox.
local SCREEN_MARGIN = 8

local function getParentOrigin(object)
    local parent = object and object.Parent
    if parent and parent:IsA("GuiObject") then
        return parent.AbsolutePosition
    end
    return Vector2.zero
end

local function clampGuiPosition(object, absoluteTopLeft)
    if not object or not object.Parent then return end
    local camera = workspace.CurrentCamera
    if not camera then return end

    local viewport = camera.ViewportSize
    local size = object.AbsoluteSize
    local maxX = math.max(SCREEN_MARGIN, viewport.X - size.X - SCREEN_MARGIN)
    local maxY = math.max(SCREEN_MARGIN, viewport.Y - size.Y - SCREEN_MARGIN)
    local x = math.clamp(absoluteTopLeft.X, SCREEN_MARGIN, maxX)
    local y = math.clamp(absoluteTopLeft.Y, SCREEN_MARGIN, maxY)
    local parentOrigin = getParentOrigin(object)

    object.Position = UDim2.fromOffset(x - parentOrigin.X, y - parentOrigin.Y)
end

local function keepOnScreen(object)
    if not object or not object.Parent then return end
    clampGuiPosition(object, object.AbsolutePosition)
end

local function makeDraggable(object, handle)
    local activeInput = nil
    local dragStart = nil
    local objectStart = nil

    handle.InputBegan:Connect(function(input)
        local inputType = input.UserInputType
        if inputType ~= Enum.UserInputType.MouseButton1
            and inputType ~= Enum.UserInputType.Touch then
            return
        end
        if activeInput then return end

        activeInput = input
        dragStart = input.Position
        objectStart = object.AbsolutePosition
    end)

    local function updateDrag(input)
        if not activeInput or not input then return end
        local inputType = input.UserInputType
        if activeInput.UserInputType == Enum.UserInputType.Touch then
            if inputType ~= Enum.UserInputType.Touch then return end
        elseif inputType ~= Enum.UserInputType.MouseMovement then
            return
        end

        local delta = input.Position - dragStart
        clampGuiPosition(object, objectStart + delta)
    end

    UserInputService.InputChanged:Connect(function(input)
        updateDrag(input)
    end)

    UserInputService.TouchMoved:Connect(function(input)
        updateDrag(input)
    end)

    UserInputService.InputEnded:Connect(function(input)
        if not activeInput then return end
        local sameTouch = activeInput.UserInputType == Enum.UserInputType.Touch
            and input == activeInput
        local mouseReleased = activeInput.UserInputType == Enum.UserInputType.MouseButton1
            and input.UserInputType == Enum.UserInputType.MouseButton1
        if sameTouch or mouseReleased then
            activeInput = nil
            dragStart = nil
            objectStart = nil
            keepOnScreen(object)
        end
    end)
end

makeDraggable(Main, Header)
keepOnScreen(Main)

--//==============================================================
--// REOPEN TORNADO BUTTON
--//==============================================================
ReopenButton = Instance.new("TextButton")
ReopenButton.Name = "Reopen"
ReopenButton.Size = UDim2.fromOffset(58, 58)
ReopenButton.Position = UDim2.new(0, 18, 0.5, -29)
ReopenButton.BackgroundColor3 = Color3.fromRGB(9, 10, 17)
ReopenButton.BackgroundTransparency = 0.04
ReopenButton.BorderSizePixel = 0
ReopenButton.Text = "W"
ReopenButton.TextColor3 = Color3.fromRGB(255, 55, 78)
ReopenButton.TextSize = 25
ReopenButton.Font = Enum.Font.GothamBlack
ReopenButton.AutoButtonColor = false
ReopenButton.Visible = false
ReopenButton.ZIndex = 900
ReopenButton.Parent = MainGui

_WT.ReopenGradient = Instance.new("UIGradient")
_WT.ReopenGradient.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(8, 10, 19)),
    ColorSequenceKeypoint.new(0.55, Color3.fromRGB(31, 8, 22)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(75, 10, 28)),
})
_WT.ReopenGradient.Rotation = 135
_WT.ReopenGradient.Parent = ReopenButton

_WT.ReopenCorner = Instance.new("UICorner")
_WT.ReopenCorner.CornerRadius = UDim.new(1, 0)
_WT.ReopenCorner.Parent = ReopenButton

_WT.ReopenStroke = Instance.new("UIStroke")
_WT.ReopenStroke.Color = Color3.fromRGB(255, 35, 68)
_WT.ReopenStroke.Thickness = 2
_WT.ReopenStroke.Transparency = 0.08
_WT.ReopenStroke.Parent = ReopenButton

_WT.ReopenGlow = Instance.new("UIStroke")
_WT.ReopenGlow.Color = Color3.fromRGB(135, 15, 45)
_WT.ReopenGlow.Thickness = 5
_WT.ReopenGlow.Transparency = 0.75
_WT.ReopenGlow.Parent = ReopenButton

local ReopenHint = Instance.new("TextLabel")
ReopenHint.Size = UDim2.new(1, -8, 0, 12)
ReopenHint.Position = UDim2.new(0, 4, 1, -15)
ReopenHint.BackgroundTransparency = 1
ReopenHint.Text = "OPEN"
ReopenHint.TextColor3 = Color3.fromRGB(255, 150, 165)
ReopenHint.Font = Enum.Font.GothamBold
ReopenHint.TextSize = 6
ReopenHint.ZIndex = 901
ReopenHint.Parent = ReopenButton

makeDraggable(ReopenButton, ReopenButton)
keepOnScreen(ReopenButton)

-- Re-check both surfaces when Android rotates, resizes, or changes display area.
local function refreshViewportBounds()
    task.defer(function()
        if Main and Main.Parent then keepOnScreen(Main) end
        if ReopenButton and ReopenButton.Parent then keepOnScreen(ReopenButton) end
    end)
end
local function bindViewportCamera(camera)
    if not camera then return end
    camera:GetPropertyChangedSignal("ViewportSize"):Connect(refreshViewportBounds)
    refreshViewportBounds()
end
bindViewportCamera(workspace.CurrentCamera)
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    bindViewportCamera(workspace.CurrentCamera)
end)

--//==============================================================
--// GALAXY LOADING SCREEN
--// Startup-only effect. It is destroyed after loading and is NOT a
--// persistent wallpaper or wallpaper feature.
--//==============================================================
do
    local Loading = Instance.new("Frame")
    Loading.Name = "GalaxyLoading"
    Loading.Size = UDim2.fromOffset(MENU_WIDTH, MENU_HEIGHT)
    Loading.Position = UDim2.new(
        0.5,
        -MENU_WIDTH / 2,
        0.5,
        -MENU_HEIGHT / 2
    )
    Loading.BackgroundColor3 = Color3.fromRGB(4, 6, 18)
    Loading.BorderSizePixel = 0
    Loading.ClipsDescendants = true
    Loading.ZIndex = 500
    Loading.Parent = MainGui

    local loadingCorner = Instance.new("UICorner")
    loadingCorner.CornerRadius = UDim.new(0, 18)
    loadingCorner.Parent = Loading

    local loadingStroke = Instance.new("UIStroke")
    loadingStroke.Color = CONFIG.Accent
    loadingStroke.Transparency = 0.25
    loadingStroke.Thickness = 1.5
    loadingStroke.Parent = Loading

    local gradient = Instance.new("UIGradient")
    gradient.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, Color3.fromRGB(5, 8, 28)),
        ColorSequenceKeypoint.new(0.5, Color3.fromRGB(20, 12, 55)),
        ColorSequenceKeypoint.new(1, Color3.fromRGB(4, 12, 30)),
    })
    gradient.Rotation = 25
    gradient.Parent = Loading

    -- Lightweight animated nebula blobs.
    for i = 1, 5 do
        local blob = Instance.new("Frame")
        blob.Name = "Nebula" .. i
        blob.Size = UDim2.fromOffset(95 + i * 8, 95 + i * 8)
        blob.Position = UDim2.fromOffset(
            20 + ((i * 91) % math.max(1, MENU_WIDTH - 120)),
            18 + ((i * 47) % math.max(1, MENU_HEIGHT - 120))
        )
        blob.BackgroundColor3 = (i % 2 == 0)
            and Color3.fromRGB(42, 92, 210)
            or Color3.fromRGB(104, 54, 205)
        blob.BackgroundTransparency = 0.84
        blob.BorderSizePixel = 0
        blob.ZIndex = 501
        blob.Parent = Loading

        local bc = Instance.new("UICorner")
        bc.CornerRadius = UDim.new(1, 0)
        bc.Parent = blob

        task.spawn(function()
            while blob.Parent do
                local target = {
                    Position = UDim2.fromOffset(
                        math.random(10, math.max(11, MENU_WIDTH - 120)),
                        math.random(10, math.max(11, MENU_HEIGHT - 120))
                    )
                }
                pcall(function()
                    TweenService:Create(
                        blob,
                        TweenInfo.new(1.8 + i * 0.18, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
                        target
                    ):Play()
                end)
                task.wait(1.9 + i * 0.18)
            end
        end)
    end

    -- Small star field.
    for i = 1, 55 do
        local star = Instance.new("Frame")
        local size = math.random(1, 2)
        star.Size = UDim2.fromOffset(size, size)
        star.Position = UDim2.fromOffset(
            math.random(4, math.max(5, MENU_WIDTH - 6)),
            math.random(4, math.max(5, MENU_HEIGHT - 6))
        )
        star.BackgroundColor3 = Color3.fromRGB(220, 235, 255)
        star.BackgroundTransparency = math.random(15, 65) / 100
        star.BorderSizePixel = 0
        star.ZIndex = 502
        star.Parent = Loading

        local sc = Instance.new("UICorner")
        sc.CornerRadius = UDim.new(1, 0)
        sc.Parent = star
    end

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -30, 0, 42)
    title.Position = UDim2.fromOffset(15, 100)
    title.BackgroundTransparency = 1
    title.Text = "WINDTURF"
    title.TextColor3 = Color3.fromRGB(235, 242, 255)
    title.Font = Enum.Font.GothamBlack
    title.TextSize = 22
    title.ZIndex = 510
    title.Parent = Loading

    local subtitle = Instance.new("TextLabel")
    subtitle.Size = UDim2.new(1, -30, 0, 25)
    subtitle.Position = UDim2.fromOffset(15, 142)
    subtitle.BackgroundTransparency = 1
    subtitle.Text = "UNIVERSAL CONTROL CENTER  •  MOBILE READY"
    subtitle.TextColor3 = Color3.fromRGB(160, 184, 230)
    subtitle.Font = Enum.Font.GothamSemibold
    subtitle.TextSize = 10
    subtitle.ZIndex = 510
    subtitle.Parent = Loading

    local barBack = Instance.new("Frame")
    barBack.Size = UDim2.fromOffset(260, 7)
    barBack.Position = UDim2.new(0.5, -130, 0, 184)
    barBack.BackgroundColor3 = Color3.fromRGB(20, 27, 52)
    barBack.BorderSizePixel = 0
    barBack.ZIndex = 510
    barBack.Parent = Loading

    local barCorner = Instance.new("UICorner")
    barCorner.CornerRadius = UDim.new(1, 0)
    barCorner.Parent = barBack

    local bar = Instance.new("Frame")
    bar.Size = UDim2.new(0, 0, 1, 0)
    bar.BackgroundColor3 = CONFIG.Accent
    bar.BorderSizePixel = 0
    bar.ZIndex = 511
    bar.Parent = barBack

    local barFillCorner = Instance.new("UICorner")
    barFillCorner.CornerRadius = UDim.new(1, 0)
    barFillCorner.Parent = bar

    local loadingStatus = Instance.new("TextLabel")
    loadingStatus.Size = UDim2.new(1, -30, 0, 22)
    loadingStatus.Position = UDim2.fromOffset(15, 205)
    loadingStatus.BackgroundTransparency = 1
    loadingStatus.Text = "INITIALIZING  /  v10.14"
    loadingStatus.TextColor3 = Color3.fromRGB(125, 150, 205)
    loadingStatus.Font = Enum.Font.Gotham
    loadingStatus.TextSize = 8
    loadingStatus.ZIndex = 510
    loadingStatus.Parent = Loading

    pcall(function()
        TweenService:Create(
            bar,
            TweenInfo.new(2.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
            {Size = UDim2.new(1, 0, 1, 0)}
        ):Play()
    end)

    task.wait(0.8)
    loadingStatus.Text = "BUILDING INTERFACE  •  CHECKING SCREEN BOUNDS..."
    task.wait(0.75)
    loadingStatus.Text = "READY  •  ALL PANELS FITTED"
    task.wait(0.85)

    for _, obj in ipairs(Loading:GetDescendants()) do
        if obj:IsA("GuiObject") then
            pcall(function()
                TweenService:Create(
                    obj,
                    TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
                    {BackgroundTransparency = 1}
                ):Play()
            end)
        end
    end

    pcall(function()
        TweenService:Create(
            title,
            TweenInfo.new(0.3),
            {TextTransparency = 1}
        ):Play()
        TweenService:Create(
            subtitle,
            TweenInfo.new(0.3),
            {TextTransparency = 1}
        ):Play()
        TweenService:Create(
            loadingStatus,
            TweenInfo.new(0.3),
            {TextTransparency = 1}
        ):Play()
    end)

    task.wait(0.35)
    Loading:Destroy()
end

Main.Visible = true
Main.Size = UDim2.fromOffset(MENU_WIDTH, MENU_HEIGHT)

-- Startup is marked complete only after all initialization below succeeds.
local function setGuiFade(root, fadeOut, duration)
    local targets = {}
    for _, obj in ipairs(root:GetDescendants()) do
        if obj:IsA("GuiObject") then
            table.insert(targets, obj)
        end
    end

    for _, obj in ipairs(targets) do
        if obj:GetAttribute("WindTurfFadeSaved") == nil then
            if obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox") then
                obj:SetAttribute("WindTurfTextTransparency", obj.TextTransparency)
            end
            if obj:IsA("ImageLabel") or obj:IsA("ImageButton") then
                obj:SetAttribute("WindTurfImageTransparency", obj.ImageTransparency)
            end
            obj:SetAttribute("WindTurfBackgroundTransparency", obj.BackgroundTransparency)
            obj:SetAttribute("WindTurfFadeSaved", true)
        end

        local props = {}
        if obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox") then
            props.TextTransparency = fadeOut and 1 or (obj:GetAttribute("WindTurfTextTransparency") or 0)
        end
        if obj:IsA("ImageLabel") or obj:IsA("ImageButton") then
            props.ImageTransparency = fadeOut and 1 or (obj:GetAttribute("WindTurfImageTransparency") or 0)
        end
        props.BackgroundTransparency = fadeOut and 1 or (obj:GetAttribute("WindTurfBackgroundTransparency") or 0)

        tween(obj, duration, props, Enum.EasingStyle.Quad, fadeOut and Enum.EasingDirection.In or Enum.EasingDirection.Out)
    end
end

local function openMenu()
    State.MenuOpen = true
    ReopenButton.Visible = false
    ReopenButton.BackgroundTransparency = 1
    ReopenButton.TextTransparency = 1
    ReopenHint.TextTransparency = 1
    Main.Visible = true

    Main.Size = UDim2.fromOffset(MENU_WIDTH, 20)
    Main.BackgroundTransparency = 1
    setGuiFade(Main, true, 0)

    tween(
        Main,
        0.28,
        {
            Size = UDim2.fromOffset(MENU_WIDTH, MENU_HEIGHT),
            BackgroundTransparency = 0.06
        },
        Enum.EasingStyle.Back,
        Enum.EasingDirection.Out
    )

    setGuiFade(Main, false, 0.28)
end

local function closeMenu()
    State.MenuOpen = false
    setGuiFade(Main, true, 0.20)

    tween(
        Main,
        0.20,
        {
            Size = UDim2.fromOffset(MENU_WIDTH, 20),
            BackgroundTransparency = 1
        },
        Enum.EasingStyle.Quad,
        Enum.EasingDirection.In
    )

    task.delay(State.Animations and 0.20 or 0, function()
        if not State.MenuOpen and not Destroyed then
            Main.Visible = false

            ReopenButton.Visible = true
            ReopenButton.BackgroundTransparency = 1
            ReopenButton.TextTransparency = 1
            ReopenHint.TextTransparency = 1

            tween(ReopenButton, 0.24, {
                BackgroundTransparency = 0.04,
                TextTransparency = 0
            }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

            tween(ReopenHint, 0.24, {
                TextTransparency = 0
            }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        end
    end)
end

CloseButton.MouseButton1Click:Connect(closeMenu)
ReopenButton.MouseButton1Click:Connect(function()
    if MiniGameActive and MiniGameExit then
        MiniGameExit()
        openMenu()
    else
        openMenu()
    end
end)

--//==============================================================
--// ROLE DETECTION
--//==============================================================
local function findToolByNames(names, owner)
    owner = owner or LocalPlayer
    local ownerCharacter = owner.Character
    local containers = {}

    if ownerCharacter then
        table.insert(containers, ownerCharacter)
    end

    local backpack = owner:FindFirstChildOfClass("Backpack")
    if backpack then
        table.insert(containers, backpack)
    end

    for _, container in ipairs(containers) do
        for _, object in ipairs(container:GetChildren()) do
            if object:IsA("Tool") then
                local objectName = string.lower(object.Name)
                for _, wanted in ipairs(names) do
                    if objectName:find(string.lower(wanted), 1, true) then
                        return object
                    end
                end
            end
        end
    end
    return nil
end

local function getRole()
    if findToolByNames({"gun", "sheriff", "revolver"}) then
        return "Sheriff"
    end

    if findToolByNames({"knife", "murderer", "blade"}) then
        return "Murderer"
    end

    return "Innocent"
end

local function getPlayerRole(player)
    if not player then return "Unknown" end
    local knife = findToolByNames({"knife", "murderer", "blade"}, player)
    if knife then return "Murderer" end

    local gun = findToolByNames({"gun", "sheriff", "revolver"}, player)
    if gun then
        if _WT.KnownSheriffUserId and player.UserId == _WT.KnownSheriffUserId then
            return "Sheriff"
        end
        -- A gun holder that is not the known sheriff is treated as Hero.
        -- The ID is updated from the first confirmed gun holder each ESP pass.
        return "Hero"
    end
    return "Innocent"
end
--//==============================================================
--// TARGET / HUNTER DATA
--//==============================================================
_WT.SuspiciousPlayers = {}
local SuspiciousPlayers = _WT.SuspiciousPlayers
local CurrentSuspiciousTarget = nil
_WT.CurrentSuspiciousTarget = nil
local MovementSamples = {}
_WT.LastHunterAlert = 0
_WT.KnownSheriffUserId = nil
local FlyVelocity = nil
local PrisonLifeFlyVelocity = nil
local ModernFlyVelocity, ModernFlyGyro = nil, nil
local FlightControlGui = nil
local FlightAscendHeld, FlightDescendHeld = false, false

_WT.CleanupFly = function()
    for _, mover in ipairs({ModernFlyVelocity,ModernFlyGyro,FlyVelocity,PrisonLifeFlyVelocity}) do
        if mover then pcall(function() mover:Destroy() end) end
    end
    ModernFlyVelocity,ModernFlyGyro,FlyVelocity,PrisonLifeFlyVelocity = nil,nil,nil,nil
    if FlightControlGui then pcall(function() FlightControlGui:Destroy() end); FlightControlGui = nil end
    FlightAscendHeld,FlightDescendHeld = false,false
end

DetectionHistory = type(State.DetectionHistory)=="table" and State.DetectionHistory or {}
_WT.DetectionHistory = DetectionHistory
_WT.RecordDetection = function(player, reason, source, confidence)
    local entry = {
        Name = player and tostring(player.Name) or "Unknown",
        UserId = player and tonumber(player.UserId) or 0,
        Reason = tostring(reason or "Unspecified"),
        Source = tostring(source or "unknown"),
        Confidence = math.clamp(tonumber(confidence) or 0, 0, 1),
        Timestamp = os.time(),
    }
    table.insert(DetectionHistory, 1, entry)
    while #DetectionHistory > 100 do table.remove(DetectionHistory) end
    if _WT.RefreshDetectionHistory then pcall(_WT.RefreshDetectionHistory) end
end

local function flagPlayer(player, reason, source, confidence)
    if not player or player == LocalPlayer or not player.Parent then
        return
    end

    local now = os.clock()
    local previous = SuspiciousPlayers[player]
    local sameReasonRecently = previous
        and previous.Reason == reason
        and now - (previous.Time or 0) < 15

    SuspiciousPlayers[player] = {
        Reason = reason,
        Time = now,
        Source = source or "unknown",
        Confidence = confidence or 0.5
    }

    -- Chat repetition is evidence of possible spam, not evidence that a
    -- player is the murderer. Only sustained high-confidence movement may
    -- participate in the optional suspicious-target feature.
    if State.AutoLockSuspicious
        and source == "movement"
        and (confidence or 0) >= 0.9 then
        CurrentSuspiciousTarget = player
        _WT.CurrentSuspiciousTarget = player
    end

    if _WT.RecordDetection then
        _WT.RecordDetection(player, reason, source or "unknown", confidence or 0.5)
    end

    if State.HackerAlerts
        and not sameReasonRecently
        and now - _WT.LastHunterAlert > 3 then
        _WT.LastHunterAlert = now
        notify("Hacker Hunter", player.Name .. " flagged: " .. reason, 3)
    end
end

--//==============================================================
--// MOVEMENT TARGET HELPERS
--//==============================================================
local function getAliveRoot(player)
    if not player or not player.Character then
        return nil
    end

    local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
    local root = player.Character:FindFirstChild("HumanoidRootPart")

    if humanoid and root and humanoid.Health > 0 then
        return root
    end

    return nil
end

function _WT.nearestLivingPlayer()
    if not RootPart then
        return nil
    end

    local nearest
    local nearestDistance = math.huge

    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer then
            local root = getAliveRoot(player)

            if root then
                local distance = (RootPart.Position - root.Position).Magnitude

                if distance < nearestDistance then
                    nearest = player
                    nearestDistance = distance
                end
            end
        end
    end

    return nearest
end

function _WT.findLikelyMurderer()
    -- Prefer a directly identified murderer first. This is more reliable
    -- than relying only on the visible Tool because the tool can briefly
    -- move between Character and Backpack.
    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer and getAliveRoot(player) then
            if getPlayerRole(player) == "Murderer" then
                return player
            end
        end
    end

    -- A hunter flag is only a moderation hint. It is not role evidence,
    -- so never use it as a substitute for identifying the murderer.
    return nil
end

--//==============================================================
--// CAMERA AIM + TOOL ACTIVATION
--//==============================================================
local function equipTool(tool)
    if not tool or not Character or not Humanoid then
        return false
    end

    if tool.Parent ~= Character then
        pcall(function()
            Humanoid:EquipTool(tool)
        end)
    end

    return tool.Parent == Character
end

local function aimCameraAt(position)
    local camera = workspace.CurrentCamera

    if not camera or not position then
        return false
    end

    local cameraPosition = camera.CFrame.Position

    pcall(function()
        camera.CFrame = CFrame.lookAt(cameraPosition, position)
    end)

    return true
end

local function activateTool(tool)
    if not tool or not tool.Parent then
        return false
    end

    local ok = pcall(function()
        tool:Activate()
    end)

    return ok
end

--//==============================================================
--// SHERIFF LINE-OF-SIGHT HELPER
--//==============================================================
function _WT.hasClearLineOfSight(targetCharacter, targetPosition)
    if not targetCharacter or not targetPosition or not RootPart then
        return false
    end

    local camera = workspace.CurrentCamera
    local origin = (camera and camera.CFrame.Position) or RootPart.Position
    local direction = targetPosition - origin

    if direction.Magnitude <= 0 then
        return true
    end

    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {
        Character,
        targetCharacter,
    }
    params.IgnoreWater = true

    local result = workspace:Raycast(origin, direction, params)
    return result == nil
end

--//==============================================================
--// SHERIFF AUTO-SHOOT
--//==============================================================
_WT.LastSheriffShot = 0
_WT.SheriffCooldown = 0.25

local function sheriffAutoShoot()
    if not PREMIUM or not State.SheriffAutoShoot then
        return
    end

    if not isAlive() then
        return
    end

    local gun = findToolByNames({"gun", "sheriff", "revolver"})
    local murderer = _WT.findLikelyMurderer()

    if not gun or not murderer then
        return
    end

    local targetRoot = getAliveRoot(murderer)
    if not targetRoot then
        return
    end

    if os.clock() - _WT.LastSheriffShot < _WT.SheriffCooldown then
        return
    end

    local distance = (RootPart.Position - targetRoot.Position).Magnitude

    -- Only engage when the murderer is genuinely nearby.
    local SHERIFF_LOCK_RADIUS = 65
    if distance > SHERIFF_LOCK_RADIUS then
        return
    end

    -- Do not lock/shoot through map geometry.
    if not _WT.hasClearLineOfSight(murderer.Character, targetRoot.Position + Vector3.new(0, 1.2, 0)) then
        return
    end

    if equipTool(gun) then
        aimCameraAt(targetRoot.Position + Vector3.new(0, 1.2, 0))
        activateTool(gun)
        unlockBadge("7") -- Sheriff Ready
        unlockBadge("17") -- Precision
        _WT.LastSheriffShot = os.clock()
    end
end

--//==============================================================
--// MURDERER KILL-ALL ROUTINE
--//==============================================================
_WT.LastKnifeAttack = 0

local function murdererKillAll()
    if not PREMIUM or not State.MurdererKillAll then
        return
    end

    if not isAlive() then
        return
    end

    local knife = findToolByNames({"knife", "blade", "murderer"})

    if not knife then
        return
    end

    local target = _WT.nearestLivingPlayer()

    if not target then
        return
    end

    local targetRoot = getAliveRoot(target)

    if not targetRoot then
        return
    end

    local distance = (RootPart.Position - targetRoot.Position).Magnitude

    if distance > 14 then
        -- Safe-mode movement uses a bounded local movement step.
        if State.SafeMode and distance > 100 then
            return
        end

        local direction = (targetRoot.Position - RootPart.Position)

        if direction.Magnitude > 0 then
            local step = math.min(direction.Magnitude, 8)

            RootPart.CFrame =
                RootPart.CFrame
                + direction.Unit * step
        end
    else
        if os.clock() - _WT.LastKnifeAttack >= 0.18 then
            if equipTool(knife) then
                aimCameraAt(targetRoot.Position + Vector3.new(0, 1.0, 0))
                activateTool(knife)
                _WT.LastKnifeAttack = os.clock()
            end
        end
    end
end

--//==============================================================
--//==============================================================
--// COIN / THREAT-AWARE AUTOFARM
--// Rewritten around verification instead of assuming a teleport means
--// a collection. The script never counts a coin until the target changes,
--// disappears, or the player's observed currency increases.
--//==============================================================
local CoinObjects = {}
local CoinKnown = {}
_WT.LastCoinScan = 0
_WT.FarmBusy = false
local LastCollectedTarget = nil
_WT.LastCollectedPosition = nil
_WT.FARM_SCAN_INTERVAL = 0.45
_WT.FARM_VERIFY_TIMEOUT = 1.00
_WT.FARM_VERIFY_STEP = 0.08
_WT.FARM_TARGET_RETRIES = 2
_WT.FARM_FAIL_BLACKLIST_SECONDS = 1.75
_WT.FARM_MAX_BLACKLIST_SECONDS = 5.0
DANGER_RADIUS = tonumber(State.FarmDangerRadius) or 65
SAFE_COIN_RADIUS = tonumber(State.FarmSafeRadius) or 72
local CoinBlacklist = {}
local CoinFailureCount = {}

-- Pathfinding is used for the farm instead of setting the character's CFrame
-- directly on top of coins. This follows actual walkable map geometry and
-- automatically adapts when the current MM2 map changes.
_WT.FARM_AGENT_RADIUS = 2
_WT.FARM_AGENT_HEIGHT = 5
_WT.FARM_WAYPOINT_SPACING = 3.5
_WT.FARM_WAYPOINT_TIMEOUT = 4.5
_WT.FARM_REPATH_LIMIT = 3
_WT.FARM_CANDIDATE_LIMIT = math.clamp(tonumber(State.FarmCandidateLimit) or 8, 2, 20)
_WT.FARM_REPATH_DISTANCE = 5
_WT.FARM_GROUND_RAY_HEIGHT = 8
_WT.FARM_GROUND_RAY_DEPTH = 20

local function getCoinPart(object)
    if not object or not object.Parent then return nil end

    if object:IsA("BasePart") then
        local name = string.lower(object.Name)
        if name:find("coin", 1, true)
            or name:find("token", 1, true)
            or name:find("cash", 1, true)
            or name:find("collect", 1, true) then
            return object
        end
    end

    if object:IsA("Model") or object:IsA("Folder") then
        local directNames = {
            "Coin_Server", "Coin", "Token", "Cash", "Collect"
        }
        for _, name in ipairs(directNames) do
            local child = object:FindFirstChild(name)
            if child then
                if child:IsA("BasePart") then
                    return child
                end
                local handle = child:FindFirstChild("Handle", true)
                if handle and handle:IsA("BasePart") then
                    return handle
                end
            end
        end

        local handle = object:FindFirstChild("Handle", true)
        if handle and handle:IsA("BasePart") then
            local lower = string.lower(object.Name)
            if lower:find("coin", 1, true)
                or lower:find("token", 1, true)
                or lower:find("cash", 1, true)
                or lower:find("collect", 1, true) then
                return handle
            end
        end
    end

    return nil
end

local function coinIsAvailable(object)
    local part = getCoinPart(object)
    if not part or not part.Parent then return false end
    if part.Transparency >= 0.98 then return false end
    if part.Size.X <= 0 or part.Size.Y <= 0 or part.Size.Z <= 0 then return false end
    return true
end

scanCoins = function()
    table.clear(CoinObjects)
    table.clear(CoinKnown)
    local seen = {}

    for _, object in ipairs(workspace:GetDescendants()) do
        local part = getCoinPart(object)
        if part and coinIsAvailable(part) and not seen[part] then
            seen[part] = true
            CoinKnown[part] = true
            table.insert(CoinObjects, part)
        end
    end

    _WT.LastCoinScan = os.clock()
end


--//==============================================================
--// MM2 COIN ESP RENDERER
--// Visual-only markers; no movement, touch simulation, or collection.
--//==============================================================
local CoinESPObjects = {}
_WT.CoinESPScanClock = 0
_WT.CoinESPUpdateClock = 0

local function removeCoinMarker(part)
    local entry = CoinESPObjects[part]
    if not entry then return end
    pcall(function()
        if entry.Highlight then entry.Highlight:Destroy() end
        if entry.Billboard then entry.Billboard:Destroy() end
    end)
    CoinESPObjects[part] = nil
end

local function clearCoinMarkers()
    for part in pairs(CoinESPObjects) do
        removeCoinMarker(part)
    end
end

local function createCoinMarker(part)
    if not part or not part.Parent or CoinESPObjects[part] then return end

    local highlight = Instance.new("Highlight")
    highlight.Name = "WindTurfCoinESP"
    highlight.Adornee = part
    highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    highlight.FillColor = Color3.fromRGB(255, 205, 55)
    highlight.OutlineColor = Color3.fromRGB(255, 245, 170)
    highlight.FillTransparency = 0.68
    highlight.OutlineTransparency = 0.05
    highlight.Parent = MainGui

    local billboard = Instance.new("BillboardGui")
    billboard.Name = "WindTurfCoinDistance"
    billboard.Adornee = part
    billboard.Size = UDim2.fromOffset(110, 22)
    billboard.StudsOffset = Vector3.new(0, 1.2, 0)
    billboard.AlwaysOnTop = true
    billboard.Enabled = State.CoinESPDistance
    billboard.Parent = MainGui

    local label = Instance.new("TextLabel")
    label.Name = "Distance"
    label.Size = UDim2.fromScale(1, 1)
    label.BackgroundColor3 = Color3.fromRGB(12, 10, 5)
    label.BackgroundTransparency = 0.2
    label.BorderSizePixel = 0
    label.Text = "COIN"
    label.TextColor3 = Color3.fromRGB(255, 225, 105)
    label.TextStrokeTransparency = 0.25
    label.Font = Enum.Font.GothamBold
    label.TextSize = 10
    label.Parent = billboard

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 5)
    corner.Parent = label

    CoinESPObjects[part] = {
        Highlight = highlight,
        Billboard = billboard,
        Label = label,
    }
end

local function updateCoinESP()
    local enabled = State.CoinESP == true
    if CoinLabel then
        CoinLabel.Text = enabled and "COIN ESP ON" or "COIN ESP OFF"
    end

    if not enabled then
        clearCoinMarkers()
        if ENV.WindTurfCoinESPStatus then
            ENV.WindTurfCoinESPStatus.Text = "COINS FOUND: " .. tostring(#CoinObjects) .. " • ESP OFF"
        end
        return
    end

    local now = os.clock()
    if now - _WT.CoinESPScanClock >= 1.0 then
        scanCoins()
        _WT.CoinESPScanClock = now
    end
    if now - _WT.CoinESPUpdateClock < 0.15 then return end
    _WT.CoinESPUpdateClock = now

    local center = RootPart and RootPart.Parent and RootPart.Position or nil
    local maxDistance = math.max(0, tonumber(State.CoinESPMaxDistance) or 0)
    local shown = 0
    local live = {}

    for _, part in ipairs(CoinObjects) do
        if part and part.Parent and coinIsAvailable(part) then
            local distance = center and (part.Position - center).Magnitude or 0
            local inRange = maxDistance <= 0 or not center or distance <= maxDistance
            if inRange then
                live[part] = true
                shown += 1
                local entry = CoinESPObjects[part]
                if not entry then
                    createCoinMarker(part)
                    entry = CoinESPObjects[part]
                end
                if entry then
                    entry.Billboard.Enabled = State.CoinESPDistance == true
                    if center then
                        entry.Label.Text = string.format("COIN • %.0f studs", distance)
                    else
                        entry.Label.Text = "COIN"
                    end
                end
            end
        end
    end

    for part in pairs(CoinESPObjects) do
        if not live[part] then
            removeCoinMarker(part)
        end
    end

    if ENV.WindTurfCoinESPStatus then
        ENV.WindTurfCoinESPStatus.Text = string.format("COINS FOUND: %d • SHOWING: %d", #CoinObjects, shown)
    end
end

connect("CoinESPUpdate", RunService.Heartbeat, updateCoinESP)

connect("CoinDescendantAdded", workspace.DescendantAdded, function(object)
    local part = getCoinPart(object)
    if part and coinIsAvailable(part) and not CoinKnown[part] then
        CoinKnown[part] = true
        table.insert(CoinObjects, part)
    end
end)

connect("CoinDescendantRemoving", workspace.DescendantRemoving, function(object)
    CoinBlacklist[object] = nil
    CoinFailureCount[object] = nil
    CoinKnown[object] = nil
    for i = #CoinObjects, 1, -1 do
        if CoinObjects[i] == object then
            table.remove(CoinObjects, i)
            break
        end
    end
end)

local function getDangerousPlayers()
    local result = {}
    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer then
            local root = getAliveRoot(player)
            if root then
                local role = getPlayerRole(player)
                if role == "Murderer" or role == "Sheriff" or role == "Hero" then
                    table.insert(result, {
                        Player = player,
                        Root = root,
                        Role = role,
                        Distance = RootPart and (RootPart.Position - root.Position).Magnitude or math.huge,
                    })
                end
            end
        end
    end
    return result
end

function _WT.nearestDangerDistance()
    local closest = math.huge
    for _, danger in ipairs(getDangerousPlayers()) do
        closest = math.min(closest, danger.Distance)
    end
    return closest
end

function _WT.dangerousPlayerNearby(radius)
    if not RootPart then return false end
    radius = radius or DANGER_RADIUS
    return _WT.nearestDangerDistance() <= radius
end

function _WT.coinThreatDistance(object, dangers)
    local closest = math.huge
    local position = getCoinPart(object) and getCoinPart(object).Position
    if not position then return closest end
    for _, danger in ipairs(dangers) do
        if danger.Root and danger.Root.Parent then
            closest = math.min(closest, (danger.Root.Position - position).Magnitude)
        end
    end
    return closest
end

function _WT.coinIsBlacklisted(object)
    local untilTime = CoinBlacklist[object]
    if not untilTime then return false end
    if os.clock() >= untilTime then
        CoinBlacklist[object] = nil
        return false
    end
    return true
end

function _WT.blacklistCoin(object)
    if not object then return end
    local failures = (CoinFailureCount[object] or 0) + 1
    CoinFailureCount[object] = failures
    local duration = math.min(_WT.FARM_FAIL_BLACKLIST_SECONDS * failures, _WT.FARM_MAX_BLACKLIST_SECONDS)
    CoinBlacklist[object] = os.clock() + duration
end

function _WT.clearCoinFailure(object)
    if object then
        CoinBlacklist[object] = nil
        CoinFailureCount[object] = nil
    end
end

function _WT.getFarmTargetPosition(object)
    if not object or not object.Parent then return nil end
    local position = object.Position

    -- Coins can be slightly above/below the walkable floor. Project the target
    -- down to nearby ground so PathfindingService plans to a walkable point.
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = Character and {Character} or {}
    params.IgnoreWater = false

    local hit = workspace:Raycast(
        position + Vector3.new(0, 10, 0),
        Vector3.new(0, -30, 0),
        params
    )

    if hit then
        return hit.Position + Vector3.new(0, 1.8, 0)
    end

    return position
end

function _WT.createFarmPath(startPosition, targetPosition)
    local path = PathfindingService:CreatePath({
        AgentRadius = _WT.FARM_AGENT_RADIUS,
        AgentHeight = _WT.FARM_AGENT_HEIGHT,
        AgentCanJump = true,
        AgentCanClimb = true,
        WaypointSpacing = _WT.FARM_WAYPOINT_SPACING,
    })

    local ok = pcall(function()
        path:ComputeAsync(startPosition, targetPosition)
    end)

    if not ok or path.Status ~= Enum.PathStatus.Success then
        return nil
    end

    local waypoints = path:GetWaypoints()
    if #waypoints == 0 then
        return nil
    end

    if RootPart and not _WT.pathStillReasonable(waypoints, RootPart.Position) then
        return nil
    end

    return path, waypoints
end

function _WT.pathIsSafe(waypoints, dangers)
    for _, waypoint in ipairs(waypoints) do
        for _, danger in ipairs(dangers) do
            if danger.Root and danger.Root.Parent then
                if (danger.Root.Position - waypoint.Position).Magnitude < SAFE_COIN_RADIUS then
                    return false
                end
            end
        end
    end
    return true
end

function _WT.pathLength(waypoints, startPosition)
    local total = 0
    local previous = startPosition
    for _, waypoint in ipairs(waypoints) do
        total += (waypoint.Position - previous).Magnitude
        previous = waypoint.Position
    end
    return total
end


--//==============================================================
--// LIVE PATH MAP / TOP-DOWN DIAGRAM
--//==============================================================
-- This is a client-side visualization of the actual PathfindingService
-- waypoints selected by the farm. Green = current safe route, yellow =
-- coins, red = murderer danger area, blue = nearby map obstacles.
-- It does not move the character by itself.
local PATH_MAP_WORLD_RADIUS = 95
_WT.PathMapPanOffset = Vector2.zero
PathMapPanAnchor = nil
_WT.PathMapZoom = math.clamp(tonumber(_WT.PathMapZoom) or 1, 0.5, 3)
_WT.PATH_MAP_UPDATE_INTERVAL = 0.18
_WT.LastPathMapUpdate = 0

local function pathMapClear()
    if not PathMapCanvas then return end
    for _, child in ipairs(PathMapCanvas:GetChildren()) do
        if not child:GetAttribute("PathMapStatic") then
            pcall(function() child:Destroy() end)
        end
    end
end

local function pathMapLine(parent, a, b, color, thickness, zIndex)
    local delta = b - a
    local length = delta.Magnitude
    if length < 1 then return end

    local line = Instance.new("Frame")
    line.BorderSizePixel = 0
    line.BackgroundColor3 = color
    line.BackgroundTransparency = 0.08
    line.AnchorPoint = Vector2.new(0, 0.5)
    line.Position = UDim2.fromOffset(a.X, a.Y)
    line.Size = UDim2.fromOffset(length, thickness or 2)
    line.Rotation = math.deg(math.atan2(delta.Y, delta.X))
    line.ZIndex = zIndex or 5
    line.Parent = parent
end

local function pathMapDot(parent, point, diameter, color, strokeColor, zIndex)
    local dot = Instance.new("Frame")
    dot.AnchorPoint = Vector2.new(0.5, 0.5)
    dot.Position = UDim2.fromOffset(point.X, point.Y)
    dot.Size = UDim2.fromOffset(diameter, diameter)
    dot.BackgroundColor3 = color
    dot.BorderSizePixel = 0
    dot.ZIndex = zIndex or 10
    dot.Parent = parent

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(1, 0)
    corner.Parent = dot

    if strokeColor then
        local stroke = Instance.new("UIStroke")
        stroke.Color = strokeColor
        stroke.Thickness = 1
        stroke.Transparency = 0.15
        stroke.Parent = dot
    end

    return dot
end

local function pathMapPixelsPerStud(width, height)
    return (math.min(width, height) / (PATH_MAP_WORLD_RADIUS * 2)) * math.clamp(_WT.PathMapZoom or 1, 0.5, 3)
end

local function pathMapWorldToScreen(position, center, width, height)
    local scale = pathMapPixelsPerStud(width, height)
    local dx = position.X - center.X
    local dz = position.Z - center.Z

    return Vector2.new(
        width * 0.5 + dx * scale,
        height * 0.5 + dz * scale
    )
end

local function pathMapPointVisible(position, center, width, height, margin)
    local point = pathMapWorldToScreen(position, center, width, height)
    margin = margin or 0
    return point.X >= -margin and point.X <= width + margin
        and point.Y >= -margin and point.Y <= height + margin
end

local function pathMapGetCurrentFloorY(center)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = Character and {Character} or {}
    params.IgnoreWater = true
    params.RespectCanCollide = true

    local hit = workspace:Raycast(
        center + Vector3.new(0, 6, 0),
        Vector3.new(0, -90, 0),
        params
    )
    if hit then
        return hit.Position.Y
    end

    return center.Y - 3
end

local function pathMapOnCurrentFloor(position, floorY, tolerance)
    return math.abs(position.Y - floorY) <= (tolerance or 12)
end

function _WT.pathMapAddObstacle(parent, part, center, width, height)
    if not State.PathDiagramObstacles then return end
    if not part:IsA("BasePart") or not part.Parent then return end
    if not part.Anchored or not part.CanCollide then return end
    if Character and part:IsDescendantOf(Character) then return end
    if part.Transparency >= 0.92 then return end

    local size = part.Size
    local maxHorizontal = math.max(size.X, size.Z)
    local minHorizontal = math.min(size.X, size.Z)

    -- Skip floors, huge map shells and tiny decorative pieces.
    if size.Y > 18 then return end
    if maxHorizontal > 90 then return end
    if minHorizontal < 0.35 then return end

    local p = pathMapWorldToScreen(part.Position, center, width, height)
    local scale = pathMapPixelsPerStud(width, height)
    local right, look = part.CFrame.RightVector, part.CFrame.LookVector
    local halfX = (math.abs(right.X) * size.X + math.abs(look.X) * size.Z) * 0.5
    local halfZ = (math.abs(right.Z) * size.X + math.abs(look.Z) * size.Z) * 0.5
    local sx = math.max(2, halfX * 2 * scale)
    local sy = math.max(2, halfZ * 2 * scale)

    if p.X + sx * 0.5 < 0 or p.X - sx * 0.5 > width
        or p.Y + sy * 0.5 < 0 or p.Y - sy * 0.5 > height then
        return
    end

    local obstacle = Instance.new("Frame")
    obstacle.AnchorPoint = Vector2.new(0.5, 0.5)
    obstacle.Position = UDim2.fromOffset(p.X, p.Y)
    obstacle.Size = UDim2.fromOffset(math.min(sx, width), math.min(sy, height))
    obstacle.BackgroundColor3 = Color3.fromRGB(115, 125, 150)
    obstacle.BackgroundTransparency = 0.28
    obstacle.BorderSizePixel = 0
    obstacle.ZIndex = 2
    obstacle.Parent = parent
end

local function refreshPathMap(force)
    if not PathMapCanvas or not PathMapCanvas.Parent then return end
    if not State.PathDiagram then
        PathMapCanvas.Visible = false
        if PathMapStatus then
            PathMapStatus.Text = "MAP OFF"
        end
        return
    end

    PathMapCanvas.Visible = true

    if not force and os.clock() - _WT.LastPathMapUpdate < _WT.PATH_MAP_UPDATE_INTERVAL then
        return
    end
    _WT.LastPathMapUpdate = os.clock()

    pathMapClear()

    if not RootPart or not RootPart.Parent then
        if PathMapStatus then PathMapStatus.Text = "WAITING FOR CHARACTER" end
        return
    end

    local width = PathMapCanvas.AbsoluteSize.X
    local height = PathMapCanvas.AbsoluteSize.Y

    if width < 10 or height < 10 then
        return
    end

    local mapScale = pathMapPixelsPerStud(width, height)
    if mapScale <= 0 then return end
    local anchor = PathMapPanAnchor or RootPart.Position
    local center = anchor - Vector3.new(_WT.PathMapPanOffset.X / mapScale, 0, _WT.PathMapPanOffset.Y / mapScale)
    local currentFloorY = pathMapGetCurrentFloorY(center)

    -- Subtle grid for the diagram.
    for i = 1, 5 do
        local x = width * (i / 6)
        local y = height * (i / 6)

        local v = Instance.new("Frame")
        v.BorderSizePixel = 0
        v.BackgroundColor3 = Color3.fromRGB(45, 58, 95)
        v.BackgroundTransparency = 0.75
        v.Size = UDim2.fromOffset(1, height)
        v.Position = UDim2.fromOffset(x, 0)
        v.ZIndex = 1
        v.Parent = PathMapCanvas

        local h = Instance.new("Frame")
        h.BorderSizePixel = 0
        h.BackgroundColor3 = Color3.fromRGB(45, 58, 95)
        h.BackgroundTransparency = 0.75
        h.Size = UDim2.fromOffset(width, 1)
        h.Position = UDim2.fromOffset(0, y)
        h.ZIndex = 1
        h.Parent = PathMapCanvas
    end

    -- Nearby physical obstacles, top-down approximation.
    if State.PathDiagramObstacles then
        local overlap = OverlapParams.new()
        overlap.FilterType = Enum.RaycastFilterType.Exclude
        overlap.FilterDescendantsInstances = Character and {Character} or {}

        local parts = {}
        local ok = pcall(function()
            parts = workspace:GetPartBoundsInBox(
                CFrame.new(center),
                Vector3.new(
                    width / pathMapPixelsPerStud(width, height),
                    60,
                    height / pathMapPixelsPerStud(width, height)
                ),
                overlap
            )
        end)

        if ok then
            local drawn = 0
            for _, part in ipairs(parts) do
                if pathMapOnCurrentFloor(part.Position, currentFloorY, 20) then
                    _WT.pathMapAddObstacle(
                        PathMapCanvas,
                        part,
                        center,
                        width,
                        height
                    )
                    drawn += 1
                end
                if drawn >= 65 then
                    break
                end
            end
        end
    end

    -- Coin markers.
    if State.PathDiagramCoins then
        local coinDrawn = 0
        for _, coin in ipairs(CoinObjects) do
            if coinIsAvailable(coin)
                and pathMapOnCurrentFloor(coin.Position, currentFloorY, 10) then
                if pathMapPointVisible(coin.Position, center, width, height, 8) then
                    local p = pathMapWorldToScreen(
                        coin.Position,
                        center,
                        width,
                        height
                    )
                    pathMapDot(
                        PathMapCanvas,
                        p,
                        7,
                        Color3.fromRGB(255, 205, 55),
                        Color3.fromRGB(255, 240, 140),
                        7
                    )
                    coinDrawn += 1
                    if coinDrawn >= 30 then
                        break
                    end
                end
            end
        end
    end

    -- Murderer danger zones and line-of-sight direction.
    local murdererCount = 0
    if State.PathDiagramDanger then
        for _, danger in ipairs(getDangerousPlayers()) do
            if danger.Role == "Murderer"
                and danger.Root
                and danger.Root.Parent
                and pathMapOnCurrentFloor(danger.Root.Position, currentFloorY, 14)
                and pathMapPointVisible(
                    danger.Root.Position, center, width, height, DANGER_RADIUS
                ) then

                local dangerPoint = pathMapWorldToScreen(
                    danger.Root.Position,
                    center,
                    width,
                    height
                )

                local dangerRadiusPx =
                    DANGER_RADIUS * pathMapPixelsPerStud(width, height)

                local ring = Instance.new("Frame")
                ring.AnchorPoint = Vector2.new(0.5, 0.5)
                ring.Position = UDim2.fromOffset(dangerPoint.X, dangerPoint.Y)
                ring.Size = UDim2.fromOffset(
                    dangerRadiusPx * 2,
                    dangerRadiusPx * 2
                )
                ring.BackgroundColor3 = Color3.fromRGB(255, 55, 70)
                ring.BackgroundTransparency = 0.88
                ring.BorderSizePixel = 0
                ring.ZIndex = 3
                ring.Parent = PathMapCanvas

                local ringCorner = Instance.new("UICorner")
                ringCorner.CornerRadius = UDim.new(1, 0)
                ringCorner.Parent = ring

                local ringStroke = Instance.new("UIStroke")
                ringStroke.Color = Color3.fromRGB(255, 65, 80)
                ringStroke.Thickness = 1
                ringStroke.Transparency = 0.25
                ringStroke.Parent = ring

                local playerPoint = pathMapWorldToScreen(
                    center,
                    center,
                    width,
                    height
                )

                pathMapLine(
                    PathMapCanvas,
                    playerPoint,
                    dangerPoint,
                    Color3.fromRGB(255, 75, 90),
                    2,
                    6
                )

                pathMapDot(
                    PathMapCanvas,
                    dangerPoint,
                    12,
                    Color3.fromRGB(255, 55, 70),
                    Color3.fromRGB(255, 210, 215),
                    11
                )

                local x = Instance.new("TextLabel")
                x.AnchorPoint = Vector2.new(0.5, 0.5)
                x.Position = UDim2.fromOffset(dangerPoint.X, dangerPoint.Y)
                x.Size = UDim2.fromOffset(22, 22)
                x.BackgroundTransparency = 1
                x.Text = "×"
                x.TextColor3 = Color3.fromRGB(255, 255, 255)
                x.Font = Enum.Font.GothamBold
                x.TextSize = 15
                x.ZIndex = 12
                x.Parent = PathMapCanvas

                murdererCount += 1
            end
        end
    end

    -- All nearby players. These are visualization-only live position markers;
    -- they do not target, move, or attack players.
    if State.PathDiagramPlayers then
        local playerDrawn = 0
        for _, player in ipairs(Players:GetPlayers()) do
            if player ~= LocalPlayer then
                local otherRoot = getAliveRoot(player)
                if otherRoot and otherRoot.Parent
                    and pathMapOnCurrentFloor(otherRoot.Position, currentFloorY, 14) then
                    if pathMapPointVisible(
                        otherRoot.Position, center, width, height, 8
                    ) then
                        local otherPoint = pathMapWorldToScreen(
                            otherRoot.Position, center, width, height
                        )
                        local role = getPlayerRole(player)
                        local markerColor = Color3.fromRGB(95, 175, 255)
                        if role == "Murderer" then
                            markerColor = Color3.fromRGB(255, 70, 80)
                        elseif role == "Sheriff" then
                            markerColor = Color3.fromRGB(75, 185, 255)
                        elseif role == "Hero" then
                            markerColor = Color3.fromRGB(245, 205, 70)
                        end

                        pathMapDot(
                            PathMapCanvas, otherPoint, 9, markerColor,
                            Color3.fromRGB(235, 245, 255), 13
                        )

                        local label = Instance.new("TextLabel")
                        label.AnchorPoint = Vector2.new(0.5, 0)
                        label.Position = UDim2.fromOffset(otherPoint.X, otherPoint.Y + 6)
                        label.Size = UDim2.fromOffset(90, 13)
                        label.BackgroundTransparency = 1
                        label.Text = string.sub(player.Name, 1, 12)
                        label.TextColor3 = Color3.fromRGB(225, 235, 250)
                        label.Font = Enum.Font.GothamBold
                        label.TextSize = 6
                        label.TextXAlignment = Enum.TextXAlignment.Center
                        label.ZIndex = 14
                        label.Parent = PathMapCanvas

                        playerDrawn += 1
                        if playerDrawn >= 30 then
                            break
                        end
                    end
                end
            end
        end
    end

    -- Current player/start marker.
    local playerPoint = pathMapWorldToScreen(
        center,
        center,
        width,
        height
    )
    pathMapDot(
        PathMapCanvas,
        playerPoint,
        13,
        Color3.fromRGB(70, 230, 125),
        Color3.fromRGB(220, 255, 230),
        15
    )

    -- User-selected teleport pin. It stays at its real world position while
    -- the live map recentres around the moving player.
    if TeleportPinPosition then
        local pinPoint = pathMapWorldToScreen(
            TeleportPinPosition,
            center,
            width,
            height
        )
        if pinPoint.X >= 0 and pinPoint.X <= width
            and pinPoint.Y >= 0 and pinPoint.Y <= height then
            pathMapDot(
                PathMapCanvas,
                pinPoint,
                15,
                Color3.fromRGB(255, 55, 75),
                Color3.fromRGB(255, 230, 235),
                18
            )
            local pinLabel = Instance.new("TextLabel")
            pinLabel.AnchorPoint = Vector2.new(0.5, 1)
            pinLabel.Position = UDim2.fromOffset(pinPoint.X, pinPoint.Y - 10)
            pinLabel.Size = UDim2.fromOffset(72, 15)
            pinLabel.BackgroundTransparency = 1
            pinLabel.Text = "TELEPORT PIN"
            pinLabel.TextColor3 = Color3.fromRGB(255, 115, 130)
            pinLabel.Font = Enum.Font.GothamBold
            pinLabel.TextSize = 7
            pinLabel.ZIndex = 19
            pinLabel.Parent = PathMapCanvas
        end
    end

    -- Current actual PathfindingService route.
    local waypoints = LivePathWaypoints
    if waypoints and #waypoints >= 2 then
        local previous = nil

        for _, waypoint in ipairs(waypoints) do
            if waypoint and waypoint.Position then
                local p = pathMapWorldToScreen(
                    waypoint.Position,
                    center,
                    width,
                    height
                )

                if previous then
                    pathMapLine(
                        PathMapCanvas,
                        previous,
                        p,
                        Color3.fromRGB(60, 235, 120),
                        3,
                        9
                    )
                end

                pathMapDot(
                    PathMapCanvas,
                    p,
                    6,
                    Color3.fromRGB(70, 235, 140),
                    Color3.fromRGB(210, 255, 225),
                    10
                )

                previous = p
            end
        end
    end

    -- Current target coin.
    if LivePathTarget
        and LivePathTarget.Parent
        and coinIsAvailable(LivePathTarget)
        and pathMapOnCurrentFloor(LivePathTarget.Position, currentFloorY, 10) then

        local targetPoint = pathMapWorldToScreen(
            LivePathTarget.Position,
            center,
            width,
            height
        )

        pathMapDot(
            PathMapCanvas,
            targetPoint,
            11,
            Color3.fromRGB(255, 190, 45),
            Color3.fromRGB(255, 250, 175),
            14
        )

        local targetText = Instance.new("TextLabel")
        targetText.AnchorPoint = Vector2.new(0.5, 1)
        targetText.Position = UDim2.fromOffset(targetPoint.X, targetPoint.Y - 8)
        targetText.Size = UDim2.fromOffset(90, 16)
        targetText.BackgroundTransparency = 1
        targetText.Text = "TARGET"
        targetText.TextColor3 = Color3.fromRGB(255, 225, 100)
        targetText.Font = Enum.Font.GothamBold
        targetText.TextSize = 7
        targetText.ZIndex = 16
        targetText.Parent = PathMapCanvas
    end

    if PathMapStatus then
        local routeState = (waypoints and #waypoints >= 2)
            and "GREEN = CURRENT SAFE PATH"
            or "WAITING FOR SAFE PATH"

        if murdererCount > 0 then
            routeState = routeState .. " • RED = MURDERER"
        end

        PathMapStatus.Text = routeState
    end

    if PathMapTarget then
        if LivePathTarget and LivePathTarget.Parent then
            PathMapTarget.Text = "Target: " .. tostring(LivePathTarget.Name)
        else
            PathMapTarget.Text = "Target: none"
        end
    end
end


function _WT.isGroundedNear(position)
    local origin = position + Vector3.new(0, _WT.FARM_GROUND_RAY_HEIGHT, 0)
    local direction = Vector3.new(0, -_WT.FARM_GROUND_RAY_DEPTH, 0)

    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {Character}
    params.IgnoreWater = false

    return workspace:Raycast(origin, direction, params) ~= nil
end

function _WT.pathStillReasonable(waypoints, currentPosition)
    if not waypoints or #waypoints == 0 then
        return false
    end

    local first = waypoints[1]
    if first and (first.Position - currentPosition).Magnitude > 28 then
        return false
    end

    return true
end

function _WT.findBestPathCoin()
    if not RootPart or _WT.LastRole ~= "Innocent" then return nil, nil end

    local dangers = getDangerousPlayers()
    local nearbyThreat = false
    for _, danger in ipairs(dangers) do
        if danger.Distance <= DANGER_RADIUS then
            nearbyThreat = true
            break
        end
    end

    local candidates = {}
    local currentPosition = RootPart.Position

    for _, object in ipairs(CoinObjects) do
        if coinIsAvailable(object) and object ~= LastCollectedTarget and not _WT.coinIsBlacklisted(object) then
            local distance = (currentPosition - object.Position).Magnitude
            if distance <= CONFIG.CoinSearchRadius then
                local threatDistance = _WT.coinThreatDistance(object, dangers)
                if threatDistance >= SAFE_COIN_RADIUS then
                    table.insert(candidates, {
                        Object = object,
                        Distance = distance,
                        ThreatDistance = threatDistance,
                    })
                end
            end
        end
    end

    table.sort(candidates, function(a, b)
        if nearbyThreat then
            return a.ThreatDistance > b.ThreatDistance
        end
        return a.Distance < b.Distance
    end)

    local bestObject, bestPath, bestScore = nil, nil, math.huge
    local checked = math.min(#candidates, _WT.FARM_CANDIDATE_LIMIT)

    for index = 1, checked do
        local candidate = candidates[index]
        local targetPosition = _WT.getFarmTargetPosition(candidate.Object)
        local path, waypoints
        if targetPosition then
            path, waypoints = _WT.createFarmPath(currentPosition, targetPosition)
        end
        if path and waypoints and _WT.pathIsSafe(waypoints, dangers) then
            local length = _WT.pathLength(waypoints, currentPosition)
            local threatBonus = math.max(0, SAFE_COIN_RADIUS - candidate.ThreatDistance)
            local score = (State.FarmPreferShortPath and length or candidate.Distance) + threatBonus * 3

            if score < bestScore then
                bestScore = score
                bestObject = candidate.Object
                bestPath = path
            end
        end
    end

    if bestObject and bestPath then
        LivePathTarget = bestObject
        LivePathWaypoints = bestPath:GetWaypoints()
        LivePathTimestamp = os.clock()
    elseif not bestObject and nearbyThreat then
        LivePathWaypoints = nil
        LivePathTarget = nil
        if FarmDebugStatus then FarmDebugStatus.Text = "● ACTIVE" end
        if FarmDebugPhase then FarmDebugPhase.Text = "Status: AVOIDING THREAT" end
    end

    return bestObject, bestPath
end

function _WT.updateCoinLabel()
    if CoinLabel then
        CoinLabel.Text = State.CoinESP and "COIN ESP ON" or "COIN ESP OFF"
    end
end

function _WT.readCurrencyValue()
    local values = {
        LocalPlayer:FindFirstChild("Coins"),
        LocalPlayer:FindFirstChild("CoinCount"),
        LocalPlayer:FindFirstChild("Currency"),
        LocalPlayer:FindFirstChild("Cash"),
    }

    for _, value in ipairs(values) do
        if value and (value:IsA("IntValue") or value:IsA("NumberValue")) then
            local number = tonumber(value.Value)
            if number and number >= 0 then
                return number
            end
        end
    end

    return nil
end

function _WT.beginRoundCounter()
    RoundCurrencyBaseline = _WT.readCurrencyValue()
    RoundStarted = true
    LobbyTeleportStarted = false
    State.CoinCount = 0
    _WT.updateCoinLabel()
end

function _WT.observedRoundCoinCount()
    local current = _WT.readCurrencyValue()
    if current == nil then
        return nil
    end

    if RoundCurrencyBaseline == nil then
        RoundCurrencyBaseline = current
        return 0
    end

    return math.max(0, math.floor(current - RoundCurrencyBaseline + 0.0001))
end

function _WT.coinWasCollected(object, originalParent, originalTransparency)
    if not object then return true end
    if not object.Parent then return true end
    if object.Parent ~= originalParent then return true end
    if object.Transparency >= 0.98 then return true end
    if originalTransparency < 0.98 and object.Transparency - originalTransparency >= 0.45 then
        return true
    end
    return false
end

function _WT.verifyCoinCollected(object, beforeObserved, originalParent, originalTransparency)
    if not object then return false end
    local deadline = os.clock() + _WT.FARM_VERIFY_TIMEOUT

    while os.clock() < deadline do
        local observed = _WT.observedRoundCoinCount()
        if observed ~= nil and beforeObserved ~= nil and observed > beforeObserved then
            return true
        end

        if _WT.coinWasCollected(object, originalParent, originalTransparency) then
            return true
        end

        task.wait(_WT.FARM_VERIFY_STEP)
    end

    return false
end

function _WT.followFarmPath(path, target, repathCount)
    repathCount = tonumber(repathCount) or 0
    if repathCount > 2 then return false end
    if not path or not target or not Humanoid or not RootPart or not Character then return false end
    local waypoints = path:GetWaypoints()
    if #waypoints == 0 then return false end
    local stepLimit = math.clamp(tonumber(State.FarmTeleportStepLimit) or 45, 5, 120)
    local delaySeconds = math.clamp(tonumber(State.FarmTeleportDelay) or 1, 1, 30) / 30
    local rotation = RootPart.CFrame.Rotation
    local lastPosition = RootPart.Position

    for index, waypoint in ipairs(waypoints) do
        if not State.AutoFarm or not isAlive() or _WT.LastRole ~= "Innocent" or not coinIsAvailable(target) then return false end
        if not waypoint or typeof(waypoint.Position) ~= "Vector3" then return false end
        local dangers = getDangerousPlayers()
        for _, danger in ipairs(dangers) do
            if danger.Root and danger.Root.Parent and (danger.Root.Position - waypoint.Position).Magnitude < SAFE_COIN_RADIUS then
                if FarmDebugPhase then FarmDebugPhase.Text = "Status: THREAT NEAR ROUTE" end
                return false
            end
        end
        local destination = waypoint.Position
        local gap = (destination - lastPosition).Magnitude
        if gap > stepLimit then
            if FarmDebugPhase then FarmDebugPhase.Text = "Status: RECHECKING LONG STEP" end
            local targetPosition = _WT.getFarmTargetPosition(target) or target.Position
            local newPath, newWaypoints = _WT.createFarmPath(RootPart.Position, targetPosition)
            if not newPath or not newWaypoints or not _WT.pathIsSafe(newWaypoints, dangers) then return false end
            -- Re-enter using the newly calculated path; cap retries through the path's shorter first segment.
            path, waypoints = newPath, newWaypoints
            return _WT.followFarmPath(path, target, repathCount + 1)
        end
        if waypoint.Action == Enum.PathWaypointAction.Jump then destination = destination + Vector3.new(0, 2.5, 0) end
        if FarmDebugPhase then FarmDebugPhase.Text = "Status: TELEPORT STEP " .. tostring(index) .. "/" .. tostring(#waypoints) end
        local moved = pcall(function()
            Character:PivotTo(CFrame.new(destination) * rotation)
            RootPart.AssemblyLinearVelocity = Vector3.zero
            RootPart.AssemblyAngularVelocity = Vector3.zero
        end)
        if not moved then return false end
        task.wait(delaySeconds)
        if not isAlive() then return false end
        lastPosition = RootPart.Position
        rotation = RootPart.CFrame.Rotation
        LivePathWaypoints, LivePathTarget, LivePathTimestamp = waypoints, target, os.clock()
    end
    if Humanoid then pcall(function() Humanoid:Move(Vector3.zero) end) end
    unlockBadge("4"); unlockBadge("5"); unlockBadge("11")
    return true
end

function _WT.farmOneCoin(target, precomputedPath)
    if not State.AutoFarm or not target or not coinIsAvailable(target)
        or _WT.LastRole ~= "Innocent" then
        return false
    end

    local beforeObserved = _WT.observedRoundCoinCount()
    local originalParent = target.Parent
    local originalTransparency = target.Transparency

    if FarmDebugStatus then FarmDebugStatus.Text = "● ACTIVE" end
    if FarmDebugPhase then FarmDebugPhase.Text = "Status: CALCULATING SAFE PATH" end

    for attempt = 1, _WT.FARM_TARGET_RETRIES do
        if not State.AutoFarm or _WT.LastRole ~= "Innocent" or not isAlive() then
            return false
        end

        if not coinIsAvailable(target) then
            _WT.clearCoinFailure(target)
            return true
        end

        if _WT.coinIsBlacklisted(target) then
            return false
        end

        local dangers = getDangerousPlayers()
        if _WT.coinThreatDistance(target, dangers) < SAFE_COIN_RADIUS then
            if FarmDebugPhase then FarmDebugPhase.Text = "Status: AVOIDING THREAT" end
            return false
        end

        local path = precomputedPath
        local waypoints
        if not path then
            local targetPosition = _WT.getFarmTargetPosition(target) or target.Position
            path, waypoints = _WT.createFarmPath(RootPart.Position, targetPosition)
        else
            waypoints = path:GetWaypoints()
        end

        if path and waypoints and _WT.pathIsSafe(waypoints, dangers) then
            if _WT.followFarmPath(path, target) then
                if FarmDebugPhase then FarmDebugPhase.Text = "Status: COLLECTING" end
                if _WT.verifyCoinCollected(target, beforeObserved, originalParent, originalTransparency) then
                    _WT.clearCoinFailure(target)
                    LivePathWaypoints = nil
                    LivePathTarget = nil
                    LivePathTimestamp = os.clock()
                    return true
                end
            end
        end

        precomputedPath = nil
        if attempt < _WT.FARM_TARGET_RETRIES then
            if FarmDebugPhase then FarmDebugPhase.Text = "Status: REPLANNING" end
            task.wait(0.12)
        end
    end

    _WT.blacklistCoin(target)
    LivePathWaypoints = nil
    LivePathTarget = nil
    LivePathTimestamp = os.clock()
    if FarmDebugStatus then FarmDebugStatus.Text = "● ACTIVE" end
    if FarmDebugPhase then FarmDebugPhase.Text = "Status: COIN FAILED" end
    return false
end

--//==============================================================
--// DROPPED GUN / SHERIFF / HERO SUPPORT
--//==============================================================
_WT.LastGunTeleport = 0
_WT.GunTeleportCooldown = 0.35
_WT.LastGunShot = 0
_WT.GunShotCooldown = 0.35

function _WT.isGunName(name)
    name = string.lower(tostring(name or ""))
    return name:find("gun", 1, true)
        or name:find("sheriff", 1, true)
        or name:find("revolver", 1, true)
end

function _WT.findDroppedGun()
    for _, object in ipairs(workspace:GetDescendants()) do
        if object:IsA("Tool") and _WT.isGunName(object.Name) then
            local handle = object:FindFirstChild("Handle")
            if handle and handle:IsA("BasePart") and object.Parent ~= LocalPlayer.Character then
                return object, handle
            end
        end
    end
    return nil, nil
end

function _WT.gunIsSafe(handle)
    if not handle or not handle.Parent then return false end
    for _, danger in ipairs(getDangerousPlayers()) do
        if danger.Root and (danger.Root.Position - handle.Position).Magnitude < DANGER_RADIUS then
            return false
        end
    end
    return true
end

function _WT.autoTeleportToDroppedGun()
    if not State.AutoGunPickup or not isAlive() or not RootPart then return end
    if State.CoinCount >= State.CoinGoal then return end
    if _WT.LastRole ~= "Innocent" and _WT.LastRole ~= "Sheriff" and _WT.LastRole ~= "Hero" then return end
    if os.clock() - _WT.LastGunTeleport < _WT.GunTeleportCooldown then return end

    local gun, handle = _WT.findDroppedGun()
    if not gun or not handle or not _WT.gunIsSafe(handle) then return end

    local before = gun.Parent
    local ok = pcall(function()
        RootPart.CFrame = CFrame.new(handle.Position + Vector3.new(0, 1.5, 0))
        RootPart.AssemblyLinearVelocity = Vector3.zero
        RootPart.AssemblyAngularVelocity = Vector3.zero
    end)

    if ok then
        _WT.LastGunTeleport = os.clock()
        task.spawn(function()
            task.wait(0.12)
            -- Do not repeatedly teleport to the same rejected pickup.
            if gun.Parent == before and gun.Parent and isAlive() then
                return
            end
        end)
    end
end

function _WT.autoShootMurdererWithGun()
    if not State.AutoGunShoot or not isAlive() then return end
    if _WT.LastRole ~= "Sheriff" and _WT.LastRole ~= "Hero" then return end
    if os.clock() - _WT.LastGunShot < _WT.GunShotCooldown then return end

    local gun = findToolByNames({"gun", "sheriff", "revolver"})
    if not gun then return end
    local murderer = _WT.findLikelyMurderer()
    if not murderer then return end
    local targetRoot = getAliveRoot(murderer)
    if not targetRoot then return end

    local distance = (RootPart.Position - targetRoot.Position).Magnitude
    if State.SafeMode and distance > 250 then return end

    if equipTool(gun) then
        aimCameraAt(targetRoot.Position + Vector3.new(0, 1.15, 0))
        activateTool(gun)
        _WT.LastGunShot = os.clock()
    end
end

--//==============================================================
--// CHAT MONITOR
--//==============================================================
local ChatHistory = {}

local function hookChat(player)
    if player == LocalPlayer then
        return
    end

    connect(
        "Chat_" .. tostring(player.UserId),
        player.Chatted,
        function(message)
            if not State.ChatMonitor then
                return
            end

            local cleaned = string.lower(tostring(message))
                :gsub("[%c]", " ")
                :gsub("%s+", " ")
                :gsub("^%s+", "")
                :gsub("%s+$", "")
                :sub(1, 160)

            -- Very short replies ("gg", "lol", "ok", etc.) are common
            -- conversation and should not trigger a spam flag by themselves.
            local meaningful = cleaned:gsub("[%p%s_]", "")
            local wordCount = 0
            for _ in cleaned:gmatch("%S+") do
                wordCount += 1
            end
            if #meaningful < 8 or wordCount < 2 then
                return
            end

            local now = os.clock()
            local previous = ChatHistory[player.UserId]

            if previous
                and previous.Message == cleaned
                and now - previous.LastTime <= 10
                and now - previous.FirstTime <= 10 then

                previous.Count += 1
                previous.LastTime = now
            else
                previous = {
                    Message = cleaned,
                    Count = 1,
                    FirstTime = now,
                    LastTime = now,
                    LastFlag = previous and previous.LastFlag or 0
                }
                ChatHistory[player.UserId] = previous
            end

            -- Require four matching messages in a short burst. A per-player
            -- cooldown prevents the same burst from repeatedly re-flagging.
            if previous.Count >= 4 and now - (previous.LastFlag or 0) >= 30 then
                flagPlayer(player, "repeated identical chat (4 messages)", "chat", 0.8)
                previous.LastFlag = now
                previous.Count = 0
                previous.FirstTime = now
                previous.LastTime = now
            end
        end
    )
end

for _, player in ipairs(Players:GetPlayers()) do
    hookChat(player)
end

connect("PlayerAdded", Players.PlayerAdded, function(player)
    hookChat(player)
end)

connect("PlayerRemoving", Players.PlayerRemoving, function(player)
    ChatHistory[player.UserId] = nil
    MovementSamples[player.UserId] = nil
    SuspiciousPlayers[player] = nil

    if CurrentSuspiciousTarget == player then
        CurrentSuspiciousTarget = nil
        _WT.CurrentSuspiciousTarget = nil
    end
end)

--//==============================================================
--// LIVE PATH MAP PAGE
--//==============================================================
do
    local page = Pages.Map

    section(page, "TARGET TRACKER • LAST KNOWN POSITION")
    local targetQuery = Instance.new("TextBox")
    targetQuery.Name = "TargetTrackerSearch"
    targetQuery.Size = UDim2.new(1, -5, 0, 34)
    targetQuery.BackgroundColor3 = Color3.fromRGB(8, 12, 22)
    targetQuery.BorderSizePixel = 0
    targetQuery.ClearTextOnFocus = false
    targetQuery.PlaceholderText = "Enter full or partial username"
    targetQuery.Text = ""
    targetQuery.TextColor3 = Color3.fromRGB(235, 238, 248)
    targetQuery.PlaceholderColor3 = Color3.fromRGB(115, 130, 155)
    targetQuery.Font = Enum.Font.Gotham
    targetQuery.TextSize = 9
    targetQuery.Parent = page
    local tqc = Instance.new("UICorner")
    tqc.CornerRadius = UDim.new(0, 8)
    tqc.Parent = targetQuery

    local targetStatus = Instance.new("TextLabel")
    targetStatus.Name = "TargetTrackerStatus"
    targetStatus.Size = UDim2.new(1, -5, 0, 54)
    targetStatus.BackgroundColor3 = Color3.fromRGB(6, 10, 18)
    targetStatus.BorderSizePixel = 0
    targetStatus.Text = "NO TARGET LOCKED\nSearch a username to begin tracking."
    targetStatus.TextColor3 = Color3.fromRGB(155, 185, 220)
    targetStatus.Font = Enum.Font.Gotham
    targetStatus.TextSize = 8
    targetStatus.TextWrapped = true
    targetStatus.Parent = page
    local tsc = Instance.new("UICorner")
    tsc.CornerRadius = UDim.new(0, 8)
    tsc.Parent = targetStatus

    local targetResults = Instance.new("Frame")
    targetResults.Name = "TargetTrackerResults"
    targetResults.Size = UDim2.new(1, -5, 0, 0)
    targetResults.BackgroundTransparency = 1
    targetResults.BorderSizePixel = 0
    targetResults.AutomaticSize = Enum.AutomaticSize.Y
    targetResults.Parent = page
    local trl = Instance.new("UIListLayout")
    trl.Padding = UDim.new(0, 4)
    trl.SortOrder = Enum.SortOrder.LayoutOrder
    trl.Parent = targetResults

    local selectedTrackedPlayer, lastTrackedPosition, lastTrackedClock = nil, nil, 0
    local targetResultButtons = {}
    local function clearTargetResults()
        for _, item in ipairs(targetResultButtons) do
            if item and item.Parent then item:Destroy() end
        end
        table.clear(targetResultButtons)
    end
    local function targetPositionOf(player)
        if not player or not player.Parent then return nil end
        local char = player.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        if root and root:IsA("BasePart") then return root.Position end
        return nil
    end
    local function refreshTargetStatus()
        if not selectedTrackedPlayer then
            targetStatus.Text = "NO TARGET LOCKED\nSearch a username to begin tracking."
            return
        end
        local pos = targetPositionOf(selectedTrackedPlayer)
        if pos then
            lastTrackedPosition, lastTrackedClock = pos, os.clock()
            _WT.LastTrackedPlayerPosition = pos
            _WT.LastTrackedPlayerName = selectedTrackedPlayer.Name
            local dist = RootPart and RootPart.Parent and (RootPart.Position - pos).Magnitude or -1
            targetStatus.Text = string.format(
                "LOCKED: %s (@%s)\nLIVE X %.1f  Y %.1f  Z %.1f\n%s",
                selectedTrackedPlayer.DisplayName, selectedTrackedPlayer.Name,
                pos.X, pos.Y, pos.Z,
                dist >= 0 and string.format("Distance: %.1f studs", dist) or "Distance unavailable"
            )
        elseif lastTrackedPosition then
            targetStatus.Text = string.format(
                "TARGET NOT VISIBLE: @%s\nLAST SEEN X %.1f  Y %.1f  Z %.1f\nLast update %.1fs ago",
                selectedTrackedPlayer.Name, lastTrackedPosition.X, lastTrackedPosition.Y,
                lastTrackedPosition.Z, math.max(0, os.clock() - lastTrackedClock)
            )
        else
            targetStatus.Text = "LOCKED: @" .. selectedTrackedPlayer.Name .. "\nWaiting for character spawn..."
        end
    end
    local function searchTrackedPlayers()
        clearTargetResults()
        local query = string.lower((targetQuery.Text or ""):gsub("^%s+", ""):gsub("%s+$", ""))
        if query == "" then
            targetStatus.Text = "TYPE A USERNAME\nPartial names are supported."
            return
        end
        local matches = {}
        for _, candidate in ipairs(Players:GetPlayers()) do
            if candidate ~= LocalPlayer then
                local username = string.lower(candidate.Name)
                local displayName = string.lower(candidate.DisplayName or "")
                if username:find(query, 1, true) or displayName:find(query, 1, true) then
                    table.insert(matches, candidate)
                end
            end
        end
        table.sort(matches, function(a, b)
            local an, bn = string.lower(a.Name), string.lower(b.Name)
            if (an == query) ~= (bn == query) then return an == query end
            if (an:sub(1, #query) == query) ~= (bn:sub(1, #query) == query) then
                return an:sub(1, #query) == query
            end
            return an < bn
        end)
        for index = 1, math.min(#matches, 6) do
            local candidate = matches[index]
            local row = button(targetResults, "LOCK  @" .. candidate.Name,
                candidate.DisplayName .. " • tap to select",
                function()
                    selectedTrackedPlayer = candidate
                    lastTrackedPosition = targetPositionOf(candidate)
                    lastTrackedClock = os.clock()
                    _WT.SelectedTrackedPlayer = candidate
                    _WT.LastTrackedPlayerName = candidate.Name
                    _WT.LastTrackedPlayerPosition = lastTrackedPosition
                    clearTargetResults()
                    refreshTargetStatus()
                    notify("Target Tracker", "Locked onto @" .. candidate.Name, 3)
                end)
            table.insert(targetResultButtons, row)
        end
        targetStatus.Text = #matches > 0
            and string.format("%d match(es) • choose a player below.", #matches)
            or "NO MATCHES FOUND\nTry a shorter username."
    end
    button(page, "Search Players", "Find players by full or partial username/display name.", searchTrackedPlayers)
    button(page, "Refresh Last Known Position", "Refresh the selected player's live position.", refreshTargetStatus)
    button(page, "Teleport to Selected Player", "Move to the selected player's live position in an experience you own; use last-known coordinates if unavailable.", function()
        if game.CreatorType ~= Enum.CreatorType.User or game.CreatorId ~= LocalPlayer.UserId then
            notify("Target Teleport", "This tool is limited to an experience owned by your account.", 4)
            return
        end
        local destination = selectedTrackedPlayer and targetPositionOf(selectedTrackedPlayer) or nil
        if typeof(destination) ~= "Vector3" then destination = _WT.LastTrackedPlayerPosition or lastTrackedPosition end
        if typeof(destination) ~= "Vector3" then
            notify("Target Teleport", "No saved target position yet. Lock onto a player first.", 3)
            return
        end
        local character = LocalPlayer.Character
        local ownRoot = character and character:FindFirstChild("HumanoidRootPart")
        local ownHumanoid = character and character:FindFirstChildOfClass("Humanoid")
        if not ownRoot or not ownRoot:IsA("BasePart") or not ownHumanoid or ownHumanoid.Health <= 0 then
            notify("Target Teleport", "Your character is not ready.", 3)
            return
        end

        -- Auto Farm has a waypoint loop that can overwrite a manual position move.
        -- Stop it first, then yield long enough for an in-flight waypoint step to exit.
        local farmWasRunning = State.AutoFarm == true
        if farmWasRunning then
            State.AutoFarm = false
            if FarmDebugStatus then FarmDebugStatus.Text = "○ PAUSED FOR TARGET TELEPORT" end
            if FarmDebugPhase then FarmDebugPhase.Text = "Status: TARGET TELEPORT REQUESTED" end
            task.wait(0.08)
        end

        -- Reacquire the current character/root after yielding.
        character = LocalPlayer.Character
        ownRoot = character and character:FindFirstChild("HumanoidRootPart")
        ownHumanoid = character and character:FindFirstChildOfClass("Humanoid")
        if not ownRoot or not ownRoot:IsA("BasePart") or not ownHumanoid or ownHumanoid.Health <= 0 then
            notify("Target Teleport", "Your character changed or is not ready. Auto Farm remains paused.", 3)
            return
        end

        -- This moves only the local player's character; use only in your own experience.
        local destinationCFrame = CFrame.new(destination + Vector3.new(0, 3, 0)) * ownRoot.CFrame.Rotation
        local ok = pcall(function()
            ownRoot.AssemblyLinearVelocity = Vector3.zero
            ownRoot.AssemblyAngularVelocity = Vector3.zero
            character:PivotTo(destinationCFrame)
            ownRoot.AssemblyLinearVelocity = Vector3.zero
            ownRoot.AssemblyAngularVelocity = Vector3.zero
        end)
        if ok then
            notify("Target Teleport", farmWasRunning
                and "Moved to the selected player. Auto Farm was paused so it will not pull you back."
                or "Moved to the selected player's last-known position.", 4)
        else
            notify("Target Teleport", "The move was blocked by the experience. Auto Farm remains paused if it was running.", 4)
        end
    end)
    button(page, "Unlock Target", "Clear the target and saved last-known position.", function()
        selectedTrackedPlayer, lastTrackedPosition, lastTrackedClock = nil, nil, 0
        _WT.SelectedTrackedPlayer = nil
        _WT.LastTrackedPlayerName = nil
        _WT.LastTrackedPlayerPosition = nil
        clearTargetResults()
        refreshTargetStatus()
    end)
    connect("TargetTrackerHeartbeat", RunService.Heartbeat, function()
        if selectedTrackedPlayer then refreshTargetStatus() end
    end)
    connect("TargetTrackerPlayerRemoving", Players.PlayerRemoving, function(player)
        if player == selectedTrackedPlayer then
            local finalPos = targetPositionOf(player)
            if finalPos then
                lastTrackedPosition = finalPos
                _WT.LastTrackedPlayerPosition = finalPos
            end
            lastTrackedClock = os.clock()
            targetStatus.Text = "TARGET LEFT SERVER: @" .. player.Name
            if lastTrackedPosition then
                targetStatus.Text ..= string.format(
                    "\nLAST SEEN X %.1f  Y %.1f  Z %.1f",
                    lastTrackedPosition.X, lastTrackedPosition.Y, lastTrackedPosition.Z
                )
            end
        end
    end)

    section(page, "TELEPORT MAP")

    local info = Instance.new("TextLabel")
    info.Size = UDim2.new(1, -5, 0, 32)
    info.BackgroundTransparency = 1
    info.Text = "Live top-down map. Green = route • Red = murderer • Yellow = coins • Blue/Gold = players."
    info.TextColor3 = Color3.fromRGB(150, 165, 195)
    info.Font = Enum.Font.Gotham
    info.TextSize = 8
    info.TextWrapped = true
    info.TextXAlignment = Enum.TextXAlignment.Left
    info.Parent = page

    PathMapCanvas = Instance.new("Frame")
    PathMapCanvas.Name = "LivePathMap"
    PathMapCanvas.Size = UDim2.new(1, -5, 0, 188)
    PathMapCanvas.BackgroundColor3 = Color3.fromRGB(5, 9, 22)
    PathMapCanvas.BorderSizePixel = 0
    PathMapCanvas.ClipsDescendants = true
    PathMapCanvas.Active = true
    PathMapCanvas.Parent = page

    local mapCorner = Instance.new("UICorner")
    mapCorner.CornerRadius = UDim.new(0, 12)
    mapCorner:SetAttribute("PathMapStatic", true)
    mapCorner.Parent = PathMapCanvas

    local mapStroke = Instance.new("UIStroke")
    mapStroke.Color = Color3.fromRGB(50, 75, 125)
    mapStroke.Transparency = 0.25
    mapStroke:SetAttribute("PathMapStatic", true)
    mapStroke.Parent = PathMapCanvas

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -12, 0, 18)
    title.Position = UDim2.fromOffset(7, 5)
    title.BackgroundTransparency = 1
    title.Text = "TELEPORT MAP • LIVE TRACKING"
    title.TextColor3 = Color3.fromRGB(120, 200, 255)
    title.Font = Enum.Font.GothamBold
    title.TextSize = 8
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.ZIndex = 20
    title:SetAttribute("PathMapStatic", true)
    title.Parent = PathMapCanvas

    PathMapStatus = Instance.new("TextLabel")
    PathMapStatus.Size = UDim2.new(1, -12, 0, 18)
    PathMapStatus.Position = UDim2.new(0, 7, 1, -22)
    PathMapStatus.BackgroundTransparency = 1
    PathMapStatus.Text = "WAITING FOR SAFE PATH"
    PathMapStatus.TextColor3 = Color3.fromRGB(130, 155, 195)
    PathMapStatus.Font = Enum.Font.GothamBold
    PathMapStatus.TextSize = 7
    PathMapStatus.TextXAlignment = Enum.TextXAlignment.Left
    PathMapStatus.ZIndex = 20
    PathMapStatus:SetAttribute("PathMapStatic", true)
    PathMapStatus.Parent = PathMapCanvas

    PathMapTarget = Instance.new("TextLabel")
    PathMapTarget.Size = UDim2.fromOffset(130, 18)
    PathMapTarget.Position = UDim2.new(1, -137, 1, -22)
    PathMapTarget.BackgroundTransparency = 1
    PathMapTarget.Text = "Target: none"
    PathMapTarget.TextColor3 = Color3.fromRGB(255, 220, 105)
    PathMapTarget.Font = Enum.Font.GothamBold
    PathMapTarget.TextSize = 7
    PathMapTarget.TextXAlignment = Enum.TextXAlignment.Right
    PathMapTarget.ZIndex = 20
    PathMapTarget:SetAttribute("PathMapStatic", true)
    PathMapTarget.Parent = PathMapCanvas

    PathMapInputSurface = Instance.new("TextButton")
    PathMapInputSurface.Name = "PathMapInputSurface"
    PathMapInputSurface.Size = UDim2.fromScale(1, 1)
    PathMapInputSurface.Position = UDim2.fromOffset(0, 0)
    PathMapInputSurface.BackgroundTransparency = 1
    PathMapInputSurface.Text = ""
    PathMapInputSurface.TextTransparency = 1
    PathMapInputSurface.AutoButtonColor = false
    PathMapInputSurface.Active = true
    PathMapInputSurface.ZIndex = 40
    PathMapInputSurface:SetAttribute("PathMapStatic", true)
    PathMapInputSurface.Parent = PathMapCanvas

    PathMapPinStatus = Instance.new("TextLabel")
    PathMapPinStatus.Size = UDim2.new(1, -5, 0, 18)
    PathMapPinStatus.BackgroundTransparency = 1
    PathMapPinStatus.Text = "Tap and release to pin • Drag to pan the map"
    PathMapPinStatus.TextColor3 = Color3.fromRGB(255, 125, 140)
    PathMapPinStatus.Font = Enum.Font.GothamSemibold
    PathMapPinStatus.TextSize = 8
    PathMapPinStatus.TextXAlignment = Enum.TextXAlignment.Left
    PathMapPinStatus.Parent = page

    PathMapFullscreenOverlay = Instance.new("Frame")
    PathMapFullscreenOverlay.Name = "PathMapFullscreenOverlay"
    PathMapFullscreenOverlay.Size = UDim2.fromScale(1, 1)
    PathMapFullscreenOverlay.BackgroundColor3 = Color3.fromRGB(5, 7, 15)
    PathMapFullscreenOverlay.BorderSizePixel = 0
    PathMapFullscreenOverlay.Visible = false
    PathMapFullscreenOverlay.ZIndex = 200
    PathMapFullscreenOverlay.Parent = MainGui

    local fullMapTitle = Instance.new("TextLabel")
    fullMapTitle.Size = UDim2.new(1, -120, 0, 38)
    fullMapTitle.Position = UDim2.fromOffset(14, 7)
    fullMapTitle.BackgroundTransparency = 1
    fullMapTitle.Text = "WINDTURF • FULL SCREEN LIVE MAP"
    fullMapTitle.TextColor3 = Color3.fromRGB(235, 240, 255)
    fullMapTitle.Font = Enum.Font.GothamBlack
    fullMapTitle.TextSize = 14
    fullMapTitle.TextXAlignment = Enum.TextXAlignment.Left
    fullMapTitle.ZIndex = 220
    fullMapTitle.Parent = PathMapFullscreenOverlay

    local closeFullMap = Instance.new("TextButton")
    closeFullMap.Name = "CloseFullScreenMap"
    closeFullMap.Size = UDim2.fromOffset(42, 38)
    closeFullMap.Position = UDim2.new(1, -54, 0, 7)
    closeFullMap.BackgroundColor3 = Color3.fromRGB(190, 24, 48)
    closeFullMap.BorderSizePixel = 0
    closeFullMap.Text = "X"
    closeFullMap.TextColor3 = Color3.new(1, 1, 1)
    closeFullMap.Font = Enum.Font.GothamBlack
    closeFullMap.TextSize = 18
    closeFullMap.ZIndex = 230
    closeFullMap.Parent = PathMapFullscreenOverlay
    local closeCorner = Instance.new("UICorner")
    closeCorner.CornerRadius = UDim.new(0, 8)
    closeCorner.Parent = closeFullMap

    local fullMapRecenter = Instance.new("TextButton")
    fullMapRecenter.Name = "FullMapRecenter"
    fullMapRecenter.Size = UDim2.fromOffset(118, 34)
    fullMapRecenter.Position = UDim2.new(0, 12, 1, -44)
    fullMapRecenter.BackgroundColor3 = Color3.fromRGB(36, 48, 76)
    fullMapRecenter.BorderSizePixel = 0
    fullMapRecenter.Text = "RECENTER"
    fullMapRecenter.TextColor3 = Color3.new(1, 1, 1)
    fullMapRecenter.Font = Enum.Font.GothamBold
    fullMapRecenter.TextSize = 10
    fullMapRecenter.ZIndex = 230
    fullMapRecenter.Parent = PathMapFullscreenOverlay
    local recenterCorner = Instance.new("UICorner")
    recenterCorner.CornerRadius = UDim.new(0, 8)
    recenterCorner.Parent = fullMapRecenter

    local fullMapHint = Instance.new("TextLabel")
    fullMapHint.Size = UDim2.new(1, -150, 0, 30)
    fullMapHint.Position = UDim2.new(0, 140, 1, -42)
    fullMapHint.BackgroundTransparency = 1
    fullMapHint.Text = "DRAG TO MOVE • TAP TO PLACE PIN • RECENTER TO RESET"
    fullMapHint.TextColor3 = Color3.fromRGB(155, 170, 200)
    fullMapHint.Font = Enum.Font.GothamSemibold
    fullMapHint.TextSize = 9
    fullMapHint.TextXAlignment = Enum.TextXAlignment.Left
    fullMapHint.ZIndex = 230
    fullMapHint.Parent = PathMapFullscreenOverlay

    local function lockCurrentMapCenter()
        if not PathMapCanvas then return end
        local size = PathMapCanvas.AbsoluteSize
        local scale = pathMapPixelsPerStud(size.X, size.Y)
        if scale > 0 and RootPart and RootPart.Parent then
            local anchor = PathMapPanAnchor or RootPart.Position
            PathMapPanAnchor = anchor - Vector3.new(
                _WT.PathMapPanOffset.X / scale, 0,
                _WT.PathMapPanOffset.Y / scale
            )
            _WT.PathMapPanOffset = Vector2.zero
        end
    end

    local originalMapParent = page
    local function openFullscreenMap()
        if PathMapFullscreenOverlay.Visible then return end
        lockCurrentMapCenter()
        PathMapFullscreenOverlay.Visible = true
        PathMapCanvas.Parent = PathMapFullscreenOverlay
        PathMapCanvas.Position = UDim2.new(0, 12, 0, 52)
        PathMapCanvas.Size = UDim2.new(1, -24, 1, -108)
        PathMapCanvas.ZIndex = 210
        PathMapCanvas.Visible = true
        PathMapInputSurface.Size = UDim2.fromScale(1, 1)
        PathMapInputSurface.Position = UDim2.fromOffset(0, 0)
        refreshPathMap(true)
    end

    local function closeFullscreenMap()
        if not PathMapFullscreenOverlay.Visible then return end
        lockCurrentMapCenter()
        PathMapCanvas.Parent = originalMapParent
        PathMapCanvas.Position = UDim2.new(0, 0, 0, 0)
        PathMapCanvas.Size = UDim2.new(1, -5, 0, 188)
        PathMapCanvas.ZIndex = 1
        PathMapFullscreenOverlay.Visible = false
        refreshPathMap(true)
    end

    closeFullMap.MouseButton1Click:Connect(closeFullscreenMap)
    fullMapRecenter.MouseButton1Click:Connect(function()
        _WT.PathMapPanOffset = Vector2.zero
        PathMapPanAnchor = nil
        LivePathTimestamp = 0
        refreshPathMap(true)
        if PathMapPinStatus then PathMapPinStatus.Text = "MAP RECENTERED" end
    end)

    -- Capture map gestures separately from the surrounding ScrollingFrame.
    -- On touch devices, use UserInputService.TouchMoved instead of relying on
    -- InputChanged returning the exact same Touch InputObject instance.
    local pointer, pointerType, startPos, lastPos, dragged = nil,nil,nil,nil,false
    local pageScrollWasEnabled = true

    local function beginMapGesture(input)
        local t = input.UserInputType
        if t ~= Enum.UserInputType.MouseButton1 and t ~= Enum.UserInputType.Touch then return end
        if pointer then return end
        pointer, pointerType = input, t
        startPos, lastPos, dragged = input.Position, input.Position, false
        pageScrollWasEnabled = page.ScrollingEnabled
        if RootPart and RootPart.Parent and not PathMapPanAnchor then
            PathMapPanAnchor = RootPart.Position
        end
        page.ScrollingEnabled = false
    end

    local function moveMapGesture(pos, isTouch)
        if not pointer then return end
        if isTouch and pointerType ~= Enum.UserInputType.Touch then return end
        if not isTouch and pointerType ~= Enum.UserInputType.MouseButton1 then return end
        if (pos - startPos).Magnitude > 7 then dragged = true end
        if dragged then
            _WT.PathMapPanOffset += (pos - lastPos)
            lastPos = pos
            refreshPathMap(true)
        end
    end

    PathMapInputSurface.InputBegan:Connect(beginMapGesture)

    connect("PathMapMouseDragChanged", UserInputService.InputChanged, function(input)
        if pointerType == Enum.UserInputType.MouseButton1
            and input.UserInputType == Enum.UserInputType.MouseMovement then
            moveMapGesture(input.Position, false)
        end
    end)

    connect("PathMapTouchMoved", UserInputService.TouchMoved, function(input)
        if pointerType == Enum.UserInputType.Touch then
            moveMapGesture(input.Position, true)
        end
    end)

    connect("PathMapDragEnded", UserInputService.InputEnded, function(input)
        if not pointer then return end
        local ended = (pointerType == Enum.UserInputType.Touch
                and input.UserInputType == Enum.UserInputType.Touch)
            or (pointerType == Enum.UserInputType.MouseButton1
                and input.UserInputType == Enum.UserInputType.MouseButton1)
        if not ended then return end

        if not dragged and RootPart and RootPart.Parent then
            local size, origin = PathMapCanvas.AbsoluteSize, PathMapCanvas.AbsolutePosition
            local releasePosition = lastPos or input.Position
            local x = math.clamp(releasePosition.X - origin.X, 0, size.X)
            local y = math.clamp(releasePosition.Y - origin.Y, 0, size.Y)
            local scale = pathMapPixelsPerStud(size.X, size.Y)
            if scale > 0 then
                local anchor = PathMapPanAnchor or RootPart.Position
                local center = anchor - Vector3.new(
                    _WT.PathMapPanOffset.X / scale, 0,
                    _WT.PathMapPanOffset.Y / scale
                )
                local wx = center.X + (x - size.X * 0.5) / scale
                local wz = center.Z + (y - size.Y * 0.5) / scale
                TeleportPinPosition = Vector3.new(wx, center.Y, wz)
                if PathMapPinStatus then
                    PathMapPinStatus.Text = string.format("PIN SET • X %.1f Z %.1f", wx, wz)
                end
                refreshPathMap(true)
            end
        elseif not dragged and PathMapPinStatus then
            PathMapPinStatus.Text = "Wait for your character before placing a pin"
        end

        page.ScrollingEnabled = pageScrollWasEnabled
        pointer, pointerType, startPos, lastPos, dragged = nil,nil,nil,nil,false
    end)

    button(
        page,
        "Teleport to Map",
        "Teleport to the selected point on the map. Tap the map to choose a destination first.",
        function()
            if not TeleportPinPosition then
                notify("Teleport Pin", "Tap the map first to place a pin.", 3)
                return
            end

            if not Character or not Character.Parent
                or not Humanoid or Humanoid.Health <= 0
                or not RootPart or not RootPart.Parent then
                notify("Teleport Pin", "Your character is not ready.", 3)
                return
            end

            local destination = Vector3.new(
                TeleportPinPosition.X,
                RootPart.Position.Y,
                TeleportPinPosition.Z
            )

            local rayParams = RaycastParams.new()
            rayParams.FilterType = Enum.RaycastFilterType.Exclude
            rayParams.FilterDescendantsInstances = {Character}
            rayParams.IgnoreWater = true
            rayParams.RespectCanCollide = true

            local rayOrigin = Vector3.new(
                destination.X,
                RootPart.Position.Y + 6,
                destination.Z
            )
            local rayResult = nil
            local excluded = {Character}
            local searchParams = RaycastParams.new()
            searchParams.FilterType = Enum.RaycastFilterType.Exclude
            searchParams.IgnoreWater = true
            searchParams.RespectCanCollide = true

            -- Ignore roofs/platforms above the player's current level and
            -- continue downward until a usable floor below is found.
            for _ = 1, 12 do
                searchParams.FilterDescendantsInstances = excluded
                local candidate = workspace:Raycast(
                    rayOrigin,
                    Vector3.new(0, -500, 0),
                    searchParams
                )
                if not candidate then break end

                local validSurface = candidate.Instance == workspace.Terrain
                    or (
                        candidate.Instance:IsA("BasePart")
                        and candidate.Instance.CanCollide
                    )

                if validSurface and candidate.Position.Y <= RootPart.Position.Y + 2 then
                    rayResult = candidate
                    break
                end

                table.insert(excluded, candidate.Instance)
            end

            local hitGround = rayResult and rayResult.Instance
                and (
                    rayResult.Instance == workspace.Terrain
                    or (
                        rayResult.Instance:IsA("BasePart")
                        and rayResult.Instance.CanCollide
                    )
                )

            if not hitGround then
                notify(
                    "Teleport Pin",
                    "No safe floor was found at that pin. Choose another spot.",
                    4
                )
                return
            end

            destination = Vector3.new(
                destination.X,
                rayResult.Position.Y + Humanoid.HipHeight
                    + RootPart.Size.Y * 0.5 + 0.1,
                destination.Z
            )

            local oldRotation = RootPart.CFrame.Rotation
            local ok = pcall(function()
                Character:PivotTo(CFrame.new(destination) * oldRotation)
                RootPart.AssemblyLinearVelocity = Vector3.zero
                RootPart.AssemblyAngularVelocity = Vector3.zero
            end)

            if ok then
                notify(
                    "Teleport Pin",
                    "Move attempted. The server may reject or reverse this in the current game.",
                    4
                )
            else
                notify("Teleport Pin", "The game blocked the local move.", 3)
            end
        end
    )

    button(page,"Full Screen Map","Open a draggable full-screen map. Your pan position stays saved when you close it.",openFullscreenMap)
    button(page,"Zoom Map In","Increase map detail around the current pan position.",function()
        _WT.PathMapZoom=math.clamp((_WT.PathMapZoom or 1)+0.25,0.5,3); refreshPathMap(true)
        if PathMapPinStatus then PathMapPinStatus.Text="MAP ZOOM "..tostring(math.floor(_WT.PathMapZoom*100)).."%" end
    end)
    button(page,"Zoom Map Out","Show a wider area of the map.",function()
        _WT.PathMapZoom=math.clamp((_WT.PathMapZoom or 1)-0.25,0.5,3); refreshPathMap(true)
        if PathMapPinStatus then PathMapPinStatus.Text="MAP ZOOM "..tostring(math.floor(_WT.PathMapZoom*100)).."%" end
    end)
    button(page,"Save Current Map Pin","Save the selected pin in Saved Locations.",function()
        if not TeleportPinPosition then notify("Map Pin","Tap the map to place a pin first.",3); return end
        State.SavedLocations=type(State.SavedLocations)=="table" and State.SavedLocations or {}
        if #State.SavedLocations>=20 then notify("Map Pin","Saved location limit reached (20).",3); return end
        local p=TeleportPinPosition
        table.insert(State.SavedLocations,{Name="Map Pin "..tostring(#State.SavedLocations+1),X=p.X,Y=p.Y,Z=p.Z})
        pcall(savePersistentData); notify("Map Pin","Pin saved in Saved Locations.",3)
    end)

    toggle(
        page,
        "Show Live Path",
        "Draw the actual PathfindingService waypoints selected for the current coin.",
        "PathDiagram"
    )

    toggle(
        page,
        "Show Coins",
        "Show nearby detected coins as yellow markers.",
        "PathDiagramCoins"
    )

    toggle(
        page,
        "Show Murderer Zone",
        "Show the murderer position and the danger radius used by the farm.",
        "PathDiagramDanger"
    )

    toggle(
        page,
        "Show Obstacles",
        "Approximate nearby collidable map parts from a top-down view.",
        "PathDiagramObstacles"
    )

    toggle(
        page,
        "Show Players",
        "Show live nearby player positions on the top-down map.",
        "PathDiagramPlayers"
    )

    button(
        page,
        "Center Live Map",
        "Refresh the diagram around your current character position.",
        function()
            LivePathTimestamp = 0
            _WT.PathMapPanOffset = Vector2.zero
            PathMapPanAnchor = nil
            refreshPathMap(true)
        end
    )

    button(
        page,
        "Clear Route Preview",
        "Hide the currently remembered route until a new path is selected.",
        function()
            LivePathWaypoints = nil
            LivePathTarget = nil
            refreshPathMap(true)
        end
    )

    button(page,"Open Autofarm Controls","Use the dedicated Autofarm tab for farm tuning and controls.",function()
        for name,p in pairs(Pages) do p.Visible=name=="Autofarm" end
        State.CurrentTab="Autofarm"
        for name,b in pairs(TabButtons) do b.BackgroundColor3=name=="Autofarm" and Color3.fromRGB(198,13,39) or Color3.fromRGB(9,11,18) end
    end)
end

--//==============================================================
--// NATURAL DISASTER SURVIVAL SAFE MOVEMENT HELPERS
--//==============================================================
--[[ _WT.NaturalDisasterJumpConnection (forward decl removed) ]]
_WT.OriginalWorkspaceGravity = workspace.Gravity
_WT.NaturalDisasterSpinAngle = 0

function _WT.setupNaturalDisasterInfiniteJump()
    if _WT.NaturalDisasterJumpConnection then pcall(function() _WT.NaturalDisasterJumpConnection:Disconnect() end); _WT.NaturalDisasterJumpConnection=nil end
    if not State.NDSInfiniteJump then return end
    _WT.NaturalDisasterJumpConnection = UserInputService.JumpRequest:Connect(function()
        if State.NDSInfiniteJump and Humanoid and Humanoid.Parent and Humanoid.Health > 0 then
            pcall(function() Humanoid:ChangeState(Enum.HumanoidStateType.Jumping) end)
        end
    end)
end

_WT.setupNaturalDisasterInfiniteJump()

--//==============================================================
--// PRISON LIFE SAFE MOVEMENT HELPERS
--//==============================================================
_WT.PrisonLifeSpinAngle = 0
--[[ _WT.PrisonLifeJumpConnection (forward decl removed) ]]

function _WT.isCrouchingForPrisonLife()
    if not Character then return false end

    local names = {"Crouching", "Crouch", "IsCrouching", "Crouched"}
    for _, name in ipairs(names) do
        local child = Character:FindFirstChild(name, true)
        if child and child:IsA("BoolValue") and child.Value == true then
            return true
        end
    end

    for _, name in ipairs(names) do
        local ok, value = pcall(function()
            return Character:GetAttribute(name)
        end)
        if ok and value == true then
            return true
        end
    end

    return false
end

function _WT.setupPrisonLifeInfiniteJump()
    if _WT.PrisonLifeJumpConnection then
        pcall(function() _WT.PrisonLifeJumpConnection:Disconnect() end)
        _WT.PrisonLifeJumpConnection = nil
    end

    if not State.PLInfiniteJump then return end

    _WT.PrisonLifeJumpConnection = UserInputService.JumpRequest:Connect(function()
        if State.PLInfiniteJump and isAlive() then
            pcall(function()
                Humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
            end)
        end
    end)
end

_WT.setupPrisonLifeInfiniteJump()

--//==============================================================
--// MAIN RUNTIME LOOP
--//==============================================================
_WT.LastRole = "Unknown"
_WT.PreviousRole = "Unknown"
_WT.LastRoleUpdate = 0

-- Smooth local noclip: cache character parts once, catch newly added parts,
-- then apply collision changes on the physics step without rescanning descendants.
local NoclipCachedCharacter = nil
local NoclipCachedParts = {}
local NoclipDescendantConnection = nil

local function cacheNoclipPart(object)
    if not object or not object:IsA("BasePart") then return end
    if NoclipOriginalCollision[object] == nil then
        NoclipOriginalCollision[object] = getOriginalNoclipCollision(object)
    end
    NoclipCachedParts[#NoclipCachedParts + 1] = object
end

local function rebuildNoclipCache()
    if NoclipDescendantConnection then
        NoclipDescendantConnection:Disconnect()
        NoclipDescendantConnection = nil
    end
    table.clear(NoclipCachedParts)
    NoclipCachedCharacter = Character
    if not Character or not Character.Parent then return end
    for _, object in ipairs(Character:GetDescendants()) do
        if object:IsA("BasePart") then
            cacheNoclipPart(object)
        end
    end
    NoclipDescendantConnection = Character.DescendantAdded:Connect(cacheNoclipPart)
end

connect("SmoothLocalNoclipPhysics", RunService.Stepped, function()
    local enabled = State.Noclip or State.NDSNoclip
    if enabled and Character and Character.Parent then
        if NoclipCachedCharacter ~= Character then rebuildNoclipCache() end
        for i = #NoclipCachedParts, 1, -1 do
            local part = NoclipCachedParts[i]
            if not part or not part.Parent then
                table.remove(NoclipCachedParts, i)
            else
                if NoclipOriginalCollision[part] == nil then
                    NoclipOriginalCollision[part] = getOriginalNoclipCollision(part)
                end
                if part.CanCollide then part.CanCollide = false end
            end
        end
    elseif not State.Noclip and not State.NDSNoclip then
        if NoclipDescendantConnection then
            NoclipDescendantConnection:Disconnect()
            NoclipDescendantConnection = nil
        end
        NoclipCachedCharacter = nil
        table.clear(NoclipCachedParts)
        if next(NoclipOriginalCollision) ~= nil then
            for object, original in pairs(NoclipOriginalCollision) do
                if object and object.Parent then
                    pcall(function() object.CanCollide = original end)
                end
                NoclipOriginalCollision[object] = nil
            end
        end
    end
end)

-- Troll Local Noclip uses its own collision cache and physics pass.
local function applyTrollNoclipPart(object)
    if not State.TrollNoclip or not object or not object:IsA("BasePart") then
        return
    end
    if TrollNoclipOriginalCollision[object] == nil then
        TrollNoclipOriginalCollision[object] = getOriginalNoclipCollision(object)
    end
    pcall(function() object.CanCollide = false end)
end

local function applyTrollNoclipCharacter()
    if not State.TrollNoclip or not Character or not Character.Parent then
        return
    end
    for _, object in ipairs(Character:GetDescendants()) do
        applyTrollNoclipPart(object)
    end
end

connect("TrollNoclipPhysics", RunService.Stepped, function()
    if State.TrollNoclip then
        applyTrollNoclipCharacter()
    end
end)

connect("MainRuntime", RunService.Heartbeat, function()
    if Destroyed then
        return
    end

    if os.clock() - _WT.LastRoleUpdate > 0.5 then
        _WT.PreviousRole = _WT.LastRole
        _WT.LastRole = getRole()

        if _WT.LastRole == "Innocent" and (_WT.PreviousRole ~= "Innocent" or not RoundStarted) then
            _WT.beginRoundCounter()
        end

        if game.PlaceId == 142823291
            and (_WT.PreviousRole == "Sheriff" or _WT.PreviousRole == "Murderer")
            and _WT.LastRole == "Innocent" then
            schedulePathMapRoundReset("role tools removed")
        end

        if _WT.LastRole == "Sheriff" then
            _WT.KnownSheriffUserId = LocalPlayer.UserId
        end
        _WT.LastRoleUpdate = os.clock()

        if RoleLabel then
            RoleLabel.Text = "ROLE • " .. _WT.LastRole
        end

        if StatusLabel and not LobbyTeleportStarted then
            StatusLabel.Text =
                "READY • "
                .. _WT.LastRole
                .. (PREMIUM and " • PREMIUM" or "")
        end
    end

    if State.HunterEnabled and State.SuspiciousMovement then
        local now = os.clock()

        for _, player in ipairs(Players:GetPlayers()) do
            if player ~= LocalPlayer then
                local root = getAliveRoot(player)
                local character = player.Character
                local humanoid = character and character:FindFirstChildOfClass("Humanoid")

                if root and humanoid and not humanoid.Sit
                    and not humanoid.SeatPart and not root.Anchored then

                    -- Use horizontal speed only. Vertical falls, jumps and
                    -- brief replication impulses are not reliable evidence.
                    local velocity = root.AssemblyLinearVelocity
                    local horizontalSpeed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
                    local sample = MovementSamples[player.UserId]

                    if horizontalSpeed > 120 then
                        if not sample then
                            sample = {
                                Count = 0,
                                FirstHigh = now,
                                LastSample = 0,
                                LastFlag = 0
                            }
                            MovementSamples[player.UserId] = sample
                        end

                        -- Sample at a fixed interval rather than counting
                        -- every Heartbeat frame as independent evidence.
                        if now - sample.LastSample >= 0.35 then
                            if sample.Count == 0 then
                                sample.FirstHigh = now
                            end
                            sample.Count += 1
                            sample.LastSample = now
                        end

                        if sample.Count >= 3
                            and now - sample.FirstHigh >= 0.7
                            and now - (sample.LastFlag or 0) >= 20 then
                            flagPlayer(
                                player,
                                "sustained extreme horizontal speed",
                                "movement",
                                0.9
                            )
                            sample.LastFlag = now
                        end
                    else
                        MovementSamples[player.UserId] = nil
                    end
                else
                    -- Seated, vehicle-bound, dead or anchored characters
                    -- are excluded from movement-based suspicion.
                    MovementSamples[player.UserId] = nil
                end
            end
        end
    else
        -- Requiring a fresh sustained sample after re-enabling avoids
        -- carrying old movement evidence across disabled periods.
        table.clear(MovementSamples)
    end

    if State.AntiFling and RootPart then
        local velocity = RootPart.AssemblyLinearVelocity

        if velocity.Magnitude > 175 then
            RootPart.AssemblyLinearVelocity = Vector3.zero
            RootPart.AssemblyAngularVelocity = Vector3.zero
        end
    end

    -- Local movement experiments: these affect only the local avatar.
    if isAlive() and not RootPart.Anchored and not Humanoid.Sit then
        local now = os.clock()

        if State.RapidBounce then
            local delayAfterLanding = math.clamp(tonumber(State.BounceRate) or 1, 1, 5)
            local floorIsAir = Humanoid.FloorMaterial == Enum.Material.Air

            -- Do not pulse velocity while airborne. Launch once, let gravity
            -- complete the full arc, detect landing, then wait before relaunching.
            if floorIsAir then
                _WT.BounceAirborne = true
            elseif _WT.BounceAirborne then
                _WT.BounceAirborne = false
                _WT.NextBounceAt = now + delayAfterLanding
            end

            if not floorIsAir and not _WT.BounceAirborne
                and now >= (_WT.NextBounceAt or 0) then
                local velocity = RootPart.AssemblyLinearVelocity
                local launchSpeed = math.clamp(tonumber(State.BouncePower) or 145, 90, 165)
                pcall(function() Humanoid:ChangeState(Enum.HumanoidStateType.Jumping) end)
                RootPart.AssemblyLinearVelocity = Vector3.new(
                    velocity.X,
                    launchSpeed,
                    velocity.Z
                )
                _WT.BounceAirborne = true
            end
        else
            _WT.NextBounceAt = nil
            _WT.BounceAirborne = false
        end

        if State.Roll then
            if _WT.RollOriginalAutoRotate == nil then
                _WT.RollOriginalAutoRotate = Humanoid.AutoRotate
            end
            -- Disable the humanoid's upright auto-rotation while applying
            -- rotation around the movement axis; restore it when toggled off.
            Humanoid.AutoRotate = false
            local moveDirection = Humanoid.MoveDirection
            if moveDirection.Magnitude > 0.05 then
                local axis = Vector3.new(-moveDirection.Z, 0, moveDirection.X)
                if axis.Magnitude > 0.001 then
                    local speed = math.clamp(tonumber(State.RollSpeed) or 4, 2, 8)
                    -- Keep the roll rate deliberately low: the outer avatar layer
                    -- is welded to the character, so it follows the same controlled
                    -- rotation without the high-speed physics wobble.
                    RootPart.AssemblyAngularVelocity = axis.Unit * speed
                    _WT.RollAngularActive = true
                end
            else
                RootPart.AssemblyAngularVelocity = Vector3.zero
                _WT.RollAngularActive = false
            end
        else
            if _WT.RollAngularActive then
                RootPart.AssemblyAngularVelocity = Vector3.zero
                _WT.RollAngularActive = false
            end
            if _WT.RollOriginalAutoRotate ~= nil then
                Humanoid.AutoRotate = _WT.RollOriginalAutoRotate
                _WT.RollOriginalAutoRotate = nil
            end
        end
    else
        _WT.NextBounceAt = nil
        _WT.BounceAirborne = false
        if _WT.RollAngularActive and RootPart then
            pcall(function() RootPart.AssemblyAngularVelocity = Vector3.zero end)
            _WT.RollAngularActive = false
        end
        if Humanoid and _WT.RollOriginalAutoRotate ~= nil then
            pcall(function() Humanoid.AutoRotate = _WT.RollOriginalAutoRotate end)
            _WT.RollOriginalAutoRotate = nil
        end
    end

    -- Prison Life safe movement tools. These only modify the local character's
    -- ordinary movement properties and do not touch combat remotes or bypasses.
    if isAlive() then
        if State.PLWalkSpeed then
            Humanoid.WalkSpeed = math.clamp(tonumber(State.PLWalkSpeedValue) or 28, 1, 200)
        elseif not State.PLCrouchSpeed then
            -- Only restore the default if our Prison Life movement toggles were
            -- previously responsible for the speed. The normal script remains
            -- free to change WalkSpeed when the feature is disabled.
            if Humanoid.WalkSpeed > 50 then
                Humanoid.WalkSpeed = 16
            end
        end

        if State.PLCrouchSpeed and _WT.isCrouchingForPrisonLife() then
            Humanoid.WalkSpeed = 24
        elseif State.PLWalkSpeed then
            Humanoid.WalkSpeed = math.clamp(tonumber(State.PLWalkSpeedValue) or 28, 1, 200)
        end

        if State.PLSpin and RootPart then
            _WT.PrisonLifeSpinAngle += math.rad(math.clamp(tonumber(State.PLSpinSpeed) or 720, 1, 16000)) * (1/60)
            RootPart.CFrame = CFrame.new(RootPart.Position) * CFrame.Angles(0, _WT.PrisonLifeSpinAngle, 0)
        end

        if State.NDSSpin and RootPart then
            _WT.NaturalDisasterSpinAngle += math.rad(math.clamp(tonumber(State.NDSSpinSpeed) or 45, 1, 200)) * (1/60)
            RootPart.CFrame = CFrame.new(RootPart.Position) * CFrame.Angles(0, _WT.NaturalDisasterSpinAngle, 0)
        end

        if State.NDSWalkSpeed then
            Humanoid.WalkSpeed = math.clamp(tonumber(State.NDSWalkSpeedValue) or 32, 1, 200)
        end

        if State.NDSLowGravity then
            workspace.Gravity = math.clamp(_WT.OriginalWorkspaceGravity * 0.45, 20, _WT.OriginalWorkspaceGravity)
        elseif workspace.Gravity ~= _WT.OriginalWorkspaceGravity and not State.NDSLowGravity then
            workspace.Gravity = _WT.OriginalWorkspaceGravity
        end

    end

    local modernFlyEnabled = State.PremiumFly or State.BasicFly
    if modernFlyEnabled and isAlive() then
        -- Touch thumbstick controls horizontal travel; on-screen arrows control height.
        if FlyVelocity then pcall(function() FlyVelocity:Destroy() end); FlyVelocity = nil end
        if PrisonLifeFlyVelocity then pcall(function() PrisonLifeFlyVelocity:Destroy() end); PrisonLifeFlyVelocity = nil end
        if TouchEnabled and (not FlightControlGui or not FlightControlGui.Parent) then
            local controls = Instance.new("ScreenGui")
            controls.Name = "WindTurfFlightControls"
            controls.IgnoreGuiInset = true
            controls.ResetOnSpawn = false
            controls.DisplayOrder = 1800
            controls.Parent = getGuiParent()
            FlightControlGui = controls
            local function makeFlightButton(name,symbol,yOffset)
                local control = Instance.new("TextButton")
                control.Name = name
                control.Size = UDim2.fromOffset(58,48)
                control.Position = UDim2.new(1,-76,0.58,yOffset)
                control.BackgroundColor3 = Color3.fromRGB(24,9,16)
                control.BackgroundTransparency = 0.12
                control.BorderSizePixel = 0
                control.Text = symbol
                control.TextColor3 = Color3.new(1,1,1)
                control.TextSize = 25
                control.Font = Enum.Font.GothamBold
                control.ZIndex = 20
                control.Parent = controls
                local corner = Instance.new("UICorner")
                corner.CornerRadius = UDim.new(0,10)
                corner.Parent = control
                local stroke = Instance.new("UIStroke")
                stroke.Color = Color3.fromRGB(245,35,65)
                stroke.Thickness = 1.5
                stroke.Parent = control
                return control
            end
            local upButton = makeFlightButton("Ascend","▲",-54)
            local downButton = makeFlightButton("Descend","▼",2)
            upButton.MouseButton1Down:Connect(function() FlightAscendHeld = true end)
            upButton.MouseButton1Up:Connect(function() FlightAscendHeld = false end)
            downButton.MouseButton1Down:Connect(function() FlightDescendHeld = true end)
            downButton.MouseButton1Up:Connect(function() FlightDescendHeld = false end)
        end
        local camera = workspace.CurrentCamera
        if camera and RootPart and Humanoid then
            if not ModernFlyVelocity or ModernFlyVelocity.Parent ~= RootPart then
                if ModernFlyVelocity then pcall(function() ModernFlyVelocity:Destroy() end) end
                ModernFlyVelocity = Instance.new("BodyVelocity")
                ModernFlyVelocity.Name = "WindTurfModernFlyVelocity"
                ModernFlyVelocity.MaxForce = Vector3.new(1e6,1e6,1e6)
                ModernFlyVelocity.P = 14000
                ModernFlyVelocity.Velocity = Vector3.zero
                ModernFlyVelocity.Parent = RootPart
            end
            if not ModernFlyGyro or ModernFlyGyro.Parent ~= RootPart then
                if ModernFlyGyro then pcall(function() ModernFlyGyro:Destroy() end) end
                ModernFlyGyro = Instance.new("BodyGyro")
                ModernFlyGyro.Name = "WindTurfModernFlyGyro"
                ModernFlyGyro.MaxTorque = Vector3.new(1e6,1e6,1e6)
                ModernFlyGyro.P = 9000
                ModernFlyGyro.D = 500
                ModernFlyGyro.Parent = RootPart
            end
            local move = Humanoid.MoveDirection
            local horizontal = Vector3.new(move.X,0,move.Z)
            if horizontal.Magnitude > 1 then horizontal = horizontal.Unit end
            local vertical = 0
            if (KeyboardEnabled and UserInputService:IsKeyDown(Enum.KeyCode.Space)) or Humanoid.Jump or FlightAscendHeld then vertical += 1 end
            if (KeyboardEnabled and UserInputService:IsKeyDown(Enum.KeyCode.LeftControl)) or FlightDescendHeld then vertical -= 1 end
            local speed = State.PremiumFly and 78 or 46
            ModernFlyVelocity.Velocity = horizontal * speed + Vector3.new(0,vertical * speed,0)
            local look = camera.CFrame.LookVector
            local flatLook = Vector3.new(look.X,0,look.Z)
            if flatLook.Magnitude > 0.001 then ModernFlyGyro.CFrame = CFrame.lookAt(RootPart.Position,RootPart.Position + flatLook.Unit) end
            pcall(function() Humanoid:ChangeState(Enum.HumanoidStateType.Freefall) end)
        end
    else
        if ModernFlyVelocity then pcall(function() ModernFlyVelocity:Destroy() end); ModernFlyVelocity = nil end
        if ModernFlyGyro then pcall(function() ModernFlyGyro:Destroy() end); ModernFlyGyro = nil end
        if FlightControlGui then pcall(function() FlightControlGui:Destroy() end); FlightControlGui = nil end
        FlightAscendHeld,FlightDescendHeld = false,false
        if State.PLFly and not State.Fly and isAlive() then
            local camera = workspace.CurrentCamera
            if camera and RootPart and Humanoid then
                if not PrisonLifeFlyVelocity or PrisonLifeFlyVelocity.Parent ~= RootPart then
                    if PrisonLifeFlyVelocity then pcall(function() PrisonLifeFlyVelocity:Destroy() end) end
                    PrisonLifeFlyVelocity = Instance.new("BodyVelocity")
                    PrisonLifeFlyVelocity.Name = "WindTurfPrisonLifeFlyVelocity"
                    PrisonLifeFlyVelocity.MaxForce = Vector3.new(1e6,1e6,1e6)
                    PrisonLifeFlyVelocity.P = 12000
                    PrisonLifeFlyVelocity.Velocity = Vector3.zero
                    PrisonLifeFlyVelocity.Parent = RootPart
                end
                local direction = Humanoid.MoveDirection
                local vertical = 0
                if KeyboardEnabled then
                    if UserInputService:IsKeyDown(Enum.KeyCode.Space) then vertical += 1 end
                    if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then vertical -= 1 end
                end
                direction += Vector3.new(0,vertical,0)
                PrisonLifeFlyVelocity.Velocity = direction.Magnitude > 0 and direction.Unit * 45 or Vector3.zero
            end
        elseif PrisonLifeFlyVelocity then pcall(function() PrisonLifeFlyVelocity:Destroy() end); PrisonLifeFlyVelocity = nil end
        if State.Fly and isAlive() then
            if PrisonLifeFlyVelocity then pcall(function() PrisonLifeFlyVelocity:Destroy() end); PrisonLifeFlyVelocity = nil end
            local camera = workspace.CurrentCamera
            if camera and RootPart and Humanoid then
                if not FlyVelocity or FlyVelocity.Parent ~= RootPart then
                    if FlyVelocity then pcall(function() FlyVelocity:Destroy() end) end
                    FlyVelocity = Instance.new("BodyVelocity")
                    FlyVelocity.Name = "WindTurfBrokenFlyVelocity"
                    FlyVelocity.MaxForce = Vector3.new(1e6,1e6,1e6)
                    FlyVelocity.P = 18000
                    FlyVelocity.Velocity = Vector3.zero
                    FlyVelocity.Parent = RootPart
                end
                local direction = Vector3.zero
                if KeyboardEnabled then
                    if UserInputService:IsKeyDown(Enum.KeyCode.W) then direction += camera.CFrame.LookVector end
                    if UserInputService:IsKeyDown(Enum.KeyCode.S) then direction -= camera.CFrame.LookVector end
                    if UserInputService:IsKeyDown(Enum.KeyCode.A) then direction -= camera.CFrame.RightVector end
                    if UserInputService:IsKeyDown(Enum.KeyCode.D) then direction += camera.CFrame.RightVector end
                    if UserInputService:IsKeyDown(Enum.KeyCode.Space) then direction += Vector3.new(0,1,0) end
                    if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then direction -= Vector3.new(0,1,0) end
                end
                if Humanoid.MoveDirection.Magnitude > 0 then direction += Humanoid.MoveDirection end
                FlyVelocity.Velocity = direction.Magnitude > 0 and direction.Unit * 65 or Vector3.zero
            end
        elseif FlyVelocity then pcall(function() FlyVelocity:Destroy() end); FlyVelocity = nil end
    end
    if not isAlive() then
        for _, mover in ipairs({ModernFlyVelocity,ModernFlyGyro,FlyVelocity,PrisonLifeFlyVelocity}) do
            if mover then pcall(function() mover:Destroy() end) end
        end
        ModernFlyVelocity,ModernFlyGyro,FlyVelocity,PrisonLifeFlyVelocity = nil,nil,nil,nil
        if FlightControlGui then pcall(function() FlightControlGui:Destroy() end); FlightControlGui = nil end
        FlightAscendHeld,FlightDescendHeld = false,false
    end

    if PREMIUM and State.SheriffAutoShoot and _WT.LastRole == "Sheriff" then
        sheriffAutoShoot()
    end

    if PREMIUM and State.MurdererKillAll and _WT.LastRole == "Murderer" then
        murdererKillAll()
    end

    if PathMapCanvas and State.PathDiagram then
        refreshPathMap(false)
    end

    if State.AutoFarm and not _WT.FarmBusy
        and os.clock() - (_WT.LastAutoFarmAttempt or 0) >= 0.8
        and isAlive() and _WT.LastRole == "Innocent" then

        _WT.LastAutoFarmAttempt = os.clock()
        _WT.FarmBusy = true

        task.spawn(function()
            local ok = pcall(function()
                if os.clock() - (_WT.LastCoinScan or 0) >= 1.0 then
                    scanCoins()
                end

                if State.AutoFarm and isAlive() and _WT.LastRole == "Innocent" then
                    local target, path = _WT.findBestPathCoin()
                    if target and State.AutoFarm then
                        _WT.farmOneCoin(target, path)
                    end
                end
            end)

            if not ok and FarmDebugPhase then
                FarmDebugPhase.Text = "Status: FARM PAUSED AFTER ERROR"
            end

            _WT.FarmBusy = false
        end)
    end

end)

--//==============================================================
--// ESP
--//==============================================================
local Highlights = {}

function _WT.destroyHighlight(player)
    local highlight = Highlights[player]

    if highlight then
        pcall(function()
            highlight:Destroy()
        end)
    end

    Highlights[player] = nil
end

_WT.ESP_COLORS = {
    Innocent = Color3.fromRGB(65, 235, 105),
    Murderer = Color3.fromRGB(255, 70, 70),
    Sheriff = Color3.fromRGB(65, 145, 255),
    Hero = Color3.fromRGB(255, 215, 55),
    Unknown = Color3.fromRGB(170, 180, 195),
}

local function updateESP()
    if not State.ESP then
        for player in pairs(Highlights) do _WT.destroyHighlight(player) end
        return
    end

    -- Reconcile the sheriff/hero identity before coloring anything. If the
    -- old sheriff no longer has the gun, the next current gun holder becomes
    -- the sheriff; this lets the Hero color update after the sheriff dies.
    local currentSheriffStillHasGun = false
    if _WT.KnownSheriffUserId then
        local known = Players:GetPlayerByUserId(_WT.KnownSheriffUserId)
        currentSheriffStillHasGun = known and findToolByNames({"gun", "sheriff", "revolver"}, known) ~= nil
    end

    if not currentSheriffStillHasGun then
        _WT.KnownSheriffUserId = nil
        for _, player in ipairs(Players:GetPlayers()) do
            if player ~= LocalPlayer and player.Character
                and findToolByNames({"gun", "sheriff", "revolver"}, player) then
                _WT.KnownSheriffUserId = player.UserId
                break
            end
        end
    end

    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer and player.Character then
            local highlight = Highlights[player]
            if not highlight or highlight.Parent ~= player.Character then
                _WT.destroyHighlight(player)
                highlight = Instance.new("Highlight")
                highlight.Name = "WindTurfESP"
                highlight.FillTransparency = 0.72
                highlight.OutlineTransparency = 0.03
                highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                highlight.Parent = player.Character
                Highlights[player] = highlight
            end
            local color = _WT.ESP_COLORS[getPlayerRole(player)] or _WT.ESP_COLORS.Unknown
            highlight.FillColor = color
            highlight.OutlineColor = color
        end
    end
end

connect("ESPUpdate", RunService.Heartbeat, function()
    updateESP()
end)

--//==============================================================
--// HUD STATS
--//==============================================================
StatsLabel = Instance.new("TextLabel")
StatsLabel.Name = "Stats"
StatsLabel.Size = UDim2.fromOffset(170, 20)
StatsLabel.Position = UDim2.new(1, -180, 1, -23)
StatsLabel.BackgroundTransparency = 1
StatsLabel.Text = ""
StatsLabel.TextColor3 = Color3.fromRGB(145, 175, 220)
StatsLabel.Font = Enum.Font.Code
StatsLabel.TextSize = 9
StatsLabel.TextXAlignment = Enum.TextXAlignment.Right
StatsLabel.Parent = Main

RoleLabel = Instance.new("TextLabel")
RoleLabel.Name = "Role"
RoleLabel.Size = UDim2.fromOffset(150, 20)
RoleLabel.Position = UDim2.new(0, 113, 1, -23)
RoleLabel.BackgroundTransparency = 1
RoleLabel.Text = "ROLE • Innocent"
RoleLabel.TextColor3 = Color3.fromRGB(150, 170, 205)
RoleLabel.Font = Enum.Font.Code
RoleLabel.TextSize = 9
RoleLabel.TextXAlignment = Enum.TextXAlignment.Left
RoleLabel.Parent = Main

_WT.Frames = 0
_WT.FPSClock = os.clock()

connect("StatsUpdate", RunService.RenderStepped, function()
    _WT.Frames += 1

    local now = os.clock()

    if now - _WT.FPSClock >= 0.5 then
        local fps = math.floor(
            _WT.Frames / math.max(now - _WT.FPSClock, 0.001)
        )

        _WT.Frames = 0
        _WT.FPSClock = now

        local pingText = ""

        if State.Ping then
            local ping = nil

            pcall(function()
                local network =
                    StatsService:FindFirstChild("Network")

                if network then
                    local serverStats =
                        network:FindFirstChild("ServerStatsItem")

                    if serverStats then
                        local dataPing =
                            serverStats:FindFirstChild("Data Ping")

                        if dataPing then
                            ping = dataPing:GetValue()
                        end
                    end
                end
            end)

            if ping then
                pingText = " • " .. tostring(math.floor(ping)) .. "ms"
            end
        end

        if State.FPS then
            StatsLabel.Text =
                "FPS " .. tostring(fps) .. pingText
        else
            StatsLabel.Text = State.Ping and pingText or ""
        end
    end
end)

--//==============================================================
--// INITIAL FADE-IN
--//==============================================================
Main.BackgroundTransparency = 1

tween(
    Main,
    0.35,
    {
        BackgroundTransparency = 0.06
    }
)

notify(
    "WindTurf",
    PREMIUM
        and "Rebuilt UI loaded • Premium verified."
        or "Rebuilt UI loaded • Supported Games build.",
    4
)

print(
    "[WindTurf] "
        .. CONFIG.ScriptName
        .. " "
        .. CONFIG.Version
        .. " loaded."
)


--//==============================================================
--// PERIODIC PROFILE SAVE
--//==============================================================
task.spawn(function()
    while not Destroyed do
        task.wait(30)
        if not Destroyed then
            pcall(savePersistentData)
        end
    end
end)

-- Startup completion marker: deliberately last to prevent stale locks on errors.
pcall(function() MainGui:SetAttribute("WindTurfStartupComplete", true) end)
ENV.WindTurfMM2_CoinESP_RebuiltLoaded = true
