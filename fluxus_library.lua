--[[
	Fluxus-style admin UI library.
	Public API is identical to the green library:
	  LibClass.new(title, hideKey)
	  :addTab :switchTab :addButton :addToggle :addSlider :addTextBox :addDropdown
	  :addKeybind :addHoldButton :addSection :addSeparator :addLabel :addStatus
	  :addPlayerList :onClose :addConnection :notify
	Additions: :notify takes an optional 5th arg `kind` (1 accent, 2 error, 3 warn, 4 info).

	Palette, font id and logo id are copied from fzv2.lu (FluxusAdmin):
	ACCENT 105,143,242 | BG 14,14,16 | CHIP 70,70,76 | GLASS 0.55 | font 12187365977 | logo 76793970636872
	Set LOGO = "" to drop the logo from the title bar.
]]

local function svc(name)
	local s = game:GetService(name)
	if cloneref then
		local ok, c = pcall(cloneref, s)
		if ok and c then
			return c
		end
	end
	return s
end

local pl = svc("Players")
local ui = svc("UserInputService")
local tw = svc("TweenService")
local ss = svc("SoundService")
local db = svc("Debris")
local hs = svc("HttpService")
local ts = svc("TextService")
local cg = svc("CoreGui")
local lp = pl.LocalPlayer

-- theme ---------------------------------------------------------------------
local ACCENT = Color3.fromRGB(105, 143, 242)
local BG = Color3.fromRGB(14, 14, 16)
local CHIP = Color3.fromRGB(70, 70, 76)
local TEXT = Color3.fromRGB(255, 255, 255)
local BODY = Color3.fromRGB(236, 239, 250)
local DIM = Color3.fromRGB(158, 158, 166)
local ERR = Color3.fromRGB(242, 105, 120)
local WARN = Color3.fromRGB(245, 190, 90)
local INFO = Color3.fromRGB(150, 180, 255)

local GLASS = 0.55
local POPUP_GLASS = 0.2
local CHIP_ALPHA = 0.65
local LOGO = "rbxassetid://76793970636872"
local FONT_ID = "rbxassetid://12187365977"
local NOTIF_SOUND = true
local NOTIF_SOUND_ID = "rbxassetid://3023237993"

local HEAD_H = 44
local ROW_H = 40
local TAB_OFF = 40
local W = Enum.FontWeight

local TI = TweenInfo.new(0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

local function ff(weight)
	local ok, f = pcall(Font.new, FONT_ID, weight, Enum.FontStyle.Normal)
	if ok and f then
		return f
	end
	return Font.new("rbxasset://fonts/families/GothamSSm.json", weight, Enum.FontStyle.Normal)
end

-- gui parent ----------------------------------------------------------------
local guiParent
do
	local picked = nil
	if gethui then
		local ok, h = pcall(gethui)
		if ok and typeof(h) == "Instance" then
			picked = h
		end
	end
	if not picked then
		local ok = pcall(function()
			local sg = Instance.new("ScreenGui")
			sg.Parent = cg
			sg:Destroy()
		end)
		picked = ok and cg or lp:WaitForChild("PlayerGui")
	end
	guiParent = picked
end

local guiCounter = 0
local activeInstances = {}

local LibClass = {}
LibClass.__index = LibClass

-- helpers -------------------------------------------------------------------
local function make(className, props, parent)
	local obj = Instance.new(className)
	local p = props or {}
	local par = p.Parent
	for k, v in pairs(p) do
		if k ~= "Parent" then
			obj[k] = v
		end
	end
	if parent then
		obj.Parent = parent
	elseif par then
		obj.Parent = par
	end
	return obj
end

local function addCorner(parent, radius)
	return make("UICorner", { CornerRadius = UDim.new(0, radius or 10) }, parent)
end

local function addPill(parent)
	return make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, parent)
end

local function addStroke(parent, color, thickness, alpha)
	return make("UIStroke", {
		Color = color,
		Thickness = thickness,
		Transparency = alpha,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

local function tween(obj, goals, duration, style, direction)
	local info = TweenInfo.new(
		duration or 0.2,
		style or Enum.EasingStyle.Quint,
		direction or Enum.EasingDirection.Out
	)
	local t = tw:Create(obj, info, goals)
	t:Play()
	return t
end

local function mountGui(g)
	if syn and syn.protect_gui then
		pcall(syn.protect_gui, g)
	end
	g.Parent = guiParent
end

local function makeScreenGui(name)
	local g = make("ScreenGui", {
		Name = name,
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 999,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})
	pcall(function()
		g.ScreenInsets = Enum.ScreenInsets.None
	end)
	mountGui(g)
	return g
end

local function makeOrderCounter()
	local order = 0
	return function()
		order = order + 1
		return order
	end
end

local function iconId(v)
	v = tostring(v or ""):gsub("%s", "")
	if v == "" then
		return nil
	end
	if v:match("^%d+$") then
		return "rbxassetid://" .. v
	end
	return v
end

local function fmtNum(v)
	return tostring(math.floor(v * 1000 + 0.5) / 1000)
end

local function isPress(inp)
	return inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch
end

local function isMove(inp)
	return inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch
end

-- a rounded chip frame, the Fluxus value pill
local function makeChip(parent, size)
	local chip = make("Frame", {
		BackgroundColor3 = CHIP,
		BackgroundTransparency = CHIP_ALPHA,
		BorderSizePixel = 0,
		Size = size,
	}, parent)
	addCorner(chip, 8)
	return chip
end

-- every row is transparent, 40px minimum, 14px from the window edge (6 scroll + 8 row)
local function makeRow(parent, layoutOrder, className)
	local row = make(className or "Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = TEXT,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		LayoutOrder = layoutOrder or 1,
	}, parent)
	if className == "TextButton" then
		row.AutoButtonColor = false
		row.Text = ""
	end
	addCorner(row, 10)
	make("UISizeConstraint", { MinSize = Vector2.new(0, ROW_H) }, row)
	make("UIPadding", {
		PaddingTop = UDim.new(0, 4),
		PaddingBottom = UDim.new(0, 4),
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 8),
	}, row)
	return row
end

-- horizontal row body: label on the left, control on the right
local function makeSideBody(row)
	local inner = make("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, row)
	make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, inner)
	return inner
end

local function makeRowLabel(parent, text, width, order)
	return make("TextLabel", {
		Size = width,
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Text = tostring(text),
		TextColor3 = BODY,
		TextSize = 13,
		FontFace = ff(W.Medium),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
		LayoutOrder = order or 1,
	}, parent)
end

local function register(self, item)
	if self._activeTab then
		table.insert(self._activeTab.items, item)
	end
	self:resize()
end

-- notifications (Fluxus toast pills) ----------------------------------------
local NOTIF_GUI = "AK_NOTIF_GUI"
local KINDS = {
	[1] = { col = ACCENT, dur = 2.4 },
	[2] = { col = ERR, dur = 3.8 },
	[3] = { col = WARN, dur = 3.2 },
	[4] = { col = INFO, dur = 2.8 },
}
local MAX_TOASTS = 4
local TOAST_MAX_W = 280
local PILL_GAP = 6
local PAD_X, MIN_H = 11, 28
local TEXT_SIZE = 12
local BG_ALPHA, BG_ALPHA_HOVER = 0.38, 0.22
local ICON_W = 16

local IN_FADE = TweenInfo.new(0.35, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local IN_SLIDE = TweenInfo.new(0.5, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local OUT_FADE = TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
local RESIZE_TI = TweenInfo.new(0.3, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local HOVER_TI = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local toastHost = nil
local live, liveByKey = {}, {}
local toastOrder = 0

local function getToastHost()
	if toastHost and toastHost.Parent then
		return toastHost
	end
	local g = guiParent:FindFirstChild(NOTIF_GUI)
	if not g then
		g = makeScreenGui(NOTIF_GUI)
	end
	local host = g:FindFirstChild("toasts")
	if not host then
		host = make("Frame", {
			Name = "toasts",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -12, 0, 56),
			Size = UDim2.new(0.8, 0, 1, -70),
			ZIndex = 60,
		}, g)
		make("UISizeConstraint", { MaxSize = Vector2.new(TOAST_MAX_W, math.huge) }, host)
		make("UIListLayout", {
			Padding = UDim.new(0, 0),
			SortOrder = Enum.SortOrder.LayoutOrder,
			HorizontalAlignment = Enum.HorizontalAlignment.Right,
		}, host)
	end
	toastHost = host
	return host
end

local function esc(s)
	return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local function toastLabel(t)
	return t.tagText .. (t.count > 1 and (" x" .. t.count) or "")
end

local function toastRich(t)
	local head = toastLabel(t)
	if head == "" then
		return esc(t.msg)
	end
	return string.format('<font color="#%s"><b>%s</b></font>  %s', t.col:ToHex(), esc(head), esc(t.msg))
end

local function measure(rich, plain, maxW)
	local ok, b = pcall(function()
		local p = Instance.new("GetTextBoundsParams")
		p.Text = rich
		p.Font = ff(W.Medium)
		p.Size = TEXT_SIZE
		p.Width = maxW
		p.RichText = true
		return ts:GetTextBoundsAsync(p)
	end)
	if ok and typeof(b) == "Vector2" then
		return math.ceil(b.X), math.ceil(b.Y)
	end
	local ok2, sz = pcall(function()
		return ts:GetTextSize(plain, TEXT_SIZE, Enum.Font.GothamMedium, Vector2.new(maxW, 10000))
	end)
	if ok2 and typeof(sz) == "Vector2" then
		return math.ceil(sz.X), math.ceil(sz.Y)
	end
	local lines = math.max(1, math.ceil(#plain * 6.5 / maxW))
	return math.min(maxW, math.ceil(#plain * 6.5)), lines * (TEXT_SIZE + 3)
end

local function toastFit(t, animate)
	local iw = t.hasIcon and ICON_W or 0
	local maxText = t.maxW - PAD_X * 2 - iw
	local plain = toastLabel(t) .. "  " .. t.msg
	local tw_, th = measure(toastRich(t), plain, maxText)
	local lw = math.min(tw_ + 3, maxText)
	local ph = math.max(MIN_H, th + 12)
	local cardSize = UDim2.new(0, PAD_X * 2 + iw + lw, 0, ph)
	t.holderSize = UDim2.new(1, 0, 0, ph + PILL_GAP)
	t.text.Text = toastRich(t)
	t.text.Size = UDim2.new(0, lw, 1, 0)
	if animate then
		tw:Create(t.card, RESIZE_TI, { Size = cardSize }):Play()
		tw:Create(t.holder, RESIZE_TI, { Size = t.holderSize }):Play()
	else
		t.card.Size = cardSize
	end
end

local function toastDismiss(t)
	if not t.alive then
		return
	end
	t.alive = false
	t.gen = t.gen + 1
	liveByKey[t.key] = nil
	for i, v in ipairs(live) do
		if v == t then
			table.remove(live, i)
			break
		end
	end
	tw:Create(t.card, OUT_FADE, {
		GroupTransparency = 1,
		Position = UDim2.new(1, 20, 0, 0),
	}):Play()
	task.delay(0.14, function()
		if t.holder.Parent then
			tw:Create(t.holder, RESIZE_TI, { Size = UDim2.new(1, 0, 0, 0) }):Play()
		end
	end)
	task.delay(0.5, function()
		pcall(function()
			t.holder:Destroy()
		end)
	end)
end

local function toastArm(t, secs)
	t.gen = t.gen + 1
	local g = t.gen
	t.deadline = os.clock() + secs
	task.delay(secs, function()
		if t.alive and t.gen == g and not t.hover then
			toastDismiss(t)
		end
	end)
end

local activeSounds = {}
local function playSound()
	for i = #activeSounds, 1, -1 do
		local sd = activeSounds[i]
		if not sd or not sd.Parent then
			table.remove(activeSounds, i)
		end
	end
	if #activeSounds < 8 then
		local sd = make("Sound", {
			SoundId = NOTIF_SOUND_ID,
			Volume = 1,
			Parent = ss,
		})
		sd:Play()
		table.insert(activeSounds, sd)
		db:AddItem(sd, 5)
	end
end

local function sendNotif(title, subtitle, imageId, persistent, kindIdx)
	local host = getToastHost()
	local hasSub = subtitle ~= nil and tostring(subtitle) ~= ""
	local tag = hasSub and tostring(title or "") or ""
	local msg = hasSub and tostring(subtitle) or tostring(title or "Untitled")
	local k = KINDS[kindIdx or 1] or KINDS[1]
	local key = tag .. "|" .. msg
	local dur = k.dur + math.min(#msg / 60, 2)

	local ex = liveByKey[key]
	if ex and ex.alive and not persistent and not ex.persistent then
		ex.count = ex.count + 1
		toastFit(ex, true)
		if ex.hover then
			ex.remain = dur
		else
			toastArm(ex, dur)
		end
		return ex.handle
	end

	local hostW = host.AbsoluteSize.X > 0 and host.AbsoluteSize.X or TOAST_MAX_W
	toastOrder = toastOrder + 1

	local holder = make("Frame", {
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Size = UDim2.new(1, 0, 0, 0),
		LayoutOrder = toastOrder,
	}, host)

	local card = make("CanvasGroup", {
		BackgroundColor3 = BG,
		BackgroundTransparency = BG_ALPHA,
		BorderSizePixel = 0,
		GroupTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 28, 0, 0),
		Size = UDim2.new(0, 60, 0, MIN_H),
	}, holder)
	addCorner(card, 10)

	local img = iconId(imageId)
	local textX = PAD_X
	if img then
		textX = PAD_X + ICON_W
		make("ImageLabel", {
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0, PAD_X + 7, 0.5, 0),
			Size = UDim2.new(0, 16, 0, 16),
			Image = img,
			ImageColor3 = k.col,
		}, card)
	end

	local textLabel = make("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, textX, 0, 0),
		Size = UDim2.new(0, 10, 1, 0),
		FontFace = ff(W.Medium),
		TextSize = TEXT_SIZE,
		TextColor3 = BODY,
		TextWrapped = true,
		RichText = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		Text = "",
	}, card)

	local hit = make("TextButton", {
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 1, 0),
		ZIndex = 5,
	}, card)

	local t = {
		alive = true,
		gen = 0,
		count = 1,
		hover = false,
		persistent = persistent and true or false,
		key = key,
		col = k.col,
		tagText = tag:upper(),
		msg = msg,
		maxW = math.min(hostW, TOAST_MAX_W),
		holder = holder,
		card = card,
		text = textLabel,
		hasIcon = img ~= nil,
		deadline = 0,
		remain = dur,
	}
	t.handle = {
		dismiss = function()
			toastDismiss(t)
		end,
	}
	liveByKey[key] = t
	live[#live + 1] = t

	hit.MouseButton1Click:Connect(function()
		toastDismiss(t)
	end)
	hit.MouseEnter:Connect(function()
		if not t.alive or t.hover then
			return
		end
		t.hover = true
		t.gen = t.gen + 1
		t.remain = math.max(t.deadline - os.clock(), 1.2)
		tw:Create(card, HOVER_TI, { BackgroundTransparency = BG_ALPHA_HOVER }):Play()
	end)
	hit.MouseLeave:Connect(function()
		if not t.alive or not t.hover then
			return
		end
		t.hover = false
		tw:Create(card, HOVER_TI, { BackgroundTransparency = BG_ALPHA }):Play()
		if not t.persistent then
			toastArm(t, t.remain)
		end
	end)

	toastFit(t, false)
	tw:Create(holder, RESIZE_TI, { Size = t.holderSize }):Play()
	tw:Create(card, IN_FADE, { GroupTransparency = 0 }):Play()
	tw:Create(card, IN_SLIDE, { Position = UDim2.new(1, 0, 0, 0) }):Play()

	if NOTIF_SOUND then
		playSound()
	end

	while #live > MAX_TOASTS do
		toastDismiss(live[1])
	end
	if not t.persistent then
		toastArm(t, dur)
	end
	return t.handle
end

-- window --------------------------------------------------------------------
function LibClass.new(title, hideKey)
	local self = setmetatable({}, LibClass)
	self._conns = {}
	self._dyn = {}
	self._closed = false
	self._listening = false
	self._toggles = {}
	self._keybinds = {}
	self._closeCallbacks = {}
	self._popups = {}
	self._resizePending = false
	self._userResized = false
	self._minimized = false
	self._animating = false
	self._manualWidth = 300
	self._manualHeight = 300
	self._tabs = {}
	self._activeTab = nil
	self._activeTweens = {}
	self._hideKey = hideKey or Enum.KeyCode.RightShift
	self._orderCounter = makeOrderCounter()
	self._destroyed = false
	self._shown = false
	self._showGen = 0

	local function conn(signal, fn)
		local c = signal:Connect(fn)
		table.insert(self._conns, c)
		return c
	end
	self._conn = conn

	local titleKey = title or "__untitled__"
	self._titleKey = titleKey

	local old = activeInstances[titleKey]
	if old then
		activeInstances[titleKey] = nil
		for _, o in ipairs(old) do
			o:_close(true)
		end
	end
	activeInstances[titleKey] = { self }

	guiCounter = guiCounter + 1
	local guiName = "AK_ADMIN_LIB_" .. guiCounter .. "_" .. hs:GenerateGUID(false):gsub("-", ""):sub(1, 12)
	self.screenGui = makeScreenGui(guiName)

	self.mainFrame = make("CanvasGroup", {
		Name = "window",
		BackgroundColor3 = BG,
		BackgroundTransparency = GLASS,
		BorderSizePixel = 0,
		GroupTransparency = 1,
		Visible = false,
		Position = UDim2.new(0.5, -150, 0.5, -200),
		Size = UDim2.new(0, 300, 0, HEAD_H),
	}, self.screenGui)
	addCorner(self.mainFrame, 14)
	addStroke(self.mainFrame, TEXT, 1, 0.9)
	self._scale = make("UIScale", { Scale = 0.95 }, self.mainFrame)

	-- title bar
	self.titleBar = make("Frame", {
		Name = "head",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, HEAD_H),
	}, self.mainFrame)

	local titleX = 14
	if LOGO ~= "" then
		make("ImageLabel", {
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0, 23, 0.5, 0),
			Size = UDim2.new(0, 18, 0, 18),
			Rotation = 45,
			Image = LOGO,
			ImageColor3 = ACCENT,
		}, self.titleBar)
		titleX = 40
	end

	make("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, titleX, 0, 0),
		Size = UDim2.new(1, -(titleX + 64), 1, 0),
		FontFace = ff(W.SemiBold),
		TextSize = 13,
		TextColor3 = TEXT,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = title and tostring(title) or "",
	}, self.titleBar)

	self.minimizeBtn = make("TextButton", {
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -32, 0, 0),
		Size = UDim2.new(0, 28, 1, 0),
		FontFace = ff(W.Medium),
		TextSize = 14,
		TextColor3 = DIM,
		Text = "-",
	}, self.titleBar)

	self.closeBtn = make("TextButton", {
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -4, 0, 0),
		Size = UDim2.new(0, 28, 1, 0),
		FontFace = ff(W.Medium),
		TextSize = 13,
		TextColor3 = DIM,
		Text = "x",
	}, self.titleBar)

	-- content
	self.contentFrame = make("Frame", {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, HEAD_H),
		Size = UDim2.new(1, 0, 1, -HEAD_H),
	}, self.mainFrame)

	make("Frame", {
		BackgroundColor3 = TEXT,
		BackgroundTransparency = 0.92,
		BorderSizePixel = 0,
		Position = UDim2.new(0, 10, 0, 0),
		Size = UDim2.new(1, -20, 0, 1),
	}, self.contentFrame)

	self.tabContainer = make("Frame", {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 10, 0, 6),
		Size = UDim2.new(1, -20, 0, 28),
		Visible = false,
	}, self.contentFrame)
	make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, self.tabContainer)

	self.scrollFrame = make("ScrollingFrame", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.new(0, 0, 0, 4),
		Size = UDim2.new(1, 0, 1, -8),
		ScrollBarThickness = 2,
		ScrollBarImageColor3 = TEXT,
		ScrollBarImageTransparency = 0.8,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		CanvasSize = UDim2.new(0, 0, 0, 0),
	}, self.contentFrame)

	self.listLayout = make("UIListLayout", {
		Padding = UDim.new(0, 2),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, self.scrollFrame)
	make("UIPadding", {
		PaddingTop = UDim.new(0, 2),
		PaddingBottom = UDim.new(0, 2),
		PaddingLeft = UDim.new(0, 6),
		PaddingRight = UDim.new(0, 8),
	}, self.scrollFrame)

	-- resize handle (corner mark inside the window)
	self.resizeHandle = make("Frame", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.new(1, -20, 1, -20),
		Size = UDim2.new(0, 20, 0, 20),
		ZIndex = 10,
	}, self.mainFrame)
	local rLine1 = make("Frame", {
		BackgroundColor3 = DIM,
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
		Position = UDim2.new(0, 6, 1, -6),
		Size = UDim2.new(0, 10, 0, 2),
		ZIndex = 11,
	}, self.resizeHandle)
	addCorner(rLine1, 1)
	local rLine2 = make("Frame", {
		BackgroundColor3 = DIM,
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
		Position = UDim2.new(1, -6, 0, 6),
		Size = UDim2.new(0, 2, 0, 10),
		ZIndex = 11,
	}, self.resizeHandle)
	addCorner(rLine2, 1)

	local minW, minH = 200, 100

	conn(self.resizeHandle.InputBegan, function(inp)
		if not isPress(inp) or self._resizing then
			return
		end
		self._resizing = true
		self._userResized = true
		local origin = inp.Position
		local startSize = self.mainFrame.AbsoluteSize
		local moveConn, endConn
		local function finish()
			self._resizing = false
			if moveConn then
				moveConn:Disconnect()
			end
			if endConn then
				endConn:Disconnect()
			end
		end
		moveConn = ui.InputChanged:Connect(function(i)
			if not isMove(i) then
				return
			end
			if i.UserInputType == Enum.UserInputType.Touch and i ~= inp then
				return
			end
			local d = i.Position - origin
			local sg = self.screenGui.AbsoluteSize
			local ap = self.mainFrame.AbsolutePosition
			local maxW = math.max(minW, sg.X - ap.X - 10)
			local maxH = math.max(minH, sg.Y - ap.Y - 10)
			local newW = math.clamp(startSize.X + d.X, minW, maxW)
			local newH = math.clamp(startSize.Y + d.Y, minH, maxH)
			self._manualWidth = newW
			self._manualHeight = newH
			self.mainFrame.Size = UDim2.new(0, newW, 0, newH)
			self:_updateScroll()
		end)
		endConn = inp.Changed:Connect(function()
			if inp.UserInputState == Enum.UserInputState.End then
				finish()
			end
		end)
		table.insert(self._dyn, moveConn)
		table.insert(self._dyn, endConn)
	end)

	conn(self.resizeHandle.MouseEnter, function()
		tween(rLine1, { BackgroundTransparency = 0 }, 0.1)
		tween(rLine2, { BackgroundTransparency = 0 }, 0.1)
	end)
	conn(self.resizeHandle.MouseLeave, function()
		tween(rLine1, { BackgroundTransparency = 0.5 }, 0.1)
		tween(rLine2, { BackgroundTransparency = 0.5 }, 0.1)
	end)

	-- drag by the title bar
	conn(self.titleBar.InputBegan, function(inp)
		if not isPress(inp) or self._dragging then
			return
		end
		self._dragging = true
		local startIn, startPos = inp.Position, self.mainFrame.AbsolutePosition
		local moveConn, endConn
		local function finish()
			self._dragging = false
			if moveConn then
				moveConn:Disconnect()
			end
			if endConn then
				endConn:Disconnect()
			end
		end
		moveConn = ui.InputChanged:Connect(function(i)
			if not isMove(i) then
				return
			end
			if i.UserInputType == Enum.UserInputType.Touch and i ~= inp then
				return
			end
			local d = i.Position - startIn
			local sg = self.screenGui.AbsoluteSize
			local fs = self.mainFrame.AbsoluteSize
			local x = math.clamp(startPos.X + d.X, 0, math.max(0, sg.X - fs.X))
			local y = math.clamp(startPos.Y + d.Y, 0, math.max(0, sg.Y - fs.Y))
			self.mainFrame.Position = UDim2.fromOffset(x, y)
		end)
		endConn = inp.Changed:Connect(function()
			if inp.UserInputState == Enum.UserInputState.End then
				finish()
			end
		end)
		table.insert(self._dyn, moveConn)
		table.insert(self._dyn, endConn)
	end)

	-- title bar buttons
	conn(self.minimizeBtn.MouseButton1Click, function()
		self:minimize()
	end)
	conn(self.closeBtn.MouseButton1Click, function()
		self:_close(false)
	end)
	conn(self.minimizeBtn.MouseEnter, function()
		tween(self.minimizeBtn, { TextColor3 = TEXT }, 0.15)
	end)
	conn(self.minimizeBtn.MouseLeave, function()
		tween(self.minimizeBtn, { TextColor3 = DIM }, 0.15)
	end)
	conn(self.closeBtn.MouseEnter, function()
		tween(self.closeBtn, { TextColor3 = TEXT }, 0.15)
	end)
	conn(self.closeBtn.MouseLeave, function()
		tween(self.closeBtn, { TextColor3 = DIM }, 0.15)
	end)

	conn(ui.InputBegan, function(inp, gameProcessed)
		if gameProcessed then
			return
		end
		if self._closed then
			return
		end
		if inp.KeyCode == self._hideKey then
			self:_setShown(not self._shown)
		end
		if not self._listening then
			for _, kb in pairs(self._keybinds) do
				if inp.KeyCode == kb.keyCode then
					pcall(kb.callback)
				end
			end
		end
	end)

	conn(self.listLayout:GetPropertyChangedSignal("AbsoluteContentSize"), function()
		self:_scheduleResize()
	end)

	self:_updateScroll()
	self:_setShown(true)
	return self
end

function LibClass:_disconnectAll()
	for _, c in ipairs(self._conns) do
		if c and c.Connected then
			c:Disconnect()
		end
	end
	for _, c in ipairs(self._dyn) do
		if c and c.Connected then
			c:Disconnect()
		end
	end
	self._conns = {}
	self._dyn = {}
	self._closed = true
	self._listening = false
	self._destroyed = true
end

function LibClass:_closePopups()
	for _, fn in ipairs(self._popups) do
		pcall(fn)
	end
end

function LibClass:_setShown(show)
	if self._destroyed then
		return
	end
	self._shown = show
	self:_closePopups()
	self._showGen = self._showGen + 1
	local gen = self._showGen
	if show then
		self.mainFrame.Visible = true
		tween(self.mainFrame, { GroupTransparency = 0 }, 0.3)
		tween(self._scale, { Scale = 1 }, 0.4)
	else
		tween(self.mainFrame, { GroupTransparency = 1 }, 0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		tween(self._scale, { Scale = 0.95 }, 0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		task.delay(0.2, function()
			if gen == self._showGen and not self._shown and self.mainFrame and self.mainFrame.Parent then
				self.mainFrame.Visible = false
			end
		end)
	end
end

function LibClass:_close(instant)
	if self._closed then
		return
	end
	for _, fn in ipairs(self._closeCallbacks) do
		pcall(fn)
	end
	local list = activeInstances[self._titleKey]
	if list then
		for i, v in ipairs(list) do
			if v == self then
				table.remove(list, i)
				break
			end
		end
		if #list == 0 then
			activeInstances[self._titleKey] = nil
		end
	end
	self:_disconnectAll()
	self:_closePopups()
	local sg = self.screenGui
	if instant or not self.mainFrame or not self.mainFrame.Parent then
		if sg and sg.Parent then
			sg:Destroy()
		end
		return
	end
	tween(self.mainFrame, { GroupTransparency = 1 }, 0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	tween(self._scale, { Scale = 0.95 }, 0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	task.delay(0.2, function()
		if sg and sg.Parent then
			sg:Destroy()
		end
	end)
end

-- layout --------------------------------------------------------------------
function LibClass:_scheduleResize()
	if self._resizePending then
		return
	end
	self._resizePending = true
	task.defer(function()
		self._resizePending = false
		if self._destroyed then
			return
		end
		if not self.mainFrame or not self.mainFrame.Parent then
			return
		end
		self:resize()
	end)
end

function LibClass:_contentSize()
	local lay = self._activeTab and self._activeTab.listLayout or self.listLayout
	return lay.AbsoluteContentSize.Y + 8
end

function LibClass:_calcHeight()
	local top = self.tabContainer.Visible and TAB_OFF or 4
	local area = math.min(top + self:_contentSize() + 4, 460)
	return math.max(HEAD_H + area, 84)
end

function LibClass:_updateScroll()
	local top = self.tabContainer.Visible and TAB_OFF or 4
	self.scrollFrame.Position = UDim2.new(0, 0, 0, top)
	self.scrollFrame.Size = UDim2.new(1, 0, 1, -(top + 4))
	self.scrollFrame.CanvasSize = UDim2.new(0, 0, 0, self:_contentSize())
end

function LibClass:resize()
	if self._minimized or self._destroyed then
		return
	end
	self:_updateScroll()
	if self._userResized then
		return
	end

	local finalH = self:_calcHeight()
	local curSize = self.mainFrame.Size

	if math.abs(curSize.Y.Offset - finalH) > 0.5 then
		for _, t in ipairs(self._activeTweens) do
			pcall(function()
				t:Cancel()
			end)
		end
		self._activeTweens = {}
		local t = tween(self.mainFrame, { Size = UDim2.new(0, curSize.X.Offset, 0, finalH) }, 0.2)
		table.insert(self._activeTweens, t)
		t.Completed:Connect(function()
			for i, v in ipairs(self._activeTweens) do
				if v == t then
					table.remove(self._activeTweens, i)
					break
				end
			end
		end)
	end
end

function LibClass:minimize()
	if self._animating or self._destroyed then
		return
	end
	self._animating = true

	if not self._minimized then
		self._minimized = true
		self.minimizeBtn.Text = "+"
		self.resizeHandle.Visible = false
		self:_closePopups()
		local cw = self.mainFrame.AbsoluteSize.X
		local t = tween(self.mainFrame, { Size = UDim2.new(0, cw, 0, HEAD_H) }, 0.3)
		t.Completed:Connect(function()
			if self._minimized then
				self.contentFrame.Visible = false
			end
			self._animating = false
		end)
	else
		self._minimized = false
		self.minimizeBtn.Text = "-"
		self.contentFrame.Visible = true
		self.resizeHandle.Visible = true
		local curW = self.mainFrame.AbsoluteSize.X
		local targetH
		if self._userResized then
			curW = self._manualWidth
			targetH = self._manualHeight
		else
			targetH = self:_calcHeight()
		end
		self:_updateScroll()
		local t = tween(self.mainFrame, { Size = UDim2.new(0, curW, 0, targetH) }, 0.3)
		t.Completed:Connect(function()
			self:_updateScroll()
			self._animating = false
		end)
	end
end

-- tabs ----------------------------------------------------------------------
function LibClass:addTab(name)
	local tabData = {
		name = name,
		lib = self,
		items = {},
		orderCounter = makeOrderCounter(),
	}

	local btn = make("TextButton", {
		AutoButtonColor = false,
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = CHIP,
		BackgroundTransparency = 1,
		Text = "  " .. tostring(name) .. "  ",
		TextColor3 = DIM,
		TextSize = 12,
		FontFace = ff(W.Medium),
		BorderSizePixel = 0,
		LayoutOrder = #self._tabs + 1,
	}, self.tabContainer)
	addCorner(btn, 8)
	tabData.btn = btn

	tabData.frame = make("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		BackgroundTransparency = 1,
		Visible = false,
	}, self.scrollFrame)

	tabData.listLayout = make("UIListLayout", {
		Padding = UDim.new(0, 2),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, tabData.frame)

	make("UIPadding", {
		PaddingTop = UDim.new(0, 2),
		PaddingBottom = UDim.new(0, 4),
	}, tabData.frame)

	local libRef = self
	self._conn(tabData.listLayout:GetPropertyChangedSignal("AbsoluteContentSize"), function()
		if libRef._destroyed then
			return
		end
		libRef:_scheduleResize()
		tabData.frame.Size = UDim2.new(1, 0, 0, tabData.listLayout.AbsoluteContentSize.Y + 8)
	end)

	table.insert(self._tabs, tabData)
	self.tabContainer.Visible = #self._tabs > 1

	if self.tabContainer.Visible then
		self.scrollFrame.Parent = self.contentFrame
		self.listLayout.Parent = nil
	end

	self._conn(btn.MouseEnter, function()
		if self._activeTab ~= tabData then
			tween(btn, { TextColor3 = BODY }, 0.12)
		end
	end)
	self._conn(btn.MouseLeave, function()
		if self._activeTab ~= tabData then
			tween(btn, { TextColor3 = DIM }, 0.12)
		end
	end)
	self._conn(btn.MouseButton1Click, function()
		self:switchTab(tabData)
	end)

	if #self._tabs == 1 then
		self:switchTab(tabData)
	end

	self:resize()
	return tabData
end

function LibClass:switchTab(tabData)
	for _, other in pairs(self._tabs) do
		other.frame.Visible = false
		tween(other.btn, {
			BackgroundTransparency = 1,
			TextColor3 = DIM,
		}, 0.15)
	end
	tabData.frame.Visible = true
	tween(tabData.btn, {
		BackgroundTransparency = 0.55,
		TextColor3 = TEXT,
	}, 0.15)
	self._activeTab = tabData
	self:_closePopups()
	self:_updateScroll()
	self:resize()
end

function LibClass:_getTarget()
	if self._activeTab then
		return self._activeTab.frame, self._activeTab.listLayout, self._activeTab.orderCounter()
	end
	return self.scrollFrame, self.listLayout, self._orderCounter()
end

-- button --------------------------------------------------------------------
function LibClass:addButton(name, callback)
	local parent, _, layoutOrder = self:_getTarget()
	local row = makeRow(parent, layoutOrder)

	local btn = make("TextButton", {
		AutoButtonColor = false,
		Size = UDim2.new(1, 0, 0, 32),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = CHIP,
		BackgroundTransparency = CHIP_ALPHA,
		Text = tostring(name),
		TextColor3 = BODY,
		TextSize = 13,
		FontFace = ff(W.SemiBold),
		BorderSizePixel = 0,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
	}, row)
	make("UIPadding", {
		PaddingTop = UDim.new(0, 6),
		PaddingBottom = UDim.new(0, 6),
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 8),
	}, btn)
	addCorner(btn, 8)
	local edge = addStroke(btn, ACCENT, 1, 1)

	self._conn(btn.MouseEnter, function()
		tween(btn, { BackgroundTransparency = 0.45 }, 0.15)
	end)
	self._conn(btn.MouseLeave, function()
		tween(btn, { BackgroundTransparency = CHIP_ALPHA }, 0.15)
	end)
	self._conn(btn.MouseButton1Click, function()
		edge.Transparency = 0.25
		tween(edge, { Transparency = 1 }, 0.35)
		if callback then
			pcall(callback)
		end
	end)

	register(self, row)

	return {
		setText = function(text)
			btn.Text = text
		end,
		getText = function()
			return btn.Text
		end,
	}
end

-- toggle --------------------------------------------------------------------
function LibClass:addToggle(name, default, callback)
	local parent, _, layoutOrder = self:_getTarget()
	local row = makeRow(parent, layoutOrder, "TextButton")
	local state = default and true or false

	local inner = makeSideBody(row)
	makeRowLabel(inner, name, UDim2.new(1, -38, 0, ROW_H - 8), 1)

	local track = make("Frame", {
		Size = UDim2.new(0, 38, 0, 20),
		BackgroundColor3 = state and ACCENT or CHIP,
		BackgroundTransparency = state and 0 or 0.35,
		BorderSizePixel = 0,
		LayoutOrder = 2,
	}, inner)
	addPill(track)

	local knob = make("Frame", {
		Size = UDim2.new(0, 14, 0, 14),
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, state and 21 or 3, 0.5, 0),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
	}, track)
	addPill(knob)

	local function updateVisual(val)
		tween(track, {
			BackgroundColor3 = val and ACCENT or CHIP,
			BackgroundTransparency = val and 0 or 0.35,
		}, 0.2)
		tween(knob, { Position = UDim2.new(0, val and 21 or 3, 0.5, 0) }, 0.2)
	end

	local function setValue(val, fireCallback)
		state = val and true or false
		updateVisual(state)
		if fireCallback and callback then
			pcall(callback, state)
		end
	end

	self._conn(row.MouseEnter, function()
		tween(row, { BackgroundTransparency = 0.94 }, 0.12)
	end)
	self._conn(row.MouseLeave, function()
		tween(row, { BackgroundTransparency = 1 }, 0.12)
	end)
	self._conn(row.MouseButton1Click, function()
		setValue(not state, true)
	end)

	register(self, row)

	local obj = {}
	local mt = {}
	mt.__index = function(_, k)
		if k == "Value" then
			return state
		end
		return nil
	end
	mt.__newindex = function(_, k, v)
		if k == "Value" then
			setValue(v, false)
		else
			rawset(obj, k, v)
		end
	end
	setmetatable(obj, mt)

	obj.set = function(v, silent)
		setValue(v, not silent)
	end
	obj.get = function()
		return state
	end

	self._toggles[name] = obj
	return obj
end

-- slider --------------------------------------------------------------------
function LibClass:addSlider(name, min, max, default, step, callback)
	if type(step) == "function" then
		callback = step
		step = 1
	end
	step = (type(step) == "number" and step > 0) and step or 1
	if min >= max then
		return {
			set = function() end,
			get = function()
				return min
			end,
		}
	end

	local range = max - min
	local steps = math.round(range / step)
	local correctedMax = min + steps * step
	if correctedMax <= min then
		correctedMax = min + step
	end

	local parent, _, layoutOrder = self:_getTarget()
	local row = makeRow(parent, layoutOrder)
	local current = math.clamp(default or min, min, correctedMax)
	current = min + math.round((current - min) / step) * step

	local inner = make("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, row)
	make("UIListLayout", {
		Padding = UDim.new(0, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, inner)

	local headerRow = make("Frame", {
		Size = UDim2.new(1, 0, 0, 24),
		BackgroundTransparency = 1,
		LayoutOrder = 1,
	}, inner)

	make("TextLabel", {
		Size = UDim2.new(1, -64, 1, 0),
		BackgroundTransparency = 1,
		Text = tostring(name),
		TextColor3 = BODY,
		TextSize = 13,
		FontFace = ff(W.Medium),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, headerRow)

	local valueChip = makeChip(headerRow, UDim2.new(0, 58, 0, 22))
	valueChip.AnchorPoint = Vector2.new(1, 0.5)
	valueChip.Position = UDim2.new(1, 0, 0.5, 0)
	local valueLabel = make("TextLabel", {
		Size = UDim2.new(1, 0, 1, 0),
		BackgroundTransparency = 1,
		Text = fmtNum(current),
		TextColor3 = BODY,
		TextSize = 12,
		FontFace = ff(W.SemiBold),
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, valueChip)

	local sliderRow = make("Frame", {
		Size = UDim2.new(1, 0, 0, 18),
		BackgroundTransparency = 1,
		LayoutOrder = 2,
	}, inner)

	local track = make("Frame", {
		Size = UDim2.new(1, -14, 0, 4),
		Position = UDim2.new(0, 7, 0.5, -2),
		BackgroundColor3 = CHIP,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
	}, sliderRow)
	addPill(track)

	local function getProgress(val)
		return (val - min) / (correctedMax - min)
	end

	local fill = make("Frame", {
		Size = UDim2.new(getProgress(current), 0, 1, 0),
		BackgroundColor3 = ACCENT,
		BorderSizePixel = 0,
	}, track)
	addPill(fill)

	local knob = make("Frame", {
		Size = UDim2.new(0, 14, 0, 14),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(getProgress(current), 0, 0.5, 0),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
		ZIndex = 3,
	}, track)
	addPill(knob)

	local hit = make("TextButton", {
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 1, 0),
		ZIndex = 4,
	}, sliderRow)

	local function snapValue(raw)
		local stepped = min + math.round((raw - min) / step) * step
		return math.clamp(stepped, min, correctedMax)
	end

	local function paint(v)
		local p = getProgress(v)
		fill.Size = UDim2.new(p, 0, 1, 0)
		knob.Position = UDim2.new(p, 0, 0.5, 0)
		valueLabel.Text = fmtNum(v)
	end

	local function applyValue(x)
		local w = math.max(track.AbsoluteSize.X, 1)
		local ratio = math.clamp((x - track.AbsolutePosition.X) / w, 0, 1)
		local snapped = snapValue(min + ratio * (correctedMax - min))
		if snapped == current then
			return
		end
		current = snapped
		paint(current)
		if callback then
			pcall(callback, snapped)
		end
	end

	local sliderDragging = false
	self._conn(ui.InputChanged, function(inp)
		if sliderDragging and isMove(inp) then
			applyValue(inp.Position.X)
		end
	end)
	self._conn(ui.InputEnded, function(inp)
		if isPress(inp) then
			sliderDragging = false
		end
	end)
	self._conn(hit.InputBegan, function(inp)
		if isPress(inp) then
			sliderDragging = true
			applyValue(inp.Position.X)
		end
	end)

	register(self, row)

	return {
		set = function(v)
			current = snapValue(v)
			paint(current)
		end,
		get = function()
			return current
		end,
	}
end

-- text box ------------------------------------------------------------------
function LibClass:addTextBox(name, placeholder, maxLength, callback)
	if type(maxLength) == "function" then
		callback = maxLength
		maxLength = 200
	end
	maxLength = maxLength or 200

	local parent, _, layoutOrder = self:_getTarget()
	local row = makeRow(parent, layoutOrder)

	local inner = make("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, row)
	make("UIListLayout", {
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, inner)

	make("TextLabel", {
		Size = UDim2.new(1, 0, 0, 16),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Text = tostring(name),
		TextColor3 = BODY,
		TextSize = 13,
		FontFace = ff(W.Medium),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
		LayoutOrder = 1,
	}, inner)

	local chip = makeChip(inner, UDim2.new(1, 0, 0, 28))
	chip.LayoutOrder = 2
	local chipStroke = addStroke(chip, ACCENT, 1, 1)

	local box = make("TextBox", {
		Size = UDim2.new(1, -20, 1, 0),
		Position = UDim2.new(0, 10, 0, 0),
		BackgroundTransparency = 1,
		PlaceholderText = placeholder or "",
		Text = "",
		TextColor3 = BODY,
		PlaceholderColor3 = DIM,
		TextSize = 13,
		FontFace = ff(W.SemiBold),
		TextXAlignment = Enum.TextXAlignment.Left,
		ClearTextOnFocus = false,
		MultiLine = false,
		ClipsDescendants = true,
	}, chip)

	self._conn(box:GetPropertyChangedSignal("Text"), function()
		if #box.Text > maxLength then
			box.Text = box.Text:sub(1, maxLength)
		end
	end)
	self._conn(box.Focused, function()
		tween(chipStroke, { Transparency = 0.25 }, 0.2)
	end)
	self._conn(box.FocusLost, function(enterPressed)
		tween(chipStroke, { Transparency = 1 }, 0.2)
		if enterPressed and callback then
			pcall(callback, box.Text)
		end
	end)

	register(self, row)

	return {
		get = function()
			return box.Text
		end,
		set = function(v)
			box.Text = tostring(v):sub(1, maxLength)
		end,
		clear = function()
			box.Text = ""
		end,
	}
end

-- dropdown ------------------------------------------------------------------
function LibClass:addDropdown(name, options, default, callback)
	if not options or #options == 0 then
		options = { "" }
	end

	local parent, _, layoutOrder = self:_getTarget()
	local row = makeRow(parent, layoutOrder)
	local isOpen = false
	local selected = default or options[1]
	local currentOptions = { table.unpack(options) }

	local function dropText(v)
		return tostring(v) .. "  v"
	end

	local inner = makeSideBody(row)
	makeRowLabel(inner, name, UDim2.new(0.5, 0, 0, ROW_H - 8), 1)

	local dropBtn = make("TextButton", {
		AutoButtonColor = false,
		Size = UDim2.new(0.5, 0, 0, 28),
		BackgroundColor3 = CHIP,
		BackgroundTransparency = CHIP_ALPHA,
		Text = dropText(selected),
		TextColor3 = BODY,
		TextSize = 12,
		FontFace = ff(W.Medium),
		BorderSizePixel = 0,
		TextTruncate = Enum.TextTruncate.AtEnd,
		LayoutOrder = 2,
	}, inner)
	addCorner(dropBtn, 8)
	local dropStroke = addStroke(dropBtn, ACCENT, 1, 1)

	local catcher = make("TextButton", {
		Name = "catcher",
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 1, 0),
		ZIndex = 29,
		Visible = false,
	}, self.screenGui)

	local panel = make("Frame", {
		BackgroundColor3 = BG,
		BackgroundTransparency = POPUP_GLASS,
		BorderSizePixel = 0,
		ZIndex = 30,
		Visible = false,
		Size = UDim2.new(0, 140, 0, 10),
	}, self.screenGui)
	addCorner(panel, 12)
	addStroke(panel, TEXT, 1, 0.9)

	local list = make("ScrollingFrame", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 1, 0),
		ScrollBarThickness = 2,
		ScrollBarImageColor3 = TEXT,
		ScrollBarImageTransparency = 0.8,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		ZIndex = 31,
	}, panel)
	make("UIPadding", {
		PaddingTop = UDim.new(0, 6),
		PaddingBottom = UDim.new(0, 6),
		PaddingLeft = UDim.new(0, 6),
		PaddingRight = UDim.new(0, 6),
	}, list)
	local panelLayout = make("UIListLayout", {
		Padding = UDim.new(0, 2),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, list)

	local optionConns = {}
	local optionConnSet = {}
	local optionBtns = {}

	local function relayoutPanel()
		if not panel.Parent then
			return
		end
		local vp = self.screenGui.AbsoluteSize
		local content = panelLayout.AbsoluteContentSize.Y + 12
		local ap, as = dropBtn.AbsolutePosition, dropBtn.AbsoluteSize
		local w = math.max(as.X, 120)
		local maxH = math.max(60, math.min(220, vp.Y - 20))
		local h = math.min(content, maxH)
		local below = ap.Y + as.Y + 4
		local y = (below + h > vp.Y - 6) and (ap.Y - h - 4) or below
		y = math.max(6, y)
		local x = math.clamp(ap.X + as.X - w, 6, math.max(6, vp.X - w - 6))
		panel.Size = UDim2.fromOffset(w, h)
		panel.Position = UDim2.fromOffset(x, y)
		list.CanvasSize = UDim2.new(0, 0, 0, content)
	end

	local function closePanel()
		isOpen = false
		panel.Visible = false
		catcher.Visible = false
		tween(dropStroke, { Transparency = 1 }, 0.15)
	end
	table.insert(self._popups, closePanel)

	local function paintSelection()
		for _, ob in ipairs(optionBtns) do
			if ob.btn and ob.btn.Parent then
				ob.btn.TextColor3 = (ob.value == selected) and ACCENT or BODY
			end
		end
	end

	local function buildOption(index, value)
		local optBtn = make("TextButton", {
			AutoButtonColor = false,
			Size = UDim2.new(1, 0, 0, 28),
			BackgroundColor3 = TEXT,
			BackgroundTransparency = 1,
			Text = tostring(value),
			TextColor3 = (value == selected) and ACCENT or BODY,
			TextSize = 12,
			FontFace = ff(W.Medium),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			BorderSizePixel = 0,
			ZIndex = 32,
			LayoutOrder = index,
		}, list)
		addCorner(optBtn, 8)
		make("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, optBtn)
		table.insert(optionBtns, { btn = optBtn, value = value })

		local c1 = optBtn.MouseEnter:Connect(function()
			tween(optBtn, { BackgroundTransparency = 0.9 }, 0.1)
		end)
		local c2 = optBtn.MouseLeave:Connect(function()
			tween(optBtn, { BackgroundTransparency = 1 }, 0.1)
		end)
		local c3 = optBtn.MouseButton1Click:Connect(function()
			selected = value
			dropBtn.Text = dropText(value)
			paintSelection()
			closePanel()
			if callback then
				pcall(callback, value)
			end
		end)

		for _, c in ipairs({ c1, c2, c3 }) do
			table.insert(optionConns, c)
			optionConnSet[c] = true
			table.insert(self._conns, c)
		end
	end

	local function clearOptions()
		for _, c in ipairs(optionConns) do
			if c and c.Connected then
				c:Disconnect()
			end
		end
		for i = #self._conns, 1, -1 do
			if optionConnSet[self._conns[i]] then
				table.remove(self._conns, i)
			end
		end
		optionConns = {}
		optionConnSet = {}
		optionBtns = {}
		for _, ch in pairs(list:GetChildren()) do
			if ch:IsA("TextButton") then
				ch:Destroy()
			end
		end
	end

	for i, v in ipairs(currentOptions) do
		buildOption(i, v)
	end

	self._conn(panelLayout:GetPropertyChangedSignal("AbsoluteContentSize"), function()
		if isOpen then
			relayoutPanel()
		end
	end)
	self._conn(catcher.MouseButton1Click, function()
		closePanel()
	end)
	self._conn(dropBtn.MouseEnter, function()
		tween(dropBtn, { BackgroundTransparency = 0.45 }, 0.15)
	end)
	self._conn(dropBtn.MouseLeave, function()
		tween(dropBtn, { BackgroundTransparency = CHIP_ALPHA }, 0.15)
	end)
	self._conn(dropBtn.MouseButton1Click, function()
		if isOpen then
			closePanel()
		else
			isOpen = true
			relayoutPanel()
			catcher.Visible = true
			panel.Visible = true
			tween(dropStroke, { Transparency = 0.25 }, 0.15)
		end
	end)
	self._conn(dropBtn:GetPropertyChangedSignal("AbsolutePosition"), function()
		if isOpen then
			relayoutPanel()
		end
	end)

	register(self, row)

	return {
		get = function()
			return selected
		end,
		set = function(v)
			selected = v
			dropBtn.Text = dropText(v)
			paintSelection()
		end,
		refresh = function(newOptions)
			if not newOptions or #newOptions == 0 then
				newOptions = { "" }
			end
			currentOptions = { table.unpack(newOptions) }
			clearOptions()
			for i, v in ipairs(currentOptions) do
				buildOption(i, v)
			end
			if isOpen then
				relayoutPanel()
			end
		end,
		destroy = function()
			closePanel()
			clearOptions()
			panel:Destroy()
			catcher:Destroy()
		end,
	}
end

-- keybind -------------------------------------------------------------------
function LibClass:addKeybind(name, defaultKey, callback)
	local parent, _, layoutOrder = self:_getTarget()
	local row = makeRow(parent, layoutOrder)
	local currentKey = defaultKey
	local isListening = false
	local listenConn = nil

	local inner = makeSideBody(row)
	makeRowLabel(inner, name, UDim2.new(1, -84, 0, ROW_H - 8), 1)

	local keyChip = make("TextButton", {
		AutoButtonColor = false,
		Size = UDim2.new(0, 84, 0, 26),
		BackgroundColor3 = CHIP,
		BackgroundTransparency = CHIP_ALPHA,
		Text = currentKey and currentKey.Name or "None",
		TextColor3 = currentKey and ACCENT or DIM,
		TextSize = 12,
		FontFace = ff(W.SemiBold),
		BorderSizePixel = 0,
		TextTruncate = Enum.TextTruncate.AtEnd,
		LayoutOrder = 2,
	}, inner)
	addCorner(keyChip, 8)
	local keyStroke = addStroke(keyChip, ACCENT, 1, 1)

	local function registerKey(keyCode)
		currentKey = keyCode
		self._keybinds[name] = { keyCode = keyCode, callback = callback or function() end }
	end

	local function clearKey()
		currentKey = nil
		keyChip.Text = "None"
		keyChip.TextColor3 = DIM
		self._keybinds[name] = nil
	end

	local function removeListenConn()
		if listenConn then
			if listenConn.Connected then
				listenConn:Disconnect()
			end
			local target = listenConn
			listenConn = nil
			for i = #self._conns, 1, -1 do
				if self._conns[i] == target then
					table.remove(self._conns, i)
					break
				end
			end
		end
	end

	local function stopListening()
		isListening = false
		self._listening = false
		removeListenConn()
		tween(keyStroke, { Transparency = 1 }, 0.15)
		keyChip.Text = currentKey and currentKey.Name or "None"
		keyChip.TextColor3 = currentKey and ACCENT or DIM
	end

	self._conn(keyChip.MouseEnter, function()
		if not isListening then
			tween(keyChip, { BackgroundTransparency = 0.45 }, 0.15)
		end
	end)
	self._conn(keyChip.MouseLeave, function()
		tween(keyChip, { BackgroundTransparency = CHIP_ALPHA }, 0.15)
	end)

	self._conn(keyChip.MouseButton1Click, function()
		if self._closed then
			return
		end
		if isListening then
			stopListening()
			clearKey()
			return
		end
		removeListenConn()
		isListening = true
		self._listening = true
		keyChip.Text = "..."
		keyChip.TextColor3 = WARN
		tween(keyStroke, { Transparency = 0.25 }, 0.15)

		listenConn = ui.InputBegan:Connect(function(inp, gameProcessed)
			if gameProcessed then
				return
			end
			if self._closed then
				stopListening()
				return
			end
			if inp.KeyCode ~= Enum.KeyCode.Unknown then
				isListening = false
				self._listening = false
				removeListenConn()
				registerKey(inp.KeyCode)
				tween(keyStroke, { Transparency = 1 }, 0.15)
				keyChip.Text = inp.KeyCode.Name
				keyChip.TextColor3 = ACCENT
			end
		end)
		table.insert(self._conns, listenConn)
	end)

	if defaultKey then
		registerKey(defaultKey)
	end

	register(self, row)

	return {
		get = function()
			return currentKey
		end,
		set = function(v)
			currentKey = v
			keyChip.Text = v and v.Name or "None"
			keyChip.TextColor3 = v and ACCENT or DIM
			if v then
				registerKey(v)
			else
				clearKey()
			end
		end,
	}
end

-- hold button ---------------------------------------------------------------
function LibClass:addHoldButton(name, keyCode, holdDuration, onActive, onInactive)
	holdDuration = holdDuration or 1
	local parent, _, layoutOrder = self:_getTarget()
	local row = makeRow(parent, layoutOrder)
	local isHolding = false
	local isActive = false
	local holdThread = nil
	local mouseHolding = false
	local keyHolding = false

	local inner = make("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, row)
	make("UIListLayout", {
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, inner)

	local topRow = make("Frame", {
		Size = UDim2.new(1, 0, 0, 24),
		BackgroundTransparency = 1,
		LayoutOrder = 1,
	}, inner)

	make("TextLabel", {
		Size = UDim2.new(1, -110, 1, 0),
		BackgroundTransparency = 1,
		Text = tostring(name),
		TextColor3 = BODY,
		TextSize = 13,
		FontFace = ff(W.Medium),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, topRow)

	local keyLabel = make("TextLabel", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.new(0, 106, 1, 0),
		BackgroundTransparency = 1,
		Text = keyCode and ("[" .. keyCode.Name .. "] or [Mouse]") or "[Hold]",
		TextColor3 = DIM,
		TextSize = 11,
		FontFace = ff(W.Medium),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, topRow)

	local barBg = make("Frame", {
		Size = UDim2.new(1, 0, 0, 4),
		BackgroundColor3 = CHIP,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		LayoutOrder = 2,
	}, inner)
	addPill(barBg)

	local barFill = make("Frame", {
		Size = UDim2.new(0, 0, 1, 0),
		BackgroundColor3 = ACCENT,
		BorderSizePixel = 0,
	}, barBg)
	addPill(barFill)

	local statusLabel = make("TextLabel", {
		Size = UDim2.new(1, 0, 0, 14),
		BackgroundTransparency = 1,
		Text = "Inactive",
		TextColor3 = DIM,
		TextSize = 11,
		FontFace = ff(W.Medium),
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = 3,
	}, inner)

	local holdBtn = make("TextButton", {
		Size = UDim2.new(1, 0, 1, 0),
		Position = UDim2.new(0, 0, 0, 0),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 5,
	}, row)

	local function paintActive(on)
		if statusLabel and statusLabel.Parent then
			statusLabel.Text = on and "Active" or "Inactive"
			statusLabel.TextColor3 = on and ACCENT or DIM
		end
	end

	local function stopHold()
		if holdThread then
			task.cancel(holdThread)
			holdThread = nil
		end
		isHolding = false
		isActive = false
		tween(barFill, { Size = UDim2.new(0, 0, 1, 0) }, 0.2)
		paintActive(false)
		if onInactive then
			pcall(onInactive)
		end
	end

	local function startHold()
		if isHolding then
			return
		end
		isHolding = true
		isActive = true
		paintActive(true)
		if onActive then
			pcall(onActive)
		end
		holdThread = task.spawn(function()
			local startTime = tick()
			while isHolding do
				local elapsed = tick() - startTime
				local progress = math.clamp(elapsed / holdDuration, 0, 1)
				if barFill and barFill.Parent then
					barFill.Size = UDim2.new(progress, 0, 1, 0)
				end
				task.wait()
			end
		end)
	end

	self._conn(holdBtn.InputBegan, function(inp)
		if isPress(inp) then
			mouseHolding = true
			startHold()
		end
	end)

	self._conn(holdBtn.InputEnded, function(inp)
		if isPress(inp) then
			mouseHolding = false
			if not keyHolding then
				stopHold()
			end
		end
	end)

	if keyCode then
		self._conn(ui.InputBegan, function(inp, gameProcessed)
			if gameProcessed then
				return
			end
			if self._closed or self._listening then
				return
			end
			if inp.KeyCode == keyCode then
				keyHolding = true
				startHold()
			end
		end)

		self._conn(ui.InputEnded, function(inp)
			if inp.KeyCode == keyCode then
				keyHolding = false
				if not mouseHolding then
					stopHold()
				end
			end
		end)
	end

	register(self, row)

	return {
		isActive = function()
			return isActive
		end,
		setActive = function(val)
			isActive = val and true or false
			if isActive then
				if barFill and barFill.Parent then
					barFill.Size = UDim2.new(1, 0, 1, 0)
				end
			else
				if barFill and barFill.Parent then
					tween(barFill, { Size = UDim2.new(0, 0, 1, 0) }, 0.2)
				end
			end
			paintActive(isActive)
		end,
	}
end

-- section / separator / label / status --------------------------------------
function LibClass:addSection(name)
	local parent, _, layoutOrder = self:_getTarget()

	local sectionFrame = make("Frame", {
		Size = UDim2.new(1, 0, 0, 30),
		BackgroundTransparency = 1,
		LayoutOrder = layoutOrder,
	}, parent)
	make("TextLabel", {
		Position = UDim2.new(0, 8, 0, 0),
		Size = UDim2.new(1, -16, 1, -5),
		BackgroundTransparency = 1,
		Text = string.upper(tostring(name)),
		TextColor3 = DIM,
		TextSize = 11,
		FontFace = ff(W.SemiBold),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Bottom,
	}, sectionFrame)
	make("Frame", {
		Position = UDim2.new(0, 8, 1, -1),
		Size = UDim2.new(1, -16, 0, 1),
		BackgroundColor3 = TEXT,
		BackgroundTransparency = 0.92,
		BorderSizePixel = 0,
	}, sectionFrame)

	register(self, sectionFrame)
	return sectionFrame
end

function LibClass:addSeparator()
	local parent, _, layoutOrder = self:_getTarget()

	local sep = make("Frame", {
		Size = UDim2.new(1, 0, 0, 10),
		BackgroundTransparency = 1,
		LayoutOrder = layoutOrder,
	}, parent)
	make("Frame", {
		Position = UDim2.new(0, 8, 0.5, 0),
		Size = UDim2.new(1, -16, 0, 1),
		BackgroundColor3 = TEXT,
		BackgroundTransparency = 0.92,
		BorderSizePixel = 0,
	}, sep)

	register(self, sep)
	return sep
end

function LibClass:addLabel(text)
	local parent, _, layoutOrder = self:_getTarget()

	local labelFrame = make("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = layoutOrder,
	}, parent)
	make("UIPadding", {
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 8),
		PaddingTop = UDim.new(0, 4),
		PaddingBottom = UDim.new(0, 4),
	}, labelFrame)

	local textLabel = make("TextLabel", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Text = tostring(text),
		TextColor3 = DIM,
		TextSize = 12,
		FontFace = ff(W.Medium),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
	}, labelFrame)

	register(self, labelFrame)

	return {
		set = function(v)
			textLabel.Text = tostring(v)
		end,
		get = function()
			return textLabel.Text
		end,
	}
end

function LibClass:addStatus(name, initialValue)
	local parent, _, layoutOrder = self:_getTarget()
	local row = makeRow(parent, layoutOrder)

	local inner = makeSideBody(row)
	makeRowLabel(inner, name, UDim2.new(0.5, 0, 0, ROW_H - 8), 1)

	local valueLabel = make("TextLabel", {
		Size = UDim2.new(0.5, 0, 0, ROW_H - 8),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Text = initialValue or "-",
		TextColor3 = ACCENT,
		TextSize = 12,
		FontFace = ff(W.SemiBold),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextWrapped = true,
		LayoutOrder = 2,
	}, inner)

	register(self, row)

	return {
		set = function(v, color)
			valueLabel.Text = tostring(v)
			if color then
				valueLabel.TextColor3 = color
			end
		end,
		get = function()
			return valueLabel.Text
		end,
	}
end

-- player list ---------------------------------------------------------------
function LibClass:addPlayerList(labelOrCallback, callback)
	local toggleMode = false
	local actionLabel = "Select"
	local actionCallback = nil

	if type(labelOrCallback) == "function" then
		actionCallback = labelOrCallback
		toggleMode = true
	elseif type(labelOrCallback) == "string" then
		actionLabel = labelOrCallback
		actionCallback = callback
		toggleMode = false
	end

	local parent, _, layoutOrder = self:_getTarget()

	local wrapper = make("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = layoutOrder,
	}, parent)
	make("UIListLayout", {
		Padding = UDim.new(0, 0),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, wrapper)
	make("UIPadding", {
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 8),
	}, wrapper)

	local header = make("Frame", {
		Size = UDim2.new(1, 0, 0, 32),
		BackgroundTransparency = 1,
		LayoutOrder = 1,
	}, wrapper)

	local countLabel = make("TextLabel", {
		Size = UDim2.new(1, -76, 1, 0),
		BackgroundTransparency = 1,
		Text = "Players  " .. #pl:GetPlayers(),
		TextColor3 = DIM,
		TextSize = 11,
		FontFace = ff(W.SemiBold),
		TextXAlignment = Enum.TextXAlignment.Left,
	}, header)

	local refreshBtn = make("TextButton", {
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.new(0, 68, 0, 22),
		BackgroundColor3 = CHIP,
		BackgroundTransparency = CHIP_ALPHA,
		Text = "Refresh",
		TextColor3 = BODY,
		TextSize = 11,
		FontFace = ff(W.SemiBold),
		BorderSizePixel = 0,
	}, header)
	addCorner(refreshBtn, 8)

	local listFrame = make("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 2,
	}, wrapper)
	make("UIListLayout", {
		Padding = UDim.new(0, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, listFrame)
	make("UIPadding", {
		PaddingTop = UDim.new(0, 2),
		PaddingBottom = UDim.new(0, 4),
	}, listFrame)

	local libRef = self
	local selectedPlayer = nil
	local cardMap = {}
	local pendingThumbs = {}
	local buildConns = {}
	local buildConnsSet = {}

	local function paintCard(card, selectedState)
		tween(card, {
			BackgroundColor3 = selectedState and ACCENT or CHIP,
			BackgroundTransparency = selectedState and 0.78 or 0.8,
		}, 0.15)
	end

	local function buildList()
		for _, c in ipairs(buildConns) do
			if c and c.Connected then
				c:Disconnect()
			end
		end
		for i = #libRef._conns, 1, -1 do
			if buildConnsSet[libRef._conns[i]] then
				table.remove(libRef._conns, i)
			end
		end
		buildConns = {}
		buildConnsSet = {}

		local function buildConn(signal, fn)
			local c = signal:Connect(fn)
			table.insert(buildConns, c)
			buildConnsSet[c] = true
			table.insert(libRef._conns, c)
			return c
		end

		for _, pending in ipairs(pendingThumbs) do
			pending.cancelled = true
		end
		pendingThumbs = {}

		selectedPlayer = nil
		cardMap = {}

		for _, ch in pairs(listFrame:GetChildren()) do
			if not ch:IsA("UIListLayout") and not ch:IsA("UIPadding") then
				ch:Destroy()
			end
		end

		local players = pl:GetPlayers()
		countLabel.Text = "Players  " .. #players

		for idx, player in ipairs(players) do
			local card = make("Frame", {
				Size = UDim2.new(1, 0, 0, 48),
				BackgroundColor3 = CHIP,
				BackgroundTransparency = 0.8,
				BorderSizePixel = 0,
				LayoutOrder = idx,
			}, listFrame)
			addCorner(card, 10)
			cardMap[player] = card

			local thumbImg = make("ImageLabel", {
				Size = UDim2.new(0, 34, 0, 34),
				Position = UDim2.new(0, 8, 0.5, -17),
				BackgroundColor3 = CHIP,
				BackgroundTransparency = 0.5,
				BorderSizePixel = 0,
				Image = "",
			}, card)
			addPill(thumbImg)

			local textRight = (not toggleMode and actionCallback) and -134 or -58

			make("TextLabel", {
				Size = UDim2.new(1, textRight, 0, 18),
				Position = UDim2.new(0, 52, 0, 7),
				BackgroundTransparency = 1,
				Text = player.DisplayName,
				TextColor3 = BODY,
				TextSize = 13,
				FontFace = ff(W.SemiBold),
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
			}, card)

			make("TextLabel", {
				Size = UDim2.new(1, textRight, 0, 14),
				Position = UDim2.new(0, 52, 0, 26),
				BackgroundTransparency = 1,
				Text = "@" .. player.Name,
				TextColor3 = DIM,
				TextSize = 11,
				FontFace = ff(W.Medium),
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
			}, card)

			if toggleMode then
				local clickBtn = make("TextButton", {
					Size = UDim2.new(1, 0, 1, 0),
					BackgroundTransparency = 1,
					Text = "",
					AutoButtonColor = false,
					ZIndex = 5,
				}, card)
				buildConn(clickBtn.MouseButton1Click, function()
					local prev = selectedPlayer
					if prev and cardMap[prev] and cardMap[prev].Parent then
						paintCard(cardMap[prev], false)
					end
					if prev == player then
						selectedPlayer = nil
						if actionCallback then
							pcall(actionCallback, player, false)
						end
					else
						selectedPlayer = player
						paintCard(card, true)
						if actionCallback then
							pcall(actionCallback, player, true)
						end
					end
				end)
			else
				if actionCallback then
					local actBtn = make("TextButton", {
						AutoButtonColor = false,
						Size = UDim2.new(0, 68, 0, 26),
						Position = UDim2.new(1, -76, 0.5, -13),
						BackgroundColor3 = CHIP,
						BackgroundTransparency = CHIP_ALPHA,
						Text = tostring(actionLabel),
						TextColor3 = BODY,
						TextSize = 12,
						FontFace = ff(W.SemiBold),
						BorderSizePixel = 0,
					}, card)
					addCorner(actBtn, 8)
					buildConn(actBtn.MouseEnter, function()
						tween(actBtn, { BackgroundTransparency = 0.45 }, 0.1)
					end)
					buildConn(actBtn.MouseLeave, function()
						tween(actBtn, { BackgroundTransparency = CHIP_ALPHA }, 0.1)
					end)
					buildConn(actBtn.MouseButton1Click, function()
						pcall(actionCallback, player)
					end)
				end
			end

			local thumbEntry = { cancelled = false }
			table.insert(pendingThumbs, thumbEntry)

			task.spawn(function()
				local ok, img = pcall(function()
					return pl:GetUserThumbnailAsync(
						player.UserId,
						Enum.ThumbnailType.HeadShot,
						Enum.ThumbnailSize.Size48x48
					)
				end)
				if not thumbEntry.cancelled and ok and thumbImg and thumbImg.Parent then
					pcall(function()
						thumbImg.Image = img
					end)
				end
			end)
		end

		libRef:resize()
	end

	buildList()

	self._conn(refreshBtn.MouseEnter, function()
		tween(refreshBtn, { BackgroundTransparency = 0.45 }, 0.1)
	end)
	self._conn(refreshBtn.MouseLeave, function()
		tween(refreshBtn, { BackgroundTransparency = CHIP_ALPHA }, 0.1)
	end)
	self._conn(refreshBtn.MouseButton1Click, function()
		buildList()
	end)

	register(self, wrapper)

	return {
		refresh = buildList,
		getSelected = function()
			return selectedPlayer
		end,
	}
end

-- misc ----------------------------------------------------------------------
function LibClass:onClose(fn)
	table.insert(self._closeCallbacks, fn)
end

function LibClass:addConnection(signal, fn)
	return self._conn(signal, fn)
end

function LibClass:notify(title, subtitle, imageId, persistent, kind)
	return sendNotif(title, subtitle, imageId, persistent, kind)
end

return LibClass
