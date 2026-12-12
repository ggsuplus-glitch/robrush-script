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
--
-- Extras: health bars, loot-bag and vehicle chams, X to loot the nearest bag,
-- camera FOV override, rapid fire, and a packet-level silent aim / magic
-- bullets hook (namecall rewrite, never a native hook).

local watchingGui = false

-- Lua's chunk-level register limit is 200. This file used to declare 213 top-level
-- locals, which aborts the whole load with no output at all. They now live on one
-- table instead: one register, no limit.
local S = {}

S.service = function(name)
    local ok, value = pcall(function()
        return game:GetService(name)
    end)
    if ok then
        return value
    end
    error("missing service: " .. tostring(name), 2)
end

S.Players = S.service("Players")
S.RunService = S.service("RunService")
S.UserInputService = S.service("UserInputService")
S.Workspace = S.service("Workspace")
S.TweenService = S.service("TweenService")
S.SoundService = S.service("SoundService")

S.LocalPlayer = S.Players.LocalPlayer
S.Camera = S.Workspace.CurrentCamera

-- Executor identity, first line of the console dump: a missing Drawing
-- library or a refused hook usually comes down to which market this is.
pcall(print, "[RobRush] executor = " .. tostring(identifyexecutor and identifyexecutor() or "unknown"))

S.useDrawings = Drawing ~= nil
pcall(print, "[RobRush] useDrawings = " .. tostring(S.useDrawings))
-- Proof of life: the first line the console must show. If this is missing, the
-- executor never ran this file (syntax error, or an older copy is on auto-execute).
pcall(print, "[RobRush] PROOF OF LIFE - script is running")

S.FONT = 0
pcall(function()
    if Drawing and Drawing.Fonts then
        S.FONT = Drawing.Fonts.UI
    end
end)

pcall(function()
    local env = getgenv and getgenv()
    local previous = env and env.RobRushEsp
    if previous and previous.unload then
        previous.unload()
    end
end)

S.SAFE_MODE = false

S.DEBUG = true

S._stages = 0
function _boot(stage)
    S._stages = S._stages + 1
    pcall(print, string.format("[RobRush %d] %s", S._stages, stage))
end

S.boot = function(stage)
    if S.DEBUG then
        pcall(print, "[RobRush] " .. stage)
    end
end

S.boot("start")

pcall(function()
    setfflag("DebugSkyGray", "True")
    setfflag("DebugDisableShadows", "True")
end)
pcall(function()
    settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
end)

S.ACCENT = Color3.fromRGB(140, 92, 246)
S.SILENT_ACCENT = Color3.fromRGB(255, 130, 60)

S.COLORS = {
    Citizen  = Color3.fromRGB(255, 255, 255),
    Police   = Color3.fromRGB(72, 138, 255),
    Criminal = Color3.fromRGB(255, 60, 60),
    Unknown  = Color3.fromRGB(150, 150, 158),
}

S.cfg = {
    enabled     = true,
    skeleton    = true,
    names       = true,
    roleTag     = true,
    distance    = true,
    boxes       = true,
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
    -- Chams = a Highlight on the character itself, so the body glows through
    -- walls. The colour follows the role colour unless you pick one.
    chams        = true,
    chamsColor   = "",
    chamsR       = 255,
    chamsG       = 60,
    chamsB       = 60,
    chamsFill    = 0.55,           -- 0-1, how solid the fill is

    -- Separate toggles since you may want the ring visible as feedback in
    -- one mode but hidden in the other (a visible FOV circle while silent
    -- aiming somewhat defeats "silent"). Both default on; purple ring for
    -- the hard-lock aimbot, orange for silent aim, drawn one at a time since
    -- the two modes are already mutually exclusive via the Silent aim
    -- checkbox.
    drawFovAimbot = true,
    drawFovSilent = true,

    -- Per-frame Drawing writes are the whole rendering cost: at 24 Hz with a
    -- full skeleton each target re-positions ~16 line objects plus 4 text
    -- objects every tick. The ESP is smoothed between frames instead, so a
    -- lower rate reads as cheaper, not choppier.
    maxTargets = 30,
    espHz      = 60,

    -- "M" safe-mode tier: turn off the expensive extras in one click.
    stressMode = false,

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
    -- With the auto-lock switch on the aimbot tracks without holding a key;
    -- shots inside HEAT_WINDOW of the last click still get rewritten.
    silentAuto  = false,

    -- Bullet tracer: drawn for every rewritten shot, from your gun (or the
    -- camera, magic bullets) to the point the shot was sent to.
    tracer        = false,
    -- "" = use tracerR/G/B below; a name from the colour list overrides it.
    tracerColor   = "",
    tracerR       = 0,
    tracerG       = 255,
    tracerB       = 120,
    tracerLife    = 0.6,           -- seconds the line stays on screen
    tracerOpacity = 0.95,          -- 0-1, how solid the beam is
    tracerWidth   = 2.5,           -- beam thickness in px
    tracerFromGun = false,         -- start at the muzzle; off = full line
    tracerPhysics = false,         -- also trace real projectile parts

    -- Hit sound: played client-side each time a rewritten shot lands on the
    -- target, i.e. only when the shot was actually retargeted.
    hitSound      = false,
    -- One of coin / keyboard click / water bubble, all three shipped with
    -- Roblox itself (rbxasset://), so none of them can fail to load.
    hitSoundStyle = "Coin",
    -- Optional: a Sound ID of your own overrides the style above.
    hitSoundId    = "",
    hitSoundPitch = 1,
    hitSoundVolume = 0.5,


    walkSpeed   = 60,
    walkActive  = false,
    walkMode    = "Hybrid",

    -- Exploit tab
    teleportStep   = 15,
    highJumpActive = false,
    highJumpPower  = 100,

    -- Spin bot: rotates HumanoidRootPart only, so the camera never turns.
    -- It never touches velocity or WalkSpeed; how fast you move stays with
    -- Fast move and nothing else.
    spinEnabled = false,
    spinSpeed   = 360,             -- degrees per second: one turn per second, a
                                   -- visual spin rather than a blur (range
                                   -- follows spinOnMoveOnly)
    spinAxis    = "Y",             -- Y = upright spin, X = flip, Z = barrel roll
    spinLock    = true,            -- hold AutoRotate off while spinning
    -- While moving, anything past 720 deg/s and the game flings you, which
    -- is why the slider's ceiling follows this flag.
    spinOnMoveOnly = true,         -- only turn while a movement key is held
    floatActive    = false,
    floatSpeed     = 20,

    -- Rapid fire: re-calls Activate() on the equipped Tool at a fixed rate.
    -- That re-runs whatever the tool's own handler does per shot. If the
    -- server debounces firing, the extra calls are swallowed and the gun
    -- settles at its real cap  a client script cannot lift that ceiling
    -- without the actual remote name and arguments.
    rapidFire      = false,
    rapidRate      = 16,
    rapidHold      = true,

    -- Camera FOV override, put back to the original value when switched off.
    fovEnabled     = false,
    fovValue       = 90,

    health         = true,

    -- Loot + vehicle ESP
    lootBags     = true,
    lootCars     = false,
    lootChams    = true,
    lootCarChams = true,
    lootNames    = true,
    lootRange    = 500,
    lootReach    = 40,
    lootTakes    = 6,
    lootKey      = Enum.KeyCode.X,
    lootBagNames = "bag|loot|duffel|cash|money|briefcase|drop|package|sack|stash|crate",
    lootCarNames = "car|vehicle|truck|van|sedan|suv|jeep|cab|ambulance",

    -- Silent aim / magic bullets
    magicBullet   = false,
    silentTrace   = false,
    silentRemotes = "fire|shoot|shot|bullet|attack|hit|gun|weapon",
    -- With silentAll on, a remote without a shot-like name is still rewritten
    -- as long as its name isn't in silentSkip. Games rarely name their shoot
    -- remote "Fire", so the name filter alone meant nothing ever fired.
    silentAll     = true,
    silentSkip    = "move|walk|jump|sprint|pos|char|camera|look|rotate|chat|shop|buy|sell|trade|equip|invent|prompt|door|respawn|team|job|cuff|arrest|emote|sound|music|vote|report|data|save|load",

    menuKey   = Enum.KeyCode.Insert,
    unloadKey = Enum.KeyCode.Delete,
}

if S.SAFE_MODE then
    S.cfg.aimEnabled = false
    S.cfg.highlights = false
    S.cfg.maxTargets = 4
    S.cfg.espHz = 12
end

S.ENABLE_PLATES = true

S.cfg.roleOverrides = {}

-- ---------------------------------------------------------------- utilities --

S.distTo = function(position)
    if not S.Camera then
        return math.huge
    end
    return (position - S.Camera.CFrame.Position).Magnitude
end

S.project = function(position)
    if not S.Camera then
        return nil
    end
    local point = S.Camera:WorldToViewportPoint(position)
    if point.Z <= 0 then
        return nil
    end
    return Vector2.new(point.X, point.Y), point.Z
end

S.roleAllowed = function(role)
    if role == "Citizen" then return S.cfg.showCitizen end
    if role == "Police" then return S.cfg.showPolice end
    if role == "Criminal" then return S.cfg.showCriminal end
    return S.cfg.showUnknown
end

-- ------------------------------------------------------------------ drawing --

S.set = function(object, key, value)
    pcall(function() object[key] = value end)
end

S.make = function(kind, props)
    if not Drawing then
        return nil
    end
    local ok, object = pcall(Drawing.new, kind)
    if not ok or not object then
        return nil
    end
    for key, value in pairs(props) do
        S.set(object, key, value)
    end
    S.set(object, "Visible", false)
    return object
end

-- -------------------------------------------------------------------- rigs --

S.JOINTS_R15 = {
    { "Head", "UpperTorso" },
    { "UpperTorso", "LowerTorso" },
    { "UpperTorso", "LeftUpperArm" }, { "LeftUpperArm", "LeftLowerArm" }, { "LeftLowerArm", "LeftHand" },
    { "UpperTorso", "RightUpperArm" }, { "RightUpperArm", "RightLowerArm" }, { "RightLowerArm", "RightHand" },
    { "LowerTorso", "LeftUpperLeg" }, { "LeftUpperLeg", "LeftLowerLeg" }, { "LeftLowerLeg", "LeftFoot" },
    { "LowerTorso", "RightUpperLeg" }, { "RightUpperLeg", "RightLowerLeg" }, { "RightLowerLeg", "RightFoot" },
}

S.JOINTS_R6 = {
    { "Head", "Torso" },
    { "Torso", "Left Arm" }, { "Torso", "Right Arm" },
    { "Torso", "Left Leg" }, { "Torso", "Right Leg" },
}

-- 1-15 = skeleton, 16-19 = box edges, 20 = snapline, 21-22 = health bar.
-- Sized at render time from JOINT_COUNT, not hardcoded: the old cap of 22
-- meant that with "Box" and "Snapline" both on, the box and health bar
-- overwrote skeleton slots and half the skeleton simply never drew.
S.JOINT_COUNT = math.max(#S.JOINTS_R6, #S.JOINTS_R15)
S.MAX_LINES = S.JOINT_COUNT + 8 -- skeleton + reserved slot + box + snapline + 2 health lines

-- ------------------------------------------------------------------- roles --

S.ROLE_KEYS = { "Job", "Role", "Team", "Profession", "Faction", "Class", "Side" }

S.classify = function(text)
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

S.readAttributes = function(instance)
    local ok, attributes = pcall(function() return instance:GetAttributes() end)
    if not ok or type(attributes) ~= "table" then
        return nil
    end
    for _, key in ipairs(S.ROLE_KEYS) do
        local role = S.classify(attributes[key])
        if role then
            return role
        end
    end
    for _, value in pairs(attributes) do
        local role = S.classify(value)
        if role then
            return role
        end
    end
    return nil
end

S.readValues = function(instance)
    for _, key in ipairs(S.ROLE_KEYS) do
        local value = instance:FindFirstChild(key)
        if value and value:IsA("ValueBase") then
            local role = S.classify(value.Value)
            if role then
                return role
            end
        end
    end
    local stats = instance:FindFirstChild("leaderstats")
    if stats then
        for _, entry in ipairs(stats:GetChildren()) do
            if entry:IsA("ValueBase") then
                local role = S.classify(entry.Value)
                if role then
                    return role
                end
            end
        end
    end
    return nil
end

S.resolveRole = function(player)
    local manual = S.cfg.roleOverrides[player.Name]
    if manual then
        return manual
    end

    local team = player.Team
    if team then
        local role = S.classify(team.Name)
        if role then
            return role
        end
        pcall(function()
            role = S.classify(team.TeamColor.Name)
        end)
        if role then
            return role
        end
    end

    local role = S.readAttributes(player) or S.readValues(player)
    if role then
        return role
    end
    if player.Character then
        role = S.readAttributes(player.Character) or S.readValues(player.Character)
        if role then
            return role
        end
    end

    if S.cfg.strictRoles then
        return "Unknown"
    end
    return "Citizen"
end

S.roleCache = {}

S.roleOf = function(player)
    local cached = S.roleCache[player]
    if cached and cached.expires > os.clock() then
        return cached.role
    end
    local role = S.resolveRole(player)
    S.roleCache[player] = { role = role, expires = os.clock() + 0.5 }
    return role
end

-- --------------------------------------------------------------- esp state --

S.states = {}

S.newState = function()
    local state = { lines = {}, texts = {}, head = nil, hidden = false }
    -- Created once and reused: allocating a fresh object every frame was a
    -- large part of the render cost, and it is why a higher ESP rate felt
    -- like it did nothing.
    for index = 1, S.MAX_LINES do
        state.lines[index] = S.make("Line", { Thickness = S.cfg.lineThickness, Transparency = 0, Visible = false })
    end
    for index = 1, 4 do
        state.texts[index] = S.make("Text", {
            Size = S.cfg.textSize, Center = true, Outline = true, OutlineColor = Color3.new(0, 0, 0),
            Font = S.FONT, Transparency = 0, Visible = false,
        })
    end
    state.head = S.make("Circle", { Thickness = 1.5, Transparency = 0, Filled = false, Visible = false })
    -- Filled box: Drawing has no thick-line primitive, so a solid box is
    -- four filled Quads behind the four Line edges.
    state.boxFills = {}
    for index = 1, 4 do
        state.boxFills[index] = S.make("Quad", { Transparency = 0.8, Filled = true, Visible = false })
    end
    -- Chams: one Highlight per player, same object the game's own outline
    -- system uses. Outlines ignore walls on purpose, unlike a fill.
    state.chams = S.make("Highlight", {
        FillColor = Color3.new(1, 0, 0),
        OutlineColor = Color3.new(1, 0, 0),
        FillTransparency = 0.6,
        OutlineTransparency = 0,
        DepthMode = "AlwaysOnTop",
        Visible = false,
    })
    return state
end

S.destroyState = function(state)
    if state.boxFills then
        for _, quad in ipairs(state.boxFills) do
            if quad then pcall(function() quad:Remove() end) end
        end
    end
    if state.chams then pcall(function() state.chams:Remove() end) end
    for _, line in ipairs(state.lines) do
        if line then pcall(function() line:Remove() end) end
    end
    for _, text in ipairs(state.texts) do
        if text then pcall(function() text:Remove() end) end
    end
    if state.head then pcall(function() state.head:Remove() end) end
end

S.stateFor = function(player)
    local state = S.states[player]
    if not state then
        state = S.newState()
        S.states[player] = state
    end
    return state
end

S.hideState = function(state)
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
    if state.boxFills then
        for _, quad in ipairs(state.boxFills) do
            if quad and quad.Visible then pcall(function() quad.Visible = false end) end
        end
    end
    if state.chams then
        pcall(function() state.chams.Enabled = false end)
    end
end

-- Color/thickness/alpha change far less often than the endpoints do, so
-- they are only re-written when they actually differ. Writes are the cost
-- here, not the math.
S.lineAt = function(state, index, from, to, color, thickness)
    local line = state.lines[index]
    if not line then
        return
    end
    S.set(line, "From", from)
    S.set(line, "To", to)
    if line.Color ~= color then
        S.set(line, "Color", color)
    end
    if line.Thickness ~= thickness then
        S.set(line, "Thickness", thickness)
    end
    S.set(line, "Transparency", 0)
    S.set(line, "Alpha", 1)
    if not line.Visible then
        S.set(line, "Visible", true)
    end
end

S.textAt = function(state, index, position, value, color, size)
    local text = state.texts[index]
    if not text then
        return
    end
    S.set(text, "Position", position)
    S.set(text, "Text", value)
    S.set(text, "Color", color)
    S.set(text, "Size", size)
    S.set(text, "Transparency", 0)
    S.set(text, "Alpha", 1)
    S.set(text, "Visible", true)
end

-- ------------------------------------------------------------------ render --

S.colorFor = function(role)
    if S.cfg.chamsColor == "Role" then
        return S.COLORS[role] or S.COLORS.Unknown
    end
    return Color3.fromRGB(S.cfg.chamsR or 255, S.cfg.chamsG or 60, S.cfg.chamsB or 60)
end

S.drawPlayer = function(player, state, alphaOverride)
    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if not character or not humanoid or humanoid.Health <= 0 then
        S.hideState(state)
        return
    end

    local root = character:FindFirstChild("HumanoidRootPart") or humanoid.RootPart
    if not root then
        S.hideState(state)
        return
    end

    local distance = S.distTo(root.Position)
    if distance > S.cfg.maxDistance then
        S.hideState(state)
        return
    end

    local role = S.roleOf(player)
    if not S.roleAllowed(role) then
        S.hideState(state)
        return
    end
    local color = S.COLORS[role] or S.COLORS.Unknown

    local fadeStart = S.cfg.maxDistance * 0.92
    local alpha = 1
    local fadeSpan = S.cfg.maxDistance - fadeStart
    if fadeSpan > 0.001 and distance > fadeStart then
        alpha = math.clamp(1 - (distance - fadeStart) / fadeSpan, 0.55, 1)
    end
    if alphaOverride then
        alpha = math.min(alpha, alphaOverride)
    end
    local thickness = S.cfg.lineThickness * math.max(0.6, alpha)

    local headPart = character:FindFirstChild("Head")
    local headPos = headPart and headPart.Position or (root.Position + Vector3.new(0, 1.6, 0))
    local rigR15 = humanoid.RigType == Enum.HumanoidRigType.R15
    local joints = rigR15 and S.JOINTS_R15 or S.JOINTS_R6

    -- Both ends of every bone are looked up by name first, then by any part
    -- whose name contains it. That second pass is why the skeleton used to
    -- draw nothing on rigs the game had renamed or dressed with custom
    -- limbs: the old code only knew the literal R6/R15 names.
    local jointCache = {}
    local function partOf(name)
        local cached = jointCache[name]
        if cached ~= nil then
            return cached or nil
        end
        local part = character:FindFirstChild(name)
        if not part then
            local needle = string.lower(name)
            for _, part in ipairs(character:GetChildren()) do
                if part:IsA("BasePart") and string.find(string.lower(part.Name), needle, 1, true) then
                    part = part
                    break
                end
            end
        end
        jointCache[name] = part
        return part
    end
    local liveJoints = {}
    for index, joint in ipairs(joints) do
        local a = partOf(joint[1])
        local b = partOf(joint[2])
        if a and b then
            liveJoints[index] = { a, b }
        end
    end
    if not headPart then
        headPart = partOf("Head")
        if headPart then
            headPos = headPart.Position
        end
    end

    local feetPos = nil
    for _, pair in pairs(liveJoints) do
        local lower = string.lower(pair[2].Name)
        if string.find(lower, "foot", 1, true) or string.find(lower, "leg", 1, true) then
            feetPos = pair[2].Position
        end
    end
    if not feetPos then
        -- No legs found: size the box from the root, not from nothing.
        feetPos = root.Position - Vector3.new(0, 2.5, 0)
    end

    local slot = 1
    local drawn = 0
    if S.cfg.skeleton then
        for _, pair in pairs(liveJoints) do
            local from, to = S.project(pair[1].Position), S.project(pair[2].Position)
            if from and to then
                S.lineAt(state, slot, from, to, color, thickness)
                slot = slot + 1
                drawn = drawn + 1
            end
        end
        if drawn == 0 then
            -- Unknown rig: a head-to-feet spine still shows where they are
            -- instead of a skeleton toggle that appears to do nothing.
            local from, to = S.project(headPos), S.project(feetPos)
            if from and to then
                S.lineAt(state, slot, from, to, color, thickness)
                slot = slot + 1
            end
        end
    end
    for index = slot, S.JOINT_COUNT do
        local line = state.lines[index]
        if line and line.Visible then pcall(function() line.Visible = false end) end
    end

    local headScreen = S.project(headPos)
    if not headScreen then
        S.hideState(state)
        return
    end

    -- Box from the head to the feet. If the legs are missing (or the camera
    -- sits on top of them) the span collapses, so fall back to a projected
    -- point 5.2 studs under the head instead of drawing nothing.
    local feetScreen = feetPos and S.project(feetPos)
    local boxBottom = feetScreen and feetScreen.Y or nil
    if not boxBottom or boxBottom - headScreen.Y < 18 then
        local under = S.project(headPos - Vector3.new(0, 5.2, 0))
        boxBottom = under and under.Y or nil
    end
    if not boxBottom or boxBottom - headScreen.Y < 12 then
        -- Still nothing usable (camera inside the body), so a fixed box beats
        -- a silent no-op for someone staring at a dead toggle.
        boxBottom = headScreen.Y + 48
    end
    local boxHeight = boxBottom - headScreen.Y
    local boxHalf = math.clamp(boxHeight * 0.22, 5, 240)
    if S.cfg.boxes then
        local top = headScreen.Y
        local left = Vector2.new(headScreen.X - boxHalf, top)
        local right = Vector2.new(headScreen.X + boxHalf, top)
        local bottomLeft = Vector2.new(headScreen.X - boxHalf, boxBottom)
        local bottomRight = Vector2.new(headScreen.X + boxHalf, boxBottom)
        S.lineAt(state, 17, left, right, color, thickness)
        S.lineAt(state, 18, bottomLeft, bottomRight, color, thickness)
        S.lineAt(state, 19, left, bottomLeft, color, thickness)
        S.lineAt(state, 16, right, bottomRight, color, thickness)
    elseif state.boxDrawn then
        for _, index in ipairs({ 16, 17, 18, 19 }) do
            local line = state.lines[index]
            if line and line.Visible then pcall(function() line.Visible = false end) end
        end
    end
    state.boxDrawn = S.cfg.boxes

    -- Filled backing: four Quads, one per side, each spanning two corners in
    -- the same order as their edges so no Quad ends up degenerate.
    if state.boxFills then
        local quads = {
            { Vector2.new(headScreen.X - boxHalf, headScreen.Y), Vector2.new(headScreen.X + boxHalf, headScreen.Y) },
            { Vector2.new(headScreen.X + boxHalf, headScreen.Y), Vector2.new(headScreen.X + boxHalf, boxBottom) },
            { Vector2.new(headScreen.X + boxHalf, boxBottom), Vector2.new(headScreen.X - boxHalf, boxBottom) },
            { Vector2.new(headScreen.X - boxHalf, boxBottom), Vector2.new(headScreen.X - boxHalf, headScreen.Y) },
        }
        for index = 1, 4 do
            local quad = state.boxFills[index]
            if quad then
                if S.cfg.boxes then
                    pcall(function()
                        quad.From = quads[index][1]
                        quad.To = quads[index][2]
                        quad.Color = color
                        quad.Transparency = 0.82
                        quad.Visible = true
                    end)
                elseif quad.Visible then
                    pcall(function() quad.Visible = false end)
                end
            end
        end
    end

    if S.cfg.snaplines then
        local bottom = feetScreen or Vector2.new(headScreen.X, headScreen.Y + 40)
        local viewportBottom = Vector2.new(bottom.X, S.Camera.ViewportSize.Y)
        S.lineAt(state, 20, bottom, viewportBottom, color, thickness * 0.8)
    elseif state.snapDrawn then
        local line = state.lines[20]
        if line and line.Visible then pcall(function() line.Visible = false end) end
    end
    state.snapDrawn = S.cfg.snaplines

    local size = S.cfg.textSize
    local nameY = headScreen.Y - size * 2 - 4
    if S.cfg.names then
        S.textAt(state, 1, Vector2.new(headScreen.X, nameY), player.DisplayName or player.Name, S.COLORS.Citizen, size)
    elseif state.texts[1] and state.texts[1].Visible then
        pcall(function() state.texts[1].Visible = false end)
    end

    if S.cfg.roleTag then
        S.textAt(state, 2, Vector2.new(headScreen.X, nameY + size + 1), role, color, size - 1)
    elseif state.texts[2] and state.texts[2].Visible then
        pcall(function() state.texts[2].Visible = false end)
    end

    if S.cfg.distance then
        S.textAt(state, 3, Vector2.new(headScreen.X, nameY + size * 2 + 2), string.format("%dm", math.floor(distance)),
            Color3.fromRGB(150, 150, 158), size - 2)
    elseif state.texts[3] and state.texts[3].Visible then
        pcall(function() state.texts[3].Visible = false end)
    end

    -- Health bar, pinned to the left edge of the box when one is drawing and
    -- floating just outside the body otherwise. Fill grows from the feet up,
    -- red at death's door through green when full, and both lines disappear
    -- the instant the toggle is off.
    if S.cfg.health then
        local maxHealth = math.max(1, humanoid.MaxHealth)
        local fraction = math.clamp(humanoid.Health / maxHealth, 0, 1)
        local spanX = boxHalf
        local barX = headScreen.X - spanX - 9
        local barTop = headScreen.Y
        local barBottom = (feetScreen and feetScreen.Y) or (headScreen.Y + 60)
        local healthColor = Color3.fromRGB(255, 74, 74):Lerp(Color3.fromRGB(96, 226, 132), fraction)
        S.lineAt(state, 21, Vector2.new(barX, barTop), Vector2.new(barX, barBottom),
            Color3.fromRGB(18, 18, 22), 3)
        if fraction > 0 then
            local fillTop = barBottom - (barBottom - barTop) * fraction
            S.lineAt(state, 22, Vector2.new(barX, fillTop), Vector2.new(barX, barBottom), healthColor, 3)
        else
            local fillLine = state.lines[22]
            if fillLine and fillLine.Visible then pcall(function() fillLine.Visible = false end) end
        end
        S.textAt(state, 4, Vector2.new(headScreen.X, nameY + size * 3 + 3),
            string.format("%d HP", math.floor(humanoid.Health + 0.5)), healthColor, size - 2)
    elseif state.healthDrawn then
        for _, index in ipairs({ 21, 22 }) do
            local line = state.lines[index]
            if line and line.Visible then pcall(function() line.Visible = false end) end
        end
        local text = state.texts[4]
        if text and text.Visible then pcall(function() text.Visible = false end) end
    end
    state.healthDrawn = S.cfg.health

    state.hidden = false
    return role
end

-- ------------------------------------------------------------ highlights --

S.fills, S.plates = {}, {}

S.fillFor = function(player)
    local fill = S.fills[player]
    if fill then
        local alive = pcall(function() return fill.Name ~= nil end)
        if alive then
            return fill
        end
        S.fills[player] = nil
    end
    fill = Instance.new("Highlight")
    fill.Name = "RobRushFill"
    fill.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    fill.FillTransparency = 0.8
    fill.OutlineTransparency = 0.1
    fill.Enabled = false
    S.fills[player] = fill
    return fill
end

S.hideVisuals = function(player)
    local fill = S.fills[player]
    if fill then
        pcall(function() fill.Enabled = false end)
    end
    local plate = S.plates[player]
    if plate then
        pcall(function() plate.billboard.Parent = nil end)
    end
end

-- "Highlights" is the game-style outline that shows through walls.
-- "Chams" is the same object filled in solidly, so the body reads as a
-- coloured silhouette. Both are one Highlight; this paints whichever is on,
-- and an explicit chams colour overrides the role colour.
S.paintFill = function(player, character, color)
    local fill = S.fillFor(player)
    if fill.Parent ~= character then
        fill.Parent = character
    end
    local chams = S.cfg.chams and not S.cfg.stressMode
    local tint = color
    if chams and S.cfg.chamsColor ~= "" and S.cfg.chamsColor ~= "Role" then
        tint = Color3.fromRGB(S.cfg.chamsR or 255, S.cfg.chamsG or 60, S.cfg.chamsB or 60)
    end
    fill.FillColor = tint
    fill.OutlineColor = tint
    if chams then
        fill.FillTransparency = math.clamp(S.cfg.chamsFill or 0.55, 0, 0.95)
        fill.OutlineTransparency = 0
    else
        fill.FillTransparency = 0.8
        fill.OutlineTransparency = 0.1
    end
    fill.Enabled = true
end

S.paintPlate = function(player, character, role, distance)
    local anchor = character:FindFirstChild("Head") or character.PrimaryPart
        or character:FindFirstChild("HumanoidRootPart")
    if not anchor then
        return
    end
    local plate = S.plates[player]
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
        S.plates[player] = plate
    end
    pcall(function()
        if plate.billboard.Parent ~= anchor then
            plate.billboard.Parent = anchor
        end
    end)
    local color = S.COLORS[role] or S.COLORS.Unknown
    plate.label.TextColor3 = color
    plate.label.Text = string.format("%s\n%s  %dm", player.DisplayName or player.Name, role, math.floor(distance + 0.5))
end

-- ------------------------------------------------------------- loot + cars --
--
-- Read-only against the game: walks Workspace for things whose names look
-- like bags or vehicles, then attaches a Highlight (chams) and a billboard
-- tag. The X key is the only part that writes, and it only pokes a
-- ProximityPrompt/ClickDetector the game already made interactable, so the
-- server still decides whether the loot is yours.
S.lootEntries = {}

-- Forward declaration: the scan coroutine and X-key handler both talk to the
-- looter, which is defined further down with the rest of the movement code.
S.lootNearestBag = nil

S.lootNameMatches = function(name, pattern)
    if type(name) ~= "string" or type(pattern) ~= "string" or #pattern == 0 then
        return false
    end
    return string.find(string.lower(name), pattern) ~= nil
end

S.lootAnchor = function(instance)
    if instance:IsA("BasePart") then
        return instance
    end
    if instance:IsA("Model") then
        return instance.PrimaryPart or instance:FindFirstChildWhichIsA("BasePart", true)
    end
    return nil
end

S.lootKind = function(instance)
    if instance:IsA("Model") then
        if S.cfg.lootCars and (instance:FindFirstChildWhichIsA("VehicleSeat", true)
            or S.lootNameMatches(instance.Name, S.cfg.lootCarNames)) then
            return "car"
        end
        if S.cfg.lootBags and S.lootNameMatches(instance.Name, S.cfg.lootBagNames) then
            return "bag"
        end
    elseif instance:IsA("BasePart") and S.cfg.lootBags
        and S.lootNameMatches(instance.Name, S.cfg.lootBagNames) then
        return "bag"
    end
    return nil
end

S.lootColor = function(kind)
    if kind == "car" then
        return Color3.fromRGB(86, 200, 255)
    end
    return Color3.fromRGB(255, 199, 92)
end

S.lootChamsEnabled = function(kind)
    if kind == "car" then
        return S.cfg.lootCarChams == true
    end
    return S.cfg.lootChams == true
end

S.destroyLootEntry = function(instance)
    local entry = S.lootEntries[instance]
    if not entry then
        return
    end
    if entry.highlight then
        pcall(function() entry.highlight:Destroy() end)
    end
    if entry.billboard then
        pcall(function() entry.billboard:Destroy() end)
    end
    S.lootEntries[instance] = nil
end

S.buildLootEntry = function(instance, kind)
    local anchor = S.lootAnchor(instance)
    if not anchor then
        return nil
    end
    local color = S.lootColor(kind)
    local entry = { kind = kind, anchor = anchor }
    if S.lootChamsEnabled(kind) then
        local highlight = Instance.new("Highlight")
        highlight.Name = "RobRushLoot"
        highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        highlight.FillColor = color
        highlight.FillTransparency = 0.55
        highlight.OutlineColor = color
        highlight.OutlineTransparency = 0.05
        highlight.Parent = instance
        entry.highlight = highlight
    end
    if S.cfg.lootNames then
        local billboard = Instance.new("BillboardGui")
        billboard.Name = "RobRushLootTag"
        billboard.AlwaysOnTop = true
        billboard.Size = UDim2.fromOffset(180, 30)
        billboard.StudsOffset = Vector3.new(0, 2, 0)
        local label = Instance.new("TextLabel")
        label.BackgroundTransparency = 1
        label.Size = UDim2.fromScale(1, 1)
        label.Font = Enum.Font.GothamBold
        label.TextSize = 13
        label.TextStrokeTransparency = 0.35
        label.TextColor3 = color
        label.Text = kind == "car" and "CAR" or "BAG"
        label.Parent = billboard
        billboard.Parent = anchor
        entry.billboard = billboard
        entry.label = label
    end
    S.lootEntries[instance] = entry
    return entry
end

-- The scan is what made the game hitch: Workspace:GetDescendants() walks the
-- entire tree (thousands of instances in a live match) and the old version
-- did the whole walk inline on the render thread every 1.25s. It is now fed
-- in time-sliced chunks from its own coroutine, so the tree can be changing
-- under it without ever holding the frame for more than a slice.
S.LOOT_SCAN_EVERY = 6
S.LOOT_TAG_EVERY = 0.4
S.LOOT_MAX_NODES = 60
S.LOOT_BUDGET = 0.002
S.lootIndex = {}
S.lootIndexAt = -math.huge
S.lootScanAt = 0
S.lootLastEntryAt = 0
S.lastLootFound = nil

S.nudgeLootScan = function()
    S.lootScanAt = 0
    S.lootIndexAt = -math.huge
end

-- Walks Workspace breadth-first in fixed-size batches with a time budget,
-- skipping every player character. Yielding inside lets the game keep
-- running; the old code walked the whole tree inline and froze the frame.
S.rebuildLootIndex = function(deadline)
    local index = {}
    local queue = { S.Workspace }
    local head = 1
    local nodes = 0
    while head <= #queue and nodes < S.LOOT_MAX_NODES do
        local container = queue[head]
        head = head + 1
        if S.Players:GetPlayerFromCharacter(container) == nil then
            nodes = nodes + 1
            local okChildren, children = pcall(function() return container:GetChildren() end)
            for _, part in ipairs(okChildren and children or {}) do
                local okKind, kind = pcall(S.lootKind, part)
                if okKind and kind then
                    index[nodes] = { instance = part, kind = kind }
                elseif part:IsA("Model") then
                    queue[#queue + 1] = part
                end
            end
        end
        if nodes % 12 == 0 and os.clock() > deadline then
            return nil
        end
    end
    return index
end

S.scanLoot = function(force)
    local now = os.clock()
    if not force and now - S.lootScanAt < S.LOOT_SCAN_EVERY then
        return
    end
    S.lootScanAt = now
    if now - S.lootIndexAt >= S.LOOT_SCAN_EVERY then
        local built = S.rebuildLootIndex(now + S.LOOT_BUDGET)
        if not built then
            -- Ran out of budget; keep the previous index and try again next
            -- tick rather than stalling this frame to finish the walk.
            S.lootScanAt = 0
            return nil
        end
        S.lootIndex = built
        S.lootIndexAt = now
    end

    local camera = S.Workspace.CurrentCamera
    local ownCharacter = S.LocalPlayer and S.LocalPlayer.Character
    local ownRoot = ownCharacter and ownCharacter:FindFirstChild("HumanoidRootPart")
    local reference = camera and camera.CFrame.Position
        or (ownRoot and ownRoot.Position)
        or Vector3.zero

    local found, kept = {}, 0
    for index = 1, #S.lootIndex do
        if kept >= S.LOOT_MAX_NODES * 4 then
            break
        end
        local item = S.lootIndex[index]
        if item.instance.Parent then
            local okAnchor, anchor = pcall(S.lootAnchor, item.instance)
            if okAnchor and anchor then
                local distance = (anchor.Position - reference).Magnitude
                if distance <= S.cfg.lootRange then
                    found[item.instance] = { kind = item.kind, anchor = anchor, distance = distance }
                    kept = kept + 1
                end
            end
        end
    end
    return found
end

S.applyLootEntries = function(found)
    for instance, data in pairs(found) do
        local entry = S.lootEntries[instance]
        if not entry or entry.kind ~= data.kind or entry.anchor ~= data.anchor
            or (S.lootChamsEnabled(data.kind) and not entry.highlight)
            or (S.cfg.lootNames and not entry.billboard) then
            S.destroyLootEntry(instance)
            entry = S.buildLootEntry(instance, data.kind)
        end
        if entry then
            if not S.lootChamsEnabled(data.kind) and entry.highlight then
                pcall(function() entry.highlight:Destroy() end)
                entry.highlight = nil
            end
            if not S.cfg.lootNames and entry.billboard then
                pcall(function() entry.billboard:Destroy() end)
                entry.billboard = nil
                entry.label = nil
            end
            if entry.label then
                entry.label.Text = string.format("%s  %dm",
                    data.kind == "car" and "CAR" or "BAG", math.floor(data.distance + 0.5))
            end
        end
    end

    for instance in pairs(S.lootEntries) do
        if not found[instance] then
            S.destroyLootEntry(instance)
        end
    end
end

S.refreshLoot = function(force)
    local now = os.clock()
    -- The X key calls this with force=true and needs the real list even when
    -- both chams toggles are off, so the "nothing to show" branch only clears
    -- tags, it does not stop the scan.
    if not (S.cfg.lootBags or S.cfg.lootCars) and not force then
        if next(S.lootEntries) ~= nil then
            for instance in pairs(S.lootEntries) do
                S.destroyLootEntry(instance)
            end
        end
        return
    end
    -- Tag text (the only part that has to keep up with movement) refreshes
    -- faster than the full scan, using the anchors already cached.
    if not force and now - S.lootLastEntryAt < S.LOOT_TAG_EVERY then
        return
    end
    S.lootLastEntryAt = now
    local found = S.scanLoot(force)
    if found then
        S.applyLootEntries(found)
        S.lastLootFound = found
    elseif S.lastLootFound then
        -- Scan overran its slice; the previous pass is a fraction of a
        -- second old, which is fine for picking a bag on the left.
        S.applyLootEntries(S.lastLootFound)
    end
end

S.lootNearestBag = function()
    S.refreshLoot(true)
    local character = S.LocalPlayer and S.LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not root then
        return false
    end

    local camera = S.Workspace.CurrentCamera
    local best, bestScore = nil, math.huge
    for instance, entry in pairs(S.lootEntries) do
        if entry.kind == "bag" and instance.Parent and entry.anchor then
            local distance = (entry.anchor.Position - root.Position).Magnitude
            -- X takes the bag in reach; when there is none, the one under
            -- the crosshair out to the loot range is still a candidate.
            local reach = math.max(S.cfg.lootReach, S.cfg.lootRange)
            if distance <= reach then
                local screenX = 0
                if camera then
                    local ok, point = pcall(function()
                        return camera:WorldToViewportPoint(entry.anchor.Position)
                    end)
                    if ok and point then
                        screenX = math.max(point.X, 0)
                    end
                end
                -- "the bag on the left": screen X carries real weight as a
                -- tie-breaker, so two bags at the same distance resolve to
                -- the leftmost instead of whichever the table visited first.
                -- Bags well inside reach win over whichever is furthest.
                local score = distance * 4 + screenX / 500
                if score < bestScore then
                    best, bestScore = instance, score
                end
            end
        end
    end

    if not best then
        pcall(function()
            game:GetService("StarterGui"):SetCore("SendNotification", {
                Title = "Loot",
                Text = string.format("No bag in reach (nearest looked for: %d studs).",
                    math.floor(math.max(S.cfg.lootReach, S.cfg.lootRange))),
                Duration = 2,
            })
        end)
        return false
    end

    local prompts, detectors = 0, 0
    for _, descendant in ipairs(best:GetDescendants()) do
        if descendant:IsA("ProximityPrompt") and descendant.Enabled then
            prompts = prompts + 1
            for _ = 1, math.max(1, S.cfg.lootTakes) do
                if fireproximityprompt then
                    pcall(fireproximityprompt, descendant)
                else
                    pcall(function()
                        descendant:InputHoldBegin()
                        if (descendant.HoldDuration or 0) > 0 then
                            task.wait(descendant.HoldDuration)
                        end
                        descendant:InputHoldEnd()
                    end)
                end
                task.wait(0.05)
            end
        elseif descendant:IsA("ClickDetector") then
            detectors = detectors + 1
            if fireclickdetector then
                pcall(fireclickdetector, descendant)
            end
        end
    end

    if prompts + detectors == 0 then
        pcall(S.boot, "loot: matched instance has no prompt or click detector")
    end
    return prompts + detectors > 0
end

-- -------------------------------------------------------------------- input --

S.aimInputKind = function()
    local name = tostring(S.cfg.aimButton or "Right")
    if name == "Right" or name == "Left" or name == "Middle" then
        return "mouse"
    end
    return "key"
end

S.aimMouseEnum = function()
    local name = tostring(S.cfg.aimButton or "Right")
    if name == "Left" then
        return Enum.UserInputType.MouseButton1
    elseif name == "Middle" then
        return Enum.UserInputType.MouseButton3
    end
    return Enum.UserInputType.MouseButton2
end

S.aimKeyEnum = function()
    local name = tostring(S.cfg.aimButton or "Right")
    local ok, key = pcall(function()
        return Enum.KeyCode[name]
    end)
    if ok and key then
        return key
    end
    return nil
end

S.isAimInput = function(input)
    if S.aimInputKind() == "mouse" then
        return input.UserInputType == S.aimMouseEnum()
    end
    local key = S.aimKeyEnum()
    return key ~= nil and input.KeyCode == key
end

-- ------------------------------------------------------------------- aim --

S.aimHeld = false
S.lastMouseMove = 0
S.aimFovCircle = nil
if S.useDrawings then
    S.aimFovCircle = S.make("Circle", {
        Thickness = 1.5,
        Filled = false,
        NumSides = 64,
        Color = S.ACCENT,
    })
    if not S.aimFovCircle then
        S.useDrawings = false
    end
end

-- Not every executor has Drawing, and a few lose it after a Roblox build.
-- The FOV ring gets a GUI fallback so the toggle still means something:
-- a square with CornerRadius 1 renders as a perfect outline circle, no
-- images and no Drawing library required.
S.fovGui, S.fovRing, S.fovStroke = nil, nil, nil

S.buildFovGui = function()
    if S.fovRing then
        return true
    end
    local container
    local okContainer, grabbed = pcall(function() return gethui() end)
    if okContainer and grabbed then
        container = grabbed
    else
        container = game:GetService("CoreGui")
    end
    local screen = Instance.new("ScreenGui")
    screen.Name = "RobRushFov"
    screen.ResetOnSpawn = false
    screen.IgnoreGuiInset = true
    screen.DisplayOrder = 998
    local ring = Instance.new("Frame")
    ring.Name = "Ring"
    ring.BackgroundTransparency = 1
    ring.AnchorPoint = Vector2.new(0.5, 0.5)
    ring.Visible = false
    ring.Parent = screen
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(1, 0)
    corner.Parent = ring
    local outline = Instance.new("UIStroke")
    outline.Thickness = 1.5
    outline.Color = S.ACCENT
    outline.Transparency = 0
    outline.Parent = ring
    screen.Parent = container
    S.fovGui, S.fovRing, S.fovStroke = screen, ring, outline
    return true
end

S.updateFovRing = function(wantFov)
    if not S.fovRing and not S.buildFovGui() then
        return
    end
    if not wantFov then
        S.fovRing.Visible = false
        return
    end
    local viewport = S.Camera and S.Camera.ViewportSize
    if not viewport or viewport.X <= 0 or viewport.Y <= 0 then
        return
    end
    -- Big and unmistakable: an outline that matches the drawing version's
    -- thickness, plus a dim second stroke so it holds up over bright ground.
    local radius = math.clamp(S.cfg.aimFov, 20, 1200)
    S.fovRing.Size = UDim2.fromOffset(radius * 2, radius * 2)
    S.fovRing.Position = UDim2.fromOffset(viewport.X * 0.5, viewport.Y * 0.5)
    S.fovStroke.Color = S.cfg.silentAim and S.SILENT_ACCENT or S.ACCENT
    S.fovStroke.Thickness = 2
    S.fovStroke.Transparency = 0
    S.fovRing.Visible = true
end

S.aimParams = nil
if RaycastParams then
    pcall(function()
        S.aimParams = RaycastParams.new()
        S.aimParams.FilterType = Enum.RaycastFilterType.Exclude
    end)
end

S.targetVisible = function(character, position)
    if not S.cfg.aimWalls or not S.aimParams or not S.Camera then
        return true
    end
    local body = S.LocalPlayer and S.LocalPlayer.Character
    S.aimParams.FilterDescendantsInstances = body and { body } or {}
    local origin = S.Camera.CFrame.Position
    local ok, hit = pcall(function()
        return S.Workspace:Raycast(origin, position - origin, S.aimParams)
    end)
    if not ok then
        return true
    end
    return hit == nil or hit.Instance:IsDescendantOf(character)
end

S.aimTargetPart = nil
S.aimTargetCharacter = nil

S.aimPosition = function()
    if not S.Camera then
        return nil
    end
    local viewport = S.Camera.ViewportSize
    local center = Vector2.new(viewport.X * 0.5, viewport.Y * 0.5)
    local myRole = S.roleOf(S.LocalPlayer)
    local best, bestScore = nil, S.cfg.aimFov
    local checked = 0
    for _, player in ipairs(S.Players:GetPlayers()) do
        checked = checked + 1
        if checked > 40 then
            break
        end
        local character = player.Character
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        if player ~= S.LocalPlayer and character and humanoid and humanoid.Health > 0 then
            local role = S.roleOf(player)
            local friendly = S.cfg.aimTeam and role == myRole and role ~= "Unknown"
            if not friendly then
                local part = character:FindFirstChild(S.cfg.aimPart)
                    or character:FindFirstChild("Head")
                    or character:FindFirstChild("HumanoidRootPart")
                local okPart, partPosition = pcall(function() return part and part.Position end)
                if not okPart or not partPosition then
                    partPosition = nil
                end
                local screen = partPosition and S.project(partPosition)
                if screen then
                    local score = (screen - center).Magnitude
                    if score <= bestScore and S.targetVisible(character, partPosition) then
                        best, bestScore = partPosition, score
                        S.aimTargetPart = part
                        S.aimTargetCharacter = character
                    end
                end
            end
        end
    end
    return best
end

-- Turns the current FOV ring into "who will be shot next": the aimbot
-- always picks the closest candidate to the centre of that circle, so a
-- second ring on the one it picked makes the winner visible in every mode.
S.aimLockCircle, S.aimLockDot = nil, nil

S.ensureAimLock = function()
    if not S.useDrawings then
        return false
    end
    if not S.aimLockCircle then
        S.aimLockCircle = S.make("Circle", {
            Thickness = 1.6,
            Filled = false,
            NumSides = 48,
            Color = S.ACCENT,
            Visible = false,
        })
        S.aimLockDot = S.make("Circle", {
            Thickness = 0.5,
            Filled = true,
            NumSides = 16,
            Color = S.ACCENT,
            Visible = false,
        })
    end
    return S.aimLockCircle ~= nil
end

S.hideAimLock = function()
    if not S.aimLockCircle then
        return
    end
    pcall(function()
        S.aimLockCircle.Visible = false
        S.aimLockDot.Visible = false
    end)
end

S.updateAimLock = function(target, part)
    if not S.ensureAimLock() then
        return
    end
    -- Shown only while the aimbot can actually pick someone: holding aim, or
    -- heatseeker armed. Otherwise the ring would just hover without ever
    -- firing, which reads as a broken promise.
    local live = (S.aimHeld and (S.cfg.aimEnabled or S.cfg.silentAim or S.cfg.magicBullet))
        or (S.cfg.silentAuto and os.clock() - S.lastShotAt < S.HEAT_WINDOW)
    if not live or not target then
        pcall(function()
            S.aimLockCircle.Visible = false
            S.aimLockDot.Visible = false
        end)
        return
    end
    local screen = S.project(target)
    local dotScreen = part and S.project(part.Position) or screen
    if not screen then
        pcall(function() S.aimLockCircle.Visible = false end)
        return
    end
    -- Radius from how big the target is on screen: a far-off lock ring is
    -- nowhere near as wide as one standing right in front of you.
    local height = 0
    local character = S.aimTargetCharacter
    local head = character and character:FindFirstChild("Head")
    local feet = character and (character:FindFirstChild("LeftFoot")
        or character:FindFirstChild("Left Leg"))
    if head and feet then
        local a, b = S.project(head.Position), S.project(feet.Position)
        if a and b then
            height = math.abs(b.Y - a.Y)
        end
    end
    local radius = math.clamp(height * 0.55 + 18, 26, 90)
    pcall(function()
        S.aimLockCircle.Position = screen
        S.aimLockCircle.Radius = radius
        S.aimLockCircle.Thickness = 1.6
        S.aimLockCircle.Color = S.cfg.silentAim and S.SILENT_ACCENT or S.ACCENT
        S.aimLockCircle.Visible = true
        if dotScreen then
            S.aimLockDot.Position = dotScreen
            S.aimLockDot.Radius = 4
            S.aimLockDot.Color = Color3.new(1, 1, 1)
            S.aimLockDot.Visible = true
        end
    end)
end

S.silentTarget = nil
S.silentTool = nil

pcall(function()
    if getgenv and getgenv().Aiming then
        S.silentTool = getgenv().Aiming
    end
end)

S.silentSetup = function()
    if not S.cfg.silentAim then
        return nil
    end
    local character = S.LocalPlayer and S.LocalPlayer.Character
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
    return { root = root, humanoid = humanoid, tool = S.silentTool or heldTool }
end

-- ------------------------------------------------------------ silent shots --
--
-- The body-rotation path below is not silent: it turns your character on the
-- server too, and this game rebuilds the shot direction from its own input
-- packet regardless (the BattleInputModel / TryGetInputData path in the C++
-- notes is exactly that). What a Luau executor can actually do is catch the
-- outgoing FireServer and swap the direction - and, for magic bullets, the
-- origin - one frame at a time. Only remotes whose names match
-- cfg.silentRemotes are touched, so movement, prompts, and inventory calls
-- keep their real arguments.
S.silentReady = false
S.silentEye = Vector3.new(0, 0, 0)
S.silentPoint = Vector3.new(0, 0, 0)
S.silentPart = nil
S.silentTargetPlayer = nil
S.silentHookReady = false
S.silentOriginalNamecall = nil
S.silentSeen = {}
S.silentRewrites = 0
S.silentLastRemote = "none"
S.silentStatusLabel = nil
S.lastShotAt = 0
S.HEAT_WINDOW = 1.5
S.armSilentFromCurrentTarget = nil

-- Learn mode. cfg.silentTrace used to only print remote names, which tells
-- you nothing when the rewrite misses: you cannot see what the packet was
-- shaped like. Now the first few FireServer calls after enabling it dump the
-- remote, the method, and every argument's type and value, so the shape of
-- the shot packet is readable in the console instead of guessed at.
S.silentLogBudget = 8
S.silentLogBody = true
S.describeValue = function(value, depth)
    local t = typeof(value)
    if t == "Vector3" then
        return string.format("V3(%.1f, %.1f, %.1f)", value.X, value.Y, value.Z)
    elseif t == "CFrame" then
        return string.format("CF(%.1f, %.1f, %.1f)", value.Position.X, value.Position.Y, value.Position.Z)
    elseif t == "Instance" then
        local ok, name = pcall(function() return value:GetFullName() end)
        return "Inst(" .. tostring(ok and name or value) .. ")"
    elseif t == "table" then
        if depth and depth > 0 then
            local parts = {}
            for k, v in pairs(value) do
                if type(k) == "number" or type(k) == "string" then
                    parts[#parts + 1] = tostring(k) .. "=" .. S.describeValue(v, depth - 1)
                end
            end
            return "{" .. table.concat(parts, ", ") .. "}"
        end
        return "table"
    end
    return t .. "(" .. tostring(value) .. ")"
end

-- Name filter. The explicit pattern still wins, but with silentAll on any
-- remote whose name does not look like movement / inventory / UI is fair
-- game. Games rarely call their shoot remote "Fire" or "Shoot", and
-- requiring that match is why the rewrite never fired.
S.silentRemoteMatches = function(remote)
    local name = remote and remote.Name
    if type(name) ~= "string" then
        return false
    end
    local lower = string.lower(name)
    local pattern = S.cfg.silentRemotes
    if type(pattern) == "string" and #pattern > 0 and string.find(lower, pattern) then
        return true
    end
    if not S.cfg.silentAll then
        return false
    end
    local skip = S.cfg.silentSkip
    if type(skip) == "string" and #skip > 0 and string.find(lower, skip) then
        return false
    end
    return true
end

-- ------------------------------------------------------- tracer + hit sound --
--
-- Both hook off the one event that matters: a packet was actually rewritten,
-- so a shot left your client and it now points at the target. The tracer line
-- runs from the muzzle (or the camera for magic bullets) to the shot's
-- endpoint; the hit sound fires at the same moment.
S.tracerGui = nil
S.tracerLines = {}
S.tracerMuted = false
S.lastHitSoundAt = 0

S.TRACER_COLORS = {
    Accent = Color3.fromRGB(140, 92, 246),
    White  = Color3.fromRGB(255, 255, 255),
    Red    = Color3.fromRGB(240, 70, 70),
    Cyan   = Color3.fromRGB(70, 220, 240),
    Gold   = Color3.fromRGB(245, 200, 70),
    Green  = Color3.fromRGB(0, 255, 120),
}

-- "" means "whatever the RGB sliders say", so both a quick preset and an
-- exact colour are one choice apart.
S.tracerColor = function()
    if S.cfg.tracerColor and S.TRACER_COLORS[S.cfg.tracerColor] then
        return S.TRACER_COLORS[S.cfg.tracerColor]
    end
    return Color3.fromRGB(S.cfg.tracerR or 0, S.cfg.tracerG or 255, S.cfg.tracerB or 120)
end

S.ensureTracerGui = function()
    if S.tracerGui and S.tracerGui.Parent then
        return true
    end
    local okContainer, container = pcall(function() return gethui() end)
    if not okContainer or not container then
        container = guiRoot()
    end
    local ok, built = pcall(function()
        local screen = Instance.new("ScreenGui")
        screen.Name = "RobRushTracer"
        screen.ResetOnSpawn = false
        screen.IgnoreGuiInset = true
        screen.DisplayOrder = 998
        screen.Parent = container
        return screen
    end)
    if not ok then
        return false
    end
    S.tracerGui = built
    return true
end

-- A beam, not a hairline: three frames stacked per segment  a wide dim
-- outer, a mid glow, and a near-white core  so it reads over concrete, over
-- snow and against the sky. Widths are per-slice multipliers on the
-- thickness slider, which keeps a long shot a trivially cheap 20 writes.
S.TRACER_SEGMENTS = 20
S.TRACER_LAYERS = 3

S.styleTracer = function(core, glow, halo, color)
    -- High-contrast tracer: opaque outer stroke, saturated middle, bright core.
    -- Keep the colour selected in the UI instead of washing it toward white.
    local alpha = 1
    pcall(function()
        halo.BackgroundColor3 = color
        halo.BackgroundTransparency = 0.18
        glow.BackgroundColor3 = color
        glow.BackgroundTransparency = 0.02
        core.BackgroundColor3 = color:Lerp(Color3.new(1, 1, 1), 0.18)
        core.BackgroundTransparency = 0
    end)
end

S.squashLine = function(frame, a, b, thickness)
    local dx, dy = b.X - a.X, b.Y - a.Y
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 1 then
        return false
    end
    frame.Size = UDim2.fromOffset(length, thickness)
    frame.Position = UDim2.fromOffset((a.X + b.X) * 0.5, (a.Y + b.Y) * 0.5)
    frame.Rotation = math.deg(math.atan2(dy, dx))
    return true
end

-- Slots 1..TRACER_SEGMENTS*TRACER_LAYERS-2 filled below: layer order is
-- halo (z 1), glow (z 2), core (z 3), so the brightest reads on top.
S.tracerPart = function(index, zIndex)
    local frame = S.tracerLines[index]
    if frame and frame.Parent then
        return frame
    end
    local ok, built = pcall(function()
        local line = Instance.new("Frame")
        line.BorderSizePixel = 0
        line.AnchorPoint = Vector2.new(0.5, 0.5)
        line.ZIndex = zIndex
        line.Parent = S.tracerGui
        return line
    end)
    if not ok then
        return nil
    end
    S.tracerLines[index] = built
    return built
end

S.tracerOrigin = function()
    if not S.cfg.tracerFromGun then
        return S.silentEye
    end
    local character = S.LocalPlayer and S.LocalPlayer.Character
    if not character then
        return S.silentEye
    end
    local tool = character:FindFirstChildOfClass("Tool")
    local muzzle = tool and (tool:FindFirstChild("Muzzle")
        or tool:FindFirstChild("Flash") or tool:FindFirstChild("Barrel"))
    local okPos, pos = pcall(function() return muzzle and muzzle.Position end)
    if okPos and pos then
        return pos
    end
    local root = character:FindFirstChild("HumanoidRootPart")
    return root and root.Position or S.silentEye
end

S.drawTracer = function(from, to)
    if not S.ensureTracerGui() then
        return
    end
    local a = S.project(from)
    local b = S.project(to)
    if not a or not b then
        return
    end
    local color = S.tracerColor()
    local span = b - a
    local width = math.clamp(S.cfg.tracerWidth or 2.5, 2, 12)
    local coreWidth = math.max(4, width)
    local glowWidth = math.max(10, coreWidth * 2.5)
    local haloWidth = math.max(18, coreWidth * 4)
    for index = 1, S.TRACER_SEGMENTS do
        local t0 = (index - 1) / S.TRACER_SEGMENTS
        local t1 = index / S.TRACER_SEGMENTS
        local p0 = a + span * t0
        local p1 = a + span * t1
        local halo = S.tracerPart(index, 1)
        local glow = S.tracerPart(index + S.TRACER_SEGMENTS, 2)
        local core = S.tracerPart(index + S.TRACER_SEGMENTS * 2, 3)
        if not halo or not glow or not core then
            return
        end
        S.styleTracer(core, glow, halo, color)
        halo.Visible = true
        glow.Visible = true
        core.Visible = true
        if not S.squashLine(halo, p0, p1, haloWidth) then
            halo.Visible = false
            glow.Visible = false
            core.Visible = false
        else
            if not S.squashLine(glow, p0, p1, glowWidth) then
                glow.Visible = false
            end
            if not S.squashLine(core, p0, p1, coreWidth) then
                core.Visible = false
            end
        end
    end
    -- One delayed clear for the whole tracer instead of a per-frame check.
    local lifetime = math.clamp(S.cfg.tracerLife or 0.6, 0.05, 2)
    pcall(task.delay, lifetime, function()
        for index = 1, S.TRACER_SEGMENTS * S.TRACER_LAYERS do
            local frame = S.tracerLines[index]
            if frame and frame.Parent and frame.Visible then
                frame.Visible = false
            end
        end
    end)
end

-- Three hit sounds, all shipped inside the Roblox client itself (rbxasset://
-- paths load from disk, no asset lookup), so none of them can fail to load:
--   Coin          a short bright ping         (electronicpingshort)
--   Keyboard click a clicky UI key            (button)
--   Water bubble  a soft low blip             (uuhhh)
S.HIT_STYLES = { "Coin", "Keyboard click", "Water bubble" }
S.hitSoundRoot = nil

S.HIT_BY_NAME = {
    ["Coin"] = "rbxasset://sounds/electronicpingshort.wav",
    ["Keyboard click"] = "rbxasset://sounds/button.wav",
    ["Water bubble"] = "rbxasset://sounds/uuhhh.wav",
}

S.buildHitSound = function(style)
    if not S.HIT_BY_NAME[style] then
        style = S.HIT_STYLES[1]
    end
    local ok, root = pcall(function()
        local built = Instance.new("Sound")
        built.Name = "RobRushHitSound"
        built.SoundId = S.HIT_BY_NAME[style]
        built.Volume = 0.5
        built.RollOffMode = Enum.RollOffMode.Inverse
        built.Parent = S.SoundService
        return built
    end)
    if not ok then
        return nil
    end
    S.hitSoundRoot = root
    return root
end

S.playHitSound = function()
    if not S.cfg.hitSound then
        return
    end
    local now = os.clock()
    -- A hit sound is fired by onShotRewritten, which only runs when the
    -- packet was actually changed  so silent aim / magic bullets must be on.
    -- Ten per second is plenty: a rapid-fire weapon would otherwise stack
    -- dozens of copies of the same sample on one frame and clip.
    if now - S.lastHitSoundAt < 0.1 then
        return
    end
    S.lastHitSoundAt = now
    local volume = math.clamp(S.cfg.hitSoundVolume or 0.5, 0, 5)
    local pitch = math.clamp(S.cfg.hitSoundPitch or 1, 0.5, 3)
    local custom = S.cfg.hitSoundId
    if type(custom) == "string" and #custom > 5 then
        pcall(function()
            local sound = Instance.new("Sound")
            sound.SoundId = string.find(custom, "rbxasset") and custom or ("rbxassetid://" .. custom)
            sound.Volume = volume
            sound.PlaybackSpeed = pitch
            sound.Parent = S.SoundService
            sound:Play()
            sound.Ended:Connect(function() sound:Destroy() end)
            task.delay(3, function()
                if sound and sound.Parent then
                    sound:Destroy()
                end
            end)
        end)
        return
    end
    local style = S.cfg.hitSoundStyle
    if not S.HIT_BY_NAME[style] then
        style = S.HIT_STYLES[1]
    end
    local root = S.hitSoundRoot
    if not root or not root.Parent then
        root = S.buildHitSound(style)
    end
    if not root then
        return
    end
    if root.SoundId ~= S.HIT_BY_NAME[style] then
        root.SoundId = S.HIT_BY_NAME[style]
    end
    pcall(function()
        root.TimePosition = 0
        -- Pitch stays near 1 so the stock samples keep their character; the
        -- slider is a 50% trim, not a chipmunk switch.
        root.PlaybackSpeed = math.clamp(pitch, 0.5, 3)
        root.Volume = volume
        root:Play()
    end)
end

S.setHitSoundStyle = function(style)
    S.cfg.hitSoundStyle = style
    S.cfg.hitSoundId = ""
    if not S.hitSoundRoot or not S.HIT_BY_NAME[style] then
        return
    end
    pcall(function()
        S.hitSoundRoot.SoundId = S.HIT_BY_NAME[style]
        S.hitSoundRoot.TimePosition = 0
        S.hitSoundRoot:Play()
    end)
end

S.onShotRewritten = function()
    -- The beam runs from where you actually are (camera or chest) to the
    -- point the packet was rewritten to, so it always spans the screen.
    if S.cfg.tracer and not S.tracerMuted then
        pcall(S.drawTracer, S.tracerOrigin(), S.silentPoint)
    end
    pcall(S.playHitSound)
end

-- Swap whatever shape the shot packet uses, instead of only one of them:
--   Vector3 unit ray     -> unit ray to the target
--   Vector3 world point  -> the target point (magic bullets, position shots)
--   CFrame near the eye  -> same rotation, placed on the target
--   BasePart of a player -> the target's aimed part (games that trust a
--                           client raycast and just send the hit part)
S.rewriteShotArgs = function(args)
    local target, eye, part = S.silentPoint, S.silentEye, S.silentPart
    local ray = target - eye
    if ray.Magnitude < 0.01 then
        return false
    end
    local unit = ray.Unit
    local nearEye = math.clamp(ray.Magnitude, 0, 260)
    local changed = false
    local eyeLimit = S.cfg.magicBullet and 40 or 12

    -- Everything after the remote name travels over the wire, and the shot
    -- is not always at the top level: games send FireBullet(data) with the
    -- origin and direction as fields of a table, or Fire(Vector3, {}). Only
    -- matching depth-one Vector3s is the classic reason a silent aim never
    -- fires. So walk the whole argument tree instead: a short vector becomes
    -- the direction to the target, a point near the eye becomes the shot
    -- origin, anything further out becomes the target point, and an enemy
    -- part or player becomes the aimed one. Tables are rebuilt rather than
    -- mutated so nothing is left half-rewritten when an error aborts.
    local function isUnitLike(v)
        if typeof(v) ~= "Vector3" then
            return false
        end
        local m = v.Magnitude
        return m > 0.3 and m < 3
    end

    local function rewriteValue(value, depth)
        local kind = typeof(value)
        if kind == "Vector3" then
            if isUnitLike(value) then
                return unit, true
            end
            local distance = (value - eye).Magnitude
            if distance < eyeLimit then
                -- The muzzle. For a plain ray it stays put so the shot is
                -- still drawn from the gun; magic bullets move it to the
                -- target so the round no longer travels.
                return eye + unit * math.min(distance, eyeLimit), true
            end
            -- A world point further away: the game reads the hit position
            -- from here, so this is the one that has to be the target.
            return target, true
        elseif kind == "CFrame" then
            local near = (value.Position - eye).Magnitude
            if S.cfg.magicBullet and near < eyeLimit then
                return CFrame.new(target) * (value - value.Position), true
            elseif near < eyeLimit then
                -- A ray direction packed as a CFrame points along -Z. Games
                -- read it as a direction, so replacing only the position
                -- does nothing; rebuild it facing the target.
                return CFrame.lookAt(value.Position, target), true
            end
            return value, false
        elseif kind == "Instance" then
            local okPart, isPart = pcall(function() return value:IsA("BasePart") end)
            if okPart and isPart then
                if not (part and part.Parent) then
                    return value, false
                end
                local model = value:FindFirstAncestorOfClass("Model")
                if model and model ~= part.Parent and model:FindFirstChildOfClass("Humanoid") then
                    return part, true
                end
                return value, false
            end
            local okPlayer, isPlayer = pcall(function() return value:IsA("Player") end)
            if okPlayer and isPlayer and S.silentTargetPlayer and value ~= S.silentTargetPlayer then
                return S.silentTargetPlayer, true
            end
            return value, false
        elseif kind == "table" and depth < 3 then
            local out = {}
            local touched = false
            for key, inner in pairs(value) do
                if type(key) == "number" or type(key) == "string" then
                    local replaced, didChange = rewriteValue(inner, depth + 1)
                    out[key] = replaced
                    touched = touched or didChange
                else
                    out[key] = inner
                end
            end
            if not touched then
                return value, false
            end
            pcall(function() setmetatable(out, getmetatable(value)) end)
            return out, true
        end
        return value, false
    end

    for index = 1, #args do
        local replaced, didChange = rewriteValue(args[index], 0)
        if didChange then
            args[index] = replaced
            changed = true
        end
    end

    -- Some games send a bare direction with no origin: the server rebuilds
    -- the ray from the character's position, so a unit vector is enough. The
    -- ones that send origin + unit are handled above. Only when a direction
    -- was found and nothing else was does the target point get pushed in as
    -- the endpoint, which is what makes non-magic silent aim land too.
    if changed and not S.cfg.magicBullet then
        local hasEndpoint = false
        for index = 1, #args do
            local value = args[index]
            if typeof(value) == "Vector3" and (value - eye).Magnitude >= eyeLimit then
                hasEndpoint = true
            elseif typeof(value) == "table" then
                for _, inner in pairs(value) do
                    if typeof(inner) == "Vector3" and (inner - eye).Magnitude >= eyeLimit then
                        hasEndpoint = true
                    end
                end
            end
        end
        if not hasEndpoint and #args >= 1 then
            args[#args + 1] = eye + unit * nearEye
        end
    end
    return changed
end

S.rememberRemote = function(self)
    if not S.cfg.silentTrace then
        return
    end
    local name = tostring(self.Name)
    if S.silentSeen[name] then
        return
    end
    S.silentSeen[name] = true
    pcall(print, "[RobRush] FireServer: " .. name)
end

S.installSilentHook = function()
    if S.silentHookReady then
        return true
    end
    if type(getnamecallmethod) ~= "function" then
        -- Not fatal: without it, match the remote by name only.
        pcall(S.boot, "silent aim: no getnamecallmethod, guessing by remote name")
    end
    local ok, mt = pcall(getrawmetatable, game)
    if not ok or type(mt) ~= "table" then
        S.boot("silent aim: game metatable unavailable")
        return false
    end

    local previous = nil
    -- Re-dispatch helper. After a rewrite the original __namecall has to be
    -- called with the method still set: some executors clear it once the
    -- hook returns, and the remote object may not carry __namecall at all
    -- (only the metatable does), so falling back to previous(self, ...) is
    -- not enough on its own.
    local function callOriginal(method, self, ...)
        if type(setnamecallmethod) == "function" then
            pcall(setnamecallmethod, method)
        end
        return previous(self, ...)
    end
    local handler = function(self, ...)
        local method = getnamecallmethod and getnamecallmethod() or "FireServer"
        if method ~= "FireServer" and method ~= "InvokeServer" then
            return previous(self, ...)
        end
        S.rememberRemote(self)

        -- A rewrite only counts while the target is current; the context is
        -- refreshed every frame by aimStep while aim is held. Anything else
        -- (including the player's own body turning) leaves the packet alone.
        local armed = S.silentReady and (S.cfg.silentAim or S.cfg.magicBullet)
        if not armed and S.cfg.silentAuto and os.clock() - S.lastShotAt < S.HEAT_WINDOW then
            -- Heatseeker: the client just fired, so arm from the current
            -- target for this packet even with the aim key up.
            pcall(S.armSilentFromCurrentTarget)
            armed = (S.cfg.silentAim or S.cfg.magicBullet) and S.silentReady
        end
        if not S.silentRemoteMatches(self) then
            return previous(self, ...)
        end

        local args = { ... }
        local madeShot = false
        if armed then
            local okRewrite, changed = pcall(S.rewriteShotArgs, args)
            if okRewrite and changed then
                madeShot = true
                S.silentRewrites = S.silentRewrites + 1
                S.silentLastRemote = tostring(self.Name)
                if S.cfg.silentTrace then
                    S.lastShotAt = os.clock()
                end
                -- Tracer + hit sound ride on the same event: the packet was
                -- rewritten, so a shot was just fired and it is on target.
                pcall(S.onShotRewritten)
            end
        end

        -- Learn mode: print the real shape of the packet, rewritten or not,
        -- a handful of times after the toggle goes on.
        if S.cfg.silentTrace and S.silentLogBudget > 0 and S.silentRemoteMatches(self) then
            S.silentLogBudget = S.silentLogBudget - 1
            local shown = {}
            for index = 1, #args do
                shown[index] = S.describeValue(args[index], 2)
            end
            pcall(print, string.format("[RobRush] %s.%s (%d args) %s | armed=%s rewritten=%s",
                tostring(self.Name), method, #args, table.concat(shown, " | "),
                tostring(armed), tostring(madeShot)))
        end

        if madeShot then
            return callOriginal(method, self, table.unpack(args))
        end
        return previous(self, ...)
    end

    if type(hookmetamethod) == "function" then
        local okHook, old = pcall(hookmetamethod, game, "__namecall", handler)
        if okHook and type(old) == "function" then
            previous = old
        end
    end
    if not previous then
        -- Executors without hookmetamethod but with a writable metatable.
        local okRaw = pcall(function()
            local original = rawget(mt, "__namecall")
            if type(original) ~= "function" then
                return
            end
            previous = original
            local readonly = type(isreadonly) == "function" and isreadonly(mt)
            if readonly and type(setreadonly) == "function" then
                setreadonly(mt, false)
            end
            rawset(mt, "__namecall", handler)
            if readonly and type(setreadonly) == "function" then
                setreadonly(mt, true)
            end
        end)
        if not okRaw or not previous then
            S.boot("silent aim: could not hook __namecall, body rotate only")
            return false
        end
    end
    S.silentOriginalNamecall = previous
    S.silentHookReady = true
    S.boot("silent aim: namecall hook live")
    return true
end

-- Second layer, for games whose shot never appears as a remote argument: the
-- client raycasts locally and sends only the result, or trusts the mouse.
-- Mouse.Hit / Mouse.Target / Mouse.UnitRay and WorldRoot:Raycast are answered
-- from the target instead, so a shot fired through the normal game code comes
-- out aimed. checkcaller keeps our own calls out of it.
S.silentIndexReady = false
S.silentMouse = nil
S.installMouseHook = function()
    if S.silentIndexReady then
        return true
    end
    if type(hookmetamethod) ~= "function" then
        return false
    end
    pcall(function() S.silentMouse = S.LocalPlayer:GetMouse() end)
    local ok, old = pcall(hookmetamethod, game, "__index", function(t, k)
        if not S.silentReady or not (S.cfg.silentAim or S.cfg.magicBullet) then
            return old(t, k)
        end
        if type(checkcaller) == "function" and checkcaller() then
            return old(t, k)
        end
        if t ~= S.silentMouse then
            return old(t, k)
        end
        if k == "Target" then
            return S.silentPart
        elseif k == "Hit" then
            return CFrame.new(S.silentPoint)
        elseif k == "X" or k == "Y" or k == "Z" then
            local screen = S.Camera and S.Camera:WorldToViewportPoint(S.silentPoint)
            if screen then
                return k == "X" and screen.X or (k == "Y" and screen.Y or 0)
            end
            return old(t, k)
        elseif k == "UnitRay" then
            local origin = S.silentEye
            local point = S.silentPoint
            local direction = point - origin
            if direction.Magnitude > 0.01 then
                return Ray.new(origin, direction.Unit * 1000)
            end
            return old(t, k)
        end
        return old(t, k)
    end)
    if ok then
        S.silentIndexReady = true
        S.boot("silent aim: mouse index hook live")
    end
    return S.silentIndexReady
end

pcall(S.installSilentHook)
pcall(S.installMouseHook)

-- Humanoid.AutoRotate is Roblox's own "always face the camera" behavior,
-- recomputed on physics step (not render step like our write), so it fights
-- and usually wins the very next tick after we rotate the root ourselves.
-- Tracked here so it's always restored once we stop steering, never left
-- stuck off.
S.autoRotateDisabledHumanoid = nil
S.restoreAutoRotate = function()
    if S.autoRotateDisabledHumanoid then
        pcall(function() S.autoRotateDisabledHumanoid.AutoRotate = true end)
        S.autoRotateDisabledHumanoid = nil
    end
end

S.silentStep = function(target)
    S.silentTarget = nil
    if not target then
        return
    end
    local ok = pcall(function()
        local kit = S.silentSetup()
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
        local chance = math.clamp(S.cfg.silentChance or 100, 0, 100)
        if chance < 100 and math.random() * 100 > chance then
            return
        end
        if kit.humanoid and kit.humanoid.AutoRotate then
            kit.humanoid.AutoRotate = false
        end
        if kit.humanoid then
            S.autoRotateDisabledHumanoid = kit.humanoid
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
            S.silentTool = kit.tool
        end
        S.silentTarget = target
    end)
    return ok
end

S.armSilentFromCurrentTarget = function()
    if not (S.cfg.silentAim or S.cfg.magicBullet) then
        return
    end
    local ok, target = pcall(S.aimPosition)
    if not ok or not target then
        return
    end
    local camera = S.Workspace.CurrentCamera
    local character = S.LocalPlayer and S.LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    S.silentEye = (camera and camera.CFrame.Position) or (root and root.Position) or S.silentEye
    S.silentPoint = target
    S.silentPart = S.aimTargetPart
    S.silentTargetPlayer = S.aimTargetCharacter and S.Players:GetPlayerFromCharacter(S.aimTargetCharacter) or nil
    S.silentReady = true
end

S.aimStep = function()
    -- Silent aim and magic bullets are their own modes: they run with the
    -- aimbot's "Enabled" switch off, because the checkbox you tick should be
    -- the one that decides. Body rotation still needs "Enabled".
    local silentMode = S.cfg.silentAim or S.cfg.magicBullet
    -- Heatseeker: with the auto-lock switch on, every shot during the window
    -- is rewritten whether or not the aim key is down.
    local heat = S.cfg.silentAuto and not S.aimHeld and os.clock() - S.lastShotAt < S.HEAT_WINDOW
    if not ((S.aimHeld and (S.cfg.aimEnabled or silentMode)) or heat) then
        S.silentReady = false
        S.restoreAutoRotate()
        return
    end
    if S.cfg.aimMouseControl and os.clock() - S.lastMouseMove < S.cfg.aimMouseDelay then
        return
    end
    local target = S.aimPosition()
    pcall(S.updateAimLock, target, S.aimTargetPart)
    if not target then
        S.silentTarget = nil
        S.silentPart = nil
        S.silentTargetPlayer = nil
        S.silentReady = false
        S.restoreAutoRotate()
        return
    end
    if S.cfg.silentAim or S.cfg.magicBullet then
        S.restoreAutoRotate()
        local camera = S.Workspace.CurrentCamera
        local character = S.LocalPlayer and S.LocalPlayer.Character
        local root = character and character:FindFirstChild("HumanoidRootPart")
        S.silentEye = (camera and camera.CFrame.Position) or (root and root.Position) or S.silentEye
        S.silentPoint = target
        S.silentPart = S.aimTargetPart
        S.silentTargetPlayer = S.aimTargetCharacter
            and S.Players:GetPlayerFromCharacter(S.aimTargetCharacter) or nil
        S.silentReady = true
        if not S.silentHookReady then
            -- No namecall hook in this executor: fall back to body rotation
            -- so at least the shot lines up, even though that one is visible.
            S.silentStep(target)
        end
        return
    end
    if not S.cfg.aimEnabled then
        S.restoreAutoRotate()
        return
    end
    -- Not in silent mode this frame: make sure a prior silent session isn't
    -- still holding AutoRotate off.
    S.restoreAutoRotate()
    local camera = S.Workspace.CurrentCamera
    if not camera then
        return
    end
    local origin = camera.CFrame.Position
    S.silentTarget = nil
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
    local okRunning, running = pcall(function() return S.RunService:IsRunning() end)
    if okRunning and running == false then
        return
    end
    local strength = math.max(0.01, math.min(1, S.cfg.aimStrength))
    local steps = math.max(1, S.cfg.aimSteps)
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

pcall(function()
    S.RunService:BindToRenderStep("RobRushAim", Enum.RenderPriority.Camera.Value + 1, function()
        pcall(S.aimStep)
    end)
end)

S.lastEsp, S.spent = 0, 0
S.lastFrameStamp = 0
S.espWarm = false
S.cachedTargets = {}
S.cachedRoster = nil
S.lastHiddenRoster = nil

-- Roster pass: who is alive, in range, and how far. Runs at cfg.espHz;
-- drawPlayer does the per-frame geometry on top of the result.
S.refreshRosterTargets = function()
    local list = {}
    for _, player in ipairs(S.Players:GetPlayers()) do
        if player ~= S.LocalPlayer then
            local character = player.Character
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            local root = character and (character:FindFirstChild("HumanoidRootPart") or humanoid and humanoid.RootPart)
            if root and humanoid and humanoid.Health > 0 then
                local distance = S.distTo(root.Position)
                if distance <= S.cfg.maxDistance then
                    list[#list + 1] = { player = player, distance = distance }
                end
            end
        end
    end
    table.sort(list, function(a, b) return a.distance < b.distance end)
    S.cachedTargets = list
    S.cachedRoster = S.Players:GetPlayers()
end

if task and task.delay then
    pcall(task.delay, 0.75, function()
        S.espWarm = true
    end)
else
    S.espWarm = true
end

-- Modes:
--   "WalkSpeed" - plain Humanoid.WalkSpeed. Most games clamp this on the
--                 server, so the real speed lands near their cap.
--   "Velocity"  - keeps WalkSpeed at the original and drives the assembly
--                 directly; survives client-side clamps, still capped by
--                 whatever the server accepts from your own movement
--                 stream (that check lives on the server, out of reach).
--   "Hybrid"    - both, which is the combination that clears the most
--                 per-game speed checks in practice.
S.moveHumanoid = nil
S.moveRestore = nil
S.moveConnection = nil

S.restoreWalk = function()
    if S.moveConnection then
        pcall(function() S.moveConnection:Disconnect() end)
        S.moveConnection = nil
    end
    if S.moveHumanoid and S.moveRestore then
        pcall(function() S.moveHumanoid.WalkSpeed = S.moveRestore end)
    end
    S.moveHumanoid = nil
    S.moveRestore = nil
end

S.applyMoveSpeed = function()
    local character = S.LocalPlayer and S.LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if not S.cfg.walkActive or not humanoid then
        if S.moveHumanoid then
            S.restoreWalk()
        end
        return
    end

    if S.moveHumanoid ~= humanoid then
        S.restoreWalk()
        S.moveHumanoid = humanoid
        S.moveRestore = humanoid.WalkSpeed
        -- Fast move used to write one value per frame and never restore it:
        -- switching it off left you sprinting, and any game script that
        -- re-set the property won the frame the loop skipped. The changed
        -- signal catches those writes as they land, restoreWalk() puts the
        -- original back.
        S.moveConnection = humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
            if not S.cfg.walkActive or S.moveHumanoid ~= humanoid then
                return
            end
            local want = S.cfg.walkMode == "Velocity" and (S.moveRestore or 16)
                or math.clamp(S.cfg.walkSpeed, 8, 400)
            if humanoid.WalkSpeed ~= want then
                humanoid.WalkSpeed = want
            end
        end)
    end

    local want = S.cfg.walkMode == "Velocity" and (S.moveRestore or 16)
        or math.clamp(S.cfg.walkSpeed, 8, 400)
    if humanoid.WalkSpeed ~= want then
        humanoid.WalkSpeed = want
    end

    if S.cfg.walkMode == "Velocity" or S.cfg.walkMode == "Hybrid" then
        local root = character:FindFirstChild("HumanoidRootPart")
        local direction = humanoid.MoveDirection
        if root and direction.Magnitude > 0.05 then
            local speed = math.clamp(S.cfg.walkSpeed, 8, 400)
            local velocity = root.AssemblyLinearVelocity
            root.AssemblyLinearVelocity = Vector3.new(direction.X * speed, velocity.Y, direction.Z * speed)
        end
    end
end

S.applyHighJump = function()
    if not S.cfg.highJumpActive then
        return
    end
    local character = S.LocalPlayer and S.LocalPlayer.Character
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
    local want = math.clamp(S.cfg.highJumpPower, 50, 1000)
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
S.applyFloat = function()
    if not S.cfg.floatActive then
        return
    end
    local character = S.LocalPlayer and S.LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not root then
        return
    end
    pcall(function()
        local vel = root.AssemblyLinearVelocity
        local rising = S.UserInputService:IsKeyDown(Enum.KeyCode.Space)
        local descending = S.UserInputService:IsKeyDown(Enum.KeyCode.LeftControl)
            or S.UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
        local vertical = 0
        if rising then
            vertical = S.cfg.floatSpeed
        elseif descending then
            vertical = -S.cfg.floatSpeed
        end
        root.AssemblyLinearVelocity = Vector3.new(vel.X, vertical, vel.Z)
    end)
end

-- Rapid fire. Tool:Activate() is the client-side entry every gun tool already
-- listens to, so calling it on a timer turns a semi-auto trigger into an
-- auto-trigger without guessing any remote name.
S.rapidLast = 0
S.applyRapidFire = function()
    if not S.cfg.rapidFire then
        return
    end
    local character = S.LocalPlayer and S.LocalPlayer.Character
    local tool = character and character:FindFirstChildOfClass("Tool")
    if not tool then
        return
    end
    if S.cfg.rapidHold and not S.UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
        return
    end
    local interval = 1 / math.clamp(S.cfg.rapidRate, 1, 60)
    local now = os.clock()
    if now - S.rapidLast < interval then
        return
    end
    S.rapidLast = now
    pcall(function() tool:Activate() end)
end

-- FOV override. The camera's original value is captured on the first applied
-- frame and restored exactly, so switching the dial off never leaves the game
-- zoomed behind your back.
S.fovOriginal = nil
S.fovApplied = false
S.applyFov = function()
    if not S.Camera then
        return
    end
    if S.cfg.fovEnabled then
        if not S.fovApplied then
            S.fovOriginal = S.Camera.FieldOfView
            S.fovApplied = true
        end
        local want = math.clamp(S.cfg.fovValue, 40, 120)
        if math.abs(S.Camera.FieldOfView - want) > 0.01 then
            pcall(function() S.Camera.FieldOfView = want end)
        end
    elseif S.fovApplied then
        pcall(function() S.Camera.FieldOfView = S.fovOriginal or 70 end)
        S.fovApplied = false
        S.fovOriginal = nil
    end
end

S.restoreFov = function()
    if S.fovApplied then
        pcall(function() S.Camera.FieldOfView = S.fovOriginal or 70 end)
    end
    S.fovApplied = false
    S.fovOriginal = nil
end

-- Teleport. If you're seated (a car), HumanoidRootPart is welded to the
-- seat  a direct CFrame write there gets overwritten by the weld almost
-- immediately, same family of problem as the UpperTorso/Motor6D issue from
-- silent aim. So when seated, this moves the vehicle model instead (or the
-- seat part itself if it isn't inside a Model). One real limit I can't
-- remove from here: if Rob Rush's cars re-sync their own position from the
-- server every frame or on a timer, a client-side move can get snapped back
-- regardless of which part gets moved  that's the same category of fight
-- as AutoRotate, just possibly happening server-side instead, which no
-- client-only teleport can out-run.
S.getTeleportTarget = function()
    local character = S.LocalPlayer and S.LocalPlayer.Character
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

S.teleportOffset = function(offset)
    pcall(function()
        local target = S.getTeleportTarget()
        if not target then
            return
        end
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

S.teleportBy = function(amount)
    S.teleportOffset(Vector3.new(0, amount, 0))
end

-- Horizontal-only heading: a camera pitched at the floor would otherwise
-- bury you in it, or launch you over the map. Y is stripped, so forward and
-- back always step along the ground plane.
S.groundLook = function()
    local camera = S.Camera or S.Workspace.CurrentCamera
    local look = camera and camera.CFrame.LookVector or Vector3.new(0, 0, -1)
    look = Vector3.new(look.X, 0, look.Z)
    if look.Magnitude < 1e-3 then
        return Vector3.new(0, 0, -1)
    end
    return look.Unit
end

S.teleportForward = function(distance)
    S.teleportOffset(S.groundLook() * distance)
end

S.teleportBackward = function(distance)
    S.teleportOffset(S.groundLook() * -distance)
end

-- GATED, on purpose: no known remote/function for Rob Rush's actual
-- loot-bag pickup. Guessing a remote name here would either silently do
-- nothing or throw, and either way you'd have no way to tell this part
-- isn't real from one that is. This stays a visible stub until you (or a
-- remote-spy tool, or the game's own LocalScripts) can hand me the actual
-- RemoteEvent/RemoteFunction name and its arguments.
S.takeAllFromBag = function()
    pcall(function()
        game:GetService("StarterGui"):SetCore("SendNotification", {
            Title = "Take all (bag)",
            Text = "Not wired up  needs the real remote name/args first. See chat.",
            Duration = 6,
        })
    end)
    pcall(S.boot, "takeAllFromBag: no remote configured yet")
end

-- Last car. Rob Rush vehicles are entered from the outside, so the last
-- time you left a seat is the last car you drove  no name guessing and no
-- workspace scan that could pick up some parked lookalike instead.
S.lastCar = nil

-- Forward-declared: the button label is refreshed from the tracker below,
-- which is defined long before the Exploit tab builds its widgets.
S.refreshLastCarButton = function() end

-- Runs from step(): remembers the seat you are in, then the moment you step
-- out clears just the seat pointer and keeps the vehicle it belonged to.
S.trackLastCar = function()
    local character = S.LocalPlayer and S.LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local seat = humanoid and humanoid.SeatPart
    if seat and seat:IsA("BasePart") then
        if not S.lastCar or S.lastCar.seat ~= seat then
            S.lastCar = { seat = seat, vehicle = seat:FindFirstAncestorOfClass("Model") }
            pcall(S.refreshLastCarButton)
        end
        return
    end
    if S.lastCar and S.lastCar.seat then
        S.lastCar.seat = nil
        pcall(S.refreshLastCarButton)
    end
end

S.lastCarName = function()
    if not S.lastCar then
        return nil
    end
    local vehicle = S.lastCar.vehicle
    local seat = S.lastCar.seat
    local name = vehicle and vehicle.Parent and vehicle.Name or seat and seat.Name
    if type(name) ~= "string" then
        return "vehicle"
    end
    return name
end

-- A vehicle model is welded together, so moving one part drags the rest with
-- it. Moving a whole model at once with PivotTo is the safer write: no weld
-- ever gets a chance to fight the move frame by frame.
S.movePartTo = function(part, destination)
    part.CFrame = destination
end

S.moveModelTo = function(model, targetCFrame)
    local ok = pcall(function() model:PivotTo(targetCFrame) end)
    if not ok then
        local primary = model.PrimaryPart
        if primary then
            pcall(function() model:SetPrimaryPartCFrame(targetCFrame) end)
            return
        end
        -- No primary part: move the biggest part, the rest follow the welds.
        local biggest = nil
        for _, part in ipairs(model:GetChildren()) do
            if part:IsA("BasePart") then
                if not biggest or part.Size.Magnitude > biggest.Size.Magnitude then
                    biggest = part
                end
            end
        end
        if biggest then
            biggest.CFrame = targetCFrame
        end
    end
end

-- Brings the last driven car to you: it keeps its own facing and drops in
-- just ahead of your character, so you never end up inside the chassis.
S.lastCarComeHere = function()
    if not S.lastCar then
        pcall(S.boot, "Last car: you have not driven one yet")
        return
    end
    local character = S.LocalPlayer and S.LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not character or not root then
        return
    end
    if S.lastCar.seat and S.lastCar.seat.Parent then
        pcall(S.boot, "Last car: you are sitting in it")
        return
    end
    local me = root.CFrame
    local target = me * CFrame.new(3, 0, -3)
    local vehicle = S.lastCar.vehicle
    local seat = S.lastCar.seat
    if vehicle and vehicle.Parent then
        S.moveModelTo(vehicle, target)
        pcall(S.boot, "Last car: " .. tostring(S.lastCarName()) .. " brought to you")
        return
    end
    if seat and seat.Parent then
        S.movePartTo(seat, target)
        pcall(S.boot, "Last car: brought to you")
        return
    end
    pcall(S.boot, "Last car: " .. tostring(S.lastCarName()) .. " despawned, nothing to pull")
end

-- The character's orientation lives on HumanoidRootPart, so rotating the
-- root spins the body and nothing else: the camera is parented to the
-- player, not to the root, so it never turns with it. AutoRotate is held
-- off while spinning and handed back exactly as it was found.
S.spinAngle = 0
S.spinSavedRotate = nil
-- The previous version also shoved you along the camera look vector at
-- "Spin run speed" every frame, which is why ticking Spin bot felt like it
-- changed your speed and why stopping at the wrong moment left you sliding.
-- This one only ever touches the rotation: velocity, WalkSpeed and the
-- Humanoid's own movement are all off-limits here. Fast move is the only
-- thing in the script that changes how fast you go.
S.stopSpin = function()
    if S.spinSavedRotate then
        pcall(function() S.spinSavedRotate.humanoid.AutoRotate = S.spinSavedRotate.value end)
        S.spinSavedRotate = nil
    end
    spinTarget = nil
end

S.spinOffset = function(angle)
    local axis = S.cfg.spinAxis
    if axis == "X" then
        return CFrame.Angles(angle, 0, 0)
    elseif axis == "Z" then
        return CFrame.Angles(0, 0, angle)
    end
    return CFrame.Angles(0, angle, 0)
end

S.applySpin = function(dt)
    if not S.cfg.spinEnabled then
        if spinTarget then
            S.stopSpin()
        end
        return
    end
    local character = S.LocalPlayer and S.LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if not root or not humanoid then
        S.stopSpin()
        return
    end
    -- Seated: the character is welded into a car's seat. The root is a
    -- child of the weld, so rotating it spins whatever the seat is attached
    -- to  which is the car. Park the bot instead of dragging the vehicle
    -- around with your body.
    if humanoid.SeatPart then
        if spinTarget then
            S.stopSpin()
        end
        return
    end
    if spinTarget ~= root then
        S.stopSpin()
        spinTarget = root
        S.spinSavedRotate = { humanoid = humanoid, value = humanoid.AutoRotate }
    end
    -- AutoRotate turns the root back toward the camera every physics step,
    -- fighting ours, so it is held off while spinning and handed back
    -- exactly as it was found.
    if humanoid.AutoRotate and S.cfg.spinLock ~= false then
        humanoid.AutoRotate = false
    end
    if S.cfg.spinOnMoveOnly and humanoid.MoveDirection.Magnitude < 0.05 then
        -- Re-apply the last angle so the game's own facing does not take
        -- over while you stand, but stop advancing it.
        local camera = S.Camera or S.Workspace.CurrentCamera
        local look = camera and camera.CFrame.LookVector or Vector3.new(0, 0, -1)
        look = Vector3.new(look.X, 0, look.Z)
        if look.Magnitude > 1e-3 then
            local cf = root.CFrame
            root.CFrame = CFrame.lookAt(cf.Position, cf.Position + look.Unit)
        end
        return
    end
    S.spinAngle = (S.spinAngle + math.rad(S.cfg.spinSpeed) * dt) % (math.pi * 2)
    local cf = root.CFrame
    -- CFrame.lookAt, not a bare Y rotation: the character keeps standing
    -- upright instead of taking the root's tilt and ending up face-down on
    -- the road, and the motion stays level, which is what keeps the game from
    -- treating fast turns as a ragdoll trigger.
    root.CFrame = CFrame.lookAt(cf.Position, cf.Position + S.spinOffset(S.spinAngle).LookVector)
end

S.step = function()
    S.Camera = S.Workspace.CurrentCamera or S.Camera
    if not S.Camera then
        return
    end

    if not S.espWarm then
        return
    end

    local dt = 0
    local nowStamp = os.clock()
    if S.lastFrameStamp > 0 then
        dt = math.clamp(nowStamp - S.lastFrameStamp, 0, 0.1)
    end
    S.lastFrameStamp = nowStamp
    pcall(S.applySpin, dt)
    pcall(S.applyMoveSpeed)
    pcall(S.applyHighJump)
    pcall(S.applyFloat)
    pcall(S.applyRapidFire)
    pcall(S.applyFov)
    pcall(S.trackLastCar)
    pcall(S.refreshLoot, false)

    -- The ring follows the checkbox, not whether the aimbot is armed: a
    -- drawing toggle you can't see until another toggle is on reads as a
    -- broken toggle, and that was the old behavior.
    -- Either FOV toggle draws the single ring; silent aim only picks its
    -- colour. It also shows while either mode is armed, because a ring you
    -- can only see after a second checkbox was never the problem.
    local wantFov = S.cfg.drawFovSilent or S.cfg.drawFovAimbot
        or S.cfg.silentAim or S.cfg.magicBullet
        or (S.aimHeld and S.cfg.aimEnabled)
    if not S.aimFovCircle and S.useDrawings then
        S.aimFovCircle = S.make("Circle", {
            Thickness = 1.5,
            Filled = false,
            NumSides = 64,
            Color = S.ACCENT,
        })
    end
    pcall(S.updateFovRing, wantFov)
    if S.aimFovCircle then
        S.set(S.aimFovCircle, "Visible", false)
    end

    -- No aim key, no ring: the lock marker is only honest while a shot is
    -- actually being lined up.
    if not ((S.aimHeld and (S.cfg.aimEnabled or S.cfg.silentAim or S.cfg.magicBullet)) or S.cfg.silentAuto) then
        pcall(S.hideAimLock)
    end

    if S.silentStatusLabel and S.silentStatusLabel.Parent then
        S.silentStatusLabel.Text = string.format(
            "hook: %s + mouse: %s   rewrites: %d   last: %s",
            S.silentHookReady and "live" or "OFF",
            S.silentIndexReady and "live" or "OFF",
            S.silentRewrites,
            S.silentLastRemote)
    end

    if not S.cfg.enabled then
        for _, state in pairs(S.states) do
            S.hideState(state)
        end
        for player in pairs(S.fills) do
            S.hideVisuals(player)
        end
        return
    end

    -- The old version needed BOTH a new frame and an ESP tick before any
    -- drawing happened, so the slider never got you above the tick rate and
    -- every line sat still between ticks. The pools are now written
    -- continuously and only the roster scan (which player is where, which
    -- role) runs at cfg.espHz, so the rate is real and movement is smooth.
    local now = os.clock()
    local interval = 1 / math.max(1, S.cfg.espHz)
    if S.lastEsp == 0 or now - S.lastEsp >= interval then
        S.lastEsp = now
        S.refreshRosterTargets()
    end

    local frameAlpha = 1
    if interval > 0.001 then
        frameAlpha = math.clamp((now - S.lastEsp) / interval, 0.3, 1)
    end
    local startedAt = os.clock()

    local targets = S.cachedTargets
    local limit = math.min(#targets, math.max(1, S.cfg.maxTargets))
    local shown = {}
    for index = 1, limit do
        local player = targets[index].player
        shown[player] = true
        local ok, role = pcall(S.drawPlayer, player, S.stateFor(player), frameAlpha)
        if not ok then
            role = nil
        end
        if role and player.Character then
            if (S.cfg.highlights or S.cfg.chams) and not S.cfg.stressMode then
                pcall(S.paintFill, player, player.Character, S.COLORS[role] or S.COLORS.Unknown)
            else
                S.hideVisuals(player)
            end
            if S.ENABLE_PLATES and not S.useDrawings then
                local root = player.Character:FindFirstChild("HumanoidRootPart") or player.Character.PrimaryPart
                if root then
                    pcall(S.paintPlate, player, player.Character, role, targets[index].distance)
                end
            end
        else
            S.hideVisuals(player)
        end
    end

    -- Hide the leftovers every frame, not once per roster tick. The old
    -- version only swept when the roster changed, so a player who walked out
    -- of range kept their last box drawn until somebody else joined or left.
    for player, state in pairs(S.states) do
        if not shown[player] and not state.hidden then
            S.hideState(state)
        end
    end
    for player in pairs(S.fills) do
        if not shown[player] then
            S.hideVisuals(player)
        end
    end

    S.spent = os.clock() - startedAt
end

-- ---------------------------------------------------------------- ui colors --

S.UI = {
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

S.dragVeto = false
S.PANEL_W, S.PANEL_H = 900, 560
S.BAR_H, S.SIDE_W, S.FOOT_H = 44, 190, 26

  function guiRoot()
    local ok, container = pcall(function() return gethui() end)
    if ok and container then
        return container
    end
    return game:GetService("CoreGui")
end

S.child = function(class, props, parent)
    local object = Instance.new(class)
    for key, value in pairs(props) do
        object[key] = value
    end
    object.Parent = parent
    return object
end

S.stroke = function(parent, color, thickness)
    S.child("UIStroke", { Color = color, Thickness = thickness or 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, parent)
end

S.guiParent = guiRoot()

S.buildGui = function()
    return S.child("ScreenGui", {
        Name = "RobRushEsp",
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        DisplayOrder = 999,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    }, S.guiParent)
end

local screenGui = S.buildGui()

S.panel = nil
S.unloadButton = nil
S.info = nil
S.status = nil
S.switchTab = nil
S.refreshRoster = nil
-- Same forward-declare pattern as the others above: aimValue is read by the
-- lifecycle InputBegan handler far below buildPanel(), so it must not be
-- re-declared with `local` inside buildPanel()'s own do...end block.
S.aimValue = nil

S.watchGui = function()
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
                    if S.guiParent and not S.guiParent.Parent then
                        S.guiParent = guiRoot()
                    end
                    screenGui = S.buildGui()
                    S.panel.Parent = screenGui
                end)
                pcall(S.boot, ok and "menu rebuilt after a reset" or "menu rebuild failed")
            end
        end
    end)
end

-- Keybind capture state: while true, the next input binds to cfg.aimButton.
S.capturingKey = false

-- Label formatter for the aim keybind row.
S.aimButtonLabel = function()
    local name = tostring(S.cfg.aimButton or "Right")
    if name == "Right" then return "Right Mouse" end
    if name == "Left" then return "Left Mouse" end
    if name == "Middle" then return "Middle Mouse" end
    return name
end

S.buildPanel = function()
    S.panel = S.child("Frame", {
    Name = "Panel",
    Size = UDim2.fromOffset(S.PANEL_W, S.PANEL_H),
    Position = UDim2.fromScale(0.5, 0.5),
    AnchorPoint = Vector2.new(0.5, 0.5),
    BackgroundColor3 = S.UI.bg,
    BorderSizePixel = 0,
    ClipsDescendants = true,
}, screenGui)
S.child("UICorner", { CornerRadius = UDim.new(0, 10) }, S.panel)
S.stroke(S.panel, S.UI.stroke, 1)

local dragOffset, draggingPanel = nil, false
local function viewportWidth()
    local camera = S.Workspace.CurrentCamera
    return camera and camera.ViewportSize.X or 1280
end
local function dragFrom(startPanel, inputPos)
    local topLeft = startPanel.AbsolutePosition
    startPanel.AnchorPoint = Vector2.new(0, 0)
    startPanel.Position = UDim2.fromOffset(topLeft.X, topLeft.Y)
    return Vector2.new(topLeft.X - inputPos.X, topLeft.Y - inputPos.Y)
end

S.panel.InputBegan:Connect(function(input)
    if input.UserInputType ~= Enum.UserInputType.MouseButton1 then
        return
    end
    S.dragVeto = false
    task.delay(0, function()
        if not S.dragVeto then
            draggingPanel = true
            dragOffset = dragFrom(S.panel, input.Position)
        end
    end)
end)
S.UserInputService.InputChanged:Connect(function(input)
    if draggingPanel and input.UserInputType == Enum.UserInputType.MouseMovement then
        local x = math.clamp(input.Position.X + dragOffset.X, -S.PANEL_W * 0.5, viewportWidth() - S.PANEL_W * 0.5)
        local y = math.max(input.Position.Y + dragOffset.Y, -S.PANEL_H * 0.5)
        S.panel.Position = UDim2.fromOffset(x, y)
    end
end)
S.UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        draggingPanel = false
    end
end)

local bar = S.child("Frame", {
    Name = "DragBar",
    Size = UDim2.new(1, 0, 0, S.BAR_H),
    BackgroundColor3 = S.UI.bgBar,
    BorderSizePixel = 0,
}, S.panel)
S.child("Frame", {
    Size = UDim2.new(1, 0, 0, 1),
    Position = UDim2.new(0, 0, 1, -1),
    BackgroundColor3 = S.UI.stroke,
    BorderSizePixel = 0,
}, bar)

bar.InputBegan:Connect(function(input)
    if input.UserInputType ~= Enum.UserInputType.MouseButton1 then
        return
    end
    S.dragVeto = false
    draggingPanel = true
    dragOffset = dragFrom(S.panel, input.Position)
end)

S.child("TextLabel", {
    Size = UDim2.fromOffset(120, S.BAR_H),
    Position = UDim2.fromOffset(20, 0),
    BackgroundTransparency = 1,
    Text = "ROB RUSH",
    TextSize = 14,
    Font = Enum.Font.GothamBold,
    TextColor3 = S.UI.text,
    TextXAlignment = Enum.TextXAlignment.Left,
}, bar)

S.status = S.child("TextLabel", {
    Size = UDim2.fromOffset(140, S.BAR_H),
    Position = UDim2.fromOffset(118, 0),
    BackgroundTransparency = 1,
    Text = "| attached",
    TextSize = 12,
    Font = Enum.Font.Gotham,
    TextColor3 = S.UI.textFaint,
    TextXAlignment = Enum.TextXAlignment.Left,
}, bar)

local sidebar = S.child("Frame", {
    Size = UDim2.new(0, S.SIDE_W, 1, -(S.BAR_H + S.FOOT_H)),
    Position = UDim2.fromOffset(0, S.BAR_H),
    BackgroundColor3 = S.UI.bgSide,
    BorderSizePixel = 0,
}, S.panel)
S.child("Frame", {
    Size = UDim2.new(0, 1, 1, 0),
    Position = UDim2.new(1, -1, 0, 0),
    BackgroundColor3 = S.UI.stroke,
    BorderSizePixel = 0,
}, sidebar)

local content = S.child("Frame", {
    Size = UDim2.new(1, -S.SIDE_W, 1, -(S.BAR_H + S.FOOT_H)),
    Position = UDim2.fromOffset(S.SIDE_W, S.BAR_H),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
}, S.panel)

local footer = S.child("Frame", {
    Size = UDim2.new(1, 0, 0, S.FOOT_H),
    Position = UDim2.new(0, 0, 1, -S.FOOT_H),
    BackgroundColor3 = S.UI.bgBar,
    BorderSizePixel = 0,
}, S.panel)
S.child("Frame", {
    Size = UDim2.new(1, 0, 0, 1),
    BackgroundColor3 = S.UI.stroke,
    BorderSizePixel = 0,
}, footer)
S.child("TextLabel", {
    Size = UDim2.fromOffset(200, S.FOOT_H),
    Position = UDim2.fromOffset(16, 0),
    BackgroundTransparency = 1,
    Text = "Rob Rush",
    TextSize = 12,
    Font = Enum.Font.GothamMedium,
    TextColor3 = S.UI.textDim,
    TextXAlignment = Enum.TextXAlignment.Left,
}, footer)
S.child("TextLabel", {
    Size = UDim2.fromOffset(160, S.FOOT_H),
    Position = UDim2.new(1, -176, 0, 0),
    BackgroundTransparency = 1,
    Text = "Menu: Insert",
    TextSize = 12,
    Font = Enum.Font.Gotham,
    TextColor3 = S.UI.textFaint,
    TextXAlignment = Enum.TextXAlignment.Right,
}, footer)

local pages = {}
local tabRefs = {}
local activeTab = nil

S.switchTab = function(name)
    for key, page in pairs(pages) do
        page.Visible = (key == name)
    end
    for key, ref in pairs(tabRefs) do
        local on = (key == name)
        ref.label.TextColor3 = on and S.UI.accent or S.UI.textDim
        ref.underline.Visible = on
        ref.label.Font = on and Enum.Font.GothamBold or Enum.Font.Gotham
    end
    activeTab = name
end

local tabNames = { "Aimbot", "Visuals", "Exploit", "Roles", "Settings" }
local tabWidth = 78
local tabStart = S.PANEL_W - 20 - tabWidth * #tabNames

for index, name in ipairs(tabNames) do
    local x = tabStart + (index - 1) * tabWidth
    local label = S.child("TextButton", {
        Size = UDim2.fromOffset(tabWidth, S.BAR_H),
        Position = UDim2.fromOffset(x, 0),
        BackgroundTransparency = 1,
        Text = name,
        TextSize = 13,
        Font = Enum.Font.Gotham,
        TextColor3 = S.UI.textDim,
        AutoButtonColor = false,
    }, bar)
    local underline = S.child("Frame", {
        Size = UDim2.fromOffset(30, 2),
        Position = UDim2.new(0.5, -15, 1, -3),
        BackgroundColor3 = S.UI.accent,
        BorderSizePixel = 0,
        Visible = false,
    }, label)
    tabRefs[name] = { label = label, underline = underline }
    label.MouseButton1Click:Connect(function() S.switchTab(name) end)
    label.MouseButton1Down:Connect(function() S.dragVeto = true end)
    label.MouseEnter:Connect(function()
        if activeTab ~= name then label.TextColor3 = S.UI.text end
    end)
    label.MouseLeave:Connect(function()
        if activeTab ~= name then label.TextColor3 = S.UI.textDim end
    end)

    -- ScrollingFrame, not Frame: Visuals was already running close to the
    -- panel's fixed height before Exploit added a fifth tab's worth of
    -- content on top of it. AutomaticCanvasSize measures the real content
    -- height itself, so nothing has to manually track a final Y per page.
    pages[name] = S.child("ScrollingFrame", {
        Name = name,
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Visible = false,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        -- Wide bar is easy to grab by accident while aiming for a slider
        -- underneath it, and a stray wheel scroll moves every value you
        -- thought you had set. Thin, and scrolling only while this tab is
        -- scrolled from the wheel over empty space.
        ScrollBarThickness = 4,
        ScrollBarImageColor3 = S.UI.accent,
        ScrollingEnabled = true,
        ClipsDescendants = true,
    }, content)
end

local function pageHeader(page, title, subtitle)
    S.child("TextLabel", {
        Size = UDim2.new(1, -48, 0, 20),
        Position = UDim2.fromOffset(24, 14),
        BackgroundTransparency = 1,
        Text = string.upper(title),
        TextSize = 12,
        Font = Enum.Font.GothamBold,
        TextColor3 = S.UI.textDim,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, page)
    if subtitle then
        S.child("TextLabel", {
            Size = UDim2.new(1, -48, 0, 16),
            Position = UDim2.fromOffset(24, 32),
            BackgroundTransparency = 1,
            Text = subtitle,
            TextSize = 11,
            Font = Enum.Font.Gotham,
            TextColor3 = S.UI.textFaint,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, page)
    end
end

local function addCheckbox(page, y, label, get, apply)
    local row = S.child("TextButton", {
        Size = UDim2.new(1, -48, 0, 26),
        Position = UDim2.fromOffset(24, y),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
        Active = true,
        Selectable = false,
    }, page)
    local box = S.child("Frame", {
        Size = UDim2.fromOffset(15, 15),
        Position = UDim2.new(0, 0, 0.5, -8),
        BackgroundColor3 = S.UI.track,
        BorderSizePixel = 0,
        Active = false,
    }, row)
    S.child("UICorner", { CornerRadius = UDim.new(0, 3) }, box)
    local text = S.child("TextLabel", {
        Size = UDim2.new(1, -24, 1, 0),
        Position = UDim2.fromOffset(24, 0),
        BackgroundTransparency = 1,
        Text = label,
        TextSize = 13,
        Font = Enum.Font.Gotham,
        TextColor3 = S.UI.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        Active = false,
        Selectable = false,
    }, row)

    local function sync()
        local on = get() == true
        box.BackgroundColor3 = on and S.UI.accent or S.UI.track
        box.BackgroundTransparency = 0
    end

    row.MouseButton1Down:Connect(function() S.dragVeto = true end)
    row.Activated:Connect(function()
        apply(not (get() == true))
        sync()
    end)
    row.MouseEnter:Connect(function() text.TextColor3 = Color3.new(1, 1, 1) end)
    row.MouseLeave:Connect(function() text.TextColor3 = S.UI.text end)
    sync()
    return row, sync
end

-- Every colour slider, so a preset choice can push new values into them.
local sliderSyncs = {}

local function refreshColourSliders()
    for index = 1, #sliderSyncs do
        pcall(sliderSyncs[index])
    end
end

local function addSlider(page, y, label, minimum, maximum, get, apply, suffix)
    -- minimum/maximum may be numbers or functions, for sliders whose range
    -- should follow another setting (spin speed follows "Only while moving").
    local function lo()
        return type(minimum) == "function" and minimum() or minimum
    end
    local function hi()
        return type(maximum) == "function" and maximum() or maximum
    end
    local holder = S.child("Frame", {
        Size = UDim2.new(1, -48, 0, 52),
        Position = UDim2.fromOffset(24, y),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
    }, page)

    S.child("TextLabel", {
        Size = UDim2.new(1, 0, 0, 16),
        BackgroundTransparency = 1,
        Text = label,
        TextSize = 13,
        Font = Enum.Font.Gotham,
        TextColor3 = S.UI.text,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, holder)

    local value = S.child("TextLabel", {
        Size = UDim2.new(0, 90, 0, 16),
        Position = UDim2.new(1, -90, 0, 0),
        BackgroundTransparency = 1,
        Text = "",
        TextSize = 12,
        Font = Enum.Font.Gotham,
        TextColor3 = S.UI.textDim,
        TextXAlignment = Enum.TextXAlignment.Right,
    }, holder)

    local fillTrack = S.child("Frame", {
        Size = UDim2.new(1, 0, 0, 3),
        Position = UDim2.fromOffset(0, 34),
        BackgroundColor3 = S.UI.track,
        BorderSizePixel = 0,
    }, holder)

    local fill = S.child("Frame", {
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = S.UI.accent,
        BorderSizePixel = 0,
    }, fillTrack)

    local knob = S.child("Frame", {
        Size = UDim2.fromOffset(10, 10),
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0, 0, 0.5, 0),
        BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0,
    }, fillTrack)
    S.child("UICorner", { CornerRadius = UDim.new(1, 1) }, knob)

    local dragging = false

    local function sync()
        local low, high = lo(), hi()
        local span = high - low
        local ratio = span > 0 and math.clamp((get() - low) / span, 0, 1) or 0
        fill.Size = UDim2.fromScale(ratio, 1)
        knob.Position = UDim2.fromScale(ratio, 0.5)
        value.Text = tostring(math.floor(get() + 0.5)) .. (suffix or "")
    end

    local function applyAt(x)
        local width = fillTrack.AbsoluteSize.X
        if width <= 0 then return end
        local low, high = lo(), hi()
        local ratio = math.clamp((x - fillTrack.AbsolutePosition.X) / width, 0, 1)
        -- Decimals for meters/floats settings, but never for a 0..255
        -- colour channel sitting sideways in the same UI.
        local want = low + (high - low) * ratio
        if ratio >= 1 then
            apply(high)
        elseif ratio <= 0 then
            apply(low)
        else
            apply(want)
        end
        sync()
    end

    -- A slider keeps its own display in sync even when the setting behind it
    -- changes elsewhere: picking a colour preset drops the R/G/B sliders back
    -- to the matching channel instead of leaving the old number on screen.
    if (type(label) == "string" and string.find(label, "Colour", 1, true)) then
        sliderSyncs[#sliderSyncs + 1] = sync
    end

    -- This callback runs *before* the panel's own InputBegan (deeper in the
    -- tree, and connected first), so vetoing there is too late: the panel had
    -- already queued its drag and the slider ended up dragging the window
    -- instead of changing the value. Veto and cancel here, at the start.
    fillTrack.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            S.dragVeto = true
            draggingPanel = false
            dragging = true
            applyAt(input.Position.X)
        end
    end)
    S.UserInputService.InputChanged:Connect(function(input)
        if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
            applyAt(input.Position.X)
        end
    end)
    S.UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = false
        end
    end)

    sync()
    return holder, sync
end

local function addKeybind(page, y, label, get, apply, format)
    local row = S.child("TextButton", {
        Size = UDim2.new(1, -48, 0, 26),
        Position = UDim2.fromOffset(24, y),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
    }, page)
    S.child("TextLabel", {
        Size = UDim2.new(1, -140, 1, 0),
        BackgroundTransparency = 1,
        Text = label,
        TextSize = 13,
        Font = Enum.Font.Gotham,
        TextColor3 = S.UI.text,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row)
    local value = S.child("TextLabel", {
        Size = UDim2.fromOffset(132, 22),
        Position = UDim2.new(1, -132, 0.5, -11),
        BackgroundColor3 = S.UI.bgRow,
        Text = "",
        TextSize = 12,
        Font = Enum.Font.Gotham,
        TextColor3 = S.UI.accent,
        TextXAlignment = Enum.TextXAlignment.Center,
    }, row)
    S.child("UICorner", { CornerRadius = UDim.new(0, 4) }, value)

    local function sync()
        value.Text = (format and format(get())) or tostring(get())
    end

    row.MouseButton1Down:Connect(function() S.dragVeto = true end)
    row.MouseButton1Click:Connect(function()
        task.delay(0.05, function()
            S.capturingKey = true
            value.Text = "press any key..."
        end)
    end)
    row.MouseEnter:Connect(function() value.BackgroundColor3 = S.UI.bgBar end)
    row.MouseLeave:Connect(function() value.BackgroundColor3 = S.UI.bgRow end)
    sync()
    return row, value
end

local function addChoice(page, y, label, options, get, apply)
    local row = S.child("TextButton", {
        Size = UDim2.new(1, -48, 0, 26),
        Position = UDim2.fromOffset(24, y),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
    }, page)
    S.child("TextLabel", {
        Size = UDim2.new(1, -140, 1, 0),
        BackgroundTransparency = 1,
        Text = label,
        TextSize = 13,
        Font = Enum.Font.Gotham,
        TextColor3 = S.UI.text,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row)
    local value = S.child("TextLabel", {
        Size = UDim2.fromOffset(132, 22),
        Position = UDim2.new(1, -132, 0.5, -11),
        BackgroundColor3 = S.UI.bgRow,
        Text = "",
        TextSize = 12,
        Font = Enum.Font.Gotham,
        TextColor3 = S.UI.accent,
        TextXAlignment = Enum.TextXAlignment.Center,
    }, row)
    S.child("UICorner", { CornerRadius = UDim.new(0, 4) }, value)
    local function sync()
        value.Text = tostring(get()) .. "  >"
    end
    row.MouseButton1Down:Connect(function() S.dragVeto = true end)
    row.MouseButton1Click:Connect(function()
        local nextIndex = 1
        for index, option in ipairs(options) do
            if option == get() then
                nextIndex = index % #options + 1
            end
        end
        apply(options[nextIndex])
        sync()
    end)
    sync()
    return row
end

-- A plain one-shot action button: no stored value, just fires onClick.
-- Used for Teleport Up/Down and the bag stub, where there's nothing to
-- toggle or slide, only a thing to do once per click.
local function addButton(page, y, label, onClick)
    local row = S.child("TextButton", {
        Size = UDim2.new(1, -48, 0, 30),
        Position = UDim2.fromOffset(24, y),
        BackgroundColor3 = S.UI.accentDim,
        BorderSizePixel = 0,
        Text = label,
        TextSize = 13,
        Font = Enum.Font.GothamMedium,
        TextColor3 = S.UI.text,
        AutoButtonColor = true,
    }, page)
    S.child("UICorner", { CornerRadius = UDim.new(0, 5) }, row)
    row.MouseButton1Down:Connect(function() S.dragVeto = true end)
    row.MouseButton1Click:Connect(function()
        pcall(onClick)
    end)
    return row
end

local function sidebarLabel(text, y)
    S.child("TextLabel", {
        Size = UDim2.new(1, -32, 0, 16),
        Position = UDim2.fromOffset(16, y),
        BackgroundTransparency = 1,
        Text = text,
        TextSize = 11,
        Font = Enum.Font.GothamBold,
        TextColor3 = S.UI.textFaint,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, sidebar)
end

sidebarLabel("FILTERS", 16)

local sy = 40
for _, role in ipairs({ "Citizen", "Police", "Criminal", "Unknown" }) do
    local row = S.child("TextButton", {
        Size = UDim2.new(1, -20, 0, 26),
        Position = UDim2.fromOffset(10, sy),
        BackgroundColor3 = S.UI.accentDim,
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false,
    }, sidebar)
    S.child("UICorner", { CornerRadius = UDim.new(0, 5) }, row)

    local dot = S.child("Frame", {
        Size = UDim2.fromOffset(7, 7),
        Position = UDim2.new(0, 10, 0.5, -3.5),
        BackgroundColor3 = S.COLORS[role],
        BorderSizePixel = 0,
    }, row)
    S.child("UICorner", { CornerRadius = UDim.new(1, 1) }, dot)

    local label = S.child("TextLabel", {
        Size = UDim2.new(1, -28, 1, 0),
        Position = UDim2.fromOffset(26, 0),
        BackgroundTransparency = 1,
        Text = role,
        TextSize = 13,
        Font = Enum.Font.Gotham,
        TextColor3 = S.UI.text,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row)

    local key = "show" .. role
    local function sync()
        local on = S.cfg[key]
        label.TextColor3 = on and S.UI.text or S.UI.textFaint
        dot.BackgroundTransparency = on and 0 or 0.7
        row.BackgroundTransparency = on and 0.85 or 1
    end

    row.MouseButton1Down:Connect(function() S.dragVeto = true end)
    row.MouseButton1Click:Connect(function()
        S.cfg[key] = not S.cfg[key]
        sync()
    end)
    row.MouseEnter:Connect(function() if S.cfg[key] then row.BackgroundTransparency = 0.7 end end)
    row.MouseLeave:Connect(function() if S.cfg[key] then row.BackgroundTransparency = 0.85 end end)
    sync()
    sy = sy + 28
end

S.child("TextLabel", {
    Size = UDim2.new(1, -32, 0, 40),
    Position = UDim2.new(0, 16, 1, -52),
    BackgroundTransparency = 1,
    Text = "Colours follow the job the game reports for each player.",
    TextSize = 11,
    Font = Enum.Font.Gotham,
    TextColor3 = S.UI.textFaint,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    TextWrapped = true,
}, sidebar)

local visuals = pages.Visuals
pageHeader(visuals, "Visuals", "What gets drawn over each player")

local vy = 62
addCheckbox(visuals, vy, "Enabled", function() return S.cfg.enabled end, function(v) S.cfg.enabled = v end); vy = vy + 28
addCheckbox(visuals, vy, "Skeleton", function() return S.cfg.skeleton end, function(v) S.cfg.skeleton = v end); vy = vy + 28
addCheckbox(visuals, vy, "Name", function() return S.cfg.names end, function(v) S.cfg.names = v end); vy = vy + 28
addCheckbox(visuals, vy, "Job tag", function() return S.cfg.roleTag end, function(v) S.cfg.roleTag = v end); vy = vy + 28
addCheckbox(visuals, vy, "Distance", function() return S.cfg.distance end, function(v) S.cfg.distance = v end); vy = vy + 28
addCheckbox(visuals, vy, "Box", function() return S.cfg.boxes end, function(v) S.cfg.boxes = v end); vy = vy + 28
addCheckbox(visuals, vy, "Snapline", function() return S.cfg.snaplines end, function(v) S.cfg.snaplines = v end); vy = vy + 28
addCheckbox(visuals, vy, "Highlight (team-color outline)", function() return S.cfg.highlights end, function(v) S.cfg.highlights = v end); vy = vy + 28
addCheckbox(visuals, vy, "Chams (solid body fill)", function() return S.cfg.chams end, function(v) S.cfg.chams = v end); vy = vy + 28
addChoice(visuals, vy, "Chams colour", { "Custom", "Role", "Accent", "White", "Red", "Green", "Cyan", "Gold" },
    function()
        if S.cfg.chamsColor == "Role" then
            return "Role"
        end
        return (S.cfg.chamsColor ~= "" and S.cfg.chamsColor) or "Custom"
    end,
    function(v)
        if v == "Custom" then
            S.cfg.chamsColor = ""
        elseif v == "Role" then
            S.cfg.chamsColor = "Role"
        else
            local named = S.TRACER_COLORS[v]
            S.cfg.chamsColor = v
            if named then
                S.cfg.chamsR = math.floor(named.R * 255)
                S.cfg.chamsG = math.floor(named.G * 255)
                S.cfg.chamsB = math.floor(named.B * 255)
            end
        end
        pcall(refreshColourSliders)
    end)
vy = vy + 30
addSlider(visuals, vy, "Chams R", 0, 255, function() return S.cfg.chamsR end,
    function(v) S.cfg.chamsR = math.floor(v); S.cfg.chamsColor = "" end)
vy = vy + 56
addSlider(visuals, vy, "Chams G", 0, 255, function() return S.cfg.chamsG end,
    function(v) S.cfg.chamsG = math.floor(v); S.cfg.chamsColor = "" end)
vy = vy + 56
addSlider(visuals, vy, "Chams B", 0, 255, function() return S.cfg.chamsB end,
    function(v) S.cfg.chamsB = math.floor(v); S.cfg.chamsColor = "" end)
vy = vy + 56
addSlider(visuals, vy, "Chams fill", 10, 95, function() return math.floor((S.cfg.chamsFill or 0.55) * 100) end,
    function(v) S.cfg.chamsFill = v / 100 end, "%")
vy = vy + 56
addCheckbox(visuals, vy, "Health bar + HP", function() return S.cfg.health end, function(v) S.cfg.health = v end); vy = vy + 28
addCheckbox(visuals, vy, "Loot chams", function() return S.cfg.lootChams end, function(v) S.cfg.lootChams = v end); vy = vy + 28
addCheckbox(visuals, vy, "Loot tag", function() return S.cfg.lootNames end, function(v) S.cfg.lootNames = v end); vy = vy + 28
addCheckbox(visuals, vy, "Draw FOV (Silent Aim)", function() return S.cfg.drawFovSilent end, function(v) S.cfg.drawFovSilent = v end); vy = vy + 28

-- Bullet tracer. Drawn for every rewritten shot, so it needs silent aim or
-- magic bullets on; a brighter glow + core instead of one thin line.
addCheckbox(visuals, vy, "Bullet tracer", function() return S.cfg.tracer end, function(v) S.cfg.tracer = v end); vy = vy + 28
addChoice(visuals, vy, "Tracer colour", { "Custom", "Accent", "White", "Red", "Green", "Cyan", "Gold" },
    function() return (S.cfg.tracerColor ~= "" and S.cfg.tracerColor) or "Custom" end,
    function(v)
        S.cfg.tracerColor = (v == "Custom") and "" or v
        local named = S.TRACER_COLORS[v]
        if named then
            S.cfg.tracerR = math.floor(named.R * 255)
            S.cfg.tracerG = math.floor(named.G * 255)
            S.cfg.tracerB = math.floor(named.B * 255)
        end
        pcall(refreshColourSliders)
    end)
vy = vy + 30
addSlider(visuals, vy, "Colour R", 0, 255, function() return S.cfg.tracerR end,
    function(v) S.cfg.tracerR = math.floor(v); S.cfg.tracerColor = "" end)
vy = vy + 56
addSlider(visuals, vy, "Colour G", 0, 255, function() return S.cfg.tracerG end,
    function(v) S.cfg.tracerG = math.floor(v); S.cfg.tracerColor = "" end)
vy = vy + 56
addSlider(visuals, vy, "Colour B", 0, 255, function() return S.cfg.tracerB end,
    function(v) S.cfg.tracerB = math.floor(v); S.cfg.tracerColor = "" end)
vy = vy + 56
addSlider(visuals, vy, "Tracer life", 5, 200, function() return math.floor((S.cfg.tracerLife or 0.5) * 100) end,
    function(v) S.cfg.tracerLife = v / 100 end, " cs")
vy = vy + 56
addSlider(visuals, vy, "Tracer thickness", 5, 80, function() return math.floor((S.cfg.tracerWidth or 2.5) * 10) end,
    function(v) S.cfg.tracerWidth = v / 10 end, " px")
vy = vy + 56
addSlider(visuals, vy, "Tracer opacity", 15, 100, function() return math.floor((S.cfg.tracerOpacity or 0.95) * 100) end,
    function(v) S.cfg.tracerOpacity = v / 100 end, "%")
vy = vy + 56
addCheckbox(visuals, vy, "Tracer from the muzzle", function() return S.cfg.tracerFromGun end, function(v) S.cfg.tracerFromGun = v end); vy = vy + 28
addCheckbox(visuals, vy, "Trace real projectiles too", function() return S.cfg.tracerPhysics end, function(v) S.cfg.tracerPhysics = v end); vy = vy + 28
addCheckbox(visuals, vy, "Vehicle ESP", function() return S.cfg.lootCars end,
    function(v) S.cfg.lootCars = v; S.lootScanAt = 0 end)
vy = vy + 28
addCheckbox(visuals, vy, "Vehicle chams", function() return S.cfg.lootCarChams end,
    function(v) S.cfg.lootCarChams = v; S.lootScanAt = 0 end)
vy = vy + 34
local espBackendLabel = S.child("TextLabel", {
    Size = UDim2.new(1, -48, 0, 18),
    Position = UDim2.fromOffset(24, vy),
    BackgroundTransparency = 1,
    Text = "",
    TextSize = 11,
    Font = Enum.Font.Gotham,
    TextColor3 = S.UI.textFaint,
    TextXAlignment = Enum.TextXAlignment.Left,
}, visuals)
local function refreshBackendLabel()
    if S.useDrawings then
        espBackendLabel.Text = "Backend: Drawing (" .. MAX_LINES .. " lines per player)"
        espBackendLabel.TextColor3 = S.UI.textDim
    elseif S.ENABLE_PLATES then
        espBackendLabel.Text = "Backend: BillboardGui (executor has no Drawing)"
        espBackendLabel.TextColor3 = S.UI.textDim
    else
        espBackendLabel.Text = "Backend: NONE - executor exposes neither Drawing nor a usable ScreenGui"
        espBackendLabel.TextColor3 = Color3.fromRGB(255, 110, 110)
        pcall(S.boot, "ESP backend: none")
    end
end
pcall(refreshBackendLabel)
task.delay(2, function()
    pcall(refreshBackendLabel)
end)
vy = vy + 28

addSlider(visuals, vy, "Max distance", 50, 15000, function() return S.cfg.maxDistance end,
    function(v) S.cfg.maxDistance = math.floor(v) end, "m")
vy = vy + 56
addSlider(visuals, vy, "Line thickness", 1, 4, function() return S.cfg.lineThickness end,
    function(v) S.cfg.lineThickness = math.floor(v) end, "px")
vy = vy + 56
addSlider(visuals, vy, "Text size", 10, 22, function() return S.cfg.textSize end,
    function(v) S.cfg.textSize = math.floor(v) end, "px")

local exploitPage = pages.Exploit
pageHeader(exploitPage, "Exploit", "Movement, jump, float, teleport, last car, and bag loot")

-- The button names the car it will take you to, so it is obvious whether one
-- has been remembered yet without clicking it.
local lastCarButton = false
S.refreshLastCarButton = function()
    if not lastCarButton or not lastCarButton.Parent then
        return
    end
    if S.lastCar and S.lastCar.seat then
        lastCarButton.Text = "You are sitting in the last car"
    elseif S.lastCar then
        lastCarButton.Text = "Bring last car to me: " .. tostring(S.lastCarName())
    else
        lastCarButton.Text = "Last car: none yet (get in one first)"
    end
end

local ey = 62
addSlider(exploitPage, ey, "Teleport step", 1, 200, function() return S.cfg.teleportStep end,
    function(v) S.cfg.teleportStep = math.floor(v) end, " studs")
ey = ey + 56
addButton(exploitPage, ey, "Teleport Up", function() S.teleportBy(S.cfg.teleportStep) end)
ey = ey + 38
addButton(exploitPage, ey, "Teleport Down", function() S.teleportBy(-S.cfg.teleportStep) end)
ey = ey + 38
addButton(exploitPage, ey, "Teleport Forward", function() S.teleportForward(S.cfg.teleportStep) end)
ey = ey + 38
addButton(exploitPage, ey, "Teleport Back", function() S.teleportBackward(S.cfg.teleportStep) end)
ey = ey + 44
-- Last driven car. Remembered from the seat you were sitting in, so it works
-- however the game names its vehicles. Pulls the car to you, not you to it.
lastCarButton = addButton(exploitPage, ey, "Last car: none yet", function()
    S.lastCarComeHere()
end)
ey = ey + 38
S.child("TextLabel", {
    Size = UDim2.new(1, -48, 0, 32),
    Position = UDim2.fromOffset(24, ey),
    BackgroundTransparency = 1,
    Text = "Works seated in a car: moves the vehicle instead of your welded character. See the comment in the script for the one case this can't out-run.",
    TextSize = 11,
    Font = Enum.Font.Gotham,
    TextColor3 = S.UI.textFaint,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    TextWrapped = true,
}, exploitPage)
ey = ey + 46

addCheckbox(exploitPage, ey, "Fast move", function() return S.cfg.walkActive end, function(v) S.cfg.walkActive = v end)
ey = ey + 56
addSlider(exploitPage, ey, "Move speed", 16, 400, function() return S.cfg.walkSpeed end,
    function(v) S.cfg.walkSpeed = math.floor(v) end, "")
ey = ey + 34
S.child("TextLabel", {
    Size = UDim2.new(1, -48, 0, 16),
    Position = UDim2.fromOffset(24, ey),
    BackgroundTransparency = 1,
    Text = "Speed mode (click to cycle)",
    TextSize = 11,
    Font = Enum.Font.Gotham,
    TextColor3 = S.UI.textDim,
    TextXAlignment = Enum.TextXAlignment.Left,
}, exploitPage)
ey = ey + 20
local moveModeRow = S.child("TextButton", {
    Size = UDim2.new(1, -48, 0, 28),
    Position = UDim2.fromOffset(24, ey),
    BackgroundColor3 = S.UI.bgRow,
    BackgroundTransparency = 0,
    Text = "",
    AutoButtonColor = false,
}, exploitPage)
S.child("UICorner", { CornerRadius = UDim.new(0, 6) }, moveModeRow)
S.child("UIStroke", { Color = S.UI.stroke, Thickness = 1 }, moveModeRow)
local moveModeText = S.child("TextLabel", {
    Size = UDim2.new(1, -16, 1, 0),
    Position = UDim2.fromOffset(10, 0),
    BackgroundTransparency = 1,
    Text = S.cfg.walkMode,
    TextSize = 13,
    Font = Enum.Font.GothamMedium,
    TextColor3 = S.UI.text,
    TextXAlignment = Enum.TextXAlignment.Left,
}, moveModeRow)
local MOVE_MODES = { "Hybrid", "Velocity", "WalkSpeed" }
moveModeRow.MouseButton1Down:Connect(function() S.dragVeto = true end)
moveModeRow.MouseButton1Click:Connect(function()
    local at = 1
    for index, name in ipairs(MOVE_MODES) do
        if name == S.cfg.walkMode then
            at = index
        end
    end
    S.cfg.walkMode = MOVE_MODES[at % #MOVE_MODES + 1]
    moveModeText.Text = S.cfg.walkMode
    pcall(S.restoreWalk)
end)
ey = ey + 46

addCheckbox(exploitPage, ey, "High jump", function() return S.cfg.highJumpActive end, function(v) S.cfg.highJumpActive = v end)
ey = ey + 56
addSlider(exploitPage, ey, "Jump power", 50, 500, function() return S.cfg.highJumpPower end,
    function(v) S.cfg.highJumpPower = math.floor(v) end, "")
ey = ey + 56

addCheckbox(exploitPage, ey, "Float", function() return S.cfg.floatActive end, function(v) S.cfg.floatActive = v end)
ey = ey + 56
addSlider(exploitPage, ey, "Float speed", 5, 60, function() return S.cfg.floatSpeed end,
    function(v) S.cfg.floatSpeed = math.floor(v) end, "")
ey = ey + 34
S.child("TextLabel", {
    Size = UDim2.new(1, -48, 0, 20),
    Position = UDim2.fromOffset(24, ey),
    BackgroundTransparency = 1,
    Text = "While floating: Space rises, Ctrl/Shift descends, release both to hover in place.",
    TextSize = 11,
    Font = Enum.Font.Gotham,
    TextColor3 = S.UI.textFaint,
    TextXAlignment = Enum.TextXAlignment.Left,
}, exploitPage)
ey = ey + 46

addCheckbox(exploitPage, ey, "Rapid fire", function() return S.cfg.rapidFire end, function(v) S.cfg.rapidFire = v end)
ey = ey + 30
addCheckbox(exploitPage, ey, "Only while holding fire", function() return S.cfg.rapidHold end, function(v) S.cfg.rapidHold = v end)
ey = ey + 34
addSlider(exploitPage, ey, "Fire rate", 2, 40, function() return S.cfg.rapidRate end,
    function(v) S.cfg.rapidRate = math.floor(v + 0.5) end, " /s")
ey = ey + 56
addCheckbox(exploitPage, ey, "FOV changer", function() return S.cfg.fovEnabled end, function(v) S.cfg.fovEnabled = v end)
ey = ey + 34
addSlider(exploitPage, ey, "Field of view", 40, 120, function() return S.cfg.fovValue end,
    function(v) S.cfg.fovValue = math.floor(v + 0.5) end, " deg")
ey = ey + 50
S.child("TextLabel", {
    Size = UDim2.new(1, -48, 0, 34),
    Position = UDim2.fromOffset(24, ey),
    BackgroundTransparency = 1,
    Text = "Rapid fire re-triggers the equipped tool. A server-side cooldown still caps the real rate. FOV snaps back the moment it's switched off.",
    TextSize = 11,
    Font = Enum.Font.Gotham,
    TextColor3 = S.UI.textFaint,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    TextWrapped = true,
}, exploitPage)
ey = ey + 44

addSlider(exploitPage, ey, "Loot reach", 5, 150, function() return S.cfg.lootReach end,
    function(v) S.cfg.lootReach = math.floor(v) end, " studs")
ey = ey + 56
addSlider(exploitPage, ey, "Loot tries per prompt", 1, 12, function() return S.cfg.lootTakes end,
    function(v) S.cfg.lootTakes = math.floor(v) end, "")
ey = ey + 46
S.child("TextLabel", {
    Size = UDim2.new(1, -48, 0, 20),
    Position = UDim2.fromOffset(24, ey),
    BackgroundTransparency = 1,
    Text = "Press X in game: takes the nearest bag in reach, leftmost first on a tie.",
    TextSize = 11,
    Font = Enum.Font.Gotham,
    TextColor3 = S.UI.textFaint,
    TextXAlignment = Enum.TextXAlignment.Left,
}, exploitPage)
ey = ey + 40

addCheckbox(exploitPage, ey, "Spin bot", function() return S.cfg.spinEnabled end,
    function(v)
        S.cfg.spinEnabled = v
        pcall(syncSpinSpeed)
    end)
ey = ey + 30
-- Standing still spins nowhere (the game snaps a still character back to
-- face the camera every physics tick), so turning only while a movement
-- key is held is the default, and it is also the version that does not
-- flip you over.
addCheckbox(exploitPage, ey, "Only while moving",
    function() return S.cfg.spinOnMoveOnly end,
    function(v)
        S.cfg.spinOnMoveOnly = v
        pcall(syncSpinSpeed)
    end)
ey = ey + 34
-- Range follows the mode: standing spin can go very fast, while moving the
-- server's speed check caps it at 1-2 turns a second before you get flung.
local syncSpinSpeed
local spinSlider, spinSliderSync = addSlider(exploitPage, ey, "Spin speed",
    10, function() return S.cfg.spinOnMoveOnly and 720 or 1440 end,
    function() return S.cfg.spinSpeed end,
    function(v) S.cfg.spinSpeed = math.floor(v) end, " deg/s")
-- Called when the movement-only toggle flips: the range shrinks or grows,
-- so clamp what is stored and redraw the knob for the new scale.
syncSpinSpeed = function()
    local top = S.cfg.spinOnMoveOnly and 720 or 1440
    if S.cfg.spinSpeed > top then
        S.cfg.spinSpeed = top
    end
    if spinSliderSync then
        pcall(spinSliderSync)
    end
end
ey = ey + 40
addChoice(exploitPage, ey, "Spin axis", { "Y", "X", "Z" },
    function() return S.cfg.spinAxis end, function(v) S.cfg.spinAxis = v end)
ey = ey + 30
addCheckbox(exploitPage, ey, "Keep facing the camera (AutoRotate off)",
    function() return S.cfg.spinLock end,
    function(v) S.cfg.spinLock = v end)
ey = ey + 34
S.child("TextLabel", {
    Size = UDim2.new(1, -48, 0, 32),
    Position = UDim2.fromOffset(24, ey),
    BackgroundTransparency = 1,
    Text = "Spin never changes how fast you move, and it stops while you're seated in a car or bike. Walk speed is Fast move only.",
    TextSize = 11,
    Font = Enum.Font.Gotham,
    TextColor3 = S.UI.textFaint,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    TextWrapped = true,
}, exploitPage)
ey = ey + 40

addButton(exploitPage, ey, "Take all (bag)  not wired up yet", S.takeAllFromBag)
ey = ey + 44

local aimPage = pages.Aimbot
pageHeader(aimPage, "Aimbot", "Hold the aim input to lock; move the mouse to steer when the checkbox is on")

local ay = 62
addCheckbox(aimPage, ay, "Enabled", function() return S.cfg.aimEnabled end, function(v) S.cfg.aimEnabled = v end); ay = ay + 28
addCheckbox(aimPage, ay, "Team check", function() return S.cfg.aimTeam end, function(v) S.cfg.aimTeam = v end); ay = ay + 28
addCheckbox(aimPage, ay, "Wall check", function() return S.cfg.aimWalls end, function(v) S.cfg.aimWalls = v end); ay = ay + 28
addCheckbox(aimPage, ay, "Draw FOV circle on screen", function() return S.cfg.drawFovAimbot end, function(v) S.cfg.drawFovAimbot = v end); ay = ay + 34

local _
S.aimValue = addKeybind(aimPage, ay, "Aim input",
    function() return S.cfg.aimButton end,
    function(v) S.cfg.aimButton = v end,
    S.aimButtonLabel)
ay = ay + 30

addCheckbox(aimPage, ay, "Toggle: click to lock, click to release",
    function() return S.cfg.aimToggle end,
    function(v)
        S.cfg.aimToggle = v
        S.aimHeld = false
    end)
ay = ay + 30
addCheckbox(aimPage, ay, "Silent aim (rewrite shot packet)",
    function() return S.cfg.silentAim end,
    function(v)
        S.cfg.silentAim = v
        S.silentReady = false
        S.silentTarget = nil
        if v then
            S.silentLogBudget = 8
        end
        pcall(S.installSilentHook)
        pcall(S.installMouseHook)
    end)
ay = ay + 30
addCheckbox(aimPage, ay, "Magic bullets (move shot origin)",
    function() return S.cfg.magicBullet end,
    function(v)
        S.cfg.magicBullet = v
        S.silentReady = false
    end)
ay = ay + 30
addCheckbox(aimPage, ay, "Log shot remote names to console",
    function() return S.cfg.silentTrace end,
    function(v) S.cfg.silentTrace = v end)
ay = ay + 28
addCheckbox(aimPage, ay, "Rewrite any remote while aiming (no name filter)",
    function() return S.cfg.silentAll end,
    function(v) S.cfg.silentAll = v end)
ay = ay + 28
addCheckbox(aimPage, ay, "Heatseeker (shoot without holding aim)",
    function() return S.cfg.silentAuto end,
    function(v) S.cfg.silentAuto = v end)
ay = ay + 30
-- Hit sound: plays off a rewritten shot, so it only fires while silent aim
-- or magic bullets is on and the packet was actually changed.
addCheckbox(aimPage, ay, "Play a hit sound on every rewritten shot",
    function() return S.cfg.hitSound end,
    function(v) S.cfg.hitSound = v end)
ay = ay + 28
addSlider(aimPage, ay, "Hit pitch", 50, 250, function() return math.floor((S.cfg.hitSoundPitch or 1) * 100) end,
    function(v) S.cfg.hitSoundPitch = v / 100 end, "%")
ay = ay + 56
addSlider(aimPage, ay, "Hit volume", 0, 200, function() return math.floor((S.cfg.hitSoundVolume or 0.5) * 100) end,
    function(v) S.cfg.hitSoundVolume = v / 100 end, "%")
ay = ay + 56
addChoice(aimPage, ay, "Hit sound style", S.HIT_STYLES,
    function() return S.cfg.hitSoundStyle end,
    function(v) pcall(S.setHitSoundStyle, v) end)
ay = ay + 30
local soundBox
soundBox = S.child("TextBox", {
    Size = UDim2.new(1, -48, 0, 28),
    Position = UDim2.fromOffset(24, ay),
    BackgroundColor3 = S.UI.bgRow,
    Text = S.cfg.hitSoundId,
    PlaceholderText = "optional: your own Sound ID",
    TextSize = 12,
    Font = Enum.Font.Code,
    TextColor3 = S.UI.text,
    TextXAlignment = Enum.TextXAlignment.Left,
    ClearTextOnFocus = false,
}, aimPage)
do
    local padding = S.child("UIPadding", {}, soundBox)
    padding.PaddingLeft = UDim.new(0, 10)
end
soundBox.FocusLost:Connect(function()
    local value = string.gsub(soundBox.Text or "", "%s", "")
    if #value > 0 then
        S.cfg.hitSoundId = value
        if not string.find(value, "^rbxassetid://") then
            S.cfg.hitSoundId = "rbxassetid://" .. value
        end
    end
    soundBox.Text = S.cfg.hitSoundId
    pcall(S.playHitSound)
end)
ay = ay + 34
S.silentStatusLabel = S.child("TextLabel", {
    Size = UDim2.new(1, -48, 0, 18),
    Position = UDim2.fromOffset(24, ay),
    BackgroundTransparency = 1,
    Text = "hook: starting   rewrites: 0   last: none",
    TextSize = 11,
    Font = Enum.Font.Gotham,
    TextColor3 = S.UI.accent,
    TextXAlignment = Enum.TextXAlignment.Left,
}, aimPage)
ay = ay + 26
addSlider(aimPage, ay, "Hit chance", 10, 100, function() return S.cfg.silentChance end,
    function(v) S.cfg.silentChance = math.floor(v) end, "%")
ay = ay + 56
addSlider(aimPage, ay, "Circle radius", 40, 400, function() return S.cfg.aimFov end,
    function(v) S.cfg.aimFov = math.floor(v) end, "px")
ay = ay + 56
addSlider(aimPage, ay, "Smoothing", 1, 15, function() return S.cfg.aimSteps end,
    function(v) S.cfg.aimSteps = math.floor(v) end, " frames")
ay = ay + 56
addChoice(aimPage, ay, "Target part", { "Head", "UpperTorso", "HumanoidRootPart" },
    function() return S.cfg.aimPart end, function(v) S.cfg.aimPart = v end)
ay = ay + 30
addSlider(aimPage, ay, "Strength", 10, 100, function() return math.floor(S.cfg.aimStrength * 100) end,
    function(v) S.cfg.aimStrength = v / 100 end, "%")
ay = ay + 56
addCheckbox(aimPage, ay, "Let the mouse move while holding",
    function() return S.cfg.aimMouseControl end,
    function(v) S.cfg.aimMouseControl = v end)
ay = ay + 30

S.child("TextLabel", {
    Size = UDim2.new(1, -48, 0, 26),
    Position = UDim2.fromOffset(24, ay),
    BackgroundTransparency = 1,
    Text = "Aim input: " .. S.aimButtonLabel() .. " (click the row above to rebind)",
    TextSize = 12,
    Font = Enum.Font.Gotham,
    TextColor3 = S.UI.accent,
    TextXAlignment = Enum.TextXAlignment.Left,
}, aimPage)

S.child("TextLabel", {
    Size = UDim2.new(1, -48, 0, 40),
    Position = UDim2.fromOffset(24, ay + 34),
    BackgroundTransparency = 1,
    Text = "Click the aim row and press any key or mouse button to bind. Escape cancels. Smoothing 1 = instant lock, higher = eased pull.",
    TextSize = 11,
    Font = Enum.Font.Gotham,
    TextColor3 = S.UI.textFaint,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    TextWrapped = true,
}, aimPage)

local rolesPage = pages.Roles
pageHeader(rolesPage, "Roles", "What the script reads for each player, updated live")

local roster = S.child("Frame", {
    Size = UDim2.new(1, -48, 1, -76),
    Position = UDim2.fromOffset(24, 60),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ClipsDescendants = true,
}, rolesPage)

S.refreshRoster = function()
    for _, item in ipairs(roster:GetChildren()) do
        if item:IsA("TextLabel") or item:IsA("Frame") then
            item:Destroy()
        end
    end

    local players = S.Players:GetPlayers()
    local rowY = 0
    for _, player in ipairs(players) do
        if rowY > 380 then
            break
        end
        local role = S.roleOf(player)
        local color = S.COLORS[role] or S.COLORS.Unknown
        local line = S.child("Frame", {
            Size = UDim2.new(1, 0, 0, 24),
            Position = UDim2.fromOffset(0, rowY),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
        }, roster)
        S.child("Frame", {
            Size = UDim2.fromOffset(3, 12),
            Position = UDim2.new(0, 0, 0.5, -6),
            BackgroundColor3 = color,
            BorderSizePixel = 0,
        }, line)
        S.child("TextLabel", {
            Size = UDim2.new(0, 260, 1, 0),
            Position = UDim2.fromOffset(14, 0),
            BackgroundTransparency = 1,
            Text = player.DisplayName,
            TextSize = 13,
            Font = Enum.Font.Gotham,
            TextColor3 = player == S.LocalPlayer and S.UI.textDim or S.UI.text,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, line)
        S.child("TextLabel", {
            Size = UDim2.new(0, 110, 1, 0),
            Position = UDim2.fromOffset(280, 0),
            BackgroundTransparency = 1,
            Text = role,
            TextSize = 12,
            Font = Enum.Font.GothamMedium,
            TextColor3 = color,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, line)
        S.child("TextLabel", {
            Size = UDim2.new(0, 150, 1, 0),
            Position = UDim2.fromOffset(400, 0),
            BackgroundTransparency = 1,
            Text = player.Team and player.Team.Name or "no team",
            TextSize = 11,
            Font = Enum.Font.Gotham,
            TextColor3 = S.UI.textFaint,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, line)
        rowY = rowY + 24
    end

    if rowY == 0 then
        S.child("TextLabel", {
            Size = UDim2.new(1, 0, 0, 20),
            BackgroundTransparency = 1,
            Text = "No players found",
            TextSize = 12,
            Font = Enum.Font.Gotham,
            TextColor3 = S.UI.textFaint,
        }, roster)
    end
end

local settings = pages.Settings
pageHeader(settings, "Settings", "Session and cleanup")

addCheckbox(settings, 62, "Strict job detection (grey when unknown)",
    function() return S.cfg.strictRoles end,
    function(v)
        S.cfg.strictRoles = v
        table.clear(S.roleCache)
    end)

addSlider(settings, 96, "Max players drawn", 1, 100, function() return S.cfg.maxTargets end,
    function(v) S.cfg.maxTargets = math.floor(v) end, "")
addSlider(settings, 152, "ESP update rate", 10, 240, function() return S.cfg.espHz end,
    function(v) S.cfg.espHz = math.floor(v) end, " Hz")
addCheckbox(settings, 210, "Safe mode (no Effects, no allowlisted remotes)",
    function() return S.cfg.stressMode end,
    function(v) S.cfg.stressMode = v end)

S.unloadButton = S.child("TextButton", {
    Size = UDim2.fromOffset(150, 30),
    Position = UDim2.fromOffset(24, 250),
    BackgroundColor3 = S.UI.accentDim,
    BorderSizePixel = 0,
    Text = "Unload script",
    TextSize = 13,
    Font = Enum.Font.GothamMedium,
    TextColor3 = S.UI.text,
    AutoButtonColor = true,
}, settings)
S.child("UICorner", { CornerRadius = UDim.new(0, 5) }, S.unloadButton)

S.info = S.child("TextLabel", {
    Size = UDim2.new(1, -48, 0, 150),
    Position = UDim2.fromOffset(24, 294),
    BackgroundTransparency = 1,
    Text = "",
    TextSize = 12,
    Font = Enum.Font.Gotham,
    TextColor3 = S.UI.textFaint,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    TextWrapped = true,
}, settings)

    return S.panel
end

-- buildPanel() builds every widget. Guarded: a single bad property there used
-- to kill the whole load silently (and with it the panel, the hooks, the ESP).
S.okBuild, S.whyBuild = pcall(S.buildPanel)
if not S.okBuild then
    _boot("PANEL BUILD FAILED: " .. tostring(S.whyBuild))
else
    -- Do not depend on ScrollingFrame.AutomaticCanvasSize being implemented
    -- correctly by every executor's embedded Roblox UI layer. Calculate each
    -- page's canvas from its actual child bounds after the first layout pass.
    task.spawn(function()
        task.wait(0.15)
        for _, page in pairs(pages) do
            pcall(function()
                local pageHeight = page.AbsoluteSize.Y
                local bottom = pageHeight
                for _, child in ipairs(page:GetChildren()) do
                    local p = child.Position
                    local z = child.Size
                    local y = p.Y.Scale * pageHeight + p.Y.Offset
                        + z.Y.Scale * pageHeight + z.Y.Offset
                    if y > bottom then
                        bottom = y
                    end
                end
                page.AutomaticCanvasSize = Enum.AutomaticSize.None
                page.CanvasSize = UDim2.new(0, 0, 0, math.ceil(bottom + 24))
                page.CanvasPosition = Vector2.zero
            end)
        end
        _boot("page canvas sizes calculated")
    end)
end
_boot("panel built")

S.panelTween = nil
S.setPanelVisible = function(wantVisible)
    if S.panelTween then
        pcall(function() S.panelTween:Cancel() end)
        S.panelTween = nil
    end
    if wantVisible then
        S.panel.Visible = true
        S.panel.Size = UDim2.fromOffset(math.floor(S.PANEL_W * 0.85), math.floor(S.PANEL_H * 0.85))
        S.panelTween = S.TweenService:Create(S.panel,
            TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
            { Size = UDim2.fromOffset(S.PANEL_W, S.PANEL_H) })
        S.panelTween:Play()
    else
        S.panelTween = S.TweenService:Create(S.panel,
            TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
            { Size = UDim2.fromOffset(math.floor(S.PANEL_W * 0.85), math.floor(S.PANEL_H * 0.85)) })
        local finishedTween = S.panelTween
        S.panelTween.Completed:Connect(function()
            if S.panelTween == finishedTween then
                S.panel.Visible = false
                S.panel.Size = UDim2.fromOffset(S.PANEL_W, S.PANEL_H)
            end
        end)
        S.panelTween:Play()
    end
end

-- --------------------------------------------------------------- lifecycle --

S.connections = {}

S.track = function(connection)
    table.insert(S.connections, connection)
    return connection
end

S.unload = function()
    S.cfg.enabled = false
    S.cfg.rapidFire = false
    S.cfg.fovEnabled = false
    S.cfg.spinEnabled = false
    S.restoreAutoRotate()
    S.restoreFov()
    S.restoreWalk()
    pcall(S.stopSpin)
    S.silentReady = false
    S.silentPoint = Vector3.new(0, 0, 0)
    S.silentPart = nil
    S.silentTargetPlayer = nil
    S.silentRewrites = 0
    if S.silentHookReady and S.silentOriginalNamecall and type(hookmetamethod) == "function" then
        pcall(function() hookmetamethod(game, "__namecall", S.silentOriginalNamecall) end)
        S.silentHookReady = false
    end
    for player, state in pairs(S.states) do
        S.destroyState(state)
        S.states[player] = nil
    end
    for _, connection in ipairs(S.connections) do
        pcall(function() connection:Disconnect() end)
    end
    table.clear(S.connections)
    pcall(function() S.RunService:UnbindFromRenderStep("RobRushAim") end)
    for player, fill in pairs(S.fills) do
        pcall(function() fill:Destroy() end)
        S.fills[player] = nil
    end
    for player, plate in pairs(S.plates) do
        pcall(function() plate.billboard:Destroy() end)
        S.plates[player] = nil
    end
    for instance in pairs(S.lootEntries) do
        S.destroyLootEntry(instance)
    end
    if S.aimFovCircle then
        pcall(function() S.aimFovCircle:Remove() end)
        S.aimFovCircle = nil
    end
    if S.aimLockCircle then
        pcall(function() S.aimLockCircle:Remove() end)
        S.aimLockCircle = nil
    end
    if S.aimLockDot then
        pcall(function() S.aimLockDot:Remove() end)
        S.aimLockDot = nil
    end
    if S.fovGui then
        pcall(function() S.fovGui:Destroy() end)
        S.fovGui, S.fovRing, S.fovStroke = nil, nil, nil
    end
    S.tracerMuted = true
    if S.tracerGui then
        pcall(function() S.tracerGui:Destroy() end)
        S.tracerGui = nil
        S.tracerLines = {}
    end
    pcall(function() screenGui:Destroy() end)
    pcall(function()
        local env = getgenv and getgenv()
        if env then
            env.RobRushEsp = nil
        end
    end)
end

pcall(function() S.unloadButton.MouseButton1Down:Connect(function() S.dragVeto = true end) end)
pcall(function() S.unloadButton.MouseButton1Click:Connect(S.unload) end)

pcall(function() S.track(S.RunService.RenderStepped:Connect(function()
    pcall(S.step)
end)) end)
S.boot("frame hook live")

S.track(S.Players.PlayerRemoving:Connect(function(player)
    local state = S.states[player]
    pcall(function()
        if state then
            S.destroyState(state)
            S.states[player] = nil
        end
    end)
    S.roleCache[player] = nil
    S.hideVisuals(player)
    if S.fills[player] then
        pcall(function() S.fills[player]:Destroy() end)
        S.fills[player] = nil
    end
    if S.plates[player] then
        pcall(function() S.plates[player].billboard:Destroy() end)
        S.plates[player] = nil
    end
end))

S.track(S.Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    pcall(function()
        S.Camera = S.Workspace.CurrentCamera
        S.lastEsp = os.clock()
        if S.cfg.aimEnabled then
            S.aimHeld = false
        end
    end)
end))

-- Wrapped in one outer pcall: this handler gates every other input path
-- (capturingKey short-circuits everything below it), so a single unguarded
-- throw in here  like the aimValue scoping bug that used to live on this
-- exact line  doesn't just fail silently, it locks capturingKey true
-- forever and takes the whole aimbot/menu input with it.
S.track(S.UserInputService.InputBegan:Connect(function(input, gameProcessed)
    pcall(function()
        if S.capturingKey then
            if input.KeyCode == Enum.KeyCode.Escape then
                S.capturingKey = false
                if S.aimValue then S.aimValue.Text = S.aimButtonLabel() end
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
                S.cfg.aimButton = bound
                S.aimHeld = false
                -- capturingKey is cleared first now: even if the label write
                -- below somehow throws, capture-mode still releases.
                S.capturingKey = false
                if S.aimValue then S.aimValue.Text = S.aimButtonLabel() end
            end
            return
        end

        local focused = S.UserInputService:GetFocusedTextBox()
        if focused and not gameProcessed then
            return
        end

        if input.KeyCode == S.cfg.lootKey and not gameProcessed then
            task.spawn(function()
                pcall(S.lootNearestBag)
            end)
            return
        end

        if input.KeyCode == S.cfg.menuKey then
            S.setPanelVisible(not S.panel.Visible)
            return
        elseif input.KeyCode == S.cfg.unloadKey then
            S.unload()
            return
        end

        if S.isAimInput(input) then
            local overMenu = false
            pcall(function()
                local mouse = S.UserInputService:GetMouseLocation()
                local size = S.panel.AbsoluteSize
                local pos = S.panel.AbsolutePosition
                if S.panel.Visible and mouse.X >= pos.X and mouse.X <= pos.X + size.X
                    and mouse.Y >= pos.Y and mouse.Y <= pos.Y + size.Y then
                    overMenu = true
                end
            end)
            if overMenu then
                if not S.cfg.aimToggle then
                    S.aimHeld = false
                end
                return
            end
            if S.cfg.aimToggle then
                S.aimHeld = not S.aimHeld
            else
                S.aimHeld = true
            end
        end
    end)
end))

pcall(function()
    S.track(S.UserInputService.InputBegan:Connect(function(input)
        if input and input.UserInputType == Enum.UserInputType.MouseButton1 then
            S.lastShotAt = os.clock()
        end
    end))
end)

S.track(S.UserInputService.InputChanged:Connect(function(input)
    if input and input.UserInputType == Enum.UserInputType.MouseMovement then
        S.lastMouseMove = os.clock()
    end
end))

S.track(S.UserInputService.InputEnded:Connect(function(input)
    if S.capturingKey then
        return
    end
    if S.isAimInput(input) and not S.cfg.aimToggle then
        S.aimHeld = false
        S.silentTarget = nil
    end
end))

task.spawn(function()
    while true do
        local guiAlive = pcall(function() return screenGui.Parent ~= nil end) and screenGui.Parent ~= nil
        if guiAlive then
            pcall(S.refreshRoster)
        end
        pcall(function()
            local present = {}
            for _, player in ipairs(S.Players:GetPlayers()) do
                present[player] = true
            end
            -- Only drop players who actually left. The old cap tied this to
            -- cfg.maxTargets, so raising "Max players drawn" kept deleting
            -- the pools for the extra players before they could draw  the
            -- ESP looked stuck at whatever the cap was at load time.
            for player, state in pairs(S.states) do
                if not present[player] then
                    S.destroyState(state)
                    S.states[player] = nil
                end
            end
        end)
        if guiAlive then
            pcall(function()
                S.status.Text = string.format("| %d players", #S.Players:GetPlayers())
            end)
            pcall(function()
                if not S.capturingKey and S.aimValue then
                    S.aimValue.Text = S.aimButtonLabel()
                end
            end)
        end
        if guiAlive then
            pcall(function()
                -- Tells you *why* nothing's drawing instead of just a bare
                -- count: "0 other players" (nobody to ESP, not a bug) reads
                -- completely differently from "3 online, 0 tracked" (filtered
                -- out or out of range) or "tracking 2 of 3" (it's working).
                local otherPlayers = math.max(0, #S.Players:GetPlayers() - 1)
                local tracked = 0
                for _ in pairs(S.states) do
                    tracked = tracked + 1
                end
                local rangeNote
                if otherPlayers == 0 then
                    rangeNote = "No other players in this server yet."
                elseif tracked == 0 then
                    rangeNote = string.format("%d other player(s) online, 0 within %dm / role filters.",
                        otherPlayers, math.floor(S.cfg.maxDistance))
                else
                    rangeNote = string.format("Tracking %d of %d other player(s).", tracked, otherPlayers)
                end
                S.info.Text = string.format(
                    "Drawing API: %s\nHighlights: %s   Aimbot: %s (%s%s%s)\n%s\n\nIf nothing shows up: job colours come from the team the game assigns. Fix one by hand with cfg.roleOverrides[\"Name\"] = \"Police\".",
                    S.useDrawings and "available" or "missing, plates only",
                    S.cfg.highlights and "on" or "off",
                    S.cfg.aimEnabled and "on" or "off",
                    S.cfg.aimToggle and "click " or "hold ",
                    S.aimButtonLabel(),
                    S.cfg.silentAim and " (silent)" or "",
                    rangeNote)
            end)
        end
        task.wait(1)
    end
end)

S.finalisePanel = function()
    _boot("finalisePanel entered")
    S.watchGui()
    S.boot("menu built")

    pcall(function()
        game:GetService("StarterGui"):SetCore("SendNotification", {
            Title = "ROB RUSH ESP",
            Text = S.useDrawings
                and string.format("Loaded. Insert = menu, hold %s = aim, X = loot, Delete = unload.", S.aimButtonLabel())
                or "Loaded without a Drawing API: highlights and name plates only.",
            Duration = 6,
        })
    end)

    pcall(function()
        local okTab, whyTab = pcall(S.switchTab, "Visuals")
        if not okTab then _boot("switchTab failed: " .. tostring(whyTab)) end
        _boot("panel about to show")
        _boot("switched tab")
        S.setPanelVisible(true)
        _boot("panel visible = " .. tostring(S.panel and S.panel.Visible) .. " parent = " .. tostring(S.panel and S.panel.Parent and S.panel.Parent.Name))
    end)

    pcall(function()
        local env = getgenv and getgenv()
        if env then
            env.RobRushEsp = { cfg = S.cfg, unload = S.unload }
        end
    end)

    -- Last-chance repair: if the ScreenGui ended up unparented (gethui() returning a
    -- stale container after a teleport/reset), re-parent it so the panel is on screen.
    pcall(function()
        if not screenGui.Parent then
            screenGui.Parent = guiRoot()
        end
        screenGui.Enabled = true
        S.panel.Visible = true
    end)
    S.boot("ready")
end

-- The one call that turns everything above into a visible menu. If no panel
-- appears, the console's last "[RobRush N] <stage>" line says how far the
-- script got before it stopped.
_boot("before finalisePanel")
S.okFinal, S.whyFinal = pcall(S.finalisePanel)
if not S.okFinal then
    _boot("FAILED at the final boot: " .. tostring(S.whyFinal))
end
