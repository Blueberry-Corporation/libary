-- Arceus X V5 + Arceus Admin (Executor tab). Enter the key  admin  and click Start.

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
			warn("[ArcyHome] Could not load your avatar picture the usual way, using the direct thumbnail link instead")
		end
		target.Image = found or string.format("rbxthumb://type=%s&id=%d&w=420&h=420", directType, userId)
	end)
end

do
local DEFAULTS = {
	Title = "Arceus X",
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
	GlowFps = 30,
	GlowW = 192,
	GlowH = 108,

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
	{ 255, 0, 0 },
	{ 255, 56, 105 },
	{ 244, 115, 236 },
	{ 21, 166, 254 },
	{ 255, 56, 105 },
	{ 255, 0, 0 },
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
	gradient.Color = ColorSequence.new(Color3.fromRGB(255, 0, 0))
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
	gui.Name = "ArcyHomeUiLoading"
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

		if now - lastGlow >= glowStep - 0.004 then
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
		if art and art.Parent then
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
	Title = "Arceus X v5",
	Welcome = "Welcome to",
	Text = "Explore new possibilities,\ntake control, and unlock the\npower to dominate.",
	Placeholder = "Key",
	Allowed = { "Test@gmail.com", "Arcy@gmail.com", "ArcyInfo@gmail.com" },
	Private = {
		["Test@gmail.com"] = { Days = 30 },
		["Arcy@gmail.com"] = { Days = 7, Trial = true },
		["admin"] = { Days = 3650 },
	},
	Days = { ["ArcyInfo@gmail.com"] = 0 },
	DefaultDays = 30,
	AutoSave = true,
	ExpiredText = "Your license expired on %s.",
	TrialText = "Free trial: %s left.",
	ChangedText = "This license was changed, so it is no longer valid.",
	DeniedText = "That key is not valid.",
	PromptTitle = "Instant code with Arcy",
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
		Width = 128,
		Height = 72,
	},
	MaxAspect = 2.1,
	StartText = "START",
	SubscribeText = "SUBSCRIBE",
	SubscribeUrl = "https://spdmteam.com/resellers",
	RememberHours = 0,
	File = "ArcyScripts/_license.json",
	Validate = nil,
	OnAccepted = nil,
}

do
	local LICENSE_ASSETS = {
		Button = "rbxassetid://87886886705009",
		Art = "rbxassetid://81343346318525",
		PromptGlow = "rbxassetid://93050869167661",
	}
	local EMAIL_PATTERN = "^[%w_%+%.%-]+@[%w%-%.]+%.%a%a+$"
	local MONTSERRAT = "rbxasset://fonts/families/Montserrat.json"
	local INCONSOLATA = "rbxasset://fonts/families/Inconsolata.json"
	local EMAIL_TEXT = Color3.fromRGB(24, 24, 24)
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

	local DAY = 86400

	local LOCK_KEY = "arcy.lic.v1|Qm7#xT2p|9vLrK4"
	local LEDGERS = { "ArcyScripts/.lic", ".arcy_lic" }

	local PRIVATE = {}
	do
		local list = LoadingScreen.LICENSE.Private
		if type(list) == "table" then
			for email, entry in pairs(list) do
				local isTable = type(entry) == "table"
				local days = tonumber(isTable and entry.Days or entry)
				if type(email) == "string" and days and days > 0 then
					local item = { days = days, trial = isTable and entry.Trial == true }
					if table.freeze then
						pcall(table.freeze, item)
					end
					PRIVATE[string.lower(email)] = item
				end
			end
		end
		if table.freeze then
			pcall(table.freeze, PRIVATE)
		end
	end

	local function validFormat(s)
		return type(s) == "string" and (string.match(s, EMAIL_PATTERN) ~= nil or PRIVATE[string.lower(s)] ~= nil)
	end

	local function isListed(email)
		if PRIVATE[string.lower(email)] then
			return true
		end
		local list = LoadingScreen.LICENSE.Allowed
		if type(list) ~= "table" or #list == 0 then
			return true
		end
		local want = string.lower(email)
		for _, allowed in ipairs(list) do
			if string.lower(tostring(allowed)) == want then
				return true
			end
		end
		return false
	end

	local function licenseDays(email)
		local L = LoadingScreen.LICENSE
		local want = string.lower(tostring(email))
		if PRIVATE[want] then
			return PRIVATE[want].days
		end
		if type(L.Days) == "table" then
			for key, value in pairs(L.Days) do
				if string.lower(tostring(key)) == want and tonumber(value) then
					return tonumber(value)
				end
			end
		end
		return tonumber(L.DefaultDays) or 30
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

	local function readJson(path)
		local data
		pcall(function()
			if readfile and isfile and isfile(path) then
				data = game:GetService("HttpService"):JSONDecode(readfile(path))
			end
		end)
		return type(data) == "table" and data or nil
	end

	local function signRecord(email, issuedAt, lastSeen)
		local text = LOCK_KEY .. "|" .. string.lower(email) .. "|" .. string.format("%.0f", issuedAt) .. "|" .. string.format("%.0f", lastSeen) .. "|" .. LOCK_KEY
		local h1, h2 = 5381, 52711
		for i = 1, #text do
			local b = string.byte(text, i)
			h1 = (h1 * 33 + b + h2 % 251) % 2147483629
			h2 = (h2 * 131 + b * 7 + h1 % 241) % 2147483587
		end
		return string.format("%08x%08x", h1, h2)
	end

	local function privateState(email)
		local key = string.lower(email)
		local entry = PRIVATE[key]
		if not entry then
			return "none"
		end
		local now = os.time()
		local issued, seen, legacy, tampered
		local function consider(rec, mayBeLegacy)
			if type(rec) ~= "table" then
				return
			end
			local first, last = tonumber(rec.issuedAt), tonumber(rec.lastSeen)
			if type(rec.sig) == "string" then
				if first and last and rec.sig == signRecord(key, first, last) then
					if not issued or first < issued then
						issued = first
					end
					if not seen or last > seen then
						seen = last
					end
				else
					tampered = true
				end
			elseif mayBeLegacy and first and first > 0 then
				legacy = math.min(first, now)
			else
				tampered = true
			end
		end
		for _, path in ipairs(LEDGERS) do
			local ledger = readJson(path)
			consider(ledger and ledger[key], false)
		end
		local main = readLicenseFile()
		if type(main.email) == "string" and string.lower(main.email) == key then
			consider(main, true)
		end
		if not issued then
			if legacy then
				issued = legacy
			elseif tampered then
				return "tampered"
			else
				return "none"
			end
		end
		local nowEff = math.max(now, seen or now)
		local ends = issued + entry.days * DAY
		return nowEff < ends and "valid" or "expired", ends, issued, nowEff
	end

	local function writePrivate(email, issued, seen)
		local key = string.lower(email)
		local rec = { issuedAt = issued, lastSeen = seen, sig = signRecord(key, issued, seen) }
		if not writefile then
			return rec
		end
		pcall(function()
			if makefolder and isfolder and not isfolder("ArcyScripts") then
				makefolder("ArcyScripts")
			end
		end)
		for _, path in ipairs(LEDGERS) do
			pcall(function()
				local ledger = {}
				local old = readJson(path)
				if old then
					for k, v in pairs(old) do
						if type(k) == "string" and type(v) == "table" then
							ledger[k] = v
						end
					end
				end
				ledger[key] = rec
				writefile(path, game:GetService("HttpService"):JSONEncode(ledger))
			end)
		end
		return rec
	end

	local function privateGate(email)
		if not PRIVATE[string.lower(email)] then
			return true
		end
		local L = LoadingScreen.LICENSE
		local state, ends = privateState(email)
		if state == "expired" then
			local day = os.date("%Y-%m-%d", ends)
			local ok, text = pcall(string.format, type(L.ExpiredText) == "string" and L.ExpiredText or "Your license expired on %s.", day)
			return false, ok and text or ("Your license expired on " .. day .. ".")
		elseif state == "tampered" then
			return false, type(L.ChangedText) == "string" and L.ChangedText or "This license was changed, so it is no longer valid."
		end
		return true
	end

	local function privateWelcome(email)
		local entry = PRIVATE[string.lower(email)]
		if not (entry and entry.trial) then
			return "Welcome!"
		end
		local state, ends, _, nowEff = privateState(email)
		local left = entry.days
		if state == "valid" and ends and nowEff then
			left = math.max(1, math.ceil((ends - nowEff) / DAY))
		end
		local amount = left == 1 and "1 day" or (string.format("%.0f", left) .. " days")
		local L = LoadingScreen.LICENSE
		local ok, text = pcall(string.format, type(L.TrialText) == "string" and L.TrialText or "Free trial: %s left.", amount)
		return ok and text or ("Free trial: " .. amount .. " left.")
	end

	local function savedState()
		local saved = readLicenseFile()
		if type(saved.email) ~= "string" or not validFormat(saved.email) or type(saved.issuedAt) ~= "number" then
			return "none", nil, saved
		end
		if PRIVATE[string.lower(saved.email)] then
			local state, ends = privateState(saved.email)
			if state == "valid" then
				return "valid", ends, saved
			elseif state == "none" then
				return "none", nil, saved
			end
			return "expired", ends, saved
		end
		local days = licenseDays(saved.email)
		if days <= 0 then
			return "valid", nil, saved
		end
		local ends = saved.issuedAt + days * DAY
		return os.time() < ends and "valid" or "expired", ends, saved
	end

	local function checkLicense(email)
		local L = LoadingScreen.LICENSE
		if not isListed(email) then
			return false, L.DeniedText or "That key is not valid."
		end
		if PRIVATE[string.lower(email)] then
			local allowed, why = privateGate(email)
			if not allowed then
				return false, why
			end
			return true, privateWelcome(email)
		end
		local state, ends, saved = savedState()
		if state == "expired" and string.lower(saved.email) == string.lower(email) then
			return false, string.format(L.ExpiredText or "Your license expired on %s.", os.date("%Y-%m-%d", ends))
		end
		return true, "Welcome!"
	end

	local PROMPT_TITLE_COLORS = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 0, 0)),
		ColorSequenceKeypoint.new(0.4, Color3.fromRGB(255, 56, 105)),
		ColorSequenceKeypoint.new(0.7, Color3.fromRGB(244, 115, 236)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(21, 166, 254)),
	})

	local function writeLicenseFile(email)
		local ends
		pcall(function()
			local now = os.time()
			local entry = PRIVATE[string.lower(email)]
			if entry then
				local state, _, firstStart, latest = privateState(email)
				if state ~= "none" and state ~= "valid" then
					return
				end
				local issued = state == "valid" and firstStart or now
				local seen = state == "valid" and math.max(latest or now, now) or now
				ends = issued + entry.days * DAY
				local rec = writePrivate(email, issued, seen)
				if writefile then
					writefile(
						LoadingScreen.LICENSE.File,
						game:GetService("HttpService"):JSONEncode({ email = email, issuedAt = issued, lastStart = now, days = entry.days, expiresAt = ends, lastSeen = seen, sig = rec.sig })
					)
				end
				return
			end
			local saved = readLicenseFile()
			local issued = now
			if type(saved.email) == "string" and string.lower(saved.email) == string.lower(email) and type(saved.issuedAt) == "number" then
				issued = saved.issuedAt
			end
			local days = licenseDays(email)
			if days > 0 then
				ends = issued + days * DAY
			end
			if not writefile then
				return
			end
			if makefolder and isfolder and not isfolder("ArcyScripts") then
				makefolder("ArcyScripts")
			end
			writefile(
				LoadingScreen.LICENSE.File,
				game:GetService("HttpService"):JSONEncode({ email = email, issuedAt = issued, lastStart = now, days = days, expiresAt = ends })
			)
		end)
		return ends
	end

	function LoadingScreen.LicenseStillValid()
		local L = LoadingScreen.LICENSE
		local state, _, saved = savedState()
		if state ~= "valid" then
			return false
		end
		if L.AutoSave ~= false then
			local listed = isListed(saved.email)
			if listed and PRIVATE[string.lower(saved.email)] then
				pcall(function()
					local privState, _, firstStart, latest = privateState(saved.email)
					if privState == "valid" and firstStart and latest then
						writePrivate(saved.email, firstStart, math.max(latest, os.time()))
					end
				end)
			end
			return listed
		end
		local hours = tonumber(L.RememberHours) or 0
		if hours <= 0 then
			return false
		end
		return (os.time() - (tonumber(saved.lastStart) or saved.issuedAt)) < hours * 3600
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
		box.TextColor3 = EMAIL_TEXT
		box.FontFace = montserrat(Enum.FontWeight.Medium)
		local savedEmail = readLicenseFile().email
		box.Text = type(savedEmail) == "string" and savedEmail or ""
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
			local email = string.gsub(box.Text, "^%s*(.-)%s*$", "%1")
			if email == "" then
				say("Enter your key first.", true)
				shake()
				return
			end
			if not validFormat(email) then
				say("That key is not valid.", true)
				shake()
				return
			end
			busy = true
			say("Checking...", false)
			task.spawn(function()
				local accepted, reply = checkLicense(email)
				if type(L.Validate) == "function" then
					local called, a, b = pcall(L.Validate, email)
					if called then
						accepted, reply = a == true, b
					else
						accepted, reply = false, "Could not check the license."
						warn("[ArcyHome] LICENSE.Validate raised an error: " .. tostring(a))
					end
				end
				local gateOk, gateWhy = privateGate(email)
				if not gateOk then
					accepted, reply = false, gateWhy
				end
				if not alive() then
					return
				end
				busy = false
				if accepted then
					local ends = writeLicenseFile(email)
					pcall(function()
						if type(L.OnAccepted) == "function" then
							L.OnAccepted(email)
						end
					end)
					local welcome = type(reply) == "string" and reply ~= "" and reply or "Welcome!"
					if ends then
						welcome = welcome .. " Valid until " .. os.date("%Y-%m-%d", ends) .. "."
					end
					say(welcome, false)
					self._glowBoost = 1
					self._licenseOk = true
				else
					say(type(reply) == "string" and reply ~= "" and reply or "License not accepted.", true)
					shake()
				end
			end)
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
				Text = L.PromptTitle or "Instant code with Arcy",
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
				PlaceholderText = L.PromptHint or "Email...",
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
							if validFormat(value) then
								say("Tap START to continue.", false)
							else
								say("That key is not valid.", true)
							end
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
	local needLicense = LoadingScreen.LICENSE.Enabled == true and not LoadingScreen.LicenseStillValid()
	if needLicense or not skipIntro then
		local screen = LoadingScreen.new({ License = needLicense, SkipLoading = skipIntro })
		screen:Start()
		repeat
			task.wait(0.05)
		until not screen:IsCoolingDown() or screen._destroyed
	end
end
end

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
	warn("[ArcyHome] " .. problem .. (cause and (" | Likely cause: " .. cause) or "") .. (fix and (" | Fix: " .. fix) or ""))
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

function Sys.applyMovement()
	local g = SLIDER_STATE.Gravity
	Workspace.Gravity = g.enabled and math.max(g.value, 0.001) or DEFAULT_GRAVITY
	local hum = getHumanoid()
	if not hum then
		return
	end
	local j = SLIDER_STATE.Jump
	hum.UseJumpPower = false
	hum.JumpHeight = j.enabled and j.value or 7.2
	local sp = SLIDER_STATE.Speed
	hum.WalkSpeed = sp.enabled and sp.value or 16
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

function Sys.fail(name, msg, short, quiet, kind)
	sysWarn(msg)
	if Sys.notify and not quiet then
		pcall(Sys.notify, "Execute", short or msg)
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

local ArcyAI
do
local HttpService = game:GetService("HttpService")
local PlayersService = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
ArcyAI = {
	Config = {
		Timeout = 60,
		MaxTokens = 4000,
		HistoryMessages = 24,
		EditorContextChars = 14000,
		ShareServerPlayers = true,
		MaxPlayersListed = 30,
		UsageLimit = { Enabled = true, MaxRequests = 30, WindowSeconds = 3600, MinGapSeconds = 1.5 },
		pollinations = {
			Name = "pollinations.ai",
			Key = "",
			Urls = {
				"https://text.pollinations.ai/openai",
				"https://gen.pollinations.ai/v1/chat/completions",
			},
			KeyedUrls = {
				"https://gen.pollinations.ai/v1/chat/completions",
				"https://text.pollinations.ai/openai",
			},
			Model = "openai",
		},
	},
	History = { Intelligence = {}, Editor = {} },
	Provider = "pollinations",
	LastProvider = nil,
}

local AI_CODE_FORMAT = "CODE FORMAT (strict): whenever you give Luau code, put ALL of it in ONE block that starts with a line containing only --[[ and ends with a line containing only ]] , like this:\n--[[\nprint(\"hello\")\n]]\nNEVER use markdown code fences, backticks, or tags such as ```lua or ***lua, and never write the word lua as a label above the code. Do not use markdown at all (no **bold**, no # headings, no tables): plain text only, because your answer is shown inside a game UI."

local AI_ROBLOX_RULES = "You know Roblox Luau very well. Think through the request first, then write the code. Rules: use game:GetService(...), task.wait / task.spawn / task.delay (never the deprecated wait / spawn / delay), local variables, and pcall around anything that can fail. Write scripts that work as a LocalScript run by an executor: the Character and Humanoid change on respawn, so re-fetch them or hook CharacterAdded, and use Players.LocalPlayer for the user (never hard-code the user's own name). Executor-only functions (writefile, setclipboard, getgenv, request, ...) may be missing, so check type(fn) == 'function' before using them. Never invent Roblox API members: if you are not sure a property or method exists, use FindFirstChild / FindFirstChildOfClass / WaitForChild with a timeout and nil checks. Give every loop or connection a way to stop (a flag or :Disconnect()) so the script can be turned off. Always give the complete, runnable script - never partial snippets or placeholders like '-- your code here'. When the user names another player, find them at runtime with a case-insensitive prefix match on Name or DisplayName instead of hard-coding. If a request is ambiguous, pick the most sensible reading and state your assumption in one short sentence. If something cannot be done from the client, say so honestly and offer the closest alternative. Before answering, re-read your code once for nil errors, typos, wrong service names and missing 'end's."

local AI_SYSTEM = {
	Intelligence = "You are Arcy, a smart, concise and friendly AI assistant inside a Roblox Luau script executor. Think carefully, then answer directly and correctly. Keep explanations short (2-5 sentences) unless the user asks for more detail, and answer in the user's language. For coding requests give the complete working script. Never claim that you executed code or that you can see the game - the user decides whether to run it. " .. AI_ROBLOX_RULES .. " " .. AI_CODE_FORMAT,
	Editor = "You are Arcy, an expert Roblox Luau coding assistant inside the user's script editor. The user's current Editor code is given between --[[ and ]] before their request. When they ask for a change, a fix or a new feature, return the COMPLETE updated script (not only the changed lines) in the code block and put only a short explanation (1-3 sentences) outside it. Fix real bugs (nil indexing, wrong services, missing waits, leaked connections) instead of rewriting code that already works. For ordinary questions just answer normally. Never claim that you executed code. " .. AI_ROBLOX_RULES .. " " .. AI_CODE_FORMAT,
}

local function aiTrim(value)
	return string.match(tostring(value or ""), "^%s*(.-)%s*$") or ""
end

local function aiDecode(body)
	local ok, data = pcall(function()
		return HttpService:JSONDecode(body)
	end)
	if ok then
		return data
	end
	return nil
end

local function aiErrorText(body)
	if type(body) ~= "string" or body == "" then
		return ""
	end
	local data = aiDecode(body)
	if type(data) == "table" then
		if type(data.error) == "table" and data.error.message then
			return tostring(data.error.message)
		elseif type(data.error) == "string" then
			return data.error
		elseif data.message then
			return tostring(data.message)
		end
	end
	local clean = aiTrim((string.gsub(body, "%s+", " ")))
	return string.sub(clean, 1, 180)
end

local function aiPost(url, headers, payload, timeout)
	local json = HttpService:JSONEncode(payload)
	local requestFn
	pcall(function()
		requestFn = request
			or http_request
			or (syn and syn.request)
			or (fluxus and fluxus.request)
			or (http and http.request)
	end)

	local finished = false
	local response, requestError
	task.spawn(function()
		local ok, result
		if type(requestFn) == "function" then
			ok, result = pcall(requestFn, {
				Url = url,
				Method = "POST",
				Headers = headers,
				Body = json,
			})
		end
		if not ok then
			ok, result = pcall(function()
				return HttpService:RequestAsync({
					Url = url,
					Method = "POST",
					Headers = headers,
					Body = json,
				})
			end)
		end
		if finished then
			return
		end
		finished = true
		if not ok then
			requestError = tostring(result)
			return
		end
		if type(result) ~= "table" then
			requestError = "the HTTP transport returned an invalid response"
			return
		end
		response = result
	end)

	local started = os.clock()
	while not finished and os.clock() - started < (timeout or ArcyAI.Config.Timeout) do
		task.wait(0.1)
	end
	if not finished then
		finished = true
		return nil, "request timed out"
	end
	if not response then
		return nil, requestError or "request failed"
	end
	return response
end

local function aiContent(data)
	if type(data) ~= "table" then
		return nil
	end
	local content
	if type(data.choices) == "table" and type(data.choices[1]) == "table" then
		local choice = data.choices[1]
		if type(choice.message) == "table" then
			content = choice.message.content
		end
		content = content or choice.text
	end
	content = content or (type(data.message) == "table" and data.message.content) or data.output_text
	if type(content) == "table" then
		local parts = {}
		for _, part in ipairs(content) do
			if type(part) == "string" then
				parts[#parts + 1] = part
			elseif type(part) == "table" and type(part.text) == "string" then
				parts[#parts + 1] = part.text
			end
		end
		content = table.concat(parts, "\n")
	end
	if type(content) ~= "string" then
		return nil
	end
	content = string.gsub(content, "<think>.-</think>", "")
	content = aiTrim(content)
	if content == "" then
		return nil
	end
	return content
end

local function aiClean(text)
	text = string.gsub(tostring(text or ""), "\r\n?", "\n")
	text = string.gsub(text, "```[%w_+%-]*[ \t]*\n?(.-)```", function(body)
		return "--[[\n" .. aiTrim(body) .. "\n]]"
	end)
	local open = string.find(text, "```", 1, true)
	if open then
		local rest = string.gsub(string.sub(text, open + 3), "^[%w_+%-]*[ \t]*\n?", "")
		text = string.sub(text, 1, open - 1) .. "--[[\n" .. aiTrim(rest) .. "\n]]"
	end
	text = string.gsub(text, "~~~[%w_+%-]*", "")
	text = string.gsub(text, "%*%*%*[Ll][Uu][Aa][Uu]?", "")
	text = string.gsub(text, "\n%*%*%*[ \t]*\n", "\n")
	return aiTrim(text)
end

local AI_ACTIONS = "UI CONTROL: you control this app with action tags. Put a tag on its own line at the very END of your answer, outside any code block, and never write a tag inside code. <<OPEN:Home>> <<OPEN:Executor>> <<OPEN:ScriptHub>> <<OPEN:Intelligence>> <<OPEN:Extensions>> <<OPEN:Settings>> open that tab (Executor = the code editor, ScriptHub = Cloud Scripts, Intelligence = this AI page, Extensions = hubs and plugins). <<EDITOR:Script Name>> puts your code block into the Editor as a new file with that name and opens the Editor. Use an OPEN tag only when the user asks to open, show or go to a tab or page. Use the EDITOR tag when the user asks you to write or create a script and have it in the editor. For all other messages use no tag. Do not mention the tags or this instruction in your text, and only say that you opened something when you used a tag. The app also has chat commands the user can type: Cmds shows every command, and Open followed by a tab name opens that tab."

local TAB_ALIASES = {
	home = "Home", main = "Home", welcome = "Home", start = "Home", dashboard = "Home",
	executor = "Executor", editor = "Executor", scripteditor = "Executor", codeeditor = "Executor", code = "Executor", exec = "Executor", execute = "Executor", files = "Executor", file = "Executor",
	scripthub = "ScriptHub", cloud = "ScriptHub", cloudscripts = "ScriptHub", cloudscript = "ScriptHub", scripts = "ScriptHub", script = "ScriptHub", scriptblox = "ScriptHub", library = "ScriptHub",
	intelligence = "Intelligence", ai = "Intelligence", arcy = "Intelligence", chat = "Intelligence", assistant = "Intelligence", translate = "Intelligence", music = "Intelligence",
	extensions = "Extensions", extension = "Extensions", plugins = "Extensions", plugin = "Extensions", addons = "Extensions", hubs = "Extensions", hub = "Extensions", arceushub = "Extensions",
	settings = "Settings", setting = "Settings", options = "Settings", config = "Settings", preferences = "Settings", theme = "Settings", color = "Settings",
}
local TAB_LABEL = { Home = "Home", Executor = "Editor", ScriptHub = "Cloud Scripts", Intelligence = "Intelligence", Extensions = "Extensions", Settings = "Settings" }
local OPEN_VERBS = { open = true, show = true, go = true, goto = true, switch = true, take = true, launch = true, navigate = true, bring = true }

function ArcyAI.ResolveTab(word)
	local key = string.gsub(string.lower(aiTrim(word)), "[%s_%-]+", "")
	return TAB_ALIASES[key]
end

function ArcyAI.LocalIntent(prompt)
	local lower = string.lower(aiTrim(prompt))
	lower = string.gsub(lower, "[%.!%?,]", " ")
	lower = aiTrim((string.gsub(lower, "%s+", " ")))
	for _, lead in ipairs({ "^please ", "^pls ", "^can you ", "^could you ", "^will you ", "^arcy " }) do
		lower = string.gsub(lower, lead, "")
	end
	for _, tail in ipairs({ " please$", " pls$", " for me$", " now$" }) do
		lower = string.gsub(lower, tail, "")
	end
	local verb, rest = string.match(lower, "^(%a+) (.+)$")
	if not verb or not OPEN_VERBS[verb] then
		return nil
	end
	for _, lead in ipairs({ "^to ", "^me to ", "^me ", "^the ", "^my ", "^up " }) do
		rest = string.gsub(rest, lead, "")
	end
	for _, lead in ipairs({ "^the " }) do
		rest = string.gsub(rest, lead, "")
	end
	for _, tail in ipairs({ " tab$", " page$", " menu$", " section$", " screen$" }) do
		rest = string.gsub(rest, tail, "")
	end
	if #rest > 24 then
		return nil
	end
	return ArcyAI.ResolveTab(rest)
end

function ArcyAI.ExtractActions(answer)
	local actions = {}
	local text = string.gsub(tostring(answer or ""), "<<%s*(%a+)%s*:%s*([^<>\n]-)%s*>>", function(kind, arg)
		kind = string.upper(kind)
		if kind == "OPEN" then
			local tab = ArcyAI.ResolveTab(arg)
			if tab then
				actions[#actions + 1] = { type = "open", tab = tab }
			end
			return ""
		elseif kind == "EDITOR" then
			actions[#actions + 1] = { type = "editor", name = aiTrim(arg) }
			return ""
		end
	end)
	return aiTrim(text), actions
end

function ArcyAI.ActionText(actions)
	for _, act in ipairs(actions) do
		if act.type == "editor" then
			return "I wrote the script into the Editor as a new file. Press Play when you want to run it."
		end
	end
	for _, act in ipairs(actions) do
		if act.type == "open" then
			return "Opening " .. (TAB_LABEL[act.tab] or act.tab) .. "..."
		end
	end
	return "Done."
end

local placeNameCache
function ArcyAI.PlayerContext()
	local lp = PlayersService.LocalPlayer
	if not lp then
		return ""
	end
	if placeNameCache == nil and game.PlaceId ~= 0 then
		placeNameCache = false
		task.spawn(function()
			local ok, info = pcall(function()
				return MarketplaceService:GetProductInfo(game.PlaceId)
			end)
			if ok and type(info) == "table" and type(info.Name) == "string" then
				placeNameCache = info.Name
			end
		end)
	end
	local parts = {}
	parts[#parts + 1] = string.format(
		"USER INFO: the user's Roblox username is %s (display name: %s, UserId: %d). Call them by their display name when it feels natural, and if they ask who they are or what their name is, answer from this.",
		lp.Name, lp.DisplayName, lp.UserId
	)
	parts[#parts + 1] = string.format("They are playing '%s' (PlaceId %d).", tostring(placeNameCache or game.Name), game.PlaceId)
	if ArcyAI.Config.ShareServerPlayers then
		local all = PlayersService:GetPlayers()
		local names = {}
		for _, p in ipairs(all) do
			if p ~= lp then
				names[#names + 1] = (p.Name == p.DisplayName) and p.Name or (p.Name .. " (" .. p.DisplayName .. ")")
				if #names >= ArcyAI.Config.MaxPlayersListed then
					break
				end
			end
		end
		parts[#parts + 1] = string.format(
			"Players in this server right now (%d including the user), username (display name): %s. This is a snapshot taken when the question was asked; if the user gives a partial name, match it to this list.",
			#all, #names > 0 and table.concat(names, ", ") or "nobody else"
		)
	end
	return table.concat(parts, " ")
end

local function aiProviderRequest(provider, prompt, context, editorSource)
	local cfg = ArcyAI.Config[provider]
	if not cfg or type(cfg.Urls) ~= "table" or #cfg.Urls == 0 then
		return nil, "pollinations.ai is not set up", 0
	end

	local system = AI_SYSTEM[context] or AI_SYSTEM.Intelligence
	if type(ArcyAI.Language) == "string" and ArcyAI.Language ~= "" then
		system = system .. " Always write your replies in " .. ArcyAI.Language .. " (keep Luau code, identifiers and API names in English)."
	end
	do
		local okCtx, ctx = pcall(ArcyAI.PlayerContext)
		if okCtx and type(ctx) == "string" and ctx ~= "" then
			system = system .. " " .. ctx
		end
		system = system .. " " .. AI_ACTIONS
	end
	local messages = {
		{ role = "system", content = system },
	}
	local history = ArcyAI.History[context] or ArcyAI.History.Intelligence
	for _, message in ipairs(history) do
		messages[#messages + 1] = message
	end

	local userText = prompt
	if context == "Editor" and aiTrim(editorSource) ~= "" then
		local source = tostring(editorSource)
		if #source > ArcyAI.Config.EditorContextChars then
			source = string.sub(source, 1, ArcyAI.Config.EditorContextChars) .. "\n-- [Editor context truncated]"
		end
		userText = "Current Editor code:\n--[[\n" .. source .. "\n]]\n\nUser request:\n" .. prompt
	end
	messages[#messages + 1] = { role = "user", content = userText }

	local payload = {
		model = cfg.Model,
		messages = messages,
		stream = false,
	}
	local headers = {
		["Content-Type"] = "application/json",
		Accept = "application/json",
	}
	local key = aiTrim(cfg.Key)
	local urls = cfg.Urls
	if key ~= "" then
		headers.Authorization = "Bearer " .. key
		urls = cfg.KeyedUrls or cfg.Urls
	end

	local body, status, lastError
	for _, url in ipairs(urls) do
		local response, transportError = aiPost(url, headers, payload)
		if not response then
			lastError, status = transportError or "request failed", 0
		else
			status = tonumber(response.StatusCode or response.Status or response.status) or 200
			local text = response.Body or response.body
			if type(text) ~= "string" then
				text = tostring(text or "")
			end
			if status < 200 or status >= 300 or response.Success == false then
				local detail = aiErrorText(text)
				lastError = "HTTP " .. status .. (detail ~= "" and (": " .. detail) or "")
			else
				body = text
				break
			end
		end
	end
	if not body then
		return nil, lastError or "request failed", status or 0
	end

	local data = aiDecode(body)
	local content = aiContent(data)
	content = content and aiClean(content)
	if not content or content == "" then
		return nil, "empty or invalid AI response", status
	end
	return content
end

local function aiRemember(context, prompt, answer)
	local history = ArcyAI.History[context]
	history[#history + 1] = { role = "user", content = prompt }
	history[#history + 1] = { role = "assistant", content = answer }
	while #history > ArcyAI.Config.HistoryMessages do
		table.remove(history, 1)
	end
end

function ArcyAI.ExtractCode(answer)
	if type(answer) ~= "string" then
		return nil
	end
	local code
	local _, openEnd = string.find(answer, "--[[", 1, true)
	if openEnd then
		local closeAt, from = nil, openEnd + 1
		while true do
			local found = string.find(answer, "]]", from, true)
			if not found then
				break
			end
			closeAt = found
			from = found + 1
		end
		code = string.sub(answer, openEnd + 1, (closeAt or (#answer + 1)) - 1)
	end
	code = code
		or string.match(answer, "```[%w_+%-]*[ \t]*\r?\n(.-)```")
		or string.match(answer, "```[%w_+%-]*[ \t]*(.-)```")
	code = aiTrim(code)
	if code == "" then
		return nil
	end
	return code
end

function ArcyAI.ExtractProse(answer)
	if type(answer) ~= "string" then
		return ""
	end
	local openAt = string.find(answer, "--[[", 1, true)
	if not openAt then
		return aiTrim(answer)
	end
	local closeAt, from = nil, openAt + 4
	while true do
		local found = string.find(answer, "]]", from, true)
		if not found then
			break
		end
		closeAt = found
		from = found + 1
	end
	local before = aiTrim(string.sub(answer, 1, openAt - 1))
	local after = closeAt and aiTrim(string.sub(answer, closeAt + 2)) or ""
	if before ~= "" and after ~= "" then
		return before .. "\n\n" .. after
	end
	return before .. after
end

local COMMAND_WORDS = { cmds = "cmds", commands = "cmds" }

function ArcyAI.ParseCommand(prompt)
	local head, rest = string.match(aiTrim(prompt), "^[/!]?(%a+)%s*[:%-]?%s*(.-)$")
	if not head then
		return nil
	end
	local name = COMMAND_WORDS[string.lower(head)]
	if name == "cmds" then
		if string.find(rest, "%w") then
			return nil
		end
		return "cmds", ""
	end
	return nil
end

function ArcyAI.CommandsText()
	return table.concat({
		"Arcy commands:",
		"Cmds - shows this list.",
		"Open <tab> - opens a tab: Home, Editor, Cloud Scripts, Intelligence, Extensions or Settings. Example: Open Settings",
	}, "\n")
end

ArcyAI.Usage = { stamps = {}, last = -math.huge }
function ArcyAI.UsageCheck()
	local cfg = ArcyAI.Config.UsageLimit
	if type(cfg) ~= "table" or cfg.Enabled == false then
		return true
	end
	local now = os.clock()
	local window = math.max(1, tonumber(cfg.WindowSeconds) or 3600)
	local maxCount = math.max(1, math.floor(tonumber(cfg.MaxRequests) or 30))
	local gap = tonumber(cfg.MinGapSeconds) or 0
	local keep = {}
	for _, t in ipairs(ArcyAI.Usage.stamps) do
		if now - t < window then
			keep[#keep + 1] = t
		end
	end
	ArcyAI.Usage.stamps = keep
	if gap > 0 and now - ArcyAI.Usage.last < gap then
		return false, "Slow down - wait a moment before the next question."
	end
	if #keep >= maxCount then
		local left = math.max(1, math.ceil(window - (now - keep[1])))
		return false, string.format("Usage limit reached (%d requests per %d min). Try again in %dm %02ds.", maxCount, math.floor(window / 60), math.floor(left / 60), left % 60)
	end
	keep[#keep + 1] = now
	ArcyAI.Usage.last = now
	return true
end

function ArcyAI.Ask(prompt, context, editorSource)
	prompt = aiTrim(prompt)
	context = context == "Editor" and "Editor" or "Intelligence"
	if prompt == "" then
		return nil, "the prompt is empty"
	end

	local cmd, cmdRest = ArcyAI.ParseCommand(prompt)
	if cmd == "cmds" then
		return { text = ArcyAI.CommandsText(), noInsert = true }, nil, "local"
	end

	local quickTab = ArcyAI.LocalIntent(prompt)
	if quickTab then
		local quick = { { type = "open", tab = quickTab } }
		return { text = ArcyAI.ActionText(quick), actions = quick }, nil, "local"
	end

	local allowed, limitMsg = ArcyAI.UsageCheck()
	if not allowed then
		return nil, limitMsg
	end

	local provider = ArcyAI.Provider
	local answer, err = aiProviderRequest(provider, prompt, context, editorSource)
	if answer then
		ArcyAI.LastProvider = provider
		aiRemember(context, prompt, answer)
		local shownText, actions = ArcyAI.ExtractActions(answer)
		local code = ArcyAI.ExtractCode(shownText)
		if not code then
			for i = #actions, 1, -1 do
				if actions[i].type == "editor" then
					table.remove(actions, i)
				end
			end
		end
		if shownText == "" and #actions > 0 then
			shownText = ArcyAI.ActionText(actions)
		end
		return { text = shownText, code = code, actions = actions }, nil, provider
	end
	return nil, "pollinations.ai: " .. tostring(err or "failed")
end
end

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
	OnArcy = function() end,
	OnClose = function() end,
	OnOpen = function(tabName) end,
	OnRun = function(name, source, opts) return Sys.run(name, source, opts) end,
	OnSave = function(name, source, path) if path then return Sys.saveTo(path, source) end return Sys.save(name, source) end,
	OnConsole = function() Sys.toggleConsole() end,
	OnTranslate = function(code, index) end,
	OnChat = function(prompt)
		local result, err = ArcyAI.Ask(prompt, "Intelligence")
		if result then
			return result
		end
		return { text = "Arcy could not answer right now. " .. tostring(err or "Please try again.") }
	end,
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

local LOG_TAG = "[ArcyHome] "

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

local PRIMARY = Color3.fromRGB(219, 0, 0)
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
	prefs = { FpsCap = 60, EditorTextSize = 16, DisableIntro = false },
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
		if acc < Theme.BEAT_STEP - 0.003 then
			return
		end
		local step = acc
		acc = 0
		fn(step)
	end)
end

Theme.COLORS = {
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
		local entry = type(saved.PrimaryColor) == "string" and Theme.find(saved.PrimaryColor) or nil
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
			warn("[ArcyHome] Primary Color: the repaint stopped early - " .. tostring(errPaint))
		end
	end
	for _, fn in ipairs(Theme.listeners) do
		pcall(fn, new)
	end
	Theme.data.PrimaryColor = new.name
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
Theme.applyFps(Theme.prefs.FpsCap)

local A = {
	Home = "rbxassetid://16548334799",
	Executor = "rbxassetid://133382010896956",
	ScriptHub = "rbxassetid://137348934767807",
	Intelligence = "rbxassetid://95922875106065",
	Extensions = "rbxassetid://136247171547858",
	Settings = "rbxassetid://102545631972477",
	HubIcon = "rbxassetid://125983090347378",

	Logo = "rbxassetid://102982068367172",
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

local BG_BASE_COLOR = Color3.fromRGB(10, 10, 10)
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
	Sparks = 22,
	SparkSpread = 0.78,
	SparkMin = 0.036,
	SparkMax = 0.062,
	SparkTransparency = 0.56,
	SparkLife = 0.03,
	SparkRate = 60,
	SubSparks = 5,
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
local FLOAT_GLOW_CYCLE = true
local FLOAT_GLOW_CYCLE_TIME = 5
local FLOAT_GLOW_COLORS = {
	Color3.fromRGB(255, 0, 0),
	Color3.fromRGB(255, 56, 105),
	Color3.fromRGB(245, 115, 237),
	Color3.fromRGB(20, 166, 255),
	Color3.fromRGB(255, 56, 105),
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
	if (class == "ImageLabel" or class == "ImageButton") and Theme.ICON_STROKE_ASSETS[inst.Image] then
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
	Name = "ArcyHome",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	DisplayOrder = 50,
})
Theme.mountGui(gui)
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
				pad.Name = "ArcyTextScale"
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
	{ Name = "Home", Icon = A.Home },
	{ Name = "Executor", Icon = A.Executor },
	{ Name = "ScriptHub", Icon = A.ScriptHub },
	{ Name = "Intelligence", Icon = A.Intelligence },
	{ Name = "Extensions", Icon = A.Extensions },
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
		if tab.Name == "Executor" and Theme.Admin and Theme.ExecutorPage and Theme.ExecutorPage.Visible then
			pcall(Theme.Admin.toggleMode)
		end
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
	Res = 128,
	Frames = 60,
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
						if i % 4 == 0 then
							task.wait()
						end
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
	local dragInput, startPos, startMouse
	local pressConn

	local function endDrag()
		dragInput = nil
		if pressConn then
			pressConn:Disconnect()
			pressConn = nil
		end
	end

	local function beginDrag(input)
		if isFull or dragInput or not isTap(input) then
			return
		end
		dragInput = input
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
		S.base = typeof(FLOAT_GLOW_TINT) == "Color3" and FLOAT_GLOW_TINT or S.palette[1] or Color3.fromRGB(255, 0, 0)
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

local homePage = new("Frame", {
	Name = "Home",
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	Parent = content,
})

local homeRefs = {}
homeRefs.bridge = {}
local intelRefs = {}

do
	local profile = panel("ProfilePanelBackground", UDim2.fromScale(0.03, 0.15), UDim2.fromScale(0.375, 0.2), 0.28, homePage)

	new("UIGradient", {
		Name = "ProfileGradient",
		Rotation = 0,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(135, 138, 155)),
		}),
		Parent = profile,
	})

	local pfp
	do
		local function glowEdge(name, rotation)
			return new("Frame", {
				Name = name,
				Size = UDim2.fromScale(1, 1),
				BackgroundColor3 = PRIMARY,
				BorderSizePixel = 0,
				ZIndex = 2,
			}, {
				corner(0.35),
				new("UIGradient", {
					Rotation = rotation,
					Transparency = NumberSequence.new({
						NumberSequenceKeypoint.new(0, 0),
						NumberSequenceKeypoint.new(0.07, 0.3),
						NumberSequenceKeypoint.new(0.2, 0.8),
						NumberSequenceKeypoint.new(0.32, 1),
						NumberSequenceKeypoint.new(1, 1),
					}),
				}),
			})
		end

		pfp = new("ImageLabel", {
			Name = "UserPFP",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.05, 0.5),
			Size = UDim2.fromScale(0.3, 0.725),
			BackgroundColor3 = Color3.fromRGB(26, 26, 26),
			BorderSizePixel = 0,
			Parent = profile,
		}, {
			corner(0.35),
			ratio(1),
			glowEdge("PFPOverlay", 270),
			glowEdge("PFPGlowTop", 90),
			glowEdge("PFPGlowLeft", 0),
			glowEdge("PFPGlowRight", 180),
		})
	end

	do
		local GLOW_SECONDS = 1.6
		local GLOW_FADE_TO = 0.6
		local glowTweens = {}
		local info = TweenInfo.new(GLOW_SECONDS, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
		for _, edgeName in ipairs({ "PFPOverlay", "PFPGlowTop", "PFPGlowLeft", "PFPGlowRight" }) do
			local frame = pfp:FindFirstChild(edgeName)
			if frame then
				frame.BackgroundTransparency = 0.1
				glowTweens[#glowTweens + 1] = TweenService:Create(frame, info, { BackgroundTransparency = GLOW_FADE_TO })
			end
		end
		local function refreshGlow()
			local on = alive and homePage.Visible and main.Visible
			for _, tw in ipairs(glowTweens) do
				if on then
					tw:Play()
				else
					tw:Pause()
				end
			end
		end
		homePage:GetPropertyChangedSignal("Visible"):Connect(refreshGlow)
		main:GetPropertyChangedSignal("Visible"):Connect(refreshGlow)
		refreshGlow()
	end

	loadAvatar(pfp, Enum.ThumbnailType.AvatarBust, "AvatarBust", function()
		return alive and pfp.Parent ~= nil
	end)

	label({
		Name = "Welcome",
		Text = "Welcome",
		FontFace = FONT.Description,
		TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromScale(0.3035, 0.2),
		Size = UDim2.fromScale(0.6, 0.2),
		Parent = profile,
	})

	local nameBox = new("Frame", {
		Name = "MagicNicknameContainer",
		Position = UDim2.fromScale(0.3035, 0.4),
		Size = UDim2.fromScale(0.625, 0.45),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Parent = profile,
	})

	do
		local nick = new("TextLabel", {
			Name = "Nickname",
			BackgroundTransparency = 1,
			Text = player.DisplayName,
			TextColor3 = TEXT,
			FontFace = FONT.Black,
			TextSize = 20,
			TextXAlignment = Enum.TextXAlignment.Left,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0, 0.5),
			Size = UDim2.fromScale(0, 1),
			AutomaticSize = Enum.AutomaticSize.X,
			Parent = nameBox,
		})
		local LIGHT, DARK = Color3.new(1, 1, 1), Color3.fromRGB(22, 22, 30)
		local BAND_HALF, STEPS = 0.34, 6
		local SWEEP, REST = 1.5, 0.9
		local REACH = 0.95

		local keys = { ColorSequenceKeypoint.new(0, LIGHT) }
		for i = -STEPS, STEPS do
			local bell = 0.5 + 0.5 * math.cos(math.pi * i / STEPS)
			keys[#keys + 1] = ColorSequenceKeypoint.new(0.5 + (i / STEPS) * BAND_HALF, LIGHT:Lerp(DARK, bell))
		end
		keys[#keys + 1] = ColorSequenceKeypoint.new(1, LIGHT)

		local nameGradient = new("UIGradient", {
			Name = "NameGradient",
			Color = ColorSequence.new(keys),
			Rotation = 16,
			Offset = Vector2.new(REACH, 0),
			Parent = nick,
		})

		local gradientClock, lastOffset = os.clock(), nil
		local gradientTimer = 0
		keepConn(Theme.beat(function(dt)
			if not nick.Parent or not main.Visible or not homePage.Visible then
				return
			end
			gradientTimer = gradientTimer + dt
			if gradientTimer < (1 / 30) * Theme.Perf.scale then
				return
			end
			gradientTimer = 0
			local t = (os.clock() - gradientClock) % (SWEEP + REST)
			local x = REACH
			if t < SWEEP then
				local eased = -(math.cos(math.pi * t / SWEEP) - 1) / 2
				x = -REACH + 2 * REACH * eased
			end
			if x ~= lastOffset then
				lastOffset = x
				nameGradient.Offset = Vector2.new(x, 0)
			end
		end))

		local run = 0
		local function restart()
			run = run + 1
			local id = run
			task.spawn(function()
				task.wait(0.25)
				if not alive or id ~= run then return end
				local textSize = math.max(8, math.floor(nameBox.AbsoluteSize.Y * 0.66))
				if nick.TextSize ~= textSize then
					nick.TextSize = textSize
				end
				nick.Position = UDim2.new(0, 0, 0.5, 0)
				task.wait(0.1)
				if not alive or id ~= run then return end
				local overflow = nick.AbsoluteSize.X - nameBox.AbsoluteSize.X
				while alive and id == run and overflow > 0 and nick.Parent do
					task.wait(1.2)
					if not alive or id ~= run then break end
					local dur = overflow / 45 + 0.3
					tween(nick, dur, { Position = UDim2.new(0, -overflow - 6, 0.5, 0) }, Enum.EasingStyle.Linear).Completed:Wait()
					task.wait(0.8)
					if not alive or id ~= run then break end
					tween(nick, dur, { Position = UDim2.new(0, 0, 0.5, 0) }, Enum.EasingStyle.Linear).Completed:Wait()
				end
			end)
		end
		nameBox:GetPropertyChangedSignal("AbsoluteSize"):Connect(restart)
		restart()
	end

	local best = panel("BestScriptsPanelBackground", UDim2.fromScale(0.03, 0.37), UDim2.fromScale(0.55, 0.36), 0.15, homePage)

	local bestTitle = label({
		Name = "BestScriptsTitle",
		Text = "Best Scripts",
		FontFace = FONT.Body,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromScale(0.05, 0.05),
		Size = UDim2.fromScale(0.9, 0.1),
		Parent = best,
	})

	local bar = new("Frame", {
		Name = "BestScriptsBar",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.575),
		Size = UDim2.fromScale(1, 0.725),
		BackgroundTransparency = 1,
		Parent = best,
	})

	local bridge = homeRefs.bridge
	local focus = 1
	local cards = {}

	local barStatus = new("TextButton", {
		Name = "BestScriptsStatus",
		Text = "Finding the best scripts...",
		FontFace = FONT.Heading,
		TextColor3 = Color3.fromRGB(190, 190, 190),
		TextScaled = true,
		TextWrapped = true,
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.8, 0.5),
		ZIndex = 30,
		Parent = bar,
	}, { new("UITextSizeConstraint", { MaxTextSize = 14, MinTextSize = 6 }) })

	local CENTER = { Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.512, 1) }
	local LEFT = { Position = UDim2.fromScale(0.039, 0.5), Size = UDim2.fromScale(0.41, 0.8) }
	local RIGHT = { Position = UDim2.fromScale(0.961, 0.5), Size = UDim2.fromScale(0.41, 0.8) }

	local function slotFor(i)
		local off = i - focus
		if off == 0 then
			return CENTER, 1
		elseif off < 0 then
			return off == -1 and LEFT or { Position = UDim2.fromScale(-0.6, 0.5), Size = LEFT.Size }, 0.5
		end
		return off == 1 and RIGHT or { Position = UDim2.fromScale(1.6, 0.5), Size = RIGHT.Size }, 0.5
	end

	local swipe = nil
	local swipeMoved = false

	local function layoutCards(animate)
		for i, c in ipairs(cards) do
			local goal, dimT = slotFor(i)
			c.button.ZIndex = i == focus and 3 or 1
			if animate then
				c.tw = tween(c.button, 0.4, goal, Enum.EasingStyle.Back)
				tween(c.dim, 0.3, { BackgroundTransparency = dimT })
			else
				c.button.Position, c.button.Size = goal.Position, goal.Size
				c.dim.BackgroundTransparency = dimT
			end
		end
	end

	local function addCard(i, data)
		local live = data.Live
		local button = new("ImageButton", {
			Name = "ScriptObj_" .. tostring(live and live.slug or data.Title),
			Image = A.ScriptCard,
			ImageColor3 = (bridge.tintFor and bridge.tintFor(live.slug)) or Color3.fromRGB(255, 56, 105),
			ScaleType = Enum.ScaleType.Crop,
			AutoButtonColor = false,
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundColor3 = Color3.fromRGB(35, 35, 35),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Parent = bar,
		}, {
			corner(0.2),
			new("UIGradient", {
				Rotation = 90,
				Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromHex("#404040")),
					ColorSequenceKeypoint.new(0.5, Color3.fromHex("#FFFFFF")),
					ColorSequenceKeypoint.new(1, Color3.fromHex("#404040")),
				}),
			}),
		})

		local star = new("ImageButton", {
			Name = "FavsButton",
			Image = (bridge.isFav and bridge.isFav(live.slug)) and A.StarOnIcon or A.StarIcon,
			ImageColor3 = Color3.fromHex("#FDC41B"),
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(0.95, 0.1),
			Size = UDim2.fromScale(0.1, 0.2),
			BackgroundTransparency = 1,
			Parent = button,
		}, { ratio(1) })
		star.Activated:Connect(function()
			if bridge.toggleFav then
				bridge.toggleFav(live)
			end
			star.Image = (bridge.isFav and bridge.isFav(live.slug)) and A.StarOnIcon or A.StarIcon
		end)

		local title = label({
			Name = "Title",
			Text = data.Title,
			FontFace = FONT.Body,
			TextXAlignment = Enum.TextXAlignment.Left,
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.fromScale(0.5, 0.8),
			Size = UDim2.fromScale(0.9, 0.2),
			Parent = button,
		})
		label({
			Name = "Description",
			Text = data.Desc,
			FontFace = FONT.Description,
			TextColor3 = Color3.fromRGB(175, 175, 175),
			TextXAlignment = Enum.TextXAlignment.Left,
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.fromScale(1, 0.6),
			Parent = title,
		})

		local dimOverlay = new("Frame", {
			Name = "Dim",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Active = false,
			ZIndex = 20,
			Parent = button,
		}, { corner(0.2) })

		cards[i] = { button = button, dim = dimOverlay, data = data, star = star }
		if bridge.queueImage then
			bridge.queueImage(button, live)
		end

		button.InputBegan:Connect(function(input)
			if isTap(input) then
				swipeMoved = false
				swipe = { input = input, startX = input.Position.X }
			end
		end)

		button.Activated:Connect(function()
			if swipeMoved then
				return
			end
			if focus == i then
				callHook("OnScript", live)
				if bridge.openCard then
					bridge.openCard(live)
				end
			else
				focus = i
				layoutCards(true)
			end
		end)
	end

	local function setCards(list)
		for _, c in ipairs(cards) do
			c.button:Destroy()
		end
		cards = {}
		for i, entry in ipairs(list) do
			addCard(i, entry)
		end
		focus = 1
		layoutCards(false)
	end

	bridge.onFavChanged = function()
		for _, c in ipairs(cards) do
			local live = c.data.Live
			if live and c.star and c.star.Parent then
				c.star.Image = (bridge.isFav and bridge.isFav(live.slug)) and A.StarOnIcon or A.StarIcon
			end
		end
	end

	local loadingBest = false
	local function loadBest()
		if loadingBest or not alive then
			return
		end
		loadingBest = true
		barStatus.Text = "Finding the best scripts..."
		barStatus.Visible = true
		task.spawn(function()
			local waited = 0
			while not bridge.getBest and waited < 20 and alive do
				task.wait(0.25)
				waited = waited + 0.25
			end
			local list, _unused, reason
			if bridge.getBest and alive then
				local ok, a, b, c = pcall(bridge.getBest)
				if ok then
					list, _unused, reason = a, b, c
				else
					reason = tostring(a)
				end
			else
				reason = "the Cloud Scripts page is not available"
			end
			loadingBest = false
			if not alive or not bar.Parent then
				return
			end
			if list and #list > 0 then
				local entries = {}
				for _, d in ipairs(list) do
					entries[#entries + 1] = { Title = d.title, Desc = bridge.describe(d), Live = d }
				end
				setCards(entries)
				barStatus.Visible = false
				bestTitle.Text = "Best Scripts"
			else
				setCards({})
				barStatus.Visible = true
				barStatus.Text = list and "No scripts found. Tap to try again" or "Couldn't load scripts. Tap to try again"
				bestTitle.Text = "Best Scripts"
				if not list then
					logWarn(
						"Best Scripts could not load: " .. tostring(reason),
						"no internet, ScriptBlox is down / rate limiting, or this executor has no request() / game:HttpGet",
						"tap the grey message on the Best Scripts card to try again"
					)
				end
			end
		end)
	end
	barStatus.Activated:Connect(loadBest)
	loadBest()

	keepConn(UserInputService.InputChanged:Connect(function(input)
		if not swipe or not (input == swipe.input or input.UserInputType == Enum.UserInputType.MouseMovement) then
			return
		end
		local dx = input.Position.X - swipe.startX
		if not swipeMoved and math.abs(dx) > 10 then
			swipeMoved = true
			for _, c in ipairs(cards) do
				if c.tw then
					c.tw:Cancel()
				end
			end
		end
		if swipeMoved then
			local shift = dx / math.max(bar.AbsoluteSize.X, 1)
			if (focus == 1 and dx > 0) or (focus == #cards and dx < 0) then
				shift = shift * 0.35
			end
			for i, c in ipairs(cards) do
				local goal = slotFor(i)
				c.button.Position = UDim2.fromScale(goal.Position.X.Scale + shift * 0.9, 0.5)
			end
		end
	end))
	keepConn(UserInputService.InputEnded:Connect(function(input)
		if swipe and (input == swipe.input or input.UserInputType == Enum.UserInputType.MouseButton1) then
			local startX = swipe.startX
			swipe = nil
			if swipeMoved then
				local dx = input.Position.X - startX
				local need = bar.AbsoluteSize.X * 0.1
				if dx <= -need then
					focus = math.min(focus + 1, #cards)
				elseif dx >= need then
					focus = math.max(focus - 1, 1)
				end
				layoutCards(true)
			end
		end
	end))

	do
		local RunService = game:GetService("RunService")
		local AssetService = game:GetService("AssetService")

		local CFG = {
			Title = "Arceus Intelligence",
			Talk = "Let's talk",
			Hello = "Hello! I'm Arcy!",

			GlowW = 128,
			GlowH = 28,
			GlowCycle = 4,
			GlowFps = 20,
			CornerRatio = 0.3,
			InnerGlowRadius = 255,
			GlowExponent = 20,
			GlowExtraAlpha = 50,
			BackgroundAlpha = 0.35 * 255,
			PulseAmplitude = 0.2,

			OrbSize = 128,
			OrbCycle = 2.5,
			OrbFps = 20,
		}

		local TWO_PI = math.pi * 2
		local floor = math.floor
		local writeu32 = buffer.writeu32

		local PAL = { { 255, 0, 0 }, { 255, 56, 105 }, { 244, 115, 236 }, { 21, 166, 254 }, { 255, 56, 105 }, { 255, 0, 0 } }
		local LUT = 256
		local lutR, lutG, lutB = {}, {}, {}
		for i = 0, LUT do
			local seg = (i / LUT) * #PAL
			local i1 = floor(seg) % #PAL
			local i2 = (i1 + 1) % #PAL
			local frac = seg - floor(seg)
			local c1, c2 = PAL[i1 + 1], PAL[i2 + 1]
			lutR[i + 1] = c1[1] * (1 - frac) + c2[1] * frac
			lutG[i + 1] = c1[2] * (1 - frac) + c2[2] * frac
			lutB[i + 1] = c1[3] * (1 - frac) + c2[3] * frac
		end

		local arcy = new("Frame", {
			Name = "AIPanelBackground",
			Position = UDim2.fromScale(0.03, 0.75),
			Size = UDim2.fromScale(0.55, 0.2),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 0.5,
			BorderSizePixel = 0,
			ClipsDescendants = true,
			Parent = homePage,
		}, { corner(0.3) })

		local arcyGradient = new("UIGradient", {
			Name = "AIPanelGradient",
			Rotation = 10,
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromHex("#15A6FE")),
				ColorSequenceKeypoint.new(0.33, Color3.fromHex("#F473EC")),
				ColorSequenceKeypoint.new(0.66, Color3.fromHex("#FF3869")),
				ColorSequenceKeypoint.new(1, Color3.fromHex("#FF3869")),
			}),
			Parent = arcy,
		})

		local arcyBtn = new("ImageButton", {
			Name = "AIPanelBackgroundOverlay",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Parent = arcy,
		}, { corner(0.3) })

		label({
			Name = "AIName",
			Text = CFG.Title,
			FontFace = FONT.Caption,
			TextXAlignment = Enum.TextXAlignment.Right,
			TextTransparency = 0.2,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(0.95, 0.1),
			Size = UDim2.fromScale(0.35, 0.15),
			Parent = arcyBtn,
		})

		label({
			Name = "AITalk",
			Text = CFG.Talk,
			FontFace = FONT.Body,
			TextXAlignment = Enum.TextXAlignment.Left,
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0.3, 0.425),
			Size = UDim2.fromScale(0.2, 0.15),
			Parent = arcyBtn,
		})

		label({
			Name = "AIHello",
			Text = CFG.Hello,
			FontFace = FONT.Description,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTransparency = 0.5,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.3, 0.55),
			Size = UDim2.fromScale(0.8, 0.275),
			Parent = arcyBtn,
		})

		local orb = new("ImageLabel", {
			Name = "AIIcon",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.05, 0.5),
			Size = UDim2.fromScale(0.85, 0.85),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ResampleMode = Enum.ResamplerMode.Default,
			Parent = arcyBtn,
		}, { ratio(1) })

		local glyph = new("ImageLabel", {
			Name = "AIGlyph",
			Image = A.Logo,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.4, 0.4),
			ScaleType = Enum.ScaleType.Fit,
			BackgroundTransparency = 1,
			ImageTransparency = 0.2,
			ZIndex = 2,
			Parent = orb,
		}, { ratio(1) })

		local SPRING = TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		local cardScale = new("UIScale", { Name = "ClickScale", Parent = arcyBtn })
		local glyphScale = new("UIScale", { Name = "GlyphScale", Parent = glyph })
		local lastTap = nil

		arcyBtn.InputBegan:Connect(function(input)
			if isTap(input) then
				lastTap = input.Position
				tween(cardScale, 0.1, { Scale = 0.96 })
				tween(glyphScale, 0.1, { Scale = 0.85 })
			end
		end)
		arcyBtn.InputEnded:Connect(function(input)
			if isTap(input) then
				TweenService:Create(cardScale, SPRING, { Scale = 1 }):Play()
				TweenService:Create(glyphScale, SPRING, { Scale = 1 }):Play()
			end
		end)

		arcyBtn.Activated:Connect(function()
			local size, origin = arcyBtn.AbsoluteSize, arcyBtn.AbsolutePosition
			local px = lastTap and (lastTap.X - origin.X) or size.X / 2
			local py = lastTap and (lastTap.Y - origin.Y) or size.Y / 2

			local ripple = new("Frame", {
				Name = "Ripple",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromOffset(px, py),
				Size = UDim2.fromOffset(0, 0),
				BackgroundColor3 = Color3.new(1, 1, 1),
				BackgroundTransparency = 0.65,
				BorderSizePixel = 0,
				ZIndex = 0,
				Parent = arcyBtn,
			}, { corner(1) })
			local reach = math.max(size.X, size.Y) * 2.2
			tween(ripple, 0.6, { Size = UDim2.fromOffset(reach, reach), BackgroundTransparency = 1 }).Completed:Once(function()
				ripple:Destroy()
			end)
			task.delay(1, function()
				ripple:Destroy()
			end)

			glyphScale.Scale = 1.35
			glyph.Rotation = -18
			TweenService:Create(glyphScale, SPRING, { Scale = 1 }):Play()
			TweenService:Create(glyph, SPRING, { Rotation = 0 }):Play()

			callHook("OnTab", "Intelligence")
			callHook("OnArcy")
		end)

		local function makeEditable(w, h, target)
			local ok, editable = pcall(function()
				return AssetService:CreateEditableImage({ Size = Vector2.new(w, h) })
			end)
			if not ok or not editable then
				return nil
			end
			local okSet = pcall(function()
				target.ImageContent = Content.fromObject(editable)
			end)
			if not okSet then
				pcall(function()
					editable:Destroy()
				end)
				return nil
			end
			return editable
		end

		local function buildGlow(editable)
			local w, h = CFG.GlowW, CFG.GlowH
			local cornerRadius = math.min(w, h) * CFG.CornerRatio
			local glowRadius = CFG.InnerGlowRadius * (math.min(w, h) / 128)
			local rx = math.max(w / 2 - cornerRadius, 0)
			local ry = math.max(h / 2 - cornerRadius, 0)
			local pulseMax = 1 + CFG.PulseAmplitude

			local size = Vector2.new(w, h)
			local buf = buffer.create(w * h * 4)
			local interior = floor(CFG.BackgroundAlpha + 0.5) * 16777216

			local offsets, bases, angles = {}, {}, {}
			local count = 0

			for y = 0, h - 1 do
				for x = 0, w - 1 do
					local cx = (x + 0.5) - w / 2
					local cy = (y + 0.5) - h / 2
					local dx = math.abs(cx) - rx
					local dy = math.abs(cy) - ry
					local outside = math.sqrt(math.max(dx, 0) ^ 2 + math.max(dy, 0) ^ 2)
					local inside = math.min(math.max(dx, dy), 0)
					local d = math.abs(outside + inside - cornerRadius)

					local factor = 0
					if d < glowRadius then
						factor = 1 - d / glowRadius
					end
					local base = factor ^ CFG.GlowExponent
					local offset = (y * w + x) * 4

					writeu32(buf, offset, interior)
					if base * pulseMax * 255 >= 4 then
						count = count + 1
						offsets[count] = offset
						bases[count] = base
						angles[count] = math.atan2(cy, cx) / TWO_PI
					end
				end
			end

			return function(phase)
				local pulse = 1 + CFG.PulseAmplitude * math.sin(phase * TWO_PI)
				for k = 1, count do
					local fade = bases[k] * pulse
					if fade > 1 then
						fade = 1
					end
					local idx = floor(((angles[k] + phase) % 1) * LUT) + 1
					local r = floor(lutR[idx] * fade + 0.5)
					local g = floor(lutG[idx] * fade + 0.5)
					local b = floor(lutB[idx] * fade + 0.5)
					local a = floor(CFG.BackgroundAlpha + fade * CFG.GlowExtraAlpha + 0.5)
					if a > 255 then
						a = 255
					end
					writeu32(buf, offsets[k], r + g * 256 + b * 65536 + a * 16777216)
				end
				editable:WritePixelsBuffer(Vector2.zero, size, buf)
			end
		end

		local function buildOrb(editable)
			local n = CFG.OrbSize
			local coordScale = 1.3
			local waveBase, waveRange = 0.9, 0.02
			local glowRange, glowMaxAlpha, bodyMaxAlpha = 0.35, 0.5, 200
			local twoSigma2 = 2 * 0.7 * 0.7
			local expK = 2 / twoSigma2
			local edge = 2 * coordScale / n

			local anchors = {
				{ x = -0.6, y = -0.3, r = 1, g = 0, b = 0 },
				{ x = 0.6, y = -0.2, r = 1, g = 0.22, b = 0.41 },
				{ x = -0.4, y = 0.6, r = 0.96, g = 0.45, b = 0.93 },
				{ x = 0.4, y = 0.7, r = 0.08, g = 0.65, b = 1 },
			}
			local axs, ays = { 0, 0, 0, 0 }, { 0, 0, 0, 0 }
			local exs, eys = { {}, {}, {}, {} }, { {}, {}, {}, {} }

			local size = Vector2.new(n, n)
			local buf = buffer.create(n * n * 4)

			local coords = {}
			for i = 1, n do
				coords[i] = (((i - 0.5) / n) * 2 - 1) * coordScale
			end

			local maxReach = waveBase + waveRange + glowRange
			local offs, ixs, iys, dists = {}, {}, {}, {}
			local bw = { {}, {}, {}, {} }
			local cos3, sin3, cos2, sin2, cos5, sin5 = {}, {}, {}, {}, {}, {}
			local count = 0
			for py = 0, n - 1 do
				for px = 0, n - 1 do
					local nx, ny = coords[px + 1], coords[py + 1]
					local dist2 = nx * nx + ny * ny
					local dist = math.sqrt(dist2)
					if dist < maxReach then
						local ang = math.atan2(ny, nx)
						count = count + 1
						offs[count] = (py * n + px) * 4
						ixs[count], iys[count], dists[count] = px + 1, py + 1, dist
						cos3[count], sin3[count] = math.cos(ang * 3), math.sin(ang * 3)
						cos2[count], sin2[count] = math.cos(ang * 2), math.sin(ang * 2)
						cos5[count], sin5[count] = math.cos(ang * 5), math.sin(ang * 5)
						for j = 1, 4 do
							local a = anchors[j]
							bw[j][count] = math.exp(-(dist2 + a.x * a.x + a.y * a.y) / twoSigma2)
						end
					end
				end
			end

			return function(phase)
				local tA = phase * TWO_PI
				local cosR, sinR = math.cos(tA), math.sin(tA)
				for j = 1, 4 do
					local a = anchors[j]
					local ax, ay = a.x * cosR - a.y * sinR, a.x * sinR + a.y * cosR
					axs[j], ays[j] = ax, ay
					local ex, ey = exs[j], eys[j]
					for i = 1, n do
						local c = coords[i] * expK
						ex[i] = math.exp(c * ax)
						ey[i] = math.exp(c * ay)
					end
				end
				local ex1, ex2, ex3, ex4 = exs[1], exs[2], exs[3], exs[4]
				local ey1, ey2, ey3, ey4 = eys[1], eys[2], eys[3], eys[4]
				local bw1, bw2, bw3, bw4 = bw[1], bw[2], bw[3], bw[4]
				local cr1, cr2, cr3, cr4 = anchors[1].r, anchors[2].r, anchors[3].r, anchors[4].r
				local cg1, cg2, cg3, cg4 = anchors[1].g, anchors[2].g, anchors[3].g, anchors[4].g
				local cb1, cb2, cb3, cb4 = anchors[1].b, anchors[2].b, anchors[3].b, anchors[4].b

				local mix = 0.8 + 0.2 * (0.5 + 0.5 * math.sin(tA))
				local pulseGlow = 0.5 + 0.5 * math.sin(tA * 0.5)
				local glowPeak = glowMaxAlpha * pulseGlow * 255
				local s1, c1 = math.sin(tA * 2), math.cos(tA * 2)
				local s2, c2 = math.sin(tA), math.cos(tA)
				local s3, c3 = math.sin(tA * 3), math.cos(tA * 3)
				local mix255 = mix * 255

				for k = 1, count do
					local waveR = waveBase
						+ waveRange * 0.5 * (s1 * cos3[k] + c1 * sin3[k])
						+ waveRange * 0.3 * (s2 * cos2[k] - c2 * sin2[k])
						+ waveRange * 0.2 * (s3 * cos5[k] + c3 * sin5[k])
					local dist = dists[k]
					local r, g, b, alpha = 0, 0, 0, 0

					if dist < waveR + glowRange then
						local ix, iy = ixs[k], iys[k]
						local w1 = bw1[k] * ex1[ix] * ey1[iy]
						local w2 = bw2[k] * ex2[ix] * ey2[iy]
						local w3 = bw3[k] * ex3[ix] * ey3[iy]
						local w4 = bw4[k] * ex4[ix] * ey4[iy]
						local k255 = mix255 / (w1 + w2 + w3 + w4)
						r = floor((cr1 * w1 + cr2 * w2 + cr3 * w3 + cr4 * w4) * k255 + 0.5)
						g = floor((cg1 * w1 + cg2 * w2 + cg3 * w3 + cg4 * w4) * k255 + 0.5)
						b = floor((cb1 * w1 + cb2 * w2 + cb3 * w3 + cb4 * w4) * k255 + 0.5)
						if r > 255 then
							r = 255
						end
						if g > 255 then
							g = 255
						end
						if b > 255 then
							b = 255
						end

						if dist < waveR - edge then
							alpha = bodyMaxAlpha
						else
							local glowFrac = (dist - waveR) / glowRange
							if glowFrac < 0 then
								glowFrac = 0
							end
							local glowA = (1 - glowFrac) * glowPeak
							if dist < waveR + edge then
								local t = (dist - waveR + edge) / (2 * edge)
								t = t * t * (3 - 2 * t)
								alpha = floor(bodyMaxAlpha + (glowA - bodyMaxAlpha) * t + 0.5)
							else
								alpha = floor(glowA + 0.5)
							end
						end
					end

					writeu32(buf, offs[k], r + g * 256 + b * 65536 + alpha * 16777216)
				end
				editable:WritePixelsBuffer(Vector2.zero, size, buf)
			end
		end

		local cardFallbackOn, orbFallbackOn = false, false

		local function cardFallback()
			if cardFallbackOn then
				return
			end
			cardFallbackOn = true
			TweenService:Create(arcyGradient, TweenInfo.new(4, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, -1), {
				Rotation = 370,
			}):Play()
			TweenService:Create(arcy, TweenInfo.new(2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
				BackgroundTransparency = 0.35,
			}):Play()
		end

		local function orbFallback()
			if orbFallbackOn then
				return
			end
			orbFallbackOn = true
			local disc = new("Frame", {
				Name = "AIOrbFallback",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(0.69, 0.69),
				BackgroundColor3 = Color3.new(1, 1, 1),
				BorderSizePixel = 0,
				Parent = orb,
			}, { corner(1), ratio(1) })
			local discGradient = new("UIGradient", {
				Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 0, 0)),
					ColorSequenceKeypoint.new(0.25, Color3.fromRGB(255, 56, 105)),
					ColorSequenceKeypoint.new(0.5, Color3.fromRGB(244, 115, 236)),
					ColorSequenceKeypoint.new(0.75, Color3.fromRGB(21, 166, 254)),
					ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 0, 0)),
				}),
				Parent = disc,
			})
			TweenService:Create(discGradient, TweenInfo.new(2.5, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, -1), {
				Rotation = 360,
			}):Play()
			TweenService:Create(disc, TweenInfo.new(1.25, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
				BackgroundTransparency = 0.25,
			}):Play()
		end

		local glowEditable = makeEditable(CFG.GlowW, CFG.GlowH, arcyBtn)
		local orbEditable = makeEditable(CFG.OrbSize, CFG.OrbSize, orb)
		homeRefs.orbEditable = orbEditable
		local glowUpdate = glowEditable and buildGlow(glowEditable) or nil
		local orbUpdate = orbEditable and buildOrb(orbEditable) or nil

		if not glowUpdate then
			cardFallback()
		end
		if not orbUpdate then
			orbFallback()
		end
		if not glowUpdate and not orbUpdate then
			logWarn(
				"Arcy card is using the simple glow (no EditableImage)",
				"EditableImage is not enabled / allowed for this game or account",
				"enable Editable Images for the experience to get the full animated glow"
			)
		end

		if glowUpdate or orbUpdate then
			local t0 = os.clock()
			local glowTimer, orbTimer = 0, 0
			local glowStep, orbStep = 1 / CFG.GlowFps, 1 / CFG.OrbFps

			local function step()
				local now = os.clock() - t0
				if glowUpdate and glowTimer >= glowStep * Theme.Perf.scale then
					glowTimer = 0
					glowUpdate((now / CFG.GlowCycle) % 1)
				end
				if orbUpdate and orbTimer >= orbStep * Theme.Perf.scale then
					orbTimer = 0
					orbUpdate((now / CFG.OrbCycle) % 1)
				end
			end

			glowTimer, orbTimer = glowStep, orbStep
			local okFirst, errFirst = pcall(step)

			local conn
			local function failed(err)
				if conn then
					conn:Disconnect()
				end
				logWarn(
					"The Arcy card glow stopped: " .. tostring(err),
					"the EditableImage could not be written to",
					"the card now uses the simple glow instead"
				)
				cardFallback()
				orbFallback()
			end

			if not okFirst then
				failed(errFirst)
			else
				conn = keepConn(Theme.beat(function(dt)
					if not alive or windowState == "hidden" or not (homePage.Visible or (intelRefs.page and intelRefs.page.Visible)) then
						return
					end
					glowTimer = glowTimer + dt
					orbTimer = orbTimer + dt
					local ok, err = pcall(step)
					if not ok then
						failed(err)
					end
				end))
			end
		end

		gui.Destroying:Once(function()
			if glowEditable then
				pcall(function()
					glowEditable:Destroy()
				end)
			end
			if orbEditable then
				pcall(function()
					orbEditable:Destroy()
				end)
			end
		end)
	end

	local sliderPanel = new("Frame", {
		Name = "SlidersContainerBackground",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.fromScale(0.97, 0.95),
		Size = UDim2.fromScale(0.36, 0.8),
		BackgroundColor3 = PANEL_COLOR,
		BackgroundTransparency = 0.55,
		BorderSizePixel = 0,
		Parent = homePage,
	}, { corner(0.11) })

	local SLIDERS = {
		{ Name = "Gravity", Icon = A.Gravity, Def = 196.2, Min = 0.001, Max = 250, X = 0.22 },
		{ Name = "Jump", Icon = A.Jump, Def = 7.2, Min = 0, Max = 250, X = 0.5 },
		{ Name = "Speed", Icon = A.Speed, Def = 16, Min = 0, Max = 500, X = 0.78 },
	}

	local activeDrag
	local SLIDER_SPRING = TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

	for _, s in ipairs(SLIDERS) do
		local pct = math.clamp((s.Def - s.Min) / (s.Max - s.Min), 0, 1)
		local enabled = false

		local track = new("CanvasGroup", {
			Name = "Slider_" .. s.Name,
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(s.X, 0.067),
			Size = UDim2.fromScale(0.219, 0.606),
			BackgroundColor3 = Theme.cur.track,
			BackgroundTransparency = Theme.SLIDER_FX.BackingTransparency,
			BorderSizePixel = 0,
			Parent = sliderPanel,
		}, { corner(0.35) })

		local fill = new("Frame", {
			Name = "Slider_" .. s.Name .. "_Bar",
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.fromScale(0.5, 1),
			Size = UDim2.fromScale(1, pct),
			BackgroundColor3 = dim(PRIMARY),
			BorderSizePixel = 0,
			Parent = track,
		})

		new("ImageLabel", {
			Name = "TrackImage",
			Image = A.SliderTrack,
			ImageColor3 = PRIMARY,
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			ZIndex = 2,
			Parent = track,
		})

		local pctLabel = label({
			Name = "Percent",
			Text = string.format("%d%%", math.floor(pct * 100 + 0.5)),
			FontFace = FONT.Title,
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.05),
			Size = UDim2.fromScale(0.75, 0.085),
			ZIndex = 5,
			Parent = track,
		})

		local icon = new("ImageLabel", {
			Name = "Icon",
			Image = s.Icon,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.825),
			Size = UDim2.fromScale(0.65, 0.25),
			BackgroundTransparency = 1,
			ZIndex = Theme.SLIDER_FX.IconUnderGlass and 1 or 3,
			Parent = track,
		}, { ratio(1) })
		local iconScale = new("UIScale", { Parent = icon })
		local pctScale = new("UIScale", { Parent = pctLabel })

		local catcher = new("TextButton", {
			Name = "Catcher",
			Text = "",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			ZIndex = 10,
			Parent = track,
		})

		local dot = new("TextButton", {
			Name = "SliderToggle_" .. s.Name,
			Text = "",
			AutoButtonColor = false,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(s.X, 0.778),
			Size = UDim2.fromScale(0.08, 0.06),
			BackgroundColor3 = dim(PRIMARY),
			BackgroundTransparency = Theme.SLIDER_FX.DotSolid and 0 or 1,
			BorderSizePixel = 0,
			ZIndex = 2,
			Parent = sliderPanel,
		}, { corner(0.5), ratio(1) })
		local glow = new("ImageLabel", {
			Name = "DotGlow",
			Image = A.Glow,
			ImageColor3 = dim(PRIMARY),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(Theme.SLIDER_FX.DotGlowSize, Theme.SLIDER_FX.DotGlowSize),
			BackgroundTransparency = 1,
			Parent = dot,
		})

		label({
			Name = s.Name .. "Label",
			Text = s.Name,
			FontFace = FONT.Heading,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(s.X, 0.907),
			Size = UDim2.fromScale(0.23, 0.055),
			Parent = sliderPanel,
		})

		local function value()
			return s.Min + pct * (s.Max - s.Min)
		end

		local function paint()
			local c = enabled and PRIMARY or dim(PRIMARY)
			tween(fill, 0.15, { BackgroundColor3 = c })
			tween(dot, 0.15, { BackgroundColor3 = c })
			tween(glow, 0.15, { ImageColor3 = c })
		end

		local shownPercent = math.floor(pct * 100 + 0.5)
		local function setFromY(y)
			local newPct = math.clamp(1 - (y - track.AbsolutePosition.Y) / track.AbsoluteSize.Y, 0, 1)
			if newPct == pct then
				return
			end
			pct = newPct
			fill.Size = UDim2.fromScale(1, pct)
			local percent = math.floor(pct * 100 + 0.5)
			if percent ~= shownPercent then
				shownPercent = percent
				pctLabel.Text = percent .. "%"
			end
			callHook("OnSlider", s.Name, value(), enabled)
		end

		local shaking = false
		local function denyShake()
			if shaking then
				return
			end
			shaking = true
			task.spawn(function()
				for _, dx in ipairs({ -0.012, 0.012, -0.008, 0.008, 0 }) do
					if not alive then
						return
					end
					tween(track, 0.05, { Position = UDim2.fromScale(s.X + dx, 0.067) }, Enum.EasingStyle.Sine)
					task.wait(0.05)
				end
				shaking = false
			end)
		end

		catcher.InputBegan:Connect(function(input)
			if isTap(input) then
				if LOCK_SLIDER_WHEN_OFF and not enabled then
					denyShake()
					return
				end
				local function release()
					TweenService:Create(iconScale, SLIDER_SPRING, { Scale = 1 }):Play()
					TweenService:Create(pctScale, SLIDER_SPRING, { Scale = 1 }):Play()
				end
				activeDrag = { input = input, setFromY = setFromY, release = release, name = s.Name }
				tween(iconScale, 0.12, { Scale = 1.25 })
				tween(pctScale, 0.12, { Scale = 1.2 })
				setFromY(input.Position.Y)
			end
		end)

		local DOT_Y = 0.778
		local DOT_POS = UDim2.fromScale(s.X, DOT_Y)
		local HOP_HEIGHT = DOT_HOP_HEIGHT
		local hopId, hopTween = 0, nil

		local function jump()
			hopId = hopId + 1
			local id = hopId
			if hopTween then
				hopTween:Cancel()
			end
			hopTween = tween(dot, DOT_HOP_UP_TIME, { Position = UDim2.fromScale(s.X, DOT_Y - HOP_HEIGHT) }, Enum.EasingStyle.Quad)
			hopTween.Completed:Once(function(state)
				if id == hopId and state == Enum.PlaybackState.Completed then
					hopTween = tween(dot, DOT_HOP_DOWN_TIME, { Position = DOT_POS }, Enum.EasingStyle.Bounce)
				end
			end)
		end

		dot.Activated:Connect(function()
			enabled = not enabled
			if LOCK_SLIDER_WHEN_OFF and not enabled and activeDrag and activeDrag.name == s.Name then
				local held = activeDrag
				activeDrag = nil
				held.release()
			end
			jump()
			paint()
			callHook("OnSlider", s.Name, value(), enabled)
		end)
		pressFx(dot)
	end

	keepConn(UserInputService.InputChanged:Connect(function(input)
		if activeDrag and (input == activeDrag.input or input.UserInputType == Enum.UserInputType.MouseMovement) then
			activeDrag.setFromY(input.Position.Y)
		end
	end))
	keepConn(UserInputService.InputEnded:Connect(function(input)
		if activeDrag and (input == activeDrag.input or input.UserInputType == Enum.UserInputType.MouseButton1) then
			local finished = activeDrag
			activeDrag = nil
			if finished.release then
				finished.release()
			end
		end
	end))

	local hubTile = panel("ArceusHubPanelBackground", UDim2.fromScale(0.421, 0.15), UDim2.fromScale(0.159, 0.2), 0.28, homePage)
	new("UIGradient", {
		Name = "HubGradient",
		Rotation = 0,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(135, 138, 155)),
		}),
		Parent = hubTile,
	})
	local hubInner = new("Frame", {
		Name = "HubInner",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Parent = hubTile,
	}, {
		new("UIScale", { Name = "PressScale" }),
	})
	new("ImageLabel", {
		Name = "HubLogo",
		Image = A.HubIcon,
		ScaleType = Enum.ScaleType.Fit,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, Theme.HUB_TILE.LogoY),
		Size = UDim2.fromScale(Theme.HUB_TILE.LogoW, Theme.HUB_TILE.LogoH),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Parent = hubInner,
	})
	label({
		Name = "HubName",
		Text = "Arceus Hub",
		FontFace = FONT.Title,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, Theme.HUB_TILE.NameY),
		Size = UDim2.fromScale(0.86, 0.2),
		Parent = hubInner,
	})
	local hubTap = new("TextButton", {
		Name = "HubTap",
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 5,
		Parent = hubTile,
	})
	local hubScale = hubInner:FindFirstChild("PressScale")
	hubTap.InputBegan:Connect(function(input)
		if isTap(input) then
			tween(hubScale, 0.08, { Scale = 0.92 })
		end
	end)
	hubTap.InputEnded:Connect(function(input)
		if isTap(input) then
			tween(hubScale, 0.15, { Scale = 1 }, Enum.EasingStyle.Back)
		end
	end)
	hubTap.Activated:Connect(function()
		callHook("OnTab", "Extensions")
	end)

	homeRefs.profile = profile
	homeRefs.hubTile = hubTile
	homeRefs.best = best
	homeRefs.sliders = sliderPanel
end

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
		if not alive then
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
	local BLUE = gradient("#449EF8", "#73A5F4", "#3894FF", "#2A87FF")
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

local openInstantCode
do
	local TITLE_TEXT = "Instant code with Arcy"
	local PLACEHOLDER = "Walkspeed script..."
	local WINDOW_KEEP = 0
	local UNIT = 6 / 720
	local TITLE_COLORS = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 0, 0)),
		ColorSequenceKeypoint.new(0.4, Color3.fromRGB(255, 56, 105)),
		ColorSequenceKeypoint.new(0.7, Color3.fromRGB(244, 115, 236)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(21, 166, 254)),
	})
	local INFO_COLORS = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromHex("#449EF8")),
		ColorSequenceKeypoint.new(0.33, Color3.fromHex("#73A5F4")),
		ColorSequenceKeypoint.new(0.66, Color3.fromHex("#3894FF")),
		ColorSequenceKeypoint.new(1, Color3.fromHex("#2A87FF")),
	})
	local WHITE = Color3.new(1, 1, 1)
	local CENTER = Vector2.new(0.5, 0.5)

	local isOpen = false

	local function collectWindow()
		local list = {}
		local function add(inst, prop)
			list[#list + 1] = { inst, prop, inst[prop] }
		end
		add(main, "BackgroundTransparency")
		for _, d in ipairs(main:GetDescendants()) do
			if d.Parent and d.Parent.Name == "IconStroke" then
			elseif d:IsA("GuiObject") then
				add(d, "BackgroundTransparency")
				if d:IsA("ImageLabel") or d:IsA("ImageButton") then
					add(d, "ImageTransparency")
				elseif d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox") then
					add(d, "TextTransparency")
				end
			elseif d:IsA("UIStroke") then
				add(d, "Transparency")
			end
		end
		return list
	end

	local function setFade(list, k)
		for i = 1, #list do
			local e = list[i]
			local o = e[3]
			e[1][e[2]] = o + ((1 - (1 - o) * WINDOW_KEEP) - o) * k
		end
	end

	openInstantCode = function(opts)
		if isOpen or not alive or not main.Visible then
			return
		end
		opts = opts or {}
		isOpen = true
		main:SetAttribute("ArcyInstantOpen", true)

		local closing = false
		local glowLoop
		local fade = { list = collectWindow(), k = 0, conn = nil }

		local function fadeWindowTo(target, duration, onDone)
			if fade.conn then
				fade.conn:Disconnect()
			end
			local from, t0 = fade.k, os.clock()
			fade.conn = RunService.Heartbeat:Connect(function()
				local a = math.clamp((os.clock() - t0) / duration, 0, 1)
				local s = a * a * (3 - 2 * a)
				fade.k = from + (target - from) * s
				pcall(setFade, fade.list, fade.k)
				if a >= 1 then
					if fade.conn then
						fade.conn:Disconnect()
						fade.conn = nil
					end
					if onDone then
						onDone()
					end
				end
			end)
		end

		local function unit()
			local s = gui.AbsoluteSize
			return math.max(4, math.min(s.X, s.Y) * UNIT)
		end
		local u = unit()

		local overlay = new("Frame", {
			Name = "InstantCodeOverlay",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Active = true,
			ZIndex = 200,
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
			Text = opts.title or TITLE_TEXT,
			FontFace = FONT.Title,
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
			new("UIGradient", { Color = opts.style == "info" and INFO_COLORS or TITLE_COLORS, Rotation = 210 }),
		})

		local box = new("TextBox", {
			Name = "PromptBox",
			Text = opts.text or "",
			PlaceholderText = opts.placeholder or PLACEHOLDER,
			PlaceholderColor3 = Color3.fromRGB(225, 225, 225),
			ClearTextOnFocus = false,
			TextTruncate = Enum.TextTruncate.AtEnd,
			FontFace = FONT.Title,
			TextColor3 = WHITE,
			TextSize = u * 4,
			TextTransparency = 1,
			AnchorPoint = CENTER,
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Parent = nil,
		})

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
		})
		box.Parent = pill

		local isInfo = opts.style == "info"
		local glow = new("ImageLabel", {
			Name = "PromptGlow",
			Image = isInfo and A.ToastGlow or A.AIPromptGlow,
			ImageTransparency = 1,
			ScaleType = Enum.ScaleType.Stretch,
			AnchorPoint = Vector2.new(0.5, 0),
			Size = UDim2.fromScale(0.85 * (isInfo and 1.4 or 1.96), 0.115 * 4),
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
			box.TextSize = nu * 4
		end)

		local function close(text)
			if closing then
				return
			end
			closing = true
			homeRefs.finishInstantReasoning = nil
			sizeConn:Disconnect()
			main.Visible = true
			pcall(function()
				box:ReleaseFocus()
			end)
			if glowLoop then
				glowLoop:Cancel()
				glowLoop = nil
			end
			tween(shade, 0.25, { BackgroundTransparency = 1 })
			tween(title, 0.25, { TextTransparency = 1 })
			tween(pill, 0.25, { BackgroundTransparency = 1 })
			tween(box, 0.25, { TextTransparency = 1 })
			tween(glow, 0.25, { ImageTransparency = 1 })
			local prompt = string.match(text or "", "^%s*(.-)%s*$") or ""
			fadeWindowTo(0, 0.3, function()
				for _, e in ipairs(fade.list) do
					pcall(function()
						e[1][e[2]] = e[3]
					end)
				end
				main:SetAttribute("ArcyInstantOpen", nil)
				overlay:Destroy()
				isOpen = false
				if (prompt ~= "" or opts.allowEmpty) and opts.onSubmit and alive then
					local ok, err = pcall(opts.onSubmit, prompt)
					if not ok then
						logWarn(
							"The prompt's onSubmit raised an error: " .. tostring(err),
							"the code behind this prompt failed",
							"check the function passed as onSubmit - the UI itself keeps working"
						)
					end
				end
			end)
			if prompt ~= "" and not opts.onSubmit then
				glowWindow()
				callHook("OnAI", prompt)
			end
		end

		local reasoning = false
		local reasoningAt = 0
		local function beginReasoning(prompt)
			reasoning = true
			reasoningAt = os.clock()
			pcall(function()
				box:ReleaseFocus()
			end)
			box.TextEditable = false
			local word = type(opts.reasoning) == "string" and opts.reasoning or "Reasoning"
			box.Text = word .. "..."
			task.spawn(function()
				local n = 0
				while reasoning and not closing and box.Parent do
					task.wait(0.35)
					if closing or not box.Parent then
						break
					end
					n = n % 3 + 1
					box.Text = word .. string.rep(".", n)
				end
			end)
			local function finishNow()
				if closing then
					return
				end
				pcall(glowWindow)
				close("")
			end
			homeRefs.finishInstantReasoning = finishNow
			task.delay(180, function()
				if homeRefs.finishInstantReasoning == finishNow then
					finishNow()
				end
			end)
			callHook("OnAI", prompt)
		end

		local function submit()
			if closing then
				return
			end
			if reasoning then
				if os.clock() - reasoningAt > 0.6 then
					close("")
				end
				return
			end
			local prompt = string.match(box.Text, "^%s*(.-)%s*$") or ""
			if opts.reasoning and not opts.onSubmit and prompt ~= "" then
				beginReasoning(prompt)
			else
				close(box.Text)
			end
		end

		box.FocusLost:Once(submit)
		dismiss.Activated:Connect(submit)

		if opts.hideGui then
			fade.k = 1
			pcall(setFade, fade.list, 1)
			main.Visible = false
		else
			fadeWindowTo(1, 0.35, function()
				if not closing then
					main.Visible = false
				end
			end)
		end
		tween(shade, 0.35, { BackgroundTransparency = 0 })
		tween(title, 0.4, { TextTransparency = 0 })
		tween(title, 0.5, { Position = UDim2.fromScale(0.5, 0.1) }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		tween(pill, 0.4, { BackgroundTransparency = 0.8 })
		tween(box, 0.4, { TextTransparency = 0 })
		tween(glow, 0.4, { ImageTransparency = 0 }).Completed:Once(function()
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
			if not closing and box.Parent then
				pcall(function()
					box:CaptureFocus()
				end)
			end
		end)
	end
end

local cloudRefs = {}

do
	local function buildCloudPage()
		local HttpService = game:GetService("HttpService")

		local BASE_URL = "https://scriptblox.com"
		local CACHE_DIR = "ArcyScripts/cache"
		local FAV_FILE = "ArcyScripts/_cloudfavs.json"
		local COLUMNS = 3
		local CARD_RATIO = 9 / 16
		local BAR_PER_PAGE = 12
		local GRID_PER_PAGE = 20
		local MORE_MARGIN = 0.8
		local CACHE_SECONDS = 120
		local IMAGE_WORKERS = 3
		local THUMB_TRIM = { left = 0.08, top = 0.09, right = 0.08, bottom = 0.14 }
		local FLOW = {
			[0] = { h = 1, x = 0, z = 3, dark = 0, fade = 0 },
			{ h = 0.8, x = 0.65, z = 2, dark = 1 / 3, fade = 1 / 3 },
			{ h = 0.6, x = 1, z = 1, dark = 2 / 3, fade = 2 / 3 },
			{ h = 0.4, x = 3, z = 1, dark = 2 / 3, fade = 2 / 3 },
		}
		local FLOW_TIME = 0.25
		local POWERED_COLOR = Color3.fromHex("#8C7DFF")
		local SERVER_POWERED_COLOR = Color3.fromRGB(220, 220, 220)
		local SERVER_SIDE_DEMO = false
		local DIM_TEXT = Color3.fromRGB(190, 190, 190)
		local STAR_YELLOW = Color3.fromRGB(253, 196, 27)
		local PLACEHOLDER_TINTS = {
			Color3.fromRGB(255, 0, 0),
			Color3.fromRGB(255, 56, 105),
			Color3.fromRGB(244, 115, 236),
			Color3.fromRGB(21, 166, 254),
			Color3.fromRGB(255, 56, 105),
		}

		local SPECS = {
			popular = { mode = "free", verified = 1, patched = 0, sortBy = "views", order = "desc" },
			newest = { mode = "free", verified = 1, patched = 0, sortBy = "createdAt", order = "desc" },
			all = { patched = 0, sortBy = "views" },
			verified = { verified = 1, patched = 0, sortBy = "views" },
			suggested = { verified = 1, patched = 0, universal = 0, sortBy = "views" },
		}
		local SPEC_PARAMS = { "mode", "verified", "universal", "patched", "sortBy", "order" }

		local function pick(...)
			for _, getter in ipairs({ ... }) do
				local ok, fn = pcall(getter)
				if ok and type(fn) == "function" then
					return fn
				end
			end
			return nil
		end

		local requestFn = pick(
			function() return request end,
			function() return http_request end,
			function() return syn.request end,
			function() return http.request end,
			function() return fluxus.request end
		)
		local writeFn = pick(function() return writefile end)
		local readFn = pick(function() return readfile end)
		local isFileFn = pick(function() return isfile end)
		local makeFolderFn = pick(function() return makefolder end)
		local isFolderFn = pick(function() return isfolder end)
		local assetFn = pick(function() return getcustomasset end, function() return getsynasset end)

		local function ensureFolders()
			if not (makeFolderFn and isFolderFn) then
				return
			end
			for _, dir in ipairs({ "ArcyScripts", CACHE_DIR }) do
				local ok, exists = pcall(isFolderFn, dir)
				if ok and not exists then
					pcall(makeFolderFn, dir)
				end
			end
		end

		local function httpGet(url)
			local reason = "no HTTP function is available here"
			if requestFn then
				local ok, res = pcall(requestFn, { Url = url, Method = "GET", Headers = { ["Accept"] = "application/json" } })
				if ok and type(res) == "table" then
					local code = tonumber(res.StatusCode or res.Status)
					if type(res.Body) == "string" and (code == nil or (code >= 200 and code < 300)) then
						return res.Body
					end
					reason = "HTTP " .. tostring(code or res.StatusMessage or "error")
				elseif not ok then
					reason = tostring(res)
				end
			end
			local okG, bodyG = pcall(function()
				return game:HttpGet(url)
			end)
			if okG and type(bodyG) == "string" then
				return bodyG
			end
			local okS, bodyS = pcall(function()
				return HttpService:GetAsync(url)
			end)
			if okS and type(bodyS) == "string" then
				return bodyS
			end
			return nil, reason
		end

		local fetchCache = {}
		local function fetchResult(url)
			local cached = fetchCache[url]
			if cached and os.clock() - cached.at < CACHE_SECONDS then
				return cached.result
			end
			local lastError = "no answer"
			for attempt = 1, 3 do
				local body, err = httpGet(url)
				if body then
					local ok, data = pcall(function()
						return HttpService:JSONDecode(body)
					end)
					if ok and type(data) == "table" and type(data.result) == "table" then
						fetchCache[url] = { at = os.clock(), result = data.result }
						return data.result
					end
					lastError = "ScriptBlox answered with something unexpected"
				else
					lastError = err or lastError
				end
				if attempt < 3 then
					task.wait(1)
				end
			end
			return nil, lastError
		end

		local function buildUrl(spec, search, page, perPage)
			if spec == "trending" then
				return BASE_URL .. "/api/script/trending"
			end
			local url = BASE_URL .. "/api/script/"
			if search ~= "" then
				url = url .. "search?q=" .. HttpService:UrlEncode(search) .. "&"
			else
				url = url .. "fetch?"
			end
			url = url .. "page=" .. tostring(page) .. "&max=" .. tostring(perPage)
			local params = SPECS[spec] or {}
			for _, key in ipairs(SPEC_PARAMS) do
				if params[key] ~= nil then
					url = url .. "&" .. key .. "=" .. tostring(params[key])
				end
			end
			return url
		end

		local function imageInfo(path)
			if type(path) ~= "string" or path == "" then
				return nil
			end
			local url, ext
			local lower = string.lower(path)
			if string.sub(path, 1, 8) == "/images/" then
				url = BASE_URL .. path
			elseif string.sub(path, 1, #BASE_URL + 8) == BASE_URL .. "/images/" then
				url = path
			elseif string.find(path, "^https://t[%w]*%.rbxcdn%.com/") then
				url = path
				if string.find(path, "/Png") then
					ext = "png"
				elseif string.find(path, "/Jpeg") then
					ext = "jpg"
				elseif string.find(path, "/Webp") then
					url = (string.gsub(path, "/Webp", "/Png", 1))
					ext = "png"
				else
					return nil
				end
			else
				return nil
			end
			if not ext then
				if string.sub(lower, -4) == ".png" then
					ext = "png"
				elseif string.sub(lower, -4) == ".jpg" or string.sub(lower, -5) == ".jpeg" then
					ext = "jpg"
				else
					return nil
				end
			end
			local clean = string.gsub(url, "^https?://", "")
			clean = string.gsub(clean, "[^%w_%-]", "_")
			if #clean > 90 then
				clean = string.sub(clean, -90)
			end
			return url, clean .. "." .. ext, ext
		end

		local function pickImage(scr)
			local url, name, ext = imageInfo(scr.image)
			if not url and not scr.isUniversal and type(scr.game) == "table" then
				url, name, ext = imageInfo(scr.game.imageUrl)
			end
			return url, name, ext
		end

		local function normalize(scr)
			if type(scr) ~= "table" then
				return nil
			end
			local slug = scr.slug or scr._id
			if type(slug) ~= "string" or slug == "" then
				return nil
			end
			local gm = type(scr.game) == "table" and scr.game or {}
			local imageUrl, imageName, imageExt = pickImage(scr)
			return {
				slug = slug,
				title = tostring(scr.title or "Script"),
				gameName = gm.name,
				gameId = gm.gameId,
				universal = scr.isUniversal == true,
				verified = scr.verified == true,
				key = scr.key == true,
				patched = scr.isPatched == true,
				views = scr.views,
				scriptType = scr.scriptType,
				createdAt = scr.createdAt,
				imageUrl = imageUrl,
				imageName = imageName,
				imageExt = imageExt,
				script = scr.script,
			}
		end

		local function describe(data)
			if data.universal then
				return "Universal Script 📌"
			end
			return data.gameName or "Unknown game"
		end

		local function tintFor(slug)
			local sum = 0
			for i = 1, #slug do
				sum = (sum * 31 + string.byte(slug, i)) % 100003
			end
			return PLACEHOLDER_TINTS[sum % #PLACEHOLDER_TINTS + 1]
		end

		local function placeholderColor(slug)
			return tintFor(slug):Lerp(Color3.new(0, 0, 0), 0.72)
		end

		local MarketplaceService = game:GetService("MarketplaceService")
		local gameIcons = {}
		local function gameIconFor(gameId)
			gameId = tonumber(gameId)
			if not gameId or gameId <= 0 then
				return nil
			end
			if gameIcons[gameId] ~= nil then
				return gameIcons[gameId] or nil
			end
			local ok, info = pcall(function()
				return MarketplaceService:GetProductInfo(gameId)
			end)
			local icon = ok and type(info) == "table" and tonumber(info.IconImageAssetId)
			gameIcons[gameId] = (icon and icon > 0) and ("rbxassetid://" .. tostring(icon)) or false
			return gameIcons[gameId] or nil
		end

		local function looksLikeImage(body, ext)
			if type(body) ~= "string" or #body < 100 then
				return false
			end
			if ext == "png" then
				return string.sub(body, 1, 4) == "\137PNG"
			end
			return string.sub(body, 1, 2) == "\255\216"
		end

		local function readImageSize(body, ext)
			if type(body) ~= "string" then
				return nil
			end
			local function u16(i)
				return string.byte(body, i) * 256 + string.byte(body, i + 1)
			end
			if ext == "png" then
				if #body < 24 then
					return nil
				end
				return u16(17) * 65536 + u16(19), u16(21) * 65536 + u16(23)
			end
			local i, n = 3, #body
			while i < n - 9 do
				if string.byte(body, i) ~= 255 then
					i = i + 1
				else
					local marker = string.byte(body, i + 1)
					if marker == 255 then
						i = i + 1
					elseif marker == 216 or marker == 1 or (marker >= 208 and marker <= 215) then
						i = i + 2
					elseif marker >= 192 and marker <= 207 and marker ~= 196 and marker ~= 200 and marker ~= 204 then
						return u16(i + 7), u16(i + 5)
					else
						i = i + 2 + u16(i + 2)
					end
				end
			end
			return nil
		end

		local imageDims = {}

		local function applyTrim(inst, url)
			local dims = url and imageDims[url]
			local t = THUMB_TRIM
			if dims and url and string.sub(url, 1, #BASE_URL + 8) == BASE_URL .. "/images/" and (t.left + t.top + t.right + t.bottom) > 0 then
				local x0, y0 = math.floor(dims.X * t.left), math.floor(dims.Y * t.top)
				local w = dims.X - x0 - math.floor(dims.X * t.right)
				local h = dims.Y - y0 - math.floor(dims.Y * t.bottom)
				if w > 8 and h > 8 then
					inst.ImageRectOffset = Vector2.new(x0, y0)
					inst.ImageRectSize = Vector2.new(w, h)
					return
				end
			end
			inst.ImageRectOffset = Vector2.new(0, 0)
			inst.ImageRectSize = Vector2.new(0, 0)
		end

		local imageAssets = {}
		local function loadAsset(url, name, ext)
			if imageAssets[url] then
				return imageAssets[url]
			end
			if not (writeFn and assetFn) then
				return nil
			end
			local path = CACHE_DIR .. "/" .. name
			local have = false
			if isFileFn then
				local ok, exists = pcall(isFileFn, path)
				have = ok and exists == true
			end
			if not have then
				local body = httpGet(url)
				if not looksLikeImage(body, ext) then
					return nil
				end
				ensureFolders()
				if not pcall(writeFn, path, body) then
					return nil
				end
				local okS, w, h = pcall(readImageSize, body, ext)
				if okS and w and h and w > 0 and h > 0 then
					imageDims[url] = Vector2.new(w, h)
				end
			elseif readFn and not imageDims[url] then
				local okR, body = pcall(readFn, path)
				if okR then
					local okS, w, h = pcall(readImageSize, body, ext)
					if okS and w and h and w > 0 and h > 0 then
						imageDims[url] = Vector2.new(w, h)
					end
				end
			end
			local ok, asset = pcall(assetFn, path)
			if ok and type(asset) == "string" and asset ~= "" then
				imageAssets[url] = asset
				return asset
			end
			return nil
		end

		local function showPicture(card, asset, url)
			if not (alive and card.Parent) then
				return
			end
			card.Image = asset
			applyTrim(card, url)
			card.ImageColor3 = Color3.new(1, 1, 1)
			card.ScaleType = Enum.ScaleType.Crop
			card.BackgroundColor3 = Color3.fromRGB(35, 35, 35)
			card.BackgroundTransparency = card:GetAttribute("Flow") and 0 or 0.5
			local deer = card:FindFirstChild("Placeholder")
			if deer then
				deer:Destroy()
			end
		end

		local imageQueue, imageBusy = {}, 0
		local function pumpImages()
			while imageBusy < IMAGE_WORKERS and #imageQueue > 0 do
				local job = table.remove(imageQueue, 1)
				if job.card.Parent then
					imageBusy = imageBusy + 1
					task.spawn(function()
						local asset
						local usedUrl
						local data = job.data
						if data.imageUrl then
							local ok, res = pcall(loadAsset, data.imageUrl, data.imageName, data.imageExt)
							asset = ok and res or nil
							if not asset and writeFn and assetFn and alive and job.card.Parent then
								task.wait(1.5)
								local ok2, res2 = pcall(loadAsset, data.imageUrl, data.imageName, data.imageExt)
								asset = ok2 and res2 or nil
							end
							if asset then
								usedUrl = data.imageUrl
							end
						end
						if not asset and not data.universal and alive and job.card.Parent then
							asset = gameIconFor(data.gameId)
						end
						imageBusy = imageBusy - 1
						if asset then
							showPicture(job.card, asset, usedUrl)
						end
						pumpImages()
					end)
				end
			end
		end

		local function queueImage(card, data)
			if not data.imageUrl then
				if not data.universal and data.gameId then
					imageQueue[#imageQueue + 1] = { card = card, data = data }
					pumpImages()
				end
				return
			end
			local cached = imageAssets[data.imageUrl]
			if cached then
				showPicture(card, cached, data.imageUrl)
				return
			end
			imageQueue[#imageQueue + 1] = { card = card, data = data }
			pumpImages()
		end

		local favs = {}
		do
			if readFn and isFileFn then
				local okF, exists = pcall(isFileFn, FAV_FILE)
				if okF and exists then
					local okR, raw = pcall(readFn, FAV_FILE)
					if okR and type(raw) == "string" and raw ~= "" then
						local okJ, data = pcall(function()
							return HttpService:JSONDecode(raw)
						end)
						if okJ and type(data) == "table" and type(data.favs) == "table" then
							for slug, meta in pairs(data.favs) do
								if type(slug) == "string" and type(meta) == "table" then
									favs[slug] = meta
								end
							end
						end
					end
				end
			end
		end

		local function saveFavs()
			if not writeFn then
				return
			end
			pcall(function()
				ensureFolders()
				writeFn(FAV_FILE, HttpService:JSONEncode({ favs = favs }))
			end)
		end

		local function favList(search)
			local out, q = {}, string.lower(search or "")
			for _, meta in pairs(favs) do
				if q == "" or string.find(string.lower(meta.title or ""), q, 1, true) then
					out[#out + 1] = meta
				end
			end
			table.sort(out, function(a, b)
				return (a.favTime or 0) > (b.favTime or 0)
			end)
			return out
		end

		local function unscaledSize(guiObject)
			return guiObject.AbsoluteSize / math.max(popScale.Scale, 0.05)
		end

		local layout, refreshStatus, checkMore, toggleFav, openScriptCard

		local bridge = homeRefs.bridge
		local HOME_BEST_COUNT = 8

		local BEST_SOURCES = { "popular", "verified", "all", "trending" }

		bridge.getBest = function()
			local out, seen = {}, {}
			local lastReason, gotAnswer = nil, false

			for _, spec in ipairs(BEST_SOURCES) do
				if #out >= HOME_BEST_COUNT then
					break
				end
				local result, reason = fetchResult(buildUrl(spec, "", 1, HOME_BEST_COUNT * 2))
				if result and type(result.scripts) == "table" then
					gotAnswer = true
					for _, scr in ipairs(result.scripts) do
						if type(scr) == "table" and not scr.isPatched then
							local data = normalize(scr)
							if data and not seen[data.slug] then
								seen[data.slug] = true
								out[#out + 1] = data
								if #out >= HOME_BEST_COUNT then
									break
								end
							end
						end
					end
				else
					lastReason = reason
				end
			end

			if #out == 0 and not gotAnswer then
				return nil, nil, lastReason or "no answer"
			end
			return out, nil
		end

		bridge.describe = describe
		bridge.placeholderColor = placeholderColor
		bridge.tintFor = tintFor
		bridge.queueImage = queueImage
		bridge.isFav = function(slug)
			return favs[slug] ~= nil
		end
		bridge.toggleFav = function(data)
			if toggleFav then
				toggleFav(data)
			end
		end
		bridge.openCard = function(data)
			if not openScriptCard then
				return
			end
			local okCard, errCard = pcall(openScriptCard, data)
			if not okCard then
				logWarn(
					"The script card failed to open: " .. tostring(errCard),
					"an asset id or a piece of the window it uses was renamed or removed",
					"the Home page keeps working - check the SCRIPT CARD section"
				)
				navBtn.Visible = true
			end
		end

		local page = new("Frame", {
			Name = "ScriptHub",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Visible = false,
			Parent = content,
		})

		local pill = new("Frame", {
			Name = "ScriptsSwitch",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.08, 0.065),
			Size = UDim2.fromScale(0.22, 0.085),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 0.85,
			BorderSizePixel = 0,
			Parent = page,
		}, {
			corner(0.5),
			new("UIPadding", {
				PaddingLeft = UDim.new(0.1, 0),
				PaddingRight = UDim.new(0.1, 0),
				PaddingTop = UDim.new(0.05, 0),
				PaddingBottom = UDim.new(0.05, 0),
			}),
		})
		local pillButton = new("TextButton", {
			Name = "ScriptsSwitchButton",
			Text = "CloudScripts ☁️",
			FontFace = FONT.Heading,
			TextColor3 = TEXT,
			TextScaled = true,
			AutoButtonColor = false,
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Parent = pill,
		})
		pressFx(pillButton)

		local scroll = new("ScrollingFrame", {
			Name = "ScriptHubScroll",
			Position = UDim2.fromScale(0, 0.14),
			Size = UDim2.fromScale(1, 0.835),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			AutomaticCanvasSize = Enum.AutomaticSize.None,
			CanvasSize = UDim2.fromOffset(0, 0),
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = PRIMARY,
			ScrollBarImageTransparency = 0.25,
			ClipsDescendants = true,
			Parent = page,
		})

		local inner = new("Frame", {
			Name = "Content",
			BackgroundTransparency = 1,
			Parent = scroll,
		})

		local lets = label({
			Name = "LetsExplore",
			Text = "Let's explore",
			FontFace = FONT.Description,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = inner,
		})
		local title = label({
			Name = "ScriptHubHeader",
			Text = "Best Scripts",
			FontFace = FONT.Black,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = inner,
		})
		local logo = new("ImageLabel", {
			Name = "ScriptBloxLogo",
			Image = A.ScriptBloxLogo,
			ScaleType = Enum.ScaleType.Fit,
			AnchorPoint = Vector2.new(1, 0),
			BackgroundTransparency = 1,
			Parent = inner,
		})
		local powered = label({
			Name = "PoweredByText",
			Text = "Powered by:",
			FontFace = FONT.Heading,
			TextColor3 = POWERED_COLOR,
			TextXAlignment = Enum.TextXAlignment.Right,
			AnchorPoint = Vector2.new(1, 0.5),
			Parent = inner,
		})
		local search = new("TextBox", {
			Name = "CloudSearchBox",
			Text = "",
			PlaceholderText = "Search...",
			PlaceholderColor3 = Color3.fromRGB(150, 150, 150),
			FontFace = FONT.Heading,
			TextColor3 = TEXT,
			TextXAlignment = Enum.TextXAlignment.Left,
			ClearTextOnFocus = false,
			TextEditable = false,
			ClipsDescendants = true,
			AnchorPoint = Vector2.new(1, 0),
			BackgroundColor3 = Color3.fromRGB(28, 28, 30),
			BackgroundTransparency = 0.35,
			BorderSizePixel = 0,
			Parent = inner,
		}, {
			corner(0.5),
			new("UIPadding", { PaddingLeft = UDim.new(0.07, 0), PaddingRight = UDim.new(0.05, 0) }),
		})
		do
			local tap = new("TextButton", {
				Name = "CloudSearchTap",
				Text = "",
				AutoButtonColor = false,
				AnchorPoint = search.AnchorPoint,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				ZIndex = (search.ZIndex or 1) + 5,
				Parent = inner,
			})
			local function syncTap()
				tap.Position = search.Position
				tap.Size = search.Size
			end
			search:GetPropertyChangedSignal("Position"):Connect(syncTap)
			search:GetPropertyChangedSignal("Size"):Connect(syncTap)
			syncTap()
		end

		local function makeFilters(name, options, rightAligned, onSelect)
			local row = new("Frame", { Name = name, BackgroundTransparency = 1, Parent = inner })
			local rowList = new("UIListLayout", {
				FillDirection = Enum.FillDirection.Horizontal,
				HorizontalAlignment = rightAligned and Enum.HorizontalAlignment.Right or Enum.HorizontalAlignment.Left,
				VerticalAlignment = Enum.VerticalAlignment.Center,
				SortOrder = Enum.SortOrder.LayoutOrder,
				Padding = UDim.new(0, 8),
				Parent = row,
			})
			local group = { row = row, list = rowList, buttons = {}, current = nil, texts = {} }
			function group.select(key, silent)
				if group.current == key then
					return
				end
				group.current = key
				for _, entry in pairs(group.buttons) do
					local on = entry.key == key
					entry.button.FontFace = on and FONT.Title or FONT.Body
					tween(entry.button, 0.2, { TextColor3 = on and TEXT or DIM_TEXT })
					tween(entry.dot, 0.25, { ImageTransparency = on and 0 or 1 })
				end
				if not silent then
					onSelect(key, group.texts[key])
				end
			end
			for i, option in ipairs(options) do
				group.texts[option.key] = option.text
				local button = new("TextButton", {
					Name = "Filter_" .. option.key,
					Text = option.text,
					FontFace = FONT.Body,
					TextColor3 = DIM_TEXT,
					TextScaled = true,
					AutoButtonColor = false,
					Size = UDim2.fromOffset(32, 16),
					BackgroundTransparency = 1,
					LayoutOrder = i,
					Parent = row,
				}, {
					new("UIPadding", { Name = "TextArea", PaddingTop = UDim.new(0.25, 0), PaddingBottom = UDim.new(0.25, 0) }),
				})
				local dot = new("ImageLabel", {
					Name = "Dot",
					Image = "rbxassetid://71605317317599",
					ImageColor3 = PRIMARY,
					ImageTransparency = 1,
					ScaleType = Enum.ScaleType.Fit,
					AnchorPoint = Vector2.new(0.5, 0),
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					Size = UDim2.fromOffset(32, 32),
					Position = UDim2.fromScale(0.5, 0.5),
					Parent = button,
				})
				group.buttons[option.key] = { key = option.key, button = button, dot = dot }
				button.Activated:Connect(function()
					group.select(option.key, false)
				end)
			end
			return group
		end

		local barSpec, gridSpec = "popular", "all"
		local scriptMode = "cloud"
		local serverPage, resetServerMemo
		local serverSort, serverSearch = "popular", ""
		local resetSearch
		local loaded = false

		local barFeed, gridFeed
		local arrangeBar
		local topFilters = makeFilters("BarFilter", {
			{ key = "popular", text = "Popular" },
			{ key = "newest", text = "Newest" },
			{ key = "trending", text = "Trending" },
		}, false, function(key)
			if scriptMode == "server" then
				serverSort = key
				if loaded then
					resetServerMemo()
					barFeed.reset("server")
					gridFeed.reset("server")
				end
				return
			end
			barSpec = key
			if loaded then
				barFeed.reset(key)
			end
		end)

		local bar = new("Frame", {
			Name = "CloudBestScriptsBar",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ClipsDescendants = true,
			Parent = inner,
		})
		local barStatus = new("TextButton", {
			Name = "CloudBestScriptsStatus",
			Text = "",
			FontFace = FONT.Heading,
			TextColor3 = DIM_TEXT,
			TextSize = 14,
			AutoButtonColor = false,
			BackgroundTransparency = 1,
			Visible = false,
			Parent = inner,
		})

		local subtitle = label({
			Name = "GridSubtitle",
			Text = "Explore categories",
			FontFace = FONT.Description,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = inner,
		})
		local allLabel = label({
			Name = "GridFilterText",
			Text = "All",
			FontFace = FONT.Black,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = inner,
		})
		local gridFilters = makeFilters("GridFilter", {
			{ key = "all", text = "All" },
			{ key = "verified", text = "Verified" },
			{ key = "suggested", text = "Suggested" },
			{ key = "favs", text = "Favourites" },
		}, true, function(key, text)
			gridSpec = key
			allLabel.Text = text or key
			if loaded then
				gridFeed.reset(key)
			end
		end)

		local gridHolder = new("Frame", {
			Name = "ScriptsGrid",
			BackgroundTransparency = 1,
			Parent = inner,
		})
		local gridLayout = new("UIGridLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Left,
			VerticalAlignment = Enum.VerticalAlignment.Top,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Parent = gridHolder,
		})
		local footer = new("TextButton", {
			Name = "ScriptsFooter",
			Text = "",
			FontFace = FONT.Heading,
			TextColor3 = DIM_TEXT,
			TextSize = 14,
			AutoButtonColor = false,
			BackgroundTransparency = 1,
			Parent = inner,
		})

		local cardInfo = setmetatable({}, { __mode = "k" })

		local function makeCard(feed, data, index)
			local pop = new("UIScale", { Scale = 0.9 })
			local card = new("ImageButton", {
				Name = "ScriptObj_" .. data.slug,
				Image = A.ScriptCard,
				ImageColor3 = tintFor(data.slug),
				ScaleType = Enum.ScaleType.Crop,
				AnchorPoint = feed.isBar and Vector2.new(0.5, 0.5) or Vector2.new(0, 0),
				AutoButtonColor = false,
				BackgroundColor3 = Color3.fromRGB(35, 35, 35),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				LayoutOrder = index,
				Parent = feed.container,
			}, {
				corner(0.2),
				new("UIGradient", {
					Rotation = 90,
					Color = ColorSequence.new({
						ColorSequenceKeypoint.new(0, Color3.fromHex("#404040")),
						ColorSequenceKeypoint.new(0.5, Color3.fromHex("#FFFFFF")),
						ColorSequenceKeypoint.new(1, Color3.fromHex("#404040")),
					}),
				}),
				new("Frame", {
					Name = "Shade",
					Size = UDim2.fromScale(1, 1),
					BackgroundColor3 = Color3.new(0, 0, 0),
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					Active = false,
				}, { corner(0.2) }),
				pop,
			})
			card:SetAttribute("Flow", feed.isBar == true)
			tween(pop, 0.35, { Scale = 1 }, Enum.EasingStyle.Back)

			card.InputBegan:Connect(function(input)
				if isTap(input) then
					tween(pop, 0.08, { Scale = 0.96 })
					if feed.beginSwipe then
						feed.beginSwipe(input)
					end
				end
			end)
			card.InputEnded:Connect(function(input)
				if isTap(input) then
					tween(pop, 0.12, { Scale = 1 })
				end
			end)

			local starButton = new("ImageButton", {
				Name = "FavsButton",
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.fromScale(0.97, 0.06),
				Size = UDim2.fromScale(0.15, 0.3),
				BackgroundTransparency = 1,
				ZIndex = 3,
				Parent = card,
			}, { ratio(1) })
			local starIcon = new("ImageLabel", {
				Name = "Star",
				Image = favs[data.slug] and A.StarOnIcon or A.StarIcon,
				ImageColor3 = STAR_YELLOW,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(0.62, 0.62),
				BackgroundTransparency = 1,
				ZIndex = 3,
				Parent = starButton,
			})
			cardInfo[card] = { slug = data.slug, icon = starIcon }
			starButton.Activated:Connect(function()
				toggleFav(data)
			end)

			local titleLabel = label({
				Name = "Title",
				Text = data.title,
				FontFace = FONT.Body,
				TextXAlignment = Enum.TextXAlignment.Left,
				AnchorPoint = Vector2.new(0.5, 1),
				Position = UDim2.fromScale(0.5, 0.8),
				Size = UDim2.fromScale(0.9, 0.2),
				Parent = card,
			})
			label({
				Name = "Description",
				Text = describe(data),
				FontFace = FONT.Description,
				TextColor3 = Color3.fromRGB(175, 175, 175),
				TextXAlignment = Enum.TextXAlignment.Left,
				Position = UDim2.fromScale(0, 1),
				Size = UDim2.fromScale(1, 0.6),
				Parent = titleLabel,
			})

			card.Activated:Connect(function()
				if feed.tapCard and not feed.tapCard(card) then
					return
				end
				callHook("OnCloudScript", data)
				if openScriptCard then
					local okCard, errCard = pcall(openScriptCard, data)
					if not okCard then
						logWarn(
							"The script card failed to open: " .. tostring(errCard),
							"an asset id or a piece of the window it uses was renamed or removed",
							"the Cloud Scripts page keeps working - check the SCRIPT CARD section"
						)
						navBtn.Visible = true
					end
				end
			end)

			queueImage(card, data)
			return card
		end

		local serverMemo = {}
		local serverTokens = {}
		local serverSession = HttpService:GenerateGUID(false)
		local serverSorts = {}
		resetServerMemo = function()
			serverMemo = {}
			serverTokens = {}
			serverSession = HttpService:GenerateGUID(false)
		end

		local DEMO_PLAYERS = { 66, 48, 31, 27, 22, 18, 12, 9, 4 }
		local SERVER_PER_PAGE = 24
		local SORT_WORDS = {
			popular = { "popular", "top playing", "playing now", "most played" },
			trending = { "trend", "up-and-coming", "up and coming", "rising" },
		}

		local function fmtId(n)
			return string.format("%.0f", n)
		end

		local function playersOf(item)
			for _, key in ipairs({ "playerCount", "playing", "players", "plrs", "ccu", "concurrentPlayers", "activePlayers" }) do
				local n = tonumber(item[key])
				if n and n == n and n >= 0 and n < 1e12 then
					return math.floor(n + 0.5)
				end
			end
			return nil
		end

		local function fmtPlayers(n)
			n = math.max(0, math.floor((tonumber(n) or 0) + 0.5))
			if n < 10000 then
				return tostring(n)
			end
			local value, suffix
			if n < 999950 then
				value, suffix = math.floor(n / 100 + 0.5) / 10, "K"
			else
				value, suffix = math.floor(n / 100000 + 0.5) / 10, "M"
			end
			return (value % 1 == 0 and string.format("%d", value) or string.format("%.1f", value)) .. suffix
		end

		local function getJson(url)
			local body, reason = httpGet(url)
			if not body then
				return nil, reason or "no answer"
			end
			local ok, data = pcall(function()
				return HttpService:JSONDecode(body)
			end)
			if ok and type(data) == "table" then
				return data
			end
			return nil, "Roblox answered with something unexpected"
		end

		local function pickSort(sorts, key, allowFirst)
			for _, word in ipairs(SORT_WORDS[key] or {}) do
				for _, s in ipairs(sorts) do
					if type(s) == "table" then
						local name = string.lower(tostring(s.sortDisplayName or s.displayName or s.name or s.sortId or ""))
						if string.find(name, word, 1, true) then
							return s
						end
					end
				end
			end
			if allowFirst then
				for _, s in ipairs(sorts) do
					if type(s) == "table" then
						return s
					end
				end
			end
			return nil
		end

		local function gamesFrom(items)
			local out = {}
			for _, item in ipairs(items or {}) do
				if type(item) == "table" and (item.contentType == nil or item.contentType == "Game") then
					local placeId = tonumber(item.rootPlaceId or item.placeId)
					local universeId = tonumber(item.universeId or item.contentId)
					if placeId or universeId then
						local count = playersOf(item)
						out[#out + 1] = {
							placeId = placeId,
							universeId = universeId,
							name = type(item.name) == "string" and item.name or nil,
							plrs = count or 0,
							plrsMissing = count == nil,
						}
					end
				end
			end
			return out
		end

		local function fillPlayers(list, onlyMissing)
			local ids, byId = {}, {}
			for _, g in ipairs(list) do
				if g.universeId and (not onlyMissing or g.plrsMissing) then
					local key = fmtId(g.universeId)
					if not byId[key] then
						byId[key] = {}
						ids[#ids + 1] = key
					end
					table.insert(byId[key], g)
				end
			end
			for first = 1, #ids, 50 do
				local chunk = {}
				for i = first, math.min(first + 49, #ids) do
					chunk[#chunk + 1] = ids[i]
				end
				local okReq, data = pcall(getJson, "https://games.roblox.com/v1/games?universeIds=" .. table.concat(chunk, ","))
				if okReq and type(data) == "table" and type(data.data) == "table" then
					for _, row in ipairs(data.data) do
						if type(row) == "table" then
							local live = tonumber(row.playing)
							local owners = live and live >= 0 and byId[fmtId(tonumber(row.id) or 0)]
							if owners then
								for _, g in ipairs(owners) do
									g.plrs = math.floor(live + 0.5)
									g.plrsMissing = false
								end
							end
						end
					end
				end
			end
		end

		local function nextTokenOf(data)
			if type(data.nextPageToken) == "string" and data.nextPageToken ~= "" then
				return data.nextPageToken
			end
			return nil
		end

		local function findServers(sortKey, query, pageNo, tokens, session)
			local reasons = {}
			local function fail(reason)
				reasons[#reasons + 1] = tostring(reason)
			end
			local startRow = (pageNo - 1) * SERVER_PER_PAGE
			local pageToken = HttpService:UrlEncode(tokens[pageNo] or "")

			if query ~= "" then
				local data, reason = getJson(
					"https://apis.roblox.com/search-api/omni-search?searchQuery=" .. HttpService:UrlEncode(query)
						.. "&pageToken=" .. pageToken .. "&sessionId=" .. session .. "&pageType=all"
				)
				if data and type(data.searchResults) == "table" then
					local list = {}
					for _, group in ipairs(data.searchResults) do
						if type(group) == "table" and type(group.contents) == "table" then
							for _, g in ipairs(gamesFrom(group.contents)) do
								list[#list + 1] = g
							end
						end
					end
					local following = nextTokenOf(data)
					if following then
						tokens[pageNo + 1] = following
					end
					return list, following ~= nil
				end
				fail(reason or "omni-search answered with something unexpected")

				local data2, reason2 = getJson(
					"https://games.roblox.com/v1/games/list?model.keyword=" .. HttpService:UrlEncode(query)
						.. "&model.startRows=" .. tostring(startRow) .. "&model.maxRows=" .. tostring(SERVER_PER_PAGE)
				)
				if data2 and type(data2.games) == "table" then
					return gamesFrom(data2.games), #data2.games >= SERVER_PER_PAGE
				end
				fail(reason2 or "the keyword list answered with something unexpected")
				return nil, table.concat(reasons, " / ")
			end

			local explore = serverSorts.explore
			if not explore then
				local data, reason = getJson("https://apis.roblox.com/explore-api/v1/get-sorts?sessionId=" .. session .. "&device=phone&country=all")
				if data and type(data.sorts) == "table" then
					explore = data.sorts
					serverSorts.explore = explore
				else
					fail(reason or "the Discover rows answered with something unexpected")
				end
			end
			if explore then
				local sort = pickSort(explore, sortKey, false)
				local sortId = sort and (sort.sortId or sort.id)
				if sortId then
					local data, reason = getJson(
						"https://apis.roblox.com/explore-api/v1/get-sort-content?sessionId=" .. session
							.. "&sortId=" .. HttpService:UrlEncode(tostring(sortId)) .. "&pageToken=" .. pageToken .. "&device=phone&country=all"
					)
					if data and type(data.games) == "table" then
						local following = nextTokenOf(data)
						if following then
							tokens[pageNo + 1] = following
						end
						return gamesFrom(data.games), following ~= nil
					end
					fail(reason or "the Discover row answered with something unexpected")
				else
					fail("no " .. sortKey .. " row on the Discover page")
				end
			end

			local legacy = serverSorts.legacy
			if not legacy then
				local data, reason = getJson("https://games.roblox.com/v1/games/sorts?model.gameSortsContext=GamesDefaultSorts")
				if data and type(data.sorts) == "table" then
					legacy = data.sorts
					serverSorts.legacy = legacy
				else
					fail(reason or "the sort list answered with something unexpected")
				end
			end
			if legacy then
				local sort = pickSort(legacy, sortKey, sortKey == "popular")
				if sort and sort.token then
					local data, reason = getJson(
						"https://games.roblox.com/v1/games/list?model.sortToken=" .. HttpService:UrlEncode(tostring(sort.token))
							.. "&model.startRows=" .. tostring(startRow) .. "&model.maxRows=" .. tostring(SERVER_PER_PAGE)
					)
					if data and type(data.games) == "table" then
						return gamesFrom(data.games), #data.games >= SERVER_PER_PAGE
					end
					fail(reason or "the game list answered with something unexpected")
				else
					fail("no " .. sortKey .. " sort in the game list")
				end
			end
			return nil, table.concat(reasons, " / ")
		end

		serverPage = function(pageNo)
			local entry = serverMemo[pageNo]
			if entry then
				while not entry.done and alive do
					task.wait(0.05)
				end
				return entry.list, entry.more, entry.err
			end
			entry = { done = false, list = {}, more = false }
			serverMemo[pageNo] = entry

			local sortKey, query = serverSort, serverSearch
			local okHook, games, more = callHook("GetServerSideGames", pageNo, sortKey, query)
			local list = {}

			local function add(g, raw)
				local image = g.image
				if type(image) == "number" then
					image = "rbxassetid://" .. fmtId(image)
				end
				if type(image) ~= "string" and g.universeId then
					image = "rbxthumb://type=GameIcon&id=" .. fmtId(g.universeId) .. "&w=512&h=512"
				end
				local id = g.placeId or g.universeId
				list[#list + 1] = {
					slug = "srv_" .. (id and fmtId(id) or tostring(pageNo * 1000 + #list + 1)),
					id = id,
					name = g.name,
					plrs = g.plrs or 0,
					image = type(image) == "string" and image or nil,
					raw = raw or g,
				}
			end

			if okHook and type(games) == "table" then
				local rows = {}
				for _, raw in ipairs(games) do
					if type(raw) == "table" then
						local count = playersOf(raw)
						rows[#rows + 1] = {
							g = {
								placeId = tonumber(raw.placeId or raw.id),
								universeId = tonumber(raw.universeId),
								name = type(raw.name) == "string" and raw.name or nil,
								plrs = count or 0,
								plrsMissing = count == nil,
								image = raw.image,
							},
							raw = raw,
						}
					end
				end
				local gs = {}
				for _, row in ipairs(rows) do
					gs[#gs + 1] = row.g
				end
				fillPlayers(gs, true)
				for _, row in ipairs(rows) do
					add(row.g, row.raw)
				end
				entry.more = more == true and #list > 0
			else
				local found, moreOrReason = findServers(sortKey, query, pageNo, serverTokens, serverSession)
				if found then
					fillPlayers(found)
					if query ~= "" and sortKey == "popular" then
						for i, g in ipairs(found) do
							g.order = i
						end
						table.sort(found, function(a, b)
							if a.plrs ~= b.plrs then
								return a.plrs > b.plrs
							end
							return a.order < b.order
						end)
					end
					for _, g in ipairs(found) do
						add(g)
					end
					entry.more = moreOrReason == true and #list > 0
				else
					entry.err = tostring(moreOrReason or "no answer")
					logWarn(
						"The server list could not load: " .. entry.err,
						"no internet, Roblox's web api is down / rate limiting, or this executor has no request() / game:HttpGet",
						"tap the grey message on the page to try again, or fill in Hooks.GetServerSideGames with your own list"
					)
					if SERVER_SIDE_DEMO and okHook and pageNo == 1 then
						entry.err = nil
						for i, plrs in ipairs(DEMO_PLAYERS) do
							list[#list + 1] = { slug = "srv_demo" .. i, plrs = plrs, demo = true, raw = { demo = true, plrs = plrs } }
						end
					end
				end
			end
			entry.list = list
			entry.done = true
			return entry.list, entry.more, entry.err
		end

		local function shortName(name)
			if type(name) ~= "string" or name == "" then
				return nil
			end
			local len = utf8.len(name)
			if len and len > 22 then
				local cut = utf8.offset(name, 22)
				if cut then
					return string.sub(name, 1, cut - 1) .. "..."
				end
			end
			return name
		end

		local function joinServer(info)
			info = type(info) == "table" and info or {}
			local called, handled = callHook("OnServerSideGame", info)
			if called and handled == true then
				return
			end
			if info.demo then
				if showToast then
					showToast({ style = "info", title = "Server", text = "That is a sample card - there is no server to join." })
				end
				return
			end
			task.spawn(function()
				local placeId = tonumber(info.placeId or info.id)
				local universeId = tonumber(info.universeId)
				if not placeId and universeId then
					local data = getJson("https://games.roblox.com/v1/games?universeIds=" .. fmtId(universeId))
					local first = data and type(data.data) == "table" and data.data[1]
					placeId = first and tonumber(first.rootPlaceId) or nil
				end
				if not placeId then
					logWarn(
						"Could not join: no place id for this server",
						"the card has no placeId (the list you return from Hooks.GetServerSideGames needs placeId or universeId)",
						"add placeId = 123 to the game table"
					)
					if showToast then
						showToast({ style = "error", title = "Join Server", text = "Could not find that server." })
					end
					return
				end
				if showToast then
					showToast({ style = "info", title = "Join Server", text = "Joining..." })
				end
				local ok, err = pcall(function()
					local TeleportService = game:GetService("TeleportService")
					if info.jobId then
						TeleportService:TeleportToPlaceInstance(placeId, tostring(info.jobId), Players.LocalPlayer)
					else
						TeleportService:Teleport(placeId, Players.LocalPlayer)
					end
				end)
				if not ok then
					logWarn(
						"Could not join the server: " .. tostring(err),
						"the game is private / unavailable, or teleporting is blocked here",
						"try another server"
					)
					if showToast then
						showToast({ style = "error", title = "Join Server", text = "Could not join: " .. string.sub(tostring(err), 1, 100) })
					end
				end
			end)
		end

		local function makeServerCard(feed, data, index)
			local pop = new("UIScale", { Scale = 0.9 })
			local hasImage = data.image ~= nil
			local card = new("ImageButton", {
				Name = "ServerGame_" .. data.slug,
				Image = hasImage and data.image or "",
				ImageColor3 = Color3.new(1, 1, 1),
				ScaleType = Enum.ScaleType.Crop,
				AnchorPoint = feed.isBar and Vector2.new(0.5, 0.5) or Vector2.new(0, 0),
				AutoButtonColor = false,
				BackgroundColor3 = placeholderColor(data.slug),
				BackgroundTransparency = 0,
				BorderSizePixel = 0,
				LayoutOrder = index,
				Parent = feed.container,
			}, {
				corner(0.2),
				new("UIGradient", {
					Rotation = 90,
					Color = ColorSequence.new({
						ColorSequenceKeypoint.new(0, Color3.fromHex("#404040")),
						ColorSequenceKeypoint.new(0.5, Color3.fromHex("#FFFFFF")),
						ColorSequenceKeypoint.new(1, Color3.fromHex("#404040")),
					}),
				}),
				new("ImageLabel", {
					Name = "Placeholder",
					Image = A.Logo,
					ImageTransparency = 0.7,
					ScaleType = Enum.ScaleType.Fit,
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.5, 0.36),
					Size = UDim2.fromScale(0.34, 0.5),
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					Visible = not hasImage,
				}, { ratio(1) }),
				new("Frame", {
					Name = "Shade",
					Size = UDim2.fromScale(1, 1),
					BackgroundColor3 = Color3.new(0, 0, 0),
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					Active = false,
				}, { corner(0.2) }),
				pop,
			})
			card:SetAttribute("Flow", feed.isBar == true)
			tween(pop, 0.35, { Scale = 1 }, Enum.EasingStyle.Back)

			card.InputBegan:Connect(function(input)
				if isTap(input) then
					tween(pop, 0.08, { Scale = 0.96 })
					if feed.beginSwipe then
						feed.beginSwipe(input)
					end
				end
			end)
			card.InputEnded:Connect(function(input)
				if isTap(input) then
					tween(pop, 0.12, { Scale = 1 })
				end
			end)

			local titleLabel = label({
				Name = "Title",
				Text = fmtPlayers(data.plrs) .. " 👤 Plrs",
				FontFace = FONT.Title,
				TextXAlignment = Enum.TextXAlignment.Left,
				AnchorPoint = Vector2.new(0.5, 1),
				Position = UDim2.fromScale(0.5, 0.8),
				Size = UDim2.fromScale(0.9, 0.2),
				Parent = card,
			})
			label({
				Name = "Description",
				Text = shortName(data.name) or "Server",
				FontFace = FONT.Description,
				TextColor3 = Color3.fromRGB(175, 175, 175),
				TextXAlignment = Enum.TextXAlignment.Left,
				Position = UDim2.fromScale(0, 1),
				Size = UDim2.fromScale(1, 0.6),
				Parent = titleLabel,
			})

			card.Activated:Connect(function()
				if feed.tapCard and not feed.tapCard(card) then
					return
				end
				local function join()
					joinServer(data.raw or data)
				end
				if showToast then
					showToast({
						title = "Join Server",
						text = "Confirm to join the server",
						style = "confirm",
						onConfirm = join,
					})
				else
					join()
				end
			end)
			return card
		end

		local barGeo = { w = 0, h = 0, cx = 0 }
		local flowTweens = setmetatable({}, { __mode = "k" })

		local function stopFlow(card)
			local list = flowTweens[card]
			if list then
				for _, tw in ipairs(list) do
					tw:Cancel()
				end
				flowTweens[card] = nil
			end
		end

		arrangeBar = function(animate, steps, shift)
			if barGeo.w < 4 or barGeo.h < 4 then
				return
			end
			local focus = barFeed.focus
			local time = math.min(FLOW_TIME * math.max(steps or 1, 1), 0.6)
			for i, card in ipairs(barFeed.cards) do
				local d = i - focus
				local slot = FLOW[math.min(math.abs(d), 3)]
				local side = d < 0 and -1 or 1
				local goalPos = UDim2.fromOffset(
					math.floor(barGeo.cx + side * slot.x * barGeo.w + (shift or 0)),
					math.floor(barGeo.h / 2)
				)
				local goalSize = UDim2.fromOffset(barGeo.w, math.max(2, math.floor(barGeo.h * slot.h)))
				local shade = card:FindFirstChild("Shade")
				local title = card:FindFirstChild("Title")
				local desc = title and title:FindFirstChild("Description")
				card.ZIndex = slot.z
				card.Visible = math.abs(d) <= 3
				stopFlow(card)
				if animate and card.Visible then
					local list = { tween(card, time, { Position = goalPos, Size = goalSize }) }
					if shade then
						list[#list + 1] = tween(shade, time, { BackgroundTransparency = 1 - slot.dark })
					end
					if title then
						list[#list + 1] = tween(title, time, { TextTransparency = slot.fade })
					end
					if desc then
						list[#list + 1] = tween(desc, time, { TextTransparency = slot.fade })
					end
					flowTweens[card] = list
				else
					card.Position, card.Size = goalPos, goalSize
					if shade then
						shade.BackgroundTransparency = 1 - slot.dark
					end
					if title then
						title.TextTransparency = slot.fade
					end
					if desc then
						desc.TextTransparency = slot.fade
					end
				end
			end
		end

		local hubUI, hubFill, hubRefresh = {}, nil, nil
		do
			local HUB_NAME = "Script Hub"
			local HUB_ROOT = "ArcyScripts/" .. HUB_NAME
			local listFn = pick(function() return listfiles end)
			local delFileFn = pick(function() return delfile end)
			local hubDirs = {}
			local hubHistory, hubAt = { {} }, 1
			local sheet
			local EMPTY = { kind = "empty", slug = "hub:empty", name = "No results", desc = "No files found" }
			local FOLDER_BACK = Color3.fromRGB(10, 36, 64)
			local HUB_DEFAULTS = { "Tabs" }
			local FILE_BACK = Color3.fromRGB(58, 10, 18)

			local function copyList(list)
				local out = {}
				for i, v in ipairs(list) do
					out[i] = v
				end
				return out
			end
			local function pathOf(dirs, name)
				local p = HUB_ROOT
				for _, d in ipairs(dirs) do
					p = p .. "/" .. d
				end
				if name then
					p = p .. "/" .. name
				end
				return p
			end
			local function shownPath(dirs, name)
				local p = HUB_NAME
				for _, d in ipairs(dirs) do
					p = p .. "/" .. d
				end
				if name then
					p = p .. "/" .. name
				end
				return p
			end
			local function ensureDir(path)
				if not (makeFolderFn and isFolderFn) then
					return
				end
				local ok, has = pcall(isFolderFn, path)
				if ok and not has then
					pcall(makeFolderFn, path)
				end
			end
			local function ensureDefaults()
				ensureDir(HUB_ROOT)
				for _, folderName in ipairs(HUB_DEFAULTS) do
					ensureDir(HUB_ROOT .. "/" .. folderName)
				end
			end
			task.spawn(function()
				pcall(function()
					ensureFolders()
					ensureDefaults()
				end)
			end)
			local function toast(style, title, text)
				if showToast then
					showToast({ style = style, title = title, text = text })
				end
			end

			local function hubList(dirs, search)
				local folders, files = {}, {}
				ensureFolders()
				if #dirs == 0 then
					ensureDefaults()
				else
					ensureDir(HUB_ROOT)
				end
				if not listFn then
					return folders, files
				end
				local ok, list = pcall(listFn, pathOf(dirs))
				if not ok or type(list) ~= "table" then
					return folders, files
				end
				local needle = string.lower(search or "")
				for _, entry in ipairs(list) do
					local clean = string.gsub(tostring(entry), "\\", "/")
					local fileName = string.match(clean, "([^/]+)/?$")
					if fileName and string.sub(fileName, 1, 1) ~= "." then
						local full = pathOf(dirs, fileName)
						local isDir = false
						if isFolderFn then
							local okDir, yes = pcall(isFolderFn, full)
							isDir = okDir and yes == true
						end
						local ext = string.lower(string.match(fileName, "%.(%w+)$") or "")
						if isDir or ext == "lua" or ext == "luau" or ext == "txt" then
							local shown = isDir and fileName or (string.gsub(fileName, "%.%w+$", ""))
							if needle == "" or string.find(string.lower(shown), needle, 1, true) then
								local item = {
									kind = isDir and "folder" or "file",
									name = shown,
									path = full,
									slug = full,
									desc = shownPath(dirs, fileName),
								}
								table.insert(isDir and folders or files, item)
							end
						end
					end
				end
				local function byName(a, b)
					return string.lower(a.name) < string.lower(b.name)
				end
				local rank = {}
				if #dirs == 0 then
					for i, folderName in ipairs(HUB_DEFAULTS) do
						rank[folderName] = i
					end
				end
				table.sort(folders, function(a, b)
					local ra, rb = rank[a.name] or 99, rank[b.name] or 99
					if ra ~= rb then
						return ra < rb
					end
					return byName(a, b)
				end)
				table.sort(files, byName)
				return folders, files
			end

			local function hubBrowse(dirs, push)
				hubDirs = copyList(dirs)
				if push then
					for i = #hubHistory, hubAt + 1, -1 do
						table.remove(hubHistory, i)
					end
					hubHistory[#hubHistory + 1] = copyList(dirs)
					hubAt = #hubHistory
				end
				if hubRefresh then
					hubRefresh()
				end
			end

			local function closeSheet()
				if sheet then
					sheet:Destroy()
					sheet = nil
				end
			end
			local function readSource(path)
				if not readFn then
					return nil
				end
				local ok, body = pcall(readFn, path)
				if ok and type(body) == "string" then
					return body
				end
				return nil
			end
			local function trimText(text)
				return string.match(tostring(text or ""), "^%s*(.-)%s*$") or ""
			end

			local function askExecute(data)
				showToast({
					style = "confirm",
					title = "Execute",
					text = "Execute " .. data.name .. "?",
					onConfirm = function()
						local src = readSource(data.path)
						if not src then
							toast("error", "Execute", "Couldn't read " .. data.name)
							return
						end
						local ok = Sys.run(data.name, src)
						if ok then
							toast("info", "Execute", "Executed " .. data.name)
						end
					end,
				})
			end

			local function askEdit(data)
				local src = readSource(data.path)
				if not src then
					toast("error", "Edit", "Couldn't read " .. data.name)
					return
				end
				if homeRefs.openInEditor then
					homeRefs.openInEditor(data.name, src, data.path)
				else
					toast("error", "Edit", "The editor is not available")
				end
			end

			local function askDelete(data, cardScale)
				if not delFileFn then
					toast("error", "Delete", "This executor has no delfile")
					return
				end
				showToast({
					style = "confirm",
					title = "Delete",
					text = "Delete " .. data.name .. "?",
					onConfirm = function()
						if cardScale and cardScale.Parent then
							tween(cardScale, 0.2, { Scale = 0.01 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
						end
						task.delay(cardScale and 0.22 or 0, function()
							local ok = pcall(delFileFn, data.path)
							if ok then
								if homeRefs.editorPathChanged then
									homeRefs.editorPathChanged(data.path, nil)
								end
								toast("info", "Delete", "Deleted " .. data.name)
							else
								toast("error", "Delete", "Couldn't delete " .. data.name)
							end
							hubRefresh()
						end)
					end,
				})
			end

			local function askRename(data)
				if not (readFn and writeFn and delFileFn) then
					toast("error", "Rename", "This executor can't rename files")
					return
				end
				if not openInstantCode then
					return
				end
				openInstantCode({
					title = "Rename",
					placeholder = "New name",
					text = data.name,
					style = "info",
					hideGui = true,
					onSubmit = function(typed)
						local name = trimText((string.gsub(trimText(typed), '[\\/:*?"<>|]', "")))
						if name == "" or name == data.name then
							return
						end
						local dir = string.match(data.path, "^(.*)/[^/]+$") or HUB_ROOT
						local ext = string.match(data.path, "(%.%w+)$") or ".lua"
						local newPath = dir .. "/" .. name .. ext
						if isFileFn then
							local okHas, has = pcall(isFileFn, newPath)
							if okHas and has then
								toast("error", "Rename", name .. " already exists")
								return
							end
						end
						local src = readSource(data.path)
						if not src then
							toast("error", "Rename", "Couldn't read " .. data.name)
							return
						end
						if not pcall(writeFn, newPath, src) then
							toast("error", "Rename", "Couldn't write " .. name)
							return
						end
						pcall(delFileFn, data.path)
						if homeRefs.editorPathChanged then
							homeRefs.editorPathChanged(data.path, newPath)
						end
						toast("info", "Rename", "Renamed to " .. name)
						hubRefresh()
					end,
				})
			end

			local function makeLocalCard(feed, data, index)
				local isFolder = data.kind == "folder"
				local pop = new("UIScale", { Scale = 0.9 })
				local card = new("ImageButton", {
					Name = "ScriptObj_" .. tostring(index),
					Image = isFolder and A.Folder or A.LocalFile,
					ImageColor3 = Color3.new(1, 1, 1),
					ScaleType = Enum.ScaleType.Crop,
					AnchorPoint = feed.isBar and Vector2.new(0.5, 0.5) or Vector2.new(0, 0),
					AutoButtonColor = false,
					BackgroundColor3 = isFolder and FOLDER_BACK or FILE_BACK,
					BackgroundTransparency = 0,
					BorderSizePixel = 0,
					LayoutOrder = index,
					Parent = feed.container,
				}, {
					corner(0.2),
					new("UIGradient", {
						Rotation = 90,
						Color = ColorSequence.new({
							ColorSequenceKeypoint.new(0, Color3.fromHex("#404040")),
							ColorSequenceKeypoint.new(0.5, Color3.fromHex("#FFFFFF")),
							ColorSequenceKeypoint.new(1, Color3.fromHex("#404040")),
						}),
					}),
					new("Frame", {
						Name = "Shade",
						Size = UDim2.fromScale(1, 1),
						BackgroundColor3 = Color3.new(0, 0, 0),
						BackgroundTransparency = 1,
						BorderSizePixel = 0,
						Active = false,
					}, { corner(0.2) }),
					pop,
				})
				card:SetAttribute("Flow", feed.isBar == true)
				tween(pop, 0.35, { Scale = 1 }, Enum.EasingStyle.Back)

				local swipe
				if data.kind == "file" then
					swipe = attachSwipe(card, {
						cornerScale = 0.2,
						lean = not feed.isBar,
						leftText = "Delete",
						rightText = "Edit",
						upText = "Rename",
						onLeft = (not feed.isBar) and function()
							askDelete(data, pop)
						end or nil,
						onRight = (not feed.isBar) and function()
							askEdit(data)
						end or nil,
						onUp = function()
							askRename(data)
						end,
					})
				end

				card.InputBegan:Connect(function(input)
					if isTap(input) then
						tween(pop, 0.08, { Scale = 0.96 })
						if feed.beginSwipe then
							feed.beginSwipe(input)
						end
					end
				end)
				card.InputEnded:Connect(function(input)
					if isTap(input) then
						tween(pop, 0.12, { Scale = 1 })
					end
				end)

				local titleLabel = label({
					Name = "Title",
					Text = data.name,
					FontFace = FONT.Body,
					TextXAlignment = Enum.TextXAlignment.Left,
					AnchorPoint = Vector2.new(0.5, 1),
					Position = UDim2.fromScale(0.5, 0.8),
					Size = UDim2.fromScale(0.9, 0.2),
					Parent = card,
				})
				label({
					Name = "Description",
					Text = data.desc,
					FontFace = FONT.Description,
					TextColor3 = Color3.fromRGB(175, 175, 175),
					TextXAlignment = Enum.TextXAlignment.Left,
					Position = UDim2.fromScale(0, 1),
					Size = UDim2.fromScale(1, 0.6),
					Parent = titleLabel,
				})

				card.Activated:Connect(function()
					if swipe and swipe.moved then
						return
					end
					if feed.tapCard and not feed.tapCard(card) then
						return
					end
					if data.kind == "folder" then
						local dirs = copyList(hubDirs)
						dirs[#dirs + 1] = data.name
						hubBrowse(dirs, true)
					elseif data.kind == "file" then
						askExecute(data)
					end
				end)
				return card
			end

			hubFill = function(feed)
				local folders, files = hubList(hubDirs, feed.search)
				local list = {}
				if not feed.isBar then
					for _, item in ipairs(folders) do
						list[#list + 1] = item
					end
				end
				if #files == 0 then
					list[#list + 1] = EMPTY
				else
					for _, item in ipairs(files) do
						if feed.isBar and #list >= BAR_PER_PAGE then
							break
						end
						list[#list + 1] = item
					end
				end
				for _, data in ipairs(list) do
					feed.seen[data.slug] = true
					feed.items[#feed.items + 1] = data
					feed.cards[#feed.cards + 1] = makeLocalCard(feed, data, #feed.items)
				end
			end

			local function pill(name, text, bg, transparency, plusColor)
				local btn = new("TextButton", {
					Name = name,
					Text = "",
					AutoButtonColor = false,
					BackgroundColor3 = bg,
					BackgroundTransparency = transparency,
					BorderSizePixel = 0,
					AnchorPoint = Vector2.new(1, 0),
					Visible = false,
					Parent = inner,
				}, { corner(0.35) })
				label({
					Name = "Text",
					Text = text,
					FontFace = FONT.Heading,
					TextXAlignment = Enum.TextXAlignment.Left,
					AnchorPoint = Vector2.new(0, 0.5),
					Position = UDim2.fromScale(0.1, 0.5),
					Size = UDim2.fromScale(0.62, 0.5),
					Parent = btn,
				})
				local plus = new("Frame", {
					Name = "Plus",
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.fromScale(0.93, 0.5),
					Size = UDim2.fromScale(0.55, 0.55),
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					Parent = btn,
				}, { ratio(1) })
				for _, size in ipairs({ UDim2.fromScale(0.78, 0.2), UDim2.fromScale(0.2, 0.78) }) do
					new("Frame", {
						Name = "Bar",
						AnchorPoint = Vector2.new(0.5, 0.5),
						Position = UDim2.fromScale(0.5, 0.5),
						Size = size,
						BackgroundColor3 = plusColor or Color3.fromRGB(78, 172, 252),
						BorderSizePixel = 0,
						Parent = plus,
					}, { corner(0.5) })
				end
				pressFx(btn)
				return btn
			end
			hubUI.newFolder = pill("NewFolderButton", "New folder", Color3.fromHex("#FDC41B"), 0.6, Color3.fromHex("#FDC41B"))
			hubUI.newScript = pill("NewScriptButton", "New script", Color3.fromHex("#2B5780"), 0.5, Color3.fromRGB(78, 172, 252))

			local function arrow(name, text)
				return new("TextButton", {
					Name = name,
					Text = text,
					FontFace = FONT.Title,
					TextColor3 = TEXT,
					TextScaled = true,
					AutoButtonColor = false,
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					Visible = false,
					Parent = inner,
				})
			end
			hubUI.back = arrow("BackPathButton", "‹")
			hubUI.next = arrow("NextPathButton", "›")
			hubUI.path = new("Frame", {
				Name = "PathBar",
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				AnchorPoint = Vector2.new(1, 0),
				Visible = false,
				Parent = inner,
			}, {
				new("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					HorizontalAlignment = Enum.HorizontalAlignment.Left,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 6),
				}),
			})

			local pathFont = FONT.Body
			local okItalic, italic = pcall(function()
				return Font.new(FONT.Body.Family, Enum.FontWeight.Medium, Enum.FontStyle.Italic)
			end)
			if okItalic and italic then
				pathFont = italic
			end
			local pathSize = 14

			local function setPath(dirs)
				for _, child in ipairs(hubUI.path:GetChildren()) do
					if child:IsA("GuiObject") then
						child:Destroy()
					end
				end
				local names = { HUB_NAME }
				for _, d in ipairs(dirs) do
					names[#names + 1] = d
				end
				for i, name in ipairs(names) do
					local seg = new("TextButton", {
						Name = "Segment" .. i,
						Text = name,
						FontFace = pathFont,
						TextColor3 = Color3.fromRGB(200, 200, 200),
						TextSize = pathSize,
						AutoButtonColor = false,
						BackgroundTransparency = 1,
						BorderSizePixel = 0,
						AutomaticSize = Enum.AutomaticSize.X,
						Size = UDim2.fromScale(0, 1),
						LayoutOrder = i * 2 - 1,
						Parent = hubUI.path,
					})
					local target = {}
					for k = 1, i - 1 do
						target[k] = dirs[k]
					end
					seg.Activated:Connect(function()
						hubBrowse(target, true)
					end)
					new("TextLabel", {
						Name = "Chevron" .. i,
						Text = "›",
						FontFace = FONT.Heading,
						TextColor3 = TEXT,
						TextSize = pathSize,
						BackgroundTransparency = 1,
						BorderSizePixel = 0,
						AutomaticSize = Enum.AutomaticSize.X,
						Size = UDim2.fromScale(0, 1),
						LayoutOrder = i * 2,
						Parent = hubUI.path,
					})
				end
			end

			hubRefresh = function()
				setPath(hubDirs)
				barFeed.reset("hub")
				gridFeed.reset("hub")
			end

			hubUI.back.Activated:Connect(function()
				if hubAt > 1 then
					hubAt = hubAt - 1
					hubDirs = copyList(hubHistory[hubAt])
					hubRefresh()
				end
			end)
			hubUI.next.Activated:Connect(function()
				if hubAt < #hubHistory then
					hubAt = hubAt + 1
					hubDirs = copyList(hubHistory[hubAt])
					hubRefresh()
				end
			end)

			local function askName(title, placeholder, onName)
				if not openInstantCode then
					return
				end
				openInstantCode({
					title = title,
					placeholder = placeholder,
					text = "",
					hideGui = true,
					onSubmit = function(raw)
						local name = string.match(raw or "", "^%s*(.-)%s*$") or ""
						name = string.gsub(name, "%.lua$", "")
						name = string.gsub(name, "[%./\\]", "")
						if name ~= "" then
							onName(name)
						end
					end,
				})
			end
			hubUI.newFolder.Activated:Connect(function()
				askName("Create Folder", "Folder name", function(name)
					if not makeFolderFn then
						toast("error", "New folder", "This executor has no makefolder")
						return
					end
					local target = pathOf(hubDirs, name)
					if isFolderFn then
						local okHas, has = pcall(isFolderFn, target)
						if okHas and has == true then
							toast("error", "New folder", name .. " already exists")
							return
						end
					end
					local ok = pcall(makeFolderFn, target)
					if ok and isFolderFn then
						local okHas, has = pcall(isFolderFn, target)
						ok = okHas and has == true
					end
					toast(ok and "info" or "error", "New folder", ok and ("Created " .. name) or ("Couldn't create " .. name))
					hubRefresh()
				end)
			end)
			hubUI.newScript.Activated:Connect(function()
				askName("Create Script", "Script name", function(name)
					if not writeFn then
						toast("error", "New script", "This executor has no writefile")
						return
					end
					local ok = pcall(writeFn, pathOf(hubDirs, name .. ".lua"), "-- " .. name .. "\n")
					toast(ok and "info" or "error", "New script", ok and ("Created " .. name) or ("Couldn't create " .. name))
					hubRefresh()
				end)
			end)

			function hubUI.show(flag)
				hubUI.newFolder.Visible = flag
				hubUI.newScript.Visible = flag
				hubUI.back.Visible = flag
				hubUI.next.Visible = flag
				hubUI.path.Visible = flag
				if not flag then
					closeSheet()
				end
			end

			function hubUI.place(innerW, H, fs)
				local ph = math.floor(H * 0.095)
				local pw = math.floor(ph * 4.3)
				local top = math.floor(H * 0.028)
				hubUI.newScript.Position = UDim2.fromOffset(innerW, top)
				hubUI.newScript.Size = UDim2.fromOffset(pw, ph)
				hubUI.newFolder.Position = UDim2.fromOffset(innerW - pw - math.floor(innerW * 0.075), top)
				hubUI.newFolder.Size = UDim2.fromOffset(pw, ph)

				local rowTop = math.floor(H * 0.766)
				local rowH = math.floor(H * 0.1)
				local sq = math.min(math.floor(innerW * 0.065), rowH)
				local y = rowTop + math.floor((rowH - sq) / 2)
				hubUI.back.Position = UDim2.fromOffset(0, y)
				hubUI.back.Size = UDim2.fromOffset(sq, sq)
				hubUI.next.Position = UDim2.fromOffset(math.floor(innerW * 0.05), y)
				hubUI.next.Size = UDim2.fromOffset(sq, sq)
				hubUI.path.Position = UDim2.fromOffset(innerW, rowTop)
				hubUI.path.Size = UDim2.fromOffset(math.floor(innerW * 0.8), rowH)

				local size = math.max(8, fs + 2)
				if size ~= pathSize then
					pathSize = size
					for _, child in ipairs(hubUI.path:GetChildren()) do
						if child:IsA("TextButton") or child:IsA("TextLabel") then
							child.TextSize = size
						end
					end
				end
			end
		end

		local function createFeed(container, perPage, isBar)
			local feed = {
				container = container,
				perPage = perPage,
				isBar = isBar,
				focus = 1,
				needInit = isBar,
				swipe = nil,
				swipeMoved = false,
				spec = "",
				search = "",
				gen = 0,
				page = 0,
				busy = false,
				done = true,
				failed = false,
				state = "idle",
				errorText = nil,
				items = {},
				cards = {},
				seen = {},
			}

			local function clearCards()
				for _, card in ipairs(feed.cards) do
					card:Destroy()
				end
				feed.cards, feed.items, feed.seen = {}, {}, {}
			end

			function feed.loadMore()
				if feed.busy or feed.done or feed.failed or not alive then
					return
				end
				if feed.spec == "hub" then
					feed.busy = false
					feed.done = true
					feed.state = "idle"
					hubFill(feed)
					layout()
					refreshStatus()
					return
				end
				if feed.spec == "server" then
					feed.busy = true
					feed.state = "loading"
					refreshStatus()
					local serverGen = feed.gen
					task.spawn(function()
						local list, more, serverErr = serverPage(feed.page + 1)
						if serverGen ~= feed.gen or not alive then
							return
						end
						feed.busy = false
						if serverErr and #list == 0 and #feed.items == 0 then
							feed.failed = true
							feed.state = "error"
							feed.errorText = serverErr
							refreshStatus()
							return
						end
						feed.page = feed.page + 1
						feed.done = not more
						for _, data in ipairs(list or {}) do
							if not feed.seen[data.slug] then
								feed.seen[data.slug] = true
								feed.items[#feed.items + 1] = data
								feed.cards[#feed.cards + 1] = makeServerCard(feed, data, #feed.items)
							end
						end
						feed.state = #feed.items == 0 and "empty" or "idle"
						layout()
						refreshStatus()
						task.defer(checkMore)
					end)
					return
				end
				feed.busy = true
				feed.state = "loading"
				refreshStatus()
				local gen = feed.gen
				task.spawn(function()
					local list, err
					local more = false
					if feed.spec == "favs" then
						list = favList(feed.search)
					else
						local url = buildUrl(feed.spec, feed.search, feed.page + 1, feed.perPage)
						local result, reason = fetchResult(url)
						if result and type(result.scripts) == "table" then
							list = result.scripts
							if feed.spec ~= "trending" and #list > 0 then
								if type(result.totalPages) == "number" then
									more = feed.page + 1 < result.totalPages
								elseif type(result.nextPage) == "number" then
									more = true
								end
							end
						else
							err = reason or "no answer"
						end
					end
					if gen ~= feed.gen or not alive then
						return
					end
					feed.busy = false
					if not list then
						feed.failed = true
						feed.state = "error"
						feed.errorText = err
						logWarn(
							"Cloud Scripts could not load (" .. tostring(feed.spec) .. "): " .. tostring(err),
							"no internet, ScriptBlox is down / rate limiting, or this executor has no request() / game:HttpGet",
							"tap the grey message on the page to try again"
						)
						refreshStatus()
						return
					end
					feed.page = feed.page + 1
					feed.done = not more
					for _, raw in ipairs(list) do
						local data = feed.spec == "favs" and raw or normalize(raw)
						if data and not feed.seen[data.slug] then
							feed.seen[data.slug] = true
							feed.items[#feed.items + 1] = data
							feed.cards[#feed.cards + 1] = makeCard(feed, data, #feed.items)
						end
					end
					feed.state = #feed.items == 0 and "empty" or "idle"
					layout()
					refreshStatus()
					task.defer(checkMore)
				end)
			end

			function feed.reset(spec)
				feed.gen = feed.gen + 1
				feed.spec = spec
				feed.page = 0
				feed.busy, feed.done, feed.failed = false, false, false
				feed.state = "idle"
				clearCards()
				feed.focus, feed.needInit = 1, isBar == true
				layout()
				feed.loadMore()
			end

			function feed.retry()
				if feed.spec == "server" then
					resetServerMemo()
					barFeed.reset("server")
					gridFeed.reset("server")
					return
				end
				feed.failed = false
				feed.loadMore()
			end

			function feed.clear()
				feed.gen = feed.gen + 1
				feed.spec = ""
				feed.page = 0
				feed.busy, feed.done, feed.failed = false, true, false
				feed.state = "idle"
				clearCards()
				feed.focus, feed.needInit = 1, isBar == true
			end

			if isBar then
				function feed.setFocus(i, animate)
					local n = #feed.cards
					if n == 0 then
						return
					end
					i = math.clamp(i, 1, n)
					local steps = math.abs(i - feed.focus)
					feed.focus = i
					arrangeBar(animate, steps)
					if i >= n - 3 then
						feed.loadMore()
					end
				end

				function feed.tapCard(card)
					if feed.swipeMoved then
						return false
					end
					local i = table.find(feed.cards, card)
					if not i then
						return false
					end
					if i == feed.focus then
						return true
					end
					feed.setFocus(i, true)
					return false
				end

				function feed.beginSwipe(input)
					feed.swipeMoved = false
					feed.swipe = { input = input, startX = input.Position.X }
					scroll.ScrollingEnabled = true
				end
			end

			return feed
		end

		barFeed = createFeed(bar, BAR_PER_PAGE, true)
		gridFeed = createFeed(gridHolder, GRID_PER_PAGE, false)

		bar.InputBegan:Connect(function(input)
			if isTap(input) then
				barFeed.beginSwipe(input)
			end
		end)
		keepConn(UserInputService.InputChanged:Connect(function(input)
			local sw = barFeed.swipe
			if not sw or not (input == sw.input or input.UserInputType == Enum.UserInputType.MouseMovement) then
				return
			end
			local dx = input.Position.X - sw.startX
			if not barFeed.swipeMoved and math.abs(dx) > 10 then
				barFeed.swipeMoved = true
				scroll.ScrollingEnabled = false
			end
			if barFeed.swipeMoved then
				local n = #barFeed.cards
				local shift = dx / math.max(popScale.Scale, 0.05)
				if (barFeed.focus == 1 and dx > 0) or (barFeed.focus == n and dx < 0) then
					shift = shift * 0.35
				end
				arrangeBar(false, 0, shift * 0.9)
			end
		end))
		keepConn(UserInputService.InputEnded:Connect(function(input)
			local sw = barFeed.swipe
			if sw and (input == sw.input or input.UserInputType == Enum.UserInputType.MouseButton1) then
				barFeed.swipe = nil
				scroll.ScrollingEnabled = true
				if barFeed.swipeMoved then
					local dx = input.Position.X - sw.startX
					local need = bar.AbsoluteSize.X * 0.1
					if dx <= -need then
						barFeed.setFocus(barFeed.focus + 1, true)
					elseif dx >= need then
						barFeed.setFocus(barFeed.focus - 1, true)
					else
						barFeed.setFocus(barFeed.focus, true)
					end
				end
			end
		end))

		local function statusText(feed, onlyWhenEmpty)
			if onlyWhenEmpty and #feed.items > 0 then
				return ""
			end
			local noun = feed.spec == "server" and "servers" or "scripts"
			if feed.state == "loading" then
				return #feed.items == 0 and ("Loading " .. noun .. "...") or "Loading more..."
			elseif feed.state == "error" then
				return "Couldn't load " .. noun .. " - tap to try again"
			elseif feed.state == "empty" then
				if feed.spec == "favs" then
					return "No favourites yet - tap the star on a script"
				end
				return "No " .. noun .. " found"
			end
			return ""
		end

		refreshStatus = function()
			local barText, footText = statusText(barFeed, true), statusText(gridFeed, false)
			barStatus.Text, barStatus.Visible = barText, barText ~= ""
			footer.Text, footer.Visible = footText, footText ~= ""
		end

		barStatus.Activated:Connect(function()
			if barFeed.state == "error" then
				barFeed.retry()
			end
		end)
		footer.Activated:Connect(function()
			if gridFeed.state == "error" then
				gridFeed.retry()
			end
		end)

		toggleFav = function(data)
			if favs[data.slug] then
				favs[data.slug] = nil
			else
				local meta = {}
				for key, value in pairs(data) do
					if key ~= "script" then
						meta[key] = value
					end
				end
				meta.favTime = os.time()
				favs[data.slug] = meta
			end
			saveFavs()
			for _, feed in ipairs({ barFeed, gridFeed }) do
				for _, card in ipairs(feed.cards) do
					local info = cardInfo[card]
					if info then
						info.icon.Image = favs[info.slug] and A.StarOnIcon or A.StarIcon
					end
				end
			end
			if gridFeed.spec == "favs" then
				gridFeed.reset("favs")
			end
			if bridge.onFavChanged then
				pcall(bridge.onFavChanged)
			end
		end

		do
			local DESC_TEXT_SCALE = 1
			local OPEN_TIME = 0.35
			local CLOSE_TIME = 0.2
			local CARD_Z = 45
			local ITALIC = font(Enum.FontWeight.Medium, Enum.FontStyle.Italic)
			local GLOW_RED = Color3.fromHex("#FF0000")

			local detailCache = {}
			local current = nil

			local function isoToUnix(iso)
				if type(iso) ~= "string" then
					return nil
				end
				local y, m, d, hh, mm, ss = string.match(iso, "^(%d+)-(%d+)-(%d+)[T ](%d+):(%d+):(%d+)")
				if not y then
					return nil
				end
				y, m, d, hh, mm, ss = tonumber(y), tonumber(m), tonumber(d), tonumber(hh), tonumber(mm), tonumber(ss)
				if m <= 2 then
					y = y - 1
				end
				local era = math.floor(y / 400)
				local yoe = y - era * 400
				local mp = (m + 9) % 12
				local doy = math.floor((153 * mp + 2) / 5) + d - 1
				local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
				local days = era * 146097 + doe - 719468
				return days * 86400 + hh * 3600 + mm * 60 + ss
			end

			local function agoText(iso)
				local t = isoToUnix(iso)
				if not t then
					return "N/A"
				end
				local days = math.floor((os.time() - t) / 86400)
				if days < 1 then
					return "Today"
				elseif days == 1 then
					return "Yesterday"
				elseif days < 7 then
					return days .. " days ago"
				elseif days < 30 then
					local w = math.floor(days / 7)
					return w == 1 and "1 week ago" or (w .. " weeks ago")
				elseif days < 365 then
					local mo = math.floor(days / 30)
					return mo == 1 and "1 month ago" or (mo .. " months ago")
				end
				local yr = math.floor(days / 365)
				return yr == 1 and "1 year ago" or (yr .. " years ago")
			end

			local function fetchDetails(slug)
				if detailCache[slug] then
					return detailCache[slug]
				end
				local url = BASE_URL .. "/api/script/" .. slug
				for attempt = 1, 3 do
					local body = httpGet(url)
					if body then
						local ok, decoded = pcall(function()
							return HttpService:JSONDecode(body)
						end)
						if ok and type(decoded) == "table" and type(decoded.script) == "table" then
							local s = decoded.script
							local info = {
								features = type(s.features) == "string" and s.features or "",
								createdAt = s.createdAt,
								updatedAt = s.updatedAt,
								script = s.script,
							}
							detailCache[slug] = info
							return info
						end
					end
					if attempt < 3 then
						task.wait(1)
					end
				end
				return nil
			end

			local function destroyCard()
				local card = current
				if not card then
					return
				end
				current = nil
				card.dead = true
				for _, conn in ipairs(card.conns) do
					pcall(function()
						conn:Disconnect()
					end)
				end
				if card.breath then
					pcall(function()
						card.breath:Cancel()
					end)
				end
				pcall(function()
					card.root:Destroy()
				end)
				navBtn.Visible = true
			end

			local function startClose()
				local card = current
				if not card then
					return false
				end
				if card.closing then
					return true
				end
				card.closing = true
				if card.breath then
					pcall(function()
						card.breath:Cancel()
					end)
				end
				for _, f in ipairs(card.fades) do
					TweenService:Create(f.inst, TweenInfo.new(CLOSE_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { [f.prop] = 1 }):Play()
				end
				tween(card.inner, CLOSE_TIME, { Position = UDim2.fromScale(0, 0.03) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
				task.delay(CLOSE_TIME + 0.03, function()
					if current == card then
						destroyCard()
					end
				end)
				return true
			end

			popupRefs.close = startClose
			popupRefs.destroy = destroyCard

			openScriptCard = function(data)
				if current then
					destroyCard()
				end

				local card = { conns = {}, fades = {}, dead = false, closing = false }
				current = card
				local radius = (mainCorner and mainCorner.CornerRadius) or UDim.new(0.075, 0)

				local function padPx()
					return math.max(4, math.floor(unscaledSize(main).Y * 0.0136 + 0.5))
				end
				local pad = padPx()

				local function fadeIn(inst, prop, delay)
					card.fades[#card.fades + 1] = { inst = inst, prop = prop, target = inst[prop], delay = delay or 0 }
					inst[prop] = 1
				end

				local root = new("Frame", {
					Name = "ScriptCard",
					Size = UDim2.fromScale(1, 1),
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					ClipsDescendants = true,
					ZIndex = CARD_Z,
					Parent = main,
				})
				card.root = root
				navBtn.Visible = false

				new("TextButton", {
					Name = "Blocker",
					Text = "",
					AutoButtonColor = false,
					BackgroundTransparency = 1,
					Position = UDim2.fromScale(0, 0.12),
					Size = UDim2.fromScale(1, 0.88),
					ZIndex = 2,
					Parent = root,
				})

				local bgCorner = new("UICorner", { CornerRadius = radius })
				local bg = new("ImageLabel", {
					Name = "CardBackground",
					Image = A.ScriptCard,
					ImageColor3 = Color3.fromHex("#202020"),
					ScaleType = Enum.ScaleType.Crop,
					BackgroundColor3 = placeholderColor(data.slug),
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					Size = UDim2.fromScale(1, 1),
					ZIndex = 1,
					Parent = root,
				}, { bgCorner })
				local overlayCorner = new("UICorner", { CornerRadius = radius })
				local overlay = new("Frame", {
					Name = "CardShade",
					BackgroundColor3 = Color3.new(1, 1, 1),
					BackgroundTransparency = 0.5,
					BorderSizePixel = 0,
					Size = UDim2.fromScale(1, 1),
					ZIndex = 2,
					Parent = root,
				}, {
					overlayCorner,
					new("UIGradient", {
						Rotation = -90,
						Color = ColorSequence.new({
							ColorSequenceKeypoint.new(0, Color3.fromHex("#000000")),
							ColorSequenceKeypoint.new(0.175, Color3.fromHex("#000000")),
							ColorSequenceKeypoint.new(1, Color3.fromHex("#707070")),
						}),
						Transparency = NumberSequence.new({
							NumberSequenceKeypoint.new(0, 0),
							NumberSequenceKeypoint.new(1, 0.35),
						}),
					}),
				})
				fadeIn(bg, "ImageTransparency")
				fadeIn(bg, "BackgroundTransparency")
				fadeIn(overlay, "BackgroundTransparency", 0.05)
				card.conns[#card.conns + 1] = (mainCorner and mainCorner:GetPropertyChangedSignal("CornerRadius"):Connect(function()
					bgCorner.CornerRadius = mainCorner.CornerRadius
					overlayCorner.CornerRadius = mainCorner.CornerRadius
				end)) or nil

				local inner = new("Frame", {
					Name = "Inner",
					Size = UDim2.fromScale(1, 1),
					BackgroundTransparency = 1,
					ZIndex = 3,
					Parent = root,
				}, {
					new("UIPadding", {
						PaddingTop = UDim.new(0.075, 0),
						PaddingBottom = UDim.new(0.075, 0),
						PaddingLeft = UDim.new(0.05, 0),
						PaddingRight = UDim.new(0.05, 0),
					}),
				})
				card.inner = inner
				inner.Position = UDim2.fromScale(0, 0.03)

				local titleLabel = label({
					Name = "Title",
					Text = data.title or "Cloud Script",
					FontFace = FONT.Title,
					TextXAlignment = Enum.TextXAlignment.Left,
					Position = UDim2.fromScale(0, 0),
					Size = UDim2.fromScale(0.8, 0.1),
					Parent = inner,
				})
				fadeIn(titleLabel, "TextTransparency", 0.05)

				local glowScale = new("UIScale", { Scale = 0.85 })
				local glow = new("ImageLabel", {
					Name = "ThumbGlow",
					Image = A.ThumbGlow,
					ImageColor3 = GLOW_RED,
					Position = UDim2.fromScale(-0.1, 0),
					Size = UDim2.fromScale(0.6, 0.75),
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					Parent = inner,
				}, { glowScale })
				local thumb = new("ImageLabel", {
					Name = "Thumbnail",
					Image = A.ScriptCard,
					ImageColor3 = Color3.new(1, 1, 1),
					ScaleType = Enum.ScaleType.Crop,
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.5, 0.5),
					Size = UDim2.fromScale(0.6, 0.6),
					BackgroundColor3 = placeholderColor(data.slug),
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					Parent = glow,
				}, {
					corner(0.25),
					new("UIAspectRatioConstraint", {
						AspectType = Enum.AspectType.ScaleWithParentSize,
						DominantAxis = Enum.DominantAxis.Width,
						AspectRatio = 16 / 9,
					}),
				})
				fadeIn(glow, "ImageTransparency", 0.1)
				fadeIn(thumb, "ImageTransparency", 0.1)
				fadeIn(thumb, "BackgroundTransparency", 0.1)

				local createdLabel = label({
					Name = "CreationLabel",
					Text = "Creation date:",
					FontFace = FONT.Description,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextTransparency = 0.5,
					Position = UDim2.fromScale(0, 0.65),
					Size = UDim2.fromScale(0.2, 0.1),
					Parent = inner,
				})
				local createdValue = label({
					Name = "CreationValue",
					Text = agoText(data.createdAt),
					FontFace = ITALIC,
					TextXAlignment = Enum.TextXAlignment.Left,
					AnchorPoint = Vector2.new(0, 0.5),
					Position = UDim2.fromScale(0.2, 0.7),
					Size = UDim2.fromScale(0.2, 0.07),
					Parent = inner,
				})
				fadeIn(createdLabel, "TextTransparency", 0.15)
				fadeIn(createdValue, "TextTransparency", 0.15)

				local gameIcon = new("ImageLabel", {
					Name = "GameIcon",
					Image = A.GameIcon,
					AnchorPoint = Vector2.new(0, 1),
					Position = UDim2.fromScale(0, 1),
					Size = UDim2.fromScale(0.05, 0.15),
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					Parent = inner,
				}, { ratio(1) })
				local gameName = label({
					Name = "GameName",
					Text = describe(data),
					FontFace = FONT.Body,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextTransparency = 0.2,
					AnchorPoint = Vector2.new(0, 1),
					Position = UDim2.fromScale(0.065, 1),
					Size = UDim2.fromScale(0.3, 0.1),
					Parent = inner,
				})
				fadeIn(gameIcon, "ImageTransparency", 0.2)
				fadeIn(gameName, "TextTransparency", 0.2)

				local descPad = new("UIPadding", {
					PaddingTop = UDim.new(0, pad * 2),
					PaddingBottom = UDim.new(0, pad * 2),
					PaddingLeft = UDim.new(0, pad * 2),
					PaddingRight = UDim.new(0, pad * 2),
				})
				local descFrame = new("Frame", {
					Name = "DescriptionFrame",
					BackgroundColor3 = Color3.new(0, 0, 0),
					BackgroundTransparency = 0.5,
					BorderSizePixel = 0,
					AnchorPoint = Vector2.new(1, 0),
					Position = UDim2.fromScale(1, 0.12),
					Size = UDim2.fromScale(0.5, 0.65),
					ZIndex = 1,
					Parent = inner,
				}, { descPad, corner(0.075) })
				local descHead = label({
					Name = "DescriptionTitle",
					Text = "DESCRIPTION",
					FontFace = FONT.Heading,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextTransparency = 0.5,
					Size = UDim2.fromScale(1, 0.075),
					Parent = descFrame,
				})
				local descScroll = new("ScrollingFrame", {
					Name = "DescriptionScroll",
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					Position = UDim2.fromScale(0, 0.09),
					Size = UDim2.fromScale(1, 0.91),
					CanvasSize = UDim2.new(),
					AutomaticCanvasSize = Enum.AutomaticSize.Y,
					ScrollingDirection = Enum.ScrollingDirection.Y,
					ScrollBarThickness = 2,
					ScrollBarImageColor3 = Color3.new(1, 1, 1),
					ScrollBarImageTransparency = 0.5,
					Parent = descFrame,
				})
				local descText = new("TextLabel", {
					Name = "DescriptionText",
					Text = "Loading description...",
					FontFace = FONT.Heading,
					TextColor3 = TEXT,
					TextSize = math.max(9, math.floor(pad * 1.5 * DESC_TEXT_SCALE)),
					TextXAlignment = Enum.TextXAlignment.Left,
					TextYAlignment = Enum.TextYAlignment.Top,
					TextWrapped = true,
					AutomaticSize = Enum.AutomaticSize.Y,
					Size = UDim2.new(1, 0, 0, 0),
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					Parent = descScroll,
				})
				fadeIn(descFrame, "BackgroundTransparency", 0.1)
				fadeIn(descHead, "TextTransparency", 0.2)
				fadeIn(descText, "TextTransparency", 0.2)

				local function refreshText()
					if card.dead then
						return
					end
					local p = padPx()
					descPad.PaddingTop = UDim.new(0, p * 2)
					descPad.PaddingBottom = UDim.new(0, p * 2)
					descPad.PaddingLeft = UDim.new(0, p * 2)
					descPad.PaddingRight = UDim.new(0, p * 2)
					descText.TextSize = math.max(9, math.floor(p * 1.5 * DESC_TEXT_SCALE))
				end
				card.conns[#card.conns + 1] = main:GetPropertyChangedSignal("AbsoluteSize"):Connect(refreshText)

				local tiles = {}
				local function makeTile(name, pos, size, aspect, tileImage, iconImage, iconSize, iconColor, onTap)
					local scale = new("UIScale", { Scale = 0.6 })
					local tile = new("ImageButton", {
						Name = name,
						Image = tileImage,
						AutoButtonColor = false,
						AnchorPoint = Vector2.new(1, 1),
						Position = pos,
						Size = size,
						BackgroundTransparency = 1,
						BorderSizePixel = 0,
						ZIndex = 99,
						Parent = inner,
					}, { ratio(aspect), scale })
					local icon = new("ImageLabel", {
						Name = "Icon",
						Image = iconImage,
						ImageColor3 = iconColor or Color3.new(1, 1, 1),
						ScaleType = Enum.ScaleType.Fit,
						AnchorPoint = Vector2.new(0.5, 0.5),
						Position = UDim2.fromScale(0.5, 0.5),
						Size = iconSize,
						BackgroundTransparency = 1,
						BorderSizePixel = 0,
						ZIndex = 100,
						Parent = tile,
					}, { ratio(1) })
					fadeIn(tile, "ImageTransparency", 0.2)
					fadeIn(icon, "ImageTransparency", 0.2)
					tiles[#tiles + 1] = { scale = scale, delay = 0.2 + 0.06 * #tiles }
					card.conns[#card.conns + 1] = tile.InputBegan:Connect(function(input)
						if isTap(input) and not card.closing then
							tween(scale, 0.08, { Scale = 0.86 })
						end
					end)
					card.conns[#card.conns + 1] = tile.InputEnded:Connect(function(input)
						if isTap(input) and not card.closing then
							tween(scale, 0.3, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
						end
					end)
					card.conns[#card.conns + 1] = tile.Activated:Connect(function()
						if not card.closing then
							onTap()
						end
					end)
					return icon
				end

				local function action(name)
					callHook("OnCloudScriptAction", name, data)
				end

				local GREEN = Color3.fromRGB(30, 201, 151)
				local BAD = Color3.fromRGB(255, 90, 90)
				local RUN_BLUE = Color3.fromRGB(70, 150, 255)

				local function errorToast(title, text)
					pcall(showToast, { style = "error", title = title, text = text })
				end

				local function iconScale(icon)
					local sc = icon:FindFirstChild("FxScale")
					if not sc then
						sc = new("UIScale", { Name = "FxScale", Parent = icon })
					end
					return sc
				end

				local function squash(icon, low, high)
					if not icon or card.dead then
						return
					end
					local sc = iconScale(icon)
					sc.Scale = low or 0.6
					local tw = tween(sc, 0.18, { Scale = high or 1.28 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
					tw.Completed:Once(function()
						if not card.dead then
							tween(sc, 0.35, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
						end
					end)
				end

				local function burst(icon, glowImage, delay)
					local tile = icon and icon.Parent
					if not tile or card.dead then
						return
					end
					task.delay(delay or 0, function()
						if card.dead or not tile.Parent then
							return
						end
						local glow = new("ImageLabel", {
							Name = "FxGlow",
							Image = glowImage,
							ImageTransparency = 0.1,
							ScaleType = Enum.ScaleType.Fit,
							AnchorPoint = Vector2.new(0.5, 0.5),
							Position = UDim2.fromScale(0.5, 0.5),
							Size = UDim2.fromScale(1.1, 1.1),
							BackgroundTransparency = 1,
							BorderSizePixel = 0,
							ZIndex = 98,
							Parent = tile,
						})
						tween(glow, 0.7, { Size = UDim2.fromScale(2.7, 2.7), ImageTransparency = 1 })
						task.delay(0.8, function()
							pcall(function()
								glow:Destroy()
							end)
						end)
					end)
				end

				local function ghost(icon, dx, dy, grow)
					local tile = icon and icon.Parent
					if not tile or card.dead then
						return
					end
					local g = icon:Clone()
					g.Name = "FxGhost"
					g.ZIndex = 102
					for _, child in ipairs(g:GetChildren()) do
						if child:IsA("UIScale") then
							child:Destroy()
						end
					end
					g.Parent = tile
					local sc = new("UIScale", { Scale = 1, Parent = g })
					tween(g, 0.55, {
						Position = UDim2.fromScale(0.5 + dx, 0.5 + dy),
						ImageTransparency = 1,
					}, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
					tween(sc, 0.55, { Scale = grow or 1.3 })
					task.delay(0.65, function()
						pcall(function()
							g:Destroy()
						end)
					end)
				end

				local function flashIcon(icon, color)
					if not icon or card.dead then
						return
					end
					local base = icon:GetAttribute("BaseColor")
					if not base then
						base = icon.ImageColor3
						icon:SetAttribute("BaseColor", base)
					end
					icon.ImageColor3 = color
					tween(icon, 0.7, { ImageColor3 = base }, Enum.EasingStyle.Quad)
				end

				local function fxCopy(icon)
					flashIcon(icon, GREEN)
					squash(icon, 0.6, 1.25)
					burst(icon, A.ToastGlowSuccess, 0)
					ghost(icon, 0, -0.9, 1.35)
				end

				local function fxExecute(icon)
					flashIcon(icon, RUN_BLUE)
					squash(icon, 0.55, 1.35)
					burst(icon, A.ToastGlow, 0)
					burst(icon, A.ToastGlow, 0.18)
					ghost(icon, 0.75, 0, 1.5)
				end

				local function fxFail(icon)
					if not icon or card.dead then
						return
					end
					flashIcon(icon, BAD)
					burst(icon, A.ToastGlowError, 0)
					task.spawn(function()
						for _, rot in ipairs({ -14, 12, -8, 5, 0 }) do
							if card.dead then
								return
							end
							icon.Rotation = rot
							task.wait(0.055)
						end
					end)
				end

				local function getSource()
					if type(data.script) == "string" and string.find(data.script, "%S") then
						return data.script
					end
					local info = fetchDetails(data.slug)
					if info and type(info.script) == "string" and string.find(info.script, "%S") then
						data.script = info.script
						return info.script
					end
					return nil
				end

				local function getRunSource()
					if data.slug then
						local info = fetchDetails(data.slug)
						if info and type(info.script) == "string" and string.find(info.script, "%S") then
							data.script = info.script
							return info.script
						end
					end
					return getSource()
				end

				local busy = {}
				local function perform(name, icon, work)
					if busy[name] or card.dead then
						return
					end
					busy[name] = true
					task.spawn(function()
						local ok, err = pcall(work)
						if not ok then
							logWarn(
								"The script card tile '" .. name .. "' failed: " .. tostring(err),
								"the script could not be downloaded or something it needs is missing",
								"tap the tile again; if it keeps failing check your connection"
							)
							fxFail(icon)
						end
						task.wait(0.5)
						busy[name] = nil
					end)
				end

				local starIcon, editIcon, copyIcon, runIcon

				starIcon = makeTile("FavouriteTile", UDim2.fromScale(0.675, 1), UDim2.fromScale(0.112, 0.133), 1.125, A.SmallTile,
					favs[data.slug] and A.StarOnIcon or A.StarIcon, UDim2.fromScale(0.75, 0.75), STAR_YELLOW, function()
						toggleFav(data)
						starIcon.Image = favs[data.slug] and A.StarOnIcon or A.StarIcon
						action("favourite")
					end)

				editIcon = makeTile("EditTile", UDim2.fromScale(0.78, 1), UDim2.fromScale(0.112, 0.133), 1.125, A.SmallTile,
					A.EditIcon, UDim2.fromScale(0.75, 0.75), nil, function()
						perform("edit", editIcon, function()
							local src = getSource()
							if card.dead then
								return
							end
							if not src then
								fxFail(editIcon)
								errorToast("Edit", "Couldn't get the script. Check your connection")
								return
							end
							if not homeRefs.openInEditor then
								fxFail(editIcon)
								errorToast("Edit", "The editor is not available")
								return
							end
							flashIcon(editIcon, GREEN)
							action("edit")
							local okOpen, target, problem = pcall(homeRefs.openInEditor, data.title, src)
							if not okOpen then
								problem, target = target, nil
							end
							if card.dead then
								return
							end
							if problem then
								logWarn(
									"The Edit tile could not open the editor properly: " .. tostring(problem),
									"a piece of the Executor page (file list / code box) failed while the script was added",
									"the reason is shown in the red toast; tell it to whoever maintains the Executor page"
								)
								fxFail(editIcon)
								errorToast("Edit", "Editor problem: " .. string.sub(tostring(problem), 1, 90))
							end
							if okOpen then
								startClose()
							end
						end)
					end)

				copyIcon = makeTile("CopyTile", UDim2.fromScale(0.885, 1), UDim2.fromScale(0.112, 0.133), 1.125, A.SmallTile,
					A.CopyIcon, UDim2.fromScale(0.75, 0.75), nil, function()
						perform("copy", copyIcon, function()
							local src = getSource()
							if card.dead then
								return
							end
							if not src then
								fxFail(copyIcon)
								errorToast("Copy", "Couldn't get the script. Check your connection")
								return
							end
							Sys.copy(src)
							fxCopy(copyIcon)
							action("copy")
						end)
					end)

				runIcon = makeTile("ExecuteTile", UDim2.fromScale(1.06, 1.1075), UDim2.fromScale(0.35, 0.35), 1.117, A.RunTile,
					A.RunIcon, UDim2.fromScale(0.3, 0.3), nil, function()
						perform("execute", runIcon, function()
							local src = getRunSource()
							if not src then
								fxFail(runIcon)
								errorToast("Execute", "Couldn't get the script. Check your connection")
								return
							end
							local title = data.title or "Cloud Script"
							local started = os.clock()
							local opts = {
								quiet = true,
								onError = function(msg)
									if os.clock() - started < 3 then
										fxFail(runIcon)
										errorToast("Execute", "Script error: " .. string.sub(msg, 1, 90))
									end
								end,
							}
							local called, ok, why, kind = callHook("OnRun", title, src, opts)
							if called and ok == false and kind == "syntax" then
								local info = fetchDetails(data.slug)
								if info and type(info.script) == "string" and info.script ~= src and string.find(info.script, "%S") then
									data.script = info.script
									called, ok, why, kind = callHook("OnRun", title, info.script, opts)
								end
							end
							if not called then
								fxFail(runIcon)
								errorToast("Execute", "Execute is not available (Hooks.OnRun)")
								return
							end
							if ok == false then
								fxFail(runIcon)
								errorToast("Execute", tostring(why or "The script could not run"))
								return
							end
							fxExecute(runIcon)
							pcall(glowWindow)
							action("execute")
						end)
					end)

				for _, f in ipairs(card.fades) do
					TweenService:Create(f.inst, TweenInfo.new(OPEN_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, false, f.delay), { [f.prop] = f.target }):Play()
				end
				TweenService:Create(inner, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Position = UDim2.fromScale(0, 0) }):Play()
				TweenService:Create(glowScale, TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out, 0, false, 0.05), { Scale = 1 }):Play()
				for _, t in ipairs(tiles) do
					TweenService:Create(t.scale, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out, 0, false, t.delay), { Scale = 1 }):Play()
				end
				task.delay(OPEN_TIME + 0.2, function()
					if card.dead or card.closing then
						return
					end
					card.breath = TweenService:Create(glow, TweenInfo.new(2.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { ImageTransparency = 0.4 })
					card.breath:Play()
				end)

				local function setPicture(asset, url)
					if card.dead or type(asset) ~= "string" then
						return
					end
					bg.Image = asset
					bg.ImageColor3 = Color3.new(1, 1, 1)
					thumb.Image = asset
					applyTrim(thumb, url)
				end
				task.spawn(function()
					local asset = data.imageUrl and imageAssets[data.imageUrl]
					if not asset and data.imageUrl then
						local ok, result = pcall(loadAsset, data.imageUrl, data.imageName, data.imageExt)
						asset = ok and result or nil
					end
					local usedUrl = asset and data.imageUrl or nil
					if not asset and not data.universal then
						asset = gameIconFor(data.gameId)
					end
					if asset and alive then
						setPicture(asset, usedUrl)
					end
				end)

				task.spawn(function()
					local info = fetchDetails(data.slug)
					if card.dead or not alive then
						return
					end
					if info then
						data.features = info.features
						data.updatedAt = data.updatedAt or info.updatedAt
						data.script = data.script or info.script
						if not data.createdAt and info.createdAt then
							data.createdAt = info.createdAt
							createdValue.Text = agoText(info.createdAt)
						end
						descText.Text = info.features ~= "" and info.features or "No description."
					else
						descText.Text = "Couldn't load the description. Check your connection and open the script again."
					end
				end)
			end
		end

		layout = function()
			local size = unscaledSize(scroll)
			local W, H = size.X, size.Y
			if W < 40 or H < 40 then
				return
			end
			local padX = math.floor(W * 0.03)
			local innerW = W - padX * 2
			local fs = math.max(8, math.floor(H * 0.034))
			local lift = 0

			lets.Position = UDim2.fromOffset(0, 0)
			lets.Size = UDim2.fromOffset(math.floor(innerW * 0.3), math.floor(H * 0.045))
			title.Position = UDim2.fromOffset(0, math.floor(H * 0.05))
			title.Size = UDim2.fromOffset(math.floor(innerW * 0.3), math.floor(H * 0.08))
			topFilters.row.Position = UDim2.fromOffset(0, math.floor(H * 0.15))
			topFilters.row.Size = UDim2.fromOffset(math.floor(innerW * 0.5), math.floor(H * 0.1))

			local logoW = math.floor(innerW * 0.15)
			local logoH = math.floor(logoW / 2.098)
			logo.Position = UDim2.fromOffset(innerW, 0)
			logo.Size = UDim2.fromOffset(logoW, logoH)
			powered.Position = UDim2.fromOffset(math.floor(innerW * 0.85), math.floor(H * 0.075))
			powered.Size = UDim2.fromOffset(math.floor(innerW * 0.13), math.floor(H * 0.1))

			search.Position = UDim2.fromOffset(innerW, math.floor(H * 0.175))
			search.Size = UDim2.fromOffset(math.floor(innerW * 0.25), math.floor(H * 0.095))
			search.TextSize = math.max(8, math.floor(H * 0.034))

			local barTop = math.floor(H * 0.27)
			local cardH = math.floor(H * 0.43)
			local barCardW = math.floor(cardH / CARD_RATIO)
			local maxCardW = math.floor(innerW / 2.3)
			if barCardW > maxCardW then
				barCardW = maxCardW
				cardH = math.floor(barCardW * CARD_RATIO)
			end
			bar.Position = UDim2.fromOffset(0, barTop)
			bar.Size = UDim2.fromOffset(innerW, cardH)
			barGeo.w, barGeo.h, barGeo.cx = barCardW, cardH, math.floor(innerW / 2)
			if barFeed.needInit and #barFeed.cards > 0 then
				barFeed.needInit = false
				barFeed.focus = #barFeed.cards >= 3 and 2 or 1
			end
			arrangeBar(false)
			barStatus.Position = UDim2.fromOffset(0, barTop)
			barStatus.Size = UDim2.fromOffset(innerW, cardH)

			subtitle.Position = UDim2.fromOffset(0, math.floor(H * 0.75) - lift)
			subtitle.Size = UDim2.fromOffset(math.floor(innerW * 0.3), math.floor(H * 0.045))
			allLabel.Position = UDim2.fromOffset(0, math.floor(H * 0.795) - lift)
			allLabel.Size = UDim2.fromOffset(math.floor(innerW * 0.3), math.floor(H * 0.08))
			gridFilters.row.AnchorPoint = Vector2.new(1, 0)
			gridFilters.row.Position = UDim2.fromOffset(innerW, math.floor(H * 0.79) - lift)
			gridFilters.row.Size = UDim2.fromOffset(math.floor(innerW * 0.5), math.floor(H * 0.1))
			hubUI.place(innerW, H, fs)

			local g = math.floor(H * 0.1)
			local gap = math.max(2, math.floor(gui.AbsoluteSize.Y * 12 / 1080 + 0.5))
			for _, group in ipairs({ topFilters, gridFilters }) do
				group.list.Padding = UDim.new(0, gap)
				for _, entry in pairs(group.buttons) do
					entry.button.Size = UDim2.fromOffset(g * 2, g)
					local limit = entry.button:FindFirstChild("SizeLimit")
					if limit then
						limit.MaxTextSize = math.max(8, math.floor(g * 0.5))
					end
					entry.button.TextColor3 = (group.current == entry.key) and TEXT or DIM_TEXT
					entry.dot.Size = UDim2.fromOffset(g, g)
					entry.dot.Position = UDim2.fromScale(0.5, 0.5)
				end
			end

			local gridTop = math.floor(H * 0.9) - lift
			local gap = math.floor(W * 0.027)
			local cellW = math.floor((innerW - gap * (COLUMNS - 1)) / COLUMNS)
			local cellH = math.floor(cellW * CARD_RATIO)
			local rows = math.ceil(#gridFeed.cards / COLUMNS)
			local gridH = rows > 0 and (rows * cellH + (rows - 1) * gap) or 0
			gridLayout.CellSize = UDim2.fromOffset(cellW, cellH)
			gridLayout.CellPadding = UDim2.fromOffset(gap, gap)
			gridHolder.Position = UDim2.fromOffset(0, gridTop)
			gridHolder.Size = UDim2.fromOffset(innerW, gridH)

			local footerH = math.floor(H * 0.12)
			footer.Position = UDim2.fromOffset(0, gridTop + gridH + math.floor(H * 0.01))
			footer.Size = UDim2.fromOffset(innerW, footerH)
			barStatus.TextSize = fs
			footer.TextSize = fs

			local total = gridTop + gridH + math.floor(H * 0.01) + footerH + math.floor(H * 0.05)
			inner.Position = UDim2.fromOffset(padX, 0)
			inner.Size = UDim2.fromOffset(innerW, total)
			scroll.CanvasSize = UDim2.fromOffset(0, total)
		end

		checkMore = function()
			if not page.Visible or not alive then
				return
			end
			local s = unscaledSize(scroll)
			if scroll.CanvasPosition.Y + s.Y >= scroll.CanvasSize.Y.Offset - s.Y * MORE_MARGIN then
				gridFeed.loadMore()
			end
			if barFeed.focus >= #barFeed.cards - 3 then
				barFeed.loadMore()
			end
		end

		scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
		scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(checkMore)

		do
			local lastSearch = ""
			local function runSearch(raw)
				local text = string.match(raw or "", "^%s*(.-)%s*$") or ""
				search.Text = text
				if text == lastSearch then
					return
				end
				lastSearch = text
				barFeed.search = text
				gridFeed.search = text
				serverSearch = text
				if not loaded then
					return
				end
				if scriptMode == "local" then
					hubRefresh()
				elseif scriptMode == "cloud" then
					if barSpec ~= "trending" then
						barFeed.reset(barSpec)
					end
					gridFeed.reset(gridSpec)
				elseif scriptMode == "server" then
					resetServerMemo()
					barFeed.reset("server")
					gridFeed.reset("server")
				end
			end
			resetSearch = function()
				lastSearch = ""
				search.Text = ""
				barFeed.search, gridFeed.search = "", ""
				serverSearch = ""
			end
			local tap = inner:FindFirstChild("CloudSearchTap")
			if tap then
				tap.Activated:Connect(function()
					local findingServer = scriptMode == "server"
					openInstantCode({
						title = findingServer and "Find Server" or "Search Some Script",
						placeholder = findingServer and "Find server..." or nil,
						text = lastSearch,
						allowEmpty = true,
						hideGui = true,
						onSubmit = runSearch,
					})
				end)
			end
		end

		topFilters.select(barSpec, true)
		gridFilters.select(gridSpec, true)
		task.defer(layout)

		do
			local MODES = {
				{ key = "cloud", text = "CloudScripts ☁️" },
				{ key = "server", text = "Server 🌐" },
				{ key = "local", text = "LocalScripts 📂" },
			}
			local VIEW = {
				cloud = { header = "Best Scripts", subtitle = "Explore categories" },
				server = { header = "Server", subtitle = "Find server" },
				["local"] = { header = "Favourite Scripts", subtitle = "Explore your saved scripts" },
			}
			local MODE_TEXT = {}
			for _, m in ipairs(MODES) do
				MODE_TEXT[m.key] = m.text
			end

			local layer = new("Frame", {
				Name = "ScriptsSwitchLayer",
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.fromScale(1, 0),
				Size = content.Size,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Visible = page.Visible,
				ZIndex = 44,
				Parent = main,
			})
			content:GetPropertyChangedSignal("Size"):Connect(function()
				layer.Size = content.Size
			end)

			local tap = new("TextButton", {
				Name = "ScriptsSwitchTap",
				Text = "",
				AutoButtonColor = false,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				ZIndex = 1,
				Parent = layer,
			})
			local function syncTap()
				tap.AnchorPoint = pill.AnchorPoint
				tap.Position = pill.Position
				tap.Size = pill.Size
			end
			for _, prop in ipairs({ "Position", "Size", "AnchorPoint" }) do
				pill:GetPropertyChangedSignal(prop):Connect(syncTap)
			end
			syncTap()

			local pressScale = pillButton:FindFirstChildOfClass("UIScale")
			tap.InputBegan:Connect(function(input)
				if pressScale and isTap(input) then
					tween(pressScale, 0.08, { Scale = 0.9 })
				end
			end)
			tap.InputEnded:Connect(function(input)
				if pressScale and isTap(input) then
					tween(pressScale, 0.12, { Scale = 1 })
				end
			end)

			local blocker = new("TextButton", {
				Name = "ScriptsSwitchBlocker",
				Text = "",
				AutoButtonColor = false,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Size = UDim2.fromScale(1, 1),
				Visible = false,
				ZIndex = 2,
				Parent = layer,
			})

			local dropScale = new("UIScale", { Scale = 1 })
			local dropdown = new("Frame", {
				Name = "ScriptsSwitchDropdown",
				BackgroundColor3 = Color3.new(0, 0, 0),
				BackgroundTransparency = 0.2,
				BorderSizePixel = 0,
				Active = true,
				Visible = false,
				ZIndex = 3,
				Parent = layer,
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
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0.02, 0),
				}),
				dropScale,
			})

			local rows = {}
			local isOpen = false
			local dropTween

			local function placeDropdown()
				local px, py = pill.Position.X, pill.Position.Y
				dropdown.AnchorPoint = Vector2.new(0, 0)
				dropdown.Position = UDim2.new(px.Scale, px.Offset, py.Scale + pill.Size.Y.Scale / 2 + 0.012, py.Offset)
				dropdown.Size = UDim2.fromScale(pill.Size.X.Scale * 1.18, pill.Size.Y.Scale * 3.2)
			end

			local function setOpen(open)
				if open == isOpen then
					return
				end
				isOpen = open
				if dropTween then
					dropTween:Cancel()
					dropTween = nil
				end
				if open then
					placeDropdown()
					blocker.Visible = true
					dropdown.Visible = true
					dropScale.Scale = 0.85
					dropdown.BackgroundTransparency = 1
					tween(dropdown, 0.15, { BackgroundTransparency = 0.2 })
					dropTween = tween(dropScale, 0.25, { Scale = 1 }, Enum.EasingStyle.Back)
				else
					blocker.Visible = false
					dropdown.Visible = false
				end
			end

			local function applyMode(key)
				local view = VIEW[key]
				if not view then
					return
				end
				local isCloud, isServer, isLocal = key == "cloud", key == "server", key == "local"
				if (isServer or scriptMode == "server") and resetSearch then
					resetSearch()
				end
				scriptMode = key

				pillButton.Text = MODE_TEXT[key]
				title.Text = view.header
				subtitle.Text = view.subtitle
				allLabel.Text = isCloud and (gridFilters.texts[gridSpec] or "All") or "All"

				topFilters.row.Visible = isCloud or isServer
				local newestFilter = topFilters.buttons.newest
				if newestFilter then
					newestFilter.button.Visible = not isServer
				end
				topFilters.select(isServer and serverSort or barSpec, true)
				gridFilters.row.Visible = isCloud
				bar.Visible = true
				allLabel.Visible = not isLocal
				hubUI.show(isLocal)
				search.Visible = true
				search.PlaceholderText = isServer and "Find server..." or "Search..."
				local searchTap = inner:FindFirstChild("CloudSearchTap")
				if searchTap then
					searchTap.Visible = true
				end
				logo.Visible = not isLocal
				powered.Visible = not isLocal
				logo.Image = isServer and A.ServerLogo or A.ScriptBloxLogo
				powered.TextColor3 = isServer and SERVER_POWERED_COLOR or POWERED_COLOR

				for rowKey, row in pairs(rows) do
					row.FontFace = rowKey == key and FONT.Title or FONT.Heading
				end

				loaded = true
				scroll.CanvasPosition = Vector2.new(0, 0)
				if isServer then
					resetServerMemo()
				end
				if isCloud then
					barFeed.reset(barSpec)
					gridFeed.reset(gridSpec)
				elseif isServer then
					barFeed.reset("server")
					gridFeed.reset("server")
				else
					hubRefresh()
				end
				layout()
				callHook("OnScriptHubMode", key)
			end

			for i, m in ipairs(MODES) do
				local row = new("TextButton", {
					Name = "Option_" .. m.key,
					Text = m.text,
					FontFace = m.key == scriptMode and FONT.Title or FONT.Heading,
					TextColor3 = TEXT,
					TextScaled = true,
					AutoButtonColor = false,
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					Size = UDim2.fromScale(1, 0.3),
					LayoutOrder = i,
					ZIndex = 4,
					Parent = dropdown,
				})
				pressFx(row)
				rows[m.key] = row
				row.Activated:Connect(function()
					setOpen(false)
					if scriptMode ~= m.key then
						applyMode(m.key)
					end
				end)
			end

			tap.Activated:Connect(function()
				setOpen(not isOpen)
			end)
			blocker.Activated:Connect(function()
				setOpen(false)
			end)

			page:GetPropertyChangedSignal("Visible"):Connect(function()
				layer.Visible = page.Visible
				if not page.Visible then
					setOpen(false)
				end
			end)
			main:GetPropertyChangedSignal("Visible"):Connect(function()
				if not main.Visible then
					setOpen(false)
				end
			end)
		end

		cloudRefs.page = page
		cloudRefs.pill = pill
		cloudRefs.scroll = scroll
		cloudRefs.onShow = function()
			task.defer(layout)
			if loaded then
				return
			end
			loaded = true
			barFeed.reset(barSpec)
			gridFeed.reset(gridSpec)
		end
	end

	local okCloud, errCloud = pcall(buildCloudPage)
	if not okCloud then
		logWarn(
			"The Cloud Scripts page failed to build: " .. tostring(errCloud),
			"something it needs (the content frame, a font or an asset id) was renamed or removed",
			"the rest of the UI keeps working - the cloud tab stays empty until that is fixed"
		)
	end
end

local UiLang = { index = 1 }
do
	local RAW = {
		{ "Welcome", "Benvenuto", "Chào mừng", "Bem-vindo", "Selamat datang", "Добро пожаловать", "Willkommen", "Bienvenido", "Bienvenue", "欢迎", "ようこそ", "مرحبًا بك", "स्वागत है", "ยินดีต้อนรับ" },
		{ "Best Scripts", "Migliori script", "Script hay nhất", "Melhores scripts", "Skrip terbaik", "Лучшие скрипты", "Beste Skripte", "Mejores scripts", "Meilleurs scripts", "最佳脚本", "おすすめスクリプト", "أفضل السكربتات", "सर्वश्रेष्ठ स्क्रिप्ट", "สคริปต์ยอดเยี่ยม" },
		{ "Finding the best scripts...", "Cerco i migliori script...", "Đang tìm script hay nhất...", "Procurando os melhores scripts...", "Mencari skrip terbaik...", "Поиск лучших скриптов...", "Suche die besten Skripte...", "Buscando los mejores scripts...", "Recherche des meilleurs scripts...", "正在查找最佳脚本...", "おすすめスクリプトを検索中...", "جارٍ البحث عن أفضل السكربتات...", "सर्वश्रेष्ठ स्क्रिप्ट खोज रहे हैं...", "กำลังค้นหาสคริปต์ยอดเยี่ยม..." },
		{ "No scripts found. Tap to try again", "Nessuno script trovato. Tocca per riprovare", "Không tìm thấy script. Chạm để thử lại", "Nenhum script encontrado. Toque para tentar novamente", "Skrip tidak ditemukan. Ketuk untuk coba lagi", "Скрипты не найдены. Нажмите, чтобы повторить", "Keine Skripte gefunden. Tippen, um es erneut zu versuchen", "No se encontraron scripts. Toca para reintentar", "Aucun script trouvé. Touchez pour réessayer", "未找到脚本。点击重试", "スクリプトが見つかりません。タップして再試行", "لم يتم العثور على سكربتات. اضغط للمحاولة مرة أخرى", "कोई स्क्रिप्ट नहीं मिली। दोबारा कोशिश करने के लिए टैप करें", "ไม่พบสคริปต์ แตะเพื่อลองอีกครั้ง" },
		{ "Couldn't load scripts. Tap to try again", "Impossibile caricare gli script. Tocca per riprovare", "Không thể tải script. Chạm để thử lại", "Não foi possível carregar os scripts. Toque para tentar novamente", "Gagal memuat skrip. Ketuk untuk coba lagi", "Не удалось загрузить скрипты. Нажмите, чтобы повторить", "Skripte konnten nicht geladen werden. Tippen, um es erneut zu versuchen", "No se pudieron cargar los scripts. Toca para reintentar", "Impossible de charger les scripts. Touchez pour réessayer", "无法加载脚本。点击重试", "スクリプトを読み込めませんでした。タップして再試行", "تعذر تحميل السكربتات. اضغط للمحاولة مرة أخرى", "स्क्रिप्ट लोड नहीं हो सकीं। दोबारा कोशिश करने के लिए टैप करें", "โหลดสคริปต์ไม่ได้ แตะเพื่อลองอีกครั้ง" },
		{ "Let's talk", "Parliamo", "Hãy trò chuyện", "Vamos conversar", "Ayo ngobrol", "Давайте поговорим", "Lass uns reden", "Hablemos", "Parlons", "聊聊吧", "話しましょう", "لنتحدث", "चलो बात करें", "มาคุยกัน" },
		{ "Hello! I'm Arcy!", "Ciao! Sono Arcy!", "Xin chào! Tôi là Arcy!", "Olá! Eu sou Arcy!", "Halo! Saya Arcy!", "Привет! Я Arcy!", "Hallo! Ich bin Arcy!", "Hola! Soy Arcy!", "Bonjour! Je suis Arcy!", "你好！我是 Arcy！", "こんにちは！私は Arcy です！", "مرحبًا! أنا Arcy!", "नमस्ते! मैं Arcy हूँ!", "สวัสดี! ฉันคือ Arcy!" },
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
		{ "Arcy is still answering your previous question.", "Arcy sta ancora rispondendo alla tua domanda precedente.", "Arcy vẫn đang trả lời câu hỏi trước của bạn.", "O Arcy ainda está respondendo à sua pergunta anterior.", "Arcy masih menjawab pertanyaan Anda sebelumnya.", "Arcy всё ещё отвечает на ваш предыдущий вопрос.", "Arcy beantwortet noch deine vorherige Frage.", "Arcy sigue respondiendo tu pregunta anterior.", "Arcy répond encore à votre question précédente.", "Arcy 仍在回答你之前的问题。", "Arcy はまだ前の質問に回答中です。", "لا يزال Arcy يجيب على سؤالك السابق.", "Arcy अभी भी आपके पिछले प्रश्न का उत्तर दे रहा है।", "Arcy ยังตอบคำถามก่อนหน้าของคุณอยู่" },
		{ "Both AI providers failed. Please try again.", "Entrambi i provider AI hanno fallito. Riprova.", "Cả hai nhà cung cấp AI đều thất bại. Vui lòng thử lại.", "Ambos os provedores de IA falharam. Tente novamente.", "Kedua penyedia AI gagal. Silakan coba lagi.", "Оба ИИ-провайдера не ответили. Попробуйте снова.", "Beide KI-Anbieter sind fehlgeschlagen. Bitte versuche es erneut.", "Ambos proveedores de IA fallaron. Inténtalo de nuevo.", "Les deux fournisseurs d'IA ont échoué. Veuillez réessayer.", "两个 AI 服务均失败。请重试。", "両方のAIプロバイダーが失敗しました。もう一度お試しください。", "فشل كلا مزودي الذكاء الاصطناعي. حاول مرة أخرى.", "दोनों AI प्रदाता विफल रहे। कृपया पुनः प्रयास करें।", "ผู้ให้บริการ AI ทั้งสองล้มเหลว โปรดลองอีกครั้ง" },
		{ "Confirm to insert this response into the Editor.", "Conferma per inserire questa risposta nell'editor.", "Xác nhận để chèn câu trả lời này vào trình soạn thảo.", "Confirme para inserir esta resposta no editor.", "Konfirmasi untuk menyisipkan jawaban ini ke editor.", "Подтвердите, чтобы вставить этот ответ в редактор.", "Bestätigen, um diese Antwort in den Editor einzufügen.", "Confirma para insertar esta respuesta en el editor.", "Confirmez pour insérer cette réponse dans l'éditeur.", "确认后将此回复插入编辑器。", "確認すると、この回答がエディタに挿入されます。", "أكّد لإدراج هذه الإجابة في المحرر.", "इस उत्तर को एडिटर में डालने के लिए पुष्टि करें।", "ยืนยันเพื่อแทรกคำตอบนี้ลงในตัวแก้ไข" },
		{ "Confirm", "Conferma", "Xác nhận", "Confirmar", "Konfirmasi", "Подтвердить", "Bestätigen", "Confirmar", "Confirmer", "确认", "確認", "تأكيد", "पुष्टि करें", "ยืนยัน" },
		{ "Ok", "Ok", "Ok", "Ok", "Ok", "Ок", "Ok", "Ok", "Ok", "好的", "OK", "حسنًا", "ठीक है", "ตกลง" },
		{ "Instant code with Arcy", "Codice istantaneo con Arcy", "Mã tức thì với Arcy", "Código instantâneo com o Arcy", "Kode instan dengan Arcy", "Мгновенный код с Arcy", "Sofort-Code mit Arcy", "Código instantáneo con Arcy", "Code instantané avec Arcy", "用 Arcy 即时生成代码", "Arcy でインスタントコード", "كود فوري مع Arcy", "Arcy के साथ तुरंत कोड", "โค้ดทันทีกับ Arcy" },
		{ "Walkspeed script...", "Script velocità di camminata...", "Script tốc độ chạy...", "Script de velocidade...", "Skrip kecepatan jalan...", "Скрипт скорости ходьбы...", "Laufgeschwindigkeits-Skript...", "Script de velocidad...", "Script de vitesse de marche...", "行走速度脚本...", "歩行速度スクリプト...", "سكربت سرعة المشي...", "वॉकस्पीड स्क्रिप्ट...", "สคริปต์ความเร็วการเดิน..." },
		{ "Renamed to New One", "Rinominato in uno nuovo", "Đổi thành tên mới", "Renomeado para um novo", "Diganti nama baru", "Переименовано в новое", "In neuen Namen umbenannt", "Renombrado a uno nuevo", "Renommé en un nouveau nom", "重命名为新名称", "新しい名前に変更", "تمت إعادة التسمية إلى اسم جديد", "नया नाम दिया गया", "เปลี่ยนเป็นชื่อใหม่" },
		{ "Renamed...", "Rinominato...", "Đã đổi tên...", "Renomeado...", "Diganti nama...", "Переименовано...", "Umbenannt...", "Renombrado...", "Renommé...", "已重命名...", "名前を変更しました...", "تمت إعادة التسمية...", "नाम बदला गया...", "เปลี่ยนชื่อแล้ว..." },
		{ "Song", "Canzone", "Bài hát", "Música", "Lagu", "Песня", "Lied", "Canción", "Chanson", "歌曲", "曲", "الأغنية", "गाना", "เพลง" },
		{ "That is not a song id", "Questo non è un ID di canzone", "Đây không phải ID bài hát", "Este não é um ID de música", "Itu bukan ID lagu", "Это не ID песни", "Das ist keine Lied-ID", "Ese no es un ID de canción", "Ce n'est pas un ID de chanson", "这不是歌曲 ID", "これは曲IDではありません", "هذا ليس معرّف أغنية", "यह गाने की आईडी नहीं है", "นี่ไม่ใช่ ID เพลง" },
		{ "Could not find that song id", "Impossibile trovare quell'ID canzone", "Không tìm thấy ID bài hát đó", "Não foi possível encontrar esse ID de música", "ID lagu itu tidak ditemukan", "Не удалось найти этот ID песни", "Diese Lied-ID wurde nicht gefunden", "No se encontró ese ID de canción", "Impossible de trouver cet ID de chanson", "找不到该歌曲 ID", "その曲IDが見つかりません", "تعذر العثور على معرّف الأغنية هذا", "वह गाने की आईडी नहीं मिली", "ไม่พบ ID เพลงนั้น" },
		{ "That id is not a sound", "Quell'ID non è un suono", "ID đó không phải âm thanh", "Esse ID não é um som", "ID itu bukan suara", "Этот ID не является звуком", "Diese ID ist kein Sound", "Ese ID no es un sonido", "Cet ID n'est pas un son", "该 ID 不是音频", "そのIDはサウンドではありません", "هذا المعرّف ليس صوتًا", "वह आईडी साउंड नहीं है", "ID นั้นไม่ใช่เสียง" },
		{ "Arceus Intelligence is not available, please try again later", "Arceus Intelligence non è disponibile, riprova più tardi", "Arceus Intelligence hiện không khả dụng, vui lòng thử lại sau", "O Arceus Intelligence não está disponível, tente novamente mais tarde", "Arceus Intelligence tidak tersedia, silakan coba lagi nanti", "Arceus Intelligence недоступен, попробуйте позже", "Arceus Intelligence ist nicht verfügbar, bitte versuche es später erneut", "Arceus Intelligence no está disponible, inténtalo más tarde", "Arceus Intelligence n'est pas disponible, veuillez réessayer plus tard", "Arceus Intelligence 暂不可用，请稍后重试", "Arceus Intelligence は現在利用できません。後でもう一度お試しください", "Arceus Intelligence غير متاح، حاول مرة أخرى لاحقًا", "Arceus Intelligence उपलब्ध नहीं है, कृपया बाद में पुनः प्रयास करें", "Arceus Intelligence ไม่พร้อมใช้งาน โปรดลองอีกครั้งภายหลัง" },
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
		ArcyAI.Language = (current > 1 and englishName) or nil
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
				for inst, rec in pairs(tracked) do
					local now = inst[rec.prop]
					if now ~= rec.shown then
						rec.orig = now
						apply(inst, rec)
					end
				end
			end
		end
	end)
end

do
	local function buildIntelligencePage()
		local MarketplaceService = game:GetService("MarketplaceService")
		local RunService = game:GetService("RunService")
		local AssetService = game:GetService("AssetService")

		local LANGS = {
			{ code = "EN", colors = { "#00247D", "#FFFFFF", "#CF142B" }, label = { "English", "Inglese", "Tiếng Anh", "Inglês", "Inggris", "Английский", "Englisch", "Inglés", "Anglais", "英语", "英語", "الإنجليزية", "अंग्रेज़ी", "อังกฤษ" } },
			{ code = "IT", colors = { "#008C45", "#F4F5F0", "#CD212A" }, label = { "Italian", "Italiano", "Tiếng Ý", "Italiano", "Bahasa Italia", "Итальянский", "Italienisch", "Italiano", "Italien", "意大利语", "イタリア語", "الإيطالية", "इतालवी", "ภาษาอิตาลี" } },
			{ code = "VI", colors = { "#DA251D", "#FFCD00", "#DA251D" }, label = { "Vietnamese", "Vietnamita", "Tiếng Việt", "Vietnamita", "Bahasa Vietnam", "Вьетнамский", "Vietnamesisch", "Vietnamita", "Vietnamien", "越南语", "ベトナム語", "الفيتنامية", "वियतनामी", "ภาษาเวียดนาม" } },
			{ code = "PT", colors = { "#006600", "#FF0000", "#FFCC00" }, label = { "Portuguese", "Portoghese", "Tiếng Bồ Đào Nha", "Português", "Bahasa Portugis", "Португальский", "Portugiesisch", "Portugués", "Portugais", "葡萄牙语", "ポルトガル語", "البرتغالية", "पुर्तगाली", "ภาษาโปรตุเกส" } },
			{ code = "ID", colors = { "#FF0000", "#FFFFFF", "#FF0000" }, label = { "Indonesian", "Indonesiano", "Tiếng Indonesia", "Indonésio", "Bahasa Indonesia", "Индонезийский", "Indonesisch", "Indonesio", "Indonésien", "印度尼西亚语", "インドネシア語", "الإندونيسية", "इंडोनेशियाई", "ภาษาอินโดนีเซีย" } },
			{ code = "RU", colors = { "#FFFFFF", "#0033A0", "#D52B1E" }, label = { "Russian", "Russo", "Tiếng Nga", "Russo", "Bahasa Rusia", "Русский", "Russisch", "Ruso", "Russe", "俄语", "ロシア語", "الروسية", "रूसी", "ภาษารัสเซีย" } },
			{ code = "DE", colors = { "#000000", "#DD0000", "#FFCE00" }, label = { "German", "Tedesco", "Tiếng Đức", "Alemão", "Bahasa Jerman", "Немецкий", "Deutsch", "Alemán", "Allemand", "德语", "ドイツ語", "الألمانية", "जर्मन", "ภาษาเยอรมัน" } },
			{ code = "ES", colors = { "#AA151B", "#F1BF00", "#AA151B" }, label = { "Spanish", "Spagnolo", "Tiếng Tây Ban Nha", "Espanhol", "Bahasa Spanyol", "Испанский", "Spanisch", "Español", "Espagnol", "西班牙语", "スペイン語", "الإسبانية", "स्पेनिश", "ภาษาสเปน" } },
			{ code = "FR", colors = { "#0055A4", "#FFFFFF", "#EF4135" }, label = { "French", "Francese", "Tiếng Pháp", "Francês", "Bahasa Prancis", "Французский", "Französisch", "Francés", "Français", "法语", "フランス語", "الفرنسية", "फ्रांसीसी", "ภาษาฝรั่งเศส" } },
			{ code = "ZH", colors = { "#DE2910", "#FFDE00", "#DE2910" }, label = { "Chinese", "Cinese", "Tiếng Trung", "Chinês", "Bahasa Mandarin", "Китайский", "Chinesisch", "Chino", "Chinois", "中文", "中国語", "الصينية", "चीनी", "ภาษาจีน" } },
			{ code = "JA", colors = { "#FFFFFF", "#BC002D", "#FFFFFF" }, label = { "Japanese", "Giapponese", "Tiếng Nhật", "Japonês", "Bahasa Jepang", "Японский", "Japanisch", "Japonés", "Japonais", "日语", "日本語", "اليابانية", "जापानी", "ภาษาญี่ปุ่น" } },
			{ code = "AR", colors = { "#007A3D", "#FFFFFF", "#CE1126" }, label = { "Arabic", "Arabo", "Tiếng Ả Rập", "Árabe", "Bahasa Arab", "Арабский", "Arabisch", "Árabe", "Arabe", "阿拉伯语", "アラビア語", "العربية", "अरबी", "ภาษาอาหรับ" } },
			{ code = "HI", colors = { "#FF9933", "#FFFFFF", "#138808" }, label = { "Hindi", "Hindi", "Tiếng Hin-đi", "Hindi", "Bahasa Hindi", "Хинди", "Hindi", "Hindi", "Hindi", "印地语", "ヒンディー語", "الهندية", "हिन्दी", "ภาษาฮินดี" } },
			{ code = "TH", colors = { "#A51931", "#FFFFFF", "#2D2A4A" }, label = { "Thai", "Thailandese", "Tiếng Thái", "Tailandês", "Bahasa Thailand", "Тайский", "Thailändisch", "Tailandés", "Thaï", "泰语", "タイ語", "التايلاندية", "थाई", "ไทย" } },
		}

		local TR = {
			tips_sub = {
				"ARCY TIPS",
				"SUGGERIMENTI ARCY",
				"MẸO ARCY",
				"DICAS ARCY",
				"TIP ARCY",
				"СОВЕТЫ ARCY",
				"ARCY-TIPPS",
				"CONSEJOS ARCY",
				"ASTUCES ARCY",
				"ARCY 提示",
				"ARCY のヒント",
				"نصائح ARCY",
				"ARCY युक्तियाँ",
				"เคล็ดลับ ARCY",
			},
			tips_title = {
				"Change your language",
				"Cambia lingua",
				"Thay đổi ngôn ngữ",
				"Mudar seu idioma",
				"Ubah bahasa Anda",
				"Изменить язык",
				"Sprache ändern",
				"Cambiar idioma",
				"Changer de langue",
				"更改语言",
				"言語を変更する",
				"غير لغتك",
				"अपनी भाषा बदलें",
				"เปลี่ยนภาษาของคุณ",
			},
			tips_text = {
				"Arceus Intelligence allows you to translate your interface instantly using AI, ensuring a seamless experience in any language! 🌍✨",
				"Arceus Intelligence ti permette di tradurre immediatamente la tua interfaccia utilizzando l'IA, garantendo un'esperienza fluida in qualsiasi lingua! 🌍✨",
				"Arceus Intelligence cho phép bạn dịch giao diện ngay lập tức bằng AI, đảm bảo trải nghiệm mượt mà trong bất kỳ ngôn ngữ nào! 🌍✨",
				"O Arceus Intelligence permite que você traduza sua interface instantaneamente usando IA, garantindo uma experiência perfeita em qualquer idioma! 🌍✨",
				"Arceus Intelligence memungkinkan Anda menerjemahkan antarmuka secara instan menggunakan AI, memastikan pengalaman yang mulus dalam bahasa apa pun! 🌍✨",
				"Arceus Intelligence позволяет мгновенно переводить интерфейс с помощью ИИ, обеспечивая бесшовный опыт на любом языке! 🌍✨",
				"Arceus Intelligence ermöglicht es Ihnen, Ihre Oberfläche mit KI sofort zu übersetzen und so ein nahtloses Erlebnis in jeder Sprache zu gewährleisten! 🌍✨",
				"Arceus Intelligence te permite traducir tu interfaz al instante usando IA, ¡asegurando una experiencia fluida en cualquier idioma! 🌍✨",
				"Arceus Intelligence vous permet de traduire instantanément votre interface grâce à l'IA, garantissant une expérience fluide dans n'importe quelle langue ! 🌍✨",
				"Arceus Intelligence 让您能够使用 AI 即时翻译界面，确保在任何语言下都能获得无缝体验！🌍✨",
				"Arceus Intelligence を使えば、AI でインターフェースを瞬時に翻訳でき、どの言語でもシームレスな体験が可能になります！🌍✨",
				"تتيح لك Arceus Intelligence ترجمة واجهتك على الفور باستخدام الذكاء الاصطناعي، مما يضمن تجربة سلسة بأي لغة! 🌍✨",
				"Arceus Intelligence आपको AI का उपयोग करके तुरंत आपका इंटरफ़ेस अनुवादित करने की अनुमति देता है, किसी भी भाषा में सहज अनुभव सुनिश्चित करता है! 🌍✨",
				"Arceus Intelligence ช่วยให้คุณแปลอินเทอร์เฟซของคุณได้ทันทีด้วย AI เพื่อให้แน่ใจว่าคุณจะได้รับประสบการณ์ที่ราบรื่นในทุกภาษา! 🌍✨",
			},
			translate = {
				"Translate",
				"Traduci",
				"Dịch",
				"Traduzir",
				"Terjemahkan",
				"Перевести",
				"Übersetzen",
				"Traducir",
				"Traduire",
				"翻译",
				"翻訳する",
				"ترجم",
				"अनुवाद करें",
				"แปล",
			},
			select_lang = {
				"Select a language",
				"Seleziona la lingua",
				"Chọn ngôn ngữ",
				"Selecione um idioma",
				"Pilih bahasa",
				"Выберите язык",
				"Sprache auswählen",
				"Selecciona un idioma",
				"Sélectionnez une langue",
				"选择语言",
				"言語を選択",
				"اختر لغة",
				"एक भाषा चुनें",
				"เลือกภาษา",
			},
			translate_to = {
				"Translate to {CODE}",
				"Traduci in {CODE}",
				"Dịch sang {CODE}",
				"Traduzir para {CODE}",
				"Terjemahkan ke {CODE}",
				"Перевести на {CODE}",
				"Ins {CODE} übersetzen",
				"Traducir a {CODE}",
				"Traduire en {CODE}",
				"翻译为 {CODE}",
				"{CODE} に翻訳する",
				"ترجمة إلى {CODE}",
				"{CODE} में अनुवाद करें",
				"แปลเป็น {CODE}",
			},
			translate_q = {
				"Translate?",
				"Tradurre?",
				"Dịch?",
				"Traduzir?",
				"Terjemahkan?",
				"Перевести?",
				"Übersetzen?",
				"Traducir?",
				"Traduire?",
				"翻译？",
				"翻訳する？",
				"ترجم؟",
				"अनुवाद करें?",
				"แปล?",
			},
			track_hint = {
				"Click to change song...",
				"Clicca per cambiare canzone...",
				"Nhấp để thay đổi bài hát...",
				"Clique para mudar a música...",
				"Klik untuk mengubah lagu...",
				"Нажмите, чтобы сменить песню...",
				"Klicken Sie, um das Lied zu wechseln...",
				"Haz clic para cambiar la canción...",
				"Cliquez pour changer de chanson...",
				"点击更改歌曲...",
				"曲を変更するにはクリックしてください...",
				"انقر لتغيير الأغنية...",
				"गाना बदलने के लिए क्लिक करें...",
				"คลิกเพื่อเปลี่ยนเพลง...",
			},
			hello = {
				"Hello! I'm Arcy!",
				"Ciao! Sono Arcy!",
				"Xin chào! Tôi là Arcy!",
				"Olá! Eu sou Arcy!",
				"Halo! Saya Arcy!",
				"Привет! Я Arcy!",
				"Hallo! Ich bin Arcy!",
				"Hola! Soy Arcy!",
				"Bonjour! Je suis Arcy!",
				"你好！我是 Arcy！",
				"こんにちは！私は Arcy です！",
				"مرحبًا! أنا Arcy!",
				"नमस्ते! मैं Arcy हूँ!",
				"สวัสดี! ฉันคือ Arcy!",
			},
			default_resp = {
				"What can I do for\nyou today?",
				"Cosa posso fare per te oggi?",
				"Bạn cần tôi làm gì hôm nay?",
				"O que posso fazer por você hoje?",
				"Apa yang bisa saya lakukan untuk Anda hari ini?",
				"Что я могу сделать для вас сегодня?",
				"Was kann ich heute für dich tun?",
				"¿Qué puedo hacer por ti hoy?",
				"Que puis-je faire pour vous aujourd'hui?",
				"我今天能为您做些什么？",
				"今日何をお手伝いできますか？",
				"ماذا يمكنني أن أفعل من أجلك اليوم؟",
				"मैं आज आपके लिए क्या कर सकता हूँ?",
				"วันนี้ฉันจะช่วยอะไรคุณได้บ้าง?",
			},
			placeholder = {
				"Teach me how to...",
				"Insegnami come fare...",
				"Dạy tôi cách...",
				"Ensine-me como...",
				"Ajari saya cara...",
				"Научи меня, как...",
				"Lehre mich, wie man...",
				"Enséñame cómo...",
				"Apprends-moi comment...",
				"教我如何...",
				"どうやって...するか教えて...",
				"علمني كيف...",
				"मुझे सिखाओ कैसे...",
				"สอนฉันวิธี...",
			},
			reasoning = {
				"Reasoning...",
				"Ragionamento...",
				"Đang suy luận...",
				"Raciocínio...",
				"Penalaran...",
				"Рассуждение...",
				"Überlegung...",
				"Razonando...",
				"Raisonnement...",
				"推理...",
				"推論中...",
				"التفكير...",
				"तर्क कर रहा है...",
				"กำลังให้เหตุผล...",
			},
			play_music = {
				"Play music",
				"Ascolta musica",
				"Phát nhạc",
				"Ouvir música",
				"Putar musik",
				"Воспроизвести музыку",
				"Musik abspielen",
				"Reproducir música",
				"Écouter de la musique",
				"播放音乐",
				"音楽を再生",
				"تشغيل الموسيقى",
				"संगीत चलाएँ",
				"เล่นเพลง",
			},
			song_id = {
				"Song id...",
				"Id musica...",
				"Id bài hát...",
				"Id da música...",
				"Id lagu...",
				"Id песни...",
				"Song-ID...",
				"Id de canción...",
				"Id de la chanson...",
				"歌曲ID...",
				"曲ID...",
				"معرف الأغنية...",
				"गीत आईडी...",
				"รหัสเพลง...",
			},
			allow = {
				"Allow arcy to execute?",
				"Permettere ad arcy di eseguire?",
				"Cho phép Arcy thực thi?",
				"Permitir que o Arcy execute?",
				"Izinkan Arcy untuk mengeksekusi?",
				"Разрешить Arcy выполнять?",
				"Arcy ausführen lassen?",
				"¿Permitir que Arcy ejecute?",
				"Autoriser Arcy à exécuter ?",
				"允许 Arcy 执行？",
				"Arcy に実行を許可しますか？",
				"السماح لـ Arcy بالتنفيذ؟",
				"क्या Arcy को निष्पादन की अनुमति दें?",
				"อนุญาตให้ Arcy ดำเนินการหรือไม่?",
			},
		}

		local WHITE = Color3.new(1, 1, 1)
		local BLACK = Color3.new(0, 0, 0)
		local DEFAULT_TRACK = 102518604969857
		local DEFAULT_TRACK_NAME = "Arceus X Theme"
		local MONO = Font.new("rbxasset://fonts/families/Inconsolata.json", Enum.FontWeight.Bold, Enum.FontStyle.Normal)
		local CENTER = Vector2.new(0.5, 0.5)

		local ARCY_COLORS = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromHex("#FF0000")),
			ColorSequenceKeypoint.new(0.4, Color3.fromHex("#FF3869")),
			ColorSequenceKeypoint.new(0.7, Color3.fromHex("#F473EC")),
			ColorSequenceKeypoint.new(1, Color3.fromHex("#15A6FE")),
		})
		local ANSWER_COLORS = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromHex("#FF2E56")),
			ColorSequenceKeypoint.new(0.23, Color3.fromHex("#FF3869")),
			ColorSequenceKeypoint.new(0.66, Color3.fromHex("#F473EC")),
			ColorSequenceKeypoint.new(1, Color3.fromHex("#7390F6")),
		})

		local langIndex = 1
		local function T(key)
			local list = TR[key]
			if not list then
				return ""
			end
			return list[langIndex] or list[1]
		end

		local page = new("Frame", {
			Name = "Intelligence",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Visible = false,
			Parent = content,
		})
		intelRefs.page = page
		page:SetAttribute("NoIconStroke", true)

		local tips = new("Frame", {
			Name = "AITipsPanel",
			Position = UDim2.fromScale(0.03, 0.15),
			Size = UDim2.fromScale(0.55, 0.58),
			BackgroundTransparency = 1,
			Parent = page,
		})
		new("ImageLabel", {
			Name = "AIShadow",
			Image = A.IntelShadow,
			AnchorPoint = CENTER,
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1.35, 1.4),
			BackgroundTransparency = 1,
			ZIndex = 1,
			Parent = tips,
		})
		local tipsGlass = panel("AITipsPanelBackground", UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), 0.1, tips)
		tipsGlass.ZIndex = 2

		label({
			Name = "AIName",
			Text = "Arceus Intelligence",
			FontFace = FONT.Caption,
			TextXAlignment = Enum.TextXAlignment.Right,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextTransparency = 0.4,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(0.95, 0.035),
			Size = UDim2.fromScale(0.45, 0.055),
			ZIndex = 3,
			Parent = tipsGlass,
		})
		local tipsSub = label({
			Name = "AITipsSubtitle",
			Text = T("tips_sub"),
			FontFace = FONT.Heading,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTransparency = 0.5,
			Position = UDim2.fromScale(0.05, 0.09),
			Size = UDim2.fromScale(0.9, 0.065),
			ZIndex = 3,
			Parent = tipsGlass,
		})
		local tipsTitle = label({
			Name = "AITipsTitle",
			Text = T("tips_title"),
			FontFace = FONT.Body,
			TextXAlignment = Enum.TextXAlignment.Left,
			Position = UDim2.fromScale(0.05, 0.165),
			Size = UDim2.fromScale(0.9, 0.09),
			ZIndex = 3,
			Parent = tipsGlass,
		})
		local tipsText = label({
			Name = "AITipsText",
			Text = T("tips_text"),
			FontFace = FONT.Description,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextWrapped = true,
			TextTransparency = 0.35,
			Position = UDim2.fromScale(0.05, 0.275),
			Size = UDim2.fromScale(0.9, 0.4),
			ZIndex = 3,
			Parent = tipsGlass,
		})

		local langPad = 8
		pcall(function()
			langPad = math.max(2, math.floor(gui.AbsoluteSize.Y * 12 / 1080 + 0.5))
		end)
		local picker = new("ScrollingFrame", {
			Name = "LanguagePicker",
			Position = UDim2.fromScale(0.05, 0.275),
			Size = UDim2.fromScale(0.9, 0.4),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			CanvasSize = UDim2.new(),
			ScrollBarThickness = math.max(2, math.floor(langPad / 3 + 0.5)),
			ScrollBarImageColor3 = WHITE,
			ScrollBarImageTransparency = 0.5,
			ClipsDescendants = true,
			Visible = false,
			ZIndex = 10,
			Parent = tipsGlass,
		})
		local grid = new("UIGridLayout", {
			CellPadding = UDim2.new(0, langPad, 0, math.floor(langPad * 1.5)),
			CellSize = UDim2.new(0.475, 0, 0, 24),
			HorizontalAlignment = Enum.HorizontalAlignment.Left,
			VerticalAlignment = Enum.VerticalAlignment.Top,
			FillDirection = Enum.FillDirection.Horizontal,
			FillDirectionMaxCells = 2,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Parent = picker,
		})
		local function sizeGrid()
			local h = picker.AbsoluteSize.Y
			if h > 0 then
				grid.CellSize = UDim2.new(0.475, 0, 0, math.max(14, math.floor(h * 0.3)))
			end
		end
		picker:GetPropertyChangedSignal("AbsoluteSize"):Connect(sizeGrid)
		sizeGrid()

		local PICK_HIGHLIGHT = false
		local langButtons = {}
		local pickedLang = nil
		local state = "idle"

		local translateBtn = new("TextButton", {
			Name = "AITipsButton",
			Text = T("translate"),
			FontFace = FONT.Black,
			TextColor3 = WHITE,
			TextTransparency = 0.1,
			TextScaled = true,
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.fromScale(0.5, 0.9),
			Size = UDim2.fromScale(0.9, 0.15),
			BackgroundColor3 = WHITE,
			BackgroundTransparency = 0.75,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			ZIndex = 5,
			Parent = tipsGlass,
		}, {
			new("UIPadding", { PaddingTop = UDim.new(0.2, 0), PaddingBottom = UDim.new(0.2, 0) }),
			new("UIGradient", { Rotation = 30, Color = ARCY_COLORS }),
			corner(0.4),
		})
		pressFx(translateBtn)

		local function paintTranslateButton()
			if state == "idle" then
				translateBtn.Active = true
				translateBtn.Text = T("translate")
				tween(translateBtn, 0.25, { BackgroundColor3 = WHITE, BackgroundTransparency = 0.75, TextTransparency = 0.1 })
			elseif state == "pick" then
				translateBtn.Active = false
				translateBtn.Text = T("select_lang")
				tween(translateBtn, 0.25, { BackgroundColor3 = BLACK, BackgroundTransparency = 0.75, TextTransparency = 0.5 })
			else
				translateBtn.Active = true
				translateBtn.Text = (string.gsub(T("translate_to"), "{CODE}", LANGS[pickedLang].code))
				tween(translateBtn, 0.25, { BackgroundColor3 = WHITE, BackgroundTransparency = 0.75, TextTransparency = 0 })
			end
		end

		for i, info in ipairs(LANGS) do
			local btn = new("TextButton", {
				Name = "LangBtn_" .. info.code,
				Text = info.label[1],
				FontFace = FONT.Black,
				TextColor3 = WHITE,
				TextTransparency = 0.1,
				TextScaled = true,
				BackgroundColor3 = WHITE,
				BackgroundTransparency = 0.5,
				BorderSizePixel = 0,
				AutoButtonColor = false,
				LayoutOrder = i,
				Parent = picker,
			}, {
				new("UIPadding", { PaddingTop = UDim.new(0.2, 0), PaddingBottom = UDim.new(0.2, 0) }),
				new("UIGradient", {
					Rotation = 30,
					Color = ColorSequence.new({
						ColorSequenceKeypoint.new(0, Color3.fromHex(info.colors[1])),
						ColorSequenceKeypoint.new(0.5, Color3.fromHex(info.colors[2])),
						ColorSequenceKeypoint.new(1, Color3.fromHex(info.colors[3])),
					}),
				}),
				corner(0.4),
			})
			pressFx(btn)
			langButtons[i] = btn
			btn.Activated:Connect(function()
				pickedLang = i
				if PICK_HIGHLIGHT then
					for j, other in ipairs(langButtons) do
						tween(other, 0.2, { BackgroundTransparency = j == i and 0.1 or 0.5 })
					end
				end
				state = "ready"
				paintTranslateButton()
			end)
		end

		local playerCard = new("Frame", {
			Name = "AIPanelBackground2",
			Position = UDim2.fromScale(0.03, 0.75),
			Size = UDim2.fromScale(0.55, 0.2),
			BackgroundColor3 = WHITE,
			BackgroundTransparency = 0.375,
			BorderSizePixel = 0,
			ClipsDescendants = true,
			Parent = page,
		}, {
			new("UIGradient", { Rotation = 10, Color = ARCY_COLORS }),
			corner(0.3),
		})

		local overlay = new("ImageButton", {
			Name = "AIPlayerBackgroundOverlay",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = BLACK,
			BackgroundTransparency = 0.55,
			ImageColor3 = BLACK,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			ZIndex = 3,
			Parent = playerCard,
		}, { corner(0.3) })

		label({
			Name = "AIName",
			Text = "Arceus Intelligence",
			FontFace = FONT.Caption,
			TextXAlignment = Enum.TextXAlignment.Right,
			TextTransparency = 0.4,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(0.95, 0.1),
			Size = UDim2.fromScale(0.35, 0.15),
			Parent = overlay,
		})
		local trackArtist = label({
			Name = "TrackArtist",
			Text = T("track_hint"),
			FontFace = FONT.Heading,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTransparency = 0.5,
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0.3, 0.425),
			Size = UDim2.fromScale(0.6, 0.15),
			Parent = overlay,
		})
		local trackTitle = label({
			Name = "TrackTitle",
			Text = DEFAULT_TRACK_NAME,
			FontFace = FONT.Heading,
			TextXAlignment = Enum.TextXAlignment.Left,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.3, 0.55),
			Size = UDim2.fromScale(0.65, 0.275),
			Parent = overlay,
		})

		local orbBtn = new("ImageButton", {
			Name = "AIIcon2",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0.05, 0.5),
			Size = UDim2.fromScale(0.85, 0.85),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			ZIndex = 4,
			Parent = overlay,
		}, { ratio(1) })
		local sharedOrb = false
		if homeRefs.orbEditable then
			sharedOrb = pcall(function()
				orbBtn.ImageContent = Content.fromObject(homeRefs.orbEditable)
			end)
		end
		if not sharedOrb then
			local disc = new("Frame", {
				Name = "AIOrbFallback",
				AnchorPoint = CENTER,
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(0.69, 0.69),
				BackgroundColor3 = WHITE,
				BorderSizePixel = 0,
				Parent = orbBtn,
			}, { corner(1), ratio(1) })
			local discGradient = new("UIGradient", {
				Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 0, 0)),
					ColorSequenceKeypoint.new(0.25, Color3.fromRGB(255, 56, 105)),
					ColorSequenceKeypoint.new(0.5, Color3.fromRGB(244, 115, 236)),
					ColorSequenceKeypoint.new(0.75, Color3.fromRGB(21, 166, 254)),
					ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 0, 0)),
				}),
				Parent = disc,
			})
			TweenService:Create(discGradient, TweenInfo.new(2.5, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, -1), { Rotation = 360 }):Play()
		end
		local playIcon = new("ImageLabel", {
			Name = "PlayIcon",
			Image = A.PlayBtn,
			AnchorPoint = CENTER,
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.4, 0.4),
			ScaleType = Enum.ScaleType.Fit,
			BackgroundTransparency = 1,
			ImageTransparency = 0.2,
			ZIndex = 5,
			Parent = orbBtn,
		}, { ratio(1) })
		pressFx(orbBtn)

		local bar = new("Frame", {
			Name = "AISongPlayer",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(0.99, 0.85),
			Size = UDim2.fromScale(0.685, 0.025),
			BackgroundColor3 = WHITE,
			BackgroundTransparency = 0.8,
			BorderSizePixel = 0,
			ZIndex = 6,
			Parent = playerCard,
		}, { corner(1) })
		local fill = new("Frame", {
			Name = "TrackSlider",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0, 0.5),
			Size = UDim2.fromScale(0, 1.75),
			BackgroundColor3 = PRIMARY,
			BorderSizePixel = 0,
			ZIndex = 7,
			Parent = bar,
		}, { corner(1) })
		local timeLabel = label({
			Name = "TrackTime",
			Text = "00:00 / 00:00",
			FontFace = MONO,
			TextXAlignment = Enum.TextXAlignment.Right,
			TextYAlignment = Enum.TextYAlignment.Bottom,
			TextTransparency = 0.25,
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.fromScale(1, 7),
			ZIndex = 7,
			Parent = bar,
		})
		local barHit = new("TextButton", {
			Name = "TrackHit",
			Text = "",
			AnchorPoint = CENTER,
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.new(1, 0, 10, 0),
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			ZIndex = 8,
			Parent = bar,
		})

		local sound = new("Sound", { Name = "ArcyTrack", Volume = 1, Looped = false, Parent = gui })
		sound.SoundId = "rbxassetid://" .. tostring(DEFAULT_TRACK)
		intelRefs.sound = sound

		local trackIsHint = true
		local dragging = false
		local lastShown = ""

		local function fmt(seconds)
			seconds = math.max(0, math.floor(seconds))
			return string.format("%02d:%02d", math.floor(seconds / 60), seconds % 60)
		end

		local function refreshTime()
			local len, pos = sound.TimeLength, sound.TimePosition
			local text = fmt(pos) .. " / " .. fmt(len)
			if text ~= lastShown then
				lastShown = text
				timeLabel.Text = text
			end
			if not dragging then
				fill.Size = UDim2.fromScale(len > 0 and math.clamp(pos / len, 0, 1) or 0, 1.75)
			end
		end

		local function setPlayIcon()
			playIcon.Image = sound.Playing and A.PauseBtn or A.PlayBtn
		end
		sound:GetPropertyChangedSignal("Playing"):Connect(setPlayIcon)
		sound.Ended:Connect(function()
			sound.TimePosition = 0
			setPlayIcon()
			refreshTime()
		end)

		task.spawn(function()
			pcall(function()
				ContentProvider:PreloadAsync({ sound })
			end)
			if alive then
				refreshTime()
			end
		end)

		orbBtn.Activated:Connect(function()
			if sound.Playing then
				sound:Pause()
			else
				sound:Play()
			end
			setPlayIcon()
		end)

		local function playSong(text)
			local id = tonumber(string.match(tostring(text or ""), "%d+"))
			if not id then
				pcall(showToast, { style = "error", title = "Song", text = "That is not a song id" })
				return
			end
			task.spawn(function()
				local ok, info = pcall(function()
					return MarketplaceService:GetProductInfo(id, Enum.InfoType.Asset)
				end)
				if not ok or type(info) ~= "table" then
					pcall(showToast, { style = "error", title = "Song", text = "Could not find that song id" })
					return
				end
				if info.AssetTypeId and info.AssetTypeId ~= 3 then
					pcall(showToast, { style = "error", title = "Song", text = "That id is not a sound" })
					return
				end
				sound:Stop()
				sound.SoundId = "rbxassetid://" .. tostring(id)
				sound.TimePosition = 0
				pcall(function()
					ContentProvider:PreloadAsync({ sound })
				end)
				if not alive then
					return
				end
				sound:Play()
				trackIsHint = false
				trackTitle.Text = tostring(info.Name or id)
				trackArtist.Text = info.Creator and tostring(info.Creator.Name) or ""
				setPlayIcon()
				refreshTime()
				callHook("OnSong", id, info)
			end)
		end

		overlay.Activated:Connect(function()
			openInstantCode({
				title = T("play_music"),
				placeholder = T("song_id"),
				onSubmit = playSong,
			})
		end)

		local function seekFromX(x)
			local pct = math.clamp((x - bar.AbsolutePosition.X) / math.max(bar.AbsoluteSize.X, 1), 0, 1)
			fill.Size = UDim2.fromScale(pct, 1.75)
			if sound.TimeLength > 0 then
				sound.TimePosition = pct * sound.TimeLength
			end
		end
		barHit.InputBegan:Connect(function(input)
			if isTap(input) then
				dragging = true
				seekFromX(input.Position.X)
			end
		end)
		keepConn(UserInputService.InputChanged:Connect(function(input)
			if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
				seekFromX(input.Position.X)
			end
		end))
		keepConn(UserInputService.InputEnded:Connect(function(input)
			if dragging and isTap(input) then
				dragging = false
				refreshTime()
			end
		end))

		local chat = new("Frame", {
			Name = "AIChatPanelBackground",
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.fromScale(0.97, 0.95),
			Size = UDim2.fromScale(0.36, 0.8),
			BackgroundTransparency = 1,
			Parent = page,
		})
		new("ImageLabel", {
			Name = "ZoomedImage",
			Image = A.IntelZoom,
			AnchorPoint = CENTER,
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1.4, 1.4),
			BackgroundTransparency = 1,
			ZIndex = 1,
			Parent = chat,
		})
		local chatGlass = panel("AIChatPanelBackgroundOverlay", UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), 0.11, chat, nil, 0.55)
		chatGlass.ZIndex = 2

		label({
			Name = "AIName",
			Text = "Arceus Intelligence",
			FontFace = FONT.Caption,
			TextXAlignment = Enum.TextXAlignment.Right,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextTransparency = 0.4,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(0.96, 0.02),
			Size = UDim2.fromScale(0.55, 0.06),
			ZIndex = 3,
			Parent = chatGlass,
		})
		local hello = label({
			Name = "AIResponseTitle",
			Text = T("hello"),
			FontFace = FONT.Heading,
			TextTransparency = 0.5,
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.1),
			Size = UDim2.fromScale(0.5, 0.05),
			ZIndex = 3,
			Parent = chatGlass,
		})
		local scroll = new("ScrollingFrame", {
			Name = "AIResponseScroll",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.17),
			Size = UDim2.fromScale(0.985, 0.675),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			CanvasSize = UDim2.new(),
			ScrollBarThickness = 3,
			ScrollBarImageTransparency = 0.5,
			ZIndex = 3,
			Parent = chatGlass,
		})
		local response = new("TextLabel", {
			Name = "AIResponse",
			Text = T("default_resp"),
			FontFace = FONT.Black,
			TextColor3 = WHITE,
			TextTransparency = 0.45,
			TextSize = 14,
			TextWrapped = true,
			RichText = true,
			LineHeight = 0.9,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextYAlignment = Enum.TextYAlignment.Top,
			AutomaticSize = Enum.AutomaticSize.Y,
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0),
			Size = UDim2.new(0.8, 0, 0, 0),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = 4,
			Parent = scroll,
		}, {
			new("UIGradient", { Rotation = 210, Color = ANSWER_COLORS }),
		})
		local responseIsDefault = true
		local emojiLayer = new("TextLabel", {
			Name = "AIResponseEmoji",
			Text = "",
			FontFace = FONT.Black,
			TextColor3 = WHITE,
			TextTransparency = 0.2,
			TextSize = 14,
			TextWrapped = true,
			RichText = true,
			LineHeight = 0.9,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextYAlignment = Enum.TextYAlignment.Top,
			Position = UDim2.fromScale(0, 0),
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = 5,
			Parent = response,
		})
		local function fitResponse()
			local h = chat.AbsoluteSize.Y
			if h > 0 then
				local fitted = math.clamp(math.floor(h * 0.043 + 0.5), 8, 40)
				response.TextSize = fitted
				emojiLayer.TextSize = fitted
			end
		end
		chat:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitResponse)
		fitResponse()

		new("ImageLabel", {
			Name = "AIBoxGlow",
			Image = A.AIPromptGlow,
			AnchorPoint = CENTER,
			Position = UDim2.fromScale(0.5, 0.925),
			Size = UDim2.fromScale(1.35, 0.256),
			BackgroundTransparency = 1,
			ImageTransparency = 0.25,
			ZIndex = 3,
			Parent = chatGlass,
		})
		local box = new("TextBox", {
			Name = "AIBox",
			Text = "",
			PlaceholderText = T("placeholder"),
			PlaceholderColor3 = Color3.fromRGB(255, 190, 210),
			ClearTextOnFocus = false,
			FontFace = FONT.Body,
			TextColor3 = WHITE,
			TextTransparency = 0.5,
			TextScaled = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.875),
			Size = UDim2.fromScale(0.9, 0.1),
			BackgroundColor3 = WHITE,
			BackgroundTransparency = 0.85,
			BorderSizePixel = 0,
			ZIndex = 5,
			Parent = chatGlass,
		}, {
			new("UIPadding", {
				PaddingRight = UDim.new(0.05, 0),
				PaddingLeft = UDim.new(0.2, 0),
				PaddingBottom = UDim.new(0.3, 0),
				PaddingTop = UDim.new(0.3, 0),
			}),
			new("ImageLabel", {
				Name = "AIBoxIcon",
				Image = A.IntelBoxIcon,
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.fromScale(-0.05, 0.5),
				Size = UDim2.fromScale(0.15, 1.5),
				ScaleType = Enum.ScaleType.Fit,
				BackgroundTransparency = 1,
				ZIndex = 6,
			}),
			corner(1),
		})
		box.TextEditable = false
		local boxTap = new("TextButton", {
			Name = "AIBoxTap",
			Text = "",
			AutoButtonColor = false,
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.875),
			Size = UDim2.fromScale(0.9, 0.1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = 8,
			Parent = chatGlass,
		})

		local function esc(s)
			s = string.gsub(tostring(s), "&", "&amp;")
			s = string.gsub(s, "<", "&lt;")
			s = string.gsub(s, ">", "&gt;")
			return s
		end

		local EMOJI_PAD = "  "
		local function isEmojiCp(cp)
			return (cp >= 0x1F000 and cp <= 0x1FAFF)
				or (cp >= 0x2600 and cp <= 0x27BF)
				or (cp >= 0x2B05 and cp <= 0x2B07)
				or cp == 0x2B1B or cp == 0x2B1C or cp == 0x2B50 or cp == 0x2B55
				or cp == 0x231A or cp == 0x231B or (cp >= 0x23E9 and cp <= 0x23F3) or (cp >= 0x23F8 and cp <= 0x23FA)
				or cp == 0x203C or cp == 0x2049 or cp == 0x2122 or cp == 0x2139 or cp == 0x24C2
				or cp == 0x25B6 or cp == 0x25C0 or cp == 0x2934 or cp == 0x2935
				or cp == 0x3030 or cp == 0x303D or cp == 0x3297 or cp == 0x3299
				or cp == 0xFE0F or cp == 0x200D or cp == 0x20E3
				or (cp >= 0xE0020 and cp <= 0xE007F)
		end

		local function splitEmoji(text)
			local segs = {}
			local ok = pcall(function()
				local buffer, bufferEmoji = {}, nil
				local function flush()
					if #buffer > 0 then
						segs[#segs + 1] = { text = table.concat(buffer), emoji = bufferEmoji == true }
						buffer = {}
					end
				end
				for _, cp in utf8.codes(text) do
					local isE = isEmojiCp(cp)
					if bufferEmoji ~= nil and isE ~= bufferEmoji then
						flush()
					end
					bufferEmoji = isE
					buffer[#buffer + 1] = utf8.char(cp)
				end
				flush()
			end)
			if not ok then
				return { { text = text, emoji = false } }
			end
			return segs
		end

		local function emojiLayers(text)
			text = tostring(text or "")
			local segs = splitEmoji(text)
			local hasEmoji = false
			for _, seg in ipairs(segs) do
				if seg.emoji then
					hasEmoji = true
					break
				end
			end
			if not hasEmoji then
				return esc(text), "", false
			end
			for i, seg in ipairs(segs) do
				if seg.emoji then
					local prev, nxt = segs[i - 1], segs[i + 1]
					if prev and not prev.emoji then
						prev.text = string.gsub(prev.text, "[ \t]+$", "")
					end
					if nxt and not nxt.emoji then
						nxt.text = string.gsub(nxt.text, "^[ \t]+", "")
					end
				end
			end
			local base, over = {}, {}
			for i, seg in ipairs(segs) do
				if seg.emoji then
					local prev, nxt = segs[i - 1], segs[i + 1]
					local padL = (prev and not string.find(prev.text, "\n$")) and EMOJI_PAD or ""
					local padR = (nxt and not string.find(nxt.text, "^\n")) and EMOJI_PAD or ""
					base[#base + 1] = '<font transparency="1">' .. padL .. seg.text .. padR .. "</font>"
					over[#over + 1] = '<font transparency="1">' .. padL .. "</font>" .. seg.text .. '<font transparency="1">' .. padR .. "</font>"
				elseif seg.text ~= "" then
					base[#base + 1] = esc(seg.text)
					over[#over + 1] = '<font transparency="1">' .. esc(seg.text) .. "</font>"
				end
			end
			return table.concat(base), table.concat(over), true
		end

		local function humanoidCode(line)
			local char = 'game:GetService("Players").LocalPlayer.Character'
			return "local h = " .. char .. " and " .. char .. ':FindFirstChildOfClass("Humanoid")\nif h then ' .. line .. " end"
		end

		local function offlineAnswer(prompt)
			local p = string.lower(prompt)
			local function has(...)
				for _, word in ipairs({ ... }) do
					if string.find(p, word, 1, true) then
						return true
					end
				end
				return false
			end
			local n = tonumber(string.match(p, "%d+%.?%d*"))
			if n then
				n = math.clamp(n, 0, 10000)
			end
			local reset = has("reset", "normal", "default", "restore", "back to")

			if has("walk", "speed") then
				if reset or not n then
					return { text = UiLang.tr("To reset your walk speed to normal in Roblox, you can use the following script:"), code = humanoidCode("h.WalkSpeed = 16") }
				end
				return { text = UiLang.fmt("To set your walk speed to {1} in Roblox, you can use the following script:", n), code = humanoidCode("h.WalkSpeed = " .. n) }
			elseif has("jump") then
				if reset or not n then
					return { text = UiLang.tr("To reset your jump power to normal in Roblox, you can use the following script:"), code = humanoidCode("h.UseJumpPower = true h.JumpPower = 50") }
				end
				return { text = UiLang.fmt("To set your jump power to {1} in Roblox, you can use the following script:", n), code = humanoidCode("h.UseJumpPower = true h.JumpPower = " .. n) }
			elseif has("gravity") then
				if reset or not n then
					return { text = UiLang.tr("To reset the gravity to normal in Roblox, you can use the following script:"), code = "workspace.Gravity = 196.2" }
				end
				return { text = UiLang.fmt("To set the gravity to {1} in Roblox, you can use the following script:", n), code = "workspace.Gravity = " .. n }
			end
			return {
				text = UiLang.tr("I can answer walk speed, jump power and gravity questions on my own. To let me answer anything else, connect your own AI in Hooks.OnChat."),
			}
		end

		homeRefs.runArcyActions = function(reply)
			local actions = type(reply) == "table" and reply.actions or nil
			if type(actions) ~= "table" then
				return false
			end
			local editorAct, openAct
			for _, act in ipairs(actions) do
				if act.type == "editor" and not editorAct then
					editorAct = act
				elseif act.type == "open" and not openAct then
					openAct = act
				end
			end
			if editorAct and type(reply.code) == "string" and string.find(reply.code, "%S") and homeRefs.openInEditor then
				local name = (editorAct.name and editorAct.name ~= "") and editorAct.name or "Arcy Script"
				if pcall(homeRefs.openInEditor, name, reply.code) then
					return true
				end
			end
			if openAct and openAct.tab then
				callHook("OnTab", openAct.tab)
			end
			return false
		end

		local function ask(prompt)
			local called, result = callHook("OnChat", prompt)
			if called and result ~= nil then
				if type(result) == "string" then
					return { text = result }
				elseif type(result) == "table" then
					return { text = tostring(result.text or ""), code = type(result.code) == "string" and result.code or nil, actions = type(result.actions) == "table" and result.actions or nil }
				end
			end
			return offlineAnswer(prompt)
		end

		local function setResponseText(text)
			local base, over, hasEmoji = emojiLayers(text)
			response.Text = base
			emojiLayer.Text = over
			emojiLayer.Visible = hasEmoji
		end

		local function showReply(text)
			responseIsDefault = false
			setResponseText(text)
			response.TextTransparency = 1
			emojiLayer.TextTransparency = 1
			response.Position = UDim2.fromScale(0.5, 0.05)
			tween(response, 0.45, { TextTransparency = 0.45 })
			tween(emojiLayer, 0.45, { TextTransparency = 0.2 })
			tween(response, 0.55, { Position = UDim2.fromScale(0.5, 0) }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
			scroll.CanvasPosition = Vector2.zero
		end

		local busy = false
		local function submitPrompt(prompt)
			prompt = string.match(tostring(prompt or ""), "^%s*(.-)%s*$") or ""
			if prompt == "" or busy then
				return
			end
			busy = true
			response.TextTransparency = 0.45
			setResponseText(T("reasoning"))
			task.spawn(function()
				local reply = ask(prompt)
				busy = false
				if not alive then
					return
				end
				local text = string.gsub(reply.text or "", "%s", "")
				if text == "" then
					showReply(UiLang.tr("Arceus Intelligence is not available, please try again later"))
					return
				end
				showReply(reply.text)
				pcall(glowWindow)
				local sentToEditor = false
				if type(reply.actions) == "table" and #reply.actions > 0 then
					for _, act in ipairs(reply.actions) do
						if act.type == "editor" and reply.code then
							sentToEditor = true
						end
					end
					task.delay(0.7, function()
						if alive and homeRefs.runArcyActions then
							pcall(homeRefs.runArcyActions, reply)
						end
					end)
				end
				if not sentToEditor and reply.code and string.find(reply.code, "%S") then
					local code = reply.code
					showToast({
						style = "confirm",
						title = T("allow"),
						text = string.sub(code, 1, 50),
						onConfirm = function()
							callHook("OnRun", "Arcy", code)
						end,
					})
				end
			end)
		end

		boxTap.Activated:Connect(function()
			if busy or not openInstantCode then
				return
			end
			openInstantCode({
				placeholder = T("placeholder"),
				onSubmit = submitPrompt,
			})
		end)

		for _, inst in ipairs({ tipsSub, tipsTitle, tipsText, translateBtn, hello, box, response, emojiLayer, trackArtist }) do
			UiLang.skip(inst)
		end

		local function applyLanguage()
			UiLang.set(langIndex, LANGS[langIndex].label[1])
			tipsSub.Text = T("tips_sub")
			tipsTitle.Text = T("tips_title")
			tipsText.Text = T("tips_text")
			paintTranslateButton()
			for i, btn in ipairs(langButtons) do
				btn.Text = LANGS[i].label[langIndex] or LANGS[i].label[1]
			end
			if trackIsHint then
				trackArtist.Text = T("track_hint")
			end
			hello.Text = T("hello")
			box.PlaceholderText = T("placeholder")
			if responseIsDefault then
				setResponseText(T("default_resp"))
			end
			callHook("OnTranslate", LANGS[langIndex].code, langIndex)
		end

		local function showPicker()
			state = "pick"
			pickedLang = nil
			tween(tipsText, 0.25, { TextTransparency = 1 })
			task.delay(0.3, function()
				if state ~= "idle" then
					tipsText.Visible = false
				end
			end)
			picker.Visible = true
			picker.CanvasPosition = Vector2.zero
			for i, btn in ipairs(langButtons) do
				btn.BackgroundTransparency = 1
				btn.TextTransparency = 1
				task.delay((i - 1) * 0.025, function()
					tween(btn, 0.3, { BackgroundTransparency = 0.5, TextTransparency = 0.1 })
				end)
			end
			paintTranslateButton()
		end

		local function hidePicker()
			picker.Visible = false
			tipsText.Visible = true
			tween(tipsText, 0.3, { TextTransparency = 0 })
		end

		local function shake()
			local base = translateBtn.Position
			task.spawn(function()
				for _, dx in ipairs({ -0.02, 0.02, -0.012, 0.012, 0 }) do
					tween(translateBtn, 0.04, { Position = UDim2.new(base.X.Scale + dx, base.X.Offset, base.Y.Scale, base.Y.Offset) })
					task.wait(0.045)
				end
			end)
		end

		translateBtn.Activated:Connect(function()
			if state == "idle" then
				showPicker()
			elseif state == "pick" then
				shake()
			else
				local chosen = pickedLang
				showToast({
					style = "confirm",
					title = T("translate"),
					text = T("translate_q"),
					onConfirm = function()
						langIndex = chosen
						state = "idle"
						hidePicker()
						applyLanguage()
					end,
				})
			end
		end)

		local overlayUpdate = nil
		do
			local W, H = 128, 28
			local ok, editable = pcall(function()
				return AssetService:CreateEditableImage({ Size = Vector2.new(W, H) })
			end)
			if ok and editable then
				local set = pcall(function()
					overlay.ImageContent = Content.fromObject(editable)
				end)
				if set then
					local floor, sqrt, abs, sin = math.floor, math.sqrt, math.abs, math.sin
					local cr = math.min(W, H) * 0.155
					local reach = 255 * (math.min(W, H) / 128)
					local rx, ry = math.max(W / 2 - cr, 0), math.max(H / 2 - cr, 0)
					local size = Vector2.new(W, H)
					local buf = buffer.create(W * H * 4)
					local base = floor(0.45 * 255 + 0.5)
					local offs, bases, count = {}, {}, 0
					for y = 0, H - 1 do
						for x = 0, W - 1 do
							local cx, cy = (x + 0.5) - W / 2, (y + 0.5) - H / 2
							local dx, dy = abs(cx) - rx, abs(cy) - ry
							local outside = sqrt(math.max(dx, 0) ^ 2 + math.max(dy, 0) ^ 2)
							local inside = math.min(math.max(dx, dy), 0)
							local d = abs(outside + inside - cr)
							local f = 0
							if d < reach then
								f = 1 - d / reach
							end
							local b = f ^ 30
							local o = (y * W + x) * 4
							buffer.writeu32(buf, o, base * 16777216)
							if b * 1.5 * 50 >= 0.5 then
								count = count + 1
								offs[count] = o
								bases[count] = b
							end
						end
					end
					overlayUpdate = function(phase)
						local pulse = 1 + 0.5 * sin(phase * math.pi * 2)
						for k = 1, count do
							local fade = bases[k] * pulse
							if fade > 1 then
								fade = 1
							end
							local a = floor(base + fade * 50 + 0.5)
							if a > 255 then
								a = 255
							end
							buffer.writeu32(buf, offs[k], a * 16777216)
						end
						editable:WritePixelsBuffer(Vector2.zero, size, buf)
					end
					local first = pcall(overlayUpdate, 0)
					if first then
						overlay.BackgroundTransparency = 1
					else
						overlayUpdate = nil
					end
				else
					pcall(function()
						editable:Destroy()
					end)
				end
				gui.Destroying:Once(function()
					pcall(function()
						editable:Destroy()
					end)
				end)
			end
		end

		local glassTimer, glassStart = 0, os.clock()
		keepConn(Theme.beat(function(dt)
			if not alive or not page.Visible or not main.Visible or windowState == "hidden" then
				return
			end
			if sound.Playing or sound.TimeLength == 0 then
				refreshTime()
			end
			if overlayUpdate then
				glassTimer = glassTimer + dt
				if glassTimer >= (1 / 15) * Theme.Perf.scale then
					glassTimer = 0
					local ok = pcall(overlayUpdate, ((os.clock() - glassStart) / 2.5) % 1)
					if not ok then
						overlayUpdate = nil
						overlay.BackgroundTransparency = 0.55
					end
				end
			end
		end))

		intelRefs.pieces = { tips, playerCard, chat }
		intelRefs.onShow = function()
			refreshTime()
			setPlayIcon()
		end
		refreshTime()
		setPlayIcon()
	end
	buildIntelligencePage()
end

do
	local function buildExtensionsPage()
		local HttpService = game:GetService("HttpService")
		local WHITE = Color3.new(1, 1, 1)
		local CENTER = Vector2.new(0.5, 0.5)
		local SAVE_FILE = "ArcyScripts/_extensions.json"
		local TILE_WIDTH = 0.15
		local CELL_RATIO = 1.3
		local LIST_Y = 0.285
		local PLUGIN_Y = 0.12
		local INSTALL_BLUE = Color3.fromHex("#2B5780")
		local BACK_RED = Color3.fromHex("#FF0000")
		local BACK_COLOR = Theme.sh.back
		local DETACH_COLOR = Color3.fromRGB(59, 98, 137)

		local page = new("Frame", {
			Name = "Extensions",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Visible = false,
			Parent = content,
		})
		local ext = { page = page }
		homeRefs.ext = ext

		local list = new("Frame", { Name = "ExtensionPage", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = page })

		local header = new("Frame", {
			Name = "Header",
			Position = UDim2.fromScale(0, 0.12),
			Size = UDim2.fromScale(1, 0.165),
			BackgroundTransparency = 1,
			Parent = list,
		})
		label({
			Name = "Discover",
			Text = "Discover",
			FontFace = FONT.Description,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTransparency = 0.25,
			Position = UDim2.fromScale(0.03, 0.14),
			Size = UDim2.fromScale(0.3, 0.24),
			Parent = header,
		})
		label({
			Name = "Title",
			Text = "Extensions",
			FontFace = FONT.Black,
			TextXAlignment = Enum.TextXAlignment.Left,
			Position = UDim2.fromScale(0.03, 0.42),
			Size = UDim2.fromScale(0.3, 0.38),
			Parent = header,
		})

		local installLabel = label({
			Name = "InstallText",
			Text = "Install",
			FontFace = FONT.Body,
			AnchorPoint = CENTER,
			Position = UDim2.fromScale(0.625, 0.5),
			Size = UDim2.fromScale(1, 0.55),
		})
		local installBtn = new("TextButton", {
			Name = "InstallButton",
			Text = "",
			AutoButtonColor = false,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(0.981, 0.36),
			Size = UDim2.fromScale(0.15, 0.45),
			BackgroundColor3 = INSTALL_BLUE,
			BackgroundTransparency = 0.5,
			BorderSizePixel = 0,
			Parent = header,
		}, {
			corner(0.35),
			new("ImageLabel", {
				Name = "Plus",
				Image = A.NewIcon,
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.fromScale(0.1, 0.5),
				Size = UDim2.fromScale(0.6, 0.6),
				BackgroundTransparency = 1,
			}, { ratio(1) }),
			installLabel,
		})
		pressFx(installBtn)

		local grid = new("ScrollingFrame", {
			Name = "ExtensionHome",
			Position = UDim2.fromScale(0, LIST_Y),
			Size = UDim2.fromScale(1, 0.97 - LIST_Y),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = PRIMARY,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			CanvasSize = UDim2.new(),
			ClipsDescendants = true,
			Parent = list,
		}, {
			new("UIPadding", { PaddingLeft = UDim.new(0.03, 0), PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6) }),
		})
		local gridLayout = new("UIGridLayout", {
			SortOrder = Enum.SortOrder.LayoutOrder,
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			VerticalAlignment = Enum.VerticalAlignment.Top,
			Parent = grid,
		})
		local function updateGrid()
			local width = grid.AbsoluteSize.X
			if width < 20 then
				return
			end
			local tile = math.floor(width * TILE_WIDTH)
			gridLayout.CellSize = UDim2.fromOffset(tile, math.floor(tile * CELL_RATIO))
			gridLayout.CellPadding = UDim2.fromOffset(math.floor(tile * 0.3), math.floor(tile * 0.12))
		end
		grid:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateGrid)
		updateGrid()

		local contentFrame = new("Frame", {
			Name = "ExtensionContent",
			Position = UDim2.fromScale(0, PLUGIN_Y),
			Size = UDim2.fromScale(1, 0.975 - PLUGIN_Y),
			BackgroundTransparency = 1,
			ClipsDescendants = true,
			Visible = false,
			Parent = page,
		})
		local mainFrame = content.Parent
		local function pill(name, text, color, pos, size)
			local btn = new("TextButton", {
				Name = name,
				Text = "",
				AutoButtonColor = false,
				BackgroundColor3 = color,
				BorderSizePixel = 0,
				Position = pos,
				Size = size,
				Visible = false,
				ZIndex = 60,
				Parent = mainFrame,
			}, {
				corner(0.3),
				label({
					Text = text,
					FontFace = FONT.Title,
					AnchorPoint = CENTER,
					Position = UDim2.fromScale(0.5, 0.5),
					Size = UDim2.fromScale(1, 0.65),
				}),
			})
			pressFx(btn)
			return btn
		end
		local backBtn = pill("ExtensionBackButton", "‹	Back", BACK_COLOR, UDim2.fromScale(0.1505, 0.0279), UDim2.fromScale(0.1047, 0.0598))
		local detachBtn = pill("ExtensionDetachButton", " 🔗  Detach", DETACH_COLOR, UDim2.fromScale(0.284, 0.0279), UDim2.fromScale(0.1238, 0.0598))

		local function findFn(name, literal)
			if literal then
				local okLit, fnLit = pcall(literal)
				if okLit and type(fnLit) == "function" then
					return fnLit
				end
			end
			for _, lookup in ipairs({
				function() return getgenv() end,
				function() return getfenv(0) end,
				function() return getfenv(1) end,
				function() return _G end,
				function() return shared end,
			}) do
				local okEnv, env = pcall(lookup)
				if okEnv and type(env) == "table" then
					local okVal, fn = pcall(function()
						return env[name]
					end)
					if okVal and type(fn) == "function" then
						return fn
					end
				end
			end
			return nil
		end
		local fs = {
			isfile = findFn("isfile", function() return isfile end),
			readfile = findFn("readfile", function() return readfile end),
			writefile = findFn("writefile", function() return writefile end),
			isfolder = findFn("isfolder", function() return isfolder end),
			makefolder = findFn("makefolder", function() return makefolder end),
		}

		local IS_IOS = false
		pcall(function()
			IS_IOS = game:GetService("UserInputService"):GetPlatform() == Enum.Platform.IOS
		end)
		local HIDE_PREFIX = IS_IOS and "" or "."
		local SAVE_DIR = "ArcyScripts"
		local SAVE_PATHS = {
			SAVE_DIR .. "/" .. HIDE_PREFIX .. "plugins.json",
			SAVE_DIR .. "/plugins.json",
		}

		local savedUrls = {}
		local function addSaved(url)
			if type(url) ~= "string" or url == "" then
				return false
			end
			for _, known in ipairs(savedUrls) do
				if known == url then
					return false
				end
			end
			savedUrls[#savedUrls + 1] = url
			return true
		end
		do
			for _, path in ipairs({ SAVE_PATHS[1], SAVE_PATHS[2], SAVE_FILE }) do
				local ok, data = pcall(function()
					if not fs.readfile then
						return nil
					end
					if fs.isfile and not fs.isfile(path) then
						return nil
					end
					return HttpService:JSONDecode(fs.readfile(path))
				end)
				if ok and type(data) == "table" then
					for _, url in ipairs(data) do
						addSaved(url)
					end
					break
				end
			end
		end
		local function writeSaved()
			local wrote = false
			pcall(function()
				if not fs.writefile then
					return
				end
				if fs.makefolder then
					local exists = false
					if fs.isfolder then
						local okDir, has = pcall(fs.isfolder, SAVE_DIR)
						exists = okDir and has == true
					end
					if not exists then
						pcall(fs.makefolder, SAVE_DIR)
					end
				end
				local json = HttpService:JSONEncode(savedUrls)
				for _, path in ipairs(SAVE_PATHS) do
					if pcall(fs.writefile, path, json) then
						wrote = true
					end
				end
			end)
			return wrote
		end

		local function httpGet(url)
			local reason = "no HTTP function is available here"
			local candidates = {}
			local function addCandidate(fn)
				if type(fn) ~= "function" then
					return
				end
				for _, known in ipairs(candidates) do
					if known == fn then
						return
					end
				end
				candidates[#candidates + 1] = fn
			end
			for _, getter in ipairs({
				function() return request end,
				function() return http_request end,
				function() return syn.request end,
				function() return http.request end,
				function() return fluxus.request end,
			}) do
				local okGet, fn = pcall(getter)
				if okGet then
					addCandidate(fn)
				end
			end
			addCandidate(findFn("request"))
			addCandidate(findFn("http_request"))
			for _, requestFn in ipairs(candidates) do
				local ok, res = pcall(requestFn, { Url = url, Method = "GET" })
				if ok and type(res) == "table" then
					local code = tonumber(res.StatusCode or res.Status)
					if type(res.Body) == "string" and (code == nil or (code >= 200 and code < 300)) then
						return res.Body
					end
					reason = "HTTP " .. tostring(code or res.StatusMessage or "error")
				elseif not ok then
					reason = tostring(res)
				end
			end
			for _, call in ipairs({
				function() return game:HttpGet(url) end,
				function() return game:HttpGet(url, true) end,
				function() return game:HttpGetAsync(url) end,
				function() return HttpService:GetAsync(url) end,
				function()
					local res = HttpService:RequestAsync({ Url = url, Method = "GET" })
					if res and res.Success then
						return res.Body
					end
				end,
			}) do
				local okCall, body = pcall(call)
				if okCall and type(body) == "string" then
					return body
				end
			end
			return nil, reason
		end

		local function cleanUrl(text)
			text = tostring(text or "")
			local found = string.match(text, "https?://[^%s\"'%)%]]+")
			if not found then
				local bare = string.match(text, "^%s*([%w%-%.]+%.%a+/%S*)%s*$")
				if bare then
					found = "https://" .. bare
				end
			end
			if not found then
				return nil
			end
			found = string.gsub(found, "[,;]+$", "")
			local user, repo, rest = string.match(found, "^https?://github%.com/([^/]+)/([^/]+)/blob/(.+)$")
			if not user then
				user, repo, rest = string.match(found, "^https?://github%.com/([^/]+)/([^/]+)/raw/(.+)$")
			end
			if user then
				return "https://raw.githubusercontent.com/" .. user .. "/" .. repo .. "/" .. rest
			end
			local gistUser, gistId = string.match(found, "^https?://gist%.github%.com/([^/]+)/(%x+)/?$")
			if gistUser then
				return "https://gist.githubusercontent.com/" .. gistUser .. "/" .. gistId .. "/raw"
			end
			local paste = string.match(found, "^https?://pastebin%.com/(%w+)/?$")
			if paste then
				return "https://pastebin.com/raw/" .. paste
			end
			return found
		end

		local function shortHash(text)
			local h = 5381
			for i = 1, #text do
				h = (h * 33 + string.byte(text, i)) % 4294967296
			end
			return string.format("%x", h)
		end

		local function guessTitle(source, url)
			local head = string.sub(tostring(source or ""), 1, 1500)
			local t = string.match(head, "%-%-%s*[Tt][Ii][Tt][Ll][Ee]%s*[:=]%s*([^\r\n]+)")
				or string.match(head, "%-%-%s*[Nn][Aa][Mm][Ee]%s*[:=]%s*([^\r\n]+)")
				or string.match(head, "%-%-@[Tt]itle%s+([^\r\n]+)")
			if not t then
				local path = string.match(tostring(url or ""), "^[^?#]+") or ""
				local file = string.match(path, "([^/]+)$") or ""
				file = string.gsub(file, "%.%w+$", "")
				if file == "" or string.lower(file) == "raw" then
					file = string.match(path, "^https?://([^/]+)") or "Extension"
				end
				t = string.gsub(file, "[_%-%+]+", " ")
			end
			t = string.match(t, "^%s*(.-)%s*$") or t
			if t == "" then
				t = "Extension"
			end
			t = string.upper(string.sub(t, 1, 1)) .. string.sub(t, 2)
			return string.sub(t, 1, 28)
		end

		local function pick(data, ...)
			for _, key in ipairs({ ... }) do
				local v = data[key]
				if v ~= nil and v ~= "" then
					return v
				end
			end
			return nil
		end

		local function fetchExtension(url)
			local body, reason = httpGet(url)
			if not body then
				return nil, reason
			end
			body = (string.gsub(body, "^\239\187\191", ""))
			if not string.find(body, "%S") then
				return nil, "the url returned an empty file"
			end

			if not string.match(body, "^%s*{") then
				if string.match(body, "^%s*<") then
					return nil, "the link opens a web page, not a JSON file - use the file's Raw link"
				end
				if string.match(body, "^%s*%[") then
					return nil, "the JSON must be one object { \"title\": ..., \"source\": ... }, not a list"
				end
				return nil, "only JSON extensions can be installed - the link must open a .json file"
			end
			local data
			local okJson, decoded = pcall(function()
				return HttpService:JSONDecode(body)
			end)
			if okJson and type(decoded) == "table" then
				data = decoded
			end
			if not data then
				return nil, "the file is not valid JSON (check the commas and quotes)"
			end

			if data then
				if type(data.extension) == "table" then
					data = data.extension
				elseif type(data.plugin) == "table" then
					data = data.plugin
				end
				local source = pick(data, "source", "Source", "code", "Code", "script", "Script", "lua", "Lua", "main", "content")
				if type(source) == "table" then
					local lines = {}
					for _, line in ipairs(source) do
						lines[#lines + 1] = tostring(line)
					end
					source = table.concat(lines, "\n")
				end
				if type(source) == "string" and string.match(source, "^%s*https?://%S+%s*$") then
					local sub, subReason = httpGet(cleanUrl(source) or source)
					if not sub then
						return nil, "the extension's source url failed (" .. tostring(subReason) .. ")"
					end
					source = (string.gsub(sub, "^\239\187\191", ""))
				end
				if type(source) ~= "string" or not string.find(source, "%S") then
					return nil, "the JSON has no \"source\" text (the Luau code of the extension)"
				end
				return {
					id = pick(data, "id", "Id", "ID"),
					title = pick(data, "title", "Title", "name", "Name") or guessTitle(source, url),
					icon = pick(data, "icon", "Icon", "image", "Image", "thumbnail", "logo"),
					source = source,
					url = url,
				}
			end

			return nil, "only JSON extensions can be installed - the link must open a .json file"
		end

		local function iconOf(value)
			if type(value) == "number" then
				return "rbxassetid://" .. tostring(math.floor(value))
			end
			if type(value) == "string" and value ~= "" then
				if string.match(value, "^%d+$") then
					return "rbxassetid://" .. value
				end
				return value
			end
			return A.Logo
		end

		local META_PATHS = {
			SAVE_DIR .. "/" .. HIDE_PREFIX .. "plugin_meta.json",
			SAVE_DIR .. "/plugin_meta.json",
		}
		local IMAGE_DIR = SAVE_DIR .. "/ext_images"
		local pluginMeta = {}
		do
			for _, path in ipairs(META_PATHS) do
				local ok, data = pcall(function()
					if not fs.readfile then
						return nil
					end
					if fs.isfile and not fs.isfile(path) then
						return nil
					end
					return HttpService:JSONDecode(fs.readfile(path))
				end)
				if ok and type(data) == "table" then
					pluginMeta = data
					break
				end
			end
		end

		local function ensureFolder(dir)
			if not fs.makefolder then
				return
			end
			local exists = false
			if fs.isfolder then
				local okDir, has = pcall(fs.isfolder, dir)
				exists = okDir and has == true
			end
			if not exists then
				pcall(fs.makefolder, dir)
			end
		end

		local function saveMeta()
			pcall(function()
				if not fs.writefile then
					return
				end
				ensureFolder(SAVE_DIR)
				local json = HttpService:JSONEncode(pluginMeta)
				for _, path in ipairs(META_PATHS) do
					pcall(fs.writefile, path, json)
				end
			end)
		end

		local function metaOf(id)
			local rec = pluginMeta[id]
			if type(rec) ~= "table" then
				rec = {}
				pluginMeta[id] = rec
			end
			return rec
		end

		local function isLink(value)
			return type(value) == "string" and string.match(value, "^%s*https?://") ~= nil
		end

		local function resolveImage(value, allowDownload)
			if type(value) == "number" then
				return "rbxassetid://" .. tostring(math.floor(value))
			end
			if type(value) ~= "string" then
				return nil, "no picture"
			end
			value = string.match(value, "^%s*(.-)%s*$") or value
			if value == "" then
				return nil, "no picture"
			end
			if string.match(value, "^%d+$") then
				return "rbxassetid://" .. value
			end
			if string.match(value, "^rbxassetid://") or string.match(value, "^rbxthumb://") or string.match(value, "^rbxasset://") then
				return value
			end
			if not isLink(value) then
				return nil, "use an image id (123456) or a link to a PNG / JPG"
			end
			local url = cleanUrl(value) or value
			local assetFn = findFn("getcustomasset", function() return getcustomasset end)
				or findFn("getsynasset", function() return getsynasset end)
			if not (assetFn and fs.writefile) then
				return nil, "this system cannot show a picture from a link (needs writefile + getcustomasset) - use an image id"
			end
			local key = shortHash(url)
			for _, kind in ipairs({ "png", "jpg" }) do
				local path = IMAGE_DIR .. "/" .. key .. "." .. kind
				local okFile, has = pcall(function()
					return fs.isfile and fs.isfile(path)
				end)
				if okFile and has then
					local okAsset, asset = pcall(assetFn, path)
					if okAsset and type(asset) == "string" and asset ~= "" then
						return asset
					end
				end
			end
			if not allowDownload then
				return nil, "not downloaded yet"
			end
			local body, reason = httpGet(url)
			if not body then
				return nil, "download failed (" .. tostring(reason) .. ")"
			end
			local kind
			if string.sub(body, 1, 4) == "\137PNG" then
				kind = "png"
			elseif string.sub(body, 1, 3) == "\255\216\255" then
				kind = "jpg"
			end
			if not kind then
				return nil, "the link is not a PNG / JPG picture"
			end
			ensureFolder(SAVE_DIR)
			ensureFolder(IMAGE_DIR)
			local path = IMAGE_DIR .. "/" .. key .. "." .. kind
			if not pcall(fs.writefile, path, body) then
				return nil, "could not save the picture file"
			end
			local okAsset, asset = pcall(assetFn, path)
			if okAsset and type(asset) == "string" and asset ~= "" then
				return asset
			end
			return nil, "the picture could not be loaded"
		end
		local plugins = {}
		local PROTECTED_IDS = { AXS_Hub = true }
		local function isProtected(entry)
			return entry ~= nil and (entry.protected == true or PROTECTED_IDS[entry.id] == true)
		end
		local ordinal = 0
		local current = nil
		local openPlugin, closePlugin, detachPlugin, attachPlugin, removePlugin

		local function info(entry)
			return { id = entry.id, title = entry.title, url = entry.url }
		end

		local function playShown(entry)
			if entry.onShown then
				task.defer(function()
					pcall(entry.onShown)
				end)
			end
		end

		local function makeLibrary(api)
			local RED = Theme.sh.bright
			local TILE_RED = Theme.sh.tile
			local LINE_RED = Theme.sh.line
			local OFF_GREY = Color3.fromRGB(85, 85, 85)
			local EDGE = Color3.fromRGB(42, 42, 42)
			local PLATE = Color3.fromRGB(12, 12, 12)
			local SWITCH_OFF = Color3.fromRGB(14, 14, 14)
			local RIM_OFF = Color3.fromRGB(40, 40, 40)
			local RIM_ON = Theme.sh.rim
			local BTN = {
				H = 0.485,
				BOXH = 0.64,
				SQ = 0.45,
				CORNER = 0.22,
				PAD = 0.27,
				RIGHT = 0.9716,
				PRESS = Theme.sh.press,
				RIM = RIM_OFF,
				RIMW = 0.05,
				SWRIM = Color3.fromRGB(58, 56, 56),
				SWRIMW = 0.055,
				DDRIMW = 0.05,
				RIM_MIN = 1,
				RIM_MAX = 2,
			}
			local KNOB_SIZE, KNOB_PRESS = 0.78, 0.66
			local KNOB_OFF_X, KNOB_ON_X = 0.265, 0.735
			local function rim(color, fraction, minPx, maxPx)
				local stroke = new("UIStroke", { Color = color, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
				local conn
				local function refit()
					local owner = stroke.Parent
					if owner and owner:IsA("GuiObject") and owner.AbsoluteSize.Y > 0 then
						stroke.Thickness = math.clamp(owner.AbsoluteSize.Y * fraction, minPx or BTN.RIM_MIN, maxPx or BTN.RIM_MAX)
					end
				end
				stroke:GetPropertyChangedSignal("Parent"):Connect(function()
					if conn then
						conn:Disconnect()
						conn = nil
					end
					local owner = stroke.Parent
					if owner and owner:IsA("GuiObject") then
						conn = owner:GetPropertyChangedSignal("AbsoluteSize"):Connect(refit)
						refit()
					end
				end)
				return stroke
			end
			Theme.onChange(function(theme)
				local sh = theme.sh
				RED, TILE_RED, LINE_RED, RIM_ON, BTN.PRESS = sh.bright, sh.tile, sh.line, sh.rim, sh.press
			end)
			local function switchLook(track, on, animate)
				local stroke = track:FindFirstChildOfClass("UIStroke")
				local fill = on and RED or SWITCH_OFF
				local rim = on and RIM_ON or BTN.SWRIM
				local shade = on and 0 or 0.1
				if animate then
					tween(track, 0.15, { BackgroundColor3 = fill, BackgroundTransparency = shade })
					if stroke then
						tween(stroke, 0.15, { Color = rim })
					end
				else
					track.BackgroundColor3 = fill
					track.BackgroundTransparency = shade
					if stroke then
						stroke.Color = rim
					end
				end
			end
			local HUB_RATIO = (0.925 * 16) / ((0.975 - PLUGIN_Y) * 9)
			local ROW_X, ROW_W = 0.0859, 0.893
			local TAB_X, TAB_SIZE, TAB_STEP, TAB_Y = 0.0378, 0.0594, 0.1306, 0.1289
			local ROW_H, SECTION_H, LABEL_H, GAP = 0.2144, 0.1, 0.11, 0.0235
			local MAX_LIST = 5
			local ICONS = {
				home = A.Home, executor = A.Executor, script = A.Executor, editor = A.Executor, cloud = A.ScriptHub, scripthub = A.ScriptHub,
				intelligence = A.Intelligence, extensions = A.Extensions, plugin = A.Extensions, settings = A.Settings, logo = A.Logo, hub = A.HubIcon,
			}

			local lib = {}
			local window = nil

			local function field(o, ...)
				for _, key in ipairs({ ... }) do
					local v = o[key]
					if v ~= nil then
						return v
					end
				end
				return nil
			end

			local function norm(first, ...)
				if type(first) == "table" then
					return first
				end
				local o = { Title = first }
				local extra = table.pack(...)
				for i = 1, extra.n do
					local v = extra[i]
					if type(v) == "function" then
						o.Callback = v
					elseif type(v) == "table" then
						o.Options = v
					elseif o.Default == nil and v ~= nil then
						o.Default = v
					end
				end
				return o
			end

			local function method(obj, fn)
				return function(first, ...)
					if first == obj then
						return fn(...)
					end
					return fn(first, ...)
				end
			end

			local function fire(callback, ...)
				if type(callback) ~= "function" then
					return
				end
				local ok, err = pcall(callback, ...)
				if not ok then
					logWarn(
						"Extension '" .. tostring(api.Title) .. "' callback failed: " .. tostring(err),
						"the function you gave to a hub element raised an error",
						"fix the callback in the extension's source"
					)
				end
			end

			local function assetOf(value)
				if type(value) == "number" then
					return "rbxassetid://" .. string.format("%.0f", value)
				end
				if type(value) == "string" and value ~= "" then
					local named = ICONS[string.lower(value)]
					if named then
						return named
					end
					if string.match(value, "^%d+$") then
						return "rbxassetid://" .. value
					end
					if string.find(value, "://", 1, true) then
						return value
					end
				end
				return nil
			end

			local function firstChar(text)
				local ok, cut = pcall(function()
					return utf8.offset(text, 2)
				end)
				local last = ok and cut and (cut - 1) or 1
				local char = string.sub(text, 1, last)
				return char ~= "" and string.upper(char) or "?"
			end

			local function createWindow(first, ...)
				local wo = norm(first, ...)
				if api.SetLeftGlow then
					api.SetLeftGlow(true)
				end
				if window and window.Frame and window.Frame.Parent then
					pcall(function()
						window.Frame:Destroy()
					end)
				end

				local stage = new("Frame", {
					Name = "HubLibraryStage",
					AnchorPoint = CENTER,
					Position = UDim2.fromScale(0.5, 0.5),
					Size = UDim2.fromScale(1, 1),
					BackgroundTransparency = 1,
					Parent = api.Frame,
				}, { new("UIAspectRatioConstraint", { AspectRatio = HUB_RATIO }) })

				local win = { Frame = stage, Flags = {}, Tabs = {}, Title = tostring(field(wo, "Title", "Name", "Text") or api.Title or "") }
				window = win
				local tabs = win.Tabs
				local current = nil
				local openList = nil

				local catcher = new("TextButton", {
					Name = "ListCatcher",
					Text = "",
					AutoButtonColor = false,
					BackgroundTransparency = 1,
					Size = UDim2.fromScale(1, 1),
					ZIndex = 40,
					Visible = false,
					Parent = stage,
				})
				local function closeList()
					if openList then
						local close = openList
						openList = nil
						pcall(close)
					end
					catcher.Visible = false
				end
				catcher.Activated:Connect(closeList)

				local function unit()
					local h = stage.AbsoluteSize.Y
					if h < 10 then
						h = 300
					end
					return h
				end
				local function applySizes()
					local h = unit()
					for _, tab in ipairs(tabs) do
						tab.layout.Padding = UDim.new(0, math.floor(h * GAP))
						for _, item in ipairs(tab.items) do
							if item.frame.Parent then
								item.frame.Size = UDim2.new(1, 0, 0, math.max(8, math.floor(h * item.h)))
							end
						end
					end
				end
				stage:GetPropertyChangedSignal("AbsoluteSize"):Connect(applySizes)

				local function layoutTabs()
					local n = #tabs
					local step = TAB_STEP
					if n > 1 then
						step = math.min(TAB_STEP, (0.9 - TAB_Y) / (n - 1))
					end
					local k = math.min(1, step / TAB_STEP)
					for i, tab in ipairs(tabs) do
						tab.tile.Position = UDim2.fromScale(TAB_X, TAB_Y + (i - 1) * step)
						tab.tile.Size = UDim2.fromScale(TAB_SIZE * k, 0.1143 * k)
					end
				end

				local function playTab(tab)
					tab.scroll.CanvasPosition = Vector2.new(0, 0)
					for i, item in ipairs(tab.items) do
						if item.alpha < 1 then
							item.frame.BackgroundTransparency = 1
							task.delay(math.min((i - 1) * 0.05, 0.5), function()
								if item.frame.Parent then
									tween(item.frame, 0.4, { BackgroundTransparency = item.alpha })
								end
							end)
						end
					end
				end

				local function showTab(tab, animate)
					if current == tab then
						return
					end
					closeList()
					current = tab
					for _, other in ipairs(tabs) do
						local on = other == tab
						other.scroll.Visible = on
						tween(other.tile, 0.25, { BackgroundTransparency = on and 0 or 1 })
					end
					if api.SetSubtitle then
						api.SetSubtitle(tab.Header)
					end
					if animate then
						playTab(tab)
					end
				end

				local function addTab(first, ...)
					local to = norm(first, ...)
					local title = tostring(field(to, "Title", "Name", "Text") or ("Tab " .. (#tabs + 1)))
					local tab = { Title = title, Header = tostring(field(to, "Header", "Subtitle") or title), items = {}, order = 0 }

					local layout = new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 7) })
					local scroll = new("ScrollingFrame", {
						Name = "Page_" .. title,
						BackgroundTransparency = 1,
						BorderSizePixel = 0,
						Position = UDim2.fromScale(ROW_X, 0.043),
						Size = UDim2.fromScale(ROW_W, 0.957),
						CanvasSize = UDim2.new(0, 0, 0, 0),
						AutomaticCanvasSize = Enum.AutomaticSize.Y,
						ScrollingDirection = Enum.ScrollingDirection.Y,
						ScrollBarThickness = 3,
						ScrollBarImageColor3 = Color3.fromRGB(150, 150, 150),
						Visible = false,
						Parent = stage,
					}, { layout })
					tab.scroll, tab.layout = scroll, layout

					local tile = new("TextButton", {
						Name = "Tab_" .. title,
						Text = "",
						AutoButtonColor = false,
						AnchorPoint = CENTER,
						Position = UDim2.fromScale(TAB_X, TAB_Y),
						Size = UDim2.fromScale(TAB_SIZE, 0.1143),
						BackgroundColor3 = TILE_RED,
						BackgroundTransparency = 1,
						BorderSizePixel = 0,
						Parent = stage,
					}, { corner(0.22), ratio(1) })
					local asset = assetOf(field(to, "Icon", "Image"))
					if asset then
						new("ImageLabel", {
							Name = "Icon",
							Image = asset,
							ScaleType = Enum.ScaleType.Fit,
							AnchorPoint = CENTER,
							Position = UDim2.fromScale(0.5, 0.5),
							Size = UDim2.fromScale(0.62, 0.62),
							BackgroundTransparency = 1,
							Parent = tile,
						})
					else
						label({
							Name = "Letter",
							Text = firstChar(title),
							FontFace = FONT.Black,
							TextColor3 = WHITE,
							AnchorPoint = CENTER,
							Position = UDim2.fromScale(0.5, 0.5),
							Size = UDim2.fromScale(0.5, 0.5),
							Parent = tile,
						})
					end
					pressFx(tile)
					tab.tile = tile
					tile.Activated:Connect(function()
						showTab(tab, true)
					end)

					local function newItem(h, plate)
						tab.order = tab.order + 1
						local frame = new("Frame", {
							Name = "Item_" .. tab.order,
							BackgroundColor3 = Color3.new(0, 0, 0),
							BackgroundTransparency = plate and 0.7 or 1,
							BorderSizePixel = 0,
							LayoutOrder = tab.order,
							Size = UDim2.new(1, 0, 0, math.max(8, math.floor(unit() * h))),
							Parent = scroll,
						})
						if plate then
							corner(0.22).Parent = frame
						end
						tab.items[#tab.items + 1] = { frame = frame, h = h, alpha = plate and 0.7 or 1 }
						return frame
					end

					local function rowTitle(frame, title, desc)
						if type(desc) == "string" and desc ~= "" then
							label({
								Name = "Title",
								Text = title,
								FontFace = FONT.Body,
								TextXAlignment = Enum.TextXAlignment.Left,
								TextYAlignment = Enum.TextYAlignment.Bottom,
								Position = UDim2.fromScale(0.024, 0.16),
								Size = UDim2.fromScale(0.5, 0.36),
								Parent = frame,
							})
							label({
								Name = "Description",
								Text = desc,
								FontFace = FONT.Description,
								TextXAlignment = Enum.TextXAlignment.Left,
								TextYAlignment = Enum.TextYAlignment.Top,
								TextTransparency = 0.5,
								AnchorPoint = Vector2.new(0, 1),
								Position = UDim2.fromScale(0.024, 0.85),
								Size = UDim2.fromScale(0.55, 0.25),
								Parent = frame,
							})
						else
							label({
								Name = "Title",
								Text = title,
								FontFace = FONT.Body,
								TextXAlignment = Enum.TextXAlignment.Left,
								AnchorPoint = Vector2.new(0, 0.5),
								Position = UDim2.fromScale(0.024, 0.5),
								Size = UDim2.fromScale(0.5, 0.5),
								Parent = frame,
							})
						end
					end

					local function titleOf(o)
						return tostring(field(o, "Title", "Name", "Text", "Label") or "")
					end

					local function addSection(first, ...)
						local o = norm(first, ...)
						local frame = newItem(SECTION_H, false)
						label({
							Name = "Title",
							Text = titleOf(o),
							FontFace = FONT.Title,
							TextXAlignment = Enum.TextXAlignment.Left,
							AnchorPoint = Vector2.new(0, 1),
							Position = UDim2.fromScale(0.026, 0.72),
							Size = UDim2.fromScale(0.6, 0.55),
							Parent = frame,
						})
						new("Frame", {
							Name = "Line",
							AnchorPoint = Vector2.new(0, 1),
							Position = UDim2.fromScale(0, 1),
							Size = UDim2.new(1, 0, 0, 2),
							BackgroundColor3 = LINE_RED,
							BorderSizePixel = 0,
							Parent = frame,
						})
						return {}
					end

					local function addLabel(first, ...)
						local o = norm(first, ...)
						local frame = newItem(LABEL_H, true)
						label({
							Name = "Text",
							Text = titleOf(o),
							FontFace = FONT.Description,
							TextXAlignment = Enum.TextXAlignment.Left,
							AnchorPoint = CENTER,
							Position = UDim2.fromScale(0.5, 0.5),
							Size = UDim2.fromScale(0.94, 0.5),
							Parent = frame,
						})
						local el = {}
						el.Set = method(el, function(text)
							local shown = frame:FindFirstChild("Text")
							if shown then
								shown.Text = tostring(text or "")
							end
						end)
						return el
					end

					local function addToggle(first, ...)
						local o = norm(first, ...)
						local title = titleOf(o)
						local frame = newItem(ROW_H, true)
						rowTitle(frame, title, field(o, "Description", "Desc", "Content"))
						local on = field(o, "Default", "CurrentValue", "Value", "Enabled") == true
						local callback = field(o, "Callback", "OnChange", "Changed")
						local flag = tostring(field(o, "Flag", "Id") or title)
						win.Flags[flag] = on

						local track = new("TextButton", {
							Name = "Toggle",
							Text = "",
							AutoButtonColor = false,
							AnchorPoint = Vector2.new(1, 0.5),
							Position = UDim2.fromScale(0.979, 0.5),
							Size = UDim2.fromScale(0.15, 0.606),
							BackgroundColor3 = on and RED or SWITCH_OFF,
							BackgroundTransparency = on and 0 or 0.1,
							BorderSizePixel = 0,
							Parent = frame,
						}, { corner(0.5), rim(on and RIM_ON or BTN.SWRIM, BTN.SWRIMW), ratio(1.95) })
						local knob = new("Frame", {
							Name = "Knob",
							AnchorPoint = CENTER,
							Position = UDim2.fromScale(on and KNOB_ON_X or KNOB_OFF_X, 0.5),
							Size = UDim2.fromScale(KNOB_SIZE, KNOB_SIZE),
							BackgroundColor3 = WHITE,
							BorderSizePixel = 0,
							Parent = track,
						}, { corner(0.5), ratio(1) })
						pressFx(track)
						track.InputBegan:Connect(function(input)
							if isTap(input) then
								tween(knob, 0.1, { Size = UDim2.fromScale(KNOB_PRESS, KNOB_PRESS) })
							end
						end)
						track.InputEnded:Connect(function(input)
							if isTap(input) then
								tween(knob, 0.25, { Size = UDim2.fromScale(KNOB_SIZE, KNOB_SIZE) }, Enum.EasingStyle.Back)
							end
						end)

						local function set(value, silent)
							value = value == true
							if value == on then
								return
							end
							on = value
							win.Flags[flag] = on
							tween(knob, 0.18, { Position = UDim2.fromScale(on and KNOB_ON_X or KNOB_OFF_X, 0.5) }, Enum.EasingStyle.Back)
							switchLook(track, on, true)
							if not silent then
								fire(callback, on)
							end
						end
						track.Activated:Connect(function()
							set(not on)
						end)

						local el = {}
						el.Set = method(el, function(value)
							set(value, true)
						end)
						el.Get = method(el, function()
							return on
						end)
						return el
					end

					local function addButton(first, ...)
						local o = norm(first, ...)
						local frame = newItem(ROW_H, true)
						rowTitle(frame, titleOf(o), field(o, "Description", "Desc", "Content"))
						local callback = field(o, "Callback", "OnClick", "Clicked")
						local button = new("TextButton", {
							Name = "Action",
							Text = tostring(field(o, "ButtonText", "Button", "Action") or "Run"),
							FontFace = FONT.Title,
							TextColor3 = WHITE,
							TextScaled = true,
							AutoButtonColor = false,
							AnchorPoint = Vector2.new(1, 0.5),
							Position = UDim2.fromScale(BTN.RIGHT, 0.5),
							Size = UDim2.fromScale(0.2, BTN.H),
							BackgroundColor3 = RED,
							BorderSizePixel = 0,
							Parent = frame,
						}, { corner(BTN.CORNER), new("UIPadding", { PaddingTop = UDim.new(BTN.PAD, 0), PaddingBottom = UDim.new(BTN.PAD, 0) }) })
						pressFx(button)
						button.Activated:Connect(function()
							fire(callback)
						end)
						local el = {}
						el.SetText = method(el, function(text)
							button.Text = tostring(text or "")
						end)
						return el
					end

					local function addStepper(first, ...)
						local o = norm(first, ...)
						local title = titleOf(o)
						local frame = newItem(ROW_H, true)
						rowTitle(frame, title, field(o, "Description", "Desc", "Content"))
						local min = tonumber(field(o, "Min", "Minimum")) or 0
						local max = tonumber(field(o, "Max", "Maximum")) or 100
						local step = tonumber(field(o, "Step", "Increment")) or 1
						if step <= 0 then
							step = 1
						end
						local callback = field(o, "Callback", "OnChange", "Changed")
						local flag = tostring(field(o, "Flag", "Id") or title)
						local value = math.clamp(tonumber(field(o, "Default", "CurrentValue", "Value")) or min, min, max)
						win.Flags[flag] = value

						local box = new("TextBox", {
							Name = "Value",
							Text = tostring(value),
							FontFace = FONT.Body,
							TextColor3 = WHITE,
							TextScaled = true,
							ClearTextOnFocus = false,
							AnchorPoint = CENTER,
							Position = UDim2.fromScale(0.7769, 0.5),
							Size = UDim2.fromScale(0.247, BTN.BOXH),
							BackgroundColor3 = Color3.fromRGB(15, 15, 15),
							BorderSizePixel = 0,
							Parent = frame,
						}, {
							corner(0.33),
							rim(BTN.RIM, BTN.RIMW),
							new("UIPadding", { PaddingTop = UDim.new(0.3, 0), PaddingBottom = UDim.new(0.3, 0) }),
						})
						local function set(v, silent)
							v = math.clamp(math.floor(v / step + 0.5) * step, min, max)
							v = math.floor(v * 1000000 + 0.5) / 1000000
							box.Text = tostring(v)
							if v ~= value then
								value = v
								win.Flags[flag] = value
								if not silent then
									fire(callback, value)
								end
							end
						end
						box.FocusLost:Connect(function()
							local typed = tonumber(string.match(box.Text, "%-?%d+%.?%d*"))
							set(typed or value)
						end)
						local function square(text, x, delta)
							local button = new("TextButton", {
								Name = text == "+" and "Plus" or "Minus",
								Text = text,
								FontFace = FONT.Title,
								TextColor3 = WHITE,
								TextScaled = true,
								AutoButtonColor = false,
								AnchorPoint = Vector2.new(1, 0.5),
								Position = UDim2.fromScale(x, 0.5),
								Size = UDim2.fromScale(0.5, BTN.SQ),
								BackgroundColor3 = RED,
								BorderSizePixel = 0,
								Parent = frame,
							}, {
								corner(BTN.CORNER),
								ratio(1),
								new("UIPadding", { PaddingTop = UDim.new(BTN.PAD, 0), PaddingBottom = UDim.new(BTN.PAD, 0), PaddingLeft = UDim.new(BTN.PAD, 0), PaddingRight = UDim.new(BTN.PAD, 0) }),
							})
							pressFx(button)
							button.Activated:Connect(function()
								set(value + delta)
							end)
						end
						square("-", 0.6384, -step)
						square("+", BTN.RIGHT, step)

						local el = {}
						el.Set = method(el, function(v)
							set(tonumber(v) or value, true)
						end)
						el.Get = method(el, function()
							return value
						end)
						return el
					end

					local function addInput(first, ...)
						local o = norm(first, ...)
						local title = titleOf(o)
						local frame = newItem(ROW_H, true)
						rowTitle(frame, title, field(o, "Description", "Desc", "Content"))
						local callback = field(o, "Callback", "OnChange", "Changed")
						local flag = tostring(field(o, "Flag", "Id") or title)
						local text = tostring(field(o, "Default", "CurrentValue", "Value") or "")
						win.Flags[flag] = text
						local box = new("TextBox", {
							Name = "Input",
							Text = text,
							PlaceholderText = tostring(field(o, "Placeholder", "PlaceholderText") or ""),
							PlaceholderColor3 = Color3.fromRGB(120, 120, 120),
							FontFace = FONT.Body,
							TextColor3 = WHITE,
							TextScaled = true,
							ClearTextOnFocus = false,
							AnchorPoint = Vector2.new(1, 0.5),
							Position = UDim2.fromScale(0.979, 0.5),
							Size = UDim2.fromScale(0.3, 0.62),
							BackgroundColor3 = PLATE,
							BackgroundTransparency = 0.2,
							BorderSizePixel = 0,
							Parent = frame,
						}, {
							corner(0.3),
							rim(EDGE, 0.04, 1, 1.5),
							new("UIPadding", {
								PaddingTop = UDim.new(0.2, 0),
								PaddingBottom = UDim.new(0.2, 0),
								PaddingLeft = UDim.new(0.06, 0),
								PaddingRight = UDim.new(0.06, 0),
							}),
						})
						box.FocusLost:Connect(function()
							text = box.Text
							win.Flags[flag] = text
							fire(callback, text)
						end)

						local TEXTBOX_PROMPT_TITLE = "Textbox"
						local TEXTBOX_PROMPT_HINT = "Research..."
						box.TextEditable = false
						local boxTap = new("TextButton", {
							Name = "InputTap",
							Text = "",
							AutoButtonColor = false,
							AnchorPoint = box.AnchorPoint,
							Position = box.Position,
							Size = box.Size,
							BackgroundTransparency = 1,
							BorderSizePixel = 0,
							ZIndex = box.ZIndex + 1,
							Parent = frame,
						})
						boxTap.Activated:Connect(function()
							if not openInstantCode then
								return
							end
							openInstantCode({
								title = UiLang.tr(TEXTBOX_PROMPT_TITLE),
								placeholder = UiLang.tr(TEXTBOX_PROMPT_HINT),
								text = text,
								allowEmpty = true,
								hideGui = true,
								onSubmit = function(typed)
									text = typed
									box.Text = typed
									win.Flags[flag] = typed
									fire(callback, typed)
								end,
							})
						end)

						local el = {}
						el.Set = method(el, function(v)
							text = tostring(v or "")
							box.Text = text
							win.Flags[flag] = text
						end)
						el.Get = method(el, function()
							return text
						end)
						return el
					end

					local function addDropdown(first, ...)
						local o = norm(first, ...)
						local title = titleOf(o)
						local frame = newItem(ROW_H, true)
						rowTitle(frame, title, field(o, "Description", "Desc", "Content"))
						local multi = field(o, "Multi", "Multiple", "MultiSelect") == true
						local callback = field(o, "Callback", "OnChange", "Changed")
						local flag = tostring(field(o, "Flag", "Id") or title)
						local placeholder = tostring(field(o, "Placeholder", "PlaceholderText") or "None")
						if placeholder == "" then
							placeholder = "None"
						end

						local options = {}
						local function setOptionsList(list)
							options = {}
							for _, v in ipairs(type(list) == "table" and list or {}) do
								options[#options + 1] = tostring(v)
							end
						end
						setOptionsList(field(o, "Options", "Values", "List", "Items"))

						local default = field(o, "Default", "CurrentValue", "Value", "CurrentOption")
						local selected = {}
						local single = nil
						if multi then
							if type(default) == "table" then
								for _, v in ipairs(default) do
									if tostring(v) ~= "" then
										selected[tostring(v)] = true
									end
								end
							elseif default ~= nil and tostring(default) ~= "" then
								selected[tostring(default)] = true
							end
						else
							if type(default) == "table" then
								default = default[1]
							end
							if default ~= nil and tostring(default) ~= "" then
								single = tostring(default)
							end
						end

						local function valueNow()
							if not multi then
								return single
							end
							local out = {}
							for _, name in ipairs(options) do
								if selected[name] then
									out[#out + 1] = name
								end
							end
							return out
						end
						local function shownText()
							if multi then
								local picked = valueNow()
								return #picked == 0 and placeholder or table.concat(picked, ", ")
							end
							return single or placeholder
						end
						win.Flags[flag] = valueNow()

						local button = new("TextButton", {
							Name = "Dropdown",
							Text = "",
							AutoButtonColor = false,
							AnchorPoint = Vector2.new(1, 0.5),
							Position = UDim2.fromScale(0.979, 0.5),
							Size = UDim2.fromScale(0.26, 0.62),
							BackgroundColor3 = PLATE,
							BackgroundTransparency = 0.2,
							BorderSizePixel = 0,
							Parent = frame,
						}, { corner(0.35), rim(RIM_OFF, BTN.DDRIMW) })
						local shown = label({
							Name = "Selected",
							Text = shownText(),
							FontFace = FONT.Title,
							TextXAlignment = Enum.TextXAlignment.Left,
							Position = UDim2.fromScale(0.08, 0.27),
							Size = UDim2.fromScale(0.62, 0.46),
							Parent = button,
						})
						local arrow = label({
							Name = "Arrow",
							Text = "v",
							FontFace = FONT.Black,
							TextColor3 = RED,
							AnchorPoint = CENTER,
							Position = UDim2.fromScale(0.86, 0.5),
							Size = UDim2.fromScale(0.16, 0.34),
							Parent = button,
						})
						pressFx(button)

						local list = new("ScrollingFrame", {
							Name = "DropList",
							Visible = false,
							BackgroundColor3 = Color3.fromRGB(0, 0, 0),
							BackgroundTransparency = 0.03,
							BorderSizePixel = 0,
							CanvasSize = UDim2.new(0, 0, 0, 0),
							AutomaticCanvasSize = Enum.AutomaticSize.Y,
							ScrollBarThickness = 3,
							ScrollBarImageColor3 = Color3.fromRGB(255, 255, 255),
							ScrollBarImageTransparency = 0.15,
							ScrollingDirection = Enum.ScrollingDirection.Y,
							ClipsDescendants = true,
							ZIndex = 50,
							Parent = stage,
						}, {
							corner(0.12),
							rim(RIM_OFF, 0.012, 1, 1.5),
							new("UIPadding", {
								PaddingTop = UDim.new(0, 3),
								PaddingBottom = UDim.new(0, 3),
								PaddingLeft = UDim.new(0, 4),
								PaddingRight = UDim.new(0, 6),
							}),
							new("UIListLayout", {
								SortOrder = Enum.SortOrder.LayoutOrder,
								HorizontalAlignment = Enum.HorizontalAlignment.Center,
								Padding = UDim.new(0, 2),
							}),
						})
						local buttons = {}
						local function mark()
							for name, item in pairs(buttons) do
								local on = multi and selected[name] == true or (not multi and name == single)
								item.TextColor3 = on and RED or WHITE
							end
						end
						local function choose(name)
							if multi then
								selected[name] = (not selected[name]) or nil
								shown.Text = shownText()
								mark()
								win.Flags[flag] = valueNow()
								fire(callback, valueNow())
							else
								single = name
								shown.Text = shownText()
								mark()
								win.Flags[flag] = single
								closeList()
								fire(callback, single)
							end
						end
						local function rebuild()
							for _, item in pairs(buttons) do
								item:Destroy()
							end
							buttons = {}
							for i, name in ipairs(options) do
								local item = new("TextButton", {
									Name = name,
									Text = name,
									FontFace = FONT.Body,
									TextColor3 = WHITE,
									TextScaled = true,
									AutoButtonColor = false,
									BackgroundTransparency = 1,
									BorderSizePixel = 0,
									LayoutOrder = i,
									Size = UDim2.new(1, 0, 0, 24),
									ZIndex = 51,
									Parent = list,
								}, { new("UIPadding", { PaddingTop = UDim.new(0.22, 0), PaddingBottom = UDim.new(0.22, 0) }) })
								pressFx(item)
								item.Activated:Connect(function()
									choose(name)
								end)
								buttons[name] = item
							end
							mark()
						end
						rebuild()

						local function open()
							closeList()
							if #options == 0 then
								return
							end
							local sa, sp = stage.AbsoluteSize, stage.AbsolutePosition
							local bs, bp = button.AbsoluteSize, button.AbsolutePosition
							if sa.X < 4 or sa.Y < 4 then
								return
							end
							local k = Theme.uiScaleOf(stage)
							local optionH = math.max(14, math.floor(bs.Y * 0.95 / k))
							for _, item in pairs(buttons) do
								item.Size = UDim2.new(1, 0, 0, optionH)
							end
							local count = #options > MAX_LIST and (MAX_LIST - 0.5) or #options
							local w = bs.X * 1.1
							local h = math.min((optionH * count + 2 * math.max(math.ceil(count) - 1, 0) + 6) * k, sa.Y - 8)
							local x = bp.X + bs.X - w - sp.X
							local y = bp.Y + bs.Y + 4 - sp.Y
							if y + h > sa.Y then
								y = bp.Y - sp.Y - h - 4
							end
							y = math.max(0, y)
							list.Position = UDim2.fromScale(x / sa.X, y / sa.Y)
							list.Size = UDim2.fromScale(w / sa.X, h / sa.Y)
							list.CanvasPosition = Vector2.new(0, 0)
							list.BackgroundTransparency = 1
							list.Visible = true
							tween(list, 0.15, { BackgroundTransparency = 0.05 })
							tween(arrow, 0.25, { Rotation = 180 }, Enum.EasingStyle.Back)
							catcher.Visible = true
							openList = function()
								list.Visible = false
								tween(arrow, 0.25, { Rotation = 0 }, Enum.EasingStyle.Back)
							end
						end
						button.Activated:Connect(open)

						local el = {}
						el.Set = method(el, function(v)
							if multi then
								selected = {}
								if type(v) == "table" then
									for _, x in ipairs(v) do
										selected[tostring(x)] = true
									end
								elseif v ~= nil then
									selected[tostring(v)] = true
								end
							else
								if type(v) == "table" then
									v = v[1]
								end
								single = (v ~= nil and tostring(v) ~= "") and tostring(v) or nil
							end
							shown.Text = shownText()
							mark()
							win.Flags[flag] = valueNow()
						end)
						el.Get = method(el, function()
							return valueNow()
						end)
						el.SetOptions = method(el, function(list2)
							setOptionsList(list2)
							local present = {}
							for _, name in ipairs(options) do
								present[name] = true
							end
							if multi then
								for name in pairs(selected) do
									if not present[name] then
										selected[name] = nil
									end
								end
							elseif single and not present[single] then
								single = nil
							end
							rebuild()
							shown.Text = shownText()
							win.Flags[flag] = valueNow()
						end)
						el.Refresh = el.SetOptions
						return el
					end

					local ADDERS = {
						{ addSection, "AddSection", "CreateSection", "Section" },
						{ addLabel, "AddLabel", "CreateLabel", "AddParagraph", "Label" },
						{ addToggle, "AddToggle", "CreateToggle", "Toggle" },
						{ addButton, "AddButton", "CreateButton", "Button" },
						{ addStepper, "AddSlider", "AddStepper", "CreateSlider", "Slider" },
						{ addInput, "AddInput", "AddTextbox", "CreateInput", "Input" },
						{ addDropdown, "AddDropdown", "CreateDropdown", "Dropdown" },
					}
					for _, def in ipairs(ADDERS) do
						local fn = method(tab, def[1])
						for i = 2, #def do
							tab[def[i]] = fn
						end
					end
					tab.Select = method(tab, function()
						showTab(tab, true)
					end)

					tabs[#tabs + 1] = tab
					layoutTabs()
					applySizes()
					if #tabs == 1 then
						showTab(tab, false)
					end
					return tab
				end

				local addTabFn = method(win, addTab)
				for _, name in ipairs({ "AddTab", "CreateTab", "MakeTab", "NewTab" }) do
					win[name] = addTabFn
				end
				win.SelectTab = method(win, function(which)
					for i, tab in ipairs(tabs) do
						if tab == which or i == which or tab.Title == which then
							showTab(tab, true)
							return
						end
					end
				end)
				win.Notify = method(win, function(title, text, style)
					api.Notify(title, text, style)
				end)
				win.Destroy = method(win, function()
					closeList()
					pcall(function()
						stage:Destroy()
					end)
					if window == win then
						window = nil
					end
				end)

				api.OnShown(function()
					if current then
						playTab(current)
					end
				end)
				if win.Title ~= "" and api.SetSubtitle then
					api.SetSubtitle(win.Title)
				end
				return win
			end

			lib.CreateWindow = method(lib, createWindow)
			for _, name in ipairs({ "MakeWindow", "NewWindow", "Window", "New" }) do
				lib[name] = lib.CreateWindow
			end
			lib.Notify = method(lib, function(title, text, style)
				api.Notify(title, text, style)
			end)
			return lib
		end

		local function makeApi(entry)
			local api = {
				Id = entry.id,
				Title = entry.title,
				Frame = entry.frame,
				HttpGet = httpGet,
				Notify = function(title, text, style)
					showToast({ style = style or "info", title = tostring(title or entry.title), text = tostring(text or "") })
				end,
				Run = function(name, source, opts)
					local called, ok = callHook("OnRun", tostring(name or entry.title), tostring(source or ""), opts)
					return called and ok
				end,
				Close = function()
					if current == entry then
						closePlugin()
					end
				end,
				Detach = function()
					detachPlugin(entry)
				end,
				Attach = function()
					attachPlugin(entry)
				end,
				SetSubtitle = function(text)
					local newText = text ~= nil and tostring(text) or nil
					local changedText = newText ~= entry.subtitle
					entry.subtitle = newText
					local lbl = entry.subtitleLabel
					if lbl and lbl.Parent then
						lbl.Text = entry.subtitle or ""
						if changedText then
							lbl.TextTransparency = 1
							tween(lbl, 0.3, { TextTransparency = 0 })
						end
					end
				end,
				OnShown = function(fn)
					entry.onShown = type(fn) == "function" and fn or nil
				end,
				SetLeftGlow = function(on)
					entry.leftGlow = on ~= false
				end,
			}
			api.Library = makeLibrary(api)
			return api
		end

		local function failPlugin(entry, err)
			entry.loaded = false
			logWarn(
				"Extension '" .. tostring(entry.title) .. "' failed: " .. tostring(err),
				"the extension's code does not compile or raised an error",
				"fix the extension's source - tap its tile again to retry"
			)
			pcall(function()
				entry.frame:ClearAllChildren()
			end)
			if current == entry then
				closePlugin()
			end
			showToast({ style = "error", title = entry.title, text = string.sub(tostring(err), 1, 140) })
		end

		local function startPlugin(entry)
			if entry.loaded then
				return
			end
			entry.loaded = true
			if entry.builder then
				local ok, err = pcall(entry.builder, makeApi(entry))
				if not ok then
					failPlugin(entry, err)
				end
				return
			end
			local ls = Sys.getLoadstring()
			if not ls then
				failPlugin(entry, "loadstring is not available in this environment (normal Roblox clients block it)")
				return
			end
			local called, fn, err = pcall(ls, entry.source or "", "=" .. entry.title)
			if not called then
				called, fn, err = pcall(ls, entry.source or "")
			end
			if not called or type(fn) ~= "function" then
				failPlugin(entry, "syntax error: " .. tostring(called and err or fn))
				return
			end
			task.spawn(function()
				local okRun, runErr = pcall(fn, makeApi(entry))
				if not okRun then
					failPlugin(entry, runErr)
				end
			end)
		end

		local function openFloat(entry)
			local WIN_RATIO = 1.788
			local BAR_H = 0.124
			local BODY_Y = 0.07
			local SMALL_SIZE = UDim2.fromScale(0.52, 0.66)
			local BIG_SIZE = UDim2.fromScale(0.86, 0.92)
			local EXIT_RED = Theme.sh.exit

			local win = new("Frame", {
				Name = "ExtensionWindow",
				AnchorPoint = CENTER,
				Position = UDim2.fromScale(0.5, 0.5),
				Size = SMALL_SIZE,
				BackgroundColor3 = BG_BASE_COLOR,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Active = true,
				ClipsDescendants = true,
				ZIndex = 700,
				Parent = gui,
			}, {
				corner(0.03),
				new("UIAspectRatioConstraint", { AspectRatio = WIN_RATIO }),
				new("UIScale", { Name = "PopScale", Scale = 0.86 }),
			})
			local popScale = win.PopScale

			local winArt = new("ImageLabel", {
				Name = "BackgroundImage",
				Image = A.Background,
				ImageColor3 = BG_TINT,
				ImageTransparency = 1,
				ScaleType = Enum.ScaleType.Stretch,
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				ZIndex = 700,
				Parent = win,
			}, { corner(0.03) })

			local winGlow = nil
			if entry.leftGlow then
				winGlow = new("Frame", {
					Name = "LeftGlow",
					BackgroundColor3 = Color3.new(0, 0, 0),
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					Size = UDim2.fromScale(LEFT_GLOW.Width, 1),
					Active = false,
					ZIndex = LEFT_GLOW.ZIndex,
					Parent = win,
				}, {
					new("UIGradient", {
						Transparency = NumberSequence.new({
							NumberSequenceKeypoint.new(0, 1 - LEFT_GLOW.Strength),
							NumberSequenceKeypoint.new(1, 1),
						}),
					}),
				})
			end

			local body = new("Frame", {
				Name = "Body",
				Position = UDim2.fromScale(0, BODY_Y),
				Size = UDim2.fromScale(1, 1 - BODY_Y),
				BackgroundTransparency = 1,
				ClipsDescendants = true,
				ZIndex = 701,
				Parent = win,
			})

			local bar = new("Frame", {
				Name = "TitleBar",
				Size = UDim2.fromScale(1, BAR_H),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Active = true,
				ZIndex = 702,
				Parent = win,
			})
			entry.floatLogo = new("ImageLabel", {
				Name = "Logo",
				Image = entry.icon,
				ScaleType = Enum.ScaleType.Fit,
				BackgroundTransparency = 1,
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.fromScale(0.028, 0.5),
				Size = UDim2.fromScale(0.06, 0.6),
				ZIndex = 703,
				Parent = bar,
			}, { ratio(1) })
			entry.floatTitle = label({
				Name = "Title",
				Text = entry.title,
				FontFace = FONT.Title,
				TextColor3 = Color3.fromRGB(205, 205, 210),
				TextXAlignment = Enum.TextXAlignment.Left,
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.fromScale(0.084, 0.5),
				Size = UDim2.fromScale(0.22, 0.38),
				ZIndex = 703,
				Parent = bar,
			})
			entry.subtitleLabel = label({
				Name = "Subtitle",
				Text = entry.subtitle or "",
				FontFace = FONT.Body,
				TextColor3 = Color3.fromRGB(170, 170, 176),
				TextXAlignment = Enum.TextXAlignment.Center,
				AnchorPoint = CENTER,
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(0.34, 0.34),
				ZIndex = 703,
				Parent = bar,
			})

			local function iconButton(name, x)
				local btn = new("TextButton", {
					Name = name,
					Text = "",
					AutoButtonColor = false,
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					AnchorPoint = CENTER,
					Position = UDim2.fromScale(x, 0.5),
					Size = UDim2.fromScale(0.06, 0.8),
					ZIndex = 703,
					Parent = bar,
				}, { ratio(1) })
				pressFx(btn)
				local glyph = new("Frame", {
					Name = "Glyph",
					AnchorPoint = CENTER,
					Position = UDim2.fromScale(0.5, 0.5),
					Size = UDim2.fromScale(0.5, 0.5),
					BackgroundTransparency = 1,
					ZIndex = 704,
					Parent = btn,
				}, { ratio(1) })
				return btn, glyph
			end
			local function bar_(parent, color, cx, cy, w, h, rot)
				return new("Frame", {
					AnchorPoint = CENTER,
					Position = UDim2.fromScale(cx, cy),
					Size = UDim2.fromScale(w, h),
					Rotation = rot or 0,
					BackgroundColor3 = color,
					BorderSizePixel = 0,
					ZIndex = 705,
					Parent = parent,
				}, { corner(1) })
			end

			local expandBtn, expandGlyph = iconButton("Expand", 0.899)
			local ARROW = Color3.fromRGB(215, 215, 220)
			bar_(expandGlyph, ARROW, 0.5, 0.5, 1.1, 0.11, -45)
			bar_(expandGlyph, ARROW, 0.72, 0.11, 0.34, 0.11)
			bar_(expandGlyph, ARROW, 0.89, 0.28, 0.11, 0.34)
			bar_(expandGlyph, ARROW, 0.28, 0.89, 0.34, 0.11)
			bar_(expandGlyph, ARROW, 0.11, 0.72, 0.11, 0.34)

			local closeBtn, closeGlyph = iconButton("Close", 0.959)
			bar_(closeGlyph, EXIT_RED, 0.5, 0.5, 1.2, 0.16, 45)
			bar_(closeGlyph, EXIT_RED, 0.5, 0.5, 1.2, 0.16, -45)

			local big = false
			expandBtn.Activated:Connect(function()
				big = not big
				tween(win, 0.38, { Size = big and BIG_SIZE or SMALL_SIZE }, Enum.EasingStyle.Quint)
			end)

			local closing = false
			closeBtn.Activated:Connect(function()
				if closing then
					return
				end
				closing = true
				tween(popScale, 0.2, { Scale = 0.88 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
				tween(win, 0.2, { BackgroundTransparency = 1 })
				tween(winArt, 0.2, { ImageTransparency = 1 })
				if winGlow then
					tween(winGlow, 0.2, { BackgroundTransparency = 1 })
				end
				task.delay(0.2, function()
					if entry.float == win then
						attachPlugin(entry)
					end
				end)
			end)

			bar.InputBegan:Connect(function(input)
				if not isTap(input) then
					return
				end
				local startMouse, startPos = input.Position, win.Position
				local moveConn, endConn
				moveConn = UserInputService.InputChanged:Connect(function(move)
					if move == input or move.UserInputType == Enum.UserInputType.MouseMovement then
						local d = move.Position - startMouse
						win.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
					end
				end)
				endConn = UserInputService.InputEnded:Connect(function(done)
					if done == input or done.UserInputType == Enum.UserInputType.MouseButton1 then
						moveConn:Disconnect()
						endConn:Disconnect()
					end
				end)
			end)

			entry.frame.Parent = body
			entry.frame.Visible = true
			entry.float = win

			tween(popScale, 0.34, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
			tween(win, 0.28, { BackgroundTransparency = BG_BASE_TRANSPARENCY })
			tween(winArt, 0.28, { ImageTransparency = BG_IMAGE_TRANSPARENCY })
			if winGlow then
				tween(winGlow, 0.28, { BackgroundTransparency = 0 })
			end
			playShown(entry)
		end

		attachPlugin = function(entry)
			if not entry.detached then
				return
			end
			entry.detached = false
			entry.frame.Parent = contentFrame
			entry.frame.Visible = false
			if entry.float then
				entry.float:Destroy()
				entry.float = nil
				entry.subtitleLabel = nil
			end
		end

		detachPlugin = function(entry)
			if entry.detached then
				return
			end
			entry.detached = true
			openFloat(entry)
			if current == entry then
				closePlugin()
			end
		end

		openPlugin = function(entry)
			if entry.detached then
				attachPlugin(entry)
			end
			current = entry
			for _, other in ipairs(plugins) do
				if not other.detached then
					other.frame.Visible = other == entry
				end
			end
			list.Visible = false
			contentFrame.Visible = true
			backBtn.Visible = true
			detachBtn.Visible = true
			startPlugin(entry)
			playShown(entry)
			callHook("OnExtension", "open", info(entry))
		end

		closePlugin = function()
			if current and not current.detached then
				current.frame.Visible = false
			end
			current = nil
			contentFrame.Visible = false
			backBtn.Visible = false
			detachBtn.Visible = false
			list.Visible = true
		end

		removePlugin = function(entry)
			if isProtected(entry) then
				return false
			end
			if current == entry then
				closePlugin()
			end
			if entry.float then
				entry.float:Destroy()
				entry.float = nil
				entry.subtitleLabel = nil
			end
			for i, p in ipairs(plugins) do
				if p == entry then
					table.remove(plugins, i)
					break
				end
			end
			if entry.tile then
				entry.tile:Destroy()
			end
			entry.frame:Destroy()
			if entry.url then
				for i = #savedUrls, 1, -1 do
					if savedUrls[i] == entry.url then
						table.remove(savedUrls, i)
					end
				end
				writeSaved()
			end
			if pluginMeta[entry.id] ~= nil then
				pluginMeta[entry.id] = nil
				saveMeta()
			end
			callHook("OnExtension", "uninstall", info(entry))
			return true
		end

		local function stylePic(entry)
			local pic = entry.pic
			if pic and pic.Parent then
				pic.Image = entry.icon
				if entry.customImage then
					pic.ScaleType = Enum.ScaleType.Crop
					pic.Size = UDim2.fromScale(1, 1)
				else
					pic.ScaleType = Enum.ScaleType.Fit
					pic.Size = UDim2.fromScale(0.84, 0.84)
				end
			end
			local logo = entry.floatLogo
			if logo and logo.Parent then
				logo.Image = entry.icon
			end
		end

		local function setIcon(entry, image, custom)
			entry.icon = image
			entry.customImage = custom == true
			stylePic(entry)
		end

		local function pulseTile(entry)
			local plate = entry.plate
			local press = plate and plate:FindFirstChild("PressScale")
			if press then
				press.Scale = 0.82
				tween(press, 0.4, { Scale = 1 }, Enum.EasingStyle.Back)
			end
		end

		local function applyStartImage(entry, jsonIcon, meta)
			entry.baseIcon = entry.icon
			entry.baseCustom = entry.customImage == true
			local function load(value, isMine)
				local function apply(image)
					if not alive or not (entry.tile and entry.tile.Parent) then
						return
					end
					if isMine then
						entry.picked = true
						setIcon(entry, image, true)
					else
						entry.baseIcon, entry.baseCustom = image, true
						if not entry.picked then
							setIcon(entry, image, true)
						end
					end
				end
				local image = resolveImage(value, false)
				if image then
					apply(image)
				else
					task.spawn(function()
						local got = resolveImage(value, true)
						if got then
							apply(got)
						end
					end)
				end
			end
			if isLink(jsonIcon) then
				load(jsonIcon, false)
			end
			if type(meta) == "table" and type(meta.image) == "string" and meta.image ~= "" then
				load(meta.image, true)
			end
		end

		local function renameEntry(entry, text)
			text = string.match(tostring(text or ""), "^%s*(.-)%s*$") or ""
			if text == "" then
				return
			end
			local okCut, cut = pcall(utf8.offset, text, 29)
			if okCut and cut then
				text = string.sub(text, 1, cut - 1)
			end
			entry.title = text
			if entry.nameLabel and entry.nameLabel.Parent then
				entry.nameLabel.Text = text
			end
			if entry.floatTitle and entry.floatTitle.Parent then
				entry.floatTitle.Text = text
			end
			metaOf(entry.id).title = text
			saveMeta()
			pulseTile(entry)
			callHook("OnExtension", "rename", info(entry))
		end

		local function changeImage(entry, text)
			text = string.match(tostring(text or ""), "^%s*(.-)%s*$") or ""
			if text == "" then
				local rec = metaOf(entry.id)
				rec.image = nil
				if next(rec) == nil then
					pluginMeta[entry.id] = nil
				end
				saveMeta()
				entry.picked = false
				setIcon(entry, entry.baseIcon or A.Logo, entry.baseCustom == true)
				pulseTile(entry)
				callHook("OnExtension", "image", info(entry))
				return
			end
			task.spawn(function()
				local image, reason = resolveImage(text, true)
				if not alive then
					return
				end
				if not image then
					showToast({
						style = "error",
						title = UiLang.tr("Change image"),
						text = "Could not use that picture: " .. string.sub(tostring(reason), 1, 120),
					})
					return
				end
				metaOf(entry.id).image = text
				saveMeta()
				entry.picked = true
				setIcon(entry, image, true)
				pulseTile(entry)
				callHook("OnExtension", "image", info(entry))
			end)
		end

		local function askRenameTile(entry)
			if not alive or not (entry.tile and entry.tile.Parent) or not openInstantCode then
				return
			end
			openInstantCode({
				title = UiLang.tr("Rename"),
				placeholder = UiLang.tr("New name"),
				text = entry.title,
				style = "info",
				hideGui = true,
				onSubmit = function(typed)
					renameEntry(entry, typed)
				end,
			})
		end

		local function askDeleteTile(entry)
			if not alive or not (entry.tile and entry.tile.Parent) then
				return
			end
			if isProtected(entry) then
				showToast({
					style = "error",
					title = UiLang.tr("Delete"),
					text = entry.title .. " can't be deleted",
				})
				return
			end
			showToast({
				style = "confirm",
				title = UiLang.tr("Delete"),
				text = UiLang.fmt("Delete {1}?", entry.title),
				onConfirm = function()
					local pop = entry.tile and entry.tile:FindFirstChildOfClass("UIScale")
					if pop then
						tween(pop, 0.22, { Scale = 0.01 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
					end
					task.delay(pop and 0.24 or 0, function()
						if alive then
							removePlugin(entry)
						end
					end)
				end,
			})
		end

		local function makeTile(entry)
			local cell = new("Frame", { Name = "Ext_" .. entry.id, BackgroundTransparency = 1, LayoutOrder = entry.order, Parent = grid })
			local press = new("UIScale", { Name = "PressScale" })
			local plate = new("ImageButton", {
				Name = "Icon",
				Image = "",
				AutoButtonColor = false,
				BackgroundColor3 = Color3.fromRGB(163, 162, 165),
				BorderSizePixel = 0,
				Size = UDim2.fromScale(1, 1 / CELL_RATIO),
				Parent = cell,
			}, {
				corner(0.2),
				new("UIGradient", {
					Rotation = -45,
					Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromHex("#404040")),
				}),
				press,
			})
			entry.plate = plate
			entry.pic = new("ImageLabel", {
				Name = "Picture",
				AnchorPoint = CENTER,
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(0.84, 0.84),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Image = entry.icon,
				ScaleType = Enum.ScaleType.Fit,
				ZIndex = 2,
				Parent = plate,
			}, { corner(0.2) })
			stylePic(entry)
			entry.nameLabel = label({
				Name = "Name",
				Text = entry.title,
				FontFace = FONT.Body,
				AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.fromScale(0.5, 1 / CELL_RATIO + 0.04),
				Size = UDim2.fromScale(1.1, 0.17),
				Parent = cell,
			})

			local swipe = attachSwipe(plate, {
				cornerScale = 0.2,
				move = { plate, entry.nameLabel },
				leftText = "Delete",
				upText = "Rename",
				onLeft = function()
					askDeleteTile(entry)
				end,
				onUp = function()
					askRenameTile(entry)
				end,
			})
			plate.Activated:Connect(function()
				if swipe.moved then
					return
				end
				openPlugin(entry)
			end)
			plate.InputBegan:Connect(function(input)
				if isTap(input) then
					tween(press, 0.35, { Scale = 0.9 })
				end
			end)
			plate.InputEnded:Connect(function(input)
				if isTap(input) then
					tween(press, 0.12, { Scale = 1 })
				end
			end)

			local scale = new("UIScale", { Scale = 0.6, Parent = cell })
			tween(scale, 0.45, { Scale = 1 }, Enum.EasingStyle.Back)
			entry.tile = cell
		end
		local function addPlugin(data)
			if type(data) ~= "table" then
				return nil
			end
			local title = tostring(data.title or "Extension")
			local id = tostring(data.id or ("Plugin_" .. (data.url and shortHash(tostring(data.url)) or tostring(ordinal + 1))))
			for _, p in ipairs(plugins) do
				if p.id == id then
					return nil
				end
			end
			local meta = pluginMeta[id]
			if type(meta) == "table" and type(meta.title) == "string" and meta.title ~= "" then
				title = meta.title
			end
			ordinal = ordinal + 1
			local entry = {
				id = id,
				title = title,
				icon = iconOf(not isLink(data.icon) and data.icon or nil),
				customImage = data.url ~= nil and data.icon ~= nil and not isLink(data.icon),
				url = data.url,
				source = type(data.source) == "string" and data.source or nil,
				builder = type(data.builder) == "function" and data.builder or nil,
				order = ordinal,
				loaded = false,
				detached = false,
				protected = data.protected == true or PROTECTED_IDS[id] == true,
			}
			entry.frame = new("Frame", {
				Name = "Plugin_" .. id,
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Visible = false,
				Parent = contentFrame,
			})
			plugins[#plugins + 1] = entry
			makeTile(entry)
			applyStartImage(entry, data.icon, meta)
			return entry
		end
		ext.remove = function(id)
			for _, p in ipairs(plugins) do
				if p.id == tostring(id) then
					return removePlugin(p)
				end
			end
			return false
		end
		ext.add = addPlugin

		backBtn.Activated:Connect(function()
			closePlugin()
		end)
		detachBtn.Activated:Connect(function()
			if current then
				detachPlugin(current)
			end
		end)
		page:GetPropertyChangedSignal("Visible"):Connect(function()
			local show = page.Visible and current ~= nil
			backBtn.Visible = show
			detachBtn.Visible = show
		end)

		local installing = false
		local function installFromUrl(text)
			if installing or not string.find(tostring(text or ""), "%S") then
				return
			end
			local url = cleanUrl(text)
			if not url then
				showToast({ style = "error", title = "Install", text = "Paste the extension link (it starts with https://)" })
				return
			end
			for _, p in ipairs(plugins) do
				if p.url == url then
					showToast({ style = "info", title = "Install", text = "That extension is already installed." })
					return
				end
			end
			installing = true
			installLabel.Text = "..."
			task.spawn(function()
				local okFetch, data, reason = pcall(fetchExtension, url)
				if not okFetch then
					data, reason = nil, data
				end
				installing = false
				if not alive then
					return
				end
				installLabel.Text = "Install"
				if not data then
					logWarn(
						"Extension install failed: " .. tostring(reason),
						"wrong url, no internet, or the link is not a JSON extension file",
						"the link has to open a JSON { \"title\": ..., \"source\": ... } file in a browser (use the Raw link of GitHub / Pastebin files); plain Luau files are not accepted"
					)
					showToast({ style = "error", title = "Install", text = "Could not install: " .. string.sub(tostring(reason), 1, 120) })
					return
				end
				local entry = addPlugin(data)
				if not entry then
					showToast({ style = "info", title = "Install", text = "An extension with that id is already installed." })
					return
				end
				addSaved(url)
				local wrote = writeSaved()
				local note = Sys.getLoadstring() and " installed - tap it to open." or " installed, but it needs loadstring to run."
				if not wrote then
					note = note .. " (not saved: no file access here)"
				end
				showToast({ style = "success", title = "Install", text = entry.title .. note })
				callHook("OnExtension", "install", info(entry))
			end)
		end

		installBtn.Activated:Connect(function()
			if not openInstantCode then
				return
			end
			openInstantCode({
				title = "Install extension",
				placeholder = "Extension url",
				style = "info",
				hideGui = true,
				onSubmit = installFromUrl,
			})
		end)

		local function buildHub(api)
			api.SetLeftGlow(true)
			local HUB_AIM_ICON = "rbxassetid://72933494617424"
			local HUB_FLY_ICON = "rbxassetid://113543073087465"
			local RED = Theme.sh.bright
			local TILE_RED = Theme.sh.tile
			local LINE_RED = Theme.sh.line
			local OFF_GREY = Color3.fromRGB(85, 85, 85)
			local EDGE = Color3.fromRGB(42, 42, 42)
			local PLATE = Color3.fromRGB(12, 12, 12)
			local SWITCH_OFF = Color3.fromRGB(14, 14, 14)
			local RIM_OFF = Color3.fromRGB(40, 40, 40)
			local RIM_ON = Theme.sh.rim
			local BTN = {
				H = 0.485,
				BOXH = 0.64,
				SQ = 0.45,
				CORNER = 0.22,
				PAD = 0.27,
				RIGHT = 0.9716,
				PRESS = Theme.sh.press,
				RIM = RIM_OFF,
				RIMW = 0.05,
				SWRIM = Color3.fromRGB(58, 56, 56),
				SWRIMW = 0.055,
				DDRIMW = 0.05,
				RIM_MIN = 1,
				RIM_MAX = 2,
			}
			local KNOB_SIZE, KNOB_PRESS = 0.78, 0.66
			local KNOB_OFF_X, KNOB_ON_X = 0.265, 0.735
			local function rim(color, fraction, minPx, maxPx)
				local stroke = new("UIStroke", { Color = color, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
				local conn
				local function refit()
					local owner = stroke.Parent
					if owner and owner:IsA("GuiObject") and owner.AbsoluteSize.Y > 0 then
						stroke.Thickness = math.clamp(owner.AbsoluteSize.Y * fraction, minPx or BTN.RIM_MIN, maxPx or BTN.RIM_MAX)
					end
				end
				stroke:GetPropertyChangedSignal("Parent"):Connect(function()
					if conn then
						conn:Disconnect()
						conn = nil
					end
					local owner = stroke.Parent
					if owner and owner:IsA("GuiObject") then
						conn = owner:GetPropertyChangedSignal("AbsoluteSize"):Connect(refit)
						refit()
					end
				end)
				return stroke
			end
			Theme.onChange(function(theme)
				local sh = theme.sh
				RED, TILE_RED, LINE_RED, RIM_ON, BTN.PRESS = sh.bright, sh.tile, sh.line, sh.rim, sh.press
			end)
			local function switchLook(track, on, animate)
				local stroke = track:FindFirstChildOfClass("UIStroke")
				local fill = on and RED or SWITCH_OFF
				local rim = on and RIM_ON or BTN.SWRIM
				local shade = on and 0 or 0.1
				if animate then
					tween(track, 0.15, { BackgroundColor3 = fill, BackgroundTransparency = shade })
					if stroke then
						tween(stroke, 0.15, { Color = rim })
					end
				else
					track.BackgroundColor3 = fill
					track.BackgroundTransparency = shade
					if stroke then
						stroke.Color = rim
					end
				end
			end

			local HUB_RATIO = (0.925 * 16) / ((0.975 - PLUGIN_Y) * 9)
			local ROW_X, ROW_W = 0.0859, 0.893
			local ROW_Y, ROW_STEP, ROW_H = 0.165, 0.2372, 0.2144
			local TAB_X, TAB_SIZE = 0.0378, 0.0594
			local TITLE_X, TITLE_Y, LINE_Y = 0.1071, 0.0625, 0.1407

			local state = {
				Fly = false, FlyUp = false, FlyDown = false, Speed = 5, FlyMode = "CFrame",
				Aimbot = false, WallCheck = false, TeamCheck = false, ShowTarget = false, Fov = 120,
			}
			homeRefs.hub = state
			local features = (function()
				local Players = game:GetService("Players")
				local RunService = game:GetService("RunService")
				local UserInputService = game:GetService("UserInputService")
				local Workspace = game:GetService("Workspace")

				local FLY_SPEED_UNIT = 10
				local AIM_SMOOTH = 0.6
				local AIM_PART = "Head"
				local AIM_BIND = "ArcyHubAimbot"

				local S = {
					Fly = false, FlyUp = false, FlyDown = false, Speed = 5, FlyMode = "CFrame",
					Aimbot = false, WallCheck = false, TeamCheck = false, ShowTarget = false, Fov = 120,
				}
				local fly = { conn = nil, mover = nil, gyro = nil }
				local aim = { bound = false, ringGui = nil, ring = nil, mark = nil, markChar = nil }

				local controls
				local function getControls()
					if controls == nil then
						local ok, result = pcall(function()
							local scripts = player:FindFirstChild("PlayerScripts")
							local module = scripts and scripts:FindFirstChild("PlayerModule")
							return module and require(module):GetControls()
						end)
						controls = (ok and result) or false
					end
					return controls
				end

				local function flatLook(cam, root)
					local look = cam.CFrame.LookVector
					local flat = Vector3.new(look.X, 0, look.Z)
					if flat.Magnitude < 0.01 then
						look = root.CFrame.LookVector
						flat = Vector3.new(look.X, 0, look.Z)
						if flat.Magnitude < 0.01 then
							flat = Vector3.new(0, 0, -1)
						end
					end
					return flat.Unit
				end

				local function flyDirection(hum, cam)
					local dir = Vector3.zero
					local c = getControls()
					if c then
						local ok, mv = pcall(function()
							return c:GetMoveVector()
						end)
						if ok and typeof(mv) == "Vector3" then
							dir = cam.CFrame:VectorToWorldSpace(mv)
						end
					else
						dir = hum.MoveDirection
					end
					local typing = UserInputService:GetFocusedTextBox() ~= nil
					local up = S.FlyUp or (not typing and (UserInputService:IsKeyDown(Enum.KeyCode.Space) or UserInputService:IsKeyDown(Enum.KeyCode.E)))
					local down = S.FlyDown or (not typing and (UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.Q)))
					if up then
						dir += Vector3.yAxis
					end
					if down then
						dir -= Vector3.yAxis
					end
					if dir.Magnitude > 1 then
						dir = dir.Unit
					end
					return dir
				end

				local function releaseMovers()
					if fly.mover then
						fly.mover:Destroy()
						fly.mover = nil
					end
					if fly.gyro then
						fly.gyro:Destroy()
						fly.gyro = nil
					end
				end

				local function flyStep(dt)
					local char = player.Character
					local hum = char and char:FindFirstChildOfClass("Humanoid")
					local root = char and ((hum and hum.RootPart) or char:FindFirstChild("HumanoidRootPart"))
					local cam = Workspace.CurrentCamera
					if not (hum and root and cam) or hum.Health <= 0 then
						return
					end
					hum.PlatformStand = true
					local velocity = flyDirection(hum, cam) * (S.Speed * FLY_SPEED_UNIT)
					local flat = flatLook(cam, root)
					local mode = S.FlyMode
					if mode == "CFrame" then
						releaseMovers()
						root.AssemblyLinearVelocity = Vector3.zero
						root.AssemblyAngularVelocity = Vector3.zero
						local pos = root.Position + velocity * dt
						root.CFrame = CFrame.lookAt(pos, pos + flat)
					elseif mode == "Velocity" then
						releaseMovers()
						root.AssemblyLinearVelocity = velocity + Vector3.new(0, Workspace.Gravity * dt, 0)
						root.AssemblyAngularVelocity = Vector3.zero
						root.CFrame = CFrame.lookAt(root.Position, root.Position + flat)
					else
						if not (fly.mover and fly.mover.Parent == root and fly.gyro and fly.gyro.Parent == root) then
							releaseMovers()
							fly.mover = new("BodyVelocity", {
								Name = "ArcyFlyVelocity",
								MaxForce = Vector3.new(1e9, 1e9, 1e9),
								Velocity = Vector3.zero,
								Parent = root,
							})
							fly.gyro = new("BodyGyro", {
								Name = "ArcyFlyGyro",
								MaxTorque = Vector3.new(1e9, 1e9, 1e9),
								P = 9e4,
								D = 1e3,
								CFrame = root.CFrame,
								Parent = root,
							})
						end
						fly.mover.Velocity = velocity
						fly.gyro.CFrame = CFrame.lookAt(root.Position, root.Position + flat)
					end
				end

				local function setFly(on)
					if on then
						if not fly.conn then
							fly.conn = RunService.Heartbeat:Connect(flyStep)
						end
					else
						if fly.conn then
							fly.conn:Disconnect()
							fly.conn = nil
						end
						releaseMovers()
						local char = player.Character
						local hum = char and char:FindFirstChildOfClass("Humanoid")
						local root = char and char:FindFirstChild("HumanoidRootPart")
						if hum then
							hum.PlatformStand = false
						end
						if root then
							root.AssemblyLinearVelocity = Vector3.zero
						end
					end
				end

				local wallParams = RaycastParams.new()
				wallParams.FilterType = Enum.RaycastFilterType.Exclude
				wallParams.RespectCanCollide = true
				local function canSee(cam, part, char)
					local ignore = { char }
					if player.Character then
						ignore[2] = player.Character
					end
					wallParams.FilterDescendantsInstances = ignore
					local origin = cam.CFrame.Position
					return Workspace:Raycast(origin, part.Position - origin, wallParams) == nil
				end

				local function pickTarget(cam)
					local center = cam.ViewportSize / 2
					local best, bestDist
					for _, plr in ipairs(Players:GetPlayers()) do
						if plr ~= player and not (S.TeamCheck and plr.Team ~= nil and plr.Team == player.Team) then
							local char = plr.Character
							local hum = char and char:FindFirstChildOfClass("Humanoid")
							local part = char and (char:FindFirstChild(AIM_PART) or char:FindFirstChild("HumanoidRootPart"))
							if hum and part and hum.Health > 0 then
								local pos, onScreen = cam:WorldToViewportPoint(part.Position)
								if onScreen then
									local d = (Vector2.new(pos.X, pos.Y) - center).Magnitude
									if d <= S.Fov and (bestDist == nil or d < bestDist) and (not S.WallCheck or canSee(cam, part, char)) then
										best, bestDist = part, d
									end
								end
							end
						end
					end
					return best
				end

				local function updateMark(part)
					local char = S.ShowTarget and part and part.Parent or nil
					if aim.markChar == char and (char == nil or aim.mark) then
						return
					end
					aim.markChar = char
					if aim.mark then
						aim.mark:Destroy()
						aim.mark = nil
					end
					if char then
						aim.mark = new("Highlight", {
							Name = "ArcyAimTarget",
							FillColor = Theme.sh.bright,
							FillTransparency = 0.6,
							OutlineColor = WHITE,
							OutlineTransparency = 0,
							Adornee = char,
							Parent = char,
						})
					end
				end

				local function aimStep(dt)
					local cam = Workspace.CurrentCamera
					if not cam then
						return
					end
					local part = pickTarget(cam)
					updateMark(part)
					if part then
						local cf = cam.CFrame
						local alpha = 1 - (1 - AIM_SMOOTH) ^ (math.max(dt, 1 / 240) * 60)
						cam.CFrame = cf:Lerp(CFrame.lookAt(cf.Position, part.Position), alpha)
					end
				end

				local function setAim(on)
					if on then
						if not aim.ringGui then
							aim.ringGui = new("ScreenGui", {
								Name = "ArcyAimFov",
								ResetOnSpawn = false,
								IgnoreGuiInset = true,
								ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
								DisplayOrder = math.min(gui.DisplayOrder + 10, 2147483647),
								Parent = gui.Parent,
							})
							aim.ring = new("Frame", {
								Name = "Ring",
								AnchorPoint = Vector2.new(0.5, 0.5),
								Position = UDim2.fromScale(0.5, 0.5),
								Size = UDim2.fromOffset(S.Fov * 2, S.Fov * 2),
								BackgroundTransparency = 1,
								BorderSizePixel = 0,
								Parent = aim.ringGui,
							}, {
								corner(0.5),
								new("UIStroke", { Thickness = 2, Transparency = 0.35, Color = Theme.sh.bright }),
							})
						end
						if not aim.bound then
							aim.bound = true
							RunService:BindToRenderStep(AIM_BIND, Enum.RenderPriority.Camera.Value + 1, aimStep)
						end
					else
						if aim.bound then
							aim.bound = false
							pcall(function()
								RunService:UnbindFromRenderStep(AIM_BIND)
							end)
						end
						if aim.ringGui then
							aim.ringGui:Destroy()
							aim.ringGui, aim.ring = nil, nil
						end
						updateMark(nil)
					end
				end

				local api = {}
				function api.apply(name, value)
					S[name] = value
					if name == "Fly" then
						setFly(value == true)
					elseif name == "Aimbot" then
						setAim(value == true)
					elseif name == "Fov" and aim.ring then
						aim.ring.Size = UDim2.fromOffset(S.Fov * 2, S.Fov * 2)
					elseif name == "ShowTarget" and not value then
						updateMark(nil)
					end
				end
				function api.stop()
					setFly(false)
					setAim(false)
				end
				return api
			end)()
			gui.Destroying:Once(features.stop)

			local function changed(name, value)
				state[name] = value
				features.apply(name, value)
				callHook("OnHub", name, value)
			end

			local stage = new("Frame", {
				Name = "HubStage",
				AnchorPoint = CENTER,
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Parent = api.Frame,
			}, { new("UIAspectRatioConstraint", { AspectRatio = HUB_RATIO }) })

			local LIST_TOP = LINE_Y + 0.012
			local restPos, pageRows, pageCanvas = {}, {}, {}
			local function layoutRows()
				local listH = 1 - LIST_TOP
				for pg, rows in pairs(pageRows) do
					local top = ROW_Y - LIST_TOP
					local canvas = math.max(top + #rows * ROW_STEP + 0.04, listH)
					pageCanvas[pg] = canvas
					for i, r in ipairs(rows) do
						local rest = UDim2.new(ROW_X, 0, (top + (i - 1) * ROW_STEP) / canvas, 0)
						restPos[r] = rest
						r.Position = rest
						r.Size = UDim2.new(ROW_W, 0, ROW_H / canvas, 0)
					end
					local list = pg:FindFirstChild("List")
					if list then
						list.CanvasSize = UDim2.new(0, 0, canvas / listH, 0)
					end
				end
			end

			local function newPage(name, title)
				local pg = new("Frame", { Name = name, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, Parent = stage })
				label({
					Name = "PageTitle",
					Text = title,
					FontFace = FONT.Title,
					TextXAlignment = Enum.TextXAlignment.Left,
					Position = UDim2.fromScale(TITLE_X, TITLE_Y),
					Size = UDim2.fromScale(0.5, 0.052),
					Parent = pg,
				})
				new("Frame", {
					Name = "TitleLine",
					AnchorPoint = Vector2.new(0, 0.5),
					Position = UDim2.fromScale(ROW_X, LINE_Y),
					Size = UDim2.new(ROW_W, 0, 0, 2),
					BackgroundColor3 = LINE_RED,
					BorderSizePixel = 0,
					Parent = pg,
				})
				new("ScrollingFrame", {
					Name = "List",
					Position = UDim2.fromScale(0, LIST_TOP),
					Size = UDim2.fromScale(1, 1 - LIST_TOP),
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					ClipsDescendants = true,
					CanvasSize = UDim2.new(),
					ScrollBarThickness = 0,
					ScrollingDirection = Enum.ScrollingDirection.Y,
					Parent = pg,
				})
				pageRows[pg] = {}
				return pg
			end

			local function newRow(pg, index, title, desc)
				local r = new("Frame", {
					Name = "Row_" .. index,
					Position = UDim2.new(ROW_X, 0, 0, 0),
					Size = UDim2.new(ROW_W, 0, 0, 40),
					BackgroundColor3 = Color3.new(0, 0, 0),
					BackgroundTransparency = 0.7,
					BorderSizePixel = 0,
					Parent = pg:FindFirstChild("List"),
				}, { corner(0.22) })
				table.insert(pageRows[pg], r)
				task.defer(layoutRows)
				label({
					Name = "Title",
					Text = title,
					FontFace = FONT.Body,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextYAlignment = Enum.TextYAlignment.Bottom,
					Position = UDim2.fromScale(0.024, 0.16),
					Size = UDim2.fromScale(0.6, 0.36),
					Parent = r,
				})
				label({
					Name = "Description",
					Text = desc,
					FontFace = FONT.Description,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextYAlignment = Enum.TextYAlignment.Top,
					TextTransparency = 0.5,
					AnchorPoint = Vector2.new(0, 1),
					Position = UDim2.fromScale(0.024, 0.85),
					Size = UDim2.fromScale(0.7, 0.25),
					Parent = r,
				})
				return r
			end

			local function addToggle(r, initial, onChange)
				local on = initial
				local track = new("TextButton", {
					Name = "Toggle",
					Text = "",
					AutoButtonColor = false,
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.fromScale(0.979, 0.5),
					Size = UDim2.fromScale(0.15, 0.606),
					BackgroundColor3 = on and RED or SWITCH_OFF,
					BackgroundTransparency = on and 0 or 0.1,
					BorderSizePixel = 0,
					Parent = r,
				}, { corner(0.5), rim(on and RIM_ON or BTN.SWRIM, BTN.SWRIMW), ratio(1.95) })
				local knob = new("Frame", {
					Name = "Knob",
					AnchorPoint = CENTER,
					Position = UDim2.fromScale(on and KNOB_ON_X or KNOB_OFF_X, 0.5),
					Size = UDim2.fromScale(KNOB_SIZE, KNOB_SIZE),
					BackgroundColor3 = WHITE,
					BorderSizePixel = 0,
					Parent = track,
				}, { corner(0.5), ratio(1) })
				pressFx(track)
				track.InputBegan:Connect(function(input)
					if isTap(input) then
						tween(knob, 0.1, { Size = UDim2.fromScale(KNOB_PRESS, KNOB_PRESS) })
					end
				end)
				track.InputEnded:Connect(function(input)
					if isTap(input) then
						tween(knob, 0.25, { Size = UDim2.fromScale(KNOB_SIZE, KNOB_SIZE) }, Enum.EasingStyle.Back)
					end
				end)
				track.Activated:Connect(function()
					on = not on
					tween(knob, 0.18, { Position = UDim2.fromScale(on and KNOB_ON_X or KNOB_OFF_X, 0.5) }, Enum.EasingStyle.Back)
					switchLook(track, on, true)
					onChange(on)
				end)
			end

			local function addHold(r, text, onHold)
				local held = false
				local b = new("TextButton", {
					Name = text,
					Text = text,
					FontFace = FONT.Title,
					TextColor3 = WHITE,
					TextScaled = true,
					AutoButtonColor = false,
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.fromScale(BTN.RIGHT, 0.5),
					Size = UDim2.fromScale(0.127, BTN.H),
					BackgroundColor3 = RED,
					BorderSizePixel = 0,
					Parent = r,
				}, { corner(BTN.CORNER), new("UIPadding", { PaddingTop = UDim.new(BTN.PAD, 0), PaddingBottom = UDim.new(BTN.PAD, 0) }) })
				pressFx(b)
				local function release()
					if held then
						held = false
						tween(b, 0.1, { BackgroundColor3 = RED })
						onHold(false)
					end
				end
				b.InputBegan:Connect(function(input)
					if isTap(input) and not held then
						held = true
						tween(b, 0.08, { BackgroundColor3 = BTN.PRESS })
						onHold(true)
						local conn
						conn = input:GetPropertyChangedSignal("UserInputState"):Connect(function()
							if input.UserInputState == Enum.UserInputState.End or input.UserInputState == Enum.UserInputState.Cancel then
								conn:Disconnect()
								release()
							end
						end)
					end
				end)
			end

			local function addStepper(r, initial, min, max, step, onChange)
				local value = initial
				local box = new("TextBox", {
					Name = "Value",
					Text = tostring(value),
					FontFace = FONT.Body,
					TextColor3 = WHITE,
					TextScaled = true,
					ClearTextOnFocus = false,
					AnchorPoint = CENTER,
					Position = UDim2.fromScale(0.7769, 0.5),
					Size = UDim2.fromScale(0.247, BTN.BOXH),
					BackgroundColor3 = Color3.fromRGB(15, 15, 15),
					BorderSizePixel = 0,
					Parent = r,
				}, {
					corner(0.33),
					rim(BTN.RIM, BTN.RIMW),
					new("UIPadding", { PaddingTop = UDim.new(0.3, 0), PaddingBottom = UDim.new(0.3, 0) }),
				})
				local function set(v)
					v = math.clamp(math.floor(v + 0.5), min, max)
					box.Text = tostring(v)
					if v ~= value then
						value = v
						onChange(v)
					end
				end
				box.FocusLost:Connect(function()
					local typed = tonumber(string.match(box.Text, "%d+%.?%d*"))
					set(typed or value)
				end)
				local function square(text, x, delta)
					local b = new("TextButton", {
						Name = text == "+" and "Plus" or "Minus",
						Text = text,
						FontFace = FONT.Title,
						TextColor3 = WHITE,
						TextScaled = true,
						AutoButtonColor = false,
						AnchorPoint = Vector2.new(1, 0.5),
						Position = UDim2.fromScale(x, 0.5),
						Size = UDim2.fromScale(0.5, BTN.SQ),
						BackgroundColor3 = RED,
						BorderSizePixel = 0,
						Parent = r,
					}, { corner(BTN.CORNER), ratio(1), new("UIPadding", { PaddingTop = UDim.new(BTN.PAD, 0), PaddingBottom = UDim.new(BTN.PAD, 0), PaddingLeft = UDim.new(BTN.PAD, 0), PaddingRight = UDim.new(BTN.PAD, 0) }) })
					pressFx(b)
					b.Activated:Connect(function()
						set(value + delta)
					end)
				end
				square("-", 0.6384, -step)
				square("+", BTN.RIGHT, step)
			end

			local function addDropdown(r, options, initial, onChange)
				local btn = new("TextButton", {
					Name = "Dropdown",
					Text = "",
					AutoButtonColor = false,
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.fromScale(0.979, 0.5),
					Size = UDim2.fromScale(0.158, 0.64),
					BackgroundColor3 = PLATE,
					BackgroundTransparency = 0.2,
					BorderSizePixel = 0,
					Parent = r,
				}, { corner(0.35), rim(RIM_OFF, BTN.DDRIMW) })
				local shown = label({
					Name = "Selected",
					Text = initial,
					FontFace = FONT.Title,
					TextXAlignment = Enum.TextXAlignment.Left,
					Position = UDim2.fromScale(0.11, 0.29),
					Size = UDim2.fromScale(0.6, 0.42),
					Parent = btn,
				})
				local arrow = label({
					Name = "Arrow",
					Text = "v",
					FontFace = FONT.Black,
					TextColor3 = RED,
					AnchorPoint = CENTER,
					Position = UDim2.fromScale(0.84, 0.5),
					Size = UDim2.fromScale(0.2, 0.3),
					Parent = btn,
				})
				local list = new("Frame", {
					Name = "List",
					Visible = false,
					AnchorPoint = Vector2.new(1, 1),
					Position = UDim2.fromScale(1, -0.12),
					Size = UDim2.fromScale(1.1, #options * 0.9),
					BackgroundColor3 = PLATE,
					BackgroundTransparency = 0.05,
					BorderSizePixel = 0,
					ZIndex = 20,
					Parent = btn,
				}, { corner(0.2), rim(EDGE, 0.012, 1, 1.5), new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }) })
				pressFx(btn)
				local items = {}
				local listScale = new("UIScale", { Scale = 1, Parent = list })
				local listStroke = list:FindFirstChildOfClass("UIStroke")
				local isOpen = false
				local function setOpen(open)
					isOpen = open
					tween(arrow, 0.25, { Rotation = open and 180 or 0 }, Enum.EasingStyle.Back)
					if open then
						list.Visible = true
						listScale.Scale = 0.8
						list.BackgroundTransparency = 1
						if listStroke then
							listStroke.Transparency = 1
							tween(listStroke, 0.2, { Transparency = 0 })
						end
						for _, item in pairs(items) do
							item.TextTransparency = 1
							tween(item, 0.22, { TextTransparency = 0 })
						end
						tween(listScale, 0.26, { Scale = 1 }, Enum.EasingStyle.Back)
						tween(list, 0.2, { BackgroundTransparency = 0.05 })
					else
						tween(listScale, 0.15, { Scale = 0.85 })
						tween(list, 0.15, { BackgroundTransparency = 1 })
						if listStroke then
							tween(listStroke, 0.15, { Transparency = 1 })
						end
						for _, item in pairs(items) do
							tween(item, 0.12, { TextTransparency = 1 })
						end
						task.delay(0.16, function()
							if not isOpen then
								list.Visible = false
							end
						end)
					end
				end
				local function mark(choice)
					for name, item in pairs(items) do
						item.TextColor3 = name == choice and RED or WHITE
					end
				end
				for i, option in ipairs(options) do
					local item = new("TextButton", {
						Name = option,
						Text = option,
						FontFace = FONT.Body,
						TextColor3 = WHITE,
						TextScaled = true,
						AutoButtonColor = false,
						BackgroundTransparency = 1,
						BorderSizePixel = 0,
						LayoutOrder = i,
						Size = UDim2.new(1, 0, 1 / #options, 0),
						ZIndex = 21,
						Parent = list,
					}, { new("UIPadding", { PaddingTop = UDim.new(0.27, 0), PaddingBottom = UDim.new(0.27, 0) }) })
					items[option] = item
					pressFx(item)
					item.Activated:Connect(function()
						shown.Text = option
						mark(option)
						setOpen(false)
						onChange(option)
					end)
				end
				mark(initial)
				btn.Activated:Connect(function()
					setOpen(not isOpen)
				end)
			end

			local function drawAim(tile)
				if HUB_AIM_ICON then
					new("ImageLabel", { Name = "AimIcon", Image = HUB_AIM_ICON, ScaleType = Enum.ScaleType.Fit, AnchorPoint = CENTER, Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.8, 0.8), BackgroundTransparency = 1, Parent = tile })
					return
				end
				local box = new("Frame", { Name = "Crosshair", AnchorPoint = CENTER, Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.78, 0.78), BackgroundTransparency = 1, Parent = tile }, { ratio(1) })
				new("Frame", { Name = "Ring", AnchorPoint = CENTER, Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.64, 0.64), BackgroundTransparency = 1, Parent = box }, { corner(1), new("UIStroke", { Color = WHITE, Thickness = 2 }) })
				for _, t in ipairs({ { 0.5, 0.12, 0.08, 0.26 }, { 0.5, 0.88, 0.08, 0.26 }, { 0.12, 0.5, 0.26, 0.08 }, { 0.88, 0.5, 0.26, 0.08 } }) do
					new("Frame", { AnchorPoint = CENTER, Position = UDim2.fromScale(t[1], t[2]), Size = UDim2.fromScale(t[3], t[4]), BackgroundColor3 = WHITE, BorderSizePixel = 0, Parent = box }, { corner(1) })
				end
				new("Frame", { Name = "Dot", AnchorPoint = CENTER, Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.2, 0.2), BackgroundColor3 = WHITE, BorderSizePixel = 0, Parent = box }, { corner(1), ratio(1) })
			end

			local function drawFeather(tile)
				if HUB_FLY_ICON then
					new("ImageLabel", { Name = "FlyIcon", Image = HUB_FLY_ICON, ScaleType = Enum.ScaleType.Fit, AnchorPoint = CENTER, Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.8, 0.8), BackgroundTransparency = 1, Parent = tile })
					return
				end
				local box = new("Frame", { Name = "Feather", AnchorPoint = CENTER, Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.74, 0.74), BackgroundTransparency = 1, Parent = tile }, { ratio(1) })
				local function feather(w, h, rotation, x, y)
					local f = new("Frame", { AnchorPoint = CENTER, Position = UDim2.fromScale(x, y), Size = UDim2.fromScale(w, h), Rotation = rotation, BackgroundColor3 = WHITE, BorderSizePixel = 0, Parent = box }, { corner(1) })
					new("Frame", { Name = "Vein", AnchorPoint = CENTER, Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(0.86, 0, 0, 1), BackgroundColor3 = TILE_RED, BorderSizePixel = 0, Parent = f })
				end
				feather(0.8, 0.4, -30, 0.58, 0.47)
				feather(0.62, 0.28, -12, 0.45, 0.7)
				new("Frame", { Name = "Quill", AnchorPoint = CENTER, Position = UDim2.fromScale(0.2, 0.37), Size = UDim2.new(0.34, 0, 0, 2), Rotation = 38, BackgroundColor3 = WHITE, BorderSizePixel = 0, Parent = box }, { corner(1) })
			end

			local pages = {}
			local activeTab = nil

			local function playPage(pageInfo)
				local title = pageInfo.page:FindFirstChild("PageTitle")
				if title then
					title.TextTransparency = 1
					tween(title, 0.4, { TextTransparency = 0 })
				end
				local line = pageInfo.page:FindFirstChild("TitleLine")
				if line then
					line.Size = UDim2.new(0, 0, 0, 2)
					tween(line, 0.6, { Size = UDim2.new(ROW_W, 0, 0, 2) }, Enum.EasingStyle.Quint)
				end
				local list = pageInfo.page:FindFirstChild("List")
				if list then
					list.CanvasPosition = Vector2.new(0, 0)
				end
				layoutRows()
				for i, r in ipairs(pageInfo.rows) do
					local rest = restPos[r] or r.Position
					r.Position = rest + UDim2.fromScale(0, 0.07 / (pageCanvas[pageInfo.page] or 1))
					task.delay((i - 1) * 0.06, function()
						if r.Parent then
							tween(r, 0.5, { Position = restPos[r] or rest }, Enum.EasingStyle.Quint)
						end
					end)
				end
			end

			local function popIcon(tile)
				for _, child in ipairs(tile:GetChildren()) do
					if child:IsA("GuiObject") then
						local sc = child:FindFirstChild("PopScale") or new("UIScale", { Name = "PopScale", Parent = child })
						sc.Scale = 0.75
						tween(sc, 0.4, { Scale = 1 }, Enum.EasingStyle.Back)
						break
					end
				end
			end

			local function showTab(name, animate)
				if activeTab == name then
					return
				end
				activeTab = name
				for key, info in pairs(pages) do
					local on = key == name
					info.page.Visible = on
					tween(info.tile, 0.25, { BackgroundTransparency = on and 0 or 1 })
					if on and api.SetSubtitle then
						api.SetSubtitle(info.header)
					end
					if on and animate then
						playPage(info)
					end
				end
			end

			local function newTab(name, centerY, draw, pg, rows, header)
				local tile = new("TextButton", {
					Name = "Tab_" .. name,
					Text = "",
					AutoButtonColor = false,
					AnchorPoint = CENTER,
					Position = UDim2.fromScale(TAB_X, centerY),
					Size = UDim2.fromScale(TAB_SIZE, 0.1143),
					BackgroundColor3 = TILE_RED,
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					Parent = stage,
				}, { corner(0.22), ratio(1) })
				draw(tile)
				pressFx(tile)
				tile.Activated:Connect(function()
					popIcon(tile)
					showTab(name, true)
				end)
				pages[name] = { page = pg, tile = tile, rows = rows, header = header }
			end

			local aimPg = newPage("AimPage", "Universal aimbot")
			local aimRows = {}
			aimRows[1] = newRow(aimPg, 1, "Aimbot", "Universal aimbot")
			addToggle(aimRows[1], false, function(v)
				changed("Aimbot", v)
			end)
			aimRows[2] = newRow(aimPg, 2, "Wall Check", "Prevents from shooting at walls")
			addToggle(aimRows[2], false, function(v)
				changed("WallCheck", v)
			end)
			aimRows[3] = newRow(aimPg, 3, "Team Check", "Exclude team members")
			addToggle(aimRows[3], false, function(v)
				changed("TeamCheck", v)
			end)
			aimRows[4] = newRow(aimPg, 4, "Show Target", "Highlights the player you are aiming at")
			addToggle(aimRows[4], false, function(v)
				changed("ShowTarget", v)
			end)
			aimRows[5] = newRow(aimPg, 5, "FOV", "Size of the aim circle")
			addStepper(aimRows[5], 120, 10, 500, 10, function(v)
				changed("Fov", v)
			end)

			local flyPg = newPage("FlyPage", "Universal mobile fly")
			local flyRows = {}
			flyRows[1] = newRow(flyPg, 1, "Fly", "Universal fly")
			addToggle(flyRows[1], false, function(v)
				changed("Fly", v)
			end)
			flyRows[2] = newRow(flyPg, 2, "Fly UP", "Moves you upward")
			addHold(flyRows[2], "UP", function(down)
				changed("FlyUp", down)
			end)
			flyRows[3] = newRow(flyPg, 3, "Fly DOWN", "Moves you downward")
			addHold(flyRows[3], "DOWN", function(down)
				changed("FlyDown", down)
			end)
			flyRows[4] = newRow(flyPg, 4, "Speed", "Flight speed")
			addStepper(flyRows[4], 5, 1, 500, 1, function(v)
				changed("Speed", v)
			end)
			flyRows[5] = newRow(flyPg, 5, "Fly Mode", "Different modes for games compatibility")
			addDropdown(flyRows[5], { "Default", "CFrame", "Velocity" }, "CFrame", function(v)
				changed("FlyMode", v)
			end)

			newTab("Aim", 0.1289, drawAim, aimPg, aimRows, "Universal Aimbot")
			newTab("Fly", 0.2595, drawFeather, flyPg, flyRows, "Universal Fly")
			showTab("Fly", false)

			api.OnShown(function()
				local current = pages[activeTab]
				if current then
					playPage(current)
				end
			end)
		end

		local BUILTIN = {
			{ id = "AXS_Hub", title = "Arceus Hub", icon = A.HubIcon, builder = buildHub, protected = true },
		}
		for _, data in ipairs(BUILTIN) do
			addPlugin(data)
		end

		local startupUrls = {}
		for _, url in ipairs(savedUrls) do
			startupUrls[#startupUrls + 1] = url
		end
		local startupDone = {}
		local startupSkipped = {}
		local function startupFailed(url, reason)
			logWarn(
				"Installed extension could not be loaded: " .. url .. " (" .. tostring(reason) .. ")",
				"no internet, or the url changed / was removed",
				"it stays in your list and is tried again the next time the UI starts - or uninstall it by installing it again after fixing the url"
			)
		end
		for i, url in ipairs(startupUrls) do
			task.spawn(function()
				local okFetch, data, reason = pcall(fetchExtension, url)
				if not okFetch then
					data, reason = nil, data
				end
				startupDone[i] = { data = data, reason = reason }
				if startupSkipped[i] and alive then
					if data then
						addPlugin(data)
					else
						startupFailed(url, reason)
					end
				end
			end)
		end
		task.spawn(function()
			for i, url in ipairs(startupUrls) do
				local waited = 0
				while not startupDone[i] and alive and waited < 20 do
					task.wait(0.1)
					waited = waited + 0.1
				end
				if not alive then
					return
				end
				local done = startupDone[i]
				if not done then
					startupSkipped[i] = true
				elseif done.data then
					addPlugin(done.data)
				else
					startupFailed(url, done.reason)
				end
			end
		end)

		ext.pieces = { header, grid }
		ext.onShow = updateGrid
		task.defer(updateGrid)
	end

	local okExt, errExt = pcall(buildExtensionsPage)
	if not okExt then
		logWarn(
			"The Extensions page could not be built: " .. tostring(errExt),
			"a part of the UI it uses changed",
			"the other pages keep working - the Extensions tab stays empty"
		)
	end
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
			return tostring(Theme.prefs.FpsCap) .. " Fps"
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
	-- ===== Arceus Admin: lives on the Executor tab (V5-native page + V5 command bar) =====
	local function buildAdminPage()
		local TeleportService = game:GetService("TeleportService")
		local lp = Players.LocalPlayer

		local WHITE = Color3.new(1, 1, 1)
		local CENTER = Vector2.new(0.5, 0.5)
		local DIM_TEXT = Color3.fromRGB(190, 190, 190)
		local SWITCH_OFF = Color3.fromRGB(14, 14, 14)
		local SWITCH_RIM_OFF = Color3.fromRGB(58, 56, 56)
		local RIM_OFF = Color3.fromRGB(40, 40, 40)
		local PANEL_COLOR = Color3.fromRGB(18, 18, 18)
		local FLY_UNIT = 50
		local DEFAULT_GRAVITY = Workspace.Gravity
		local OPEN_KEY = Enum.KeyCode.Semicolon

		local TITLE_COLORS = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 0, 0)),
			ColorSequenceKeypoint.new(0.4, Color3.fromRGB(255, 56, 105)),
			ColorSequenceKeypoint.new(0.7, Color3.fromRGB(244, 115, 236)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(21, 166, 254)),
		})
		local GLASS_GRADIENT = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(135, 138, 155)),
		})
		local function gradient4(a, b, c, d)
			return ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromHex(a)),
				ColorSequenceKeypoint.new(0.33, Color3.fromHex(b)),
				ColorSequenceKeypoint.new(0.66, Color3.fromHex(c)),
				ColorSequenceKeypoint.new(1, Color3.fromHex(d)),
			})
		end
		local BLUE = gradient4("#449EF8", "#73A5F4", "#3894FF", "#2A87FF")
		local STYLES = {
			info = { glow = A.ToastGlow, colors = BLUE },
			error = { glow = A.ToastGlowError, colors = gradient4("#FA3232", "#F47373", "#FF3838", "#FF2929") },
			success = { glow = A.ToastGlowSuccess, colors = gradient4("#17FD4D", "#73F591", "#38FF67", "#1DFF52") },
		}

		-- ===== lifecycle =====
		local adminAlive = true
		local conns, offs = {}, {}
		local function keep(c)
			conns[#conns + 1] = c
			return c
		end
		local function isAlive()
			return adminAlive and alive
		end

		-- theme-following colours (V5 can change its primary colour at runtime)
		local tinted, looks = {}, {}
		local function tint(inst, prop, which)
			inst[prop] = Theme.sh[which]
			tinted[#tinted + 1] = { inst, prop, which }
		end
		Theme.onChange(function()
			for _, t in ipairs(tinted) do
				if t[1].Parent then
					t[1][t[2]] = Theme.sh[t[3]]
				end
			end
			for _, look in ipairs(looks) do
				pcall(look, false)
			end
		end)

		local function trim(s)
			return string.match(tostring(s or ""), "^%s*(.-)%s*$") or ""
		end
		local function fmt(n)
			return string.format("%g", n)
		end
		local function num(raw, default, lo, hi)
			local n = tonumber(raw)
			if not n or n ~= n or math.abs(n) == math.huge then
				return default
			end
			return math.clamp(n, lo, hi)
		end

		local function rim(color, fraction, minPx, maxPx)
			local stroke = new("UIStroke", { Color = color, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
			local conn
			local function refit()
				local owner = stroke.Parent
				if owner and owner:IsA("GuiObject") and owner.AbsoluteSize.Y > 0 then
					stroke.Thickness = math.clamp(owner.AbsoluteSize.Y * fraction, minPx or 1, maxPx or 2)
				end
			end
			stroke:GetPropertyChangedSignal("Parent"):Connect(function()
				if conn then
					conn:Disconnect()
					conn = nil
				end
				local owner = stroke.Parent
				if owner and owner:IsA("GuiObject") then
					conn = owner:GetPropertyChangedSignal("AbsoluteSize"):Connect(refit)
					refit()
				end
			end)
			return stroke
		end

		local function unit(base)
			local s = gui.AbsoluteSize
			return math.max(4, math.min(s.X, s.Y) * (base or (12 / 1080)))
		end

		-- ===== notifications: V5 glass toast (non-blocking). Confirm dialogs use V5's own showToast. =====
		local toastHost = new("Frame", {
			Name = "AdminToasts",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.03),
			Size = UDim2.fromScale(0.46, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			ZIndex = 1200,
			Parent = gui,
		}, {
			new("UISizeConstraint", { MinSize = Vector2.new(230, 0), MaxSize = Vector2.new(380, 9999) }),
			new("UIListLayout", {
				FillDirection = Enum.FillDirection.Vertical,
				HorizontalAlignment = Enum.HorizontalAlignment.Center,
				SortOrder = Enum.SortOrder.LayoutOrder,
				Padding = UDim.new(0, 8),
			}),
		})
		local toasts, toastOrder, lastToast = {}, 0, { key = "", at = 0 }

		local function notify(title, text, kind)
			if not isAlive() then
				return
			end
			title, text = tostring(title), tostring(text)
			local key = title .. "|" .. text
			if key == lastToast.key and os.clock() - lastToast.at < 0.6 then
				return
			end
			lastToast.key, lastToast.at = key, os.clock()

			local style = STYLES[kind or "info"] or STYLES.info
			local first = style.colors.Keypoints[1].Value
			local life = kind == "error" and 3.6 or 2.6
			toastOrder += 1

			local H = math.max(46, math.floor(unit(6 / 720) * 10))
			local padX = math.floor(H * 1.05)
			local wrap = new("Frame", {
				Name = "ToastSlot",
				Size = UDim2.new(1, 0, 0, H),
				BackgroundTransparency = 1,
				LayoutOrder = toastOrder,
				Parent = toastHost,
			})
			local glow = new("ImageLabel", {
				Name = "ToastGlow",
				Image = style.glow,
				ImageTransparency = 1,
				ScaleType = Enum.ScaleType.Stretch,
				AnchorPoint = CENTER,
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.new(1.3, 0, 2.6, 0),
				BackgroundTransparency = 1,
				ZIndex = 1,
				Parent = wrap,
			})
			local card = new("CanvasGroup", {
				Name = "Toast",
				Position = UDim2.fromScale(0, -0.3),
				Size = UDim2.fromScale(1, 1),
				BackgroundColor3 = PANEL_COLOR,
				BackgroundTransparency = 0.3,
				BorderSizePixel = 0,
				GroupTransparency = 1,
				ZIndex = 2,
				Parent = wrap,
			}, {
				corner(0.4),
				new("UIGradient", { Color = GLASS_GRADIENT }),
				rim(Color3.fromRGB(60, 60, 60), 0.03, 1, 1.5),
			})
			new("ImageLabel", {
				Name = "AccentGlow",
				Image = A.Glow,
				ImageColor3 = first,
				AnchorPoint = CENTER,
				Position = UDim2.new(0, math.floor(H * 0.55), 0.5, 0),
				Size = UDim2.fromOffset(math.floor(H * 1.1), math.floor(H * 1.1)),
				BackgroundTransparency = 1,
				ZIndex = 2,
				Parent = card,
			})
			new("Frame", {
				Name = "AccentDot",
				AnchorPoint = CENTER,
				Position = UDim2.new(0, math.floor(H * 0.55), 0.5, 0),
				Size = UDim2.fromOffset(math.floor(H * 0.2), math.floor(H * 0.2)),
				BackgroundColor3 = first,
				BorderSizePixel = 0,
				ZIndex = 3,
				Parent = card,
			}, { corner(0.5) })
			local head = label({
				Name = "Title",
				Text = title,
				FontFace = FONT.Title,
				TextScaled = false,
				TextSize = math.max(12, math.floor(H * 0.3)),
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				Position = UDim2.new(0, padX, 0, math.floor(H * 0.13)),
				Size = UDim2.new(1, -padX - 16, 0, math.floor(H * 0.36)),
				ZIndex = 3,
				Parent = card,
			})
			new("UIGradient", { Color = style.colors, Rotation = 210, Parent = head })
			label({
				Name = "Text",
				Text = text,
				FontFace = FONT.Heading,
				TextScaled = false,
				TextSize = math.max(10, math.floor(H * 0.25)),
				TextTransparency = 0.12,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				Position = UDim2.new(0, padX, 0, math.floor(H * 0.5)),
				Size = UDim2.new(1, -padX - 16, 0, math.floor(H * 0.32)),
				ZIndex = 3,
				Parent = card,
			})
			local bar = new("Frame", {
				Name = "Life",
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.fromScale(0, 1),
				Size = UDim2.new(1, 0, 0, 2),
				BackgroundColor3 = WHITE,
				BorderSizePixel = 0,
				ZIndex = 3,
				Parent = card,
			}, { new("UIGradient", { Color = style.colors }) })
			local tap = new("TextButton", {
				Name = "Dismiss",
				Text = "",
				AutoButtonColor = false,
				BackgroundTransparency = 1,
				Size = UDim2.fromScale(1, 1),
				ZIndex = 6,
				Parent = card,
			})

			local entry = {}
			local closed = false
			local function dismiss()
				if closed then
					return
				end
				closed = true
				local at = table.find(toasts, entry)
				if at then
					table.remove(toasts, at)
				end
				tween(card, 0.2, { GroupTransparency = 1, Position = UDim2.fromScale(0, -0.15) })
				tween(glow, 0.2, { ImageTransparency = 1 })
				task.delay(0.2, function()
					if wrap.Parent then
						tween(wrap, 0.15, { Size = UDim2.new(1, 0, 0, 0) })
					end
				end)
				task.delay(0.4, function()
					if wrap.Parent then
						wrap:Destroy()
					end
				end)
			end
			entry.dismiss = dismiss
			tap.Activated:Connect(dismiss)
			toasts[#toasts + 1] = entry

			tween(card, 0.3, { GroupTransparency = 0 })
			tween(card, 0.4, { Position = UDim2.fromScale(0, 0) }, Enum.EasingStyle.Quint)
			tween(glow, 0.35, { ImageTransparency = 0.45 })
			tween(bar, life, { Size = UDim2.new(0, 0, 0, 2) }, Enum.EasingStyle.Linear)
			task.delay(life, dismiss)

			while #toasts > 4 do
				local oldest = toasts[1]
				table.remove(toasts, 1)
				oldest.dismiss()
			end
		end

		-- confirm = V5's own centered confirm toast
		local function confirmAction(title, text, onConfirm)
			if type(showToast) == "function" then
				showToast({ style = "confirm", title = title, text = text, onConfirm = onConfirm })
			else
				onConfirm()
			end
		end

		-- ===== V5 controls =====
		local function makeSwitch(parent, pos, size, getState, onToggle)
			local track = new("TextButton", {
				Name = "Toggle",
				Text = "",
				AutoButtonColor = false,
				AnchorPoint = Vector2.new(1, 0.5),
				Position = pos,
				Size = size,
				BorderSizePixel = 0,
				Parent = parent,
			}, { corner(0.5), rim(SWITCH_RIM_OFF, 0.055), ratio(1.95) })
			local stroke = track:FindFirstChildOfClass("UIStroke")
			local knob = new("Frame", {
				Name = "Knob",
				AnchorPoint = CENTER,
				Size = UDim2.fromScale(0.78, 0.78),
				BackgroundColor3 = WHITE,
				BorderSizePixel = 0,
				Parent = track,
			}, { corner(0.5), ratio(1) })
			pressFx(track)
			track.InputBegan:Connect(function(input)
				if isTap(input) then
					tween(knob, 0.1, { Size = UDim2.fromScale(0.66, 0.66) })
				end
			end)
			track.InputEnded:Connect(function(input)
				if isTap(input) then
					tween(knob, 0.25, { Size = UDim2.fromScale(0.78, 0.78) }, Enum.EasingStyle.Back)
				end
			end)
			local function look(animate)
				local on = getState() and true or false
				local fill = on and Theme.sh.bright or SWITCH_OFF
				local edge = on and Theme.sh.rim or SWITCH_RIM_OFF
				local at = UDim2.fromScale(on and 0.735 or 0.265, 0.5)
				local shade = on and 0 or 0.1
				if animate then
					tween(track, 0.18, { BackgroundColor3 = fill, BackgroundTransparency = shade })
					tween(knob, 0.18, { Position = at }, Enum.EasingStyle.Back)
					if stroke then
						tween(stroke, 0.18, { Color = edge })
					end
				else
					track.BackgroundColor3, track.BackgroundTransparency = fill, shade
					knob.Position = at
					if stroke then
						stroke.Color = edge
					end
				end
			end
			track.Activated:Connect(function()
				onToggle(not getState())
				look(true)
			end)
			looks[#looks + 1] = look
			look(false)
			return look, track
		end

		local function makeButton(parent, text, pos, size, onActivate)
			local b = new("TextButton", {
				Name = text,
				Text = text,
				FontFace = FONT.Title,
				TextColor3 = WHITE,
				TextScaled = true,
				AutoButtonColor = false,
				AnchorPoint = Vector2.new(1, 0.5),
				Position = pos,
				Size = size,
				BorderSizePixel = 0,
				Parent = parent,
			}, {
				corner(0.22),
				new("UIPadding", { PaddingTop = UDim.new(0.27, 0), PaddingBottom = UDim.new(0.27, 0) }),
			})
			tint(b, "BackgroundColor3", "bright")
			pressFx(b)
			b.InputBegan:Connect(function(input)
				if isTap(input) then
					tween(b, 0.08, { BackgroundColor3 = Theme.sh.press })
				end
			end)
			b.InputEnded:Connect(function(input)
				if isTap(input) then
					tween(b, 0.12, { BackgroundColor3 = Theme.sh.bright })
				end
			end)
			if onActivate then
				b.Activated:Connect(onActivate)
			end
			return b
		end

		local function makeStepper(row, cfg)
			local lo, hi, step = cfg.min, cfg.max, cfg.step
			local sq = cfg.sq or 0.45
			local value = cfg.value
			local box = new("TextBox", {
				Name = "Value",
				Text = fmt(value),
				FontFace = FONT.Body,
				TextColor3 = WHITE,
				TextScaled = true,
				ClearTextOnFocus = false,
				AnchorPoint = CENTER,
				Position = UDim2.fromScale(cfg.boxX or 0.7769, 0.5),
				Size = UDim2.fromScale(cfg.boxW or 0.247, cfg.boxH or 0.64),
				BackgroundColor3 = Color3.fromRGB(15, 15, 15),
				BorderSizePixel = 0,
				Parent = row,
			}, {
				corner(0.33),
				rim(RIM_OFF, 0.05),
				new("UIPadding", { PaddingTop = UDim.new(0.3, 0), PaddingBottom = UDim.new(0.3, 0) }),
			})
			local api = {}
			local function snap(v)
				return math.floor(math.clamp(v, lo, hi) * 100 + 0.5) / 100
			end
			local function set(v, silent, force)
				v = snap(v)
				box.Text = fmt(v)
				if (v ~= value or force) and not silent and cfg.onChange then
					value = v
					cfg.onChange(v)
				else
					value = v
				end
			end
			box.FocusLost:Connect(function()
				local typed = tonumber(string.match(box.Text, "^%s*(-?%d*%.?%d+)"))
				set(typed or value, false, typed ~= nil)
			end)
			local function square(text, x, delta)
				local b = new("TextButton", {
					Name = text == "+" and "Plus" or "Minus",
					Text = text,
					FontFace = FONT.Title,
					TextColor3 = WHITE,
					TextScaled = true,
					AutoButtonColor = false,
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.fromScale(x, 0.5),
					Size = UDim2.fromScale(0.5, sq),
					BorderSizePixel = 0,
					Parent = row,
				}, {
					corner(0.22),
					ratio(1),
					new("UIPadding", {
						PaddingTop = UDim.new(0.27, 0),
						PaddingBottom = UDim.new(0.27, 0),
						PaddingLeft = UDim.new(0.27, 0),
						PaddingRight = UDim.new(0.27, 0),
					}),
				})
				tint(b, "BackgroundColor3", "bright")
				pressFx(b)
				b.InputBegan:Connect(function(input)
					if isTap(input) then
						tween(b, 0.08, { BackgroundColor3 = Theme.sh.press })
					end
				end)
				b.InputEnded:Connect(function(input)
					if isTap(input) then
						tween(b, 0.12, { BackgroundColor3 = Theme.sh.bright })
					end
				end)
				b.Activated:Connect(function()
					set(value + delta, false, false)
				end)
			end
			square("-", cfg.minusX or 0.6384, -step)
			square("+", cfg.rightX or 0.9716, step)
			function api.sync(v)
				if not box:IsFocused() and tonumber(v) then
					set(v, true, false)
				end
			end
			return api
		end

		local function makeInput(row, placeholder, rightX, widthScale)
			return new("TextBox", {
				Name = "Input",
				Text = "",
				PlaceholderText = placeholder,
				PlaceholderColor3 = Color3.fromRGB(120, 120, 120),
				FontFace = FONT.Body,
				TextColor3 = WHITE,
				TextScaled = true,
				ClearTextOnFocus = false,
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.fromScale(rightX, 0.5),
				Size = UDim2.fromScale(widthScale, 0.64),
				BackgroundColor3 = Color3.fromRGB(15, 15, 15),
				BorderSizePixel = 0,
				Parent = row,
			}, {
				corner(0.33),
				rim(RIM_OFF, 0.05),
				new("UIPadding", {
					PaddingTop = UDim.new(0.3, 0),
					PaddingBottom = UDim.new(0.3, 0),
					PaddingLeft = UDim.new(0.06, 0),
					PaddingRight = UDim.new(0.06, 0),
				}),
			})
		end

		local ui = { refresh = function() end, flySpeedListeners = {} }

		local adminRef = { on = true, show = function() end }

		-- ===== character helpers =====
		local function getChar()
			return lp.Character
		end
		local function getHum()
			local c = lp.Character
			return c and c:FindFirstChildOfClass("Humanoid")
		end
		local function getRoot()
			local c = lp.Character
			if not c then
				return nil
			end
			local hum = c:FindFirstChildOfClass("Humanoid")
			return c:FindFirstChild("HumanoidRootPart") or (hum and hum.RootPart)
		end

		local function findPlayer(query)
			query = string.lower(trim(query))
			if query == "" then
				return nil
			end
			if query == "me" then
				return lp
			end
			if query == "random" then
				local others = {}
				for _, p in ipairs(Players:GetPlayers()) do
					if p ~= lp then
						others[#others + 1] = p
					end
				end
				return others[#others > 0 and math.random(1, #others) or 1]
			end
			local prefix
			for _, p in ipairs(Players:GetPlayers()) do
				local n, d = string.lower(p.Name), string.lower(p.DisplayName)
				if n == query or d == query then
					return p
				end
				if not prefix and (string.sub(n, 1, #query) == query or string.sub(d, 1, #query) == query) then
					prefix = p
				end
			end
			return prefix
		end

		-- ===== features =====
		-- loop walkspeed / jumppower: heartbeat only exists while a loop is active
		local Loop = { ws = nil, jp = nil, conn = nil }
		local function loopRefresh()
			local need = Loop.ws ~= nil or Loop.jp ~= nil
			if need and not Loop.conn then
				Loop.conn = RunService.Heartbeat:Connect(function()
					local hum = getHum()
					if not hum then
						return
					end
					if Loop.ws and hum.WalkSpeed ~= Loop.ws then
						hum.WalkSpeed = Loop.ws
					end
					if Loop.jp then
						if not hum.UseJumpPower then
							hum.UseJumpPower = true
						end
						if hum.JumpPower ~= Loop.jp then
							hum.JumpPower = Loop.jp
						end
					end
				end)
			elseif not need and Loop.conn then
				Loop.conn:Disconnect()
				Loop.conn = nil
			end
		end
		offs[#offs + 1] = function()
			Loop.ws, Loop.jp = nil, nil
			loopRefresh()
		end

		-- fly (BodyGyro + BodyVelocity, camera-relative). Speed changes notify the window row and the pad.
		local Fly = { on = false, speed = 1, up = false, down = false, conn = nil, bg = nil, bv = nil, died = nil }
		local flyUI = {}
		local function setFlySpeed(v)
			Fly.speed = math.clamp(math.floor(v * 100 + 0.5) / 100, 0.1, 100)
			for _, fn in ipairs(ui.flySpeedListeners) do
				pcall(fn, Fly.speed)
			end
		end

		local controls
		local function getControls()
			if controls == nil then
				local ok, result = pcall(function()
					local scripts = lp:FindFirstChild("PlayerScripts")
					local module = scripts and scripts:FindFirstChild("PlayerModule")
					return module and require(module):GetControls()
				end)
				controls = (ok and result) or false
			end
			return controls
		end

		local function moveVector()
			local c = getControls()
			if c then
				local ok, mv = pcall(function()
					return c:GetMoveVector()
				end)
				if ok and typeof(mv) == "Vector3" then
					return mv
				end
			end
			local x, z = 0, 0
			if UserInputService:GetFocusedTextBox() == nil then
				if UserInputService:IsKeyDown(Enum.KeyCode.W) then z -= 1 end
				if UserInputService:IsKeyDown(Enum.KeyCode.S) then z += 1 end
				if UserInputService:IsKeyDown(Enum.KeyCode.A) then x -= 1 end
				if UserInputService:IsKeyDown(Enum.KeyCode.D) then x += 1 end
			end
			return Vector3.new(x, 0, z)
		end

		local function stopFly()
			if Fly.conn then
				Fly.conn:Disconnect()
				Fly.conn = nil
			end
			if Fly.died then
				Fly.died:Disconnect()
				Fly.died = nil
			end
			if Fly.bg then
				Fly.bg:Destroy()
				Fly.bg = nil
			end
			if Fly.bv then
				Fly.bv:Destroy()
				Fly.bv = nil
			end
			local wasOn = Fly.on
			Fly.on, Fly.up, Fly.down = false, false, false
			if wasOn then
				local hum, root = getHum(), getRoot()
				if hum then
					hum.PlatformStand = false
				end
				if root then
					root.AssemblyLinearVelocity = Vector3.zero
				end
			end
			if flyUI.hide then
				flyUI.hide()
			end
			ui.refresh()
		end

		local function startFly()
			stopFly()
			local hum, root = getHum(), getRoot()
			if not (hum and root) then
				return false
			end
			Fly.on = true
			Fly.bg = new("BodyGyro", { Name = "ArceusFlyGyro", P = 9e4, MaxTorque = Vector3.new(9e9, 9e9, 9e9), CFrame = root.CFrame, Parent = root })
			Fly.bv = new("BodyVelocity", { Name = "ArceusFlyVelocity", Velocity = Vector3.zero, MaxForce = Vector3.new(9e9, 9e9, 9e9), Parent = root })
			hum.PlatformStand = true
			Fly.died = hum.Died:Connect(stopFly)
			Fly.conn = RunService.RenderStepped:Connect(function()
				local r, cam = getRoot(), Workspace.CurrentCamera
				if not (r and cam and Fly.bv and Fly.bv.Parent == r) then
					stopFly()
					return
				end
				local dir = cam.CFrame:VectorToWorldSpace(moveVector())
				local typing = UserInputService:GetFocusedTextBox() ~= nil
				local up = Fly.up or (not typing and (UserInputService:IsKeyDown(Enum.KeyCode.E) or UserInputService:IsKeyDown(Enum.KeyCode.Space)))
				local down = Fly.down or (not typing and (UserInputService:IsKeyDown(Enum.KeyCode.Q) or UserInputService:IsKeyDown(Enum.KeyCode.LeftControl)))
				if up then
					dir += Vector3.yAxis
				end
				if down then
					dir -= Vector3.yAxis
				end
				if dir.Magnitude > 1 then
					dir = dir.Unit
				end
				Fly.bv.Velocity = dir * (Fly.speed * FLY_UNIT)
				Fly.bg.CFrame = cam.CFrame
			end)
			if flyUI.show then
				flyUI.show()
			end
			return true
		end
		offs[#offs + 1] = stopFly

		-- spin
		local function isSpinning()
			local root = getRoot()
			return root ~= nil and root:FindFirstChild("ArceusSpin") ~= nil
		end
		local function unspin()
			local root = getRoot()
			if root then
				for _, v in ipairs(root:GetChildren()) do
					if v.Name == "ArceusSpin" then
						v:Destroy()
					end
				end
			end
		end
		local function spin(speed)
			local root = getRoot()
			if not root then
				return false
			end
			unspin()
			new("BodyAngularVelocity", {
				Name = "ArceusSpin",
				MaxTorque = Vector3.new(0, math.huge, 0),
				AngularVelocity = Vector3.new(0, speed, 0),
				Parent = root,
			})
			return true
		end
		offs[#offs + 1] = unspin

		-- noclip: part list is cached and kept current by events (no per-frame GetDescendants -> no lag)
		local Noclip = { on = false, parts = {}, changed = {}, add = nil, rem = nil, step = nil }
		local function ncBind(char)
			if Noclip.add then
				Noclip.add:Disconnect()
				Noclip.add = nil
			end
			if Noclip.rem then
				Noclip.rem:Disconnect()
				Noclip.rem = nil
			end
			Noclip.parts, Noclip.changed = {}, {}
			if not char then
				return
			end
			for _, d in ipairs(char:GetDescendants()) do
				if d:IsA("BasePart") then
					Noclip.parts[#Noclip.parts + 1] = d
				end
			end
			Noclip.add = char.DescendantAdded:Connect(function(d)
				if d:IsA("BasePart") then
					Noclip.parts[#Noclip.parts + 1] = d
				end
			end)
			Noclip.rem = char.DescendantRemoving:Connect(function(d)
				if d:IsA("BasePart") then
					local i = table.find(Noclip.parts, d)
					if i then
						table.remove(Noclip.parts, i)
					end
					Noclip.changed[d] = nil
				end
			end)
		end
		local function setNoclip(on)
			if on == Noclip.on then
				return
			end
			Noclip.on = on
			if on then
				ncBind(getChar())
				Noclip.step = RunService.Stepped:Connect(function()
					local parts, changed = Noclip.parts, Noclip.changed
					for i = 1, #parts do
						local p = parts[i]
						if p.CanCollide then
							changed[p] = true
							p.CanCollide = false
						end
					end
				end)
			else
				if Noclip.step then
					Noclip.step:Disconnect()
					Noclip.step = nil
				end
				for p in pairs(Noclip.changed) do
					if p.Parent then
						p.CanCollide = true
					end
				end
				ncBind(nil)
			end
		end
		offs[#offs + 1] = function()
			setNoclip(false)
		end
		keep(lp.CharacterAdded:Connect(function(char)
			stopFly()
			if Noclip.on then
				ncBind(char)
			end
		end))

		-- infinite jump
		local InfJump = { conn = nil }
		local function setInfJump(on)
			if on and not InfJump.conn then
				InfJump.conn = UserInputService.JumpRequest:Connect(function()
					local hum = getHum()
					if hum then
						hum:ChangeState(Enum.HumanoidStateType.Jumping)
					end
				end)
			elseif not on and InfJump.conn then
				InfJump.conn:Disconnect()
				InfJump.conn = nil
			end
		end
		offs[#offs + 1] = function()
			setInfJump(false)
		end

		-- esp (Highlight)
		local ESP = { on = false, conns = {}, items = {} }
		local function espRemove(plr)
			local h = ESP.items[plr]
			if h then
				h:Destroy()
				ESP.items[plr] = nil
			end
		end
		local function espAdd(plr)
			if plr == lp or not ESP.on then
				return
			end
			espRemove(plr)
			local char = plr.Character
			if not char then
				return
			end
			ESP.items[plr] = new("Highlight", {
				Name = "ArceusESP",
				FillColor = PRIMARY,
				FillTransparency = 0.6,
				OutlineColor = WHITE,
				OutlineTransparency = 0,
				DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
				Adornee = char,
				Parent = char,
			})
		end
		local function espHook(plr)
			if plr == lp then
				return
			end
			ESP.conns[#ESP.conns + 1] = plr.CharacterAdded:Connect(function()
				task.wait(0.2)
				espAdd(plr)
			end)
			espAdd(plr)
		end
		local function setESP(on)
			if on == ESP.on then
				return
			end
			ESP.on = on
			if on then
				for _, p in ipairs(Players:GetPlayers()) do
					espHook(p)
				end
				ESP.conns[#ESP.conns + 1] = Players.PlayerAdded:Connect(espHook)
				ESP.conns[#ESP.conns + 1] = Players.PlayerRemoving:Connect(espRemove)
			else
				for _, c in ipairs(ESP.conns) do
					c:Disconnect()
				end
				ESP.conns = {}
				for plr in pairs(ESP.items) do
					espRemove(plr)
				end
			end
		end
		offs[#offs + 1] = function()
			setESP(false)
		end

		local function viewPlayer(plr)
			local cam = Workspace.CurrentCamera
			if not cam then
				return false
			end
			local hum
			if plr then
				local c = plr.Character
				hum = c and c:FindFirstChildOfClass("Humanoid")
			else
				hum = getHum()
			end
			if not hum then
				return false
			end
			cam.CameraSubject = hum
			return true
		end
		offs[#offs + 1] = function()
			viewPlayer(nil)
		end

		-- ===== command registry =====
		-- ui: row control in the window. kind = toggle | step | run | input. hidden = only found by typing.
		local Commands, Lookup = {}, {}

		local function addCmd(names, usage, desc, cat, fn, rowUi)
			local c = { names = names, usage = usage, desc = desc, cat = cat, fn = fn, ui = rowUi }
			c.args = trim(string.sub(usage, #names[1] + 1))
			Commands[#Commands + 1] = c
			for _, n in ipairs(names) do
				Lookup[n] = c
			end
		end

		local function execute(cmd, args, quiet)
			local ok, msg, kind = pcall(cmd.fn, args)
			if not ok then
				notify(cmd.names[1], string.sub(tostring(msg), 1, 80), "error")
				warn("[ArceusAdmin] " .. cmd.names[1] .. " failed: " .. tostring(msg))
			elseif msg and not (quiet and kind ~= "error") then
				notify(cmd.names[1], msg, kind or "info")
			end
			ui.refresh()
		end

		local function runLine(text)
			text = trim(text)
			text = trim(string.gsub(text, "^[;:/]", ""))
			if text == "" then
				return
			end
			local args = {}
			for word in string.gmatch(text, "%S+") do
				args[#args + 1] = word
			end
			local name = string.lower(table.remove(args, 1))
			local cmd = Lookup[name]
			if not cmd then
				notify("Arceus Admin", "Unknown command: " .. name, "error")
				return
			end
			execute(cmd, args, false)
		end

		local function curHum(prop)
			local hum = getHum()
			return hum and hum[prop] or nil
		end

		-- Movement
		addCmd({ "fly" }, "fly [speed]", "Fly with the UP / DOWN pad", "Movement", function(a)
			if a[1] then
				setFlySpeed(num(a[1], Fly.speed, 0.1, 100))
			end
			if not startFly() then
				return "No character to fly with", "error"
			end
			return "Fly on, speed " .. fmt(Fly.speed), "success"
		end, {
			kind = "toggle",
			title = "Fly",
			get = function()
				return Fly.on
			end,
			on = "fly",
			off = "unfly",
		})
		addCmd({ "unfly" }, "unfly", "Stop flying", "Movement", function()
			stopFly()
			return "Fly off"
		end, { hidden = true })
		addCmd({ "flyspeed", "fs" }, "flyspeed [n]", "Flight speed, default 1", "Movement", function(a)
			setFlySpeed(num(a[1], 1, 0.1, 100))
			return "Fly speed " .. fmt(Fly.speed), "success"
		end, {
			kind = "step",
			title = "Fly Speed",
			def = 1,
			min = 0.1,
			max = 100,
			step = 0.5,
			cur = function()
				return Fly.speed
			end,
		})
		addCmd({ "noclip" }, "noclip", "Walk through walls", "Movement", function()
			setNoclip(true)
			return "Noclip on", "success"
		end, {
			kind = "toggle",
			title = "Noclip",
			get = function()
				return Noclip.on
			end,
			on = "noclip",
			off = "clip",
		})
		addCmd({ "clip", "unnoclip" }, "clip", "Turn noclip off", "Movement", function()
			setNoclip(false)
			return "Noclip off"
		end, { hidden = true })
		addCmd({ "infjump", "infinitejump" }, "infjump", "Jump again in mid-air", "Movement", function()
			setInfJump(true)
			return "Infinite jump on", "success"
		end, {
			kind = "toggle",
			title = "Infinite Jump",
			get = function()
				return InfJump.conn ~= nil
			end,
			on = "infjump",
			off = "uninfjump",
		})
		addCmd({ "uninfjump", "noinfjump" }, "uninfjump", "Turn infinite jump off", "Movement", function()
			setInfJump(false)
			return "Infinite jump off"
		end, { hidden = true })
		addCmd({ "walkspeed", "ws", "speed" }, "walkspeed [n]", "Set WalkSpeed, default 16", "Movement", function(a)
			local hum = getHum()
			if not hum then
				return "No humanoid", "error"
			end
			local n = num(a[1], 16, 0, 10000)
			hum.WalkSpeed = n
			if Loop.ws then
				Loop.ws = n
			end
			return "WalkSpeed = " .. fmt(n), "success"
		end, {
			kind = "step",
			title = "WalkSpeed",
			def = 16,
			min = 0,
			max = 10000,
			step = 4,
			cur = function()
				return curHum("WalkSpeed")
			end,
		})
		addCmd({ "loopwalkspeed", "lws", "loopws" }, "loopwalkspeed <n>", "Keep WalkSpeed locked", "Movement", function(a)
			if not tonumber(a[1]) then
				return "Usage: loopwalkspeed <n>", "error"
			end
			Loop.ws = num(a[1], 16, 0, 10000)
			loopRefresh()
			return "Looping WalkSpeed " .. fmt(Loop.ws), "success"
		end, {
			kind = "toggle",
			title = "Loop WalkSpeed",
			get = function()
				return Loop.ws ~= nil
			end,
			on = function()
				runLine("loopwalkspeed " .. fmt(curHum("WalkSpeed") or 16))
			end,
			off = "unloopwalkspeed",
		})
		addCmd({ "unloopwalkspeed", "unlws", "unloopws" }, "unloopwalkspeed", "Stop the WalkSpeed loop", "Movement", function()
			Loop.ws = nil
			loopRefresh()
			return "WalkSpeed loop off"
		end, { hidden = true })
		addCmd({ "jumppower", "jp", "jumpheight" }, "jumppower [n]", "Set JumpPower, default 50", "Movement", function(a)
			local hum = getHum()
			if not hum then
				return "No humanoid", "error"
			end
			local n = num(a[1], 50, 0, 10000)
			hum.UseJumpPower = true
			hum.JumpPower = n
			if Loop.jp then
				Loop.jp = n
			end
			return "JumpPower = " .. fmt(n), "success"
		end, {
			kind = "step",
			title = "JumpPower",
			def = 50,
			min = 0,
			max = 10000,
			step = 10,
			cur = function()
				return curHum("JumpPower")
			end,
		})
		addCmd({ "loopjumppower", "ljp", "loopjp" }, "loopjumppower <n>", "Keep JumpPower locked", "Movement", function(a)
			if not tonumber(a[1]) then
				return "Usage: loopjumppower <n>", "error"
			end
			Loop.jp = num(a[1], 50, 0, 10000)
			loopRefresh()
			return "Looping JumpPower " .. fmt(Loop.jp), "success"
		end, {
			kind = "toggle",
			title = "Loop JumpPower",
			get = function()
				return Loop.jp ~= nil
			end,
			on = function()
				runLine("loopjumppower " .. fmt(curHum("JumpPower") or 50))
			end,
			off = "unloopjumppower",
		})
		addCmd({ "unloopjumppower", "unljp", "unloopjp" }, "unloopjumppower", "Stop the JumpPower loop", "Movement", function()
			Loop.jp = nil
			loopRefresh()
			return "JumpPower loop off"
		end, { hidden = true })
		addCmd({ "gravity", "grav" }, "gravity [n]", "Set workspace gravity", "Movement", function(a)
			local n = num(a[1], DEFAULT_GRAVITY, 0, 1000)
			Workspace.Gravity = n
			return "Gravity = " .. fmt(n), "success"
		end, {
			kind = "step",
			title = "Gravity",
			def = DEFAULT_GRAVITY,
			min = 0,
			max = 1000,
			step = 10,
			cur = function()
				return Workspace.Gravity
			end,
		})
		addCmd({ "hipheight", "hh" }, "hipheight [n]", "Set HipHeight", "Movement", function(a)
			local hum = getHum()
			if not hum then
				return "No humanoid", "error"
			end
			local n = num(a[1], 0, -100, 1000)
			hum.HipHeight = n
			return "HipHeight = " .. fmt(n), "success"
		end, {
			kind = "step",
			title = "HipHeight",
			def = 0,
			min = -100,
			max = 1000,
			step = 1,
			cur = function()
				return curHum("HipHeight")
			end,
		})
		addCmd({ "spin" }, "spin [speed]", "Spin your character, default 20", "Movement", function(a)
			local n = num(a[1], 20, -1000, 1000)
			if not spin(n) then
				return "No character", "error"
			end
			return "Spinning at " .. fmt(n), "success"
		end, {
			kind = "toggle",
			title = "Spin",
			get = isSpinning,
			on = "spin",
			off = "unspin",
		})
		addCmd({ "unspin" }, "unspin", "Stop spinning", "Movement", function()
			unspin()
			return "Spin off"
		end, { hidden = true })

		-- Player
		addCmd({ "esp" }, "esp", "Highlight every player", "Player", function()
			setESP(true)
			return "ESP on", "success"
		end, {
			kind = "toggle",
			title = "Player ESP",
			get = function()
				return ESP.on
			end,
			on = "esp",
			off = "unesp",
		})
		addCmd({ "unesp", "noesp" }, "unesp", "Remove player highlights", "Player", function()
			setESP(false)
			return "ESP off"
		end, { hidden = true })
		addCmd({ "fov" }, "fov [n]", "Set camera FOV, default 70", "Player", function(a)
			local cam = Workspace.CurrentCamera
			if not cam then
				return "No camera", "error"
			end
			local n = num(a[1], 70, 1, 120)
			cam.FieldOfView = n
			return "FOV = " .. fmt(n), "success"
		end, {
			kind = "step",
			title = "Field of View",
			def = 70,
			min = 1,
			max = 120,
			step = 5,
			cur = function()
				local cam = Workspace.CurrentCamera
				return cam and cam.FieldOfView or nil
			end,
		})
		addCmd({ "goto", "to", "tp" }, "goto <player>", "Teleport to a player", "Player", function(a)
			local target = findPlayer(a[1])
			if not target then
				return "Player not found", "error"
			end
			local root = getRoot()
			local tc = target.Character
			local troot = tc and (tc:FindFirstChild("HumanoidRootPart") or tc:FindFirstChild("Torso"))
			if not (root and troot) then
				return "Missing character or target", "error"
			end
			root.CFrame = troot.CFrame * CFrame.new(0, 0, 3)
			return "Teleported to " .. target.Name, "success"
		end, { kind = "input", title = "Teleport", placeholder = "player", button = "Go" })
		addCmd({ "view", "spectate" }, "view <player>", "Spectate a player", "Player", function(a)
			local target = findPlayer(a[1])
			if not target then
				return "Player not found", "error"
			end
			if not viewPlayer(target) then
				return "Target has no humanoid", "error"
			end
			return "Viewing " .. target.Name, "success"
		end, { kind = "input", title = "Spectate", placeholder = "player", button = "View" })
		addCmd({ "unview", "unspectate" }, "unview", "Return the camera to you", "Player", function()
			viewPlayer(nil)
			return "Camera restored"
		end, { kind = "run", title = "Stop Spectating", button = "Reset" })
		addCmd({ "equiptools", "equipall" }, "equiptools", "Equip every tool you own", "Player", function()
			local bp = lp:FindFirstChildOfClass("Backpack")
			local char = getChar()
			if not (bp and char) then
				return "No backpack or character", "error"
			end
			local count = 0
			for _, t in ipairs(bp:GetChildren()) do
				if t:IsA("Tool") then
					t.Parent = char
					count += 1
				end
			end
			return "Equipped " .. count .. " tool(s)", "success"
		end, { kind = "run", title = "Equip Tools", button = "Equip" })
		addCmd({ "unequiptools", "unequip" }, "unequiptools", "Put tools back in your backpack", "Player", function()
			local hum = getHum()
			if not hum then
				return "No humanoid", "error"
			end
			hum:UnequipTools()
			return "Tools unequipped"
		end, { kind = "run", title = "Unequip Tools", button = "Unequip" })
		addCmd({ "sit" }, "sit", "Sit down", "Player", function()
			local hum = getHum()
			if not hum then
				return "No humanoid", "error"
			end
			hum.Sit = true
			return "Sitting"
		end, { kind = "run", title = "Sit", button = "Sit" })
		addCmd({ "reset", "re", "die" }, "reset", "Reset your character", "Player", function()
			local hum = getHum()
			if not hum then
				return "No humanoid", "error"
			end
			hum.Health = 0
			return "Reset"
		end, { kind = "run", title = "Reset Character", button = "Reset" })

		-- Utility
		addCmd({ "rejoin", "rj" }, "rejoin", "Rejoin this server", "Utility", function()
			task.spawn(function()
				local ok, err = pcall(function()
					if #Players:GetPlayers() <= 1 then
						lp:Kick("\nRejoining...")
						task.wait()
						TeleportService:Teleport(game.PlaceId, lp)
					else
						TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, lp)
					end
				end)
				if not ok then
					notify("Rejoin", string.sub(tostring(err), 1, 80), "error")
				end
			end)
			return "Rejoining..."
		end, {
			kind = "run",
			title = "Rejoin Server",
			button = "Rejoin",
			confirm = { title = "Rejoin server?", text = "You will leave and rejoin this server." },
		})
		addCmd({ "cmds", "commands" }, "cmds", "Open the command list", "Utility", function()
			task.defer(function()
				adminRef.show(false)
			end)
		end, { hidden = true })
		addCmd({ "disableall", "stopall", "unload" }, "disableall", "Turn every admin effect off", "Utility", function()
			task.defer(function()
				for _, off in ipairs(offs) do
					pcall(off)
				end
				Workspace.Gravity = DEFAULT_GRAVITY
				ui.refresh()
			end)
			return "Every effect is off", "success"
		end, {
			kind = "run",
			title = "Disable All",
			button = "Stop",
			confirm = { title = "Disable everything?", text = "Fly, noclip, ESP and every loop turn off." },
		})


		-- ===== command bar = V5's own instant prompt =====
		local function openCmdBar(prefill)
			if type(openInstantCode) ~= "function" then
				return
			end
			openInstantCode({
				title = "Arceus Admin",
				placeholder = "Type a command...",
				text = prefill or "",
				onSubmit = function(text)
					runLine(text)
				end,
			})
		end

		-- ===== the page (Executor tab) =====
		local adminPage = new("Frame", {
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
			Parent = adminPage,
		})
		label({
			Name = "Configure",
			Text = "Universal admin",
			FontFace = FONT.Description,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTransparency = 0.25,
			Position = UDim2.fromScale(0.03, 0.14),
			Size = UDim2.fromScale(0.3, 0.24),
			Parent = header,
		})
		local titleLabel = label({
			Name = "Title",
			Text = "All Commands",
			FontFace = FONT.Black,
			TextXAlignment = Enum.TextXAlignment.Left,
			Position = UDim2.fromScale(0.03, 0.42),
			Size = UDim2.fromScale(0.4, 0.38),
			Parent = header,
		})

		local PILL_W, PILL_H = 0.46, 0.6
		local pillGlow = new("ImageLabel", {
			Name = "PromptGlow",
			Image = A.AIPromptGlow,
			ImageTransparency = 0.3,
			ScaleType = Enum.ScaleType.Stretch,
			AnchorPoint = Vector2.new(0.5, 0),
			Size = UDim2.fromScale(PILL_W * 1.96, PILL_H * 4),
			Position = UDim2.fromScale(0.97 - PILL_W / 2, (0.5 - PILL_H / 2) - (PILL_H * 4 - PILL_H) / 3),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = 1,
			Parent = header,
		})
		local pill = new("TextButton", {
			Name = "CommandBar",
			Text = "",
			AutoButtonColor = false,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(0.97, 0.5),
			Size = UDim2.fromScale(PILL_W, PILL_H),
			BackgroundColor3 = WHITE,
			BackgroundTransparency = 0.8,
			BorderSizePixel = 0,
			ZIndex = 2,
			Parent = header,
		}, { corner(0.5) })
		pressFx(pill)
		local pillText = label({
			Name = "Hint",
			Text = "Type a command...",
			FontFace = FONT.Title,
			TextTransparency = 0.1,
			TextXAlignment = Enum.TextXAlignment.Left,
			Position = UDim2.fromScale(0.07, 0.22),
			Size = UDim2.fromScale(0.65, 0.56),
			ZIndex = 3,
			Parent = pill,
		})
		new("UITextSizeConstraint", { MaxTextSize = 20, MinTextSize = 6, Parent = pillText })
		local keyChip = new("Frame", {
			Name = "KeyChip",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(0.96, 0.5),
			Size = UDim2.fromScale(0.5, 0.66),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = 0.5,
			BorderSizePixel = 0,
			ZIndex = 3,
			Parent = pill,
		}, { corner(0.3), ratio(1) })
		label({
			Name = "Key",
			Text = ";",
			FontFace = FONT.Black,
			TextTransparency = 0.15,
			Size = UDim2.fromScale(1, 1),
			ZIndex = 4,
			Parent = keyChip,
		})
		pill.Activated:Connect(function()
			openCmdBar("")
		end)

		-- filter row (V5 Popular / Newest style: dim text, bold white + glow dot when selected)
		local FILTERS = { "All", "Movement", "Player", "Utility" }
		local selected = "All"
		local filterRow = new("Frame", {
			Name = "Filters",
			Position = UDim2.fromScale(0.03, 0.295),
			Size = UDim2.fromScale(0.72, 0.055),
			BackgroundTransparency = 1,
			Parent = adminPage,
		}, {
			new("UIListLayout", {
				FillDirection = Enum.FillDirection.Horizontal,
				VerticalAlignment = Enum.VerticalAlignment.Center,
				SortOrder = Enum.SortOrder.LayoutOrder,
				Padding = UDim.new(0.015, 0),
			}),
		})
		local filterButtons = {}

		local list = new("ScrollingFrame", {
			Name = "List",
			Position = UDim2.fromScale(0, 0.37),
			Size = UDim2.fromScale(1, 0.6),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ClipsDescendants = true,
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ScrollBarThickness = 3,
			Parent = adminPage,
		}, {
			new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }),
			new("UIPadding", {
				PaddingLeft = UDim.new(0.03, 0),
				PaddingRight = UDim.new(0.03, 0),
				PaddingBottom = UDim.new(0, 12),
			}),
		})
		tint(list, "ScrollBarImageColor3", "bright")

		local editorButton = makeButton(adminPage, "Editor", UDim2.fromScale(0.97, 0.322), UDim2.fromScale(0.15, 0.05), function()
			adminRef.toggleMode()
		end)

		-- rows
		local rows, rowH = {}, 40
		local function splitArgs(text)
			local args = {}
			for word in string.gmatch(text, "%S+") do
				args[#args + 1] = word
			end
			return args
		end

		local function buildRow(i, c)
			local spec = c.ui or {}
			local kind = spec.kind or "run"
			local row = new("Frame", {
				Name = "Row_" .. c.names[1],
				Size = UDim2.new(1, 0, 0, rowH),
				BackgroundColor3 = Color3.new(0, 0, 0),
				BackgroundTransparency = 0.7,
				BorderSizePixel = 0,
				LayoutOrder = i,
				Parent = list,
			}, { corner(0.22) })
			local t = label({
				Name = "Title",
				Text = spec.title or c.names[1],
				FontFace = FONT.Body,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextYAlignment = Enum.TextYAlignment.Bottom,
				Position = UDim2.fromScale(0.024, 0.16),
				Size = UDim2.fromScale(0.5, 0.36),
				Parent = row,
			})
			local d = label({
				Name = "Description",
				Text = c.desc,
				FontFace = FONT.Description,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextYAlignment = Enum.TextYAlignment.Top,
				TextTransparency = 0.5,
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.fromScale(0.024, 0.85),
				Size = UDim2.fromScale(0.52, 0.25),
				Parent = row,
			})
			for _, x in ipairs({ t, d }) do
				new("UITextSizeConstraint", { MaxTextSize = 20, MinTextSize = 5, Parent = x })
			end

			local entry = { row = row, cmd = c }
			if kind == "toggle" then
				local last = spec.get() and true or false
				local look = makeSwitch(row, UDim2.fromScale(0.979, 0.5), UDim2.fromScale(0.15, 0.606), spec.get, function(on)
					local act = on and spec.on or spec.off
					if type(act) == "function" then
						act()
					else
						runLine(act)
					end
				end)
				entry.refresh = function()
					local now = spec.get() and true or false
					if now ~= last then
						last = now
						look(true)
					end
				end
			elseif kind == "step" then
				local stepper = makeStepper(row, {
					value = spec.cur and spec.cur() or spec.def,
					min = spec.min,
					max = spec.max,
					step = spec.step,
					onChange = function(v)
						execute(c, { fmt(v) }, true)
					end,
				})
				entry.refresh = function()
					local v = spec.cur and spec.cur()
					if v then
						stepper.sync(v)
					end
				end
				if c.names[1] == "flyspeed" then
					ui.flySpeedListeners[#ui.flySpeedListeners + 1] = function(v)
						stepper.sync(v)
					end
				end
			elseif kind == "input" then
				local input = makeInput(row, spec.placeholder or "player", 0.83, 0.25)
				local function go()
					execute(c, splitArgs(input.Text), false)
				end
				makeButton(row, spec.button or "Go", UDim2.fromScale(0.9716, 0.5), UDim2.fromScale(0.127, 0.485), go)
				input.FocusLost:Connect(function(enter)
					if enter then
						go()
					end
				end)
			else
				makeButton(row, spec.button or "Run", UDim2.fromScale(0.9716, 0.5), UDim2.fromScale(0.127, 0.485), function()
					if spec.confirm then
						confirmAction(spec.confirm.title, spec.confirm.text, function()
							execute(c, {}, false)
						end)
					else
						execute(c, {}, false)
					end
				end)
			end
			rows[#rows + 1] = entry
		end
		for i, c in ipairs(Commands) do
			if not (c.ui and c.ui.hidden) then
				buildRow(i, c)
			end
		end

		ui.refresh = function()
			for _, r in ipairs(rows) do
				if r.refresh then
					pcall(r.refresh)
				end
			end
		end

		local function applyLayout()
			local h = list.AbsoluteSize.Y
			if h <= 0 then
				return
			end
			rowH = math.max(30, math.floor(h * 0.235))
			for _, r in ipairs(rows) do
				r.row.Size = UDim2.new(1, 0, 0, rowH)
			end
		end
		list:GetPropertyChangedSignal("AbsoluteSize"):Connect(applyLayout)
		applyLayout()

		local function filter()
			for _, r in ipairs(rows) do
				r.row.Visible = selected == "All" or r.cmd.cat == selected
			end
			titleLabel.Text = selected == "All" and "All Commands" or selected
			list.CanvasPosition = Vector2.zero
		end

		for i, name in ipairs(FILTERS) do
			local button = new("TextButton", {
				Name = "Filter_" .. name,
				Text = name,
				FontFace = i == 1 and FONT.Title or FONT.Body,
				TextColor3 = i == 1 and WHITE or DIM_TEXT,
				TextScaled = true,
				AutoButtonColor = false,
				Size = UDim2.fromScale(0.22, 1),
				BackgroundTransparency = 1,
				LayoutOrder = i,
				Parent = filterRow,
			}, {
				new("UIPadding", { PaddingTop = UDim.new(0.2, 0), PaddingBottom = UDim.new(0.2, 0) }),
			})
			local dot = new("ImageLabel", {
				Name = "Dot",
				Image = A.Glow,
				ImageTransparency = i == 1 and 0.2 or 1,
				ScaleType = Enum.ScaleType.Fit,
				AnchorPoint = CENTER,
				Position = UDim2.fromScale(0.5, 0.95),
				Size = UDim2.fromScale(0.5, 1.5),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Parent = button,
			}, { ratio(1) })
			tint(dot, "ImageColor3", "bright")
			filterButtons[name] = { button = button, dot = dot }
			button.Activated:Connect(function()
				if selected == name then
					return
				end
				selected = name
				for key, f in pairs(filterButtons) do
					local on = key == name
					f.button.FontFace = on and FONT.Title or FONT.Body
					tween(f.button, 0.2, { TextColor3 = on and WHITE or DIM_TEXT })
					tween(f.dot, 0.25, { ImageTransparency = on and 0.2 or 1 })
				end
				filter()
				list.Position = UDim2.fromScale(0, 0.395)
				tween(list, 0.35, { Position = UDim2.fromScale(0, 0.37) }, Enum.EasingStyle.Quint)
			end)
		end
		filter()

		-- prompt glow breathes only while the page is on screen
		local glowLoop
		local function stopGlow()
			if glowLoop then
				glowLoop:Cancel()
				glowLoop = nil
			end
		end
		local function startGlow()
			stopGlow()
			pillGlow.ImageTransparency = 0.15
			glowLoop = TweenService:Create(pillGlow, TweenInfo.new(1.5, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { ImageTransparency = 0.55 })
			glowLoop:Play()
		end
		adminPage:GetPropertyChangedSignal("Visible"):Connect(function()
			if adminPage.Visible then
				startGlow()
			else
				stopGlow()
			end
		end)

		-- ===== fly pad (V5 hub fly page as a floating panel) =====
		do
			local pad = new("Frame", {
				Name = "AdminFlyPad",
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.fromScale(0.985, 0.62),
				Size = UDim2.fromScale(0.28, 0.4),
				BackgroundColor3 = PANEL_COLOR,
				BackgroundTransparency = 0.35,
				BorderSizePixel = 0,
				Visible = false,
				ZIndex = 90,
				Parent = gui,
			}, {
				corner(0.12),
				ratio(1.2),
				new("UISizeConstraint", { MinSize = Vector2.new(200, 167), MaxSize = Vector2.new(280, 233) }),
				new("UIGradient", { Color = GLASS_GRADIENT }),
				rim(Color3.fromRGB(70, 20, 20), 0.012, 1, 2),
				new("UIScale", { Name = "Pop", Scale = 0 }),
			})
			local padTitle = label({
				Name = "FlyTitle",
				Text = "Fly",
				FontFace = FONT.Black,
				TextXAlignment = Enum.TextXAlignment.Left,
				Position = UDim2.fromScale(0.07, 0.05),
				Size = UDim2.fromScale(0.4, 0.17),
				ZIndex = 92,
				Parent = pad,
			})
			new("UIGradient", { Color = TITLE_COLORS, Rotation = 210, Parent = padTitle })
			label({
				Name = "FlySub",
				Text = "Universal fly",
				FontFace = FONT.Description,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTransparency = 0.5,
				Position = UDim2.fromScale(0.07, 0.205),
				Size = UDim2.fromScale(0.4, 0.07),
				ZIndex = 92,
				Parent = pad,
			})

			-- drag by the header strip (sits under the switch)
			local handle = new("TextButton", {
				Name = "DragHandle",
				Text = "",
				AutoButtonColor = false,
				BackgroundTransparency = 1,
				Size = UDim2.fromScale(1, 0.3),
				ZIndex = 91,
				Parent = pad,
			})
			local press
			handle.InputBegan:Connect(function(input)
				if not isTap(input) or press then
					return
				end
				press = {
					input = input,
					start = Vector2.new(input.Position.X, input.Position.Y),
					origin = Vector2.new(pad.Position.X.Scale, pad.Position.Y.Scale),
				}
			end)
			keep(UserInputService.InputChanged:Connect(function(input)
				local p = press
				if not p or not (input == p.input or input.UserInputType == Enum.UserInputType.MouseMovement) then
					return
				end
				local dlt = Vector2.new(input.Position.X, input.Position.Y) - p.start
				local s = gui.AbsoluteSize
				pad.Position = UDim2.fromScale(
					math.clamp(p.origin.X + dlt.X / math.max(s.X, 1), 0.14, 0.99),
					math.clamp(p.origin.Y + dlt.Y / math.max(s.Y, 1), 0.18, 0.82)
				)
			end))
			keep(UserInputService.InputEnded:Connect(function(input)
				local p = press
				if p and (input == p.input or (p.input.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseButton1)) then
					press = nil
				end
			end))

			local look = makeSwitch(pad, UDim2.fromScale(0.93, 0.14), UDim2.fromScale(0.3, 0.17), function()
				return Fly.on
			end, function(on)
				runLine(on and "fly" or "unfly")
			end)
			for _, ch in ipairs(pad:GetChildren()) do
				if ch.Name == "Toggle" then
					ch.ZIndex = 95
					for _, k in ipairs(ch:GetChildren()) do
						if k:IsA("GuiObject") then
							k.ZIndex = 96
						end
					end
				end
			end

			local line = new("Frame", {
				Name = "TitleLine",
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.fromScale(0.07, 0.31),
				Size = UDim2.new(0.86, 0, 0, 2),
				BorderSizePixel = 0,
				ZIndex = 92,
				Parent = pad,
			})
			tint(line, "BackgroundColor3", "line")

			local function hold(button, key)
				button.InputBegan:Connect(function(input)
					if isTap(input) and not Fly[key] then
						Fly[key] = true
						local c
						c = input:GetPropertyChangedSignal("UserInputState"):Connect(function()
							if input.UserInputState == Enum.UserInputState.End or input.UserInputState == Enum.UserInputState.Cancel then
								c:Disconnect()
								Fly[key] = false
							end
						end)
					end
				end)
				button.InputEnded:Connect(function(input)
					if isTap(input) then
						Fly[key] = false
					end
				end)
			end
			local up = makeButton(pad, "UP", UDim2.fromScale(0.475, 0.5), UDim2.fromScale(0.405, 0.27))
			local down = makeButton(pad, "DOWN", UDim2.fromScale(0.93, 0.5), UDim2.fromScale(0.405, 0.27))
			up.ZIndex, down.ZIndex = 93, 93
			hold(up, "up")
			hold(down, "down")

			local speedRow = new("Frame", {
				Name = "SpeedRow",
				Position = UDim2.fromScale(0.07, 0.68),
				Size = UDim2.fromScale(0.86, 0.26),
				BackgroundColor3 = Color3.new(0, 0, 0),
				BackgroundTransparency = 0.7,
				BorderSizePixel = 0,
				ZIndex = 92,
				Parent = pad,
			}, { corner(0.22) })
			label({
				Name = "SpeedLabel",
				Text = "Speed",
				FontFace = FONT.Body,
				TextXAlignment = Enum.TextXAlignment.Left,
				Position = UDim2.fromScale(0.05, 0.22),
				Size = UDim2.fromScale(0.34, 0.56),
				ZIndex = 93,
				Parent = speedRow,
			})
			local stepper = makeStepper(speedRow, {
				value = Fly.speed,
				min = 0.1,
				max = 100,
				step = 0.5,
				sq = 0.62,
				minusX = 0.588,
				boxX = 0.698,
				boxW = 0.19,
				rightX = 0.965,
				onChange = function(v)
					setFlySpeed(v)
				end,
			})
			ui.flySpeedListeners[#ui.flySpeedListeners + 1] = function(v)
				stepper.sync(v)
			end

			flyUI.show = function()
				stepper.sync(Fly.speed)
				look(false)
				pad.Visible = true
				tween(pad.Pop, 0.45, { Scale = 1 }, Enum.EasingStyle.Back)
			end
			flyUI.hide = function()
				if not pad.Visible then
					return
				end
				tween(pad.Pop, 0.2, { Scale = 0 }, Enum.EasingStyle.Back, Enum.EasingDirection.In).Completed:Once(function()
					if not Fly.on then
						pad.Visible = false
					end
				end)
			end
			offs[#offs + 1] = function()
				pad.Visible = false
			end
		end

		-- ===== wiring into the V5 window =====
		function adminRef.toggleMode()
			local ex = Theme.ExecutorPage
			if not ex then
				return
			end
			if adminPage.Visible then
				adminRef.on = false
				adminPage.Visible = false
				ex.Visible = true
			elseif ex.Visible then
				adminRef.on = true
				ex.Visible = false
				adminPage.Visible = true
				ui.refresh()
			end
		end
		function adminRef.show(openBar)
			if not isAlive() then
				return
			end
			local wasHidden = windowState == "hidden"
			adminRef.on = true
			local ex = Theme.ExecutorPage
			if ex and ex.Visible then
				adminRef.toggleMode()
			end
			if wasHidden then
				openWindow("Executor")
			end
			callHook("OnTab", "Executor")
			if openBar then
				task.delay(wasHidden and 0.7 or 0.15, function()
					if isAlive() then
						openCmdBar("")
					end
				end)
			end
		end
		adminRef.page = adminPage
		adminRef.pieces = { header, filterRow, list }
		adminRef.onShow = function()
			ui.refresh()
		end
		Theme.Admin = adminRef

		keep(UserInputService.InputBegan:Connect(function(input, processed)
			if processed or input.KeyCode ~= OPEN_KEY or not isAlive() then
				return
			end
			adminRef.show(true)
		end))

		local function stopAll()
			if not adminAlive then
				return
			end
			adminAlive = false
			for _, off in ipairs(offs) do
				pcall(off)
			end
			Workspace.Gravity = DEFAULT_GRAVITY
			for _, c in ipairs(conns) do
				pcall(function()
					c:Disconnect()
				end)
			end
			table.clear(conns)
			if Theme.Admin == adminRef then
				Theme.Admin = nil
			end
		end
		gui.Destroying:Once(stopAll)
	end

	local okAdmin, errAdmin = pcall(buildAdminPage)
	if not okAdmin then
		logWarn(
			"The Admin page could not be built: " .. tostring(errAdmin),
			"a part of the UI it uses changed",
			"the other pages keep working - the Executor tab shows the editor instead"
		)
	end
end

do
	local function buildEditorPage()
		local START_TAB = "Home"
		local EDIT_ICON_SOURCE = "rbxassetid://103207032755758"
		local EDIT_ICON = EDIT_ICON_SOURCE
		local EDIT_STROKE = 0.15
		local EDIT_DRAWN_SIZE = 0.68
		local EDIT_ICON_SIZE = 0.8

		local AI_ORB = 0.235
		local AI_GLOW = ORB_GLOW_SIZE

		local WHITE = Color3.new(1, 1, 1)
		local CENTER = Vector2.new(0.5, 0.5)
		local STAR_YELLOW = Color3.fromRGB(253, 196, 27)
		local CONSOLE_GREEN = Color3.fromRGB(0, 255, 0)
		local ROW_SELECTED_TRANSPARENCY = 0.35
		local AUTO_HOLD_TIME = 0.45
		local AUTO_GREEN = Color3.fromRGB(30, 201, 151)
		local PAGE_SLIDE = 0.06
		local FX = { busy = false }

		local MONO = Font.new("rbxasset://fonts/families/Inconsolata.json", Enum.FontWeight.Regular, Enum.FontStyle.Normal)

		local COLORS = {
			Code = Color3.fromRGB(226, 226, 226),
			Lines = Color3.fromRGB(150, 150, 150),
			Keyword = Color3.fromRGB(255, 95, 125),
			Builtin = Color3.fromRGB(150, 236, 214),
			String = Color3.fromRGB(240, 110, 135),
			Bracket = Color3.fromRGB(232, 100, 125),
			Number = Color3.fromRGB(255, 184, 108),
			Comment = Color3.fromRGB(105, 105, 105),
			Func = Color3.fromRGB(120, 190, 255),
			Prop = Color3.fromRGB(165, 200, 255),
			Operator = Color3.fromRGB(255, 150, 100),
			Type = Color3.fromRGB(190, 160, 255),
		}

		local CATEGORIES = {
			{ key = "files", label = "Files", title = "Files", icon = A.FilesIcon, tint = Color3.fromRGB(78, 172, 252), pill = Color3.fromRGB(30, 62, 95), text = Color3.fromRGB(88, 178, 255) },
			{ key = "star", label = "Favs", title = "Favourites", icon = A.StarIcon, tint = STAR_YELLOW, pill = Color3.fromRGB(91, 71, 10), text = STAR_YELLOW },
			{ key = "run", label = "Auto", title = "Auto-Execute", icon = A.RunIcon, tint = nil, pill = Color3.fromRGB(11, 72, 54), text = Color3.fromRGB(30, 201, 151) },
		}

		local items = {
			{ name = "Script n.1", source = 'print("Hello")', fav = false, autorun = false },
			{ name = "Script n.2", source = 'print("Lol")', fav = false, autorun = false },
			{ name = "Script n.3", source = "", fav = false, autorun = false },
		}
		local nextNumber = 3
		local selected = nil

		do
			local CREDIT_NAME = "Credit Owner"
			local CREDIT_FILE = "ArcyScripts/" .. CREDIT_NAME .. ".lua"
			local BLOB = "048a6ef05c020b19c47f8639751402550cb43ab628531b28309747e73248113a3922a27deb36702817fc3b9c0e92f6a4959071c37eaca8acdaa51f8575d3b5edc0f105ba03ae2d68404fe732e51c9defa6e4e016c371acda91adff02c066a2cc91b5fa0cf85991f8a082bbab5a8b793c5c7f4850bc25a86652102f6a9b4af07d0b06326fc844c1048be6b58c8c0a8c4ed7b798b7a24cda71f69fd3ffe6049726aed9d5e8e91bf72b9643755c648432ca099ae0ba868c78f153d1a4f3868777ac0fdf8eee80ebbc0a922cbcf3b8cb2ddd78fc2640132b679e57f7761e4e7d219343fd6b481d003ed72e8f31a1e2839478c407a6294b0927249d5fed3b23"
			local CHECK = 3150117317
			local COUNT = 253
			local KEY = "megacatcreators"
			local function xor(a, b)
				if bit32 and bit32.bxor then
					return bit32.bxor(a, b)
				end
				local r, bitv = 0, 1
				while a > 0 or b > 0 do
					local x, y = a % 2, b % 2
					if x ~= y then
						r = r + bitv
					end
					a, b, bitv = math.floor(a / 2), math.floor(b / 2), bitv * 2
				end
				return r
			end
			local function keyAt(i)
				return (string.byte(KEY, (i - 1) % #KEY + 1) + i * 31) % 256
			end
			local function hash(str)
				local x = 5381
				for i = 1, #str do
					x = (x * 131 + string.byte(str, i)) % 4294967291
				end
				return x
			end
			local function decode()
				local out, prev = {}, 0xA5
				local n = math.floor(#BLOB / 2)
				for i = 1, n do
					local c = tonumber(string.sub(BLOB, i * 2 - 1, i * 2), 16)
					if not c then
						return nil
					end
					out[i] = string.char(xor(xor(c, keyAt(i)), prev))
					prev = c
				end
				local text = table.concat(out)
				if #text ~= COUNT or hash(CREDIT_NAME .. "\0" .. text) ~= CHECK then
					return nil
				end
				return text
			end
			local function creditStop()
				warn("[Arcy] The Credit Owner data was changed. This copy is not the original made by megacatcreators, so it will not load.")
				pcall(function()
					gui:Destroy()
				end)
			end
			if not decode() then
				creditStop()
				error("Credit Owner data was changed", 0)
			end

			local writtenOnce = false
			local function ensureFile()
				local okAll, wrote = pcall(function()
					if not writefile then
						return false
					end
					local text = decode()
					if not text then
						return false
					end
					if not (isfile and readfile) then
						if writtenOnce then
							return false
						end
						writtenOnce = true
					elseif isfile(CREDIT_FILE) then
						local function plain(str)
							return (string.gsub(string.gsub(tostring(str), "\r\n", "\n"), "%s+$", ""))
						end
						local okR, current = pcall(readfile, CREDIT_FILE)
						if okR and plain(current) == plain(text) then
							return false
						end
					end
					if makefolder and isfolder and not isfolder("ArcyScripts") then
						makefolder("ArcyScripts")
					end
					writefile(CREDIT_FILE, text)
					return true
				end)
				return okAll and wrote == true
			end
			task.spawn(function()
				ensureFile()
				while alive do
					task.wait(2)
					if not alive then
						return
					end
					if not pcall(function()
						if not decode() then
							error("changed", 0)
						end
					end) then
						creditStop()
						return
					end
					ensureFile()
				end
			end)
		end

		do
			local HttpService = game:GetService("HttpService")
			local okR, raw = pcall(function()
				if isfile and readfile and isfile("ArcyScripts/_state.json") then
					return readfile("ArcyScripts/_state.json")
				end
			end)
			if okR and type(raw) == "string" and raw ~= "" then
				local okJ, data = pcall(function()
					return HttpService:JSONDecode(raw)
				end)
				if okJ and type(data) == "table" and type(data.items) == "table" then
					local loaded = {}
					for _, it in ipairs(data.items) do
						if type(it) == "table" and type(it.name) == "string" then
							loaded[#loaded + 1] = {
								name = it.name,
								source = type(it.source) == "string" and it.source or "",
								fav = it.fav == true,
								autorun = it.autorun == true,
							}
						end
					end
					if #loaded > 0 then
						items = loaded
						nextNumber = math.max(3, tonumber(data.nextNumber) or 3)
					end
				end
			end
			local function snapshot()
				local list = {}
				for _, it in ipairs(items) do
					list[#list + 1] = { name = it.name, source = it.source or "", fav = it.fav == true, autorun = it.autorun == true }
				end
				return HttpService:JSONEncode({ items = list, nextNumber = nextNumber })
			end
			task.spawn(function()
				local okS, last = pcall(snapshot)
				local sigN, sigNext, sigName, sigSource, sigFav, sigAuto = -1, -1, {}, {}, {}, {}
				local function isDirty()
					if sigN ~= #items or sigNext ~= nextNumber then
						return true
					end
					for i, it in ipairs(items) do
						if sigName[i] ~= it.name or sigSource[i] ~= (it.source or "") or sigFav[i] ~= (it.fav == true) or sigAuto[i] ~= (it.autorun == true) then
							return true
						end
					end
					return false
				end
				local function rememberSig()
					sigN, sigNext = #items, nextNumber
					table.clear(sigName)
					table.clear(sigSource)
					table.clear(sigFav)
					table.clear(sigAuto)
					for i, it in ipairs(items) do
						sigName[i], sigSource[i], sigFav[i], sigAuto[i] = it.name, it.source or "", it.fav == true, it.autorun == true
					end
				end
				rememberSig()
				while alive do
					task.wait(windowState == "hidden" and 5 or 2)
					if isDirty() then
						rememberSig()
						local ok2, json = pcall(snapshot)
						if ok2 and json ~= last then
							last = json
							Sys.writeState(json)
						end
					end
				end
			end)
		end

		local category = "files"
		local loading = false

		local refreshList, selectItem, highlightRows, neighbourOf, removeRow, toggleAuto
		local lastPick = {}
		local addScript, favouriteSelected, deleteSelected
		local starImage
		local rowOf = {}

		function FX.play(inst, time, goal, style, dir, delay)
			local tw = TweenService:Create(
				inst,
				TweenInfo.new(time, style or Enum.EasingStyle.Quint, dir or Enum.EasingDirection.Out, 0, false, delay or 0),
				goal
			)
			tw:Play()
			return tw
		end

		function FX.glow(parent, name, size, z)
			local holder = new("Frame", {
				Name = name,
				AnchorPoint = CENTER,
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(size, size),
				BackgroundTransparency = 1,
				ZIndex = z,
				Parent = parent,
			}, { new("UIScale", { Name = "Grow" }) })
			local layers = {}
			for i = 1, 9 do
				local s = 1 - (i - 1) * 0.09
				layers[i] = new("Frame", {
					Name = "Layer" .. i,
					AnchorPoint = CENTER,
					Position = UDim2.fromScale(0.5, 0.5),
					Size = UDim2.fromScale(s, s),
					BackgroundColor3 = WHITE,
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					ZIndex = z,
					Parent = holder,
				}, { corner(0.5) })
			end
			return { holder = holder, layers = layers, token = 0 }
		end

		function FX.setGlow(g, color, strength)
			local transparency = 1 - math.clamp(strength, 0, 1) * 0.07
			for _, layer in ipairs(g.layers) do
				if color then
					layer.BackgroundColor3 = color
				end
				layer.BackgroundTransparency = transparency
			end
		end

		function FX.burst(g, color, peak)
			g.token = g.token + 1
			local mine = g.token
			local grow = g.holder:FindFirstChild("Grow")
			if grow then
				grow.Scale = 0.75
				FX.play(grow, 0.45, { Scale = 1 })
			end
			local value = Instance.new("NumberValue")
			value.Value = peak or 0.6
			FX.setGlow(g, color, value.Value)
			local conn = value.Changed:Connect(function(v)
				if g.token == mine then
					FX.setGlow(g, nil, v)
				end
			end)
			FX.play(value, 0.65, { Value = 0 }, Enum.EasingStyle.Quad).Completed:Once(function()
				conn:Disconnect()
				value:Destroy()
				if g.token == mine then
					FX.setGlow(g, nil, 0)
				end
			end)
		end

		function FX.shake(inst, base, power)
			task.spawn(function()
				for i = 1, 5 do
					if not alive then
						return
					end
					local push = power * (1 - (i - 1) / 5) * ((i % 2 == 0) and 1 or -1)
					local goal = { Position = UDim2.new(base.X.Scale, base.X.Offset + push, base.Y.Scale, base.Y.Offset) }
					FX.play(inst, 0.05, goal, Enum.EasingStyle.Sine).Completed:Wait()
				end
				FX.play(inst, 0.06, { Position = base }, Enum.EasingStyle.Sine)
			end)
		end

		function FX.wiggle(inst)
			task.spawn(function()
				for _, angle in ipairs({ -16, 14, -9, 6, 0 }) do
					if not alive then
						return
					end
					FX.play(inst, 0.06, { Rotation = angle }, Enum.EasingStyle.Sine).Completed:Wait()
				end
			end)
		end

		local page = new("Frame", {
			Name = "Executor",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Visible = false,
			Parent = content,
		})
		Theme.ExecutorPage = page

		local editor = new("Frame", {
			Name = "Editor",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0.03, 0.95),
			Size = UDim2.fromScale(0.65, 0.8),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = 0.2,
			BorderSizePixel = 0,
			ClipsDescendants = false,
			Parent = page,
		}, { corner(0.05) })

		local files = new("Frame", {
			Name = "Files",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0.702, 0.95),
			Size = UDim2.fromScale(0.27, 0.8),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = 0.2,
			BorderSizePixel = 0,
			ClipsDescendants = true,
			Parent = page,
		}, { corner(0.08) })

		local EDITOR_TEXT_SIZE = math.clamp(math.floor((tonumber(Theme.prefs.EditorTextSize) or Theme.TEXT_SIZE.Default) + 0.5), Theme.TEXT_SIZE.Min, Theme.TEXT_SIZE.Max)
		local CODE_X = 42
		local codeScroll = new("ScrollingFrame", {
			Name = "CodeScroll",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 0,
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.XY,
			ScrollingDirection = Enum.ScrollingDirection.XY,
			ZIndex = 1,
			Parent = editor,
		})

		local lineNums = new("TextLabel", {
			Name = "LineNumbers",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Text = "1",
			FontFace = MONO,
			TextSize = EDITOR_TEXT_SIZE,
			TextColor3 = COLORS.Lines,
			TextXAlignment = Enum.TextXAlignment.Right,
			TextYAlignment = Enum.TextYAlignment.Top,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromOffset(28, 0),
			Position = UDim2.fromOffset(8, 10),
			ZIndex = 1,
			Parent = codeScroll,
		})

		local codeView = new("TextLabel", {
			Name = "CodeView",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Text = "",
			RichText = true,
			FontFace = MONO,
			TextSize = EDITOR_TEXT_SIZE,
			TextColor3 = COLORS.Code,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextWrapped = false,
			AutomaticSize = Enum.AutomaticSize.XY,
			Size = UDim2.fromOffset(300, 200),
			Position = UDim2.fromOffset(CODE_X, 10),
			ZIndex = 2,
			Parent = codeScroll,
		})

		local codeBox = new("TextBox", {
			Name = "Code",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Text = "",
			PlaceholderText = "",
			FontFace = MONO,
			TextSize = EDITOR_TEXT_SIZE,
			TextColor3 = COLORS.Code,
			TextTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextWrapped = false,
			MultiLine = true,
			ClearTextOnFocus = false,
			AutomaticSize = Enum.AutomaticSize.XY,
			Size = UDim2.fromOffset(300, 200),
			Position = UDim2.fromOffset(CODE_X, 10),
			ZIndex = 3,
			Parent = codeScroll,
		})
		for _, codeText in ipairs({ lineNums, codeView, codeBox }) do
			codeText:SetAttribute("NoTextScale", true)
		end

		new("Frame", {
			Name = "BottomShade",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.fromScale(1, 0.35),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BorderSizePixel = 0,
			Active = false,
			ZIndex = 4,
			Parent = editor,
		}, {
			corner(0.15),
			new("UIGradient", {
				Rotation = -90,
				Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0),
					NumberSequenceKeypoint.new(0.65, 0.1),
					NumberSequenceKeypoint.new(1, 1),
				}),
			}),
		})

		local KEYWORDS, BUILTINS = {}, {}
		for word in ("and break do else elseif end false for function if in local nil not or repeat return then true until while"):gmatch("[%w_]+") do
			KEYWORDS[word] = true
		end
		for word in ("print warn error assert pcall xpcall require tostring tonumber type typeof pairs ipairs next select unpack rawget rawset rawequal setmetatable getmetatable game workspace script task wait spawn delay tick time self shared Instance Vector2 Vector3 CFrame Color3 UDim UDim2 Enum Font Rect Ray BrickColor TweenInfo NumberRange NumberSequence ColorSequence Random math string table os debug coroutine utf8 bit32 buffer vector number boolean any unknown never thread newproxy collectgarbage gcinfo rawlen _G _VERSION loadstring getgenv getrenv getfenv setfenv"):gmatch("[%w_]+") do
			BUILTINS[word] = true
		end

		local HEX = {}
		for key, color in pairs(COLORS) do
			HEX[key] = string.format("%02X%02X%02X", math.floor(color.R * 255 + 0.5), math.floor(color.G * 255 + 0.5), math.floor(color.B * 255 + 0.5))
		end

		local function esc(s)
			s = s:gsub("&", "&amp;")
			s = s:gsub("<", "&lt;")
			s = s:gsub(">", "&gt;")
			return s
		end

		local MAX_HIGHLIGHT = 300000

		local scanLine
		scanLine = function(line, state)
			local len = #line
			local out, outN = {}, 0
			local curKey, buf, bufN = nil, {}, 0
			local function flush()
				if bufN == 0 then
					return
				end
				local text = esc(table.concat(buf, "", 1, bufN))
				outN = outN + 1
				out[outN] = curKey and ('<font color="#' .. HEX[curKey] .. '">' .. text .. "</font>") or text
				bufN = 0
			end
			local function push(key, s)
				if s == "" then
					return
				end
				if key ~= curKey then
					flush()
					curKey = key
				end
				bufN = bufN + 1
				buf[bufN] = s
			end
			local function raw(html)
				flush()
				outN = outN + 1
				out[outN] = html
				curKey = nil
			end

			local function backtick(from, segStart)
				local j = from
				while j <= len do
					local ch = line:sub(j, j)
					if ch == "\\" then
						j = j + 2
					elseif ch == "`" then
						push("String", line:sub(segStart, j))
						return j + 1, true
					elseif ch == "{" then
						push("String", line:sub(segStart, j - 1))
						local depth, k = 1, j + 1
						while k <= len do
							local d = line:sub(k, k)
							if d == "{" then
								depth = depth + 1
							elseif d == "}" then
								depth = depth - 1
								if depth == 0 then
									break
								end
							end
							k = k + 1
						end
						push("Bracket", "{")
						if k <= len then
							raw((scanLine(line:sub(j + 1, k - 1), nil)))
							push("Bracket", "}")
							j = k + 1
						else
							raw((scanLine(line:sub(j + 1), nil)))
							j = len + 1
						end
						segStart = j
					else
						j = j + 1
					end
				end
				push("String", line:sub(segStart, len))
				return len + 1, false
			end

			local i = 1
			if state then
				local kind, eq = state:sub(1, 1), state:sub(3)
				if kind == "b" then
					local j, closed = backtick(1, 1)
					i = j
					if closed then
						state = nil
					end
				else
					local _, e = line:find("]" .. eq .. "]", 1, true)
					local j = e and (e + 1) or (len + 1)
					push(kind == "c" and "Comment" or "String", line:sub(1, j - 1))
					i = j
					if e then
						state = nil
					end
				end
			end

			local typeMode, typeDepth, typeDecl = false, 0, false
			local prevSig, prevWord, prevKw = nil, nil, false
			while i <= len do
				local c = line:sub(i, i)
				if c == "-" and line:sub(i + 1, i + 1) == "-" then
					local eq = line:match("^%-%-%[(=*)%[", i)
					local j
					if eq then
						local _, e = line:find("]" .. eq .. "]", i + 4 + #eq, true)
						if e then
							j = e + 1
						else
							j = len + 1
							state = "c:" .. eq
						end
					else
						j = len + 1
					end
					push("Comment", line:sub(i, j - 1))
					i = j
					prevSig, prevWord, prevKw = "c", nil, false
				elseif c == "[" and line:find("^%[=*%[", i) then
					local eq = line:match("^%[(=*)%[", i)
					local _, e = line:find("]" .. eq .. "]", i + 2 + #eq, true)
					local j
					if e then
						j = e + 1
					else
						j = len + 1
						state = "s:" .. eq
					end
					push("String", line:sub(i, j - 1))
					i = j
					prevSig, prevWord, prevKw = "s", nil, false
				elseif c == "`" then
					local j, closed = backtick(i + 1, i)
					i = j
					if not closed then
						state = "b:"
					end
					prevSig, prevWord, prevKw = "s", nil, false
				elseif c == '"' or c == "'" then
					local j = i + 1
					while true do
						local k = line:find("[\\" .. c .. "]", j)
						if not k then
							j = len + 1
							break
						end
						if line:sub(k, k) == "\\" then
							j = k + 2
						else
							j = k + 1
							break
						end
					end
					if j > len + 1 then
						j = len + 1
					end
					push("String", line:sub(i, j - 1))
					i = j
					prevSig, prevWord, prevKw = "s", nil, false
				elseif c:find("%d") or (c == "." and line:find("^%.%d", i)) then
					local num = line:match("^0[xX][%x_]+", i)
						or line:match("^0[bB][01_]+", i)
						or line:match("^%d[%d_]*%.?[%d_]*[eE][%+%-]?%d+", i)
						or line:match("^%d[%d_]*%.?[%d_]*", i)
						or line:match("^%.%d[%d_]*", i)
						or c
					push("Number", num)
					i = i + #num
					prevSig, prevWord, prevKw = "n", nil, false
				elseif c:find("[%a_]") then
					local word = line:match("^[%a_][%w_]*", i)
					local after = line:match("^%s*(.)", i + #word)
					local member = prevSig == "." or prevSig == ":"
					local key = nil
					local kw = false
					if KEYWORDS[word] then
						key, kw = "Keyword", true
					elseif not member and word == "continue" and (after == nil or not after:find("[%(%.=:%[,]")) then
						key, kw = "Keyword", true
					elseif not member and (word == "type" or word == "export" or word == "const") and after and after:find("[%a_]") then
						key, kw = "Keyword", true
					elseif member then
						key = (after == "(" or after == '"' or after == "{" or prevSig == ":") and "Func" or "Prop"
					elseif prevSig == "::" or prevSig == "->" or prevSig == ":t" or (prevKw and prevWord == "type") then
						key = "Type"
					elseif typeMode and after ~= ":" then
						key = "Type"
					elseif prevWord == "function" then
						key = "Func"
					elseif BUILTINS[word] then
						key = "Builtin"
					elseif after == "(" then
						key = "Func"
					end
					if kw and word ~= "nil" and word ~= "true" and word ~= "false" then
						typeMode, typeDepth = false, 0
					end
					if kw and word == "type" then
						typeDecl = true
					end
					push(key, word)
					i = i + #word
					prevSig, prevWord, prevKw = "w", word, kw
				elseif c:find("%s") then
					local ws = line:match("^%s+", i)
					push(curKey, ws)
					i = i + #ws
				elseif c == "@" and line:find("^@[%a_]", i) then
					local at = line:match("^@[%a_][%w_]*", i)
					push("Type", at)
					i = i + #at
					prevSig, prevWord, prevKw = "a", nil, false
				else
					local two = line:sub(i, i + 1)
					if two == ".." then
						local dots = line:match("^%.%.%.?", i)
						push("Operator", dots)
						i = i + #dots
						prevSig, prevWord, prevKw = "o", nil, false
					elseif two == "::" or two == "->" then
						push("Operator", two)
						i = i + 2
						typeMode, typeDepth = true, 0
						prevSig, prevWord, prevKw = two, nil, false
					else
						local key = nil
						if c:find("[%(%)%[%]{}]") then
							key = "Bracket"
						elseif c:find("[%+%-%*/%%%^#=<>~|&%?]") then
							key = "Operator"
						end
						push(key, c)
						i = i + 1
						if typeMode then
							if c == "(" or c == "{" or c == "<" then
								typeDepth = typeDepth + 1
							elseif c == ")" or c == "}" or c == ">" then
								if typeDepth == 0 then
									typeMode = false
								else
									typeDepth = typeDepth - 1
								end
							elseif typeDepth == 0 and (c == "," or c == "=" or c == ";") then
								typeMode = false
							end
						end
						if c == "=" and typeDecl then
							typeDecl, typeMode, typeDepth = false, true, 0
						end
						if c == ":" and line:find("^%s", i) then
							prevSig = ":t"
							if not typeMode then
								typeMode, typeDepth = true, 0
							end
						else
							prevSig = c
						end
						prevWord, prevKw = nil, false
					end
				end
			end
			flush()
			return table.concat(out, "", 1, outN), state
		end

		local lineCache, lineCacheN = {}, 0
		local function highlight(src, shouldAbort)
			src = src:gsub("\r\n?", "\n")
			if #src > MAX_HIGHLIGHT then
				return esc(src)
			end
			local scanned = 0
			local out, outN = {}, 0
			local state = nil
			local pos = 1
			while true do
				local nl = src:find("\n", pos, true)
				local line = nl and src:sub(pos, nl - 1) or src:sub(pos)
				local key = (state or "") .. "|" .. line
				local hit = lineCache[key]
				if not hit then
					local okL, html, nextState = pcall(scanLine, line, state)
					if not okL then
						warn("[ArcyHome] highlight skipped a line: " .. tostring(html))
						html, nextState = esc(line), state
					end
					hit = { html, nextState }
					scanned = scanned + 1
					if shouldAbort and scanned % 250 == 0 then
						task.wait()
						if shouldAbort() then
							return nil
						end
					end
					lineCacheN = lineCacheN + 1
					if lineCacheN > 6000 then
						lineCache, lineCacheN = {}, 1
					end
					lineCache[key] = hit
				end
				outN = outN + 1
				out[outN] = hit[1]
				state = hit[2]
				if not nl then
					break
				end
				pos = nl + 1
			end
			local result = table.concat(out, "\n", 1, outN)
			if #result > 190000 then
				return esc(src)
			end
			return result
		end

		local lastLineCount = -1
		local function updateLineNumbers(text)
			local count, at = 1, 1
			while true do
				local nl = text:find("\n", at, true)
				if not nl then
					break
				end
				count = count + 1
				at = nl + 1
				if count >= 3000 then
					break
				end
			end
			if count == lastLineCount then
				return
			end
			lastLineCount = count
			local numbers = table.create(count)
			for k = 1, count do
				numbers[k] = tostring(k)
			end
			lineNums.Text = table.concat(numbers, "\n")
		end

		local SYNC_LIMIT = 6000
		local DEBOUNCE = 0.12
		local pendingToken = 0
		local lastShown = nil

		local function refreshView()
			local text = codeBox.Text
			if text ~= lastShown and #text > SYNC_LIMIT then
				if FX.asyncText == text then
					return
				end
				FX.asyncText = text
				pendingToken = pendingToken + 1
				local mine = pendingToken
				codeBox.TextTransparency = 0
				codeView.Visible = false
				updateLineNumbers(text)
				task.spawn(function()
					local ok, html = pcall(highlight, text, function()
						return mine ~= pendingToken or not alive
					end)
					if mine ~= pendingToken or not alive then
						if FX.asyncText == text then
							FX.asyncText = nil
						end
						return
					end
					FX.asyncText = nil
					if not ok or html == nil then
						if not ok then
							warn("[ArcyHome] highlight failed: " .. tostring(html))
						end
						html = esc(text)
					end
					lastShown = text
					codeView.RichText = true
					codeView.Text = html
					updateLineNumbers(text)
					codeBox.TextTransparency = 1
					codeBox.TextStrokeTransparency = 1
					codeView.Visible = true
				end)
				return
			end
			if text ~= lastShown then
				local ok, html = pcall(highlight, text)
				if not ok then
					warn("[ArcyHome] highlight failed: " .. tostring(html))
					html = esc(text)
				end
				lastShown = text
				codeView.RichText = true
				codeView.Text = html
			end
			updateLineNumbers(text)
			codeBox.TextTransparency = 1
			codeBox.TextStrokeTransparency = 1
			codeView.Visible = true
		end

		codeBox.Focused:Connect(function()
			refreshView()
		end)
		task.spawn(function()
			while alive do
				task.wait((main.Visible and page.Visible) and 0.25 or 1)
				if not loading and codeBox.Text ~= lastShown and codeBox.Text ~= FX.asyncText then
					pcall(refreshView)
				end
			end
		end)
		codeBox.FocusLost:Connect(function()
			pendingToken = pendingToken + 1
			refreshView()
		end)
		codeBox:GetPropertyChangedSignal("Text"):Connect(function()
			if loading then
				return
			end
			local text = codeBox.Text
			if selected then
				selected.source = text
			end
			if not codeBox:IsFocused() or #text <= SYNC_LIMIT then
				pendingToken = pendingToken + 1
				refreshView()
			else
				codeBox.TextTransparency = 0
				codeView.Visible = false
				updateLineNumbers(text)
				pendingToken = pendingToken + 1
				local mine = pendingToken
				task.delay(DEBOUNCE, function()
					if mine == pendingToken and alive then
						refreshView()
					end
				end)
			end
		end)

		local function setCode(text)
			loading = true
			codeBox.Text = text
			loading = false
			if selected then
				selected.source = text
			end
			refreshView()
		end

		local function tileButton(p)
			local src = p.roundIcon == true
			local tileProps = {
				Name = p.name,
				Image = p.tile,
				ImageColor3 = p.tileTint or WHITE,
				ImageTransparency = p.tileFade or 0,
				ScaleType = Enum.ScaleType.Fit,
				BackgroundColor3 = p.bg or WHITE,
				BackgroundTransparency = p.bg and 0 or 1,
				BorderSizePixel = 0,
				AnchorPoint = CENTER,
				Position = UDim2.fromScale(p.x, p.y),
				Size = UDim2.fromScale(1, p.h),
				ZIndex = 5,
				Parent = editor,
			}
			if not src then
				tileProps.AutoButtonColor = false
			end
			local btn = new(src and "ImageLabel" or "ImageButton", tileProps, { ratio(p.aspect or 1), p.bg and corner(p.bgCorner or 0.5) or nil })
			local iconProps = {
				Name = "Icon",
				Image = p.icon,
				ScaleType = Enum.ScaleType.Fit,
				BackgroundTransparency = 1,
				AnchorPoint = CENTER,
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(p.iconSize, p.iconSize),
				ZIndex = 6,
				Parent = btn,
			}
			if src then
				iconProps.AutoButtonColor = false
			end
			local icon = new(src and "ImageButton" or "ImageLabel", iconProps, src and { ratio(1), corner(0.5) } or nil)
			local hit = src and icon or btn
			if p.cascade then
				hit.Activated:Connect(function()
					if FX.animateSelf then
						FX.animateSelf(btn)
					end
					p.onClick()
				end)
			else
				pressFx(hit)
				hit.Activated:Connect(p.onClick)
			end
			return btn
		end

		tileButton({
			name = "SaveButton", tile = A.SaveTile, icon = A.SaveIcon,
			x = 0.919, y = 0.099, h = 0.111, aspect = 1, iconSize = 0.62,
			bg = Color3.fromRGB(21, 37, 50), bgCorner = 0.5,
			onClick = function()
				local item = selected
				local name = item and item.name
				local path = item and item.path
				local text = codeBox.Text
				showToast({
					style = "confirm",
					title = "Save",
					text = "Save " .. (name or "script") .. "?",
					onConfirm = function()
						local ok, result = callHook("OnSave", name, text, path)
						if ok == false or result == false then
							showToast({ style = "error", title = "Save", text = "Couldn't save " .. (name or "script") })
							return
						end
						if item then
							item.source = text
						end
						showToast({ style = "success", title = "Save", text = "Saved " .. (name or "script") })
					end,
				})
			end,
		})
		tileButton({
			name = "ConsoleButton", tile = A.SaveTile, tileTint = CONSOLE_GREEN, icon = A.ConsoleIcon,
			x = 0.919, y = 0.25, h = 0.111, aspect = 1, iconSize = 0.62,
			bg = Color3.fromRGB(4, 48, 8), bgCorner = 0.5,
			cascade = true,
			onClick = function()
				callHook("OnConsole")
			end,
		})

		tileButton({
			name = "ClearButton", tile = A.SmallTile, icon = A.ClearIcon,
			x = 0.536, y = 0.871, h = 0.108, aspect = 1.125, iconSize = 0.7,
			onClick = function()
				showToast({
					style = "confirm",
					title = "Clear editor",
					text = "Clear " .. (selected and selected.name or "editor") .. "?",
					onConfirm = function()
						setCode("")
					end,
				})
			end,
		})
		tileButton({
			name = "CopyButton", tile = A.SmallTile, icon = A.CopyIcon,
			x = 0.652, y = 0.871, h = 0.108, aspect = 1.125, iconSize = 0.7,
			onClick = function()
				Sys.copy(codeBox.Text)
			end,
		})
		tileButton({
			name = "PasteButton", tile = A.SmallTile, icon = A.PasteIcon,
			x = 0.766, y = 0.871, h = 0.108, aspect = 1.125, iconSize = 0.7,
			onClick = function()
				local clip = Sys.paste()
				if clip == "" then
					showToast({
						style = "info",
						title = "Paste",
						text = "The clipboard can't be read here. Paste with your keyboard.",
						onConfirm = function()
							pcall(function()
								codeBox:CaptureFocus()
							end)
						end,
					})
					return
				end
				clip = clip:gsub("\r\n?", "\n")
				local text = codeBox.Text
				local at = codeBox.CursorPosition
				if at < 1 then
					at = #text + 1
				end
				setCode(text:sub(1, at - 1) .. clip .. text:sub(at))
			end,
		})

		tileButton({
			name = "RunButton", tile = A.RunTile, icon = A.RunIcon,
			x = 0.9, y = 0.87, h = 0.35, aspect = 1.117, iconSize = 0.3, roundIcon = true,
			onClick = function()
				local text = codeBox.Text
				local name = selected and selected.name
				if not string.find(text, "%S") then
					showToast({
						style = "confirm",
						title = "Execute",
						text = "Execute clipboard?",
						onConfirm = function()
							local clip = Sys.paste()
							local ok, getClip = true, true
							if string.find(clip, "%S") then
								callHook("OnRun", "Clipboard", clip)
								pcall(glowWindow)
							else
								showToast({
									style = "error",
									title = "Execute",
									text = (ok and getClip) and "The clipboard is empty" or "The clipboard is not available here",
								})
							end
						end,
					})
					return
				end
				showToast({
					style = "confirm",
					title = "Execute",
					text = "Execute " .. (name or "script") .. "?",
					onConfirm = function()
						callHook("OnRun", name, text)
						pcall(glowWindow)
					end,
				})
			end,
		})

		Sys.notify = function(title, msg)
			showToast({ style = "error", title = title, text = tostring(msg) })
		end

		local orbGlow = new("ImageLabel", {
			Name = "ArcyGlow",
			Image = A.AIGlow,
			ImageTransparency = ORB_GLOW_TRANSPARENCY,
			ScaleType = Enum.ScaleType.Fit,
			BackgroundTransparency = 1,
			AnchorPoint = CENTER,
			Position = UDim2.fromScale(0.099, 0.871),
			Size = UDim2.fromScale(0.9, AI_ORB * AI_GLOW),
			ZIndex = 5,
			Parent = editor,
		}, { ratio(1) })
		local orb = new("ImageButton", {
			Name = "ArcyButton",
			Image = A.AIOrb,
			ScaleType = Enum.ScaleType.Fit,
			AutoButtonColor = false,
			BackgroundTransparency = 1,
			AnchorPoint = CENTER,
			Position = UDim2.fromScale(0.099, 0.871),
			Size = UDim2.fromScale(0.9, AI_ORB),
			ZIndex = 7,
			Parent = editor,
		}, { ratio(1) })
		do
			local arcyBusy = false

			local function arcyScriptSource(result, err)
				if not result then
					return "-- " .. (string.gsub(tostring(err or "Arceus Intelligence is not available, please try again later"), "%s+", " "))
				end
				local src = ""
				local words = ArcyAI.ExtractProse(result.text)
				if string.find(words, "%S") then
					local level = 0
					while string.find(words, "]" .. string.rep("=", level) .. "]", 1, true) do
						level = level + 1
					end
					local eq = string.rep("=", level)
					src = src .. "--[" .. eq .. "[\n\t\t" .. words .. "\n]" .. eq .. "]\n\n"
				end
				if type(result.code) == "string" and string.find(result.code, "%S") then
					src = src .. "-- Generated by Arcy, Arceus Intelligence.\n" .. result.code
				else
					src = src .. "-- Arcy didn't generate any code..."
				end
				return src
			end

			local function askArcyInEditor(prompt)
				prompt = string.match(tostring(prompt or ""), "^%s*(.-)%s*$") or ""
				if prompt == "" then
					return
				end

				if ArcyAI.ParseCommand(prompt) or ArcyAI.LocalIntent(prompt) then
					local okQuick, quick = pcall(ArcyAI.Ask, prompt, "Editor", "")
					if okQuick and type(quick) == "table" then
						if quick.noInsert then
							showToast({ style = "info", title = "Arcy", text = string.sub(tostring(quick.text or ""), 1, 900) })
						elseif type(quick.actions) == "table" and homeRefs.runArcyActions then
							pcall(homeRefs.runArcyActions, quick)
						end
					end
					return
				end

				if arcyBusy then
					showToast({ style = "info", title = "Arcy", text = "Arcy is still answering your previous question." })
					return
				end
				arcyBusy = true

				local context = codeBox.Text
				local reasoningText = "-- Arcy is reasoning..."
				local okOpen, item = pcall(homeRefs.openInEditor, "AI Script", reasoningText)
				if not okOpen or type(item) ~= "table" then
					item = nil
				end

				task.spawn(function()
					local okAsk, result, err = pcall(ArcyAI.Ask, prompt, "Editor", context)
					if not okAsk then
						result, err = nil, result
					end
					arcyBusy = false
					if not alive then
						return
					end

					local src = arcyScriptSource(result, err)
					if result and string.find(ArcyAI.ExtractProse(result.text), "%S") then
						pcall(glowWindow)
					end

					if item then
						item.source = src
						if selected == item then
							setCode(src)
						end
					else
						showToast({ style = "info", title = "Arcy", text = string.sub(src, 1, 900) })
					end

					if result and type(result.actions) == "table" and homeRefs.runArcyActions then
						local openOnly = {}
						for _, act in ipairs(result.actions) do
							if act.type == "open" then
								openOnly[#openOnly + 1] = act
							end
						end
						if #openOnly > 0 then
							task.delay(0.7, function()
								if alive then
									pcall(homeRefs.runArcyActions, { actions = openOnly })
								end
							end)
						end
					end
				end)
			end

			local previousOnAI = Hooks.OnAI
			Hooks.OnAI = function(prompt)
				if previousOnAI then
					pcall(previousOnAI, prompt)
				end
				if not string.find(tostring(prompt or ""), "%S") then
					return
				end
				task.spawn(askArcyInEditor, prompt)
			end

			orb.Activated:Connect(function()
				if arcyBusy then
					showToast({ style = "info", title = "Arcy", text = "Arcy is still answering your previous question." })
					return
				end
				if openInstantCode then
					openInstantCode({
						onSubmit = function(prompt)
							callHook("OnAI", prompt)
						end,
					})
				else
					callHook("OnAI", "")
				end
			end)
		end

		label({
			Name = "Title",
			Text = "Files",
			FontFace = FONT.Title,
			TextXAlignment = Enum.TextXAlignment.Left,
			Position = UDim2.fromScale(0.075, 0.035),
			Size = UDim2.fromScale(0.7, 0.075),
			ZIndex = 3,
			Parent = files,
		})

		local search = new("TextBox", {
			Name = "SearchBox",
			Position = UDim2.fromScale(0.075, 0.127),
			Size = UDim2.fromScale(0.85, 0.08),
			BackgroundColor3 = Color3.fromRGB(255, 255, 255),
			BackgroundTransparency = 0.8,
			BorderSizePixel = 0,
			Text = "",
			PlaceholderText = "Search scripts...",
			PlaceholderColor3 = Color3.fromRGB(178, 178, 178),
			TextColor3 = TEXT,
			FontFace = FONT.Body,
			TextScaled = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			ClearTextOnFocus = false,
			TextEditable = false,
			ClipsDescendants = true,
			ZIndex = 3,
			Parent = files,
		}, {
			corner(0.2),
			new("UIPadding", {
				PaddingLeft = UDim.new(0.04, 0),
				PaddingRight = UDim.new(0.14, 0),
				PaddingTop = UDim.new(0.27, 0),
				PaddingBottom = UDim.new(0.27, 0),
			}),
		})

		do
			local tap = new("TextButton", {
				Name = "SearchTap",
				Text = "",
				AutoButtonColor = false,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Position = search.Position,
				Size = UDim2.fromScale(0.85 * 0.86, 0.08),
				ZIndex = 5,
				Parent = files,
			})
			tap.Activated:Connect(function()
				if not openInstantCode then
					return
				end
				openInstantCode({
					title = "Search Script",
					placeholder = "Search scripts...",
					text = search.Text,
					allowEmpty = true,
					hideGui = true,
					onSubmit = function(text)
						search.Text = text
					end,
				})
			end)
		end
		local clearSearch = new("TextButton", {
			Name = "SearchClear",
			Text = "\u{2715}",
			FontFace = FONT.Body,
			TextScaled = true,
			TextColor3 = Color3.fromRGB(235, 235, 235),
			AutoButtonColor = false,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(0.925, 0.127 + 0.04),
			Size = UDim2.fromScale(0.1, 0.05),
			Visible = false,
			ZIndex = 6,
			Parent = files,
		})
		clearSearch.Activated:Connect(function()
			search.Text = ""
		end)

		local function topTile(name, x, anchorX, icon, iconTint, onClick)
			local slot = new("Frame", {
				Name = name .. "Slot",
				AnchorPoint = Vector2.new(anchorX, 0),
				Position = UDim2.fromScale(x, 0.233),
				Size = UDim2.fromScale(0.226, 0.122),
				BackgroundTransparency = 1,
				ZIndex = 3,
				Parent = files,
			}, { ratio(1) })
			local btn = new("TextButton", {
				Name = name,
				Text = "",
				AutoButtonColor = false,
				AnchorPoint = CENTER,
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(1, 1),
				BackgroundColor3 = WHITE,
				BackgroundTransparency = 0.9,
				BorderSizePixel = 0,
				ZIndex = 3,
				Parent = slot,
			}, { corner(0.25) })
			local img = new("ImageLabel", {
				Name = "Icon",
				Image = icon,
				ImageColor3 = iconTint or WHITE,
				ScaleType = Enum.ScaleType.Fit,
				BackgroundTransparency = 1,
				AnchorPoint = CENTER,
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(0.6, 0.6),
				ZIndex = 4,
				Parent = btn,
			})
			btn.Activated:Connect(function()
				FX.animateSelf(btn)
				onClick()
			end)
			return img, { button = btn }
		end

		topTile("NewFileButton", 0.075, 0, A.NewIcon, nil, function()
			addScript()
		end)
		starImage = topTile("FavouriteButton", 0.5, 0.5, A.StarIcon, STAR_YELLOW, function()
			favouriteSelected()
		end)
		topTile("DeleteFileButton", 0.925, 1, A.TrashIcon, nil, function()
			deleteSelected()
		end)

		local list = new("ScrollingFrame", {
			Name = "FileList",
			Position = UDim2.fromScale(0.075, 0.36),
			Size = UDim2.fromScale(0.85, 0.48),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 0,
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ZIndex = 3,
			Parent = files,
		})
		local listLayout = new("UIListLayout", {
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 8),
			Parent = list,
		})
		local rowH = 36

		local function drawPencil(parent)
			if EDIT_ICON then
				local copies = {}
				for _, d in ipairs({ { 0, 0 }, { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
					copies[#copies + 1] = {
						new("ImageLabel", {
							Name = "RenameIcon",
							Image = EDIT_ICON,
							ScaleType = Enum.ScaleType.Fit,
							BackgroundTransparency = 1,
							AnchorPoint = CENTER,
							Position = UDim2.fromScale(0.5, 0.5),
							Size = UDim2.fromScale(EDIT_ICON_SIZE, EDIT_ICON_SIZE),
							ZIndex = 4,
							Parent = parent,
						}),
						d[1],
						d[2],
					}
				end
				local function fitStroke()
					local w = math.max(parent.AbsoluteSize.X, 1)
					local h = math.max(parent.AbsoluteSize.Y, 1)
					for _, c in ipairs(copies) do
						c[1].Position = UDim2.fromScale(0.5 + c[2] * EDIT_STROKE / w, 0.5 + c[3] * EDIT_STROKE / h)
					end
				end
				fitStroke()
				parent:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitStroke)
				return
			end
			local PEN_RATIO = 0.37
			local PEN_TIP = 0.26
			local H = 1 / PEN_RATIO
			local tipDy = PEN_TIP * H
			local tipLen = math.sqrt(0.25 + tipDy * tipDy)
			local tipAngle = math.deg(math.atan2(0.5, tipDy))

			local holder = new("Frame", {
				Name = "Pencil",
				BackgroundTransparency = 1,
				AnchorPoint = CENTER,
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(EDIT_DRAWN_SIZE, EDIT_DRAWN_SIZE),
				Rotation = 45,
				ZIndex = 4,
				Parent = parent,
			}, { ratio(PEN_RATIO) })

			local stroke = new("UIStroke", { Color = WHITE, Thickness = EDIT_STROKE })
			new("Frame", {
				Name = "Body",
				BackgroundTransparency = 1,
				Size = UDim2.fromScale(1, 1 - PEN_TIP),
				ZIndex = 4,
				Parent = holder,
			}, { corner(0.2), stroke })

			local lines = {}
			local function line(x, rotation)
				local f = new("Frame", {
					Name = "TipLine",
					BackgroundColor3 = WHITE,
					BorderSizePixel = 0,
					AnchorPoint = CENTER,
					Position = UDim2.fromScale(x, 1 - PEN_TIP / 2),
					Size = UDim2.new(0, 1, tipLen / H, 0),
					Rotation = rotation,
					ZIndex = 4,
					Parent = holder,
				})
				lines[#lines + 1] = f
			end
			line(0.25, -tipAngle)
			line(0.75, tipAngle)
			lines[#lines + 1] = new("Frame", {
				Name = "Band",
				BackgroundColor3 = WHITE,
				BorderSizePixel = 0,
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.fromScale(0, 0.16),
				Size = UDim2.new(1, 0, 0, 1),
				ZIndex = 4,
				Parent = holder,
			})

			local function fit()
				local t = EDIT_STROKE
				stroke.Thickness = t
				local px = math.max(1, math.floor(t + 0.5))
				local fade = t < 1 and (1 - t) or 0
				for _, f in ipairs(lines) do
					f.BackgroundTransparency = fade
					if f.Name == "Band" then
						f.Size = UDim2.new(1, 0, 0, px)
					else
						f.Size = UDim2.new(0, px, tipLen / H, 0)
					end
				end
			end
			parent:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
			fit()
		end

		local function renameItem(item)
			if not openInstantCode then
				return
			end
			openInstantCode({
				title = "Renamed to New One",
				placeholder = "Renamed...",
				onSubmit = function(newName)
					local oldName = item.name
					if newName == oldName then
						return
					end
					item.name = newName
					refreshList()
					callHook("OnRename", oldName, newName)
				end,
			})
		end

		local function refreshStar()
			starImage.Image = (selected and selected.fav) and A.StarOnIcon or A.StarIcon
		end

		local function visibleItems()
			local query = search.Text:lower()
			local out = {}
			for _, item in ipairs(items) do
				local inCategory
				if category == "files" then
					inCategory = not item.autorun
				elseif category == "star" then
					inCategory = item.fav == true
				else
					inCategory = item.autorun == true
				end
				if inCategory and (query == "" or item.name:lower():find(query, 1, true)) then
					out[#out + 1] = item
				end
			end
			return out
		end

		neighbourOf = function(item)
			local shown = visibleItems()
			local at = table.find(shown, item)
			if not at then
				return nil
			end
			return shown[at + 1] or shown[at - 1]
		end

		highlightRows = function()
			for item, ref in pairs(rowOf) do
				FX.play(ref.row, 0.22, { BackgroundTransparency = item == selected and ROW_SELECTED_TRANSPARENCY or 1 }, Enum.EasingStyle.Sine)
			end
		end

		selectItem = function(item, rebuild)
			local changed = item ~= selected
			selected = item
			if item then
				if (category == "files" and not item.autorun) or (category == "star" and item.fav == true) or (category == "run" and item.autorun == true) then
					lastPick[category] = item
				end
			end
			loading = true
			codeBox.Text = item and item.source or ""
			loading = false
			refreshView()
			refreshStar()
			if rebuild == true then
				refreshList()
			elseif rebuild then
				refreshList(rebuild)
			else
				highlightRows()
			end
			if changed and not codeBox:IsFocused() then
				codeView.TextTransparency = 1
				lineNums.TextTransparency = 1
				FX.play(codeView, 0.3, { TextTransparency = 0 }, Enum.EasingStyle.Sine)
				FX.play(lineNums, 0.3, { TextTransparency = 0 }, Enum.EasingStyle.Sine)
			end
		end

		removeRow = function(item, done)
			local ref = rowOf[item]
			if not ref or not ref.slot.Parent then
				done()
				return
			end
			rowOf[item] = nil
			FX.play(ref.row, 0.2, { Position = UDim2.fromScale(1.05, 0) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In).Completed:Once(function()
				if not alive then
					return
				end
				if not ref.slot.Parent then
					done()
					return
				end
				FX.play(ref.slot, 0.16, { Size = UDim2.new(1, 0, 0, 0) }, Enum.EasingStyle.Quad).Completed:Once(done)
			end)
		end

		refreshList = function(anim)
			for _, child in ipairs(list:GetChildren()) do
				if child:IsA("Frame") then
					child:Destroy()
				end
			end
			table.clear(rowOf)
			local oldEmpty = list:FindFirstChild("NoResults")
			if oldEmpty then
				oldEmpty:Destroy()
			end
			local shown = visibleItems()
			if #shown == 0 and search.Text ~= "" then
				label({
					Name = "NoResults",
					Text = "No scripts found",
					FontFace = FONT.Body,
					TextColor3 = Color3.fromRGB(150, 150, 150),
					Size = UDim2.new(1, 0, 0, rowH),
					LayoutOrder = 1,
					ZIndex = 4,
					Parent = list,
				})
			end

			for order, item in ipairs(shown) do
				local isSelected = item == selected
				local slot = new("Frame", {
					Name = "Slot_" .. order,
					LayoutOrder = order,
					BackgroundTransparency = 1,
					ClipsDescendants = true,
					Size = UDim2.new(1, 0, 0, rowH),
					ZIndex = 4,
					Parent = list,
				})
				local row = new("TextButton", {
					Name = "File_" .. order,
					Text = "",
					AutoButtonColor = false,
					BackgroundColor3 = PRIMARY,
					BackgroundTransparency = isSelected and ROW_SELECTED_TRANSPARENCY or 1,
					BorderSizePixel = 0,
					Size = UDim2.fromScale(1, 1),
					ZIndex = 4,
					Parent = slot,
				}, { corner(0.2) })
				local fill = new("Frame", {
					Name = "HoldFill",
					BackgroundColor3 = AUTO_GREEN,
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					Size = UDim2.fromScale(0, 1),
					ZIndex = 4,
					Parent = row,
				}, { corner(0.2) })
				local bullet = " \u{2022}"
				if item.autorun then
					bullet = ' <font color="#' .. AUTO_GREEN:ToHex() .. '">\u{2022}</font>'
				end
				local nameLabel = label({
					Name = "Name",
					Text = esc(item.name) .. bullet,
					RichText = true,
					FontFace = FONT.Body,
					TextXAlignment = Enum.TextXAlignment.Left,
					Position = UDim2.fromScale(0.04, 0.25),
					Size = UDim2.fromScale(0.72, 0.5),
					ZIndex = 5,
					Parent = row,
				})
				local pen = new("TextButton", {
					Name = "Rename",
					Text = "",
					AutoButtonColor = false,
					BackgroundTransparency = 1,
					AnchorPoint = CENTER,
					Position = UDim2.fromScale(0.9, 0.5),
					Size = UDim2.fromScale(1, 0.75),
					ZIndex = 5,
					Parent = row,
				}, { ratio(1) })
				drawPencil(pen)
				rowOf[item] = { slot = slot, row = row }

				if anim == "cascade" then
					local delay = (order - 1) * 0.045
					row.Position = UDim2.fromScale(0, 0.45)
					nameLabel.TextTransparency = 1
					FX.play(row, 0.4, { Position = UDim2.fromScale(0, 0) }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, delay)
					FX.play(nameLabel, 0.3, { TextTransparency = 0 }, Enum.EasingStyle.Sine, Enum.EasingDirection.Out, delay)
				elseif anim == item then
					row.Position = UDim2.fromScale(-1.05, 0)
					FX.play(row, 0.5, { Position = UDim2.fromScale(0, 0) }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
				end

				local held = false
				local pressId = 0
				row.Activated:Connect(function()
					if held then
						held = false
						return
					end
					selectItem(item)
				end)
				row.InputBegan:Connect(function(input)
					if not isTap(input) then
						return
					end
					pressId = pressId + 1
					local mine = pressId
					local start = input.Position
					task.delay(0.15, function()
						if pressId == mine and row.Parent then
							FX.play(fill, AUTO_HOLD_TIME - 0.15, { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 0.55 }, Enum.EasingStyle.Linear)
						end
					end)
					task.delay(AUTO_HOLD_TIME, function()
						if pressId ~= mine or not alive or not row.Parent then
							return
						end
						if input.UserInputState == Enum.UserInputState.End or (input.Position - start).Magnitude > 12 then
							return
						end
						held = true
						toggleAuto(item)
					end)
				end)
				row.InputEnded:Connect(function(input)
					if isTap(input) then
						pressId = pressId + 1
						FX.play(fill, 0.15, { Size = UDim2.fromScale(0, 1), BackgroundTransparency = 1 }, Enum.EasingStyle.Quad)
					end
				end)
				pen.Activated:Connect(function()
					renameItem(item)
				end)
			end
		end

		toggleAuto = function(item)
			local neighbour = (category ~= "star") and neighbourOf(item) or nil
			item.autorun = not item.autorun
			callHook("OnAutoExecute", item.name, item.source, item.autorun)
			if category == "star" then
				refreshList()
			else
				removeRow(item, function()
					if selected == item and neighbour then
						selectItem(neighbour, true)
					else
						refreshList()
					end
				end)
			end
		end

		addScript = function()
			nextNumber = nextNumber + 1
			local item = {
				name = "Script n." .. nextNumber,
				source = "",
				fav = category == "star",
				autorun = category == "run",
			}
			table.insert(items, item)
			if search.Text ~= "" then
				search.Text = ""
			end
			selectItem(item, item)
			task.delay(0.05, function()
				if alive and list.Parent then
					local maxY = math.max(0, list.AbsoluteCanvasSize.Y - list.AbsoluteSize.Y)
					FX.play(list, 0.35, { CanvasPosition = Vector2.new(0, maxY) })
				end
			end)
		end

		favouriteSelected = function()
			local item = selected
			if not item then
				return
			end
			local neighbour = (category == "star" and item.fav) and neighbourOf(item) or nil
			item.fav = not item.fav
			refreshStar()
			callHook("OnFavorite", item.name, item.fav)
			if category == "star" then
				if item.fav then
					refreshList(item)
				else
					removeRow(item, function()
						if selected == item and neighbour then
							selectItem(neighbour, true)
						else
							refreshList()
						end
					end)
				end
			end
		end

		deleteSelected = function()
			if FX.busy then
				return
			end
			local item = selected
			if not item then
				return
			end
			showToast({
				style = "confirm",
				title = "Delete",
				text = "Delete " .. tostring(item.name or "this script") .. "?",
				onConfirm = function()
					if FX.busy or not table.find(items, item) then
						return
					end
					FX.busy = true
					task.delay(1.2, function()
						FX.busy = false
					end)
					local at = table.find(items, item) or #items
					local neighbour = neighbourOf(item)
					removeRow(item, function()
						local index = table.find(items, item)
						if index then
							table.remove(items, index)
						end
						if #items == 0 then
							nextNumber = nextNumber + 1
							table.insert(items, { name = "Script n." .. nextNumber, source = "", fav = false, autorun = false })
						end
						selectItem(neighbour or items[math.min(at, #items)], true)
						FX.busy = false
					end)
				end,
			})
		end

		local catBar = new("Frame", {
			Name = "Categories",
			Position = UDim2.fromScale(0.075, 0.857),
			Size = UDim2.fromScale(0.85, 0.097),
			BackgroundTransparency = 1,
			ZIndex = 3,
			Parent = files,
		}, {
			new("UIListLayout", {
				FillDirection = Enum.FillDirection.Horizontal,
				VerticalAlignment = Enum.VerticalAlignment.Center,
				SortOrder = Enum.SortOrder.LayoutOrder,
				Padding = UDim.new(0.03, 0),
			}),
		})

		Theme.CAT_ANIMATION = {
			Time = 0.25,
			Style = Enum.EasingStyle.Quad,
			Direction = Enum.EasingDirection.Out,
			TextFade = false,
			IconPop = false,
		}

		local catButtons = {}

		local function renderCategories(animate)
			for order, cat in ipairs(CATEGORIES) do
				local ref = catButtons[cat.key]
				if not ref then
					local btn = new("TextButton", {
						Name = "Cat_" .. cat.key,
						Text = "",
						AutoButtonColor = false,
						LayoutOrder = order,
						BackgroundColor3 = cat.pill,
						BackgroundTransparency = 1,
						BorderSizePixel = 0,
						Size = UDim2.fromScale(0.17, 1),
						ZIndex = 4,
						Parent = catBar,
					}, { corner(0.3) })
					local icon = new("ImageLabel", {
						Name = "Icon",
						Image = cat.icon,
						ImageColor3 = cat.tint or WHITE,
						ScaleType = Enum.ScaleType.Fit,
						BackgroundTransparency = 1,
						AnchorPoint = CENTER,
						Position = UDim2.fromScale(0.5, 0.5),
						Size = UDim2.fromScale(0.75, 0.75),
						ZIndex = 5,
						Parent = btn,
					}, { new("UIScale", { Name = "Pop" }) })
					local text = label({
						Name = "Label",
						Text = cat.label,
						FontFace = FONT.Body,
						TextColor3 = cat.text,
						TextTransparency = 1,
						TextXAlignment = Enum.TextXAlignment.Left,
						Position = UDim2.fromScale(0.42, 0.25),
						Size = UDim2.fromScale(0.52, 0.5),
						ZIndex = 5,
						Parent = btn,
					})
					ref = { btn = btn, icon = icon, text = text }
					catButtons[cat.key] = ref
					btn.Activated:Connect(function()
						if category ~= cat.key then
							category = cat.key
							renderCategories(true)
							local shown = visibleItems()
							local pick = lastPick[cat.key]
							if not (pick and table.find(shown, pick)) then
								pick = shown[1]
							end
							if pick then
								selectItem(pick, "cascade")
							else
								refreshList("cascade")
							end
						end
						callHook("OnCategory", cat.key)
					end)
				end

				local on = cat.key == category
				if on then
					local heading = files:FindFirstChild("Title")
					if heading then
						heading.Text = cat.title
					end
				end
				local goalSize = UDim2.fromScale(on and 0.53 or 0.17, 1)
				local goalIconPos = on and UDim2.fromScale(0.2, 0.5) or UDim2.fromScale(0.5, 0.5)
				local goalIconSize = on and UDim2.fromScale(0.25, 0.75) or UDim2.fromScale(0.75, 0.75)
				if animate then
					local cfg = Theme.CAT_ANIMATION or {}
					local tm = cfg.Time or 0.25
					local style = cfg.Style or Enum.EasingStyle.Quad
					local dir = cfg.Direction or Enum.EasingDirection.Out
					FX.play(ref.btn, tm, { Size = goalSize, BackgroundTransparency = on and 0 or 1 }, style, dir)
					FX.play(ref.icon, tm, { Position = goalIconPos, Size = goalIconSize }, style, dir)
					if cfg.TextFade then
						FX.play(ref.text, on and 0.3 or 0.12, { TextTransparency = on and 0 or 1 }, Enum.EasingStyle.Sine, Enum.EasingDirection.Out, on and 0.12 or 0)
					else
						ref.text.TextTransparency = on and 0 or 1
					end
					if on and cfg.IconPop then
						ref.icon.Pop.Scale = 0.7
						FX.play(ref.icon.Pop, 0.5, { Scale = 1 }, Enum.EasingStyle.Back)
					end
				else
					ref.btn.Size = goalSize
					ref.btn.BackgroundTransparency = on and 0 or 1
					ref.icon.Position = goalIconPos
					ref.icon.Size = goalIconSize
					ref.text.TextTransparency = on and 0 or 1
				end
			end
		end

		search:GetPropertyChangedSignal("Text"):Connect(function()
			clearSearch.Visible = search.Text ~= ""
			refreshList()
		end)

		local function unscaled(guiObject)
			return guiObject.AbsoluteSize / math.max(popScale.Scale, 0.05)
		end

		local function applyTextSize()
			local size = math.clamp(math.floor((tonumber(Theme.prefs.EditorTextSize) or Theme.TEXT_SIZE.Default) + 0.5), Theme.TEXT_SIZE.Min, Theme.TEXT_SIZE.Max)
			EDITOR_TEXT_SIZE = size
			lineNums.TextSize = size
			codeView.TextSize = size
			codeBox.TextSize = size
			return size
		end

		local function updateSizes()
			local textSize = applyTextSize()
			local e, f = unscaled(editor), unscaled(files)
			if e.Y < 10 or f.Y < 10 then
				return
			end
			local gutter = math.ceil(textSize * 0.5 * 3) + 2
			lineNums.Position = UDim2.fromOffset(e.X * 0.02, e.Y * 0.035)
			lineNums.Size = UDim2.fromOffset(gutter, 0)
			codeView.Position = UDim2.fromOffset(e.X * 0.04 + gutter, e.Y * 0.035)
			codeBox.Position = codeView.Position
			codeView.Size = UDim2.fromOffset(e.X * 0.78, e.Y * 0.45)
			local boxX, boxY = codeView.Position.X.Offset, codeView.Position.Y.Offset
			codeBox.Size = UDim2.fromOffset(math.max(60, e.X - boxX - 1), math.max(40, e.Y - boxY - 1))
			rowH = math.floor(f.Y * 0.083 + 0.5)
			listLayout.Padding = UDim.new(0, math.floor(f.Y * 0.0185 + 0.5))
			for _, slot in ipairs(list:GetChildren()) do
				if slot:IsA("Frame") then
					slot.Size = UDim2.new(1, 0, 0, rowH)
				end
			end
		end
		editor:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateSizes)
		files:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateSizes)
		Theme.onPref("EditorTextSize", function()
			updateSizes()
		end)
		updateSizes()
		task.spawn(function()
			while alive do
				task.wait((main.Visible and page.Visible) and 0.25 or 1)
				local want = math.clamp(math.floor((tonumber(Theme.prefs.EditorTextSize) or Theme.TEXT_SIZE.Default) + 0.5), Theme.TEXT_SIZE.Min, Theme.TEXT_SIZE.Max)
				if codeView.TextSize ~= want or codeBox.TextSize ~= want or lineNums.TextSize ~= want then
					pcall(updateSizes)
				end
			end
		end)

		local indicator = sidebar:FindFirstChild("Indicator")
		local rest = {}
		local pageTweens = {}
		local currentTab, currentIndex = nil, nil

		local function pagePieces(name)
			if name == "Executor" then
				if Theme.Admin and Theme.Admin.on then
					return Theme.Admin.pieces
				end
				return { editor, files }
			elseif name == "Home" then
				return { homeRefs.profile, homeRefs.best, homePage:FindFirstChild("AIPanelBackground"), homeRefs.sliders, homeRefs.hubTile }
			elseif name == "ScriptHub" then
				return { cloudRefs.pill, cloudRefs.scroll }
			elseif name == "Intelligence" then
				return intelRefs.pieces or {}
			elseif name == "Extensions" then
				return (homeRefs.ext and homeRefs.ext.pieces) or {}
			elseif name == "Settings" then
				return (homeRefs.settings and homeRefs.settings.pieces) or {}
			end
			return {}
		end

		for _, p in ipairs({ editor, files }) do
			rest[p] = { pos = p.Position, bg = p.BackgroundTransparency }
		end
		for _, pageName in ipairs({ "Home", "Executor", "ScriptHub", "Intelligence", "Extensions", "Settings" }) do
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
						if name == "Executor" and r.bg < 1 then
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
			if name == "Home" then
				return homePage
			elseif name == "Executor" then
				return (Theme.Admin and Theme.Admin.on and Theme.Admin.page) or page
			elseif name == "ScriptHub" then
				return cloudRefs.page
			elseif name == "Intelligence" then
				return intelRefs.page
			elseif name == "Extensions" then
				return homeRefs.ext and homeRefs.ext.page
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

			homePage.Visible = name == "Home"
			local adminOn = Theme.Admin ~= nil and Theme.Admin.on == true
			page.Visible = name == "Executor" and not adminOn
			if Theme.Admin then
				Theme.Admin.page.Visible = name == "Executor" and adminOn
			end
			if cloudRefs.page then
				cloudRefs.page.Visible = name == "ScriptHub"
			end
			if intelRefs.page then
				intelRefs.page.Visible = name == "Intelligence"
			end
			if homeRefs.ext and homeRefs.ext.page then
				homeRefs.ext.page.Visible = name == "Extensions"
			end
			if homeRefs.settings and homeRefs.settings.page then
				homeRefs.settings.page.Visible = name == "Settings"
			end
			showPage(name, false, direction)
			if name == "Executor" then
				updateSizes()
				if adminOn and Theme.Admin.onShow then
					pcall(Theme.Admin.onShow)
				end
			end
			if name == "Intelligence" and intelRefs.onShow then
				pcall(intelRefs.onShow)
			end
			if name == "Extensions" and homeRefs.ext and homeRefs.ext.onShow then
				pcall(homeRefs.ext.onShow)
			end
			if name == "Settings" and homeRefs.settings and homeRefs.settings.onShow then
				pcall(homeRefs.settings.onShow)
			end
			if name == "ScriptHub" and cloudRefs.onShow then
				task.spawn(cloudRefs.onShow)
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
					local frames = { homePage, page, cloudRefs.page, intelRefs.page, homeRefs.ext and homeRefs.ext.page, homeRefs.settings and homeRefs.settings.page }
					for i = 1, 6 do
						local frame = frames[i]
						if frame and frame.Visible then
							for _, child in ipairs(frame:GetChildren()) do
								add(child)
							end
						end
					end
					return list
				end

				local function beginSlime(input)
					if dragging or isFull or not isTap(input) then
						return
					end
					dragging = true
					owner = input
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
					if not dragging or not alive then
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
			if not alive or not main.Visible or not indicatorBreath then
				return
			end
			if main:GetAttribute("ArcyInstantOpen") then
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

		homeRefs.openInEditor = function(name, source, path)
			name = tostring(name or "Cloud Script")
			source = tostring(source or "")
			local target
			local problem
			if path then
				for _, it in ipairs(items) do
					if it.path == path then
						target = it
						break
					end
				end
			end
			for _, it in ipairs(items) do
				if target then
					break
				end
				if not path and it.name == name and it.source == source then
					target = it
				end
			end
			if not target then
				local function taken(candidate)
					for _, it in ipairs(items) do
						if it.name == candidate then
							return true
						end
					end
					return false
				end
				local unique, n = name, 1
				while taken(unique) do
					n = n + 1
					unique = name .. " (" .. n .. ")"
				end
				target = { name = unique, source = source, fav = false, autorun = false, path = path }
				table.insert(items, target)
			end

			if Theme.Admin then
				Theme.Admin.on = false
				Theme.Admin.page.Visible = false
			end
			callHook("OnTab", "Executor")
			if not page.Visible then
				currentTab, currentIndex = nil, nil
				local okSel, errSel = pcall(selectTab, "Executor")
				if not okSel then
					problem = tostring(errSel)
				end
				if not page.Visible then
					pcall(function()
						homePage.Visible = false
						if cloudRefs.page then
							cloudRefs.page.Visible = false
						end
						page.Visible = true
						updateSizes()
					end)
					if not page.Visible then
						problem = problem or "the Executor page could not be shown"
					end
				end
			end

			local okShow, errShow = pcall(function()
				local wanted = target.autorun and "run" or "files"
				if category ~= wanted then
					category = wanted
					renderCategories(true)
				end
				if search.Text ~= "" then
					search.Text = ""
				end
				selectItem(target, target)
			end)
			if not okShow then
				local okPlain, errPlain = pcall(selectItem, target, true)
				if not okPlain then
					problem = problem or tostring(errPlain or errShow)
				end
			end

			task.delay(2, function()
				if not alive then
					return
				end
				local ref = rowOf[target]
				if ref and ref.row and ref.row.Parent then
					ref.row.Position = UDim2.fromScale(0, 0)
				end
				if selected == target and codeView.Visible and not codeBox:IsFocused() then
					codeView.TextTransparency = 0
					lineNums.TextTransparency = 0
				end
			end)

			task.delay(0.1, function()
				if alive and list.Parent then
					local maxY = math.max(0, list.AbsoluteCanvasSize.Y - list.AbsoluteSize.Y)
					FX.play(list, 0.35, { CanvasPosition = Vector2.new(0, maxY) })
				end
			end)
			return target, problem
		end

		homeRefs.editorPathChanged = function(oldPath, newPath)
			for _, it in ipairs(items) do
				if it.path == oldPath then
					it.path = newPath
				end
			end
		end

		renderCategories(false)
		updateSizes()
		selectItem(items[2] or items[1], true)
		selectTab(START_TAB)
		task.defer(updateSizes)

		task.defer(function()
			for _, item in ipairs(items) do
				if item.autorun and type(item.source) == "string" and string.find(item.source, "%S") then
					task.spawn(callHook, "OnRun", item.name, item.source)
				end
			end
		end)
	end
	buildEditorPage()
end

do
	local BACK = Enum.EasingStyle.Back
	local OUT = Enum.EasingDirection.Out

	local function playOpen()
		local pieces = {
			{ inst = homeRefs.profile, dx = 0, dy = 0.06 },
			{ inst = homeRefs.best, dx = 0, dy = 0.06 },
			{ inst = homePage:FindFirstChild("AIPanelBackground"), dx = 0, dy = 0.1 },
			{ inst = homeRefs.sliders, dx = 0.06, dy = 0 },
			{ inst = homeRefs.hubTile, dx = 0, dy = 0.06 },
		}
		for _, p in ipairs(pieces) do
			if p.inst then
				p.final = p.inst.Position
				p.inst.Position = UDim2.new(p.final.X.Scale + p.dx, p.final.X.Offset, p.final.Y.Scale + p.dy, p.final.Y.Offset)
			end
		end
		local sidebarFinal = sidebar.Position
		sidebar.Position = UDim2.new(sidebarFinal.X.Scale - 0.075, sidebarFinal.X.Offset, sidebarFinal.Y.Scale, sidebarFinal.Y.Offset)

		local bars = {}
		for _, d in ipairs(homeRefs.sliders:GetDescendants()) do
			if d:IsA("Frame") and string.sub(d.Name, -4) == "_Bar" then
				table.insert(bars, { inst = d, final = d.Size })
				d.Size = UDim2.new(d.Size.X.Scale, d.Size.X.Offset, 0, 0)
			end
		end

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
		for i, b in ipairs(bars) do
			TweenService:Create(b.inst, TweenInfo.new(0.7, Enum.EasingStyle.Quint, OUT, 0, false, 0.5 + (i - 1) * 0.1), { Size = b.final }):Play()
		end
	end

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

task.spawn(function()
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
