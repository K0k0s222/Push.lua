-- ULTRA PUSH + BETA ATTACK (дуга 45° при сборе, четверть круга к торсу, сворачивание GUI)
-- БЕЗ НОУКЛИПА
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local LP = Players.LocalPlayer
local PlayerGui = LP:WaitForChild("PlayerGui")

LP.ReplicationFocus = Workspace
RunService.Heartbeat:Connect(function()
    pcall(function() sethiddenproperty(LP, "SimulationRadius", math.huge) end)
end)

-- ==========================================
-- НАСТРОЙКИ PUSH
-- ==========================================
local ANIM_ID = 94877813328389
local PUSH_RADIUS = 25
local PUSH_SPEED = 250
local PUSH_SPIN = 30
local PUSH_UP = 15
local FORCE_STEP = 50
local PUSH_COOLDOWN = 2.0

-- ==========================================
-- НАСТРОЙКИ ПОЛЁТА
-- ==========================================
local FLY_SPEED = 50
local FLY_VERTICAL_SPEED = 30
local FOLLOW_CAMERA_YAW = true
local FLIP_180 = false

-- ==========================================
-- НАСТРОЙКИ ATTACK
-- ==========================================
local MAX_BLOCKS = 100
local COLLECT_DURATION = 1.7
local MAX_HOLD_TIME = 15.0
local DROP_DURATION = 0.35
local COLLECT_RADIUS = 30

local GATHER_UP = 8
local GATHER_FORWARD = 4

local ARC_ANGLE = math.rad(45)
local ARC_SIDE_OFFSET = 2.5

local LAUNCH_UP = 2.0
local LAUNCH_FORWARD = 2.5

local PROJECTILE_SPEED = 200
local ORB_LIFETIME = 2.5
local COLLECT_ANIM_ID = 112287804669796
local FLY_ANIM_ID = 77375877499952

local ATTRACTION = 8
local MAX_PULL_VELOCITY = 60
local DEAD_ZONE = 0.4
local ATTACK_COOLDOWN = 1.0
local FIRE_MODE = "AUTO"

-- ==========================================
-- СОСТОЯНИЕ
-- ==========================================
local pushCooldownUntil = 0
local pushAnimTrack = nil

local flying = false
local vertDir = 0
local flyBV, flyBG = nil, nil
local savedWalkSpeed = 16
local savedJumpPower = 50
local savedJumpHeight = 7.2
local savedAutoRotate = true
local savedStates = {}

local collecting = false
local dropping = false
local collectStart = 0
local dropStart = 0
local gathered = {}
local activeProjectiles = {}
local attackCooldownUntil = 0

local dropStartPositions = {}

local collectAnimTrack = nil
local flyAnimTrack = nil

local locked = false
-- НОУКЛИП УБРАН: больше не трогаем CanCollide/Anchored/Massless у блоков
local savedPhys = {}

-- ==========================================
-- УТИЛИТЫ
-- ==========================================
local function getHRP()
    local c = LP.Character
    return c and c:FindFirstChild("HumanoidRootPart")
end

local function getHum()
    local c = LP.Character
    return c and c:FindFirstChildOfClass("Humanoid")
end

local function getCamera()
    return Workspace.CurrentCamera
end

local function isCharacterPart(part)
    local p = part.Parent
    while p do
        if p:IsA("Model") and p:FindFirstChildOfClass("Humanoid") then return true end
        if p == Workspace then break end
        p = p.Parent
    end
    return false
end

local function isEligiblePush(part)
    return part and part:IsA("BasePart") and part.Parent and not part.Anchored and not isCharacterPart(part)
end

local function isEligibleAttack(part)
    if not part or not part:IsA("BasePart") or not part.Parent then return false end
    if part:IsA("Terrain") then return false end
    if isCharacterPart(part) then return false end
    return true
end

local function cleanPart(part)
    if not part then return end
    for _, c in ipairs(part:GetChildren()) do
        if c:IsA("BodyVelocity") or c:IsA("BodyAngularVelocity") or c:IsA("BodyGyro") then
            c:Destroy()
        end
    end
end

-- НОУКЛИП УБРАН: НЕ трогаем CanCollide, Massless, Anchored
local function applyPhysics(part)
    cleanPart(part)
    if savedPhys[part] == nil then
        local ok, p = pcall(function() return part.CustomPhysicalProperties end)
        savedPhys[part] = ok and p or nil
    end

    local bv = Instance.new("BodyVelocity")
    bv.Name = "OrbBV"
    bv.MaxForce = Vector3.new(1e9, 1e9, 1e9)
    bv.P = 400
    bv.Velocity = Vector3.zero
    bv.Parent = part

    local bg = Instance.new("BodyGyro")
    bg.Name = "OrbBG"
    bg.MaxTorque = Vector3.new(1e9, 1e9, 1e9)
    bg.P = 8000
    bg.D = 2000
    bg.CFrame = part.CFrame
    bg.Parent = part

    task.spawn(function()
        for i = 1, 8 do
            pcall(function() part:SetNetworkOwner(LP) end)
            task.wait(0.1)
            local ok, owner = pcall(function() return part:GetNetworkOwner() end)
            if ok and owner == LP then break end
        end
    end)
end

-- НОУКЛИП УБРАН: НЕ восстанавливаем CanCollide/Massless/Anchored
local function resetPart(part)
    if not part then return end
    cleanPart(part)
    if savedPhys[part] ~= nil then
        pcall(function() part.CustomPhysicalProperties = savedPhys[part] end)
        savedPhys[part] = nil
    end
end

local function collectNearbyParts(centerPos, radius, attackMode)
    local params = OverlapParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    local exclude = {}
    for _, p in ipairs(Players:GetPlayers()) do
        if p.Character then table.insert(exclude, p.Character) end
    end
    for _, part in ipairs(gathered) do
        if part then table.insert(exclude, part) end
    end
    params.FilterDescendantsInstances = exclude

    local found = Workspace:GetPartBoundsInRadius(centerPos, radius, params)
    local candidates = {}
    for _, obj in ipairs(found) do
        if attackMode then
            if isEligibleAttack(obj) then table.insert(candidates, obj) end
        else
            if isEligiblePush(obj) then table.insert(candidates, obj) end
        end
    end

    table.sort(candidates, function(a, b)
        return (a.Position - centerPos).Magnitude < (b.Position - centerPos).Magnitude
    end)

    local result = {}
    local limit = attackMode and math.min(#candidates, MAX_BLOCKS) or #candidates
    for i = 1, limit do
        table.insert(result, candidates[i])
    end
    return result, #found
end

-- ==========================================
-- АНИМАЦИИ
-- ==========================================
local function stopTrack(track)
    if track then
        pcall(function()
            track:Stop(0.15)
            track:Destroy()
        end)
    end
end

local function playAnimOnce(animId, priority)
    local hum = getHum()
    if not hum then return nil end

    local finalId = "rbxassetid://" .. tostring(animId)
    local ok, res = pcall(function() return game:GetObjects(finalId) end)
    if ok and res and #res > 0 then
        local obj = res[1]
        if typeof(obj) == "Instance" and obj:IsA("Animation") and obj.AnimationId ~= "" then
            finalId = obj.AnimationId
        else
            local foundAnim = obj:FindFirstChildWhichIsA("Animation", true)
            if foundAnim and foundAnim.AnimationId ~= "" then finalId = foundAnim.AnimationId end
        end
    end

    local anim = Instance.new("Animation")
    anim.AnimationId = finalId
    local sOk, track = pcall(function() return hum:LoadAnimation(anim) end)
    if sOk and track then
        track.Looped = false
        track.Priority = priority or Enum.AnimationPriority.Action
        track:Play(0.15, 0.85, 1)
        track.Stopped:Connect(function()
            pcall(function() track:Destroy() end)
        end)
        return track
    end
    return nil
end

-- ==========================================
-- ПОЛЁТ
-- ==========================================
local function disableFallStates(hum)
    if not hum then return end
    for _, st in ipairs({
        Enum.HumanoidStateType.Freefall,
        Enum.HumanoidStateType.FallingDown,
        Enum.HumanoidStateType.Ragdoll,
        Enum.HumanoidStateType.Jumping,
        Enum.HumanoidStateType.Landed,
    }) do
        local ok, old = pcall(function() return hum:GetStateEnabled(st) end)
        savedStates[st] = ok and old or true
        pcall(function() hum:SetStateEnabled(st, false) end)
    end
end

local function restoreFallStates(hum)
    if not hum then return end
    for st, val in pairs(savedStates) do
        pcall(function() hum:SetStateEnabled(st, val) end)
    end
    savedStates = {}
end

local function applyYaw(hrp, bg)
    if not hrp or not bg then return end
    local cam = getCamera()
    if not cam then return end
    local camLook = cam.CFrame.LookVector
    local flat = Vector3.new(camLook.X, 0, camLook.Z)
    if flat.Magnitude < 0.01 then flat = Vector3.new(0, 0, -1) end
    flat = flat.Unit
    local target = FLIP_180 and (hrp.Position - flat) or (hrp.Position + flat)
    bg.CFrame = CFrame.lookAt(hrp.Position, target)
end

local function stopMovementTracks(hum)
    if not hum then return end
    local animator = hum:FindFirstChildOfClass("Animator")
    if not animator then return end
    for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
        if track.Priority == Enum.AnimationPriority.Movement then
            pcall(function() track:Stop(0.1) end)
        end
    end
end

local function playIdle(hum)
    if not hum then return end
    local anim = Instance.new("Animation")
    anim.AnimationId = "rbxassetid://180435571"
    local ok, track = pcall(function() return hum:LoadAnimation(anim) end)
    if ok and track then
        track.Looped = true
        track.Priority = Enum.AnimationPriority.Idle
        track:Play(0.1)
    end
end

local function startFly()
    if flying then return end
    local hrp = getHRP()
    local hum = getHum()
    if not hrp or not hum then return end

    flying = true
    vertDir = 0

    savedWalkSpeed = hum.WalkSpeed
    savedJumpPower = hum.JumpPower
    savedJumpHeight = hum.JumpHeight
    savedAutoRotate = hum.AutoRotate

    hum.WalkSpeed = 0
    hum.JumpPower = 0
    hum.JumpHeight = 0
    hum.AutoRotate = false

    stopMovementTracks(hum)
    playIdle(hum)
    disableFallStates(hum)

    flyBV = Instance.new("BodyVelocity")
    flyBV.Name = "VehFlyBV"
    flyBV.MaxForce = Vector3.new(1e9, 1e9, 1e9)
    flyBV.P = 2000
    flyBV.Velocity = Vector3.zero
    flyBV.Parent = hrp

    flyBG = Instance.new("BodyGyro")
    flyBG.Name = "VehFlyBG"
    flyBG.MaxTorque = Vector3.new(1e9, 1e9, 1e9)
    flyBG.P = 10000
    flyBG.D = 1000
    flyBG.CFrame = hrp.CFrame
    flyBG.Parent = hrp

    applyYaw(hrp, flyBG)
end

local function stopFly()
    if not flying then return end
    flying = false
    vertDir = 0

    if flyBV then flyBV:Destroy() flyBV = nil end
    if flyBG then flyBG:Destroy() flyBG = nil end

    local hum = getHum()
    if hum then
        restoreFallStates(hum)
        hum.WalkSpeed = savedWalkSpeed
        hum.JumpPower = savedJumpPower
        hum.JumpHeight = savedJumpHeight
        hum.AutoRotate = savedAutoRotate
        pcall(function() hum:ChangeState(Enum.HumanoidStateType.Running) end)
    end
end

-- ==========================================
-- PUSH
-- ==========================================
local function pushBlocks()
    local hrp = getHRP()
    if not hrp then return end
    local center = hrp.Position
    local parts = collectNearbyParts(center, PUSH_RADIUS, false)

    for _, part in ipairs(parts) do
        for _, c in ipairs(part:GetChildren()) do
            if c:IsA("BodyVelocity") or c:IsA("BodyAngularVelocity") or c:IsA("BodyGyro") then
                c:Destroy()
            end
        end

        task.spawn(function()
            for i = 1, 10 do
                pcall(function() part:SetNetworkOwner(LP) end)
                task.wait(0.1)
                local ok, owner = pcall(function() return part:GetNetworkOwner() end)
                if ok and owner == LP then break end
            end
        end)

        local dir = part.Position - center
        local dist = dir.Magnitude
        if dist < 0.1 then
            dir = Vector3.new(math.random(-1, 1), 1, math.random(-1, 1))
            dist = 1
        end
        dir = dir.Unit

        local speedMul = 1 - math.clamp(dist / PUSH_RADIUS, 0, 1) * 0.5
        local vel = dir * PUSH_SPEED * speedMul + Vector3.new(0, PUSH_UP, 0)

        local bv = Instance.new("BodyVelocity")
        bv.Name = "PushBV"
        bv.MaxForce = Vector3.new(1e9, 1e9, 1e9)
        bv.P = 5000
        bv.Velocity = vel
        bv.Parent = part

        local bav = Instance.new("BodyAngularVelocity")
        bav.Name = "PushBAV"
        bav.MaxTorque = Vector3.new(1e9, 1e9, 1e9)
        bav.P = 15000
        bav.AngularVelocity = Vector3.new(
            math.random(-PUSH_SPIN, PUSH_SPIN),
            math.random(-PUSH_SPIN, PUSH_SPIN),
            math.random(-PUSH_SPIN, PUSH_SPIN)
        )
        bav.Parent = part

        task.delay(1.5, function()
            if part and part.Parent then
                if bv and bv.Parent then bv:Destroy() end
                if bav and bav.Parent then bav:Destroy() end
            end
        end)
    end
end

local function triggerPush()
    local now = tick()
    if now < pushCooldownUntil then return end
    pushCooldownUntil = now + PUSH_COOLDOWN
    stopTrack(pushAnimTrack)
    pushAnimTrack = playAnimOnce(ANIM_ID)
    pushBlocks()
end

-- ==========================================
-- ATTACK: точки по дуге 45°
-- ==========================================
local function getGatherPointForIndex(index, total)
    local hrp = getHRP()
    if not hrp then return nil end
    local look = hrp.CFrame.LookVector
    local right = hrp.CFrame.RightVector

    local frac = 0
    if total > 1 then
        frac = (index - 1) / (total - 1)
    end

    local angle = -ARC_ANGLE * 0.5 + ARC_ANGLE * frac
    local dir = (look * math.cos(angle) + right * math.sin(angle)).Unit

    local side = right * ARC_SIDE_OFFSET

    return hrp.Position + Vector3.new(0, GATHER_UP, 0) + dir * GATHER_FORWARD + side
end

local function getGatherPoint()
    local hrp = getHRP()
    if not hrp then return nil end
    local look = hrp.CFrame.LookVector
    return hrp.Position + Vector3.new(0, GATHER_UP, 0) + look * GATHER_FORWARD
end

local function getLaunchPoint()
    local hrp = getHRP()
    if not hrp then return nil end
    local look = hrp.CFrame.LookVector
    return hrp.Position + Vector3.new(0, LAUNCH_UP, 0) + look * LAUNCH_FORWARD
end

-- ==========================================
-- ATTACK: запуск
-- ==========================================
local function launchOrb()
    collecting = false
    dropping = false
    attackCooldownUntil = tick() + ATTACK_COOLDOWN

    if #gathered == 0 then
        stopTrack(collectAnimTrack)
        collectAnimTrack = nil
        return
    end

    local hrp = getHRP()
    if not hrp then
        for _, p in ipairs(gathered) do resetPart(p) end
        gathered = {}
        return
    end

    local launchDir = hrp.CFrame.LookVector.Unit
    local launchedParts = gathered
    gathered = {}
    dropStartPositions = {}

    for _, part in ipairs(launchedParts) do
        if part and part.Parent and isEligibleAttack(part) then
            cleanPart(part)
            local bv = Instance.new("BodyVelocity")
            bv.Name = "OrbBV"
            bv.MaxForce = Vector3.new(1e9, 1e9, 1e9)
            bv.P = 5000
            bv.Velocity = launchDir * PROJECTILE_SPEED
            bv.Parent = part
        else
            resetPart(part)
        end
    end

    table.insert(activeProjectiles, {
        parts = launchedParts,
        expireAt = tick() + ORB_LIFETIME
    })

    stopTrack(collectAnimTrack)
    collectAnimTrack = nil
    stopTrack(flyAnimTrack)
    flyAnimTrack = playAnimOnce(FLY_ANIM_ID)
end

local function startDropToTorso()
    if #gathered == 0 then
        collecting = false
        dropping = false
        attackCooldownUntil = tick() + ATTACK_COOLDOWN
        stopTrack(collectAnimTrack)
        collectAnimTrack = nil
        return
    end

    dropStartPositions = {}
    for i, part in ipairs(gathered) do
        if part then
            dropStartPositions[part] = part.Position
        end
    end

    collecting = false
    dropping = true
    dropStart = tick()
end

-- ==========================================
-- ATTACK: триггер
-- ==========================================
local function onAttackTrigger()
    local now = tick()

    if FIRE_MODE == "TWO_TAP" and collecting then
        startDropToTorso()
        return
    end

    if dropping then return end
    if now < attackCooldownUntil then return end

    if FIRE_MODE == "AUTO" and collecting then
        launchOrb()
    end

    if FIRE_MODE == "AUTO" then
        attackCooldownUntil = now + ATTACK_COOLDOWN
    end

    collecting = true
    dropping = false
    collectStart = now
    gathered = {}

    stopTrack(collectAnimTrack)
    collectAnimTrack = playAnimOnce(COLLECT_ANIM_ID, Enum.AnimationPriority.Movement)

    local hrp = getHRP()
    if not hrp then
        collecting = false
        return
    end

    local parts, rawCount = collectNearbyParts(hrp.Position, COLLECT_RADIUS, true)
    print(string.format("[ATTACK] Найдено: %d | Сырых в радиусе: %d", #parts, rawCount or 0))

    if #parts == 0 then
        collecting = false
        attackCooldownUntil = now + 0.3
        stopTrack(collectAnimTrack)
        collectAnimTrack = nil
        return
    end

    for _, part in ipairs(parts) do
        applyPhysics(part)
        table.insert(gathered, part)
    end
end

-- ==========================================
-- ГЛАВНЫЙ ЦИКЛ
-- ==========================================
RunService.Heartbeat:Connect(function(dt)
    local now = tick()

    -- ПОЛЁТ
    if flying then
        local hrp = getHRP()
        if not hrp then
            stopFly()
        else
            local hum = getHum()
            if hum and hum.Health <= 0 then
                stopFly()
            else
                local moveDir = hum and hum.MoveDirection or Vector3.zero
                local horizontal = Vector3.new(moveDir.X, 0, moveDir.Z)
                if horizontal.Magnitude > 0.05 then
                    horizontal = horizontal.Unit * FLY_SPEED
                else
                    horizontal = Vector3.zero
                end
                local vertical = Vector3.new(0, vertDir * FLY_VERTICAL_SPEED, 0)
                if flyBV then
                    flyBV.Velocity = horizontal + vertical
                end
                if flyBG and FOLLOW_CAMERA_YAW then
                    applyYaw(hrp, flyBG)
                end
                if hum then
                    pcall(function() hum:Move(Vector3.zero, false) end)
                end
            end
        end
    end

    -- ATTACK: СБОР
    if collecting then
        local total = #gathered
        local elapsed = now - collectStart
        local ramp = math.clamp(elapsed / 0.5, 0.25, 1)

        for i = total, 1, -1 do
            local part = gathered[i]
            if part and part.Parent and isEligibleAttack(part) then
                local targetPos = getGatherPointForIndex(i, total)
                local bv = part:FindFirstChild("OrbBV")
                if bv and targetPos then
                    local delta = targetPos - part.Position
                    local dist = delta.Magnitude
                    if dist > DEAD_ZONE then
                        local targetSpeed = math.min(dist * ATTRACTION * ramp, MAX_PULL_VELOCITY)
                        bv.Velocity = bv.Velocity:Lerp(delta.Unit * targetSpeed, 0.2)
                    else
                        bv.Velocity = bv.Velocity:Lerp(Vector3.zero, 0.3)
                    end
                end
            else
                resetPart(part)
                table.remove(gathered, i)
            end
        end

        if #gathered == 0 then
            collecting = false
            stopTrack(collectAnimTrack)
            collectAnimTrack = nil
        elseif FIRE_MODE == "AUTO" and (now - collectStart >= COLLECT_DURATION) then
            startDropToTorso()
        elseif FIRE_MODE == "TWO_TAP" and (now - collectStart >= MAX_HOLD_TIME) then
            startDropToTorso()
        end
    end

    -- ATTACK: ЧЕТВЕРТЬ КРУГА К ТОРСУ
    if dropping then
        local launchPos = getLaunchPoint()
        local allClose = true
        local p = math.clamp((now - dropStart) / DROP_DURATION, 0, 1)
        local eased = p * p * (3 - 2 * p)

        if launchPos then
            for i = #gathered, 1, -1 do
                local part = gathered[i]
                if part and part.Parent and isEligibleAttack(part) then
                    local startPos = dropStartPositions[part]
                    local bv = part:FindFirstChild("OrbBV")
                    if bv and startPos then
                        bv.P = 3000

                        local hrp = getHRP()
                        if hrp then
                            local look = hrp.CFrame.LookVector
                            local pivot = hrp.Position + Vector3.new(0, LAUNCH_UP, 0) + look * 0.5

                            local startRel = startPos - pivot
                            local endRel = launchPos - pivot

                            local startAngle = math.atan2(startRel.Y, startRel.X)
                            local endAngle = math.atan2(endRel.Y, endRel.X)
                            local deltaAngle = endAngle - startAngle
                            if deltaAngle > math.pi then deltaAngle = deltaAngle - math.pi * 2 end
                            if deltaAngle < -math.pi then deltaAngle = deltaAngle + math.pi * 2 end

                            local angle = startAngle + deltaAngle * eased
                            local radius = startRel.Magnitude

                            local targetPos = pivot + Vector3.new(
                                math.cos(angle) * radius,
                                math.sin(angle) * radius,
                                startRel.Z * (1 - eased)
                            )

                            local delta = targetPos - part.Position
                            local dist = delta.Magnitude
                            if dist > 1.2 then
                                allClose = false
                                bv.Velocity = delta.Unit * math.min(dist * 25, 300)
                            else
                                bv.Velocity = Vector3.zero
                            end
                        end
                    end
                else
                    resetPart(part)
                    table.remove(gathered, i)
                end
            end
        end

        if allClose or p >= 1 then
            launchOrb()
        end
    end

    -- ATTACK: очистка снарядов
    for i = #activeProjectiles, 1, -1 do
        local proj = activeProjectiles[i]
        if now >= proj.expireAt then
            for _, part in ipairs(proj.parts) do
                resetPart(part)
            end
            table.remove(activeProjectiles, i)
        end
    end
end)

-- ==========================================
-- GUI
-- ==========================================
local gui = Instance.new("ScreenGui")
gui.Name = "UltraPushAttackGui"
gui.Parent = PlayerGui
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local PANEL_W, PANEL_H = 220, 340

local panel = Instance.new("Frame")
panel.Size = UDim2.fromOffset(PANEL_W, PANEL_H)
panel.Position = UDim2.new(0, 15, 0.25, 0)
panel.BackgroundColor3 = Color3.fromRGB(20, 20, 30)
panel.BackgroundTransparency = 0.05
panel.BorderSizePixel = 0
panel.Active = true
panel.ClipsDescendants = true
panel.Parent = gui
Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 12)
local pStroke = Instance.new("UIStroke", panel)
pStroke.Color = Color3.fromRGB(100, 50, 200)
pStroke.Thickness = 1.5

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -30, 0, 20)
title.Position = UDim2.fromOffset(30, 6)
title.BackgroundTransparency = 1
title.Text = "ULTRA PUSH + ATTACK"
title.TextColor3 = Color3.fromRGB(240, 240, 250)
title.Font = Enum.Font.GothamBold
title.TextSize = 12
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = panel

-- ==========================================
-- СВОРАЧИВАНИЕ ПАНЕЛИ
-- ==========================================
local cornerFrame = Instance.new("Frame")
cornerFrame.Size = UDim2.fromOffset(24, 24)
cornerFrame.BackgroundTransparency = 1
cornerFrame.ZIndex = 20
cornerFrame.Parent = gui

local minBtn = Instance.new("TextButton")
minBtn.Size = UDim2.fromScale(1, 1)
minBtn.BackgroundColor3 = Color3.fromRGB(20, 20, 30)
minBtn.Text = "−"
minBtn.TextColor3 = Color3.fromRGB(200, 120, 255)
minBtn.Font = Enum.Font.GothamBold
minBtn.TextSize = 16
minBtn.AutoButtonColor = false
minBtn.ZIndex = 21
minBtn.Parent = cornerFrame
Instance.new("UICorner", minBtn).CornerRadius = UDim.new(0, 6)
Instance.new("UIStroke", minBtn).Color = Color3.fromRGB(200, 120, 255)

local maxBtn = Instance.new("TextButton")
maxBtn.Size = UDim2.fromScale(1, 1)
maxBtn.BackgroundColor3 = Color3.fromRGB(20, 20, 30)
maxBtn.Text = "+"
maxBtn.TextColor3 = Color3.fromRGB(200, 120, 255)
maxBtn.Font = Enum.Font.GothamBold
maxBtn.TextSize = 16
maxBtn.AutoButtonColor = false
maxBtn.ZIndex = 21
maxBtn.Visible = false
maxBtn.Parent = cornerFrame
Instance.new("UICorner", maxBtn).CornerRadius = UDim.new(0, 6)
Instance.new("UIStroke", maxBtn).Color = Color3.fromRGB(200, 120, 255)

local CORNER_PAD = 6
local panelExpanded = true
local savedPanelPos = panel.Position

local function syncCorner()
    local abs = panel.AbsolutePosition
    cornerFrame.Position = UDim2.new(0, abs.X + CORNER_PAD, 0, abs.Y + CORNER_PAD)
end
syncCorner()
panel:GetPropertyChangedSignal("Position"):Connect(syncCorner)
panel:GetPropertyChangedSignal("Size"):Connect(syncCorner)
RunService.RenderStepped:Connect(function()
    if panelExpanded then syncCorner() end
end)

local function setPanelInput(state)
    panel.Active = state
    for _, o in ipairs(panel:GetDescendants()) do
        if o:IsA("GuiButton") or o:IsA("TextBox") then o.Active = state end
    end
end

local tweenInfo = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)

minBtn.MouseButton1Click:Connect(function()
    if not panelExpanded then return end
    panelExpanded = false
    savedPanelPos = panel.Position
    local abs = panel.AbsolutePosition
    minBtn.Visible = false
    maxBtn.Visible = true
    setPanelInput(false)
    local t = TweenService:Create(panel, tweenInfo, {
        Position = UDim2.new(0, abs.X + CORNER_PAD, 0, abs.Y + CORNER_PAD),
        Size = UDim2.new(0, 0, 0, 0),
    })
    t:Play()
    t.Completed:Connect(function()
        if not panelExpanded then panel.Visible = false end
    end)
end)

maxBtn.MouseButton1Click:Connect(function()
    if panelExpanded then return end
    panelExpanded = true
    maxBtn.Visible = false
    minBtn.Visible = true
    local cfAbs = cornerFrame.AbsolutePosition
    panel.Position = UDim2.new(0, cfAbs.X, 0, cfAbs.Y)
    panel.Size = UDim2.new(0, 0, 0, 0)
    panel.Visible = true
    local t = TweenService:Create(panel, tweenInfo, {
        Position = savedPanelPos,
        Size = UDim2.fromOffset(PANEL_W, PANEL_H),
    })
    t:Play()
    t.Completed:Connect(function()
        if panelExpanded then
            setPanelInput(true)
            syncCorner()
        end
    end)
end)

-- ==========================================
-- ПЕРЕТАСКИВАНИЕ
-- ==========================================
local function makeDraggable(obj, lockedCheck)
    local dragging = false
    local dragStart = nil
    local startPos = nil
    local moved = false

    obj.InputBegan:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1
            and input.UserInputType ~= Enum.UserInputType.Touch then return end
        moved = false
        if lockedCheck and lockedCheck() then return end
        dragging = true
        dragStart = input.Position
        startPos = obj.Position
    end)

    UserInputService.InputChanged:Connect(function(input)
        if not dragging or not dragStart then return end
        if input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch then
            local delta = input.Position - dragStart
            if delta.Magnitude > 10 then moved = true end
            if moved then
                obj.Position = UDim2.new(
                    startPos.X.Scale, startPos.X.Offset + delta.X,
                    startPos.Y.Scale, startPos.Y.Offset + delta.Y
                )
            end
        end
    end)

    UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
            dragStart = nil
        end
    end)

    return function() return moved end
end

makeDraggable(panel)

local function makeRow(label, yPos, initVal, step, minV, maxV, isInt, onChange)
    local r = Instance.new("Frame")
    r.Size = UDim2.new(1, -20, 0, 28)
    r.Position = UDim2.fromOffset(10, yPos)
    r.BackgroundColor3 = Color3.fromRGB(30, 30, 45)
    r.BorderSizePixel = 0
    r.Parent = panel
    Instance.new("UICorner", r).CornerRadius = UDim.new(0, 6)

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.fromOffset(60, 28)
    lbl.BackgroundTransparency = 1
    lbl.Text = label
    lbl.TextColor3 = Color3.fromRGB(140, 190, 255)
    lbl.Font = Enum.Font.GothamBold
    lbl.TextSize = 10
    lbl.Parent = r

    local m = Instance.new("TextButton")
    m.Size = UDim2.fromOffset(26, 28)
    m.Position = UDim2.fromOffset(60, 0)
    m.BackgroundColor3 = Color3.fromRGB(55, 55, 85)
    m.Text = "-"
    m.TextColor3 = Color3.new(1, 1, 1)
    m.Font = Enum.Font.GothamBold
    m.TextSize = 14
    m.BorderSizePixel = 0
    m.Parent = r

    local p = Instance.new("TextButton")
    p.Size = UDim2.fromOffset(26, 28)
    p.Position = UDim2.new(1, -26, 0, 0)
    p.BackgroundColor3 = Color3.fromRGB(55, 55, 85)
    p.Text = "+"
    p.TextColor3 = Color3.new(1, 1, 1)
    p.Font = Enum.Font.GothamBold
    p.TextSize = 14
    p.BorderSizePixel = 0
    p.Parent = r

    local b = Instance.new("TextBox")
    b.Size = UDim2.new(1, -116, 1, 0)
    b.Position = UDim2.fromOffset(87, 0)
    b.BackgroundTransparency = 1
    b.Text = tostring(initVal)
    b.TextColor3 = Color3.new(1, 1, 1)
    b.Font = Enum.Font.GothamBold
    b.TextSize = 12
    b.ClearTextOnFocus = false
    b.Parent = r

    local val = initVal
    local function setV(v)
        local n = tonumber(v) or initVal
        val = isInt and math.clamp(math.floor(n + 0.5), minV, maxV) or math.clamp(math.floor(n * 10 + 0.5) / 10, minV, maxV)
        b.Text = tostring(val)
        onChange(val)
    end
    m.MouseButton1Click:Connect(function() setV(val - step) end)
    p.MouseButton1Click:Connect(function() setV(val + step) end)
    b.FocusLost:Connect(function() setV(b.Text) end)
end

makeRow("Сила PUSH:", 32, PUSH_SPEED, FORCE_STEP, 25, 5000, true, function(v) PUSH_SPEED = v end)
makeRow("Скор полёта:", 62, FLY_SPEED, 5, 5, 300, false, function(v) FLY_SPEED = v end)
makeRow("Радиус:", 92, COLLECT_RADIUS, 5, 1, 100, true, function(v) COLLECT_RADIUS = v end)
makeRow("Скор шара:", 122, PROJECTILE_SPEED, 10, 10, 1000, false, function(v) PROJECTILE_SPEED = v end)
makeRow("Сбор:", 152, COLLECT_DURATION, 0.1, 0.2, 5, false, function(v) COLLECT_DURATION = v end)
makeRow("Высота:", 182, GATHER_UP, 1, 0, 50, false, function(v) GATHER_UP = v end)

local modeBtn = Instance.new("TextButton")
modeBtn.Size = UDim2.new(1, -20, 0, 30)
modeBtn.Position = UDim2.fromOffset(10, 216)
modeBtn.BackgroundColor3 = Color3.fromRGB(70, 50, 130)
modeBtn.Text = "Режим ATTACK: АВТО"
modeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
modeBtn.Font = Enum.Font.GothamBold
modeBtn.TextSize = 11
modeBtn.BorderSizePixel = 0
modeBtn.Parent = panel
Instance.new("UICorner", modeBtn).CornerRadius = UDim.new(0, 6)

modeBtn.MouseButton1Click:Connect(function()
    if FIRE_MODE == "AUTO" then
        FIRE_MODE = "TWO_TAP"
        modeBtn.Text = "Режим ATTACK: 2 ТАПА"
        modeBtn.BackgroundColor3 = Color3.fromRGB(160, 85, 40)
    else
        FIRE_MODE = "AUTO"
        modeBtn.Text = "Режим ATTACK: АВТО"
        modeBtn.BackgroundColor3 = Color3.fromRGB(70, 50, 130)
    end
end)

-- ==========================================
-- КНОПКА ПОЛЁТА
-- ==========================================
local flyBtn = Instance.new("TextButton")
flyBtn.Size = UDim2.fromOffset(70, 70)
flyBtn.Position = UDim2.new(1, -190, 0.5, 130)
flyBtn.BackgroundColor3 = Color3.fromRGB(60, 130, 200)
flyBtn.Text = "🕊️"
flyBtn.TextSize = 30
flyBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
flyBtn.Font = Enum.Font.GothamBlack
flyBtn.BorderSizePixel = 0
flyBtn.AutoButtonColor = false
flyBtn.Parent = gui
Instance.new("UICorner", flyBtn).CornerRadius = UDim.new(1, 0)
local flyStroke = Instance.new("UIStroke", flyBtn)
flyStroke.Color = Color3.fromRGB(150, 200, 255)
flyStroke.Thickness = 3
flyStroke.Transparency = 0.3

local flyMoveCheck = makeDraggable(flyBtn, function() return locked end)

flyBtn.MouseButton1Click:Connect(function()
    if flyMoveCheck() then return end
    if flying then
        stopFly()
        flyBtn.Text = "🕊️"
        flyBtn.BackgroundColor3 = Color3.fromRGB(60, 130, 200)
    else
        startFly()
        if flying then
            flyBtn.Text = "✈️"
            flyBtn.BackgroundColor3 = Color3.fromRGB(50, 180, 90)
        end
    end
end)

-- ==========================================
-- КНОПКИ ⬆️/⬇️
-- ==========================================
local upBtn = Instance.new("TextButton")
upBtn.Size = UDim2.fromOffset(60, 60)
upBtn.Position = UDim2.new(1, -160, 0.5, 0)
upBtn.BackgroundColor3 = Color3.fromRGB(60, 160, 60)
upBtn.Text = "⬆️"
upBtn.TextSize = 28
upBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
upBtn.BorderSizePixel = 0
upBtn.AutoButtonColor = false
upBtn.Parent = gui
Instance.new("UICorner", upBtn).CornerRadius = UDim.new(1, 0)
local upStroke = Instance.new("UIStroke", upBtn)
upStroke.Color = Color3.fromRGB(100, 220, 100)
upStroke.Thickness = 2

local downBtn = Instance.new("TextButton")
downBtn.Size = UDim2.fromOffset(60, 60)
downBtn.Position = UDim2.new(1, -160, 0.5, 66)
downBtn.BackgroundColor3 = Color3.fromRGB(160, 60, 60)
downBtn.Text = "⬇️"
downBtn.TextSize = 28
downBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
downBtn.BorderSizePixel = 0
downBtn.AutoButtonColor = false
downBtn.Parent = gui
Instance.new("UICorner", downBtn).CornerRadius = UDim.new(1, 0)
local downStroke = Instance.new("UIStroke", downBtn)
downStroke.Color = Color3.fromRGB(220, 100, 100)
downStroke.Thickness = 2

local function isTouch(input)
    return input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch
end

upBtn.InputBegan:Connect(function(input)
    if isTouch(input) then vertDir = 1 end
end)
upBtn.InputEnded:Connect(function(input)
    if isTouch(input) and vertDir == 1 then vertDir = 0 end
end)

downBtn.InputBegan:Connect(function(input)
    if isTouch(input) then vertDir = -1 end
end)
downBtn.InputEnded:Connect(function(input)
    if isTouch(input) and vertDir == -1 then vertDir = 0 end
end)

UserInputService.InputBegan:Connect(function(input, processed)
    if processed then return end
    if input.KeyCode == Enum.KeyCode.Space then vertDir = 1
    elseif input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift then vertDir = -1 end
end)
UserInputService.InputEnded:Connect(function(input, processed)
    if input.KeyCode == Enum.KeyCode.Space and vertDir == 1 then vertDir = 0
    elseif (input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift) and vertDir == -1 then vertDir = 0 end
end)

-- ==========================================
-- КНОПКА 💥 PUSH
-- ==========================================
local pushBtn = Instance.new("TextButton")
pushBtn.Size = UDim2.fromOffset(90, 90)
pushBtn.Position = UDim2.new(1, -110, 1, -110)
pushBtn.BackgroundColor3 = Color3.fromRGB(200, 60, 80)
pushBtn.Text = "💥"
pushBtn.TextSize = 40
pushBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
pushBtn.Font = Enum.Font.GothamBlack
pushBtn.BorderSizePixel = 0
pushBtn.AutoButtonColor = false
pushBtn.Parent = gui
Instance.new("UICorner", pushBtn).CornerRadius = UDim.new(1, 0)
local pushStroke = Instance.new("UIStroke", pushBtn)
pushStroke.Color = Color3.fromRGB(255, 150, 180)
pushStroke.Thickness = 3
pushStroke.Transparency = 0.3

local pushMoveCheck = makeDraggable(pushBtn, function() return locked end)

pushBtn.MouseButton1Click:Connect(function()
    if pushMoveCheck() then return end
    triggerPush()
end)

-- ==========================================
-- КНОПКА ⚔️ ATTACK
-- ==========================================
local attackBtn = Instance.new("TextButton")
attackBtn.Size = UDim2.fromOffset(90, 90)
attackBtn.Position = UDim2.new(1, -210, 1, -110)
attackBtn.BackgroundColor3 = Color3.fromRGB(200, 60, 80)
attackBtn.Text = "⚔️"
attackBtn.TextSize = 36
attackBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
attackBtn.Font = Enum.Font.GothamBlack
attackBtn.BorderSizePixel = 0
attackBtn.AutoButtonColor = false
attackBtn.Parent = gui
Instance.new("UICorner", attackBtn).CornerRadius = UDim.new(1, 0)
local attackStroke = Instance.new("UIStroke", attackBtn)
attackStroke.Color = Color3.fromRGB(255, 150, 180)
attackStroke.Thickness = 3
attackStroke.Transparency = 0.3

local attackMoveCheck = makeDraggable(attackBtn, function() return locked end)

attackBtn.MouseButton1Click:Connect(function()
    if attackMoveCheck() then return end
    onAttackTrigger()
end)

-- ==========================================
-- 🔒 ФИКСАТОР
-- ==========================================
local lockBtn = Instance.new("TextButton")
lockBtn.Size = UDim2.fromOffset(26, 26)
lockBtn.BackgroundColor3 = Color3.fromRGB(40, 40, 60)
lockBtn.Text = "🔓"
lockBtn.TextSize = 14
lockBtn.TextColor3 = Color3.fromRGB(240, 240, 250)
lockBtn.Font = Enum.Font.GothamBold
lockBtn.BorderSizePixel = 0
lockBtn.AutoButtonColor = false
lockBtn.Parent = gui
Instance.new("UICorner", lockBtn).CornerRadius = UDim.new(1, 0)
local lockStroke = Instance.new("UIStroke", lockBtn)
lockStroke.Color = Color3.fromRGB(150, 150, 200)
lockStroke.Thickness = 2

local function syncLockBtn()
    lockBtn.Position = UDim2.new(
        pushBtn.Position.X.Scale, pushBtn.Position.X.Offset + 90 - 26,
        pushBtn.Position.Y.Scale, pushBtn.Position.Y.Offset - 30
    )
end
syncLockBtn()
pushBtn:GetPropertyChangedSignal("Position"):Connect(syncLockBtn)

lockBtn.MouseButton1Click:Connect(function()
    locked = not locked
    lockBtn.Text = locked and "🔒" or "🔓"
    lockStroke.Color = locked and Color3.fromRGB(255, 100, 100) or Color3.fromRGB(150, 150, 200)
end)

-- ==========================================
-- ИНДИКАЦИЯ
-- ==========================================
task.spawn(function()
    while true do
        local now = tick()

        if now < pushCooldownUntil then
            pushBtn.Text = string.format("%.1f", pushCooldownUntil - now)
            pushBtn.TextSize = 22
        else
            pushBtn.Text = "💥"
            pushBtn.TextSize = 40
        end

        if FIRE_MODE == "TWO_TAP" and collecting then
            attackBtn.BackgroundColor3 = Color3.fromRGB(230, 120, 30)
            attackBtn.Text = "🔥"
            attackBtn.TextSize = 36
        elseif now < attackCooldownUntil then
            attackBtn.BackgroundColor3 = Color3.fromRGB(120, 45, 55)
            attackBtn.Text = string.format("%.1f", attackCooldownUntil - now)
            attackBtn.TextSize = 22
        else
            attackBtn.BackgroundColor3 = Color3.fromRGB(200, 60, 80)
            attackBtn.Text = "⚔️"
            attackBtn.TextSize = 36
        end

        task.wait(0.05)
    end
end)

-- ==========================================
-- РЕСПАВН
-- ==========================================
LP.CharacterAdded:Connect(function()
    if flying then stopFly() end

    collecting = false
    dropping = false
    for _, p in ipairs(gathered) do resetPart(p) end
    gathered = {}
    for _, proj in ipairs(activeProjectiles) do
        for _, p in ipairs(proj.parts) do resetPart(p) end
    end
    activeProjectiles = {}
    dropStartPositions = {}
    stopTrack(collectAnimTrack)
    stopTrack(flyAnimTrack)
    stopTrack(pushAnimTrack)
    collectAnimTrack = nil
    flyAnimTrack = nil
    pushAnimTrack = nil
end)

print("[ULTRA PUSH + ATTACK] готово — БЕЗ НОУКЛИПА")
