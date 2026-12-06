--[[
    FE Fling + Animation & Tool Strike Logger GUI Script
    (Unified Edition: Balanced Touch Fling + Grounded No-TP + Whitelist + Group Fling + Car Fling + Per-Anim Keybinds + Side Mouse Buttons + Real-Time/Speed + Auto-Save + Stealth)
]]

if not game:IsLoaded() then
	game.Loaded:Wait()
end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local CoreGui = game:GetService("CoreGui")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")

local LocalPlayer = Players.LocalPlayer
local Mouse = LocalPlayer:GetMouse()

local existingGui = CoreGui:FindFirstChild("FlingSystemGui")
if existingGui then
	existingGui:Destroy()
end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "FlingSystemGui"
ScreenGui.ResetOnSpawn = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

if syn and syn.protect_gui then
	syn.protect_gui(ScreenGui)
	ScreenGui.Parent = CoreGui
elseif gethui then
	ScreenGui.Parent = gethui()
else
	ScreenGui.Parent = CoreGui
end

-- حالة الميزة والهدف والموقع
local flingEnabled = false
local carFlingEnabled = false
local touchFlingEnabled = false
local noTeleportEnabled = true
local antiProtectionEnabled = true
local forwardBackEnabled = true
local antiRagdollEnabled = true
local antiFloorClipEnabled = true
local stealthModeEnabled = true

local flingPower = 2400
local strafeSpeed = 45
local strafeDistance = 3.0
local targetTimeout = 2.0

local targetMode = "All" -- "All" أو "Selected" أو "Group"
local selectedPlayer = nil
local groupTargets = {} -- [Player] = true لأكثر من لاعب محدد
local currentCycleTarget = nil
local cycleTargetStartTime = 0
local cycleTargetStartPos = nil
local cycleVisited = {}
local whitelistedPlayers = {}

-- حالة تتبع وتطيير السيارات بشكل مستقل + كاش خفيف لتفادي التعليق
local currentCarTarget = nil
local carTargetStartTime = 0
local carTargetStartPos = nil
local visitedCars = {}
local cachedCars = {}
local lastCarScanTime = 0
local carScanInterval = 1.5
local carImpulseCooldown = 0

local savedCollideStates = {}
local mousePickEnabled = false
local mouseGroupPickMode = false
local savedCFrame = nil
local anchorOriginCFrame = nil
local anchorFloorY = nil
local touchAnchorY = nil
local isApplyingTouchPulse = false
local touchPulseCooldown = 0

-- ================= حالة نظام الأنميشن وأنميشنات الأدوات / الضربات =================
local animScanEnabled = true
local animLoopEnabled = false
local animRealTimeMode = true -- وقت حقيقي بدون تكرار افتراضياً
local animPlaybackSpeed = 1.0 -- يتحكم بسرعة/مدة الأنميشن (0.2 إلى 3.0)
local lastPlayedAnimId = nil
local savedAnimations = {} -- { { id = "rbxassetid://...", name = "...", source = "Tool/Strike", isTool = true, bind = { type = "KeyCode"|"UserInputType", name = "..." } | nil } }
local detectedToolAnims = {} -- [id] = { id = "...", name = "...", source = "...", time = ... }
local detectedMapAnims = {} -- [id] = { id = "...", name = "...", source = "...", time = ... }
local perAnimBinds = {} -- [animId] = { type = "KeyCode"|"UserInputType", name = "..." }
local listeningForAnimId = nil -- يحدد الأنميشن الذي ننتظر له زر كيبورد أو ماوس جانبي
local activeCustomTrack = nil
local connectedHumanoids = {} -- [Humanoid] = true

local defaultKeys = {
	Player = Enum.KeyCode.F,
	Car = Enum.KeyCode.C,
	Touch = Enum.KeyCode.T,
	TpPlayer = Enum.KeyCode.G,
	MousePick = Enum.KeyCode.M,
	MouseGroup = Enum.KeyCode.B,
	Anim = Enum.KeyCode.N,
}

local toggleKey = defaultKeys.Player
local carToggleKey = defaultKeys.Car
local touchToggleKey = defaultKeys.Touch
local tpPlayerKey = defaultKeys.TpPlayer
local mousePickKey = defaultKeys.MousePick
local mouseGroupKey = defaultKeys.MouseGroup
local animToggleKey = defaultKeys.Anim
local listeningForKey = nil

local isMinimized = false
local isAnyDragging = false
local activeTab = "Fling" -- "Fling" | "Anim" | "Keybind"
local strafePhase = 0

local normalSize = UDim2.new(0, 286, 0, 554)
local minimizedSize = UDim2.new(0, 286, 0, 28)

-- ================= نظام حفظ واسترجاع الإعدادات والأنميشنات للأبد =================
local configFileName = "FlingSystemGui_Config.json"
local isLoadingConfig = false
local saveConfigToDisk
local resetAllSettingsToDefault
local refreshAnimLists
local animSpeedSetter = nil

local function normalizeAnimId(rawId)
	if type(rawId) ~= "string" then return nil end
	local trimmed = rawId:gsub("^%s*(.-)%s*$", "%1")
	if trimmed == "" then return nil end
	local digits = trimmed:match("^rbxassetid://(%d+)$") or trimmed:match("(%d+)")
	if digits and digits ~= "" then
		return "rbxassetid://" .. digits
	end
	if trimmed:find("^http") or trimmed:find("^rbxasset") then
		return trimmed
	end
	return nil
end

local function isBindableInput(input)
	if not input then return false end
	if input.UserInputType == Enum.UserInputType.Keyboard then
		return input.KeyCode ~= Enum.KeyCode.Unknown
	end
	return input.UserInputType == Enum.UserInputType.MouseButton3
		or input.UserInputType == Enum.UserInputType.MouseButton4
		or input.UserInputType == Enum.UserInputType.MouseButton5
end

local function serializeInputBind(input)
	if not isBindableInput(input) then return nil end
	if input.UserInputType == Enum.UserInputType.Keyboard then
		return {
			type = "KeyCode",
			name = input.KeyCode.Name,
		}
	end
	return {
		type = "UserInputType",
		name = input.UserInputType.Name,
	}
end

local function sanitizeBindTable(rawBind)
	if type(rawBind) ~= "table" then return nil end
	if rawBind.type == "KeyCode" and type(rawBind.name) == "string" and Enum.KeyCode[rawBind.name] then
		return { type = "KeyCode", name = rawBind.name }
	end
	if rawBind.type == "UserInputType" and type(rawBind.name) == "string" and Enum.UserInputType[rawBind.name] then
		return { type = "UserInputType", name = rawBind.name }
	end
	return nil
end

local function formatBindLabel(bindTable, emptyLabel)
	local clean = sanitizeBindTable(bindTable)
	if not clean then
		return emptyLabel or "Key"
	end
	if clean.name == "MouseButton4" then
		return "SideM4"
	elseif clean.name == "MouseButton5" then
		return "SideM5"
	elseif clean.name == "MouseButton3" then
		return "MidM3"
	end
	return clean.name
end

local function isInputMatchingBind(input, bindTable)
	local clean = sanitizeBindTable(bindTable)
	if not clean or not input then return false end
	if clean.type == "KeyCode" then
		return input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode.Name == clean.name
	elseif clean.type == "UserInputType" then
		return input.UserInputType.Name == clean.name
	end
	return false
end

local function setAnimationBind(animId, bindTable)
	local normId = normalizeAnimId(animId)
	if not normId then return end
	local cleanBind = sanitizeBindTable(bindTable)
	perAnimBinds[normId] = cleanBind

	for _, item in ipairs(savedAnimations) do
		if item.id == normId then
			item.bind = cleanBind
		end
	end
	autoSave()
	if refreshAnimLists then
		refreshAnimLists()
	end
end

local function isSavedAnim(animId)
	for _, item in ipairs(savedAnimations) do
		if item.id == animId then
			return true
		end
	end
	return false
end

local function keyCodeToName(kc)
	if typeof(kc) == "EnumItem" and kc.EnumType == Enum.KeyCode then
		return kc.Name
	end
	return nil
end

local function nameToKeyCode(name, fallback)
	if type(name) == "string" and Enum.KeyCode[name] then
		return Enum.KeyCode[name]
	end
	return fallback
end

local function buildConfigTable()
	local modeToSave = (targetMode == "Group") and "Group" or "All"
	local tabToSave = (activeTab == "Anim" or activeTab == "Keybind") and activeTab or "Fling"

	local animsCopy = {}
	for _, entry in ipairs(savedAnimations) do
		if type(entry) == "table" and type(entry.id) == "string" then
			local entryBind = sanitizeBindTable(entry.bind) or sanitizeBindTable(perAnimBinds[entry.id])
			table.insert(animsCopy, {
				id = entry.id,
				name = tostring(entry.name or entry.id),
				source = tostring(entry.source or "Saved"),
				isTool = entry.isTool == true,
				bind = entryBind,
			})
		end
	end

	local bindsCopy = {}
	for animId, b in pairs(perAnimBinds) do
		local cleanB = sanitizeBindTable(b)
		if cleanB then
			bindsCopy[animId] = cleanB
		end
	end

	return {
		noTeleportEnabled = noTeleportEnabled,
		antiProtectionEnabled = antiProtectionEnabled,
		forwardBackEnabled = forwardBackEnabled,
		antiRagdollEnabled = antiRagdollEnabled,
		antiFloorClipEnabled = antiFloorClipEnabled,
		stealthModeEnabled = stealthModeEnabled,
		flingPower = flingPower,
		strafeSpeed = strafeSpeed,
		strafeDistance = strafeDistance,
		targetTimeout = targetTimeout,
		targetMode = modeToSave,
		activeTab = tabToSave,
		isMinimized = isMinimized,
		animScanEnabled = animScanEnabled,
		animLoopEnabled = animLoopEnabled,
		animRealTimeMode = animRealTimeMode,
		animPlaybackSpeed = animPlaybackSpeed,
		lastPlayedAnimId = lastPlayedAnimId,
		savedAnimations = animsCopy,
		perAnimBinds = bindsCopy,
		keys = {
			Player = keyCodeToName(toggleKey) or defaultKeys.Player.Name,
			Car = keyCodeToName(carToggleKey) or defaultKeys.Car.Name,
			Touch = keyCodeToName(touchToggleKey) or defaultKeys.Touch.Name,
			TpPlayer = keyCodeToName(tpPlayerKey) or defaultKeys.TpPlayer.Name,
			MousePick = keyCodeToName(mousePickKey) or defaultKeys.MousePick.Name,
			MouseGroup = keyCodeToName(mouseGroupKey) or defaultKeys.MouseGroup.Name,
			Anim = keyCodeToName(animToggleKey) or defaultKeys.Anim.Name,
		},
	}
end

local function applyConfigTable(cfg)
	if type(cfg) ~= "table" then return end
	isLoadingConfig = true

	if type(cfg.noTeleportEnabled) == "boolean" then noTeleportEnabled = cfg.noTeleportEnabled end
	if type(cfg.antiProtectionEnabled) == "boolean" then antiProtectionEnabled = cfg.antiProtectionEnabled end
	if type(cfg.forwardBackEnabled) == "boolean" then forwardBackEnabled = cfg.forwardBackEnabled end
	if type(cfg.antiRagdollEnabled) == "boolean" then antiRagdollEnabled = cfg.antiRagdollEnabled end
	if type(cfg.antiFloorClipEnabled) == "boolean" then antiFloorClipEnabled = cfg.antiFloorClipEnabled end
	if type(cfg.stealthModeEnabled) == "boolean" then stealthModeEnabled = cfg.stealthModeEnabled end

	if type(cfg.flingPower) == "number" then flingPower = math.clamp(cfg.flingPower, 500, 8000) end
	if type(cfg.strafeSpeed) == "number" then strafeSpeed = math.clamp(cfg.strafeSpeed, 10, 120) end
	if type(cfg.strafeDistance) == "number" then strafeDistance = math.clamp(cfg.strafeDistance, 1, 10) end
	if type(cfg.targetTimeout) == "number" then targetTimeout = math.clamp(cfg.targetTimeout, 0.5, 6.0) end

	if type(cfg.animScanEnabled) == "boolean" then animScanEnabled = cfg.animScanEnabled end
	if type(cfg.animLoopEnabled) == "boolean" then animLoopEnabled = cfg.animLoopEnabled end
	if type(cfg.animRealTimeMode) == "boolean" then animRealTimeMode = cfg.animRealTimeMode end
	if type(cfg.animPlaybackSpeed) == "number" then animPlaybackSpeed = math.clamp(cfg.animPlaybackSpeed, 0.2, 3.0) end
	if type(cfg.lastPlayedAnimId) == "string" then
		lastPlayedAnimId = normalizeAnimId(cfg.lastPlayedAnimId)
	end

	table.clear(perAnimBinds)
	if type(cfg.perAnimBinds) == "table" then
		for rawId, rawB in pairs(cfg.perAnimBinds) do
			local normId = normalizeAnimId(rawId)
			local cleanB = sanitizeBindTable(rawB)
			if normId and cleanB then
				perAnimBinds[normId] = cleanB
			end
		end
	end

	if type(cfg.savedAnimations) == "table" then
		table.clear(savedAnimations)
		local seenIds = {}
		for _, item in ipairs(cfg.savedAnimations) do
			if type(item) == "table" then
				local normId = normalizeAnimId(item.id)
				if normId and not seenIds[normId] then
					seenIds[normId] = true
					local cleanBind = sanitizeBindTable(item.bind) or perAnimBinds[normId]
					if cleanBind then
						perAnimBinds[normId] = cleanBind
					end
					table.insert(savedAnimations, {
						id = normId,
						name = tostring(item.name or normId),
						source = tostring(item.source or "Saved"),
						isTool = item.isTool == true,
						bind = cleanBind,
					})
				end
			end
		end
	end

	if cfg.targetMode == "Group" then
		targetMode = "Group"
	else
		targetMode = "All"
	end

	if cfg.activeTab == "Fling" or cfg.activeTab == "Anim" or cfg.activeTab == "Keybind" then
		activeTab = cfg.activeTab
	end
	if type(cfg.isMinimized) == "boolean" then
		isMinimized = cfg.isMinimized
	end

	if type(cfg.keys) == "table" then
		toggleKey = nameToKeyCode(cfg.keys.Player, defaultKeys.Player)
		carToggleKey = nameToKeyCode(cfg.keys.Car, defaultKeys.Car)
		touchToggleKey = nameToKeyCode(cfg.keys.Touch, defaultKeys.Touch)
		tpPlayerKey = nameToKeyCode(cfg.keys.TpPlayer, defaultKeys.TpPlayer)
		mousePickKey = nameToKeyCode(cfg.keys.MousePick, defaultKeys.MousePick)
		mouseGroupKey = nameToKeyCode(cfg.keys.MouseGroup, defaultKeys.MouseGroup)
		animToggleKey = nameToKeyCode(cfg.keys.Anim, defaultKeys.Anim)
	end

	isLoadingConfig = false
end

saveConfigToDisk = function()
	if isLoadingConfig then return false end
	local ok, encoded = pcall(function()
		return HttpService:JSONEncode(buildConfigTable())
	end)
	if not ok or type(encoded) ~= "string" then
		return false
	end

	_G.FlingSystemGuiSavedConfig = encoded

	if type(writefile) == "function" then
		local wrote = pcall(writefile, configFileName, encoded)
		if wrote then
			return true
		end
	end
	return true
end

local function loadSavedConfig()
	local rawData = nil

	if type(isfile) == "function" and type(readfile) == "function" then
		local existsOk, exists = pcall(isfile, configFileName)
		if existsOk and exists then
			local readOk, content = pcall(readfile, configFileName)
			if readOk and type(content) == "string" and content ~= "" then
				rawData = content
			end
		end
	end

	if not rawData and type(_G.FlingSystemGuiSavedConfig) == "string" then
		rawData = _G.FlingSystemGuiSavedConfig
	end

	if not rawData then return false end

	local decOk, decoded = pcall(function()
		return HttpService:JSONDecode(rawData)
	end)
	if decOk and type(decoded) == "table" then
		applyConfigTable(decoded)
		return true
	end
	return false
end

local function autoSave()
	if not isLoadingConfig then
		saveConfigToDisk()
	end
end

loadSavedConfig()

-- ================= نظام رصد وتشغيل الأنميشنات وأنميشنات التولز والضربات =================
local function isCharacterHoldingOrUsingTool(char)
	if not char then return false, nil end
	local equippedTool = char:FindFirstChildOfClass("Tool")
	if equippedTool then
		return true, equippedTool.Name
	end
	return false, nil
end

local function registerDetectedAnimation(rawId, animName, sourceLabel, forceTool)
	if not animScanEnabled then return end
	local normId = normalizeAnimId(rawId)
	if not normId then return end

	local cleanName = (type(animName) == "string" and animName ~= "" and animName ~= "Animation")
		and animName
		or normId:match("(%d+)$") or "Animation"

	local srcStr = tostring(sourceLabel or "Map")
	local lowerSrc = srcStr:lower()
	local lowerName = cleanName:lower()

	local isToolRelated = forceTool
		or lowerSrc:find("tool")
		or lowerSrc:find("strike")
		or lowerSrc:find("hit")
		or lowerSrc:find("attack")
		or lowerSrc:find("slash")
		or lowerSrc:find("punch")
		or lowerName:find("tool")
		or lowerName:find("strike")
		or lowerName:find("hit")
		or lowerName:find("attack")
		or lowerName:find("slash")
		or lowerName:find("punch")
		or lowerName:find("swing")

	if isToolRelated then
		if not detectedToolAnims[normId] then
			detectedToolAnims[normId] = {
				id = normId,
				name = cleanName,
				source = srcStr,
				isTool = true,
				time = os.clock(),
			}
			if activeTab == "Anim" and refreshAnimLists then
				refreshAnimLists()
			end
		end
	else
		if not detectedMapAnims[normId] then
			detectedMapAnims[normId] = {
				id = normId,
				name = cleanName,
				source = srcStr,
				isTool = false,
				time = os.clock(),
			}
			if activeTab == "Anim" and refreshAnimLists then
				refreshAnimLists()
			end
		end
	end
end

local function saveAnimationToLibrary(rawId, customName, sourceLabel, isToolFlag)
	local normId = normalizeAnimId(rawId)
	if not normId then return false end

	local existingBind = perAnimBinds[normId]
	for _, item in ipairs(savedAnimations) do
		if item.id == normId then
			if customName and customName ~= "" then
				item.name = customName
			end
			if isToolFlag then
				item.isTool = true
			end
			if existingBind then
				item.bind = existingBind
			end
			autoSave()
			if refreshAnimLists then refreshAnimLists() end
			return true
		end
	end

	local finalName = (type(customName) == "string" and customName:gsub("%s+", "") ~= "")
		and customName
		or ("Anim_" .. tostring(normId:match("(%d+)$") or (#savedAnimations + 1)))

	table.insert(savedAnimations, 1, {
		id = normId,
		name = finalName,
		source = tostring(sourceLabel or "Manual"),
		isTool = isToolFlag == true,
		bind = existingBind,
	})

	autoSave()
	if refreshAnimLists then refreshAnimLists() end
	return true
end

local function removeSavedAnimation(animId)
	for i = #savedAnimations, 1, -1 do
		if savedAnimations[i].id == animId then
			table.remove(savedAnimations, i)
		end
	end
	autoSave()
	if refreshAnimLists then refreshAnimLists() end
end

local function stopCustomAnimation()
	if activeCustomTrack then
		pcall(function()
			activeCustomTrack:Stop(0.1)
			activeCustomTrack:Destroy()
		end)
		activeCustomTrack = nil
	end
end

local function getEffectiveAnimSpeed()
	if animRealTimeMode then
		return 1.0
	end
	return animPlaybackSpeed
end

local function getEffectiveAnimLoop()
	if animRealTimeMode then
		return false
	end
	return animLoopEnabled
end

local function playAnimationById(rawId)
	local normId = normalizeAnimId(rawId)
	if not normId then return false end

	local char = LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum then return false end

	stopCustomAnimation()

	local animator = hum:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = hum
	end

	local animInst = Instance.new("Animation")
	animInst.AnimationId = normId

	local ok, track = pcall(function()
		return animator:LoadAnimation(animInst)
	end)
	animInst:Destroy()

	if ok and track then
		local shouldLoop = getEffectiveAnimLoop()
		local speedToUse = getEffectiveAnimSpeed()
		track.Looped = shouldLoop
		track.Priority = Enum.AnimationPriority.Action
		pcall(function()
			track:Play(0.1, 1, speedToUse)
		end)
		activeCustomTrack = track
		lastPlayedAnimId = normId
		autoSave()
		return true
	end
	return false
end

local function toggleSpecificAnimation(animId)
	local normId = normalizeAnimId(animId)
	if not normId then return false end
	if activeCustomTrack and activeCustomTrack.IsPlaying and lastPlayedAnimId == normId then
		stopCustomAnimation()
		return false
	end
	return playAnimationById(normId)
end

local function toggleQuickAnimation()
	if activeCustomTrack and activeCustomTrack.IsPlaying then
		stopCustomAnimation()
		return false
	end

	local candidateId = normalizeAnimId(lastPlayedAnimId)
	if not candidateId and #savedAnimations > 0 then
		candidateId = savedAnimations[1].id
	end
	if candidateId then
		return playAnimationById(candidateId)
	end
	return false
end

local function hookHumanoidAnimations(hum)
	if not hum or not hum:IsA("Humanoid") or connectedHumanoids[hum] then return end
	connectedHumanoids[hum] = true

	local char = hum.Parent
	local ownerPlr = char and Players:GetPlayerFromCharacter(char)
	local ownerTag = ownerPlr and (ownerPlr.DisplayName) or (char and char.Name or "NPC")

	local function inspectTrack(track)
		if not animScanEnabled or not track then return end
		local animObj = track.Animation
		local rawId = animObj and animObj.AnimationId or ""
		if rawId == "" then return end

		local hasTool, toolName = isCharacterHoldingOrUsingTool(char)
		local isStrikePriority = (track.Priority == Enum.AnimationPriority.Action
			or track.Priority == Enum.AnimationPriority.Action2
			or track.Priority == Enum.AnimationPriority.Action3
			or track.Priority == Enum.AnimationPriority.Action4)

		if hasTool then
			registerDetectedAnimation(
				rawId,
				(animObj and animObj.Name ~= "Animation" and animObj.Name) or (toolName .. " Strike"),
				"أداة (" .. tostring(toolName) .. ") - " .. ownerTag,
				true
			)
		elseif isStrikePriority and ownerPlr ~= LocalPlayer then
			registerDetectedAnimation(
				rawId,
				(animObj and animObj.Name ~= "Animation" and animObj.Name) or ("ضربة/أكشن - " .. ownerTag),
				"ضربة/أكشن (" .. ownerTag .. ")",
				true
			)
		else
			registerDetectedAnimation(
				rawId,
				animObj and animObj.Name,
				"لاعب/ماب (" .. ownerTag .. ")",
				false
			)
		end
	end

	local animator = hum:FindFirstChildOfClass("Animator")
	if animator then
		animator.AnimationPlayed:Connect(inspectTrack)
		for _, t in ipairs(animator:GetPlayingAnimationTracks()) do
			inspectTrack(t)
		end
	end

	hum.AnimationPlayed:Connect(inspectTrack)
	for _, t in ipairs(hum:GetPlayingAnimationTracks()) do
		inspectTrack(t)
	end

	hum.ChildAdded:Connect(function(child)
		if child:IsA("Animator") then
			child.AnimationPlayed:Connect(inspectTrack)
		end
	end)
end

local function scanExistingAnimations()
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Character then
			local hum = plr.Character:FindFirstChildOfClass("Humanoid")
			if hum then
				hookHumanoidAnimations(hum)
			end
			for _, desc in ipairs(plr.Character:GetDescendants()) do
				if desc:IsA("Animation") and desc.AnimationId ~= "" then
					local parentTool = desc:FindFirstAncestorOfClass("Tool")
					if parentTool then
						registerDetectedAnimation(desc.AnimationId, desc.Name, "أداة: " .. parentTool.Name, true)
					end
				end
			end
		end
	end

	for _, desc in ipairs(workspace:GetDescendants()) do
		if desc:IsA("Humanoid") then
			hookHumanoidAnimations(desc)
		elseif desc:IsA("Animation") and desc.AnimationId ~= "" then
			local parentTool = desc:FindFirstAncestorOfClass("Tool")
			if parentTool then
				registerDetectedAnimation(desc.AnimationId, desc.Name, "أداة ماب: " .. parentTool.Name, true)
			else
				registerDetectedAnimation(desc.AnimationId, desc.Name, "ماب: " .. desc.Parent.Name, false)
			end
		end
	end
end

-- ================= دوال المساعدة والفيزياء =================
local function attachDrag(handle, frameToMove)
	local dragging = false
	local dragStart = Vector2.zero
	local startPos = frameToMove.Position

	handle.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			isAnyDragging = true
			dragStart = Vector2.new(input.Position.X, input.Position.Y)
			startPos = frameToMove.Position
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			if dragging then
				dragging = false
				isAnyDragging = false
			end
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local currentPos = Vector2.new(input.Position.X, input.Position.Y)
			local delta = currentPos - dragStart
			frameToMove.Position = UDim2.new(
				startPos.X.Scale,
				startPos.X.Offset + delta.X,
				startPos.Y.Scale,
				startPos.Y.Offset + delta.Y
			)
		end
	end)
end

local function clearVelocities(root)
	if not root then return end
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
end

local function enforceStealthCollision(char)
	if not stealthModeEnabled or not char then return end
	for _, obj in ipairs(char:GetDescendants()) do
		if obj:IsA("NoCollisionConstraint") then
			obj:Destroy()
		elseif obj:IsA("BasePart") and obj.Name ~= "HumanoidRootPart" then
			if obj.Name == "Torso" or obj.Name == "UpperTorso" or obj.Name == "LowerTorso" or obj.Name == "Head" then
				obj.CanCollide = true
			end
		end
	end
end

local function setFlingCollisions(char, active)
	if not char then return end
	if active then
		table.clear(savedCollideStates)
		for _, part in ipairs(char:GetDescendants()) do
			if part:IsA("BasePart") then
				savedCollideStates[part] = part.CanCollide
				if stealthModeEnabled then
					part.CanCollide = true
				else
					part.CanCollide = (part.Name == "HumanoidRootPart")
				end
			end
		end
		enforceStealthCollision(char)
	else
		for part, oldState in pairs(savedCollideStates) do
			if part and part.Parent then
				part.CanCollide = oldState
			end
		end
		table.clear(savedCollideStates)
	end
end

local function restoreHumanoidStates(char)
	if not char then return end
	local humanoid = char:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.PlatformStand = false
		humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, true)
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, true)
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Seated, true)
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Freefall, true)
	end
end

local function getFloorHeightBelow(originPos, ignoreChar)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local filterList = {}
	if ignoreChar then
		table.insert(filterList, ignoreChar)
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Character then
			table.insert(filterList, plr.Character)
		end
	end
	params.FilterDescendantsInstances = filterList

	local result = workspace:Raycast(originPos + Vector3.new(0, 4, 0), Vector3.new(0, -120, 0), params)
	if result then
		return result.Position.Y
	end
	return anchorFloorY
end

local function preventFloorClip(char, root)
	if not antiFloorClipEnabled or not char or not root then return end
	local floorY = getFloorHeightBelow(root.Position, char)
	local minSafeY = floorY and (floorY + 2.5) or (workspace.FallenPartsDestroyHeight + 25)
	if root.Position.Y < minSafeY then
		local vel = root.AssemblyLinearVelocity
		root.AssemblyLinearVelocity = Vector3.new(vel.X, math.max(vel.Y, 0), vel.Z)
		root.CFrame = CFrame.new(root.Position.X, minSafeY + 0.5, root.Position.Z) * root.CFrame.Rotation
	end
end

local function returnToSavedPos()
	local char = LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local dest = anchorOriginCFrame or savedCFrame
	if root and dest then
		clearVelocities(root)
		root.CFrame = dest
		clearVelocities(root)
	end
end

-- ================= دوال السيارات المستقلة والخفيفة (بدون تعليق) =================
local function isPartInPlayerCharacter(part)
	if not part then return false end
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Character and part:IsDescendantOf(plr.Character) then
			return true
		end
	end
	return false
end

local function isVehicleKeyword(name)
	local n = name:lower()
	return n:find("car") or n:find("vehicle") or n:find("truck") or n:find("van")
		or n:find("bus") or n:find("suv") or n:find("sedan") or n:find("jeep")
		or n:find("moto") or n:find("bike") or n:find("chassis") or n:find("wheel")
		or n:find("سيار") or n:find("مركب") or n:find("عرب") or n:find("موتور")
end

local function getVehicleAnchorPart(instanceObj)
	if not instanceObj then return nil end
	if instanceObj:IsA("BasePart") then
		if instanceObj.Anchored or isPartInPlayerCharacter(instanceObj) then
			return nil
		end
		return instanceObj
	end
	if instanceObj:IsA("Model") then
		if instanceObj.PrimaryPart
			and not instanceObj.PrimaryPart.Anchored
			and not isPartInPlayerCharacter(instanceObj.PrimaryPart) then
			return instanceObj.PrimaryPart
		end
		local largest = nil
		local maxVol = 0
		for _, child in ipairs(instanceObj:GetChildren()) do
			if child:IsA("BasePart") and not child.Anchored and not isPartInPlayerCharacter(child) then
				local vol = child.Size.X * child.Size.Y * child.Size.Z
				if vol > maxVol then
					maxVol = vol
					largest = child
				end
			end
		end
		if largest then
			return largest
		end
		for _, d in ipairs(instanceObj:GetDescendants()) do
			if d:IsA("BasePart") and not d.Anchored and not isPartInPlayerCharacter(d) then
				local vol = d.Size.X * d.Size.Y * d.Size.Z
				if vol > maxVol then
					maxVol = vol
					largest = d
				end
			end
		end
		return largest
	end
	return nil
end

local function inspectObjectForCar(obj, addCar)
	if not obj or isPartInPlayerCharacter(obj) then return end
	if obj:IsA("VehicleSeat") then
		local model = obj:FindFirstAncestorOfClass("Model")
		local anchor = model and getVehicleAnchorPart(model) or getVehicleAnchorPart(obj)
		addCar(anchor)
	elseif (obj:IsA("Model") or obj:IsA("BasePart")) and isVehicleKeyword(obj.Name) then
		local anchor = getVehicleAnchorPart(obj)
		addCar(anchor)
	end
end

local function scanCarsOnce()
	local cars = {}
	local seen = {}

	local function addCar(part)
		if part and part:IsA("BasePart") and part.Parent and not part.Anchored and not seen[part] and not isPartInPlayerCharacter(part) then
			seen[part] = true
			table.insert(cars, part)
		end
	end

	for _, child in ipairs(workspace:GetChildren()) do
		inspectObjectForCar(child, addCar)
		if child:IsA("Folder") or child:IsA("Model") then
			for _, sub in ipairs(child:GetChildren()) do
				inspectObjectForCar(sub, addCar)
			end
		end
	end

	for _, folderName in ipairs({ "Vehicles", "Cars", "SpawnedCars", "VehicleSpawner" }) do
		local folder = workspace:FindFirstChild(folderName)
		if folder then
			for _, d in ipairs(folder:GetDescendants()) do
				inspectObjectForCar(d, addCar)
			end
		end
	end

	cachedCars = cars
	lastCarScanTime = os.clock()
	return cachedCars
end

local function getCandidateCars(forceScan)
	local now = os.clock()
	if forceScan or #cachedCars == 0 or (now - lastCarScanTime) >= carScanInterval then
		return scanCarsOnce()
	end

	local valid = {}
	for _, part in ipairs(cachedCars) do
		if part and part.Parent and not part.Anchored and not isPartInPlayerCharacter(part) then
			table.insert(valid, part)
		end
	end
	cachedCars = valid
	if #cachedCars == 0 and (now - lastCarScanTime) >= 0.5 then
		return scanCarsOnce()
	end
	return cachedCars
end

local function getNearestCarPart(fromPos)
	local cars = getCandidateCars(false)
	local bestPart = nil
	local bestDist = math.huge

	for _, part in ipairs(cars) do
		local dist = (part.Position - fromPos).Magnitude
		if dist < bestDist then
			bestDist = dist
			bestPart = part
		end
	end

	return bestPart
end

local function hasCarActuallyFlung(cPart)
	if not cPart or not cPart.Parent or cPart.Anchored then
		return true
	end

	local fallLimit = workspace.FallenPartsDestroyHeight + 25
	if cPart.Position.Y < fallLimit then
		return true
	end

	local elapsed = os.clock() - carTargetStartTime
	local effectiveTimeout = math.min(targetTimeout, 1.35)
	if elapsed >= effectiveTimeout then
		return true
	end

	if elapsed < 0.12 or not carTargetStartPos then
		return false
	end

	local movedDistance = (cPart.Position - carTargetStartPos).Magnitude
	local linearSpeed = cPart.AssemblyLinearVelocity.Magnitude
	local angularSpeed = cPart.AssemblyAngularVelocity.Magnitude

	if movedDistance >= 10 then
		return true
	end
	if movedDistance >= 3.5 and (linearSpeed >= 45 or angularSpeed >= 35) then
		return true
	end

	return false
end

local function lockNextCarTarget(excludePart)
	local candidates = getCandidateCars(false)
	if #candidates == 0 then
		currentCarTarget = nil
		carTargetStartPos = nil
		carTargetStartTime = 0
		return nil
	end

	local unvisited = {}
	for _, part in ipairs(candidates) do
		if part ~= excludePart and not visitedCars[part] then
			table.insert(unvisited, part)
		end
	end

	if #unvisited == 0 then
		table.clear(visitedCars)
		for _, part in ipairs(candidates) do
			if part ~= excludePart then
				table.insert(unvisited, part)
			end
		end
	end

	local chosen = unvisited[1] or candidates[1]
	visitedCars[chosen] = true
	currentCarTarget = chosen
	carTargetStartTime = os.clock()
	carTargetStartPos = chosen.Position
	return chosen
end

local function getCarFlingTarget()
	local now = os.clock()
	local cur = currentCarTarget

	local valid = cur and cur.Parent and not cur.Anchored and not isPartInPlayerCharacter(cur)
	if not valid then
		cur = lockNextCarTarget(cur)
		return cur
	end

	if not carTargetStartPos then
		carTargetStartPos = cur.Position
		carTargetStartTime = now
	end

	if hasCarActuallyFlung(cur) then
		cur = lockNextCarTarget(cur)
	end

	return currentCarTarget
end

-- ================= نظام مضاد للحماية والقيود والسقوط =================
local function isWhitelisted(plr)
	return plr ~= nil and whitelistedPlayers[plr] == true
end

local function isInGroup(plr)
	return plr ~= nil and groupTargets[plr] == true
end

local function getGroupCount()
	local n = 0
	for plr, active in pairs(groupTargets) do
		if active and plr and plr.Parent == Players then
			n = n + 1
		end
	end
	return n
end

local function isTargetProtected(plr, char)
	if isWhitelisted(plr) then
		return true
	end
	if not antiProtectionEnabled or not char then
		return false
	end
	if char:FindFirstChildOfClass("ForceField") then
		return true
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum and (hum.Sit or hum:GetState() == Enum.HumanoidStateType.Seated) then
		return true
	end
	return false
end

local function cleanBlockingConstraints(char)
	if not antiProtectionEnabled or not char then return end
	for _, obj in ipairs(char:GetDescendants()) do
		if obj:IsA("BodyVelocity")
			or obj:IsA("BodyAngularVelocity")
			or obj:IsA("BodyGyro")
			or obj:IsA("BodyPosition")
			or obj:IsA("LinearVelocity")
			or obj:IsA("AngularVelocity")
			or obj:IsA("AlignPosition")
			or obj:IsA("AlignOrientation") then
			local n = obj.Name:lower()
			if n:find("fling") or n:find("stun") or n:find("freeze") or n:find("anti") then
				obj:Destroy()
			end
		end
	end
end

local function enforceAntiProtection(char, root)
	if not antiProtectionEnabled or not char then return end

	cleanBlockingConstraints(char)
	enforceStealthCollision(char)

	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum then
		if hum.Sit then
			hum.Sit = false
		end
		if hum.PlatformStand then
			hum.PlatformStand = false
		end
		hum:SetStateEnabled(Enum.HumanoidStateType.Seated, false)
	end

	if root then
		local safeFloor = workspace.FallenPartsDestroyHeight + 25
		if root.Position.Y < safeFloor then
			local fallback = anchorOriginCFrame or savedCFrame
			clearVelocities(root)
			if fallback then
				root.CFrame = CFrame.new(fallback.Position.X, math.max(fallback.Position.Y, safeFloor + 10), fallback.Position.Z)
			else
				root.CFrame = CFrame.new(root.Position.X, safeFloor + 35, root.Position.Z)
			end
			clearVelocities(root)
		end
	end
end

-- ================= نظام مانع الراقدول أو الطيح =================
local function cleanRagdollConstraints(char)
	if not char then return end
	for _, obj in ipairs(char:GetDescendants()) do
		if obj:IsA("BallSocketConstraint") then
			if obj.Name:lower():find("ragdoll") or (obj.Attachment0 and obj.Attachment0.Name:lower():find("ragdoll")) then
				obj:Destroy()
			end
		end
	end
end

local function updateHumanoidBalance(char)
	if not antiRagdollEnabled or not char then return end
	cleanRagdollConstraints(char)
	local humanoid = char:FindFirstChildOfClass("Humanoid")
	if humanoid then
		if humanoid.PlatformStand then
			humanoid.PlatformStand = false
		end
		humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
		if flingEnabled or carFlingEnabled or touchFlingEnabled then
			humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
			humanoid:SetStateEnabled(Enum.HumanoidStateType.Freefall, false)
		else
			humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
			humanoid:SetStateEnabled(Enum.HumanoidStateType.Freefall, true)
		end

		local state = humanoid:GetState()
		if state == Enum.HumanoidStateType.Ragdoll or state == Enum.HumanoidStateType.FallingDown or state == Enum.HumanoidStateType.Freefall then
			humanoid:ChangeState(Enum.HumanoidStateType.Running)
		end
	end
end

-- ================= التحقق السريع والمهلة الزمنية من طيران الهدف (الكل أو المجموعة) =================
local function getValidCyclePlayers(onlyGroup)
	local list = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer and not isWhitelisted(plr) and (not onlyGroup or isInGroup(plr)) and plr.Character then
			local hrp = plr.Character:FindFirstChild("HumanoidRootPart")
			local hum = plr.Character:FindFirstChildOfClass("Humanoid")
			if hrp and (not hum or hum.Health > 0) and not isTargetProtected(plr, plr.Character) then
				table.insert(list, plr)
			end
		end
	end
	return list
end

local function hasTargetActuallyFlung(tRoot, hum, plr)
	if not tRoot or not tRoot.Parent then
		return true
	end
	if hum and hum.Health <= 0 then
		return true
	end
	if plr and plr.Character and isTargetProtected(plr, plr.Character) then
		return true
	end

	local fallLimit = workspace.FallenPartsDestroyHeight + 25
	if tRoot.Position.Y < fallLimit then
		return true
	end

	local elapsed = os.clock() - cycleTargetStartTime
	if elapsed >= targetTimeout then
		return true
	end

	if elapsed < 0.08 or not cycleTargetStartPos then
		return false
	end

	local movedDistance = (tRoot.Position - cycleTargetStartPos).Magnitude
	local linearSpeed = tRoot.AssemblyLinearVelocity.Magnitude
	local angularSpeed = tRoot.AssemblyAngularVelocity.Magnitude

	if movedDistance >= 14 then
		return true
	end
	if movedDistance >= 5 and (linearSpeed >= 65 or angularSpeed >= 50) then
		return true
	end

	return false
end

local function lockNextCycleTarget(excludePlayer, onlyGroup)
	local candidates = getValidCyclePlayers(onlyGroup)
	if #candidates == 0 then
		currentCycleTarget = nil
		cycleTargetStartPos = nil
		cycleTargetStartTime = 0
		return nil
	end

	local unvisited = {}
	for _, plr in ipairs(candidates) do
		if plr ~= excludePlayer and not cycleVisited[plr] then
			table.insert(unvisited, plr)
		end
	end

	if #unvisited == 0 then
		table.clear(cycleVisited)
		for _, plr in ipairs(candidates) do
			if plr ~= excludePlayer then
				table.insert(unvisited, plr)
			end
		end
	end

	local chosen = unvisited[1] or candidates[1]
	cycleVisited[chosen] = true
	currentCycleTarget = chosen
	cycleTargetStartTime = os.clock()
	local tRoot = chosen.Character and chosen.Character:FindFirstChild("HumanoidRootPart")
	cycleTargetStartPos = tRoot and tRoot.Position or nil
	return chosen
end

local function getCycleModeTarget(onlyGroup)
	local now = os.clock()
	local cur = currentCycleTarget

	local isValid = false
	local tRoot = nil
	local hum = nil

	if cur and cur.Parent == Players and not isWhitelisted(cur) and (not onlyGroup or isInGroup(cur)) and cur.Character then
		tRoot = cur.Character:FindFirstChild("HumanoidRootPart")
		hum = cur.Character:FindFirstChildOfClass("Humanoid")
		if tRoot and (not hum or hum.Health > 0) and not isTargetProtected(cur, cur.Character) then
			isValid = true
		end
	end

	if not isValid then
		cur = lockNextCycleTarget(cur, onlyGroup)
		tRoot = cur and cur.Character and cur.Character:FindFirstChild("HumanoidRootPart")
		return tRoot
	end

	if not cycleTargetStartPos then
		cycleTargetStartPos = tRoot.Position
		cycleTargetStartTime = now
	end

	if hasTargetActuallyFlung(tRoot, hum, cur) then
		cur = lockNextCycleTarget(cur, onlyGroup)
		tRoot = cur and cur.Character and cur.Character:FindFirstChild("HumanoidRootPart")
	end

	return tRoot
end

-- ================= الواجهة الرئيسية (Main Frame) =================
local MainFrame = Instance.new("Frame")
MainFrame.Name = "MainFrame"
MainFrame.Size = isMinimized and minimizedSize or normalSize
MainFrame.Position = UDim2.new(0.5, -143, 0.5, -277)
MainFrame.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
MainFrame.BorderSizePixel = 0
MainFrame.Active = true
MainFrame.ClipsDescendants = true
MainFrame.Parent = ScreenGui

local UICorner = Instance.new("UICorner")
UICorner.CornerRadius = UDim.new(0, 6)
UICorner.Parent = MainFrame

local TabBar = Instance.new("Frame")
TabBar.Size = UDim2.new(1, 0, 0, 28)
TabBar.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
TabBar.BorderSizePixel = 0
TabBar.Active = true
TabBar.Parent = MainFrame

local TabCorner = Instance.new("UICorner")
TabCorner.CornerRadius = UDim.new(0, 6)
TabCorner.Parent = TabBar

attachDrag(TabBar, MainFrame)

local FlingTabBtn = Instance.new("TextButton")
FlingTabBtn.Size = UDim2.new(0.28, 0, 1, 0)
FlingTabBtn.BackgroundTransparency = 1
FlingTabBtn.Text = "Fling"
FlingTabBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
FlingTabBtn.TextSize = 11
FlingTabBtn.Font = Enum.Font.SourceSansBold
FlingTabBtn.Parent = TabBar

local AnimTabBtn = Instance.new("TextButton")
AnimTabBtn.Size = UDim2.new(0.32, 0, 1, 0)
AnimTabBtn.Position = UDim2.new(0.28, 0, 0, 0)
AnimTabBtn.BackgroundTransparency = 1
AnimTabBtn.Text = "Anim / Tool"
AnimTabBtn.TextColor3 = Color3.fromRGB(150, 150, 150)
AnimTabBtn.TextSize = 11
AnimTabBtn.Font = Enum.Font.SourceSans
AnimTabBtn.Parent = TabBar

local KeybindTabBtn = Instance.new("TextButton")
KeybindTabBtn.Size = UDim2.new(0.28, 0, 1, 0)
KeybindTabBtn.Position = UDim2.new(0.60, 0, 0, 0)
KeybindTabBtn.BackgroundTransparency = 1
KeybindTabBtn.Text = "Keybind"
KeybindTabBtn.TextColor3 = Color3.fromRGB(150, 150, 150)
KeybindTabBtn.TextSize = 11
KeybindTabBtn.Font = Enum.Font.SourceSans
KeybindTabBtn.Parent = TabBar

local MinimizeBtn = Instance.new("TextButton")
MinimizeBtn.Size = UDim2.new(0, 24, 0, 20)
MinimizeBtn.Position = UDim2.new(1, -28, 0.5, -10)
MinimizeBtn.BackgroundColor3 = Color3.fromRGB(45, 45, 45)
MinimizeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
MinimizeBtn.Text = "-"
MinimizeBtn.TextSize = 14
MinimizeBtn.Font = Enum.Font.SourceSansBold
MinimizeBtn.Parent = TabBar

local MinCorner = Instance.new("UICorner")
MinCorner.CornerRadius = UDim.new(0, 4)
MinCorner.Parent = MinimizeBtn

local FlingPage = Instance.new("Frame")
FlingPage.Size = UDim2.new(1, 0, 1, -32)
FlingPage.Position = UDim2.new(0, 0, 0, 30)
FlingPage.BackgroundTransparency = 1
FlingPage.Visible = true
FlingPage.Parent = MainFrame

local AnimPage = Instance.new("Frame")
AnimPage.Size = UDim2.new(1, 0, 1, -32)
AnimPage.Position = UDim2.new(0, 0, 0, 30)
AnimPage.BackgroundTransparency = 1
AnimPage.Visible = false
AnimPage.Parent = MainFrame

local KeybindPage = Instance.new("Frame")
KeybindPage.Size = UDim2.new(1, 0, 1, -32)
KeybindPage.Position = UDim2.new(0, 0, 0, 30)
KeybindPage.BackgroundTransparency = 1
KeybindPage.Visible = false
KeybindPage.Parent = MainFrame

local function syncTabs()
	if isMinimized then
		FlingPage.Visible = false
		AnimPage.Visible = false
		KeybindPage.Visible = false
		MinimizeBtn.Text = "+"
		return
	end
	MinimizeBtn.Text = "-"
	FlingPage.Visible = (activeTab == "Fling")
	AnimPage.Visible = (activeTab == "Anim")
	KeybindPage.Visible = (activeTab == "Keybind")

	FlingTabBtn.TextColor3 = (activeTab == "Fling") and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(150, 150, 150)
	FlingTabBtn.Font = (activeTab == "Fling") and Enum.Font.SourceSansBold or Enum.Font.SourceSans

	AnimTabBtn.TextColor3 = (activeTab == "Anim") and Color3.fromRGB(145, 235, 185) or Color3.fromRGB(150, 150, 150)
	AnimTabBtn.Font = (activeTab == "Anim") and Enum.Font.SourceSansBold or Enum.Font.SourceSans

	KeybindTabBtn.TextColor3 = (activeTab == "Keybind") and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(150, 150, 150)
	KeybindTabBtn.Font = (activeTab == "Keybind") and Enum.Font.SourceSansBold or Enum.Font.SourceSans

	if activeTab == "Anim" and refreshAnimLists then
		scanExistingAnimations()
		refreshAnimLists()
	end
end

MinimizeBtn.MouseButton1Click:Connect(function()
	isMinimized = not isMinimized
	if isMinimized then
		normalSize = MainFrame.Size
		MainFrame.Size = minimizedSize
	else
		MainFrame.Size = normalSize
	end
	syncTabs()
	autoSave()
end)

FlingTabBtn.MouseButton1Click:Connect(function()
	activeTab = "Fling"
	if isMinimized then
		isMinimized = false
		MainFrame.Size = normalSize
	end
	syncTabs()
	autoSave()
end)

AnimTabBtn.MouseButton1Click:Connect(function()
	activeTab = "Anim"
	if isMinimized then
		isMinimized = false
		MainFrame.Size = normalSize
	end
	syncTabs()
	autoSave()
end)

KeybindTabBtn.MouseButton1Click:Connect(function()
	activeTab = "Keybind"
	if isMinimized then
		isMinimized = false
		MainFrame.Size = normalSize
	end
	syncTabs()
	autoSave()
end)

-- ================= قسم اختيار اللاعب وتحديد الكل والمجموعة والمستبعدين =================
local TargetBox = Instance.new("TextBox")
TargetBox.Size = UDim2.new(1, -20, 0, 22)
TargetBox.Position = UDim2.new(0, 10, 0, 2)
TargetBox.BackgroundColor3 = Color3.fromRGB(35, 35, 35)
TargetBox.TextColor3 = Color3.fromRGB(255, 255, 255)
TargetBox.PlaceholderText = "الصق اسم اللاعب واضغط Enter..."
TargetBox.PlaceholderColor3 = Color3.fromRGB(130, 130, 130)
TargetBox.Text = ""
TargetBox.ClearTextOnFocus = false
TargetBox.TextSize = 11
TargetBox.Font = Enum.Font.SourceSans
TargetBox.Parent = FlingPage

local TargetBoxCorner = Instance.new("UICorner")
TargetBoxCorner.CornerRadius = UDim.new(0, 4)
TargetBoxCorner.Parent = TargetBox

local SelectAllBtn = Instance.new("TextButton")
SelectAllBtn.Size = UDim2.new(0.26, -5, 0, 20)
SelectAllBtn.Position = UDim2.new(0, 10, 0, 28)
SelectAllBtn.BackgroundColor3 = Color3.fromRGB(45, 95, 70)
SelectAllBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
SelectAllBtn.Text = "الكل: شغال"
SelectAllBtn.TextSize = 9
SelectAllBtn.Font = Enum.Font.SourceSansBold
SelectAllBtn.Parent = FlingPage

local SelectAllCorner = Instance.new("UICorner")
SelectAllCorner.CornerRadius = UDim.new(0, 4)
SelectAllCorner.Parent = SelectAllBtn

local GroupModeBtn = Instance.new("TextButton")
GroupModeBtn.Size = UDim2.new(0.25, -5, 0, 20)
GroupModeBtn.Position = UDim2.new(0.26, 2, 0, 28)
GroupModeBtn.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
GroupModeBtn.TextColor3 = Color3.fromRGB(220, 220, 220)
GroupModeBtn.Text = "مجموعة (0)"
GroupModeBtn.TextSize = 9
GroupModeBtn.Font = Enum.Font.SourceSansBold
GroupModeBtn.Parent = FlingPage

local GroupModeCorner = Instance.new("UICorner")
GroupModeCorner.CornerRadius = UDim.new(0, 4)
GroupModeCorner.Parent = GroupModeBtn

local MousePickBtn = Instance.new("TextButton")
MousePickBtn.Size = UDim2.new(0.24, -5, 0, 20)
MousePickBtn.Position = UDim2.new(0.51, 0, 0, 28)
MousePickBtn.BackgroundColor3 = Color3.fromRGB(35, 35, 35)
MousePickBtn.TextColor3 = Color3.fromRGB(220, 220, 220)
MousePickBtn.Text = "بالماوس"
MousePickBtn.TextSize = 9
MousePickBtn.Font = Enum.Font.SourceSansBold
MousePickBtn.Parent = FlingPage

local MousePickCorner = Instance.new("UICorner")
MousePickCorner.CornerRadius = UDim.new(0, 4)
MousePickCorner.Parent = MousePickBtn

local ListToggleBtn = Instance.new("TextButton")
ListToggleBtn.Size = UDim2.new(0.25, -6, 0, 20)
ListToggleBtn.Position = UDim2.new(0.75, -2, 0, 28)
ListToggleBtn.BackgroundColor3 = Color3.fromRGB(35, 35, 35)
ListToggleBtn.TextColor3 = Color3.fromRGB(220, 220, 220)
ListToggleBtn.Text = "اللاعبون"
ListToggleBtn.TextSize = 9
ListToggleBtn.Font = Enum.Font.SourceSansBold
ListToggleBtn.Parent = FlingPage

local ListToggleCorner = Instance.new("UICorner")
ListToggleCorner.CornerRadius = UDim.new(0, 4)
ListToggleCorner.Parent = ListToggleBtn

local SelectedInfoLabel = Instance.new("TextLabel")
SelectedInfoLabel.Size = UDim2.new(0.70, -10, 0, 16)
SelectedInfoLabel.Position = UDim2.new(0, 10, 0, 51)
SelectedInfoLabel.BackgroundTransparency = 1
SelectedInfoLabel.Text = "الهدف الحالي: تحديد الكل (تلقائي)"
SelectedInfoLabel.TextColor3 = Color3.fromRGB(120, 235, 150)
SelectedInfoLabel.TextSize = 10
SelectedInfoLabel.Font = Enum.Font.SourceSansBold
SelectedInfoLabel.TextXAlignment = Enum.TextXAlignment.Left
SelectedInfoLabel.TextTruncate = Enum.TextTruncate.AtEnd
SelectedInfoLabel.Parent = FlingPage

local WhitelistBtn = Instance.new("TextButton")
WhitelistBtn.Size = UDim2.new(0.30, -10, 0, 16)
WhitelistBtn.Position = UDim2.new(0.70, 0, 0, 51)
WhitelistBtn.BackgroundColor3 = Color3.fromRGB(55, 55, 75)
WhitelistBtn.TextColor3 = Color3.fromRGB(230, 230, 255)
WhitelistBtn.Text = "استثناء الهدف"
WhitelistBtn.TextSize = 9
WhitelistBtn.Font = Enum.Font.SourceSansBold
WhitelistBtn.Parent = FlingPage

local WhitelistBtnCorner = Instance.new("UICorner")
WhitelistBtnCorner.CornerRadius = UDim.new(0, 3)
WhitelistBtnCorner.Parent = WhitelistBtn

-- قائمة اللاعبين المنفصلة مع زر للمجموعة (G) وزر للاستثناء (W)
local FloatingListContainer = Instance.new("Frame")
FloatingListContainer.Size = UDim2.new(0, 250, 0, 134)
FloatingListContainer.Position = UDim2.new(0.5, 154, 0.5, -67)
FloatingListContainer.BackgroundColor3 = Color3.fromRGB(24, 24, 24)
FloatingListContainer.BorderSizePixel = 0
FloatingListContainer.Active = true
FloatingListContainer.Visible = false
FloatingListContainer.ZIndex = 20
FloatingListContainer.Parent = ScreenGui

local FloatCorner = Instance.new("UICorner")
FloatCorner.CornerRadius = UDim.new(0, 6)
FloatCorner.Parent = FloatingListContainer

local FloatHeader = Instance.new("TextLabel")
FloatHeader.Size = UDim2.new(1, -26, 0, 22)
FloatHeader.Position = UDim2.new(0, 6, 0, 0)
FloatHeader.BackgroundTransparency = 1
FloatHeader.TextColor3 = Color3.fromRGB(230, 230, 230)
FloatHeader.Text = "اللاعبون (G = مجموعة | W = مستثنى)"
FloatHeader.TextSize = 10
FloatHeader.Font = Enum.Font.SourceSansBold
FloatHeader.TextXAlignment = Enum.TextXAlignment.Left
FloatHeader.Active = true
FloatHeader.ZIndex = 21
FloatHeader.Parent = FloatingListContainer

local CloseListBtn = Instance.new("TextButton")
CloseListBtn.Size = UDim2.new(0, 18, 0, 18)
CloseListBtn.Position = UDim2.new(1, -22, 0, 2)
CloseListBtn.BackgroundColor3 = Color3.fromRGB(50, 50, 50)
CloseListBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
CloseListBtn.Text = "X"
CloseListBtn.TextSize = 10
CloseListBtn.Font = Enum.Font.SourceSansBold
CloseListBtn.ZIndex = 21
CloseListBtn.Parent = FloatingListContainer

local CloseListCorner = Instance.new("UICorner")
CloseListCorner.CornerRadius = UDim.new(0, 3)
CloseListCorner.Parent = CloseListBtn

attachDrag(FloatHeader, FloatingListContainer)

local PlayerListFrame = Instance.new("ScrollingFrame")
PlayerListFrame.Size = UDim2.new(1, -10, 1, -28)
PlayerListFrame.Position = UDim2.new(0, 5, 0, 24)
PlayerListFrame.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
PlayerListFrame.BorderSizePixel = 0
PlayerListFrame.ScrollBarThickness = 3
PlayerListFrame.ZIndex = 21
PlayerListFrame.Parent = FloatingListContainer

local ListLayout = Instance.new("UIListLayout")
ListLayout.Padding = UDim.new(0, 2)
ListLayout.Parent = PlayerListFrame

CloseListBtn.MouseButton1Click:Connect(function()
	FloatingListContainer.Visible = false
end)

local function cleanQuery(raw)
	local s = raw:gsub("@", "")
	s = s:gsub("^%s*(.-)%s*$", "%1")
	return s:lower()
end

local function findPlayerByQuery(rawQuery)
	local query = cleanQuery(rawQuery)
	if query == "" then return nil end

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer then
			if plr.Name:lower() == query or plr.DisplayName:lower() == query then
				return plr
			end
		end
	end

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer then
			if plr.Name:lower():sub(1, #query) == query or plr.DisplayName:lower():sub(1, #query) == query then
				return plr
			end
		end
	end

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer then
			if plr.Name:lower():find(query, 1, true) or plr.DisplayName:lower():find(query, 1, true) then
				return plr
			end
		end
	end

	return nil
end

local function updateTargetUI()
	local grpCount = getGroupCount()
	GroupModeBtn.Text = "مجموعة (" .. tostring(grpCount) .. ")"

	if targetMode == "All" then
		SelectAllBtn.Text = "الكل: شغال"
		SelectAllBtn.BackgroundColor3 = Color3.fromRGB(45, 95, 70)
		GroupModeBtn.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
		if currentCycleTarget and currentCycleTarget.Parent == Players then
			SelectedInfoLabel.Text = "الكل (يطير الآن): " .. currentCycleTarget.DisplayName .. " (@" .. currentCycleTarget.Name .. ")"
		else
			SelectedInfoLabel.Text = "الهدف الحالي: تحديد الكل (تلقائي)"
		end
		SelectedInfoLabel.TextColor3 = Color3.fromRGB(120, 235, 150)
	elseif targetMode == "Group" then
		SelectAllBtn.Text = "الكل: طافي"
		SelectAllBtn.BackgroundColor3 = Color3.fromRGB(40, 40, 45)
		GroupModeBtn.BackgroundColor3 = Color3.fromRGB(115, 70, 155)
		if grpCount == 0 then
			SelectedInfoLabel.Text = "المجموعة فارغة (حدد بالماوس أو G)"
			SelectedInfoLabel.TextColor3 = Color3.fromRGB(235, 175, 110)
		elseif currentCycleTarget and currentCycleTarget.Parent == Players then
			SelectedInfoLabel.Text = "مجموعة [" .. grpCount .. "] (يطير): " .. currentCycleTarget.DisplayName
			SelectedInfoLabel.TextColor3 = Color3.fromRGB(195, 150, 255)
		else
			SelectedInfoLabel.Text = "وضع المجموعة: " .. tostring(grpCount) .. " لاعبين"
			SelectedInfoLabel.TextColor3 = Color3.fromRGB(195, 150, 255)
		end
	else
		SelectAllBtn.Text = "الكل: طافي"
		SelectAllBtn.BackgroundColor3 = Color3.fromRGB(55, 85, 135)
		GroupModeBtn.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
		if selectedPlayer then
			local suffix = isWhitelisted(selectedPlayer) and " [مستثنى]" or ""
			SelectedInfoLabel.Text = "الهدف الحالي: " .. selectedPlayer.DisplayName .. " (@" .. selectedPlayer.Name .. ")" .. suffix
			SelectedInfoLabel.TextColor3 = isWhitelisted(selectedPlayer) and Color3.fromRGB(240, 190, 110) or Color3.fromRGB(160, 200, 255)
		else
			SelectedInfoLabel.Text = "الهدف الحالي: لم يُعثر على اللاعب"
			SelectedInfoLabel.TextColor3 = Color3.fromRGB(240, 130, 130)
		end
	end

	local activePlr = (targetMode == "Selected") and selectedPlayer or currentCycleTarget
	if activePlr and isWhitelisted(activePlr) then
		WhitelistBtn.Text = "إلغاء الاستثناء"
		WhitelistBtn.BackgroundColor3 = Color3.fromRGB(130, 90, 40)
	else
		WhitelistBtn.Text = "استثناء الهدف"
		WhitelistBtn.BackgroundColor3 = Color3.fromRGB(55, 55, 75)
	end
end

local function enableSelectAllMode()
	selectedPlayer = nil
	targetMode = "All"
	TargetBox.Text = ""
	table.clear(cycleVisited)
	lockNextCycleTarget(nil, false)
	updateTargetUI()
	autoSave()
end

local function enableGroupMode()
	selectedPlayer = nil
	targetMode = "Group"
	table.clear(cycleVisited)
	lockNextCycleTarget(nil, true)
	updateTargetUI()
	autoSave()
end

local function applyTextQuery()
	local trimmed = TargetBox.Text:gsub("^%s*(.-)%s*$", "%1")
	if trimmed == "" then
		if targetMode ~= "Group" then
			enableSelectAllMode()
		end
		return
	end

	local matched = findPlayerByQuery(trimmed)
	if matched then
		selectedPlayer = matched
		targetMode = "Selected"
	else
		selectedPlayer = nil
		targetMode = "Selected"
	end
	updateTargetUI()
end

local function refreshPlayerList()
	for _, child in ipairs(PlayerListFrame:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	local filter = cleanQuery(TargetBox.Text)
	local count = 0

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer then
			local matches = (filter == "")
				or plr.Name:lower():find(filter, 1, true)
				or plr.DisplayName:lower():find(filter, 1, true)

			if matches then
				count = count + 1
				local row = Instance.new("Frame")
				row.Size = UDim2.new(1, -6, 0, 20)
				row.BackgroundTransparency = 1
				row.ZIndex = 22
				row.Parent = PlayerListFrame

				local itemBtn = Instance.new("TextButton")
				itemBtn.Size = UDim2.new(1, -46, 1, 0)
				itemBtn.BackgroundColor3 = (selectedPlayer == plr) and Color3.fromRGB(65, 95, 145) or Color3.fromRGB(40, 40, 40)
				itemBtn.TextColor3 = isWhitelisted(plr) and Color3.fromRGB(245, 195, 115)
					or (isInGroup(plr) and Color3.fromRGB(205, 165, 255) or Color3.fromRGB(255, 255, 255))
				itemBtn.Text = plr.DisplayName .. " (@" .. plr.Name .. ")"
				itemBtn.TextSize = 10
				itemBtn.Font = Enum.Font.SourceSans
				itemBtn.TextTruncate = Enum.TextTruncate.AtEnd
				itemBtn.ZIndex = 23
				itemBtn.Parent = row

				local itemCorner = Instance.new("UICorner")
				itemCorner.CornerRadius = UDim.new(0, 3)
				itemCorner.Parent = itemBtn

				itemBtn.MouseButton1Click:Connect(function()
					selectedPlayer = plr
					targetMode = "Selected"
					TargetBox.Text = plr.Name
					updateTargetUI()
					refreshPlayerList()
				end)

				local grpBtn = Instance.new("TextButton")
				grpBtn.Size = UDim2.new(0, 20, 1, 0)
				grpBtn.Position = UDim2.new(1, -44, 0, 0)
				grpBtn.BackgroundColor3 = isInGroup(plr) and Color3.fromRGB(115, 70, 155) or Color3.fromRGB(50, 50, 50)
				grpBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
				grpBtn.Text = isInGroup(plr) and "G+" or "G"
				grpBtn.TextSize = 9
				grpBtn.Font = Enum.Font.SourceSansBold
				grpBtn.ZIndex = 23
				grpBtn.Parent = row

				local grpCorner = Instance.new("UICorner")
				grpCorner.CornerRadius = UDim.new(0, 3)
				grpCorner.Parent = grpBtn

				grpBtn.MouseButton1Click:Connect(function()
					groupTargets[plr] = not groupTargets[plr] or nil
					if groupTargets[plr] and whitelistedPlayers[plr] then
						whitelistedPlayers[plr] = nil
					end
					if targetMode == "Group" then
						table.clear(cycleVisited)
						lockNextCycleTarget(nil, true)
					end
					updateTargetUI()
					refreshPlayerList()
				end)

				local wlBtn = Instance.new("TextButton")
				wlBtn.Size = UDim2.new(0, 20, 1, 0)
				wlBtn.Position = UDim2.new(1, -20, 0, 0)
				wlBtn.BackgroundColor3 = isWhitelisted(plr) and Color3.fromRGB(130, 90, 40) or Color3.fromRGB(50, 50, 50)
				wlBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
				wlBtn.Text = isWhitelisted(plr) and "W+" or "W"
				wlBtn.TextSize = 9
				wlBtn.Font = Enum.Font.SourceSansBold
				wlBtn.ZIndex = 23
				wlBtn.Parent = row

				local wlCorner = Instance.new("UICorner")
				wlCorner.CornerRadius = UDim.new(0, 3)
				wlCorner.Parent = wlBtn

				wlBtn.MouseButton1Click:Connect(function()
					whitelistedPlayers[plr] = not whitelistedPlayers[plr] or nil
					if whitelistedPlayers[plr] and currentCycleTarget == plr then
						lockNextCycleTarget(plr, targetMode == "Group")
					end
					updateTargetUI()
					refreshPlayerList()
				end)
			end
		end
	end

	PlayerListFrame.CanvasSize = UDim2.new(0, 0, 0, count * 22)
end

GroupModeBtn.MouseButton1Click:Connect(function()
	if targetMode ~= "Group" then
		enableGroupMode()
	else
		enableSelectAllMode()
	end
	if FloatingListContainer.Visible then
		refreshPlayerList()
	end
end)

WhitelistBtn.MouseButton1Click:Connect(function()
	local targetPlr = (targetMode == "Selected") and selectedPlayer or currentCycleTarget
	if not targetPlr then return end
	whitelistedPlayers[targetPlr] = not whitelistedPlayers[targetPlr] or nil
	if whitelistedPlayers[targetPlr] and currentCycleTarget == targetPlr then
		lockNextCycleTarget(targetPlr, targetMode == "Group")
	end
	updateTargetUI()
	if FloatingListContainer.Visible then
		refreshPlayerList()
	end
end)

TargetBox.Focused:Connect(function()
	FloatingListContainer.Visible = true
	refreshPlayerList()
end)

TargetBox:GetPropertyChangedSignal("Text"):Connect(function()
	refreshPlayerList()
	if TargetBox.Text:gsub("%s+", "") == "" and targetMode == "Selected" then
		enableSelectAllMode()
	end
end)

TargetBox.FocusLost:Connect(function()
	applyTextQuery()
	refreshPlayerList()
end)

ListToggleBtn.MouseButton1Click:Connect(function()
	FloatingListContainer.Visible = not FloatingListContainer.Visible
	if FloatingListContainer.Visible then
		refreshPlayerList()
	end
end)

SelectAllBtn.MouseButton1Click:Connect(function()
	if targetMode ~= "All" then
		enableSelectAllMode()
	else
		local candidates = getValidCyclePlayers(false)
		if #candidates > 0 then
			selectedPlayer = candidates[1]
			targetMode = "Selected"
			TargetBox.Text = selectedPlayer.Name
			updateTargetUI()
		end
	end
	if FloatingListContainer.Visible then
		refreshPlayerList()
	end
end)

local function syncMousePickVisual()
	if mousePickEnabled then
		if mouseGroupPickMode then
			MousePickBtn.Text = "مجموعة ماوس"
			MousePickBtn.BackgroundColor3 = Color3.fromRGB(115, 70, 155)
		else
			MousePickBtn.Text = "بالماوس: شغال"
			MousePickBtn.BackgroundColor3 = Color3.fromRGB(50, 120, 80)
		end
	else
		MousePickBtn.Text = "بالماوس"
		MousePickBtn.BackgroundColor3 = Color3.fromRGB(35, 35, 35)
	end
end

local function setMousePickState(state, groupMode)
	mousePickEnabled = state
	mouseGroupPickMode = state and (groupMode == true) or false
	if mousePickEnabled and mouseGroupPickMode then
		selectedPlayer = nil
		targetMode = "Group"
		table.clear(cycleVisited)
		updateTargetUI()
		autoSave()
	end
	syncMousePickVisual()
end

local function toggleMouseGroupPick()
	if mousePickEnabled and mouseGroupPickMode then
		setMousePickState(false, false)
	else
		setMousePickState(true, true)
	end
end

MousePickBtn.MouseButton1Click:Connect(function()
	setMousePickState(not mousePickEnabled, false)
end)

Mouse.Button1Down:Connect(function()
	if not mousePickEnabled or isAnyDragging then return end
	local targetPart = Mouse.Target
	if not targetPart then return end

	local model = targetPart:FindFirstAncestorOfClass("Model")
	if model then
		local plr = Players:GetPlayerFromCharacter(model)
		if plr and plr ~= LocalPlayer then
			if mouseGroupPickMode then
				groupTargets[plr] = true
				if whitelistedPlayers[plr] then
					whitelistedPlayers[plr] = nil
				end
				selectedPlayer = nil
				targetMode = "Group"
				table.clear(cycleVisited)
				lockNextCycleTarget(nil, true)
				autoSave()
			else
				selectedPlayer = plr
				targetMode = "Selected"
				TargetBox.Text = plr.Name
				setMousePickState(false, false)
			end
			updateTargetUI()
			if FloatingListContainer.Visible then
				refreshPlayerList()
			end
		end
	end
end)

Players.PlayerAdded:Connect(function(plr)
	updateTargetUI()
	if FloatingListContainer.Visible then
		refreshPlayerList()
	end
	plr.CharacterAdded:Connect(function(c)
		task.wait(0.3)
		local hum = c:FindFirstChildOfClass("Humanoid")
		if hum then
			hookHumanoidAnimations(hum)
		end
	end)
end)

Players.PlayerRemoving:Connect(function(plr)
	cycleVisited[plr] = nil
	whitelistedPlayers[plr] = nil
	groupTargets[plr] = nil
	if currentCycleTarget == plr then
		currentCycleTarget = nil
		cycleTargetStartPos = nil
	end
	if selectedPlayer == plr then
		enableSelectAllMode()
	end
	updateTargetUI()
	if FloatingListContainer.Visible then
		refreshPlayerList()
	end
end)

-- ================= زر الانتقال لحال + زر الطيران لحال (للاعبين) =================
local TeleportBtn = Instance.new("TextButton")
TeleportBtn.Size = UDim2.new(0.5, -13, 0, 22)
TeleportBtn.Position = UDim2.new(0, 10, 0, 71)
TeleportBtn.BackgroundColor3 = Color3.fromRGB(55, 85, 135)
TeleportBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
TeleportBtn.Text = "انتقال للاعب"
TeleportBtn.TextSize = 10
TeleportBtn.Font = Enum.Font.SourceSansBold
TeleportBtn.Parent = FlingPage

local TpCorner = Instance.new("UICorner")
TpCorner.CornerRadius = UDim.new(0, 5)
TpCorner.Parent = TeleportBtn

local FlingActionBtn = Instance.new("TextButton")
FlingActionBtn.Size = UDim2.new(0.5, -13, 0, 22)
FlingActionBtn.Position = UDim2.new(0.5, 3, 0, 71)
FlingActionBtn.BackgroundColor3 = Color3.fromRGB(50, 50, 50)
FlingActionBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
FlingActionBtn.Text = "تطيير اللاعب: طافي"
FlingActionBtn.TextSize = 10
FlingActionBtn.Font = Enum.Font.SourceSansBold
FlingActionBtn.Parent = FlingPage

local FlingBtnCorner = Instance.new("UICorner")
FlingBtnCorner.CornerRadius = UDim.new(0, 5)
FlingBtnCorner.Parent = FlingActionBtn

-- ================= خيار انتقال للسيارات لحال + خيار تطيير السيارات لحال =================
local CarTpBtn = Instance.new("TextButton")
CarTpBtn.Size = UDim2.new(0.5, -13, 0, 22)
CarTpBtn.Position = UDim2.new(0, 10, 0, 96)
CarTpBtn.BackgroundColor3 = Color3.fromRGB(75, 65, 135)
CarTpBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
CarTpBtn.Text = "انتقال للسيارات"
CarTpBtn.TextSize = 10
CarTpBtn.Font = Enum.Font.SourceSansBold
CarTpBtn.Parent = FlingPage

local CarTpCorner = Instance.new("UICorner")
CarTpCorner.CornerRadius = UDim.new(0, 5)
CarTpCorner.Parent = CarTpBtn

local CarFlingBtn = Instance.new("TextButton")
CarFlingBtn.Size = UDim2.new(0.5, -13, 0, 22)
CarFlingBtn.Position = UDim2.new(0.5, 3, 0, 96)
CarFlingBtn.BackgroundColor3 = Color3.fromRGB(50, 50, 50)
CarFlingBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
CarFlingBtn.Text = "تطيير السيارات: طافي"
CarFlingBtn.TextSize = 10
CarFlingBtn.Font = Enum.Font.SourceSansBold
CarFlingBtn.Parent = FlingPage

local CarFlingCorner = Instance.new("UICorner")
CarFlingCorner.CornerRadius = UDim.new(0, 5)
CarFlingCorner.Parent = CarFlingBtn

local function getCurrentManualTargetRoot()
	if targetMode == "Selected" then
		if selectedPlayer and selectedPlayer.Character then
			return selectedPlayer.Character:FindFirstChild("HumanoidRootPart")
		end
		return nil
	elseif targetMode == "Group" then
		return getCycleModeTarget(true)
	else
		return getCycleModeTarget(false)
	end
end

local function teleportToPlayerTarget()
	local char = LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local tRoot = getCurrentManualTargetRoot()
	if root and tRoot then
		savedCFrame = savedCFrame or root.CFrame
		clearVelocities(root)
		root.CFrame = tRoot.CFrame * CFrame.new(0, 0, 3.2)
		clearVelocities(root)
		preventFloorClip(char, root)
	end
end

TeleportBtn.MouseButton1Click:Connect(teleportToPlayerTarget)

CarTpBtn.MouseButton1Click:Connect(function()
	local char = LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root then return end

	local cPart = (currentCarTarget and currentCarTarget.Parent and not currentCarTarget.Anchored and currentCarTarget)
		or getNearestCarPart(root.Position)

	if cPart then
		savedCFrame = savedCFrame or root.CFrame
		clearVelocities(root)
		local offsetDist = math.clamp(cPart.Size.Magnitude * 0.25, 4.0, 7.5)
		local destPos = cPart.Position + (cPart.CFrame.LookVector * -offsetDist) + Vector3.new(0, 2.5, 0)
		root.CFrame = CFrame.new(destPos, cPart.Position)
		clearVelocities(root)
	end
end)

local function syncCollisionAndAnchorState()
	local char = LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local anyActive = flingEnabled or carFlingEnabled or touchFlingEnabled

	if anyActive then
		if root and not anchorOriginCFrame then
			savedCFrame = savedCFrame or root.CFrame
			anchorOriginCFrame = root.CFrame
			anchorFloorY = getFloorHeightBelow(root.Position, char) or root.Position.Y
		end
		if root and touchFlingEnabled and not touchAnchorY then
			touchAnchorY = root.Position.Y
		end
		setFlingCollisions(char, true)
	else
		touchAnchorY = nil
		touchPulseCooldown = 0
		setFlingCollisions(char, false)
		restoreHumanoidStates(char)
		if root then
			clearVelocities(root)
			if noTeleportEnabled and (anchorOriginCFrame or savedCFrame) then
				returnToSavedPos()
			end
		end
		anchorOriginCFrame = nil
		anchorFloorY = nil
	end
end

local function setFlingState(state)
	flingEnabled = state
	if flingEnabled then
		FlingActionBtn.Text = "تطيير اللاعب: شغال"
		FlingActionBtn.BackgroundColor3 = Color3.fromRGB(45, 115, 75)
		if targetMode == "All" or targetMode == "Group" then
			table.clear(cycleVisited)
			lockNextCycleTarget(nil, targetMode == "Group")
			updateTargetUI()
		end
	else
		FlingActionBtn.Text = "تطيير اللاعب: طافي"
		FlingActionBtn.BackgroundColor3 = Color3.fromRGB(50, 50, 50)
	end
	syncCollisionAndAnchorState()
end

local function setCarFlingState(state)
	carFlingEnabled = state
	carImpulseCooldown = 0
	if carFlingEnabled then
		CarFlingBtn.Text = "تطيير السيارات: شغال"
		CarFlingBtn.BackgroundColor3 = Color3.fromRGB(120, 75, 145)
		table.clear(visitedCars)
		scanCarsOnce()
		lockNextCarTarget(nil)
	else
		CarFlingBtn.Text = "تطيير السيارات: طافي"
		CarFlingBtn.BackgroundColor3 = Color3.fromRGB(50, 50, 50)
		currentCarTarget = nil
		carTargetStartPos = nil
	end
	syncCollisionAndAnchorState()
end

-- ================= أزرار الميزات (قذف اللمس المتوازن + التخفي الفيزيائي) =================
local TouchFlingBtn = Instance.new("TextButton")
TouchFlingBtn.Size = UDim2.new(0.5, -13, 0, 20)
TouchFlingBtn.Position = UDim2.new(0, 10, 0, 123)
TouchFlingBtn.BackgroundColor3 = Color3.fromRGB(40, 40, 40)
TouchFlingBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
TouchFlingBtn.Text = "قذف اللمس: طافي"
TouchFlingBtn.TextSize = 10
TouchFlingBtn.Font = Enum.Font.SourceSansBold
TouchFlingBtn.Parent = FlingPage

local TouchFlingCorner = Instance.new("UICorner")
TouchFlingCorner.CornerRadius = UDim.new(0, 4)
TouchFlingCorner.Parent = TouchFlingBtn

local function setTouchFlingState(state)
	touchFlingEnabled = state
	local char = LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if touchFlingEnabled then
		TouchFlingBtn.Text = "قذف اللمس: شغال"
		TouchFlingBtn.BackgroundColor3 = Color3.fromRGB(150, 55, 55)
		touchPulseCooldown = 0
		if root then
			touchAnchorY = root.Position.Y
		end
	else
		TouchFlingBtn.Text = "قذف اللمس: طافي"
		TouchFlingBtn.BackgroundColor3 = Color3.fromRGB(40, 40, 40)
		touchAnchorY = nil
		touchPulseCooldown = 0
	end
	syncCollisionAndAnchorState()
end

FlingActionBtn.MouseButton1Click:Connect(function()
	setFlingState(not flingEnabled)
end)

CarFlingBtn.MouseButton1Click:Connect(function()
	setCarFlingState(not carFlingEnabled)
end)

TouchFlingBtn.MouseButton1Click:Connect(function()
	setTouchFlingState(not touchFlingEnabled)
end)

local NoTpBtn = Instance.new("TextButton")
NoTpBtn.Size = UDim2.new(0.5, -13, 0, 20)
NoTpBtn.Position = UDim2.new(0.5, 3, 0, 123)
NoTpBtn.BackgroundColor3 = Color3.fromRGB(45, 95, 70)
NoTpBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
NoTpBtn.Text = "بدون انتقال: شغال"
NoTpBtn.TextSize = 10
NoTpBtn.Font = Enum.Font.SourceSansBold
NoTpBtn.Parent = FlingPage

local NoTpCorner = Instance.new("UICorner")
NoTpCorner.CornerRadius = UDim.new(0, 4)
NoTpCorner.Parent = NoTpBtn

local AntiProtBtn = Instance.new("TextButton")
AntiProtBtn.Size = UDim2.new(0.5, -13, 0, 20)
AntiProtBtn.Position = UDim2.new(0, 10, 0, 147)
AntiProtBtn.BackgroundColor3 = Color3.fromRGB(115, 75, 35)
AntiProtBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
AntiProtBtn.Text = "مضاد الحماية: شغال"
AntiProtBtn.TextSize = 10
AntiProtBtn.Font = Enum.Font.SourceSansBold
AntiProtBtn.Parent = FlingPage

local AntiProtCorner = Instance.new("UICorner")
AntiProtCorner.CornerRadius = UDim.new(0, 4)
AntiProtCorner.Parent = AntiProtBtn

local StrafeToggleBtn = Instance.new("TextButton")
StrafeToggleBtn.Size = UDim2.new(0.5, -13, 0, 20)
StrafeToggleBtn.Position = UDim2.new(0.5, 3, 0, 147)
StrafeToggleBtn.BackgroundColor3 = Color3.fromRGB(45, 95, 70)
StrafeToggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
StrafeToggleBtn.Text = "حركة قدام وورا: شغال"
StrafeToggleBtn.TextSize = 10
StrafeToggleBtn.Font = Enum.Font.SourceSansBold
StrafeToggleBtn.Parent = FlingPage

local StrafeCorner = Instance.new("UICorner")
StrafeCorner.CornerRadius = UDim.new(0, 4)
StrafeCorner.Parent = StrafeToggleBtn

local AntiFloorBtn = Instance.new("TextButton")
AntiFloorBtn.Size = UDim2.new(0.5, -13, 0, 20)
AntiFloorBtn.Position = UDim2.new(0, 10, 0, 171)
AntiFloorBtn.BackgroundColor3 = Color3.fromRGB(45, 85, 110)
AntiFloorBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
AntiFloorBtn.Text = "مانع النزول: شغال"
AntiFloorBtn.TextSize = 10
AntiFloorBtn.Font = Enum.Font.SourceSansBold
AntiFloorBtn.Parent = FlingPage

local AntiFloorCorner = Instance.new("UICorner")
AntiFloorCorner.CornerRadius = UDim.new(0, 4)
AntiFloorCorner.Parent = AntiFloorBtn

local StealthBtn = Instance.new("TextButton")
StealthBtn.Size = UDim2.new(0.5, -13, 0, 20)
StealthBtn.Position = UDim2.new(0.5, 3, 0, 171)
StealthBtn.BackgroundColor3 = Color3.fromRGB(80, 60, 120)
StealthBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
StealthBtn.Text = "تخفي فيزيائي: شغال"
StealthBtn.TextSize = 10
StealthBtn.Font = Enum.Font.SourceSansBold
StealthBtn.Parent = FlingPage

local StealthCorner = Instance.new("UICorner")
StealthCorner.CornerRadius = UDim.new(0, 4)
StealthCorner.Parent = StealthBtn

local function syncFeatureButtons()
	if noTeleportEnabled then
		NoTpBtn.Text = "بدون انتقال: شغال"
		NoTpBtn.BackgroundColor3 = Color3.fromRGB(45, 95, 70)
	else
		NoTpBtn.Text = "بدون انتقال: طافي"
		NoTpBtn.BackgroundColor3 = Color3.fromRGB(40, 40, 40)
	end

	if antiProtectionEnabled then
		AntiProtBtn.Text = "مضاد الحماية: شغال"
		AntiProtBtn.BackgroundColor3 = Color3.fromRGB(115, 75, 35)
	else
		AntiProtBtn.Text = "مضاد الحماية: طافي"
		AntiProtBtn.BackgroundColor3 = Color3.fromRGB(40, 40, 40)
	end

	if forwardBackEnabled then
		StrafeToggleBtn.Text = "حركة قدام وورا: شغال"
		StrafeToggleBtn.BackgroundColor3 = Color3.fromRGB(45, 95, 70)
	else
		StrafeToggleBtn.Text = "حركة قدام وورا: طافي"
		StrafeToggleBtn.BackgroundColor3 = Color3.fromRGB(40, 40, 40)
	end

	if antiFloorClipEnabled then
		AntiFloorBtn.Text = "مانع النزول: شغال"
		AntiFloorBtn.BackgroundColor3 = Color3.fromRGB(45, 85, 110)
	else
		AntiFloorBtn.Text = "مانع النزول: طافي"
		AntiFloorBtn.BackgroundColor3 = Color3.fromRGB(40, 40, 40)
	end

	if stealthModeEnabled then
		StealthBtn.Text = "تخفي فيزيائي: شغال"
		StealthBtn.BackgroundColor3 = Color3.fromRGB(80, 60, 120)
	else
		StealthBtn.Text = "تخفي فيزيائي: طافي"
		StealthBtn.BackgroundColor3 = Color3.fromRGB(40, 40, 40)
	end
end

NoTpBtn.MouseButton1Click:Connect(function()
	noTeleportEnabled = not noTeleportEnabled
	syncFeatureButtons()
	if noTeleportEnabled then
		local char = LocalPlayer.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if root and (flingEnabled or carFlingEnabled or touchFlingEnabled) then
			anchorOriginCFrame = root.CFrame
			anchorFloorY = getFloorHeightBelow(root.Position, char) or root.Position.Y
		end
	end
	autoSave()
end)

AntiProtBtn.MouseButton1Click:Connect(function()
	antiProtectionEnabled = not antiProtectionEnabled
	syncFeatureButtons()
	autoSave()
end)

StrafeToggleBtn.MouseButton1Click:Connect(function()
	forwardBackEnabled = not forwardBackEnabled
	syncFeatureButtons()
	autoSave()
end)

AntiFloorBtn.MouseButton1Click:Connect(function()
	antiFloorClipEnabled = not antiFloorClipEnabled
	syncFeatureButtons()
	autoSave()
end)

StealthBtn.MouseButton1Click:Connect(function()
	stealthModeEnabled = not stealthModeEnabled
	syncFeatureButtons()
	if flingEnabled or carFlingEnabled or touchFlingEnabled then
		setFlingCollisions(LocalPlayer.Character, true)
	end
	autoSave()
end)

-- ================= شرائط التحكم الحية (Sliders) =================
local sliderSetters = {}

local function createSlider(parent, yPos, labelText, minVal, maxVal, defaultVal, decimals, onChanged)
	local holder = Instance.new("Frame")
	holder.Size = UDim2.new(1, -20, 0, 34)
	holder.Position = UDim2.new(0, 10, 0, yPos)
	holder.BackgroundColor3 = Color3.fromRGB(28, 28, 28)
	holder.BorderSizePixel = 0
	holder.Parent = parent

	local hCorner = Instance.new("UICorner")
	hCorner.CornerRadius = UDim.new(0, 4)
	hCorner.Parent = holder

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, -12, 0, 14)
	title.Position = UDim2.new(0, 6, 0, 2)
	title.BackgroundTransparency = 1
	title.TextColor3 = Color3.fromRGB(225, 225, 225)
	title.TextSize = 10
	title.Font = Enum.Font.SourceSansBold
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Parent = holder

	local track = Instance.new("TextButton")
	track.Size = UDim2.new(1, -12, 0, 10)
	track.Position = UDim2.new(0, 6, 0, 19)
	track.BackgroundColor3 = Color3.fromRGB(45, 45, 45)
	track.Text = ""
	track.AutoButtonColor = false
	track.Parent = holder

	local tCorner = Instance.new("UICorner")
	tCorner.CornerRadius = UDim.new(0, 4)
	tCorner.Parent = track

	local fill = Instance.new("Frame")
	fill.Size = UDim2.new(0, 0, 1, 0)
	fill.BackgroundColor3 = Color3.fromRGB(65, 130, 95)
	fill.BorderSizePixel = 0
	fill.Parent = track

	local fCorner = Instance.new("UICorner")
	fCorner.CornerRadius = UDim.new(0, 4)
	fCorner.Parent = fill

	local mult = 10 ^ decimals
	local function setValue(val, fireCallback, shouldSave)
		local clamped = math.clamp(val, minVal, maxVal)
		clamped = math.floor(clamped * mult + 0.5) / mult
		local ratio = (clamped - minVal) / (maxVal - minVal)
		fill.Size = UDim2.new(math.clamp(ratio, 0, 1), 0, 1, 0)
		title.Text = string.format("%s: %s", labelText, tostring(clamped))
		if fireCallback then
			onChanged(clamped)
		end
		if shouldSave then
			autoSave()
		end
	end

	local sliding = false
	local function updateFromInput(input, shouldSave)
		local absX = track.AbsolutePosition.X
		local absW = math.max(track.AbsoluteSize.X, 1)
		local rel = math.clamp((input.Position.X - absX) / absW, 0, 1)
		setValue(minVal + (maxVal - minVal) * rel, true, shouldSave)
	end

	track.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			sliding = true
			isAnyDragging = true
			updateFromInput(input, false)
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			if sliding then
				sliding = false
				isAnyDragging = false
				autoSave()
			end
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if sliding and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			updateFromInput(input, false)
		end
	end)

	setValue(defaultVal, false, false)
	return function(newVal)
		setValue(newVal, true, false)
	end
end

sliderSetters.flingPower = createSlider(FlingPage, 196, "قوة الطيران", 500, 8000, flingPower, 0, function(v)
	flingPower = v
end)

sliderSetters.strafeSpeed = createSlider(FlingPage, 234, "سرعة الحركة", 10, 120, strafeSpeed, 0, function(v)
	strafeSpeed = v
end)

sliderSetters.strafeDistance = createSlider(FlingPage, 272, "مسافة الحركة", 1, 10, strafeDistance, 1, function(v)
	strafeDistance = v
end)

sliderSetters.targetTimeout = createSlider(FlingPage, 310, "مهلة تخطي الهدف (ث)", 0.5, 6.0, targetTimeout, 1, function(v)
	targetTimeout = v
end)

local StatusHint = Instance.new("TextLabel")
StatusHint.Size = UDim2.new(1, -20, 0, 26)
StatusHint.Position = UDim2.new(0, 10, 0, 350)
StatusHint.BackgroundColor3 = Color3.fromRGB(25, 25, 25)
StatusHint.TextColor3 = Color3.fromRGB(165, 165, 165)
StatusHint.Text = "لاعبين: F • سيارات: C • لمس: T • انتقال: G • ماوس: M • مجموعة ماوس: B • أنميشن: N"
StatusHint.TextSize = 9
StatusHint.Font = Enum.Font.SourceSans
StatusHint.TextWrapped = true
StatusHint.Parent = FlingPage

local HintCorner = Instance.new("UICorner")
HintCorner.CornerRadius = UDim.new(0, 4)
HintCorner.Parent = StatusHint

-- ================= صفحة الأنميشن وأنميشنات التولز والضربات (Anim Page) =================
local AnimIdBox = Instance.new("TextBox")
AnimIdBox.Size = UDim2.new(1, -20, 0, 20)
AnimIdBox.Position = UDim2.new(0, 10, 0, 1)
AnimIdBox.BackgroundColor3 = Color3.fromRGB(35, 35, 35)
AnimIdBox.TextColor3 = Color3.fromRGB(255, 255, 255)
AnimIdBox.PlaceholderText = "ID أو رابط الأنميشن (مثال: 123456789)..."
AnimIdBox.PlaceholderColor3 = Color3.fromRGB(130, 130, 130)
AnimIdBox.Text = ""
AnimIdBox.ClearTextOnFocus = false
AnimIdBox.TextSize = 10
AnimIdBox.Font = Enum.Font.SourceSans
AnimIdBox.Parent = AnimPage

local AnimIdCorner = Instance.new("UICorner")
AnimIdCorner.CornerRadius = UDim.new(0, 4)
AnimIdCorner.Parent = AnimIdBox

local AnimNameBox = Instance.new("TextBox")
AnimNameBox.Size = UDim2.new(0.58, -12, 0, 19)
AnimNameBox.Position = UDim2.new(0, 10, 0, 23)
AnimNameBox.BackgroundColor3 = Color3.fromRGB(35, 35, 35)
AnimNameBox.TextColor3 = Color3.fromRGB(255, 255, 255)
AnimNameBox.PlaceholderText = "اسم الأنميشن (اختياري)..."
AnimNameBox.PlaceholderColor3 = Color3.fromRGB(130, 130, 130)
AnimNameBox.Text = ""
AnimNameBox.ClearTextOnFocus = false
AnimNameBox.TextSize = 10
AnimNameBox.Font = Enum.Font.SourceSans
AnimNameBox.Parent = AnimPage

local AnimNameCorner = Instance.new("UICorner")
AnimNameCorner.CornerRadius = UDim.new(0, 4)
AnimNameCorner.Parent = AnimNameBox

local PlayManualAnimBtn = Instance.new("TextButton")
PlayManualAnimBtn.Size = UDim2.new(0.21, -3, 0, 19)
PlayManualAnimBtn.Position = UDim2.new(0.58, 0, 0, 23)
PlayManualAnimBtn.BackgroundColor3 = Color3.fromRGB(45, 115, 75)
PlayManualAnimBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
PlayManualAnimBtn.Text = "تشغيل"
PlayManualAnimBtn.TextSize = 9
PlayManualAnimBtn.Font = Enum.Font.SourceSansBold
PlayManualAnimBtn.Parent = AnimPage

local PlayManCorner = Instance.new("UICorner")
PlayManCorner.CornerRadius = UDim.new(0, 4)
PlayManCorner.Parent = PlayManualAnimBtn

local SaveManualAnimBtn = Instance.new("TextButton")
SaveManualAnimBtn.Size = UDim2.new(0.21, -9, 0, 19)
SaveManualAnimBtn.Position = UDim2.new(0.79, -1, 0, 23)
SaveManualAnimBtn.BackgroundColor3 = Color3.fromRGB(55, 85, 135)
SaveManualAnimBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
SaveManualAnimBtn.Text = "حفظ للأبد"
SaveManualAnimBtn.TextSize = 9
SaveManualAnimBtn.Font = Enum.Font.SourceSansBold
SaveManualAnimBtn.Parent = AnimPage

local SaveManCorner = Instance.new("UICorner")
SaveManCorner.CornerRadius = UDim.new(0, 4)
SaveManCorner.Parent = SaveManualAnimBtn

-- صف أزرار التحكم (رصد شغال/طافي + وقت حقيقي + تكرار Loop + إيقاف)
local AnimScanToggleBtn = Instance.new("TextButton")
AnimScanToggleBtn.Size = UDim2.new(0.26, -6, 0, 18)
AnimScanToggleBtn.Position = UDim2.new(0, 10, 0, 44)
AnimScanToggleBtn.BackgroundColor3 = Color3.fromRGB(45, 95, 70)
AnimScanToggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
AnimScanToggleBtn.Text = "رصد: شغال"
AnimScanToggleBtn.TextSize = 8
AnimScanToggleBtn.Font = Enum.Font.SourceSansBold
AnimScanToggleBtn.Parent = AnimPage

local AnimScanCorner = Instance.new("UICorner")
AnimScanCorner.CornerRadius = UDim.new(0, 4)
AnimScanCorner.Parent = AnimScanToggleBtn

local AnimRealTimeBtn = Instance.new("TextButton")
AnimRealTimeBtn.Size = UDim2.new(0.26, -5, 0, 18)
AnimRealTimeBtn.Position = UDim2.new(0.26, 2, 0, 44)
AnimRealTimeBtn.BackgroundColor3 = Color3.fromRGB(50, 105, 135)
AnimRealTimeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
AnimRealTimeBtn.Text = "وقت حقيقي: شغال"
AnimRealTimeBtn.TextSize = 8
AnimRealTimeBtn.Font = Enum.Font.SourceSansBold
AnimRealTimeBtn.Parent = AnimPage

local AnimRealTimeCorner = Instance.new("UICorner")
AnimRealTimeCorner.CornerRadius = UDim.new(0, 4)
AnimRealTimeCorner.Parent = AnimRealTimeBtn

local AnimLoopToggleBtn = Instance.new("TextButton")
AnimLoopToggleBtn.Size = UDim2.new(0.25, -5, 0, 18)
AnimLoopToggleBtn.Position = UDim2.new(0.52, 1, 0, 44)
AnimLoopToggleBtn.BackgroundColor3 = Color3.fromRGB(45, 45, 45)
AnimLoopToggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
AnimLoopToggleBtn.Text = "تكرار: طافي"
AnimLoopToggleBtn.TextSize = 8
AnimLoopToggleBtn.Font = Enum.Font.SourceSansBold
AnimLoopToggleBtn.Parent = AnimPage

local AnimLoopCorner = Instance.new("UICorner")
AnimLoopCorner.CornerRadius = UDim.new(0, 4)
AnimLoopCorner.Parent = AnimLoopToggleBtn

local StopAnimBtn = Instance.new("TextButton")
StopAnimBtn.Size = UDim2.new(0.23, -7, 0, 18)
StopAnimBtn.Position = UDim2.new(0.77, -1, 0, 44)
StopAnimBtn.BackgroundColor3 = Color3.fromRGB(130, 55, 55)
StopAnimBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
StopAnimBtn.Text = "إيقاف"
StopAnimBtn.TextSize = 8
StopAnimBtn.Font = Enum.Font.SourceSansBold
StopAnimBtn.Parent = AnimPage

local StopAnimCorner = Instance.new("UICorner")
StopAnimCorner.CornerRadius = UDim.new(0, 4)
StopAnimCorner.Parent = StopAnimBtn

-- شريط التحكم بالوقت / سرعة الأنميشن (0.2x إلى 3.0x)
animSpeedSetter = createSlider(AnimPage, 64, "وقت/سرعة الأنميشن", 0.2, 3.0, animPlaybackSpeed, 1, function(v)
	animPlaybackSpeed = v
	if activeCustomTrack then
		pcall(function()
			activeCustomTrack:AdjustSpeed(getEffectiveAnimSpeed())
		end)
	end
end)

local AnimStatusLabel = Instance.new("TextLabel")
AnimStatusLabel.Size = UDim2.new(1, -20, 0, 13)
AnimStatusLabel.Position = UDim2.new(0, 10, 0, 99)
AnimStatusLabel.BackgroundTransparency = 1
AnimStatusLabel.TextColor3 = Color3.fromRGB(145, 235, 185)
AnimStatusLabel.Text = "الوقت الحقيقي يشتغل مرة واحدة بدون تكرار • اختصار: " .. animToggleKey.Name
AnimStatusLabel.TextSize = 9
AnimStatusLabel.Font = Enum.Font.SourceSansBold
AnimStatusLabel.TextXAlignment = Enum.TextXAlignment.Left
AnimStatusLabel.TextTruncate = Enum.TextTruncate.AtEnd
AnimStatusLabel.Parent = AnimPage

-- 1) قسم أنميشنات الأدوات والضربات في خيار لحاله (Tool / Strike Anims)
local ToolAnimHeader = Instance.new("TextLabel")
ToolAnimHeader.Size = UDim2.new(0.72, -10, 0, 15)
ToolAnimHeader.Position = UDim2.new(0, 10, 0, 113)
ToolAnimHeader.BackgroundColor3 = Color3.fromRGB(58, 36, 36)
ToolAnimHeader.TextColor3 = Color3.fromRGB(255, 185, 165)
ToolAnimHeader.Text = "  أدوات / ضربات الماب (Tool & Strike)"
ToolAnimHeader.TextSize = 9
ToolAnimHeader.Font = Enum.Font.SourceSansBold
ToolAnimHeader.TextXAlignment = Enum.TextXAlignment.Left
ToolAnimHeader.Parent = AnimPage

local ToolHeaderCorner = Instance.new("UICorner")
ToolHeaderCorner.CornerRadius = UDim.new(0, 3)
ToolHeaderCorner.Parent = ToolAnimHeader

local ClearToolAnimBtn = Instance.new("TextButton")
ClearToolAnimBtn.Size = UDim2.new(0.28, -10, 0, 15)
ClearToolAnimBtn.Position = UDim2.new(0.72, 0, 0, 113)
ClearToolAnimBtn.BackgroundColor3 = Color3.fromRGB(45, 45, 50)
ClearToolAnimBtn.TextColor3 = Color3.fromRGB(220, 220, 220)
ClearToolAnimBtn.Text = "مسح المرصود"
ClearToolAnimBtn.TextSize = 8
ClearToolAnimBtn.Font = Enum.Font.SourceSansBold
ClearToolAnimBtn.Parent = AnimPage

local ClearToolCorner = Instance.new("UICorner")
ClearToolCorner.CornerRadius = UDim.new(0, 3)
ClearToolCorner.Parent = ClearToolAnimBtn

local ToolAnimScroll = Instance.new("ScrollingFrame")
ToolAnimScroll.Size = UDim2.new(1, -20, 0, 92)
ToolAnimScroll.Position = UDim2.new(0, 10, 0, 130)
ToolAnimScroll.BackgroundColor3 = Color3.fromRGB(26, 26, 26)
ToolAnimScroll.BorderSizePixel = 0
ToolAnimScroll.ScrollBarThickness = 3
ToolAnimScroll.Parent = AnimPage

local ToolAnimLayout = Instance.new("UIListLayout")
ToolAnimLayout.Padding = UDim.new(0, 2)
ToolAnimLayout.Parent = ToolAnimScroll

-- 2) قسم الأنميشنات المحفوظة للأبد (Saved Forever)
local SavedAnimHeader = Instance.new("TextLabel")
SavedAnimHeader.Size = UDim2.new(1, -20, 0, 15)
SavedAnimHeader.Position = UDim2.new(0, 10, 0, 225)
SavedAnimHeader.BackgroundColor3 = Color3.fromRGB(34, 54, 44)
SavedAnimHeader.TextColor3 = Color3.fromRGB(155, 245, 195)
SavedAnimHeader.Text = "  الأنميشنات المحفوظة للأبد (Saved Forever)"
SavedAnimHeader.TextSize = 9
SavedAnimHeader.Font = Enum.Font.SourceSansBold
SavedAnimHeader.TextXAlignment = Enum.TextXAlignment.Left
SavedAnimHeader.Parent = AnimPage

local SavedHeaderCorner = Instance.new("UICorner")
SavedHeaderCorner.CornerRadius = UDim.new(0, 3)
SavedHeaderCorner.Parent = SavedAnimHeader

local SavedAnimScroll = Instance.new("ScrollingFrame")
SavedAnimScroll.Size = UDim2.new(1, -20, 0, 94)
SavedAnimScroll.Position = UDim2.new(0, 10, 0, 242)
SavedAnimScroll.BackgroundColor3 = Color3.fromRGB(26, 26, 26)
SavedAnimScroll.BorderSizePixel = 0
SavedAnimScroll.ScrollBarThickness = 3
SavedAnimScroll.Parent = AnimPage

local SavedAnimLayout = Instance.new("UIListLayout")
SavedAnimLayout.Padding = UDim.new(0, 2)
SavedAnimLayout.Parent = SavedAnimScroll

-- 3) قسم بقية أنميشنات الماب واللاعبين (Other Map Anims)
local MapAnimHeader = Instance.new("TextLabel")
MapAnimHeader.Size = UDim2.new(1, -20, 0, 15)
MapAnimHeader.Position = UDim2.new(0, 10, 0, 339)
MapAnimHeader.BackgroundColor3 = Color3.fromRGB(36, 44, 60)
MapAnimHeader.TextColor3 = Color3.fromRGB(175, 205, 255)
MapAnimHeader.Text = "  أنميشنات الماب واللاعبين (Map / Players)"
MapAnimHeader.TextSize = 9
MapAnimHeader.Font = Enum.Font.SourceSansBold
MapAnimHeader.TextXAlignment = Enum.TextXAlignment.Left
MapAnimHeader.Parent = AnimPage

local MapHeaderCorner = Instance.new("UICorner")
MapHeaderCorner.CornerRadius = UDim.new(0, 3)
MapHeaderCorner.Parent = MapAnimHeader

local MapAnimScroll = Instance.new("ScrollingFrame")
MapAnimScroll.Size = UDim2.new(1, -20, 0, 110)
MapAnimScroll.Position = UDim2.new(0, 10, 0, 356)
MapAnimScroll.BackgroundColor3 = Color3.fromRGB(26, 26, 26)
MapAnimScroll.BorderSizePixel = 0
MapAnimScroll.ScrollBarThickness = 3
MapAnimScroll.Parent = AnimPage

local MapAnimLayout = Instance.new("UIListLayout")
MapAnimLayout.Padding = UDim.new(0, 2)
MapAnimLayout.Parent = MapAnimScroll

local function syncAnimButtons()
	if animScanEnabled then
		AnimScanToggleBtn.Text = "رصد: شغال"
		AnimScanToggleBtn.BackgroundColor3 = Color3.fromRGB(45, 95, 70)
	else
		AnimScanToggleBtn.Text = "رصد: طافي"
		AnimScanToggleBtn.BackgroundColor3 = Color3.fromRGB(45, 45, 45)
	end

	if animRealTimeMode then
		AnimRealTimeBtn.Text = "وقت حقيقي: شغال"
		AnimRealTimeBtn.BackgroundColor3 = Color3.fromRGB(50, 105, 135)
	else
		AnimRealTimeBtn.Text = "وقت حقيقي: مخصص"
		AnimRealTimeBtn.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
	end

	if animLoopEnabled and not animRealTimeMode then
		AnimLoopToggleBtn.Text = "تكرار: شغال"
		AnimLoopToggleBtn.BackgroundColor3 = Color3.fromRGB(95, 65, 135)
	else
		AnimLoopToggleBtn.Text = "تكرار: طافي"
		AnimLoopToggleBtn.BackgroundColor3 = Color3.fromRGB(45, 45, 45)
	end

	if listeningForAnimId then
		AnimStatusLabel.Text = "اضغط زر كيبورد أو زر ماوس جانبي لربطه بالأنميشن..."
		AnimStatusLabel.TextColor3 = Color3.fromRGB(245, 200, 115)
	else
		AnimStatusLabel.Text = "وقت حقيقي: " .. (animRealTimeMode and "نعم (مرة واحدة)" or "مخصص x" .. tostring(animPlaybackSpeed)) .. " • اختصار: " .. animToggleKey.Name
		AnimStatusLabel.TextColor3 = Color3.fromRGB(145, 235, 185)
	end
end

local function createAnimRow(parentFrame, entry, mode)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, -6, 0, 21)
	row.BackgroundColor3 = Color3.fromRGB(34, 34, 34)
	row.BorderSizePixel = 0
	row.Parent = parentFrame

	local rCorner = Instance.new("UICorner")
	rCorner.CornerRadius = UDim.new(0, 3)
	rCorner.Parent = row

	local isListeningThis = (listeningForAnimId == entry.id)
	local currentBind = sanitizeBindTable(entry.bind) or sanitizeBindTable(perAnimBinds[entry.id])

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -124, 1, 0)
	label.Position = UDim2.new(0, 4, 0, 0)
	label.BackgroundTransparency = 1
	label.TextColor3 = entry.isTool and Color3.fromRGB(255, 195, 175) or Color3.fromRGB(235, 235, 235)
	label.Text = entry.name .. " (" .. tostring(entry.id:match("(%d+)$") or entry.id) .. ")"
	label.TextSize = 9
	label.Font = Enum.Font.SourceSansBold
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.Parent = row

	local bindBtn = Instance.new("TextButton")
	bindBtn.Size = UDim2.new(0, 44, 1, -4)
	bindBtn.Position = UDim2.new(1, -120, 0, 2)
	bindBtn.BackgroundColor3 = isListeningThis and Color3.fromRGB(145, 100, 35)
		or (currentBind and Color3.fromRGB(85, 65, 130) or Color3.fromRGB(50, 50, 60))
	bindBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	bindBtn.Text = isListeningThis and "..." or formatBindLabel(currentBind, "Key")
	bindBtn.TextSize = 8
	bindBtn.Font = Enum.Font.SourceSansBold
	bindBtn.Parent = row

	local bCorner = Instance.new("UICorner")
	bCorner.CornerRadius = UDim.new(0, 3)
	bCorner.Parent = bindBtn

	bindBtn.MouseButton1Click:Connect(function()
		listeningForKey = nil
		if listeningForAnimId == entry.id then
			setAnimationBind(entry.id, nil)
			listeningForAnimId = nil
			AnimStatusLabel.Text = "تم إزالة اختصار الأنميشن"
		else
			listeningForAnimId = entry.id
		end
		syncAnimButtons()
		refreshAnimLists()
	end)

	local playBtn = Instance.new("TextButton")
	playBtn.Size = UDim2.new(0, 36, 1, -4)
	playBtn.Position = UDim2.new(1, -74, 0, 2)
	playBtn.BackgroundColor3 = Color3.fromRGB(45, 115, 75)
	playBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	playBtn.Text = "تشغيل"
	playBtn.TextSize = 9
	playBtn.Font = Enum.Font.SourceSansBold
	playBtn.Parent = row

	local pCorner = Instance.new("UICorner")
	pCorner.CornerRadius = UDim.new(0, 3)
	pCorner.Parent = playBtn

	playBtn.MouseButton1Click:Connect(function()
		AnimIdBox.Text = entry.id
		local ok = playAnimationById(entry.id)
		AnimStatusLabel.Text = ok and ("يشغل الآن: " .. entry.name) or "تعذر تشغيل الأنميشن في هذه الشخصية"
	end)

	if mode == "saved" then
		local delBtn = Instance.new("TextButton")
		delBtn.Size = UDim2.new(0, 34, 1, -4)
		delBtn.Position = UDim2.new(1, -36, 0, 2)
		delBtn.BackgroundColor3 = Color3.fromRGB(125, 50, 50)
		delBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
		delBtn.Text = "حذف"
		delBtn.TextSize = 9
		delBtn.Font = Enum.Font.SourceSansBold
		delBtn.Parent = row

		local dCorner = Instance.new("UICorner")
		dCorner.CornerRadius = UDim.new(0, 3)
		dCorner.Parent = delBtn

		delBtn.MouseButton1Click:Connect(function()
			removeSavedAnimation(entry.id)
			AnimStatusLabel.Text = "تم حذف الأنميشن من المحفوظات"
		end)
	else
		local alreadySaved = isSavedAnim(entry.id)
		local saveBtn = Instance.new("TextButton")
		saveBtn.Size = UDim2.new(0, 34, 1, -4)
		saveBtn.Position = UDim2.new(1, -36, 0, 2)
		saveBtn.BackgroundColor3 = alreadySaved and Color3.fromRGB(70, 95, 70) or Color3.fromRGB(55, 85, 135)
		saveBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
		saveBtn.Text = alreadySaved and "محفوظ" or "حفظ"
		saveBtn.TextSize = 9
		saveBtn.Font = Enum.Font.SourceSansBold
		saveBtn.Parent = row

		local sCorner = Instance.new("UICorner")
		sCorner.CornerRadius = UDim.new(0, 3)
		sCorner.Parent = saveBtn

		saveBtn.MouseButton1Click:Connect(function()
			saveAnimationToLibrary(entry.id, entry.name, entry.source, entry.isTool)
			AnimStatusLabel.Text = "تم الحفظ للأبد: " .. entry.name
		end)
	end
end

refreshAnimLists = function()
	for _, c in ipairs(ToolAnimScroll:GetChildren()) do
		if c:IsA("Frame") then c:Destroy() end
	end
	for _, c in ipairs(SavedAnimScroll:GetChildren()) do
		if c:IsA("Frame") then c:Destroy() end
	end
	for _, c in ipairs(MapAnimScroll:GetChildren()) do
		if c:IsA("Frame") then c:Destroy() end
	end

	local toolList = {}
	for _, item in pairs(detectedToolAnims) do
		item.bind = sanitizeBindTable(perAnimBinds[item.id])
		table.insert(toolList, item)
	end
	table.sort(toolList, function(a, b) return (a.time or 0) > (b.time or 0) end)

	local mapList = {}
	for _, item in pairs(detectedMapAnims) do
		item.bind = sanitizeBindTable(perAnimBinds[item.id])
		table.insert(mapList, item)
	end
	table.sort(mapList, function(a, b) return (a.time or 0) > (b.time or 0) end)

	for _, item in ipairs(toolList) do
		createAnimRow(ToolAnimScroll, item, "detected")
	end
	for _, item in ipairs(savedAnimations) do
		item.bind = sanitizeBindTable(perAnimBinds[item.id]) or sanitizeBindTable(item.bind)
		createAnimRow(SavedAnimScroll, item, "saved")
	end
	for _, item in ipairs(mapList) do
		createAnimRow(MapAnimScroll, item, "detected")
	end

	ToolAnimHeader.Text = "  أدوات / ضربات الماب (" .. tostring(#toolList) .. ")"
	SavedAnimHeader.Text = "  الأنميشنات المحفوظة للأبد (" .. tostring(#savedAnimations) .. ")"
	MapAnimHeader.Text = "  أنميشنات الماب واللاعبين (" .. tostring(#mapList) .. ")"

	ToolAnimScroll.CanvasSize = UDim2.new(0, 0, 0, #toolList * 23)
	SavedAnimScroll.CanvasSize = UDim2.new(0, 0, 0, #savedAnimations * 23)
	MapAnimScroll.CanvasSize = UDim2.new(0, 0, 0, #mapList * 23)
end

PlayManualAnimBtn.MouseButton1Click:Connect(function()
	local ok = playAnimationById(AnimIdBox.Text)
	if ok then
		AnimStatusLabel.Text = "تم تشغيل الأنميشن بنجاح"
		AnimStatusLabel.TextColor3 = Color3.fromRGB(130, 235, 150)
	else
		AnimStatusLabel.Text = "أدخل ID صحيح للأنميشن أولاً"
		AnimStatusLabel.TextColor3 = Color3.fromRGB(240, 140, 140)
	end
end)

SaveManualAnimBtn.MouseButton1Click:Connect(function()
	local ok = saveAnimationToLibrary(AnimIdBox.Text, AnimNameBox.Text, "Manual", false)
	if ok then
		AnimStatusLabel.Text = "تم حفظ الأنميشن للأبد"
		AnimStatusLabel.TextColor3 = Color3.fromRGB(130, 235, 150)
	else
		AnimStatusLabel.Text = "ID الأنميشن غير صالح"
		AnimStatusLabel.TextColor3 = Color3.fromRGB(240, 140, 140)
	end
end)

AnimScanToggleBtn.MouseButton1Click:Connect(function()
	animScanEnabled = not animScanEnabled
	syncAnimButtons()
	if animScanEnabled then
		scanExistingAnimations()
		refreshAnimLists()
	end
	autoSave()
end)

AnimRealTimeBtn.MouseButton1Click:Connect(function()
	animRealTimeMode = not animRealTimeMode
	if animRealTimeMode then
		animLoopEnabled = false
	end
	if activeCustomTrack then
		pcall(function()
			activeCustomTrack.Looped = getEffectiveAnimLoop()
			activeCustomTrack:AdjustSpeed(getEffectiveAnimSpeed())
		end)
	end
	syncAnimButtons()
	autoSave()
end)

AnimLoopToggleBtn.MouseButton1Click:Connect(function()
	if animRealTimeMode then
		animRealTimeMode = false
		animLoopEnabled = true
	else
		animLoopEnabled = not animLoopEnabled
	end
	if activeCustomTrack then
		pcall(function()
			activeCustomTrack.Looped = getEffectiveAnimLoop()
		end)
	end
	syncAnimButtons()
	autoSave()
end)

StopAnimBtn.MouseButton1Click:Connect(function()
	stopCustomAnimation()
	AnimStatusLabel.Text = "تم إيقاف الأنميشن المشغّل"
end)

ClearToolAnimBtn.MouseButton1Click:Connect(function()
	table.clear(detectedToolAnims)
	table.clear(detectedMapAnims)
	refreshAnimLists()
	AnimStatusLabel.Text = "تم مسح قائمة الأنميشنات المرصودة"
end)

-- ================= صفحة إعدادات الاختصار والحفظ الدائم (Keybind Page) =================
local KeybindScroll = Instance.new("ScrollingFrame")
KeybindScroll.Size = UDim2.new(1, -12, 1, -6)
KeybindScroll.Position = UDim2.new(0, 6, 0, 2)
KeybindScroll.BackgroundTransparency = 1
KeybindScroll.BorderSizePixel = 0
KeybindScroll.ScrollBarThickness = 3
KeybindScroll.CanvasSize = UDim2.new(0, 0, 0, 412)
KeybindScroll.Parent = KeybindPage

local KeybindLabel = Instance.new("TextLabel")
KeybindLabel.Size = UDim2.new(1, -12, 0, 16)
KeybindLabel.Position = UDim2.new(0, 6, 0, 4)
KeybindLabel.BackgroundTransparency = 1
KeybindLabel.Text = "زر تشغيل/إيقاف تطيير اللاعبين:"
KeybindLabel.TextColor3 = Color3.fromRGB(220, 220, 220)
KeybindLabel.TextSize = 11
KeybindLabel.Font = Enum.Font.SourceSansBold
KeybindLabel.Parent = KeybindScroll

local KeybindBtn = Instance.new("TextButton")
KeybindBtn.Size = UDim2.new(1, -24, 0, 22)
KeybindBtn.Position = UDim2.new(0, 12, 0, 21)
KeybindBtn.BackgroundColor3 = Color3.fromRGB(45, 75, 115)
KeybindBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
KeybindBtn.Text = "مفتاح اللاعبين: " .. toggleKey.Name
KeybindBtn.TextSize = 11
KeybindBtn.Font = Enum.Font.SourceSansBold
KeybindBtn.Parent = KeybindScroll

local KbCorner = Instance.new("UICorner")
KbCorner.CornerRadius = UDim.new(0, 5)
KbCorner.Parent = KeybindBtn

local CarKeyLabel = Instance.new("TextLabel")
CarKeyLabel.Size = UDim2.new(1, -12, 0, 16)
CarKeyLabel.Position = UDim2.new(0, 6, 0, 47)
CarKeyLabel.BackgroundTransparency = 1
CarKeyLabel.Text = "زر تشغيل/إيقاف تطيير السيارات:"
CarKeyLabel.TextColor3 = Color3.fromRGB(220, 220, 220)
CarKeyLabel.TextSize = 11
CarKeyLabel.Font = Enum.Font.SourceSansBold
CarKeyLabel.Parent = KeybindScroll

local CarKeybindBtn = Instance.new("TextButton")
CarKeybindBtn.Size = UDim2.new(1, -24, 0, 22)
CarKeybindBtn.Position = UDim2.new(0, 12, 0, 64)
CarKeybindBtn.BackgroundColor3 = Color3.fromRGB(85, 55, 115)
CarKeybindBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
CarKeybindBtn.Text = "مفتاح السيارات: " .. carToggleKey.Name
CarKeybindBtn.TextSize = 11
CarKeybindBtn.Font = Enum.Font.SourceSansBold
CarKeybindBtn.Parent = KeybindScroll

local CarKbCorner = Instance.new("UICorner")
CarKbCorner.CornerRadius = UDim.new(0, 5)
CarKbCorner.Parent = CarKeybindBtn

local TouchKeyLabel = Instance.new("TextLabel")
TouchKeyLabel.Size = UDim2.new(1, -12, 0, 16)
TouchKeyLabel.Position = UDim2.new(0, 6, 0, 90)
TouchKeyLabel.BackgroundTransparency = 1
TouchKeyLabel.Text = "زر تشغيل/إيقاف قذف اللمس:"
TouchKeyLabel.TextColor3 = Color3.fromRGB(220, 220, 220)
TouchKeyLabel.TextSize = 11
TouchKeyLabel.Font = Enum.Font.SourceSansBold
TouchKeyLabel.Parent = KeybindScroll

local TouchKeybindBtn = Instance.new("TextButton")
TouchKeybindBtn.Size = UDim2.new(1, -24, 0, 22)
TouchKeybindBtn.Position = UDim2.new(0, 12, 0, 107)
TouchKeybindBtn.BackgroundColor3 = Color3.fromRGB(125, 50, 50)
TouchKeybindBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
TouchKeybindBtn.Text = "مفتاح قذف اللمس: " .. touchToggleKey.Name
TouchKeybindBtn.TextSize = 11
TouchKeybindBtn.Font = Enum.Font.SourceSansBold
TouchKeybindBtn.Parent = KeybindScroll

local TouchKbCorner = Instance.new("UICorner")
TouchKbCorner.CornerRadius = UDim.new(0, 5)
TouchKbCorner.Parent = TouchKeybindBtn

local TpPlayerKeyLabel = Instance.new("TextLabel")
TpPlayerKeyLabel.Size = UDim2.new(1, -12, 0, 16)
TpPlayerKeyLabel.Position = UDim2.new(0, 6, 0, 133)
TpPlayerKeyLabel.BackgroundTransparency = 1
TpPlayerKeyLabel.Text = "زر الانتقال للاعب:"
TpPlayerKeyLabel.TextColor3 = Color3.fromRGB(220, 220, 220)
TpPlayerKeyLabel.TextSize = 11
TpPlayerKeyLabel.Font = Enum.Font.SourceSansBold
TpPlayerKeyLabel.Parent = KeybindScroll

local TpPlayerKeybindBtn = Instance.new("TextButton")
TpPlayerKeybindBtn.Size = UDim2.new(1, -24, 0, 22)
TpPlayerKeybindBtn.Position = UDim2.new(0, 12, 0, 150)
TpPlayerKeybindBtn.BackgroundColor3 = Color3.fromRGB(55, 85, 135)
TpPlayerKeybindBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
TpPlayerKeybindBtn.Text = "مفتاح الانتقال للاعب: " .. tpPlayerKey.Name
TpPlayerKeybindBtn.TextSize = 11
TpPlayerKeybindBtn.Font = Enum.Font.SourceSansBold
TpPlayerKeybindBtn.Parent = KeybindScroll

local TpPlayerKbCorner = Instance.new("UICorner")
TpPlayerKbCorner.CornerRadius = UDim.new(0, 5)
TpPlayerKbCorner.Parent = TpPlayerKeybindBtn

local MousePickKeyLabel = Instance.new("TextLabel")
MousePickKeyLabel.Size = UDim2.new(1, -12, 0, 16)
MousePickKeyLabel.Position = UDim2.new(0, 6, 0, 176)
MousePickKeyLabel.BackgroundTransparency = 1
MousePickKeyLabel.Text = "زر تحديد اللاعبين بالماوس:"
MousePickKeyLabel.TextColor3 = Color3.fromRGB(220, 220, 220)
MousePickKeyLabel.TextSize = 11
MousePickKeyLabel.Font = Enum.Font.SourceSansBold
MousePickKeyLabel.Parent = KeybindScroll

local MousePickKeybindBtn = Instance.new("TextButton")
MousePickKeybindBtn.Size = UDim2.new(1, -24, 0, 22)
MousePickKeybindBtn.Position = UDim2.new(0, 12, 0, 193)
MousePickKeybindBtn.BackgroundColor3 = Color3.fromRGB(50, 110, 75)
MousePickKeybindBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
MousePickKeybindBtn.Text = "مفتاح التحديد بالماوس: " .. mousePickKey.Name
MousePickKeybindBtn.TextSize = 11
MousePickKeybindBtn.Font = Enum.Font.SourceSansBold
MousePickKeybindBtn.Parent = KeybindScroll

local MousePickKbCorner = Instance.new("UICorner")
MousePickKbCorner.CornerRadius = UDim.new(0, 5)
MousePickKbCorner.Parent = MousePickKeybindBtn

local MouseGroupKeyLabel = Instance.new("TextLabel")
MouseGroupKeyLabel.Size = UDim2.new(1, -12, 0, 16)
MouseGroupKeyLabel.Position = UDim2.new(0, 6, 0, 219)
MouseGroupKeyLabel.BackgroundTransparency = 1
MouseGroupKeyLabel.Text = "زر تحديد مجموعة بالماوس (يأتون):"
MouseGroupKeyLabel.TextColor3 = Color3.fromRGB(220, 220, 220)
MouseGroupKeyLabel.TextSize = 11
MouseGroupKeyLabel.Font = Enum.Font.SourceSansBold
MouseGroupKeyLabel.Parent = KeybindScroll

local MouseGroupKeybindBtn = Instance.new("TextButton")
MouseGroupKeybindBtn.Size = UDim2.new(1, -24, 0, 22)
MouseGroupKeybindBtn.Position = UDim2.new(0, 12, 0, 236)
MouseGroupKeybindBtn.BackgroundColor3 = Color3.fromRGB(115, 70, 155)
MouseGroupKeybindBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
MouseGroupKeybindBtn.Text = "مفتاح مجموعة ماوس: " .. mouseGroupKey.Name
MouseGroupKeybindBtn.TextSize = 11
MouseGroupKeybindBtn.Font = Enum.Font.SourceSansBold
MouseGroupKeybindBtn.Parent = KeybindScroll

local MouseGroupKbCorner = Instance.new("UICorner")
MouseGroupKbCorner.CornerRadius = UDim.new(0, 5)
MouseGroupKbCorner.Parent = MouseGroupKeybindBtn

local AnimKeyLabel = Instance.new("TextLabel")
AnimKeyLabel.Size = UDim2.new(1, -12, 0, 16)
AnimKeyLabel.Position = UDim2.new(0, 6, 0, 262)
AnimKeyLabel.BackgroundTransparency = 1
AnimKeyLabel.Text = "زر تشغيل/إيقاف الأنميشن:"
AnimKeyLabel.TextColor3 = Color3.fromRGB(145, 235, 185)
AnimKeyLabel.TextSize = 11
AnimKeyLabel.Font = Enum.Font.SourceSansBold
AnimKeyLabel.Parent = KeybindScroll

local AnimKeybindBtn = Instance.new("TextButton")
AnimKeybindBtn.Size = UDim2.new(1, -24, 0, 22)
AnimKeybindBtn.Position = UDim2.new(0, 12, 0, 279)
AnimKeybindBtn.BackgroundColor3 = Color3.fromRGB(45, 105, 85)
AnimKeybindBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
AnimKeybindBtn.Text = "مفتاح الأنميشن: " .. animToggleKey.Name
AnimKeybindBtn.TextSize = 11
AnimKeybindBtn.Font = Enum.Font.SourceSansBold
AnimKeybindBtn.Parent = KeybindScroll

local AnimKbCorner = Instance.new("UICorner")
AnimKbCorner.CornerRadius = UDim.new(0, 5)
AnimKbCorner.Parent = AnimKeybindBtn

local SaveSettingsBtn = Instance.new("TextButton")
SaveSettingsBtn.Size = UDim2.new(0.5, -15, 0, 24)
SaveSettingsBtn.Position = UDim2.new(0, 12, 0, 308)
SaveSettingsBtn.BackgroundColor3 = Color3.fromRGB(45, 115, 75)
SaveSettingsBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
SaveSettingsBtn.Text = "حفظ الإعدادات الآن"
SaveSettingsBtn.TextSize = 10
SaveSettingsBtn.Font = Enum.Font.SourceSansBold
SaveSettingsBtn.Parent = KeybindScroll

local SaveCorner = Instance.new("UICorner")
SaveCorner.CornerRadius = UDim.new(0, 5)
SaveCorner.Parent = SaveSettingsBtn

local ResetSettingsBtn = Instance.new("TextButton")
ResetSettingsBtn.Size = UDim2.new(0.5, -15, 0, 24)
ResetSettingsBtn.Position = UDim2.new(0.5, 3, 0, 308)
ResetSettingsBtn.BackgroundColor3 = Color3.fromRGB(110, 55, 55)
ResetSettingsBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
ResetSettingsBtn.Text = "إعادة ضبط الإعدادات"
ResetSettingsBtn.TextSize = 10
ResetSettingsBtn.Font = Enum.Font.SourceSansBold
ResetSettingsBtn.Parent = KeybindScroll

local ResetSetCorner = Instance.new("UICorner")
ResetSetCorner.CornerRadius = UDim.new(0, 5)
ResetSetCorner.Parent = ResetSettingsBtn

local ResetKeyBtn = Instance.new("TextButton")
ResetKeyBtn.Size = UDim2.new(1, -24, 0, 24)
ResetKeyBtn.Position = UDim2.new(0, 12, 0, 338)
ResetKeyBtn.BackgroundColor3 = Color3.fromRGB(40, 40, 40)
ResetKeyBtn.TextColor3 = Color3.fromRGB(210, 210, 210)
ResetKeyBtn.Text = "إعادة تعيين المفاتيح (F / C / T / G / M / B / N)"
ResetKeyBtn.TextSize = 10
ResetKeyBtn.Font = Enum.Font.SourceSansBold
ResetKeyBtn.Parent = KeybindScroll

local RkCorner = Instance.new("UICorner")
RkCorner.CornerRadius = UDim.new(0, 5)
RkCorner.Parent = ResetKeyBtn

local SaveStatusLabel = Instance.new("TextLabel")
SaveStatusLabel.Size = UDim2.new(1, -24, 0, 20)
SaveStatusLabel.Position = UDim2.new(0, 12, 0, 368)
SaveStatusLabel.BackgroundTransparency = 1
SaveStatusLabel.TextColor3 = Color3.fromRGB(130, 220, 150)
SaveStatusLabel.Text = "الحفظ التلقائي شغال (يبقى بعد الخروج)"
SaveStatusLabel.TextSize = 10
SaveStatusLabel.Font = Enum.Font.SourceSansBold
SaveStatusLabel.Parent = KeybindScroll

local function refreshKeybindTexts()
	KeybindBtn.Text = "مفتاح اللاعبين: " .. toggleKey.Name
	CarKeybindBtn.Text = "مفتاح السيارات: " .. carToggleKey.Name
	TouchKeybindBtn.Text = "مفتاح قذف اللمس: " .. touchToggleKey.Name
	TpPlayerKeybindBtn.Text = "مفتاح الانتقال للاعب: " .. tpPlayerKey.Name
	MousePickKeybindBtn.Text = "مفتاح التحديد بالماوس: " .. mousePickKey.Name
	MouseGroupKeybindBtn.Text = "مفتاح مجموعة ماوس: " .. mouseGroupKey.Name
	AnimKeybindBtn.Text = "مفتاح الأنميشن: " .. animToggleKey.Name
	StatusHint.Text = "لاعبين: " .. toggleKey.Name .. " • سيارات: " .. carToggleKey.Name .. " • لمس: " .. touchToggleKey.Name .. " • انتقال: " .. tpPlayerKey.Name .. " • ماوس: " .. mousePickKey.Name .. " • مجموعة: " .. mouseGroupKey.Name .. " • أنميشن: " .. animToggleKey.Name
	syncAnimButtons()
end

resetAllSettingsToDefault = function()
	isLoadingConfig = true
	listeningForKey = nil
	listeningForAnimId = nil

	noTeleportEnabled = true
	antiProtectionEnabled = true
	forwardBackEnabled = true
	antiRagdollEnabled = true
	antiFloorClipEnabled = true
	stealthModeEnabled = true

	flingPower = 2400
	strafeSpeed = 45
	strafeDistance = 3.0
	targetTimeout = 2.0

	animRealTimeMode = true
	animLoopEnabled = false
	animPlaybackSpeed = 1.0

	toggleKey = defaultKeys.Player
	carToggleKey = defaultKeys.Car
	touchToggleKey = defaultKeys.Touch
	tpPlayerKey = defaultKeys.TpPlayer
	mousePickKey = defaultKeys.MousePick
	mouseGroupKey = defaultKeys.MouseGroup
	animToggleKey = defaultKeys.Anim

	KeybindBtn.BackgroundColor3 = Color3.fromRGB(45, 75, 115)
	CarKeybindBtn.BackgroundColor3 = Color3.fromRGB(85, 55, 115)
	TouchKeybindBtn.BackgroundColor3 = Color3.fromRGB(125, 50, 50)
	TpPlayerKeybindBtn.BackgroundColor3 = Color3.fromRGB(55, 85, 135)
	MousePickKeybindBtn.BackgroundColor3 = Color3.fromRGB(50, 110, 75)
	MouseGroupKeybindBtn.BackgroundColor3 = Color3.fromRGB(115, 70, 155)
	AnimKeybindBtn.BackgroundColor3 = Color3.fromRGB(45, 105, 85)

	isLoadingConfig = false

	syncFeatureButtons()
	syncAnimButtons()
	if sliderSetters.flingPower then sliderSetters.flingPower(flingPower) end
	if sliderSetters.strafeSpeed then sliderSetters.strafeSpeed(strafeSpeed) end
	if sliderSetters.strafeDistance then sliderSetters.strafeDistance(strafeDistance) end
	if sliderSetters.targetTimeout then sliderSetters.targetTimeout(targetTimeout) end
	if animSpeedSetter then animSpeedSetter(animPlaybackSpeed) end
	refreshKeybindTexts()
	refreshAnimLists()
	enableSelectAllMode()
	saveConfigToDisk()
	SaveStatusLabel.Text = "تمت إعادة الضبط وحفظ الافتراضي"
	SaveStatusLabel.TextColor3 = Color3.fromRGB(235, 195, 120)
end

SaveSettingsBtn.MouseButton1Click:Connect(function()
	local saved = saveConfigToDisk()
	if saved then
		SaveStatusLabel.Text = "تم حفظ جميع الإعدادات بنجاح"
		SaveStatusLabel.TextColor3 = Color3.fromRGB(130, 235, 150)
	else
		SaveStatusLabel.Text = "تعذر الحفظ على الملف (تم الحفظ مؤقتاً)"
		SaveStatusLabel.TextColor3 = Color3.fromRGB(235, 175, 110)
	end
end)

ResetSettingsBtn.MouseButton1Click:Connect(function()
	resetAllSettingsToDefault()
end)

KeybindBtn.MouseButton1Click:Connect(function()
	listeningForAnimId = nil
	listeningForKey = "Player"
	KeybindBtn.Text = "اضغط مفتاح أو زر ماوس جانبي..."
	KeybindBtn.BackgroundColor3 = Color3.fromRGB(130, 95, 35)
end)

CarKeybindBtn.MouseButton1Click:Connect(function()
	listeningForAnimId = nil
	listeningForKey = "Car"
	CarKeybindBtn.Text = "اضغط مفتاح أو زر ماوس جانبي..."
	CarKeybindBtn.BackgroundColor3 = Color3.fromRGB(130, 95, 35)
end)

TouchKeybindBtn.MouseButton1Click:Connect(function()
	listeningForAnimId = nil
	listeningForKey = "Touch"
	TouchKeybindBtn.Text = "اضغط مفتاح أو زر ماوس جانبي..."
	TouchKeybindBtn.BackgroundColor3 = Color3.fromRGB(130, 95, 35)
end)

TpPlayerKeybindBtn.MouseButton1Click:Connect(function()
	listeningForAnimId = nil
	listeningForKey = "TpPlayer"
	TpPlayerKeybindBtn.Text = "اضغط مفتاح أو زر ماوس جانبي..."
	TpPlayerKeybindBtn.BackgroundColor3 = Color3.fromRGB(130, 95, 35)
end)

MousePickKeybindBtn.MouseButton1Click:Connect(function()
	listeningForAnimId = nil
	listeningForKey = "MousePick"
	MousePickKeybindBtn.Text = "اضغط مفتاح أو زر ماوس جانبي..."
	MousePickKeybindBtn.BackgroundColor3 = Color3.fromRGB(130, 95, 35)
end)

MouseGroupKeybindBtn.MouseButton1Click:Connect(function()
	listeningForAnimId = nil
	listeningForKey = "MouseGroup"
	MouseGroupKeybindBtn.Text = "اضغط مفتاح أو زر ماوس جانبي..."
	MouseGroupKeybindBtn.BackgroundColor3 = Color3.fromRGB(130, 95, 35)
end)

AnimKeybindBtn.MouseButton1Click:Connect(function()
	listeningForAnimId = nil
	listeningForKey = "Anim"
	AnimKeybindBtn.Text = "اضغط مفتاح أو زر ماوس جانبي..."
	AnimKeybindBtn.BackgroundColor3 = Color3.fromRGB(130, 95, 35)
end)

ResetKeyBtn.MouseButton1Click:Connect(function()
	listeningForKey = nil
	listeningForAnimId = nil
	toggleKey = defaultKeys.Player
	carToggleKey = defaultKeys.Car
	touchToggleKey = defaultKeys.Touch
	tpPlayerKey = defaultKeys.TpPlayer
	mousePickKey = defaultKeys.MousePick
	mouseGroupKey = defaultKeys.MouseGroup
	animToggleKey = defaultKeys.Anim
	KeybindBtn.BackgroundColor3 = Color3.fromRGB(45, 75, 115)
	CarKeybindBtn.BackgroundColor3 = Color3.fromRGB(85, 55, 115)
	TouchKeybindBtn.BackgroundColor3 = Color3.fromRGB(125, 50, 50)
	TpPlayerKeybindBtn.BackgroundColor3 = Color3.fromRGB(55, 85, 135)
	MousePickKeybindBtn.BackgroundColor3 = Color3.fromRGB(50, 110, 75)
	MouseGroupKeybindBtn.BackgroundColor3 = Color3.fromRGB(115, 70, 155)
	AnimKeybindBtn.BackgroundColor3 = Color3.fromRGB(45, 105, 85)
	refreshKeybindTexts()
	autoSave()
end)

local function handleGlobalBindInput(input, gameProcessed)
	if listeningForAnimId then
		if isBindableInput(input) then
			local targetAnimId = listeningForAnimId
			local serialized = serializeInputBind(input)
			listeningForAnimId = nil
			setAnimationBind(targetAnimId, serialized)
			syncAnimButtons()
			AnimStatusLabel.Text = "تم ربط الاختصار (" .. formatBindLabel(serialized, "Key") .. ") بالأنميشن"
		end
		return
	end

	if listeningForKey then
		if input.UserInputType == Enum.UserInputType.Keyboard then
			if listeningForKey == "Player" then
				toggleKey = input.KeyCode
				KeybindBtn.BackgroundColor3 = Color3.fromRGB(45, 75, 115)
			elseif listeningForKey == "Car" then
				carToggleKey = input.KeyCode
				CarKeybindBtn.BackgroundColor3 = Color3.fromRGB(85, 55, 115)
			elseif listeningForKey == "Touch" then
				touchToggleKey = input.KeyCode
				TouchKeybindBtn.BackgroundColor3 = Color3.fromRGB(125, 50, 50)
			elseif listeningForKey == "TpPlayer" then
				tpPlayerKey = input.KeyCode
				TpPlayerKeybindBtn.BackgroundColor3 = Color3.fromRGB(55, 85, 135)
			elseif listeningForKey == "MousePick" then
				mousePickKey = input.KeyCode
				MousePickKeybindBtn.BackgroundColor3 = Color3.fromRGB(50, 110, 75)
			elseif listeningForKey == "MouseGroup" then
				mouseGroupKey = input.KeyCode
				MouseGroupKeybindBtn.BackgroundColor3 = Color3.fromRGB(115, 70, 155)
			elseif listeningForKey == "Anim" then
				animToggleKey = input.KeyCode
				AnimKeybindBtn.BackgroundColor3 = Color3.fromRGB(45, 105, 85)
			end
			listeningForKey = nil
			refreshKeybindTexts()
			autoSave()
		end
		return
	end

	-- التحقق من اختصارات الأنميشنات الفردية (تدعم الكيبورد وأزرار الماوس الجانبية)
	for animId, b in pairs(perAnimBinds) do
		if isInputMatchingBind(input, b) then
			toggleSpecificAnimation(animId)
			return
		end
	end

	if gameProcessed then return end
	if input.UserInputType == Enum.UserInputType.Keyboard then
		if input.KeyCode == toggleKey then
			setFlingState(not flingEnabled)
		elseif input.KeyCode == carToggleKey then
			setCarFlingState(not carFlingEnabled)
		elseif input.KeyCode == touchToggleKey then
			setTouchFlingState(not touchFlingEnabled)
		elseif input.KeyCode == tpPlayerKey then
			teleportToPlayerTarget()
		elseif input.KeyCode == mousePickKey then
			setMousePickState(not mousePickEnabled, false)
		elseif input.KeyCode == mouseGroupKey then
			toggleMouseGroupPick()
		elseif input.KeyCode == animToggleKey then
			toggleQuickAnimation()
		end
	end
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	handleGlobalBindInput(input, gameProcessed)
end)

-- ================= التنظيف عند ظهور شخصية جديدة =================
LocalPlayer.CharacterAdded:Connect(function(newChar)
	table.clear(savedCollideStates)
	touchAnchorY = nil
	touchPulseCooldown = 0
	stopCustomAnimation()
	task.wait(0.25)
	restoreHumanoidStates(newChar)
	local hum = newChar:FindFirstChildOfClass("Humanoid")
	if hum then
		hookHumanoidAnimations(hum)
	end
	if flingEnabled or carFlingEnabled or touchFlingEnabled then
		local root = newChar:FindFirstChild("HumanoidRootPart")
		if root then
			savedCFrame = root.CFrame
			anchorOriginCFrame = root.CFrame
			anchorFloorY = getFloorHeightBelow(root.Position, newChar) or root.Position.Y
			if touchFlingEnabled then
				touchAnchorY = root.Position.Y
			end
		end
		setFlingCollisions(newChar, true)
	end
end)

-- ================= الحلقة الفيزيائية الرئيسية =================
local function applyPlayerFling(char, root, tRoot, dt)
	if stealthModeEnabled then
		enforceStealthCollision(char)
	end

	strafePhase = strafePhase + (dt * (strafeSpeed / 4))
	local offsetScale = forwardBackEnabled and math.sin(strafePhase) or 0
	local desiredPos = tRoot.Position + (tRoot.CFrame.LookVector * (offsetScale * strafeDistance))

	if noTeleportEnabled then
		local floorY = getFloorHeightBelow(desiredPos, char)
		local groundY = floorY and (floorY + 2.6) or (anchorFloorY or root.Position.Y)
		desiredPos = Vector3.new(desiredPos.X, groundY, desiredPos.Z)
		root.CFrame = CFrame.new(desiredPos, Vector3.new(tRoot.Position.X, desiredPos.Y, tRoot.Position.Z))
	else
		local floorY = getFloorHeightBelow(desiredPos, char)
		local safeY = floorY and math.max(desiredPos.Y, floorY + 2.6) or desiredPos.Y
		root.CFrame = CFrame.new(desiredPos.X, safeY, desiredPos.Z)
	end

	local toTarget = (tRoot.Position - root.Position)
	local flatDir = Vector3.new(toTarget.X, 0, toTarget.Z)
	if flatDir.Magnitude > 0.01 then
		flatDir = flatDir.Unit
	else
		flatDir = root.CFrame.LookVector
	end

	local velScale = stealthModeEnabled and 0.07 or 0.12
	local angScale = stealthModeEnabled and 0.25 or 0.45
	local flingVel = (flatDir * (flingPower * velScale)) + Vector3.new(0, math.clamp(flingPower * 0.035, 16, 130), 0)
	root.AssemblyLinearVelocity = flingVel
	root.AssemblyAngularVelocity = Vector3.new(flingPower * angScale, flingPower * (angScale * 1.3), flingPower * angScale)

	preventFloorClip(char, root)
end

local function applyCarFlingSmooth(char, root, cPart, dt)
	if stealthModeEnabled then
		enforceStealthCollision(char)
	end

	carImpulseCooldown = math.max(0, carImpulseCooldown - dt)
	strafePhase = strafePhase + (dt * (math.min(strafeSpeed, 55) / 5))
	local offsetScale = forwardBackEnabled and math.sin(strafePhase) or 0
	local radialDist = math.clamp(cPart.Size.Magnitude * 0.22 + strafeDistance, 3.8, 9.0)
	local sideVec = cPart.CFrame.RightVector * (offsetScale * 2.5)
	local targetApproach = cPart.Position - (cPart.CFrame.LookVector * radialDist) + sideVec

	local distToTarget = (targetApproach - root.Position).Magnitude
	if distToTarget > 18 then
		root.CFrame = CFrame.new(targetApproach + Vector3.new(0, 1.5, 0), cPart.Position)
		clearVelocities(root)
	elseif carImpulseCooldown <= 0 then
		local dir = (cPart.Position - root.Position)
		if dir.Magnitude > 0.01 then
			dir = dir.Unit
		else
			dir = root.CFrame.LookVector
		end
		local powerScale = math.clamp(flingPower * (stealthModeEnabled and 0.045 or 0.065), 22, 180)
		root.AssemblyLinearVelocity = (dir * powerScale) + Vector3.new(0, math.clamp(flingPower * 0.025, 14, 75), 0)
		root.AssemblyAngularVelocity = Vector3.new(
			math.clamp(flingPower * 0.18, 35, 450),
			math.clamp(flingPower * 0.28, 50, 650),
			math.clamp(flingPower * 0.18, 35, 450)
		)
		carImpulseCooldown = 0.08
	end

	preventFloorClip(char, root)
end

local function applyStableTouchFling(char, root, hum, dt)
	touchPulseCooldown = math.max(0, touchPulseCooldown - dt)
	if isApplyingTouchPulse or touchPulseCooldown > 0 or not root or not root.Parent or not char or not char.Parent then
		return
	end
	isApplyingTouchPulse = true
	touchPulseCooldown = 0.03

	if stealthModeEnabled then
		enforceStealthCollision(char)
	end

	local startCF = root.CFrame
	local moveDir = hum and hum.MoveDirection or Vector3.zero
	local walkSpd = hum and hum.WalkSpeed or 16
	local calmVel = Vector3.new(moveDir.X * walkSpd, math.min(root.AssemblyLinearVelocity.Y, 0), moveDir.Z * walkSpd)

	local horizDir = (moveDir.Magnitude > 0.05) and moveDir.Unit or startCF.LookVector
	local pushHoriz = math.clamp(flingPower * (stealthModeEnabled and 0.09 or 0.14), 28, 220)
	local pushUp = math.clamp(flingPower * 0.03, 10, 65)
	local rotPower = math.clamp(flingPower * (stealthModeEnabled and 0.35 or 0.65), 120, 1400)

	root.AssemblyLinearVelocity = Vector3.new(horizDir.X * pushHoriz, pushUp, horizDir.Z * pushHoriz)
	root.AssemblyAngularVelocity = Vector3.new(rotPower, rotPower * 1.25, rotPower)

	RunService.RenderStepped:Wait()

	if root and root.Parent and char and char.Parent and touchFlingEnabled then
		local driftDist = (root.Position - startCF.Position).Magnitude
		if driftDist > 3.2 then
			root.CFrame = CFrame.new(startCF.Position) * startCF.Rotation
		else
			root.CFrame = CFrame.new(root.Position) * startCF.Rotation
		end
		root.AssemblyLinearVelocity = calmVel
		root.AssemblyAngularVelocity = Vector3.zero
		preventFloorClip(char, root)
	end

	isApplyingTouchPulse = false
end

RunService.Heartbeat:Connect(function(dt)
	local char = LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")

	if not char or not root then
		return
	end

	enforceAntiProtection(char, root)
	updateHumanoidBalance(char)

	if not flingEnabled and not carFlingEnabled and not touchFlingEnabled then
		return
	end

	if flingEnabled then
		local prevTarget = currentCycleTarget
		local tRoot = nil

		if targetMode == "All" or targetMode == "Group" then
			tRoot = getCycleModeTarget(targetMode == "Group")
			if currentCycleTarget ~= prevTarget then
				updateTargetUI()
				if FloatingListContainer.Visible then
					refreshPlayerList()
				end
			end
		else
			if selectedPlayer and not isWhitelisted(selectedPlayer) and selectedPlayer.Character and not isTargetProtected(selectedPlayer, selectedPlayer.Character) then
				local sRoot = selectedPlayer.Character:FindFirstChild("HumanoidRootPart")
				local sHum = selectedPlayer.Character:FindFirstChildOfClass("Humanoid")
				if sRoot and (not sHum or sHum.Health > 0) then
					tRoot = sRoot
				end
			end
		end

		if tRoot then
			applyPlayerFling(char, root, tRoot, dt)
			return
		end
	end

	if carFlingEnabled then
		local cPart = getCarFlingTarget()
		if cPart then
			applyCarFlingSmooth(char, root, cPart, dt)
			return
		end
	end

	local moveDir = hum and hum.MoveDirection or Vector3.zero
	local speed = hum and hum.WalkSpeed or 16
	root.AssemblyLinearVelocity = Vector3.new(moveDir.X * speed, math.min(root.AssemblyLinearVelocity.Y, 0), moveDir.Z * speed)
	root.AssemblyAngularVelocity = Vector3.zero

	if touchFlingEnabled then
		applyStableTouchFling(char, root, hum, dt)
	end

	preventFloorClip(char, root)
end)

syncFeatureButtons()
syncAnimButtons()
if sliderSetters.flingPower then sliderSetters.flingPower(flingPower) end
if sliderSetters.strafeSpeed then sliderSetters.strafeSpeed(strafeSpeed) end
if sliderSetters.strafeDistance then sliderSetters.strafeDistance(strafeDistance) end
if sliderSetters.targetTimeout then sliderSetters.targetTimeout(targetTimeout) end
if animSpeedSetter then animSpeedSetter(animPlaybackSpeed) end
updateTargetUI()
syncTabs()
refreshKeybindTexts()
scanExistingAnimations()
refreshAnimLists()
saveConfigToDisk()
```[cite: 1]

إذا جرّبت أزرار الماوس الجانبية على الماوس حقك، هل اسمها يظهر `SideM4` و`SideM5` أو حابب أضيف إمكانية تعديل الاسم أو إزالة الاختصار بزر لحاله؟