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

-- НАСТРОЙКИ
local ANIM_ID = 94877813328389
local PUSH_RADIUS = 25
local PUSH_SPEED = 250
local PUSH_SPIN = 30
local PUSH_UP = 15
local FORCE_STEP = 50
local PUSH_COOLDOWN = 2.0

local FLY_SPEED = 50
local FLY_VERTICAL_SPEED = 30
local FOLLOW_CAMERA_YAW = true
local FLIP_180 = false

local MAX_BLOCKS = 100
local COLLECT_DURATION = 1.7
local MAX_HOLD_TIME = 15.0
local DROP_DURATION = 0.35
local COLLECT_RADIUS = 30

local GATHER_UP = 8
local SPHERE_RADIUS = 4.0
local SPHERE_CENTER_FORWARD = 4
local LAUNCH_UP = 2.0

local PROJECTILE_SPEED = 200
local ORB_LIFETIME = 2.0
local COLLECT_ANIM_ID = 698251653
local FLY_ANIM_ID = 117109033987830

local ATTRACTION = 18
local MAX_PULL_VELOCITY = 130
local DEAD_ZONE = 0.35
local ATTACK_COOLDOWN = 1.0
local FIRE_MODE = "AUTO"

-- СОСТОЯНИЕ
local pushCooldownUntil = 0
local pushAnimTrack = nil

local flying = false
local vertDir = 0
local flyBV, flyBG = nil, nil
local savedWalkSpeed, savedJumpPower, savedJumpHeight, savedAutoRotate = 16, 50, 7.2, true
local savedStates = {}

local collecting, dropping = false, false
local collectStart, dropStart = 0, 0
local gathered = {}
local sphereLocalDirs = {}
local activeProjectiles = {}
local attackCooldownUntil = 0

local collectAnimTrack, flyAnimTrack = nil, nil
local savedPhys, savedCollide = {}, {}
local mobileFlyFrame = nil

-- УТИЛИТЫ
local function getHRP()
	local c = LP.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function getHum()
	local c = LP.Character
	return c and c:FindFirstChildOfClass("Humanoid")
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
	return part and part:IsA("BasePart") and part.Parent and not part.Anchored and not part:IsA("Terrain") and not isCharacterPart(part)
end

local function isEligibleAttack(part)
	if not part or not part:IsA("BasePart") or not part.Parent then return false end
	if part.Anchored or part:IsA("Terrain") or isCharacterPart(part) then return false end
	return true
end

local function cleanPart(part)
	if not part then return end
	for _, c in ipairs(part:GetChildren()) do
		if c:IsA("BodyVelocity") or c:IsA("BodyAngularVelocity") or c:IsA("BodyGyro") then c:Destroy() end
	end
end

local function applyPhysics(part)
	cleanPart(part)
	if savedPhys[part] == nil then
		local ok, p = pcall(function() return part.CustomPhysicalProperties end)
		savedPhys[part] = ok and p or nil
	end
	if savedCollide[part] == nil then savedCollide[part] = part.CanCollide end
	part.CanCollide = false

	local bv = Instance.new("BodyVelocity")
	bv.Name = "OrbBV"
	bv.MaxForce = Vector3.new(1e9, 1e9, 1e9)
	bv.P = 1250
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
		for _ = 1, 5 do
			pcall(function() part:SetNetworkOwner(LP) end)
			task.wait(0.05)
			local ok, owner = pcall(function() return part:GetNetworkOwner() end)
			if ok and owner == LP then break end
		end
	end)
end

local function restorePartCollide(part)
	if part and savedCollide[part] ~= nil then
		part.CanCollide = savedCollide[part]
		savedCollide[part] = nil
	end
end

local function resetPart(part)
	if not part then return end
	cleanPart(part)
	sphereLocalDirs[part] = nil
	restorePartCollide(part)
	if savedPhys[part] ~= nil then
		pcall(function() part.CustomPhysicalProperties = savedPhys[part] end)
		savedPhys[part] = nil
	end
end

local function clearAllGathered()
	for _, p in ipairs(gathered) do resetPart(p) end
	gathered, sphereLocalDirs = {}, {}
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
		if (attackMode and isEligibleAttack(obj)) or (not attackMode and isEligiblePush(obj)) then
			table.insert(candidates, obj)
		end
	end

	table.sort(candidates, function(a, b)
		return (a.Position - centerPos).Magnitude < (b.Position - centerPos).Magnitude
	end)

	local result = {}
	local limit = attackMode and math.min(#candidates, MAX_BLOCKS) or #candidates
	for i = 1, limit do table.insert(result, candidates[i]) end
	return result
end

-- АНИМАЦИИ
local function stopTrack(track)
	if track then
		pcall(function() track:Stop(0.1) track:Destroy() end)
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
		track:Play(0.1, 1, 1)
		track.Stopped:Connect(function() pcall(function() track:Destroy() end) end)
		return track
	end
	return nil
end

local function playAnimFrozen(animId, priority)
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
		track.Looped = true
		track.Priority = priority or Enum.AnimationPriority.Action
		track:Play(0, 1, 1)
		track.TimePosition = 0.25
		track:AdjustSpeed(0)
		return track
	end
	return nil
end

-- ПОЛЁТ
local function disableFallStates(hum)
	if not hum then return end
	for _, st in ipairs({
		Enum.HumanoidStateType.Freefall, Enum.HumanoidStateType.FallingDown,
		Enum.HumanoidStateType.Ragdoll, Enum.HumanoidStateType.Jumping, Enum.HumanoidStateType.Landed
	}) do
		local ok, old = pcall(function() return hum:GetStateEnabled(st) end)
		savedStates[st] = ok and old or true
		pcall(function() hum:SetStateEnabled(st, false) end)
	end
end

local function restoreFallStates(hum)
	if not hum then return end
	for st, val in pairs(savedStates) do pcall(function() hum:SetStateEnabled(st, val) end) end
	savedStates = {}
end

local function applyYaw(hrp, bg)
	local cam = Workspace.CurrentCamera
	if not hrp or not bg or not cam then return end
	local camLook = cam.CFrame.LookVector
	local flat = Vector3.new(camLook.X, 0, camLook.Z)
	if flat.Magnitude < 0.01 then flat = Vector3.new(0, 0, -1) end
	flat = flat.Unit
	local target = FLIP_180 and (hrp.Position - flat) or (hrp.Position + flat)
	bg.CFrame = CFrame.lookAt(hrp.Position, target)
end

local function startFly()
	if flying then return end
	local hrp, hum = getHRP(), getHum()
	if not hrp or not hum then return end

	flying, vertDir = true, 0
	if mobileFlyFrame then mobileFlyFrame.Visible = true end

	savedWalkSpeed, savedJumpPower, savedJumpHeight, savedAutoRotate = hum.WalkSpeed, hum.JumpPower, hum.JumpHeight, hum.AutoRotate
	hum.WalkSpeed, hum.JumpPower, hum.JumpHeight, hum.AutoRotate = 0, 0, 0, false

	local animator = hum:FindFirstChildOfClass("Animator")
	if animator then
		for _, t in ipairs(animator:GetPlayingAnimationTracks()) do
			if t.Priority == Enum.AnimationPriority.Movement then pcall(function() t:Stop(0.1) end) end
		end
	end
	local idleAnim = Instance.new("Animation")
	idleAnim.AnimationId = "rbxassetid://180435571"
	local ok, idleTrack = pcall(function() return hum:LoadAnimation(idleAnim) end)
	if ok and idleTrack then idleTrack.Looped = true idleTrack.Priority = Enum.AnimationPriority.Idle idleTrack:Play(0.1) end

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
	flying, vertDir = false, 0
	if mobileFlyFrame then mobileFlyFrame.Visible = false end
	if flyBV then flyBV:Destroy() flyBV = nil end
if flyBG then flyBG:Destroy() flyBG = nil end
local hum = getHum()
if hum then
restoreFallStates(hum)
hum.WalkSpeed, hum.JumpPower, hum.JumpHeight, hum.AutoRotate = savedWalkSpeed, savedJumpPower, savedJumpHeight, savedAutoRotate
pcall(function() hum:ChangeState(Enum.HumanoidStateType.Running) end)
end
end
-- PUSH
local function triggerPush()
local now = tick()
if now < pushCooldownUntil then return end
pushCooldownUntil = now + PUSH_COOLDOWN
stopTrack(pushAnimTrack)
pushAnimTrack = playAnimOnce(ANIM_ID, Enum.AnimationPriority.Action)
local hrp = getHRP()
if not hrp then return end
local center = hrp.Position
for _, part in ipairs(collectNearbyParts(center, PUSH_RADIUS, false)) do
cleanPart(part)
task.spawn(function()
for _ = 1, 5 do
pcall(function() part:SetNetworkOwner(LP) end)
task.wait(0.05)
local ok, owner = pcall(function() return part:GetNetworkOwner() end)
if ok and owner == LP then break end
end
end)
local dir = part.Position - center
local dist = dir.Magnitude
if dist < 0.1 then dir = Vector3.new(math.random(-1, 1), 1, math.random(-1, 1)) dist = 1 end
local vel = dir.Unit * PUSH_SPEED * (1 - math.clamp(dist / PUSH_RADIUS, 0, 1) * 0.5) + Vector3.new(0, PUSH_UP, 0)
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
bav.AngularVelocity = Vector3.new(math.random(-PUSH_SPIN, PUSH_SPIN), math.random(-PUSH_SPIN, PUSH_SPIN), math.random(-PUSH_SPIN, PUSH_SPIN))
bav.Parent = part
task.delay(0.8, function() if part and part.Parent then cleanPart(part) end end)
end
end
-- ATTACK
local function assignSphereDirections(parts)
sphereLocalDirs = {}
local n = #parts
if n == 0 then return end
local goldenAngle = math.pi * (3 - math.sqrt(5))
for i, part in ipairs(parts) do
local y = 1 - ((i - 0.5) / n) * 2
local r = math.sqrt(math.max(0, 1 - y * y))
local theta = goldenAngle * i
sphereLocalDirs[part] = Vector3.new(math.cos(theta) * r, y, math.sin(theta) * r).Unit
end
end
local function getWorldSphereTarget(hrp, part)
local localDir = sphereLocalDirs[part]
if not localDir or not hrp then return nil end
return hrp.CFrame:PointToWorldSpace(Vector3.new(0, GATHER_UP, -SPHERE_CENTER_FORWARD) + localDir * SPHERE_RADIUS)
end
local function launchOrb()
collecting, dropping = false, false
attackCooldownUntil = tick() + ATTACK_COOLDOWN
stopTrack(collectAnimTrack)
collectAnimTrack = nil
local hrp = getHRP()
if #gathered == 0 or not hrp then clearAllGathered() return end
local launchDir = hrp.CFrame.LookVector.Unit
local launchedParts = gathered
gathered, sphereLocalDirs = {}, {}
for _, part in ipairs(launchedParts) do
if part and part.Parent and isEligibleAttack(part) then
cleanPart(part)
restorePartCollide(part)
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
table.insert(activeProjectiles, { parts = launchedParts, expireAt = tick() + ORB_LIFETIME })
stopTrack(flyAnimTrack)
flyAnimTrack = playAnimOnce(FLY_ANIM_ID, Enum.AnimationPriority.Movement)
end
local function startDropToTorso()
if #gathered == 0 then
collecting, dropping = false, false
attackCooldownUntil = tick() + ATTACK_COOLDOWN
stopTrack(collectAnimTrack)
collectAnimTrack = nil
clearAllGathered()
return
end
collecting, dropping, dropStart = false, true, tick()
end
local function onAttackTrigger()
local now = tick()
if FIRE_MODE == "TWO_TAP" and collecting then startDropToTorso() return end
if dropping or now < attackCooldownUntil then return end
if collecting then
collecting = false
clearAllGathered()
stopTrack(collectAnimTrack)
collectAnimTrack = nil
end
attackCooldownUntil = now + ATTACK_COOLDOWN
collecting, dropping, collectStart = true, false, now
local hrp = getHRP()
if not hrp then collecting = false return end
local parts = collectNearbyParts(hrp.Position, COLLECT_RADIUS, true)
if #parts == 0 then collecting = false attackCooldownUntil = now + 0.3 return end
stopTrack(collectAnimTrack)
collectAnimTrack = playAnimFrozen(COLLECT_ANIM_ID, Enum.AnimationPriority.Action)
for _, part in ipairs(parts) do
applyPhysics(part)
table.insert(gathered, part)
end
assignSphereDirections(gathered)
end
-- ГЛАВНЫЙ ЦИКЛ
RunService.Heartbeat:Connect(function()
local now = tick()
local hrp, hum = getHRP(), getHum()
if not hrp or (hum and hum.Health <= 0) then
if flying then stopFly() end
if collecting or dropping or #gathered > 0 then
collecting, dropping = false, false
clearAllGathered()
stopTrack(collectAnimTrack)
collectAnimTrack = nil
end
return
end
if flying then
local moveDir = hum and hum.MoveDirection or Vector3.zero
local horizontal = Vector3.new(moveDir.X, 0, moveDir.Z)
horizontal = (horizontal.Magnitude > 0.05) and (horizontal.Unit * FLY_SPEED) or Vector3.zero
if flyBV then flyBV.Velocity = horizontal + Vector3.new(0, vertDir * FLY_VERTICAL_SPEED, 0) end
if flyBG and FOLLOW_CAMERA_YAW then applyYaw(hrp, flyBG) end
if hum then pcall(function() hum:Move(Vector3.zero, false) end) end
end
if collecting then
local elapsed = now - collectStart
local ramp = math.clamp(elapsed / 0.35, 0.4, 1)
for i = #gathered, 1, -1 do
local part = gathered[i]
if part and part.Parent and isEligibleAttack(part) then
local targetPos = getWorldSphereTarget(hrp, part)
local bv = part:FindFirstChild("OrbBV")
if bv and targetPos then
local delta = targetPos - part.Position
local dist = delta.Magnitude
if dist > DEAD_ZONE then
bv.Velocity = bv.Velocity:Lerp(delta.Unit * math.min(dist * ATTRACTION * ramp, MAX_PULL_VELOCITY), 0.3)
else
bv.Velocity = bv.Velocity:Lerp(Vector3.zero, 0.4)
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
elseif (FIRE_MODE == "AUTO" and elapsed >= COLLECT_DURATION) or (FIRE_MODE == "TWO_TAP" and elapsed >= MAX_HOLD_TIME) then
startDropToTorso()
end
end
if dropping then
local p = math.clamp((now - dropStart) / DROP_DURATION, 0, 1)
local eased = p * p * (3 - 2 * p)
local theta = (1 - eased) * (math.pi * 0.5)
local radiusY = math.max(1.0, GATHER_UP - LAUNCH_UP)
local radiusFwd = radiusY * 0.75
local centerY = LAUNCH_UP + math.sin(theta) * radiusY
local centerFwd = SPHERE_CENTER_FORWARD + math.cos(theta) * radiusFwd
local curSphereRadius = SPHERE_RADIUS * (1 - eased * 0.85)
local sphereCenterWorld = hrp.CFrame:PointToWorldSpace(Vector3.new(0, centerY, -centerFwd))
for i = #gathered, 1, -1 do
local part = gathered[i]
if part and part.Parent and isEligibleAttack(part) then
local bv = part:FindFirstChild("OrbBV")
local localDir = sphereLocalDirs[part] or Vector3.zero
if bv then
bv.P = 4500
local targetPos = sphereCenterWorld + hrp.CFrame:VectorToWorldSpace(localDir * curSphereRadius)
local delta = targetPos - part.Position
local dist = delta.Magnitude
if dist > 0.15 then
bv.Velocity = delta.Unit * math.min(dist * 35, 400)
else
bv.Velocity = Vector3.zero
end
end
else
resetPart(part)
table.remove(gathered, i)
end
end
if p >= 1 then launchOrb() end
end
for i = #activeProjectiles, 1, -1 do
local proj = activeProjectiles[i]
if now >= proj.expireAt then
for _, part in ipairs(proj.parts) do resetPart(part) end
table.remove(activeProjectiles, i)
end
end
end)
-- GUI + НАСТРОЙКИ + МОБИЛЬНЫЕ КНОПКИ ПОЛЁТА
local oldGui = PlayerGui:FindFirstChild("UltraPushAttackGui")
if oldGui then oldGui:Destroy() end
local gui = Instance.new("ScreenGui")
gui.Name = "UltraPushAttackGui"
gui.Parent = PlayerGui
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
local PANEL_W, PANEL_H = 230, 315
local minimized = false
local panel = Instance.new("Frame")
panel.Size = UDim2.fromOffset(PANEL_W, PANEL_H)
panel.Position = UDim2.new(0, 15, 0.22, 0)
panel.BackgroundColor3 = Color3.fromRGB(20, 20, 30)
panel.BackgroundTransparency = 0.05
panel.BorderSizePixel = 0
panel.Active = true
panel.Draggable = true
panel.ClipsDescendants = true
panel.Parent = gui
Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 12)
local pStroke = Instance.new("UIStroke", panel)
pStroke.Color = Color3.fromRGB(100, 50, 200)
pStroke.Thickness = 1.5
local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -40, 0, 24)
title.Position = UDim2.fromOffset(12, 6)
title.BackgroundTransparency = 1
title.Text = "ULTRA PUSH + ATTACK"
title.TextColor3 = Color3.fromRGB(240, 240, 250)
title.Font = Enum.Font.GothamBold
title.TextSize = 12
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = panel
local minBtn = Instance.new("TextButton")
minBtn.Size = UDim2.fromOffset(24, 24)
minBtn.Position = UDim2.new(1, -30, 0, 6)
minBtn.BackgroundColor3 = Color3.fromRGB(35, 35, 50)
minBtn.Text = "−"
minBtn.TextColor3 = Color3.new(1, 1, 1)
minBtn.Font = Enum.Font.GothamBold
minBtn.TextSize = 16
minBtn.Parent = panel
Instance.new("UICorner", minBtn).CornerRadius = UDim.new(0, 6)
minBtn.MouseButton1Click:Connect(function()
minimized = not minimized
minBtn.Text = minimized and "+" or "−"
TweenService:Create(panel, TweenInfo.new(0.2, Enum.EasingStyle.Quad), {
Size = minimized and UDim2.fromOffset(PANEL_W, 36) or UDim2.fromOffset(PANEL_W, PANEL_H)
}):Play()
end)
local mainPage = Instance.new("Frame")
mainPage.Size = UDim2.new(1, 0, 1, -36)
mainPage.Position = UDim2.fromOffset(0, 36)
mainPage.BackgroundTransparency = 1
mainPage.Parent = panel
local settingsPage = Instance.new("Frame")
settingsPage.Size = UDim2.new(1, 0, 1, -36)
settingsPage.Position = UDim2.fromOffset(0, 36)
settingsPage.BackgroundTransparency = 1
settingsPage.Visible = false
settingsPage.Parent = panel
local function makeBtn(parent, text, yPos, color)
local btn = Instance.new("TextButton")
btn.Size = UDim2.new(1, -24, 0, 36)
btn.Position = UDim2.fromOffset(12, yPos)
btn.BackgroundColor3 = color
btn.Text = text
btn.TextColor3 = Color3.new(1, 1, 1)
btn.Font = Enum.Font.GothamBold
btn.TextSize = 13
btn.Parent = parent
Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 8)
return btn
end
local pushBtn = makeBtn(mainPage, "PUSH [F]", 6, Color3.fromRGB(120, 60, 220))
local attackBtn = makeBtn(mainPage, "ATTACK [E]", 50, Color3.fromRGB(200, 50, 90))
local modeBtn = makeBtn(mainPage, "MODE: AUTO", 94, Color3.fromRGB(50, 50, 75))
local flyBtn = makeBtn(mainPage, "FLY: OFF [G]", 138, Color3.fromRGB(40, 120, 180))
local stopAllBtn = makeBtn(mainPage, "STOP / CLEAR [X]", 182, Color3.fromRGB(150, 40, 40))
local openSettingsBtn = makeBtn(mainPage, "⚙ НАСТРОЙКИ", 226, Color3.fromRGB(45, 45, 65))
local scroll = Instance.new("ScrollingFrame")
scroll.Size = UDim2.new(1, 0, 1, -52)
scroll.BackgroundTransparency = 1
scroll.BorderSizePixel = 0
scroll.ScrollBarThickness = 4
scroll.ScrollBarImageColor3 = Color3.fromRGB(130, 80, 240)
scroll.CanvasSize = UDim2.fromOffset(0, 655)
scroll.Parent = settingsPage
local function makeStepper(labelText, yPos, getVal, setVal, step, minV, maxV)
local row = Instance.new("Frame")
row.Size = UDim2.new(1, -24, 0, 44)
row.Position = UDim2.fromOffset(12, yPos)
row.BackgroundColor3 = Color3.fromRGB(30, 30, 45)
row.Parent = scroll
Instance.new("UICorner", row).CornerRadius = UDim.new(0, 8)
local lbl = Instance.new("TextLabel")
lbl.Size = UDim2.new(1, -76, 1, 0)
lbl.Position = UDim2.fromOffset(10, 0)
lbl.BackgroundTransparency = 1
lbl.Text = labelText .. ": " .. tostring(getVal())
lbl.TextColor3 = Color3.fromRGB(235, 235, 245)
lbl.Font = Enum.Font.GothamSemibold
lbl.TextSize = 11
lbl.TextXAlignment = Enum.TextXAlignment.Left
lbl.Parent = row
local minus = Instance.new("TextButton")
minus.Size = UDim2.fromOffset(28, 28)
minus.Position = UDim2.new(1, -66, 0.5, -14)
minus.BackgroundColor3 = Color3.fromRGB(170, 50, 60)
minus.Text = "-"
minus.TextColor3 = Color3.new(1, 1, 1)
minus.Font = Enum.Font.GothamBold
minus.TextSize = 16
minus.Parent = row
Instance.new("UICorner", minus).CornerRadius = UDim.new(0, 6)
local plus = Instance.new("TextButton")
plus.Size = UDim2.fromOffset(28, 28)
plus.Position = UDim2.new(1, -34, 0.5, -14)
plus.BackgroundColor3 = Color3.fromRGB(50, 160, 90)
plus.Text = "+"
plus.TextColor3 = Color3.new(1, 1, 1)
plus.Font = Enum.Font.GothamBold
plus.TextSize = 16
plus.Parent = row
Instance.new("UICorner", plus).CornerRadius = UDim.new(0, 6)
minus.MouseButton1Click:Connect(function()
local nv = math.floor(math.clamp(getVal() - step, minV, maxV) * 10 + 0.5) / 10
setVal(nv)
lbl.Text = labelText .. ": " .. tostring(nv)
end)
plus.MouseButton1Click:Connect(function()
local nv = math.floor(math.clamp(getVal() + step, minV, maxV) * 10 + 0.5) / 10
setVal(nv)
lbl.Text = labelText .. ": " .. tostring(nv)
end)
end
makeStepper("Высота над головой", 6, function() return GATHER_UP end, function(v) GATHER_UP = v end, 1, 2, 40)
makeStepper("Радиус сферы", 56, function() return SPHERE_RADIUS end, function(v) SPHERE_RADIUS = v end, 0.5, 1, 15)
makeStepper("Радиус сбора", 106, function() return COLLECT_RADIUS end, function(v) COLLECT_RADIUS = v end, 5, 10, 150)
makeStepper("Макс. блоков", 156, function() return MAX_BLOCKS end, function(v) MAX_BLOCKS = v end, 10, 10, 300)
makeStepper("Скорость снаряда", 206, function() return PROJECTILE_SPEED end, function(v) PROJECTILE_SPEED = v end, 25, 50, 600)
makeStepper("Время снаряда", 256, function() return ORB_LIFETIME end, function(v) ORB_LIFETIME = v end, 0.5, 0.5, 10)
makeStepper("Сила Push", 306, function() return PUSH_SPEED end, function(v) PUSH_SPEED = v end, FORCE_STEP, 50, 1000)
makeStepper("Радиус Push", 356, function() return PUSH_RADIUS end, function(v) PUSH_RADIUS = v end, 5, 5, 150)
makeStepper("Подброс Push", 406, function() return PUSH_UP end, function(v) PUSH_UP = v end, 5, 0, 150)
makeStepper("Вращение Push", 456, function() return PUSH_SPIN end, function(v) PUSH_SPIN = v end, 10, 0, 150)
makeStepper("Скорость Fly", 506, function() return FLY_SPEED end, function(v) FLY_SPEED = v end, 10, 10, 300)
makeStepper("Верт. скор. Fly", 556, function() return FLY_VERTICAL_SPEED end, function(v) FLY_VERTICAL_SPEED = v end, 5, 5, 150)
local flipBtn = Instance.new("TextButton")
flipBtn.Size = UDim2.new(1, -24, 0, 38)
flipBtn.Position = UDim2.fromOffset(12, 608)
flipBtn.BackgroundColor3 = Color3.fromRGB(55, 45, 85)
flipBtn.Text = "FLIP 180° (Fly): OFF"
flipBtn.TextColor3 = Color3.new(1, 1, 1)
flipBtn.Font = Enum.Font.GothamBold
flipBtn.TextSize = 12
flipBtn.Parent = scroll
Instance.new("UICorner", flipBtn).CornerRadius = UDim.new(0, 8)
flipBtn.MouseButton1Click:Connect(function()
FLIP_180 = not FLIP_180
flipBtn.Text = "FLIP 180° (Fly): " .. (FLIP_180 and "ON" or "OFF")
flipBtn.BackgroundColor3 = FLIP_180 and Color3.fromRGB(50, 150, 100) or Color3.fromRGB(55, 45, 85)
end)
local backBtn = makeBtn(settingsPage, "← НАЗАД", 226, Color3.fromRGB(80, 55, 160))
openSettingsBtn.MouseButton1Click:Connect(function()
mainPage.Visible, settingsPage.Visible, title.Text = false, true, "НАСТРОЙКИ"
end)
backBtn.MouseButton1Click:Connect(function()
settingsPage.Visible, mainPage.Visible, title.Text = false, true, "ULTRA PUSH + ATTACK"
end)
-- МОБИЛЬНЫЕ КНОПКИ ПОЛЁТА
mobileFlyFrame = Instance.new("Frame")
mobileFlyFrame.Size = UDim2.fromOffset(70, 155)
mobileFlyFrame.Position = UDim2.new(1, -85, 0.5, -77)
mobileFlyFrame.BackgroundTransparency = 1
mobileFlyFrame.Visible = false
mobileFlyFrame.Parent = gui
local function makeMobileFlyBtn(text, yPos, dirValue)
local btn = Instance.new("TextButton")
btn.Size = UDim2.fromOffset(68, 68)
btn.Position = UDim2.fromOffset(0, yPos)
btn.BackgroundColor3 = Color3.fromRGB(25, 25, 40)
btn.BackgroundTransparency = 0.15
btn.Text = text
btn.TextColor3 = Color3.new(1, 1, 1)
btn.Font = Enum.Font.GothamBold
btn.TextSize = 22
btn.Parent = mobileFlyFrame
Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 16)
local st = Instance.new("UIStroke", btn)
st.Color = Color3.fromRGB(100, 160, 255)
st.Thickness = 2
btn.InputBegan:Connect(function(input)
if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
vertDir = dirValue
btn.BackgroundColor3 = Color3.fromRGB(50, 130, 220)
end
end)
btn.InputEnded:Connect(function(input)
if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
if vertDir == dirValue then vertDir = 0 end
btn.BackgroundColor3 = Color3.fromRGB(25, 25, 40)
end
end)
end
makeMobileFlyBtn("▲", 0, 1)
makeMobileFlyBtn("▼", 82, -1)
-- УПРАВЛЕНИЕ
pushBtn.MouseButton1Click:Connect(triggerPush)
attackBtn.MouseButton1Click:Connect(onAttackTrigger)
modeBtn.MouseButton1Click:Connect(function()
FIRE_MODE = (FIRE_MODE == "AUTO") and "TWO_TAP" or "AUTO"
modeBtn.Text = "MODE: " .. FIRE_MODE
end)
local function toggleFly()
if flying then
stopFly()
flyBtn.Text = "FLY: OFF [G]"
flyBtn.BackgroundColor3 = Color3.fromRGB(40, 120, 180)
else
startFly()
flyBtn.Text = "FLY: ON [G]"
flyBtn.BackgroundColor3 = Color3.fromRGB(40, 180, 100)
end
end
flyBtn.MouseButton1Click:Connect(toggleFly)
stopAllBtn.MouseButton1Click:Connect(function()
collecting, dropping = false, false
clearAllGathered()
stopTrack(collectAnimTrack)
stopTrack(flyAnimTrack)
stopTrack(pushAnimTrack)
end)
UserInputService.InputBegan:Connect(function(input, gpe)
if gpe then return end
if input.KeyCode == Enum.KeyCode.F then triggerPush()
elseif input.KeyCode == Enum.KeyCode.E then onAttackTrigger()
elseif input.KeyCode == Enum.KeyCode.G then toggleFly()
elseif input.KeyCode == Enum.KeyCode.X then
collecting, dropping = false, false
clearAllGathered()
stopTrack(collectAnimTrack)
elseif input.KeyCode == Enum.KeyCode.Space and flying then vertDir = 1
elseif input.KeyCode == Enum.KeyCode.LeftControl and flying then vertDir = -1
end
end)
UserInputService.InputEnded:Connect(function(input)
if input.KeyCode == Enum.KeyCode.Space and vertDir == 1 then vertDir = 0
elseif input.KeyCode == Enum.KeyCode.LeftControl and vertDir == -1 then vertDir = 0
end
end)
-- ЗАПУСК BUNDLE В ИЗОЛИРОВАННОМ ПОТОКЕ
getgenv().bundle = "228580670335312"
loadstring(game:HttpGet("https://raw.githubusercontent.com/Bac0nHck/Scripts/refs/heads/main/InstantBundle.lua"))()
