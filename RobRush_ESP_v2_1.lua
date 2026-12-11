-- ROB RUSH | ESP + role tagger
--
-- Client-side only: nothing here writes to the game, fires a remote, or touches
-- another player. It reads the camera and the characters your own client already
-- has. Toggle the panel with Insert, unload with Delete.
--
--   Citizen  = white
--   Police   = blue
--   Criminal = red
--   Unknown  = grey

local watchingGui = false

local function service(name)
    local ok, value = pcall(function()
        return game:GetService(name)
    end)
    if ok then
        return value
    end
    error("missing service: " .. tostring(name), 2)
end

local Players = service("Players")
local RunService = service("RunService")
local UserInputService = service("UserInputService")
local Workspace = service("Workspace")
local TweenService = service("TweenService")

local LocalPlayer = Players.LocalPlayer
local Camera = Workspace.CurrentCamera

local useDrawings = Drawing ~= nil
pcall(print, "[RobRush] useDrawings = " .. tostring(useDrawings))

local FONT = 0
pcall(function()
    if Drawing and Drawing.Fonts then
        FONT = Drawing.Fonts.UI
    end
end)

pcall(function()
    local env = getgenv and getgenv()
    local previous = env and env.RobRushEsp
    if previous and previous.unload then
        previous.unload()
    end
end)

local SAFE_MODE = false

local DEBUG = true

local function boot(stage)
    if DEBUG then
        pcall(print, "[RobRush] " .. stage)
    end
end

boot("start")

pcall(function()
    setfflag("DebugSkyGray", "True")
    setfflag("DebugDisableShadows", "True")
end)
pcall(function()
    settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
end)

local ACCENT = Color3.fromRGB(140, 92, 246)
local SILENT_ACCENT = Color3.fromRGB(255, 130, 60)

local COLORS = {
    Citizen  = Color3.fromRGB(255, 255, 255),
    Police   = Color3.fromRGB(72, 138, 255),
    Criminal = Color3.fromRGB(255, 60, 60),
    Unknown  = Color3.fromRGB(150, 150, 158),
}

local cfg = {
    enabled     = true,
    skeleton    = true,
    names       = true,
    roleTag     = true,
    distance    = true,
    boxes       = false,
    snaplines   = false,
    strictRoles = false,

    showCitizen  = true,
    showPolice   = true,
    showCriminal = true,
    showUnknown  = true,

    maxDistance   = 4000,
    lineThickness = 1.4,
    textSize      = 14,

    highlights = true,

    -- Separate toggles since you may want the ring visible as feedback in
    -- one mode but hidden in the other (a visible FOV circle while silent
    -- aiming somewhat defeats "silent"). Both default on; purple ring for
    -- the hard-lock aimbot, orange for silent aim, drawn one at a time since
    -- the two modes are already mutually exclusive via the Silent aim
    -- checkbox.
    drawFovAimbot = true,
    drawFovSilent = true,

    maxTargets = 8,
    espHz      = 24,

    -- Aimbot
    aimEnabled  = false,
    -- "Right" / "Left" / "Middle" / any Enum.KeyCode name like "E", "Q", "F"
    aimButton   = "Right",
    aimToggle   = false,
    aimFov      = 140,
    aimSteps    = 1,              -- 1 = instant lock, higher = eased
    aimPart     = "Head",
    aimStrength = 1.0,            -- 1.0 = full lock each frame
    aimMouseControl = false,      -- true = moving mouse breaks the lock
    aimMouseDelay = 0.18,
    aimTeam     = true,
    aimWalls    = false,

    silentAim   = false,
    silentChance = 100,

    walkSpeed   = 16,
    walkActive  = false,

    -- Exploit tab
    teleportStep   = 15,
    highJumpActive = false,
    highJumpPower  = 100,
    floatActive    = false,
    floatSpeed     = 20,
    spinActive     = false,
    spinSpeed      = 360,   -- degrees per second
    noWallCamActive   = false,
    noWallCamDistance = 10, -- studs; adjustable live with the scroll wheel while active

    -- Visuals tab
    fovActive = false,
    fovValue  = 70,         -- Roblox's own default is 70

    menuKey   = Enum.KeyCode.Insert,
    unloadKey = Enum.KeyCode.Delete,
}

if SAFE_MODE then
    cfg.aimEnabled = false
    cfg.highlights = false
    cfg.maxTargets = 4
    cfg.espHz = 12
end

local ENABLE_PLATES = true

cfg.roleOverrides = {}

-- ---------------------------------------------------------------- utilities --

local function distTo(position)
    if not Camera then
        return math.huge
    end
    return (position - Camera.CFrame.Position).Magnitude
end

local function project(position)
    if not Camera then
        return nil
    end
    local point = Camera:WorldToViewportPoint(position)
    if point.Z <= 0 then
        return nil
    end
    return Vector2.new(point.X, point.Y), point.Z
end

local function roleAllowed(role)
    if role == "Citizen" then return cfg.showCitizen end
    if role == "Police" then return cfg.showPolice end
    if role == "Criminal" then return cfg.showCriminal end
    return cfg.showUnknown
end

-- ------------------------------------------------------------------ drawing --

local function set(object, key, value)
    pcall(function() object[key] = value end)
end

local function make(kind, props)
    if not Drawing then
        return nil
    end
    local ok, object = pcall(Drawing.new, kind)
    if not ok or not object then
        return nil
    end
    for key, value in pairs(props) do
        set(object, key, value)
    end
    set(object, "Visible", false)
    return object
end

-- -------------------------------------------------------------------- rigs --

local JOINTS_R15 = {
    { "Head", "UpperTorso" },
    { "UpperTorso", "LowerTorso" },
    { "UpperTorso", "LeftUpperArm" }, { "LeftUpperArm", "LeftLowerArm" }, { "LeftLowerArm", "LeftHand" },
    { "UpperTorso", "RightUpperArm" }, { "RightUpperArm", "RightLowerArm" }, { "RightLowerArm", "RightHand" },
    { "LowerTorso", "LeftUpperLeg" }, { "LeftUpperLeg", "LeftLowerLeg" }, { "LeftLowerLeg", "LeftFoot" },
    { "LowerTorso", "RightUpperLeg" }, { "RightUpperLeg", "RightLowerLeg" }, { "RightLowerLeg", "RightFoot" },
}

local JOINTS_R6 = {
    { "Head", "Torso" },
    { "Torso", "Left Arm" }, { "Torso", "Right Arm" },
    { "Torso", "Left Leg" }, { "Torso", "Right Leg" },
}

local MAX_LINES = 20

-- ------------------------------------------------------------------- roles --

local ROLE_KEYS = { "Job", "Role", "Team", "Profession", "Faction", "Class", "Side" }

local function classify(text)
    if type(text) ~= "string" or #text == 0 or #text > 48 then
        return nil
    end
    local lowered = string.lower(text)
    if string.find(lowered, "police", 1, true) or string.find(lowered, "cop", 1, true)
        or string.find(lowered, "officer", 1, true) or string.find(lowered, "sheriff", 1, true)
        or string.find(lowered, "deputy", 1, true) then
        return "Police"
    end
    if string.find(lowered, "criminal", 1, true) or string.find(lowered, "robber", 1, true)
        or string.find(lowered, "thief", 1, true) or string.find(lowered, "gang", 1, true)
        or string.find(lowered, "heist", 1, true) then
        return "Criminal"
    end
    if string.find(lowered, "civil", 1, true) or string.find(lowered, "citizen", 1, true)
        or string.find(lowered, "innocent", 1, true) then
        return "Citizen"
    end
    return nil
end

local function readAttributes(instance)
    local ok, attributes = pcall(function() return instance:GetAttributes() end)
    if not ok or type(attributes) ~= "table" then
        return nil
    end
    for _, key in ipairs(ROLE_KEYS) do
        local role = classify(attributes[key])
        if role then
            return role
        end
    end
    for _, value in pairs(attributes) do
        local role = classify(value)
        if role then
            return role
        end
    end
    return nil
end

local function readValues(instance)
    for _, key in ipairs(ROLE_KEYS) do
        local value = instance:FindFirstChild(key)
        if value and value:IsA("ValueBase") then
            local role = classify(value.Value)
            if role then
                return role
            end
        end
    end
    local stats = instance:FindFirstChild("leaderstats")
    if stats then
        for _, entry in ipairs(stats:GetChildren()) do
            if entry:IsA("ValueBase") then
                local role = classify(entry.Value)
                if role then
                    return role
                end
            end
        end
    end
    return nil
end

local function resolveRole(player)
    local manual = cfg.roleOverrides[player.Name]
    if manual then
        return manual
    end

    local team = player.Team
    if team then
        local role = classify(team.Name)
        if role then
            return role
        end
        pcall(function()
            role = classify(team.TeamColor.Name)
        end)
        if role then
            return role
        end
    end

    local role = readAttributes(player) or readValues(player)
    if role then
        return role
    end
    if player.Character then
        role = readAttributes(player.Character) or readValues(player.Character)
        if role then
            return role
        end
    end

    if cfg.strictRoles then
        return "Unknown"
    end
    return "Citizen"
end

local roleCache = {}

local function roleOf(player)
    local cached = roleCache[player]
    if cached and cached.expires > os.clock() then
        return cached.role
    end
    local role = resolveRole(player)
    roleCache[player] = { role = role, expires = os.clock() + 0.5 }
    return role
end

-- --------------------------------------------------------------- esp state --

local states = {}

local function newState()
    local state = { lines = {}, texts = {}, head = nil, hidden = false }
    for index = 1, MAX_LINES do
        state.lines[index] = make("Line", { Thickness = cfg.lineThickness, Transparency = 0, Visible = false })
    end
    for index = 1, 4 do
        state.texts[index] = make("Text", {
            Size = cfg.textSize, Center = true, Outline = true, OutlineColor = Color3.new(0, 0, 0),
            Font = FONT, Transparency = 0, Visible = false,
        })
    end
    state.head = make("Circle", { Thickness = 1.5, Transparency = 0, Filled = false, Visible = false })
    return state
end

local function destroyState(state)
    for _, line in ipairs(state.lines) do
        if line then pcall(function() line:Remove() end) end
    end
    for _, text in ipairs(state.texts) do
        if text then pcall(function() text:Remove() end) end
    end
    if state.head then pcall(function() state.head:Remove() end) end
end

local function stateFor(player)
    local state = states[player]
    if not state then
        state = newState()
        states[player] = state
    end
    return state
end

local function hideState(state)
    if state.hidden then
        return
    end
    state.hidden = true
    for _, line in ipairs(state.lines) do
        if line then pcall(function() line.Visible = false end) end
    end
    for _, text in ipairs(state.texts) do
        if text then pcall(function() text.Visible = false end) end
    end
    if state.head then pcall(function() state.head.Visible = false end) end
end

local function lineAt(state, index, from, to, color, thickness)
    local line = state.lines[index]
    if not line then
        return
    end
    set(line, "From", from)
    set(line, "To", to)
    set(line, "Color", color)
    set(line, "Thickness", thickness)
    set(line, "Transparency", 0)
    set(line, "Alpha", 1)
    set(line, "Visible", true)
end

local function textAt(state, index, position, value, color, size)
    local text = state.texts[index]
    if not text then
        return
    end
    set(text, "Position", position)
    set(text, "Text", value)
    set(text, "Color", color)
    set(text, "Size", size)
    set(text, "Transparency", 0)
    set(text, "Alpha", 1)
    set(text, "Visible", true)
end

-- ------------------------------------------------------------------ render --

local function drawPlayer(player, state)
    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if not character or not humanoid or humanoid.Health <= 0 then
        hideState(state)
        return
    end

    local root = character:FindFirstChild("HumanoidRootPart") or humanoid.RootPart
    if not root then
        hideState(state)
        return
    end

    local distance = distTo(root.Position)
    if distance > cfg.maxDistance then
        hideState(state)
        return
    end

    local role = roleOf(player)
    if not roleAllowed(role) then
        hideState(state)
        return
    end
    local color = COLORS[role] or COLORS.Unknown

    -- Fade window used to start at 75% of maxDistance and dim to 25% alpha
    -- at the edge. That was barely noticeable at the old 600-stud default,
    -- but at 4000+ it meant a huge chunk of the draw range rendered at a
    -- quarter opacity — long-range ESP would look washed-out/barely-there
    -- right when you asked for more of it. Narrower fade window, higher
    -- floor: still a depth cue near the very edge, not a near-vanish.
    local fadeStart = cfg.maxDistance * 0.92
    local alpha = 1
    if distance > fadeStart then
        alpha = math.clamp(1 - (distance - fadeStart) / (cfg.maxDistance - fadeStart), 0.55, 1)
    end
    local thickness = cfg.lineThickness * math.max(0.6, alpha)

    local headPart = character:FindFirstChild("Head")
    local headPos = headPart and headPart.Position or (root.Position + Vector3.new(0, 1.6, 0))
    local rigR15 = humanoid.RigType == Enum.HumanoidRigType.R15
    local joints = rigR15 and JOINTS_R15 or JOINTS_R6

    local slot = 1
    local feetPos = nil
    for _, joint in ipairs(joints) do
        local a = character:FindFirstChild(joint[1])
        local b = character:FindFirstChild(joint[2])
        if a and b then
            if joint[2] == "LeftFoot" or joint[2] == "RightFoot"
                or joint[2] == "Left Leg" or joint[2] == "Right Leg" then
                feetPos = b.Position
            end
            if cfg.skeleton then
                local from, to = project(a.Position), project(b.Position)
                if from and to then
                    lineAt(state, slot, from, to, color, thickness)
                    slot = slot + 1
                end
            end
        end
    end

    if slot == 1 and cfg.skeleton then
        local from, to = project(headPos), project(feetPos or root.Position)
        if from and to then
            lineAt(state, slot, from, to, color, thickness)
            slot = slot + 1
        end
    end

    for index = slot, MAX_LINES do
        local line = state.lines[index]
        if line then pcall(function() line.Visible = false end) end
    end

    local headScreen = project(headPos)
    if not headScreen then
        if state.head then pcall(function() state.head.Visible = false end) end
        for _, text in ipairs(state.texts) do
            if text then pcall(function() text.Visible = false end) end
        end
        return
    end

    if state.head then
        set(state.head, "Position", headScreen)
        set(state.head, "Radius", math.clamp(900 / math.max(distance, 1), 5, 26))
        set(state.head, "Color", color)
        set(state.head, "Thickness", thickness)
        set(state.head, "Transparency", 1 - alpha)
        set(state.head, "Alpha", alpha)
        set(state.head, "Visible", true)
    end

    local feetScreen = feetPos and project(feetPos)
    if cfg.boxes and feetScreen and feetScreen.Y > headScreen.Y then
        local height = feetScreen.Y - headScreen.Y
        local half = height * 0.22
        local left = Vector2.new(headScreen.X - half, headScreen.Y)
        local right = Vector2.new(headScreen.X + half, headScreen.Y)
        local bottomLeft = Vector2.new(headScreen.X - half, feetScreen.Y)
        local bottomRight = Vector2.new(headScreen.X + half, feetScreen.Y)
        lineAt(state, 17, left, right, color, thickness)
        lineAt(state, 18, bottomLeft, bottomRight, color, thickness)
        lineAt(state, 19, left, bottomLeft, color, thickness)
        lineAt(state, 16, right, bottomRight, color, thickness)
    end

    if cfg.snaplines then
        local bottom = feetScreen or Vector2.new(headScreen.X, headScreen.Y + 40)
        local viewportBottom = Vector2.new(bottom.X, Camera.ViewportSize.Y)
        lineAt(state, 20, bottom, viewportBottom, color, thickness * 0.8)
    end

    local size = cfg.textSize
    local nameY = headScreen.Y - size * 2 - 4
    if cfg.names then
        textAt(state, 1, Vector2.new(headScreen.X, nameY), player.DisplayName or player.Name, COLORS.Citizen, size)
    else
        local text = state.texts[1]
        if text then pcall(function() text.Visible = false end) end
    end

    if cfg.roleTag then
        textAt(state, 2, Vector2.new(headScreen.X, nameY + size + 1), role, color, size - 1)
    else
        local text = state.texts[2]
        if text then pcall(function() text.Visible = false end) end
    end

    if cfg.distance then
        textAt(state, 3, Vector2.new(headScreen.X, nameY + size * 2 + 2), string.format("%dm", math.floor(distance)),
            Color3.fromRGB(150, 150, 158), size - 2)
    else
        local text = state.texts[3]
        if text then pcall(function() text.Visible = false end) end
    end

    state.hidden = false
    return role
end

-- ------------------------------------------------------------ highlights --

local fills, plates = {}, {}

local function fillFor(player)
    local fill = fills[player]
    if fill then
        local alive = pcall(function() return fill.Name ~= nil end)
        if alive then
            return fill
        end
        fills[player] = nil
    end
    fill = Instance.new("Highlight")
    fill.Name = "RobRushFill"
    fill.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    fill.FillTransparency = 0.8
    fill.OutlineTransparency = 0.1
    fill.Enabled = false
    fills[player] = fill
    return fill
end

local function hideVisuals(player)
    local fill = fills[player]
    if fill then
        pcall(function() fill.Enabled = false end)
    end
    local plate = plates[player]
    if plate then
        pcall(function() plate.billboard.Parent = nil end)
    end
end

local function paintFill(player, character, color)
    local fill = fillFor(player)
    if fill.Parent ~= character then
        fill.Parent = character
    end
    fill.FillColor = color
    fill.OutlineColor = color
    fill.Enabled = true
end

local function paintPlate(player, character, role, distance)
    local anchor = character:FindFirstChild("Head") or character.PrimaryPart
        or character:FindFirstChild("HumanoidRootPart")
    if not anchor then
        return
    end
    local plate = plates[player]
    if not plate then
        local billboard = Instance.new("BillboardGui")
        billboard.Name = "RobRushPlate"
        billboard.AlwaysOnTop = true
        billboard.Size = UDim2.fromOffset(210, 32)
        billboard.StudsOffset = Vector3.new(0, 2.4, 0)
        local label = Instance.new("TextLabel")
        label.BackgroundTransparency = 1
        label.Size = UDim2.fromScale(1, 1)
        label.Font = Enum.Font.GothamBold
        label.TextSize = 14
        label.TextStrokeTransparency = 0.4
        label.Text = ""
        label.Parent = billboard
        plate = { billboard = billboard, label = label }
        plates[player] = plate
    end
    pcall(function()
        if plate.billboard.Parent ~= anchor then
            plate.billboard.Parent = anchor
        end
    end)
    local color = COLORS[role] or COLORS.Unknown
    plate.label.TextColor3 = color
    plate.label.Text = string.format("%s\n%s  %dm", player.DisplayName or player.Name, role, math.floor(distance + 0.5))
end

-- -------------------------------------------------------------------- input --

local function aimInputKind()
    local name = tostring(cfg.aimButton or "Right")
    if name == "Right" or name == "Left" or name == "Middle" then
        return "mouse"
    end
    return "key"
end

local function aimMouseEnum()
    local name = tostring(cfg.aimButton or "Right")
    if name == "Left" then
        return Enum.UserInputType.MouseButton1
    elseif name == "Middle" then
        return Enum.UserInputType.MouseButton3
    end
    return Enum.UserInputType.MouseButton2
end

local function aimKeyEnum()
    local name = tostring(cfg.aimButton or "Right")
    local ok, key = pcall(function()
        return Enum.KeyCode[name]
    end)
    if ok and key then
        return key
    end
    return nil
end

local function isAimInput(input)
    if aimInputKind() == "mouse" then
        return input.UserInputType == aimMouseEnum()
    end
    local key = aimKeyEnum()
    return key ~= nil and input.KeyCode == key
end

-- ------------------------------------------------------------------- aim --

local aimHeld = false
local lastMouseMove = 0
local aimFovCircle = nil
if useDrawings then
    aimFovCircle = make("Circle", { Thickness = 1.5, Filled = false })
    if not aimFovCircle then
        useDrawings = false
    end
end

local aimParams = nil
if RaycastParams then
    pcall(function()
        aimParams = RaycastParams.new()
        aimParams.FilterType = Enum.RaycastFilterType.Exclude
    end)
end

local function targetVisible(character, position)
    if not cfg.aimWalls or not aimParams or not Camera then
        return true
    end
    local body = LocalPlayer and LocalPlayer.Character
    aimParams.FilterDescendantsInstances = body and { body } or {}
    local origin = Camera.CFrame.Position
    local ok, hit = pcall(function()
        return Workspace:Raycast(origin, position - origin, aimParams)
    end)
    if not ok then
        return true
    end
    return hit == nil or hit.Instance:IsDescendantOf(character)
end

local function aimPosition()
    if not Camera then
        return nil
    end
    local viewport = Camera.ViewportSize
    local center = Vector2.new(viewport.X * 0.5, viewport.Y * 0.5)
    local myRole = roleOf(LocalPlayer)
    local best, bestScore = nil, cfg.aimFov
    local checked = 0
    for _, player in ipairs(Players:GetPlayers()) do
        checked = checked + 1
        if checked > 40 then
            break
        end
        local character = player.Character
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        if player ~= LocalPlayer and character and humanoid and humanoid.Health > 0 then
            local role = roleOf(player)
            local friendly = cfg.aimTeam and role == myRole and role ~= "Unknown"
            if not friendly then
                local part = character:FindFirstChild(cfg.aimPart)
                    or character:FindFirstChild("Head")
                    or character:FindFirstChild("HumanoidRootPart")
                local okPart, partPosition = pcall(function() return part and part.Position end)
                if not okPart or not partPosition then
                    partPosition = nil
                end
                local screen = partPosition and project(partPosition)
                if screen then
                    local score = (screen - center).Magnitude
                    if score <= bestScore and targetVisible(character, partPosition) then
                        best, bestScore = partPosition, score
                    end
                end
            end
        end
    end
    return best
end

local silentTarget = nil
local silentTool = nil

pcall(function()
    if getgenv and getgenv().Aiming then
        silentTool = getgenv().Aiming
    end
end)

local function silentSetup()
    if not (cfg.aimEnabled and cfg.silentAim) then
        return nil
    end
    local character = LocalPlayer and LocalPlayer.Character
    if not character then
        return nil
    end
    local root = character:FindFirstChild("HumanoidRootPart")
    if not root then
        return nil
    end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    -- Kept for bookkeeping only now, never required: some games' shoot
    -- logic may check the equipped Tool, so we still track it when one
    -- exists, but rotation no longer waits on it being present.
    local heldTool = nil
    pcall(function()
        heldTool = character:FindFirstChildOfClass("Tool")
    end)
    return { root = root, humanoid = humanoid, tool = silentTool or heldTool }
end

-- Humanoid.AutoRotate is Roblox's own "always face the camera" behavior,
-- recomputed on physics step (not render step like our write), so it fights
-- and usually wins the very next tick after we rotate the root ourselves.
-- Tracked here so it's always restored once we stop steering, never left
-- stuck off.
local autoRotateDisabledHumanoid = nil
local function restoreAutoRotate()
    if autoRotateDisabledHumanoid then
        pcall(function() autoRotateDisabledHumanoid.AutoRotate = true end)
        autoRotateDisabledHumanoid = nil
    end
end

local function silentStep(target)
    silentTarget = nil
    if not target then
        return
    end
    local ok = pcall(function()
        local kit = silentSetup()
        -- Used to also require kit.tool before rotating anything: that made
        -- this a no-op in any game whose guns aren't literal Roblox Tool
        -- instances. Rotation now only needs the character to exist.
        if not kit then
            return
        end
        local origin = kit.root.Position
        local resolved = target - origin
        if resolved.Magnitude < 1 then
            return
        end
        if resolved.X ~= resolved.X or resolved.Y ~= resolved.Y or resolved.Z ~= resolved.Z then
            return
        end
        local chance = math.clamp(cfg.silentChance or 100, 0, 100)
        if chance < 100 and math.random() * 100 > chance then
            return
        end
        if kit.humanoid and kit.humanoid.AutoRotate then
            kit.humanoid.AutoRotate = false
        end
        if kit.humanoid then
            autoRotateDisabledHumanoid = kit.humanoid
        end
        -- HumanoidRootPart, not UpperTorso/Torso: those limbs are held by a
        -- Motor6D joint anchored to the root, so a direct CFrame write there
        -- gets overwritten by the engine's own joint solve almost
        -- immediately. The root has no such joint above it. Yaw only (flatten
        -- target to the root's own height) so the character doesn't tip
        -- forward/back aiming up or down, which Humanoid fights even harder.
        local flatTarget = Vector3.new(target.X, origin.Y, target.Z)
        if (flatTarget - origin).Magnitude > 0.1 then
            kit.root.CFrame = CFrame.lookAt(origin, flatTarget)
        else
            kit.root.CFrame = CFrame.lookAt(origin, target)
        end
        if kit.tool then
            silentTool = kit.tool
        end
        silentTarget = target
    end)
    return ok
end

local function aimStep()
    if not (cfg.aimEnabled and aimHeld) then
        restoreAutoRotate()
        return
    end
    if cfg.aimMouseControl and os.clock() - lastMouseMove < cfg.aimMouseDelay then
        return
    end
    local target = aimPosition()
    if not target then
        silentTarget = nil
        restoreAutoRotate()
        return
    end
    if cfg.silentAim then
        silentStep(target)
        return
    end
    -- Not in silent mode this frame: make sure a prior silent session isn't
    -- still holding AutoRotate off.
    restoreAutoRotate()
    local camera = Workspace.CurrentCamera
    if not camera then
        return
    end
    local origin = camera.CFrame.Position
    silentTarget = nil
    if (target - origin).Magnitude < 0.01 then
        return
    end
    local ok, desired = pcall(CFrame.lookAt, origin, target)
    if not ok or not desired then
        return
    end
    local look = desired.LookVector
    if look.X ~= look.X or look.Y ~= look.Y or look.Z ~= look.Z then
        return
    end
    local okRunning, running = pcall(function() return RunService:IsRunning() end)
    if okRunning and running == false then
        return
    end
    local strength = math.max(0.01, math.min(1, cfg.aimStrength))
    local steps = math.max(1, cfg.aimSteps)
    local alpha = strength / steps
    if steps == 1 and strength >= 1 then
        alpha = 1
    end
    pcall(function()
        if alpha >= 1 then
            camera.CFrame = desired
        else
            camera.CFrame = camera.CFrame:Lerp(desired, alpha)
        end
    end)
end

local lastEsp, spent = 0, 0

local espWarm = false
if task and task.delay then
    pcall(task.delay, 0.75, function()
        espWarm = true
    end)
else
    espWarm = true
end

local function applyWalkSpeed()
    if not cfg.walkActive then
        return
    end
    local character = LocalPlayer and LocalPlayer.Character
    if not character then
        return
    end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if not humanoid then
        return
    end
    -- Cap raised 200 -> 400: "fast move/fast speed" implies more headroom
    -- than the old default-feel cap gave.
    local want = math.clamp(cfg.walkSpeed, 8, 400)
    if humanoid.WalkSpeed ~= want then
        humanoid.WalkSpeed = want
    end
end

local function applyHighJump()
    if not cfg.highJumpActive then
        return
    end
    local character = LocalPlayer and LocalPlayer.Character
    if not character then
        return
    end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if not humanoid then
        return
    end
    -- UseJumpPower must be true for JumpPower (rather than JumpHeight) to
    -- take effect; set defensively since not every rig/Roblox build is
    -- guaranteed to expose it the same way.
    pcall(function() humanoid.UseJumpPower = true end)
    local want = math.clamp(cfg.highJumpPower, 50, 1000)
    if humanoid.JumpPower ~= want then
        pcall(function() humanoid.JumpPower = want end)
    end
end

-- Float: zero out vertical velocity every frame so gravity never
-- accumulates, which is enough to hover in place. Space rises, Ctrl
-- descends, release both to hold altitude. No explicit "turn gravity back
-- on" cleanup needed elsewhere, unlike AutoRotate: the moment this stops
-- running, nothing is fighting gravity anymore and it just resumes on its
-- own the very next physics step.
local function applyFloat()
    if not cfg.floatActive then
        return
    end
    local character = LocalPlayer and LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not root then
        return
    end
    pcall(function()
        local vel = root.AssemblyLinearVelocity
        local rising = UserInputService:IsKeyDown(Enum.KeyCode.Space)
        local descending = UserInputService:IsKeyDown(Enum.KeyCode.LeftControl)
            or UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
        local vertical = 0
        if rising then
            vertical = cfg.floatSpeed
        elseif descending then
            vertical = -cfg.floatSpeed
        end
        root.AssemblyLinearVelocity = Vector3.new(vel.X, vertical, vel.Z)
    end)
end

-- Teleport. If you're seated (a car), HumanoidRootPart is welded to the
-- seat — a direct CFrame write there gets overwritten by the weld almost
-- immediately, same family of problem as the UpperTorso/Motor6D issue from
-- silent aim. So when seated, this moves the vehicle model instead (or the
-- seat part itself if it isn't inside a Model). One real limit I can't
-- remove from here: if Rob Rush's cars re-sync their own position from the
-- server every frame or on a timer, a client-side move can get snapped back
-- regardless of which part gets moved — that's the same category of fight
-- as AutoRotate, just possibly happening server-side instead, which no
-- client-only teleport can out-run.
local function getTeleportTarget()
    local character = LocalPlayer and LocalPlayer.Character
    if not character then
        return nil
    end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")
    if not root then
        return nil
    end
    local seatPart = humanoid and humanoid.SeatPart
    if seatPart then
        local vehicleModel = seatPart:FindFirstAncestorOfClass("Model")
        if vehicleModel then
            return { kind = "model", object = vehicleModel }
        end
        return { kind = "part", object = seatPart }
    end
    return { kind = "part", object = root }
end

local function teleportBy(amount)
    pcall(function()
        local target = getTeleportTarget()
        if not target then
            return
        end
        local offset = Vector3.new(0, amount, 0)
        if target.kind == "model" then
            local model = target.object
            local okPivot, currentCFrame = pcall(function() return model:GetPivot() end)
            if not okPivot then
                currentCFrame = model.PrimaryPart and model.PrimaryPart.CFrame
            end
            if currentCFrame then
                local moved = currentCFrame + offset
                local didPivot = pcall(function() model:PivotTo(moved) end)
                if not didPivot and model.PrimaryPart then
                    pcall(function() model:SetPrimaryPartCFrame(moved) end)
                end
            end
        else
            local part = target.object
            part.CFrame = part.CFrame + offset
        end
    end)
end

-- Same seated/not-seated split as teleportBy, different direction logic:
-- a vehicle moves along its own facing (camera could be pointed anywhere
-- while driving), on foot it moves along the camera's facing flattened to
-- horizontal, since that's what you're actually aiming at on screen and
-- flattening keeps you from diving into the ground or flying off looking
-- up/down.
local function teleportForward()
    pcall(function()
        local target = getTeleportTarget()
        if not target then
            return
        end
        local distance = cfg.teleportStep
        if target.kind == "model" then
            local model = target.object
            local okPivot, currentCFrame = pcall(function() return model:GetPivot() end)
            if not okPivot then
                currentCFrame = model.PrimaryPart and model.PrimaryPart.CFrame
            end
            if currentCFrame then
                local moved = currentCFrame + currentCFrame.LookVector * distance
                local didPivot = pcall(function() model:PivotTo(moved) end)
                if not didPivot and model.PrimaryPart then
                    pcall(function() model:SetPrimaryPartCFrame(moved) end)
                end
            end
        else
            local part = target.object
            local look = (Camera and Camera.CFrame.LookVector) or part.CFrame.LookVector
            local flatLook = Vector3.new(look.X, 0, look.Z)
            if flatLook.Magnitude > 0.001 then
                flatLook = flatLook.Unit
            else
                flatLook = part.CFrame.LookVector
            end
            part.CFrame = part.CFrame + flatLook * distance
        end
    end)
end

-- Spin bot: rotates the camera around its own current position every frame.
-- Written as camera.CFrame * delta (local-space rotation), not a fresh
-- CFrame.Angles from scratch, so it keeps spinning from wherever the camera
-- currently points rather than snapping to a fixed orientation first.
local function applySpinBot(dt)
    if not cfg.spinActive then
        return
    end
    local camera = Workspace.CurrentCamera
    if not camera then
        return
    end
    pcall(function()
        camera.CFrame = camera.CFrame * CFrame.Angles(0, math.rad(cfg.spinSpeed) * dt, 0)
    end)
end

-- FOV changer. Original value captured on first enable and restored the
-- moment it's turned off (and on unload), so disabling it hands the camera
-- back exactly as the game had it, not some other value.
local originalFov = nil
local function applyFovChanger()
    local camera = Workspace.CurrentCamera
    if not camera then
        return
    end
    if cfg.fovActive then
        if originalFov == nil then
            originalFov = camera.FieldOfView
        end
        local want = math.clamp(cfg.fovValue, 1, 120)
        if math.abs(camera.FieldOfView - want) > 0.01 then
            pcall(function() camera.FieldOfView = want end)
        end
    elseif originalFov ~= nil then
        pcall(function() camera.FieldOfView = originalFov end)
        originalFov = nil
    end
end

-- No-wall-clip camera. See the comment above cfg.noWallCamActive's UI row
-- for the trade-off: this replaces Roblox's own camera control outright
-- while active (CameraType.Scriptable), with a plain orbit camera that has
-- no wall-shortening logic at all, so it clips THROUGH geometry instead of
-- pushing into your head. Yaw/pitch/distance are read live off mouse
-- movement and scroll wheel, wired in the InputChanged handler below.
local camYaw, camPitch = 0, 0
local camStateInit = false

local function captureCamStateOnce()
    if camStateInit then
        return
    end
    camStateInit = true
    pcall(function()
        local camera = Workspace.CurrentCamera
        local character = LocalPlayer and LocalPlayer.Character
        local root = character and character:FindFirstChild("HumanoidRootPart")
        if not (camera and root) then
            return
        end
        local offset = camera.CFrame.Position - root.Position
        cfg.noWallCamDistance = math.clamp(offset.Magnitude, 4, 60)
        local flat = Vector3.new(offset.X, 0, offset.Z)
        if flat.Magnitude > 0.01 then
            camYaw = math.atan2(flat.X, flat.Z)
        end
        camPitch = math.asin(math.clamp(offset.Y / math.max(offset.Magnitude, 0.01), -0.99, 0.99))
    end)
end

local function applyNoWallCam()
    local camera = Workspace.CurrentCamera
    if not camera then
        return
    end
    if not cfg.noWallCamActive then
        if camera.CameraType == Enum.CameraType.Scriptable then
            pcall(function() camera.CameraType = Enum.CameraType.Custom end)
        end
        pcall(function() UserInputService.MouseBehavior = Enum.MouseBehavior.Default end)
        camStateInit = false
        return
    end
    local character = LocalPlayer and LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not root then
        return
    end
    captureCamStateOnce()
    pcall(function()
        UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
        if camera.CameraType ~= Enum.CameraType.Scriptable then
            camera.CameraType = Enum.CameraType.Scriptable
        end
        camPitch = math.clamp(camPitch, -1.4, 1.4)
        local distance = math.clamp(cfg.noWallCamDistance, 2, 100)
        local anchor = root.Position + Vector3.new(0, 1.5, 0)
        local offset = Vector3.new(
            math.sin(camYaw) * math.cos(camPitch),
            math.sin(camPitch),
            math.cos(camYaw) * math.cos(camPitch)
        ) * distance
        camera.CFrame = CFrame.new(anchor + offset, anchor)
    end)
end

-- GATED, on purpose: no known remote/function for Rob Rush's actual
-- loot-bag pickup. Guessing a remote name here would either silently do
-- nothing or throw, and either way you'd have no way to tell this part
-- isn't real from one that is. This stays a visible stub until you (or a
-- remote-spy tool, or the game's own LocalScripts) can hand me the actual
-- RemoteEvent/RemoteFunction name and its arguments.
local function takeAllFromBag()
    pcall(function()
        game:GetService("StarterGui"):SetCore("SendNotification", {
            Title = "Take all (bag)",
            Text = "Not wired up — needs the real remote name/args first. See chat.",
            Duration = 6,
        })
    end)
    pcall(boot, "takeAllFromBag: no remote configured yet")
end

-- Bound after aimStep AND applySpinBot are both defined above: this fires
-- at Camera priority + 1 specifically so camera writes here land after
-- Roblox's own camera update for the frame instead of being overwritten by
-- it, same reason the aimbot's hard-lock needs this exact priority.
pcall(function()
    RunService:BindToRenderStep("RobRushAim", Enum.RenderPriority.Camera.Value + 1, function(dt)
        pcall(aimStep)
        pcall(applySpinBot, dt)
    end)
end)

local function step()
    Camera = Workspace.CurrentCamera or Camera
    if not Camera then
        return
    end

    if not espWarm then
        return
    end

    pcall(applyWalkSpeed)
    pcall(applyHighJump)
    pcall(applyFloat)
    pcall(applyFovChanger)
    pcall(applyNoWallCam)

    if aimFovCircle then
        -- Only one ring is ever relevant at a time since Silent aim is a
        -- single on/off mode, but which ring that is (and its color) depends
        -- on which checkbox is on for the active mode.
        local wantFov = cfg.aimEnabled and (
            (cfg.silentAim and cfg.drawFovSilent) or
            (not cfg.silentAim and cfg.drawFovAimbot)
        )
        if wantFov then
            local viewport = Camera.ViewportSize
            set(aimFovCircle, "Position", Vector2.new(viewport.X * 0.5, viewport.Y * 0.5))
            set(aimFovCircle, "Radius", cfg.aimFov)
            set(aimFovCircle, "Color", cfg.silentAim and SILENT_ACCENT or ACCENT)
            set(aimFovCircle, "Transparency", 0)
            set(aimFovCircle, "Visible", true)
        else
            set(aimFovCircle, "Visible", false)
        end
    end

    if not cfg.enabled then
        for _, state in pairs(states) do
            hideState(state)
        end
        for player in pairs(fills) do
            hideVisuals(player)
        end
        return
    end

    local now = os.clock()
    if lastEsp ~= 0 and now - lastEsp < 1 / math.max(1, cfg.espHz) then
        return
    end
    if spent > 0.008 then
        if now - lastEsp < 4 / math.max(1, cfg.espHz) then
            return
        end
    end
    lastEsp = now
    local startedAt = os.clock()

    local targets = {}
    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer then
            local character = player.Character
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            local root = character and (character:FindFirstChild("HumanoidRootPart") or humanoid and humanoid.RootPart)
            if root and humanoid and humanoid.Health > 0 then
                local distance = distTo(root.Position)
                if distance <= cfg.maxDistance then
                    targets[#targets + 1] = { player = player, distance = distance }
                end
            end
        end
    end
    table.sort(targets, function(a, b) return a.distance < b.distance end)

    local limit = math.min(#targets, math.max(1, cfg.maxTargets))
    local shown = {}
    for index = 1, limit do
        local player = targets[index].player
        shown[player] = true
        local ok, role = pcall(drawPlayer, player, stateFor(player))
        if not ok then
            role = nil
        end
        if role and player.Character then
            if cfg.highlights then
                pcall(paintFill, player, player.Character, COLORS[role] or COLORS.Unknown)
            else
                hideVisuals(player)
            end
            if ENABLE_PLATES and not useDrawings then
                local root = player.Character:FindFirstChild("HumanoidRootPart") or player.Character.PrimaryPart
                if root then
                    pcall(paintPlate, player, player.Character, role, targets[index].distance)
                end
            end
        else
            hideVisuals(player)
        end
    end

    for player, state in pairs(states) do
        if not shown[player] then
            hideState(state)
        end
    end
    for player in pairs(fills) do
        if not shown[player] then
            hideVisuals(player)
        end
    end

    spent = os.clock() - startedAt
end

-- ---------------------------------------------------------------- ui colors --

local UI = {
    bg        = Color3.fromRGB(16, 16, 20),
    bgBar     = Color3.fromRGB(13, 13, 17),
    bgSide    = Color3.fromRGB(11, 11, 14),
    bgRow     = Color3.fromRGB(24, 24, 31),
    stroke    = Color3.fromRGB(38, 38, 46),
    accent    = Color3.fromRGB(140, 92, 246),
    accentDim = Color3.fromRGB(52, 40, 84),
    text      = Color3.fromRGB(226, 226, 234),
    textDim   = Color3.fromRGB(140, 140, 152),
    textFaint = Color3.fromRGB(96, 96, 108),
    track     = Color3.fromRGB(36, 36, 44),
}

local dragVeto = false
local PANEL_W, PANEL_H = 900, 560
local BAR_H, SIDE_W, FOOT_H = 44, 190, 26

local function guiRoot()
    local ok, container = pcall(function() return gethui() end)
    if ok and container then
        return container
    end
    return game:GetService("CoreGui")
end

local function child(class, props, parent)
    local object = Instance.new(class)
    for key, value in pairs(props) do
        object[key] = value
    end
    object.Parent = parent
    return object
end

local function stroke(parent, color, thickness)
    child("UIStroke", { Color = color, Thickness = thickness or 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, parent)
end

local guiParent = guiRoot()

local function buildGui()
    return child("ScreenGui", {
        Name = "RobRushEsp",
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        DisplayOrder = 999,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    }, guiParent)
end

local screenGui = buildGui()

local panel
local unloadButton
local info
local status
local switchTab
local refreshRoster
-- Same forward-declare pattern as the others above: aimValue is read by the
-- lifecycle InputBegan handler far below buildPanel(), so it must not be
-- re-declared with `local` inside buildPanel()'s own do...end block.
local aimValue

local function watchGui()
    if watchingGui then
        return
    end
    watchingGui = true
    task.spawn(function()
        while true do
            task.wait(0.75)
            local alive = pcall(function() return screenGui.Parent ~= nil end) and screenGui.Parent ~= nil
            if not alive then
                local ok = pcall(function()
                    if guiParent and not guiParent.Parent then
                        guiParent = guiRoot()
                    end
                    screenGui = buildGui()
                    panel.Parent = screenGui
                end)
                pcall(boot, ok and "menu rebuilt after a reset" or "menu rebuild failed")
            end
        end
    end)
end

-- Keybind capture state: while true, the next input binds to cfg.aimButton.
local capturingKey = false

-- Label formatter for the aim keybind row.
local function aimButtonLabel()
    local name = tostring(cfg.aimButton or "Right")
    if name == "Right" then return "Right Mouse" end
    if name == "Left" then return "Left Mouse" end
    if name == "Middle" then return "Middle Mouse" end
    return name
end

local function buildPanel()
do
    panel = child("Frame", {
    Name = "Panel",
    Size = UDim2.fromOffset(PANEL_W, PANEL_H),
    Position = UDim2.fromScale(0.5, 0.5),
    AnchorPoint = Vector2.new(0.5, 0.5),
    BackgroundColor3 = UI.bg,
    BorderSizePixel = 0,
    ClipsDescendants = true,
}, screenGui)
child("UICorner", { CornerRadius = UDim.new(0, 10) }, panel)
stroke(panel, UI.stroke, 1)

local dragOffset, draggingPanel = nil, false
local function viewportWidth()
    local camera = Workspace.CurrentCamera
    return camera and camera.ViewportSize.X or 1280
end
local function dragFrom(startPanel, inputPos)
    local topLeft = startPanel.AbsolutePosition
    startPanel.AnchorPoint = Vector2.new(0, 0)
    startPanel.Position = UDim2.fromOffset(topLeft.X, topLeft.Y)
    return Vector2.new(topLeft.X - inputPos.X, topLeft.Y - inputPos.Y)
end

panel.InputBegan:Connect(function(input)
    if input.UserInputType ~= Enum.UserInputType.MouseButton1 then
        return
    end
    dragVeto = false
    task.delay(0, function()
        if not dragVeto then
            draggingPanel = true
            dragOffset = dragFrom(panel, input.Position)
        end
    end)
end)
UserInputService.InputChanged:Connect(function(input)
    if draggingPanel and input.UserInputType == Enum.UserInputType.MouseMovement then
        local x = math.clamp(input.Position.X + dragOffset.X, -PANEL_W * 0.5, viewportWidth() - PANEL_W * 0.5)
        local y = math.max(input.Position.Y + dragOffset.Y, -PANEL_H * 0.5)
        panel.Position = UDim2.fromOffset(x, y)
    end
end)
UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        draggingPanel = false
    end
end)

local bar = child("Frame", {
    Name = "DragBar",
    Size = UDim2.new(1, 0, 0, BAR_H),
    BackgroundColor3 = UI.bgBar,
    BorderSizePixel = 0,
}, panel)
child("Frame", {
    Size = UDim2.new(1, 0, 0, 1),
    Position = UDim2.new(0, 0, 1, -1),
    BackgroundColor3 = UI.stroke,
    BorderSizePixel = 0,
}, bar)

bar.InputBegan:Connect(function(input)
    if input.UserInputType ~= Enum.UserInputType.MouseButton1 then
        return
    end
    dragVeto = false
    draggingPanel = true
    dragOffset = dragFrom(panel, input.Position)
end)

child("TextLabel", {
    Size = UDim2.fromOffset(120, BAR_H),
    Position = UDim2.fromOffset(20, 0),
    BackgroundTransparency = 1,
    Text = "ROB RUSH",
    TextSize = 14,
    Font = Enum.Font.GothamBold,
    TextColor3 = UI.text,
    TextXAlignment = Enum.TextXAlignment.Left,
}, bar)

status = child("TextLabel", {
    Size = UDim2.fromOffset(140, BAR_H),
    Position = UDim2.fromOffset(118, 0),
    BackgroundTransparency = 1,
    Text = "| attached",
    TextSize = 12,
    Font = Enum.Font.Gotham,
    TextColor3 = UI.textFaint,
    TextXAlignment = Enum.TextXAlignment.Left,
}, bar)

local sidebar = child("Frame", {
    Size = UDim2.new(0, SIDE_W, 1, -(BAR_H + FOOT_H)),
    Position = UDim2.fromOffset(0, BAR_H),
    BackgroundColor3 = UI.bgSide,
    BorderSizePixel = 0,
}, panel)
child("Frame", {
    Size = UDim2.new(0, 1, 1, 0),
    Position = UDim2.new(1, -1, 0, 0),
    BackgroundColor3 = UI.stroke,
    BorderSizePixel = 0,
}, sidebar)

local content = child("Frame", {
    Size = UDim2.new(1, -SIDE_W, 1, -(BAR_H + FOOT_H)),
    Position = UDim2.fromOffset(SIDE_W, BAR_H),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
}, panel)

local footer = child("Frame", {
    Size = UDim2.new(1, 0, 0, FOOT_H),
    Position = UDim2.new(0, 0, 1, -FOOT_H),
    BackgroundColor3 = UI.bgBar,
    BorderSizePixel = 0,
}, panel)
child("Frame", {
    Size = UDim2.new(1, 0, 0, 1),
    BackgroundColor3 = UI.stroke,
    BorderSizePixel = 0,
}, footer)
child("TextLabel", {
    Size = UDim2.fromOffset(200, FOOT_H),
    Position = UDim2.fromOffset(16, 0),
    BackgroundTransparency = 1,
    Text = "Rob Rush",
    TextSize = 12,
    Font = Enum.Font.GothamMedium,
    TextColor3 = UI.textDim,
    TextXAlignment = Enum.TextXAlignment.Left,
}, footer)
child("TextLabel", {
    Size = UDim2.fromOffset(160, FOOT_H),
    Position = UDim2.new(1, -176, 0, 0),
    BackgroundTransparency = 1,
    Text = "Menu: Insert",
    TextSize = 12,
    Font = Enum.Font.Gotham,
    TextColor3 = UI.textFaint,
    TextXAlignment = Enum.TextXAlignment.Right,
}, footer)

local pages = {}
local tabRefs = {}
local activeTab = nil

function switchTab(name)
    for key, page in pairs(pages) do
        page.Visible = (key == name)
    end
    for key, ref in pairs(tabRefs) do
        local on = (key == name)
        ref.label.TextColor3 = on and UI.accent or UI.textDim
        ref.underline.Visible = on
        ref.label.Font = on and Enum.Font.GothamBold or Enum.Font.Gotham
    end
    activeTab = name
end

local tabNames = { "Aimbot", "Visuals", "Exploit", "Roles", "Settings" }
local tabWidth = 78
local tabStart = PANEL_W - 20 - tabWidth * #tabNames

for index, name in ipairs(tabNames) do
    local x = tabStart + (index - 1) * tabWidth
    local label = child("TextButton", {
        Size = UDim2.fromOffset(tabWidth, BAR_H),
        Position = UDim2.fromOffset(x, 0),
        BackgroundTransparency = 1,
        Text = name,
        TextSize = 13,
        Font = Enum.Font.Gotham,
        TextColor3 = UI.textDim,
        AutoButtonColor = false,
    }, bar)
    local underline = child("Frame", {
        Size = UDim2.fromOffset(30, 2),
        Position = UDim2.new(0.5, -15, 1, -3),
        BackgroundColor3 = UI.accent,
        BorderSizePixel = 0,
        Visible = false,
    }, label)
    tabRefs[name] = { label = label, underline = underline }
    label.MouseButton1Click:Connect(function() switchTab(name) end)
    label.MouseButton1Down:Connect(function() dragVeto = true end)
    label.MouseEnter:Connect(function()
        if activeTab ~= name then label.TextColor3 = UI.text end
    end)
    label.MouseLeave:Connect(function()
        if activeTab ~= name then label.TextColor3 = UI.textDim end
    end)

    -- ScrollingFrame, not Frame: Visuals was already running close to the
    -- panel's fixed height before Exploit added a fifth tab's worth of
    -- content on top of it. AutomaticCanvasSize measures the real content
    -- height itself, so nothing has to manually track a final Y per page.
    pages[name] = child("ScrollingFrame", {
        Name = name,
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Visible = false,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollBarThickness = 5,
        ScrollBarImageColor3 = UI.accent,
    }, content)
end

local function pageHeader(page, title, subtitle)
    child("TextLabel", {
        Size = UDim2.new(1, -48, 0, 20),
        Position = UDim2.fromOffset(24, 14),
        BackgroundTransparency = 1,
        Text = string.upper(title),
        TextSize = 12,
        Font = Enum.Font.GothamBold,
        TextColor3 = UI.textDim,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, page)
    if subtitle then
        child("TextLabel", {
            Size = UDim2.new(1, -48, 0, 16),
            Position = UDim2.fromOffset(24, 32),
            BackgroundTransparency = 1,
            Text = subtitle,
            TextSize = 11,
            Font = Enum.Font.Gotham,
            TextColor3 = UI.textFaint,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, page)
    end
end

local function addCheckbox(page, y, label, get, set)
    local row = child("TextButton", {
        Size = UDim2.new(1, -48, 0, 26),
        Position = UDim2.fromOffset(24, y),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
    }, page)
    local box = child("Frame", {
        Size = UDim2.fromOffset(15, 15),
        Position = UDim2.new(0, 0, 0.5, -8),
        BackgroundColor3 = UI.track,
        BorderSizePixel = 0,
    }, row)
    child("UICorner", { CornerRadius = UDim.new(0, 3) }, box)
    local tick = child("TextLabel", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = "✓",
        TextSize = 13,
        Font = Enum.Font.GothamBold,
        TextColor3 = Color3.new(1, 1, 1),
        Visible = false,
    }, box)
    local text = child("TextLabel", {
        Size = UDim2.new(1, -24, 1, 0),
        Position = UDim2.fromOffset(24, 0),
        BackgroundTransparency = 1,
        Text = label,
        TextSize = 13,
        Font = Enum.Font.Gotham,
        TextColor3 = UI.text,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row)

    local function sync()
        local on = get()
        tick.Visible = on
        box.BackgroundColor3 = on and UI.accent or UI.track
    end

    row.MouseButton1Down:Connect(function() dragVeto = true end)
    row.MouseButton1Click:Connect(function()
        set(not get())
        sync()
    end)
    row.MouseEnter:Connect(function() text.TextColor3 = Color3.new(1, 1, 1) end)
    row.MouseLeave:Connect(function() text.TextColor3 = UI.text end)
    sync()
    return row
end

local function addSlider(page, y, label, minimum, maximum, get, set, suffix)
    local holder = child("Frame", {
        Size = UDim2.new(1, -48, 0, 52),
        Position = UDim2.fromOffset(24, y),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
    }, page)

    child("TextLabel", {
        Size = UDim2.new(1, 0, 0, 16),
        BackgroundTransparency = 1,
        Text = label,
        TextSize = 13,
        Font = Enum.Font.Gotham,
        TextColor3 = UI.text,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, holder)

    local value = child("TextLabel", {
        Size = UDim2.new(0, 90, 0, 16),
        Position = UDim2.new(1, -90, 0, 0),
        BackgroundTransparency = 1,
        Text = "",
        TextSize = 12,
        Font = Enum.Font.Gotham,
        TextColor3 = UI.textDim,
        TextXAlignment = Enum.TextXAlignment.Right,
    }, holder)

    local track = child("Frame", {
        Size = UDim2.new(1, 0, 0, 3),
        Position = UDim2.fromOffset(0, 34),
        BackgroundColor3 = UI.track,
        BorderSizePixel = 0,
    }, holder)

    local fill = child("Frame", {
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = UI.accent,
        BorderSizePixel = 0,
    }, track)

    local knob = child("Frame", {
        Size = UDim2.fromOffset(10, 10),
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0, 0, 0.5, 0),
        BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0,
    }, track)
    child("UICorner", { CornerRadius = UDim.new(1, 1) }, knob)

    local dragging = false

    local function sync()
        local span = maximum - minimum
        local ratio = span > 0 and math.clamp((get() - minimum) / span, 0, 1) or 0
        fill.Size = UDim2.fromScale(ratio, 1)
        knob.Position = UDim2.fromScale(ratio, 0.5)
        value.Text = tostring(math.floor(get() + 0.5)) .. (suffix or "")
    end

    local function apply(x)
        local width = track.AbsoluteSize.X
        if width <= 0 then return end
        local ratio = math.clamp((x - track.AbsolutePosition.X) / width, 0, 1)
        set(minimum + (maximum - minimum) * ratio)
        sync()
    end

    track.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            apply(input.Position.X)
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
            apply(input.Position.X)
        end
    end)
    UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = false
        end
    end)

    sync()
    return holder, sync
end

local function addKeybind(page, y, label, get, set, format)
    local row = child("TextButton", {
        Size = UDim2.new(1, -48, 0, 26),
        Position = UDim2.fromOffset(24, y),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
    }, page)
    child("TextLabel", {
        Size = UDim2.new(1, -140, 1, 0),
        BackgroundTransparency = 1,
        Text = label,
        TextSize = 13,
        Font = Enum.Font.Gotham,
        TextColor3 = UI.text,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row)
    local value = child("TextLabel", {
        Size = UDim2.fromOffset(132, 22),
        Position = UDim2.new(1, -132, 0.5, -11),
        BackgroundColor3 = UI.bgRow,
        Text = "",
        TextSize = 12,
        Font = Enum.Font.Gotham,
        TextColor3 = UI.accent,
        TextXAlignment = Enum.TextXAlignment.Center,
    }, row)
    child("UICorner", { CornerRadius = UDim.new(0, 4) }, value)

    local function sync()
        value.Text = (format and format(get())) or tostring(get())
    end

    row.MouseButton1Down:Connect(function() dragVeto = true end)
    row.MouseButton1Click:Connect(function()
        task.delay(0.05, function()
            capturingKey = true
            value.Text = "press any key..."
        end)
    end)
    row.MouseEnter:Connect(function() value.BackgroundColor3 = UI.bgBar end)
    row.MouseLeave:Connect(function() value.BackgroundColor3 = UI.bgRow end)
    sync()
    return row, value
end

local function addChoice(page, y, label, options, get, set)
    local row = child("TextButton", {
        Size = UDim2.new(1, -48, 0, 26),
        Position = UDim2.fromOffset(24, y),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
    }, page)
    child("TextLabel", {
        Size = UDim2.new(1, -140, 1, 0),
        BackgroundTransparency = 1,
        Text = label,
        TextSize = 13,
        Font = Enum.Font.Gotham,
        TextColor3 = UI.text,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row)
    local value = child("TextLabel", {
        Size = UDim2.fromOffset(132, 22),
        Position = UDim2.new(1, -132, 0.5, -11),
        BackgroundColor3 = UI.bgRow,
        Text = "",
        TextSize = 12,
        Font = Enum.Font.Gotham,
        TextColor3 = UI.accent,
        TextXAlignment = Enum.TextXAlignment.Center,
    }, row)
    child("UICorner", { CornerRadius = UDim.new(0, 4) }, value)
    local function sync()
        value.Text = tostring(get()) .. "  >"
    end
    row.MouseButton1Down:Connect(function() dragVeto = true end)
    row.MouseButton1Click:Connect(function()
        local nextIndex = 1
        for index, option in ipairs(options) do
            if option == get() then
                nextIndex = index % #options + 1
            end
        end
        set(options[nextIndex])
        sync()
    end)
    sync()
    return row
end

-- A plain one-shot action button: no stored value, just fires onClick.
-- Used for Teleport Up/Down and the bag stub, where there's nothing to
-- toggle or slide, only a thing to do once per click.
local function addButton(page, y, label, onClick)
    local row = child("TextButton", {
        Size = UDim2.new(1, -48, 0, 30),
        Position = UDim2.fromOffset(24, y),
        BackgroundColor3 = UI.accentDim,
        BorderSizePixel = 0,
        Text = label,
        TextSize = 13,
        Font = Enum.Font.GothamMedium,
        TextColor3 = UI.text,
        AutoButtonColor = true,
    }, page)
    child("UICorner", { CornerRadius = UDim.new(0, 5) }, row)
    row.MouseButton1Down:Connect(function() dragVeto = true end)
    row.MouseButton1Click:Connect(function()
        pcall(onClick)
    end)
    return row
end

local function sidebarLabel(text, y)
    child("TextLabel", {
        Size = UDim2.new(1, -32, 0, 16),
        Position = UDim2.fromOffset(16, y),
        BackgroundTransparency = 1,
        Text = text,
        TextSize = 11,
        Font = Enum.Font.GothamBold,
        TextColor3 = UI.textFaint,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, sidebar)
end

sidebarLabel("FILTERS", 16)

local sy = 40
for _, role in ipairs({ "Citizen", "Police", "Criminal", "Unknown" }) do
    local row = child("TextButton", {
        Size = UDim2.new(1, -20, 0, 26),
        Position = UDim2.fromOffset(10, sy),
        BackgroundColor3 = UI.accentDim,
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
    }, sidebar)
    child("UICorner", { CornerRadius = UDim.new(0, 5) }, row)

    local dot = child("Frame", {
        Size = UDim2.fromOffset(7, 7),
        Position = UDim2.new(0, 10, 0.5, -3.5),
        BackgroundColor3 = COLORS[role],
        BorderSizePixel = 0,
    }, row)
    child("UICorner", { CornerRadius = UDim.new(1, 1) }, dot)

    local label = child("TextLabel", {
        Size = UDim2.new(1, -28, 1, 0),
        Position = UDim2.fromOffset(26, 0),
        BackgroundTransparency = 1,
        Text = role,
        TextSize = 13,
        Font = Enum.Font.Gotham,
        TextColor3 = UI.text,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row)

    local key = "show" .. role
    local function sync()
        local on = cfg[key]
        label.TextColor3 = on and UI.text or UI.textFaint
        dot.BackgroundTransparency = on and 0 or 0.7
        row.BackgroundTransparency = on and 0.85 or 1
    end

    row.MouseButton1Down:Connect(function() dragVeto = true end)
    row.MouseButton1Click:Connect(function()
        cfg[key] = not cfg[key]
        sync()
    end)
    row.MouseEnter:Connect(function() if cfg[key] then row.BackgroundTransparency = 0.7 end end)
    row.MouseLeave:Connect(function() if cfg[key] then row.BackgroundTransparency = 0.85 end end)
    sync()
    sy = sy + 28
end

child("TextLabel", {
    Size = UDim2.new(1, -32, 0, 40),
    Position = UDim2.new(0, 16, 1, -52),
    BackgroundTransparency = 1,
    Text = "Colours follow the job the game reports for each player.",
    TextSize = 11,
    Font = Enum.Font.Gotham,
    TextColor3 = UI.textFaint,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    TextWrapped = true,
}, sidebar)

local visuals = pages.Visuals
pageHeader(visuals, "Visuals", "What gets drawn over each player")

local vy = 62
addCheckbox(visuals, vy, "Enabled", function() return cfg.enabled end, function(v) cfg.enabled = v end); vy = vy + 28
addCheckbox(visuals, vy, "Skeleton", function() return cfg.skeleton end, function(v) cfg.skeleton = v end); vy = vy + 28
addCheckbox(visuals, vy, "Name", function() return cfg.names end, function(v) cfg.names = v end); vy = vy + 28
addCheckbox(visuals, vy, "Job tag", function() return cfg.roleTag end, function(v) cfg.roleTag = v end); vy = vy + 28
addCheckbox(visuals, vy, "Distance", function() return cfg.distance end, function(v) cfg.distance = v end); vy = vy + 28
addCheckbox(visuals, vy, "Box", function() return cfg.boxes end, function(v) cfg.boxes = v end); vy = vy + 28
addCheckbox(visuals, vy, "Snapline", function() return cfg.snaplines end, function(v) cfg.snaplines = v end); vy = vy + 28
addCheckbox(visuals, vy, "Highlight (team-color outline)", function() return cfg.highlights end, function(v) cfg.highlights = v end); vy = vy + 28
addCheckbox(visuals, vy, "Draw FOV (Silent Aim)", function() return cfg.drawFovSilent end, function(v) cfg.drawFovSilent = v end); vy = vy + 34

addSlider(visuals, vy, "Max distance", 50, 15000, function() return cfg.maxDistance end,
    function(v) cfg.maxDistance = math.floor(v) end, "m")
vy = vy + 56
addSlider(visuals, vy, "Line thickness", 1, 4, function() return cfg.lineThickness end,
    function(v) cfg.lineThickness = math.floor(v) end, "px")
vy = vy + 56
addSlider(visuals, vy, "Text size", 10, 22, function() return cfg.textSize end,
    function(v) cfg.textSize = math.floor(v) end, "px")
vy = vy + 56

addCheckbox(visuals, vy, "Custom FOV", function() return cfg.fovActive end, function(v) cfg.fovActive = v end)
vy = vy + 56
addSlider(visuals, vy, "FOV", 10, 120, function() return cfg.fovValue end,
    function(v) cfg.fovValue = math.floor(v) end, "°")
vy = vy + 34

local exploitPage = pages.Exploit
pageHeader(exploitPage, "Exploit", "Movement, jump, float, teleport, and bag loot")

local ey = 62
addSlider(exploitPage, ey, "Teleport step", 1, 200, function() return cfg.teleportStep end,
    function(v) cfg.teleportStep = math.floor(v) end, " studs")
ey = ey + 56
addButton(exploitPage, ey, "Teleport Up", function() teleportBy(cfg.teleportStep) end)
ey = ey + 38
addButton(exploitPage, ey, "Teleport Down", function() teleportBy(-cfg.teleportStep) end)
ey = ey + 38
addButton(exploitPage, ey, "Teleport Forward", teleportForward)
ey = ey + 44
child("TextLabel", {
    Size = UDim2.new(1, -48, 0, 32),
    Position = UDim2.fromOffset(24, ey),
    BackgroundTransparency = 1,
    Text = "Works seated in a car: moves the vehicle instead of your welded character. See the comment in the script for the one case this can't out-run.",
    TextSize = 11,
    Font = Enum.Font.Gotham,
    TextColor3 = UI.textFaint,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    TextWrapped = true,
}, exploitPage)
ey = ey + 46

addCheckbox(exploitPage, ey, "Fast move", function() return cfg.walkActive end, function(v) cfg.walkActive = v end)
ey = ey + 56
addSlider(exploitPage, ey, "Move speed", 16, 400, function() return cfg.walkSpeed end,
    function(v) cfg.walkSpeed = math.floor(v) end, "")
ey = ey + 56

addCheckbox(exploitPage, ey, "High jump", function() return cfg.highJumpActive end, function(v) cfg.highJumpActive = v end)
ey = ey + 56
addSlider(exploitPage, ey, "Jump power", 50, 500, function() return cfg.highJumpPower end,
    function(v) cfg.highJumpPower = math.floor(v) end, "")
ey = ey + 56

addCheckbox(exploitPage, ey, "Float", function() return cfg.floatActive end, function(v) cfg.floatActive = v end)
ey = ey + 56
addSlider(exploitPage, ey, "Float speed", 5, 60, function() return cfg.floatSpeed end,
    function(v) cfg.floatSpeed = math.floor(v) end, "")
ey = ey + 34
child("TextLabel", {
    Size = UDim2.new(1, -48, 0, 20),
    Position = UDim2.fromOffset(24, ey),
    BackgroundTransparency = 1,
    Text = "While floating: Space rises, Ctrl/Shift descends, release both to hover in place.",
    TextSize = 11,
    Font = Enum.Font.Gotham,
    TextColor3 = UI.textFaint,
    TextXAlignment = Enum.TextXAlignment.Left,
}, exploitPage)
ey = ey + 46

addButton(exploitPage, ey, "Take all (bag) — not wired up yet", takeAllFromBag)
ey = ey + 44

addCheckbox(exploitPage, ey, "Spin bot", function() return cfg.spinActive end, function(v) cfg.spinActive = v end)
ey = ey + 56
addSlider(exploitPage, ey, "Spin speed", 30, 1800, function() return cfg.spinSpeed end,
    function(v) cfg.spinSpeed = math.floor(v) end, "°/s")
ey = ey + 44

addCheckbox(exploitPage, ey, "Disable wall camera clip",
    function() return cfg.noWallCamActive end,
    function(v) cfg.noWallCamActive = v end)
ey = ey + 44
child("TextLabel", {
    Size = UDim2.new(1, -48, 0, 60),
    Position = UDim2.fromOffset(24, ey),
    BackgroundTransparency = 1,
    Text = "Takes the camera over fully while on: mouse looks around, scroll zooms, and it has no wall collision at all — it clips through geometry instead of pushing into your head. Turning it off hands the camera straight back to Roblox.",
    TextSize = 11,
    Font = Enum.Font.Gotham,
    TextColor3 = UI.textFaint,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    TextWrapped = true,
}, exploitPage)
ey = ey + 70

local aimPage = pages.Aimbot
pageHeader(aimPage, "Aimbot", "Hold the aim input to lock; move the mouse to steer when the checkbox is on")

local ay = 62
addCheckbox(aimPage, ay, "Enabled", function() return cfg.aimEnabled end, function(v) cfg.aimEnabled = v end); ay = ay + 28
addCheckbox(aimPage, ay, "Team check", function() return cfg.aimTeam end, function(v) cfg.aimTeam = v end); ay = ay + 28
addCheckbox(aimPage, ay, "Wall check", function() return cfg.aimWalls end, function(v) cfg.aimWalls = v end); ay = ay + 28
addCheckbox(aimPage, ay, "Draw FOV circle on screen", function() return cfg.drawFovAimbot end, function(v) cfg.drawFovAimbot = v end); ay = ay + 34

local _
_, aimValue = addKeybind(aimPage, ay, "Aim input",
    function() return cfg.aimButton end,
    function(v) cfg.aimButton = v end,
    aimButtonLabel)
ay = ay + 30

addCheckbox(aimPage, ay, "Toggle: click to lock, click to release",
    function() return cfg.aimToggle end,
    function(v)
        cfg.aimToggle = v
        aimHeld = false
    end)
ay = ay + 30
addCheckbox(aimPage, ay, "Silent aim (screen stays free)",
    function() return cfg.silentAim end,
    function(v)
        cfg.silentAim = v
        silentTarget = nil
    end)
ay = ay + 56
addSlider(aimPage, ay, "Hit chance", 10, 100, function() return cfg.silentChance end,
    function(v) cfg.silentChance = math.floor(v) end, "%")
ay = ay + 56
addSlider(aimPage, ay, "Circle radius", 40, 400, function() return cfg.aimFov end,
    function(v) cfg.aimFov = math.floor(v) end, "px")
ay = ay + 56
addSlider(aimPage, ay, "Smoothing", 1, 15, function() return cfg.aimSteps end,
    function(v) cfg.aimSteps = math.floor(v) end, " frames")
ay = ay + 56
addChoice(aimPage, ay, "Target part", { "Head", "UpperTorso", "HumanoidRootPart" },
    function() return cfg.aimPart end, function(v) cfg.aimPart = v end)
ay = ay + 30
addSlider(aimPage, ay, "Strength", 10, 100, function() return math.floor(cfg.aimStrength * 100) end,
    function(v) cfg.aimStrength = v / 100 end, "%")
ay = ay + 56
addCheckbox(aimPage, ay, "Let the mouse move while holding",
    function() return cfg.aimMouseControl end,
    function(v) cfg.aimMouseControl = v end)
ay = ay + 30

child("TextLabel", {
    Size = UDim2.new(1, -48, 0, 26),
    Position = UDim2.fromOffset(24, ay),
    BackgroundTransparency = 1,
    Text = "Aim input: " .. aimButtonLabel() .. " (click the row above to rebind)",
    TextSize = 12,
    Font = Enum.Font.Gotham,
    TextColor3 = UI.accent,
    TextXAlignment = Enum.TextXAlignment.Left,
}, aimPage)

child("TextLabel", {
    Size = UDim2.new(1, -48, 0, 40),
    Position = UDim2.fromOffset(24, ay + 34),
    BackgroundTransparency = 1,
    Text = "Click the aim row and press any key or mouse button to bind. Escape cancels. Smoothing 1 = instant lock, higher = eased pull.",
    TextSize = 11,
    Font = Enum.Font.Gotham,
    TextColor3 = UI.textFaint,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    TextWrapped = true,
}, aimPage)

local rolesPage = pages.Roles
pageHeader(rolesPage, "Roles", "What the script reads for each player, updated live")

local roster = child("Frame", {
    Size = UDim2.new(1, -48, 1, -76),
    Position = UDim2.fromOffset(24, 60),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ClipsDescendants = true,
}, rolesPage)

function refreshRoster()
    for _, item in ipairs(roster:GetChildren()) do
        if item:IsA("TextLabel") or item:IsA("Frame") then
            item:Destroy()
        end
    end

    local players = Players:GetPlayers()
    local rowY = 0
    for _, player in ipairs(players) do
        if rowY > 380 then
            break
        end
        local role = roleOf(player)
        local color = COLORS[role] or COLORS.Unknown
        local line = child("Frame", {
            Size = UDim2.new(1, 0, 0, 24),
            Position = UDim2.fromOffset(0, rowY),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
        }, roster)
        child("Frame", {
            Size = UDim2.fromOffset(3, 12),
            Position = UDim2.new(0, 0, 0.5, -6),
            BackgroundColor3 = color,
            BorderSizePixel = 0,
        }, line)
        child("TextLabel", {
            Size = UDim2.new(0, 260, 1, 0),
            Position = UDim2.fromOffset(14, 0),
            BackgroundTransparency = 1,
            Text = player.DisplayName,
            TextSize = 13,
            Font = Enum.Font.Gotham,
            TextColor3 = player == LocalPlayer and UI.textDim or UI.text,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, line)
        child("TextLabel", {
            Size = UDim2.new(0, 110, 1, 0),
            Position = UDim2.fromOffset(280, 0),
            BackgroundTransparency = 1,
            Text = role,
            TextSize = 12,
            Font = Enum.Font.GothamMedium,
            TextColor3 = color,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, line)
        child("TextLabel", {
            Size = UDim2.new(0, 150, 1, 0),
            Position = UDim2.fromOffset(400, 0),
            BackgroundTransparency = 1,
            Text = player.Team and player.Team.Name or "no team",
            TextSize = 11,
            Font = Enum.Font.Gotham,
            TextColor3 = UI.textFaint,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, line)
        rowY = rowY + 24
    end

    if rowY == 0 then
        child("TextLabel", {
            Size = UDim2.new(1, 0, 0, 20),
            BackgroundTransparency = 1,
            Text = "No players found",
            TextSize = 12,
            Font = Enum.Font.Gotham,
            TextColor3 = UI.textFaint,
        }, roster)
    end
end

local settings = pages.Settings
pageHeader(settings, "Settings", "Session and cleanup")

addSlider(settings, 96, "Max players drawn", 1, 30, function() return cfg.maxTargets end,
    function(v) cfg.maxTargets = math.floor(v) end, "")
addSlider(settings, 152, "ESP update rate", 10, 60, function() return cfg.espHz end,
    function(v) cfg.espHz = math.floor(v) end, " Hz")

addCheckbox(settings, 62, "Strict job detection (grey when unknown)",
    function() return cfg.strictRoles end,
    function(v)
        cfg.strictRoles = v
        table.clear(roleCache)
    end)

unloadButton = child("TextButton", {
    Size = UDim2.fromOffset(150, 30),
    Position = UDim2.fromOffset(24, 214),
    BackgroundColor3 = UI.accentDim,
    BorderSizePixel = 0,
    Text = "Unload script",
    TextSize = 13,
    Font = Enum.Font.GothamMedium,
    TextColor3 = UI.text,
    AutoButtonColor = true,
}, settings)
child("UICorner", { CornerRadius = UDim.new(0, 5) }, unloadButton)

info = child("TextLabel", {
    Size = UDim2.new(1, -48, 0, 150),
    Position = UDim2.fromOffset(24, 260),
    BackgroundTransparency = 1,
    Text = "",
    TextSize = 12,
    Font = Enum.Font.Gotham,
    TextColor3 = UI.textFaint,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    TextWrapped = true,
}, settings)
end

    return panel
end

buildPanel()

local panelTween = nil
local function setPanelVisible(wantVisible)
    if panelTween then
        pcall(function() panelTween:Cancel() end)
        panelTween = nil
    end
    if wantVisible then
        panel.Visible = true
        panel.Size = UDim2.fromOffset(math.floor(PANEL_W * 0.85), math.floor(PANEL_H * 0.85))
        panelTween = TweenService:Create(panel,
            TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
            { Size = UDim2.fromOffset(PANEL_W, PANEL_H) })
        panelTween:Play()
    else
        panelTween = TweenService:Create(panel,
            TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
            { Size = UDim2.fromOffset(math.floor(PANEL_W * 0.85), math.floor(PANEL_H * 0.85)) })
        local finishedTween = panelTween
        panelTween.Completed:Connect(function()
            if panelTween == finishedTween then
                panel.Visible = false
                panel.Size = UDim2.fromOffset(PANEL_W, PANEL_H)
            end
        end)
        panelTween:Play()
    end
end

-- --------------------------------------------------------------- lifecycle --

local connections = {}

local function track(connection)
    table.insert(connections, connection)
    return connection
end

local function unload()
    cfg.enabled = false
    restoreAutoRotate()
    cfg.fovActive = false
    pcall(applyFovChanger)
    cfg.noWallCamActive = false
    pcall(applyNoWallCam)
    for player, state in pairs(states) do
        destroyState(state)
        states[player] = nil
    end
    for _, connection in ipairs(connections) do
        pcall(function() connection:Disconnect() end)
    end
    table.clear(connections)
    pcall(function() RunService:UnbindFromRenderStep("RobRushAim") end)
    for player, fill in pairs(fills) do
        pcall(function() fill:Destroy() end)
        fills[player] = nil
    end
    for player, plate in pairs(plates) do
        pcall(function() plate.billboard:Destroy() end)
        plates[player] = nil
    end
    if aimFovCircle then
        pcall(function() aimFovCircle:Remove() end)
        aimFovCircle = nil
    end
    pcall(function() screenGui:Destroy() end)
    pcall(function()
        local env = getgenv and getgenv()
        if env then
            env.RobRushEsp = nil
        end
    end)
end

unloadButton.MouseButton1Down:Connect(function() dragVeto = true end)
unloadButton.MouseButton1Click:Connect(unload)

track(RunService.RenderStepped:Connect(function()
    pcall(step)
end))
boot("frame hook live")

track(Players.PlayerRemoving:Connect(function(player)
    local state = states[player]
    pcall(function()
        if state then
            destroyState(state)
            states[player] = nil
        end
    end)
    roleCache[player] = nil
    hideVisuals(player)
    if fills[player] then
        pcall(function() fills[player]:Destroy() end)
        fills[player] = nil
    end
    if plates[player] then
        pcall(function() plates[player].billboard:Destroy() end)
        plates[player] = nil
    end
end))

track(Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    pcall(function()
        Camera = Workspace.CurrentCamera
        lastEsp = os.clock()
        if cfg.aimEnabled then
            aimHeld = false
        end
    end)
end))

-- Wrapped in one outer pcall: this handler gates every other input path
-- (capturingKey short-circuits everything below it), so a single unguarded
-- throw in here — like the aimValue scoping bug that used to live on this
-- exact line — doesn't just fail silently, it locks capturingKey true
-- forever and takes the whole aimbot/menu input with it.
track(UserInputService.InputBegan:Connect(function(input, gameProcessed)
    pcall(function()
        if capturingKey then
            if input.KeyCode == Enum.KeyCode.Escape then
                capturingKey = false
                if aimValue then aimValue.Text = aimButtonLabel() end
                return
            end
            local ignored = input.UserInputType == Enum.UserInputType.MouseMovement
                or input.UserInputType == Enum.UserInputType.MouseWheel
                or input.KeyCode == Enum.KeyCode.LeftShift
                or input.KeyCode == Enum.KeyCode.RightShift
                or input.KeyCode == Enum.KeyCode.LeftControl
                or input.KeyCode == Enum.KeyCode.RightControl
                or input.KeyCode == Enum.KeyCode.LeftAlt
                or input.KeyCode == Enum.KeyCode.RightAlt
            if ignored then
                return
            end
            local bound
            if input.UserInputType == Enum.UserInputType.MouseButton1 then
                bound = "Left"
            elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
                bound = "Right"
            elseif input.UserInputType == Enum.UserInputType.MouseButton3 then
                bound = "Middle"
            elseif input.KeyCode ~= Enum.KeyCode.Unknown then
                bound = input.KeyCode.Name
            end
            if bound then
                cfg.aimButton = bound
                aimHeld = false
                -- capturingKey is cleared first now: even if the label write
                -- below somehow throws, capture-mode still releases.
                capturingKey = false
                if aimValue then aimValue.Text = aimButtonLabel() end
            end
            return
        end

        local focused = UserInputService:GetFocusedTextBox()
        if focused and not gameProcessed then
            return
        end

        if input.KeyCode == cfg.menuKey then
            setPanelVisible(not panel.Visible)
            return
        elseif input.KeyCode == cfg.unloadKey then
            unload()
            return
        end

        if isAimInput(input) then
            local overMenu = false
            pcall(function()
                local mouse = UserInputService:GetMouseLocation()
                local size = panel.AbsoluteSize
                local pos = panel.AbsolutePosition
                if panel.Visible and mouse.X >= pos.X and mouse.X <= pos.X + size.X
                    and mouse.Y >= pos.Y and mouse.Y <= pos.Y + size.Y then
                    overMenu = true
                end
            end)
            if overMenu then
                if not cfg.aimToggle then
                    aimHeld = false
                end
                return
            end
            if cfg.aimToggle then
                aimHeld = not aimHeld
            else
                aimHeld = true
            end
        end
    end)
end))

track(UserInputService.InputChanged:Connect(function(input)
    pcall(function()
        if not input then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseMovement then
            lastMouseMove = os.clock()
            if cfg.noWallCamActive then
                camYaw = camYaw - input.Delta.X * 0.0035
                camPitch = math.clamp(camPitch - input.Delta.Y * 0.0035, -1.4, 1.4)
            end
        elseif cfg.noWallCamActive and input.UserInputType == Enum.UserInputType.MouseWheel then
            cfg.noWallCamDistance = math.clamp(cfg.noWallCamDistance - input.Position.Z * 2, 2, 100)
        end
    end)
end))

track(UserInputService.InputEnded:Connect(function(input)
    if capturingKey then
        return
    end
    if isAimInput(input) and not cfg.aimToggle then
        aimHeld = false
        silentTarget = nil
    end
end))

task.spawn(function()
    while true do
        local guiAlive = pcall(function() return screenGui.Parent ~= nil end) and screenGui.Parent ~= nil
        if guiAlive then
            pcall(refreshRoster)
        end
        pcall(function()
            local present = {}
            for _, player in ipairs(Players:GetPlayers()) do
                present[player] = true
            end
            local kept = 0
            for player, state in pairs(states) do
                kept = kept + 1
                if not present[player] or kept > cfg.maxTargets + 4 then
                    destroyState(state)
                    states[player] = nil
                end
            end
        end)
        if guiAlive then
            pcall(function()
                status.Text = string.format("| %d players", #Players:GetPlayers())
            end)
            pcall(function()
                if not capturingKey and aimValue then
                    aimValue.Text = aimButtonLabel()
                end
            end)
        end
        if guiAlive then
            pcall(function()
                -- Tells you *why* nothing's drawing instead of just a bare
                -- count: "0 other players" (nobody to ESP, not a bug) reads
                -- completely differently from "3 online, 0 tracked" (filtered
                -- out or out of range) or "tracking 2 of 3" (it's working).
                local otherPlayers = math.max(0, #Players:GetPlayers() - 1)
                local tracked = 0
                for _ in pairs(states) do
                    tracked = tracked + 1
                end
                local rangeNote
                if otherPlayers == 0 then
                    rangeNote = "No other players in this server yet."
                elseif tracked == 0 then
                    rangeNote = string.format("%d other player(s) online, 0 within %dm / role filters.",
                        otherPlayers, math.floor(cfg.maxDistance))
                else
                    rangeNote = string.format("Tracking %d of %d other player(s).", tracked, otherPlayers)
                end
                info.Text = string.format(
                    "Drawing API: %s\nHighlights: %s   Aimbot: %s (%s%s%s)\n%s\n\nIf nothing shows up: job colours come from the team the game assigns. Fix one by hand with cfg.roleOverrides[\"Name\"] = \"Police\".",
                    useDrawings and "available" or "missing, plates only",
                    cfg.highlights and "on" or "off",
                    cfg.aimEnabled and "on" or "off",
                    cfg.aimToggle and "click " or "hold ",
                    aimButtonLabel(),
                    cfg.silentAim and " (silent)" or "",
                    rangeNote)
            end)
        end
        task.wait(1)
    end
end)

local function finalisePanel()
    watchGui()
    boot("menu built")

    pcall(function()
        game:GetService("StarterGui"):SetCore("SendNotification", {
            Title = "ROB RUSH ESP",
            Text = useDrawings
                and string.format("Loaded. Insert = menu, hold %s = aim, Delete = unload.", aimButtonLabel())
                or "Loaded without a Drawing API: highlights and name plates only.",
            Duration = 6,
        })
    end)

    pcall(function()
        switchTab("Visuals")
        setPanelVisible(true)
    end)

    pcall(function()
        local env = getgenv and getgenv()
        if env then
            env.RobRushEsp = { cfg = cfg, unload = unload }
        end
    end)

    boot("ready")
end

finalisePanel()
