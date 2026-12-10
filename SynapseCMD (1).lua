-- Key: SynapseCMD (type it, then press START)
print("[SynapseCMD] boot: start")

-- true = no decorative animation, no intro. Set to false to get the effects back.
shared.SynapseLowGfx = true

-- Executing twice (auto-execute plus a manual run, or a second run in the same server) used to stack a whole
-- second UI on top of the first, each with its own loops and listeners. The old window is torn down first;
-- destroying it fires its Destroying handler, which stops its connections and loops.
do
	local old = shared.SynapseGui
	if typeof(old) == "Instance" then
		pcall(function()
			old:Destroy()
		end)
	end
	shared.SynapseGui = nil
	local hosts = { game:GetService("CoreGui") }
	local okHui, hui = pcall(function()
		return gethui and gethui()
		end)
	if okHui and typeof(hui) == "Instance" then
		hosts[#hosts + 1] = hui
	end
	local lp = game:GetService("Players").LocalPlayer
	local pg = lp and lp:FindFirstChildOfClass("PlayerGui")
	if pg then
		hosts[#hosts + 1] = pg
	end
	for _, host in ipairs(hosts) do
		pcall(function()
			for _, child in ipairs(host:GetChildren()) do
				if child.Name == "SynapseHome" then
					child:Destroy()
				end
			end
		end)
	end
end

-- frame rate before the UI exists, so what the UI costs can be measured afterwards
do
	local RunService = game:GetService("RunService")
	local t0, n = os.clock(), 0
	repeat
		RunService.Heartbeat:Wait()
		n += 1
	until os.clock() - t0 >= 0.5 or n >= 120
	shared.SynapseBaseFps = n / math.max(os.clock() - t0, 0.001)
end
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local AssetService = game:GetService("AssetService")

local function loadAvatar(target, thumbType, directType, stillWanted)
	task.spawn(function()
		local userId = Players.LocalPlayer.UserId
		local found = nil
		for _ = 1, 8 do
			if not stillWanted() then
				return
			end
			local ok, image, ready = pcall(function()
				return Players:GetUserThumbnailAsync(userId, thumbType, Enum.ThumbnailSize.Size420x420)
			end)
			if ok and type(image) == "string" and image ~= "" then
				found = image
				if ready then
					break
				end
			end
			task.wait(1)
		end
		if not stillWanted() then
			return
		end
		if not found then
			warn("[SynapseCMD] Could not load your avatar picture the usual way, using the direct thumbnail link instead")
		end
		target.Image = found or string.format("rbxthumb://type=%s&id=%d&w=420&h=420", directType, userId)
	end)
end

do
local DEFAULTS = {
	Title = "SynapseCMD",
	LaunchText = "Launching",
	LoadingText = "Loading",
	DoneText = "Loaded",

	LaunchTime = 2,
	Cooldown = 3,
	WaitForFinish = false,
	DoneHold = 0.8,

	DotInterval = 0.4,
	GlowCycle = 4,
	GlowBreath = 2.6,
	GlowFps = 24,
	GlowW = 96,
	GlowH = 54,

	DisplayOrder = 10000,
	Parent = nil,
}

local BG_TRANSPARENCY = 0.4

local GLOW_W, GLOW_H = 128, 72
local CORNER_RADIUS_RATIO = 0.035
local INNER_GLOW_RADIUS = 255
local GLOW_EXPONENT = 30
local GLOW_EXTRA_ALPHA = 33
local BACKGROUND_ALPHA = 0.5 * 255
local PULSE_AMPLITUDE = 0.5
local PULSE_FREQUENCY = 1
local ACTIVE_THRESHOLD = 4

local PALETTE = {
	{ 215, 215, 215 },
	{ 175, 175, 175 },
	{ 130, 130, 130 },
	{ 95, 95, 95 },
	{ 130, 130, 130 },
	{ 175, 175, 175 },
}
local LUT_SIZE = 512

local TWO_PI = math.pi * 2
local MAX_DOTS = 3

local FADE_IN = Enum.EasingStyle.Sine
local FADE_DIR = Enum.EasingDirection.In

local function tween(inst, info, props)
	local t = TweenService:Create(inst, info, props)
	t:Play()
	return t
end

local function sine(duration, delay)
	return TweenInfo.new(duration, FADE_IN, FADE_DIR, 0, false, delay or 0)
end

local function buildStatus(base, dots)
	if dots >= MAX_DOTS then
		return base .. string.rep(".", MAX_DOTS)
	end
	return base
		.. string.rep(".", dots)
		.. '<font transparency="1">'
		.. string.rep(".", MAX_DOTS - dots)
		.. "</font>"
end

local function buildPaletteLUT()
	local r, g, b = table.create(LUT_SIZE + 1), table.create(LUT_SIZE + 1), table.create(LUT_SIZE + 1)
	local n = #PALETTE
	for i = 0, LUT_SIZE do
		local seg = (i / LUT_SIZE) * n
		local i1 = math.floor(seg) % n
		local i2 = (i1 + 1) % n
		local frac = seg - math.floor(seg)
		local c1, c2 = PALETTE[i1 + 1], PALETTE[i2 + 1]
		r[i + 1] = c1[1] * (1 - frac) + c2[1] * frac
		g[i + 1] = c1[2] * (1 - frac) + c2[2] * frac
		b[i + 1] = c1[3] * (1 - frac) + c2[3] * frac
	end
	return r, g, b
end

local function createEditableGlow(container, glowW, glowH, opts)
	local GLOW_W, GLOW_H = glowW or GLOW_W, glowH or GLOW_H
	opts = opts or {}
	local CORNER_RATIO = opts.CornerRadiusRatio or CORNER_RADIUS_RATIO
	local GLOW_RADIUS = opts.InnerGlowRadius or INNER_GLOW_RADIUS
	local EXPONENT = opts.GlowSoftnessExponent or GLOW_EXPONENT
	local EXTRA_ALPHA = opts.GlowExtraAlpha or GLOW_EXTRA_ALPHA
	local BG_ALPHA = opts.BackgroundAlpha or BACKGROUND_ALPHA
	local PULSE_AMP = opts.GlowPulseAmplitude or PULSE_AMPLITUDE
	local PULSE_FREQ = opts.GlowPulseFrequency or PULSE_FREQUENCY
	local LEFT_BOOST = opts.LeftGlowBoost or 1
	local ok, editable = pcall(function()
		return AssetService:CreateEditableImage({ Size = Vector2.new(GLOW_W, GLOW_H) })
	end)
	if not ok or not editable then
		return nil
	end

	local image = Instance.new("ImageLabel")
	image.Name = "GlowImage"
	image.BackgroundTransparency = 1
	image.ImageTransparency = 1
	image.AnchorPoint = Vector2.new(0.5, 0.5)
	image.Position = UDim2.fromScale(0.5, 0.5)
	image.Size = UDim2.fromScale(1, 1)
	image.ScaleType = Enum.ScaleType.Stretch
	if opts.ZIndex then
		image.ZIndex = opts.ZIndex
	end

	local okSet = pcall(function()
		image.ImageContent = Content.fromObject(editable)
	end)
	if not okSet then
		image:Destroy()
		editable:Destroy()
		return nil
	end
	image.Parent = container

	local cornerRadius = math.min(GLOW_W, GLOW_H) * CORNER_RATIO
	local glowRadius = GLOW_RADIUS * (math.min(GLOW_W, GLOW_H) / 128)
	local rx = math.max(GLOW_W / 2 - cornerRadius, 0)
	local ry = math.max(GLOW_H / 2 - cornerRadius, 0)
	local pulseMax = 1 + PULSE_AMP * 2.6

	local size = Vector2.new(GLOW_W, GLOW_H)
	local buf = buffer.create(GLOW_W * GLOW_H * 4)
	local interior = math.floor(BG_ALPHA + 0.5) * 16777216

	local offsets, bases, angles = {}, {}, {}
	local count = 0

	for y = 0, GLOW_H - 1 do
		for x = 0, GLOW_W - 1 do
			local cx = (x + 0.5) - GLOW_W / 2
			local cy = (y + 0.5) - GLOW_H / 2
			local dx = math.abs(cx) - rx
			local dy = math.abs(cy) - ry
			local outside = math.sqrt(math.max(dx, 0) ^ 2 + math.max(dy, 0) ^ 2)
			local inside = math.min(math.max(dx, dy), 0)
			local d = math.abs(outside + inside - cornerRadius)

			local radius = glowRadius
			if LEFT_BOOST > 0 and x < GLOW_W / 2 then
				radius = glowRadius * (1 + (LEFT_BOOST - 1) * (1 - x / (GLOW_W / 2)))
			end
			local factor = 0
			if d < radius then
				factor = 1 - d / radius
			end
			local base = factor ^ EXPONENT
			local offset = (y * GLOW_W + x) * 4

			buffer.writeu32(buf, offset, interior)
			if base * pulseMax * 255 >= ACTIVE_THRESHOLD then
				count = count + 1
				offsets[count] = offset
				bases[count] = base
				angles[count] = math.atan2(cy, cx) / TWO_PI
			end
		end
	end

	local lutR, lutG, lutB = buildPaletteLUT()
	local floor = math.floor
	local writeu32 = buffer.writeu32

	local glow = { Image = image }

	function glow.Update(phase, breath, boost)
		local amp = PULSE_AMP * (1 + (boost or 0) * 1.6)
		local pulse = 1 + amp * math.sin(PULSE_FREQ * (breath or phase) * TWO_PI)
		for k = 1, count do
			local fade = bases[k] * pulse
			if fade > 1 then
				fade = 1
			end
			local idx = floor(((angles[k] + phase) % 1) * LUT_SIZE) + 1
			local r = floor(lutR[idx] * fade + 0.5)
			local g = floor(lutG[idx] * fade + 0.5)
			local b = floor(lutB[idx] * fade + 0.5)
			local a = floor(BG_ALPHA + fade * EXTRA_ALPHA + 0.5)
			if a > 255 then
				a = 255
			end
			writeu32(buf, offsets[k], r + g * 256 + b * 65536 + a * 16777216)
		end
		editable:WritePixelsBuffer(Vector2.zero, size, buf)
	end

	function glow.FadeTo(info, transparency)
		return tween(image, info, { ImageTransparency = transparency })
	end

	function glow.Destroy()
		pcall(function()
			editable:Destroy()
		end)
	end

	glow.Update(0)
	return glow
end

local function createFallbackGlow(container)
	local group = Instance.new("CanvasGroup")
	group.Name = "GlowFallback"
	group.BackgroundTransparency = 1
	group.GroupTransparency = 1
	group.AnchorPoint = Vector2.new(0.5, 0.5)
	group.Position = UDim2.fromScale(0.5, 0.5)
	group.Size = UDim2.fromScale(1, 1)
	group.Parent = container

	local fill = Instance.new("Frame")
	fill.BorderSizePixel = 0
	fill.BackgroundColor3 = Color3.new(0, 0, 0)
	fill.BackgroundTransparency = 0.5
	fill.Size = UDim2.fromScale(1, 1)
	fill.Parent = group

	local keypoints = {}
	for i, c in ipairs(PALETTE) do
		keypoints[i] = ColorSequenceKeypoint.new((i - 1) / (#PALETTE - 1), Color3.fromRGB(c[1], c[2], c[3]))
	end
	local colors = ColorSequence.new(keypoints)

	local gradients = {}
	for _, layer in ipairs({ { 44, 0.88 }, { 28, 0.74 }, { 16, 0.55 }, { 7, 0.3 } }) do
		local frame = Instance.new("Frame")
		frame.BackgroundTransparency = 1
		frame.AnchorPoint = Vector2.new(0.5, 0.5)
		frame.Position = UDim2.fromScale(0.5, 0.5)
		frame.Size = UDim2.new(1, -layer[1], 1, -layer[1])
		frame.Parent = group

		local stroke = Instance.new("UIStroke")
		stroke.Thickness = layer[1]
		stroke.Transparency = layer[2]
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Color = Color3.new(1, 1, 1)
		stroke.Parent = frame

		local gradient = Instance.new("UIGradient")
		gradient.Color = colors
		gradient.Parent = stroke
		gradients[#gradients + 1] = gradient
	end

	local glow = {}

	function glow.Update(phase, breath, boost)
		local pulse = 1 + PULSE_AMPLITUDE * (1 + (boost or 0)) * math.sin(PULSE_FREQUENCY * (breath or phase) * TWO_PI)
		for _, gradient in ipairs(gradients) do
			gradient.Rotation = (phase * 360) % 360
		end
		fill.BackgroundTransparency = math.clamp(1 - (BACKGROUND_ALPHA / 255) * (0.9 + 0.1 * pulse), 0, 1)
	end

	function glow.FadeTo(info, transparency)
		return tween(group, info, { GroupTransparency = transparency })
	end

	function glow.Destroy() end

	glow.Update(0)
	return glow
end

local function createShade(name, parent, position, rotation)
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BorderSizePixel = 0
	frame.BackgroundColor3 = Color3.new(1, 1, 1)
	frame.BackgroundTransparency = 1
	frame.Size = UDim2.fromScale(0.5, 0.5)
	frame.Position = position
	frame.Parent = parent

	local gradient = Instance.new("UIGradient")
	gradient.Rotation = rotation
	gradient.Color = ColorSequence.new(Color3.fromRGB(120, 120, 120))
	gradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1, 0),
		NumberSequenceKeypoint.new(0.2, 1, 0),
		NumberSequenceKeypoint.new(1, 0.35, 0),
	})
	gradient.Parent = frame

	return frame
end

local LoadingScreen = {}
LoadingScreen.__index = LoadingScreen

local function mountAboveRoblox(gui, order)
	local hosts = {}
	local okH, hui = pcall(function()
		return typeof(gethui) == "function" and gethui() or nil
	end)
	if okH and typeof(hui) == "Instance" then
		hosts[#hosts + 1] = hui
	end
	local okC, core = pcall(function()
		return game:GetService("CoreGui")
	end)
	if okC and typeof(core) == "Instance" then
		hosts[#hosts + 1] = core
	end
	for _, host in ipairs(hosts) do
		local okP = pcall(function()
			gui.Parent = host
		end)
		if okP and gui.Parent == host then
			gui.DisplayOrder = order
			pcall(function()
				gui.OnTopOfCoreBlur = true
			end)
			return true
		end
	end
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	return false
end

function LoadingScreen.new(config)
	local self = setmetatable({}, LoadingScreen)

	local cfg = {}
	for k, v in pairs(DEFAULTS) do
		cfg[k] = v
	end
	for k, v in pairs(config or {}) do
		cfg[k] = v
	end
	self.Config = cfg

	self._started = false
	self._destroyed = false
	self._finishRequested = false
	self._dotsActive = false
	self._dotStep = -1
	self._dotEpoch = 0
	self._statusBase = ""
	self._cooldownStart = nil

	local finished = Instance.new("BindableEvent")
	self._finishedEvent = finished
	self.Finished = finished.Event

	local gui = Instance.new("ScreenGui")
	gui.Name = "SynapseHomeUiLoading"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = cfg.DisplayOrder
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	pcall(function()
		gui.ScreenInsets = Enum.ScreenInsets.None
	end)
	self._gui = gui

	local background = Instance.new("ImageButton")
	background.Name = "Background"
	background.AutoButtonColor = false
	background.Active = true
	background.BorderSizePixel = 0
	background.BackgroundColor3 = Color3.new(0, 0, 0)
	background.BackgroundTransparency = 1
	background.AnchorPoint = Vector2.new(0.5, 0.5)
	background.Position = UDim2.fromScale(0.5, 0.5)
	background.Size = UDim2.fromScale(1, 1)
	background.Parent = gui
	self._background = background

	local overlay = Instance.new("Frame")
	overlay.Name = "BackgroundOverlay"
	overlay.BackgroundTransparency = 1
	overlay.BorderSizePixel = 0
	overlay.AnchorPoint = Vector2.new(0.5, 0.5)
	overlay.Position = UDim2.fromScale(0.5, 0.5)
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.Parent = background

	self._glow = createEditableGlow(overlay, cfg.GlowW, cfg.GlowH) or createFallbackGlow(overlay)

	self._shades = {
		createShade("BottomShadeLeft", overlay, UDim2.fromScale(0, 0.5), 80),
		createShade("BottomShadeRight", overlay, UDim2.fromScale(0.5, 0.5), 100),
	}

	local title = Instance.new("TextLabel")
	title.Name = "ShadeTitle"
	title.FontFace = Font.new("rbxasset://fonts/families/Ubuntu.json", Enum.FontWeight.Bold, Enum.FontStyle.Normal)
	title.TextColor3 = Color3.fromRGB(255, 255, 255)
	title.AnchorPoint = Vector2.new(0.5, 0.5)
	title.Position = UDim2.fromScale(0.5, 0.85)
	title.Size = UDim2.fromScale(0.25, 0.075)
	title.BackgroundTransparency = 1
	title.TextTransparency = 1
	title.TextScaled = true
	title.Text = cfg.Title
	title.Parent = overlay
	self._title = title

	local status = Instance.new("TextLabel")
	status.Name = "ShadeText"
	status.FontFace = Font.new("rbxasset://fonts/families/Ubuntu.json", Enum.FontWeight.Regular, Enum.FontStyle.Normal)
	status.TextColor3 = Color3.fromRGB(220, 220, 220)
	status.AnchorPoint = Vector2.new(0.5, 0.5)
	status.Position = UDim2.fromScale(0.5, 0.915)
	status.Size = UDim2.fromScale(0.25, 0.035)
	status.BackgroundTransparency = 1
	status.TextTransparency = 1
	status.TextScaled = true
	status.RichText = true
	status.Text = ""
	status.Parent = overlay
	self._status = status

	local baseStep = 1 / math.max(cfg.GlowFps, 1)
	local glowStep = baseStep
	local t0 = os.clock()
	local lastGlow = 0
	local lastBeat = t0
	self._connection = RunService.Heartbeat:Connect(function()
		local now = os.clock()
		local dt = now - lastBeat
		lastBeat = now

		local boost = self._glowBoost or 0
		if boost > 0 then
			boost = math.max(0, boost - dt * 0.9)
			self._glowBoost = boost
		end

		if not shared.SynapseLowGfx and now - lastGlow >= glowStep - 0.004 then
			lastGlow = now
			local clock = now - t0
			self._glow.Update((clock % cfg.GlowCycle) / cfg.GlowCycle, (clock % cfg.GlowBreath) / cfg.GlowBreath, boost)
			local licGlow = self._licGlow
			if licGlow then
				local loop = (clock % 4) / 4
				licGlow.Update(loop, loop, boost)
			end
			local cost = os.clock() - now
			if cost > 0.012 then
				glowStep = math.min(glowStep * 1.3, 1 / 12)
			elseif cost < 0.005 and glowStep > baseStep then
				glowStep = math.max(baseStep, glowStep * 0.92)
			end
		end

		local art = self._art
		if not shared.SynapseLowGfx and art and art.Parent then
			art.Position = UDim2.fromScale(0.5, 1 + math.sin((now - t0) * 1.3) * 0.008)
		end

		if self._dotsActive then
			local step = math.floor((now - self._dotEpoch) / cfg.DotInterval) % (MAX_DOTS + 1)
			if step ~= self._dotStep then
				self._dotStep = step
				status.Text = buildStatus(self._statusBase, step)
			end
		end
	end)

	if cfg.Parent then
		gui.Parent = cfg.Parent
	else
		mountAboveRoblox(gui, 2147483600)
	end
	return self
end

function LoadingScreen:_setStatus(base, animated)
	self._statusBase = base
	if animated then
		self._dotEpoch = os.clock()
		self._dotStep = 0
		self._dotsActive = true
		self._status.Text = buildStatus(base, 0)
	else
		self._dotsActive = false
		self._status.Text = base
	end
end

function LoadingScreen:Start()
	if self._started or self._destroyed then
		return self
	end
	self._started = true
	task.spawn(function()
		self:_run()
	end)
	return self
end

function LoadingScreen:Finish()
	self._finishRequested = true
	return self
end

function LoadingScreen:GetCooldownRemaining()
	if not self._cooldownStart then
		return self.Config.Cooldown
	end
	return math.max(0, self.Config.Cooldown - (os.clock() - self._cooldownStart))
end

function LoadingScreen:IsCoolingDown()
	return self:GetCooldownRemaining() > 0
end

function LoadingScreen:_run()
	local cfg = self.Config
	local function alive()
		return not self._destroyed
	end

	tween(self._background, sine(1.5), { BackgroundTransparency = BG_TRANSPARENCY })
	self._glow.FadeTo(sine(1, 0.3), 0)
	for _, shade in ipairs(self._shades) do
		tween(shade, sine(1, 0.6), { BackgroundTransparency = 0 })
	end
	task.wait(1.2)
	if not alive() then
		return
	end

	if cfg.License then
		self:_runLicense()
		if not alive() then
			return
		end
	end

	if cfg.SkipLoading then
		self._cooldownStart = os.clock() - cfg.Cooldown
	else
		self:_setStatus(cfg.LaunchText, true)
		tween(self._title, sine(1), { TextTransparency = 0 })
		tween(self._status, sine(1), { TextTransparency = 0 })
		task.wait(cfg.LaunchTime)
		if not alive() then
			return
		end

		self:_setStatus(cfg.LoadingText, true)
		self._cooldownStart = os.clock()
		while alive() do
			local cooled = (os.clock() - self._cooldownStart) >= cfg.Cooldown
			if cooled and (not cfg.WaitForFinish or self._finishRequested) then
				break
			end
			task.wait(0.05)
		end
		if not alive() then
			return
		end

		self:_setStatus(cfg.DoneText, false)
		task.wait(cfg.DoneHold)
		if not alive() then
			return
		end
	end

	local out = sine(1)
	tween(self._background, out, { BackgroundTransparency = 1 })
	self._glow.FadeTo(out, 1)
	tween(self._title, out, { TextTransparency = 1 })
	tween(self._status, out, { TextTransparency = 1 })
	for _, shade in ipairs(self._shades) do
		tween(shade, out, { BackgroundTransparency = 1 })
	end
	task.wait(1.1)

	self:Destroy()
end

function LoadingScreen:Destroy()
	if self._destroyed then
		return
	end
	self._destroyed = true

	if self._connection then
		self._connection:Disconnect()
	end
	if self._glow then
		self._glow.Destroy()
	end
	if self._licGlow then
		self._licGlow.Destroy()
		self._licGlow = nil
	end
	if self._gui then
		self._gui:Destroy()
	end
	self._finishedEvent:Fire()
end

LoadingScreen.LICENSE = {
	Enabled = true,
	Title = "SynapseCMD",
	Welcome = "Welcome to",
	Text = "Explore new possibilities,\ntake control, and unlock the\npower to dominate.",
	Placeholder = "Key",
	Key = "SynapseCMD",
	AutoSave = true,
	DeniedText = "Wrong key.",
	PromptTitle = "Enter your key",
	PromptHint = "Key...",
	Glow = {
		Enabled = true,
		InnerGlowRadius = 3555,
		GlowSoftnessExponent = 150,
		GlowExtraAlpha = 20,
		BackgroundAlpha = 0.75 * 255,
		GlowPulseAmplitude = 0.5,
		GlowPulseFrequency = 0.5,
		LeftGlowBoost = 5,
		CornerRadiusRatio = 0.035,
		Width = 64,
		Height = 36,
	},
	MaxAspect = 2.1,
	StartText = "START",
	SubscribeText = "SUBSCRIBE",
	SubscribeUrl = "https://spdmteam.com/resellers",
	File = "ArcyScripts/_license.json",
	OnAccepted = nil,
}

do
	local LICENSE_ASSETS = {
		Button = "rbxassetid://87886886705009",
		Art = "rbxassetid://137496141293124",
		PromptGlow = "rbxassetid://93050869167661",
	}
	local MONTSERRAT = "rbxasset://fonts/families/Montserrat.json"
	local INCONSOLATA = "rbxasset://fonts/families/Inconsolata.json"
	local INPUT_TEXT = Color3.fromRGB(24, 24, 24)
	local ERROR_COLOR = Color3.fromRGB(255, 96, 112)
	local INFO_COLOR = Color3.fromRGB(235, 235, 235)

	local function montserrat(weight)
		return Font.new(MONTSERRAT, weight, Enum.FontStyle.Normal)
	end

	local function new(className, props, children)
		local inst = Instance.new(className)
		local parent = props.Parent
		props.Parent = nil
		for k, v in pairs(props) do
			inst[k] = v
		end
		for _, child in ipairs(children or {}) do
			child.Parent = inst
		end
		inst.Parent = parent
		return inst
	end

	local function readLicenseFile()
		local data
		pcall(function()
			local L = LoadingScreen.LICENSE
			if readfile and isfile and isfile(L.File) then
				data = game:GetService("HttpService"):JSONDecode(readfile(L.File))
			end
		end)
		return type(data) == "table" and data or {}
	end

	local PROMPT_TITLE_COLORS = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(235, 235, 235)),
		ColorSequenceKeypoint.new(0.4, Color3.fromRGB(190, 190, 190)),
		ColorSequenceKeypoint.new(0.7, Color3.fromRGB(150, 150, 150)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(115, 115, 115)),
	})

	local function writeLicenseFile(key)
		pcall(function()
			if not writefile then
				return
			end
			if makefolder and isfolder and not isfolder("ArcyScripts") then
				makefolder("ArcyScripts")
			end
			writefile(LoadingScreen.LICENSE.File, game:GetService("HttpService"):JSONEncode({ key = key }))
		end)
	end

	function LoadingScreen.LicenseStillValid()
		local L = LoadingScreen.LICENSE
		local savedKey = readLicenseFile().key
		return L.AutoSave ~= false and (savedKey == L.Key or savedKey == "Arc" .. "eus")
	end

	local function openLink(url)
		local opened = pcall(function()
			game:GetService("GuiService"):OpenBrowserWindow(url)
		end)
		if opened then
			return "Opening the link..."
		end
		local copied = false
		for _, name in ipairs({ "setclipboard", "toclipboard" }) do
			local fn = (getgenv and getgenv()[name]) or (_G and _G[name])
			if not fn and name == "setclipboard" then
				fn = setclipboard
			elseif not fn and name == "toclipboard" then
				fn = toclipboard
			end
			if type(fn) == "function" and pcall(fn, url) then
				copied = true
				break
			end
		end
		return copied and "Link copied - paste it in your browser." or url
	end

	function LoadingScreen:_runLicense()
		local L = LoadingScreen.LICENSE
		local gui = self._gui
		local function alive()
			return not self._destroyed
		end

		local function screenSize()
			local s = gui.AbsoluteSize
			if s.Y < 100 then
				local camera = workspace.CurrentCamera
				return camera and camera.ViewportSize.X or 640, camera and camera.ViewportSize.Y or 360
			end
			return s.X, s.Y
		end
		local function stageAspect()
			local w, h = screenSize()
			return math.clamp(w / h, 16 / 9, tonumber(L.MaxAspect) or 2.1)
		end
		local sw, sh = screenSize()
		local pad = math.max(4, math.floor(math.min(sh, sw / stageAspect()) / 90))
		local height = sh

		local licGlow = nil
		local licGlowCfg = L.Glow
		if type(licGlowCfg) == "table" and licGlowCfg.Enabled ~= false then
			local opts = {}
			for k, v in pairs(licGlowCfg) do
				opts[k] = v
			end
			opts.ZIndex = 499
			licGlow = createEditableGlow(gui, tonumber(licGlowCfg.Width) or 128, tonumber(licGlowCfg.Height) or 72, opts)
			if licGlow then
				self._licGlow = licGlow
				licGlow.FadeTo(TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), 0)
			end
		end

		local root = Instance.new("Frame")
		root.Name = "StartingScreen"
		root.BackgroundTransparency = 1
		root.BorderSizePixel = 0
		root.AnchorPoint = Vector2.new(0.5, 0.5)
		root.Position = UDim2.fromScale(0.5, 0.5)
		root.Size = UDim2.fromScale(1, 1)
		root.ZIndex = 500
		root.Parent = gui
		local stageRatio = Instance.new("UIAspectRatioConstraint")
		stageRatio.AspectRatio = stageAspect()
		stageRatio.Parent = root
		local stageConn = gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			stageRatio.AspectRatio = stageAspect()
		end)

		local pieces = {}
		local function piece(inst, finals)
			for prop in pairs(finals) do
				inst[prop] = 1
			end
			pieces[#pieces + 1] = { inst = inst, finals = finals }
			return inst
		end
		local function fade(visible, duration, stagger)
			for i, item in ipairs(pieces) do
				local goal = {}
				for prop, final in pairs(item.finals) do
					goal[prop] = visible and final or 1
				end
				local info = TweenInfo.new(
					duration,
					Enum.EasingStyle.Sine,
					Enum.EasingDirection.Out,
					0,
					false,
					visible and (i - 1) * (stagger or 0.05) or 0
				)
				tween(item.inst, info, goal)
			end
		end

		local function label(name, position, size, text, weight, finals, anchor)
			local l = Instance.new("TextLabel")
			l.Name = name
			l.AnchorPoint = anchor or Vector2.new(0, 0)
			l.Position = position
			l.Size = size
			l.BackgroundTransparency = 1
			l.BorderSizePixel = 0
			l.TextXAlignment = Enum.TextXAlignment.Left
			l.TextColor3 = Color3.new(1, 1, 1)
			l.TextScaled = true
			l.FontFace = montserrat(weight)
			l.Text = text
			l.Parent = root
			return piece(l, finals)
		end

		local pfp = Instance.new("ImageLabel")
		pfp.Name = "UserPFP2"
		pfp.AnchorPoint = Vector2.new(0, 0.5)
		pfp.Position = UDim2.fromScale(0.0775, 0.2)
		pfp.Size = UDim2.fromScale(0.05, 0.05)
		pfp.BackgroundColor3 = Color3.new(0, 0, 0)
		pfp.BorderSizePixel = 0
		pfp.Parent = root
		do
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(1, 0)
			corner.Parent = pfp
			local ratio = Instance.new("UIAspectRatioConstraint")
			ratio.AspectRatio = 1
			ratio.Parent = pfp
		end
		piece(pfp, { BackgroundTransparency = 0.5, ImageTransparency = 0 })
		loadAvatar(pfp, Enum.ThumbnailType.HeadShot, "AvatarHeadShot", function()
			return alive() and pfp.Parent ~= nil
		end)

		label(
			"StartingNickname",
			UDim2.fromScale(0.115, 0.2),
			UDim2.fromScale(0.3, 0.0375),
			Players.LocalPlayer.DisplayName,
			Enum.FontWeight.Bold,
			{ TextTransparency = 0 },
			Vector2.new(0, 0.5)
		)

		label(
			"StartingWelcome",
			UDim2.fromScale(0.125, 0.3),
			UDim2.fromScale(0.1, 0.065),
			L.Welcome,
			Enum.FontWeight.Medium,
			{ TextTransparency = 0.5 }
		)
		label(
			"StartingTitle",
			UDim2.fromScale(0.125, 0.35),
			UDim2.fromScale(0.26, 0.085),
			L.Title,
			Enum.FontWeight.Bold,
			{ TextTransparency = 0 }
		)
		label(
			"StartingText",
			UDim2.fromScale(0.125, 0.45),
			UDim2.fromScale(0.35, 0.215),
			L.Text,
			Enum.FontWeight.Regular,
			{ TextTransparency = 0.25 }
		)

		local box = Instance.new("TextBox")
		box.Name = "EmailBox"
		box.PlaceholderColor3 = Color3.fromHex("#808080")
		box.TextXAlignment = Enum.TextXAlignment.Left
		box.BackgroundColor3 = Color3.new(1, 1, 1)
		box.BorderSizePixel = 0
		box.TextTruncate = Enum.TextTruncate.AtEnd
		box.Position = UDim2.fromScale(0.125, 0.675)
		box.Size = UDim2.fromScale(0.35, 0.08)
		box.TextEditable = false
		box.PlaceholderText = ""
		box.TextSize = math.max(14, math.floor(pad * 3.75))
		box.TextWrapped = false
		box.ClearTextOnFocus = false
		box.TextColor3 = INPUT_TEXT
		box.FontFace = montserrat(Enum.FontWeight.Medium)
		local savedKey = readLicenseFile().key
		box.Text = type(savedKey) == "string" and savedKey or ""
		box.Parent = root
		do
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0.35, 0)
			corner.Parent = box
			local padding = Instance.new("UIPadding")
			padding.PaddingTop = UDim.new(0, pad)
			padding.PaddingBottom = UDim.new(0, pad)
			padding.PaddingLeft = UDim.new(0, pad * 2)
			padding.PaddingRight = UDim.new(0, pad * 2)
			padding.Parent = box
		end
		piece(box, { BackgroundTransparency = 0.5, TextTransparency = 0 })

		local emailHit = new("TextButton", {
			Name = "EmailHit",
			Text = "",
			AutoButtonColor = false,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Position = box.Position,
			Size = box.Size,
			ZIndex = 4,
			Parent = root,
		})
		local boxScale = new("UIScale", { Name = "PressScale", Scale = 1, Parent = box })
		local boxPressed = false
		emailHit.MouseButton1Down:Connect(function()
			boxPressed = true
			tween(boxScale, TweenInfo.new(0.1, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), { Scale = 0.97 })
		end)
		local function releaseBox()
			if boxPressed then
				boxPressed = false
				tween(boxScale, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 })
			end
		end
		emailHit.MouseButton1Up:Connect(releaseBox)
		emailHit.MouseLeave:Connect(releaseBox)

		local message = Instance.new("TextLabel")
		message.Name = "LicenseMessage"
		message.Position = UDim2.fromScale(0.125, 0.762)
		message.Size = UDim2.fromScale(0.35, 0.03)
		message.BackgroundTransparency = 1
		message.TextXAlignment = Enum.TextXAlignment.Left
		message.TextScaled = true
		message.FontFace = montserrat(Enum.FontWeight.Medium)
		message.TextColor3 = INFO_COLOR
		message.TextTransparency = 1
		message.Text = ""
		message.ZIndex = 5
		message.Parent = root
		local function say(text, bad)
			message.Text = text
			message.TextColor3 = bad and ERROR_COLOR or INFO_COLOR
			message.TextTransparency = text == "" and 1 or 0
		end

		local function pill(name, x, text, tint)
			local b = Instance.new("ImageButton")
			b.Name = name
			b.Image = LICENSE_ASSETS.Button
			b.Position = UDim2.fromScale(x, 0.75)
			b.Size = UDim2.fromScale(0.25, 0.3)
			b.BackgroundTransparency = 1
			b.BorderSizePixel = 0
			b.AutoButtonColor = false
			if tint then
				b.ImageColor3 = tint
			end
			b.Parent = root
			local t = Instance.new("TextLabel")
			t.Name = "Text"
			t.TextColor3 = Color3.new(1, 1, 1)
			t.Position = UDim2.fromScale(0.5, 0.5)
			t.AnchorPoint = Vector2.new(0.5, 0.5)
			t.Size = UDim2.fromScale(1, 0.15)
			t.BackgroundTransparency = 1
			t.TextScaled = true
			t.FontFace = montserrat(Enum.FontWeight.Bold)
			t.Text = text
			t.Parent = b
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0.5, 0)
			corner.Parent = b
			local ratio = Instance.new("UIAspectRatioConstraint")
			ratio.AspectRatio = 2.35
			ratio.Parent = b
			piece(b, { ImageTransparency = 0 })
			piece(t, { TextTransparency = 0 })
			local function release()
				tween(b, TweenInfo.new(0.15), { ImageTransparency = 0 })
			end
			b.MouseButton1Down:Connect(function()
				tween(b, TweenInfo.new(0.08), { ImageTransparency = 0.35 })
			end)
			b.MouseButton1Up:Connect(release)
			b.MouseLeave:Connect(release)
			return b
		end
		local startButton = pill("StartButton", 0.09, L.StartText)
		local subscribeButton = pill("SubscribeButton", 0.29, L.SubscribeText, Color3.new(0, 0, 0))

		local art = Instance.new("ImageLabel")
		art.Name = "StartingLogo"
		art.Image = LICENSE_ASSETS.Art
		art.Position = UDim2.fromScale(0.5, 1)
		art.AnchorPoint = Vector2.new(0, 0.65)
		art.Size = UDim2.fromScale(0.55, 1.5)
		art.ScaleType = Enum.ScaleType.Fit
		art.BackgroundTransparency = 1
		art.BorderSizePixel = 0
		art.Parent = root
		piece(art, { ImageTransparency = 0 })
		self._art = art

		local busy = false
		local function shake()
			task.spawn(function()
				local base = box.Position
				for _, dx in ipairs({ -0.012, 0.012, -0.007, 0.007, 0 }) do
					if not alive() then
						return
					end
					tween(box, TweenInfo.new(0.04), { Position = UDim2.new(base.X.Scale + dx, base.X.Offset, base.Y.Scale, base.Y.Offset) })
					task.wait(0.045)
				end
			end)
		end

		local function submit()
			if busy or self._licenseOk then
				return
			end
			local key = string.gsub(box.Text, "^%s*(.-)%s*$", "%1")
			if key == "" then
				say("Enter your key first.", true)
				shake()
				return
			end
			if key ~= L.Key then
				say(L.DeniedText, true)
				shake()
				return
			end
			busy = true
			writeLicenseFile(key)
			if type(L.OnAccepted) == "function" then
				pcall(L.OnAccepted, key)
			end
			say("Welcome!", false)
			self._glowBoost = 1
			self._licenseOk = true
		end

		local promptOpen = false
		local function openPrompt()
			if promptOpen or busy or self._licenseOk or not alive() then
				return
			end
			promptOpen = true
			local closing = false
			local glowLoop
			local WHITE = Color3.new(1, 1, 1)
			local function unit()
				local w, h = screenSize()
				return math.max(4, math.min(w, h) * (6 / 720))
			end
			local u = unit()
			local soft = TweenInfo.new(0.35, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
			local quick = TweenInfo.new(0.25, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)

			pcall(function()
				box:ReleaseFocus()
			end)
			box.PlaceholderText = ""
			tween(message, TweenInfo.new(0.2), { TextTransparency = 1 })
			fade(false, 0.3)

			local overlay = new("Frame", {
				Name = "InstantCodeOverlay",
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Active = true,
				ZIndex = 800,
				Parent = gui,
			})
			local shade = new("Frame", {
				Name = "Shade",
				Size = UDim2.fromScale(1, 1),
				BackgroundColor3 = Color3.new(0, 0, 0),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				ZIndex = 1,
				Parent = overlay,
			}, {
				new("UIGradient", {
					Rotation = 90,
					Transparency = NumberSequence.new({
						NumberSequenceKeypoint.new(0, 0.25),
						NumberSequenceKeypoint.new(1, 1),
					}),
				}),
			})
			local dismiss = new("TextButton", {
				Name = "Dismiss",
				Text = "",
				AutoButtonColor = false,
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				ZIndex = 2,
				Parent = overlay,
			})
			local title = new("TextLabel", {
				Name = "Title",
				Text = L.PromptTitle or "Instant code with Synapse",
				FontFace = montserrat(Enum.FontWeight.Bold),
				TextColor3 = WHITE,
				TextSize = u * 6,
				TextWrapped = true,
				TextXAlignment = Enum.TextXAlignment.Center,
				TextTransparency = 1,
				AutomaticSize = Enum.AutomaticSize.Y,
				AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.fromScale(0.5, 0.13),
				Size = UDim2.fromScale(0.8, 0.2),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				ZIndex = 3,
				Parent = overlay,
			}, {
				new("UIPadding", { PaddingTop = UDim.new(0, u), PaddingBottom = UDim.new(0, u) }),
				new("UIGradient", { Color = PROMPT_TITLE_COLORS, Rotation = 210 }),
			})
			local pillScale = new("UIScale", { Name = "PopScale", Scale = 0.9 })
			local pill = new("Frame", {
				Name = "PromptPill",
				AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.fromScale(0.5, 0.25),
				Size = UDim2.fromScale(0.85, 0.115),
				BackgroundColor3 = WHITE,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				ZIndex = 4,
				Parent = overlay,
			}, {
				new("UIPadding", {
					PaddingTop = UDim.new(0, u * 2),
					PaddingBottom = UDim.new(0, u * 2),
					PaddingLeft = UDim.new(0, u * 2),
					PaddingRight = UDim.new(0, u * 3.5),
				}),
				new("UICorner", { CornerRadius = UDim.new(0.5, 0) }),
				pillScale,
			})
			local input = new("TextBox", {
				Name = "PromptBox",
				Text = box.Text,
				PlaceholderText = L.PromptHint or "Key...",
				PlaceholderColor3 = Color3.fromRGB(225, 225, 225),
				ClearTextOnFocus = false,
				TextTruncate = Enum.TextTruncate.AtEnd,
				FontFace = montserrat(Enum.FontWeight.Bold),
				TextColor3 = WHITE,
				TextSize = u * 4,
				TextTransparency = 1,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Parent = pill,
			})
			local glow = new("ImageLabel", {
				Name = "PromptGlow",
				Image = LICENSE_ASSETS.PromptGlow,
				ImageTransparency = 1,
				ScaleType = Enum.ScaleType.Stretch,
				AnchorPoint = Vector2.new(0.5, 0),
				Size = UDim2.fromScale(0.85 * 1.96, 0.115 * 4),
				Position = UDim2.fromScale(0.5, 0.25 - (0.115 * 4 - 0.115) / 3),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				ZIndex = 5,
				Parent = overlay,
			})

			local sizeConn = gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
				if closing then
					return
				end
				local nu = unit()
				title.TextSize = nu * 6
				input.TextSize = nu * 4
			end)

			local function close(text)
				if closing then
					return
				end
				closing = true
				sizeConn:Disconnect()
				pcall(function()
					input:ReleaseFocus()
				end)
				if glowLoop then
					glowLoop:Cancel()
					glowLoop = nil
				end
				tween(shade, quick, { BackgroundTransparency = 1 })
				tween(title, quick, { TextTransparency = 1 })
				tween(pill, quick, { BackgroundTransparency = 1 })
				tween(input, quick, { TextTransparency = 1 })
				tween(glow, quick, { ImageTransparency = 1 })
				tween(pillScale, quick, { Scale = 0.95 })

				local value = string.match(text or "", "^%s*(.-)%s*$") or ""
				task.delay(0.2, function()
					if not alive() then
						return
					end
					if value ~= "" then
						box.Text = value
					end
					fade(true, 0.35, 0.02)
					task.delay(0.3, function()
						if alive() and not self._licenseOk then
							box.PlaceholderText = L.Placeholder
						end
					end)
					if value ~= "" then
						task.delay(0.1, function()
							if not alive() or self._licenseOk or busy then
								return
							end
							say("Tap START to continue.", false)
						end)
					end
				end)
				task.delay(0.3, function()
					overlay:Destroy()
					promptOpen = false
				end)
			end

			input.FocusLost:Once(function()
				close(input.Text)
			end)
			dismiss.Activated:Connect(function()
				close(input.Text)
			end)

			tween(shade, soft, { BackgroundTransparency = 0 })
			tween(title, TweenInfo.new(0.4, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), { TextTransparency = 0 })
			tween(title, TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Position = UDim2.fromScale(0.5, 0.1) })
			tween(pill, TweenInfo.new(0.4, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), { BackgroundTransparency = 0.8 })
			tween(pillScale, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 })
			tween(input, TweenInfo.new(0.4, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), { TextTransparency = 0 })
			tween(glow, TweenInfo.new(0.4, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), { ImageTransparency = 0 }).Completed:Once(function()
				if closing or not glow.Parent then
					return
				end
				glowLoop = TweenService:Create(
					glow,
					TweenInfo.new(1.5, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
					{ ImageTransparency = 0.5 }
				)
				glowLoop:Play()
			end)

			task.delay(0.15, function()
				if not closing and input.Parent then
					pcall(function()
						input:CaptureFocus()
					end)
				end
			end)
		end
		emailHit.Activated:Connect(openPrompt)

		startButton.Activated:Connect(submit)
		box.FocusLost:Connect(function(enterPressed)
			if enterPressed then
				submit()
			end
		end)
		box:GetPropertyChangedSignal("Text"):Connect(function()
			if not busy and not self._licenseOk then
				say("", false)
			end
		end)
		subscribeButton.Activated:Connect(function()
			say(openLink(L.SubscribeUrl), false)
		end)

		fade(true, 0.6)
		task.wait(0.9)
		box.PlaceholderText = L.Placeholder
		while alive() and not self._licenseOk do
			task.wait(0.05)
		end
		if not alive() then
			return false
		end
		task.wait(0.5)
		pcall(function()
			box:ReleaseFocus()
		end)
		box.PlaceholderText = ""
		fade(false, 0.5)
		tween(message, TweenInfo.new(0.4), { TextTransparency = 1 })
		if licGlow then
			licGlow.FadeTo(TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.In), 1)
		end
		task.wait(0.7)
		stageConn:Disconnect()
		self._art = nil
		root:Destroy()
		if licGlow then
			self._licGlow = nil
			licGlow.Destroy()
			if licGlow.Image then
				licGlow.Image:Destroy()
			end
		end
		return true
	end
end

local PREVIEW = true
if PREVIEW then
	local skipIntro = false
	pcall(function()
		if readfile and isfile and isfile("ArcyScripts/_settings.json") then
			local saved = game:GetService("HttpService"):JSONDecode(readfile("ArcyScripts/_settings.json"))
			skipIntro = type(saved) == "table" and saved.DisableIntro == true
		end
	end)
	skipIntro = skipIntro or shared.SynapseLowGfx
	local needLicense = LoadingScreen.LICENSE.Enabled == true and not LoadingScreen.LicenseStillValid()
		print("[SynapseCMD] boot: needLicense=" .. tostring(needLicense) .. " skipIntro=" .. tostring(skipIntro))
	if needLicense or not skipIntro then
		local screen = LoadingScreen.new({ License = needLicense, SkipLoading = skipIntro })
		screen:Start()
		repeat
			task.wait(0.05)
		until not screen:IsCoolingDown() or screen._destroyed
	end
end
end

print("[SynapseCMD] boot: loading screen done")
local Players = game:GetService("Players")
local RealTweenService = game:GetService("TweenService")
local LoopDriven = setmetatable({}, { __mode = "k" })
local TweenService = setmetatable({
	Create = function(_, inst, info, goal)
		if typeof(info) == "TweenInfo" and info.RepeatCount ~= 0 then
			LoopDriven[inst] = true
		end
		return RealTweenService:Create(inst, info, goal)
	end,
}, {
	__index = function(_, key)
		local value = RealTweenService[key]
		if type(value) == "function" then
			return function(_, ...)
				return value(RealTweenService, ...)
			end
		end
		return value
	end,
})
local UserInputService = game:GetService("UserInputService")
local ContentProvider = game:GetService("ContentProvider")

local player = Players.LocalPlayer

local StarterGui = game:GetService("StarterGui")
local Workspace = game:GetService("Workspace")

local Sys = {}
local function sysWarn(problem, cause, fix)
	warn("[SynapseCMD] " .. problem .. (cause and (" | Likely cause: " .. cause) or "") .. (fix and (" | Fix: " .. fix) or ""))
end
local DEFAULT_GRAVITY = Workspace.Gravity
local SLIDER_STATE = {
	Gravity = { enabled = false, value = 196.2 },
	Jump = { enabled = false, value = 7.2 },
	Speed = { enabled = false, value = 16 },
}
local savedScripts = {}
Sys.clipboard = ""

local function getHumanoid()
	local char = player.Character
	return char and char:FindFirstChildOfClass("Humanoid")
end

-- Only touches a value while its slider is on, remembers what it replaced, and puts it back when the slider
-- goes off. The old version wrote WalkSpeed 16 / JumpHeight 7.2 on every respawn even with every slider off,
-- which overrode whatever the game had set.
function Sys.applyMovement()
	local g = SLIDER_STATE.Gravity
	if g.enabled then
		g.applied = true
		local want = math.max(g.value, 0.001)
		if Workspace.Gravity ~= want then
			Workspace.Gravity = want
		end
	elseif g.applied then
		g.applied = false
		Workspace.Gravity = DEFAULT_GRAVITY
	end

	local hum = getHumanoid()
	if not hum then
		return
	end

	local j = SLIDER_STATE.Jump
	if j.enabled then
		if j.hum ~= hum then
			j.hum, j.origUse, j.origHeight = hum, hum.UseJumpPower, hum.JumpHeight
		end
		if hum.UseJumpPower then
			hum.UseJumpPower = false
		end
		if hum.JumpHeight ~= j.value then
			hum.JumpHeight = j.value
		end
	elseif j.hum then
		if j.hum == hum then
			hum.UseJumpPower = j.origUse
			hum.JumpHeight = j.origHeight
		end
		j.hum = nil
	end

	local sp = SLIDER_STATE.Speed
	if sp.enabled then
		if sp.hum ~= hum then
			sp.hum, sp.orig = hum, hum.WalkSpeed
		end
		if hum.WalkSpeed ~= sp.value then
			hum.WalkSpeed = sp.value
		end
	elseif sp.hum then
		if sp.hum == hum then
			hum.WalkSpeed = sp.orig
		end
		sp.hum = nil
	end
end

-- average frames per second over a window (yields), and the current server ping in ms
function Sys.measureFps(seconds)
	local rs = game:GetService("RunService")
	local t0, n = os.clock(), 0
	repeat
		rs.Heartbeat:Wait()
		n += 1
	until os.clock() - t0 >= seconds
	return n / math.max(os.clock() - t0, 0.001)
end

function Sys.ping()
	local ok, v = pcall(function()
		return game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue()
	end)
	return ok and v or nil
end
function Sys.getLoadstring()
	local function try(f)
		local ok, v = pcall(f)
		if ok and type(v) == "function" then
			return v
		end
	end
	return try(function() return getgenv().loadstring end)
		or try(function() return loadstring end)
		or try(function() return getfenv(0).loadstring end)
		or try(function() return getfenv(1).loadstring end)
		or try(function() return getrenv().loadstring end)
		or try(function() return _G.loadstring end)
		or try(function() return shared.loadstring end)
end

Sys.notify = nil
-- notification placement and lifetime; the notify command's gear edits this table
Sys.notifyCfg = { side = "Right", duration = 3.5 }

function Sys.fail(name, msg, short, quiet, kind)
	sysWarn(msg)
	if Sys.notify and not quiet then
		pcall(Sys.notify, "Execute", short or msg, "error")
	end
	return false, short or msg, kind
end

function Sys.run(name, source, opts)
	opts = type(opts) == "table" and opts or {}
	local quiet = opts.quiet == true
	if type(source) ~= "string" or not string.find(source, "%S") then
		return false, "nothing to run", "empty"
	end
	source = string.gsub(source, "^\239\187\191", "")
	source = string.gsub(source, "\r\n?", "\n")
	local ls = Sys.getLoadstring()
	if not ls then
		return Sys.fail(name, "Cannot run " .. tostring(name) .. " | Likely cause: loadstring does not exist here (normal Roblox clients block it) | Fix: run this from an executor that provides loadstring", "loadstring is not available in this environment", quiet, "noload")
	end
	local chunk = string.gsub(tostring(name or "script"), "[^%w _%-%.]", "")
	chunk = string.sub(chunk, 1, 50)
	if not string.find(chunk, "%S") then
		chunk = "script"
	end
	local called, fn, err = pcall(ls, source, "=" .. chunk)
	if not called or type(fn) ~= "function" then
		local called2, fn2, err2 = pcall(ls, source)
		if called2 and type(fn2) == "function" then
			called, fn, err = true, fn2, err2
		elseif called2 then
			called, fn, err = true, nil, err2 or err
		elseif not called then
			called, fn = false, fn2
		end
	end
	if not called then
		return Sys.fail(name, "loadstring failed for " .. tostring(name) .. ": " .. tostring(fn), "loadstring failed: " .. string.sub(tostring(fn), 1, 90), quiet, "syntax")
	end
	if type(fn) ~= "function" then
		return Sys.fail(name, "Syntax error in " .. tostring(name) .. ": " .. tostring(err), "Syntax error: " .. string.sub(tostring(err), 1, 90), quiet, "syntax")
	end
	task.spawn(function()
		local ok, runErr = pcall(fn)
		if not ok then
			sysWarn("Runtime error in " .. tostring(name) .. ": " .. tostring(runErr))
			if type(opts.onError) == "function" then
				pcall(opts.onError, tostring(runErr))
			end
		end
	end)
	return true
end

function Sys.writeState(json)
	pcall(function()
		if not writefile then
			return
		end
		if makefolder and isfolder and not isfolder("ArcyScripts") then
			makefolder("ArcyScripts")
		end
		writefile("ArcyScripts/_state.json", json)
	end)
end

function Sys.saveTo(path, source)
	local okW, wf = pcall(function()
		return writefile
	end)
	if okW and type(wf) == "function" then
		return (pcall(wf, tostring(path), tostring(source or "")))
	end
	return false
end

function Sys.save(name, source)
	name = tostring(name or "Script")
	source = tostring(source or "")
	savedScripts[name] = source
	local wrote = false
	local okW, wf = pcall(function()
		return writefile
	end)
	if okW and type(wf) == "function" then
		pcall(function()
			if makefolder and isfolder and not isfolder("ArcyScripts") then
				makefolder("ArcyScripts")
			end
		end)
		local safe = name:gsub("[^%w%-_ ]", "_")
		wrote = pcall(wf, "ArcyScripts/" .. safe .. ".lua", source)
	end
	return wrote
end

function Sys.openConsole()
	local ok = pcall(function()
		StarterGui:SetCore("DevConsoleVisible", true)
	end)
	if not ok then
		sysWarn("Console could not open", "SetCore DevConsoleVisible failed", "try again in a moment")
	end
end

function Sys.toggleConsole()
	local okGet, visible = pcall(function()
		return StarterGui:GetCore("DevConsoleVisible")
	end)
	local ok = pcall(function()
		StarterGui:SetCore("DevConsoleVisible", not (okGet and visible == true))
	end)
	if not ok then
		sysWarn("Console could not open", "SetCore DevConsoleVisible failed", "try again in a moment")
	end
end

function Sys.copy(text)
	Sys.clipboard = text
	local ok, fn = pcall(function()
		return setclipboard or toclipboard
	end)
	if ok and type(fn) == "function" then
		return pcall(fn, text)
	end
	return false
end

function Sys.paste()
	local function try(f)
		local ok, v = pcall(f)
		if ok and type(v) == "function" then
			return v
		end
	end
	local reader = try(function() return getclipboard end)
		or try(function() return fromclipboard end)
		or try(function() return readclipboard end)
		or try(function() return get_clipboard end)
	if reader then
		local good, clip = pcall(reader)
		if good and type(clip) == "string" and clip ~= "" then
			return clip
		end
	end
	return Sys.clipboard
end

player.CharacterAdded:Connect(function()
	task.wait(0.3)
	Sys.applyMovement()
end)
task.spawn(function()
	while true do
		task.wait(1)
		local st = SLIDER_STATE
		if st.Gravity.enabled or st.Jump.enabled or st.Speed.enabled then
			Sys.applyMovement()
		end
	end
end)


local Hooks = {
	OnTab = function(tabName) end,
	OnScript = function(cardData) end,
	OnSlider = function(name, value, enabled)
		local st = SLIDER_STATE[name]
		if st then
			st.value, st.enabled = value, enabled
			Sys.applyMovement()
		end
	end,
	OnSynapse = function() end,
	OnClose = function() end,
	OnOpen = function(tabName) end,
	OnRun = function(name, source, opts) return Sys.run(name, source, opts) end,
	OnSave = function(name, source, path) if path then return Sys.saveTo(path, source) end return Sys.save(name, source) end,
	OnConsole = function() Sys.toggleConsole() end,
	OnTranslate = function(code, index) end,
	OnChat = function(prompt) end,
	OnSong = function(id, info) end,
	OnAI = function(prompt) end,
	OnCategory = function(key) end,
	OnAutoExecute = function() end,
	OnFavorite = function(name, favourite) end,
	OnRename = function(oldName, newName) end,
	OnCloudScript = function(data) end,
	OnCloudScriptAction = function(name, data) end,
	OnScriptHubMode = function(mode) end,
	GetServerSideGames = function(page, sort, search) end,
	OnHub = function(setting, value) end,
	OnExtension = function(action, info) end,
	OnSetting = function(setting, value, extra) end,
	OnServerSideGame = function(info) end,
}

local LOG_TAG = "[SynapseCMD] "

local function logWarn(problem, cause, fix)
	local msg = LOG_TAG .. problem
	if cause then
		msg = msg .. " | Likely cause: " .. cause
	end
	if fix then
		msg = msg .. " | Fix: " .. fix
	end
	warn(msg)
end

local function callHook(name, ...)
	local fn = Hooks[name]
	if type(fn) ~= "function" then
		return
	end
	local ok, a, b, c = pcall(fn, ...)
	if not ok then
		logWarn(
			"Hooks." .. name .. " raised an error: " .. tostring(a),
			"the code you put inside Hooks." .. name .. " failed",
			"fix that function - the UI itself keeps working"
		)
		return false
	end
	return true, a, b, c
end

local PRIMARY = Color3.fromRGB(150, 150, 150)
local TEXT = Color3.fromRGB(255, 255, 255)
local FAMILY = "rbxasset://fonts/families/Montserrat.json"

local function font(weight, style)
	return Font.new(FAMILY, weight, style or Enum.FontStyle.Normal)
end

local FONT = {
	Black = font(Enum.FontWeight.ExtraBold),
	Title = font(Enum.FontWeight.Bold),
	Body = font(Enum.FontWeight.SemiBold),
	Heading = font(Enum.FontWeight.Medium),
	Description = font(Enum.FontWeight.Light),
	Caption = font(Enum.FontWeight.Thin, Enum.FontStyle.Italic),
}

local Theme = {
	listeners = {},
	data = {},
	prefs = { FpsCap = 0, EditorTextSize = 16, DisableIntro = false },
	prefListeners = {},
}
local THEME_FILE = "ArcyScripts/_settings.json"

Theme.Perf = { scale = 1 }
do
	local perf = Theme.Perf
	local avg, clock, slow, fast = 1 / 60, 0, 0, 0
	perf.conn = RunService.Heartbeat:Connect(function(dt)
		if dt > 0.25 then
			return
		end
		avg = avg + (dt - avg) * 0.05
		clock = clock + dt
		if clock < 1 then
			return
		end
		clock = 0
		if avg > 1 / 50 then
			slow, fast = slow + 1, 0
			if slow >= 2 and perf.scale < 3 then
				perf.scale, slow = perf.scale + 1, 0
			end
		elseif avg < 1 / 58 then
			fast, slow = fast + 1, 0
			if fast >= 8 and perf.scale > 1 then
				perf.scale, fast = perf.scale - 1, 0
			end
		else
			slow, fast = 0, 0
		end
	end)
end

Theme.BEAT_STEP = 1 / 60
function Theme.beat(fn)
	local acc = 0
	return RunService.Heartbeat:Connect(function(dt)
		acc = acc + dt
		if acc < (shared.SynapseLowGfx and (1 / 30) or Theme.BEAT_STEP) - 0.003 then
			return
		end
		local step = acc
		acc = 0
		fn(step)
	end)
end

Theme.COLORS = {
	{ Name = "Gray", Color = Color3.fromRGB(150, 150, 150) },
	{ Name = "Red", Color = Color3.fromRGB(219, 0, 0) },
	{ Name = "Blue", Color = Color3.fromRGB(59, 130, 246) },
	{ Name = "Green", Color = Color3.fromRGB(34, 197, 94) },
	{ Name = "Purple", Color = Color3.fromRGB(139, 92, 246) },
	{ Name = "Orange", Color = Color3.fromRGB(249, 115, 22) },
	{ Name = "Amber", Color = Color3.fromRGB(245, 158, 11) },
	{ Name = "Teal", Color = Color3.fromRGB(20, 184, 166) },
	{ Name = "Cyan", Color = Color3.fromRGB(6, 182, 212) },
	{ Name = "Pink", Color = Color3.fromRGB(236, 72, 153) },
	{ Name = "Indigo", Color = Color3.fromRGB(99, 102, 241) },
	{ Name = "Lime", Color = Color3.fromRGB(132, 204, 22) },
}

local function themeDim(c)
	return Color3.fromRGB(c.R * 255 * 0.4, c.G * 255 * 0.4, c.B * 255 * 0.4)
end

local function themeShades(name, c)
	if name == "Gray" then
		return {
			bright = Color3.fromRGB(205, 205, 205),
			tile = Color3.fromRGB(72, 72, 72),
			line = Color3.fromRGB(170, 170, 170),
			press = Color3.fromRGB(120, 120, 120),
			rim = Color3.fromRGB(105, 105, 105),
			back = Color3.fromRGB(76, 76, 76),
			close = Color3.fromRGB(210, 210, 210),
			exit = Color3.fromRGB(185, 185, 185),
		}
	end
	if name == "Red" then
		return {
			bright = Color3.fromRGB(254, 0, 0),
			tile = Color3.fromRGB(145, 12, 16),
			line = Color3.fromRGB(225, 12, 22),
			press = Color3.fromRGB(190, 0, 0),
			rim = Color3.fromRGB(150, 16, 16),
			back = Color3.fromRGB(150, 9, 7),
			close = Color3.fromRGB(255, 45, 45),
			exit = Color3.fromRGB(235, 28, 36),
		}
	end
	local h, s = c:ToHSV()
	s = math.clamp(s, 0.7, 1)
	return {
		bright = Color3.fromHSV(h, s, 1),
		tile = Color3.fromHSV(h, s * 0.92, 0.57),
		line = Color3.fromHSV(h, s * 0.95, 0.88),
		press = Color3.fromHSV(h, s, 0.75),
		rim = Color3.fromHSV(h, s * 0.9, 0.59),
		back = Color3.fromHSV(h, s * 0.94, 0.59),
		close = Color3.fromHSV(h, s * 0.82, 1),
		exit = Color3.fromHSV(h, s * 0.88, 0.92),
	}
end

local function themeState(entry)
	local c = entry.Color
	return {
		name = entry.Name,
		color = c,
		dim = themeDim(c),
		sh = themeShades(entry.Name, c),
		track = Color3.fromRGB(c.R * 255 * 0.274, c.G * 255 * 0.274, c.B * 255 * 0.274),
	}
end

function Theme.find(name)
	local wanted = string.lower(tostring(name))
	if wanted == "yellow" then
		wanted = "amber"
	end
	for _, entry in ipairs(Theme.COLORS) do
		if string.lower(entry.Name) == wanted then
			return entry
		end
	end
	return nil
end

Theme.cur = themeState(Theme.COLORS[1])
Theme.sh = Theme.cur.sh

do
	local okLoad, saved = pcall(function()
		if readfile and isfile and isfile(THEME_FILE) then
			return game:GetService("HttpService"):JSONDecode(readfile(THEME_FILE))
		end
		return nil
	end)
	if okLoad and type(saved) == "table" then
		Theme.data = saved
		local savedFps = tonumber(saved.FpsCap)
		if savedFps and savedFps >= 1 then
			Theme.prefs.FpsCap = math.floor(savedFps)
		end
		local savedSize = tonumber(saved.EditorTextSize)
		if savedSize then
			Theme.prefs.EditorTextSize = math.clamp(math.floor(savedSize + 0.5), 8, 32)
		end
		Theme.prefs.DisableIntro = saved.DisableIntro == true
		local entry = saved.ThemeV == 2 and type(saved.PrimaryColor) == "string" and Theme.find(saved.PrimaryColor) or nil
		if entry then
			Theme.cur = themeState(entry)
			Theme.sh = Theme.cur.sh
			PRIMARY = entry.Color
		end
	end
end

function Theme.save()
	if Theme.savePending then
		return
	end
	Theme.savePending = true
	task.delay(0.35, function()
		Theme.savePending = false
		pcall(function()
			if not writefile then
				return
			end
			if makefolder and isfolder and not isfolder("ArcyScripts") then
				makefolder("ArcyScripts")
			end
			writefile(THEME_FILE, game:GetService("HttpService"):JSONEncode(Theme.data))
		end)
	end)
end

function Theme.onChange(fn)
	Theme.listeners[#Theme.listeners + 1] = fn
end

function Theme.repaint(root, swaps)
	local function fix(inst, prop)
		local current = inst[prop]
		for _, pair in ipairs(swaps) do
			if current == pair[1] then
				inst[prop] = pair[2]
				return
			end
		end
	end
	local function walk(node)
		for _, child in ipairs(node:GetChildren()) do
			if child:GetAttribute("NoTheme") ~= true then
				if child:IsA("GuiObject") then
					fix(child, "BackgroundColor3")
					if child:IsA("TextLabel") or child:IsA("TextButton") or child:IsA("TextBox") then
						fix(child, "TextColor3")
					elseif child:IsA("ImageLabel") or child:IsA("ImageButton") then
						fix(child, "ImageColor3")
					elseif child:IsA("ScrollingFrame") then
						fix(child, "ScrollBarImageColor3")
					end
				elseif child:IsA("UIStroke") then
					fix(child, "Color")
				end
				walk(child)
			end
		end
	end
	walk(root)
end

function Theme.uiScaleOf(inst)
	local k = 1
	local node = inst
	while node and node ~= game do
		local sc = node:FindFirstChildOfClass("UIScale")
		if sc then
			k = k * sc.Scale
		end
		node = node.Parent
	end
	return math.max(k, 0.05)
end

function Theme.apply(name)
	local entry = Theme.find(name)
	if not entry then
		return false
	end
	local old, new = Theme.cur, themeState(entry)
	if old.name == new.name then
		return true
	end
	Theme.cur, Theme.sh = new, new.sh
	PRIMARY = new.color
	local swaps = { { old.color, new.color }, { old.dim, new.dim }, { old.track, new.track } }
	for key, oldColor in pairs(old.sh) do
		swaps[#swaps + 1] = { oldColor, new.sh[key] }
	end
	if Theme.root then
		local okPaint, errPaint = pcall(Theme.repaint, Theme.root, swaps)
		if not okPaint then
			warn("[SynapseCMD] Primary Color: the repaint stopped early - " .. tostring(errPaint))
		end
	end
	for _, fn in ipairs(Theme.listeners) do
		pcall(fn, new)
	end
	Theme.data.PrimaryColor = new.name
	Theme.data.ThemeV = 2
	Theme.save()
	callHook("OnSetting", "PrimaryColor", new.name, new.color)
	return true
end

Theme.FPS_CHOICES = {
	{ Name = "30 Fps", Value = 30 },
	{ Name = "60 Fps", Value = 60 },
	{ Name = "120 Fps", Value = 120 },
	{ Name = "144 Fps", Value = 144 },
	{ Name = "240 Fps", Value = 240 },
	{ Name = "Unlimited", Value = 1000 },
}
Theme.TEXT_SIZE = { Min = 8, Max = 32, Default = 16, Step = 1 }

function Theme.applyFps(value)
	local applied = false
	pcall(function()
		local fn = setfpscap or set_fps_cap
		if not fn and getgenv then
			local env = getgenv()
			fn = env.setfpscap or env.set_fps_cap
		end
		if fn then
			fn(value)
			applied = true
		end
	end)
	return applied
end

function Theme.onPref(name, fn)
	local list = Theme.prefListeners[name]
	if not list then
		list = {}
		Theme.prefListeners[name] = list
	end
	list[#list + 1] = fn
end

function Theme.setPref(name, value)
	if Theme.prefs[name] == value then
		return
	end
	Theme.prefs[name] = value
	Theme.data[name] = value
	Theme.save()
	for _, fn in ipairs(Theme.prefListeners[name] or {}) do
		pcall(fn, value)
	end
	callHook("OnSetting", name, value)
end

Theme.onPref("FpsCap", Theme.applyFps)
if Theme.prefs.FpsCap >= 1 then
	Theme.applyFps(Theme.prefs.FpsCap)
end

local A = {
	Home = "rbxassetid://16548334799",
	Executor = "rbxassetid://133382010896956",
	ScriptHub = "rbxassetid://137348934767807",
	Intelligence = "rbxassetid://95922875106065",
	Extensions = "rbxassetid://136247171547858",
	Settings = "rbxassetid://102545631972477",
	HubIcon = "rbxassetid://125983090347378",

	Logo = "rbxassetid://137496141293124",
	Back = "rbxassetid://92411285882466",
	Glow = "rbxassetid://71605317317599",
	ScriptBloxLogo = "rbxassetid://96600063364054",
	ServerLogo = "rbxassetid://96326191043043",
	FloatGlow = "rbxassetid://116705704685935",

	Background = "rbxassetid://99545577607819",
	TopButton = "rbxassetid://93491582744366",

	SliderTrack = "rbxassetid://97199452213620",
	Gravity = "rbxassetid://15054333892",
	Jump = "rbxassetid://15054332032",
	Speed = "rbxassetid://15054335513",
	ScriptCard = "rbxassetid://71177623238811",

	SaveIcon = "rbxassetid://80105268646831",
	SaveTile = "rbxassetid://119555396926142",
	ConsoleIcon = "rbxassetid://116356073714133",
	ClearIcon = "rbxassetid://140071393343502",
	CopyIcon = "rbxassetid://104350786247520",
	PasteIcon = "rbxassetid://105828625810947",
	SmallTile = "rbxassetid://96112258106990",
	RunIcon = "rbxassetid://100628992603432",
	RunTile = "rbxassetid://111537386489097",
	AIOrb = "rbxassetid://91074694855691",
	AIGlow = "rbxassetid://112235731951114",
	AIPromptGlow = "rbxassetid://93050869167661",
	ToastGlow = "rbxassetid://128601429542160",
	ToastGlowError = "rbxassetid://105234289135931",
	ToastGlowSuccess = "rbxassetid://89752107107901",
	NewIcon = "rbxassetid://112476312219988",
	Folder = "rbxassetid://99211126565176",
	LocalFile = "rbxassetid://87562736891746",
	StarIcon = "rbxassetid://80350699155696",
	StarOnIcon = "rbxassetid://137934368112423",
	TrashIcon = "rbxassetid://80286816747552",
	FilesIcon = "rbxassetid://93716878735644",

	IntelShadow = "rbxassetid://105134483657581",
	IntelZoom = "rbxassetid://89942914228029",
	IntelBoxIcon = "rbxassetid://135762677969700",
	PlayBtn = "rbxassetid://131442639815262",
	PauseBtn = "rbxassetid://74770554858723",

	ThumbGlow = "rbxassetid://99756586318026",
	GameIcon = "rbxassetid://71545944975150",
	EditIcon = "rbxassetid://100582884942929",
}

local BG_BASE_COLOR = Color3.fromRGB(34, 34, 34)
local BG_BASE_TRANSPARENCY = 0.3
Theme.MainBgTransparency = 0.14
Theme.MainBgImageTransparency = 0.50
local BG_TINT = Color3.fromRGB(0, 0, 0)
local BG_IMAGE_TRANSPARENCY = 0.3
local LEFT_GLOW = {
	Width = 0.15,
	Strength = 0.85,
	ZIndex = 703,
}
local PANEL_COLOR = Color3.fromRGB(18, 18, 18)
local PANEL_TRANSPARENCY = 0.5
local TOP_BUTTON_SIZE = 0.05
local TOP_BUTTON_TINT = true
local SIDE_ICON_SIZE = 0.8
local ORB_GLOW_SIZE = 3.3
local ORB_GLOW_TRANSPARENCY = 0
local TAB_START_Y = 0.265
local TAB_STEP = 0.13
local LOGO_HEIGHT = 0.08
local LOCK_SLIDER_WHEN_OFF = true
local DOT_HOP_HEIGHT = 0.04
local DOT_HOP_UP_TIME = 0.32
local DOT_HOP_DOWN_TIME = 0.8
local FULLSCREEN_COVER_NOTCH = true

local FLOAT_LOGO = A.Logo
local FLOAT_GLOW_TINT = nil
local FLOAT_GLOW_STRENGTH = 1
local FLOAT_GLOW_CORE = 0.8
Theme.FLOAT_GLOW = { Min = 0.2, Max = 0.8 }
Theme.HUB_TILE = {
	LogoW = 0.86,
	LogoH = 0.86,
	LogoY = -0.05,
	NameY = 0.7,
}
Theme.SLIDER_FX = {
	BackingTransparency = 1,
	DotGlowSize = 3.4,
	DotSolid = false,
	IconUnderGlass = true,
}
Theme.FLOAT_FX = {
	LogoSize = 0.75,
	LogoTransparency = 0.25,
	SubSize = 0.49,
	HaloMain = 2.2,
	CoreRatio = 0.25,
	HaloSub = 2.6,
	GlowPeak = 0.55,
	GlowLevel = 0.5,
	GlowBreath = 0.14,
	SubGlowPeak = 0.16,
	Sparks = shared.SynapseLowGfx and 0 or 22,
	SparkSpread = 0.78,
	SparkMin = 0.036,
	SparkMax = 0.062,
	SparkTransparency = 0.56,
	SparkLife = 0.03,
	SparkRate = 30,
	SubSparks = shared.SynapseLowGfx and 0 or 5,
	SubSparkSpread = 0.42,
	SubSparkMin = 0.028,
	SubSparkMax = 0.045,
	SubSparkStrength = 0.6,
	OpenTime = 0.5,
	CloseTime = 0.3,
	Spin = 4.85,
	Stagger = 0,
	HeadSpring = true,
	HeadMotion = 0,
}
local FLOAT_GLOW_CYCLE = not shared.SynapseLowGfx
local FLOAT_GLOW_CYCLE_TIME = 5
local FLOAT_GLOW_COLORS = {
	Color3.fromRGB(215, 215, 215),
	Color3.fromRGB(175, 175, 175),
	Color3.fromRGB(130, 130, 130),
	Color3.fromRGB(175, 175, 175),
	Color3.fromRGB(215, 215, 215),
}
local FLOAT_SIZE = 0.1
local FLOAT_START = UDim2.fromScale(0.67, 0.44)
local FLOAT_HOLD_TIME = 0.35
local FLOAT_RING = 1.5

local alive = true
local windowState = "open"
local connections = {}

local function keepConn(conn)
	table.insert(connections, conn)
	return conn
end

Theme.ICON_STROKE = 0.15
Theme.ICON_STROKE_ENABLED = true

do
local ICON_STROKE_ASSETS = {}
for _, key in ipairs({
	"Home", "Executor", "ScriptHub", "Extensions", "Settings", "Back",
	"Gravity", "Jump", "Speed",
	"SaveIcon", "ConsoleIcon", "ClearIcon", "CopyIcon", "PasteIcon", "RunIcon",
	"NewIcon", "StarIcon", "StarOnIcon", "TrashIcon", "FilesIcon", "EditIcon", "GameIcon",
}) do
	if A[key] then
		ICON_STROKE_ASSETS[A[key]] = true
	end
end
Theme.ICON_STROKE_ASSETS = ICON_STROKE_ASSETS

local STROKE_DIRS = {
	{ 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 },
	{ 0.7071, 0.7071 }, { -0.7071, 0.7071 }, { 0.7071, -0.7071 }, { -0.7071, -0.7071 },
}

function Theme.strokeIcon(inst)
	if inst:FindFirstChild("IconStroke") then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "IconStroke"
	folder:SetAttribute("NoTheme", true)
	local copies = {}
	for i = 1, #STROKE_DIRS do
		local c = Instance.new("ImageLabel")
		c.Name = "S" .. i
		c.BackgroundTransparency = 1
		c.BorderSizePixel = 0
		c.Active = false
		c.Size = UDim2.fromScale(1, 1)
		c.Parent = folder
		copies[i] = c
	end

	local function place()
		local abs = inst.AbsoluteSize
		local r = Theme.ICON_STROKE / 2
		for i = 1, #copies do
			local d = STROKE_DIRS[i]
			copies[i].Position = UDim2.fromScale(abs.X > 0 and d[1] * r / abs.X or 0, abs.Y > 0 and d[2] * r / abs.Y or 0)
		end
	end
	local blocked = false
	local function checkBlocked()
		local node = inst
		while node and node ~= game do
			if node:GetAttribute("NoIconStroke") == true then
				blocked = true
				return
			end
			node = node.Parent
		end
		blocked = false
	end
	local function show()
		local on = not blocked and Theme.ICON_STROKE_ENABLED and Theme.ICON_STROKE > 0 and ICON_STROKE_ASSETS[inst.Image] == true and inst.ImageTransparency < 0.02
		for i = 1, #copies do
			copies[i].Visible = on
		end
	end
	local function look()
		for i = 1, #copies do
			local c = copies[i]
			c.Image = inst.Image
			c.ImageColor3 = inst.ImageColor3
			c.ScaleType = inst.ScaleType
			c.ResampleMode = inst.ResampleMode
			c.ZIndex = inst.ZIndex
		end
		show()
	end

	checkBlocked()
	look()
	place()
	folder.Parent = inst
	inst.AncestryChanged:Connect(function()
		checkBlocked()
		show()
	end)
	inst:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
	inst:GetPropertyChangedSignal("ImageTransparency"):Connect(show)
	for _, prop in ipairs({ "Image", "ImageColor3", "ScaleType", "ResampleMode", "ZIndex" }) do
		inst:GetPropertyChangedSignal(prop):Connect(look)
	end
end
end

local function new(class, props, children)
	local inst = Instance.new(class)
	local parent
	for k, v in pairs(props or {}) do
		if k == "Parent" then
			parent = v
		else
			inst[k] = v
		end
	end
	for _, child in ipairs(children or {}) do
		child.Parent = inst
	end
	if parent then
		inst.Parent = parent
	end
	-- the outline is 8 extra ImageLabels plus 7 property listeners per icon; skipped in low-graphics mode
	if not shared.SynapseLowGfx and (class == "ImageLabel" or class == "ImageButton") and Theme.ICON_STROKE_ASSETS[inst.Image] then
		pcall(Theme.strokeIcon, inst)
	end
	return inst
end

local function corner(scale)
	return new("UICorner", { CornerRadius = UDim.new(scale, 0) })
end

local function ratio(r)
	return new("UIAspectRatioConstraint", { AspectRatio = r })
end

local function label(props)
	props.BackgroundTransparency = 1
	props.BorderSizePixel = 0
	props.TextColor3 = props.TextColor3 or TEXT
	props.TextScaled = true
	return new("TextLabel", props)
end

local function tween(inst, time, goal, style, dir)
	local tw = TweenService:Create(
		inst,
		TweenInfo.new(time, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out),
		goal
	)
	tw:Play()
	return tw
end

local function isTap(input)
	return input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
end

local function pressFx(button)
	local scale = new("UIScale", { Parent = button })
	button.InputBegan:Connect(function(input)
		if isTap(input) then
			tween(scale, 0.08, { Scale = 0.9 })
		end
	end)
	button.InputEnded:Connect(function(input)
		if isTap(input) then
			tween(scale, 0.12, { Scale = 1 })
		end
	end)
end

Theme.SIDE_FX = {
	Drop = 0.15,
	DropTime = 0.15,
	ReturnTime = 0.6,
	Stagger = 0.0075,
	IndicatorTime = 0.25,
	Breath = true,
	runs = setmetatable({}, { __mode = "k" }),
}

Theme.SIDE_FX.run = function(items, fade)
	local fx = Theme.SIDE_FX
	for _, item in ipairs(items) do
		local obj = item.obj
		if typeof(obj) == "Instance" and obj.Parent then
			local old = fx.runs[obj]
			local base = old and old.base
			if old then
				for _, tw in ipairs(old) do
					tw:Cancel()
				end
			end
			if not base then
				base = { pos = obj.Position }
				if obj:IsA("ImageLabel") or obj:IsA("ImageButton") then
					base.img = obj.ImageTransparency
				end
			end
			local mine = { base = base }
			fx.runs[obj] = mine
			obj.Position = base.pos
			if base.img then
				obj.ImageTransparency = fade and 1 or base.img
			end
			mine[1] = tween(obj, fx.DropTime, { Position = base.pos + UDim2.new(0, 0, fx.Drop, item.lift or 0) }, Enum.EasingStyle.Linear)
			task.delay(fx.DropTime + (item.order or 0) * fx.Stagger, function()
				if not alive or fx.runs[obj] ~= mine or not obj.Parent then
					return
				end
				local goal = { Position = base.pos }
				if fade and base.img then
					goal.ImageTransparency = base.img
				end
				mine[2] = tween(obj, fx.ReturnTime, goal, Enum.EasingStyle.Back)
				task.delay(fx.ReturnTime + 0.05, function()
					if fx.runs[obj] == mine then
						fx.runs[obj] = nil
						if obj.Parent then
							obj.Position = base.pos
							if base.img then
								obj.ImageTransparency = base.img
							end
						end
					end
				end)
			end)
		end
	end
end

Theme.SIDE_FX.dip = function(root)
	local items = {}
	local function collect(parent)
		for _, child in ipairs(parent:GetChildren()) do
			if child:IsA("GuiObject") and child.Visible then
				items[#items + 1] = { obj = child, order = #items }
				collect(child)
			end
		end
	end
	collect(root)
	Theme.SIDE_FX.run(items, false)
end

Theme.SIDE_FX.rise = function(root)
	local fx = Theme.SIDE_FX
	local lift = fx.Drop * root.AbsoluteSize.Y
	local items = {}
	for _, child in ipairs(root:GetChildren()) do
		if child:IsA("GuiObject") and string.sub(child.Name, 1, 8) == "SideBtn_" and child.Visible then
			local icon = child:FindFirstChildOfClass("ImageLabel")
			if icon then
				items[#items + 1] = { obj = icon, lift = lift, order = #items * 2 + 1 }
			end
		end
	end
	fx.run(items, true)
end

local SWIPE = {
	MIN_FRACTION = 0.45,
	MIN_PIXELS = 32,
	MAX_PIXELS = 110,
	LOCK_PIXELS = 12,
	DOMINANCE = 1.25,
	MAX_TIME = 1.2,
	DRAG_FLAG = 18,
	RUBBER = 0.3,
	COLORS = {
		left = Color3.fromRGB(165, 32, 50),
		right = Color3.fromRGB(34, 128, 88),
		up = Color3.fromRGB(43, 100, 160),
	},
	TEXTS = { left = "Delete", right = "Edit", up = "Rename" },
	DIRS = { left = Vector2.new(-1, 0), right = Vector2.new(1, 0), up = Vector2.new(0, -1) },
}

local function attachSwipe(host, opts)
	opts = opts or {}
	local ctl = { moved = false }
	local callbacks = { left = opts.onLeft, right = opts.onRight, up = opts.onUp }
	local texts = {
		left = opts.leftText or SWIPE.TEXTS.left,
		right = opts.rightText or SWIPE.TEXTS.right,
		up = opts.upText or SWIPE.TEXTS.up,
	}

	local bases = {}
	for _, inst in ipairs(opts.move or {}) do
		bases[#bases + 1] = { inst = inst, pos = inst.Position }
	end

	local hint = new("Frame", {
		Name = "SwipeHint",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Active = false,
		ZIndex = 20,
		Parent = host,
	})
	local pulse = new("UIScale", { Scale = 1, Parent = hint })
	local panel = new("Frame", {
		Name = "Panel",
		BackgroundColor3 = SWIPE.COLORS.up,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Active = false,
		Visible = false,
		Size = UDim2.fromScale(0, 1),
		ZIndex = 20,
		Parent = hint,
	}, { corner(opts.cornerScale or 0.2) })
	local text = label({
		Name = "Text",
		Text = "",
		FontFace = FONT.Heading,
		TextTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.84, 0.24),
		ZIndex = 21,
		Parent = hint,
	})
	new("UITextSizeConstraint", { MaxTextSize = 22, MinTextSize = 6, Parent = text })

	local running = {}
	local function play(inst, time, goal, style, dir)
		local tw = tween(inst, time, goal, style, dir)
		running[#running + 1] = tw
		return tw
	end
	local function stopAll()
		for _, tw in ipairs(running) do
			tw:Cancel()
		end
		running = {}
	end

	local function needPx()
		local size = host.AbsoluteSize
		return math.clamp(math.min(size.X, size.Y) * SWIPE.MIN_FRACTION, SWIPE.MIN_PIXELS, SWIPE.MAX_PIXELS)
	end

	local function panelGeometry(m, p)
		if m == "left" then
			return Vector2.new(1, 0.5), UDim2.fromScale(1, 0.5), UDim2.fromScale(p, 1)
		elseif m == "right" then
			return Vector2.new(0, 0.5), UDim2.fromScale(0, 0.5), UDim2.fromScale(p, 1)
		end
		return Vector2.new(0.5, 1), UDim2.fromScale(0.5, 1), UDim2.fromScale(1, p)
	end

	local shownMode

	local function setPanel(m, p)
		local anchor, pos, size = panelGeometry(m, p)
		panel.AnchorPoint, panel.Position, panel.Size = anchor, pos, size
		panel.BackgroundColor3 = SWIPE.COLORS[m]
		panel.BackgroundTransparency = 0.52 - 0.3 * p
		panel.Visible = p > 0.01
		text.Text = texts[m]
		text.TextTransparency = 1 - math.clamp((p - 0.2) / 0.5, 0, 1)
		shownMode = m
	end

	local function follow(m, raw, need)
		local travel = raw <= need and raw or (need + (raw - need) * SWIPE.RUBBER)
		travel = math.min(travel, need * 1.5) * 0.8
		local dir = SWIPE.DIRS[m]
		for _, b in ipairs(bases) do
			b.inst.Position = b.pos + UDim2.fromOffset(dir.X * travel, dir.Y * travel)
		end
	end

	local function reset()
		stopAll()
		for _, b in ipairs(bases) do
			b.inst.Position = b.pos
		end
		panel.Visible = false
		panel.BackgroundTransparency = 1
		text.TextTransparency = 1
		pulse.Scale = 1
		if opts.lean then
			host.Rotation = 0
		end
		shownMode = nil
	end

	local function settle()
		stopAll()
		for _, b in ipairs(bases) do
			play(b.inst, 0.32, { Position = b.pos }, Enum.EasingStyle.Back)
		end
		if shownMode then
			local _, _, size = panelGeometry(shownMode, 0)
			play(panel, 0.22, { Size = size, BackgroundTransparency = 1 })
			play(text, 0.16, { TextTransparency = 1 })
		end
		play(pulse, 0.2, { Scale = 1 })
		if opts.lean then
			play(host, 0.28, { Rotation = 0 }, Enum.EasingStyle.Back)
		end
		shownMode = nil
	end

	local function armedPulse()
		play(pulse, 0.1, { Scale = 1.07 }, Enum.EasingStyle.Quad).Completed:Once(function()
			if host.Parent then
				play(pulse, 0.2, { Scale = 1 }, Enum.EasingStyle.Back)
			end
		end)
	end

	local function commit(m, callback)
		stopAll()
		ctl.moved = true
		local _, _, full = panelGeometry(m, 1)
		play(panel, 0.12, { Size = full, BackgroundTransparency = 0.18 })
		play(text, 0.12, { TextTransparency = 0 })
		if m == "up" then
			for _, b in ipairs(bases) do
				play(b.inst, 0.16, { Position = b.pos + UDim2.fromOffset(0, -SWIPE.MAX_PIXELS) })
			end
		end
		task.delay(0.15, function()
			if host.Parent then
				settle()
			end
			if callback then
				local ok, err = pcall(callback)
				if not ok then
					warn("[Swipe] the action raised an error: " .. tostring(err))
				end
			end
		end)
	end

	local cleanup

	host.InputBegan:Connect(function(input)
		if not isTap(input) then
			return
		end
		if cleanup then
			cleanup()
		end
		reset()
		ctl.moved = false
		local from = Vector2.new(input.Position.X, input.Position.Y)
		local t0 = os.clock()
		local axis, mode, armed, locked = nil, nil, false, false
		local scroller = host:FindFirstAncestorWhichIsA("ScrollingFrame")
		local cMove, cEnd

		local function finish()
			if cMove then
				cMove:Disconnect()
				cMove = nil
			end
			if cEnd then
				cEnd:Disconnect()
				cEnd = nil
			end
			if locked and scroller then
				scroller.ScrollingEnabled = true
				locked = false
			end
			if cleanup == finish then
				cleanup = nil
			end
		end
		cleanup = finish

		cMove = UserInputService.InputChanged:Connect(function(move)
			if not (move == input or move.UserInputType == Enum.UserInputType.MouseMovement) then
				return
			end
			local dx, dy = move.Position.X - from.X, move.Position.Y - from.Y
			local ax, ay = math.abs(dx), math.abs(dy)
			if math.max(ax, ay) > SWIPE.DRAG_FLAG then
				ctl.moved = true
			end
			if not axis and math.max(ax, ay) >= SWIPE.LOCK_PIXELS then
				if ax > ay * SWIPE.DOMINANCE then
					axis = "h"
				elseif ay > ax * SWIPE.DOMINANCE then
					axis = "v"
				end
			end
			local m, raw
			if axis == "h" then
				if dx < 0 and callbacks.left then
					m, raw = "left", -dx
				elseif dx > 0 and callbacks.right then
					m, raw = "right", dx
				end
			elseif axis == "v" then
				if dy < 0 and callbacks.up then
					m, raw = "up", -dy
				end
			end
			if not m then
				mode, armed = nil, false
				if shownMode then
					reset()
				end
				return
			end
			if m ~= mode then
				mode, armed = m, false
			end
			local need = needPx()
			local p = math.clamp(raw / need, 0, 1)
			if axis == "h" and scroller and not locked and p > 0.1 then
				locked = true
				scroller.ScrollingEnabled = false
			end
			local nowArmed = raw >= need
			if nowArmed and not armed then
				armedPulse()
			end
			armed = nowArmed
			setPanel(m, p)
			follow(m, raw, need)
			if opts.lean then
				host.Rotation = (m == "left" and -5 or (m == "right" and 5 or 0)) * p
			end
		end)

		cEnd = UserInputService.InputEnded:Connect(function(up)
			if not (up == input or (up.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseButton1)) then
				return
			end
			finish()
			if mode and armed and os.clock() - t0 <= SWIPE.MAX_TIME then
				commit(mode, callbacks[mode])
			elseif host.Parent then
				settle()
			end
		end)
	end)

	return ctl
end

local function dim(c)
	return Color3.fromRGB(c.R * 255 * 0.4, c.G * 255 * 0.4, c.B * 255 * 0.4)
end

local function panel(name, pos, size, cornerScale, parent, color, transparency)
	return new("Frame", {
		Name = name,
		Position = pos,
		Size = size,
		BackgroundColor3 = color or PANEL_COLOR,
		BackgroundTransparency = transparency or PANEL_TRANSPARENCY,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Parent = parent,
	}, { corner(cornerScale) })
end

Theme.ABOVE_ROBLOX = true
Theme.ABOVE_ORDER = 2147483000
function Theme.mountGui(target, order)
	if Theme.ABOVE_ROBLOX then
		local hosts = {}
		local okH, hui = pcall(function()
			return typeof(gethui) == "function" and gethui() or nil
		end)
		if okH and typeof(hui) == "Instance" then
			hosts[#hosts + 1] = hui
		end
		local okC, core = pcall(function()
			return game:GetService("CoreGui")
		end)
		if okC and typeof(core) == "Instance" then
			hosts[#hosts + 1] = core
		end
		for _, host in ipairs(hosts) do
			local okP = pcall(function()
				target.Parent = host
			end)
			if okP and target.Parent == host then
				target.DisplayOrder = order or Theme.ABOVE_ORDER
				pcall(function()
					target.OnTopOfCoreBlur = true
				end)
				return true
			end
		end
	end
	target.Parent = player:WaitForChild("PlayerGui")
	return false
end

local gui = new("ScreenGui", {
	Name = "SynapseHome",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	DisplayOrder = 50,
})
Theme.mountGui(gui)
shared.SynapseGui = gui
pcall(function()
	gui.ScreenInsets = FULLSCREEN_COVER_NOTCH and Enum.ScreenInsets.None or Enum.ScreenInsets.DeviceSafeInsets
end)

task.delay(1.5, function()
	local camera = workspace.CurrentCamera
	if not alive or not camera or not FULLSCREEN_COVER_NOTCH then
		return
	end
	local gap = camera.ViewportSize - gui.AbsoluteSize
	if gap.X > 2 or gap.Y > 2 then
		logWarn(
			string.format("The UI area is %dx%d px smaller than the screen", math.floor(gap.X), math.floor(gap.Y)),
			"this Roblox version or executor still applies the topbar / notch insets to ScreenGuis",
			"nothing in the script can override that - update Roblox, or run it from a different executor"
		)
	end
end)

local SIZES = {
	UDim2.fromScale(0.4, 0.55),
	UDim2.fromScale(0.6, 0.8),
	UDim2.fromScale(1, 1),
}
local START_SIZE = 1
local sizeIndex = START_SIZE

local main = new("Frame", {
	Name = "MainFrame",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = SIZES[START_SIZE],
	BackgroundColor3 = BG_BASE_COLOR,
	BackgroundTransparency = Theme.MainBgTransparency,
	BorderSizePixel = 0,
	Active = true,
	ClipsDescendants = true,
	Visible = false,
	Parent = gui,
}, {
	corner(0.075),
	ratio(16 / 9),
	new("UIScale", { Name = "PopScale", Scale = 0.7 }),
})
local popScale = main.PopScale
Theme.root = main

Theme.UI_TEXT = { Min = 1, Max = 1 }

do
	local textState = setmetatable({}, { __mode = "k" })
	local factor = 1
	local running = false
	local added = nil
	local token = 0

	local function currentFactor()
		local size = tonumber(Theme.prefs.EditorTextSize) or Theme.TEXT_SIZE.Default
		return math.clamp(size / Theme.TEXT_SIZE.Default, Theme.UI_TEXT.Min, Theme.UI_TEXT.Max)
	end
	Theme.uiTextFactor = currentFactor

	local function isText(inst)
		return inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox")
	end

	local function hasGuiChild(inst)
		for _, child in ipairs(inst:GetChildren()) do
			if child:IsA("GuiObject") then
				return true
			end
		end
		return false
	end

	local function sizeFor(base)
		return math.clamp(math.floor(base * factor + 0.5), 4, 100)
	end

	local function putBack(inst, st)
		if st.conn then
			st.conn:Disconnect()
			st.conn = nil
		end
		if st.mode == "size" and st.base and inst.TextSize ~= st.base then
			inst.TextSize = st.base
		end
		if st.pad then
			if st.padOwn then
				st.pad:Destroy()
			else
				local b = st.basePad
				st.pad.PaddingLeft, st.pad.PaddingRight, st.pad.PaddingTop, st.pad.PaddingBottom = b.Left, b.Right, b.Top, b.Bottom
			end
			st.pad = nil
		end
		if st.cons then
			pcall(function()
				st.cons.MinTextSize = st.consMin
				st.cons.MaxTextSize = st.consMax
			end)
			st.cons = nil
		end
		st.mode = nil
	end

	local function engage(inst, st)
		if inst.TextScaled then
			if inst.AutomaticSize ~= Enum.AutomaticSize.None or hasGuiChild(inst) then
				return
			end
			local pad = inst:FindFirstChildOfClass("UIPadding")
			if pad then
				st.padOwn = false
				st.basePad = { Left = pad.PaddingLeft, Right = pad.PaddingRight, Top = pad.PaddingTop, Bottom = pad.PaddingBottom }
			else
				pad = Instance.new("UIPadding")
				pad.Name = "SynapseTextScale"
				st.padOwn = true
				st.basePad = { Left = UDim.new(), Right = UDim.new(), Top = UDim.new(), Bottom = UDim.new() }
				pad.Parent = inst
			end
			st.pad = pad
			local cons = inst:FindFirstChildOfClass("UITextSizeConstraint")
			if cons then
				st.cons, st.consMax, st.consMin = cons, cons.MaxTextSize, cons.MinTextSize
			end
			st.mode = "scaled"
		else
			st.mode = "size"
			st.base = inst.TextSize
			st.applied = nil
			st.conn = inst:GetPropertyChangedSignal("TextSize"):Connect(function()
				if inst.TextSize == st.applied then
					return
				end
				st.base = inst.TextSize
				local v = sizeFor(st.base)
				st.applied = v
				if inst.TextSize ~= v then
					inst.TextSize = v
				end
			end)
		end
	end

	local function applyOne(inst, st)
		if st.mode == "scaled" then
			local d = 1 - factor
			local l, r, t, b = 0, 0, 0, 0
			local ax, ay = inst.TextXAlignment, inst.TextYAlignment
			if ax == Enum.TextXAlignment.Left then
				r = d
			elseif ax == Enum.TextXAlignment.Right then
				l = d
			else
				l, r = d / 2, d / 2
			end
			if ay == Enum.TextYAlignment.Top then
				b = d
			elseif ay == Enum.TextYAlignment.Bottom then
				t = d
			else
				t, b = d / 2, d / 2
			end
			local base, pad = st.basePad, st.pad
			pad.PaddingLeft = UDim.new(base.Left.Scale + l, base.Left.Offset)
			pad.PaddingRight = UDim.new(base.Right.Scale + r, base.Right.Offset)
			pad.PaddingTop = UDim.new(base.Top.Scale + t, base.Top.Offset)
			pad.PaddingBottom = UDim.new(base.Bottom.Scale + b, base.Bottom.Offset)
			if st.cons then
				pcall(function()
					st.cons.MaxTextSize = math.clamp(math.floor(st.consMax * factor + 0.5), 1, 100)
					st.cons.MinTextSize = math.clamp(math.floor(st.consMin * factor + 0.5), 1, 100)
				end)
			end
		elseif st.mode == "size" then
			local v = sizeFor(st.base)
			st.applied = v
			if inst.TextSize ~= v then
				inst.TextSize = v
			end
		end
	end

	local function track(inst)
		if textState[inst] or not isText(inst) or inst:GetAttribute("NoTextScale") == true or not inst:IsDescendantOf(gui) then
			return
		end
		local st = {}
		textState[inst] = st
		engage(inst, st)
		if st.mode then
			applyOne(inst, st)
		end
	end

	local function deactivate()
		running = false
		if added then
			added:Disconnect()
			added = nil
		end
		for inst, st in pairs(textState) do
			pcall(putBack, inst, st)
			textState[inst] = nil
		end
	end

	local function activate(sync)
		running = true
		added = gui.DescendantAdded:Connect(function(inst)
			if isText(inst) then
				task.defer(function()
					if running and inst.Parent then
						pcall(track, inst)
					end
				end)
			end
		end)
		local all = gui:GetDescendants()
		for i, inst in ipairs(all) do
			if isText(inst) then
				pcall(track, inst)
			end
			if not sync and i % 250 == 0 then
				task.wait()
			end
		end
	end

	local function update(sync)
		local f = currentFactor()
		if f == factor and (running or f == 1) then
			return
		end
		factor = f
		if f == 1 then
			if running then
				deactivate()
			end
		elseif not running then
			activate(sync)
		else
			for inst, st in pairs(textState) do
				if inst.Parent then
					pcall(function()
						if not st.mode then
							engage(inst, st)
						end
						if st.mode then
							applyOne(inst, st)
						end
					end)
				end
			end
		end
	end

	Theme.onPref("EditorTextSize", function()
		token = token + 1
		local mine = token
		task.delay(0.15, function()
			if mine == token then
				pcall(update, false)
			end
		end)
	end)

	function Theme.startTextScale()
		pcall(update, true)
	end
end

local bgImage = new("ImageLabel", {
	Name = "BackgroundImage",
	Image = A.Background,
	ImageColor3 = BG_TINT,
	ImageTransparency = Theme.MainBgImageTransparency,
	ScaleType = Enum.ScaleType.Stretch,
	Position = UDim2.fromScale(0, 0),
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	ZIndex = 0,
	Parent = main,
}, { corner(0.075) })
local sidebarShade = new("Frame", {
	Name = "SidebarShade",
	Size = UDim2.fromScale(0.075, 1),
	BackgroundColor3 = Color3.new(1, 1, 1),
	BorderSizePixel = 0,
	Parent = main,
}, {
	new("UIGradient", {
		Color = ColorSequence.new(Color3.new(0, 0, 0)),
		Transparency = NumberSequence.new(0.75, 1),
	}),
	corner(0.5),
})

task.delay(4, function()
	if alive and windowState == "open" and not main.Visible then
		main.Visible = true
		main.BackgroundTransparency = Theme.MainBgTransparency
		bgImage.ImageTransparency = Theme.MainBgImageTransparency
		popScale.Scale = 1
	end
end)

local sidebar = new("Frame", {
	Name = "Sidebar",
	Size = UDim2.fromScale(0.075, 1),
	BackgroundTransparency = 1,
	Parent = main,
})

new("ImageLabel", {
	Name = "Indicator",
	Image = A.Glow,
	ImageColor3 = PRIMARY,
	AnchorPoint = Vector2.new(0.5, 0.25),
	Position = UDim2.fromScale(0.05, TAB_START_Y - 0.03),
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	Parent = sidebar,
}, { ratio(1) })

local TABS = {
	{ Name = "Admin", Icon = A.Executor },
	{ Name = "Settings", Icon = A.Settings },
}

for i, tab in ipairs(TABS) do
	local btn = new("ImageButton", {
		Name = "SideBtn_" .. tab.Name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, TAB_START_Y + (i - 1) * TAB_STEP),
		Size = UDim2.fromScale(SIDE_ICON_SIZE, SIDE_ICON_SIZE * 0.1),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Parent = sidebar,
	}, {
		ratio(1),
		new("ImageLabel", {
			Image = tab.Icon,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.85, 0.85),
			ScaleType = Enum.ScaleType.Fit,
			BackgroundTransparency = 1,
		}),
	})
	pressFx(btn)
	btn.Activated:Connect(function()
		pcall(Theme.SIDE_FX.dip, btn)
		callHook("OnTab", tab.Name)
	end)
end

new("ImageLabel", {
	Name = "MainLogo",
	Image = A.Logo,
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.fromScale(0.5, 0.03),
	Size = UDim2.fromScale(0.3, LOGO_HEIGHT),
	ScaleType = Enum.ScaleType.Fit,
	BackgroundTransparency = 1,
	ZIndex = 5,
	Parent = main,
})

local navOpen = true
local navBtn = new("TextButton", {
	Name = "SideNavButton",
	Text = "",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.0375, 0.065),
	Size = UDim2.fromScale(0.125, 0.11),
	BackgroundTransparency = 1,
	Rotation = 180,
	ZIndex = 100,
	Parent = main,
}, {
	ratio(1),
	new("ImageLabel", {
		Image = A.Back,
		ImageColor3 = PRIMARY,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.45, 0.45),
		BackgroundTransparency = 1,
	}),
})
pressFx(navBtn)
local navToken = 0
navBtn.Activated:Connect(function()
	navOpen = not navOpen
	navToken = navToken + 1
	local mine = navToken
	local pageArea = main:FindFirstChild("Content")
	if navOpen then
		sidebar.Visible = true
	end
	tween(sidebar, 0.25, { Position = UDim2.fromScale(navOpen and 0 or -0.075, 0) })
	tween(navBtn, 0.25, { Rotation = navOpen and 180 or 0 })
	pcall(Theme.SIDE_FX.dip, navBtn)
	if navOpen then
		pcall(Theme.SIDE_FX.rise, sidebar)
	end
	if pageArea then
		tween(pageArea, 0.25, { Size = UDim2.fromScale(navOpen and 0.925 or 1, 1) })
	end
	if not navOpen then
		task.delay(0.27, function()
			if alive and mine == navToken and not navOpen then
				sidebar.Visible = false
			end
		end)
	end
end)

gui.Destroying:Once(function()
	alive = false
	if Theme.Perf and Theme.Perf.conn then
		Theme.Perf.conn:Disconnect()
	end
	for _, conn in ipairs(connections) do
		conn:Disconnect()
	end
	table.clear(connections)
end)

local showFloat, hideFloat

local popupRefs = {}

local function openWindow(tabName)
	if windowState ~= "hidden" then
		return
	end
	windowState = "opening"
	if hideFloat then
		pcall(hideFloat)
	end
	callHook("OnOpen", tabName)
	if tabName then
		callHook("OnTab", tabName)
	end
	popScale.Scale = 0.3
	main.BackgroundTransparency = 1
	bgImage.ImageTransparency = 1
	main.Visible = true
	tween(main, 0.3, { BackgroundTransparency = Theme.MainBgTransparency })
	tween(bgImage, 0.3, { ImageTransparency = Theme.MainBgImageTransparency })
	tween(popScale, 0.5, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	task.delay(0.55, function()
		if windowState == "opening" then
			windowState = "open"
		end
	end)
end

local function closeWindow()
	if windowState ~= "open" and windowState ~= "opening" then
		return
	end
	windowState = "closing"
	callHook("OnClose")
	tween(main, 0.2, { BackgroundTransparency = 1 })
	tween(bgImage, 0.2, { ImageTransparency = 1 })
	local finished = false
	local function finish()
		if finished or not alive then
			return
		end
		finished = true
		main.Visible = false
		if popupRefs.destroy then
			pcall(popupRefs.destroy)
		end
		windowState = "hidden"
		local ok, err = pcall(showFloat)
		if not ok then
			logWarn(
				"The floating button failed: " .. tostring(err),
				"something it needs was renamed or removed",
				"the window is reopened instead"
			)
			openWindow()
		end
	end
	tween(popScale, 0.22, { Scale = 0.05 }, Enum.EasingStyle.Back, Enum.EasingDirection.In).Completed:Once(finish)
	task.delay(0.6, finish)
end

Theme.TOP_ORB = {
	Size = 0.0703,
	Res = 64,
	Frames = shared.SynapseLowGfx and 1 or 60,
	Duration = 2.5,
	CoordScale = 2, WaveBase = 0.9, WaveRange = 0.035, Freq1 = 2, Freq2 = 1, Freq3 = 4,
	GlowRange = 0.4, GlowMaxAlpha = 0.5, BodyMaxAlpha = 200,
	content = nil,
}
do
	local O = Theme.TOP_ORB
	local res = O.Res
	local count = math.max(O.Frames, 1)
	local okImg, editable = pcall(function()
		return AssetService:CreateEditableImage({ Size = Vector2.new(res, res) })
	end)
	if okImg and editable then
		local function smoothstep(e0, e1, x)
			local t = math.clamp((x - e0) / (e1 - e0), 0, 1)
			return t * t * (3 - 2 * t)
		end

		local function renderFrame(i)
			local buf = buffer.create(res * res * 4)
			local tAngle = (i / count) * 2 * math.pi
			local AA = 1 / O.CoordScale
			local pulse = 0.5 + 0.5 * math.sin(tAngle)
			local reach = O.WaveBase + O.GlowRange + O.WaveRange
			for py = 0, res - 1 do
				local ny = (((py + 0.5) / res) * 2 - 1) * O.CoordScale
				for px = 0, res - 1 do
					local nx = (((px + 0.5) / res) * 2 - 1) * O.CoordScale
					local dist = math.sqrt(nx * nx + ny * ny)
					local a = 0
					if dist <= reach then
						local angle = math.atan2(ny, nx)
						local waveR = O.WaveBase
							+ O.WaveRange * 0.5 * math.sin(tAngle * O.Freq1 + angle * 3)
							+ O.WaveRange * 0.3 * math.sin(tAngle * O.Freq2 - angle * 2)
							+ O.WaveRange * 0.2 * math.sin(tAngle * O.Freq3 + angle * 5)
						waveR = math.clamp(waveR, 0.1, 1.1)
						local d = dist - waveR
						local alphaBody = smoothstep(AA * 0.5, -AA * 0.5, d) * (O.BodyMaxAlpha / 255)
						local alphaGlow = 0
						if d > 0 and d < O.GlowRange then
							alphaGlow = smoothstep(O.GlowRange + AA * 0.5, -AA * 0.5, d) * O.GlowMaxAlpha * (0.7 + 0.3 * pulse)
						end
						a = math.floor(math.clamp(math.max(alphaBody, alphaGlow) * 255, 0, 255) + 0.5)
					end
					buffer.writeu32(buf, (py * res + px) * 4, 16777215 + a * 16777216)
				end
			end
			return buf
		end

		local size = Vector2.new(res, res)
		local frames, ready = {}, false
		local okFirst, content = pcall(function()
			frames[0] = renderFrame(0)
			editable:WritePixelsBuffer(Vector2.zero, size, frames[0])
			return Content.fromObject(editable)
		end)
		if okFirst and content then
			O.content = content
			gui.Destroying:Once(function()
				pcall(function()
					editable:Destroy()
				end)
			end)

			if O.Frames > 1 then
				task.spawn(function()
					for i = 1, count - 1 do
						if not alive then
							return
						end
						frames[i] = renderFrame(i)
						task.wait()
					end
					ready = true
				end)
				local shown = 0
				keepConn(Theme.beat(function()
					if not ready or not alive or not main.Visible then
						return
					end
					local i = math.floor((os.clock() % O.Duration) / O.Duration * count) % count
					if i ~= shown and (Theme.Perf.scale <= 1 or i % Theme.Perf.scale == 0) then
						shown = i
						pcall(function()
							editable:WritePixelsBuffer(Vector2.zero, size, frames[i])
						end)
					end
				end))
			end
		else
			pcall(function()
				editable:Destroy()
			end)
		end
	end
end

local function circleButton(name, x, color, callback)
	local orb = Theme.TOP_ORB
	local useOrb = orb.content ~= nil
	local side = useOrb and orb.Size or TOP_BUTTON_SIZE
	local btn = new("ImageButton", {
		Name = name,
		Image = useOrb and "" or A.TopButton,
		ImageColor3 = (useOrb or TOP_BUTTON_TINT) and color or Color3.new(1, 1, 1),
		ScaleType = Enum.ScaleType.Fit,
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(x, 0.065),
		Size = UDim2.fromScale(side, side * 16 / 9),
		BackgroundTransparency = 1,
		ZIndex = 50,
		Parent = main,
	}, { ratio(1) })
	if useOrb then
		btn.ImageContent = orb.content
	end
	if name ~= "MaximizeButton" then
		pressFx(btn)
	end
	btn.Activated:Connect(callback)
	return btn
end

local isFull = false
local savedPosition = main.Position
local mainRatio = main:FindFirstChildOfClass("UIAspectRatioConstraint")
local mainCorner = main:FindFirstChildOfClass("UICorner")
local cornerSmall = mainCorner and mainCorner.CornerRadius

local function screenAspect()
	local size = gui.AbsoluteSize
	return size.X / math.max(size.Y, 1)
end

local extraCorners = {
	{ corner = bgImage:FindFirstChildOfClass("UICorner"), small = UDim.new(0.075, 0) },
	{ corner = sidebarShade:FindFirstChildOfClass("UICorner"), small = UDim.new(0.5, 0) },
}

local function setWindowSize(index)
	local style, time = Enum.EasingStyle.Quart, 0.45
	if index == #SIZES then
		if not isFull then
			savedPosition = main.Position
		end
		isFull = true
		for _, c in ipairs(extraCorners) do
			tween(c.corner, time, { CornerRadius = UDim.new(0, 0) }, style)
		end
		tween(main, time, { Size = SIZES[index], Position = UDim2.fromScale(0.5, 0.5), Rotation = 0 }, style)
		if mainRatio then
			tween(mainRatio, time, { AspectRatio = screenAspect() }, style)
		end
		if mainCorner then
			tween(mainCorner, time, { CornerRadius = UDim.new(0, 0) }, style)
		end
	else
		local goal = { Size = SIZES[index] }
		if isFull then
			goal.Position = savedPosition
		end
		isFull = false
		for _, c in ipairs(extraCorners) do
			tween(c.corner, time, { CornerRadius = c.small }, style)
		end
		tween(main, time, goal, style)
		if mainRatio then
			tween(mainRatio, time, { AspectRatio = 16 / 9 }, style)
		end
		if mainCorner and cornerSmall then
			tween(mainCorner, time, { CornerRadius = cornerSmall }, style)
		end
	end
end

keepConn(gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
	if isFull and mainRatio then
		mainRatio.AspectRatio = screenAspect()
	end
end))

circleButton("MaximizeButton", 0.91, Color3.fromHex("#58B2FF"), function()
	local wasFull = isFull
	sizeIndex = sizeIndex % #SIZES + 1
	setWindowSize(sizeIndex)
	if Hooks.AnimateWindowSize then
		Hooks.AnimateWindowSize(main:FindFirstChild("MaximizeButton"), wasFull, isFull)
	end
end)
do
	local function closeTint(theme)
		return Theme.TOP_ORB.content and theme.color or theme.sh.close
	end
	local closeBtn = circleButton("CloseButton", 0.9625, closeTint(Theme.cur), function()
		if popupRefs.close and popupRefs.close() then
			return
		end
		closeWindow()
	end)
	Theme.onChange(function(theme)
		if Theme.TOP_ORB.content or TOP_BUTTON_TINT then
			closeBtn.ImageColor3 = closeTint(theme)
		end
	end)
end

do
	local handle = new("Frame", {
		Name = "DragHandle",
		Position = UDim2.fromScale(0, 0),
		Size = UDim2.fromScale(1, 0.12),
		BackgroundTransparency = 1,
		Active = true,
		ZIndex = 40,
		Parent = main,
	})
	local dragInput, startPos, startMouse, dragStamp
	local pressConn

	local function endDrag()
		dragInput = nil
		if pressConn then
			pressConn:Disconnect()
			pressConn = nil
		end
	end

	local function beginDrag(input)
		-- a touch the OS cancelled (notification shade, app switch) never fires End, so a stale grab is dropped
		if dragInput and dragInput ~= input and (os.clock() - (dragStamp or 0) > 2
			or dragInput.UserInputState == Enum.UserInputState.End
			or dragInput.UserInputState == Enum.UserInputState.Cancel) then
			endDrag()
		end
		if isFull or dragInput or not isTap(input) then
			return
		end
		dragInput = input
		dragStamp = os.clock()
		startMouse = input.Position
		startPos = main.Position
		pressConn = input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End or input.UserInputState == Enum.UserInputState.Cancel then
				endDrag()
			end
		end)
	end

	handle.InputBegan:Connect(beginDrag)
	main.InputBegan:Connect(beginDrag)

	keepConn(UserInputService.InputChanged:Connect(function(input)
		if dragInput and (input == dragInput or input.UserInputType == Enum.UserInputType.MouseMovement) then
			if isFull then
				endDrag()
				return
			end
			local d = input.Position - startMouse
			main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
		end
	end))
	keepConn(UserInputService.InputEnded:Connect(function(input)
		if dragInput and (input == dragInput or input.UserInputType == Enum.UserInputType.MouseButton1) then
			endDrag()
		end
	end))
end

do
	local FX = Theme.FLOAT_FX
	local S = {
		TAU = math.pi * 2,
		shown = false,
		press = nil,
		t = 0,
		goal = 0,
		charge = 0,
		kick = 0,
		lift = 0,
		nudge = nil,
		shownAt = os.clock(),
		sparkTimer = 0,
		palette = {},
	}
	local H = {}

	function H.easeOutBack(x)
		local c1 = 1.3
		return 1 + (c1 + 1) * (x - 1) ^ 3 + c1 * (x - 1) ^ 2
	end

	function H.setPalette()
		table.clear(S.palette)
		for _, c in ipairs(FLOAT_GLOW_COLORS) do
			if typeof(c) == "Color3" then
				table.insert(S.palette, c)
			end
		end
		S.count = #S.palette
		S.base = typeof(FLOAT_GLOW_TINT) == "Color3" and FLOAT_GLOW_TINT or S.palette[1] or Color3.fromRGB(215, 215, 215)
	end
	H.setPalette()
	S.cycle = math.max(tonumber(FLOAT_GLOW_CYCLE_TIME) or 5, 0.5)
	S.core = math.clamp(tonumber(FLOAT_GLOW_CORE) or 0, 0, 1)
	S.strength = math.max(tonumber(FLOAT_GLOW_STRENGTH) or 1, 0)

	function H.orbColor(t)
		if not FLOAT_GLOW_CYCLE or S.count < 2 then
			return S.base
		end
		local mf = 0.5 - 0.5 * math.cos(((t - S.shownAt) / S.cycle) * S.TAU)
		local seg = mf * (S.count - 1)
		local i = math.floor(seg)
		local c0 = S.palette[i + 1]
		local c1 = S.palette[i + 2] or S.palette[1]
		return c0:Lerp(c1, seg - i)
	end

	function H.makeTexture(power)
		local res = 96
		local okImg, editable = pcall(function()
			return AssetService:CreateEditableImage({ Size = Vector2.new(res, res) })
		end)
		if not okImg or not editable then
			return nil
		end
		local buf = buffer.create(res * res * 4)
		local half = res / 2
		for y = 0, res - 1 do
			for x = 0, res - 1 do
				local dx, dy = (x + 0.5 - half) / half, (y + 0.5 - half) / half
				local d = math.sqrt(dx * dx + dy * dy)
				local a = 0
				if d < 1 then
					a = (1 - d * d * (3 - 2 * d)) ^ power
				end
				buffer.writeu32(buf, (y * res + x) * 4, 16777215 + math.floor(a * 255 + 0.5) * 16777216)
			end
		end
		local okWrite = pcall(function()
			editable:WritePixelsBuffer(Vector2.zero, Vector2.new(res, res), buf)
		end)
		local okContent, content = false, nil
		if okWrite then
			okContent, content = pcall(function()
				return Content.fromObject(editable)
			end)
		end
		if okWrite and okContent and content then
			return { editable = editable, content = content }
		end
		pcall(function()
			editable:Destroy()
		end)
		return nil
	end

	S.tex = { wide = H.makeTexture(0.64), core = H.makeTexture(1.6) }
	gui.Destroying:Once(function()
		for _, tex in pairs(S.tex) do
			pcall(function()
				tex.editable:Destroy()
			end)
		end
	end)

	function H.glowLayer(name, size, z, parent, rings, peak, power, color)
		local group = new("CanvasGroup", {
			Name = name,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(size, size),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			GroupColor3 = color,
			GroupTransparency = 0.5,
			ZIndex = z,
			Parent = parent,
		})
		local previous = 0
		for i = 1, rings do
			local reached = math.min(peak, 0.97) * ((i - 0.5) / rings) ^ power
			local ringAlpha = 1 - (1 - reached) / (1 - previous)
			previous = reached
			local ringSize = 1 - (i - 1) / rings
			new("Frame", {
				Name = "Ring" .. i,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(ringSize, ringSize),
				BackgroundColor3 = Color3.new(1, 1, 1),
				BackgroundTransparency = 1 - ringAlpha,
				BorderSizePixel = 0,
				ZIndex = i,
				Parent = group,
			}, { new("UICorner", { CornerRadius = UDim.new(0.5, 0) }) })
		end
		return group
	end

	function H.newGlow(name, size, z, parent, color, kind)
		local tex = S.tex[kind]
		if tex then
			return new("ImageLabel", {
				Name = name,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				ImageContent = tex.content,
				ImageColor3 = color,
				ImageTransparency = 0.6,
				ScaleType = Enum.ScaleType.Stretch,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(size, size),
				ZIndex = z,
				Parent = parent,
			})
		end
		return H.glowLayer(name, size, z, parent, 16, 0.95, kind == "core" and 1.8 or 1, color)
	end

	function H.applyGlow(g, size, transparency, color)
		g.Size = UDim2.fromScale(size, size)
		if g.ClassName == "ImageLabel" then
			g.ImageTransparency = transparency
			g.ImageColor3 = color
		else
			g.GroupTransparency = transparency
			g.GroupColor3 = color
		end
	end

	function H.respawn(set, p, now, stale)
		local life = FX.SparkLife * (0.7 + math.random() * 0.6)
		p.born = stale and (now - math.random() * life) or (p.born + p.span)
		p.span = life
		p.ang = math.random() * S.TAU
		p.speed = 0.45 + math.random() * 0.55
		p.size = set.minSize + math.random() * (set.maxSize - set.minSize)
		p.dot.Size = UDim2.fromScale(p.size, p.size)
	end

	function H.newSparks(count, parent, z, spread, minSize, maxSize, strength)
		local set = { list = {}, spread = spread, minSize = minSize, maxSize = maxSize, strength = strength }
		local now = os.clock()
		for i = 1, count do
			local dot = new("Frame", {
				Name = "Spark",
				AnchorPoint = Vector2.new(0.5, 0.5),
				BackgroundColor3 = S.base,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				ZIndex = z,
				Parent = parent,
			}, { new("UICorner", { CornerRadius = UDim.new(0.5, 0) }) })
			local p = { dot = dot, born = now, span = 1, ang = 0, speed = 0.5, size = minSize }
			H.respawn(set, p, now, true)
			set.list[i] = p
		end
		return set
	end

	function H.stepSparks(set, now, color)
		local spread, strength = set.spread, set.strength
		for _, p in ipairs(set.list) do
			local life = (now - p.born) / p.span
			if life >= 1 then
				H.respawn(set, p, now, life > 2)
				life = (now - p.born) / p.span
			end
			local r = p.speed * spread
			p.dot.Position = UDim2.fromScale(0.5 + math.cos(p.ang) * r, 0.5 + math.sin(p.ang) * r)
			p.dot.BackgroundTransparency = FX.SparkTransparency
			p.dot.BackgroundColor3 = color
		end
	end

	local float = new("Frame", {
		Name = "FloatingButton",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = FLOAT_START,
		Size = UDim2.fromScale(FLOAT_SIZE, FLOAT_SIZE),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 2000,
		Parent = gui,
	}, {
		ratio(1),
		new("UIScale", { Name = "PopScale", Scale = 0 }),
	})

	local O = {}
	O.glow = H.newGlow("Glow", FX.HaloMain, 1, float, S.base, "wide")
	O.core = H.newGlow("Core", FX.HaloMain * FX.CoreRatio, 2, float, S.base, "core")
	O.logo = new("ImageLabel", {
		Name = "Logo",
		Image = FLOAT_LOGO,
		ImageTransparency = FX.LogoTransparency,
		ScaleType = Enum.ScaleType.Fit,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(FX.LogoSize, FX.LogoSize),
		BackgroundTransparency = 1,
		ZIndex = 10,
		Parent = float,
	}, { new("UIScale", { Name = "Squash" }) })
	O.sparks = H.newSparks(FX.Sparks, float, 11, FX.SparkSpread, FX.SparkMin, FX.SparkMax, 1)

	function H.headSpring(kind)
		if not FX.HeadSpring or FX.HeadMotion ~= 0 then
			return
		end
		local squash = O.logo:FindFirstChild("Squash")
		if not squash then
			return
		end
		S.headGen = (S.headGen or 0) + 1
		local gen = S.headGen
		if S.headTween then
			S.headTween:Cancel()
		end
		local startScale, settle, dir = 1.05, 0.6, Enum.EasingDirection.Out
		if kind == "in" then
			startScale, settle = 0.9, 0.4
		elseif kind == "out" then
			settle, dir = 0.25, Enum.EasingDirection.In
		end
		S.headTween = tween(squash, 0.15, { Scale = startScale }, Enum.EasingStyle.Linear)
		task.delay(0.15, function()
			if gen ~= S.headGen or not alive then
				return
			end
			S.headTween = tween(squash, settle, { Scale = 1 }, Enum.EasingStyle.Back, dir)
		end)
	end

	O.hit = new("ImageButton", {
		Name = "Hit",
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1.4, 1.4),
		ZIndex = 20,
		Parent = float,
	})

	local subs = {}
	for i, tab in ipairs(TABS) do
		local holder = new("Frame", {
			Name = "Tab_" .. tab.Name,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(FX.SubSize, FX.SubSize),
			BackgroundTransparency = 1,
			Visible = false,
			ZIndex = 6,
			Parent = float,
		}, { new("UIScale", { Name = "Pop", Scale = 0 }) })

		local subGlow = H.newGlow("Glow", FX.HaloSub, 1, holder, S.base, "wide")
		new("ImageLabel", {
			Name = "Icon",
			Image = tab.Icon,
			ScaleType = Enum.ScaleType.Fit,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			ZIndex = 3,
			Parent = holder,
		})
		local fx = new("Frame", {
			Name = "Fx",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1 / FX.SubSize, 1 / FX.SubSize),
			BackgroundTransparency = 1,
			ZIndex = 5,
			Parent = holder,
		})
		local btn = new("ImageButton", {
			Name = "Button",
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1.6, 1.6),
			ZIndex = 8,
			Parent = holder,
		})
		pressFx(btn)
		btn.Activated:Connect(function()
			if S.shown and S.goal == 1 then
				openWindow(tab.Name)
			end
		end)

		subs[i] = {
			holder = holder,
			pop = holder.Pop,
			glow = subGlow,
			sparks = H.newSparks(FX.SubSparks, fx, 5, FX.SubSparkSpread, FX.SubSparkMin, FX.SubSparkMax, FX.SubSparkStrength),
			angle = math.rad(-38 + (i - 1) * 60),
		}
	end

	function H.fitRing()
		local screen = gui.AbsoluteSize
		if screen.X <= 0 or screen.Y <= 0 then
			return
		end
		local reach = (FLOAT_RING + FX.SubSize * 0.65) * math.min(screen.X, screen.Y) * FLOAT_SIZE
		local mx = math.min(0.5, reach / screen.X)
		local my = math.min(0.5, reach / screen.Y)
		local goal = UDim2.fromScale(
			math.clamp(float.Position.X.Scale, mx, 1 - mx),
			math.clamp(float.Position.Y.Scale, my, 1 - my)
		)
		if S.nudge then
			S.nudge:Cancel()
		end
		S.nudge = tween(float, 0.25, { Position = goal })
	end

	keepConn(Theme.beat(function(dt)
		if not alive or not float.Visible then
			return
		end
		local t = os.clock()
		local p = S.press
		if p and (p.input.UserInputState == Enum.UserInputState.End or p.input.UserInputState == Enum.UserInputState.Cancel) then
			S.press = nil
			p = nil
		end

		local holding = p ~= nil and not p.moved and not p.held
		-- nothing is being pressed or animated: 30 Hz is enough
		S.idle = (S.idle or 0) + dt
		local resting = p == nil and S.t == S.goal and S.kick <= 0 and S.charge < 0.01 and S.lift < 0.01
		if resting and S.idle < (shared.SynapseLowGfx and 0.5 or (1 / 30) * Theme.Perf.scale) then
			return
		end
		dt, S.idle = S.idle, 0
		local follow = math.min(1, dt * 14)
		if holding then
			S.charge = math.clamp((t - p.t0) / FLOAT_HOLD_TIME, 0, 1)
		else
			S.charge = S.charge * (1 - follow)
		end
		S.lift = S.lift + ((p ~= nil and p.moved and 1 or 0) - S.lift) * follow
		S.kick = math.max(0, S.kick - dt * 2.8)
		local charge, kick, lift = S.charge, S.kick, S.lift

		local flare = charge * 0.3 + kick * 0.5 + lift * 0.12
		local boost = 1 + charge * 0.1 + kick * 0.3 + lift * 0.08

		local color = H.orbColor(t)
		local coreColor = color:Lerp(Color3.new(0, 0, 0), 0.3)
		local wave = 0.5 + 0.5 * math.sin((t - S.shownAt) * 1.9)
		local range = Theme.FLOAT_GLOW
		local gMin = math.clamp(tonumber(range.Min) or 0.2, 0, 1)
		local gMax = math.clamp(tonumber(range.Max) or 0.8, gMin, 1)
		local level = math.clamp(S.strength * (FX.GlowLevel + FX.GlowBreath * (wave - 0.5)) + flare, gMin, gMax)

		H.applyGlow(O.glow, FX.HaloMain * (0.96 + 0.08 * wave) * boost, 1 - FX.GlowPeak * level, color)
		H.applyGlow(
			O.core,
			FX.HaloMain * FX.CoreRatio * (0.94 + 0.12 * wave) * boost,
			1 - S.core * level,
			coreColor
		)

		local headMotion = FX.HeadMotion
		if headMotion ~= 0 then
			O.logo.Squash.Scale = 1 + headMotion * (-0.18 * charge + 0.22 * kick + 0.1 * lift)
			O.logo.Position = UDim2.fromScale(0.5, 0.5 + headMotion * 0.012 * math.sin(t * 1.8))
		end

		S.sparkTimer = S.sparkTimer + dt
		local doSparks = S.sparkTimer >= (1 / FX.SparkRate) * Theme.Perf.scale
		if doSparks then
			S.sparkTimer = 0
			H.stepSparks(O.sparks, t, color)
		end

		if S.t ~= S.goal or S.t > 0 then
			if S.t ~= S.goal then
				local step = dt / (S.goal > S.t and FX.OpenTime or FX.CloseTime)
				if S.goal > S.t then
					S.t = math.min(S.goal, S.t + step)
				else
					S.t = math.max(S.goal, S.t - step)
				end
			end
			local count = #subs
			for i, s in ipairs(subs) do
				local offset = (i - 1) / math.max(count - 1, 1) * FX.Stagger
				local lp = math.clamp((S.t - offset) / (1 - FX.Stagger), 0, 1)
				local a = s.angle + (1 - lp) * FX.Spin
				local dist = FLOAT_RING * lp
				s.holder.Position = UDim2.fromScale(0.5 + math.cos(a) * dist, 0.5 + math.sin(a) * dist)
				s.pop.Scale = math.max(H.easeOutBack(lp), 0)
				s.holder.Visible = lp > 0

				local ripple = 0.5 + 0.5 * math.sin(t * 2.6 + i * 0.9)
				H.applyGlow(
					s.glow,
					FX.HaloSub * (0.94 + 0.06 * ripple),
					1 - FX.SubGlowPeak * math.clamp(0.8 + 0.2 * ripple + kick * 0.2, 0, 1),
					color
				)
				if doSparks and lp > 0 then
					H.stepSparks(s.sparks, t, color)
				end
			end
		end
	end))

	O.hit.InputBegan:Connect(function(input)
		if S.press and S.press.input ~= input and os.clock() - S.press.t0 > 2 then
			S.press = nil
		end
		if not isTap(input) or S.press or not S.shown then
			return
		end
		local p = {
			input = input,
			start = Vector2.new(input.Position.X, input.Position.Y),
			origin = Vector2.new(float.Position.X.Scale, float.Position.Y.Scale),
			t0 = os.clock(),
			moved = false,
			held = false,
		}
		S.press = p
		task.delay(FLOAT_HOLD_TIME, function()
			if S.press == p and not p.moved and not p.held and S.shown then
				p.held = true
				S.kick = 1
				S.goal = S.goal == 1 and 0 or 1
				H.headSpring(S.goal == 1 and "in" or "out")
				if S.goal == 1 then
					H.fitRing()
				end
			end
		end)
	end)

	keepConn(UserInputService.InputChanged:Connect(function(input)
		local p = S.press
		if not p or not (input == p.input or input.UserInputType == Enum.UserInputType.MouseMovement) then
			return
		end
		local delta = Vector2.new(input.Position.X, input.Position.Y) - p.start
		if not p.moved and delta.Magnitude > 10 then
			p.moved = true
			if S.nudge then
				S.nudge:Cancel()
			end
			if p.held then
				p.origin = Vector2.new(float.Position.X.Scale, float.Position.Y.Scale)
				p.start = Vector2.new(input.Position.X, input.Position.Y)
				delta = Vector2.new(0, 0)
			end
		end
		if p.moved then
			local screen = gui.AbsoluteSize
			local mx = math.min(0.45, float.AbsoluteSize.X * 0.6 / screen.X)
			local my = math.min(0.45, float.AbsoluteSize.Y * 0.6 / screen.Y)
			float.Position = UDim2.fromScale(
				math.clamp(p.origin.X + delta.X / screen.X, mx, 1 - mx),
				math.clamp(p.origin.Y + delta.Y / screen.Y, my, 1 - my)
			)
		end
	end))

	keepConn(UserInputService.InputEnded:Connect(function(input)
		local p = S.press
		if not p then
			return
		end
		local isMouse = p.input.UserInputType == Enum.UserInputType.MouseButton1
		if input == p.input or (isMouse and input.UserInputType == Enum.UserInputType.MouseButton1) then
			S.press = nil
			if not p.held and not p.moved and S.shown then
				openWindow()
			end
		end
	end))

	showFloat = function()
		S.shown = true
		S.shownAt = os.clock()
		S.press, S.t, S.goal, S.charge, S.kick, S.lift = nil, 0, 0, 0, 0, 0
		for _, s in ipairs(subs) do
			s.holder.Visible = false
			s.pop.Scale = 0
		end
		S.headGen = (S.headGen or 0) + 1
		if S.headTween then
			S.headTween:Cancel()
			S.headTween = nil
		end
		if O.logo:FindFirstChild("Squash") then
			O.logo.Squash.Scale = 1
		end
		float.Visible = true
		float.PopScale.Scale = 0
		tween(float.PopScale, 0.5, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		task.delay(0.5, function()
			if S.shown and alive then
				H.headSpring("pop")
			end
		end)
	end

	hideFloat = function()
		if not S.shown then
			return
		end
		S.shown = false
		S.press = nil
		S.goal = 0
		tween(float.PopScale, 0.25, { Scale = 0 }, Enum.EasingStyle.Back, Enum.EasingDirection.In).Completed:Once(function()
			if not S.shown then
				float.Visible = false
				S.t = 0
			end
		end)
	end
end

local content = new("Frame", {
	Name = "Content",
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.fromScale(1, 0),
	Size = UDim2.fromScale(0.925, 1),
	BackgroundTransparency = 1,
	Parent = main,
})

local homeRefs = {}
homeRefs.bridge = {}


local GlowFx = {}
do
	local function key(at, hex)
		return ColorSequenceKeypoint.new(at, Color3.fromHex(hex))
	end

	GlowFx.Colors = ColorSequence.new({
		key(0, "#2A87FF"),
		key(0.25, "#9B4DFF"),
		key(0.5, "#FF2D55"),
		key(0.75, "#9B4DFF"),
		key(1, "#2A87FF"),
	})
	GlowFx.SpinTime = 3.5

	function GlowFx.paint(target)
		local gradient = target:FindFirstChild("GlowGradient")
		if not gradient then
			gradient = new("UIGradient", { Name = "GlowGradient", Parent = target })
		end
		gradient.Color = GlowFx.Colors
		gradient.Rotation = 0
		return gradient
	end

	function GlowFx.spin(gradient)
		gradient.Rotation = 0
		local spin = TweenService:Create(
			gradient,
			TweenInfo.new(GlowFx.SpinTime, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, -1),
			{ Rotation = 360 }
		)
		spin:Play()
		return spin
	end
end

local glowWindow
do
	local LIT = Color3.fromRGB(140, 140, 140)
	local PEAK = Color3.fromRGB(205, 205, 205)
	local RAMP_UP, HOLD, RAMP_DOWN = 0.25, 3, 0.5
	local token = 0
	local breath, spin
	local windowGradient = GlowFx.paint(bgImage)

	local function stopBreath()
		if breath then
			breath:Cancel()
			breath = nil
		end
	end

	glowWindow = function()
		if not alive or shared.SynapseLowGfx then
			return
		end
		token += 1
		local mine = token
		stopBreath()
		if not spin then
			spin = GlowFx.spin(windowGradient)
		end
		tween(bgImage, RAMP_UP, { ImageColor3 = LIT }).Completed:Once(function()
			if mine ~= token or not alive then
				return
			end
			breath = TweenService:Create(
				bgImage,
				TweenInfo.new(0.75, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
				{ ImageColor3 = PEAK }
			)
			breath:Play()
		end)
		task.delay(HOLD, function()
			if mine ~= token or not alive then
				return
			end
			stopBreath()
			tween(bgImage, RAMP_DOWN, { ImageColor3 = BG_TINT })
			task.delay(RAMP_DOWN, function()
				if mine == token and spin then
					spin:Cancel()
					spin = nil
				end
			end)
		end)
	end
end

local showToast
do
	local UNIT = 12 / 1080
	local RISE = 0.03
	local WHITE = Color3.new(1, 1, 1)

	local function gradient(a, b, c, d)
		return ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromHex(a)),
			ColorSequenceKeypoint.new(0.33, Color3.fromHex(b)),
			ColorSequenceKeypoint.new(0.66, Color3.fromHex(c)),
			ColorSequenceKeypoint.new(1, Color3.fromHex(d)),
		})
	end
	local BLUE = gradient("#A8A8A8", "#C2C2C2", "#969696", "#848484")
	local STYLES = {
		confirm = { glow = A.ToastGlow, colors = BLUE, button = "Confirm" },
		info = { glow = A.ToastGlow, colors = BLUE, button = "Ok" },
		error = { glow = A.ToastGlowError, colors = gradient("#FA3232", "#F47373", "#FF3838", "#FF2929"), button = "Ok" },
		success = { glow = A.ToastGlowSuccess, colors = gradient("#17FD4D", "#73F591", "#38FF67", "#1DFF52"), button = "Ok" },
	}

	local isOpen = false
	local TOAST_HIDES_WINDOW = true
	local TOAST_DIM = 0.25

	showToast = function(opts)
		if isOpen or not alive or not main.Visible then
			return
		end
		isOpen = true
		local hidMain = false
		if TOAST_HIDES_WINDOW then
			main.Visible = false
			hidMain = true
		end
		local style = STYLES[opts.style or "confirm"] or STYLES.confirm
		local closing = false
		local glowLoop

		local function unit()
			local s = gui.AbsoluteSize
			return math.max(4, math.min(s.X, s.Y) * UNIT)
		end
		local u = unit()

		local overlay = new("TextButton", {
			Name = "Toast",
			Text = "",
			AutoButtonColor = false,
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = 1499,
			Parent = gui,
		})

		local column = new("Frame", {
			Name = "Texts",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.1 + RISE),
			Size = UDim2.fromScale(0.7, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = 3,
			Parent = overlay,
		}, {
			new("UIListLayout", {
				FillDirection = Enum.FillDirection.Vertical,
				HorizontalAlignment = Enum.HorizontalAlignment.Center,
				SortOrder = Enum.SortOrder.LayoutOrder,
			}),
		})

		local title = new("TextLabel", {
			Name = "Title",
			LayoutOrder = 1,
			Text = opts.title or "",
			FontFace = FONT.Title,
			TextColor3 = WHITE,
			TextSize = math.min(100, u * 10),
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextTransparency = 1,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Parent = column,
		}, {
			new("UIPadding", { PaddingTop = UDim.new(0, u), PaddingBottom = UDim.new(0, u) }),
			new("UIGradient", { Color = style.colors, Rotation = 210 }),
		})

		local body = new("TextLabel", {
			Name = "Question",
			LayoutOrder = 2,
			Text = opts.text or "",
			FontFace = FONT.Title,
			TextColor3 = WHITE,
			TextSize = math.min(100, u * 6),
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextTransparency = 1,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromScale(1, 0),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Parent = column,
		}, {
			new("UIPadding", { PaddingTop = UDim.new(0, u), PaddingBottom = UDim.new(0, u) }),
		})

		local button = new("TextButton", {
			Name = "ConfirmButton",
			Text = style.button,
			FontFace = FONT.Title,
			TextColor3 = WHITE,
			TextSize = math.min(100, u * 4),
			TextTransparency = 1,
			AutoButtonColor = false,
			AutomaticSize = Enum.AutomaticSize.XY,
			Size = UDim2.fromOffset(0, 0),
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.6),
			BackgroundColor3 = WHITE,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = 9,
			Parent = overlay,
		}, {
			new("UIPadding", {
				PaddingLeft = UDim.new(0, u * 3.5),
				PaddingRight = UDim.new(0, u * 3.5),
				PaddingTop = UDim.new(0, u * 3),
				PaddingBottom = UDim.new(0, u * 3),
			}),
			corner(0.5),
		})
		pressFx(button)

		local glow = new("ImageLabel", {
			Name = "ConfirmGlow",
			Image = style.glow,
			ImageTransparency = 1,
			ScaleType = Enum.ScaleType.Stretch,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = 10,
			Parent = overlay,
		})
		local function placeGlow()
			if closing or not glow.Parent then
				return
			end
			local size = button.AbsoluteSize
			local pos = button.AbsolutePosition - overlay.AbsolutePosition
			local gw, gh = size.X * 2, size.Y * 4
			glow.Size = UDim2.fromOffset(gw, gh)
			glow.Position = UDim2.fromOffset(pos.X - (gw - size.X) / 2, pos.Y - (gh - size.Y) / 3)
		end
		button:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeGlow)
		button:GetPropertyChangedSignal("AbsolutePosition"):Connect(placeGlow)
		task.defer(placeGlow)

		local sizeConn = gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			if closing then
				return
			end
			local nu = unit()
			title.TextSize = math.min(100, nu * 10)
			body.TextSize = math.min(100, nu * 6)
			button.TextSize = math.min(100, nu * 4)
		end)

		local function close(confirmed)
			if closing then
				return
			end
			closing = true
			isOpen = false
			if hidMain then
				hidMain = false
				if alive then
					main.Visible = true
				end
			end
			sizeConn:Disconnect()
			if glowLoop then
				glowLoop:Cancel()
				glowLoop = nil
			end
			tween(overlay, 0.2, { BackgroundTransparency = 1 })
			tween(title, 0.2, { TextTransparency = 1 })
			tween(body, 0.2, { TextTransparency = 1 })
			tween(button, 0.2, { BackgroundTransparency = 1, TextTransparency = 1 })
			tween(glow, 0.2, { ImageTransparency = 1 })
			task.delay(0.25, function()
				overlay:Destroy()
			end)
			if confirmed and alive and opts.onConfirm then
				local ok, err = pcall(opts.onConfirm)
				if not ok then
					logWarn(
						"The toast's confirm action raised an error: " .. tostring(err),
						"the code behind the Confirm button failed",
						"check the Hooks you set - the UI itself keeps working"
					)
				end
			end
		end

		overlay.Activated:Connect(function()
			close(false)
		end)
		button.Activated:Connect(function()
			close(true)
		end)

		tween(overlay, 0.25, { BackgroundTransparency = TOAST_DIM })
		tween(title, 0.3, { TextTransparency = 0 })
		tween(body, 0.3, { TextTransparency = 0 })
		tween(column, 0.4, { Position = UDim2.fromScale(0.5, 0.1) }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		tween(button, 0.3, { BackgroundTransparency = 0.8, TextTransparency = 0 })
		tween(glow, 0.3, { ImageTransparency = 0 }).Completed:Once(function()
			if closing or not glow.Parent then
				return
			end
			glowLoop = TweenService:Create(
				glow,
				TweenInfo.new(1.5, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
				{ ImageTransparency = 0.5 }
			)
			glowLoop:Play()
		end)
	end
end

-- Notifications: small, transparent squircle toasts at the top of the screen, right or left (Sys.notifyCfg.side).
-- Sys.notify(title, text, kind)   title may be nil (single line);  kind = "info" | "success" | "error" | "warn"
-- Layout: [SynapseCMD logo]  message.  The kind only tints the thin outline.
do
	local MAX_SHOWN = 4
	local GAP = 8
	local EDGE = 12

	local STYLES = {
		info = Color3.fromRGB(150, 150, 150),
		success = Color3.fromHex("#17FD4D"),
		error = Color3.fromHex("#FA3232"),
		warn = Color3.fromHex("#F59E0B"),
	}

	local container
	local active = {}
	local serial = 0

	local function place()
		local right = Sys.notifyCfg.side ~= "Left"
		local width = math.clamp(gui.AbsoluteSize.X * 0.22, 190, 270)
		-- top-left keeps clear of Roblox's own menu and chat buttons
		local top = right and EDGE or 56
		container.AnchorPoint = Vector2.new(right and 1 or 0, 0)
		container.Position = UDim2.new(right and 1 or 0, right and -EDGE or EDGE, 0, top)
		container.Size = UDim2.fromOffset(width, 0)
		return right, width
	end

	local function ensureContainer()
		if container and container.Parent then
			return
		end
		container = new("Frame", {
			Name = "Notifications",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			AutomaticSize = Enum.AutomaticSize.Y,
			ZIndex = 1600,
			Parent = gui,
		}, {
			new("UIListLayout", {
				FillDirection = Enum.FillDirection.Vertical,
				SortOrder = Enum.SortOrder.LayoutOrder,
				Padding = UDim.new(0, GAP),
			}),
		})
		active = {}
	end

	local function dismiss(entry, instant)
		if entry.closed then
			return
		end
		entry.closed = true
		for i, e in ipairs(active) do
			if e == entry then
				table.remove(active, i)
				break
			end
		end
		local function finish()
			if entry.holder then
				entry.holder:Destroy()
			end
		end
		if instant or not entry.card.Parent then
			finish()
			return
		end
		local off = entry.right and (entry.width + EDGE + 40) or -(entry.width + EDGE + 40)
		tween(entry.card, 0.25, { Position = UDim2.new(0, off, 0, 0) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		task.delay(0.27, finish)
	end

	local function show(title, text, kind)
		if not alive then
			return
		end
		ensureContainer()
		local accent = STYLES[kind] or STYLES.info
		local right, width = place()
		local base = math.clamp(gui.AbsoluteSize.Y / 48, 11, 16)
		local logoSize = math.floor(base * 2.2)
		local gapX = 10
		local duration = math.clamp(tonumber(Sys.notifyCfg.duration) or 3.5, 1, 15)

		text = tostring(text or "")
		text = string.upper(string.sub(text, 1, 1)) .. string.sub(text, 2)

		while #active >= MAX_SHOWN do
			dismiss(active[1], true)
		end

		serial += 1
		local holder = new("Frame", {
			Name = "Holder",
			LayoutOrder = serial,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			Parent = container,
		})

		local off = right and (width + EDGE + 40) or -(width + EDGE + 40)
		local card = new("TextButton", {
			Name = "Card",
			Text = "",
			AutoButtonColor = false,
			BackgroundColor3 = Color3.fromRGB(8, 8, 8),
			BackgroundTransparency = 0.3,
			BorderSizePixel = 0,
			Position = UDim2.new(0, off, 0, 0),
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			Parent = holder,
		}, {
			new("UICorner", { CornerRadius = UDim.new(0.32, 0) }),
			new("UIStroke", {
				Color = accent,
				Thickness = 1,
				Transparency = 0.72,
				ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			}),
		})

		local content = new("Frame", {
			Name = "Content",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			Parent = card,
		}, {
			new("UIPadding", {
				PaddingLeft = UDim.new(0, 12),
				PaddingRight = UDim.new(0, 14),
				PaddingTop = UDim.new(0, 9),
				PaddingBottom = UDim.new(0, 9),
			}),
			new("UIListLayout", {
				FillDirection = Enum.FillDirection.Horizontal,
				SortOrder = Enum.SortOrder.LayoutOrder,
				VerticalAlignment = Enum.VerticalAlignment.Center,
				Padding = UDim.new(0, gapX),
			}),
		})

		new("ImageLabel", {
			Name = "Logo",
			LayoutOrder = 1,
			Image = A.Logo,
			ScaleType = Enum.ScaleType.Fit,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Size = UDim2.fromOffset(logoSize, logoSize),
			Parent = content,
		})

		local column = new("Frame", {
			Name = "Texts",
			LayoutOrder = 2,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Size = UDim2.new(1, -(logoSize + gapX), 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			Parent = content,
		}, {
			new("UIListLayout", {
				FillDirection = Enum.FillDirection.Vertical,
				SortOrder = Enum.SortOrder.LayoutOrder,
				Padding = UDim.new(0, 1),
			}),
		})

		local hasTitle = title ~= nil and tostring(title) ~= ""
		if hasTitle then
			new("TextLabel", {
				Name = "Title",
				LayoutOrder = 1,
				Text = tostring(title),
				FontFace = FONT.Title,
				TextColor3 = Color3.new(1, 1, 1),
				TextSize = math.floor(base),
				TextXAlignment = Enum.TextXAlignment.Left,
				TextWrapped = true,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				Parent = column,
			})
		end

		new("TextLabel", {
			Name = "Text",
			LayoutOrder = 2,
			Text = text,
			FontFace = hasTitle and FONT.Description or FONT.Body,
			TextColor3 = hasTitle and Color3.fromRGB(200, 200, 200) or Color3.new(1, 1, 1),
			TextSize = math.floor(hasTitle and base * 0.92 or base),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextWrapped = true,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			Parent = column,
		})

		local entry = { holder = holder, card = card, right = right, width = width }
		active[#active + 1] = entry

		tween(card, 0.4, { Position = UDim2.new(0, 0, 0, 0) }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		card.Activated:Connect(function()
			dismiss(entry)
		end)
		task.delay(duration, function()
			dismiss(entry)
		end)
	end

	Sys.notify = function(title, text, kind)
		local ok, err = pcall(show, title, text, kind)
		if not ok then
			warn(LOG_TAG .. "notification failed: " .. tostring(err))
		end
	end
end

local openInstantCode

local UiLang = { index = 1 }
do
	local RAW = {
		{ "Welcome", "Benvenuto", "Chào mừng", "Bem-vindo", "Selamat datang", "Добро пожаловать", "Willkommen", "Bienvenido", "Bienvenue", "欢迎", "ようこそ", "مرحبًا بك", "स्वागत है", "ยินดีต้อนรับ" },
		{ "Best Scripts", "Migliori script", "Script hay nhất", "Melhores scripts", "Skrip terbaik", "Лучшие скрипты", "Beste Skripte", "Mejores scripts", "Meilleurs scripts", "最佳脚本", "おすすめスクリプト", "أفضل السكربتات", "सर्वश्रेष्ठ स्क्रिप्ट", "สคริปต์ยอดเยี่ยม" },
		{ "Finding the best scripts...", "Cerco i migliori script...", "Đang tìm script hay nhất...", "Procurando os melhores scripts...", "Mencari skrip terbaik...", "Поиск лучших скриптов...", "Suche die besten Skripte...", "Buscando los mejores scripts...", "Recherche des meilleurs scripts...", "正在查找最佳脚本...", "おすすめスクリプトを検索中...", "جارٍ البحث عن أفضل السكربتات...", "सर्वश्रेष्ठ स्क्रिप्ट खोज रहे हैं...", "กำลังค้นหาสคริปต์ยอดเยี่ยม..." },
		{ "No scripts found. Tap to try again", "Nessuno script trovato. Tocca per riprovare", "Không tìm thấy script. Chạm để thử lại", "Nenhum script encontrado. Toque para tentar novamente", "Skrip tidak ditemukan. Ketuk untuk coba lagi", "Скрипты не найдены. Нажмите, чтобы повторить", "Keine Skripte gefunden. Tippen, um es erneut zu versuchen", "No se encontraron scripts. Toca para reintentar", "Aucun script trouvé. Touchez pour réessayer", "未找到脚本。点击重试", "スクリプトが見つかりません。タップして再試行", "لم يتم العثور على سكربتات. اضغط للمحاولة مرة أخرى", "कोई स्क्रिप्ट नहीं मिली। दोबारा कोशिश करने के लिए टैप करें", "ไม่พบสคริปต์ แตะเพื่อลองอีกครั้ง" },
		{ "Couldn't load scripts. Tap to try again", "Impossibile caricare gli script. Tocca per riprovare", "Không thể tải script. Chạm để thử lại", "Não foi possível carregar os scripts. Toque para tentar novamente", "Gagal memuat skrip. Ketuk untuk coba lagi", "Не удалось загрузить скрипты. Нажмите, чтобы повторить", "Skripte konnten nicht geladen werden. Tippen, um es erneut zu versuchen", "No se pudieron cargar los scripts. Toca para reintentar", "Impossible de charger les scripts. Touchez pour réessayer", "无法加载脚本。点击重试", "スクリプトを読み込めませんでした。タップして再試行", "تعذر تحميل السكربتات. اضغط للمحاولة مرة أخرى", "स्क्रिप्ट लोड नहीं हो सकीं। दोबारा कोशिश करने के लिए टैप करें", "โหลดสคริปต์ไม่ได้ แตะเพื่อลองอีกครั้ง" },
		{ "Let's talk", "Parliamo", "Hãy trò chuyện", "Vamos conversar", "Ayo ngobrol", "Давайте поговорим", "Lass uns reden", "Hablemos", "Parlons", "聊聊吧", "話しましょう", "لنتحدث", "चलो बात करें", "มาคุยกัน" },
		{ "Hello! I'm Synapse!", "Ciao! Sono Synapse!", "Xin chào! Tôi là Synapse!", "Olá! Eu sou Synapse!", "Halo! Saya Synapse!", "Привет! Я Synapse!", "Hallo! Ich bin Synapse!", "Hola! Soy Synapse!", "Bonjour! Je suis Synapse!", "你好！我是 Synapse！", "こんにちは！私は Synapse です！", "مرحبًا! أنا Synapse!", "नमस्ते! मैं Synapse हूँ!", "สวัสดี! ฉันคือ Synapse!" },
		{ "Let's explore", "Esploriamo", "Cùng khám phá", "Vamos explorar", "Ayo jelajahi", "Давайте исследуем", "Lass uns entdecken", "Exploremos", "Explorons", "一起探索", "探索しよう", "لنستكشف", "चलो खोजें", "มาสำรวจกัน" },
		{ "Powered by:", "Offerto da:", "Cung cấp bởi:", "Fornecido por:", "Didukung oleh:", "При поддержке:", "Bereitgestellt von:", "Con tecnología de:", "Propulsé par :", "技术支持：", "提供元：", "مدعوم من:", "द्वारा संचालित:", "ขับเคลื่อนโดย:" },
		{ "Search...", "Cerca...", "Tìm kiếm...", "Pesquisar...", "Cari...", "Поиск...", "Suchen...", "Buscar...", "Rechercher...", "搜索...", "検索...", "بحث...", "खोजें...", "ค้นหา..." },
		{ "Popular", "Popolari", "Phổ biến", "Populares", "Populer", "Популярные", "Beliebt", "Populares", "Populaires", "热门", "人気", "الأكثر شعبية", "लोकप्रिय", "ยอดนิยม" },
		{ "Newest", "Più recenti", "Mới nhất", "Mais recentes", "Terbaru", "Новейшие", "Neueste", "Más recientes", "Plus récents", "最新", "新着", "الأحدث", "नवीनतम", "ล่าสุด" },
		{ "Trending", "In tendenza", "Thịnh hành", "Em alta", "Tren", "В тренде", "Im Trend", "Tendencias", "Tendances", "趋势", "トレンド", "الرائجة", "ट्रेंडिंग", "มาแรง" },
		{ "Explore categories", "Esplora le categorie", "Khám phá danh mục", "Explorar categorias", "Jelajahi kategori", "Обзор категорий", "Kategorien entdecken", "Explorar categorías", "Explorer les catégories", "浏览分类", "カテゴリを探す", "استكشف الفئات", "श्रेणियाँ देखें", "สำรวจหมวดหมู่" },
		{ "All", "Tutti", "Tất cả", "Todos", "Semua", "Все", "Alle", "Todos", "Tous", "全部", "すべて", "الكل", "सभी", "ทั้งหมด" },
		{ "Verified", "Verificati", "Đã xác minh", "Verificados", "Terverifikasi", "Проверенные", "Verifiziert", "Verificados", "Vérifiés", "已验证", "認証済み", "موثّقة", "सत्यापित", "ยืนยันแล้ว" },
		{ "Suggested", "Consigliati", "Gợi ý", "Sugeridos", "Disarankan", "Рекомендуемые", "Empfohlen", "Sugeridos", "Suggérés", "推荐", "おすすめ", "مقترحة", "सुझाए गए", "แนะนำ" },
		{ "Favourites", "Preferiti", "Yêu thích", "Favoritos", "Favorit", "Избранное", "Favoriten", "Favoritos", "Favoris", "收藏", "お気に入り", "المفضلة", "पसंदीदा", "รายการโปรด" },
		{ "Server", "Server", "Máy chủ", "Servidor", "Server", "Сервер", "Server", "Servidor", "Serveur", "服务器", "サーバー", "الخادم", "सर्वर", "เซิร์ฟเวอร์" },
		{ "Find server", "Trova server", "Tìm máy chủ", "Encontrar servidor", "Cari server", "Найти сервер", "Server finden", "Buscar servidor", "Trouver un serveur", "查找服务器", "サーバーを探す", "ابحث عن خادم", "सर्वर खोजें", "ค้นหาเซิร์ฟเวอร์" },
		{ "Favourite Scripts", "Script preferiti", "Script yêu thích", "Scripts favoritos", "Skrip favorit", "Избранные скрипты", "Lieblingsskripte", "Scripts favoritos", "Scripts favoris", "收藏的脚本", "お気に入りスクリプト", "السكربتات المفضلة", "पसंदीदा स्क्रिप्ट", "สคริปต์โปรด" },
		{ "Explore your saved scripts", "Esplora i tuoi script salvati", "Khám phá script đã lưu", "Explore seus scripts salvos", "Jelajahi skrip tersimpan", "Ваши сохранённые скрипты", "Gespeicherte Skripte entdecken", "Explora tus scripts guardados", "Explorez vos scripts enregistrés", "浏览已保存的脚本", "保存したスクリプトを探す", "استكشف سكربتاتك المحفوظة", "सहेजी गई स्क्रिप्ट देखें", "สำรวจสคริปต์ที่บันทึกไว้" },
		{ "Find server...", "Trova server...", "Tìm máy chủ...", "Encontrar servidor...", "Cari server...", "Найти сервер...", "Server finden...", "Buscar servidor...", "Trouver un serveur...", "查找服务器...", "サーバーを探す...", "ابحث عن خادم...", "सर्वर खोजें...", "ค้นหาเซิร์ฟเวอร์..." },
		{ "{1} 👤 Plrs", "{1} 👤 giocatori", "{1} 👤 người chơi", "{1} 👤 jogadores", "{1} 👤 pemain", "{1} 👤 игроков", "{1} 👤 Spieler", "{1} 👤 jugadores", "{1} 👤 joueurs", "{1} 👤 玩家", "{1} 👤 人", "{1} 👤 لاعب", "{1} 👤 खिलाड़ी", "{1} 👤 ผู้เล่น" },
		{ "Join Server", "Entra nel server", "Vào máy chủ", "Entrar no servidor", "Gabung server", "Войти на сервер", "Server beitreten", "Unirse al servidor", "Rejoindre le serveur", "加入服务器", "サーバーに参加", "انضم إلى الخادم", "सर्वर में शामिल हों", "เข้าร่วมเซิร์ฟเวอร์" },
		{ "Confirm to join the server", "Conferma per entrare nel server", "Xác nhận để vào máy chủ", "Confirme para entrar no servidor", "Konfirmasi untuk bergabung ke server", "Подтвердите вход на сервер", "Bestätigen, um dem Server beizutreten", "Confirma para unirte al servidor", "Confirmez pour rejoindre le serveur", "确认加入服务器", "サーバーへの参加を確認", "أكّد للانضمام إلى الخادم", "सर्वर में शामिल होने की पुष्टि करें", "ยืนยันเพื่อเข้าร่วมเซิร์ฟเวอร์" },
		{ "Creation date:", "Data di creazione:", "Ngày tạo:", "Data de criação:", "Tanggal dibuat:", "Дата создания:", "Erstellungsdatum:", "Fecha de creación:", "Date de création :", "创建日期：", "作成日：", "تاريخ الإنشاء:", "बनाने की तारीख:", "วันที่สร้าง:" },
		{ "DESCRIPTION", "DESCRIZIONE", "MÔ TẢ", "DESCRIÇÃO", "DESKRIPSI", "ОПИСАНИЕ", "BESCHREIBUNG", "DESCRIPCIÓN", "DESCRIPTION", "描述", "説明", "الوصف", "विवरण", "คำอธิบาย" },
		{ "Loading description...", "Caricamento descrizione...", "Đang tải mô tả...", "Carregando descrição...", "Memuat deskripsi...", "Загрузка описания...", "Beschreibung wird geladen...", "Cargando descripción...", "Chargement de la description...", "正在加载描述...", "説明を読み込み中...", "جارٍ تحميل الوصف...", "विवरण लोड हो रहा है...", "กำลังโหลดคำอธิบาย..." },
		{ "Couldn't load the description. Check your connection and open the script again.", "Impossibile caricare la descrizione. Controlla la connessione e riapri lo script.", "Không thể tải mô tả. Hãy kiểm tra kết nối và mở lại script.", "Não foi possível carregar a descrição. Verifique sua conexão e abra o script novamente.", "Gagal memuat deskripsi. Periksa koneksi Anda dan buka skrip lagi.", "Не удалось загрузить описание. Проверьте подключение и откройте скрипт снова.", "Beschreibung konnte nicht geladen werden. Prüfe deine Verbindung und öffne das Skript erneut.", "No se pudo cargar la descripción. Revisa tu conexión y abre el script de nuevo.", "Impossible de charger la description. Vérifiez votre connexion et rouvrez le script.", "无法加载描述。请检查网络连接并重新打开脚本。", "説明を読み込めませんでした。接続を確認して、もう一度スクリプトを開いてください。", "تعذر تحميل الوصف. تحقق من اتصالك وافتح السكربت مرة أخرى.", "विवरण लोड नहीं हो सका। अपना कनेक्शन जाँचें और स्क्रिप्ट दोबारा खोलें।", "โหลดคำอธิบายไม่ได้ ตรวจสอบการเชื่อมต่อแล้วเปิดสคริปต์อีกครั้ง" },
		{ "Couldn't get the script. Check your connection", "Impossibile ottenere lo script. Controlla la connessione", "Không thể lấy script. Hãy kiểm tra kết nối", "Não foi possível obter o script. Verifique sua conexão", "Gagal mengambil skrip. Periksa koneksi Anda", "Не удалось получить скрипт. Проверьте подключение", "Skript konnte nicht abgerufen werden. Prüfe deine Verbindung", "No se pudo obtener el script. Revisa tu conexión", "Impossible d'obtenir le script. Vérifiez votre connexion", "无法获取脚本。请检查网络连接", "スクリプトを取得できませんでした。接続を確認してください", "تعذر الحصول على السكربت. تحقق من اتصالك", "स्क्रिप्ट नहीं मिल सकी। अपना कनेक्शन जाँचें", "ไม่สามารถรับสคริปต์ได้ ตรวจสอบการเชื่อมต่อของคุณ" },
		{ "The editor is not available", "L'editor non è disponibile", "Trình soạn thảo không khả dụng", "O editor não está disponível", "Editor tidak tersedia", "Редактор недоступен", "Der Editor ist nicht verfügbar", "El editor no está disponible", "L'éditeur n'est pas disponible", "编辑器不可用", "エディタは利用できません", "المحرر غير متاح", "एडिटर उपलब्ध नहीं है", "ตัวแก้ไขไม่พร้อมใช้งาน" },
		{ "Script error: {1}", "Errore dello script: {1}", "Lỗi script: {1}", "Erro no script: {1}", "Kesalahan skrip: {1}", "Ошибка скрипта: {1}", "Skriptfehler: {1}", "Error del script: {1}", "Erreur du script : {1}", "脚本错误：{1}", "スクリプトエラー：{1}", "خطأ في السكربت: {1}", "स्क्रिप्ट त्रुटि: {1}", "สคริปต์ผิดพลาด: {1}" },
		{ "Execute is not available (Hooks.OnRun)", "Esecuzione non disponibile (Hooks.OnRun)", "Không thể thực thi (Hooks.OnRun)", "Executar não está disponível (Hooks.OnRun)", "Eksekusi tidak tersedia (Hooks.OnRun)", "Выполнение недоступно (Hooks.OnRun)", "Ausführen ist nicht verfügbar (Hooks.OnRun)", "Ejecutar no está disponible (Hooks.OnRun)", "Exécuter n'est pas disponible (Hooks.OnRun)", "无法执行 (Hooks.OnRun)", "実行は利用できません (Hooks.OnRun)", "التنفيذ غير متاح (Hooks.OnRun)", "निष्पादन उपलब्ध नहीं है (Hooks.OnRun)", "ไม่สามารถรันได้ (Hooks.OnRun)" },
		{ "The script could not run", "Impossibile eseguire lo script", "Không thể chạy script", "Não foi possível executar o script", "Skrip tidak dapat dijalankan", "Не удалось запустить скрипт", "Das Skript konnte nicht ausgeführt werden", "No se pudo ejecutar el script", "Impossible d'exécuter le script", "脚本无法运行", "スクリプトを実行できませんでした", "تعذر تشغيل السكربت", "स्क्रिप्ट नहीं चल सकी", "ไม่สามารถรันสคริปต์ได้" },
		{ "Edit", "Modifica", "Chỉnh sửa", "Editar", "Edit", "Изменить", "Bearbeiten", "Editar", "Modifier", "编辑", "編集", "تعديل", "संपादित करें", "แก้ไข" },
		{ "Copy", "Copia", "Sao chép", "Copiar", "Salin", "Копировать", "Kopieren", "Copiar", "Copier", "复制", "コピー", "نسخ", "कॉपी करें", "คัดลอก" },
		{ "Execute", "Esegui", "Thực thi", "Executar", "Eksekusi", "Выполнить", "Ausführen", "Ejecutar", "Exécuter", "执行", "実行", "تنفيذ", "निष्पादित करें", "รัน" },
		{ "Unknown game", "Gioco sconosciuto", "Game không xác định", "Jogo desconhecido", "Game tidak dikenal", "Неизвестная игра", "Unbekanntes Spiel", "Juego desconocido", "Jeu inconnu", "未知游戏", "不明なゲーム", "لعبة غير معروفة", "अज्ञात गेम", "เกมที่ไม่รู้จัก" },
		{ "Loading scripts...", "Caricamento script...", "Đang tải script...", "Carregando scripts...", "Memuat skrip...", "Загрузка скриптов...", "Skripte werden geladen...", "Cargando scripts...", "Chargement des scripts...", "正在加载脚本...", "スクリプトを読み込み中...", "جارٍ تحميل السكربتات...", "स्क्रिप्ट लोड हो रही हैं...", "กำลังโหลดสคริปต์..." },
		{ "Loading servers...", "Caricamento server...", "Đang tải máy chủ...", "Carregando servidores...", "Memuat server...", "Загрузка серверов...", "Server werden geladen...", "Cargando servidores...", "Chargement des serveurs...", "正在加载服务器...", "サーバーを読み込み中...", "جارٍ تحميل الخوادم...", "सर्वर लोड हो रहे हैं...", "กำลังโหลดเซิร์ฟเวอร์..." },
		{ "Loading more...", "Caricamento altro...", "Đang tải thêm...", "Carregando mais...", "Memuat lebih banyak...", "Загрузка ещё...", "Mehr wird geladen...", "Cargando más...", "Chargement de plus...", "正在加载更多...", "さらに読み込み中...", "جارٍ تحميل المزيد...", "और लोड हो रहा है...", "กำลังโหลดเพิ่มเติม..." },
		{ "Couldn't load scripts - tap to try again", "Impossibile caricare gli script - tocca per riprovare", "Không thể tải script - chạm để thử lại", "Não foi possível carregar os scripts - toque para tentar novamente", "Gagal memuat skrip - ketuk untuk coba lagi", "Не удалось загрузить скрипты - нажмите, чтобы повторить", "Skripte konnten nicht geladen werden - tippen zum Wiederholen", "No se pudieron cargar los scripts - toca para reintentar", "Impossible de charger les scripts - touchez pour réessayer", "无法加载脚本 - 点击重试", "スクリプトを読み込めません - タップして再試行", "تعذر تحميل السكربتات - اضغط للمحاولة مرة أخرى", "स्क्रिप्ट लोड नहीं हो सकीं - दोबारा कोशिश के लिए टैप करें", "โหลดสคริปต์ไม่ได้ - แตะเพื่อลองอีกครั้ง" },
		{ "Couldn't load servers - tap to try again", "Impossibile caricare i server - tocca per riprovare", "Không thể tải máy chủ - chạm để thử lại", "Não foi possível carregar os servidores - toque para tentar novamente", "Gagal memuat server - ketuk untuk mencoba lagi", "Не удалось загрузить серверы - нажмите, чтобы повторить", "Server konnten nicht geladen werden - tippen zum Wiederholen", "No se pudieron cargar los servidores - toca para reintentar", "Impossible de charger les serveurs - touchez pour réessayer", "无法加载服务器 - 点击重试", "サーバーを読み込めません - タップして再試行", "تعذّر تحميل الخوادم - اضغط للمحاولة مرة أخرى", "सर्वर लोड नहीं हो सके - दोबारा कोशिश के लिए टैप करें", "โหลดเซิร์ฟเวอร์ไม่ได้ - แตะเพื่อลองอีกครั้ง" },
		{ "No favourites yet - tap the star on a script", "Ancora nessun preferito - tocca la stella su uno script", "Chưa có mục yêu thích - chạm vào ngôi sao trên một script", "Nenhum favorito ainda - toque na estrela em um script", "Belum ada favorit - ketuk bintang pada skrip", "Пока нет избранного - нажмите на звезду у скрипта", "Noch keine Favoriten - tippe auf den Stern bei einem Skript", "Aún no hay favoritos - toca la estrella en un script", "Aucun favori pour l'instant - touchez l'étoile sur un script", "暂无收藏 - 点击脚本上的星标", "お気に入りはまだありません - スクリプトの星をタップ", "لا توجد مفضلات بعد - اضغط على النجمة في السكربت", "अभी कोई पसंदीदा नहीं - किसी स्क्रिप्ट पर स्टार टैप करें", "ยังไม่มีรายการโปรด - แตะดาวบนสคริปต์" },
		{ "No scripts found", "Nessuno script trovato", "Không tìm thấy script", "Nenhum script encontrado", "Skrip tidak ditemukan", "Скрипты не найдены", "Keine Skripte gefunden", "No se encontraron scripts", "Aucun script trouvé", "未找到脚本", "スクリプトが見つかりません", "لم يتم العثور على سكربتات", "कोई स्क्रिप्ट नहीं मिली", "ไม่พบสคริปต์" },
		{ "No servers found", "Nessun server trovato", "Không tìm thấy máy chủ", "Nenhum servidor encontrado", "Server tidak ditemukan", "Серверы не найдены", "Keine Server gefunden", "No se encontraron servidores", "Aucun serveur trouvé", "未找到服务器", "サーバーが見つかりません", "لم يتم العثور على خوادم", "कोई सर्वर नहीं मिला", "ไม่พบเซิร์ฟเวอร์" },
		{ "Search Some Script", "Cerca uno script", "Tìm một script", "Pesquisar um script", "Cari skrip", "Найти скрипт", "Skript suchen", "Buscar un script", "Rechercher un script", "搜索脚本", "スクリプトを検索", "ابحث عن سكربت", "स्क्रिप्ट खोजें", "ค้นหาสคริปต์" },
		{ "Find Server", "Trova server", "Tìm máy chủ", "Encontrar servidor", "Cari server", "Найти сервер", "Server finden", "Buscar servidor", "Trouver un serveur", "查找服务器", "サーバーを探す", "ابحث عن خادم", "सर्वर खोजें", "ค้นหาเซิร์ฟเวอร์" },
		{ "Search scripts...", "Cerca script...", "Tìm script...", "Pesquisar scripts...", "Cari skrip...", "Поиск скриптов...", "Skripte suchen...", "Buscar scripts...", "Rechercher des scripts...", "搜索脚本...", "スクリプトを検索...", "ابحث عن سكربتات...", "स्क्रिप्ट खोजें...", "ค้นหาสคริปต์..." },
		{ "Files", "File", "Tệp", "Arquivos", "File", "Файлы", "Dateien", "Archivos", "Fichiers", "文件", "ファイル", "الملفات", "फ़ाइलें", "ไฟล์" },
		{ "Favs", "Preferiti", "Yêu thích", "Favoritos", "Favorit", "Избр.", "Favoriten", "Favs", "Favoris", "收藏", "お気に入り", "المفضلة", "पसंदीदा", "โปรด" },
		{ "Auto", "Auto", "Tự động", "Auto", "Otomatis", "Авто", "Auto", "Auto", "Auto", "自动", "自動", "تلقائي", "ऑटो", "อัตโนมัติ" },
		{ "Clear editor", "Svuota editor", "Xóa trình soạn thảo", "Limpar editor", "Hapus editor", "Очистить редактор", "Editor leeren", "Limpiar editor", "Vider l'éditeur", "清空编辑器", "エディタをクリア", "مسح المحرر", "एडिटर साफ़ करें", "ล้างตัวแก้ไข" },
		{ "Clear {1}?", "Svuotare {1}?", "Xóa {1}?", "Limpar {1}?", "Hapus {1}?", "Очистить {1}?", "{1} leeren?", "¿Limpiar {1}?", "Vider {1} ?", "清空 {1}？", "{1} をクリアしますか？", "مسح {1}؟", "{1} साफ़ करें?", "ล้าง {1} ไหม?" },
		{ "editor", "editor", "trình soạn thảo", "editor", "editor", "редактор", "Editor", "editor", "éditeur", "编辑器", "エディタ", "المحرر", "एडिटर", "ตัวแก้ไข" },
		{ "script", "script", "script", "script", "skrip", "скрипт", "Skript", "script", "script", "脚本", "スクリプト", "السكربت", "स्क्रिप्ट", "สคริปต์" },
		{ "Paste", "Incolla", "Dán", "Colar", "Tempel", "Вставить", "Einfügen", "Pegar", "Coller", "粘贴", "貼り付け", "لصق", "पेस्ट करें", "วาง" },
		{ "The clipboard can't be read here. Paste with your keyboard.", "Gli appunti non possono essere letti qui. Incolla con la tastiera.", "Không thể đọc clipboard ở đây. Hãy dán bằng bàn phím.", "A área de transferência não pode ser lida aqui. Cole com o teclado.", "Papan klip tidak dapat dibaca di sini. Tempel dengan keyboard.", "Буфер обмена здесь недоступен. Вставьте с клавиатуры.", "Die Zwischenablage kann hier nicht gelesen werden. Füge mit der Tastatur ein.", "El portapapeles no se puede leer aquí. Pega con el teclado.", "Le presse-papiers est illisible ici. Collez avec votre clavier.", "此处无法读取剪贴板。请用键盘粘贴。", "ここではクリップボードを読み取れません。キーボードで貼り付けてください。", "لا يمكن قراءة الحافظة هنا. الصق باستخدام لوحة المفاتيح.", "यहाँ क्लिपबोर्ड नहीं पढ़ा जा सकता। कीबोर्ड से पेस्ट करें।", "ไม่สามารถอ่านคลิปบอร์ดที่นี่ได้ วางด้วยคีย์บอร์ด" },
		{ "Execute clipboard?", "Eseguire gli appunti?", "Thực thi clipboard?", "Executar a área de transferência?", "Eksekusi papan klip?", "Выполнить буфер обмена?", "Zwischenablage ausführen?", "¿Ejecutar el portapapeles?", "Exécuter le presse-papiers ?", "执行剪贴板内容？", "クリップボードを実行しますか？", "تنفيذ الحافظة؟", "क्लिपबोर्ड निष्पादित करें?", "รันคลิปบอร์ดไหม?" },
		{ "Execute {1}?", "Eseguire {1}?", "Thực thi {1}?", "Executar {1}?", "Eksekusi {1}?", "Выполнить {1}?", "{1} ausführen?", "¿Ejecutar {1}?", "Exécuter {1} ?", "执行 {1}？", "{1} を実行しますか？", "تنفيذ {1}؟", "{1} निष्पादित करें?", "รัน {1} ไหม?" },
		{ "Synapse is still answering your previous question.", "Synapse sta ancora rispondendo alla tua domanda precedente.", "Synapse vẫn đang trả lời câu hỏi trước của bạn.", "O Synapse ainda está respondendo à sua pergunta anterior.", "Synapse masih menjawab pertanyaan Anda sebelumnya.", "Synapse всё ещё отвечает на ваш предыдущий вопрос.", "Synapse beantwortet noch deine vorherige Frage.", "Synapse sigue respondiendo tu pregunta anterior.", "Synapse répond encore à votre question précédente.", "Synapse 仍在回答你之前的问题。", "Synapse はまだ前の質問に回答中です。", "لا يزال Synapse يجيب على سؤالك السابق.", "Synapse अभी भी आपके पिछले प्रश्न का उत्तर दे रहा है।", "Synapse ยังตอบคำถามก่อนหน้าของคุณอยู่" },
		{ "Both AI providers failed. Please try again.", "Entrambi i provider AI hanno fallito. Riprova.", "Cả hai nhà cung cấp AI đều thất bại. Vui lòng thử lại.", "Ambos os provedores de IA falharam. Tente novamente.", "Kedua penyedia AI gagal. Silakan coba lagi.", "Оба ИИ-провайдера не ответили. Попробуйте снова.", "Beide KI-Anbieter sind fehlgeschlagen. Bitte versuche es erneut.", "Ambos proveedores de IA fallaron. Inténtalo de nuevo.", "Les deux fournisseurs d'IA ont échoué. Veuillez réessayer.", "两个 AI 服务均失败。请重试。", "両方のAIプロバイダーが失敗しました。もう一度お試しください。", "فشل كلا مزودي الذكاء الاصطناعي. حاول مرة أخرى.", "दोनों AI प्रदाता विफल रहे। कृपया पुनः प्रयास करें।", "ผู้ให้บริการ AI ทั้งสองล้มเหลว โปรดลองอีกครั้ง" },
		{ "Confirm to insert this response into the Editor.", "Conferma per inserire questa risposta nell'editor.", "Xác nhận để chèn câu trả lời này vào trình soạn thảo.", "Confirme para inserir esta resposta no editor.", "Konfirmasi untuk menyisipkan jawaban ini ke editor.", "Подтвердите, чтобы вставить этот ответ в редактор.", "Bestätigen, um diese Antwort in den Editor einzufügen.", "Confirma para insertar esta respuesta en el editor.", "Confirmez pour insérer cette réponse dans l'éditeur.", "确认后将此回复插入编辑器。", "確認すると、この回答がエディタに挿入されます。", "أكّد لإدراج هذه الإجابة في المحرر.", "इस उत्तर को एडिटर में डालने के लिए पुष्टि करें।", "ยืนยันเพื่อแทรกคำตอบนี้ลงในตัวแก้ไข" },
		{ "Confirm", "Conferma", "Xác nhận", "Confirmar", "Konfirmasi", "Подтвердить", "Bestätigen", "Confirmar", "Confirmer", "确认", "確認", "تأكيد", "पुष्टि करें", "ยืนยัน" },
		{ "Ok", "Ok", "Ok", "Ok", "Ok", "Ок", "Ok", "Ok", "Ok", "好的", "OK", "حسنًا", "ठीक है", "ตกลง" },
		{ "Instant code with Synapse", "Codice istantaneo con Synapse", "Mã tức thì với Synapse", "Código instantâneo com o Synapse", "Kode instan dengan Synapse", "Мгновенный код с Synapse", "Sofort-Code mit Synapse", "Código instantáneo con Synapse", "Code instantané avec Synapse", "用 Synapse 即时生成代码", "Synapse でインスタントコード", "كود فوري مع Synapse", "Synapse के साथ तुरंत कोड", "โค้ดทันทีกับ Synapse" },
		{ "Walkspeed script...", "Script velocità di camminata...", "Script tốc độ chạy...", "Script de velocidade...", "Skrip kecepatan jalan...", "Скрипт скорости ходьбы...", "Laufgeschwindigkeits-Skript...", "Script de velocidad...", "Script de vitesse de marche...", "行走速度脚本...", "歩行速度スクリプト...", "سكربت سرعة المشي...", "वॉकस्पीड स्क्रिप्ट...", "สคริปต์ความเร็วการเดิน..." },
		{ "Renamed to New One", "Rinominato in uno nuovo", "Đổi thành tên mới", "Renomeado para um novo", "Diganti nama baru", "Переименовано в новое", "In neuen Namen umbenannt", "Renombrado a uno nuevo", "Renommé en un nouveau nom", "重命名为新名称", "新しい名前に変更", "تمت إعادة التسمية إلى اسم جديد", "नया नाम दिया गया", "เปลี่ยนเป็นชื่อใหม่" },
		{ "Renamed...", "Rinominato...", "Đã đổi tên...", "Renomeado...", "Diganti nama...", "Переименовано...", "Umbenannt...", "Renombrado...", "Renommé...", "已重命名...", "名前を変更しました...", "تمت إعادة التسمية...", "नाम बदला गया...", "เปลี่ยนชื่อแล้ว..." },
		{ "Song", "Canzone", "Bài hát", "Música", "Lagu", "Песня", "Lied", "Canción", "Chanson", "歌曲", "曲", "الأغنية", "गाना", "เพลง" },
		{ "That is not a song id", "Questo non è un ID di canzone", "Đây không phải ID bài hát", "Este não é um ID de música", "Itu bukan ID lagu", "Это не ID песни", "Das ist keine Lied-ID", "Ese no es un ID de canción", "Ce n'est pas un ID de chanson", "这不是歌曲 ID", "これは曲IDではありません", "هذا ليس معرّف أغنية", "यह गाने की आईडी नहीं है", "นี่ไม่ใช่ ID เพลง" },
		{ "Could not find that song id", "Impossibile trovare quell'ID canzone", "Không tìm thấy ID bài hát đó", "Não foi possível encontrar esse ID de música", "ID lagu itu tidak ditemukan", "Не удалось найти этот ID песни", "Diese Lied-ID wurde nicht gefunden", "No se encontró ese ID de canción", "Impossible de trouver cet ID de chanson", "找不到该歌曲 ID", "その曲IDが見つかりません", "تعذر العثور على معرّف الأغنية هذا", "वह गाने की आईडी नहीं मिली", "ไม่พบ ID เพลงนั้น" },
		{ "That id is not a sound", "Quell'ID non è un suono", "ID đó không phải âm thanh", "Esse ID não é um som", "ID itu bukan suara", "Этот ID не является звуком", "Diese ID ist kein Sound", "Ese ID no es un sonido", "Cet ID n'est pas un son", "该 ID 不是音频", "そのIDはサウンドではありません", "هذا المعرّف ليس صوتًا", "वह आईडी साउंड नहीं है", "ID นั้นไม่ใช่เสียง" },
		{ "SynapseCMD Intelligence is not available, please try again later", "SynapseCMD Intelligence non è disponibile, riprova più tardi", "SynapseCMD Intelligence hiện không khả dụng, vui lòng thử lại sau", "O SynapseCMD Intelligence não está disponível, tente novamente mais tarde", "SynapseCMD Intelligence tidak tersedia, silakan coba lagi nanti", "SynapseCMD Intelligence недоступен, попробуйте позже", "SynapseCMD Intelligence ist nicht verfügbar, bitte versuche es später erneut", "SynapseCMD Intelligence no está disponible, inténtalo más tarde", "SynapseCMD Intelligence n'est pas disponible, veuillez réessayer plus tard", "SynapseCMD Intelligence 暂不可用，请稍后重试", "SynapseCMD Intelligence は現在利用できません。後でもう一度お試しください", "SynapseCMD Intelligence غير متاح، حاول مرة أخرى لاحقًا", "SynapseCMD Intelligence उपलब्ध नहीं है, कृपया बाद में पुनः प्रयास करें", "SynapseCMD Intelligence ไม่พร้อมใช้งาน โปรดลองอีกครั้งภายหลัง" },
		{ "To reset your walk speed to normal in Roblox, you can use the following script:", "Per riportare la velocità di camminata al normale in Roblox, puoi usare questo script:", "Để đặt lại tốc độ chạy về bình thường trong Roblox, bạn có thể dùng script sau:", "Para redefinir sua velocidade de caminhada ao normal no Roblox, você pode usar este script:", "Untuk mengatur ulang kecepatan jalan ke normal di Roblox, Anda dapat menggunakan skrip berikut:", "Чтобы вернуть обычную скорость ходьбы в Roblox, используйте этот скрипт:", "Um deine Laufgeschwindigkeit in Roblox zurückzusetzen, kannst du dieses Skript verwenden:", "Para restablecer tu velocidad de caminata normal en Roblox, puedes usar este script:", "Pour rétablir votre vitesse de marche normale dans Roblox, vous pouvez utiliser ce script :", "要在 Roblox 中将行走速度恢复正常，可以使用以下脚本：", "Roblox で歩行速度を元に戻すには、次のスクリプトを使えます：", "لإعادة سرعة المشي إلى الوضع الطبيعي في Roblox، يمكنك استخدام السكربت التالي:", "Roblox में वॉक स्पीड को सामान्य करने के लिए आप यह स्क्रिप्ट इस्तेमाल कर सकते हैं:", "หากต้องการรีเซ็ตความเร็วการเดินให้เป็นปกติใน Roblox คุณใช้สคริปต์นี้ได้:" },
		{ "To set your walk speed to {1} in Roblox, you can use the following script:", "Per impostare la velocità di camminata a {1} in Roblox, puoi usare questo script:", "Để đặt tốc độ chạy thành {1} trong Roblox, bạn có thể dùng script sau:", "Para definir sua velocidade de caminhada como {1} no Roblox, você pode usar este script:", "Untuk mengatur kecepatan jalan menjadi {1} di Roblox, Anda dapat menggunakan skrip berikut:", "Чтобы установить скорость ходьбы {1} в Roblox, используйте этот скрипт:", "Um deine Laufgeschwindigkeit in Roblox auf {1} zu setzen, kannst du dieses Skript verwenden:", "Para establecer tu velocidad de caminata en {1} en Roblox, puedes usar este script:", "Pour régler votre vitesse de marche sur {1} dans Roblox, vous pouvez utiliser ce script :", "要在 Roblox 中将行走速度设为 {1}，可以使用以下脚本：", "Roblox で歩行速度を {1} にするには、次のスクリプトを使えます：", "لضبط سرعة المشي على {1} في Roblox، يمكنك استخدام السكربت التالي:", "Roblox में वॉक स्पीड {1} करने के लिए आप यह स्क्रिप्ट इस्तेमाल कर सकते हैं:", "หากต้องการตั้งความเร็วการเดินเป็น {1} ใน Roblox คุณใช้สคริปต์นี้ได้:" },
		{ "To reset your jump power to normal in Roblox, you can use the following script:", "Per riportare la potenza di salto al normale in Roblox, puoi usare questo script:", "Để đặt lại sức nhảy về bình thường trong Roblox, bạn có thể dùng script sau:", "Para redefinir sua força de pulo ao normal no Roblox, você pode usar este script:", "Untuk mengatur ulang kekuatan lompat ke normal di Roblox, Anda dapat menggunakan skrip berikut:", "Чтобы вернуть обычную силу прыжка в Roblox, используйте этот скрипт:", "Um deine Sprungkraft in Roblox zurückzusetzen, kannst du dieses Skript verwenden:", "Para restablecer tu fuerza de salto normal en Roblox, puedes usar este script:", "Pour rétablir votre puissance de saut normale dans Roblox, vous pouvez utiliser ce script :", "要在 Roblox 中将跳跃力恢复正常，可以使用以下脚本：", "Roblox でジャンプ力を元に戻すには、次のスクリプトを使えます：", "لإعادة قوة القفز إلى الوضع الطبيعي في Roblox، يمكنك استخدام السكربت التالي:", "Roblox में जंप पावर को सामान्य करने के लिए आप यह स्क्रिप्ट इस्तेमाल कर सकते हैं:", "หากต้องการรีเซ็ตพลังกระโดดให้เป็นปกติใน Roblox คุณใช้สคริปต์นี้ได้:" },
		{ "To set your jump power to {1} in Roblox, you can use the following script:", "Per impostare la potenza di salto a {1} in Roblox, puoi usare questo script:", "Để đặt sức nhảy thành {1} trong Roblox, bạn có thể dùng script sau:", "Para definir sua força de pulo como {1} no Roblox, você pode usar este script:", "Untuk mengatur kekuatan lompat menjadi {1} di Roblox, Anda dapat menggunakan skrip berikut:", "Чтобы установить силу прыжка {1} в Roblox, используйте этот скрипт:", "Um deine Sprungkraft in Roblox auf {1} zu setzen, kannst du dieses Skript verwenden:", "Para establecer tu fuerza de salto en {1} en Roblox, puedes usar este script:", "Pour régler votre puissance de saut sur {1} dans Roblox, vous pouvez utiliser ce script :", "要在 Roblox 中将跳跃力设为 {1}，可以使用以下脚本：", "Roblox でジャンプ力を {1} にするには、次のスクリプトを使えます：", "لضبط قوة القفز على {1} في Roblox، يمكنك استخدام السكربت التالي:", "Roblox में जंप पावर {1} करने के लिए आप यह स्क्रिप्ट इस्तेमाल कर सकते हैं:", "หากต้องการตั้งพลังกระโดดเป็น {1} ใน Roblox คุณใช้สคริปต์นี้ได้:" },
		{ "To reset the gravity to normal in Roblox, you can use the following script:", "Per riportare la gravità al normale in Roblox, puoi usare questo script:", "Để đặt lại trọng lực về bình thường trong Roblox, bạn có thể dùng script sau:", "Para redefinir a gravidade ao normal no Roblox, você pode usar este script:", "Untuk mengatur ulang gravitasi ke normal di Roblox, Anda dapat menggunakan skrip berikut:", "Чтобы вернуть обычную гравитацию в Roblox, используйте этот скрипт:", "Um die Schwerkraft in Roblox zurückzusetzen, kannst du dieses Skript verwenden:", "Para restablecer la gravedad normal en Roblox, puedes usar este script:", "Pour rétablir la gravité normale dans Roblox, vous pouvez utiliser ce script :", "要在 Roblox 中将重力恢复正常，可以使用以下脚本：", "Roblox で重力を元に戻すには、次のスクリプトを使えます：", "لإعادة الجاذبية إلى الوضع الطبيعي في Roblox، يمكنك استخدام السكربت التالي:", "Roblox में गुरुत्वाकर्षण को सामान्य करने के लिए आप यह स्क्रिप्ट इस्तेमाल कर सकते हैं:", "หากต้องการรีเซ็ตแรงโน้มถ่วงให้เป็นปกติใน Roblox คุณใช้สคริปต์นี้ได้:" },
		{ "To set the gravity to {1} in Roblox, you can use the following script:", "Per impostare la gravità a {1} in Roblox, puoi usare questo script:", "Để đặt trọng lực thành {1} trong Roblox, bạn có thể dùng script sau:", "Para definir a gravidade como {1} no Roblox, você pode usar este script:", "Untuk mengatur gravitasi menjadi {1} di Roblox, Anda dapat menggunakan skrip berikut:", "Чтобы установить гравитацию {1} в Roblox, используйте этот скрипт:", "Um die Schwerkraft in Roblox auf {1} zu setzen, kannst du dieses Skript verwenden:", "Para establecer la gravedad en {1} en Roblox, puedes usar este script:", "Pour régler la gravité sur {1} dans Roblox, vous pouvez utiliser ce script :", "要在 Roblox 中将重力设为 {1}，可以使用以下脚本：", "Roblox で重力を {1} にするには、次のスクリプトを使えます：", "لضبط الجاذبية على {1} في Roblox، يمكنك استخدام السكربت التالي:", "Roblox में गुरुत्वाकर्षण {1} करने के लिए आप यह स्क्रिप्ट इस्तेमाल कर सकते हैं:", "หากต้องการตั้งแรงโน้มถ่วงเป็น {1} ใน Roblox คุณใช้สคริปต์นี้ได้:" },
		{ "I can answer walk speed, jump power and gravity questions on my own. To let me answer anything else, connect your own AI in Hooks.OnChat.", "Posso rispondere da solo a domande su velocità di camminata, potenza di salto e gravità. Per farmi rispondere ad altro, collega la tua IA in Hooks.OnChat.", "Tôi tự trả lời được các câu hỏi về tốc độ chạy, sức nhảy và trọng lực. Để tôi trả lời thêm, hãy kết nối AI của bạn trong Hooks.OnChat.", "Posso responder sozinho perguntas sobre velocidade, força de pulo e gravidade. Para eu responder qualquer outra coisa, conecte sua própria IA em Hooks.OnChat.", "Saya bisa menjawab pertanyaan tentang kecepatan jalan, kekuatan lompat, dan gravitasi sendiri. Agar saya bisa menjawab hal lain, hubungkan AI Anda di Hooks.OnChat.", "Я сам могу отвечать на вопросы о скорости ходьбы, силе прыжка и гравитации. Чтобы я отвечал на остальное, подключите свой ИИ в Hooks.OnChat.", "Fragen zu Laufgeschwindigkeit, Sprungkraft und Schwerkraft kann ich selbst beantworten. Damit ich alles andere beantworten kann, verbinde deine eigene KI in Hooks.OnChat.", "Puedo responder por mi cuenta preguntas sobre velocidad, fuerza de salto y gravedad. Para que responda cualquier otra cosa, conecta tu propia IA en Hooks.OnChat.", "Je peux répondre seul aux questions sur la vitesse de marche, la puissance de saut et la gravité. Pour que je réponde au reste, connectez votre propre IA dans Hooks.OnChat.", "关于行走速度、跳跃力和重力的问题我可以自己回答。若要我回答其他问题，请在 Hooks.OnChat 中连接你自己的 AI。", "歩行速度、ジャンプ力、重力の質問には自分で答えられます。それ以外に答えるには、Hooks.OnChat に自分のAIを接続してください。", "يمكنني الإجابة بنفسي عن أسئلة سرعة المشي وقوة القفز والجاذبية. للإجابة عن أي شيء آخر، اربط الذكاء الاصطناعي الخاص بك في Hooks.OnChat.", "मैं वॉक स्पीड, जंप पावर और गुरुत्वाकर्षण के सवालों के जवाब खुद दे सकता हूँ। बाकी सब के लिए Hooks.OnChat में अपना AI जोड़ें।", "ฉันตอบคำถามเรื่องความเร็วการเดิน พลังกระโดด และแรงโน้มถ่วงได้เอง หากต้องการให้ตอบเรื่องอื่น ให้เชื่อมต่อ AI ของคุณใน Hooks.OnChat" },
		{ "Discover", "Scopri", "Khám phá", "Descobrir", "Temukan", "Обнаружить", "Entdecken", "Descubrir", "Découvrir", "发现", "発見", "اكتشف", "खोजें", "ค้นพบ" },
		{ "Extensions", "Estensioni", "Tiện ích mở rộng", "Extensões", "Ekstensi", "Расширения", "Erweiterungen", "Extensiones", "Extensions", "扩展", "拡張機能", "الإضافات", "एक्सटेंशन", "ส่วนขยาย" },
		{ "Install", "Installa", "Cài đặt", "Instalar", "Pasang", "Установить", "Installieren", "Instalar", "Installer", "安装", "インストール", "تثبيت", "इंस्टॉल", "ติดตั้ง" },
		{ "‹	Back", "‹	Indietro", "‹	Quay lại", "‹	Voltar", "‹	Kembali", "‹	Назад", "‹	Zurück", "‹	Atrás", "‹	Retour", "‹	返回", "‹	戻る", "‹	عودة", "‹	वापस", "‹	ย้อนกลับ" },
		{ " 🔗  Detach", " 🔗  Stacca", " 🔗  Tháo", " 🔗  Desanexar", " 🔗  Lepas", " 🔗  Отсоединить", " 🔗  Lösen", " 🔗  Desacoplar", " 🔗  Détacher", " 🔗  分离", " 🔗  分離", " 🔗  فصل", " 🔗  अलग करें", " 🔗  ถอด" },
		{ "Extension url", "Url dell'estensione", "URL tiện ích mở rộng", "URL de extensão", "URL ekstensi", "URL расширения", "Erweiterungs-URL", "URL de extensión", "URL de l'extension", "扩展 URL", "拡張機能のURL", "رابط الإضافة", "एक्सटेंशन URL", "URL ส่วนขยาย" },
		{ "Install extension", "Installa estensione", "Cài đặt tiện ích mở rộng", "Instalar extensão", "Pasang ekstensi", "Установить расширение", "Erweiterung installieren", "Instalar extensión", "Installer l'extension", "安装扩展", "拡張機能をインストール", "تثبيت الإضافة", "एक्सटेंशन इंस्टॉल करें", "ติดตั้งส่วนขยาย" },
		{ "Uninstall {1}?", "Disinstallare {1}?", "Gỡ cài đặt {1}?", "Desinstalar {1}?", "Copot pemasangan {1}?", "Удалить {1}?", "Deinstalliere {1}?", "¿Desinstalar {1}?", "Désinstaller {1}?", "卸载 {1}？", "{1} をアンインストールしますか？", "إلغاء تثبيت {1}؟", "{1} अनइंस्टॉल करें?", "ถอนการติดตั้ง {1}?" },
		{ "Uninstall", "Disinstalla", "Gỡ cài đặt", "Desinstalar", "Copot pemasangan", "Удалить", "Deinstallieren", "Desinstalar", "Désinstaller", "卸载", "アンインストール", "إلغاء التثبيت", "अनइंस्टॉल", "ถอนการติดตั้ง" },
		{ "Rename", "Rinomina", "Đổi tên", "Renomear", "Ganti nama", "Переименовать", "Umbenennen", "Renombrar", "Renommer", "重命名", "名前を変更", "إعادة تسمية", "नाम बदलें", "เปลี่ยนชื่อ" },
		{ "Delete", "Elimina", "Xóa", "Excluir", "Hapus", "Удалить", "Löschen", "Eliminar", "Supprimer", "删除", "削除", "حذف", "हटाएं", "ลบ" },
		{ "Delete {1}?", "Eliminare {1}?", "Xóa {1}?", "Excluir {1}?", "Hapus {1}?", "Удалить {1}?", "{1} löschen?", "¿Eliminar {1}?", "Supprimer {1} ?", "删除 {1}？", "{1} を削除しますか？", "حذف {1}؟", "{1} हटाएं?", "ลบ {1}?" },
		{ "Change image", "Cambia immagine", "Đổi hình ảnh", "Alterar imagem", "Ganti gambar", "Сменить изображение", "Bild ändern", "Cambiar imagen", "Changer l'image", "更换图片", "画像を変更", "تغيير الصورة", "छवि बदलें", "เปลี่ยนรูปภาพ" },
		{ "New name", "Nuovo nome", "Tên mới", "Novo nome", "Nama baru", "Новое имя", "Neuer Name", "Nuevo nombre", "Nouveau nom", "新名称", "新しい名前", "اسم جديد", "नया नाम", "ชื่อใหม่" },
		{ "Image id or link", "ID o link dell'immagine", "ID hoặc liên kết hình ảnh", "ID ou link da imagem", "ID atau tautan gambar", "ID или ссылка на изображение", "Bild-ID oder Link", "ID o enlace de la imagen", "ID ou lien de l'image", "图片 ID 或链接", "画像IDまたはリンク", "معرّف الصورة أو الرابط", "छवि ID या लिंक", "ID หรือลิงก์รูปภาพ" },
	}

	local byEnglish, exact, patterns = {}, {}, {}
	for _, row in ipairs(RAW) do
		local en = row[1]
		byEnglish[en] = row
		if string.find(en, "{1}", 1, true) then
			local pat = string.gsub(en, "[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
			pat = string.gsub(pat, "{1}", "(.+)")
			patterns[#patterns + 1] = { pat = "^" .. pat .. "$", row = row }
		else
			exact[en] = row
		end
	end

	local current = 1
	local token = 0
	local tracked = setmetatable({}, { __mode = "k" })

	local function translateText(text, idx)
		if type(text) ~= "string" or text == "" or not idx or idx <= 1 then
			return nil
		end
		local row = exact[text]
		if row then
			return row[idx]
		end
		for _, p in ipairs(patterns) do
			local cap = string.match(text, p.pat)
			if cap then
				local capRow = exact[cap]
				local capText = capRow and capRow[idx] or cap
				return (string.gsub(p.row[idx], "{1}", function()
					return capText
				end))
			end
		end
		return nil
	end

	function UiLang.tr(text)
		return translateText(text, current) or text
	end

	function UiLang.fmt(text, value)
		local row = byEnglish[text]
		local template = (row and current > 1 and row[current]) or text
		return (string.gsub(template, "{1}", function()
			return tostring(value)
		end))
	end

	local function apply(inst, rec)
		local out = rec.orig
		if current > 1 then
			out = translateText(rec.orig, current) or rec.orig
		end
		if inst[rec.prop] ~= out then
			inst[rec.prop] = out
		end
		rec.shown = out
	end

	local function register(inst)
		if tracked[inst] then
			return
		end
		local isBox = inst:IsA("TextBox")
		if not (isBox or inst:IsA("TextLabel") or inst:IsA("TextButton")) then
			return
		end
		if inst:GetAttribute("NoTranslate") then
			return
		end
		local prop = isBox and "PlaceholderText" or "Text"
		local text = inst[prop]
		local rec = { prop = prop, orig = text, shown = text }
		tracked[inst] = rec
		if current > 1 and text ~= "" then
			apply(inst, rec)
		end
	end

	function UiLang.skip(inst)
		if inst then
			inst:SetAttribute("NoTranslate", true)
			tracked[inst] = nil
		end
	end

	function UiLang.set(index, englishName)
		current = tonumber(index) or 1
		UiLang.index = current
		token += 1
		local mine = token
		local list = {}
		for inst in pairs(tracked) do
			list[#list + 1] = inst
		end
		task.spawn(function()
			for i, inst in ipairs(list) do
				if mine ~= token or not alive then
					return
				end
				local rec = tracked[inst]
				if rec then
					local now = inst[rec.prop]
					if now ~= rec.shown then
						rec.orig = now
					end
					if rec.orig ~= "" then
						apply(inst, rec)
					end
				end
				if i % 300 == 0 then
					task.wait()
				end
			end
		end)
	end

	for _, d in ipairs(gui:GetDescendants()) do
		register(d)
	end
	gui.DescendantAdded:Connect(register)

	task.spawn(function()
		while alive do
			task.wait(windowState == "hidden" and 1.5 or 0.4)
			if current > 1 then
				local list, n = {}, 0
				for inst in pairs(tracked) do
					n = n + 1
					list[n] = inst
				end
				for i = 1, n do
					if not alive or current <= 1 then
						break
					end
					local inst = list[i]
					local rec = tracked[inst]
					if rec then
						local now = inst[rec.prop]
						if now ~= rec.shown then
							rec.orig = now
							apply(inst, rec)
						end
					end
					if i % 200 == 0 then
						task.wait()
					end
				end
			end
		end
	end)
end


do
	local function buildSettingsPage()
		local LIST_Y = 0.285
		local ROW_PITCH = 0.28

		local page = new("Frame", {
			Name = "Settings",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Visible = false,
			Parent = content,
		})
		local set = { page = page }
		homeRefs.settings = set

		local header = new("Frame", {
			Name = "Header",
			Position = UDim2.fromScale(0, 0.12),
			Size = UDim2.fromScale(1, 0.165),
			BackgroundTransparency = 1,
			Parent = page,
		})
		label({
			Name = "Configure",
			Text = "Configure",
			FontFace = FONT.Description,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTransparency = 0.25,
			Position = UDim2.fromScale(0.03, 0.14),
			Size = UDim2.fromScale(0.3, 0.24),
			Parent = header,
		})
		label({
			Name = "Title",
			Text = "Settings",
			FontFace = FONT.Black,
			TextXAlignment = Enum.TextXAlignment.Left,
			Position = UDim2.fromScale(0.03, 0.42),
			Size = UDim2.fromScale(0.3, 0.38),
			Parent = header,
		})

		local rows = new("ScrollingFrame", {
			Name = "Rows",
			Position = UDim2.fromScale(0, LIST_Y),
			Size = UDim2.fromScale(1, 0.97 - LIST_Y),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = PRIMARY,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			CanvasSize = UDim2.fromScale(0, 1),
			ClipsDescendants = true,
			Parent = page,
		})
		local rowList = {}
		local function layoutRows()
			local canvasY = math.max(1, #rowList * ROW_PITCH)
			rows.CanvasSize = UDim2.fromScale(0, canvasY)
			for i, row in ipairs(rowList) do
				row.Position = UDim2.fromScale(0, (i - 1) * ROW_PITCH / canvasY)
				row.Size = UDim2.fromScale(1, ROW_PITCH / canvasY)
			end
		end
		local function addRow(name, title, description)
			local row = new("Frame", {
				Name = "Row_" .. name,
				BackgroundTransparency = 1,
				Parent = rows,
			})
			label({
				Name = "Title",
				Text = title,
				FontFace = FONT.Body,
				TextXAlignment = Enum.TextXAlignment.Left,
				Position = UDim2.fromScale(0.05, 0.1),
				Size = UDim2.fromScale(0.55, 0.38),
				Parent = row,
			})
			label({
				Name = "Description",
				Text = description,
				FontFace = FONT.Description,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTransparency = 0.5,
				Position = UDim2.fromScale(0.05, 0.5),
				Size = UDim2.fromScale(0.6, 0.24),
				Parent = row,
			})
			rowList[#rowList + 1] = row
			layoutRows()
			return row
		end

		local OPTION_GAP = 4
		local SHOWN_OPTIONS = 4.5
		local refreshers = {}
		local activeClose = nil

		local blocker = new("TextButton", {
			Name = "ListBlocker",
			Text = "",
			AutoButtonColor = false,
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			ZIndex = 25,
			Visible = false,
			Parent = page,
		})
		local function closeActive()
			if activeClose then
				local close = activeClose
				activeClose = nil
				blocker.Visible = false
				close()
			end
		end
		blocker.Activated:Connect(closeActive)
		set.closeMenu = closeActive

		local function addDropdown(row, name, entries, current, pick)
			local drop = {}
			local pill = new("TextButton", {
				Name = name .. "Button",
				Text = current(),
				FontFace = FONT.Body,
				TextColor3 = TEXT,
				TextScaled = true,
				AutoButtonColor = false,
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.fromScale(0.935, 0.5),
				Size = UDim2.fromScale(0.225, 0.46),
				BackgroundColor3 = PRIMARY,
				BackgroundTransparency = 0.85,
				BorderSizePixel = 0,
				Parent = row,
			}, {
				corner(0.35),
				new("UIPadding", { PaddingTop = UDim.new(0.2, 0), PaddingBottom = UDim.new(0.2, 0) }),
			})
			pressFx(pill)

			local menu = new("ScrollingFrame", {
				Name = name .. "Menu",
				Visible = false,
				AnchorPoint = Vector2.new(1, 0),
				BackgroundColor3 = Color3.fromRGB(0, 0, 0),
				BackgroundTransparency = 0.15,
				BorderSizePixel = 0,
				CanvasSize = UDim2.new(0, 0, 0, 0),
				AutomaticCanvasSize = Enum.AutomaticSize.Y,
				ScrollingDirection = Enum.ScrollingDirection.Y,
				ScrollBarThickness = 4,
				ScrollBarImageColor3 = Color3.fromRGB(255, 255, 255),
				ScrollBarImageTransparency = 0.1,
				ClipsDescendants = true,
				ZIndex = 30,
				Parent = page,
			}, {
				corner(0.15),
				new("UIPadding", {
					PaddingTop = UDim.new(0.05, 0),
					PaddingBottom = UDim.new(0.05, 0),
					PaddingLeft = UDim.new(0.05, 0),
					PaddingRight = UDim.new(0.05, 0),
				}),
				new("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					HorizontalAlignment = Enum.HorizontalAlignment.Center,
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, OPTION_GAP),
				}),
				new("UIScale", { Name = "Pop", Scale = 1 }),
			})
			menu:SetAttribute("NoTheme", true)
			local menuScale = menu.Pop
			local isOpen = false

			local options = {}
			for i, text in ipairs(entries) do
				local option = new("TextButton", {
					Name = "Option_" .. i,
					Text = text,
					FontFace = FONT.Body,
					TextColor3 = TEXT,
					TextScaled = true,
					AutoButtonColor = false,
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					Size = UDim2.new(1, 0, 0, 30),
					LayoutOrder = i,
					ZIndex = 31,
					Parent = menu,
				}, {
					new("UIPadding", { PaddingTop = UDim.new(0.17, 0), PaddingBottom = UDim.new(0.17, 0) }),
				})
				pressFx(option)
				options[#options + 1] = option
				option.Activated:Connect(function()
					closeActive()
					pick(i)
					drop.refresh()
				end)
			end

			function drop.refresh()
				pill.Text = current()
				pill.BackgroundColor3 = PRIMARY
			end

			local function hide()
				isOpen = false
				tween(menuScale, 0.1, { Scale = 0.88 })
				task.delay(0.1, function()
					if not isOpen then
						menu.Visible = false
					end
				end)
			end

			local function show()
				local pageAt, pageSize = page.AbsolutePosition, page.AbsoluteSize
				local pillAt, pillSize = pill.AbsolutePosition, pill.AbsoluteSize
				if pageSize.X < 10 or pageSize.Y < 10 then
					return
				end
				local k = Theme.uiScaleOf(page)
				local optionH = math.max(14, math.floor(pillSize.Y * 0.95 / k))
				for _, option in ipairs(options) do
					option.Size = UDim2.new(1, 0, 0, optionH)
				end
				local shown = math.min(#options, SHOWN_OPTIONS)
				local top = math.max(0, (pillAt.Y + pillSize.Y - pageAt.Y) / pageSize.Y + 0.012)
				local wanted = ((optionH * shown + OPTION_GAP * math.max(math.ceil(shown) - 1, 0)) * k / pageSize.Y) / 0.9
				menu.Position = UDim2.fromScale((pillAt.X + pillSize.X - pageAt.X) / pageSize.X, top)
				menu.Size = UDim2.fromScale(math.clamp(pillSize.X * 1.05 / pageSize.X, 0.15, 0.6), math.clamp(wanted, 0.12, math.max(0.12, 0.97 - top)))
				menu.CanvasPosition = Vector2.new(0, 0)
				drop.refresh()
				isOpen = true
				activeClose = hide
				menuScale.Scale = 0.88
				menu.Visible = true
				blocker.Visible = true
				tween(menuScale, 0.18, { Scale = 1 }, Enum.EasingStyle.Back)
			end

			pill.Activated:Connect(function()
				if isOpen then
					closeActive()
				else
					closeActive()
					show()
				end
			end)
			refreshers[#refreshers + 1] = drop.refresh
			return drop
		end

		local function addStepper(row, name, getValue, minValue, maxValue, stepValue, setValue)
			local box = new("Frame", {
				Name = name,
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.fromScale(0.935, 0.5),
				Size = UDim2.fromScale(0.3, 0.5),
				BackgroundTransparency = 1,
				Parent = row,
			})
			local function stepButton(text, x)
				return new("TextButton", {
					Name = name .. "Button",
					Text = text,
					FontFace = FONT.Black,
					TextColor3 = TEXT,
					TextScaled = true,
					AutoButtonColor = false,
					Position = UDim2.fromScale(x, 0),
					Size = UDim2.fromScale(0.3, 1),
					BackgroundColor3 = PRIMARY,
					BorderSizePixel = 0,
					Parent = box,
				}, {
					corner(0.5),
					new("UIPadding", { PaddingTop = UDim.new(0.14, 0), PaddingBottom = UDim.new(0.14, 0) }),
				})
			end
			local down = stepButton("-", 0)
			local up = stepButton("+", 0.7)
			local valueLabel = label({
				Name = "Value",
				Text = tostring(getValue()),
				FontFace = FONT.Black,
				Position = UDim2.fromScale(0.32, 0.1),
				Size = UDim2.fromScale(0.36, 0.8),
				Parent = box,
			})
			pressFx(down)
			pressFx(up)
			for _, part in ipairs({ down, up, valueLabel }) do
				part:SetAttribute("NoTextScale", true)
			end

			local function refresh()
				local v = getValue()
				valueLabel.Text = tostring(v)
				down.BackgroundColor3 = PRIMARY
				up.BackgroundColor3 = PRIMARY
				down.BackgroundTransparency = v <= minValue and 0.55 or 0
				up.BackgroundTransparency = v >= maxValue and 0.55 or 0
			end
			local function step(delta)
				local v = math.clamp(getValue() + delta, minValue, maxValue)
				if v == getValue() then
					return false
				end
				setValue(v)
				refresh()
				return true
			end
			local function holdable(button, delta)
				local pressId = 0
				local repeated = false
				button.InputBegan:Connect(function(input)
					if not isTap(input) then
						return
					end
					pressId = pressId + 1
					repeated = false
					local mine = pressId
					task.delay(0.45, function()
						local count = 0
						while pressId == mine and count < 60 do
							repeated = true
							count = count + 1
							if not step(delta) then
								break
							end
							task.wait(0.09)
						end
					end)
				end)
				button.InputEnded:Connect(function(input)
					if isTap(input) then
						pressId = pressId + 1
					end
				end)
				button.Activated:Connect(function()
					if repeated then
						repeated = false
						return
					end
					step(delta)
				end)
			end
			holdable(down, -stepValue)
			holdable(up, stepValue)
			refreshers[#refreshers + 1] = refresh
			refresh()
		end

		local SWITCH_OFF = Color3.fromRGB(14, 14, 14)
		local SWITCH_RIM_OFF = Color3.fromRGB(68, 64, 64)
		local function addSwitch(row, name, getState, setState)
			local track = new("TextButton", {
				Name = name,
				Text = "",
				AutoButtonColor = false,
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.fromScale(0.935, 0.5),
				Size = UDim2.fromScale(0.2, 0.5),
				BorderSizePixel = 0,
				Parent = row,
			}, {
				corner(0.5),
				ratio(1.9),
				new("UIStroke", { Thickness = 2.5, Color = SWITCH_RIM_OFF, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
			})
			local stroke = track:FindFirstChildOfClass("UIStroke")
			local knob = new("Frame", {
				Name = "Knob",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Size = UDim2.fromScale(0.78, 0.78),
				BackgroundColor3 = Color3.new(1, 1, 1),
				BorderSizePixel = 0,
				Parent = track,
			}, { corner(0.5), ratio(1) })
			pressFx(track)

			local function look(animate)
				local on = getState()
				local fill = on and PRIMARY or SWITCH_OFF
				local rim = on and Theme.sh.rim or SWITCH_RIM_OFF
				local knobAt = UDim2.fromScale(on and 0.7 or 0.3, 0.5)
				local shade = on and 0 or 0.1
				if animate then
					tween(track, 0.2, { BackgroundColor3 = fill, BackgroundTransparency = shade })
					tween(knob, 0.2, { Position = knobAt }, Enum.EasingStyle.Back)
					if stroke then
						tween(stroke, 0.2, { Color = rim })
					end
				else
					track.BackgroundColor3 = fill
					track.BackgroundTransparency = shade
					knob.Position = knobAt
					if stroke then
						stroke.Color = rim
					end
				end
			end
			track.Activated:Connect(function()
				setState(not getState())
				look(true)
			end)
			refreshers[#refreshers + 1] = function()
				look(false)
			end
			look(false)
		end

		local colorNames = {}
		for i, entry in ipairs(Theme.COLORS) do
			colorNames[i] = entry.Name
		end
		addDropdown(addRow("PrimaryColor", "Primary Color", "Choose the primary color theme"), "Color", colorNames, function()
			return Theme.cur.name
		end, function(index)
			Theme.apply(Theme.COLORS[index].Name)
		end)

		local fpsNames = {}
		for i, choice in ipairs(Theme.FPS_CHOICES) do
			fpsNames[i] = choice.Name
		end
		local warnedFps = false
		addDropdown(addRow("FpsCap", "FPS Cap", "Choose the maximum FPS limit"), "Fps", fpsNames, function()
			for _, choice in ipairs(Theme.FPS_CHOICES) do
				if choice.Value == Theme.prefs.FpsCap then
					return choice.Name
				end
			end
			return Theme.prefs.FpsCap >= 1 and (tostring(Theme.prefs.FpsCap) .. " Fps") or "Default"
		end, function(index)
			Theme.setPref("FpsCap", Theme.FPS_CHOICES[index].Value)
			if not Theme.applyFps(Theme.prefs.FpsCap) and not warnedFps then
				warnedFps = true
				logWarn(
					"FPS Cap could not be applied",
					"this executor has no setfpscap function",
					"the choice is saved and is applied as soon as an executor with setfpscap runs the script"
				)
			end
		end)

		addStepper(addRow("EditorTextSize", "Editor Text Size", "Set the size of the editor text"), "TextSize", function()
			return Theme.prefs.EditorTextSize
		end, Theme.TEXT_SIZE.Min, Theme.TEXT_SIZE.Max, Theme.TEXT_SIZE.Step, function(value)
			Theme.setPref("EditorTextSize", value)
		end)

		addSwitch(addRow("DisableIntro", "Disable Intro", "Skip the intro when starting"), "IntroSwitch", function()
			return Theme.prefs.DisableIntro
		end, function(state)
			Theme.setPref("DisableIntro", state)
		end)

		page:GetPropertyChangedSignal("Visible"):Connect(function()
			if not page.Visible then
				closeActive()
			end
		end)
		page:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			closeActive()
		end)

		function set.refresh()
			rows.ScrollBarImageColor3 = PRIMARY
			for _, fn in ipairs(refreshers) do
				fn()
			end
		end
		Theme.onChange(function()
			set.refresh()
		end)

		set.refresh()
		set.pieces = { header, rows }
		set.onShow = set.refresh
	end

	local okSettings, errSettings = pcall(buildSettingsPage)
	if not okSettings then
		logWarn(
			"The Settings page could not be built: " .. tostring(errSettings),
			"a part of the UI it uses changed",
			"the other pages keep working - the Settings tab stays empty"
		)
	end
end

do
	local function buildAdminPage()
		local Players = game:GetService("Players")
		local RunService = game:GetService("RunService")
		local UserInputService = game:GetService("UserInputService")
		local Lighting = game:GetService("Lighting")
		local TeleportService = game:GetService("TeleportService")
		local HttpService = game:GetService("HttpService")
		local VirtualUser = game:GetService("VirtualUser")
		local LocalPlayer = Players.LocalPlayer

		local START_TAB = "Admin"
		local PAGE_SLIDE = 0.06
		local ON_GREEN = Color3.fromRGB(30, 201, 151)
		local OFF_GREY = Color3.fromRGB(150, 150, 150)
		local RUN_BLUE = Color3.fromRGB(78, 172, 252)
		local FX = { busy = false }

		function FX.play(inst, time, goal, style, dir, delay)
			local tw = TweenService:Create(
				inst,
				TweenInfo.new(time, style or Enum.EasingStyle.Quint, dir or Enum.EasingDirection.Out, 0, false, delay or 0),
				goal
			)
			tw:Play()
			return tw
		end

		-- ============================== page ==============================
		local page = new("Frame", {
			Name = "Admin",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Visible = false,
			Parent = content,
		})

		local header = new("Frame", {
			Name = "Header",
			Position = UDim2.fromScale(0, 0.12),
			Size = UDim2.fromScale(1, 0.165),
			BackgroundTransparency = 1,
			Parent = page,
		})
		label({
			Name = "Subtitle",
			Text = "Command Center",
			FontFace = FONT.Description,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTransparency = 0.25,
			Position = UDim2.fromScale(0.03, 0.14),
			Size = UDim2.fromScale(0.3, 0.24),
			Parent = header,
		})
		label({
			Name = "Title",
			Text = "Admin",
			FontFace = FONT.Black,
			TextXAlignment = Enum.TextXAlignment.Left,
			Position = UDim2.fromScale(0.03, 0.42),
			Size = UDim2.fromScale(0.3, 0.38),
			Parent = header,
		})
		local status = label({
			Name = "Status",
			Text = "",
			FontFace = FONT.Description,
			TextXAlignment = Enum.TextXAlignment.Right,
			TextTransparency = 0.3,
			Position = UDim2.fromScale(0.36, 0.5),
			Size = UDim2.fromScale(0.61, 0.26),
			Parent = header,
		})
		local function report(msg)
			status.Text = tostring(msg or "")
		end

		local inputBar = new("Frame", {
			Name = "InputBar",
			Position = UDim2.fromScale(0.03, 0.3),
			Size = UDim2.fromScale(0.94, 0.1),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = 0.2,
			BorderSizePixel = 0,
			Parent = page,
		}, { corner(0.3) })

		local box = new("TextBox", {
			Name = "CommandBox",
			Text = "",
			PlaceholderText = "Type a command, e.g. fly 80  (cmds lists everything)",
			PlaceholderColor3 = Color3.fromRGB(150, 150, 150),
			ClearTextOnFocus = false,
			FontFace = FONT.Body,
			TextColor3 = TEXT,
			TextScaled = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Position = UDim2.fromScale(0.03, 0.15),
			Size = UDim2.fromScale(0.74, 0.7),
			Parent = inputBar,
		})

		local runBtn = new("TextButton", {
			Name = "RunButton",
			Text = "",
			FontFace = FONT.Body,
			TextColor3 = TEXT,
			TextScaled = true,
			AutoButtonColor = false,
			BackgroundColor3 = PRIMARY,
			BackgroundTransparency = 0.15,
			BorderSizePixel = 0,
			Position = UDim2.fromScale(0.79, 0.15),
			Size = UDim2.fromScale(0.18, 0.7),
			Parent = inputBar,
		}, {
			corner(0.3),
			new("UIPadding", { PaddingTop = UDim.new(0.2, 0), PaddingBottom = UDim.new(0.2, 0) }),
		})
		pressFx(runBtn)
		local runIcon = new("ImageLabel", {
			Name = "RunIcon",
			Image = A.RunIcon,
			ScaleType = Enum.ScaleType.Fit,
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.7, 1),
			ZIndex = 2,
			Parent = runBtn,
		})
		-- if the icon never loads in this client the button falls back to its old text
		task.delay(3, function()
			if alive and runIcon.Parent and not runIcon.IsLoaded then
				runIcon.Visible = false
				runBtn.Text = "Run"
			end
		end)

		local list = new("ScrollingFrame", {
			Name = "CommandList",
			Position = UDim2.fromScale(0.03, 0.43),
			Size = UDim2.fromScale(0.94, 0.52),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = 0.2,
			BorderSizePixel = 0,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = PRIMARY,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ClipsDescendants = true,
			Parent = page,
		}, {
			corner(0.05),
			new("UIListLayout", {
				Padding = UDim.new(0, 6),
				SortOrder = Enum.SortOrder.LayoutOrder,
			}),
			new("UIPadding", {
				PaddingTop = UDim.new(0, 8),
				PaddingBottom = UDim.new(0, 8),
				PaddingLeft = UDim.new(0, 8),
				PaddingRight = UDim.new(0, 10),
			}),
		})

		homeRefs.admin = { page = page, input = inputBar, list = list }

		-- ============================== registry ==============================
		local commands, byName = {}, {}
		local rowH = 40

		local function register(def)
			def.kind = def.kind or "action"
			def.usage = def.usage or ""
			def.aliases = def.aliases or {}
			def.active = false
			-- per-command settings: cfg holds the current values, argKey names the setting a typed first argument overrides
			def.cfg = {}
			for _, s in ipairs(def.settings or {}) do
				def.cfg[s.key] = s.default
			end
			if def.argKey and def.on then
				local inner, key = def.on, def.argKey
				def.on = function(args)
					if args[1] == nil then
						args = { tostring(def.cfg[key]) }
					end
					return inner(args)
				end
			end
			commands[#commands + 1] = def
			byName[def.name] = def
			for _, alias in ipairs(def.aliases) do
				byName[alias] = def
			end
		end

		local function refreshRow(def)
			local badge = def.badge
			if not badge then
				return
			end
			if def.kind == "toggle" then
				badge.Text = def.active and "ON" or "OFF"
				badge.TextColor3 = def.active and ON_GREEN or OFF_GREY
				badge.BackgroundColor3 = def.active and ON_GREEN or OFF_GREY
			else
				badge.Text = "RUN"
				badge.TextColor3 = RUN_BLUE
				badge.BackgroundColor3 = RUN_BLUE
			end
		end

		local function setToggle(def, on, args)
			if on then
				if def.active then
					pcall(def.off)
				end
				def.args = args or {}
				def.active = true
				local ok, res = pcall(def.on, def.args)
				if not ok then
					def.active = false
					pcall(def.off)
					refreshRow(def)
					return false, def.name .. ": " .. tostring(res)
				end
				refreshRow(def)
				return true, type(res) == "string" and res or (def.name .. " on")
			end
			if def.active then
				def.active = false
				pcall(def.off)
			end
			refreshRow(def)
			return true, def.name .. " off"
		end

		local function execute(line)
			line = string.gsub(tostring(line or ""), "^[%s;:!]+", "")
			local parts = {}
			for word in string.gmatch(line, "%S+") do
				parts[#parts + 1] = word
			end
			if #parts == 0 then
				return false, "empty command"
			end
			local word = string.lower(table.remove(parts, 1))
			local def = byName[word]
			local negate = false
			if not def and string.sub(word, 1, 2) == "un" then
				local base = byName[string.sub(word, 3)]
				if base and base.kind == "toggle" then
					def, negate = base, true
				end
			end
			if not def then
				report("Unknown command '" .. word .. "' - type cmds")
				if Sys.notify then
					Sys.notify(nil, "Unknown command '" .. word .. "'.", "error")
				end
				return false, "unknown command"
			end

			local ok, msg
			if def.kind == "toggle" then
				if negate then
					ok, msg = setToggle(def, false)
				elseif #parts > 0 then
					ok, msg = setToggle(def, true, parts)
				else
					ok, msg = setToggle(def, not def.active, parts)
				end
			else
				local good, res = pcall(def.run, parts)
				ok = good
				msg = good and (type(res) == "string" and res or (def.name .. " done")) or (def.name .. ": " .. tostring(res))
			end
			report(msg)
			if Sys.notify and not def.silent then
				local kind = "error"
				if ok then
					kind = (def.kind == "toggle" and not def.active) and "info" or "success"
				end
				Sys.notify(nil, msg, kind)
			end
			return ok, msg
		end

		-- ============================== helpers ==============================
		local function getHum()
			local char = LocalPlayer.Character
			return char and char:FindFirstChildOfClass("Humanoid")
		end

		local function getRoot()
			local char = LocalPlayer.Character
			if not char then
				return nil
			end
			return char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Torso") or char:FindFirstChild("UpperTorso")
		end

		local function findPlayer(query)
			query = string.lower(tostring(query or ""))
			if query == "" then
				return nil
			end
			local best
			for _, plr in ipairs(Players:GetPlayers()) do
				if plr ~= LocalPlayer then
					local n, d = string.lower(plr.Name), string.lower(plr.DisplayName)
					if n == query or d == query then
						return plr
					end
					if not best and (string.sub(n, 1, #query) == query or string.sub(d, 1, #query) == query) then
						best = plr
					end
				end
			end
			return best
		end

		-- movement input: three sources, the strongest one wins.
		-- 1) PlayerModule ControlModule  2) Humanoid.MoveDirection  3) WASD
		-- The ControlModule is retried every 2s instead of being cached as "failed" forever,
		-- and a live-but-silent ControlModule (game disabled it) no longer hides the other sources.
		local controls, controlsTriedAt = nil, -10
		local function getControls()
			if controls then
				return controls
			end
			if os.clock() - controlsTriedAt < 2 then
				return nil
			end
			controlsTriedAt = os.clock()
			pcall(function()
				local scripts = LocalPlayer:FindFirstChild("PlayerScripts")
				local mod = scripts and scripts:FindFirstChild("PlayerModule")
				if mod then
					local got = require(mod):GetControls()
					if got then
						controls = got
					end
				end
			end)
			return controls
		end

		-- returns camera-relative input (x = right, z = backward, so forward is negative z) and the source name
		local function readMove(hum, cam)
			local bestV, bestSrc, bestMag = Vector3.zero, "none", 0.01
			local c = getControls()
			if c then
				local ok, v = pcall(function()
					return c:GetMoveVector()
				end)
				if ok and typeof(v) == "Vector3" and v.Magnitude > bestMag then
					bestV, bestSrc, bestMag = v, "ControlModule", v.Magnitude
				end
			end
			if hum and cam then
				local md = hum.MoveDirection
				local look = cam.CFrame.LookVector
				local flat = Vector3.new(look.X, 0, look.Z)
				if md.Magnitude > bestMag and flat.Magnitude > 0.01 then
					local o = CFrame.lookAt(Vector3.zero, flat.Unit):VectorToObjectSpace(md)
					bestV, bestSrc, bestMag = Vector3.new(o.X, 0, o.Z), "MoveDirection", md.Magnitude
				end
			end
			local kx = (UserInputService:IsKeyDown(Enum.KeyCode.D) and 1 or 0) - (UserInputService:IsKeyDown(Enum.KeyCode.A) and 1 or 0)
			local kz = (UserInputService:IsKeyDown(Enum.KeyCode.S) and 1 or 0) - (UserInputService:IsKeyDown(Enum.KeyCode.W) and 1 or 0)
			if (kx ~= 0 or kz ~= 0) and bestMag < 1 then
				bestV, bestSrc = Vector3.new(kx, 0, kz).Unit, "keyboard"
			end
			return bestV, bestSrc
		end

		-- ============================== commands ==============================
		-- 1. fly
		do
			local st = {}
			register({
				name = "fly", usage = "[speed]", desc = "Fly with the camera. Space up, Ctrl down",
				argKey = "speed",
				settings = {
					{ key = "speed", label = "Fly speed", type = "number", default = 60, min = 1, max = 1000 },
					{ key = "mode", label = "Mode", type = "choice", options = { "Velocity", "CFrame", "Normal" }, default = "Velocity" },
				},
				kind = "toggle", perChar = true,
				on = function(args)
					local speed = math.clamp(tonumber(args[1]) or 60, 1, 1000)
					-- Velocity: BodyVelocity + BodyGyro + PlatformStand
					-- CFrame:   moves the root by speed * dt, velocity zeroed, PlatformStand
					-- Normal:   AssemblyLinearVelocity only, no BodyMovers, no PlatformStand
					local mode = byName.fly.cfg.mode
					local hum, root = getHum(), getRoot()
					if not hum or not root then
						error("no character yet", 0)
					end

					-- the game may delete BodyMovers or reset PlatformStand mid-round, so both are re-asserted every frame
					local function ensureMovers()
						if not st.bv or st.bv.Parent ~= root then
							if st.bv then
								pcall(function()
									st.bv:Destroy()
								end)
							end
							local bv = Instance.new("BodyVelocity")
							bv.Name = "SynapseCMDFlyVelocity"
							bv.MaxForce = Vector3.new(1e9, 1e9, 1e9)
							bv.Velocity = Vector3.zero
							bv.Parent = root
							st.bv = bv
						end
						if not st.bg or st.bg.Parent ~= root then
							if st.bg then
								pcall(function()
									st.bg:Destroy()
								end)
							end
							local bg = Instance.new("BodyGyro")
							bg.Name = "SynapseCMDFlyGyro"
							bg.MaxTorque = Vector3.new(1e9, 1e9, 1e9)
							bg.P = 9e4
							bg.CFrame = root.CFrame
							bg.Parent = root
							st.bg = bg
						end
					end

					local stand = mode ~= "Normal"
					if mode == "Velocity" then
						ensureMovers()
					end
					if stand then
						hum.PlatformStand = true
					end
					st.src = "none"
					st.upUntil = 0
					-- the mobile jump button has no key, JumpRequest is the only signal it gives
					st.jumpConn = UserInputService.JumpRequest:Connect(function()
						st.upUntil = os.clock() + 0.25
					end)
					st.conn = RunService.Heartbeat:Connect(function(dt)
						local cam = Workspace.CurrentCamera
						if not cam or not root.Parent or hum.Health <= 0 then
							return
						end
						if mode == "Velocity" then
							ensureMovers()
						end
						if stand and not hum.PlatformStand then
							hum.PlatformStand = true
						end
						local input, src = readMove(hum, cam)
						if src ~= "none" and src ~= st.src then
							st.src = src
							report("fly on, " .. mode .. ", speed " .. speed .. " | input: " .. src)
						end
						local look = cam.CFrame.LookVector
						local v = look * (-input.Z) + cam.CFrame.RightVector * input.X
						if UserInputService:IsKeyDown(Enum.KeyCode.Space) or os.clock() < st.upUntil then
							v += Vector3.yAxis
						end
						if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
							v -= Vector3.yAxis
						end
						if v.Magnitude > 1 then
							v = v.Unit
						end
						local flat = Vector3.new(look.X, 0, look.Z)
						if mode == "Velocity" then
							st.bv.Velocity = v * speed
							root.AssemblyLinearVelocity = v * speed
							if flat.Magnitude > 0.01 then
								st.bg.CFrame = CFrame.lookAt(root.Position, root.Position + flat)
							end
						elseif mode == "CFrame" then
							root.AssemblyLinearVelocity = Vector3.zero
							root.AssemblyAngularVelocity = Vector3.zero
							local pos = root.Position + v * speed * dt
							if flat.Magnitude > 0.01 then
								root.CFrame = CFrame.lookAt(pos, pos + flat)
							else
								root.CFrame = root.CFrame.Rotation + pos
							end
						else
							root.AssemblyLinearVelocity = v * speed
						end
					end)
					return "fly on, " .. mode .. ", speed " .. speed
				end,
				off = function()
					if st.conn then
						st.conn:Disconnect()
						st.conn = nil
					end
					if st.jumpConn then
						st.jumpConn:Disconnect()
						st.jumpConn = nil
					end
					if st.bv then
						st.bv:Destroy()
						st.bv = nil
					end
					if st.bg then
						st.bg:Destroy()
						st.bg = nil
					end
					local hum, root = getHum(), getRoot()
					if hum then
						hum.PlatformStand = false
					end
					if root then
						root.AssemblyLinearVelocity = Vector3.zero
					end
				end,
			})
		end

		-- 1b. flyjump: mid-air jump with no cooldown, hold jump to keep rising
		do
			local st = {}
			register({
				name = "flyjump", aliases = { "fj" }, usage = "[power]", desc = "Jump in mid-air with no cooldown. Hold to rise",
				argKey = "power",
				settings = {
					{ key = "power", label = "Jump power", type = "number", default = 50, min = 1, max = 500 },
				},
				kind = "toggle", perChar = true,
				on = function(args)
					local power = math.clamp(tonumber(args[1]) or 50, 1, 500)
					if not getHum() or not getRoot() then
						error("no character yet", 0)
					end
					st.pulseUntil = 0
					st.jumpConn = UserInputService.JumpRequest:Connect(function()
						st.pulseUntil = os.clock() + 0.2
					end)
					st.conn = RunService.Heartbeat:Connect(function()
						local r = getRoot()
						if not r or not r.Parent then
							return
						end
						if UserInputService:IsKeyDown(Enum.KeyCode.Space) or os.clock() < st.pulseUntil or (getHum() and getHum().Jump) then
							local vel = r.AssemblyLinearVelocity
							r.AssemblyLinearVelocity = Vector3.new(vel.X, power, vel.Z)
						end
					end)
					return "flyjump on, power " .. power
				end,
				off = function()
					if st.conn then
						st.conn:Disconnect()
						st.conn = nil
					end
					if st.jumpConn then
						st.jumpConn:Disconnect()
						st.jumpConn = nil
					end
				end,
			})
		end

		-- 1c. invisible: the root is sent far below the map for the replication step only
		-- Frame order: RenderStepped -> physics -> Heartbeat -> network send.
		--   Heartbeat:               save the real CFrame, move the root down (this is what gets replicated)
		--   RenderStepped (First):   put the root back before physics and the camera run next frame
		-- Your own client never simulates or renders from the hidden position, so no CameraOffset is needed.
		-- The restore is a bound step instead of RenderStepped:Wait() inside Heartbeat, which stacked a
		-- waiting thread per frame. Movement another script applied while hidden is carried over on restore.
		do
			local st = { origT = {} }

			local function hiddenY()
				local floorY = Workspace.FallenPartsDestroyHeight
				if byName.invisible.cfg.depth == "Deep" or floorY < -1e6 then
					return -200000
				end
				return floorY + 30
			end

			local function restore()
				local r = st.root
				if st.saved and r and r.Parent then
					r.CFrame = st.saved + (r.Position - st.down)
				end
				st.saved = nil
			end

			register({
				name = "invisible", aliases = { "invis", "ghost" }, desc = "Hide from other players (you stay visible to yourself)",
				settings = {
					{ key = "depth", label = "Depth", type = "choice", options = { "Safe", "Deep" }, default = "Safe" },
					{ key = "ghost", label = "Self fade", type = "number", default = 0.5, min = 0, max = 1 },
				},
				kind = "toggle", perChar = true,
				on = function()
					local hum, root = getHum(), getRoot()
					if not hum or not root then
						error("no character yet", 0)
					end
					local ghost = math.clamp(tonumber(byName.invisible.cfg.ghost) or 0.5, 0, 1)
					st.origT = {}
					for _, d in ipairs(hum.Parent:GetDescendants()) do
						if d:IsA("BasePart") and d ~= root and d.Transparency < 1 then
							st.origT[d] = d.Transparency
							d.Transparency = math.max(d.Transparency, ghost)
						end
					end
					st.saved = nil
					pcall(RunService.UnbindFromRenderStep, RunService, "SynapseCMDInvisible")
					RunService:BindToRenderStep("SynapseCMDInvisible", Enum.RenderPriority.First.Value, restore)
					st.hb = RunService.Heartbeat:Connect(function()
						local h, r = getHum(), getRoot()
						if not h or not r or not r.Parent or h.Health <= 0 or h.Sit then
							return
						end
						if st.saved then
							return
						end
						st.root = r
						st.saved = r.CFrame
						local p = r.Position
						st.down = Vector3.new(p.X, hiddenY(), p.Z)
						r.CFrame = r.CFrame.Rotation + st.down
					end)
					return "invisible on, " .. byName.invisible.cfg.depth
				end,
				off = function()
					if st.hb then
						st.hb:Disconnect()
						st.hb = nil
					end
					pcall(RunService.UnbindFromRenderStep, RunService, "SynapseCMDInvisible")
					restore()
					for part, t in pairs(st.origT) do
						if part.Parent then
							part.Transparency = t
						end
					end
					st.origT = {}
				end,
			})
		end

		-- 2. bhop
		do
			local st = {}
			register({
				name = "bhop", usage = "[speed]", desc = "Hold jump to bunny hop, optional WalkSpeed",
				kind = "toggle", perChar = true,
				on = function(args)
					local hum = getHum()
					if not hum then
						error("no character yet", 0)
					end
					local want = tonumber(args[1])
					if want then
						want = math.clamp(want, 0, 1000)
					end
					st.orig = hum.WalkSpeed
					st.conn = RunService.Heartbeat:Connect(function()
						local h = getHum()
						if not h or h.Health <= 0 then
							return
						end
						if want and h.WalkSpeed ~= want then
							h.WalkSpeed = want
						end
						if h.FloorMaterial ~= Enum.Material.Air
							and (UserInputService:IsKeyDown(Enum.KeyCode.Space) or h.Jump) then
							h:ChangeState(Enum.HumanoidStateType.Jumping)
						end
					end)
					return want and ("bhop on, walkspeed " .. want) or "bhop on - hold jump"
				end,
				off = function()
					if st.conn then
						st.conn:Disconnect()
						st.conn = nil
					end
					local h = getHum()
					if h and st.orig then
						h.WalkSpeed = st.orig
					end
					st.orig = nil
				end,
			})
		end

		-- 3. equiptools
		register({
			name = "equiptools", aliases = { "equipall" }, desc = "Equip every tool in your backpack",
			run = function()
				local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
				local char = LocalPlayer.Character
				if not backpack or not char then
					error("no backpack or character", 0)
				end
				local n = 0
				for _, item in ipairs(backpack:GetChildren()) do
					if item:IsA("Tool") then
						item.Parent = char
						n += 1
					end
				end
				return "equipped " .. n .. " tool(s)"
			end,
		})

		-- 4. spin
		do
			local st = {}
			register({
				name = "spin", usage = "[speed]", desc = "Spin your character around",
				argKey = "speed", settings = { { key = "speed", label = "Spin speed", type = "number", default = 20, min = -500, max = 500 } },
				kind = "toggle", perChar = true,
				on = function(args)
					local speed = math.clamp(tonumber(args[1]) or 20, -500, 500)
					local root = getRoot()
					if not root then
						error("no character yet", 0)
					end
					local bav = Instance.new("BodyAngularVelocity")
					bav.Name = "SynapseCMDSpin"
					bav.MaxTorque = Vector3.new(0, 1e9, 0)
					bav.P = 1e5
					bav.AngularVelocity = Vector3.new(0, speed, 0)
					bav.Parent = root
					st.bav = bav
					return "spin on, speed " .. speed
				end,
				off = function()
					if st.bav then
						st.bav:Destroy()
						st.bav = nil
					end
				end,
			})
		end

		-- 5. noclip
		do
			local st = { touched = {}, parts = {} }

			-- the part list is cached and kept in sync by events, so the per-frame loop allocates nothing;
			-- the old version called GetDescendants() on every Stepped, which is where the lag came from
			local function track(inst)
				if inst:IsA("BasePart") then
					st.parts[inst] = true
				end
			end

			local function unbind()
				if st.addConn then
					st.addConn:Disconnect()
					st.addConn = nil
				end
				if st.remConn then
					st.remConn:Disconnect()
					st.remConn = nil
				end
				table.clear(st.parts)
			end

			local function bind(char)
				unbind()
				if not char then
					return
				end
				for _, d in ipairs(char:GetDescendants()) do
					track(d)
				end
				st.addConn = char.DescendantAdded:Connect(track)
				st.remConn = char.DescendantRemoving:Connect(function(d)
					st.parts[d] = nil
					st.touched[d] = nil
				end)
			end

			register({
				name = "noclip", desc = "Walk through walls", kind = "toggle",
				on = function()
					bind(LocalPlayer.Character)
					st.charConn = LocalPlayer.CharacterAdded:Connect(bind)
					st.conn = RunService.Stepped:Connect(function()
						for part in pairs(st.parts) do
							if part.CanCollide then
								st.touched[part] = true
								part.CanCollide = false
							end
						end
					end)
					return "noclip on"
				end,
				off = function()
					if st.conn then
						st.conn:Disconnect()
						st.conn = nil
					end
					if st.charConn then
						st.charConn:Disconnect()
						st.charConn = nil
					end
					unbind()
					for part in pairs(st.touched) do
						if part.Parent then
							part.CanCollide = true
						end
					end
					st.touched = {}
				end,
			})
		end

		-- 6. speed
		-- Normal:   sets WalkSpeed and re-asserts it on the property signal, Stepped and Heartbeat
		--           (games that reset WalkSpeed every frame lose the fight)
		-- CFrame:   leaves WalkSpeed alone, adds (speed - WalkSpeed) * dt of movement along the input direction every frame
		-- Teleport: the same distance, applied in hops every "step" seconds
		-- CFrame and Teleport do not depend on WalkSpeed, so they work where the game controls it
		do
			local st = {}

			-- horizontal world-space move direction, from MoveDirection first, then the ControlModule / keys
			local function worldMove(hum)
				local md = hum.MoveDirection
				if md.Magnitude > 0.01 then
					return md
				end
				local cam = Workspace.CurrentCamera
				if not cam then
					return Vector3.zero
				end
				local input = readMove(hum, cam)
				if input.Magnitude < 0.01 then
					return Vector3.zero
				end
				local look, right = cam.CFrame.LookVector, cam.CFrame.RightVector
				local f = Vector3.new(look.X, 0, look.Z)
				local r = Vector3.new(right.X, 0, right.Z)
				if f.Magnitude < 0.01 or r.Magnitude < 0.01 then
					return Vector3.zero
				end
				local d = f.Unit * (-input.Z) + r.Unit * input.X
				return d.Magnitude > 1 and d.Unit or d
			end

			register({
				name = "speed", aliases = { "walkspeed", "ws" }, usage = "[n]", desc = "Set speed (CFrame, Teleport or Normal)",
				argKey = "value",
				settings = {
					{ key = "value", label = "Speed", type = "number", default = 50, min = 0, max = 1000 },
					{ key = "mode", label = "Mode", type = "choice", options = { "CFrame", "Teleport", "Normal" }, default = "Normal" },
					{ key = "step", label = "Teleport step (s)", type = "number", default = 0.1, min = 0.02, max = 1 },
				},
				kind = "toggle", perChar = true,
				on = function(args)
					local want = math.clamp(tonumber(args[1]) or 50, 0, 1000)
					local cfg = byName.speed.cfg
					local mode = cfg.mode
					local step = math.clamp(tonumber(cfg.step) or 0.1, 0.02, 1)
					local hum = getHum()
					if not hum then
						error("no character yet", 0)
					end

					if mode == "Normal" then
						st.orig = hum.WalkSpeed
						hum.WalkSpeed = want
						local function hold()
							local h = getHum()
							if h and h.WalkSpeed ~= want then
								h.WalkSpeed = want
							end
						end
						st.sig = hum:GetPropertyChangedSignal("WalkSpeed"):Connect(hold)
						st.conn = RunService.Stepped:Connect(hold)
						st.conn2 = RunService.Heartbeat:Connect(hold)
						return "speed " .. want .. ", Normal"
					end

					st.acc = 0
					st.conn = RunService.Heartbeat:Connect(function(dt)
						local h, r = getHum(), getRoot()
						if not h or not r or h.Health <= 0 or h.Sit then
							return
						end
						local dir = worldMove(h)
						if dir.Magnitude < 0.01 then
							st.acc = 0
							return
						end
						-- only the part the game's own WalkSpeed does not already cover
						local extra = math.max(want - h.WalkSpeed, 0)
						if extra <= 0 then
							return
						end
						if mode == "CFrame" then
							r.CFrame = r.CFrame + dir * extra * dt
						else
							st.acc += dt
							if st.acc >= step then
								r.CFrame = r.CFrame + dir * extra * st.acc
								st.acc = 0
							end
						end
					end)
					return "speed " .. want .. ", " .. mode
				end,
				off = function()
					for _, key in ipairs({ "sig", "conn", "conn2" }) do
						if st[key] then
							st[key]:Disconnect()
							st[key] = nil
						end
					end
					local h = getHum()
					if h and st.orig then
						h.WalkSpeed = st.orig
					end
					st.orig = nil
				end,
			})
		end

		-- 7. jumppower
		do
			local st = {}
			register({
				name = "jumppower", aliases = { "jp" }, usage = "[n]", desc = "Set JumpPower (default 100)",
				argKey = "value", settings = { { key = "value", label = "JumpPower", type = "number", default = 100, min = 0, max = 1000 } },
				kind = "toggle", perChar = true,
				on = function(args)
					local want = math.clamp(tonumber(args[1]) or 100, 0, 1000)
					local hum = getHum()
					if not hum then
						error("no character yet", 0)
					end
					st.origPower, st.origUse = hum.JumpPower, hum.UseJumpPower
					hum.UseJumpPower = true
					hum.JumpPower = want
					st.conn = RunService.Heartbeat:Connect(function()
						local h = getHum()
						if h then
							if not h.UseJumpPower then
								h.UseJumpPower = true
							end
							if h.JumpPower ~= want then
								h.JumpPower = want
							end
						end
					end)
					return "jumppower " .. want
				end,
				off = function()
					if st.conn then
						st.conn:Disconnect()
						st.conn = nil
					end
					local h = getHum()
					if h and st.origPower then
						h.UseJumpPower = st.origUse
						h.JumpPower = st.origPower
					end
					st.origPower, st.origUse = nil, nil
				end,
			})
		end

		-- 8. infjump: one mid-air jump per press, at most one per cooldown
		-- The jump is applied directly (state change plus upward velocity at your JumpPower), because
		-- ChangeState(Jumping) alone is ignored while airborne. Presses are read from JumpRequest and from the
		-- rising edge of Humanoid.Jump, since JumpRequest does not re-fire while the mobile button stays down.
		do
			local st = {}
			register({
				name = "infjump", aliases = { "ij" }, usage = "[cooldown]", desc = "Jump again in mid-air",
				argKey = "cooldown",
				settings = {
					{ key = "cooldown", label = "Cooldown (s)", type = "number", default = 0.1, min = 0, max = 10 },
				},
				kind = "toggle",
				on = function(args)
					local cd = math.clamp(tonumber(args[1]) or 0.1, 0, 10)
					st.last = -10
					st.prevJump = false
					local function doJump()
						local now = os.clock()
						if now - st.last < cd then
							return
						end
						local h, r = getHum(), getRoot()
						if not h or not r or h.Health <= 0 then
							return
						end
						st.last = now
						h:ChangeState(Enum.HumanoidStateType.Jumping)
						local power = h.UseJumpPower and h.JumpPower or math.sqrt(2 * Workspace.Gravity * h.JumpHeight)
						local v = r.AssemblyLinearVelocity
						r.AssemblyLinearVelocity = Vector3.new(v.X, power, v.Z)
					end
					st.conn = UserInputService.JumpRequest:Connect(doJump)
					st.poll = RunService.Heartbeat:Connect(function()
						local h = getHum()
						local down = h ~= nil and h.Jump
						if down and not st.prevJump then
							doJump()
						end
						st.prevJump = down
					end)
					return "infinite jump on, cooldown " .. cd .. "s"
				end,
				off = function()
					for _, key in ipairs({ "conn", "poll" }) do
						if st[key] then
							st[key]:Disconnect()
							st[key] = nil
						end
					end
				end,
			})
		end

		-- 9. gravity
		do
			local st = {}
			register({
				name = "gravity", aliases = { "grav" }, usage = "[n]", desc = "Set workspace gravity (default 50)",
				argKey = "value", settings = { { key = "value", label = "Gravity", type = "number", default = 50, min = 0, max = 1000 } },
				kind = "toggle",
				on = function(args)
					local want = tonumber(args[1]) or 50
					if st.orig == nil then
						st.orig = Workspace.Gravity
					end
					Workspace.Gravity = want
					return "gravity " .. want
				end,
				off = function()
					if st.orig ~= nil then
						Workspace.Gravity = st.orig
						st.orig = nil
					end
				end,
			})
		end

		-- 10. fov
		do
			local st = {}
			register({
				name = "fov", usage = "[n]", desc = "Set camera field of view (default 100)", kind = "toggle",
				argKey = "value", settings = { { key = "value", label = "Field of view", type = "number", default = 100, min = 1, max = 120 } },
				on = function(args)
					local want = math.clamp(tonumber(args[1]) or 100, 1, 120)
					local cam = Workspace.CurrentCamera
					if not cam then
						error("no camera", 0)
					end
					if st.orig == nil then
						st.orig = cam.FieldOfView
					end
					st.conn = RunService.RenderStepped:Connect(function()
						local c = Workspace.CurrentCamera
						if c and c.FieldOfView ~= want then
							c.FieldOfView = want
						end
					end)
					return "fov " .. want
				end,
				off = function()
					if st.conn then
						st.conn:Disconnect()
						st.conn = nil
					end
					local cam = Workspace.CurrentCamera
					if cam and st.orig ~= nil then
						cam.FieldOfView = st.orig
					end
					st.orig = nil
				end,
			})
		end

		-- 11. zoom
		register({
			name = "zoom", usage = "[max]", desc = "Raise the camera max zoom distance",
			run = function(args)
				local want = math.max(0.5, tonumber(args[1]) or 100000)
				LocalPlayer.CameraMaxZoomDistance = want
				return "max zoom " .. want
			end,
		})

		-- 12. fullbright
		do
			local st = {}
			local KEYS = { "Brightness", "ClockTime", "FogEnd", "GlobalShadows", "Ambient", "OutdoorAmbient" }
			local WANT = {
				Brightness = 2,
				ClockTime = 14,
				FogEnd = 100000,
				GlobalShadows = false,
				Ambient = Color3.fromRGB(178, 178, 178),
				OutdoorAmbient = Color3.fromRGB(178, 178, 178),
			}
			register({
				name = "fullbright", aliases = { "fb" }, desc = "Remove darkness and fog", kind = "toggle",
				on = function()
					st.saved = {}
					for _, key in ipairs(KEYS) do
						st.saved[key] = Lighting[key]
					end
					st.conn = RunService.Heartbeat:Connect(function()
						for key, value in pairs(WANT) do
							if Lighting[key] ~= value then
								Lighting[key] = value
							end
						end
					end)
					return "fullbright on"
				end,
				off = function()
					if st.conn then
						st.conn:Disconnect()
						st.conn = nil
					end
					for key, value in pairs(st.saved or {}) do
						Lighting[key] = value
					end
					st.saved = nil
				end,
			})
		end

		-- 13. time
		register({
			name = "time", usage = "<0-24>", desc = "Set the time of day (clock hours)",
			run = function(args)
				local hours = tonumber(args[1])
				if not hours or hours < 0 or hours > 24 then
					error("usage: time <0-24>", 0)
				end
				Lighting.ClockTime = hours
				return "time set to " .. hours
			end,
		})

		-- 14. esp
		do
			local st = { tags = {}, conns = {}, charConns = {}, accum = 0, running = false }
			local function untag(plr)
				local t = st.tags[plr]
				if t then
					if t.hl then
						t.hl:Destroy()
					end
					if t.bb then
						t.bb:Destroy()
					end
					st.tags[plr] = nil
				end
			end
			local function tag(plr)
				if plr == LocalPlayer or not st.running then
					return
				end
				local char = plr.Character
				if not char then
					return
				end
				untag(plr)
				local head = char:WaitForChild("Head", 5)
				if not head or not st.running or plr.Character ~= char then
					return
				end
				local hl = Instance.new("Highlight")
				hl.Name = "SynapseCMDESP"
				hl.FillColor = Color3.fromRGB(219, 0, 0)
				hl.FillTransparency = 0.6
				hl.OutlineColor = Color3.new(1, 1, 1)
				hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
				hl.Parent = char
				local bb = Instance.new("BillboardGui")
				bb.Name = "SynapseCMDESPTag"
				bb.Adornee = head
				bb.AlwaysOnTop = true
				bb.Size = UDim2.fromOffset(180, 30)
				bb.StudsOffset = Vector3.new(0, 2.4, 0)
				bb.Parent = head
				local text = Instance.new("TextLabel")
				text.BackgroundTransparency = 1
				text.Size = UDim2.fromScale(1, 1)
				text.Font = Enum.Font.GothamBold
				text.TextSize = 14
				text.TextColor3 = Color3.new(1, 1, 1)
				text.TextStrokeTransparency = 0.4
				text.Text = plr.DisplayName
				text.Parent = bb
				st.tags[plr] = { hl = hl, bb = bb, text = text, head = head }
			end
			local function watch(plr)
				if plr == LocalPlayer or st.charConns[plr] then
					return
				end
				st.charConns[plr] = plr.CharacterAdded:Connect(function()
					task.spawn(tag, plr)
				end)
				task.spawn(tag, plr)
			end
			register({
				name = "esp", desc = "Highlight players with name and distance", kind = "toggle",
				on = function()
					st.running = true
					for _, plr in ipairs(Players:GetPlayers()) do
						watch(plr)
					end
					st.conns[#st.conns + 1] = Players.PlayerAdded:Connect(watch)
					st.conns[#st.conns + 1] = Players.PlayerRemoving:Connect(function(plr)
						if st.charConns[plr] then
							st.charConns[plr]:Disconnect()
							st.charConns[plr] = nil
						end
						untag(plr)
					end)
					st.conns[#st.conns + 1] = RunService.Heartbeat:Connect(function(dt)
						st.accum += dt
						if st.accum < 0.25 then
							return
						end
						st.accum = 0
						local root = getRoot()
						for plr, t in pairs(st.tags) do
							if t.head and t.head.Parent and t.text then
								local dist = root and math.floor((t.head.Position - root.Position).Magnitude) or 0
								t.text.Text = string.format("%s [%d]", plr.DisplayName, dist)
							end
						end
					end)
					return "esp on"
				end,
				off = function()
					st.running = false
					for _, conn in ipairs(st.conns) do
						conn:Disconnect()
					end
					st.conns = {}
					for plr, conn in pairs(st.charConns) do
						conn:Disconnect()
						st.charConns[plr] = nil
					end
					for plr in pairs(st.tags) do
						untag(plr)
					end
				end,
			})
		end

		-- 15. tp
		register({
			name = "tp", aliases = { "goto" }, usage = "<player>", desc = "Teleport to a player (name prefix works)",
			run = function(args)
				local target = findPlayer(args[1])
				if not target then
					error("usage: tp <player> - no player matched", 0)
				end
				local theirs = target.Character and (target.Character:FindFirstChild("HumanoidRootPart"))
				local mine = getRoot()
				if not theirs or not mine then
					error("character missing", 0)
				end
				mine.CFrame = theirs.CFrame * CFrame.new(0, 0, 3)
				return "teleported to " .. target.DisplayName
			end,
		})

		-- 16. view
		do
			local st = {}
			register({
				name = "view", aliases = { "spectate" }, usage = "<player>", desc = "Spectate a player",
				kind = "toggle",
				on = function(args)
					local target = findPlayer(args[1])
					if not target then
						error("usage: view <player> - no player matched", 0)
					end
					st.target = target
					st.conn = RunService.RenderStepped:Connect(function()
						local cam = Workspace.CurrentCamera
						local char = st.target and st.target.Character
						local hum = char and char:FindFirstChildOfClass("Humanoid")
						if cam and hum and cam.CameraSubject ~= hum then
							cam.CameraSubject = hum
						end
					end)
					return "viewing " .. target.DisplayName
				end,
				off = function()
					if st.conn then
						st.conn:Disconnect()
						st.conn = nil
					end
					st.target = nil
					local cam = Workspace.CurrentCamera
					local hum = getHum()
					if cam and hum then
						cam.CameraSubject = hum
					end
				end,
			})
		end

		-- 17. reset
		register({
			name = "reset", aliases = { "die" }, desc = "Reset your character",
			run = function()
				local hum = getHum()
				if not hum then
					error("no character", 0)
				end
				hum.Health = 0
				return "reset"
			end,
		})

		-- 18. refresh
		register({
			name = "refresh", aliases = { "re" }, desc = "Respawn and return to the same spot",
			run = function()
				local hum, root = getHum(), getRoot()
				if not hum or not root then
					error("no character", 0)
				end
				local spot = root.CFrame
				local conn
				conn = LocalPlayer.CharacterAdded:Connect(function(char)
					conn:Disconnect()
					local newRoot = char:WaitForChild("HumanoidRootPart", 10)
					if newRoot then
						task.wait(0.1)
						newRoot.CFrame = spot
					end
				end)
				hum.Health = 0
				return "refreshing at your position"
			end,
		})

		-- 19. rejoin
		register({
			name = "rejoin", aliases = { "rj" }, desc = "Rejoin the current server",
			run = function()
				if #Players:GetPlayers() <= 1 then
					TeleportService:Teleport(game.PlaceId, LocalPlayer)
				else
					TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, LocalPlayer)
				end
				return "rejoining..."
			end,
		})

		-- 20. serverhop
		register({
			name = "serverhop", aliases = { "hop", "shop" }, desc = "Join another public server of this game",
			run = function()
				local url = string.format("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100", game.PlaceId)
				local body
				local fn = (type(request) == "function" and request) or (type(http_request) == "function" and http_request) or nil
				if fn then
					local ok, res = pcall(fn, { Url = url, Method = "GET" })
					if ok and type(res) == "table" then
						body = res.Body
					end
				end
				if type(body) ~= "string" then
					local ok, res = pcall(function()
						return game:HttpGet(url)
					end)
					if ok then
						body = res
					end
				end
				if type(body) ~= "string" then
					error("no HTTP function available (request / HttpGet)", 0)
				end
				local data = HttpService:JSONDecode(body)
				local pool = {}
				for _, server in ipairs(data.data or {}) do
					if server.id ~= game.JobId and type(server.playing) == "number" and type(server.maxPlayers) == "number"
						and server.playing < server.maxPlayers then
						pool[#pool + 1] = server.id
					end
				end
				if #pool == 0 then
					error("no other public server found", 0)
				end
				TeleportService:TeleportToPlaceInstance(game.PlaceId, pool[math.random(#pool)], LocalPlayer)
				return "hopping..."
			end,
		})

		-- 21. antiafk
		do
			local st = {}
			register({
				name = "antiafk", aliases = { "afk" }, desc = "Stop the 20 minute idle kick", kind = "toggle",
				on = function()
					st.conn = LocalPlayer.Idled:Connect(function()
						VirtualUser:CaptureController()
						VirtualUser:ClickButton2(Vector2.new())
					end)
					return "anti-afk on"
				end,
				off = function()
					if st.conn then
						st.conn:Disconnect()
						st.conn = nil
					end
				end,
			})
		end

		-- 22. clicktp
		do
			local st = {}
			register({
				name = "clicktp", aliases = { "ctp" }, desc = "Ctrl + click to teleport (PC)", kind = "toggle",
				on = function()
					st.conn = UserInputService.InputBegan:Connect(function(input, processed)
						if processed or input.UserInputType ~= Enum.UserInputType.MouseButton1 then
							return
						end
						if not UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
							return
						end
						local mouse = LocalPlayer:GetMouse()
						local root = getRoot()
						if root and mouse.Hit then
							root.CFrame = CFrame.new(mouse.Hit.Position + Vector3.new(0, 3, 0))
						end
					end)
					return "click teleport on - hold Ctrl and click"
				end,
				off = function()
					if st.conn then
						st.conn:Disconnect()
						st.conn = nil
					end
				end,
			})
		end

		-- 23. freeze
		do
			local st = {}
			register({
				name = "freeze", desc = "Anchor your character in place", kind = "toggle", perChar = true,
				on = function()
					local root = getRoot()
					if not root then
						error("no character yet", 0)
					end
					root.Anchored = true
					st.root = root
					return "frozen"
				end,
				off = function()
					if st.root then
						st.root.Anchored = false
						st.root = nil
					end
				end,
			})
		end

		-- 24. sit
		register({
			name = "sit", desc = "Make your character sit",
			run = function()
				local hum = getHum()
				if not hum then
					error("no character", 0)
				end
				hum.Sit = true
				return "sitting"
			end,
		})

		-- 25. light
		do
			local st = {}
			register({
				name = "light", desc = "Carry a light around (local)", kind = "toggle", perChar = true,
				on = function()
					local root = getRoot()
					if not root then
						error("no character yet", 0)
					end
					local lamp = Instance.new("PointLight")
					lamp.Name = "SynapseCMDLight"
					lamp.Range = 60
					lamp.Brightness = 2
					lamp.Shadows = false
					lamp.Parent = root
					st.lamp = lamp
					return "light on"
				end,
				off = function()
					if st.lamp then
						st.lamp:Destroy()
						st.lamp = nil
					end
				end,
			})
		end

		-- 26. fpscap
		register({
			name = "fpscap", usage = "[n]", desc = "Set the executor FPS cap (default 240)",
			run = function(args)
				if type(setfpscap) ~= "function" then
					error("setfpscap is not available in this executor", 0)
				end
				local want = math.clamp(math.floor(tonumber(args[1]) or 240), 1, 1000)
				setfpscap(want)
				return "fps cap " .. want
			end,
		})

		-- 27. pos
		register({
			name = "pos", aliases = { "position" }, desc = "Show and copy your position",
			run = function()
				local root = getRoot()
				if not root then
					error("no character", 0)
				end
				local p = root.Position
				local text = string.format("%.2f, %.2f, %.2f", p.X, p.Y, p.Z)
				if type(setclipboard) == "function" then
					pcall(setclipboard, text)
				end
				return "position " .. text
			end,
		})

		-- 28. unequiptools
		register({
			name = "unequiptools", aliases = { "unequipall" }, desc = "Put all held tools back in the backpack",
			run = function()
				local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
				local char = LocalPlayer.Character
				if not backpack or not char then
					error("no backpack or character", 0)
				end
				local n = 0
				for _, item in ipairs(char:GetChildren()) do
					if item:IsA("Tool") then
						item.Parent = backpack
						n += 1
					end
				end
				return "unequipped " .. n .. " tool(s)"
			end,
		})

		-- diag: what is under each tap, and where this window is mounted
		do
			local st = {}
			local function topObjects(container, x, y)
				if not container then
					return "n/a"
				end
				local ok, found = pcall(function()
					return container:GetGuiObjectsAtPosition(x, y)
				end)
				if not ok or type(found) ~= "table" then
					return "n/a"
				end
				local names = {}
				for i = 1, math.min(#found, 4) do
					names[#names + 1] = found[i].Name
				end
				return #names > 0 and table.concat(names, " > ") or "(nothing)"
			end
			register({
				name = "diag", desc = "Log which GUI sits under each tap (open the console)", kind = "toggle",
				on = function()
					local okC, core = pcall(function()
						return game:GetService("CoreGui")
					end)
					if not okC then
						core = nil
					end
					local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
					local parentName = gui.Parent and gui.Parent:GetFullName() or "nil"
					warn(string.format("[diag] SynapseHome parent=%s enabled=%s order=%d absSize=%dx%d viewport=%s",
						parentName, tostring(gui.Enabled), gui.DisplayOrder, gui.AbsoluteSize.X, gui.AbsoluteSize.Y,
						tostring(Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize)))
					st.conn = UserInputService.InputBegan:Connect(function(input, processed)
						if not isTap(input) then
							return
						end
						local x, y = input.Position.X, input.Position.Y
						warn(string.format("[diag] tap %d,%d processed=%s | PlayerGui: %s | CoreGui: %s",
							x, y, tostring(processed), topObjects(playerGui, x, y), topObjects(core, x, y)))
					end)
					return "diag on, taps go to the console | parent: " .. parentName
				end,
				off = function()
					if st.conn then
						st.conn:Disconnect()
						st.conn = nil
					end
				end,
			})
		end

		-- notify: sends a test notification; the gear picks the side and how long it stays
		do
			register({
				name = "notify", aliases = { "toast" }, usage = "[text]", desc = "Test notification. Gear: side and duration",
				silent = true,
				settings = {
					{ key = "side", label = "Side", type = "choice", options = { "Right", "Left" }, default = "Right" },
					{ key = "duration", label = "Duration (s)", type = "number", default = 3.5, min = 1, max = 15 },
				},
				run = function(args)
					local text = #args > 0 and table.concat(args, " ")
						or ("Notifications show at the top " .. string.lower(Sys.notifyCfg.side))
					Sys.notify(nil, text, "info")
					return "notification sent"
				end,
			})
			-- the gear and Sys.notify share one table
			byName.notify.cfg = Sys.notifyCfg
		end

		-- perf: what the UI is costing right now
		do
			register({
				name = "perf", desc = "Show how many UI objects SynapseCMD uses", silent = true,
				run = function()
					local total, images, texts, scaled, strokes = 0, 0, 0, 0, 0
					for _, d in ipairs(gui:GetDescendants()) do
						total += 1
						if d:IsA("ImageLabel") or d:IsA("ImageButton") then
							images += 1
						elseif d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox") then
							texts += 1
							if d.TextScaled then
								scaled += 1
							end
						end
						if d.Name == "IconStroke" then
							strokes += 1
						end
					end
					local msg = string.format(
						"%d UI objects: %d images, %d texts (%d auto-scaled), %d outline folders. LowGfx=%s, perf scale %d",
						total, images, texts, scaled, strokes, tostring(shared.SynapseLowGfx), Theme.Perf.scale
					)
					warn(LOG_TAG .. msg)
					Sys.notify("SynapseCMD UI", msg, "info")
					return msg
				end,
			})
		end

		-- lagtest: measures FPS and ping with the UI shown, hidden, and shown again
		do
			register({
				name = "lagtest", desc = "About 8 seconds: FPS and ping with the UI shown and hidden", silent = true,
				run = function()
					task.spawn(function()
						Sys.notify(nil, "Lag test running for about 8 seconds. Do not touch the screen.", "info")
						local a, pa = Sys.measureFps(2.5), Sys.ping()
						gui.Enabled = false
						local b, pb = Sys.measureFps(2.5), Sys.ping()
						gui.Enabled = true
						local c = Sys.measureFps(2.5)
						local verdict
						if b > a * 1.25 and b - a >= 4 then
							verdict = "The UI costs frames. Run lite."
						else
							verdict = "Hiding the UI changed nothing, so the load is the game, your connection or another script."
						end
						local msg = string.format(
							"UI shown %d FPS / %s ms, hidden %d FPS / %s ms, shown again %d FPS. %s",
							math.floor(a), pa and tostring(math.floor(pa)) or "?",
							math.floor(b), pb and tostring(math.floor(pb)) or "?",
							math.floor(c), verdict
						)
						warn(LOG_TAG .. msg)
						Sys.notify("Lag test", msg, "info")
					end)
					return "lag test started"
				end,
			})
			register({
				name = "lite", desc = "Opaque, flat UI: much cheaper to draw", silent = true,
				run = function()
					Sys.lite()
					Sys.notify(nil, "Lite mode on.", "success")
					return "lite mode on"
				end,
			})
		end

		-- 29. stopall
		register({
			name = "stopall", aliases = { "off" }, desc = "Turn off every active toggle command",
			run = function()
				local n = 0
				for _, def in ipairs(commands) do
					if def.kind == "toggle" and def.active then
						setToggle(def, false)
						n += 1
					end
				end
				return "stopped " .. n .. " command(s)"
			end,
		})

		-- 30. cmds
		local applyFilter
		register({
			name = "cmds", aliases = { "help", "commands" }, usage = "[filter]", desc = "Show or filter the command list",
			hidden = true,
			run = function(args)
				local shown = applyFilter(args[1] or "")
				list.CanvasPosition = Vector2.zero
				return shown .. " of " .. #commands .. " commands"
			end,
		})

		-- ============================== command settings ==============================
		-- the gear on a row opens this panel over the list
		local setPanel = new("Frame", {
			Name = "CommandSettings",
			Position = UDim2.fromScale(0.03, 0.43),
			Size = UDim2.fromScale(0.94, 0.52),
			BackgroundColor3 = Color3.fromRGB(10, 10, 10),
			BackgroundTransparency = 0.05,
			BorderSizePixel = 0,
			Active = true,
			Visible = false,
			ZIndex = 5,
			ClipsDescendants = true,
			Parent = page,
		}, { corner(0.05) })

		local setTitle = label({
			Name = "Title",
			Text = "",
			FontFace = FONT.Body,
			TextXAlignment = Enum.TextXAlignment.Left,
			Position = UDim2.fromScale(0.03, 0.02),
			Size = UDim2.fromScale(0.62, 0.14),
			Parent = setPanel,
		})

		local setBack = new("TextButton", {
			Name = "Back",
			Text = "Back",
			FontFace = FONT.Body,
			TextColor3 = TEXT,
			TextScaled = true,
			AutoButtonColor = false,
			BackgroundColor3 = PRIMARY,
			BackgroundTransparency = 0.15,
			BorderSizePixel = 0,
			Position = UDim2.fromScale(0.7, 0.03),
			Size = UDim2.fromScale(0.27, 0.12),
			Parent = setPanel,
		}, {
			corner(0.3),
			new("UIPadding", { PaddingTop = UDim.new(0.15, 0), PaddingBottom = UDim.new(0.15, 0) }),
		})
		pressFx(setBack)
		setBack.Activated:Connect(function()
			setPanel.Visible = false
		end)

		local setBody = new("ScrollingFrame", {
			Name = "Body",
			Position = UDim2.fromScale(0.03, 0.2),
			Size = UDim2.fromScale(0.94, 0.77),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = PRIMARY,
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			Parent = setPanel,
		}, {
			new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
		})

		-- a changed setting restarts an active command so the new value takes effect at once
		local function applySetting(def, key, value)
			def.cfg[key] = value
			if def.active then
				local _, msg = setToggle(def, true, {})
				report(msg)
			end
		end

		local function openSettings(def)
			for _, child in ipairs(setBody:GetChildren()) do
				if child:IsA("GuiObject") then
					child:Destroy()
				end
			end
			setTitle.Text = def.name .. " settings"
			local h = math.max(30, rowH)
			for order, s in ipairs(def.settings or {}) do
				local holder = new("Frame", {
					Name = "Set_" .. s.key,
					LayoutOrder = order,
					BackgroundColor3 = Color3.fromRGB(34, 34, 34),
					BackgroundTransparency = 0.35,
					BorderSizePixel = 0,
					Size = UDim2.new(1, 0, 0, h),
					Parent = setBody,
				}, { corner(0.22) })
				label({
					Name = "Name",
					Text = s.label,
					FontFace = FONT.Body,
					TextXAlignment = Enum.TextXAlignment.Left,
					Position = UDim2.fromScale(0.03, 0.16),
					Size = UDim2.fromScale(0.3, 0.68),
					Parent = holder,
				})
				if s.type == "number" then
					local field = new("TextBox", {
						Name = "Value",
						Text = tostring(def.cfg[s.key]),
						ClearTextOnFocus = false,
						FontFace = FONT.Body,
						TextColor3 = TEXT,
						TextScaled = true,
						BackgroundColor3 = Color3.new(0, 0, 0),
						BackgroundTransparency = 0.2,
						BorderSizePixel = 0,
						Position = UDim2.fromScale(0.58, 0.15),
						Size = UDim2.fromScale(0.39, 0.7),
						Parent = holder,
					}, { corner(0.3) })
					field.FocusLost:Connect(function()
						local n = tonumber(field.Text)
						if n then
							applySetting(def, s.key, math.clamp(n, s.min or -math.huge, s.max or math.huge))
						end
						field.Text = tostring(def.cfg[s.key])
					end)
				else
					local count = #s.options
					local gap = 0.02
					local width = (0.64 - gap * (count - 1)) / count
					local buttons = {}
					local function paint()
						for opt, btn in pairs(buttons) do
							local selected = def.cfg[s.key] == opt
							btn.BackgroundColor3 = selected and PRIMARY or Color3.fromRGB(60, 60, 60)
							btn.BackgroundTransparency = selected and 0.15 or 0.4
						end
					end
					for i, opt in ipairs(s.options) do
						local btn = new("TextButton", {
							Name = "Opt_" .. opt,
							Text = opt,
							FontFace = FONT.Body,
							TextColor3 = TEXT,
							TextScaled = true,
							AutoButtonColor = false,
							BorderSizePixel = 0,
							Position = UDim2.fromScale(0.33 + (i - 1) * (width + gap), 0.15),
							Size = UDim2.fromScale(width, 0.7),
							Parent = holder,
						}, {
							corner(0.3),
							new("UIPadding", { PaddingTop = UDim.new(0.18, 0), PaddingBottom = UDim.new(0.18, 0) }),
						})
						buttons[opt] = btn
						btn.Activated:Connect(function()
							if def.cfg[s.key] ~= opt then
								applySetting(def, s.key, opt)
							end
							paint()
						end)
					end
					paint()
				end
			end
			setPanel.Visible = true
		end

		-- ============================== rows ==============================
		for index, def in ipairs(commands) do
			-- build the rows five per frame instead of all in one frame
			if index > 1 and index % 5 == 0 then
				task.wait()
			end
			local row = new("TextButton", {
				Name = "Cmd_" .. def.name,
				Text = "",
				AutoButtonColor = false,
				BackgroundColor3 = Color3.fromRGB(34, 34, 34),
				BackgroundTransparency = 0.35,
				BorderSizePixel = 0,
				Size = UDim2.new(1, 0, 0, rowH),
				LayoutOrder = index,
				Parent = list,
			}, { corner(0.22) })
			pressFx(row)
			label({
				Name = "Name",
				Text = def.name,
				FontFace = FONT.Body,
				TextXAlignment = Enum.TextXAlignment.Left,
				Position = UDim2.fromScale(0.03, 0.16),
				Size = UDim2.fromScale(0.2, 0.68),
				Parent = row,
			})
			label({
				Name = "Usage",
				Text = def.usage,
				FontFace = FONT.Description,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTransparency = 0.45,
				Position = UDim2.fromScale(0.24, 0.24),
				Size = UDim2.fromScale(0.13, 0.52),
				Parent = row,
			})
			label({
				Name = "Description",
				Text = def.desc or "",
				FontFace = FONT.Description,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTransparency = 0.3,
				Position = UDim2.fromScale(0.38, 0.24),
				Size = UDim2.fromScale(def.settings and 0.4 or 0.47, 0.52),
				Parent = row,
			})
			local badge = new("TextLabel", {
				Name = "Badge",
				Text = "",
				FontFace = FONT.Body,
				TextScaled = true,
				BackgroundTransparency = 0.82,
				BorderSizePixel = 0,
				Position = UDim2.fromScale(0.87, 0.2),
				Size = UDim2.fromScale(0.11, 0.6),
			}, {
				corner(0.35),
				new("UIPadding", { PaddingTop = UDim.new(0.15, 0), PaddingBottom = UDim.new(0.15, 0) }),
			})
			badge.Parent = row
			def.row, def.badge = row, badge
			refreshRow(def)
			if def.hidden then
				row.Visible = false
			end
			if def.settings then
				local gear = new("ImageButton", {
					Name = "Gear",
					Image = A.Settings,
					ScaleType = Enum.ScaleType.Fit,
					AutoButtonColor = false,
					BackgroundTransparency = 1,
					AnchorPoint = Vector2.new(0, 0.5),
					Position = UDim2.fromScale(0.795, 0.5),
					Size = UDim2.fromScale(0.065, 0.62),
					Parent = row,
				}, { ratio(1) })
				pressFx(gear)
				gear.Activated:Connect(function()
					openSettings(def)
				end)
			end

			row.Activated:Connect(function()
				if string.find(def.usage, "<", 1, true) then
					box.Text = def.name .. " "
					box:CaptureFocus()
				else
					execute(def.name)
				end
			end)
		end

		applyFilter = function(text)
			local q = string.lower(string.match(text or "", "^%s*(%S*)") or "")
			local base = string.sub(q, 1, 2) == "un" and string.sub(q, 3) or nil
			local shown = 0
			for _, def in ipairs(commands) do
				local visible = q == ""
				if not visible then
					local names = { def.name }
					for _, alias in ipairs(def.aliases) do
						names[#names + 1] = alias
					end
					for _, n in ipairs(names) do
						if string.find(n, q, 1, true) or (base and base ~= "" and string.find(n, base, 1, true)) then
							visible = true
							break
						end
					end
				end
				def.row.Visible = visible and not def.hidden
				if visible then
					shown += 1
				end
			end
			return shown
		end

		local function updateSizes()
			local h = list.AbsoluteSize.Y
			if h <= 0 then
				return
			end
			rowH = math.max(30, math.floor(h / 5.2))
			for _, def in ipairs(commands) do
				def.row.Size = UDim2.new(1, 0, 0, rowH)
			end
		end
		list:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateSizes)

		-- ============================== input wiring ==============================
		local function submit()
			local text = box.Text
			box.Text = ""
			if string.find(text, "%S") then
				execute(text)
			end
		end
		box.FocusLost:Connect(function(enterPressed)
			if enterPressed then
				submit()
			end
		end)
		runBtn.Activated:Connect(submit)
		box:GetPropertyChangedSignal("Text"):Connect(function()
			applyFilter(box.Text)
		end)

		keepConn(LocalPlayer.Chatted:Connect(function(msg)
			if string.sub(msg, 1, 1) == ";" then
				execute(string.sub(msg, 2))
			end
		end))

		keepConn(LocalPlayer.CharacterAdded:Connect(function(char)
			task.spawn(function()
				char:WaitForChild("Humanoid", 10)
				char:WaitForChild("HumanoidRootPart", 10)
				task.wait(0.25)
				for _, def in ipairs(commands) do
					if def.active and def.perChar then
						pcall(def.off)
						local ok, err = pcall(def.on, def.args or {})
						if not ok then
							def.active = false
							refreshRow(def)
							report(def.name .. ": " .. tostring(err))
						end
					end
				end
			end)
		end))

		task.spawn(function()
			while alive do
				task.wait(0.5)
			end
			for _, def in ipairs(commands) do
				if def.kind == "toggle" and def.active then
					def.active = false
					pcall(def.off)
				end
			end
		end)

		report(#commands .. " commands ready - chat ;cmd works too")
		task.delay(0.6, function()
			if alive and Sys.notify then
				Sys.notify(nil, "SynapseCMD loaded " .. #commands .. (#commands == 1 and " command." or " commands."), "info")
			end
		end)
		updateSizes()


		local indicator = sidebar:FindFirstChild("Indicator")
		local rest = {}
		local pageTweens = {}
		local currentTab, currentIndex = nil, nil

		local function pagePieces(name)
			if name == "Admin" then
				return { inputBar, list }
			elseif name == "Settings" then
				return (homeRefs.settings and homeRefs.settings.pieces) or {}
			end
			return {}
		end

		for _, pageName in ipairs({ "Admin", "Settings" }) do
			local pieces = pagePieces(pageName)
			for i = 1, 5 do
				local p = pieces[i]
				if p then
					rest[p] = { pos = p.Position, bg = p.BackgroundTransparency }
				end
			end
		end

		local function showPage(name, animate, direction)
			local pieces = pagePieces(name)
			for i = 1, 5 do
				local p = pieces[i]
				local r = p and rest[p]
				if r then
					if pageTweens[p] then
						pageTweens[p]:Cancel()
						pageTweens[p] = nil
					end
					if animate then
						p.Position = UDim2.new(r.pos.X.Scale, r.pos.X.Offset, r.pos.Y.Scale + PAGE_SLIDE * direction, r.pos.Y.Offset)
						local goal = { Position = r.pos }
						if name == "Admin" and r.bg < 1 then
							p.BackgroundTransparency = 1
							goal.BackgroundTransparency = r.bg
						end
						pageTweens[p] = FX.play(p, 0.55, goal, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, (i - 1) * 0.07)
					else
						p.Position = r.pos
						p.BackgroundTransparency = r.bg
					end
				end
			end
		end

		local Cascade = {}
		do
			local cascadeTS = game:GetService("TweenService")
			local keepRest = setmetatable({}, { __mode = "k" })
			local owner = setmetatable({}, { __mode = "k" })
			local SKIP_NAMES = {
				BarFilter = true,
				GridFilter = true,
				CloudBestScriptsBar = true,
				AIPlayerBackgroundOverlay = true,
				Indicator = true,
			}
			local SKIP_PREFIX = { "Cat_" }
			local FAST_OUT = TweenInfo.new(0.15, Enum.EasingStyle.Linear, Enum.EasingDirection.Out)
			local SPRING = TweenInfo.new(0.6, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
			local DELAY_BETWEEN = 0.0075
			local MAX_STAGGER = 120

			local function skipped(obj)
				if SKIP_NAMES[obj.Name] or obj:GetAttribute("NoCascade") then
					return true
				end
				for _, prefix in ipairs(SKIP_PREFIX) do
					if string.sub(obj.Name, 1, #prefix) == prefix then
						return true
					end
				end
				return false
			end

			Cascade.popOwner = setmetatable({}, { __mode = "k" })
			function Cascade.pop(pieces, startScale, stagger)
				stagger = stagger or 0.03
				local popOwner = Cascade.popOwner
				local made = {}
				for _, obj in ipairs(pieces) do
					if obj and obj.Parent and obj:IsA("GuiObject") and obj.Visible then
						local scale = obj:FindFirstChild("TopPopScale")
						if not scale and not obj:FindFirstChildOfClass("UIScale") then
							scale = Instance.new("UIScale")
							scale.Name = "TopPopScale"
							scale.Parent = obj
						end
						if scale then
							made[#made + 1] = scale
						end
					end
				end
				local token = {}
				for i, scale in ipairs(made) do
					popOwner[scale] = token
					cascadeTS:Create(scale, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = startScale }):Play()
					task.delay(0.12 + (i - 1) * stagger, function()
						if popOwner[scale] == token and scale.Parent then
							cascadeTS:Create(scale, TweenInfo.new(0.55, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
						end
					end)
				end
				task.delay(0.12 + #made * stagger + 0.75, function()
					for _, scale in ipairs(made) do
						if popOwner[scale] == token then
							popOwner[scale] = nil
							if scale.Parent then
								scale.Scale = 1
								scale:Destroy()
							end
						end
					end
				end)
			end

			function Cascade.run(root, opts)
				if not (root and root.Parent) then
					return
				end
				opts = opts or {}
				local skipTransparency = opts.skipTransparency == true
				local animateSelf = opts.animateSelf == true
				local offset = opts.offset
				if not offset then
					if animateSelf then
						local camera = Workspace.CurrentCamera
						local viewH = camera and camera.ViewportSize.Y or 720
						offset = UDim2.fromOffset(0, math.floor(0.015 * viewH + 0.5))
					else
						offset = UDim2.new(0, 0, 0.15, 0)
					end
				end

				local list = {}
				local function collect(parent)
					for _, child in ipairs(parent:GetChildren()) do
						if child:IsA("GuiObject") and child.Visible and not skipped(child) then
							if not LoopDriven[child] then
								list[#list + 1] = child
							end
							collect(child)
						end
					end
				end
				collect(root)
				if animateSelf then
					table.insert(list, 1, root)
				end
				if #list == 0 then
					return
				end

				local runId = {}
				for _, obj in ipairs(list) do
					if not keepRest[obj] then
						local r = { pos = obj.Position, bg = obj.BackgroundTransparency }
						if obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox") then
							r.text = obj.TextTransparency
						end
						if obj:IsA("ImageLabel") or obj:IsA("ImageButton") then
							r.image = obj.ImageTransparency
						end
						keepRest[obj] = r
					end
					owner[obj] = runId
				end

				for _, obj in ipairs(list) do
					local r = keepRest[obj]
					if not skipTransparency then
						obj.BackgroundTransparency = 1
						if r.text then
							obj.TextTransparency = 1
						end
						if r.image then
							obj.ImageTransparency = 1
						end
					end
					cascadeTS:Create(obj, FAST_OUT, { Position = r.pos + offset }):Play()
				end

				task.delay(0.15, function()
					for i, obj in ipairs(list) do
						task.delay(math.min(i - 1, MAX_STAGGER) * DELAY_BETWEEN, function()
							local r = keepRest[obj]
							if owner[obj] ~= runId or not obj.Parent or not r then
								return
							end
							local goal = { Position = r.pos }
							if not skipTransparency then
								goal.BackgroundTransparency = r.bg
								if r.text then
									goal.TextTransparency = r.text
								end
								if r.image then
									goal.ImageTransparency = r.image
								end
							end
							cascadeTS:Create(obj, SPRING, goal):Play()
						end)
					end
					task.delay(math.min(#list, MAX_STAGGER + 1) * DELAY_BETWEEN + 0.7, function()
						for _, obj in ipairs(list) do
							if owner[obj] == runId then
								owner[obj] = nil
								keepRest[obj] = nil
							end
						end
					end)
				end)
			end
		end

		FX.animateSelf = function(root)
			Cascade.run(root, { animateSelf = true, skipTransparency = true })
		end

		local function pageFrame(name)
			if name == "Admin" then
				return page
			elseif name == "Settings" then
				return homeRefs.settings and homeRefs.settings.page
			end
			return nil
		end

		local function selectTab(name)
			local index = nil
			for i, tab in ipairs(TABS) do
				if tab.Name == name then
					index = i
				end
			end
			if not index or name == currentTab then
				return
			end
			local animate = currentTab ~= nil and main.Visible and windowState == "open"
			local direction = (currentIndex and index < currentIndex) and -1 or 1
			currentTab, currentIndex = name, index

			page.Visible = name == "Admin"
			if homeRefs.settings and homeRefs.settings.page then
				homeRefs.settings.page.Visible = name == "Settings"
			end
			showPage(name, false, direction)
			if name == "Admin" then
				pcall(updateSizes)
			end
			if name == "Settings" and homeRefs.settings and homeRefs.settings.onShow then
				pcall(homeRefs.settings.onShow)
			end

			if animate then
				Cascade.run(pageFrame(name))
			end

			if indicator then
				local goal = UDim2.fromScale(0.05, TAB_START_Y - 0.03 + (index - 1) * TAB_STEP)
				if animate then
					FX.play(indicator, Theme.SIDE_FX.IndicatorTime, { Position = goal }, Enum.EasingStyle.Quad)
				else
					indicator.Position = goal
				end
			end
		end

		local previousOnTab = Hooks.OnTab
		Hooks.OnTab = function(tabName)
			selectTab(tabName)
			if main.Visible and windowState == "open" then
				Cascade.run(sidebar:FindFirstChild("SideBtn_" .. tostring(tabName)), { skipTransparency = true })
			end
			if previousOnTab then
				previousOnTab(tabName)
			end
		end

		Theme.TOP_ANIMATION = {
			Enabled = true,
			Button = true,
			Page = true,
			ButtonStart = 0.9,
			StartIn = 0.9,
			StartOut = 1.05,
			Stagger = 0.03,
			Sidebar = true,
			SidebarStart = 0.85,
			Exclude = {
				"MagicNicknameContainer", "BarFilter", "GridFilter", "ScriptsBar", "CloudBestScriptsBar", "BestScriptsBar",
				"AIPlayerBackgroundOverlay", "Slider_Gravity_Bar", "Slider_Jump_Bar", "Slider_Speed_Bar",
			},
		}
		Hooks.AnimateWindowSize = function(button, wasFull, nowFull)
			local cfg = Theme.TOP_ANIMATION
			if not cfg.Enabled or not (main.Visible and windowState == "open") then
				return
			end
			if cfg.Button and button and button.Parent then
				Cascade.pop({ button }, cfg.ButtonStart)
			end
			if cfg.Page and Theme.Perf.scale < 3 then
				local current = currentTab and pageFrame(currentTab)
				if current then
					local skip = {}
					for _, n in ipairs(cfg.Exclude) do
						skip[n] = true
					end
					local panels = {}
					for _, child in ipairs(current:GetChildren()) do
						if child:IsA("GuiObject") and child.Visible and not skip[child.Name] and not child:GetAttribute("NoCascade") then
							panels[#panels + 1] = child
						end
					end
					Cascade.pop(panels, (wasFull and not nowFull) and cfg.StartIn or cfg.StartOut, cfg.Stagger)
				end
				if cfg.Sidebar then
					local bits = {}
					for _, tab in ipairs(TABS) do
						bits[#bits + 1] = sidebar:FindFirstChild("SideBtn_" .. tab.Name)
					end
					bits[#bits + 1] = main:FindFirstChild("MainLogo")
					bits[#bits + 1] = main:FindFirstChild("CloseButton")
					Cascade.pop(bits, cfg.SidebarStart, cfg.Stagger)
				end
			end
		end

		do
			local ok, err = pcall(function()
				local SLIME = {
					returnTweenInfo = TweenInfo.new(0.6, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
					referenceSize = Vector2.new(1920, 1080),
					movementFactor = 0.15,
					cascadeDelay = 0.0075,
				}

				local base = {}
				local displaced = {}
				local returning = {}
				local targets = {}
				local dragging = false
				local owner = nil
				local startPos = main.Position
				local pressConn = nil
				local releaseSlime

				local function collect()
					local list, seen = {}, {}
					local function add(gui)
						if gui and not seen[gui] and gui:IsA("GuiObject") and gui.Visible then
							seen[gui] = true
							list[#list + 1] = gui
						end
					end
					for _, tab in ipairs(TABS) do
						add(sidebar:FindFirstChild("SideBtn_" .. tab.Name))
					end
					add(main:FindFirstChild("MaximizeButton"))
					add(main:FindFirstChild("CloseButton"))
					add(main:FindFirstChild("MainLogo"))
					add(main:FindFirstChild("ExtensionBackButton"))
					add(main:FindFirstChild("ExtensionDetachButton"))
					local frames = { page, homeRefs.settings and homeRefs.settings.page }
					for i = 1, 2 do
						local frame = frames[i]
						if frame and frame.Visible then
							for _, child in ipairs(frame:GetChildren()) do
								add(child)
							end
						end
					end
					return list
				end

				local slimeStamp = 0
				local function beginSlime(input)
					if dragging and owner ~= input and (os.clock() - slimeStamp > 2
						or owner.UserInputState == Enum.UserInputState.End
						or owner.UserInputState == Enum.UserInputState.Cancel) then
						releaseSlime()
					end
					if dragging or isFull or not isTap(input) then
						return
					end
					dragging = true
					owner = input
					slimeStamp = os.clock()
					if pressConn then
						pressConn:Disconnect()
					end
					pressConn = input.Changed:Connect(function()
						if input.UserInputState == Enum.UserInputState.End or input.UserInputState == Enum.UserInputState.Cancel then
							releaseSlime()
						end
					end)
					for _, tw in ipairs(returning) do
						pcall(function()
							tw:Cancel()
						end)
					end
					table.clear(returning)
					targets = collect()
					for _, gui in ipairs(targets) do
						local r = rest[gui]
						if r then
							if pageTweens[gui] then
								pageTweens[gui]:Cancel()
								pageTweens[gui] = nil
								gui.BackgroundTransparency = r.bg
							end
							base[gui] = r.pos
						elseif not displaced[gui] then
							base[gui] = gui.Position
						end
					end
					startPos = main.Position
				end

				releaseSlime = function()
					if not dragging then
						return
					end
					dragging = false
					owner = nil
					if pressConn then
						pressConn:Disconnect()
						pressConn = nil
					end
					local list = targets
					task.spawn(function()
						RunService.Heartbeat:Wait()
						for i, gui in ipairs(list) do
							task.delay((i - 1) * SLIME.cascadeDelay, function()
								local goal = base[gui]
								if dragging or not alive or not goal or not gui.Parent or not displaced[gui] then
									return
								end
								local tw = TweenService:Create(gui, SLIME.returnTweenInfo, { Position = goal })
								returning[#returning + 1] = tw
								tw.Completed:Once(function(state)
									if state == Enum.PlaybackState.Completed then
										displaced[gui] = nil
									end
								end)
								tw:Play()
							end)
						end
					end)
				end

				local function onPress(input)
					beginSlime(input)
				end
				main.InputBegan:Connect(onPress)
				local strip = main:FindFirstChild("DragHandle")
				if strip then
					strip.InputBegan:Connect(onPress)
				end

				keepConn(UserInputService.InputEnded:Connect(function(input)
					if dragging and (input == owner or input.UserInputType == Enum.UserInputType.MouseButton1) then
						releaseSlime()
					end
				end))

				keepConn(RunService.RenderStepped:Connect(function()
					if shared.SynapseLowGfx or not dragging or not alive then
						return
					end
					local camera = workspace.CurrentCamera
					local parent = main.Parent
					local screen = parent and parent.AbsoluteSize or Vector2.new(0, 0)
					local vp = camera and camera.ViewportSize or screen
					if vp.X <= 0 or vp.Y <= 0 then
						return
					end
					local scaleX, scaleY = SLIME.referenceSize.X / vp.X, SLIME.referenceSize.Y / vp.Y
					local now = main.Position
					local moveX = (now.X.Scale - startPos.X.Scale) * screen.X + (now.X.Offset - startPos.X.Offset)
					local moveY = (now.Y.Scale - startPos.Y.Scale) * screen.Y + (now.Y.Offset - startPos.Y.Offset)
					local invX = -moveX * SLIME.movementFactor * scaleX
					local invY = -moveY * SLIME.movementFactor * scaleY
					for _, gui in ipairs(targets) do
						local orig = base[gui]
						if orig and gui.Parent then
							gui.Position = UDim2.new(orig.X.Scale, orig.X.Offset + invX, orig.Y.Scale, orig.Y.Offset + invY)
							displaced[gui] = true
						end
					end
				end))
			end)
			if not ok then
				logWarn(
					"The drag effect failed: " .. tostring(err),
					"something it needs was renamed or removed",
					"the window still drags, only the inside-lag effect is off"
				)
			end
		end

		local indicatorBreath = indicator and new("UIScale", { Name = "Breath", Parent = indicator }) or nil

		local breathTimer = 0
		keepConn(Theme.beat(function(dt)
			if shared.SynapseLowGfx or not alive or not main.Visible or not indicatorBreath then
				return
			end
			if main:GetAttribute("SynapseInstantOpen") then
				return
			end
			if not Theme.SIDE_FX.Breath then
				indicatorBreath.Scale = 1
				indicator.ImageTransparency = 0
				return
			end
			breathTimer = breathTimer + dt
			if breathTimer < (1 / 30) * Theme.Perf.scale then
				return
			end
			breathTimer = 0
			local pulse = 0.5 + 0.5 * math.sin(os.clock() * 2.2)
			indicatorBreath.Scale = 0.97 + 0.06 * pulse
			indicator.ImageTransparency = 0.1 * (1 - pulse)
		end))

		selectTab(START_TAB)
		task.defer(updateSizes)
	end
	task.wait()
	buildAdminPage()
end

do
	local BACK = Enum.EasingStyle.Back
	local OUT = Enum.EasingDirection.Out

	local function playOpen()
		local pieces = {
			{ inst = homeRefs.admin and homeRefs.admin.input, dx = 0, dy = 0.06 },
			{ inst = homeRefs.admin and homeRefs.admin.list, dx = 0, dy = 0.1 },
		}
		for _, p in ipairs(pieces) do
			if p.inst then
				p.final = p.inst.Position
				p.inst.Position = UDim2.new(p.final.X.Scale + p.dx, p.final.X.Offset, p.final.Y.Scale + p.dy, p.final.Y.Offset)
			end
		end
		local sidebarFinal = sidebar.Position
		sidebar.Position = UDim2.new(sidebarFinal.X.Scale - 0.075, sidebarFinal.X.Offset, sidebarFinal.Y.Scale, sidebarFinal.Y.Offset)

		task.wait()
		if not alive then
			return
		end

		main.BackgroundTransparency = 1
		bgImage.ImageTransparency = 1
		main.Visible = true
		tween(main, 0.3, { BackgroundTransparency = Theme.MainBgTransparency })
		tween(bgImage, 0.3, { ImageTransparency = Theme.MainBgImageTransparency })
		TweenService:Create(popScale, TweenInfo.new(0.55, BACK, OUT), { Scale = 1 }):Play()
		TweenService:Create(sidebar, TweenInfo.new(0.5, BACK, OUT, 0, false, 0.1), { Position = sidebarFinal }):Play()
		for i, p in ipairs(pieces) do
			if p.inst then
				TweenService:Create(p.inst, TweenInfo.new(0.55, BACK, OUT, 0, false, 0.12 + (i - 1) * 0.08), { Position = p.final }):Play()
			end
		end
	end

	-- Lite mode: removes the blended, layered look (see-through panels, the full-window picture, outlines and
	-- gradients), which is where a weak GPU or a heavy game pays for the UI.
	Sys.lite = function()
		if Sys.liteOn then
			return
		end
		Sys.liteOn = true
		Theme.MainBgTransparency = 0
		main.BackgroundTransparency = 0
		bgImage.Visible = false
		sidebarShade.Visible = false
		for _, d in ipairs(gui:GetDescendants()) do
			if d:IsA("UIStroke") or d:IsA("UIGradient") then
				d.Enabled = false
			end
		end
	end

	-- FPS guard: compares the frame rate before the script ran with the frame rate once the UI has settled,
	-- and switches to Lite mode by itself if the UI is what cost the frames.
	task.spawn(function()
		task.wait(3)
		if not alive then
			return
		end
		local base = shared.SynapseBaseFps
		local now = Sys.measureFps(1.5)
		if base and base > 20 and now < base * 0.65 then
			Sys.lite()
			task.wait(0.5)
			local after = Sys.measureFps(1.5)
			Sys.notify(nil, string.format("The UI was costing frames (%d to %d FPS). Lite mode on, now %d FPS.", math.floor(base), math.floor(now), math.floor(after)), "warn")
		end
	end)
	Theme.startTextScale()

	task.spawn(function()
		local ok, err = pcall(playOpen)
		if not ok then
			logWarn(
				"The pop-up animation failed: " .. tostring(err),
				"a panel it animates was renamed or removed",
				"the window is shown without the animation"
			)
			main.Visible = true
			main.BackgroundTransparency = Theme.MainBgTransparency
			bgImage.ImageTransparency = Theme.MainBgImageTransparency
			popScale.Scale = 1
		end
	end)
end


print("[SynapseCMD] boot: UI built")
task.spawn(function()
	-- this only reports broken image ids, but it queues all of them for download at once; opt in with shared.SynapseCheckImages = true
	if not shared.SynapseCheckImages then
		return
	end
	local names, ids = {}, {}
	for key, id in pairs(A) do
		names[id] = key
		table.insert(ids, id)
	end
	local ok, err = pcall(function()
		ContentProvider:PreloadAsync(ids, function(contentId, status)
			if status ~= Enum.AssetFetchStatus.Success then
				logWarn(
					string.format("Image '%s' (%s) did not load: %s", tostring(names[contentId] or "?"), tostring(contentId), tostring(status)),
					"the asset id is wrong, deleted, or not usable in this experience (private or not approved)",
					"check that id in the A table at the top of the script - that image stays blank until it is fixed"
				)
			end
		end)
	end)
	if not ok then
		logWarn(
			"The image check could not run: " .. tostring(err),
			"ContentProvider:PreloadAsync is unavailable in this context",
			"safe to ignore - it only reports broken image ids"
		)
	end
end)
