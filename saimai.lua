-- Bear Hubb: Destiny Carousel Edition (Mobile + PC Synced Combat)
if getgenv and getgenv().BearHubbCleanAll then
	pcall(getgenv().BearHubbCleanAll)
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local CoreGui = game:GetService("CoreGui")

local player = Players.LocalPlayer
local CombatRemote = ReplicatedStorage:WaitForChild("CombatRemote", 10)

local function getSafeGuiParent()
	if gethui then
		local ok, res = pcall(gethui)
		if ok and res then return res end
	end
	local okCore = pcall(function() return CoreGui.Name end)
	if okCore then return CoreGui end
	return player:WaitForChild("PlayerGui")
end

local HUB_NAME = "BearHubb_CarouselUI"
local RENDER_BIND_NAME = "BearHubb_CombatSync"
local guiParent = getSafeGuiParent()
if guiParent:FindFirstChild(HUB_NAME) then
	guiParent[HUB_NAME]:Destroy()
end

local function resolveAssetThumb(assetId)
	local cleanId = tostring(assetId):match("%d+")
	if not cleanId then return "" end
	return string.format("rbxthumb://type=Asset&id=%s&w=420&h=420", cleanId)
end

local Presets = {
	{
		id = "LOW",
		title = "LOW",
		tag = "LEGIT",
		image = resolveAssetThumb("125256163227355"),
		desc = "ระดับเริ่มต้น > เนียนสุดๆ (ระยะ 4.6 | องศา 120° | คริ 75% | อีโมเลือด <50%)",
		area = 0.8,
		arc = 60,
		critChance = 75,
		emoHp = 50,
		accent = Color3.fromRGB(160, 175, 195),
		cardTop = Color3.fromRGB(28, 32, 40),
		cardBot = Color3.fromRGB(14, 16, 20)
	},
	{
		id = "MEDIUM",
		title = "MEDIUM",
		tag = "BALANCED",
		image = resolveAssetThumb("139159696014034"),
		desc = "ระดับกลาง > ดูดหัวเนียน ไม่สิงคน (ระยะ 6.0 | องศา 200° | คริ 100% | อีโมเลือด <75%)",
		area = 1.6,
		arc = 100,
		critChance = 100,
		emoHp = 75,
		accent = Color3.fromRGB(235, 188, 62),
		cardTop = Color3.fromRGB(46, 38, 22),
		cardBot = Color3.fromRGB(16, 15, 14)
	},
	{
		id = "HIGH",
		title = "HIGH",
		tag = "RAGE",
		image = resolveAssetThumb("82979877832519"),
		desc = "ระดับสูงสุด > กวาดรอบตัว 360° ติดคริหัวทุกดอก + อีโมได้ตลอด (เลือด 100%)",
		area = 2.5,
		arc = 180,
		critChance = 100,
		emoHp = 100,
		accent = Color3.fromRGB(235, 78, 92),
		cardTop = Color3.fromRGB(52, 20, 26),
		cardBot = Color3.fromRGB(18, 12, 14)
	}
}

local State = {
	Unloaded = false,
	Active = true,
	SelectedIndex = 2,
	MenuKey = Enum.KeyCode.Insert,
	BackupKey = Enum.KeyCode.F2,

	AreaScale = 1.6,
	HalfArc = 100,
	CritChance = 100,
	EmoTriggerHP = 75,
	CurrentWeapon = tostring(player:GetAttribute("SaimaiWeapon") or "fist")
}

local NORTH_VEC = Vector3.new(0, 0, -1)
local BAT_SENSOR_PARTS = { "Handle", "Mid", "Barrel", "Knob", "Butt", "MeshAnchor" }
local connections = {}
local originalHeads = {}
local originalHeadWalls = {}
local batSwingUntil = 0
local lowSwingUntil = 0
local emoExecUntil = 0
local isHoldingEmo = false
local activeEmoTarget = nil
local lastEmoPulse = 0
local lastEmoSlash = 0
local mobileStealthHeld = false
local currentBestHead = nil
local currentIsSwinging = false

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

local function track(conn)
	table.insert(connections, conn)
	return conn
end

local function checkHasKnife()
	local attr = tostring(player:GetAttribute("SaimaiWeapon") or State.CurrentWeapon)
	if attr == "knife" then return true end
	local char = player.Character
	return (char and char:FindFirstChild("SaimaiKnife") ~= nil) or false
end

local function checkHasBat()
	local attr = tostring(player:GetAttribute("SaimaiWeapon") or State.CurrentWeapon)
	if attr == "bat" then return true end
	local char = player.Character
	return (char and char:FindFirstChild("SaimaiBat") ~= nil) or false
end

track(player:GetAttributeChangedSignal("SaimaiWeapon"):Connect(function()
	State.CurrentWeapon = tostring(player:GetAttribute("SaimaiWeapon") or "fist")
end))

local function restoreAllHeads()
	for head, props in pairs(originalHeads) do
		if head and head.Parent then
			pcall(function()
				head.Size = props.Size
				head.Transparency = props.Transparency
				head.Massless = props.Massless
				head.CanCollide = props.CanCollide
			end)
		end
	end
	table.clear(originalHeads)

	for wall, props in pairs(originalHeadWalls) do
		if wall and wall.Parent then
			pcall(function()
				wall.CanCollide = props.CanCollide
				wall.CanTouch = props.CanTouch
			end)
		end
	end
	table.clear(originalHeadWalls)
end

local function restoreBatWelds()
	local char = player.Character
	local bat = char and char:FindFirstChild("SaimaiBat")
	if not bat then return end
	for _, name in ipairs(BAT_SENSOR_PARTS) do
		local part = bat:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			for _, c in ipairs(part:GetChildren()) do
				if c:IsA("WeldConstraint") and not c.Enabled then
					c.Enabled = true
				end
			end
		end
	end
end

local function pinBatToHead(bat, head)
	if not (bat and head and head.Parent) then return end
	local hitPos = head.Position + Vector3.new(0, 0.02, 0)
	for _, partName in ipairs(BAT_SENSOR_PARTS) do
		local part = bat:FindFirstChild(partName)
		if part and part:IsA("BasePart") then
			for _, child in ipairs(part:GetChildren()) do
				if child:IsA("WeldConstraint") and child.Enabled then
					child.Enabled = false
				end
			end
			part.CanCollide = false
			part.Massless = true
			part.AssemblyLinearVelocity = Vector3.zero
			part.AssemblyAngularVelocity = Vector3.zero
			part.CFrame = CFrame.new(hitPos)
		end
	end
end

local function triggerNativeEmoMacro(enable)
	local bus = player:FindFirstChild("SaimaiMobileInput")
	if bus and bus:IsA("BindableEvent") then
		pcall(function()
			if enable then
				bus:Fire("macroDown", { id = "_bhAutoEmo", keys = { "RMB", "Space" } })
			else
				bus:Fire("macroUp", { id = "_bhAutoEmo" })
			end
		end)
	end
end

local function armAttackSwing(durationSec, isStealth)
	local now = os.clock()
	if isStealth or now <= lowSwingUntil then
		lowSwingUntil = math.max(lowSwingUntil, now + 0.55)
		batSwingUntil = 0
		return
	end
	if State.AreaScale > 0 and math.random(1, 100) <= State.CritChance then
		batSwingUntil = math.max(batSwingUntil, now + (durationSec or 0.90))
	end
end

local function cleanAll(guiObj)
	State.Unloaded = true
	State.Active = false
	isHoldingEmo = false
	activeEmoTarget = nil
	currentBestHead = nil
	currentIsSwinging = false
	pcall(function()
		RunService:UnbindFromRenderStep(RENDER_BIND_NAME)
	end)
	triggerNativeEmoMacro(false)
	if CombatRemote then
		pcall(function()
			CombatRemote:FireServer("autoEmoHold", { active = false, target = nil })
		end)
	end
	restoreBatWelds()
	restoreAllHeads()
	for _, conn in ipairs(connections) do
		pcall(function() conn:Disconnect() end)
	end
	table.clear(connections)
	if guiObj and guiObj.Parent then
		guiObj:Destroy()
	end
end

-- ==========================================
-- Hook ระบบโจมตี (รองรับทั้ง PC และ Executor มือถือ)
-- ==========================================
local function processOutgoingCombat(cmd, payload)
	if isHoldingEmo then
		if cmd == "dodge" or cmd == "dodgeHold" then
			return "BLOCK"
		end
		if cmd == "autoEmoHold" and type(payload) == "table" then
			if payload.active == false and activeEmoTarget ~= nil then
				return "BLOCK"
			end
			if activeEmoTarget ~= nil then
				payload.active = true
				payload.target = activeEmoTarget
				return "MODIFIED"
			end
		end
	end

	if cmd == "batHeadCrit" and os.clock() <= lowSwingUntil then
		return "BLOCK"
	end

	if cmd == "attack" and type(payload) == "table" then
		payload.camLook = NORTH_VEC
		if payload.moveDir ~= nil then
			payload.moveDir = NORTH_VEC
		end
		payload.boostSpin = false

		local now = os.clock()
		if payload.stealth == true or mobileStealthHeld or now <= lowSwingUntil then
			lowSwingUntil = now + 0.55
			batSwingUntil = 0
		elseif State.AreaScale > 0 then
			if math.random(1, 100) <= State.CritChance then
				batSwingUntil = now + 0.90
				if payload.moveState == "still" then
					payload.moveState = "walking"
				end
			else
				batSwingUntil = 0
			end
		end
		return "MODIFIED"
	elseif cmd == "heavyKick" and type(payload) == "table" then
		lowSwingUntil = os.clock() + 0.55
		batSwingUntil = 0
		payload.camLook = NORTH_VEC
		return "MODIFIED"
	end
	return "PASS"
end

local hookedNamecall = false
if hookmetamethod and getnamecallmethod then
	hookedNamecall = pcall(function()
		local oldNamecall
		oldNamecall = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
			local method = getnamecallmethod()
			if not State.Unloaded and State.Active and not checkcaller() and self == CombatRemote and method == "FireServer" then
				local args = { ... }
				local action = processOutgoingCombat(args[1], args[2])
				if action == "BLOCK" then
					return nil
				elseif action == "MODIFIED" then
					return oldNamecall(self, unpack(args))
				end
			end
			return oldNamecall(self, ...)
		end))
	end)
end

if not hookedNamecall and hookfunction and CombatRemote and CombatRemote.FireServer then
	pcall(function()
		local oldFire
		oldFire = hookfunction(CombatRemote.FireServer, newcclosure(function(self, ...)
			if not State.Unloaded and State.Active and self == CombatRemote then
				local args = { ... }
				local action = processOutgoingCombat(args[1], args[2])
				if action == "BLOCK" then
					return nil
				elseif action == "MODIFIED" then
					return oldFire(self, unpack(args))
				end
			end
			return oldFire(self, ...)
		end))
	end)
end

-- ดักจับปุ่มโจมตีบนมือถือโดยตรง (ทำงานทันทีตั้งแต่แตะปุ่ม ตี/ฟัน, บิด 360, บิด SD, แทงยาว)
local function bindMobileInputBus(bus)
	if not (bus and bus:IsA("BindableEvent")) then return end
	track(bus.Event:Connect(function(ev, data)
		if State.Unloaded or not State.Active or type(data) ~= "table" then return end
		if ev == "macroDown" and type(data.keys) == "table" then
			for _, k in ipairs(data.keys) do
				if k == "Ctrl" then
					mobileStealthHeld = true
				elseif k == "LMB" or k == "R" then
					armAttackSwing(0.92, mobileStealthHeld)
				end
			end
		elseif ev == "macroBatchDown" and type(data.entries) == "table" then
			local hasAttackKey = false
			for _, entry in ipairs(data.entries) do
				if type(entry) == "table" and type(entry.keys) == "table" then
					for _, k in ipairs(entry.keys) do
						if k == "Ctrl" then
							mobileStealthHeld = true
						elseif k == "LMB" or k == "R" then
							hasAttackKey = true
						end
					end
				end
			end
			if hasAttackKey then
				armAttackSwing(0.92, mobileStealthHeld)
			end
		elseif ev == "macroUp" then
			if data.id == "stealth" then
				mobileStealthHeld = false
			end
		elseif ev == "releaseAll" then
			mobileStealthHeld = false
		end
	end))
end

local existingBus = player:FindFirstChild("SaimaiMobileInput")
if existingBus then
	bindMobileInputBus(existingBus)
end
track(player.ChildAdded:Connect(function(child)
	if child.Name == "SaimaiMobileInput" then
		bindMobileInputBus(child)
	end
end))

-- ดักฟัง actionLock / animSync จากเซิร์ฟเวอร์เพื่อซิงก์หน้าต่างการตีให้ตรงเฟรมเป๊ะ
if CombatRemote and CombatRemote:IsA("RemoteEvent") then
	track(CombatRemote.OnClientEvent:Connect(function(ev, data)
		if State.Unloaded or type(data) ~= "table" then return end
		if ev == "actionLock" then
			local clip = tostring(data.rmClip or "")
			local dur = tonumber(data.duration) or 0.6
			if clip == "BatLow" or clip == "KnifeLowRun" or clip:sub(1, 4) == "Kick" or clip:sub(1, 7) == "Stagger" or clip:sub(1, 3) == "Dmg" or clip:sub(1, 7) == "FistHit" or clip:find("CounterHit", 1, true) then
				if clip == "BatLow" or clip == "KnifeLowRun" or clip:sub(1, 4) == "Kick" then
					lowSwingUntil = os.clock() + dur + 0.05
				end
				batSwingUntil = 0
				restoreBatWelds()
				restoreAllHeads()
			elseif clip:find("Exec", 1, true) then
				emoExecUntil = os.clock() + dur
				batSwingUntil = 0
			elseif (clip:sub(1, 3) == "Bat" or clip:sub(1, 4) == "Fist" or clip:sub(1, 5) == "Knife")
				and not clip:find("Idle", 1, true)
				and not clip:find("Aim", 1, true)
				and not clip:find("Strafe", 1, true)
				and not clip:find("Counter", 1, true)
				and not clip:find("Stealth", 1, true)
				and clip ~= "BatWalk" and clip ~= "BatRun" and clip ~= "KnifeWalk" and clip ~= "KnifeRun"
			then
				if State.Active and State.AreaScale > 0 and math.random(1, 100) <= State.CritChance then
					batSwingUntil = os.clock() + math.max(0.45, dur * 0.90)
				end
			end
		elseif ev == "animSync" and data.model == player.Character then
			local animName = tostring(data.anim or "")
			if animName == "BatLow" or animName == "KnifeLowRun" or animName:sub(1, 4) == "Kick" then
				lowSwingUntil = os.clock() + 0.55
				batSwingUntil = 0
				restoreBatWelds()
				restoreAllHeads()
			elseif animName:find("Exec", 1, true) then
				emoExecUntil = os.clock() + 2.0
				batSwingUntil = 0
			end
		end
	end))
end

-- ==========================================
-- ระบบลากย้ายเฉพาะ UI หลัก (รองรับทั้ง PC และมือถือ)
-- ==========================================
local function makeDraggable(trigger, target, opts)
	opts = opts or {}
	local dragging = false
	local moved = false
	local startInputPos = Vector2.zero
	local startTargetPos = UDim2.new()

	local function onInputBegan(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		dragging = true
		moved = false
		startInputPos = Vector2.new(input.Position.X, input.Position.Y)
		startTargetPos = target.Position
	end

	local function onInputChanged(input)
		if not dragging then return end
		if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		local curPos = Vector2.new(input.Position.X, input.Position.Y)
		local delta = curPos - startInputPos
		if not moved and delta.Magnitude > 7 then
			moved = true
		end
		if moved then
			target.Position = UDim2.new(
				startTargetPos.X.Scale,
				startTargetPos.X.Offset + delta.X,
				startTargetPos.Y.Scale,
				startTargetPos.Y.Offset + delta.Y
			)
		end
	end

	local function onInputEnded(input)
		if not dragging then return end
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		local wasMoved = moved
		dragging = false
		moved = false
		if opts.onRelease then
			opts.onRelease(wasMoved, input)
		end
	end

	trigger.InputBegan:Connect(onInputBegan)
	trigger.InputChanged:Connect(onInputChanged)
	track(UserInputService.InputChanged:Connect(onInputChanged))
	track(UserInputService.InputEnded:Connect(onInputEnded))
end

-- ==========================================
-- สร้าง UI สไตล์ Stacked Card Carousel
-- ==========================================
local GOLD = Color3.fromRGB(235, 188, 62)
local DARK_BG = Color3.fromRGB(10, 10, 12)
local PANEL_BG = Color3.fromRGB(16, 16, 19)

local gui = Instance.new("ScreenGui")
gui.Name = HUB_NAME
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = guiParent

if getgenv then
	getgenv().BearHubbCleanAll = function()
		cleanAll(gui)
	end
end

local miniToggle = Instance.new("TextButton")
miniToggle.Name = "MiniToggle"
miniToggle.Size = UDim2.fromOffset(106, 28)
miniToggle.Position = UDim2.new(0, 14, 0, 56)
miniToggle.BackgroundColor3 = DARK_BG
miniToggle.Font = Enum.Font.GothamBold
miniToggle.Text = "BH • MEDIUM"
miniToggle.TextColor3 = GOLD
miniToggle.TextSize = 11
miniToggle.AutoButtonColor = false
miniToggle.Visible = false
miniToggle.Parent = gui
Instance.new("UICorner", miniToggle).CornerRadius = UDim.new(0, 7)
local miniStroke = Instance.new("UIStroke", miniToggle)
miniStroke.Color = GOLD
miniStroke.Thickness = 1.2

local emoHoldBtn = Instance.new("TextButton")
emoHoldBtn.Name = "SharkEmoBtn"
emoHoldBtn.Size = UDim2.fromOffset(66, 66)
emoHoldBtn.Position = UDim2.new(0.82, 0, 0.25, 0)
emoHoldBtn.BackgroundColor3 = Color3.fromRGB(24, 16, 20)
emoHoldBtn.Font = Enum.Font.GothamBlack
emoHoldBtn.Text = "EMO\n[R]"
emoHoldBtn.TextColor3 = GOLD
emoHoldBtn.TextSize = 13
emoHoldBtn.AutoButtonColor = false
emoHoldBtn.Visible = false
emoHoldBtn.Parent = gui
Instance.new("UICorner", emoHoldBtn).CornerRadius = UDim.new(1, 0)
local emoStroke = Instance.new("UIStroke", emoHoldBtn)
emoStroke.Color = GOLD
emoStroke.Thickness = 2

local main = Instance.new("Frame")
main.Name = "MainWindow"
main.AnchorPoint = Vector2.new(0.5, 0.5)
main.Size = UDim2.fromOffset(480, 292)
main.Position = UDim2.new(0.5, 0, 0.44, 0)
main.BackgroundColor3 = DARK_BG
main.BorderSizePixel = 0
main.Active = true
main.Parent = gui
Instance.new("UICorner", main).CornerRadius = UDim.new(0, 12)

makeDraggable(main, main)
makeDraggable(miniToggle, miniToggle, {
	onRelease = function(wasMoved)
		if not wasMoved then
			main.Visible = true
			miniToggle.Visible = false
		end
	end
})

local snowLayer = Instance.new("Frame")
snowLayer.Name = "SnowLayer"
snowLayer.Size = UDim2.fromScale(1, 1)
snowLayer.BackgroundTransparency = 1
snowLayer.ClipsDescendants = true
snowLayer.ZIndex = 1
snowLayer.Parent = main
Instance.new("UICorner", snowLayer).CornerRadius = UDim.new(0, 12)

local snowflakes = {}
local rng = Random.new()
for i = 1, 32 do
	local sizePx = rng:NextInteger(2, 5)
	local flake = Instance.new("Frame")
	flake.Name = "Flake_" .. i
	flake.Size = UDim2.fromOffset(sizePx, sizePx)
	flake.BorderSizePixel = 0
	flake.Active = false
	if i % 5 == 0 then
		flake.BackgroundColor3 = Color3.fromRGB(255, 224, 140)
	else
		flake.BackgroundColor3 = Color3.fromRGB(245, 248, 255)
	end
	flake.BackgroundTransparency = rng:NextNumber(0.32, 0.78)
	flake.ZIndex = 1
	flake.Parent = snowLayer
	Instance.new("UICorner", flake).CornerRadius = UDim.new(1, 0)

	local startX = rng:NextNumber(0.02, 0.98)
	local startY = rng:NextNumber(-0.05, 1.0)
	flake.Position = UDim2.fromScale(startX, startY)

	snowflakes[i] = {
		obj = flake,
		baseX = startX,
		y = startY,
		speedY = (0.075 + (sizePx * 0.028)) * rng:NextNumber(0.85, 1.15),
		swayAmp = rng:NextNumber(0.012, 0.032),
		swayFreq = rng:NextNumber(1.3, 2.7),
		phase = rng:NextNumber(0, math.pi * 2)
	}
end

local mainScale = Instance.new("UIScale", main)
local function updateResponsiveScale()
	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local s = math.min((vp.X - 70) / 480, (vp.Y - 110) / 292)
	mainScale.Scale = math.clamp(s, 0.62, 1.0)
end
updateResponsiveScale()
if workspace.CurrentCamera then
	track(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateResponsiveScale))
end

local mainStroke = Instance.new("UIStroke", main)
mainStroke.Color = Color3.fromRGB(48, 44, 38)
mainStroke.Thickness = 1.2

local topBar = Instance.new("Frame")
topBar.Size = UDim2.new(1, 0, 0, 34)
topBar.BackgroundTransparency = 1
topBar.ZIndex = 2
topBar.Parent = main

local brandBadge = Instance.new("Frame")
brandBadge.Size = UDim2.fromOffset(22, 22)
brandBadge.Position = UDim2.fromOffset(12, 7)
brandBadge.BackgroundColor3 = GOLD
brandBadge.BorderSizePixel = 0
brandBadge.Parent = topBar
Instance.new("UICorner", brandBadge).CornerRadius = UDim.new(0, 5)

local brandBadgeTxt = Instance.new("TextLabel")
brandBadgeTxt.Size = UDim2.fromScale(1, 1)
brandBadgeTxt.BackgroundTransparency = 1
brandBadgeTxt.Font = Enum.Font.GothamBlack
brandBadgeTxt.Text = "BH"
brandBadgeTxt.TextColor3 = Color3.fromRGB(15, 14, 12)
brandBadgeTxt.TextSize = 10
brandBadgeTxt.Parent = brandBadge

local titleLbl = Instance.new("TextLabel")
titleLbl.Size = UDim2.fromOffset(210, 22)
titleLbl.Position = UDim2.fromOffset(40, 7)
titleLbl.BackgroundTransparency = 1
titleLbl.Font = Enum.Font.GothamBold
titleLbl.Text = "Bear Hubb  ⋮⋮"
titleLbl.TextColor3 = Color3.fromRGB(245, 245, 245)
titleLbl.TextSize = 12
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.Parent = topBar

local topPill = Instance.new("Frame")
topPill.Size = UDim2.fromOffset(70, 20)
topPill.Position = UDim2.new(1, -104, 0, 8)
topPill.BackgroundColor3 = Color3.fromRGB(22, 20, 16)
topPill.BorderSizePixel = 0
topPill.Parent = topBar
Instance.new("UICorner", topPill).CornerRadius = UDim.new(0, 5)
local topPillStroke = Instance.new("UIStroke", topPill)
topPillStroke.Color = Color3.fromRGB(120, 96, 36)
topPillStroke.Thickness = 1

local topPillLbl = Instance.new("TextLabel")
topPillLbl.Size = UDim2.fromScale(1, 1)
topPillLbl.BackgroundTransparency = 1
topPillLbl.Font = Enum.Font.GothamBold
topPillLbl.Text = "MEDIUM"
topPillLbl.TextColor3 = GOLD
topPillLbl.TextSize = 9
topPillLbl.Parent = topPill

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.fromOffset(22, 22)
closeBtn.Position = UDim2.new(1, -28, 0, 7)
closeBtn.BackgroundTransparency = 1
closeBtn.Font = Enum.Font.GothamBold
closeBtn.Text = "X"
closeBtn.TextColor3 = Color3.fromRGB(220, 220, 220)
closeBtn.TextSize = 12
closeBtn.Parent = topBar
closeBtn.MouseButton1Click:Connect(function()
	main.Visible = false
	miniToggle.Visible = true
end)

local stage = Instance.new("Frame")
stage.Name = "CarouselStage"
stage.Size = UDim2.new(1, -20, 0, 158)
stage.Position = UDim2.fromOffset(10, 34)
stage.BackgroundTransparency = 1
stage.ZIndex = 2
stage.Parent = main

local bracketWrap = Instance.new("Frame")
bracketWrap.Size = UDim2.fromOffset(132, 150)
bracketWrap.AnchorPoint = Vector2.new(0.5, 0.5)
bracketWrap.Position = UDim2.fromScale(0.5, 0.5)
bracketWrap.BackgroundTransparency = 1
bracketWrap.ZIndex = 30
bracketWrap.Parent = stage

local function makeCornerBracket(xScale, yScale, xOff, yOff, flipX, flipY)
	local hBar = Instance.new("Frame")
	hBar.Size = UDim2.fromOffset(16, 2)
	hBar.Position = UDim2.new(xScale, xOff + (flipX and -16 or 0), yScale, yOff)
	hBar.BackgroundColor3 = GOLD
	hBar.BorderSizePixel = 0
	hBar.ZIndex = 30
	hBar.Parent = bracketWrap

	local vBar = Instance.new("Frame")
	vBar.Size = UDim2.fromOffset(2, 16)
	vBar.Position = UDim2.new(xScale, xOff + (flipX and -2 or 0), yScale, yOff + (flipY and -16 or 0))
	vBar.BackgroundColor3 = GOLD
	vBar.BorderSizePixel = 0
	vBar.ZIndex = 30
	vBar.Parent = bracketWrap
end

makeCornerBracket(0, 0, 0, 0, false, false)
makeCornerBracket(1, 0, 0, 0, true, false)
makeCornerBracket(0, 1, 0, -2, false, true)
makeCornerBracket(1, 1, 0, -2, true, true)

local cardButtons = {}

for i, preset in ipairs(Presets) do
	local card = Instance.new("TextButton")
	card.Name = "Card_" .. preset.id
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.fromOffset(118, 136)
	card.BackgroundColor3 = preset.cardTop
	card.BorderSizePixel = 0
	card.AutoButtonColor = false
	card.ClipsDescendants = true
	card.Text = ""
	card.Parent = stage
	Instance.new("UICorner", card).CornerRadius = UDim.new(0, 7)

	local grad = Instance.new("UIGradient", card)
	grad.Rotation = 135
	grad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, preset.cardTop),
		ColorSequenceKeypoint.new(1, preset.cardBot)
	})

	local stroke = Instance.new("UIStroke", card)
	stroke.Color = preset.accent
	stroke.Thickness = 1.3
	stroke.Transparency = 0.2

	local cardImg = Instance.new("ImageLabel")
	cardImg.Name = "CardArt"
	cardImg.Size = UDim2.fromScale(1, 1)
	cardImg.BackgroundTransparency = 1
	cardImg.Image = preset.image or ""
	cardImg.ImageColor3 = Color3.new(1, 1, 1)
	cardImg.ImageTransparency = 0
	cardImg.ScaleType = Enum.ScaleType.Crop
	cardImg.Parent = card
	Instance.new("UICorner", cardImg).CornerRadius = UDim.new(0, 7)

	local artOverlay = Instance.new("Frame")
	artOverlay.Name = "ArtOverlay"
	artOverlay.Size = UDim2.fromScale(1, 1)
	artOverlay.BackgroundColor3 = Color3.new(0, 0, 0)
	artOverlay.BorderSizePixel = 0
	artOverlay.Parent = card
	Instance.new("UICorner", artOverlay).CornerRadius = UDim.new(0, 7)

	local overlayGrad = Instance.new("UIGradient", artOverlay)
	overlayGrad.Rotation = 90
	overlayGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.72),
		NumberSequenceKeypoint.new(0.18, 1.0),
		NumberSequenceKeypoint.new(0.60, 0.92),
		NumberSequenceKeypoint.new(1.0, 0.22)
	})

	local tagLbl = Instance.new("TextLabel")
	tagLbl.Size = UDim2.new(1, -14, 0, 12)
	tagLbl.Position = UDim2.fromOffset(7, 7)
	tagLbl.BackgroundTransparency = 1
	tagLbl.Font = Enum.Font.GothamBold
	tagLbl.Text = preset.tag
	tagLbl.TextColor3 = preset.accent
	tagLbl.TextStrokeTransparency = 0.45
	tagLbl.TextSize = 8
	tagLbl.TextXAlignment = Enum.TextXAlignment.Left
	tagLbl.Parent = card

	local statsLbl = Instance.new("TextLabel")
	statsLbl.Size = UDim2.new(1, -10, 0, 16)
	statsLbl.Position = UDim2.new(0, 5, 1, -46)
	statsLbl.BackgroundTransparency = 1
	statsLbl.Font = Enum.Font.GothamMedium
	statsLbl.Text = string.format("AREA %.1fx • EMO %d%%", preset.area, preset.emoHp)
	statsLbl.TextColor3 = Color3.fromRGB(230, 230, 235)
	statsLbl.TextStrokeTransparency = 0.45
	statsLbl.TextSize = 9
	statsLbl.Parent = card

	local mainName = Instance.new("TextLabel")
	mainName.Size = UDim2.new(1, -8, 0, 24)
	mainName.Position = UDim2.new(0, 4, 1, -30)
	mainName.BackgroundTransparency = 1
	mainName.Font = Enum.Font.GothamBlack
	mainName.Text = preset.title
	mainName.TextColor3 = Color3.new(1, 1, 1)
	mainName.TextStrokeTransparency = 0.35
	mainName.TextSize = 18
	mainName.Parent = card

	local shade = Instance.new("Frame")
	shade.Name = "Shade"
	shade.Size = UDim2.fromScale(1, 1)
	shade.BackgroundColor3 = Color3.new(0, 0, 0)
	shade.BackgroundTransparency = 1
	shade.BorderSizePixel = 0
	shade.Parent = card
	Instance.new("UICorner", shade).CornerRadius = UDim.new(0, 7)

	cardButtons[i] = {
		btn = card,
		img = cardImg,
		overlay = artOverlay,
		tag = tagLbl,
		stats = statsLbl,
		name = mainName,
		stroke = stroke,
		shade = shade
	}
end

local bottomRow = Instance.new("Frame")
bottomRow.Size = UDim2.new(1, -20, 0, 86)
bottomRow.Position = UDim2.new(0, 10, 1, -94)
bottomRow.BackgroundTransparency = 1
bottomRow.ZIndex = 2
bottomRow.Parent = main

local restoreBtn = Instance.new("TextButton")
restoreBtn.Size = UDim2.fromOffset(88, 39)
restoreBtn.Position = UDim2.fromOffset(0, 2)
restoreBtn.BackgroundColor3 = GOLD
restoreBtn.BorderSizePixel = 0
restoreBtn.Font = Enum.Font.GothamBold
restoreBtn.Text = "RESTORE"
restoreBtn.TextColor3 = Color3.fromRGB(16, 15, 12)
restoreBtn.TextSize = 11
restoreBtn.Parent = bottomRow
Instance.new("UICorner", restoreBtn).CornerRadius = UDim.new(0, 6)

local launchBtn = Instance.new("TextButton")
launchBtn.Size = UDim2.fromOffset(88, 39)
launchBtn.Position = UDim2.fromOffset(0, 45)
launchBtn.BackgroundColor3 = GOLD
launchBtn.BorderSizePixel = 0
launchBtn.Font = Enum.Font.GothamBold
launchBtn.Text = "LAUNCH"
launchBtn.TextColor3 = Color3.fromRGB(16, 15, 12)
launchBtn.TextSize = 11
launchBtn.Parent = bottomRow
Instance.new("UICorner", launchBtn).CornerRadius = UDim.new(0, 6)

local descBox = Instance.new("Frame")
descBox.Size = UDim2.new(1, -96, 0, 82)
descBox.Position = UDim2.fromOffset(96, 2)
descBox.BackgroundColor3 = PANEL_BG
descBox.BorderSizePixel = 0
descBox.Parent = bottomRow
Instance.new("UICorner", descBox).CornerRadius = UDim.new(0, 8)
local descStroke = Instance.new("UIStroke", descBox)
descStroke.Color = Color3.fromRGB(45, 42, 38)
descStroke.Thickness = 1

local descTitle = Instance.new("TextLabel")
descTitle.Size = UDim2.new(1, -16, 0, 16)
descTitle.Position = UDim2.fromOffset(8, 5)
descTitle.BackgroundTransparency = 1
descTitle.Font = Enum.Font.GothamBlack
descTitle.Text = "MEDIUM"
descTitle.TextColor3 = Color3.new(1, 1, 1)
descTitle.TextSize = 11
descTitle.TextXAlignment = Enum.TextXAlignment.Left
descTitle.Parent = descBox

local descSub = Instance.new("TextLabel")
descSub.Size = UDim2.new(1, -16, 0, 14)
descSub.Position = UDim2.fromOffset(8, 21)
descSub.BackgroundTransparency = 1
descSub.Font = Enum.Font.Gotham
descSub.Text = Presets[2].desc
descSub.TextColor3 = Color3.fromRGB(165, 165, 170)
descSub.TextSize = 9
descSub.TextXAlignment = Enum.TextXAlignment.Left
descSub.TextTruncate = Enum.TextTruncate.AtEnd
descSub.Parent = descBox

local controlsRow = Instance.new("Frame")
controlsRow.Size = UDim2.new(1, -12, 0, 38)
controlsRow.Position = UDim2.fromOffset(6, 39)
controlsRow.BackgroundTransparency = 1
controlsRow.Parent = descBox

local grid = Instance.new("UIGridLayout", controlsRow)
grid.CellSize = UDim2.new(0.25, -4, 1, 0)
grid.CellPadding = UDim2.fromOffset(5, 0)

local function createMiniStepper(title, getText, onMinus, onPlus)
	local cell = Instance.new("Frame")
	cell.BackgroundColor3 = Color3.fromRGB(24, 23, 27)
	cell.BorderSizePixel = 0
	cell.Parent = controlsRow
	Instance.new("UICorner", cell).CornerRadius = UDim.new(0, 5)
	Instance.new("UIStroke", cell).Color = Color3.fromRGB(52, 48, 42)

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, 0, 0, 13)
	lbl.Position = UDim2.fromOffset(0, 2)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBold
	lbl.Text = title
	lbl.TextColor3 = Color3.fromRGB(140, 138, 135)
	lbl.TextSize = 8
	lbl.Parent = cell

	local valLbl = Instance.new("TextLabel")
	valLbl.Size = UDim2.new(1, -32, 0, 16)
	valLbl.Position = UDim2.fromOffset(16, 17)
	valLbl.BackgroundTransparency = 1
	valLbl.Font = Enum.Font.GothamBold
	valLbl.Text = getText()
	valLbl.TextColor3 = GOLD
	valLbl.TextSize = 9
	valLbl.Parent = cell

	local mBtn = Instance.new("TextButton")
	mBtn.Size = UDim2.fromOffset(15, 16)
	mBtn.Position = UDim2.fromOffset(2, 17)
	mBtn.BackgroundColor3 = Color3.fromRGB(34, 32, 36)
	mBtn.Font = Enum.Font.GothamBold
	mBtn.Text = "-"
	mBtn.TextColor3 = Color3.new(1, 1, 1)
	mBtn.TextSize = 10
	mBtn.Parent = cell
	Instance.new("UICorner", mBtn).CornerRadius = UDim.new(0, 4)

	local pBtn = Instance.new("TextButton")
	pBtn.Size = UDim2.fromOffset(15, 16)
	pBtn.Position = UDim2.new(1, -17, 0, 17)
	pBtn.BackgroundColor3 = Color3.fromRGB(34, 32, 36)
	pBtn.Font = Enum.Font.GothamBold
	pBtn.Text = "+"
	pBtn.TextColor3 = Color3.new(1, 1, 1)
	pBtn.TextSize = 10
	pBtn.Parent = cell
	Instance.new("UICorner", pBtn).CornerRadius = UDim.new(0, 4)

	mBtn.MouseButton1Click:Connect(function()
		onMinus()
		valLbl.Text = getText()
	end)
	pBtn.MouseButton1Click:Connect(function()
		onPlus()
		valLbl.Text = getText()
	end)

	return function()
		valLbl.Text = getText()
	end
end

local refreshAreaStep = createMiniStepper(
	"AREA",
	function() return string.format("%.1fx", State.AreaScale) end,
	function() State.AreaScale = math.max(0, math.round((State.AreaScale - 0.2) * 10) / 10) end,
	function() State.AreaScale = math.min(2.5, math.round((State.AreaScale + 0.2) * 10) / 10) end
)

local refreshArcStep = createMiniStepper(
	"ARC",
	function() return string.format("%d°", State.HalfArc * 2) end,
	function() State.HalfArc = math.max(15, State.HalfArc - 15) end,
	function() State.HalfArc = math.min(180, State.HalfArc + 15) end
)

local refreshCritStep = createMiniStepper(
	"CRIT %",
	function() return string.format("%d%%", State.CritChance) end,
	function() State.CritChance = math.max(0, State.CritChance - 10) end,
	function() State.CritChance = math.min(100, State.CritChance + 10) end
)

local refreshEmoStep = createMiniStepper(
	"EMO HP%",
	function() return string.format("%d%%", State.EmoTriggerHP) end,
	function() State.EmoTriggerHP = math.max(10, State.EmoTriggerHP - 10) end,
	function() State.EmoTriggerHP = math.min(100, State.EmoTriggerHP + 10) end
)

local smoothTween = TweenInfo.new(0.3, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

local function selectPreset(idx, applyPresetStats)
	State.SelectedIndex = idx
	local preset = Presets[idx]

	if applyPresetStats then
		State.AreaScale = preset.area
		State.HalfArc = preset.arc
		State.CritChance = preset.critChance
		State.EmoTriggerHP = preset.emoHp
		refreshAreaStep()
		refreshArcStep()
		refreshCritStep()
		refreshEmoStep()
	end

	topPillLbl.Text = preset.title
	miniToggle.Text = "BH • " .. preset.title
	descTitle.Text = preset.title
	descSub.Text = preset.desc

	for i, item in ipairs(cardButtons) do
		local rel = (i - idx)
		if rel < -1 then rel += #Presets end
		if rel > 1 then rel -= #Presets end

		local targetPos, targetSize, targetRot, baseZ, shadeAlpha
		if rel == 0 then
			targetPos = UDim2.fromScale(0.5, 0.5)
			targetSize = UDim2.fromOffset(118, 136)
			targetRot = 0
			baseZ = 12
			shadeAlpha = 1
		elseif rel == -1 then
			targetPos = UDim2.new(0.5, -84, 0.5, 5)
			targetSize = UDim2.fromOffset(102, 120)
			targetRot = -11
			baseZ = 2
			shadeAlpha = 0.45
		else
			targetPos = UDim2.new(0.5, 84, 0.5, 5)
			targetSize = UDim2.fromOffset(102, 120)
			targetRot = 11
			baseZ = 2
			shadeAlpha = 0.45
		end

		item.btn.ZIndex = baseZ
		item.img.ZIndex = baseZ + 1
		item.overlay.ZIndex = baseZ + 2
		item.tag.ZIndex = baseZ + 3
		item.stats.ZIndex = baseZ + 3
		item.name.ZIndex = baseZ + 3
		item.shade.ZIndex = baseZ + 4

		TweenService:Create(item.btn, smoothTween, {
			Position = targetPos,
			Size = targetSize,
			Rotation = targetRot
		}):Play()

		TweenService:Create(item.shade, smoothTween, {
			BackgroundTransparency = shadeAlpha
		}):Play()
	end
end

for i, item in ipairs(cardButtons) do
	makeDraggable(item.btn, main, {
		onRelease = function(wasMoved)
			if not wasMoved then
				selectPreset(i, true)
			end
		end
	})
end

selectPreset(2, true)

restoreBtn.MouseButton1Click:Connect(function()
	restoreBatWelds()
	restoreAllHeads()
	selectPreset(2, true)
	descSub.Text = "รีเซ็ตค่าเริ่มต้น MEDIUM เรียบร้อยแล้ว"
end)

launchBtn.MouseButton1Click:Connect(function()
	State.Active = true
	main.Visible = false
	miniToggle.Visible = true
end)

-- ==========================================
-- ระบบ Combat: ซิงก์มือถือ + คอม (SaimaiMoveVel + SaimaiFaceOrient + Bat Sensor Parts)
-- ==========================================
local function isTargetProtected(model)
	if model:GetAttribute("SaimaiSpawnProtected") == true then return true end
	if model:GetAttribute("SaimaiInvisible") == true then return true end
	if model:GetAttribute("SaimaiGod") == true then return true end
	if model:GetAttribute("Saimai5v5Safe") == true then return true end
	if model:FindFirstChild("SaimaiSpawnProtectHL") ~= nil then return true end
	return false
end

local function hasWallBetween(originPos, targetPos, myChar)
	local diff = Vector3.new(targetPos.X - originPos.X, 0, targetPos.Z - originPos.Z)
	if diff.Magnitude < 0.2 then return false end
	rayParams.FilterDescendantsInstances = { myChar }
	local hit = workspace:Raycast(originPos, diff.Unit * math.min(diff.Magnitude, 3.2), rayParams)
	if hit and hit.Instance and hit.Instance.CanCollide then
		local model = hit.Instance:FindFirstAncestorOfClass("Model")
		if not (model and model:FindFirstChildOfClass("Humanoid")) then
			return true
		end
	end
	return false
end

local function updateBatHeadCrit(dt)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local bat = char and char:FindFirstChild("SaimaiBat")
	local hasBat = (bat ~= nil and checkHasBat())
	local isFist = (tostring(player:GetAttribute("SaimaiWeapon") or State.CurrentWeapon) == "fist")

	if not (State.Active and root and hum and (hasBat or isFist) and State.AreaScale > 0) then
		currentBestHead = nil
		currentIsSwinging = false
		restoreBatWelds()
		restoreAllHeads()
		return
	end

	local now = os.clock()
	local isLowInput = UserInputService:IsKeyDown(Enum.KeyCode.C)
		or UserInputService:IsKeyDown(Enum.KeyCode.LeftControl)
		or mobileStealthHeld
		or (hum.WalkSpeed > 0 and hum.WalkSpeed <= 6.0)

	if isLowInput then
		lowSwingUntil = math.max(lowSwingUntil, now + 0.35)
	end
	if now <= lowSwingUntil then
		currentBestHead = nil
		currentIsSwinging = false
		restoreBatWelds()
		restoreAllHeads()
		return
	end

	local cam = workspace.CurrentCamera
	local camPitchY = cam and cam.CFrame.LookVector.Y or 0
	if camPitchY <= -0.60 then
		currentBestHead = nil
		currentIsSwinging = false
		restoreBatWelds()
		restoreAllHeads()
		return
	end

	local stepDt = math.clamp(dt or 0.016, 0.005, 0.05)
	local isSwinging = (now <= batSwingUntil)
	local pullReach = math.clamp(3.6 + (State.AreaScale * 1.65), 3.6, 7.7)
	local critHitReach = math.clamp(3.6 + (State.AreaScale * 1.1), 3.6, 5.75)
	local headAxis = math.clamp(1.6 + (State.AreaScale * 1.15), 1.6, 4.4)
	local desiredHeadSize = Vector3.new(headAxis, headAxis, headAxis)

	local myLook = root.CFrame.LookVector * Vector3.new(1, 0, 1)
	myLook = (myLook.Magnitude > 0.01) and myLook.Unit or NORTH_VEC
	local activeArc = isSwinging and math.max(State.HalfArc, 165) or State.HalfArc

	local bestHead = nil
	local bestDist = math.huge
	local bestScore = math.huge

	local function processModel(model)
		if not model or model == char then return end
		if isTargetProtected(model) then return end
		local head = model:FindFirstChild("Head")
		local targetHum = model:FindFirstChildOfClass("Humanoid")
		if not (head and head:IsA("BasePart") and targetHum and targetHum.Health > 0) then return end

		if not originalHeads[head] then
			originalHeads[head] = {
				Size = head.Size,
				Transparency = head.Transparency,
				Massless = head.Massless,
				CanCollide = head.CanCollide
			}
		end

		local headWall = model:FindFirstChild("SaimaiHeadWall")
		if headWall and headWall:IsA("BasePart") then
			if not originalHeadWalls[headWall] then
				originalHeadWalls[headWall] = {
					CanCollide = headWall.CanCollide,
					CanTouch = headWall.CanTouch
				}
			end
			headWall.CanCollide = false
			headWall.CanTouch = false
		end

		local toTarget = (head.Position - root.Position) * Vector3.new(1, 0, 1)
		local dist = toTarget.Magnitude
		local heightDiff = math.abs(head.Position.Y - (root.Position.Y + 1.5))
		local inCritRange = false

		if dist <= pullReach and dist > 0.1 and heightDiff <= 4.0 then
			local dirUnit = toTarget.Unit
			local dot = math.clamp(myLook:Dot(dirUnit), -1, 1)
			local angleDeg = math.deg(math.acos(dot))
			if angleDeg <= activeArc then
				if dist <= critHitReach then
					inCritRange = true
				end
				local score = dist * (1.22 - dot * 0.38)
				if score < bestScore then
					bestScore = score
					bestHead = head
					bestDist = dist
				end
			end
		end

		if inCritRange then
			head.Size = desiredHeadSize
			head.Transparency = 0.82
			head.Massless = true
			head.CanCollide = false
		else
			local orig = originalHeads[head]
			head.Size = orig.Size
			head.Transparency = orig.Transparency
			head.Massless = orig.Massless
			head.CanCollide = orig.CanCollide
		end
	end

	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= player and p.Character then processModel(p.Character) end
	end
	for _, folderName in ipairs({ "SaimaiBots", "SaimaiDummies" }) do
		local folder = workspace:FindFirstChild(folderName)
		if folder then
			for _, bot in ipairs(folder:GetChildren()) do processModel(bot) end
		end
	end

	currentBestHead = bestHead
	currentIsSwinging = isSwinging

	if isSwinging and bestHead then
		local flatTarget = Vector3.new(bestHead.Position.X, root.Position.Y, bestHead.Position.Z)
		local flatDiff = flatTarget - root.Position
		if flatDiff.Magnitude > 0.12 then
			local targetLookCF = CFrame.lookAt(root.Position, flatTarget)
			local turnRate = 18 + (State.AreaScale * 13)
			local turnAlpha = 1 - math.exp(-turnRate * stepDt)
			root.CFrame = root.CFrame:Lerp(targetLookCF, turnAlpha)

			local faceOrient = root:FindFirstChild("SaimaiFaceOrient")
			if faceOrient and faceOrient:IsA("AlignOrientation") then
				faceOrient.CFrame = CFrame.lookAt(Vector3.zero, flatDiff.Unit)
				faceOrient.MaxAngularVelocity = 34
				faceOrient.Responsiveness = 45
				faceOrient.Enabled = true
			end
		end

		local moveVel = root:FindFirstChild("SaimaiMoveVel")
		if bestDist > 3.05 and bestDist <= pullReach and flatDiff.Magnitude > 0.1 then
			local pullDir = flatDiff.Unit
			if not hasWallBetween(root.Position, bestHead.Position, char) then
				local pullSpeed = math.clamp(22 + (State.AreaScale * 6), 22, 38)
				local desiredHoriz = pullDir * pullSpeed
				local pullAlpha = 1 - math.exp(-26 * stepDt)
				local curVel = root.AssemblyLinearVelocity
				local blendedHoriz = Vector3.new(curVel.X, 0, curVel.Z):Lerp(desiredHoriz, pullAlpha)
				root.AssemblyLinearVelocity = Vector3.new(blendedHoriz.X, curVel.Y, blendedHoriz.Z)

				if moveVel and moveVel:IsA("LinearVelocity") then
					moveVel.PlaneVelocity = Vector2.new(desiredHoriz.X, desiredHoriz.Z)
					moveVel.Enabled = true
				end
			end
		elseif bestDist < 2.50 and flatDiff.Magnitude > 0.05 then
			local pushBackDir = -flatDiff.Unit
			local curVel = root.AssemblyLinearVelocity
			root.AssemblyLinearVelocity = Vector3.new(pushBackDir.X * 6, curVel.Y, pushBackDir.Z * 6)
			if moveVel and moveVel:IsA("LinearVelocity") then
				moveVel.PlaneVelocity = Vector2.new(pushBackDir.X * 6, pushBackDir.Z * 6)
			end
		end

		if hasBat and bat then
			pinBatToHead(bat, bestHead)
		end
	else
		restoreBatWelds()
	end
end

-- ==========================================
-- ระบบอีโมปากฉลามอัตโนมัติ (ปุ่ม EMO [R] ล็อกตำแหน่งค้างไว้ตลอด)
-- ==========================================
local function findEmoTarget()
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root then return nil end

	local bestTarget = nil
	local bestScore = math.huge
	local cam = workspace.CurrentCamera
	local lookDir = (cam and cam.CFrame.LookVector or root.CFrame.LookVector) * Vector3.new(1, 0, 1)
	lookDir = (lookDir.Magnitude > 0.01) and lookDir.Unit or NORTH_VEC

	local function check(model)
		if not model or model == char then return end
		if isTargetProtected(model) then return end
		local hum = model:FindFirstChildOfClass("Humanoid")
		local tRoot = model:FindFirstChild("HumanoidRootPart")
		if hum and tRoot and hum.Health > 0 then
			local hpPct = (hum.Health / math.max(hum.MaxHealth, 1)) * 100
			if hpPct <= State.EmoTriggerHP then
				local diff = (tRoot.Position - root.Position) * Vector3.new(1, 0, 1)
				local dist = diff.Magnitude
				if dist <= 22.0 and dist > 0.1 then
					local dot = lookDir:Dot(diff.Unit)
					if dot >= -0.25 then
						local score = dist * (1.3 - dot * 0.4)
						if score < bestScore then
							bestScore = score
							bestTarget = model
						end
					end
				end
			end
		end
	end

	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= player and p.Character then check(p.Character) end
	end
	for _, folderName in ipairs({ "SaimaiBots", "SaimaiDummies" }) do
		local folder = workspace:FindFirstChild(folderName)
		if folder then
			for _, bot in ipairs(folder:GetChildren()) do check(bot) end
		end
	end

	return bestTarget
end

local function setEmoHoldState(holding)
	isHoldingEmo = holding
	if holding then
		lastEmoPulse = 0
		lastEmoSlash = 0
		emoHoldBtn.BackgroundColor3 = Color3.fromRGB(65, 24, 30)
		triggerNativeEmoMacro(true)
	else
		emoHoldBtn.BackgroundColor3 = Color3.fromRGB(24, 16, 20)
		triggerNativeEmoMacro(false)
		if activeEmoTarget and CombatRemote then
			activeEmoTarget = nil
			CombatRemote:FireServer("autoEmoHold", { active = false, target = nil })
		end
	end
end

local activeEmoTouchInput = nil

emoHoldBtn.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
		activeEmoTouchInput = input
		setEmoHoldState(true)
	end
end)

emoHoldBtn.InputEnded:Connect(function(input)
	if activeEmoTouchInput and input == activeEmoTouchInput then
		activeEmoTouchInput = nil
		if isHoldingEmo then
			setEmoHoldState(false)
		end
	end
end)

track(UserInputService.InputEnded:Connect(function(input)
	if State.Unloaded then return end
	if activeEmoTouchInput and input == activeEmoTouchInput then
		activeEmoTouchInput = nil
		if isHoldingEmo then
			setEmoHoldState(false)
		end
	end
	if input.KeyCode == Enum.KeyCode.R and isHoldingEmo then
		setEmoHoldState(false)
	end
end))

track(UserInputService.InputBegan:Connect(function(input, gp)
	if State.Unloaded or gp or UserInputService:GetFocusedTextBox() then return end

	if input.KeyCode == State.MenuKey or input.KeyCode == State.BackupKey then
		main.Visible = not main.Visible
		miniToggle.Visible = not main.Visible
	elseif input.KeyCode == Enum.KeyCode.R and State.Active and checkHasKnife() then
		setEmoHoldState(true)
	end
end))

-- รันหลัง SaimaiCamera (Camera.Value + 2) เพื่อไม่ให้เกมเขียนทับการหันตัวและแรงดึง
RunService:BindToRenderStep(RENDER_BIND_NAME, Enum.RenderPriority.Camera.Value + 2, function(dt)
	if State.Unloaded then return end

	if main.Visible then
		local t = os.clock()
		local stepDt = math.min(dt or 0.016, 0.05)
		for _, f in ipairs(snowflakes) do
			f.y += f.speedY * stepDt
			if f.y > 1.04 then
				f.y = -0.04
				f.baseX = rng:NextNumber(0.02, 0.98)
			end
			local x = f.baseX + math.sin(t * f.swayFreq + f.phase) * f.swayAmp
			f.obj.Position = UDim2.fromScale(x, f.y)
		end
	end

	updateBatHeadCrit(dt)
end)

-- ล็อกพาร์ทไม้ซ้ำก่อนขั้นตอนฟิสิกส์ (Stepped) ป้องกัน SaimaiMotorPlayer ดีดไม้กลับมือ
track(RunService.Stepped:Connect(function()
	if State.Unloaded or not State.Active then return end
	if currentIsSwinging and currentBestHead and checkHasBat() then
		local char = player.Character
		local bat = char and char:FindFirstChild("SaimaiBat")
		if bat then
			pinBatToHead(bat, currentBestHead)
		end
	end
end))

track(RunService.Heartbeat:Connect(function()
	if State.Unloaded then return end

	local hasKnife = checkHasKnife()
	emoHoldBtn.Visible = (State.Active and hasKnife)

	if not State.Active then return end

	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if hum then
		hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
		hum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
	end

	local now = os.clock()
	if isHoldingEmo and hasKnife and CombatRemote and root and now > emoExecUntil then
		local target = findEmoTarget()
		if target then
			local tRoot = target:FindFirstChild("HumanoidRootPart")
			local dist = math.huge
			local dirUnit = NORTH_VEC
			if tRoot then
				local flatLook = (tRoot.Position - root.Position) * Vector3.new(1, 0, 1)
				dist = flatLook.Magnitude
				if dist > 0.1 then
					dirUnit = flatLook.Unit
					root.CFrame = CFrame.lookAt(root.Position, root.Position + dirUnit)
					local faceOrient = root:FindFirstChild("SaimaiFaceOrient")
					if faceOrient and faceOrient:IsA("AlignOrientation") then
						faceOrient.CFrame = CFrame.lookAt(Vector3.zero, dirUnit)
						faceOrient.Enabled = true
					end
				end
			end

			if activeEmoTarget ~= target or (now - lastEmoPulse >= 0.1) then
				activeEmoTarget = target
				lastEmoPulse = now
				CombatRemote:FireServer("spinBoostEngage", { target = target })
				CombatRemote:FireServer("stance", { aiming = true, moving = false, stealth = false, locoMode = "idle" })
				CombatRemote:FireServer("autoEmoHold", { active = true, target = target })
			end

			if dist <= 6.8 and (now - lastEmoSlash >= 0.42) then
				lastEmoSlash = now
				CombatRemote:FireServer("attack", {
					camLook = dirUnit,
					moveDir = dirUnit,
					moveState = "walking",
					boostSpin = true
				})
			end
		end
	end
end))
