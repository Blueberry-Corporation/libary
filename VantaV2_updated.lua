--[[
	Prison Life for VantaV2
	PlaceId 155615604 (and the VC-server place 135564683255158)

	Needs the VantaV2 library, loaded from the URL below. Set getgenv().VantaConfig before
	running this if you want to customise the GUI (see the VantaV2 README).

	Credits / license
	  * Modules derive from the Inhaler fork of Vape V4 (Night5449791/InhalerV4ForRoblox,
	    CC BY 4.0, https://creativecommons.org/licenses/by/4.0/) and Vape V4 (CC0 1.0).
	    Keep this credit when you redistribute the file.

	Not included on purpose
	  * The remaining universal modules. Besides the Prison Life modules, these Inhaler modules are ported:
	    Speed, Phase, LongJump, TargetStrafe, Fly, HighJump, Spider, SpinBot, Timer, MouseTP, AntiFall,
	    ESP, Tracers, NameTags, Chams, Radar, Fullbright, Health, Waypoints, Xray, Camera FOV and Time Changer.
	  * The remote whitelist from the original, which let listed users run commands
	    (crash, kick, execute, ...) on other users' clients.
	  * Remote "reload" and third-party admin loaders from the chat commands.
]]

local VANTA_URL = 'https://raw.githubusercontent.com/Blueberry-Corporation/libary/refs/heads/main/VantaV2_TestLib.txt'
local PRISON_PLACES = {[155615604] = true, [135564683255158] = true}

if not game:IsLoaded() then
	game.Loaded:Wait()
end

local TextService = cloneref and cloneref(game:GetService('TextService')) or game:GetService('TextService')

local Vanta
do
	local ok, result = pcall(function()
		return loadstring(game:HttpGet(VANTA_URL, true), 'VantaV2')()
	end)

	if not ok or type(result) ~= 'table' then
		warn('[Vanta] failed to load the library: '..tostring(result))
		return
	end

	Vanta = result
end

if not PRISON_PLACES[game.PlaceId] then
	Vanta:CreateNotification('Vanta', 'This script is for Prison Life (PlaceId 155615604).', 8, 'alert')
	Vanta:Init()
	return Vanta
end

Vanta.Place = 155615604

--Libraries, local-only whitelist, session info and entity setup (what the universal base provided)
do
	local function getTableSize(tab)
		local ind = 0
		for _ in tab do ind += 1 end
		return ind
	end

	local function removeTags(str)
		str = str:gsub('<br%s*/>', '\n')
		return (str:gsub('<[^<>]->', ''))
	end

	local function notif(...)
		return Vanta:CreateNotification(...)
	end

	local function isFriend(plr, recolor)
		if Vanta.Categories.Friends.Options['Use friends'].Enabled then
			local friend = table.find(Vanta.Categories.Friends.ListEnabled, plr.Name) and true
			if recolor then
				friend = friend and Vanta.Categories.Friends.Options['Recolor visuals'].Enabled
			end
			return friend
		end
		return nil
	end

	local function isTarget(plr)
		return table.find(Vanta.Categories.Targets.ListEnabled, plr.Name) and true
	end

	-- Vanta.Libraries.getfontbounds / getasset aren't in every build of the library yet (that's what was
	-- throwing 'attempt to call a nil value' at the Session Info overlay); fall back instead of erroring.
	local getfontbounds = Vanta.Libraries.getfontbounds or function(text, font, size)
		return TextService:GetTextSize(text, size, font, Vector2.new(1000, 1000))
	end
	local getvantaasset = Vanta.Libraries.getasset or function(path)
		return 'rbxassetid://0'
	end
	local queue_on_teleport = queue_on_teleport or function() end

	local function addBlur(parent)
		local blur = Instance.new('ImageLabel')
		blur.Name = 'Blur'
		blur.Size = UDim2.new(1, 89, 1, 52)
		blur.Position = UDim2.fromOffset(-48, -31)
		blur.BackgroundTransparency = 1
		blur.Image = getvantaasset('VantaV2/assets/blur.png')
		blur.ScaleType = Enum.ScaleType.Slice
		blur.SliceCenter = Rect.new(52, 31, 261, 502)
		blur.Parent = parent
		return blur
	end

	--Entity library
	local entitylib = (function()
		local entitylib = {
			isAlive = false,
			character = {},
			List = {},
			Connections = {},
			PlayerConnections = {},
			EntityThreads = {},
			Running = false,
			Events = setmetatable({}, {
				__index = function(self, ind)
					self[ind] = {
						Connections = {},
						Connect = function(rself, func)
							table.insert(rself.Connections, func)
							return {
								Disconnect = function()
									local rind = table.find(rself.Connections, func)
									if rind then
										table.remove(rself.Connections, rind)
									end
								end
							}
						end,
						Fire = function(rself, ...)
							for _, v in rself.Connections do
								task.spawn(v, ...)
							end
						end,
						Destroy = function(rself)
							table.clear(rself.Connections)
							table.clear(rself)
						end
					}

					return self[ind]
				end
			})
		}

		local cloneref = cloneref or function(obj)
			return obj
		end
		local playersService = cloneref(game:GetService('Players'))
		local inputService = cloneref(game:GetService('UserInputService'))
		local lplr = playersService.LocalPlayer
		local gameCamera = cloneref(workspace.CurrentCamera or workspace:FindFirstChildWhichIsA('Camera') or Instance.new('Camera'))

		local function getMousePosition()
			if inputService.TouchEnabled then
				return gameCamera.ViewportSize / 2
			end

			return inputService.GetMouseLocation(inputService)
		end

		local function loopClean(tbl)
			for i, v in tbl do
				if type(v) == 'table' then
					loopClean(v)
				end

				tbl[i] = nil
			end
		end

		local function waitForChildOfType(obj, name, timeout, prop, namecheck)
			local expireTime = os.clock() + timeout

			repeat
				local result = prop and obj[name] or obj:FindFirstChildWhichIsA(name)
				if result and namecheck then
					if result.Name ~= namecheck then
						result = nil
					end
				end

				if result then
					return cloneref(result)
				end

				task.wait()
			until expireTime < os.clock()
		end

		entitylib.targetCheck = function(entity)
			if entity.TeamCheck then
				return entity:TeamCheck()
			end
			if entity.NPC then return true end
			if not lplr.Team then return true end
			if not entity.Player.Team then return true end
			if entity.Player.Team ~= lplr.Team then return true end
			return #entity.Player.Team:GetPlayers() == #playersService:GetPlayers()
		end

		entitylib.getUpdateConnections = function(entity)
			local humanoid = entity.Humanoid
			return {
				humanoid:GetPropertyChangedSignal('Health'),
				humanoid:GetPropertyChangedSignal('MaxHealth')
			}
		end

		entitylib.isVulnerable = function(entity)
			return entity.Health > 0 and not entity.Character.FindFirstChildWhichIsA(entity.Character, 'ForceField')
		end

		entitylib.getEntityColor = function(entity)
			entity = entity.Player
			return entity and tostring(entity.TeamColor) ~= 'White' and entity.TeamColor.Color or nil
		end

		entitylib.IgnoreObject = RaycastParams.new()
		entitylib.IgnoreObject.RespectCanCollide = true
		entitylib.Wallcheck = function(origin, position, ignoreobject)
			if typeof(ignoreobject) ~= 'Instance' then
				local ignorelist = {gameCamera, lplr.Character}
				for _, entity in entitylib.List do
					if entity.Targetable then
						table.insert(ignorelist, entity.Character)
					end
				end

				if typeof(ignoreobject) == 'table' then
					for _, obj in ignoreobject do
						table.insert(ignorelist, obj)
					end
				end

				ignoreobject = entitylib.IgnoreObject
				ignoreobject.FilterDescendantsInstances = ignorelist
			end
			return workspace.Raycast(workspace, origin, (position - origin), ignoreobject)
		end

		entitylib.EntityMouse = function(entitysettings)
			if entitylib.isAlive then
				local mouseLocation, sortingTable = entitysettings.MouseOrigin or getMousePosition(), {}
				for _, entity in entitylib.List do
					if not entitysettings.Players and entity.Player then continue end
					if not entitysettings.NPCs and entity.NPC then continue end
					if not entity.Targetable then continue end
					local position, vis = gameCamera.WorldToViewportPoint(gameCamera, entity[entitysettings.Part].Position)
					if not vis then continue end
					local mag = (mouseLocation - Vector2.new(position.x, position.y)).Magnitude
					if mag > entitysettings.Range then continue end
					if entitylib.isVulnerable(entity) then
						table.insert(sortingTable, {
							Entity = entity,
							Magnitude = entity.Target and -1 or mag
						})
					end
				end

				table.sort(sortingTable, entitysettings.Sort or function(a, b)
					return a.Magnitude < b.Magnitude
				end)

				for _, v in sortingTable do
					if entitysettings.Wallcheck then
						if entitylib.Wallcheck(entitysettings.Origin, v.Entity[entitysettings.Part].Position, entitysettings.Wallcheck) then continue end
					end
					table.clear(entitysettings)
					table.clear(sortingTable)
					return v.Entity
				end
				table.clear(sortingTable)
			end
			table.clear(entitysettings)
		end

		entitylib.EntityPosition = function(entitysettings)
			if entitylib.isAlive then
				local localPosition, sortingTable = entitysettings.Origin or entitylib.character.HumanoidRootPart.Position, {}
				for _, entity in entitylib.List do
					if not entitysettings.Players and entity.Player then continue end
					if not entitysettings.NPCs and entity.NPC then continue end
					if not entity.Targetable then continue end
					local mag = (entity[entitysettings.Part].Position - localPosition).Magnitude
					if mag > entitysettings.Range then continue end
					if entitylib.isVulnerable(entity) then
						table.insert(sortingTable, {
							Entity = entity,
							Magnitude = entity.Target and -1 or mag
						})
					end
				end

				table.sort(sortingTable, entitysettings.Sort or function(a, b)
					return a.Magnitude < b.Magnitude
				end)

				for _, v in sortingTable do
					if entitysettings.Wallcheck then
						if entitylib.Wallcheck(localPosition, v.Entity[entitysettings.Part].Position, entitysettings.Wallcheck) then continue end
					end
					table.clear(entitysettings)
					table.clear(sortingTable)
					return v.Entity
				end
				table.clear(sortingTable)
			end
			table.clear(entitysettings)
		end

		entitylib.AllPosition = function(entitysettings)
			local returned = {}
			if entitylib.isAlive then
				local localPosition, sortingTable = entitysettings.Origin or entitylib.character.HumanoidRootPart.Position, {}
				for _, entity in entitylib.List do
					if not entitysettings.Players and entity.Player then continue end
					if not entitysettings.NPCs and entity.NPC then continue end
					if not entity.Targetable then continue end
					local mag = (entity[entitysettings.Part].Position - localPosition).Magnitude
					if mag > entitysettings.Range then continue end
					if entitylib.isVulnerable(entity) then
						table.insert(sortingTable, {
							Entity = entity,
							Magnitude = entity.Target and -1 or mag
						})
					end
				end

				table.sort(sortingTable, entitysettings.Sort or function(a, b)
					return a.Magnitude < b.Magnitude
				end)

				for _, v in sortingTable do
					if entitysettings.Wallcheck then
						if entitylib.Wallcheck(localPosition, v.Entity[entitysettings.Part].Position, entitysettings.Wallcheck) then continue end
					end
					table.insert(returned, v.Entity)
					if #returned >= (entitysettings.Limit or math.huge) then break end
				end
				table.clear(sortingTable)
			end
			table.clear(entitysettings)
			return returned
		end

		entitylib.getEntity = function(char)
			for index, entity in entitylib.List do
				if entity.Player == char or entity.Character == char then
					return entity, index
				end
			end
		end

		entitylib.addEntity = function(char, plr, teamfunc, spawntime)
			if not char then
				return
			end

			entitylib.EntityThreads[char] = task.spawn(function()
				local hum = waitForChildOfType(char, 'Humanoid', 10)
				local humrootpart = hum and waitForChildOfType(hum, 'RootPart', workspace.StreamingEnabled and math.huge or 10, true, 'HumanoidRootPart')
				local head = cloneref(char:WaitForChild('Head', 10) or humrootpart or workspace)

				if hum and humrootpart then
					local entity = {
						Connections = {},
						Character = char,
						Health = hum.Health,
						Head = head,
						Humanoid = hum,
						HumanoidRootPart = humrootpart,
						HipHeight = hum.HipHeight + (humrootpart.Size.Y / 2) + (hum.RigType == Enum.HumanoidRigType.R6 and 2 or 0),
						MaxHealth = hum.MaxHealth,
						NPC = plr == nil,
						Player = plr,
						RootPart = humrootpart,
						SpawnTime = spawntime or 0,
						TeamCheck = teamfunc
					}

					if plr == lplr then
						entitylib.character = entity
						entitylib.isAlive = true
						entitylib.Events.LocalAdded:Fire(entity)
					else
						entity.Targetable = entitylib.targetCheck(entity)

						for _, connection in entitylib.getUpdateConnections(entity) do
							table.insert(entity.Connections, connection:Connect(function()
								entity.Health = hum.Health
								entity.MaxHealth = hum.MaxHealth
								entitylib.Events.EntityUpdated:Fire(entity)
							end))
						end

						table.insert(entitylib.List, entity)
						entitylib.Events.EntityAdded:Fire(entity)
					end
				end

				entitylib.EntityThreads[char] = nil
			end)
		end

		entitylib.removeEntity = function(char, isLocal)
			if isLocal then
				if entitylib.isAlive then
					entitylib.isAlive = false
					for _, v in entitylib.character.Connections do
						v:Disconnect()
					end
					table.clear(entitylib.character.Connections)
					entitylib.Events.LocalRemoved:Fire(entitylib.character)
					--table.clear(entitylib.character)
				end

				return
			end

			if char then
				if entitylib.EntityThreads[char] then
					task.cancel(entitylib.EntityThreads[char])
					entitylib.EntityThreads[char] = nil
				end

				local entity, index = entitylib.getEntity(char)
				if index then
					for _, v in entity.Connections do
						v:Disconnect()
					end

					table.clear(entity.Connections)
					table.remove(entitylib.List, index)
					entitylib.Events.EntityRemoved:Fire(entity)
				end
			end
		end

		entitylib.refreshEntity = function(char, plr, spawntime)
			local entity = entitylib.getEntity(plr)
			entitylib.removeEntity(char)
			entitylib.addEntity(char, plr, entity and entity.TeamCheck or nil, spawntime)
		end

		entitylib.addPlayer = function(plr)
			if plr.Character then
				entitylib.refreshEntity(plr.Character, plr)
			end

			entitylib.PlayerConnections[plr] = {
				plr.CharacterAdded:Connect(function(char)
					entitylib.refreshEntity(char, plr, os.clock() + 0.4)
				end),
				plr.CharacterRemoving:Connect(function(char)
					entitylib.removeEntity(char, plr == lplr)
				end),
				plr:GetPropertyChangedSignal('Team'):Connect(function()
					if plr == lplr then
						local cloned = table.clone(entitylib.List)
						for _, entity in cloned do
							if entity.Targetable ~= entitylib.targetCheck(entity) then
								entitylib.refreshEntity(entity.Character, entity.Player)
							end
						end

						table.clear(cloned)
					else
						local entity = entitylib.getEntity(plr)
						if entity then
							entitylib.refreshEntity(entity.Character, plr)
						end
					end
				end)
			}
		end

		entitylib.removePlayer = function(plr)
			if entitylib.PlayerConnections[plr] then
				for _, v in entitylib.PlayerConnections[plr] do
					v:Disconnect()
				end

				table.clear(entitylib.PlayerConnections[plr])
				entitylib.PlayerConnections[plr] = nil
			end

			entitylib.removeEntity(plr)
		end

		entitylib.start = function()
			if entitylib.Running then
				entitylib.stop()
			end

			entitylib.Connections = {
				playersService.PlayerAdded:Connect(function(player)
					entitylib.addPlayer(player)
				end),
				playersService.PlayerRemoving:Connect(function(player)
					entitylib.removePlayer(player)
				end),
				workspace:GetPropertyChangedSignal('CurrentCamera'):Connect(function()
					gameCamera = cloneref(workspace.CurrentCamera or workspace:FindFirstChildWhichIsA('Camera') or Instance.new('Camera'))
				end)
			}

			for _, player in playersService:GetPlayers() do
				entitylib.addPlayer(player)
			end

			entitylib.Running = true
		end

		entitylib.stop = function()
			for _, v in entitylib.Connections do
				v:Disconnect()
			end

			for _, v in entitylib.PlayerConnections do
				for _, v2 in v do
					v2:Disconnect()
				end
				table.clear(v)
			end

			entitylib.removeEntity(nil, true)
			local cloned = table.clone(entitylib.List)
			for _, entity in cloned do
				entitylib.removeEntity(entity.Character)
			end

			for _, thread in entitylib.EntityThreads do
				task.cancel(thread)
			end

			table.clear(entitylib.PlayerConnections)
			table.clear(entitylib.EntityThreads)
			table.clear(entitylib.Connections)
			table.clear(cloned)
			entitylib.Running = false
		end

		entitylib.kill = function()
			if entitylib.Running then
				entitylib.stop()
			end

			for _, event in entitylib.Events do
				event:Destroy()
			end

			entitylib.IgnoreObject:Destroy()
			loopClean(entitylib)
		end

		entitylib.refresh = function()
			local cloned = table.clone(entitylib.List)
			for _, entity in cloned do
				entitylib.refreshEntity(entity.Character, entity.Player)
			end
			table.clear(cloned)
		end

		return entitylib
	end)()
	Vanta.Libraries.entity = entitylib

	--Webhook library (used by CheaterDetector, posts only to the URL you type in)
	local webhookLoaded, webhook = pcall(function()
		local cloneref = cloneref or function(obj)
			return obj
		end
		local httpService = cloneref(game:GetService('HttpService'))

		local webhook = {
			defaultName = 'VantaV2',
			colors = {
				red = 15548997,
				green = 5763911,
				blue = 3447003,
				yellow = 16776960,
				orange = 15105570,
				purple = 10181046,
				pink = 15277667,
				white = 16777215,
				black = 2303786,
				grey = 9807270
			}
		}

		function webhook.validate(url)
			local host = type(url) == 'string' and url:match('^https://([%w%.%-]+)/api/webhooks/%d+/%S+$')
			return host ~= nil and (host:match('discord%.com$') or host:match('discordapp%.com$')) ~= nil
		end

		local requestFunction
		local requestResolved = false

		local function getRequestFunction()
			if requestResolved then return requestFunction end
			requestResolved = true

			local genv = getgenv and getgenv()
			for _, env in {genv or {}, {request = request, http_request = http_request, syn = syn}} do
				if typeof(env) == 'table' then
					requestFunction = (typeof(env.request) == 'function' and env.request)
						or (typeof(env.http_request) == 'function' and env.http_request)
						or (typeof(env.syn) == 'table' and typeof(env.syn.request) == 'function' and env.syn.request)

					if requestFunction then break end
				end
			end

			return requestFunction
		end

		function webhook.send(url, payload)
			if not webhook.validate(url) then return false, 'Invalid webhook url' end

			local post = getRequestFunction()
			if not post then return false, 'No http request function available' end

			if payload.username == nil then
				payload.username = webhook.defaultName
			end

			local encoded, body = pcall(httpService.JSONEncode, httpService, payload)
			if not encoded then return false, 'Failed to encode: '..tostring(body) end

			local sent, response = pcall(post, {
				Method = 'POST',
				Url = url,
				Body = body,
				Headers = {
					['Content-Type'] = 'application/json',
					['User-Agent'] = 'Mozilla/5.0'
				}
			})

			if not sent then return false, 'Request failed: '..tostring(response) end
			if not response or response.Success == false then
				return false, 'Discord refused: '..tostring(response and (response.StatusMessage or response.Body) or 'no response')
			end

			return true
		end

		local function clamp(text, limit)
			text = tostring(text or '')
			return #text > limit and text:sub(1, limit) or text
		end

		function webhook.sendEmbed(url, embed, username)
			if username == nil then
				username = webhook.defaultName
			end

			local fields = {}
			local source = type(embed.fields) == 'table' and embed.fields or {}

			for index, field in source do
				if index > 25 then break end

				table.insert(fields, {
					name = clamp(field.name, 256),
					value = clamp(field.value, 1024),
					inline = field.inline == true
				})
			end

			local built = {
				title = clamp(embed.title, 256),
				description = clamp(embed.description, 4096),
				color = embed.color
			}

			if fields[1] then built.fields = fields end

			if type(embed.footer) == 'table' and embed.footer.text then
				built.footer = {text = clamp(embed.footer.text, 2048)}
			end

			return webhook.send(url, {username = username, embeds = {built}})
		end

		return webhook
	end)
	Vanta.Libraries.webhook = webhookLoaded and webhook or nil

	--Whitelist: local-only. The original fetched a remote list whose entries could run
	--commands on your client (crash, kick, execute, ...). None of that is ported.
	local whitelist = {
		customtags = {},
		tagcallback = {},
		data = {WhitelistedUsers = {}},
		loaded = true,
		localprio = 0
	}
	Vanta.Libraries.whitelist = whitelist

	function whitelist:get(plr)
		return 0, true
	end

	function whitelist:isingame()
		return false
	end

	function whitelist:tag(plr, text, rich)
		local plrtag, newtag = table.clone(self.customtags[plr.Name] or {}), ''
		for _, v in self.tagcallback do
			v(plr, plrtag, rich)
		end

		if not text then
			return plrtag
		end

		for _, v in plrtag do
			newtag = newtag..(rich and v.color and '<font color="#'..v.color:ToHex()..'">['..v.text..']</font>' or '['..removeTags(v.text)..']')..' '
		end

		return newtag
	end

	--Entity configuration
	local playersService = cloneref(game:GetService('Players'))
	local lplr = playersService.LocalPlayer
	local run = function(func) func() end
	run(function()
		entitylib.getUpdateConnections = function(entity)
			local hum = entity.Humanoid
			return {
				hum:GetPropertyChangedSignal('Health'),
				hum:GetPropertyChangedSignal('MaxHealth'),
				{
					Connect = function()
						entity.Friend = entity.Player and isFriend(entity.Player) or nil
						entity.Target = entity.Player and isTarget(entity.Player) or nil
						return {
							Disconnect = function() end
						}
					end
				}
			}
		end

		entitylib.targetCheck = function(entity)
			if entity.TeamCheck then
				return entity:TeamCheck()
			end
			if entity.NPC then return true end
			if isFriend(entity.Player) then return false end
			if not select(2, whitelist:get(entity.Player)) then return false end
			if Vanta.Settings.Modules.Options['Teams by server'].Enabled then
				if not lplr.Team then return true end
				if not entity.Player.Team then return true end
				if entity.Player.Team ~= lplr.Team then return true end
				return #entity.Player.Team:GetPlayers() == #playersService:GetPlayers()
			end
			return true
		end

		entitylib.getEntityColor = function(entity)
			entity = entity.Player
			if not (entity and Vanta.Settings.Modules.Options['Use team color'].Enabled) then return end
			if isFriend(entity, true) then
				return Color3.fromHSV(Vanta.Categories.Friends.Options['Friends color'].Hue, Vanta.Categories.Friends.Options['Friends color'].Sat, Vanta.Categories.Friends.Options['Friends color'].Value)
			end
			return tostring(entity.TeamColor) ~= 'White' and entity.TeamColor.Color or nil
		end

		Vanta:Clean(function()
			entitylib.kill()
		end)
		Vanta:Clean(Vanta.Categories.Friends.Update.Event:Connect(function() entitylib.refresh() end))
		Vanta:Clean(Vanta.Categories.Targets.Update.Event:Connect(function() entitylib.refresh() end))
	end)

	--Session info overlay + library
	local httpService = cloneref(game:GetService('HttpService'))
	run(function()
		local SessionInfo
		local FontOption
		local Hide
		local TextSize
		local BorderColor
		local Title
		local TitleOffset = {}
		local Custom
		local CustomBox
		local infoholder
		local infolabel
		local infostroke

		SessionInfo = Vanta:CreateOverlay({
			Name = 'Session Info',
			Icon = getvantaasset('VantaV2/assets/textgui.png'),
			Size = UDim2.fromOffset(16, 12),
			Position = UDim2.fromOffset(12, 14),
			Function = function(callback)
				if callback then
					local teleported
					SessionInfo:Clean(playersService.LocalPlayer.OnTeleport:Connect(function()
						if not teleported then
							teleported = true
							queue_on_teleport("shared.vantasessioninfo = '"..httpService:JSONEncode(Vanta.Libraries.sessioninfo.Objects).."'")
						end
					end))

					if shared.vantasessioninfo then
						for i, v in httpService:JSONDecode(shared.vantasessioninfo) do
							if Vanta.Libraries.sessioninfo.Objects[i] and v.Saved then
								Vanta.Libraries.sessioninfo.Objects[i].Value = v.Value
							end
						end
					end

					repeat
						if Vanta.Libraries.sessioninfo then
							local stuff = {''}
							if Title.Enabled then
								stuff[1] = TitleOffset.Enabled and '<b>Session Info</b>\n<font size="4"> </font>' or '<b>Session Info</b>'
							end

							for i, v in Vanta.Libraries.sessioninfo.Objects do
								stuff[v.Index] = not table.find(Hide.ListEnabled, i) and i..': '..v.Function(v.Value) or false
							end

							if #Hide.ListEnabled > 0 then
								local key, val
								repeat
									local oldkey = key
									key, val = next(stuff, key)

									if val == false then
										table.remove(stuff, key)
										key = oldkey
									end
								until not key
							end

							if Custom.Enabled then
								table.insert(stuff, CustomBox.Value)
							end

							if not Title.Enabled then
								table.remove(stuff, 1)
							end

							infolabel.Text = table.concat(stuff, '\n')
							infolabel.FontFace = FontOption.Value
							infolabel.TextSize = TextSize.Value
							local size = getfontbounds(removeTags(infolabel.Text), infolabel.TextSize, infolabel.FontFace)
							infoholder.Size = UDim2.fromOffset(size.X + 16, size.Y + (Title.Enabled and TitleOffset.Enabled and 4 or 16))
						end

						task.wait(1)
					until not SessionInfo.Button or not SessionInfo.Button.Enabled
				end
			end
		})
		FontOption = SessionInfo:CreateFont({
			Name = 'Font',
			Blacklist = 'Arial'
		})
		Hide = SessionInfo:CreateTextList({
			Name = 'Blacklist',
			Tooltip = 'Name of entry to hide.',
			Color = Color3.fromRGB(250, 50, 56)
		})
		SessionInfo:CreateColorSlider({
			Name = 'Background Color',
			DefaultValue = 0,
			DefaultOpacity = 0.5,
			Function = function(hue, sat, val, opacity)
				infoholder.BackgroundColor3 = Color3.fromHSV(hue, sat, val)
				infoholder.BackgroundTransparency = 1 - opacity
			end
		})
		BorderColor = SessionInfo:CreateColorSlider({
			Name = 'Border Color',
			Function = function(hue, sat, val, opacity)
				infostroke.Color = Color3.fromHSV(hue, sat, val)
				infostroke.Transparency = 1 - opacity
			end,
			Darker = true,
			Visible = false
		})
		TextSize = SessionInfo:CreateSlider({
			Name = 'Text Size',
			Min = 1,
			Max = 30,
			Default = 16
		})
		Title = SessionInfo:CreateToggle({
			Name = 'Title',
			Function = function(callback)
				if TitleOffset.Object then
					TitleOffset.Object.Visible = callback
				end
			end,
			Default = true
		})
		TitleOffset = SessionInfo:CreateToggle({
			Name = 'Offset',
			Default = true,
			Darker = true
		})
		SessionInfo:CreateToggle({
			Name = 'Border',
			Function = function(callback)
				infostroke.Enabled = callback
				BorderColor.Object.Visible = callback
			end
		})
		Custom = SessionInfo:CreateToggle({
			Name = 'Add custom text',
			Function = function(enabled)
				CustomBox.Object.Visible = enabled
			end
		})
		CustomBox = SessionInfo:CreateTextBox({
			Name = 'Custom text',
			Darker = true,
			Visible = false
		})
		infoholder = Instance.new('Frame')
		infoholder.BackgroundColor3 = Color3.new()
		infoholder.BackgroundTransparency = 0.5
		infoholder.Parent = SessionInfo.Children
		Vanta:Clean(SessionInfo.Children:GetPropertyChangedSignal('AbsolutePosition'):Connect(function()
			if Vanta.ThreadFix then
				setthreadidentity(8)
			end
			local newside = SessionInfo.Children.AbsolutePosition.X > (Vanta.gui.AbsoluteSize.X / 2)
			infoholder.Position = UDim2.fromScale(newside and 1 or 0, 0)
			infoholder.AnchorPoint = Vector2.new(newside and 1 or 0, 0)
		end))
		local infocorner = Instance.new('UICorner')
		infocorner.CornerRadius = UDim.new(0, 5)
		infocorner.Parent = infoholder
		infolabel = Instance.new('TextLabel')
		infolabel.BackgroundTransparency = 1
		infolabel.Font = Enum.Font.Arial
		infolabel.Position = UDim2.fromOffset(8, 8)
		infolabel.RichText = true
		infolabel.Size = UDim2.new(1, -16, 1, -16)
		infolabel.TextXAlignment = Enum.TextXAlignment.Left
		infolabel.TextYAlignment = Enum.TextYAlignment.Top
		infolabel.TextSize = 16
		infolabel.TextColor3 = Color3.new(1, 1, 1)
		infolabel.TextStrokeColor3 = Color3.new()
		infolabel.TextStrokeTransparency = 0.8
		infolabel.Parent = infoholder
		infostroke = Instance.new('UIStroke')
		infostroke.Enabled = false
		infostroke.Color = Color3.fromHSV(0.44, 1, 1)
		infostroke.Parent = infoholder
		addBlur(infoholder)
		Vanta.Libraries.sessioninfo = {
			Objects = {},
			AddItem = function(self, name, startvalue, func, saved)
				func, saved = func or function(val) return val end, saved == nil or saved
				self.Objects[name] = {Function = func, Saved = saved, Value = startvalue or 0, Index = getTableSize(self.Objects) + 2}
				return {
					Increment = function(_, val)
						self.Objects[name].Value += (val or 1)
					end,
					Get = function()
						return self.Objects[name].Value
					end
				}
			end
		}
		Vanta.Libraries.sessioninfo:AddItem('Time Played', os.clock(), function(value)
			return os.date('!%X', math.floor(os.clock() - value))
		end)
	end)
	entitylib.start()
end

local run = function(func)
	func()
end
local cloneref = cloneref or function(obj)
	return obj
end
local vapeEvents = setmetatable({}, {
	__index = function(self, index)
		self[index] = Instance.new('BindableEvent')
		return self[index]
	end
})

local playersService = cloneref(game:GetService('Players'))
local inputService = cloneref(game:GetService('UserInputService'))
local replicatedStorage = cloneref(game:GetService('ReplicatedStorage'))
local collectionService = cloneref(game:GetService('CollectionService'))
local marketplaceService = cloneref(game:GetService('MarketplaceService'))
local textChatService = cloneref(game:GetService('TextChatService'))
local tweenService = cloneref(game:GetService('TweenService'))
local runService = cloneref(game:GetService('RunService'))
local guiService = cloneref(game:GetService('GuiService'))
local teleportService = cloneref(game:GetService('TeleportService'))
local teams = cloneref(game:GetService('Teams'))
local coreGui = cloneref(game:GetService('CoreGui'))
local httpService = cloneref(game:GetService('HttpService'))

local gameCamera = workspace.CurrentCamera
local lplr = playersService.LocalPlayer
local entitylib = Vanta.Libraries.entity
local whitelist = Vanta.Libraries.whitelist
local targetinfo = Vanta.Libraries.targetinfo
local sessioninfo = Vanta.Libraries.sessioninfo

local webhook = Vanta.Libraries.webhook

local pl = {}
local Spring = {}
local TracerHook = {Hooks = {}}
local VehicleWallbang = {Enabled = false}
local oldshoot, oldequip
local aimTimer, shootTimer, aimVec = os.clock(), os.clock()
local arrestCooldown = os.clock()
local tempTargets = {}
local gamepasses = {}
local vtool
local flatMask = Vector3.new(1, 0, 1)

local function checkPoint(pos, params)
	for _, part in workspace:GetPartBoundsInRadius(pos, 0, params) do
		if part.CanCollide and (part:GetClosestPointOnSurface(pos) - pos).Magnitude <= 0.0001 then
			return false
		end
	end

	return true
end

local function canClick()
	local mousePosition = (inputService:GetMouseLocation() - guiService:GetGuiInset())

	for _, hit in lplr.PlayerGui:GetGuiObjectsAtPosition(mousePosition.X, mousePosition.Y) do
		local obj = hit:FindFirstAncestorOfClass('ScreenGui')
		if hit.Active and hit.Visible and obj and obj.Enabled then
			return false
		end
	end

	for _, hit in coreGui:GetGuiObjectsAtPosition(mousePosition.X, mousePosition.Y) do
		local obj = hit:FindFirstAncestorOfClass('ScreenGui')
		if hit.Active and hit.Visible and obj and obj.Enabled then
			return false
		end
	end

	return (not Vanta.gui.ScaledGui.ClickGui.Visible) and (not inputService:GetFocusedTextBox())
end

local function isFriend(plr, recolor)
	if Vanta.Categories.Friends.Options['Use friends'].Enabled then
		local friend = table.find(Vanta.Categories.Friends.ListEnabled, plr.Name) and true
		if recolor then
			friend = friend and Vanta.Categories.Friends.Options['Recolor visuals'].Enabled
		end
		return friend
	end

	return nil
end

local function isTarget(plr)
	return (table.find(Vanta.Categories.Targets.ListEnabled, plr.Name) or tempTargets[plr.Name]) and true
end

local function notif(...)
	return Vanta:CreateNotification(...)
end

local function removeTags(str)
	str = str:gsub('<br%s*/>', '\n')
	return (str:gsub('<[^<>]->', ''))
end

local function safeHook(target, replacement)
	if typeof(target) ~= 'function' then return end

	if restorefunction then
		pcall(restorefunction, target)
	end

	return hookfunction(target, replacement)
end

local function safeUnhook(target, original)
	if typeof(target) ~= 'function' then return end

	if restorefunction then
		pcall(restorefunction, target)
	elseif typeof(original) == 'function' then
		hookfunction(target, original)
	end
end

local OriginScanner = {Cache = {}}
run(function()
	local rayParams = RaycastParams.new()
	local overlapParams = OverlapParams.new()
	rayParams.CollisionGroup = 'ClientBullet'
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	overlapParams.CollisionGroup = 'ClientBullet'
	overlapParams.FilterType = Enum.RaycastFilterType.Exclude
	OriginScanner.Ray = rayParams

	local normals = Enum.NormalId:GetEnumItems()
	local positions = {
		Vector3.new(0, 1, 0),
		Vector3.new(1, 0, 0),
		Vector3.new(0.7, -0.5, -0.5),
		Vector3.new(-0.1, -0.8, -0.8),
		Vector3.new(-0.8, -0.5, -0.5),
		Vector3.new(-1, 0, 0),
		Vector3.new(-0.8, 0.4, 0.4),
		Vector3.new(0, 0.7, 0.7),
		Vector3.new(0.7, 0.5, 0.5),
		Vector3.new(1, 0, 0),
		Vector3.new(0.7, 0, -0.8),
		Vector3.new(-0.1, 0, -1),
		Vector3.new(-0.8, 0, -0.8),
		Vector3.new(-1, 0, 0),
		Vector3.new(-0.8, 0, 0.7),
		Vector3.new(0, 0, 1),
		Vector3.new(0.7, 0, 0.7),
		Vector3.new(1, 0, 0),
		Vector3.new(0.7, 0.4, -0.5),
		Vector3.new(-0.1, 0.7, -0.8),
		Vector3.new(-0.8, 0.4, -0.5),
		Vector3.new(-1, -0.1, 0),
		Vector3.new(-0.8, -0.5, 0.4),
		Vector3.new(0, -0.8, 0.7),
		Vector3.new(0.7, -0.6, 0.5),
		Vector3.new(0, -1, 0)
	}

	function OriginScanner:Scan(origin, target, extra, part, entity)
		if self.Cache[part] then
			return table.unpack(self.Cache[part])
		end

		local exposed = checkPoint(target, overlapParams)
		local hitboxPositions = {}
		if exposed then
			if extra and (origin - extra).Magnitude < 7.5 then
				self.Cache[part] = {extra}
				return extra
			end

			table.insert(hitboxPositions, target)
		end

		local scanPositions = {origin}
		local diff = CFrame.lookAt(origin * flatMask, target * flatMask).LookVector
		local rootPosition = entity.RootPart.Position
		for _, normal in normals do
			local offset = Vector3.fromNormalId(normal)

			if (offset * flatMask):Dot(-diff) > -0.5 then
				local pos = rootPosition + offset * 7.4

				if checkPoint(pos, overlapParams) then
					table.insert(hitboxPositions, pos)
				end
			end
		end

		for _, offset in positions do
			if (offset * flatMask):Dot(diff) > -0.5 then
				local pos = origin + offset * 6

				if checkPoint(pos, overlapParams) then
					table.insert(scanPositions, pos)
				end
			end
		end

		for _, hitbox in hitboxPositions do
			for _, pos in scanPositions do
				local ray = workspace:Raycast(hitbox, (pos - hitbox), rayParams)

				if not ray then
					self.Cache[part] = {pos, hitbox ~= target and hitbox or nil}
					return pos, hitbox
				end
			end
		end

		if not exposed then
			self.Cache[part] = {origin, target, true}
			return origin, target, true
		end
	end

	function OriginScanner:UpdateIgnore()
		local ignoreList = {}
		if lplr.Character then
			table.insert(ignoreList, lplr.Character)
		end

		if VehicleWallbang.Enabled then
			table.insert(ignoreList, workspace.CarContainer)
		end

		for _, entity in entitylib.List do
			if entity.Character then
				table.insert(ignoreList, entity.Character)
			end
		end

		rayParams.FilterDescendantsInstances = ignoreList
		overlapParams.FilterDescendantsInstances = ignoreList
	end
end)

local Cheats = {Flags = {}, Flagged = {}, FlaggedInfo = {}}
run(function()
	function Cheats:Flag(plr, flagType, limit)
		if self.Flagged[plr.UserId] then
			return
		end

		if select(1, whitelist:get(plr)) ~= 0 or table.find(Vanta.Categories.Friends.ListEnabled, plr.Name) ~= nil then return end

		local cheaterDetector = Vanta.Modules and Vanta.Modules.CheaterDetector
		if cheaterDetector and cheaterDetector.IsExcluded and cheaterDetector:IsExcluded(plr) then return end

		if not self.Flags[plr.UserId] then
			self.Flags[plr.UserId] = {}
		end

		local flags = self.Flags[plr.UserId]
		flags[flagType] = (flags[flagType] or 0) + 1

		if flags[flagType] > limit then
			self.Flagged[plr.UserId] = true
			self.FlaggedInfo[plr.UserId] = flagType
			vapeEvents.CheatFlagged:Fire(plr, flagType)
		end
	end

	function Cheats:Clear()
		table.clear(self.Flags)
		table.clear(self.Flagged)
		table.clear(self.FlaggedInfo)
	end
end)

run(function()
	local function getMousePosition()
		if inputService.TouchEnabled then
			return gameCamera.ViewportSize / 2
		end
		return inputService.GetMouseLocation(inputService)
	end

	entitylib.getUpdateConnections = function(entity)
		local humanoid = entity.Humanoid
		return {
			humanoid:GetPropertyChangedSignal('Health'),
			humanoid:GetPropertyChangedSignal('MaxHealth'),
			entity.Character:GetAttributeChangedSignal('Trespassing'),
			entity.Character:GetAttributeChangedSignal('Hostile'),
			entity.Player:GetAttributeChangedSignal('InnocentKills'),
			{
				Connect = function()
					entity.Friend = entity.Player and isFriend(entity.Player) or nil
					entity.Target = entity.Player and isTarget(entity.Player) or nil
					return {Disconnect = function() end}
				end
			}
		}
	end

	entitylib.targetCheck = function(entity, skip)
		if entity.TeamCheck then
			return entity:TeamCheck()
		end
		if entity.NPC then return true end
		if isFriend(entity.Player) then return false end
		if not select(2, whitelist:get(entity.Player)) then return false end
		if entity.Player.Team == teams.Neutral then return false end
		if Vanta.Settings.Modules.Options['Teams by server'].Enabled and (not skip or lplr.Team == teams.Guards) then
			return lplr.Team ~= entity.Player.Team and entity.Player.Team ~= teams.Neutral
		end
		return true
	end

	entitylib.isVulnerable = function(entity, attackCheck, skipCheck, teamBlacklist)
		if attackCheck and not skipCheck and lplr.Team == teams.Guards and entity.Player.Team == teams.Inmates and not entity.Character:GetAttribute('Hostile') then
			return false
		end

		return entity.Health > 0 and entity.Humanoid:GetState() ~= Enum.HumanoidStateType.Dead and entity.SpawnTime < os.clock() and not entity.Character.FindFirstChildWhichIsA(entity.Character, 'ForceField') and (entity.Player.Team ~= teams.Inmates or (skipCheck or entity.Character:GetAttribute('Trespassing') or entity.Character:GetAttribute('Hostile')))
	end

	entitylib.EntityMouse = function(entitysettings)
		if entitylib.isAlive then
			local mouseLocation, sortingTable = entitysettings.MouseOrigin or getMousePosition(), {}
			local localPosition = entitysettings.Origin or entitylib.character.HumanoidRootPart.Position
			local partName = entitysettings.Part
			for _, entity in entitylib.List do
				if not entitysettings.Players and entity.Player then continue end
				if not entitysettings.NPCs and entity.NPC then continue end
				if not entity.Targetable then continue end
				local part = entity[partName]
				local position, vis = gameCamera.WorldToViewportPoint(gameCamera, part.Position)
				if not vis then continue end
				local mag = (mouseLocation - Vector2.new(position.x, position.y)).Magnitude
				if mag > entitysettings.Range then continue end
				if entitylib.isVulnerable(entity, entitysettings.AttackCheck) then
					if entitysettings.RangePosition then
						local pmag = (part.Position - localPosition).Magnitude
						if pmag > entitysettings.RangePosition then continue end
					end

					table.insert(sortingTable, {
						Entity = entity,
						Magnitude = entity.Target and -1 or mag
					})
				end
			end

			table.sort(sortingTable, entitysettings.Sort or function(a, b)
				return a.Magnitude < b.Magnitude
			end)

			for _, v in sortingTable do
				if entitysettings.Wallcheck then
					local part = v.Entity[partName]
					if entitylib.Wallcheck(entitysettings.Origin, part.Position, entitysettings.Wallbang, part, v.Entity) then continue end
				end
				table.clear(entitysettings)
				table.clear(sortingTable)
				return v.Entity
			end
			table.clear(sortingTable)
		end
		table.clear(entitysettings)
	end

	entitylib.EntityPosition = function(entitysettings)
		if entitylib.isAlive then
			local localPosition, sortingTable = entitysettings.Origin or entitylib.character.HumanoidRootPart.Position, {}
			local partName = entitysettings.Part
			for _, entity in entitylib.List do
				if not entitysettings.Players and entity.Player then continue end
				if not entitysettings.NPCs and entity.NPC then continue end
				if not entity.Targetable then continue end
				local mag = (entity[partName].Position - localPosition).Magnitude
				if mag > entitysettings.Range then continue end
				if entitylib.isVulnerable(entity, entitysettings.AttackCheck) then
					table.insert(sortingTable, {
						Entity = entity,
						Magnitude = entity.Target and -1 or mag
					})
				end
			end

			table.sort(sortingTable, entitysettings.Sort or function(a, b)
				return a.Magnitude < b.Magnitude
			end)

			for _, v in sortingTable do
				if entitysettings.Wallcheck then
					local part = v.Entity[partName]
					if entitylib.Wallcheck(localPosition, part.Position, entitysettings.Wallbang, part, v.Entity) then continue end
				end
				table.clear(entitysettings)
				table.clear(sortingTable)
				return v.Entity
			end
			table.clear(sortingTable)
		end
		table.clear(entitysettings)
	end

	entitylib.AllPosition = function(entitysettings)
		local returned = {}
		if entitylib.isAlive then
			local localPosition, sortingTable = entitysettings.Origin or entitylib.character.HumanoidRootPart.Position, {}
			local partName = entitysettings.Part
			for _, entity in entitylib.List do
				if not entitysettings.Players and entity.Player then continue end
				if not entitysettings.NPCs and entity.NPC then continue end
				if not (entity.Targetable or entitysettings.SkipTeam and entitylib.targetCheck(entity, true)) then continue end
				local mag = (entity[partName].Position - localPosition).Magnitude
				if mag > entitysettings.Range then continue end
				if entitylib.isVulnerable(entity, entitysettings.AttackCheck, entitysettings.SkipTeam) then
					table.insert(sortingTable, {
						Entity = entity,
						Magnitude = entity.Target and -1 or mag
					})
				end
			end

			table.sort(sortingTable, entitysettings.Sort or function(a, b)
				return a.Magnitude < b.Magnitude
			end)

			for _, v in sortingTable do
				if entitysettings.Wallcheck then
					local part = v.Entity[partName]
					if entitylib.Wallcheck(localPosition, part.Position, entitysettings.Wallbang, part, v.Entity) then continue end
				end
				table.insert(returned, v.Entity)
				if #returned >= (entitysettings.Limit or math.huge) then break end
			end
			table.clear(sortingTable)
		end
		table.clear(entitysettings)
		return returned
	end

	entitylib.getEntityColor = function(entity)
		if not (entity.Player and Vanta.Settings.Modules.Options['Use team color'].Enabled) then
			return
		end

		if isFriend(entity.Player, true) then
			return Color3.fromHSV(Vanta.Categories.Friends.Options['Friends color'].Hue, Vanta.Categories.Friends.Options['Friends color'].Sat, Vanta.Categories.Friends.Options['Friends color'].Value)
		end

		local color = tostring(entity.Player.TeamColor) ~= 'White' and entity.Player.TeamColor.Color or nil
		if entity.Player.Team == teams.Inmates and (entity.Character:GetAttribute('Hostile') or entity.Character:GetAttribute('Trespassing')) then
			return Color3.new(color.R, color.G * 0.5, color.B * 0.5)
		end

		return color
	end

	entitylib.Wallcheck = function(origin, position, checkPosition, part, entity)
		local ray = workspace.Raycast(workspace, position, (origin - position), OriginScanner.Ray)
		if ray or workspace.Raycast(workspace, origin, (position - origin), OriginScanner.Ray) then
			return not checkPosition or not OriginScanner:Scan(checkPosition, position, ray and ray.Position + ray.Normal * 0.01 or nil, part, entity)
		end

		return false
	end
end)
entitylib.start()

run(function()
	pl = {
		GunTracers = require(replicatedStorage.SharedModules.GunTracers)
	}

	local gui = lplr.PlayerGui:WaitForChild('Home', 10)
	gui = gui and gui.hud.ActionArea
	if Vanta.Loaded == nil then
		return
	end

	local function getShootFunction()
		local fallbackShoot, fallbackReload
		for _, connection in getconnections(gui.InputBegan) do
			local func = connection.Function
			if func then
				local shoot = debug.getupvalue(func, 2)
				local reload = typeof(shoot) == 'function' and debug.getupvalue(shoot, 2) or nil
				local bullet = typeof(reload) == 'function' and debug.getupvalue(shoot, 16) or nil

				if typeof(reload) == 'function' and typeof(bullet) == 'function' then
					pl.Shoot = shoot
					pl.Reload = reload
					pl.Bullet = bullet
					pl.PlaySound = debug.getupvalue(reload, 3)
					return
				end

				if not fallbackShoot then
					fallbackShoot = typeof(shoot) == 'function' and shoot or nil
					fallbackReload = typeof(reload) == 'function' and reload or nil
				end
			end
		end

		pl.Shoot = pl.Shoot or fallbackShoot
		pl.Reload = pl.Reload or fallbackReload
	end

	local function getGunController()
		for _, connection in getconnections(lplr.CharacterAdded) do
			local func = connection.Function
			if func and debug.info(func, 's'):find('GunController') then
				local shootParams = debug.getupvalue(func, 2)
				local equip = debug.getupvalue(func, 3)

				local paramsType = typeof(shootParams)
				if paramsType == 'table' or paramsType == 'RaycastParams' or paramsType == 'OverlapParams' then
					pl.ShootParams = shootParams
				end

				if typeof(equip) == 'function' then
					pl.Equip = equip
				end

				if pl.ShootParams and pl.Equip then
					break
				end
			end
		end

		for _, connection in getconnections(lplr:GetAttributeChangedSignal('BackpackEnabled')) do
			local func = connection.Function
			if func then
				local update = debug.getupvalue(func, 10)
				local switchTable = debug.getupvalue(func, 8)
				update = typeof(update) == 'function' and debug.getupvalue(update, 5) or nil
				switchTable = typeof(switchTable) == 'function' and debug.getupvalue(switchTable, 2) or nil

				if typeof(update) == 'function' and typeof(switchTable) == 'table' then
					pl.SwitchUpdate = update
					pl.SwitchTable = switchTable
					break
				end
			end
		end
	end

	getShootFunction()
	getGunController()
	if not (pl.Bullet and pl.SwitchTable) then
		repeat
			if not (pl.Bullet and pl.Shoot and pl.Reload and pl.PlaySound) then
				getShootFunction()
			end

			if not (pl.ShootParams and pl.Equip and pl.SwitchTable and pl.SwitchUpdate) then
				getGunController()
			end

			task.wait(0.5)
		until pl.Bullet and pl.SwitchTable or Vanta.Loaded == nil

		if Vanta.Loaded == nil then
			table.clear(pl)
		end
	end

	local kills = sessioninfo:AddItem('Kills')
	local deaths = sessioninfo:AddItem('Deaths')
	local arrests = sessioninfo:AddItem('Arrests')
	local cheaterkicked = sessioninfo:AddItem('Cheaters Kicked')
	local cheaters = sessioninfo:AddItem('Cheater List', '', function()
		local text = ''
		for _, plr in playersService:GetPlayers() do
			if Cheats.Flagged[plr.UserId] then
				local label = plr.DisplayName ~= plr.Name and plr.DisplayName or plr.Name
				local flag = Cheats.FlaggedInfo[plr.UserId] or 'unknown'
				text = text..'\n'..label..' ('..flag..')'
			end
		end

		return text
	end, false)

	table.insert(whitelist.tagcallback, function(plr, plrtag, rich)
		if plr then
			local entity = entitylib.getEntity(plr)
			if entity then
				if Cheats.Flagged[plr.UserId] then
					table.insert(plrtag, {text = rich and '⚠️' or 'Cheater'})
				end

				if plr.Team == teams.Inmates then
					if entity.Character:GetAttribute('Hostile') then
						table.insert(plrtag, {text = rich and '💢' or 'Hostile'})
					elseif entity.Character:GetAttribute('Trespassing') then
						table.insert(plrtag, {text = rich and '🔗' or 'Trespassing'})
					end
				elseif plr.Team == teams.Guards then
					local count = plr:GetAttribute('InnocentKills') or 0
					if count > 0 then
						table.insert(plrtag, {
							text = tostring(count),
							color = Color3.fromHSV(math.clamp(1 - (count / 2), 0, 1) / 2.5, 0.89, 0.75)
						})
					end
				end
			end
		end
	end)

	task.spawn(function()
		gamepasses = {
			['Riot Police'] = marketplaceService:UserOwnsGamePassAsync(lplr.UserId, 643697197),
			Mafia = marketplaceService:UserOwnsGamePassAsync(lplr.UserId, 1443271),
			Sniper = marketplaceService:UserOwnsGamePassAsync(lplr.UserId, 699360089)
		}
	end)

	OriginScanner:UpdateIgnore()
	for _, event in {'EntityAdded', 'LocalAdded'} do
		Vanta:Clean(entitylib.Events[event]:Connect(function()
			OriginScanner:UpdateIgnore()
		end))
	end

	Vanta:Clean(replicatedStorage.Killfeed.ChildAdded:Connect(function(obj)
		local names = {}

		-- killer
		local start = obj.Name:find('@')
		local endchar = obj.Name:find(')')
		table.insert(names, obj.Name:sub(start + 1, endchar - 1))

		-- victim
		start = obj.Name:find('killed ') + 7
		endchar = obj.Name:find(' ', start)
		table.insert(names, obj.Name:sub(start, endchar - 1))

		vapeEvents.PlayerKill:Fire(unpack(names))
		if names[1] == lplr.Name then
			kills:Increment()
		elseif names[2] == lplr.Name then
			deaths:Increment()
		end
	end))

	Vanta:Clean(vapeEvents.Arrested.Event:Connect(function()
		arrests:Increment()
	end))

	Vanta:Clean(replicatedStorage.Remotes.MessageReceived.OnClientEvent:Connect(function(msg)
		if msg:find('kicked') then
			cheaterkicked:Increment()

			task.defer(function()
				vapeEvents.CheaterKicked:Fire(msg:sub(1, msg:find(' ')))
			end)
		end
	end))

	Vanta:Clean(entitylib.Events.EntityUpdated:Connect(function(entity)
		if entity.Player and entity.Player.Team == teams.Inmates then
			Vanta.Categories.Friends.ColorUpdate:Fire()
		end
	end))

	Vanta:Clean(runService.RenderStepped:Connect(function()
		table.clear(OriginScanner.Cache)
	end))

	Vanta:Clean(function()
		table.clear(pl)
	end)
end)

run(function()
	-- https://github.com/J1ck/roblox-spring/blob/main/src/roblox-spring.luau
	Spring.__index = Spring

	function Spring.new(Properties)
		local TypeRefined = Properties or {}

		local self = setmetatable({
			Target = Vector3.new(),
			Position = Vector3.new(),
			Velocity = Vector3.new(),

			Mass = TypeRefined.Mass or 5,
			Force = TypeRefined.Force or 50,
			Damping	= TypeRefined.Damping or 4,
			Speed = TypeRefined.Speed or 4,
		}, Spring)

		return self
	end

	function Spring:Update(DeltaTime)
		local IterationsThisFrame = 8
		local ScaledDeltaTime = DeltaTime * self.Speed / IterationsThisFrame

		for i = 1, math.round(IterationsThisFrame) do
			local IterationForce = self.Target - self.Position
			local Acceleration = (IterationForce * self.Force) / self.Mass

			Acceleration -= self.Velocity * self.Damping

			self.Velocity += Acceleration * ScaledDeltaTime
			self.Position += self.Velocity * ScaledDeltaTime
		end

		return self.Position
	end
end)

run(function()
	local oldtracer, oldtracertaser, oldtracersniper
	local hookedtracer, hookedtracertaser, hookedtracersniper

	local function Hook(...)
		if debug.info(3, 's') ~= 'ReplicatedStorage.Scripts.Replication.ClientReplicator' then
			for _, v in TracerHook.Hooks do
				if v[2](...) then return end
			end
		end

		return oldtracer(...)
	end

	local function HookTaser(...)
		if debug.info(3, 's') ~= 'ReplicatedStorage.Scripts.Replication.ClientReplicator' then
			for _, v in TracerHook.Hooks do
				if v[2](...) then return end
			end
		end

		return oldtracertaser(...)
	end

	local function HookSniper(...)
		if debug.info(3, 's') ~= 'ReplicatedStorage.Scripts.Replication.ClientReplicator' then
			for _, v in TracerHook.Hooks do
				if v[2](...) then return end
			end
		end

		return oldtracersniper(...)
	end

	function TracerHook:Add(key, val, priority)
		table.insert(self.Hooks, {key, val, priority or 0})
		table.sort(self.Hooks, function(a, b)
			return a[3] < b[3]
		end)

		if not oldtracer then
			local tracers = pl.GunTracers
			local bullet = tracers and tracers.createBullet
			local taser = tracers and tracers.createTaser
			local sniper = tracers and tracers.createSniper

			if typeof(bullet) == 'function' and typeof(taser) == 'function' and typeof(sniper) == 'function' then
				hookedtracer, hookedtracertaser, hookedtracersniper = bullet, taser, sniper

				oldtracer = safeHook(bullet, function(...)
					return Hook(...)
				end)

				oldtracertaser = safeHook(taser, function(...)
					return HookTaser(...)
				end)

				oldtracersniper = safeHook(sniper, function(...)
					return HookSniper(...)
				end)
			end
		end
	end

	function TracerHook:Remove(key)
		for i, v in self.Hooks do
			if v[1] == key then
				table.remove(self.Hooks, i)
				break
			end
		end

		if oldtracer and not next(self.Hooks) then
			safeUnhook(hookedtracer, oldtracer)
			safeUnhook(hookedtracertaser, oldtracertaser)
			safeUnhook(hookedtracersniper, oldtracersniper)

			oldtracer, oldtracertaser, oldtracersniper = nil, nil, nil
			hookedtracer, hookedtracertaser, hookedtracersniper = nil, nil, nil
		end
	end
end)

local announcedMembers = {}
local messageQueue = {}
local queueRunning = false

local function sayMessage(message)
	table.insert(messageQueue, {text = tostring(message)})

	if queueRunning then return end
	queueRunning = true

	task.spawn(function()
		while #messageQueue > 0 do
			task.wait(1)

			local entry = messageQueue[1]
			local config = textChatService.ChatInputBarConfiguration or textChatService:FindFirstChild('ChatInputBarConfiguration')
			local channel = config and config.TargetTextChannel

			local canChat = true
			if typeof(textChatService.CanUserChatAsync) == 'function' then
				local ok, result = pcall(textChatService.CanUserChatAsync, textChatService, lplr.UserId)
				canChat = ok and result == true
			end

			if channel and canChat then
				pcall(channel.SendAsync, channel, entry.text)
			end

			table.remove(messageQueue, 1)
		end

		queueRunning = false
	end)
end

--[[
local function announceMember(plr)
	if not whitelist.loaded or plr == lplr or whitelist.localprio ~= 0 or announcedMembers[plr.UserId] or whitelist:get(plr) == 0 then return end

	announcedMembers[plr.UserId] = true
	sayMessage('I use the script Vanta V2')
	local tags = whitelist:tag(plr)
	local nametag = (tags and tags[1] and tags[1].text) and removeTags(tags[1].text) or plr.Name
	local line = ('<member> (<nametag>) Vanta Private User is in the game.')
		:gsub('<member>', (plr.DisplayName:gsub('%%', '%%%%')))
		:gsub('<nametag>', (nametag:gsub('%%', '%%%%')))
	sayMessage(line)
end

Vanta:Clean(playersService.PlayerAdded:Connect(announceMember))

task.spawn(function()
	repeat
		task.wait()
	until whitelist.loaded or Vanta.Loaded == nil

	if not whitelist.loaded then return end

	for _, plr in playersService:GetPlayers() do
		task.wait(5)
		announceMember(plr)
	end
end)
]]

for _, v in {'Reach', 'Jesus', 'MurderMystery', 'StaffDetector', 'FullBright', 'Health', 'FastProxPrompt', 'AnimationPlayer'} do
	Vanta:Remove(v)
end

--Blatant/AntiInvisible.lua
run(function()
	local AntiInvisible
	local threads = {}
	local whitelist = {
		-- default roblox animations
		['http://www.roblox.com/asset/?id=125750702'] = true,
		['http://www.roblox.com/asset/?id=128777973'] = true,
		['http://www.roblox.com/asset/?id=128853357'] = true,
		['http://www.roblox.com/asset/?id=129423030'] = true,
		['http://www.roblox.com/asset/?id=129423131'] = true,
		['http://www.roblox.com/asset/?id=129967390'] = true,
		['http://www.roblox.com/asset/?id=129967478'] = true,
		['http://www.roblox.com/asset/?id=178130996'] = true,
		['http://www.roblox.com/asset/?id=180426354'] = true,
		['http://www.roblox.com/asset/?id=180435571'] = true,
		['http://www.roblox.com/asset/?id=180435792'] = true,
		['http://www.roblox.com/asset/?id=180436148'] = true,
		['http://www.roblox.com/asset/?id=180436334'] = true,
		['http://www.roblox.com/asset/?id=182393478'] = true,
		['http://www.roblox.com/asset/?id=182435998'] = true,
		['http://www.roblox.com/asset/?id=182436842'] = true,
		['http://www.roblox.com/asset/?id=182436935'] = true,
		['http://www.roblox.com/asset/?id=182491037'] = true,
		['http://www.roblox.com/asset/?id=182491065'] = true,
		['http://www.roblox.com/asset/?id=182491248'] = true,
		['http://www.roblox.com/asset/?id=182491277'] = true,
		['http://www.roblox.com/asset/?id=182491368'] = true,
		['http://www.roblox.com/asset/?id=182491423'] = true,
		-- game animations
		['rbxassetid://279227693'] = true,
		['rbxassetid://279229192'] = true,
		['rbxassetid://287112271'] = true,
		['rbxassetid://388723916'] = true,
		['rbxassetid://388726667'] = true,
		['rbxassetid://389472570'] = true,
		['rbxassetid://405194080'] = true,
		['rbxassetid://405212265'] = true,
		['rbxassetid://481088553'] = true,
		['rbxassetid://481089053'] = true,
		['rbxassetid://484200742'] = true,
		['rbxassetid://484926359'] = true,
		['rbxassetid://83690472549256'] = true,
		['rbxassetid://107176344504758'] = true,
		['rbxassetid://111090572475133'] = true,
		['rbxassetid://113267949064300'] = true,
		['rbxassetid://131326339350805'] = true
	}

	local function AnimationAdded(anim, plr)
		if not whitelist[anim.Animation.AnimationId] and plr then
			if threads[anim] then
				task.cancel(threads[anim])
			end

			Cheats:Flag(plr, 'invalid animation', 1)
			threads[anim] = task.spawn(function()
				repeat
					anim:AdjustWeight(0, 0)
					task.wait()
				until not (anim.IsPlaying and AntiInvisible.Enabled)

				threads[anim] = nil
			end)
		end
	end

	local function EntityAdded(ent)
		local animator = ent.Humanoid:WaitForChild('Animator', 5)

		if animator and AntiInvisible.Enabled then
			AntiInvisible:Clean(animator.AnimationPlayed:Connect(function(anim)
				AnimationAdded(anim, ent.Player)
			end))

			for _, anim in animator:GetPlayingAnimationTracks() do
				task.spawn(AnimationAdded, anim, ent.Player)
			end
		end
	end

	for _, v in replicatedStorage:QueryDescendants('Animation') do
		whitelist[v.AnimationId] = true
	end

	AntiInvisible = Vanta.Categories.Blatant:CreateModule({
		Name = 'AntiInvisible',
		Function = function(callback)
			if callback then
				AntiInvisible:Clean(entitylib.Events.EntityAdded:Connect(EntityAdded))
				for _, v in entitylib.List do
					task.spawn(EntityAdded, v)
				end
			else
				for _, v in threads do
					task.cancel(v)
				end
				table.clear(threads)
			end
		end,
		Tooltip = 'Prevent people from using animations outside of the game\'s scope'
	})
end)

--Blatant/AntiKillPlane.lua
run(function()
	local AntiKillPlane

	AntiKillPlane = Vanta.Categories.Blatant:CreateModule({
		Name = 'AntiKillPlane',
		Function = function(callback)
			if callback then
				AntiKillPlane:Clean(runService.Heartbeat:Connect(function()
					if entitylib.isAlive then
						local root = entitylib.character.RootPart
						local diff = math.clamp(root.Position.Y, -10, 179.99) - root.Position.Y

						if math.abs(diff) > 0 then
							root.CFrame += Vector3.new(0, diff, 0)
							root.AssemblyLinearVelocity *= Vector3.new(1, 0, 1)
						end
					end
				end))
			end
		end,
		Tooltip = 'Prevents you from touching the kill plane'
	})
end)

--Blatant/AntiRiotShield.lua
run(function()
	local AntiRiotShield

	AntiRiotShield = Vanta.Categories.Blatant:CreateModule({
		Name = 'AntiRiotShield',
		Function = function(callback)
			if callback then
				repeat
					for _, entity in entitylib.List do
						local shield = entity.Character:FindFirstChild('RiotShieldPart')
						if shield then
							shield.CanQuery = false
						end
					end

					task.wait(0.05)
				until not AntiRiotShield.Enabled
			else
				for _, entity in entitylib.List do
					local shield = entity.Character:FindFirstChild('RiotShieldPart')
					if shield then
						shield.CanQuery = true
					end
				end
			end
		end,
		Tooltip = 'Allow you to shoot through riot shields.'
	})
end)

--Blatant/AntiTaze.lua
run(function()
	local AntiTaze
	local old, connection

	local function EntityAdded()
		if old then return end

		repeat
			connection = nil
			for _, conn in getconnections(replicatedStorage.GunRemotes.PlayerTased.OnClientEvent) do
				if typeof(conn.Function) == 'function' then
					connection = conn
					break
				end
			end

			if not connection then
				task.wait(0.25)
			end
		until connection or not AntiTaze.Enabled

		if not (connection and AntiTaze.Enabled) then return end

		old = hookfunction(connection.Function, function()
			local char = lplr.Character
			lplr:SetAttribute('BackpackEnabled', false)
			if entitylib.isAlive then
				entitylib.character.Humanoid:UnequipTools()
			end

			task.wait(3.5)
			if lplr.Character == char then
				lplr:SetAttribute('BackpackEnabled', true)
			end
		end)
	end

	AntiTaze = Vanta.Categories.Blatant:CreateModule({
		Name = 'AntiTaze',
		Function = function(callback)
			if callback then
				AntiTaze:Clean(entitylib.Events.LocalAdded:Connect(function()
					task.spawn(EntityAdded)
				end))
				task.spawn(EntityAdded)
			elseif old then
				if restorefunction then
					pcall(restorefunction, connection.Function)
				else
					pcall(hookfunction, connection.Function, old)
				end

				old = nil
			end
		end,
		Tooltip = 'Prevent you from getting tazed'
	})
end)

--Blatant/AutoArrest.lua
run(function()
	local AutoArrest
	local Range
	local HandCheck
	local CooldownBar
	local toggles = {}
	local cdholder, cdframe, cdlabel
	local arrestCooldown = 0

	AutoArrest = Vanta.Categories.Blatant:CreateModule({
		Name = 'AutoArrest',
		Function = function(callback)
			if callback then
				repeat
					local clock = os.clock()
					local check = arrestCooldown < clock
					if HandCheck.Enabled then
						local tool = entitylib.isAlive and lplr.Character:FindFirstChildWhichIsA('Tool')
						check = check and tool and tool.Name == 'Handcuffs'
					end

					if check then
						local entities = entitylib.AllPosition({
							Range = Range.Value,
							Players = true,
							Part = 'RootPart',
							TargetCheck = true
						})

						for _, ent in entities do
							if not ent.Character:GetAttribute('Arrested') then
								local toggle = ent.Player.Team and toggles[ent.Player.Team.Name]
								if toggle and not toggle.Enabled then
									continue
								end

								if ent.Player.Team == teams.Inmates and ent.Character:GetAttribute('Hostile') and not ent.Character:GetAttribute('Tased') then
									continue
								end

								if replicatedStorage.Remotes.ArrestPlayer:InvokeServer(ent.Player, 1) then
									arrestCooldown = os.clock() + 7
									vapeEvents.Arrested:Fire()
									notif('AutoArrest', 'Arrested '..(ent.Player.Name), 7)
								end

								break
							end
						end
					end

					if cdholder then
						cdholder.Visible = arrestCooldown > clock

						if cdholder.Visible then
							local diff = arrestCooldown - clock
							cdframe.Size = UDim2.new(math.clamp(diff / 7, 0, 1), -2, 1, -2)
							cdlabel.Text = (math.round(diff * 10) / 10)..'s'
						end
					end

					task.wait(0.05)
				until not AutoArrest.Enabled
			else
				if cdholder then
					cdholder.Visible = false
				end
			end
		end,
		Tooltip = 'Automatically uses handcuffs on nearby entities'
	})
	Range = AutoArrest:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 8,
		Default = 8,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	HandCheck = AutoArrest:CreateToggle({
		Name = 'Hand Check',
		Tooltip = 'Only arrest if you have handcuffs equipped.'
	})
	CooldownBar = AutoArrest:CreateToggle({
		Name = 'Cooldown Bar',
		Function = function(callback)
			if callback then
				cdholder = Instance.new('Frame')
				cdholder.Visible = false
				cdholder.BorderSizePixel = 0
				cdholder.BackgroundTransparency = 0.7
				cdholder.AnchorPoint = Vector2.new(0.5, 0)
				cdholder.BackgroundColor3 = Color3.new(1, 1, 1)
				cdholder.Size = UDim2.new(0.1, 0, 0, 5)
				cdholder.Position = UDim2.fromScale(0.5, 0.55)
				cdholder.Parent = Vanta.gui
				cdframe = Instance.new('Frame')
				cdframe.BorderSizePixel = 0
				cdframe.BackgroundTransparency = 0.3
				cdframe.BackgroundColor3 = Color3.new(1, 1, 1)
				cdframe.Size = UDim2.new(1, -2, 1, -2)
				cdframe.Position = UDim2.fromOffset(1, 1)
				cdframe.Parent = cdholder
				cdlabel = Instance.new('TextLabel')
				cdlabel.Size = UDim2.new(1, 0, 0, 14)
				cdlabel.Position = UDim2.fromOffset(0, 10)
				cdlabel.BackgroundTransparency = 1
				cdlabel.TextColor3 = Color3.new(1, 1, 1)
				cdlabel.TextScaled = true
				cdlabel.TextStrokeTransparency = 0
				cdlabel.Font = Enum.Font.Arial
				cdlabel.Parent = cdholder
			else
				if cdholder then
					cdholder:Destroy()
					cdholder = nil
				end
			end
		end,
		Tooltip = 'Show the cooldown for arresting'
	})

	for _, v in {'Inmates', 'Criminals'} do
		toggles[v] = AutoArrest:CreateToggle({
			Name = 'Arrest '..v,
			Default = true
		})
	end
end)

--Blatant/AutoReset.lua
run(function()
	local AutoReset

	AutoReset = Vanta.Categories.Blatant:CreateModule({
		Name = 'AutoReset',
		Function = function(callback)
			if callback then
				AutoReset:Clean(lplr:GetPropertyChangedSignal('Team'):Connect(function()
					if lplr.Team == teams.Criminals and entitylib.isAlive then
						entitylib.character.Humanoid:ChangeState(Enum.HumanoidStateType.Dead)
					end
				end))
			end
		end,
		Tooltip = 'Automatically reset after becoming a criminal.'
	})
end)

--Blatant/AutoTaze.lua
run(function()
	local AutoTaze
	local Range
	local VelocityCheck
	local cooldown = 0

	AutoTaze = Vanta.Categories.Blatant:CreateModule({
		Name = 'AutoTaze',
		Function = function(callback)
			if callback then
				repeat
					local backpack = lplr:FindFirstChildWhichIsA('Backpack')
					local taser = backpack and backpack:FindFirstChild('Taser')

					if taser and (taser:GetAttribute('CurrentAmmo') or 1) > 0 and cooldown < os.clock() and (arrestCooldown - os.clock()) < 3 then
						if not VelocityCheck.Enabled or entitylib.isAlive and entitylib.character.RootPart.AssemblyLinearVelocity.Magnitude < 40 then
							local entities = entitylib.AllPosition({
								Range = Range.Value,
								AttackCheck = false,
								Wallcheck = true,
								Part = 'Head',
								Origin = entitylib.isAlive and entitylib.character.Head.Position or Vector3.zero,
								Players = true
							})

							for _, entity in entities do
								if not (entity.Character:GetAttribute('Tased') or entity.Character:GetAttribute('Arrested')) then
									cooldown = os.clock() + 2
									entitylib.character.Humanoid:EquipTool(taser)
									break
								end
							end
						end
					end

					task.wait(0.05)
				until not AutoTaze.Enabled
			end
		end,
		Tooltip = 'Automatically taze people around you. (only works with SilentAim AutoFire with Position Mode enabled)'
	})
	Range = AutoTaze:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 52,
		Default = 52,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	VelocityCheck = AutoTaze:CreateToggle({
		Name = 'Velocity Check',
		Default = true
	})
end)

--Blatant/FenceGodmode.lua
run(function()
	local FenceGodmode

	FenceGodmode = Vanta.Categories.Blatant:CreateModule({
		Name = 'FenceGodmode',
		Function = function(callback)
			for _, fence in workspace.Prison_Fences:QueryDescendants('BasePart:has(> TouchTransmitter)') do
				fence.CanTouch = not callback
			end
		end,
		Tooltip = 'Ignore damage from standing ontop of fences.'
	})
end)

--Blatant/GunModifications.lua
run(function()
	local GunModifications
	local Spread
	local FireRate
	local Automatic
	local olddata, old = {}
	local hookedequip

	local function Modify()
		local data = debug.getupvalue(oldshoot or pl.Shoot, 10)
		if data and GunModifications.Enabled then
			if old ~= data then
				olddata = table.clone(data)
				old = data
			end

			data.SpreadRadius = Spread.Enabled and 0 or olddata.SpreadRadius
			data.FireRate = (olddata.FireRate or 0) * (FireRate.Value / 100)
			data.AutoFire = Automatic.Enabled or olddata.AutoFire
		end
	end


	GunModifications = Vanta.Categories.Blatant:CreateModule({
		Name = 'GunModifications',
		Function = function(callback)
			if callback then
				hookedequip = pl.Equip
				oldequip = safeHook(hookedequip, function(...)
					local res = table.pack(oldequip(...))
					Modify()
					return unpack(res, 1, res.n)
				end)

				Modify()
			else
				if oldequip and hookedequip then
					safeUnhook(hookedequip, oldequip)
					hookedequip = nil
				end

				if old then
					for i, v in olddata do
						old[i] = v
					end
					table.clear(olddata)
					old = nil
				end
			end
		end,
		Tooltip = 'Apply various modifications to enhance any firearm'
	})
	FireRate = GunModifications:CreateSlider({
		Name = 'FireRate Multiplier',
		Min = 1,
		Max = 100,
		Default = 100,
		Suffix = '%',
		Function = Modify
	})
	Spread = GunModifications:CreateToggle({
		Name = 'No Spread',
		Function = Modify
	})
	Automatic = GunModifications:CreateToggle({
		Name = 'Full Automatic',
		Function = Modify
	})
end)

--Blatant/Killaura.lua
run(function()
	local Killaura
	local Targets
	local AttackRange
	local AngleSlider
	local Max
	local Mouse
	local BoxSwingColor
	local BoxAttackColor
	local ParticleTexture
	local ParticleColor1
	local ParticleColor2
	local ParticleSize
	local Face
	local SkipTeam
	local Particles, Boxes = {}, {}

	Killaura = Vanta.Categories.Blatant:CreateModule({
		Name = 'Killaura',
		Function = function(callback)
			if callback then
				local attacked = {}

				repeat
					table.clear(attacked)

					if not Mouse.Enabled or inputService:IsMouseButtonPressed(0) then
						local entities = entitylib.AllPosition({
							Range = AttackRange.Value,
							Wallcheck = Targets.Walls.Enabled or nil,
							Part = 'RootPart',
							Players = Targets.Players.Enabled,
							NPCs = Targets.NPCs.Enabled,
							Limit = Max.Value,
							AttackCheck = true,
							SkipTeam = SkipTeam.Enabled or lplr.Team ~= teams.Guards
						})

						if entities[1] then
							local root = entitylib.character.RootPart
							local selfpos = root.Position
							local localfacing = root.CFrame.LookVector * flatMask
							local maxAngle = math.rad(AngleSlider.Value) / 2

							for _, entity in entities do
								local delta = (entity.RootPart.Position - selfpos) * flatMask
								if math.acos(localfacing:Dot(delta.Unit)) > maxAngle then continue end

								targetinfo.Targets[entity] = os.clock() + 1
								table.insert(attacked, entity)

								replicatedStorage.meleeEvent:FireServer(entity.Player, 1, 1)
							end
						end
					end

					local color = Color3.fromHSV(BoxAttackColor.Hue, BoxAttackColor.Sat, BoxAttackColor.Value)
					local transparency = 1 - BoxAttackColor.Opacity

					for index, box in Boxes do
						box.Adornee = attacked[index] and attacked[index].RootPart or nil
						if box.Adornee then
							box.Color3 = color
							box.Transparency = transparency
						end
					end

					for index, particle in Particles do
						particle.Parent = attacked[index] and gameCamera or nil
						particle.Position = attacked[index] and attacked[index].RootPart.Position or Vector3.new(math.huge, math.huge, math.huge)
					end

					if Face.Enabled and attacked[1] then
						local root = entitylib.character.RootPart
						local vec = attacked[1].RootPart.Position * flatMask
						root.CFrame = CFrame.lookAt(root.Position, Vector3.new(vec.X, root.Position.Y + 0.01, vec.Z))
					end

					task.wait(0.05)
				until not Killaura.Enabled
			else
				for _, box in Boxes do
					box.Adornee = nil
				end

				for _, particle in Particles do
					particle.Parent = nil
				end
			end
		end,
		Tooltip = 'Attack players around you\nwithout aiming at them.'
	})
	Targets = Killaura:CreateTargets({
		Players = true
	})
	SkipTeam = Killaura:CreateToggle({
		Name = 'SkipTeam',
		Default = false,
		Tooltip = 'Allows Guards to target non-Guard players, but never other Guards.'
	})
	AttackRange = Killaura:CreateSlider({
		Name = 'Attack range',
		Min = 1,
		Max = 12,
		Default = 12,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	AngleSlider = Killaura:CreateSlider({
		Name = 'Max angle',
		Min = 1,
		Max = 360,
		Default = 360
	})
	Max = Killaura:CreateSlider({
		Name = 'Max targets',
		Min = 1,
		Max = 10,
		Default = 10
	})
	Mouse = Killaura:CreateToggle({Name = 'Require mouse down'})
	Killaura:CreateToggle({
		Name = 'Show target',
		Function = function(callback)
			BoxSwingColor.Object.Visible = callback
			BoxAttackColor.Object.Visible = callback
			if callback then
				for i = 1, 10 do
					local box = Instance.new('BoxHandleAdornment')
					box.Adornee = nil
					box.AlwaysOnTop = true
					box.Size = Vector3.new(3, 5, 3)
					box.CFrame = CFrame.new(0, -0.5, 0)
					box.ZIndex = 0
					box.Parent = Vanta.holder
					Boxes[i] = box
				end
			else
				for _, box in Boxes do
					box:Destroy()
				end
				table.clear(Boxes)
			end
		end
	})
	BoxSwingColor = Killaura:CreateColorSlider({
		Name = 'Target Color',
		Darker = true,
		DefaultHue = 0.6,
		DefaultOpacity = 0.5,
		Visible = false
	})
	BoxAttackColor = Killaura:CreateColorSlider({
		Name = 'Attack Color',
		Darker = true,
		DefaultOpacity = 0.5,
		Visible = false
	})
	Killaura:CreateToggle({
		Name = 'Target particles',
		Function = function(callback)
			ParticleTexture.Object.Visible = callback
			ParticleColor1.Object.Visible = callback
			ParticleColor2.Object.Visible = callback
			ParticleSize.Object.Visible = callback

			if callback then
				for i = 1, 10 do
					local part = Instance.new('Part')
					part.Size = Vector3.new(2, 4, 2)
					part.Anchored = true
					part.CanCollide = false
					part.Transparency = 1
					part.CanQuery = false
					part.Parent = Killaura.Enabled and gameCamera or nil
					local particles = Instance.new('ParticleEmitter')
					particles.Brightness = 1.5
					particles.Size = NumberSequence.new(ParticleSize.Value)
					particles.Shape = Enum.ParticleEmitterShape.Sphere
					particles.Texture = ParticleTexture.Value
					particles.Transparency = NumberSequence.new(0)
					particles.Lifetime = NumberRange.new(0.4)
					particles.Speed = NumberRange.new(16)
					particles.Rate = 128
					particles.Drag = 16
					particles.ShapePartial = 1
					particles.Color = ColorSequence.new({
						ColorSequenceKeypoint.new(0, Color3.fromHSV(ParticleColor1.Hue, ParticleColor1.Sat, ParticleColor1.Value)),
						ColorSequenceKeypoint.new(1, Color3.fromHSV(ParticleColor2.Hue, ParticleColor2.Sat, ParticleColor2.Value))
					})
					particles.Parent = part
					Particles[i] = part
				end
			else
				for _, particle in Particles do
					particle:Destroy()
				end
				table.clear(Particles)
			end
		end
	})
	ParticleTexture = Killaura:CreateTextBox({
		Name = 'Texture',
		Default = 'rbxassetid://14736249347',
		Function = function()
			for _, particle in Particles do
				particle.ParticleEmitter.Texture = ParticleTexture.Value
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleColor1 = Killaura:CreateColorSlider({
		Name = 'Color Begin',
		Function = function(hue, sat, val)
			for _, particle in Particles do
				particle.ParticleEmitter.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromHSV(hue, sat, val)),
					ColorSequenceKeypoint.new(1, Color3.fromHSV(ParticleColor2.Hue, ParticleColor2.Sat, ParticleColor2.Value))
				})
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleColor2 = Killaura:CreateColorSlider({
		Name = 'Color End',
		Function = function(hue, sat, val)
			for _, particle in Particles do
				particle.ParticleEmitter.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromHSV(ParticleColor1.Hue, ParticleColor1.Sat, ParticleColor1.Value)),
					ColorSequenceKeypoint.new(1, Color3.fromHSV(hue, sat, val))
				})
			end
		end,
		Darker = true,
		Visible = false
	})
	ParticleSize = Killaura:CreateSlider({
		Name = 'Size',
		Min = 0,
		Max = 1,
		Default = 0.2,
		Decimal = 100,
		Function = function(val)
			for _, particle in Particles do
				particle.ParticleEmitter.Size = NumberSequence.new(val)
			end
		end,
		Darker = true,
		Visible = false
	})
	Face = Killaura:CreateToggle({
		Name = 'Face target'
	})
end)

--Blatant/NoJumpCooldown.lua
run(function()
	local NoJumpCooldown
	local old

	local function EntityAdded(ent)
		old = getconnections(ent.Humanoid:GetPropertyChangedSignal('Jump'))[1]
		if not old then
			repeat
				old = getconnections(ent.Humanoid:GetPropertyChangedSignal('Jump'))[1]
				task.wait()
			until old or not NoJumpCooldown.Enabled

			if not NoJumpCooldown.Enabled then
				return
			end
		end

		if old then
			old:Disable()
		end
	end

	NoJumpCooldown = Vanta.Categories.Blatant:CreateModule({
		Name = 'NoJumpCooldown',
		Function = function(callback)
			if callback then
				NoJumpCooldown:Clean(entitylib.Events.LocalAdded:Connect(EntityAdded))
				if entitylib.isAlive then
					task.spawn(EntityAdded, entitylib.character)
				end
			else
				if old then
					old:Enable()
					old = nil
				end
			end
		end,
		Tooltip = 'Remove the stamina cooldown from jumping'
	})
end)

--Blatant/VehicleFly.lua
run(function()
	local VehicleFly
	local Mode
	local Speed
	local welds = {}
	local hoverVelocity = Vector3.new(0, 2.25, 0)
	local up, down = 0, 0

	VehicleFly = Vanta.Categories.Blatant:CreateModule({
		Name = 'VehicleFly',
		Function = function(callback)
			if callback then
				up, down = 0, 0
				for _, v in {'InputBegan', 'InputEnded'} do
					VehicleFly:Clean(inputService[v]:Connect(function(input)
						if not inputService:GetFocusedTextBox() then
							if input.KeyCode == Enum.KeyCode.E then
								up = v == 'InputBegan' and 1 or 0
							elseif input.KeyCode == Enum.KeyCode.Q then
								down = v == 'InputBegan' and -1 or 0
							end
						end
					end))
				end

				if Mode.Value == 'Part' then
					local part = Instance.new('Part')
					part.Size = Vector3.new(50, 1, 50)
					part.Anchored = true
					part.CanQuery = false
					part.Transparency = 1

					VehicleFly:Clean(part)
					repeat
						local seat = entitylib.isAlive and entitylib.character.Humanoid.SeatPart
						if seat then
							part.CFrame = CFrame.new(seat.Position - Vector3.new(0, 2.2 - (up + down), 0))
							part.Parent = workspace
						else
							part.Parent = nil
						end

						task.wait(0.05)
					until not VehicleFly.Enabled
				else
					local inCar = false
					local old
					VehicleFly:Clean(runService.PreSimulation:Connect(function(dt)
						local seat = entitylib.isAlive and entitylib.character.Humanoid.SeatPart
						local root = seat and entitylib.character.RootPart

						if root then
							if seat ~= old then
								inCar = seat:IsDescendantOf(workspace.CarContainer) and seat:IsA('VehicleSeat')
								if inCar then
									welds = seat.Parent.Parent.Wheels:QueryDescendants('Rotate')
									for _, weld in welds do
										weld.Enabled = false
									end
								end

								old = seat
							end

							if inCar then
								local humanoid = entitylib.character.Humanoid
								root.AssemblyLinearVelocity = hoverVelocity
								root.CFrame = CFrame.lookAlong(root.Position, gameCamera.CFrame.LookVector) + (humanoid.MoveDirection + Vector3.new(0, up + down, 0)) * Speed.Value * dt

								if gameCamera.CameraSubject ~= humanoid then
									gameCamera.CameraSubject = humanoid
								end
							end
						elseif old then
							for _, weld in welds do
								weld.Enabled = true
							end
							old = nil
						end
					end))
				end
			else
				for _, weld in welds do
					weld.Enabled = true
				end
				table.clear(welds)
			end
		end,
		Tooltip = 'Allow you to fly with a vehicle'
	})
	Mode = VehicleFly:CreateDropdown({
		Name = 'Mode',
		List = {'CFrame', 'Part'},
		Function = function(val)
			Speed.Object.Visible = val == 'CFrame'
			if VehicleFly.Enabled then
				VehicleFly:Toggle()
				VehicleFly:Toggle()
			end
		end
	})
	Speed = VehicleFly:CreateSlider({
		Name = 'Speed',
		Min = 1,
		Max = 100,
		Default = 60,
		Darker = true
	})
end)

--Blatant/VehicleSpeed.lua
run(function()
	local VehicleSpeed
	local Speed
	local old
	local seats = {}

	VehicleSpeed = Vanta.Categories.Blatant:CreateModule({
		Name = 'VehicleSpeed',
		Function = function(callback)
			if callback then
				repeat
					local seat = entitylib.isAlive and entitylib.character.Humanoid.SeatPart
					if seat then
						if seat ~= old then
							if seat:IsDescendantOf(workspace.CarContainer) then
								seats = seat.Parent.Parent:QueryDescendants('VehicleSeat')
							end

							old = seat
						end

						for _, seat in seats do
							seat.MaxSpeed = Speed.Value
							seat.Torque = 4
						end
					end

					task.wait()
				until not VehicleSpeed.Enabled
			else
				table.clear(seats)
			end
		end,
		Tooltip = 'Increase vehicle speed'
	})
	Speed = VehicleSpeed:CreateSlider({
		Name = 'Speed',
		Min = 80,
		Max = 200,
		Default = 140
	})
end)

--Blatant/VehicleWallbang.lua
run(function()
	VehicleWallbang = Vanta.Categories.Blatant:CreateModule({
		Name = 'VehicleWallbang',
		Function = function(callback)
			OriginScanner:UpdateIgnore()

			if not pl.ShootParams then return end

			pl.ShootParams.FilterDescendantsInstances = callback and {lplr.Character, workspace.CarContainer} or {lplr.Character}

			if callback then
				VehicleWallbang:Clean(entitylib.Events.LocalAdded:Connect(function()
					task.defer(function()
						if pl.ShootParams then
							pl.ShootParams.FilterDescendantsInstances = {lplr.Character, workspace.CarContainer}
						end
					end)
				end))
			end
		end,
		Tooltip = 'Allow you to shoot through vehicles.'
	})
end)

--Blatant/Movement.lua
--Speed, Phase, LongJump, TargetStrafe, Fly, HighJump, Spider, SpinBot, Timer and MouseTP.
--Ported from the Inhaler fork of Vape V4 (universal modules, CC BY 4.0). Shared state lives in `Move`.
local Move = {
	friction = {},
	oldfrict = {},
	Fly = {Enabled = false},
	LongJump = {Enabled = false},
	Phase = {Enabled = false},
	Spider = {Enabled = false},
	SpiderShift = false,
	TargetStrafeVector = nil
}

function Move.calculateMoveVector(vec)
	local c, s
	local _, _, _, R00, R01, R02, _, _, R12, _, _, R22 = gameCamera.CFrame:GetComponents()
	if R12 < 1 and R12 > -1 then
		c = R22
		s = R02
	else
		c = R00
		s = -R01 * math.sign(R12)
	end
	vec = Vector3.new((c * vec.X + s * vec.Z), 0, (c * vec.Z - s * vec.X)) / math.sqrt(c * c + s * s)
	return vec.Unit == vec.Unit and vec.Unit or Vector3.zero
end

function Move.updateVelocity()
	local count = 0
	for _ in Move.friction do count += 1 end

	if count > 0 then
		if entitylib.isAlive then
			for _, part in entitylib.character.Character:GetChildren() do
				if part:IsA('BasePart') and part.Name ~= 'HumanoidRootPart' and not Move.oldfrict[part] then
					Move.oldfrict[part] = part.CustomPhysicalProperties or 'none'
					part.CustomPhysicalProperties = PhysicalProperties.new(0.0001, 0.2, 0.5, 1, 1)
				end
			end
		end
	else
		for part, data in Move.oldfrict do
			part.CustomPhysicalProperties = data ~= 'none' and data or nil
		end

		table.clear(Move.oldfrict)
	end
end

function Move.motorMove(target, cf)
	local part = Instance.new('Part')
	part.Anchored = true
	part.Parent = workspace
	local motor = Instance.new('Motor6D')
	motor.Part0 = target
	motor.Part1 = part
	motor.C1 = cf
	motor.Parent = part
	task.delay(0, part.Destroy, part)
end

Move.SpeedMethods = {
	Velocity = function(options, moveDirection)
		local root = entitylib.character.RootPart
		root.AssemblyLinearVelocity = (moveDirection * options.Value.Value) + Vector3.new(0, root.AssemblyLinearVelocity.Y, 0)
	end,
	Impulse = function(options, moveDirection)
		local root = entitylib.character.RootPart
		local diff = ((moveDirection * options.Value.Value) - root.AssemblyLinearVelocity) * Vector3.new(1, 0, 1)
		if diff.Magnitude > (moveDirection == Vector3.zero and 10 or 2) then
			root:ApplyImpulse(diff * root.AssemblyMass)
		end
	end,
	CFrame = function(options, moveDirection, dt)
		local root = entitylib.character.RootPart
		local dest = (moveDirection * math.max(options.Value.Value - entitylib.character.Humanoid.WalkSpeed, 0) * dt)
		if options.WallCheck.Enabled then
			options.rayCheck.FilterDescendantsInstances = {lplr.Character, gameCamera}
			options.rayCheck.CollisionGroup = root.CollisionGroup
			local ray = workspace:Raycast(root.Position, dest, options.rayCheck)
			if ray then
				dest = ((ray.Position + ray.Normal) - root.Position)
			end
		end
		root.CFrame += dest
	end,
	TP = function(options, moveDirection)
		if options.TPTiming < os.clock() then
			options.TPTiming = os.clock() + options.TPFrequency.Value
			Move.SpeedMethods.CFrame(options, moveDirection, 1)
		end
	end,
	WalkSpeed = function(options)
		if not options.WalkSpeed then options.WalkSpeed = entitylib.character.Humanoid.WalkSpeed end
		entitylib.character.Humanoid.WalkSpeed = options.Value.Value
	end,
	Pulse = function(options, moveDirection)
		local root = entitylib.character.RootPart
		local dt = math.max(options.Value.Value - entitylib.character.Humanoid.WalkSpeed, 0)
		dt = dt * (1 - math.min((os.clock() % (options.PulseLength.Value + options.PulseDelay.Value)) / options.PulseLength.Value, 1))
		root.AssemblyLinearVelocity = (moveDirection * (entitylib.character.Humanoid.WalkSpeed + dt)) + Vector3.new(0, root.AssemblyLinearVelocity.Y, 0)
	end
}

Move.SpeedMethodList = {'Velocity'}
for name in Move.SpeedMethods do
	if not table.find(Move.SpeedMethodList, name) then
		table.insert(Move.SpeedMethodList, name)
	end
end

Vanta:Clean(entitylib.Events.LocalAdded:Connect(Move.updateVelocity))

--Speed
run(function()
	local Speed
	local Mode
	local Options
	local AutoJump
	local AutoJumpCustom
	local AutoJumpValue
	local CustomProperties
	local w, s, a, d = 0, 0, 0, 0

	Speed = Vanta.Categories.Blatant:CreateModule({
		Name = 'Speed',
		Function = function(callback)
			Move.friction.Speed = callback and CustomProperties.Enabled or nil
			Move.updateVelocity()
			if callback then
				Speed:Clean(runService.PreSimulation:Connect(function(dt)
					if entitylib.isAlive and not Move.Fly.Enabled and not Move.LongJump.Enabled then
						local state = entitylib.character.Humanoid:GetState()
						if state == Enum.HumanoidStateType.Climbing then return end

						local movevec = Move.TargetStrafeVector or Options.MoveMethod.Value == 'Direct' and Move.calculateMoveVector(Vector3.new(a + d, 0, w + s)) or entitylib.character.Humanoid.MoveDirection
						Move.SpeedMethods[Mode.Value](Options, movevec, dt)
						if AutoJump.Enabled and entitylib.character.Humanoid.FloorMaterial ~= Enum.Material.Air and movevec ~= Vector3.zero then
							if AutoJumpCustom.Enabled then
								local velocity = entitylib.character.RootPart.Velocity * Vector3.new(1, 0, 1)
								entitylib.character.RootPart.Velocity = Vector3.new(velocity.X, AutoJumpValue.Value, velocity.Z)
							else
								entitylib.character.Humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
							end
						end
					end
				end))

				w, s, a, d = inputService:IsKeyDown(Enum.KeyCode.W) and -1 or 0, inputService:IsKeyDown(Enum.KeyCode.S) and 1 or 0, inputService:IsKeyDown(Enum.KeyCode.A) and -1 or 0, inputService:IsKeyDown(Enum.KeyCode.D) and 1 or 0
				for _, v in {'InputBegan', 'InputEnded'} do
					Speed:Clean(inputService[v]:Connect(function(input)
						if not inputService:GetFocusedTextBox() then
							if input.KeyCode == Enum.KeyCode.W then
								w = v == 'InputBegan' and -1 or 0
							elseif input.KeyCode == Enum.KeyCode.S then
								s = v == 'InputBegan' and 1 or 0
							elseif input.KeyCode == Enum.KeyCode.A then
								a = v == 'InputBegan' and -1 or 0
							elseif input.KeyCode == Enum.KeyCode.D then
								d = v == 'InputBegan' and 1 or 0
							end
						end
					end))
				end
			else
				if Options.WalkSpeed and entitylib.isAlive then
					entitylib.character.Humanoid.WalkSpeed = Options.WalkSpeed
				end
				Options.WalkSpeed = nil
			end
		end,
		ExtraText = function()
			return Mode.Value
		end,
		Tooltip = 'Increases your movement with various methods'
	})
	Mode = Speed:CreateDropdown({
		Name = 'Mode',
		List = Move.SpeedMethodList,
		Function = function(val)
			Options.WallCheck.Object.Visible = val == 'CFrame' or val == 'TP'
			Options.TPFrequency.Object.Visible = val == 'TP'
			Options.PulseLength.Object.Visible = val == 'Pulse'
			Options.PulseDelay.Object.Visible = val == 'Pulse'
			if Speed.Enabled then
				Speed:Toggle()
				Speed:Toggle()
			end
		end,
		Tooltip = 'Velocity - smooth physics based movement\nImpulse - same as velocity, using forces\nCFrame - moves the root directly\nTP - big teleports on an interval\nPulse - short bursts of speed\nWalkSpeed - the classic one, most likely to get flagged'
	})
	Options = {
		MoveMethod = Speed:CreateDropdown({
			Name = 'Move Mode',
			List = {'MoveDirection', 'Direct'},
			Tooltip = 'MoveDirection - uses the game input\nDirect - works out the input itself'
		}),
		Value = Speed:CreateSlider({
			Name = 'Speed',
			Min = 1,
			Max = 150,
			Default = 50,
			Suffix = function(val)
				return val == 1 and 'stud' or 'studs'
			end
		}),
		TPFrequency = Speed:CreateSlider({
			Name = 'TP Frequency',
			Min = 0,
			Max = 1,
			Decimal = 100,
			Darker = true,
			Visible = false,
			Suffix = function(val)
				return val == 1 and 'second' or 'seconds'
			end
		}),
		PulseLength = Speed:CreateSlider({
			Name = 'Pulse Length',
			Min = 0,
			Max = 1,
			Decimal = 100,
			Darker = true,
			Visible = false,
			Suffix = function(val)
				return val == 1 and 'second' or 'seconds'
			end
		}),
		PulseDelay = Speed:CreateSlider({
			Name = 'Pulse Delay',
			Min = 0,
			Max = 1,
			Decimal = 100,
			Darker = true,
			Visible = false,
			Suffix = function(val)
				return val == 1 and 'second' or 'seconds'
			end
		}),
		WallCheck = Speed:CreateToggle({
			Name = 'Wall Check',
			Default = true,
			Darker = true,
			Visible = false
		}),
		TPTiming = os.clock(),
		rayCheck = RaycastParams.new()
	}
	Options.rayCheck.RespectCanCollide = true
	CustomProperties = Speed:CreateToggle({
		Name = 'Custom Properties',
		Function = function()
			if Speed.Enabled then
				Speed:Toggle()
				Speed:Toggle()
			end
		end,
		Default = true
	})
	AutoJump = Speed:CreateToggle({
		Name = 'AutoJump',
		Function = function(callback)
			AutoJumpCustom.Object.Visible = callback
		end
	})
	AutoJumpCustom = Speed:CreateToggle({
		Name = 'Custom Jump',
		Function = function(callback)
			AutoJumpValue.Object.Visible = callback
		end,
		Tooltip = 'Lets you set the jump power',
		Darker = true,
		Visible = false
	})
	AutoJumpValue = Speed:CreateSlider({
		Name = 'Jump Power',
		Min = 1,
		Max = 50,
		Default = 30,
		Darker = true,
		Visible = false
	})
end)

--Phase
run(function()
	local Phase
	local Mode
	local StudLimit = {Object = {}}
	local rayCheck = RaycastParams.new()
	rayCheck.RespectCanCollide = true
	local overlapCheck = OverlapParams.new()
	local modified, fflag = {}
	local teleported

	local function grabClosestNormal(ray)
		local partCF, mag, closest = ray.Instance.CFrame, 0, Enum.NormalId.Top

		for _, normal in Enum.NormalId:GetEnumItems() do
			local dot = partCF:VectorToWorldSpace(Vector3.fromNormalId(normal)):Dot(ray.Normal)
			if dot > mag then
				mag, closest = dot, normal
			end
		end

		return Vector3.fromNormalId(closest).X ~= 0 and 'X' or 'Z'
	end

	local function setFlag(value)
		if setfflag then
			pcall(setfflag, 'AssemblyExtentsExpansionStudHundredth', value)
		end
	end

	local Functions = {
		Part = function()
			local chars = {gameCamera, lplr.Character}
			for _, v in entitylib.List do
				table.insert(chars, v.Character)
			end
			overlapCheck.FilterDescendantsInstances = chars

			local parts = workspace:GetPartBoundsInBox(entitylib.character.RootPart.CFrame + Vector3.new(0, 1, 0), entitylib.character.RootPart.Size + Vector3.new(7, entitylib.character.HipHeight, 7), overlapCheck)
			for _, part in parts do
				if part.CanCollide and (not Move.Spider.Enabled or Move.SpiderShift) then
					modified[part] = true
					part.CanCollide = false
				end
			end

			for part in modified do
				if not table.find(parts, part) then
					modified[part] = nil
					part.CanCollide = true
				end
			end
		end,
		Character = function()
			for _, part in lplr.Character:QueryDescendants('BasePart') do
				if part.CanCollide and (not Move.Spider.Enabled or Move.SpiderShift) then
					modified[part] = true
					part.CanCollide = Move.Spider.Enabled and not Move.SpiderShift
				end
			end
		end,
		CFrame = function()
			local chars = {gameCamera, lplr.Character}
			for _, v in entitylib.List do
				table.insert(chars, v.Character)
			end
			rayCheck.FilterDescendantsInstances = chars
			overlapCheck.FilterDescendantsInstances = chars

			local ray = workspace:Raycast(entitylib.character.Head.CFrame.Position, entitylib.character.Humanoid.MoveDirection * 1.1, rayCheck)
			if ray and (not Move.Spider.Enabled or Move.SpiderShift) then
				local phaseDirection = grabClosestNormal(ray)
				if ray.Instance.Size[phaseDirection] <= StudLimit.Value then
					local root = entitylib.character.RootPart
					local dest = root.CFrame + (ray.Normal * (-(ray.Instance.Size[phaseDirection]) - (root.Size.X / 1.5)))

					if #workspace:GetPartBoundsInBox(dest, Vector3.one, overlapCheck) <= 0 then
						if Mode.Value == 'Motor' then
							Move.motorMove(root, dest)
						else
							root.CFrame = dest
						end
					end
				end
			end
		end,
		FFlag = function()
			if teleported then return end
			setFlag('-10000')
			fflag = true
		end
	}
	Functions.Motor = Functions.CFrame

	Phase = Vanta.Categories.Blatant:CreateModule({
		Name = 'Phase',
		Function = function(callback)
			Move.Phase.Enabled = callback
			if callback then
				Phase:Clean(runService.Stepped:Connect(function()
					if entitylib.isAlive then
						Functions[Mode.Value]()
					end
				end))

				if Mode.Value == 'FFlag' then
					Phase:Clean(lplr.OnTeleport:Connect(function()
						teleported = true
						setFlag('30')
					end))
				end
			else
				if fflag then
					setFlag('30')
				end
				for part in modified do
					part.CanCollide = true
				end
				table.clear(modified)
				fflag = nil
			end
		end,
		Tooltip = 'Lets you walk through walls (hold Left Shift to use Phase over Spider)'
	})
	Mode = Phase:CreateDropdown({
		Name = 'Mode',
		List = {'Part', 'Character', 'CFrame', 'Motor', 'FFlag'},
		Function = function(val)
			StudLimit.Object.Visible = val == 'CFrame' or val == 'Motor'
			if fflag then
				setFlag('30')
			end
			for part in modified do
				part.CanCollide = true
			end
			table.clear(modified)
			fflag = nil
		end,
		Tooltip = 'Part - turns collision off on parts around you\nCharacter - turns off your own collision\nCFrame - moves you past the wall\nMotor - same as CFrame with a bypass\nFFlag - changes physics collisions for everything'
	})
	StudLimit = Phase:CreateSlider({
		Name = 'Wall Size',
		Min = 1,
		Max = 20,
		Default = 5,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Darker = true,
		Visible = false
	})
	Move.Phase = Phase
end)

--LongJump
run(function()
	local LongJump
	local Mode
	local Value
	local AutoDisable

	LongJump = Vanta.Categories.Blatant:CreateModule({
		Name = 'LongJump',
		Function = function(callback)
			if callback then
				local enableTime = os.clock() + 0.1
				LongJump:Clean(runService.PreSimulation:Connect(function(dt)
					if entitylib.isAlive then
						local hum = entitylib.character.Humanoid
						local root = entitylib.character.RootPart

						if hum.FloorMaterial ~= Enum.Material.Air then
							if enableTime < os.clock() and AutoDisable.Enabled then
								if LongJump.Enabled then
									LongJump:Toggle()
								end
							else
								hum:ChangeState(Enum.HumanoidStateType.Jumping)
							end
						end

						local dir = hum.MoveDirection * Value.Value
						if Mode.Value == 'Velocity' then
							root.AssemblyLinearVelocity = dir + Vector3.new(0, root.AssemblyLinearVelocity.Y, 0)
						elseif Mode.Value == 'Impulse' then
							local diff = (dir - root.AssemblyLinearVelocity) * Vector3.new(1, 0, 1)
							if diff.Magnitude > (dir == Vector3.zero and 10 or 2) then
								root:ApplyImpulse(diff * root.AssemblyMass)
							end
						else
							root.CFrame += dir * dt
						end
					end
				end))
			end
		end,
		ExtraText = function()
			return Mode.Value
		end,
		Tooltip = 'Lets you jump farther'
	})
	Mode = LongJump:CreateDropdown({
		Name = 'Mode',
		List = {'Velocity', 'Impulse', 'CFrame'},
		Tooltip = 'Velocity - smooth physics based movement\nImpulse - same as velocity, using forces\nCFrame - moves the root directly'
	})
	Value = LongJump:CreateSlider({
		Name = 'Speed',
		Min = 1,
		Max = 150,
		Default = 50,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	AutoDisable = LongJump:CreateToggle({
		Name = 'Auto Disable',
		Default = true
	})
	Move.LongJump = LongJump
end)

--TargetStrafe
run(function()
	local TargetStrafe
	local Targets
	local SearchRange
	local StrafeRange
	local YFactor
	local rayCheck = RaycastParams.new()
	rayCheck.RespectCanCollide = true
	local module, old

	TargetStrafe = Vanta.Categories.Blatant:CreateModule({
		Name = 'TargetStrafe',
		Function = function(callback)
			if callback then
				if not module then
					local suc = pcall(function() module = require(lplr.PlayerScripts.PlayerModule).controls end)
					if not suc then
						module = {}
					end
				end

				old = module.moveFunction
				local ang, oldent
				module.moveFunction = function(self, vec, face)
					local flymod = Move.Fly
					local wallcheck = Targets.Walls and Targets.Walls.Enabled or false
					local ent = not inputService:IsKeyDown(Enum.KeyCode.S) and entitylib.EntityPosition({
						Range = SearchRange.Value,
						Wallcheck = wallcheck,
						Part = 'RootPart',
						Players = Targets.Players and Targets.Players.Enabled,
						NPCs = Targets.NPCs and Targets.NPCs.Enabled
					})

					if ent then
						local root, targetPos = entitylib.character.RootPart, ent.RootPart.Position
						rayCheck.FilterDescendantsInstances = {lplr.Character, gameCamera, ent.Character}
						rayCheck.CollisionGroup = root.CollisionGroup

						if flymod.Enabled or workspace:Raycast(targetPos, Vector3.new(0, -70, 0), rayCheck) then
							local factor, localPosition = 0, root.Position
							if ent ~= oldent then
								ang = math.deg(select(2, CFrame.lookAt(targetPos, localPosition):ToEulerAnglesYXZ()))
							end

							local yFactor = math.abs(localPosition.Y - targetPos.Y) * (YFactor.Value / 100)
							local entityPos = Vector3.new(targetPos.X, localPosition.Y, targetPos.Z)
							local newPos = entityPos + (CFrame.Angles(0, math.rad(ang), 0).LookVector * (StrafeRange.Value - yFactor))
							local startRay, endRay = entityPos, newPos

							if not wallcheck and workspace:Raycast(targetPos, (localPosition - targetPos), rayCheck) then
								startRay, endRay = entityPos + (CFrame.Angles(0, math.rad(ang), 0).LookVector * (entityPos - localPosition).Magnitude), entityPos
							end

							local ray = workspace:Blockcast(CFrame.new(startRay), Vector3.new(1, entitylib.character.HipHeight + (root.Size.Y / 2), 1), (endRay - startRay), rayCheck)
							if (localPosition - newPos).Magnitude < 3 or ray then
								factor = (8 - math.min((localPosition - newPos).Magnitude, 3))
								if ray then
									newPos = ray.Position + (ray.Normal * 1.5)
									factor = (localPosition - newPos).Magnitude > 3 and 0 or factor
								end
							end

							if not flymod.Enabled and not workspace:Raycast(newPos, Vector3.new(0, -70, 0), rayCheck) then
								newPos = entityPos
								factor = 40
							end

							ang += factor % 360
							vec = ((newPos - localPosition) * Vector3.new(1, 0, 1)).Unit
							vec = vec == vec and vec or Vector3.zero
							Move.TargetStrafeVector = vec
						else
							ent = nil
						end
					end

					Move.TargetStrafeVector = ent and vec or nil
					oldent = ent

					return old(self, vec, face)
				end
			else
				if module and old then
					module.moveFunction = old
				end
				Move.TargetStrafeVector = nil
			end
		end,
		Tooltip = 'Circles around the closest player while Speed or Fly is on'
	})
	Targets = TargetStrafe:CreateTargets({
		Players = true,
		Walls = true
	})
	SearchRange = TargetStrafe:CreateSlider({
		Name = 'Search Range',
		Min = 1,
		Max = 30,
		Default = 24,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	StrafeRange = TargetStrafe:CreateSlider({
		Name = 'Strafe Range',
		Min = 1,
		Max = 30,
		Default = 18,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	YFactor = TargetStrafe:CreateSlider({
		Name = 'Y Factor',
		Min = 0,
		Max = 100,
		Default = 100,
		Suffix = '%'
	})
end)

--Fly
run(function()
	local Fly
	local Options = {TPTiming = os.clock()}
	local Mode
	local FloatMode
	local State
	local MoveMethod
	local VerticalValue
	local BounceLength
	local BounceDelay
	local FloatTPGround
	local FloatTPAir
	local CustomProperties
	local WallCheck
	local PlatformStanding
	local Platform, YLevel, OldYLevel
	local w, s, a, d, up, down = 0, 0, 0, 0, 0, 0
	local rayCheck = RaycastParams.new()
	rayCheck.RespectCanCollide = true
	Options.rayCheck = rayCheck

	local Functions
	Functions = {
		Velocity = function()
			entitylib.character.RootPart.AssemblyLinearVelocity = (entitylib.character.RootPart.AssemblyLinearVelocity * Vector3.new(1, 0, 1)) + Vector3.new(0, 2.25 + ((up + down) * VerticalValue.Value), 0)
		end,
		Impulse = function()
			local root = entitylib.character.RootPart
			local diff = (Vector3.new(0, 2.25 + ((up + down) * VerticalValue.Value), 0) - root.AssemblyLinearVelocity) * Vector3.new(0, 1, 0)

			if diff.Magnitude > 2 then
				root:ApplyImpulse(diff * root.AssemblyMass)
			end
		end,
		CFrame = function(dt)
			local root = entitylib.character.RootPart
			if not YLevel then
				YLevel = root.Position.Y
			end

			YLevel = YLevel + ((up + down) * VerticalValue.Value * dt)
			if WallCheck.Enabled then
				rayCheck.FilterDescendantsInstances = {lplr.Character, gameCamera}
				rayCheck.CollisionGroup = root.CollisionGroup
				local ray = workspace:Raycast(root.Position, Vector3.new(0, YLevel - root.Position.Y, 0), rayCheck)
				if ray then
					YLevel = ray.Position.Y + entitylib.character.HipHeight
				end
			end

			root.AssemblyLinearVelocity *= Vector3.new(1, 0, 1)
			root.CFrame += Vector3.new(0, YLevel - root.Position.Y, 0)
		end,
		Bounce = function()
			Functions.Velocity()
			entitylib.character.RootPart.AssemblyLinearVelocity += Vector3.new(0, ((os.clock() % BounceDelay.Value) / BounceDelay.Value > 0.5 and 1 or -1) * BounceLength.Value, 0)
		end,
		Floor = function()
			Platform.CFrame = down ~= 0 and CFrame.identity or entitylib.character.RootPart.CFrame + Vector3.new(0, -(entitylib.character.HipHeight + 0.5), 0)
		end,
		TP = function(dt)
			Functions.CFrame(dt)

			if os.clock() % (FloatTPAir.Value + FloatTPGround.Value) > FloatTPAir.Value then
				OldYLevel = OldYLevel or YLevel
				rayCheck.FilterDescendantsInstances = {lplr.Character, gameCamera}
				rayCheck.CollisionGroup = entitylib.character.RootPart.CollisionGroup
				local ray = workspace:Raycast(entitylib.character.RootPart.Position, Vector3.new(0, -1000, 0), rayCheck)
				if ray then
					YLevel = ray.Position.Y + entitylib.character.HipHeight
				end
			else
				if OldYLevel then
					YLevel = OldYLevel
					OldYLevel = nil
				end
			end
		end,
		Jump = function(dt)
			local root = entitylib.character.RootPart
			if not YLevel then
				YLevel = root.Position.Y
			end

			YLevel = YLevel + ((up + down) * VerticalValue.Value * dt)
			if root.Position.Y < YLevel then
				entitylib.character.Humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
			end
		end
	}

	Fly = Vanta.Categories.Blatant:CreateModule({
		Name = 'Fly',
		Function = function(callback)
			Move.Fly.Enabled = callback
			if Platform then
				Platform.Parent = callback and gameCamera or nil
			end

			Move.friction.Fly = callback and CustomProperties.Enabled or nil
			Move.updateVelocity()
			if callback then
				Fly:Clean(runService.PreSimulation:Connect(function(dt)
					if entitylib.isAlive then
						if PlatformStanding.Enabled then
							entitylib.character.Humanoid.PlatformStand = true
							entitylib.character.RootPart.AssemblyAngularVelocity = Vector3.zero
							entitylib.character.RootPart.CFrame = CFrame.lookAlong(entitylib.character.RootPart.CFrame.Position, gameCamera.CFrame.LookVector)
						end

						if State.Value ~= 'None' then
							entitylib.character.Humanoid:ChangeState(Enum.HumanoidStateType[State.Value])
						end

						Move.SpeedMethods[Mode.Value](Options, Move.TargetStrafeVector or MoveMethod.Value == 'Direct' and Move.calculateMoveVector(Vector3.new(a + d, 0, w + s)) or entitylib.character.Humanoid.MoveDirection, dt)
						Functions[FloatMode.Value](dt)
					else
						YLevel = nil
						OldYLevel = nil
					end
				end))

				w, s, a, d = inputService:IsKeyDown(Enum.KeyCode.W) and -1 or 0, inputService:IsKeyDown(Enum.KeyCode.S) and 1 or 0, inputService:IsKeyDown(Enum.KeyCode.A) and -1 or 0, inputService:IsKeyDown(Enum.KeyCode.D) and 1 or 0
				up, down = 0, 0
				for _, v in {'InputBegan', 'InputEnded'} do
					Fly:Clean(inputService[v]:Connect(function(input)
						if not inputService:GetFocusedTextBox() then
							local began = v == 'InputBegan'
							if input.KeyCode == Enum.KeyCode.W then
								w = began and -1 or 0
							elseif input.KeyCode == Enum.KeyCode.S then
								s = began and 1 or 0
							elseif input.KeyCode == Enum.KeyCode.A then
								a = began and -1 or 0
							elseif input.KeyCode == Enum.KeyCode.D then
								d = began and 1 or 0
							elseif input.KeyCode == Enum.KeyCode.Space then
								up = began and 1 or 0
							elseif input.KeyCode == Enum.KeyCode.LeftControl then
								down = began and -1 or 0
							end
						end
					end))
				end

				if inputService.TouchEnabled then
					pcall(function()
						local jumpButton = lplr.PlayerGui.TouchGui.TouchControlFrame.JumpButton
						Fly:Clean(jumpButton:GetPropertyChangedSignal('ImageRectOffset'):Connect(function()
							up = jumpButton.ImageRectOffset.X == 146 and 1 or 0
						end))
					end)
				end
			else
				YLevel, OldYLevel = nil, nil
				if entitylib.isAlive then
					if PlatformStanding.Enabled then
						entitylib.character.Humanoid.PlatformStand = false
					end

					if Options.WalkSpeed then
						entitylib.character.Humanoid.WalkSpeed = Options.WalkSpeed
					end
				end

				Options.WalkSpeed = nil
			end
		end,
		ExtraText = function()
			return Mode.Value
		end,
		Tooltip = 'Fly with your character (Space goes up, Left Ctrl goes down)'
	})
	Mode = Fly:CreateDropdown({
		Name = 'Speed Mode',
		List = Move.SpeedMethodList,
		Function = function(val)
			WallCheck.Object.Visible = FloatMode.Value == 'CFrame' or FloatMode.Value == 'TP' or val == 'CFrame' or val == 'TP'
			Options.TPFrequency.Object.Visible = val == 'TP'
			Options.PulseLength.Object.Visible = val == 'Pulse'
			Options.PulseDelay.Object.Visible = val == 'Pulse'
			if Fly.Enabled then
				Fly:Toggle()
				Fly:Toggle()
			end
		end,
		Tooltip = 'Velocity - smooth physics based movement\nImpulse - same as velocity, using forces\nCFrame - moves the root directly\nTP - big teleports on an interval\nPulse - short bursts of speed\nWalkSpeed - the classic one, most likely to get flagged'
	})
	FloatMode = Fly:CreateDropdown({
		Name = 'Float Mode',
		List = {'Velocity', 'Impulse', 'CFrame', 'Bounce', 'Floor', 'Jump', 'TP'},
		Function = function(val)
			WallCheck.Object.Visible = Mode.Value == 'CFrame' or Mode.Value == 'TP' or val == 'CFrame' or val == 'TP'
			BounceLength.Object.Visible = val == 'Bounce'
			BounceDelay.Object.Visible = val == 'Bounce'
			VerticalValue.Object.Visible = val ~= 'Floor'
			FloatTPGround.Object.Visible = val == 'TP'
			FloatTPAir.Object.Visible = val == 'TP'

			if Platform then
				Platform:Destroy()
				Platform = nil
			end

			if val == 'Floor' then
				Platform = Instance.new('Part')
				Platform.CanQuery = false
				Platform.Anchored = true
				Platform.Size = Vector3.one
				Platform.Transparency = 1
				Platform.Parent = Fly.Enabled and gameCamera or nil
			end
		end,
		Tooltip = 'Velocity - smooth physics based movement\nImpulse - same as velocity, using forces\nCFrame - moves the root directly\nTP - drops you to the ground on an interval\nFloor - puts a part under you\nJump - presses jump below a certain height\nBounce - up and down motion'
	})
	local states = {'None'}
	for _, v in Enum.HumanoidStateType:GetEnumItems() do
		if v.Name ~= 'Dead' and v.Name ~= 'None' then
			table.insert(states, v.Name)
		end
	end
	State = Fly:CreateDropdown({
		Name = 'Humanoid State',
		List = states
	})
	MoveMethod = Fly:CreateDropdown({
		Name = 'Move Mode',
		List = {'MoveDirection', 'Direct'},
		Tooltip = 'MoveDirection - uses the game input\nDirect - works out the input itself'
	})
	Options.Value = Fly:CreateSlider({
		Name = 'Speed',
		Min = 1,
		Max = 150,
		Default = 50,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	VerticalValue = Fly:CreateSlider({
		Name = 'Vertical Speed',
		Min = 1,
		Max = 150,
		Default = 50,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	Options.TPFrequency = Fly:CreateSlider({
		Name = 'TP Frequency',
		Min = 0,
		Max = 1,
		Decimal = 100,
		Darker = true,
		Visible = false,
		Suffix = function(val)
			return val == 1 and 'second' or 'seconds'
		end
	})
	Options.PulseLength = Fly:CreateSlider({
		Name = 'Pulse Length',
		Min = 0,
		Max = 1,
		Decimal = 100,
		Darker = true,
		Visible = false,
		Suffix = function(val)
			return val == 1 and 'second' or 'seconds'
		end
	})
	Options.PulseDelay = Fly:CreateSlider({
		Name = 'Pulse Delay',
		Min = 0,
		Max = 1,
		Decimal = 100,
		Darker = true,
		Visible = false,
		Suffix = function(val)
			return val == 1 and 'second' or 'seconds'
		end
	})
	BounceLength = Fly:CreateSlider({
		Name = 'Bounce Length',
		Min = 0,
		Max = 30,
		Darker = true,
		Visible = false,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	BounceDelay = Fly:CreateSlider({
		Name = 'Bounce Delay',
		Min = 0,
		Max = 1,
		Decimal = 100,
		Darker = true,
		Visible = false,
		Suffix = function(val)
			return val == 1 and 'second' or 'seconds'
		end
	})
	FloatTPGround = Fly:CreateSlider({
		Name = 'Ground',
		Min = 0,
		Max = 1,
		Decimal = 10,
		Default = 0.1,
		Darker = true,
		Visible = false,
		Suffix = function(val)
			return val == 1 and 'second' or 'seconds'
		end
	})
	FloatTPAir = Fly:CreateSlider({
		Name = 'Air',
		Min = 0,
		Max = 5,
		Decimal = 10,
		Default = 2,
		Darker = true,
		Visible = false,
		Suffix = function(val)
			return val == 1 and 'second' or 'seconds'
		end
	})
	WallCheck = Fly:CreateToggle({
		Name = 'Wall Check',
		Default = true,
		Darker = true,
		Visible = false
	})
	Options.WallCheck = WallCheck
	PlatformStanding = Fly:CreateToggle({
		Name = 'PlatformStand',
		Function = function(callback)
			if Fly.Enabled and entitylib.isAlive then
				entitylib.character.Humanoid.PlatformStand = callback
			end
		end,
		Tooltip = 'Makes the character face where the camera looks'
	})
	CustomProperties = Fly:CreateToggle({
		Name = 'Custom Properties',
		Function = function()
			if Fly.Enabled then
				Fly:Toggle()
				Fly:Toggle()
			end
		end,
		Default = true
	})
	Move.Fly = Fly
end)

--HighJump
run(function()
	local HighJump
	local Mode
	local Value
	local AutoDisable

	local function jump()
		local state = entitylib.isAlive and entitylib.character.Humanoid:GetState() or nil

		if state == Enum.HumanoidStateType.Running or state == Enum.HumanoidStateType.Landed then
			local root = entitylib.character.RootPart

			if Mode.Value == 'Velocity' then
				entitylib.character.Humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
				root.AssemblyLinearVelocity = Vector3.new(root.AssemblyLinearVelocity.X, Value.Value, root.AssemblyLinearVelocity.Z)
			elseif Mode.Value == 'Impulse' then
				entitylib.character.Humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
				runService.Heartbeat:Once(function()
					root:ApplyImpulse(Vector3.new(0, Value.Value - root.AssemblyLinearVelocity.Y, 0) * root.AssemblyMass)
				end)
			else
				local yLevel = math.max(Value.Value - entitylib.character.Humanoid.JumpHeight, 0)

				repeat
					root.CFrame += Vector3.new(0, yLevel * 0.016, 0)
					yLevel = yLevel - (workspace.Gravity * 0.016)

					if Mode.Value == 'CFrame' then
						task.wait()
					end
				until yLevel <= 0
			end
		end
	end

	HighJump = Vanta.Categories.Blatant:CreateModule({
		Name = 'HighJump',
		Function = function(callback)
			if callback then
				if AutoDisable.Enabled then
					jump()
					HighJump:Toggle()
				else
					HighJump:Clean(runService.RenderStepped:Connect(function()
						if not inputService:GetFocusedTextBox() and inputService:IsKeyDown(Enum.KeyCode.Space) then
							jump()
						end
					end))
				end
			end
		end,
		ExtraText = function()
			return Mode.Value
		end,
		Tooltip = 'Lets you jump higher'
	})
	Mode = HighJump:CreateDropdown({
		Name = 'Mode',
		List = {'Impulse', 'Velocity', 'CFrame', 'Instant'},
		Tooltip = 'Velocity - boosts you upward smoothly\nImpulse - same as velocity, using forces\nCFrame - moves you up directly\nInstant - puts you at the top of the jump'
	})
	Value = HighJump:CreateSlider({
		Name = 'Velocity',
		Min = 1,
		Max = 150,
		Default = 50,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	AutoDisable = HighJump:CreateToggle({
		Name = 'Auto Disable',
		Default = true
	})
end)

--Spider
run(function()
	local Spider
	local Mode
	local Value
	local State
	local rayCheck = RaycastParams.new()
	rayCheck.RespectCanCollide = true
	local Active, Truss

	Spider = Vanta.Categories.Blatant:CreateModule({
		Name = 'Spider',
		Function = function(callback)
			Move.Spider.Enabled = callback
			if callback then
				if Truss then
					Truss.Parent = gameCamera
				end

				Spider:Clean(runService.PreSimulation:Connect(function(dt)
					if entitylib.isAlive then
						local root = entitylib.character.RootPart
						local chars = {gameCamera, lplr.Character, Truss}
						for _, v in entitylib.List do
							table.insert(chars, v.Character)
						end

						Move.SpiderShift = inputService:IsKeyDown(Enum.KeyCode.LeftShift)
						rayCheck.FilterDescendantsInstances = chars
						rayCheck.CollisionGroup = root.CollisionGroup

						if Mode.Value ~= 'Part' then
							local vec = entitylib.character.Humanoid.MoveDirection * 2.5
							local ray = workspace:Raycast(root.Position - Vector3.new(0, entitylib.character.HipHeight - 0.5, 0), vec, rayCheck)
							if Active and not ray then
								root.Velocity = Vector3.new(root.Velocity.X, 0, root.Velocity.Z)
							end

							Active = ray
							if Active and ray.Normal.Y == 0 then
								if not Move.Phase.Enabled or not Move.SpiderShift then
									if State.Enabled then
										entitylib.character.Humanoid:ChangeState(Enum.HumanoidStateType.Climbing)
									end

									root.Velocity *= Vector3.new(1, 0, 1)
									if Mode.Value == 'CFrame' then
										root.CFrame += Vector3.new(0, Value.Value * dt, 0)
									elseif Mode.Value == 'Impulse' then
										root:ApplyImpulse(Vector3.new(0, Value.Value, 0) * root.AssemblyMass)
									else
										root.Velocity += Vector3.new(0, Value.Value, 0)
									end
								end
							end
						else
							local ray = workspace:Raycast(root.Position - Vector3.new(0, entitylib.character.HipHeight - 0.5, 0), entitylib.character.RootPart.CFrame.LookVector * 2, rayCheck)
							if ray and (not Move.Phase.Enabled or not Move.SpiderShift) then
								Truss.Position = ray.Position - ray.Normal * 0.9 or Vector3.zero
							else
								Truss.Position = Vector3.zero
							end
						end
					end
				end))
			else
				if Truss then
					Truss.Parent = nil
				end
				Move.SpiderShift = false
			end
		end,
		Tooltip = 'Lets you climb walls (hold Left Shift to use Phase over Spider)'
	})
	Mode = Spider:CreateDropdown({
		Name = 'Mode',
		List = {'Velocity', 'Impulse', 'CFrame', 'Part'},
		Function = function(val)
			Value.Object.Visible = val ~= 'Part'
			State.Object.Visible = val ~= 'Part'
			if Truss then
				Truss:Destroy()
				Truss = nil
			end
			if val == 'Part' then
				Truss = Instance.new('TrussPart')
				Truss.Size = Vector3.new(2, 2, 2)
				Truss.Transparency = 1
				Truss.Anchored = true
				Truss.Parent = Spider.Enabled and gameCamera or nil
			end
		end,
		Tooltip = 'Velocity - boosts you up smoothly\nImpulse - same as velocity, using forces\nCFrame - moves you up directly\nPart - puts a climbable part in front of you'
	})
	Value = Spider:CreateSlider({
		Name = 'Speed',
		Min = 0,
		Max = 100,
		Default = 30,
		Darker = true,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	State = Spider:CreateToggle({
		Name = 'Climb State',
		Darker = true
	})
	Move.Spider = Spider
end)

--SpinBot
run(function()
	local SpinBot
	local Mode
	local XToggle
	local YToggle
	local ZToggle
	local Value
	local AngularVelocity

	SpinBot = Vanta.Categories.Blatant:CreateModule({
		Name = 'SpinBot',
		Function = function(callback)
			if callback then
				SpinBot:Clean(runService.PreSimulation:Connect(function()
					if entitylib.isAlive then
						if Mode.Value == 'RotVelocity' then
							if entitylib.character.Humanoid.Sit then
								return
							end

							local original = entitylib.character.RootPart.AssemblyAngularVelocity
							entitylib.character.Humanoid.AutoRotate = false
							entitylib.character.RootPart.AssemblyAngularVelocity = Vector3.new(XToggle.Enabled and Value.Value or original.X, YToggle.Enabled and Value.Value or original.Y, ZToggle.Enabled and Value.Value or original.Z)
						elseif Mode.Value == 'CFrame' then
							if entitylib.character.Humanoid.Sit then
								return
							end

							local val = math.rad((os.clock() * (20 * Value.Value)) % 360)
							local x, y, z = entitylib.character.RootPart.CFrame:ToOrientation()
							entitylib.character.RootPart.CFrame = CFrame.new(entitylib.character.RootPart.Position) * CFrame.Angles(XToggle.Enabled and val or x, YToggle.Enabled and val or y, ZToggle.Enabled and val or z)
						elseif AngularVelocity then
							AngularVelocity.Parent = entitylib.isAlive and not entitylib.character.Humanoid.Sit and entitylib.character.RootPart or nil
							AngularVelocity.MaxTorque = Vector3.new(XToggle.Enabled and math.huge or 0, YToggle.Enabled and math.huge or 0, ZToggle.Enabled and math.huge or 0)
							AngularVelocity.AngularVelocity = Vector3.new(Value.Value, Value.Value, Value.Value)
						end
					end
				end))
			else
				if entitylib.isAlive and Mode.Value == 'RotVelocity' then
					entitylib.character.Humanoid.AutoRotate = true
				end

				if AngularVelocity then
					AngularVelocity.Parent = nil
				end
			end
		end,
		Tooltip = 'Spins your character around (does not work in first person)'
	})
	Mode = SpinBot:CreateDropdown({
		Name = 'Mode',
		List = {'CFrame', 'RotVelocity', 'BodyMover'},
		Function = function(val)
			if AngularVelocity then
				AngularVelocity:Destroy()
				AngularVelocity = nil
			end

			AngularVelocity = val == 'BodyMover' and Instance.new('BodyAngularVelocity') or nil
		end,
		Tooltip = 'CFrame - changes your angle directly\nRotVelocity - sets the rotation velocity\nBodyMover - uses a body mover'
	})
	Value = SpinBot:CreateSlider({
		Name = 'Speed',
		Min = 1,
		Max = 100,
		Default = 40
	})
	XToggle = SpinBot:CreateToggle({
		Name = 'Spin X'
	})
	YToggle = SpinBot:CreateToggle({
		Name = 'Spin Y',
		Default = true
	})
	ZToggle = SpinBot:CreateToggle({
		Name = 'Spin Z'
	})
end)

--Timer
run(function()
	local Timer
	local Value

	Timer = Vanta.Categories.Blatant:CreateModule({
		Name = 'Timer',
		Function = function(callback)
			if callback then
				Timer:Clean(runService.RenderStepped:Connect(function(dt)
					if Value.Value > 1 and entitylib.isAlive then
						pcall(function()
							runService:Pause()
							workspace:StepPhysics(dt * (Value.Value - 1), {entitylib.character.RootPart})
							runService:Run()
						end)
					end
				end))
			end
		end,
		Tooltip = 'Speeds up the game physics for your character'
	})
	Value = Timer:CreateSlider({
		Name = 'Value',
		Min = 1,
		Max = 3,
		Decimal = 10
	})
end)

--MouseTP
run(function()
	local MouseTP
	local Mode
	local MovementMode
	local Length
	local Delay
	local rayCheck = RaycastParams.new()
	rayCheck.RespectCanCollide = true

	MouseTP = Vanta.Categories.Blatant:CreateModule({
		Name = 'MouseTP',
		Function = function(callback)
			if callback then
				local position
				if Mode.Value == 'Mouse' then
					local ray = cloneref(lplr:GetMouse()).UnitRay
					rayCheck.FilterDescendantsInstances = {lplr.Character, gameCamera}
					ray = workspace:Raycast(ray.Origin, ray.Direction * 10000, rayCheck)
					position = ray and ray.Position + Vector3.new(0, entitylib.character.HipHeight or 2, 0)
				else
					local entity = entitylib.EntityMouse({
						Range = math.huge,
						Part = 'RootPart',
						Players = true
					})

					position = entity and entity.RootPart.Position
				end

				if not position then
					notif('MouseTP', 'No position found.', 5)
					MouseTP:Toggle()
					return
				end

				if MovementMode.Value ~= 'Lerp' then
					MouseTP:Toggle()

					if entitylib.isAlive then
						local root = entitylib.character.RootPart
						if MovementMode.Value == 'Motor' then
							Move.motorMove(root, CFrame.lookAlong(position, root.CFrame.LookVector))
						else
							root.CFrame = CFrame.lookAlong(position, root.CFrame.LookVector)
						end
					end
				else
					local updateClock = 0
					MouseTP:Clean(runService.PreSimulation:Connect(function()
						if entitylib.isAlive then
							entitylib.character.RootPart.AssemblyLinearVelocity = Vector3.zero

							if (os.clock() - updateClock) > Delay.Value then
								local direction = CFrame.lookAt(entitylib.character.RootPart.Position, position).LookVector * math.min((entitylib.character.RootPart.Position - position).Magnitude, Length.Value)
								entitylib.character.RootPart.CFrame += direction
								updateClock = os.clock()

								if (entitylib.character.RootPart.Position - position).Magnitude < 3 and MouseTP.Enabled then
									MouseTP:Toggle()
								end
							end
						else
							MouseTP:Toggle()
							notif('MouseTP', 'Character missing', 5, 'warning')
						end
					end))
				end
			end
		end,
		Tooltip = 'Teleports to where your mouse points or to the player under it'
	})
	Mode = MouseTP:CreateDropdown({
		Name = 'Mode',
		List = {'Mouse', 'Player'}
	})
	MovementMode = MouseTP:CreateDropdown({
		Name = 'Movement',
		List = {'CFrame', 'Motor', 'Lerp'},
		Function = function(val)
			Length.Object.Visible = val == 'Lerp'
			Delay.Object.Visible = val == 'Lerp'
		end
	})
	Length = MouseTP:CreateSlider({
		Name = 'Length',
		Min = 0,
		Max = 150,
		Darker = true,
		Visible = false,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	Delay = MouseTP:CreateSlider({
		Name = 'Delay',
		Min = 0,
		Max = 1,
		Decimal = 100,
		Darker = true,
		Visible = false,
		Suffix = function(val)
			return val == 1 and 'second' or 'seconds'
		end
	})
end)

--Combat/SilentAim.lua
run(function()
	local SilentAim
	local BulletNoclip
	local NoclipTargets
	local Target
	local TeamBlacklist
	local Mode
	local Range
	local FOVSize
	local HitChance
	local HeadshotChance
	local AutoFire = {Enabled = false}
	local AutoFireRate
	local AutoFireTaser
	local AutoFireSwitch
	local Wallbang
	local CircleColor
	local CircleTransparency
	local CircleFilled
	local CircleObject
	local blacklist = {}
	local toggles = {}
	local rand = Random.new()
	local old
	local hooked

	local function getMousePosition()
		if inputService.TouchEnabled then
			return gameCamera.ViewportSize / 2
		end

		return inputService.GetMouseLocation(inputService)
	end

	local function getShootTool(range)
		local tool = lplr.Character and lplr.Character:FindFirstChildWhichIsA('Tool')
		if tool and tool:GetAttribute('FireRate') and (not tool:GetAttribute('Local_IsShooting')) and (tool:GetAttribute('Local_CurrentAmmo') or 1) > 0 and (tool:GetAttribute('Local_ReloadSession') or 0) <= 0 and (tool:GetAttribute('Range') or 0) > range then
			return tool
		end

		local backpack = lplr:FindFirstChildWhichIsA('Backpack')
		if backpack then
			for _, tool in backpack:GetChildren() do
				if tool:IsA('Tool') and tool:GetAttribute('FireRate') and (not tool:GetAttribute('Local_IsShooting')) and (tool:GetAttribute('Local_ReloadSession') or 0) <= 0 and tool.Name ~= 'Taser' and (tool:GetAttribute('Range') or 0) > range then
					return tool
				end
			end
		end
	end

	local function getMaxRange()
		local mag = 0
		local tool = lplr.Character and lplr.Character:FindFirstChildWhichIsA('Tool')
		if tool and tool:GetAttribute('Range') and (tool:GetAttribute('Local_ReloadSession') or 0) <= 0 then
			local dist = tool:GetAttribute('Range')
			if dist > mag then
				mag = dist
			end
		end

		local backpack = lplr:FindFirstChildWhichIsA('Backpack')
		if backpack then
			for _, tool in backpack:GetChildren() do
				if tool:IsA('Tool') and tool:GetAttribute('Range') and (tool:GetAttribute('Local_ReloadSession') or 0) <= 0 and tool.Name ~= 'Taser' then
					local dist = tool:GetAttribute('Range')
					if dist > mag then
						mag = dist
					end
				end
			end
		end

		return mag
	end

	local function getTarget(origin, limit, attackcheck)
		if rand.NextNumber(rand, 0, 100) > (AutoFire.Enabled and 100 or HitChance.Value) then
			return
		end

		local targetPart = (rand.NextNumber(rand, 0, 100) < (AutoFire.Enabled and 100 or HeadshotChance.Value)) and 'Head' or 'RootPart'
		local entity = entitylib['Entity'..Mode.Value]({
			Range = Mode.Value == 'Position' and math.min(Range.Value, limit) or FOVSize.Value,
			RangePosition = limit,
			AttackCheck = attackcheck,
			Wallcheck = Target.Walls.Enabled and true or nil,
			Wallbang = Wallbang.Enabled and entitylib.character.RootPart.Position or nil,
			TeamBlacklist = TeamBlacklist.Enabled and blacklist,
			Part = targetPart,
			Origin = origin,
			Players = Target.Players.Enabled,
			NPCs = Target.NPCs.Enabled
		})

		if entity then
			targetinfo.Targets[entity] = os.clock() + 1
		end

		return entity, entity and entity[targetPart]
	end

	local function replaceOriginOnStack(origin, newOrigin)
		for level = 4, 10 do
			local success, stack = pcall(debug.getstack, level)
			if not success or not stack then break end

			for index, value in stack do
				if value == origin then
					pcall(debug.setstack, level, index, newOrigin)
				end
			end
		end
	end

	local noclipParams = RaycastParams.new()
	noclipParams.CollisionGroup = 'ClientBullet'
	noclipParams.FilterType = Enum.RaycastFilterType.Include

	local function noclipShot(origin, direction, ...)
		local gundata = debug.getupvalue(oldshoot or pl.Shoot, 10)
		if not entitylib.isAlive or (gundata and gundata.Behavior == 'Taser') then
			return old(origin, direction, ...)
		end

		local offset = direction - origin
		if offset.Magnitude < 0.01 then
			return old(origin, direction, ...)
		end

		local chars = {}
		for _, entity in entitylib.List do
			if entity.Targetable and entity.Character and (NoclipTargets.Players.Enabled and entity.Player or NoclipTargets.NPCs.Enabled and entity.NPC) and entitylib.isVulnerable(entity, true) then
				table.insert(chars, entity.Character)
			end
		end

		if #chars == 0 then
			return old(origin, direction, ...)
		end

		noclipParams.FilterDescendantsInstances = chars
		local ray = workspace:Raycast(origin, offset.Unit * (gundata and gundata.Range or 1000), noclipParams)
		if not ray then
			return old(origin, direction, ...)
		end

		local entity
		for _, ent in entitylib.List do
			if ent.Character and ray.Instance:IsDescendantOf(ent.Character) then
				entity = ent
				break
			end
		end

		if not entity or not workspace:Raycast(origin, (ray.Position - origin), OriginScanner.Ray) then
			return old(origin, direction, ...)
		end

		local targetPart, aimPosition = ray.Instance, ray.Position
		local back
		if not OriginScanner.Cache[targetPart] then
			back = workspace:Raycast(aimPosition, (origin - aimPosition), OriginScanner.Ray)
		end

		local newOrigin, hit, fake = OriginScanner:Scan(
			entitylib.character.RootPart.Position,
			aimPosition,
			back and back.Position + back.Normal * 0.01 or nil,
			targetPart,
			entity
		)

		if fake then
			return targetPart, hit
		end

		if newOrigin then
			replaceOriginOnStack(origin, newOrigin)

			origin = newOrigin
			if hit and hit ~= aimPosition then
				return targetPart, hit
			end
		end

		return old(origin, aimPosition, ...)
	end

	local function Hook(origin, direction, ...)
		if not SilentAim.Enabled then
			return noclipShot(origin, direction, ...)
		end

		local gundata = debug.getupvalue(oldshoot or pl.Shoot, 10)
		local entity, targetPart = getTarget(origin, gundata and gundata.Range or 1000, not gundata or gundata.Behavior ~= 'Taser')

		if not entity then
			if BulletNoclip.Enabled then
				return noclipShot(origin, direction, ...)
			end

			return old(origin, direction, ...)
		end

		local aimPosition = targetPart.Position
		aimTimer = os.clock() + 0.3
		aimVec = aimPosition

		if Wallbang.Enabled then
			local cached = OriginScanner.Cache[targetPart]
			local ray
			if not cached then
				ray = workspace:Raycast(aimPosition, (origin - aimPosition), OriginScanner.Ray)
			end

			if cached or ray or workspace:Raycast(origin, (aimPosition - origin), OriginScanner.Ray) then
				local newOrigin, hit, fake = OriginScanner:Scan(
					entitylib.character.RootPart.Position,
					aimPosition,
					ray and ray.Position + ray.Normal * 0.01 or nil,
					targetPart,
					entity
				)

				if fake then
					return targetPart, hit
				end

				if newOrigin then
					replaceOriginOnStack(origin, newOrigin)

					origin = newOrigin
					if hit and hit ~= aimPosition then
						return targetPart, hit
					end
				end
			end
		end

		return old(origin, aimPosition, ...)
	end

	local function ensureHook()
		if hooked then return end

		hooked = pl.Bullet
		old = safeHook(hooked, function(...)
			return Hook(...)
		end)
	end

	local function releaseHook()
		if SilentAim.Enabled or BulletNoclip.Enabled or not hooked then return end

		safeUnhook(hooked, old)
		old, hooked = nil, nil
	end

	SilentAim = Vanta.Categories.Combat:CreateModule({
		Name = 'SilentAim',
		Function = function(callback)
			if CircleObject then
				CircleObject.Visible = callback and Mode.Value == 'Mouse'
			end

			if callback then
				ensureHook()

				local fireDelay = os.clock()
				repeat
					if CircleObject and CircleObject.Visible then
						CircleObject.Position = getMousePosition()
					end

					if AutoFire.Enabled and entitylib.isAlive and fireDelay < os.clock() then
						fireDelay = os.clock() + (1 / AutoFireRate.Value)

						local tool = lplr.Character:FindFirstChildWhichIsA('Tool')
						local gundata = debug.getupvalue(oldshoot or pl.Shoot, 10)
						if tool and gundata then
							local limit = AutoFireSwitch.Enabled and getMaxRange() or gundata.Range or 1000
							local taser = gundata.Behavior == 'Taser'
							local headPosition = entitylib.character.Head.Position
							local entity = entitylib['Entity'..Mode.Value]({
								Range = Mode.Value == 'Position' and math.min(Range.Value, limit) or FOVSize.Value,
								RangePosition = limit,
								AttackCheck = not taser,
								Wallcheck = Target.Walls.Enabled and true or nil,
								Wallbang = Wallbang.Enabled and entitylib.character.RootPart.Position or nil,
							TeamBlacklist = TeamBlacklist.Enabled and blacklist,
								Part = 'Head',
								Origin = headPosition,
								Players = Target.Players.Enabled
							})

							if entity and entitylib.character.Humanoid.Health > 0 then
								local ammo = (tool:GetAttribute('Local_CurrentAmmo') or 0)
								local canFire = not tool:GetAttribute('Local_IsShooting') and ammo > 0
								if AutoFireSwitch.Enabled then
									local ideal = getShootTool((entity.Head.Position - headPosition).Magnitude)
									if ideal and tool ~= ideal then
										entitylib.character.Humanoid:EquipTool(ideal)
										canFire = false
									end
								end

								if canFire and not ((taser or AutoFireTaser.Enabled) and (entity.Character:GetAttribute('Tased') or entity.Character:GetAttribute('Arrested'))) then
									fireDelay = os.clock() + (AutoFireSwitch.Enabled and 0.05 or ammo > 1 and gundata.FireRate or 1 / AutoFireRate.Value)
									local obj = {UserInputState = Enum.UserInputState.Begin, UserInputType = Enum.UserInputType.MouseButton1, Position = Vector3.zero}
									task.spawn(pl.Shoot, obj)
									obj.UserInputState = Enum.UserInputState.End
								end
							end
						end
					end

					task.wait()
				until not SilentAim.Enabled
			else
				releaseHook()
			end
		end,
		ExtraText = function()
			return 'PrisonLife'
		end,
		Tooltip = 'Silently adjusts your aim towards the enemy'
	})
	Target = SilentAim:CreateTargets({
		Players = true,
		Walls = true
	})
	Mode = SilentAim:CreateDropdown({
		Name = 'Mode',
		List = {'Mouse', 'Position'},
		Function = function(val)
			if CircleObject then
				CircleObject.Visible = SilentAim.Enabled and val == 'Mouse'
			end

			Range.Object.Visible = val == 'Position'
			FOVSize.Object.Visible = val == 'Mouse'
		end,
		Tooltip = 'Mouse - Checks for entities near the mouses position\nPosition - Checks for entities near the local character'
	})
	FOVSize = SilentAim:CreateSlider({
		Name = 'FOV Size',
		Min = 10,
		Max = 1500,
		Default = 150,
		Function = function(val)
			if CircleObject then
				CircleObject.Radius = val
			end
		end,
		Suffix = 'px',
		Tooltip = 'On-screen radius in pixels used to pick targets and to draw the circle.\nIt is fixed, so it never changes with distance or range.'
	})
	Range = SilentAim:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 1500,
		Default = 150,
		Visible = false,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'Position mode only: how far from your character targets can be, in studs'
	})
	HitChance = SilentAim:CreateSlider({
		Name = 'Hit Chance',
		Min = 0,
		Max = 100,
		Default = 85,
		Suffix = '%'
	})
	HeadshotChance = SilentAim:CreateSlider({
		Name = 'Headshot Chance',
		Min = 0,
		Max = 100,
		Default = 65,
		Suffix = '%'
	})
	AutoFire = SilentAim:CreateToggle({
		Name = 'AutoFire',
		Function = function(callback)
			AutoFireRate.Object.Visible = callback
			AutoFireTaser.Object.Visible = callback
			AutoFireSwitch.Object.Visible = callback
		end,
		Tooltip = 'Automatically fires guns when the specified target conditions are met.'
	})
	AutoFireRate = SilentAim:CreateSlider({
		Name = 'Update rate',
		Min = 1,
		Max = 120,
		Default = 60,
		Visible = false,
		Darker = true,
		Suffix = 'hz'
	})
	AutoFireTaser = SilentAim:CreateToggle({
		Name = 'Ignore Tased',
		Visible = false,
		Darker = true
	})
	AutoFireSwitch = SilentAim:CreateToggle({
		Name = 'Auto Switch',
		Visible = false,
		Darker = true,
		Tooltip = 'Spam switch guns while shooting to get fast damage, only good with multiple tools.'
	})
	Wallbang = SilentAim:CreateToggle({
		Name = 'Wallbang',
		Tooltip = 'Allow you to shoot people through walls when specific conditions are met.\n(If the entity has a valid hitbox position exposed, if the shoot position can be moved past walls (eg hugging walls) or if the target is stuck inside geometry)'
	})
	TeamBlacklist = SilentAim:CreateToggle({
		Name = 'Team Blacklist',
		Function = function(callback)
			for _, toggle in toggles do
				toggle.Object.Visible = callback
			end
		end,
		Tooltip = 'Ignore teams that are toggled'
	})
	for _, team in {'Criminals', 'Inmates', 'Guards', 'Hostile', 'Trespassing'} do
		toggles[team] = SilentAim:CreateToggle({
			Name = 'Ignore '..team,
			Function = function(callback)
				blacklist[team] = callback
			end,
			Darker = true,
			Visible = false
		})
	end
	SilentAim:CreateToggle({
		Name = 'Range Circle',
		Function = function(callback)
			if callback then
				CircleObject = Drawing.new('Circle')
				CircleObject.Filled = CircleFilled.Enabled
				CircleObject.Color = Color3.fromHSV(CircleColor.Hue, CircleColor.Sat, CircleColor.Value)
				CircleObject.Position = Vanta.gui.AbsoluteSize / 2
				CircleObject.Radius = FOVSize.Value
				CircleObject.NumSides = 100
				CircleObject.Transparency = 1 - CircleTransparency.Value
				CircleObject.Visible = SilentAim.Enabled and Mode.Value == 'Mouse'
			else
				pcall(function()
					CircleObject.Visible = false
					CircleObject:Remove()
				end)
			end
			CircleColor.Object.Visible = callback
			CircleTransparency.Object.Visible = callback
			CircleFilled.Object.Visible = callback
		end
	})
	CircleColor = SilentAim:CreateColorSlider({
		Name = 'Circle Color',
		Function = function(hue, sat, val)
			if CircleObject then
				CircleObject.Color = Color3.fromHSV(hue, sat, val)
			end
		end,
		Darker = true,
		Visible = false
	})
	CircleTransparency = SilentAim:CreateSlider({
		Name = 'Transparency',
		Min = 0,
		Max = 1,
		Decimal = 10,
		Default = 0.5,
		Function = function(val)
			if CircleObject then
				CircleObject.Transparency = 1 - val
			end
		end,
		Darker = true,
		Visible = false
	})
	CircleFilled = SilentAim:CreateToggle({
		Name = 'Circle Filled',
		Function = function(callback)
			if CircleObject then
				CircleObject.Filled = callback
			end
		end,
		Darker = true,
		Visible = false
	})

	BulletNoclip = Vanta.Categories.Combat:CreateModule({
		Name = 'BulletNoclip',
		Function = function(callback)
			if callback then
				ensureHook()
			else
				releaseHook()
			end
		end,
		Tooltip = 'Your bullets pass through walls and hit players behind them.\nUses the same method as the SilentAim Wallbang option, but does not move your aim.'
	})
	NoclipTargets = BulletNoclip:CreateTargets({
		Players = true
	})
end)

--Combat/TriggerBot.lua
run(function()
	local TriggerBot
	local Targets
	local rayParams = RaycastParams.new()
	rayParams.CollisionGroup = 'ClientBullet'
	rayParams.FilterType = Enum.RaycastFilterType.Exclude

	local function getTriggerBotTarget()
		rayParams.FilterDescendantsInstances = VehicleWallbang.Enabled and {lplr.Character, workspace.CarContainer} or {lplr.Character}

		if entitylib.isAlive then
			local tool = debug.getupvalue(oldshoot or pl.Shoot, 1)
			local data = debug.getupvalue(oldshoot or pl.Shoot, 10)

			if tool and data and data.Range then
				local posX, posY
				if inputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
					posX = gameCamera.ViewportSize.X / 2
					posY = gameCamera.ViewportSize.Y / 2
				else
					local location = inputService:GetMouseLocation()
					posX = location.X
					posY = location.Y
				end

				local rayPos = gameCamera:ViewportPointToRay(posX, posY)
				local ray = workspace:Raycast(rayPos.Origin, rayPos.Direction * 1500, rayParams)
				if not ray then return end

				local vEntity
				for _, entity in entitylib.List do
					if entity.Targetable and entity.Character and (Targets.Players.Enabled and entity.Player or Targets.NPCs.Enabled and entity.NPC) and ray.Instance:IsDescendantOf(entity.Character) and entitylib.isVulnerable(entity, true) then
						vEntity = entity
						break
					end
				end

				if vEntity then
					local origin = entitylib.character.Head.Position
					local hitCheck = workspace:Raycast(origin, (ray.Position - origin), rayParams)

					if hitCheck and hitCheck.Instance:IsDescendantOf(vEntity.Character) and (ray.Position - origin).Magnitude <= data.Range then
						return vEntity
					end
				end
			end
		end
	end

	TriggerBot = Vanta.Categories.Combat:CreateModule({
		Name = 'TriggerBot',
		Function = function(callback)
			if callback then
				repeat
					if getTriggerBotTarget() then
						local obj = {UserInputState = Enum.UserInputState.Begin, UserInputType = Enum.UserInputType.MouseButton1, Position = Vector3.zero}
						task.spawn(pl.Shoot, obj)
						obj.UserInputState = Enum.UserInputState.End
					end

					task.wait()
				until not TriggerBot.Enabled
			end
		end,
		Tooltip = 'Shoots people that enter your crosshair'
	})
	Targets = TriggerBot:CreateTargets({
		Players = true,
		NPCs = true
	})
end)

--Inventory/AutoArmor.lua
run(function()
	local AutoArmor
	local Range
	local pickups = {}

	AutoArmor = Vanta.Categories.Inventory:CreateModule({
		Name = 'AutoArmor',
		Function = function(callback)
			if callback then
				pickups = workspace.Prison_ITEMS.clothes:GetChildren()

				AutoArmor:Clean(workspace.Prison_ITEMS.clothes.ChildAdded:Connect(function(pickup)
					table.insert(pickups, pickup)
				end))

				AutoArmor:Clean(workspace.Prison_ITEMS.clothes.ChildRemoved:Connect(function(pickup)
					local index = table.find(pickups, pickup)
					if index then
						table.remove(pickups, index)
					end
				end))

				repeat
					if entitylib.isAlive and entitylib.character.Humanoid.MaxHealth <= 100 then
						local localpos = entitylib.character.RootPart.Position

						for _, pickup in pickups do
							if (pickup:GetPivot().Position - localpos).Magnitude < Range.Value and gamepasses[pickup:GetAttribute('RequiredGamepass')] and AutoArmor.Enabled then
								if pickup.Name == 'Light Vest' and gamepasses[lplr.Team == teams.Criminals and 'Mafia' or 'Riot Police'] then
									continue
								end

								replicatedStorage.Remotes.InteractWithItem:InvokeServer(pickup:FindFirstChildWhichIsA('BasePart'))
							end
						end
					end

					task.wait(0.05)
				until not AutoArmor.Enabled
			else
				table.clear(pickups)
			end
		end,
		Tooltip = 'Automatically equip armor from the wall.'
	})
	Range = AutoArmor:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 10,
		Default = 10,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
end)

--Inventory/AutoHeal.lua
run(function()
	local AutoHeal
	local healItems = {
		Breakfast = true,
		Lunch = true,
		Dinner = true
	}

	AutoHeal = Vanta.Categories.Inventory:CreateModule({
		Name = 'AutoHeal',
		Function = function(callback)
			if callback then
				repeat
					local entity = entitylib.isAlive and entitylib.character
					if entity and entity.Humanoid.Health <= 85 then
						local healTool
						local backpack = lplr:FindFirstChildWhichIsA('Backpack')
						if backpack then
							for _, tool in backpack:GetChildren() do
								if healItems[tool.Name] then
									healTool = tool
								end
							end

							if healTool and (os.clock() - (healTool:GetAttribute('Client_LastConsumedAt') or 0)) >= 3 then
								local lastEquip = entity.Character:FindFirstChildWhichIsA('Tool')
								entity.Humanoid:EquipTool(healTool)
								healTool:SetAttribute('Quantity', healTool:GetAttribute('Quantity') - 1)
								healTool:SetAttribute('Client_LastConsumedAt', os.clock())
								notif('AutoHeal', 'Quantity: '..healTool:GetAttribute('Quantity'), 3)
								replicatedStorage.Remotes.EatFood:FireServer()

								if lastEquip then
									entity.Humanoid:EquipTool(lastEquip)
								else
									entity.Humanoid:UnequipTools()
								end
							end
						end
					end

					task.wait(0.05)
				until not AutoHeal.Enabled
			end
		end,
		Tooltip = 'Automatically heal damage with consumables.'
	})
end)

--Inventory/AutoHotbar.lua
run(function()
	local AutoHotbar
	local SortList = {}

	local function DoSorting()
		table.sort(pl.SwitchTable, function(a, b)
			local prio1 = SortList[a.Tool.name] or 999
			local prio2 = SortList[b.Tool.name] or 999

			if prio1 == prio2 then
				return a.Tool.name < b.Tool.name
			end

			return prio1 < prio2
		end)

		task.spawn(pl.SwitchUpdate)
	end

	local function EntityAdded()
		local backpack = lplr:FindFirstChildWhichIsA('Backpack')
		if backpack then
			AutoHotbar:Clean(backpack.ChildAdded:Connect(function(tool)
				if SortList[tool.Name] then
					task.defer(DoSorting)
				end
			end))
		end

		DoSorting()
	end

	AutoHotbar = Vanta.Categories.Inventory:CreateModule({
		Name = 'AutoHotbar',
		Function = function(callback)
			if callback then
				AutoHotbar:Clean(entitylib.Events.LocalAdded:Connect(EntityAdded))
				if entitylib.isAlive then
					task.spawn(EntityAdded)
				end
			end
		end,
		Tooltip = 'Automatically arranges hotbar to your liking.'
	})
	AutoHotbar:CreateTextList({
		Name = 'Sort Order',
		Default = {'1/AK-47', '1/MP5', '1/M4A1', '2/Remington 870', '2/M700', '3/M9', '3/Revolver', '4/Taser'},
		Function = function(list)
			table.clear(SortList)
			for _, entry in list do
				local data = entry:split('/')
				local priority = tonumber(data[1]) or 999
				SortList[data[2] or ''] = priority
			end
		end
	})
end)

--Inventory/AutoPickup.lua
run(function()
	local AutoPickup
	local AutoPickOnDied
	local Range
	local items = {}
	local PickupList = {}
	local died = false
	local pickupGunCF = CFrame.new(816, 98, 2225)

	local function AddPickup(pickup)
		local isGiver = pickup.Parent == workspace.Prison_ITEMS.giver

		if pickup:IsA('Model') and pickup.Name ~= 'Model' and pickup.Name ~= 'TouchGiver' and (pickup:GetAttribute('ToolName') or isGiver) then
			table.insert(items, {
				pickup,
				pickup:FindFirstChildWhichIsA('BasePart', true),
				isGiver and pickup.Name or pickup:GetAttribute('ToolName'),
				isGiver
			})
		end
	end

	local function hasTool(name, backpack)
		local tool = lplr.Character:FindFirstChildWhichIsA('Tool')
		return backpack:FindFirstChild(name) or tool and tool.Name == name and tool
	end

	local function grabEquipment(destination)
		local character = entitylib.character
		local humanoid = character.Humanoid
		local backpack = lplr:FindFirstChildWhichIsA('Backpack')
		local held = lplr.Character:FindFirstChildWhichIsA('Tool')
		local stash = backpack and backpack:FindFirstChildWhichIsA('Tool')
		local root = character.RootPart

		if held or stash then
			if destination then
				root.CFrame = destination
				root.AssemblyLinearVelocity = Vector3.zero
			end

			if stash and not held then
				humanoid:EquipTool(stash)
			end

			return
		end

		local origin = destination or root.CFrame
		local deadline = os.clock() + 2

		repeat
			root.CFrame = pickupGunCF
			root.AssemblyLinearVelocity = Vector3.zero
			task.wait(0.05)

			local char = lplr.Character
			backpack = lplr:FindFirstChildWhichIsA('Backpack')
			held = char and char:FindFirstChildWhichIsA('Tool')
			stash = backpack and backpack:FindFirstChildWhichIsA('Tool')
		until held or stash or os.clock() > deadline or not entitylib.isAlive or not AutoPickup.Enabled

		if root.Parent and lplr.Character == character.Character then
			root.CFrame = origin
			root.AssemblyLinearVelocity = Vector3.zero
		end

		if AutoPickup.Enabled and entitylib.isAlive and entitylib.character == character and stash and not held then
			humanoid:EquipTool(stash)
		end
	end

	local function pickupAfterRespawn(char, destination)
		task.spawn(function()
			if not char or not char:WaitForChild('Humanoid', 5) then return end
			task.wait(1)

			repeat
				task.wait()
			until not AutoPickup.Enabled
				or not AutoPickOnDied.Enabled
				or lplr.Character ~= char
				or (entitylib.isAlive and entitylib.character.Character == char)

			if AutoPickup.Enabled and AutoPickOnDied.Enabled and lplr.Character == char
				and entitylib.isAlive and entitylib.character.Character == char then
				died = false
				grabEquipment(destination)
			end
		end)
	end

	AutoPickup = Vanta.Categories.Inventory:CreateModule({
		Name = 'AutoPickup',
		Function = function(callback)
			local diedConnection

			local function connectDeath(entity)
				local humanoid = entity and entity.Humanoid
				if not humanoid then return end

				if diedConnection then
					diedConnection:Disconnect()
				end

				diedConnection = humanoid.Died:Connect(function()
					if AutoPickOnDied.Enabled then
						died = true
					end
				end)
				AutoPickup:Clean(diedConnection)
			end

			local function onRespawn(entity)
				connectDeath(entity)

				if died then
					died = false

					if AutoPickOnDied.Enabled then
						pickupAfterRespawn(entity and entity.Character)
					end
				end
			end

			if callback then
				for _, pickup in workspace:GetChildren() do
					task.spawn(AddPickup, pickup)
				end

				for _, pickup in workspace.Prison_ITEMS.giver:GetChildren() do
					task.spawn(AddPickup, pickup)
				end

				AutoPickup:Clean(workspace.ChildAdded:Connect(AddPickup))
				AutoPickup:Clean(workspace.ChildRemoved:Connect(function(pickup)
					for index, data in items do
						if data[1] == pickup then
							table.remove(items, index)
							break
						end
					end
				end))

				AutoPickup:Clean(entitylib.Events.LocalAdded:Connect(onRespawn))
				if entitylib.isAlive then
					connectDeath(entitylib.character)
				end

				repeat
					if entitylib.isAlive then
						local localpos = entitylib.character.RootPart.Position
						local backpack = lplr:FindFirstChildWhichIsA('Backpack')

						if backpack then
							for _, pickup in items do
								local part = pickup[2] or pickup[1].PrimaryPart
								if part and (part.Position - localpos).Magnitude < Range.Value then
									if hasTool(pickup[3], backpack) then
										continue
									end

									if pickup[4] and (not table.find(PickupList[lplr.Team == teams.Guards and 'Guard' or (lplr.Team == teams.Criminals and 'Criminal' or 'Prisoner')].ListEnabled, pickup[3])) then
										continue
									end

									if pickup[4] then
										task.spawn(function()
											replicatedStorage.Remotes.InteractWithItem:InvokeServer(part)
										end)
									else
										replicatedStorage.Remotes.GiverPressed:FireServer(pickup[1])
									end
								end
							end
						end
					end

					task.wait(0.05)
				until not AutoPickup.Enabled
			else
				if diedConnection then
					diedConnection:Disconnect()
					diedConnection = nil
				end

				died = false
				table.clear(items)
			end
		end,
		Tooltip = 'Automatically grab item pickups'
	})

	Range = AutoPickup:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 10,
		Default = 10,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})

	AutoPickOnDied = AutoPickup:CreateToggle({
		Name = 'OnDied',
		Default = false,
		Tooltip = 'Teleport to the gun spawner after respawning, grab a gun and return.'
	})

	for _, team in {'Prisoner', 'Guard', 'Criminal'} do
		PickupList[team] = AutoPickup:CreateTextList({
			Name = team,
			Default = {team == 'Criminal' and 'AK-47' or 'MP5', 'Remington 870'},
			Placeholder = 'item'
		})
	end
end)

--Legit/BulletTracers.lua
run(function()
	local BulletTracers
	local Material
	local Color
	local Lifetime
	local Fade
	local DrawingToggle
	local drawingobjs = {}
	local drawingpool = {}

	BulletTracers = Vanta.Legit:CreateModule({
		Name = 'BulletTracers',
		Function = function(callback)
			if callback then
				TracerHook:Add('BulletTracers', function(...)
					local origin, dir = ...
					local muzzle = vtool and vtool:FindFirstChild('Muzzle')
					if muzzle then
						origin = muzzle.Position
					end

					local velocity = CFrame.lookAt(origin, dir).LookVector * 1000
					local color = Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)

					if DrawingToggle.Enabled then
						local line = table.remove(drawingpool) or Drawing.new('Line')
						local from, visibleFrom = gameCamera:WorldToViewportPoint(origin)
						local to, visibleTo = gameCamera:WorldToViewportPoint(origin + velocity)

						line.Thickness = 2
						line.Color = color
						line.Transparency = 1 - Color.Opacity
						line.From = Vector2.new(from.X, from.Y)
						line.To = Vector2.new(to.X, to.Y)
						line.Visible = visibleFrom and visibleTo
						drawingobjs[line] = {origin, origin + velocity, os.clock()}

						task.delay(Lifetime.Value, function()
							drawingobjs[line] = nil
							line.Visible = false

							if #drawingpool < 64 then
								table.insert(drawingpool, line)
							else
								line:Remove()
							end
						end)
					else
						local obj = Instance.new('Part')
						obj.Size = Vector3.new(0.1, 0.1, velocity.Magnitude)
						obj.CFrame = CFrame.lookAt(origin + (velocity / 2), origin + velocity)
						obj.CanCollide = false
						obj.CanQuery = false
						obj.Anchored = true
						obj.Material = Enum.Material[Material.Value]
						obj.Color = color
						obj.Transparency = 1 - Color.Opacity
						obj.Parent = workspace

						if Fade.Enabled then
							local tween = tweenService:Create(obj, TweenInfo.new(Lifetime.Value), {
								Transparency = 1
							})

							tween.Completed:Connect(function()
								tween:Destroy()
							end)

							tween:Play()
						end

						task.delay(Lifetime.Value, obj.Destroy, obj)
					end

					return true
				end, 1)

				if DrawingToggle.Enabled then
					BulletTracers:Clean(runService.RenderStepped:Connect(function()
						local clock = os.clock()
						local lifetime = Lifetime.Value
						local opacity = Color.Opacity
						local fade = Fade.Enabled

						for line, data in drawingobjs do
							local from, visibleFrom = gameCamera:WorldToViewportPoint(data[1])
							local to, visibleTo = gameCamera:WorldToViewportPoint(data[2])

							if visibleFrom and visibleTo then
								line.Visible = true
								line.From = Vector2.new(from.X, from.Y)
								line.To = Vector2.new(to.X, to.Y)

								if fade then
									local progress = lifetime > 0 and math.clamp((clock - data[3]) / lifetime, 0, 1) or 1
									line.Transparency = 1 - opacity * (1 - progress)
								end
							else
								line.Visible = false
							end
						end
					end))
				end
			else
				TracerHook:Remove('BulletTracers')
			end
		end,
		Tooltip = 'Allow you to customize bullet tracers.'
	})
	local materials = {'SmoothPlastic'}
	for _, v in Enum.Material:GetEnumItems() do
		if v.Name ~= 'SmoothPlastic' then
			table.insert(materials, v.Name)
		end
	end
	Material = BulletTracers:CreateDropdown({
		Name = 'Material',
		List = materials
	})
	Color = BulletTracers:CreateColorSlider({
		Name = 'Tracer Color',
		DefaultOpacity = 0.5
	})
	Lifetime = BulletTracers:CreateSlider({
		Name = 'Lifetime',
		Min = 0,
		Max = 0.5,
		Default = 0.2,
		Decimal = 10
	})
	Fade = BulletTracers:CreateToggle({
		Name = 'Fade',
		Default = true
	})
	DrawingToggle = BulletTracers:CreateToggle({
		Name = 'Drawing',
		Function = function()
			if BulletTracers.Enabled then
				BulletTracers:Toggle()
				BulletTracers:Toggle()
			end
		end
	})
end)

--Legit/Crosshair.lua
run(function()
	local Crosshair
	local Image
	local old

	local function setImage(value)
		local equip = oldequip or pl.Equip
		if not equip then return end

		value = value or ''
		debug.setconstant(equip, 30, value:find('rbxasset', 1, true) and value or isfile(value) and getcustomasset(value) or '')
	end

	Crosshair = Vanta.Legit:CreateModule({
		Name = 'Crosshair',
		Function = function(callback)
			if callback then
				if not old and debug.getconstant then
					local success, value = pcall(debug.getconstant, oldequip or pl.Equip, 30)
					old = success and type(value) == 'string' and value or nil
				end

				setImage(Image.Value)
			else
				setImage(old or 'rbxassetid://98794608762931')
			end
		end,
		Tooltip = 'Change the crosshair icon'
	})
	Image = Crosshair:CreateTextBox({
		Name = 'Image',
		Placeholder = 'assetid',
		Function = function()
			if Crosshair.Enabled then
				setImage(Image.Value)
			end
		end
	})
end)

--Legit/DamageIndicator.lua
run(function()
	local DamageIndicator
	local FontOption
	local ColorV
	local tentity, lentity
	local thealth, ttimer = 0, 0
	local indi, indipart, indithread

	local function renderStepForLoop(startVal, endVal, increment, callback)
		while true do
			if startVal >= endVal then
				callback(endVal)
				return
			end

			if callback(startVal) then return end

			startVal = startVal + increment * runService.RenderStepped:Wait() * 60
		end
	end

	local function clearIndicator()
		if indithread then
			task.cancel(indithread)
			indithread = nil
		end

		if indipart then
			indipart:Destroy()
			indipart = nil
		end

		indi = nil
	end

	local function createIndicator(damage, pos)
		if indi and indipart then
			if indithread then
				task.cancel(indithread)
				indithread = nil
			end

			indi.Text = math.ceil((tonumber(indi.Text) or 0) + damage)
			indipart.Position = pos
		else
			clearIndicator()

			indipart = Instance.new('Part')
			indipart.Size = Vector3.zero
			indipart.Position = pos
			indipart.CanCollide = false
			indipart.CanQuery = false
			indipart.Anchored = true
			indipart.Parent = workspace

			local billboard = Instance.new('BillboardGui')
			billboard.Adornee = indipart
			billboard.Size = UDim2.new(15, 250, 15, 250)
			billboard.AlwaysOnTop = true
			billboard.Parent = indipart

			indi = Instance.new('TextLabel')
			indi.BackgroundTransparency = 1
			indi.TextStrokeTransparency = 0
			indi.Size = UDim2.fromScale(1, 0.075)
			indi.Position = UDim2.fromScale(0.5, 0.5)
			indi.AnchorPoint = Vector2.new(0.5, 0.5)
			indi.Text = math.ceil(damage)
			indi.TextColor3 = Color3.fromHSV(ColorV.Hue, ColorV.Sat, ColorV.Value)
			indi.TextScaled = true
			indi.Font = Enum.Font[FontOption.Value]
			indi.Parent = billboard
		end

		indithread = task.spawn(function()
			local sign = math.random() < 0.5 and -1 or 1
			renderStepForLoop(0, 100, 3, function(value)
				local percent = value / 100
				local val0 = tweenService:GetValue(percent, Enum.EasingStyle.Sine, Enum.EasingDirection.In)
				local val1 = tweenService:GetValue(percent, Enum.EasingStyle.Back, Enum.EasingDirection.In)
				local scale = 1 - 0.5 * val1
				indi.Position = UDim2.new(0.5 + 0.125 * val0 * sign, 0, 0.5 + 0.125 * val1, 0)
				indi.Size = UDim2.new(scale, 0, 0.075 * scale * 0.75, 0)
				indi.Rotation = percent ^ 4 * 260 * sign
			end)

			indipart:Destroy()
			indipart = nil
			indi = nil
			indithread = nil
		end)
	end

	DamageIndicator = Vanta.Legit:CreateModule({
		Name = 'DamageIndicator',
		Function = function(callback)
			if callback then
				TracerHook:Add('DamageIndicator', function()
					local part = debug.getstack(4, 13)
					if typeof(part) ~= 'Instance' then return end

					local clock = os.clock()

					for _, v in entitylib.List do
						if part:IsDescendantOf(v.Character) and entitylib.isVulnerable(v, true) then
							if ttimer <= clock or v ~= tentity then
								thealth = v.Health
							end

							tentity = v
							ttimer = clock + 0.5
							break
						end
					end
				end)

				DamageIndicator:Clean(entitylib.Events.EntityUpdated:Connect(function(entity)
					if entity ~= tentity or ttimer <= os.clock() then return end

					if entity ~= lentity then
						if indi then
							indi.Text = '0'
						end

						lentity = entity
					end

					local head = entity.Head
					if head and thealth > entity.Health then
						createIndicator(thealth - entity.Health, head.Position + Vector3.new(0, 2, 0))
						thealth = entity.Health
					end
				end))
			else
				TracerHook:Remove('DamageIndicator')
				clearIndicator()

				tentity, lentity = nil, nil
				thealth, ttimer = 0, 0
			end
		end,
		Tooltip = 'Add custom damage indicators for gun damage.'
	})
	local fontitems = {'GothamBlack'}
	for _, v in Enum.Font:GetEnumItems() do
		if v.Name ~= 'GothamBlack' then
			table.insert(fontitems, v.Name)
		end
	end
	FontOption = DamageIndicator:CreateDropdown({
		Name = 'Font',
		List = fontitems,
		Function = function(val)
			if indi then
				indi.Font = Enum.Font[val]
			end
		end
	})
	ColorV = DamageIndicator:CreateColorSlider({
		Name = 'Color',
		DefaultHue = 0,
		Function = function(hue, sat, val)
			if indi then
				indi.TextColor3 = Color3.fromHSV(hue, sat, val)
			end
		end
	})
end)

--Legit/GameTheme.lua
run(function()
	local GameTheme
	local Mode
	local SnowParticle
	local SnowMap

	local lightingService = cloneref(game:GetService('Lighting'))
	local originals = setmetatable({}, {
		__mode = 'k'
	})
	local created = {}
	local snowColors = {
		[0x27462D] = true,
		[0x287F47] = true,
		[0x2C651D] = true,
		[0x3A7D15] = true,
		[0x4B974B] = true,
		[0x506D54] = true,
		[0x5B9A4C] = true,
		[0x7C9C6B] = true
	}
	local bulbColors = {
		Color3.fromRGB(65, 150, 255),
		Color3.fromRGB(65, 255, 120),
		Color3.fromRGB(255, 245, 220),
		Color3.fromRGB(255, 210, 70),
		Color3.fromRGB(255, 65, 65)
	}
	local Modes = {
		Winter = function()
			if SnowParticle.Enabled then
				local part = Instance.new('Part')
				part.Anchored = true
				part.CanCollide = false
				part.CanQuery = false
				part.CastShadow = false
				part.Size = Vector3.one * 200
				part.Transparency = 1
				part.Parent = workspace
				local particleemitter = Instance.new('ParticleEmitter')
				particleemitter.Acceleration = Vector3.new(0, -4, 0)
				particleemitter.EmissionDirection = Enum.NormalId.Bottom
				particleemitter.LightEmission = 1
				particleemitter.LightInfluence = 1
				particleemitter.Rate = 400
				particleemitter.RotSpeed = NumberRange.new(6, 12)
				particleemitter.Size = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0.75, 0.3),
					NumberSequenceKeypoint.new(1, 0.75, 0.3)
				})
				particleemitter.Parent = part

				local oldAmbient = lightingService.Ambient
				local oldDiffuse = lightingService.EnvironmentDiffuseScale
				local oldSpecular = lightingService.EnvironmentSpecularScale
				local oldFogEnd = lightingService.FogEnd
				lightingService.Ambient = Color3.fromRGB(0, 242, 255)
				lightingService.EnvironmentDiffuseScale = 0
				lightingService.EnvironmentSpecularScale = 0
				lightingService.FogEnd = 900

				GameTheme:Clean(part)
				GameTheme:Clean(runService.RenderStepped:Connect(function()
					if entitylib.isAlive then
						local character = entitylib.character
						local rootPart = character and character.RootPart
						if rootPart then
							part.CFrame = CFrame.new(rootPart.Position)
						end
					end
				end))
				GameTheme:Clean(function()
					lightingService.Ambient = oldAmbient
					lightingService.EnvironmentDiffuseScale = oldDiffuse
					lightingService.EnvironmentSpecularScale = oldSpecular
					lightingService.FogEnd = oldFogEnd
				end)
			end
		end
	}

	local function addBulbs(host, colors, count)
		for index = 1, count do
			local color = colors[math.random(1, #colors)]
			local direction = Vector3.new(math.random(-100, 100), math.random(-100, 100), math.random(-100, 100))
			if direction.Magnitude == 0 then
				direction = Vector3.new(0, 1, 0)
			end

			local bulb = Instance.new('Part')
			bulb.Name = 'Bulb'
			bulb.Shape = Enum.PartType.Ball
			bulb.Material = Enum.Material.Neon
			bulb.Size = Vector3.new(0.75, 0.75, 0.75)
			bulb.Color = color
			bulb.Anchored = true
			bulb.CanCollide = false
			bulb.CanQuery = false
			bulb.CFrame = CFrame.new(host.CFrame.Position + direction.Unit * 5)

			local light = Instance.new('PointLight')
			light.Brightness = 1
			light.Range = 7
			light.Color = color
			light.Parent = bulb

			bulb.Parent = host
			table.insert(created, bulb)
		end
	end

	local function applySnowMap()
		for _, inst in workspace:QueryDescendants('BasePart, Model') do
			if inst:IsA('BasePart') then
				local material = inst.Material
				if material ~= Enum.Material.Snow then
					local color = inst.Color
					local key = math.floor(color.R * 255) * 65536 + math.floor(color.G * 255) * 256 + math.floor(color.B * 255)
					local snow = snowColors[key] and (material == Enum.Material.Grass or material == Enum.Material.SmoothPlastic or material == Enum.Material.Wood)

					if snow then
						originals[inst] = {
							Color = color,
							Material = material
						}

						inst.Material = Enum.Material.Snow
						inst.Color = (inst.Name == 'leaf' or (inst.Name == 'Part' and (inst:FindFirstAncestor('Tree') or inst:FindFirstAncestor('Prison_Trees')))) and Color3.fromRGB(175, 200, 185) or Color3.fromRGB(245, 245, 255)
					end
				end
			elseif inst:IsA('Model') then
				if inst.Name == 'tree_big_snow' or inst.Name == 'tree_med_snow' or inst.Name == 'criminalTree' then
					for _, leaf in inst:GetChildren() do
						if leaf.Name == 'leaf' and leaf:IsA('BasePart') and math.random(1, 3) == 1 then
							addBulbs(leaf, bulbColors, 3)
						end
					end
				elseif inst.Name == 'Tree' or inst.Name == 'Prison_Trees' then
					for _, part in inst:GetChildren() do
						if part:IsA('BasePart') then
							local partMaterial = part.Material
							if partMaterial == Enum.Material.Grass or partMaterial == Enum.Material.Snow then
								addBulbs(part, bulbColors, 4)
							end
						end
					end
				end
			end
		end
	end

	local function restoreSnowMap()
		for part, data in originals do
			if part.Parent then
				part.Color = data.Color
				part.Material = data.Material
			end
		end

		table.clear(originals)

		for _, bulb in created do
			bulb:Destroy()
		end

		table.clear(created)
	end

	GameTheme = Vanta.Legit:CreateModule({
		Name = 'GameTheme',
		Function = function(callback)
			if callback then
				Modes[Mode.Value]()

				if SnowMap.Enabled then
					applySnowMap()
					GameTheme:Clean(restoreSnowMap)
				end
			end
		end,
		Tooltip = 'funny'
	})
	Mode = GameTheme:CreateDropdown({
		Name = 'Mode',
		List = {'Winter'},
		Function = function()
			if SnowParticle then
				SnowParticle.Object.Visible = Mode.Value == 'Winter'
			end

			if SnowMap then
				SnowMap.Object.Visible = Mode.Value == 'Winter'
			end

			if GameTheme.Enabled then
				GameTheme:Toggle()
				GameTheme:Toggle()
			end
		end
	})
	SnowParticle = GameTheme:CreateToggle({
		Name = 'SnowParticle',
		Default = true,
		Visible = Mode.Value == 'Winter',
		Function = function()
			if GameTheme.Enabled then
				GameTheme:Toggle()
				GameTheme:Toggle()
			end
		end
	})
	SnowMap = GameTheme:CreateToggle({
		Name = 'Snow Map',
		Visible = Mode.Value == 'Winter',
		Function = function()
			if GameTheme.Enabled then
				GameTheme:Toggle()
				GameTheme:Toggle()
			end
		end
	})
end)

--Legit/HitSound.lua
run(function()
	local HitSound
	local Volume
	local PitchShift
	local sounds = {}

	HitSound = Vanta.Legit:CreateModule({
		Name = 'HitSound',
		Function = function(callback)
			if callback then
				local played
				TracerHook:Add('HitSound', function()
					if played or #sounds == 0 then return end

					local part = debug.getstack(4, 13)
					if typeof(part) ~= 'Instance' then return end

					for _, v in entitylib.List do
						if part:IsDescendantOf(v.Character) and entitylib.isVulnerable(v, true) then
							local sound = Instance.new('Sound')
							sound.SoundId = sounds[math.random(#sounds)]
							sound.PlaybackSpeed = PitchShift.Enabled and 1 + ((0.5 - math.random()) / 10) or 1
							sound.Volume = Volume.Value
							sound.PlayOnRemove = true
							sound.Parent = workspace
							sound:Destroy()

							played = task.defer(function()
								played = nil
							end)

							break
						end
					end
				end)
			else
				TracerHook:Remove('HitSound')
			end
		end,
		Tooltip = 'Custom hit sound'
	})
	HitSound:CreateTextList({
		Name = 'Sounds',
		Placeholder = 'sound id (roblox or file path)',
		Function = function(list)
			table.clear(sounds)

			for _, sound in list or {} do
				if sound:find('rbxasset', 1, true) then
					table.insert(sounds, sound)
				elseif isfile(sound) then
					local success, path = pcall(getcustomasset, sound)
					if success then
						table.insert(sounds, path)
					end
				end
			end
		end
	})
	Volume = HitSound:CreateSlider({
		Name = 'Volume',
		Min = 0,
		Max = 2,
		Default = 1,
		Decimal = 10
	})
	PitchShift = HitSound:CreateToggle({
		Name = 'Pitch Shift'
	})
end)

--Legit/KillSound.lua
run(function()
	local KillSound
	local Volume
	local PitchShift
	local sounds = {}

	KillSound = Vanta.Legit:CreateModule({
		Name = 'KillSound',
		Function = function(callback)
			if callback then
				KillSound:Clean(vapeEvents.PlayerKill.Event:Connect(function(plr)
					if plr ~= lplr.Name or #sounds == 0 then return end

					local sound = Instance.new('Sound')
					sound.SoundId = sounds[math.random(#sounds)]
					sound.PlaybackSpeed = PitchShift.Enabled and 1 + ((0.5 - math.random()) / 10) or 1
					sound.Volume = Volume.Value
					sound.PlayOnRemove = true
					sound.Parent = workspace
					sound:Destroy()
				end))
			end
		end,
		Tooltip = 'Custom kill sound'
	})
	KillSound:CreateTextList({
		Name = 'Sounds',
		Placeholder = 'sound id (roblox or file path)',
		Function = function(list)
			table.clear(sounds)

			for _, sound in list or {} do
				if sound:find('rbxasset', 1, true) then
					table.insert(sounds, sound)
				elseif isfile(sound) then
					local success, path = pcall(getcustomasset, sound)
					if success then
						table.insert(sounds, path)
					end
				end
			end
		end
	})
	Volume = KillSound:CreateSlider({
		Name = 'Volume',
		Min = 0,
		Max = 2,
		Default = 1,
		Decimal = 10
	})
	PitchShift = KillSound:CreateToggle({
		Name = 'Pitch Shift'
	})
end)

--Legit/Viewmodel.lua
run(function()
	local Viewmodel
	local Depth
	local Horizontal
	local Vertical
	local Sway
	local ForceField
	local ColorSl
	local handle
	local old
	local toolAddedConn, toolRemovedConn
	local moveSpring = Spring.new()
	local aimSpring = Spring.new({Speed = 15})

	local function setTransparency(tool, transparency)
		if tool then
			for _, inst in tool:QueryDescendants('BasePart, Texture, Decal') do
				inst.LocalTransparencyModifier = transparency
			end
		end
	end

	local function destroyViewmodel()
		if vtool then
			vtool:Destroy()
			vtool = nil
		end

		handle = nil
	end

	local function ToolAdded(tool)
		if not tool or not tool:IsA('Tool') then return end

		setTransparency(old, 0)
		destroyViewmodel()

		old = tool
		vtool = tool:Clone()
		handle = vtool:FindFirstChild('Handle')
		vtool.Parent = gameCamera

		if ForceField.Enabled then
			local color = Color3.fromHSV(ColorSl.Hue, ColorSl.Sat, ColorSl.Value)

			for _, part in vtool:QueryDescendants('BasePart') do
				part.Material = Enum.Material.ForceField
				part.Color = color
			end
		end

		setTransparency(old, 1)
	end

	local function EntityAdded(entity)
		destroyViewmodel()

		if toolAddedConn then
			toolAddedConn:Disconnect()
			toolRemovedConn:Disconnect()
			toolAddedConn, toolRemovedConn = nil, nil
		end

		setTransparency(old, 0)
		old = nil

		local character = entity and entity.Character
		if not character then return end

		toolAddedConn = character.ChildAdded:Connect(ToolAdded)
		toolRemovedConn = character.ChildRemoved:Connect(function(tool)
			if tool ~= old then return end

			destroyViewmodel()
			setTransparency(old, 0)
			old = nil
		end)
		Viewmodel:Clean(toolAddedConn)
		Viewmodel:Clean(toolRemovedConn)

		ToolAdded(character:FindFirstChildWhichIsA('Tool'))
	end

	Viewmodel = Vanta.Legit:CreateModule({
		Name = 'Viewmodel',
		Function = function(callback)
			if callback then
				TracerHook:Add('Viewmodel', function()
					shootTimer = os.clock() + 0.3
				end, 0)

				Viewmodel:Clean(entitylib.Events.LocalAdded:Connect(EntityAdded))
				if entitylib.isAlive then
					task.spawn(EntityAdded, entitylib.character)
				end

				Viewmodel:Clean(runService.RenderStepped:Connect(function(dt)
					if not handle then return end

					local camCF = gameCamera.CFrame
					local clock = os.clock()
					local root = entitylib.isAlive and entitylib.character.RootPart
					local target = root and root.AssemblyLinearVelocity * 0.005 or Vector3.zero

					if Sway.Enabled then
						if target.Magnitude > 0.1 then
							target = target + ((camCF * CFrame.new(math.sin(clock * 10) * 0.06, 0, 0)).Position - camCF.Position)
						else
							target = target + ((camCF * CFrame.new(0, math.sin(clock) * 0.04, 0)).Position - camCF.Position)
						end
					end

					moveSpring.Target = target

					local cf = (camCF * CFrame.new(Horizontal.Value, Vertical.Value, -Depth.Value)) + moveSpring:Update(dt)
					local recoil = math.max(shootTimer - clock, 0)
					aimSpring.Target = aimTimer > clock and CFrame.lookAt(cf.Position, aimVec).LookVector or camCF.LookVector
					handle.CFrame = CFrame.lookAlong(cf.Position, aimSpring:Update(dt)) * (CFrame.Angles(math.rad(recoil * 10), 0, 0) * CFrame.new(0, 0, recoil))
					handle.AssemblyLinearVelocity = Vector3.zero
				end))
			else
				TracerHook:Remove('Viewmodel')

				if toolAddedConn then
					toolAddedConn:Disconnect()
					toolRemovedConn:Disconnect()
					toolAddedConn, toolRemovedConn = nil, nil
				end

				setTransparency(old, 0)
				old = nil
				destroyViewmodel()
			end
		end,
		Tooltip = 'Custom viewmodel for guns'
	})
	Depth = Viewmodel:CreateSlider({
		Name = 'Depth',
		Min = 0,
		Max = 3,
		Default = 3,
		Decimal = 10
	})
	Horizontal = Viewmodel:CreateSlider({
		Name = 'Horizontal',
		Min = 0,
		Max = 2,
		Default = 2,
		Decimal = 10
	})
	Vertical = Viewmodel:CreateSlider({
		Name = 'Vertical',
		Min = -1.5,
		Max = 2,
		Default = -1.5,
		Decimal = 10
	})
	Sway = Viewmodel:CreateToggle({
		Name = 'Sway Effect',
		Default = true
	})
	ForceField = Viewmodel:CreateToggle({
		Name = 'ForceField Effect',
		Function = function(callback)
			ColorSl.Object.Visible = callback
			if callback and Viewmodel.Enabled then
				Viewmodel:Toggle()
				Viewmodel:Toggle()
			end
		end
	})
	ColorSl = Viewmodel:CreateColorSlider({
		Name = 'Color',
		Function = function(hue, sat, val)
			if not ForceField.Enabled or not vtool then return end

			for _, part in vtool:QueryDescendants('BasePart') do
				part.Color = Color3.fromHSV(hue, sat, val)
			end
		end,
		Visible = false
	})
end)

--Render/C4ESP.lua
run(function()
	local C4ESP
	local FillColor
	local OutlineColor
	local FillTransparency
	local OutlineTransparency
	local Reference = {}
	local lastFill, lastOutline
	local Folder = Instance.new('Folder')
	Folder.Parent = Vanta.holder

	local function Removed(c4)
		local cham = Reference[c4]
		if not cham then return end

		if Vanta.ThreadFix then
			setthreadidentity(8)
		end

		cham:Destroy()
		Reference[c4] = nil
	end

	local function Added(c4)
		if Reference[c4] then return end

		local cham = Instance.new('Highlight')
		cham.Adornee = c4
		cham.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		cham.FillColor = Color3.fromHSV(FillColor.Hue, FillColor.Sat, FillColor.Value)
		cham.OutlineColor = Color3.fromHSV(OutlineColor.Hue, OutlineColor.Sat, OutlineColor.Value)
		cham.FillTransparency = FillTransparency.Value
		cham.OutlineTransparency = OutlineTransparency.Value
		cham.Parent = Folder

		Reference[c4] = cham

		C4ESP:Clean(c4.Destroying:Connect(function()
			Removed(c4)
		end))
	end

	C4ESP = Vanta.Categories.Render:CreateModule({
		Name = 'C4ESP',
		Function = function(callback)
			if callback then
				C4ESP:Clean(collectionService:GetInstanceAddedSignal('C4'):Connect(Added))
				C4ESP:Clean(collectionService:GetInstanceRemovedSignal('C4'):Connect(Removed))

				for _, c4 in collectionService:GetTagged('C4') do
					Added(c4)
				end
			else
				for _, cham in Reference do
					cham:Destroy()
				end

				table.clear(Reference)
			end
		end,
		Tooltip = 'Display all C4\'s placed'
	})
	FillColor = C4ESP:CreateColorSlider({
		Name = 'Color',
		Function = function(hue, sat, val)
			local color = Color3.fromHSV(hue, sat, val)
			if color == lastFill then return end

			lastFill = color

			for _, cham in Reference do
				cham.FillColor = color
			end
		end
	})
	OutlineColor = C4ESP:CreateColorSlider({
		Name = 'Outline Color',
		DefaultSat = 0,
		Function = function(hue, sat, val)
			local color = Color3.fromHSV(hue, sat, val)
			if color == lastOutline then return end

			lastOutline = color

			for _, cham in Reference do
				cham.OutlineColor = color
			end
		end
	})
	FillTransparency = C4ESP:CreateSlider({
		Name = 'Transparency',
		Min = 0,
		Max = 1,
		Default = 0.5,
		Function = function(val)
			for _, cham in Reference do
				cham.FillTransparency = val
			end
		end,
		Decimal = 10
	})
	OutlineTransparency = C4ESP:CreateSlider({
		Name = 'Outline Transparency',
		Min = 0,
		Max = 1,
		Default = 0.5,
		Function = function(val)
			for _, cham in Reference do
				cham.OutlineTransparency = val
			end
		end,
		Decimal = 10
	})
end)

--Render/KillNotifications.lua
run(function()
	local KillNotifications
	local height

	local maxStack = 4
	local lifetimeValue = 2.5
	local fadeTime = 0.3
	local fadeInfo = TweenInfo.new(fadeTime)
	local entryW, entryH, entryStep = 460, 22, 25
	local offset
	local positions = {}

	local feed, stack
	local byDisp = {}
	local hexCache, healthCache = {}, {}

	local function hex(color)
		local r = math.floor(color.R * 255 + 0.5)
		local g = math.floor(color.G * 255 + 0.5)
		local b = math.floor(color.B * 255 + 0.5)
		local key = r * 65536 + g * 256 + b
		local value = hexCache[key]
		if not value then
			value = string.format('#%02x%02x%02x', r, g, b)
			hexCache[key] = value
		end
		return value
	end

	local function healthHex(health)
		local value = healthCache[health]
		if not value then
			value = hex(Color3.fromHSV(math.clamp(health / 100, 0, 1) / 2.5, 0.89, 0.75))
			healthCache[health] = value
		end
		return value
	end

	for _, player in playersService:GetPlayers() do
		byDisp[player.DisplayName] = byDisp[player.DisplayName] or player
	end
	Vanta:Clean(playersService.PlayerAdded:Connect(function(player)
		byDisp[player.DisplayName] = byDisp[player.DisplayName] or player
	end))
	Vanta:Clean(playersService.PlayerRemoving:Connect(function(player)
		if player == lplr then
			table.clear(byDisp)
		elseif byDisp[player.DisplayName] == player then
			byDisp[player.DisplayName] = nil
			for _, other in playersService:GetPlayers() do
				if other ~= player and other.DisplayName == player.DisplayName then
					byDisp[player.DisplayName] = other
					break
				end
			end
		end
	end))

	KillNotifications = Vanta.Categories.Render:CreateModule({
		Name = 'KillNotifications',
		Function = function(callback)
			if callback then
				stack = {}
				for i = 1, maxStack do
					positions[i] = UDim2.new(0.5, 0, 1, -offset - (i - 1) * entryStep)
				end

				feed = Instance.new('ScreenGui')
				feed.Name = 'KillNotifications'
				feed.ResetOnSpawn = false
				feed.IgnoreGuiInset = true
				feed.DisplayOrder = 10
				feed.Parent = coreGui

				local prototype = Instance.new('TextLabel')
				prototype.Name = 'Killfeed'
				prototype.AnchorPoint = Vector2.new(0.5, 1)
				prototype.BackgroundTransparency = 1
				prototype.BorderSizePixel = 0
				prototype.Font = Enum.Font.GothamBold
				prototype.RichText = true
				prototype.TextColor3 = Color3.new(1, 1, 1)
				prototype.TextSize = 15
				prototype.TextStrokeColor3 = Color3.new()
				prototype.TextStrokeTransparency = 0.7
				prototype.TextXAlignment = Enum.TextXAlignment.Center
				prototype.Size = UDim2.new(0, entryW, 0, entryH)

				local myName = lplr.Name
				local myDisp = lplr.DisplayName

				KillNotifications:Clean(replicatedStorage.Killfeed.ChildAdded:Connect(function(obj)
					local name = obj.Name

					local killedAt = name:find('killed ', 1, true)
					if not killedAt then return end

					local killerAt = name:find('@', 1, true)
					local killerClose = killerAt and name:find(')', killerAt, true)
					if not (killerAt and killerClose and killerClose < killedAt) then return end
					local killerName = name:sub(killerAt + 1, killerClose - 1)

					local victimAt = name:find('@', killedAt, true)
					local victimClose = victimAt and name:find(')', victimAt, true)
					local victimName, victimEnd
					if victimAt and victimClose then
						victimName = name:sub(victimAt + 1, victimClose - 1)
						victimEnd = victimClose
					else
						local vStart = killedAt + 7
						local _, _, withAt = name:find('.*() with ', vStart)
						victimName = withAt and name:sub(vStart, withAt - 1) or name:sub(vStart)
						victimName = victimName:match('^%s*(.-)%s*$')
						victimEnd = withAt
					end

					local mine = (victimName == myName or victimName == myDisp) and killerName ~= myName

					local kplr = playersService:FindFirstChild(killerName) or byDisp[killerName]
					local vplr = mine and lplr or playersService:FindFirstChild(victimName) or byDisp[victimName]

					local kDisp = name:sub(1, killerAt - 1)
					kDisp = kDisp:match('^(.-)%s*%(%s*$') or kDisp:match('^%s*(.-)%s*$')
					if kDisp == '' then kDisp = killerName end

					local vDisp
					if mine then
						vDisp = myDisp
					elseif victimAt then
						vDisp = name:sub(killedAt + 7, victimAt - 1)
						vDisp = vDisp:match('^(.-)%s*%(%s*$') or vDisp:match('^%s*(.-)%s*$')
						if vDisp == '' then vDisp = victimName end
					else
						vDisp = victimName
					end

					local killerTeam = kplr and kplr.TeamColor
					local victimTeam = vplr and vplr.TeamColor
					local kHex = killerTeam and hex(killerTeam.Color)
					local vHex = victimTeam and hex(victimTeam.Color)

					local kHealth, kHealthHex
					if kplr then
						local character = kplr.Character
						local humanoid = character and character:FindFirstChildOfClass('Humanoid')
						if humanoid and humanoid.Health > 0 and humanoid.MaxHealth > 0 then
							kHealth = math.floor(humanoid.Health / humanoid.MaxHealth * 100 + 0.5)
							kHealthHex = healthHex(kHealth)
						end
					end

					local weapon
					if victimEnd then
						local wstart = name:find('with ', victimEnd, true)
						if wstart then
							weapon = name:match('with%s+(.-)%s*%(', wstart) or name:match('with%s+(.-)%s*$', wstart)
						end
					end

					local entry = prototype:Clone()
					entry.Text = (kHex and '<font color="'..kHex..'">'..kDisp..'</font>' or kDisp)
						..(kHealth and ' [<font color="'..kHealthHex..'">'..kHealth..'%</font>]' or '')..' killed '
						..(vHex and '<font color="'..vHex..'">'..vDisp..'</font>' or vDisp)
						..(weapon and ' ['..weapon..']' or '')
					entry.TextTransparency = 1
					entry.TextStrokeTransparency = 1
					entry.Parent = feed
					tweenService:Create(entry, fadeInfo, {
						TextTransparency = 0,
						TextStrokeTransparency = 0.7
					}):Play()

					table.insert(stack, 1, entry)
					if #stack > maxStack then
						stack[#stack]:Destroy()
						table.remove(stack)
					end
					for i = 1, #stack do
						stack[i].Position = positions[i]
					end

					task.delay(lifetimeValue - fadeTime, function()
						local idx = table.find(stack, entry)
						if not idx then return end

						tweenService:Create(entry, fadeInfo, {
							TextTransparency = 1,
							TextStrokeTransparency = 1
						}):Play()
						task.wait(fadeTime)

						idx = table.find(stack, entry)
						if not idx then return end
						table.remove(stack, idx)
						entry:Destroy()
						for i = idx, #stack do
							stack[i].Position = positions[i]
						end
					end)
				end))

				KillNotifications:Clean(function()
					if feed then
						feed:Destroy()
						feed = nil
					end
					table.clear(stack)
				end)
			end
		end,
		Tooltip = 'Shows a killfeed of who killed who at the bottom of the screen.'
	})

	height = KillNotifications:CreateSlider({
		Name = 'Height',
		Min = 0,
		Max = 300,
		Default = 100,
		Suffix = 'px',
		Tooltip = 'killfeed gui y axis',
		Function = function(value)
			offset = value
			for i = 1, maxStack do
				positions[i] = UDim2.new(0.5, 0, 1, -value - (i - 1) * entryStep)
			end
		end
	})
	offset = height.Value
end)

--Render/ToolGrip.lua
run(function()
	local ToolGrip
	local Mode
	local GripX
	local GripY
	local GripZ
	local DefaultGrip = Vector3.new(1, 2, 0)
	local LongerGrip = Vector3.new(1, 2, 1.5)
	local ToolGrips = {
		['Remington 870'] = LongerGrip,
		['AK-47'] = LongerGrip,
		M4A1 = LongerGrip,
		FAL = LongerGrip,
		['MP5'] = DefaultGrip,
		['M9'] = DefaultGrip,
		Taser = DefaultGrip
	}
	local originalGrips = setmetatable({}, {
		__mode = 'k'
	})

	local function getGrip(tool)
		if Mode.Value == 'Vector3' then
			return Vector3.new(GripX.Value, GripY.Value, GripZ.Value)
		end
		return ToolGrips[tool.Name]
	end

	local function ApplyGrip(tool)
		if not tool:IsA('Tool') then return end

		local grip = getGrip(tool)
		if not grip or tool.GripPos == grip then return end

		if originalGrips[tool] == nil then
			originalGrips[tool] = tool.GripPos
		end

		tool.GripPos = grip
	end

	local function RestoreGrips()
		for tool, grip in originalGrips do
			tool.GripPos = grip
		end

		table.clear(originalGrips)
	end

	local function EntityAdded()
		local backpack = lplr:FindFirstChildWhichIsA('Backpack')
		if not backpack then return end

		ToolGrip:Clean(backpack.ChildAdded:Connect(ApplyGrip))
		for _, tool in backpack:GetChildren() do
			ApplyGrip(tool)
		end
	end

	local function refreshGrips()
		if ToolGrip.Enabled and Mode.Value == 'Vector3' then
			RestoreGrips()
			task.spawn(EntityAdded)
		end
	end

	local function syncVectorVisible()
		local visible = Mode.Value == 'Vector3'
		GripX.Object.Visible = visible
		GripY.Object.Visible = visible
		GripZ.Object.Visible = visible
	end

	ToolGrip = Vanta.Categories.Render:CreateModule({
		Name = 'ToolGrip',
		Function = function(callback)
			if callback then
				syncVectorVisible()
				ToolGrip:Clean(entitylib.Events.LocalAdded:Connect(EntityAdded))
				if entitylib.isAlive then
					task.spawn(EntityAdded)
				end
			else
				RestoreGrips()
			end
		end,
		Tooltip = 'applies tool grip pos'
	})
	Mode = ToolGrip:CreateDropdown({
		Name = 'Mode',
		List = {'Preset', 'Vector3'},
		Function = function()
			syncVectorVisible()
			if ToolGrip.Enabled then
				RestoreGrips()
				task.spawn(EntityAdded)
			end
		end
	})
	GripX = ToolGrip:CreateSlider({
		Name = 'Grip X',
		Min = -10,
		Max = 10,
		Default = 1,
		Decimal = 10,
		Visible = false,
		Darker = true,
		Function = function()
			refreshGrips()
		end
	})
	GripY = ToolGrip:CreateSlider({
		Name = 'Grip Y',
		Min = -10,
		Max = 10,
		Default = 2,
		Decimal = 10,
		Visible = false,
		Darker = true,
		Function = function()
			refreshGrips()
		end
	})
	GripZ = ToolGrip:CreateSlider({
		Name = 'Grip Z',
		Min = -10,
		Max = 10,
		Default = 1.5,
		Decimal = 10,
		Visible = false,
		Darker = true,
		Function = function()
			refreshGrips()
		end
	})
end)

--Utility/AutoDetonate.lua
run(function()
	local AutoDetonate
	local SafeCheck
	local localc4
	local ticks = 0
	local rayParams = RaycastParams.new()
	rayParams.CollisionGroup = 'ClientBullet'
	rayParams.FilterType = Enum.RaycastFilterType.Exclude

	AutoDetonate = Vanta.Categories.Utility:CreateModule({
		Name = 'AutoDetonate',
		Function = function(callback)
			if callback then
				AutoDetonate:Clean(collectionService:GetInstanceAddedSignal('C4'):Connect(function(c4)
					if c4:GetAttribute('UserId') == lplr.UserId then
						localc4 = c4
					end
				end))

				for _, c4 in collectionService:GetTagged('C4') do
					if c4:GetAttribute('UserId') == lplr.UserId then
						localc4 = c4
					end
				end

				repeat
					local backpack = lplr:FindFirstChildWhichIsA('Backpack')

					if backpack and localc4 then
						local tool = backpack:FindFirstChild('C4 Explosive')

						if tool then
							local entity = entitylib.EntityPosition({
								Players = true,
								Part = 'RootPart',
								Range = 25,
								Origin = localc4.Position
							})

							if entity then
								rayParams.FilterDescendantsInstances = {entity.Character, lplr.Character, localc4}

								local rootdiff = (entitylib.character.RootPart.Position - localc4.Position)
								local ray = workspace:Raycast(localc4.Position, (entity.RootPart.Position - localc4.Position), rayParams)
								if SafeCheck.Enabled and not ray then
									ray = not (workspace:Raycast(localc4.Position, rootdiff, rayParams) or rootdiff.Magnitude > 40)
								end

								if not ray then
									ticks += 1
									if ticks > 3 then
										local lastEquip = lplr.Character:FindFirstChildWhichIsA('Tool')
										entitylib.character.Humanoid:EquipTool(tool)

										task.spawn(function()
											replicatedStorage.Remotes.C4.ActivateC4:InvokeServer()
										end)

										if lastEquip then
											entitylib.character.Humanoid:EquipTool(lastEquip)
										else
											entitylib.character.Humanoid:UnequipTools()
										end
									end

									task.wait(0.05)
									continue
								end
							end
						end
					end

					ticks = 0
					task.wait(0.05)
				until not AutoDetonate.Enabled
			end
		end,
		Tooltip = 'Automatically detonate when enemies are nearby.'
	})
	SafeCheck = AutoDetonate:CreateToggle({
		Name = 'Safety Check'
	})
end)

--Utility/AutoRejoin.lua
run(function()
	local AutoRejoin

	AutoRejoin = Vanta.Categories.Utility:CreateModule({
		Name = 'AutoRejoin',
		Function = function(callback)
			if callback then
				local rejoinCheck
				AutoRejoin:Clean(guiService.ErrorMessageChanged:Connect(function(str)
					local lowered = str:lower()
					local errorCode = guiService:GetErrorCode()
					if (lowered:find('anomalous behavior detected') or not rejoinCheck or errorCode ~= Enum.ConnectionError.DisconnectLuaKick) and errorCode ~= Enum.ConnectionError.DisconnectConnectionLost and not lowered:find('ban') then
						rejoinCheck = true

						if playersService.NumPlayers > 1 then
							teleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId)
						else
							teleportService:Teleport(game.PlaceId)
						end
					end
				end))
			end
		end,
		Tooltip = 'Force rejoins the same server if you get disconnected / kicked'
	})
end)

--Utility/AutoReload.lua
run(function()
	local AutoReload
	local HotSwap
	local thread, oldplaysound, hookedplaysound
	local priority = {
		M4A1 = 1,
		['AK-47'] = 1,
		MP5 = 1,
		FAL = 1,
		['Remington 870'] = 2,
		M9 = 3,
		Revolver = 4
	}

	local function getWeapon()
		local items = {}
		local backpack = lplr:FindFirstChildWhichIsA('Backpack')
		if backpack then
			for _, tool in backpack:GetChildren() do
				if tool:GetAttribute('FireRate') and (tool:GetAttribute('Local_ReloadSession') or 0) <= 0 and tool.Name ~= 'Taser' and tool.Name ~= 'M700' then
					table.insert(items, tool)
				end
			end

			table.sort(items, function(a, b)
				return (priority[a.Name] or 100) < (priority[b.Name] or 100)
			end)

			return items[1]
		end
	end

	AutoReload = Vanta.Categories.Utility:CreateModule({
		Name = 'AutoReload',
		Function = function(callback)
			if callback then
				local gui = lplr.PlayerGui.Home.hud.BottomRightFrame.GunFrame.BulletsLabel
				if gui then
					AutoReload:Clean(gui:GetPropertyChangedSignal('Text'):Connect(function()
						if gui.Text ~= '...' then
							local tool = debug.getupvalue(pl.Shoot, 1)
							if tool and tool:GetAttribute('Local_CurrentAmmo') <= 0 then
								task.spawn(pl.Reload)

								if HotSwap.Enabled then
									local weapon = getWeapon()

									if weapon then
										entitylib.character.Humanoid:EquipTool(weapon)
									end
								end
							end
						end
					end))

					-- reimplementation of playsound to get rid of the bad error
					hookedplaysound = pl.PlaySound
					oldplaysound = safeHook(hookedplaysound, function(sound)
						local obj = debug.getupvalue(pl.Shoot, 1)
						obj = obj and obj:FindFirstChild('Handle')
						obj = obj and obj:FindFirstChild(sound)

						if obj then
							local clone = obj:Clone()
							clone.Parent = obj.Parent
							clone:Play()

							task.delay(5, clone.Destroy, clone)
						end
					end)
				end
			else
				if oldplaysound and hookedplaysound then
					safeUnhook(hookedplaysound, oldplaysound)
					oldplaysound, hookedplaysound = nil, nil
				end
			end
		end,
		Tooltip = 'Automatically reload after reaching 0 bullets'
	})
	HotSwap = AutoReload:CreateToggle({
		Name = 'Auto Swap',
		Tooltip = 'Automatically swap weapons when reloading'
	})
end)

--Utility/AutoTeam.lua
run(function()
	local AutoTeam
	local AutoOnDied
	local lastSpawnTime
	local respawnCooldown = 5

	local function joinTeam()
		while AutoTeam.Enabled and (not lplr.Team or lplr.Team == teams.Neutral) do
			local teamGui = lplr.PlayerGui:FindFirstChild('TeamsFrame', true)

			if teamGui then
				for _, holder in teamGui:GetChildren() do
					local button = holder:FindFirstChild('Button')
					if button and button.AutoButtonColor then
						firesignal(button.MouseButton1Click)
						break
					end
				end

				task.wait(0.5)
			else
				local home = lplr.PlayerGui:FindFirstChild('Home', true)
				local switch = home and home.hud.Topbar.MenuFrame.SwitchTeams
				if switch then
					firesignal(switch.MouseButton1Click)
				end

				task.wait(1)
			end
		end
	end

	AutoTeam = Vanta.Categories.Utility:CreateModule({
		Name = 'AutoTeam',
		Function = function(callback)
			if callback then
				AutoTeam:Clean(lplr.CharacterAdded:Connect(function(char)
					if not AutoTeam.Enabled or not AutoOnDied.Enabled then return end

					local humanoid = char and char:FindFirstChildOfClass('Humanoid')
					if not humanoid or humanoid.Health <= 0 or humanoid:GetState() == Enum.HumanoidStateType.Dead then return end

					local spawnTime = char:GetAttribute('SpawnTime')
					if not spawnTime or spawnTime == lastSpawnTime then return end
					lastSpawnTime = spawnTime

					if lplr.Team and lplr.Team ~= teams.Neutral then
						task.wait(respawnCooldown)
						if not AutoTeam.Enabled then return end
					end

					if not lplr.Team or lplr.Team == teams.Neutral then
						joinTeam()
					end
				end))

				joinTeam()
			end
		end,
		Tooltip = 'Automatically join a team when joining the server'
	})
	AutoOnDied = AutoTeam:CreateToggle({
		Name = 'OnDied',
		Default = false,
		Tooltip = 'Re-pick a team when you respawn'
	})
end)

--Utility/AutoToxic.lua
run(function()
	local AutoToxic
	local KXUser
	local KXSkip
	local FakeKXUser
	local FakeText
	local Presets = {}
	local cloned = {}
	local random = Random.new()
	local lines = {
		'prison life moment | kicked <obj>',
		'do you also want an antifling? | kicked <obj>',
		'i wonder why you got kicked | kicked <obj>'
	}
	local fakeMessages = {
		['Vanta V2'] = 'I use the script Vanta V2',
		['KX ADMIN'] = 'I use the script KX-ADMIN'
	}

	local function say(message)
		if textChatService.ChatVersion == Enum.ChatVersion.TextChatService then
			textChatService.ChatInputBarConfiguration.TargetTextChannel:SendAsync(message)
		else
			replicatedStorage.DefaultChatSystemChatEvents.SayMessageRequest:FireServer(message, 'All')
		end
	end

	local function sayKXUsers()
		task.wait(5)

		if not KXUser.Enabled then return end

		if #KXSkip.ListEnabled > 0 then
			for _, player in playersService:GetPlayers() do
				if table.find(KXSkip.ListEnabled, tostring(player.UserId)) then return end
			end
		end

		pcall(say, '.kxusers')
	end

	local function fakeKXUser(name, message)
		if name == lplr.DisplayName or name == lplr.Name then return end
		if not message:find('.kxusers', 1, true) then return end

		local text = fakeMessages[FakeText.Value]
		if not text then return end

		pcall(say, text)
	end

	local function sendMessage(obj)
		local name = (obj or ''):match('^%s*(.-)%s*$')
		if name == '' or name == lplr.DisplayName or name == lplr.Name then return end

		if not next(cloned) then
			cloned = table.clone(lines)
		end

		local message = table.remove(cloned, random:NextInteger(1, #cloned)):gsub('<obj>', name)

		if textChatService.ChatVersion == Enum.ChatVersion.TextChatService then
			local channel = textChatService.ChatInputBarConfiguration.TargetTextChannel

			if textChatService:CanUserChatAsync(lplr.UserId) then
				channel:SendAsync(message)
				channel:SendPresetAsync(Presets['So close'])
			else
				channel:SendPresetAsync(Presets['So close'])
			end
		else
			replicatedStorage.DefaultChatSystemChatEvents.SayMessageRequest:FireServer(message, 'All')
		end
	end

	local function connectFake()
		if textChatService.ChatVersion == Enum.ChatVersion.TextChatService then
			FakeKXUser:Clean(textChatService.MessageReceived:Connect(function(chatMessage)
				if chatMessage.Status == Enum.TextChatMessageStatus.InvalidTextChannelPermissions then return end

				local source = chatMessage.TextSource
				if not source then return end

				local player = playersService:GetPlayerByUserId(source.UserId)
				if not player then return end

				local message = chatMessage.Text

				pcall(function()
					if chatMessage.WasRewritten == true then
						message = '(rephrased) '..chatMessage.RewrittenText
					end
				end)

				fakeKXUser(player.Name, message)
			end))

			return
		end

		local events = replicatedStorage:FindFirstChild('DefaultChatSystemChatEvents')
		if not events then return end

		FakeKXUser:Clean(events.OnMessageDoneFiltering.OnClientEvent:Connect(function(data)
			if data and data.Message then
				task.wait(0.5)
				fakeKXUser(data.FromSpeaker, data.Message)
			end
		end))
	end

	AutoToxic = Vanta.Categories.Utility:CreateModule({
		Name = 'AutoToxic',
		Function = function(callback)
			if callback then
				task.spawn(sayKXUsers)

				AutoToxic:Clean(vapeEvents.CheaterKicked.Event:Connect(sendMessage))
			end
		end,
		Tooltip = 'Says a message after a cheater gets kicked with CheatDetector enabled.'
	})

	KXUser = AutoToxic:CreateToggle({
		Name = 'KXUser',
		Default = false,
		Function = function(callback)
			if KXSkip then
				KXSkip.Object.Visible = callback
			end
		end,
		Tooltip = 'auto check kx users'
	})

	KXSkip = AutoToxic:CreateTextList({
		Name = 'Skip userid',
		Darker = true,
		Visible = false,
		Tooltip = 'Stays quiet while any of these user ids is in the server'
	})

	KXSkip.Object.Visible = KXUser.Enabled

	FakeKXUser = AutoToxic:CreateToggle({
		Name = 'Fake KXUser',
		Default = true,
		Function = function(callback)
			if callback then
				pcall(connectFake)
			end
		end,
		Tooltip = 'Answers .kxusers with the text picked below'
	})

	FakeText = AutoToxic:CreateDropdown({
		Name = 'Fake Text',
		Darker = true,
		List = {'Vanta V2', 'KX ADMIN'},
		Tooltip = '.kxusers spoofing'
	})

	pcall(function()
		for _, group in textChatService:GetPresetsAsync().categoryGroups do
			for _, category in group.categories do
				for _, message in category.contents do
					Presets[message.text] = message.presetId
				end
			end
		end
	end)
end)

--Utility/ChatCommand.lua
run(function()
	local ChatCommand
	local targetColor = Color3.new(1, 0, 0)

	local options = {}
	local sharedConnections = {}

	local viewPlayer
	local followModule, followOldMove, followPlayer, followConnection

	local tpOffset = Vector3.new(0, 2, 0)


	local function argument(text)
		text = text and text:match('^%s*(.-)%s*$') or nil
		return text ~= '' and text or nil
	end

	local function getLocalHumanoid()
		local character = lplr.Character
		return character and character:FindFirstChildOfClass('Humanoid')
	end

	local function setListValue(list, value, enabled)
		if list and list.ListEnabled and enabled ~= (table.find(list.ListEnabled, value) ~= nil) then
			list:ChangeValue(value)
		end
	end

	local function clearListValues(list)
		local count = #list.List + #list.ListEnabled
		if count == 0 then return 0 end

		table.clear(list.List)
		table.clear(list.ListEnabled)
		list:ChangeValue()
		return count
	end

	local function search(list, lowered, filter)
		local partial, wildcardMatch
		local pattern

		if lowered:find('*', 1, true) then
			pattern = '^'..lowered:gsub('([%^%$%(%)%%%.%[%]%+%-%?])', '%%%1'):gsub('%*', '.*')..'$'
		end

		for _, entry in list do
			if filter and not filter(entry) then continue end

			local plr = entry.Player or entry
			local name, display = plr.Name:lower(), plr.DisplayName:lower()
			if name == lowered or display == lowered then
				return entry
			end

			if pattern and not wildcardMatch and (name:match(pattern) or display:match(pattern)) then
				wildcardMatch = entry
			end

			if not partial and (name:sub(1, #lowered) == lowered or display:sub(1, #lowered) == lowered) then
				partial = entry
			end
		end

		return wildcardMatch or partial
	end

	local function findEntity(prefix, includeDead)
		local text = argument(prefix)
		if not text then return end

		return search(entitylib.List, text:lower(), function(entity)
			return entity.Player and (includeDead or entity.Humanoid.Health > 0)
		end)
	end

	local function findPlayer(prefix, allowLeft)
		local entity = findEntity(prefix, true)
		if entity then
			return entity.Player
		end

		local text = allowLeft and argument(prefix)
		if not text then return end

		return search(playersService:GetPlayers(), text:lower())
	end

	local function restoreCamera()
		viewPlayer = nil

		local humanoid = getLocalHumanoid()
		if humanoid then
			gameCamera.CameraSubject = humanoid
			gameCamera.CameraType = Enum.CameraType.Custom
		end
	end

	local function stopFollow()
		if followConnection then
			followConnection:Disconnect()
			followConnection = nil
		end

		if followModule and followOldMove then
			followModule.moveFunction = followOldMove
		end

		followModule, followOldMove, followPlayer = nil, nil, nil
	end

	local function startFollow(player)
		stopFollow()

		local success, controls = pcall(require, lplr.PlayerScripts.PlayerModule)
		local module = success and controls and controls.controls
		if not (module and module.moveFunction) then
			notif('ChatCommand', 'Follow is not supported in this game.', 5, 'warning')
			return
		end

		followPlayer = player
		followModule = module
		followOldMove = module.moveFunction

		module.moveFunction = function(self, vec, face)
			local humanoid = getLocalHumanoid()
			if not humanoid or humanoid.Health <= 0 then
				return followOldMove(self, vec, face)
			end

			local target = followPlayer and entitylib.getEntity(followPlayer)
			local targetRoot = target and target.RootPart
			local root = entitylib.character and entitylib.character.RootPart
			if targetRoot and root then
				local direction = (targetRoot.Position - root.Position) * flatMask
				if direction.Magnitude > 1 then
					vec = direction.Unit
				end
			end

			return followOldMove(self, vec, face)
		end

		followConnection = runService.PreSimulation:Connect(function()
			local humanoid = getLocalHumanoid()
			if not humanoid or humanoid.Health <= 0 then
				stopFollow()
				return
			end

			if humanoid.Sit then
				humanoid.Sit = false
			end

			if not followPlayer or not followPlayer.Parent then
				stopFollow()
			end
		end)
	end

	local function enableModule(name)
		if not options[name].Enabled then return end

		local module = Vanta.Modules and Vanta.Modules[name]
		if module and not module.Enabled then
			module:Toggle()
		end
	end

	local function handleTP(args)
		if not options.PlayerTP.Enabled then return end

		local target = findEntity(args)
		local localRoot = entitylib.character and entitylib.character.RootPart
		if not target or not target.RootPart or not localRoot then
			notif('ChatCommand', 'No living player found.', 5, 'warning')
			return
		end

		localRoot.CFrame = target.RootPart.CFrame + tpOffset
	end

	local function handleFollow(args)
		if not options.PlayerFollow.Enabled then return end

		local player = findPlayer(args)
		if not player then
			notif('ChatCommand', 'No player found.', 5, 'warning')
			return
		end

		startFollow(player)
		if followPlayer then
			notif('ChatCommand', 'Following '..player.DisplayName..'.', 5)
		end
	end

	local function handleUnfollow()
		stopFollow()
		notif('ChatCommand', 'Stopped following.', 5)
	end

	local function handleView(args)
		if not options.PlayerView.Enabled then return end

		local player = findPlayer(args)
		local entity = player and entitylib.getEntity(player)
		if not entity then
			notif('ChatCommand', 'No player found.', 5, 'warning')
			return
		end

		viewPlayer = player
		gameCamera.CameraSubject = entity.Humanoid
	end

	local function changeWhitelist(args, remove)
		if not options.Whitelist.Enabled then return end

		local player = findPlayer(args, remove)
		if not player then
			notif('Whitelist', 'No player found.', 5, 'warning')
			return
		end

		setListValue(Vanta.Categories.Friends, player.Name, not remove)
		notif('Whitelist', player.DisplayName..' has been '..(remove and 'unwhitelisted.' or 'whitelisted.'), 5)
	end

	local function whitelistAdd(args)
		return changeWhitelist(args, false)
	end

	local function whitelistRemove(args)
		return changeWhitelist(args, true)
	end

	local function bulkWhitelistAdd(args)
		if not options.Whitelist.Enabled then return end

		local text = argument(args)
		if not text then
			notif('Whitelist', 'No display name given.', 5, 'warning')
			return
		end

		text = text:lower()

		if text:sub(-1) ~= '*' then
			text = text..'*'
		end

		local pattern = '^'..text:gsub('([%^%$%(%)%%%.%[%]%+%-%?])', '%%%1'):gsub('%*', '.*')..'$'

		local list = Vanta.Categories.Friends
		local count, changed = 0, false

		for _, plr in playersService:GetPlayers() do
			local name, display = plr.Name:lower(), plr.DisplayName:lower()

			if name:match(pattern) or display:match(pattern) then
				count = count + 1

				if not table.find(list.ListEnabled, plr.Name) then
					local index = table.find(list.List, plr.Name)

					if index then
						table.remove(list.List, index)
					else
						table.insert(list.List, plr.Name)
						table.insert(list.ListEnabled, plr.Name)
					end

					changed = true
				end
			end
		end

		if changed then
			list:ChangeValue()
		end

		if count == 0 then
			notif('Whitelist', 'No player matches '..argument(args)..'.', 5, 'warning')
			return
		end

		notif('Whitelist', count..' player'..(count == 1 and '' or 's')..' whitelisted.', 5)
	end

	local function changeTargets(args, remove)
		if not options.Blacklist.Enabled then return end

		args = argument(args)
		if not args then return end

		local list = Vanta.Categories.Targets
		if args:lower() == 'all' then
			local count = clearListValues(list)
			notif('Blacklist', count > 0 and 'Cleared '..count..' target'..(count == 1 and '' or 's') or 'No targets to clear.', 5)
			return
		end

		local player = findPlayer(args, remove)
		if not player then
			notif('Blacklist', 'No player found.', 5, 'warning')
			return
		end

		setListValue(list, player.Name, not remove)
		whitelist.customtags[player.Name] = not remove and {{text = 'Exploiter', color = targetColor}} or nil
		tempTargets[player.Name] = not remove and true or nil
		notif('Blacklist', player.DisplayName..' has been '..(remove and 'unblacklisted.' or 'blacklisted.'), 5)
	end

	local function targetAdd(args)
		return changeTargets(args, false)
	end

	local function targetRemove(args)
		return changeTargets(args, true)
	end

	local function changeCheater(args, remove)
		if not options.Cheater.Enabled then return end

		local module = Vanta.Modules and Vanta.Modules.CheaterDetector
		if not (module and module.AddCheater) then
			notif('ChatCommand', 'CheaterDetector is not available in this game.', 5, 'warning')
			return
		end

		if remove then
			module:RemoveCheater(args)
		else
			module:AddCheater(args)
		end
	end

	local function skidAdd(args)
		return changeCheater(args, false)
	end

	local function skidRemove(args)
		return changeCheater(args, true)
	end

	local function skidExclude(args)
		if not options.Cheater.Enabled then return end

		local module = Vanta.Modules and Vanta.Modules.CheaterDetector
		if not (module and module.ExcludeCheater) then
			notif('ChatCommand', 'CheaterDetector is not available in this game.', 5, 'warning')
			return
		end

		module:ExcludeCheater(args)
	end

	local function hopServer()
		enableModule('ServerHop')
	end

	local function rejoinServer()
		enableModule('Rejoin')
	end

	local function startFling(kickMode, args)
		if not options.Fling.Enabled then return end

		local module = Vanta.Modules and Vanta.Modules.FlingExploit
		local targetMode = module and module.Options.Mode
		local kickOption = module and module.Options.KickMode
		local list = module and module.Options.Targets
		if not (targetMode and kickOption and list) then
			notif('ChatCommand', 'FlingExploit is not available in this game.', 5, 'warning')
			return
		end

		local text = argument(args)
		if not text then
			notif('ChatCommand', 'Usage: .'..kickMode:lower()..' <plr/all>', 5, 'warning')
			return
		end

		local player
		if text:lower() ~= 'all' then
			player = findPlayer(text)
			if not player then
				notif('ChatCommand', 'No player found.', 5, 'warning')
				return
			end
		end

		local mode = player and 'Individual' or 'All'
		local changed = targetMode.Value ~= mode
		if changed then
			targetMode:SetValue(mode)
		end

		if kickOption.Value ~= kickMode then
			kickOption:SetValue(kickMode)
			changed = true
		end

		if player and (#list.List ~= 1 or list.List[1] ~= player.Name or #list.ListEnabled ~= 1 or list.ListEnabled[1] ~= player.Name) then
			table.clear(list.List)
			table.clear(list.ListEnabled)
			list:ChangeValue(player.Name)
			changed = true
		end

		if not module.Enabled then
			module:Toggle()
		elseif changed then
			module:Toggle()
			module:Toggle()
		end

		notif('ChatCommand', (kickMode == 'Forcekick' and 'Force-kicking ' or 'Flinging ')..(player and player.DisplayName or 'everyone')..'.', 5)
	end

	local teamAliases = {
		c = 'Criminals',
		criminals = 'Criminals',
		i = 'Inmates',
		inmates = 'Inmates',
		g = 'Guards',
		guards = 'Guards'
	}

	local function startFlingTeam(args)
		if not options.Fling.Enabled then return end

		local module = Vanta.Modules and Vanta.Modules.FlingExploit
		local targetMode = module and module.Options.Mode
		local kickOption = module and module.Options.KickMode
		local list = module and module.Options.Targets
		if not (targetMode and kickOption and list) then
			notif('ChatCommand', 'FlingExploit is not available in this game.', 5, 'warning')
			return
		end

		local text = argument(args)
		if not text then
			notif('ChatCommand', 'Usage: .flingteam <c/i/g>', 5, 'warning')
			return
		end

		local teamName = teamAliases[text:lower()]
		if not teamName then
			notif('ChatCommand', 'Unknown team '..text..', use c, i or g.', 5, 'warning')
			return
		end

		local names = {}
		for _, plr in playersService:GetPlayers() do
			if plr ~= lplr and plr.Team and plr.Team.Name == teamName then
				table.insert(names, plr.Name)
			end
		end

		if #names == 0 then
			notif('ChatCommand', 'No '..teamName..' in this server.', 5, 'warning')
			return
		end

		table.clear(list.List)
		table.clear(list.ListEnabled)

		for _, name in names do
			list:ChangeValue(name)
		end

		if targetMode.Value ~= 'Individual' then
			targetMode:SetValue('Individual')
		end

		if kickOption.Value ~= 'Fling' then
			kickOption:SetValue('Fling')
		end

		if module.Enabled then
			module:Toggle()
			module:Toggle()
		else
			module:Toggle()
		end

		notif('ChatCommand', 'Flinging '..#names..' '..teamName..'.', 5)
	end

	local function profileExists(name)
		local success, data = pcall(readfile, 'VantaV2/profiles/'..name..Vanta.Place..'.txt')
		return success and data ~= nil and data ~= ''
	end

	local function loadProfile(args)
		if not options.LoadProfile.Enabled then return end

		local profiles = Vanta.Categories.Profiles
		local text = argument(args)
		if not text then
			local names = {}
			for _, profile in profiles.List do
				if profile.Name ~= '' then
					table.insert(names, profile.Name)
				end
			end

			notif('ChatCommand', #names > 0 and 'Profiles: '..table.concat(names, ', ') or 'No profiles found.', 5)
			return
		end

		local lowered = text:lower()
		local name, partial
		for _, profile in profiles.List do
			local profileName = profile.Name:lower()
			if profileName == lowered then
				name = profile.Name
				break
			end

			if not partial and profileName:sub(1, #lowered) == lowered then
				partial = profile.Name
			end
		end

		name = name or partial or (profileExists(text) and text or nil)
		if not name then
			notif('ChatCommand', 'No profile found.', 5, 'warning')
			return
		end

		if name == Vanta.Profile then
			notif('ChatCommand', name..' is already loaded.', 5)
			return
		end

		if not profileExists(name) then
			notif('ChatCommand', 'The '..name..' profile is empty.', 5, 'warning')
			return
		end

		if not profiles:GetValue(name) then
			profiles:ChangeValue(name)
		end

		Vanta:Save(name)
		Vanta:Load(true)
		profiles:ChangeValue()
	end

	local commands = {
		tp = handleTP,
		follow = handleFollow,
		unfollow = handleUnfollow,
		view = handleView,
		unview = restoreCamera,

		wl = whitelistAdd,
		whitelist = whitelistAdd,
		unwl = whitelistRemove,
		unwhitelist = whitelistRemove,
		bulkwl = bulkWhitelistAdd,
		bulkwhitelist = bulkWhitelistAdd,

		target = targetAdd,
		blacklist = targetAdd,
		untarget = targetRemove,
		unblacklist = targetRemove,

		addskid = skidAdd,
		delskid = skidRemove,
		excludeskid = skidExclude,
		antiskid = skidExclude,

		hop = hopServer,
		serverhop = hopServer,
		rj = rejoinServer,
		rejoin = rejoinServer,

		kick = function(args) startFling('Fling', args) end,
		fling = function(args) startFling('Fling', args) end,
		fkick = function(args) startFling('Forcekick', args) end,
		flingteam = startFlingTeam,

		lp = loadProfile,
		loadprofile = loadProfile,

	}

	local toggles = {
		{Name = 'ShareCommands', Default = false, Tooltip = 'Allows whitelisted users to directly access chat commands.'},
		{Name = 'PlayerTP', Tooltip = '.tp <plr>'},
		{Name = 'PlayerFollow', Tooltip = '.follow <plr>\n.unfollow', Function = function(callback)
			if not callback then stopFollow() end
		end},
		{Name = 'PlayerView', Tooltip = '.view <plr>\n.unview', Function = function(callback)
			if not callback then restoreCamera() end
		end},
		{Name = 'Rejoin', Tooltip = '.rj\n.rejoin'},
		{Name = 'ServerHop', Tooltip = '.hop\n.serverhop'},
		{Name = 'Fling', Tooltip = '.kick/.fling <plr/all> flings the target with a vehicle seat\n.fkick <plr/all> force-kicks the target out of the map\n.flingteam <c/i/g> flings every criminal, inmate or guard'},
		{Name = 'LoadProfile', Tooltip = '.lp/.loadprofile <name>\n.lp lists every profile'},
		{Name = 'Whitelist', Tooltip = '.wl/.whitelist <plr>\n.unwl/.unwhitelist <plr>\n.bulkwl/.bulkwhitelist <name> whitelists everyone matching the name, name* matches any prefix'},
		{Name = 'Blacklist', Tooltip = '.target/.blacklist <plr>\n.untarget/.unblacklist <plr>\n.untarget all/.target all clears every target'},
		{Name = 'Cheater', Tooltip = '.addskid <plr> <reason>\n.delskid <plr>\n.excludeskid/.antiskid <plr>'}
	}

	local function canShare(plr)
		local success, level = pcall(whitelist.get, whitelist, plr)
		if success and type(level) == 'number' and level > 0 then
			return false
		end

		return options.ShareCommands.Enabled and table.find(Vanta.Categories.Friends.ListEnabled, plr.Name) ~= nil
	end

	local onChatted

	local function trackPlayer(plr)
		if plr == lplr or sharedConnections[plr] then return end

		sharedConnections[plr] = plr.Chatted:Connect(function(message)
			onChatted(message, plr)
		end)
	end

	local function untrackPlayer(plr)
		local connection = sharedConnections[plr]
		if not connection then return end

		connection:Disconnect()
		sharedConnections[plr] = nil
	end

	onChatted = function(message, plr)
		message = argument(message)
		if not message then return end

		local prefix = message:sub(1, 1)
		if prefix ~= '.' and prefix ~= ';' then return end
		if plr and not canShare(plr) then return end

		local command, args = message:sub(2):match('^(%S+)%s*(.*)$')
		command = command and command:lower()
		if not command then return end

		local handler = commands[command]
		if not handler then return false end

		handler(args ~= '' and args or nil)
		return true
	end

	ChatCommand = Vanta.Categories.Utility:CreateModule({
		Name = 'ChatCommand',
		Function = function(callback)
			if callback then
				ChatCommand:Clean(restoreCamera)
				ChatCommand:Clean(stopFollow)
				ChatCommand:Clean(playersService.PlayerRemoving:Connect(function(plr)
					untrackPlayer(plr)

					if plr == viewPlayer then
						restoreCamera()
					end

					if plr == followPlayer then
						stopFollow()
					end
				end))
				ChatCommand:Clean(entitylib.Events.EntityAdded:Connect(function(entity)
					if entity.Player and entity.Player == viewPlayer then
						gameCamera.CameraSubject = entity.Humanoid
					end
				end))

				for _, plr in playersService:GetPlayers() do
					trackPlayer(plr)
				end

				ChatCommand:Clean(playersService.PlayerAdded:Connect(trackPlayer))
				ChatCommand:Clean(function()
					for _, connection in sharedConnections do
						connection:Disconnect()
					end

					table.clear(sharedConnections)
				end)
				ChatCommand:Clean(lplr.Chatted:Connect(onChatted))
			end
		end,
		Tooltip = 'Chat commands, every command is a toggleable option'
	})

	local CommandBox
	CommandBox = ChatCommand:CreateTextBox({
		Name = 'Command',
		Placeholder = 'Type a command (.tp player)',
		Tooltip = 'Runs a chat command without opening the chat. Press Enter to execute.\nThe leading dot is optional.',
		Function = function(enter)
			if not enter then return end

			local command = argument(CommandBox.Value)
			command = command and argument((command:gsub('^[%.;]', '')))
			if not command then return end

			if onChatted('.'..command) then
				CommandBox:SetValue('')
			end
		end
	})

	for _, toggle in toggles do
		options[toggle.Name] = ChatCommand:CreateToggle({
			Name = toggle.Name,
			Tooltip = toggle.Tooltip,
			Default = toggle.Default ~= false,
			Function = toggle.Function
		})
	end
end)

--Utility/CheatDetector.lua
run(function()
	local CheatDetector
	local AddTarget
	local Teleport
	local PingLimit
	local positions = {}
	local overlap = OverlapParams.new()
	overlap.CollisionGroup = 'Players'
	overlap.FilterDescendantsInstances = {workspace.CarContainer, workspace.Doors}
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	local carOverlap = OverlapParams.new()
	carOverlap.FilterDescendantsInstances = {workspace.CarContainer}
	carOverlap.FilterType = Enum.RaycastFilterType.Include
	carOverlap.MaxParts = 1

	local stats = cloneref(game:GetService('Stats'))
	local pingItem = stats.Network.ServerStatsItem['Data Ping']

	local function isWhitelisted(plr)
		return select(1, whitelist:get(plr)) ~= 0
			or table.find(Vanta.Categories.Friends.ListEnabled, plr.Name) ~= nil
	end

	local function isExcluded(plr)
		local module = Vanta.Modules and Vanta.Modules.CheaterDetector
		if not (module and module.IsExcluded) then return false end
		return module:IsExcluded(plr)
	end

	local function isIgnored(plr)
		return isWhitelisted(plr) or isExcluded(plr)
	end

	local pingValue, pingTime = 0, 0
	local function getPing()
		local now = os.clock()
		if now - pingTime < 1 then
			return pingValue
		end

		pingTime = now
		local success, value = pcall(pingItem.GetValue, pingItem)
		pingValue = success and tonumber(value) or 0
		return pingValue
	end

	local whiteliststates = {
		[Enum.HumanoidStateType.Running] = true,
		[Enum.HumanoidStateType.Jumping] = true,
		[Enum.HumanoidStateType.Freefall] = true,
		[Enum.HumanoidStateType.Landed] = true,
		[Enum.HumanoidStateType.FallingDown] = true,
		[Enum.HumanoidStateType.GettingUp] = true,
		[Enum.HumanoidStateType.Climbing] = true,
		[Enum.HumanoidStateType.Seated] = true,
		[Enum.HumanoidStateType.Ragdoll] = true,
		[Enum.HumanoidStateType.Dead] = true,
		[Enum.HumanoidStateType.None] = true
	}

	CheatDetector = Vanta.Categories.Utility:CreateModule({
		Name = 'CheatDetector',
		Function = function(callback)
			if callback then
				CheatDetector:Clean(vapeEvents.CheatFlagged.Event:Connect(function(plr, flagType)
					if isIgnored(plr) then return end

					notif('CheatDetector', 'This player may be cheating! ('..flagType..'): '..plr.Name, 15, 'warning')
					if AddTarget.Enabled then
						tempTargets[plr.Name] = true
					end

					local entity = entitylib.getEntity(plr)
					if entity then
						entitylib.Events.EntityUpdated:Fire(entity)
						if AddTarget.Enabled then
							entity.Target = true
						end
					end
				end))

				CheatDetector:Clean(entitylib.Events.EntityRemoved:Connect(function(entity)
					positions[entity] = nil
				end))

				repeat
					local clock = os.clock()
					local movement = getPing() <= PingLimit.Value

					for _, entity in entitylib.List do
						local player = entity.Player
						if entity.Health > 0 and player and not isIgnored(player) and not Cheats.Flagged[player.UserId] then
							local root = entity.RootPart
							local humanoid = entity.Humanoid
							local playerPos = root.Position

							local state = humanoid:GetState()
							if not whiteliststates[state] then
								Cheats:Flag(player, 'invalid state '..state.Name, 1)
							end

							if not humanoid.SeatPart then
								local last = positions[entity]

								if movement then
									local clearPath = #workspace:GetPartBoundsInRadius(playerPos, 30, carOverlap) <= 0
									if not checkPoint(entity.Head.Position, overlap) then
										Cheats:Flag(player, 'phase/noclip', 20)
									end

									local velo = root.AssemblyLinearVelocity
									if (velo * flatMask).Magnitude > 26 and clearPath then
										Cheats:Flag(player, 'speed', 20)
									end

									if last and Teleport.Enabled and ((playerPos - last[1]) * flatMask).Magnitude > 50 and clearPath then
										if player.Team ~= teams.Inmates or (clock - entity.SpawnTime) > 0.1 then
											Cheats:Flag(player, 'teleport', 1)
										end
									end

									if velo.Y > 50 then
										Cheats:Flag(player, 'highjump', 20)
									end
								end

								if not last or (clock - last[2]) > 0.2 then
									positions[entity] = {playerPos, clock}
								end
							else
								positions[entity] = {playerPos, clock}
							end
						end
					end

					task.wait(0.05)
				until not CheatDetector.Enabled
			else
				table.clear(positions)
				Cheats:Clear()
			end
		end,
		Tooltip = 'Sends alerts for any possible cheaters.'
	})
	AddTarget = CheatDetector:CreateToggle({
		Name = 'Temporary Target',
		Tooltip = 'Add temporary combat module priority for cheaters.',
		Default = true
	})
	Teleport = CheatDetector:CreateToggle({
		Name = 'Teleport',
		Tooltip = 'Detect people teleporting (EXPERIMENTAL)',
		Default = true
	})
	PingLimit = CheatDetector:CreateSlider({
		Name = 'Ping Limit',
		Min = 100,
		Max = 500,
		Default = 100,
		Suffix = 'ms',
		Tooltip = 'Stops the movement checks (speed, teleport, highjump, noclip) while your ping is over this, high ping makes them flag innocent players.\nHumanoid state and invalid animation detection keep running.'
	})
end)

--Utility/CheaterDetector.lua
run(function()
	local CheaterDetector
	local webhookUrl
	local jsonEncode, jsonDecode = httpService.JSONEncode, httpService.JSONDecode
	local osDate, osTime = os.date, os.time
	local dbVersion = 4
	local cheaterOptions = {}
	local cheaterFolder = 'VantaV2/cheaters/'..Vanta.Place
	local filePath = cheaterFolder..'/cheaters.json'
	local backupPath = cheaterFolder..'/cheaters.json.bak'
	local brokenPath = cheaterFolder..'/cheaters.json.broken'
	local Cheaters = {
		Version = dbVersion,
		Names = {},
		Users = {},
		Excluded = {
			Users = {},
			Names = {}
		},
		Count = 0
	}
	local tagColor = Color3.new(1, 0, 0)

	local function setMovementOptionsVisible(visible)
		local teleports = cheaterOptions.Teleports
		local speed = cheaterOptions.Speed
		if teleports then teleports.Object.Visible = visible end
		if speed then speed.Object.Visible = visible end
	end

	local function countCheaters(names, users)
		local count = 0
		for _ in names do count = count + 1 end
		for _ in users do count = count + 1 end
		return count
	end

	local function trimText(text)
		return text and text:match('^%s*(.-)%s*$') or nil
	end

	local function isWhitelisted(plr)
		return select(1, whitelist:get(plr)) ~= 0
			or table.find(Vanta.Categories.Friends.ListEnabled, plr.Name) ~= nil
	end

	local function isExcluded(plr)
		return Cheaters.Excluded.Users[tostring(plr.UserId)] ~= nil
			or Cheaters.Excluded.Names[plr.Name:lower()] ~= nil
			or Cheaters.Excluded.Names[plr.DisplayName:lower()] ~= nil
	end

	local function notify(text, duration, type)
		notif('CheaterDetector', text, duration, type)
	end

	local function saveCheaters()
		Cheaters.Count = countCheaters(Cheaters.Names, Cheaters.Users)

		local encoded, content = pcall(jsonEncode, httpService, Cheaters)
		if not encoded then
			return notify('Failed to encode: '..tostring(content), 15, 'warning')
		end

		local written, err = pcall(writefile, filePath, content)
		if not written then
			return notify('Failed to write '..filePath..' ('..tostring(err)..')', 15, 'warning')
		end

		pcall(writefile, backupPath, content)
	end

	local function readDatabase(path)
		if not isfile(path) then return end

		local read, content = pcall(readfile, path)
		if not read or type(content) ~= 'string' then return end

		local decoded, data = pcall(jsonDecode, httpService, content)
		if not decoded or type(data) ~= 'table' then
			return nil, content
		end

		return data, content
	end

	local function loadCheaters()
		local data, content = readDatabase(filePath)
		local restored = false

		if not data then
			if content then
				pcall(writefile, brokenPath, content)
				notify('Cheater database is unreadable, a copy was kept at '..brokenPath, 15, 'warning')
			end

			data = readDatabase(backupPath)
			if data then
				restored = true
				notify('Restored the cheater database from backup.', 15, 'warning')
			end
		end

		if not data then return saveCheaters() end

		local version = type(data.Version) == 'number' and data.Version or 1
		local upgraded = false

		if version > dbVersion then
			Cheaters.Version = version
			notify('Cheater database is newer (v'..version..') than this script (v'..dbVersion..'), using it as is.', 15, 'warning')
		else
			if version < dbVersion then
				data.Version = dbVersion
				upgraded = true
			end

			Cheaters.Version = data.Version
		end

		Cheaters.Names = type(data.Names) == 'table' and data.Names or {}
		Cheaters.Users = type(data.Users) == 'table' and data.Users or {}

		local excluded = type(data.Excluded) == 'table' and data.Excluded or {}
		Cheaters.Excluded = {
			Users = type(excluded.Users) == 'table' and excluded.Users or {},
			Names = type(excluded.Names) == 'table' and excluded.Names or {}
		}

		Cheaters.Count = countCheaters(Cheaters.Names, Cheaters.Users)

		if upgraded then
			saveCheaters()
			notify('Upgraded cheater database to v'..dbVersion..'.', 10)
		elseif restored then
			saveCheaters()
		elseif content and not isfile(backupPath) then
			pcall(writefile, backupPath, content)
		end
	end

	local function tagCheater(plr, reason, alert)
		whitelist.customtags[plr.Name] = reason and {{text = 'Exploiter', color = tagColor}} or nil
		tempTargets[plr.Name] = reason and true or nil

		if reason and alert and cheaterOptions.Notifications.Enabled then
			notify('Cheater Detected ('..reason..'): '..plr.DisplayName, 60, 'alert')
		end
	end

	local function getCheaterReason(plr)
		if isExcluded(plr) then return end

		local user = Cheaters.Users[tostring(plr.UserId)]
		if user then
			return user.Reason or 'known cheater'
		end

		return Cheaters.Names[plr.Name:lower()] or Cheaters.Names[plr.DisplayName:lower()]
	end

	local function matchesNamePattern(value, pattern)
		value, pattern = value:lower(), pattern:lower()
		if not pattern:find('*', 1, true) then
			return value == pattern
		end

		return value:match('^'..pattern:gsub('([%^%$%(%)%%%.%[%]%+%-%?])', '%%%1'):gsub('%*', '.*')..'$') ~= nil
	end

	local function clearExclusion(plr, name)
		local cleared = false

		if not plr then
			local lowered = name:lower()

			if Cheaters.Excluded.Names[lowered] then
				Cheaters.Excluded.Names[lowered] = nil
				cleared = true
			end

			local matchedId, matchCount
			for userId, entry in Cheaters.Excluded.Users do
				if type(entry) == 'table'
					and ((type(entry.Name) == 'string' and entry.Name:lower() == lowered)
						or (type(entry.DisplayName) == 'string' and entry.DisplayName:lower() == lowered)) then
					matchedId = userId
					matchCount = (matchCount or 0) + 1
				end
			end

			if matchCount == 1 then
				Cheaters.Excluded.Users[matchedId] = nil
				cleared = true
			end

			return cleared
		end

		local userId = tostring(plr.UserId)
		if Cheaters.Excluded.Users[userId] then
			Cheaters.Excluded.Users[userId] = nil
			cleared = true
		end

		local username, displayName = plr.Name:lower(), plr.DisplayName:lower()
		if Cheaters.Excluded.Names[username] then
			Cheaters.Excluded.Names[username] = nil
			cleared = true
		end

		if Cheaters.Excluded.Names[displayName] then
			Cheaters.Excluded.Names[displayName] = nil
			cleared = true
		end

		return cleared
	end

	local function splitCheaterText(text)
		local words = {}
		for word in text:gmatch('%S+') do
			words[#words + 1] = word
		end

		if #words == 0 then return end

		local entries, exact = {}, {}
		for _, plr in playersService:GetPlayers() do
			local username, displayName = plr.Name:lower(), plr.DisplayName:lower()
			entries[#entries + 1] = {plr, username, displayName}
			exact[username] = exact[username] or plr
			exact[displayName] = exact[displayName] or plr
		end

		for i = #words, 1, -1 do
			local name = table.concat(words, ' ', 1, i)
			local lowered = name:lower()
			local hit = exact[lowered]

			if hit then
				return hit, table.concat(words, ' ', i + 1), name
			end

			local wildcard = lowered:find('*', 1, true) ~= nil
			local partial, wildcardMatches

			for _, entry in entries do
				if wildcard and (matchesNamePattern(entry[2], lowered) or matchesNamePattern(entry[3], lowered)) then
					wildcardMatches = wildcardMatches or {}
					wildcardMatches[#wildcardMatches + 1] = entry[1]
				end

				if not partial and (entry[2]:sub(1, #lowered) == lowered or entry[3]:sub(1, #lowered) == lowered) then
					partial = entry[1]
				end
			end

			if wildcardMatches then
				return wildcardMatches[1], table.concat(words, ' ', i + 1), name, wildcardMatches
			end

			if partial then
				return partial, table.concat(words, ' ', i + 1), name
			end
		end

		if text:find('*', 1, true) then
			return nil, nil, text, {}
		end

		return nil, table.concat(words, ' ', 2), words[1]
	end

	local function sendWebhookLog(plr, name, reason, removed, previous)
		if not cheaterOptions.Webhook.Enabled then return end

		if not webhook then
			return notify('Webhook library is missing, cannot post the update.', 10, 'warning')
		end

		local url = trimText(webhookUrl and webhookUrl.Value)
		if not url or url == '' then
			return notify('Webhook is on but no url is set.', 10, 'warning')
		end

		local fields = {}

		if removed then
			fields[1] = {name = 'Status', value = 'Removed from the cheater list'}
			fields[2] = {name = 'Reason Was', value = previous or 'unknown'}
		else
			fields[1] = {name = '⚠️ Reason', value = '`'..(reason or 'manually added')..'`'}
		end

		fields[#fields + 1] = {name = 'Added By', value = lplr.Name, inline = true}
		fields[#fields + 1] = {name = 'Logged Date', value = osDate('%m/%d/%Y %H:%M:%S'), inline = true}

		task.spawn(function()
			local sent, err = webhook.sendEmbed(url, {
				title = removed and '✅ Cheater Removed / Unflagged' or '🚨 Detected Skid Target',
				description = 'User: '..(plr and plr.DisplayName or name)..' (@'..(plr and plr.Name or name)..')\nID: '..(plr and tostring(plr.UserId) or 'unknown'),
				color = removed and webhook.colors.green or webhook.colors.red,
				footer = {text = 'Webhook via Vanta V2'},
				fields = fields
			}, 'Vanta CheaterDetector')

			if not sent then
				notify('Webhook failed: '..tostring(err), 10, 'warning')
			end
		end)
	end

	local function editCheater(text, reason, remove)
		text = trimText(text)
		if not text or text == '' then
			return notify('No player given.', 8, 'warning')
		end

		local plr, rest, name, wildcardMatches = splitCheaterText(text)

		if wildcardMatches then
			local count = #wildcardMatches

			if count == 0 and not remove then
				return notify('No online players match that pattern.', 8, 'warning')
			end

			if count > 1 then
				if remove then
					local removed = 0
					for _, matched in wildcardMatches do
						if getCheaterReason(matched) ~= nil then
							editCheater(matched.Name, nil, true)
							removed = removed + 1
						end
					end

					if removed == 0 then
						return notify('No matching players are on the cheater list.', 8, 'warning')
					end

					return
				end

				local addReason = trimText(reason) or (rest and rest ~= '' and rest) or 'manually added'
				for _, matched in wildcardMatches do
					editCheater(matched.Name, addReason, false)
				end
				return
			end
		end

		local onlineReason = plr and getCheaterReason(plr)

		if remove and plr and not onlineReason then
			plr = nil
		end

		local storedUserId, storedUser

		if not plr then
			local matches = {}

			for userId, user in Cheaters.Users do
				if type(user) == 'table'
					and ((type(user.Name) == 'string' and matchesNamePattern(user.Name, name))
						or (type(user.DisplayName) == 'string' and matchesNamePattern(user.DisplayName, name))) then
					matches[#matches + 1] = {Id = tostring(userId), User = user}
				end
			end

			for storedName in Cheaters.Names do
				if matchesNamePattern(storedName, name) then
					matches[#matches + 1] = {Name = storedName}
				end
			end

			if remove and #matches > 1 then
				return notify('Pattern matches multiple cheater entries. Use a more specific name.', 10, 'warning')
			end

			local match = matches[1]
			storedUserId, storedUser = match and match.Id, match and match.User
			name = match and match.Name or (storedUser and (storedUser.Name or storedUser.DisplayName)) or name
		end

		local lowered = name:lower()
		local nameReason = not storedUserId and Cheaters.Names[lowered]
		local existing = onlineReason or (storedUser and (storedUser.Reason or 'known cheater')) or nameReason

		if not remove then
			local cleared = clearExclusion(plr, name)
			if cleared and existing then
				saveCheaters()
			end
		end

		if not remove and existing then
			return notify((plr and plr.DisplayName or name)..' is already on the cheater list ('..existing..'), not added again.', 10, 'warning')
		end

		if remove and not (onlineReason ~= nil or storedUser ~= nil or nameReason ~= nil) then
			return notify((plr and plr.DisplayName or name)..' is not on the cheater list.', 8, 'warning')
		end

		if remove then
			reason = nil
		else
			local given = trimText(reason)
			reason = (given and given ~= '' and given) or (rest and rest ~= '' and rest) or 'manually added'
		end

		if plr then
			Cheaters.Users[tostring(plr.UserId)] = not remove and {
				Name = plr.Name,
				DisplayName = plr.DisplayName,
				Reason = reason,
				Time = osTime()
			} or nil
			Cheaters.Names[plr.Name:lower()] = nil
			Cheaters.Names[plr.DisplayName:lower()] = nil
			tagCheater(plr, reason)
		elseif storedUserId then
			Cheaters.Users[storedUserId] = nil
		elseif remove then
			Cheaters.Names[lowered] = nil
		else
			Cheaters.Names[lowered] = reason
		end

		saveCheaters()
		sendWebhookLog(plr, name, reason, remove, existing)
		notify((plr and plr.DisplayName or name)..(remove and ' removed from the cheater list.' or ' added to the cheater list. ('..reason..')'), 10)
	end

	local function excludeCheater(text)
		text = trimText(text)
		if not text or text == '' then
			return notify('No player given.', 8, 'warning')
		end

		local plr, _, name, wildcardMatches = splitCheaterText(text)

		if wildcardMatches then
			if #wildcardMatches == 0 then
				return notify('No online players match that pattern.', 8, 'warning')
			end

			for _, matched in wildcardMatches do
				excludeCheater(matched.Name)
			end
			return
		end

		local storedUserId

		if not plr then
			for userId, user in Cheaters.Users do
				if type(user) == 'table'
					and ((type(user.Name) == 'string' and matchesNamePattern(user.Name, name))
						or (type(user.DisplayName) == 'string' and matchesNamePattern(user.DisplayName, name))) then
					storedUserId = tostring(userId)
					break
				end
			end
		end

		if plr then
			local userId = tostring(plr.UserId)
			Cheaters.Excluded.Users[userId] = {
				Name = plr.Name,
				DisplayName = plr.DisplayName
			}
			Cheaters.Users[userId] = nil
			Cheaters.Names[plr.Name:lower()] = nil
			Cheaters.Names[plr.DisplayName:lower()] = nil
			Cheats.Flagged[plr.UserId] = nil
			Cheats.FlaggedInfo[plr.UserId] = nil
			Cheats.Flags[plr.UserId] = nil
			tagCheater(plr)

			local entity = entitylib.getEntity(plr)
			if entity then
				entity.Target = nil
			end
		elseif storedUserId then
			local user = Cheaters.Users[storedUserId]
			local username = type(user.Name) == 'string' and user.Name or nil
			local displayName = type(user.DisplayName) == 'string' and user.DisplayName or nil
			Cheaters.Excluded.Users[storedUserId] = {
				Name = username,
				DisplayName = displayName
			}
			Cheaters.Users[storedUserId] = nil

			local storedId = tonumber(storedUserId)
			if storedId then
				Cheats.Flagged[storedId] = nil
				Cheats.FlaggedInfo[storedId] = nil
				Cheats.Flags[storedId] = nil
			end

			if username then
				Cheaters.Names[username:lower()] = nil
				whitelist.customtags[username] = nil
				tempTargets[username] = nil
			end

			if displayName then
				Cheaters.Names[displayName:lower()] = nil
			end
		else
			local lowered = name:lower()
			Cheaters.Excluded.Names[lowered] = true
			Cheaters.Names[lowered] = nil
			whitelist.customtags[name] = nil
			tempTargets[name] = nil
		end

		saveCheaters()
		notify((plr and plr.DisplayName or name)..' will no longer be flagged as a cheater.', 10)
	end

	local function playerAdded(plr)
		if plr == lplr or isWhitelisted(plr) or isExcluded(plr) then return end

		local reason = getCheaterReason(plr)
		if reason then
			tagCheater(plr, reason, true)
		end
	end

	local function playerRemoving(plr)
		if plr == lplr then return end

		for _, other in playersService:GetPlayers() do
			if other ~= plr and (other.Name == plr.Name or other.DisplayName == plr.DisplayName) then return end
		end

		if not whitelist.customtags[plr.Name] and not tempTargets[plr.Name] then return end

		local reason = getCheaterReason(plr)

		whitelist.customtags[plr.Name] = nil
		tempTargets[plr.Name] = nil

		if reason and cheaterOptions.Notifications.Enabled then
			notify('Logged cheater left: '..plr.DisplayName..' ('..reason..')', 15)
		end
	end

	local function autoAddCheater(plr, flagType)
		if not cheaterOptions.AutomaticAdd.Enabled then return end
		if flagType ~= 'invalid animation' and flagType:sub(1, 13) ~= 'invalid state'
			and not (flagType == 'teleport' and cheaterOptions.Teleports.Enabled)
			and not (flagType == 'speed' and cheaterOptions.Speed.Enabled) then return end
		if plr == lplr or isWhitelisted(plr) or isExcluded(plr) or getCheaterReason(plr) then return end

		if cheaterOptions.KXAutoAdd.Value == 'KX compatible' then
			local message = '.addskid '..plr.DisplayName..' exploits/'..flagType..'(vantaautoaddskid)'
			local sent, err = pcall(function()
				if textChatService.ChatVersion == Enum.ChatVersion.TextChatService then
					local channel = textChatService.ChatInputBarConfiguration.TargetTextChannel
					if not channel or not textChatService:CanUserChatAsync(lplr.UserId) then
						error('Chat is unavailable.')
					end
					channel:SendAsync(message)
				else
					replicatedStorage.DefaultChatSystemChatEvents.SayMessageRequest:FireServer(message, 'All')
				end
			end)
			if not sent then
				notify('KX-compatible chat add failed: '..tostring(err), 10, 'warning')
			end
			return
		end

		CheaterDetector:AddCheater(plr.Name, 'exploits/'..flagType)
	end

	if not isfolder(cheaterFolder) then
		makefolder(cheaterFolder)
	end

	loadCheaters()

	CheaterDetector = Vanta.Categories.Utility:CreateModule({
		Name = 'CheaterDetector',
		Function = function(callback)
			if callback then
				CheaterDetector:Clean(playersService.PlayerAdded:Connect(playerAdded))
				CheaterDetector:Clean(playersService.PlayerRemoving:Connect(playerRemoving))
				CheaterDetector:Clean(vapeEvents.CheatFlagged.Event:Connect(autoAddCheater))

				setMovementOptionsVisible(cheaterOptions.AutomaticAdd.Enabled)

				for _, v in playersService:GetPlayers() do
					playerAdded(v)
				end
			end
		end,
		Tooltip = 'Detects people with history of cheating\nCheaters are stored in '..filePath
	})

	function CheaterDetector:AddCheater(text, reason)
		editCheater(text, reason)
	end

	function CheaterDetector:RemoveCheater(text)
		editCheater(text, nil, true)
	end

	function CheaterDetector:ExcludeCheater(text)
		excludeCheater(text)
	end

	function CheaterDetector:IsExcluded(plr)
		return isExcluded(plr)
	end

	cheaterOptions.Notifications = CheaterDetector:CreateToggle({
		Name = 'Notifications',
		Default = true,
		Tooltip = 'Notifies you when a known cheater joins'
	})

	cheaterOptions.AutomaticAdd = CheaterDetector:CreateToggle({
		Name = 'Automatic Add',
		Default = false,
		Function = function(callback)
			setMovementOptionsVisible(callback)
		end,
		Tooltip = 'Adds a player to the cheater list when CheatDetector flags an invalid humanoid state or an invalid animation; the two options below add the movement flags as well.\nThe reason is logged as exploits/<flag>.'
	})

	cheaterOptions.KXAutoAdd = CheaterDetector:CreateDropdown({
		Name = 'AutoAddMode',
		List = {'Vanta only', 'KX compatible'},
		Tooltip = 'KX compatible sends the .addskid command in public chat.'
	})

	cheaterOptions.Teleports = CheaterDetector:CreateToggle({
		Name = 'Teleports',
		Default = false,
		Visible = false,
		Darker = true,
		Tooltip = 'Also add players flagged for teleporting'
	})

	cheaterOptions.Speed = CheaterDetector:CreateToggle({
		Name = 'Speed',
		Default = false,
		Visible = false,
		Darker = true,
		Tooltip = 'Also add players flagged for speeding'
	})

	cheaterOptions.Webhook = CheaterDetector:CreateToggle({
		Name = 'Webhook',
		Default = false,
		Tooltip = 'Posts every added or removed cheater to a discord webhook',
		Function = function(callback)
			if webhookUrl then
				webhookUrl.Object.Visible = callback
			end
		end
	})

	webhookUrl = CheaterDetector:CreateTextBox({
		Name = 'Webhook URL',
		Placeholder = 'https://discord.com/api/webhooks/...',
		Visible = false,
		Darker = true,
		Tooltip = 'Discord webhook url the cheater changes get posted to'
	})

	CheaterDetector:CreateButton({
		Name = 'Clear cheater list',
		Tooltip = 'Removes every locally stored cheater',
		Function = function()
			for _, plr in playersService:GetPlayers() do
				tagCheater(plr)
			end

			table.clear(Cheaters.Names)
			table.clear(Cheaters.Users)
			saveCheaters()
			notify('Cleared the cheater list.', 10)
		end
	})
end)

--World/AntiFling.lua
run(function()
	local AntiFling
	local modified = {}

	local function LocalAdded(entity)
		for _, prompt in workspace.CarContainer:QueryDescendants('ProximityPrompt') do
			prompt.Enabled = not entity.Humanoid.SeatPart and not prompt.Parent.Occupant
		end

		AntiFling:Clean(entity.Humanoid:GetPropertyChangedSignal('SeatPart'):Connect(function()
			for _, prompt in workspace.CarContainer:QueryDescendants('ProximityPrompt') do
				prompt.Enabled = not entity.Humanoid.SeatPart and not prompt.Parent.Occupant
			end
		end))
	end

	local function Modify(part)
		if part:IsA('BasePart') and part.CollisionGroup ~= 'Wheels' then
			if not modified[part] then
				modified[part] = {part.CanCollide, part.CanQuery}
			end

			if (part:IsA('Seat') or part:IsA('VehicleSeat')) and part.Name == part.ClassName then
				local connection
				local prox = Instance.new('ProximityPrompt')
				prox.ActionText = 'Enter'
				prox.Enabled = not part.Occupant
				prox.MaxActivationDistance = 10
				prox.RequiresLineOfSight = false
				prox.Parent = part

				prox.Triggered:Connect(function()
					if entitylib.isAlive then
						part:Sit(entitylib.character.Humanoid)
					end
				end)

				prox.Destroying:Connect(function()
					connection:Disconnect()
				end)

				connection = part:GetPropertyChangedSignal('Occupant'):Connect(function()
					prox.Enabled = not part.Occupant
				end)
			end

			part.CanCollide = false
			part.CanTouch = false
		end
	end

	AntiFling = Vanta.Categories.World:CreateModule({
		Name = 'AntiFling',
		Function = function(callback)
			if callback then
				AntiFling:Clean(workspace.CarContainer.DescendantAdded:Connect(Modify))
				AntiFling:Clean(entitylib.Events.LocalAdded:Connect(LocalAdded))

				for _, part in workspace.CarContainer:QueryDescendants('BasePart') do
					Modify(part)
				end

				if entitylib.isAlive then
					LocalAdded(entitylib.character)
				end
			else
				for part, value in modified do
					part.CanCollide = value[1]
					part.CanTouch = value[2]
				end

				for _, prompt in workspace.CarContainer:QueryDescendants('ProximityPrompt') do
					prompt:Destroy()
				end

				table.clear(modified)
			end
		end,
		Tooltip = 'Prevent certain methods of flinging you'
	})
end)

--World/AntiKick.lua
run(function()
	local AntiKick

	AntiKick = Vanta.Categories.Utility:CreateModule({
		Name = 'AntiKick',
		Function = function(callback)
			if callback then
				if not setsimulationradius then
					AntiKick:Toggle()
					notif('AntiKick', 'missing setsimulationradius', 10, 'warning')
					return
				end

				repeat
					setsimulationradius(0)
					task.wait()
				until not AntiKick.Enabled
			end
		end,
		Tooltip = 'Prevent people from kicking you using the animation method.'
	})
end)

--World/FlingExploit.lua
run(function()
	local FlingExploit
	local Mode
	local KickMode
	local List
	local Movement
	local ViewTarget
	local didClick = {}
	local lastFling = {}
	local tempList = setmetatable({}, {
		__mode = 'k'
	})
	local kickActive = false
	local kickTarget
	local kickToken = 0
	local kickThread
	local kickAttemptThread
	local kickPerformThread
	local kickConns = {}
	local kickPerformConns = {}
	local kickSelfSitAllowed = false
	local kickGraceUntil = 0
	local kickLastTriggerAt = 0

	local function getTarget(seat, now)
		local cached = tempList[seat]
		if cached then
			local humanoid = cached.Humanoid
			if cached.Health > 0 and humanoid:GetState() ~= Enum.HumanoidStateType.Dead and cached.RootPart:IsDescendantOf(workspace) and not (humanoid.Sit and humanoid.SeatPart and humanoid.SeatPart.Anchored) and (now - (lastFling[cached.Player.Name] or 0)) < 0.75 then
				return cached
			end

			tempList[seat] = nil
		end

		if not entitylib.isAlive then return end

		local individual = Mode.Value ~= 'All'
		local enabled = List.ListEnabled
		local target

		for _, entity in entitylib.List do
			if entity.Health <= 0 then continue end
			if isFriend(entity.Player) then continue end
			if not select(2, whitelist:get(entity.Player)) then continue end
			if entity.Player.Team == teams.Neutral then continue end
			if individual and not table.find(enabled, entity.Player.Name) then continue end
			local humanoid = entity.Humanoid
			if humanoid.Sit and humanoid.SeatPart and humanoid.SeatPart.Anchored then continue end
			if not entity.RootPart:IsDescendantOf(workspace) then continue end
			if (now - entity.SpawnTime) <= 2 then continue end
			if not target or (lastFling[entity.Player.Name] or 0) < (lastFling[target.Player.Name] or 0) then
				target = entity
			end
		end

		if not target then return end

		lastFling[target.Player.Name] = now
		tempList[seat] = target
		notif('FlingExploit', 'Attempted fling: '..target.Player.Name, 5)
		return target
	end

	local function setMaxSimRadius()
		local sethidden = getgenv().sethiddenproperty
		local setsim = getgenv().setsimulationradius
		local setflag = getgenv().setfflag

		if typeof(sethidden) == 'function' then
			pcall(sethidden, lplr, 'SimulationRadius', 1e9)
			pcall(sethidden, lplr, 'MaximumSimulationRadius', 1e9)
		end

		if typeof(setsim) == 'function' then
			pcall(setsim, 1e9)
		end

		if typeof(setflag) == 'function' then
			pcall(setflag, 'MinClientSimulationRadius', '1e9')
			pcall(setflag, 'MaxClientSimulationRadius', '1e9')
			pcall(setflag, 'MinimalSimRadiusBuffer', '1e9')
		end
	end

	local function restoreCamera()
		if entitylib.isAlive then
			gameCamera.CameraSubject = entitylib.character.Humanoid
			gameCamera.CameraType = Enum.CameraType.Custom
		end
	end

	local function driveCars(now, dt, dir)
		if not entitylib.isAlive then return dir end

		local root = entitylib.character.RootPart
		local rootPos = root.Position
		local didMove

		for _, button in workspace.Prison_ITEMS.buttons:GetChildren() do
			if button.Name == 'Car Spawner' then
				local spawner = button['Car Spawner']
				local offset = spawner.Position - rootPos
				local mag = offset.Magnitude

				if mag < 15 and (didClick[button] or 0) < now then
					didClick[button] = now + 0.2
					task.spawn(function()
						replicatedStorage.Remotes.InteractWithItem:InvokeServer(spawner)
					end)
				end

				if mag < 50 and spawner.BrickColor == BrickColor.new('Cyan') and not didMove then
					dir = math.clamp(dir + (math.clamp(offset.X, -1, 1) * dt * 24), -12, 14)
					didMove = true
				end
			end
		end

		if not didMove then
			dir = math.clamp(dir + (math.clamp(-dir, -1, 1) * dt * 24), -12, 14)
		end

		if Movement.Enabled then
			root.CFrame = CFrame.new(610 + dir, 98, 2494)
			root.AssemblyLinearVelocity = Vector3.new(24, 0, 0)
		end

		return dir
	end

	local function clearPlayer(plr)
		lastFling[plr.Name] = nil

		for seat, target in tempList do
			if target.Player == plr then
				tempList[seat] = nil
			end
		end

		if table.find(List.List, plr.Name) then
			List:ChangeValue(plr.Name)
		end
	end

	local function pickTarget(now)
		for _, entity in entitylib.List do
			if entity.Health > 0 and not isFriend(entity.Player) and select(2, whitelist:get(entity.Player)) and entity.Player.Team ~= teams.Neutral and (Mode.Value == 'All' or table.find(List.ListEnabled, entity.Player.Name)) and entity.RootPart:IsDescendantOf(workspace) and not (entity.RootPart.Position.X >= 654 and entity.RootPart.Position.X <= 1010 and entity.RootPart.Position.Z >= 2203 and entity.RootPart.Position.Z <= 2575) and (now - entity.SpawnTime) > 2 and (now - (lastFling[entity.Player.Name] or 0)) > 5 then
				return entity
			end
		end

		return nil
	end

	local function kickClearConns()
		for _, connection in kickConns do
			pcall(function()
				connection:Disconnect()
			end)
		end

		table.clear(kickConns)
	end

	local function kickClearPerformConns()
		for _, connection in kickPerformConns do
			pcall(function()
				connection:Disconnect()
			end)
		end

		table.clear(kickPerformConns)
	end

	local function replicateSignal(signal, ...)
		local replicate = getgenv().replicatesignal
		if typeof(replicate) ~= 'function' then
			replicate = replicatesignal
		end

		if typeof(replicate) == 'function' and signal then
			pcall(replicate, signal, ...)
		end
	end

	local function kickUnseat(humanoid, useRemote)
		if not humanoid or not humanoid.Parent then return end

		pcall(function()
			local seatPart = humanoid.SeatPart
			if useRemote and seatPart then
				local okSignal, signal = pcall(function()
					return seatPart.RemoteDestroySeatWeld
				end)

				if okSignal and signal then
					replicateSignal(signal)
				end
			end

			if useRemote then
				local chair = workspace:FindFirstChild('woodchair')
				local woodSeat = chair and chair:FindFirstChild('Seat')
				if woodSeat and (seatPart == woodSeat or woodSeat.Occupant == humanoid) then
					local okSignal, signal = pcall(function()
						return woodSeat.RemoteDestroySeatWeld
					end)

					if okSignal and signal then
						replicateSignal(signal)
					end
				end
			end

			local wasSeated = (seatPart ~= nil or humanoid.Sit)
			if humanoid.PlatformStand then
				humanoid.PlatformStand = false
			end

			humanoid.Sit = false
			if wasSeated then
				humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
				humanoid.Jump = true
				task.defer(function()
					if humanoid and humanoid.Parent and not humanoid.SeatPart then
						pcall(function()
							humanoid.Jump = false
						end)
					end
				end)
			else
				humanoid.Jump = false
			end
		end)
	end

	local function kickStopSession()
		local was = kickActive
		local recentTrigger = (os.clock() - kickLastTriggerAt) < 1.5
		kickActive = false
		kickSelfSitAllowed = false
		kickGraceUntil = 0
		kickTarget = nil
		kickToken = kickToken + 1
		if kickPerformThread then
			pcall(task.cancel, kickPerformThread)
			kickPerformThread = nil
		end

		if kickAttemptThread then
			pcall(task.cancel, kickAttemptThread)
			kickAttemptThread = nil
		end

		if kickThread then
			pcall(task.cancel, kickThread)
			kickThread = nil
		end
		kickClearPerformConns()
		kickClearConns()
		if was then
			local setsim = getgenv().setsimulationradius
			local hidden = getgenv().sethiddenproperty
			if typeof(setsim) == 'function' then
				pcall(setsim, 1000)
			elseif typeof(hidden) == 'function' then
				pcall(hidden, lplr, 'SimulationRadius', 1000)
				pcall(hidden, lplr, 'MaximumSimulationRadius', 1000)
			end
		end

		local character = lplr.Character
		local humanoid = character and character:FindFirstChildOfClass('Humanoid')
		local root = character and character:FindFirstChild('HumanoidRootPart')
		if root and was then
			pcall(function()
				root.AssemblyLinearVelocity = Vector3.zero
				root.AssemblyAngularVelocity = Vector3.zero
			end)
		end

		if humanoid and (was or humanoid.Sit or humanoid.SeatPart) then
			kickUnseat(humanoid, true)
		end

		if was and recentTrigger then
			task.spawn(function()
				local deadline = os.clock() + 1.2
				while not kickActive and os.clock() < deadline do
					local currentCharacter = lplr.Character
					local currentHumanoid = currentCharacter and currentCharacter:FindFirstChildOfClass('Humanoid')
					if currentHumanoid and (currentHumanoid.Sit or currentHumanoid.SeatPart) then
						kickUnseat(currentHumanoid, true)
					end

					task.wait(0.1)
				end
			end)
		end

		return was
	end

	local function kickTrigger(humanoid)
		local animator = humanoid:FindFirstChildOfClass('Animator')
		if not animator then return end
		local chair = workspace:FindFirstChild('woodchair')
		local seat = chair and chair:FindFirstChild('Seat')
		if seat then
			local okSignal, signal = pcall(function()
				return seat.RemoteCreateSeatWeld
			end)

			if okSignal and signal then
				kickLastTriggerAt = os.clock()
				replicateSignal(signal, humanoid)
			end
		end

		local anim = Instance.new('Animation')
		anim.AnimationId = 'rbxassetid://72042024'
		local loaded = animator:LoadAnimation(anim)
		anim:Destroy()
		loaded:Play()
		loaded:Stop(0)
		pcall(function()
			loaded:Destroy()
		end)
		return true
	end

	local function kickOnSat(targetHumanoid)
		local selfCharacter = lplr.Character
		local selfHumanoid = selfCharacter and selfCharacter:FindFirstChildOfClass('Humanoid')
		if not selfHumanoid then return end
		local seat = targetHumanoid.SeatPart
		if not seat then return end
		if seat:IsA('VehicleSeat') then
			local seatCar = seat.Parent and seat.Parent.Parent
			local vehicles = workspace:FindFirstChild('CarContainer')
			if not seatCar or seatCar.Parent ~= vehicles then return end

			local function handleSeat(seatObject)
				if seatObject.Occupant then return false end
				kickSelfSitAllowed = true
				kickGraceUntil = os.clock() + 0.45
				seatObject:Sit(selfHumanoid)
				kickTrigger(selfHumanoid)
				kickSelfSitAllowed = false
				task.delay(0.45, function()
					if selfHumanoid and selfHumanoid.Parent and (selfHumanoid.Sit or selfHumanoid.SeatPart ~= nil) then
						kickUnseat(selfHumanoid, false)
						task.wait(0.18)
						if selfHumanoid and selfHumanoid.Parent and (selfHumanoid.Sit or selfHumanoid.SeatPart ~= nil) then
							kickUnseat(selfHumanoid, true)
						end
					end
				end)
				return true
			end

			for _, thing in seatCar:QueryDescendants('Seat') do
				if handleSeat(thing) then break end
			end

			for _, thing in seatCar:QueryDescendants('VehicleSeat') do
				if handleSeat(thing) then break end
			end
		end
	end

	local function kickAttachRelatively(flinger, toFling, angularVel, linearVel, handle, offset)
		local ogAngular = flinger.AssemblyAngularVelocity
		local ogLinear = flinger.AssemblyLinearVelocity

		flinger.AssemblyLinearVelocity = linearVel
		flinger.AssemblyAngularVelocity = angularVel
		local toFlingCF = toFling.CFrame
		flinger.CFrame = CFrame.new(toFlingCF.X, toFlingCF.Y, toFlingCF.Z) * offset
		runService.Heartbeat:Wait()
		if not flinger.Parent or not toFling.Parent then return false end
		if handle then
			local hidden = getgenv().sethiddenproperty
			if typeof(hidden) == 'function' then
				pcall(hidden, flinger, 'PhysicsRepRootRef', handle)
			end
		end

		flinger.AssemblyLinearVelocity = linearVel
		flinger.AssemblyAngularVelocity = angularVel
		flinger.CFrame = toFling.CFrame * offset
		toFling.AssemblyAngularVelocity = Vector3.zero
		toFling.AssemblyLinearVelocity = Vector3.zero
		runService.RenderStepped:Wait()
		flinger.AssemblyAngularVelocity = ogAngular
		flinger.AssemblyLinearVelocity = ogLinear
		if not flinger.Parent or not toFling.Parent then return false end
		return true
	end

	local function kickPerform(angularVel, linearVel, offset, victim, isLagger, isActiveFn)
		if not victim and not isLagger then return end
		local carsFolder = workspace:FindFirstChild('CarContainer')
		if not carsFolder then return end

		local selfCharacter = lplr.Character
		if not selfCharacter then return end
		local selfHumanoid = selfCharacter:FindFirstChildOfClass('Humanoid')
		local selfRoot = selfCharacter:FindFirstChild('HumanoidRootPart')
		if not selfRoot then return end
		if selfHumanoid and (selfHumanoid.Sit or selfHumanoid.SeatPart) then
			kickUnseat(selfHumanoid, true)
			task.wait(0.15)
		end

		local events = replicatedStorage:WaitForChild('Remotes')
		local interactEvent = events:WaitForChild('InteractWithItem')
		local buttonsContainer = workspace:WaitForChild('Prison_ITEMS'):WaitForChild('buttons')

		local carSpawns = {}
		local unspawnableColor = Color3.fromRGB(33, 84, 185)
		for _, button in buttonsContainer:GetChildren() do
			if button.Name == 'Car Spawner' then
				local trueButton = button:FindFirstChild('Car Spawner')
				if trueButton then
					carSpawns[trueButton] = trueButton.Position
				end
			end
		end

		local closestButton, closestButtonPos = nil, selfRoot.Position
		local closestDistance = math.huge
		for buttonPart, buttonPosition in carSpawns do
			if buttonPart.Color == unspawnableColor then continue end
			local distance = (selfRoot.Position - buttonPosition).Magnitude
			if distance < closestDistance then
				closestDistance = distance
				closestButton = buttonPart
				closestButtonPos = buttonPosition
			end
		end

		if not closestButton then
			task.wait(0.5)
			return
		end

		local function isNearSpawnXZ(pos)
			local dx = pos.X - closestButtonPos.X
			local dz = pos.Z - closestButtonPos.Z
			return (dx * dx + dz * dz) < (140 * 140)
		end

		local carToUse = nil
		local carAddedConnection
		carAddedConnection = carsFolder.ChildAdded:Connect(function(newCar)
			if carToUse or not newCar:IsA('Model') then return end
			if isNearSpawnXZ(newCar:GetPivot().Position) then
				carToUse = newCar
				pcall(function()
					carAddedConnection:Disconnect()
				end)
				return
			end

			task.spawn(function()
				local body = newCar:WaitForChild('Body', 1.5)
				local vehicleSeat = body and body:FindFirstChild('VehicleSeat')
				if not carToUse and vehicleSeat and isNearSpawnXZ(vehicleSeat.Position) then
					carToUse = newCar
					pcall(function()
						carAddedConnection:Disconnect()
					end)
				end
			end)
		end)
		table.insert(kickPerformConns, carAddedConnection)

		task.delay(10, function()
			if carAddedConnection then
				pcall(function()
					carAddedConnection:Disconnect()
				end)
			end
		end)

		local timeout = 10
		local began = os.clock()
		repeat
			if (victim and victim.Parent ~= playersService) or (isActiveFn and not isActiveFn()) then
				kickClearPerformConns()
				return
			end

			if not selfHumanoid or not selfHumanoid.Parent or selfHumanoid.Health <= 0 or not selfRoot.Parent then
				kickClearPerformConns()
				return
			end

			if not kickSelfSitAllowed and os.clock() >= kickGraceUntil and (selfHumanoid.Sit or selfHumanoid.SeatPart) then
				kickUnseat(selfHumanoid, false)
			end

			if closestButton.Color == unspawnableColor then
				local nextButton, nextPos, nextDistance = nil, nil, math.huge
				for buttonPart, buttonPosition in carSpawns do
					if buttonPart.Color ~= unspawnableColor then
						local distance = (selfRoot.Position - buttonPosition).Magnitude
						if distance < nextDistance then
							nextDistance = distance
							nextButton = buttonPart
							nextPos = buttonPosition
						end
					end
				end

				if nextButton then
					closestButton = nextButton
					closestButtonPos = nextPos
				else
					task.wait(0.25)
				end
			end

			local needRepWait = (selfRoot.Position - closestButtonPos).Magnitude > 25
			selfRoot.AssemblyLinearVelocity = Vector3.zero
			selfRoot.CFrame = CFrame.new(closestButtonPos + Vector3.new(0, 3, 0))
			if needRepWait then
				task.wait(0.18)
				if (victim and victim.Parent ~= playersService) or (isActiveFn and not isActiveFn()) then
					kickClearPerformConns()
					return
				end
			end

			pcall(interactEvent.InvokeServer, interactEvent, closestButton)
			if (victim and victim.Parent ~= playersService) or (isActiveFn and not isActiveFn()) then
				kickClearPerformConns()
				return
			end

			if not carToUse then
				task.wait(0.12)
			end

			if not selfRoot.Parent then
				kickClearPerformConns()
				return
			end
		until os.clock() - began > timeout or carToUse

		if carAddedConnection then
			pcall(function()
				carAddedConnection:Disconnect()
			end)
		end

		if not carToUse then
			kickClearPerformConns()
			return
		end

		local body = carToUse:WaitForChild('Body', 2)
		if not body then
			kickClearPerformConns()
			return
		end

		local seat = body:WaitForChild('VehicleSeat', 2)
		if not seat then
			kickClearPerformConns()
			return
		end

		local span = 5
		offset = offset or CFrame.identity
		local initialBegan = os.clock()
		local wheels = carToUse:WaitForChild('Wheels', span)
		local targetLimb = nil
		local instanceHandle = nil
		local hidden = getgenv().sethiddenproperty
		local setsim = getgenv().setsimulationradius
		local handleLibrary = getgenv().InstanceHandle
		local hasHidden = typeof(hidden) == 'function'
		local hasSetsim = typeof(setsim) == 'function'
		local hasHandle = typeof(handleLibrary) == 'table' and typeof(handleLibrary.new) == 'function'
		local charAddedConnection
		local targetCharacter = victim and victim.Character

		if victim then
			charAddedConnection = victim.CharacterAdded:Connect(function(character)
				local limb = character:WaitForChild('HumanoidRootPart', 30)
				if limb then
					targetLimb = limb
					if hasHidden and hasHandle then
						local okHandle, handleObject = pcall(handleLibrary.new, limb)
						if okHandle then
							instanceHandle = handleObject
						end
					end
				end
			end)
			table.insert(kickPerformConns, charAddedConnection)

			if targetCharacter then
				task.spawn(function()
					local limb = targetCharacter:WaitForChild('HumanoidRootPart', 30)
					if limb then
						targetLimb = limb
						if hasHidden and hasHandle then
							local okHandle, handleObject = pcall(handleLibrary.new, limb)
							if okHandle then
								instanceHandle = handleObject
							end
						end
					end
				end)
			end
		end

		xpcall(function()
			if isLagger and selfCharacter:FindFirstChildOfClass('Humanoid') then
				span = 0.5
				local stupid = CFrame.new(-100, 56, 2411)
				replicateSignal(seat.RemoteCreateSeatWeld, selfCharacter:FindFirstChildOfClass('Humanoid'))
				local zero = Vector3.zero
				while os.clock() - began < span and carToUse.Parent and selfRoot and selfRoot.Parent do
					seat.CFrame = stupid
					seat.AssemblyAngularVelocity = zero
					seat.AssemblyLinearVelocity = zero
					selfRoot.AssemblyAngularVelocity = zero
					selfRoot.AssemblyLinearVelocity = zero
					if wheels then
						for _, wheel in wheels:QueryDescendants('BasePart') do
							wheel.CFrame = stupid
							wheel.AssemblyAngularVelocity = zero
							wheel.AssemblyLinearVelocity = zero
						end
					end

					runService.Heartbeat:Wait()
				end

				replicateSignal(seat.RemoteDestroySeatWeld)
			elseif victim then
				while os.clock() - initialBegan < span and seat.Parent and victim.Parent == playersService do
					if isActiveFn and not isActiveFn() then break end
					if not selfHumanoid or not selfHumanoid.Parent or selfHumanoid.Health <= 0 or not selfRoot.Parent then break end
					if not kickSelfSitAllowed and os.clock() >= kickGraceUntil and (selfHumanoid.Sit or selfHumanoid.SeatPart) then
						kickUnseat(selfHumanoid, false)
					end

					if not targetLimb or not targetLimb.Parent then
						runService.Heartbeat:Wait()
						continue
					end

					local targetHumanoid = targetLimb.Parent:FindFirstChildOfClass('Humanoid')
					if targetHumanoid and targetHumanoid.Health <= 0 then break end
					if hasSetsim then
						pcall(setsim, 699999999999999999)
					elseif hasHidden then
						pcall(hidden, lplr, 'MaximumSimulationRadius', 69420000000000000)
						pcall(hidden, lplr, 'SimulationRadius', 69420000000000000)
					end

					if not kickAttachRelatively(seat, targetLimb, angularVel, linearVel, instanceHandle, offset) then break end
					if wheels then
						for _, thing in wheels:QueryDescendants('BasePart') do
							thing.CFrame = seat.CFrame
						end
					end
				end
			end
		end, function(err)
			notif('FlingExploit', 'Kick error: '..tostring(err), 5)
		end)

		if charAddedConnection then
			pcall(function()
				charAddedConnection:Disconnect()
			end)
		end

		kickClearPerformConns()
		if hasSetsim then
			pcall(setsim, 1000)
		elseif hasHidden then
			pcall(hidden, lplr, 'MaximumSimulationRadius', 1000)
			pcall(hidden, lplr, 'SimulationRadius', 1000)
		end
	end

	local function kickAttachTargetSeatWatchers(targetPlayer, token)
		local function handleCharacter(character)
			if not kickActive or token ~= kickToken then return end
			local humanoid = character:WaitForChild('Humanoid', 50)
			if not humanoid or not kickActive or token ~= kickToken then return end
			table.insert(kickConns, humanoid:GetPropertyChangedSignal('SeatPart'):Connect(function()
				if kickActive and token == kickToken and humanoid.SeatPart then
					kickOnSat(humanoid)
				end
			end))

			if humanoid.SeatPart then
				kickOnSat(humanoid)
			end
		end

		if targetPlayer.Character then
			task.spawn(handleCharacter, targetPlayer.Character)
		end

		table.insert(kickConns, targetPlayer.CharacterAdded:Connect(handleCharacter))
	end

	local function kickAttachSelfSeatGuard(token)
		local function bindCharacter(character)
			if not kickActive or token ~= kickToken or not character then return end
			local humanoid = character:WaitForChild('Humanoid', 30)
			if not humanoid or not kickActive or token ~= kickToken then return end
			local recovering = false

			local function checkJump(forceJump)
				if not kickActive or token ~= kickToken or kickSelfSitAllowed then return end
				if not (forceJump or humanoid.Sit or humanoid.SeatPart ~= nil) then return end
				if recovering then return end
				recovering = true
				task.spawn(function()
					local waitLeft = kickGraceUntil - os.clock()
					if waitLeft > 0 then
						task.wait(waitLeft)
					end

					for attempt = 1, 18 do
						if not kickActive or token ~= kickToken or not humanoid.Parent then break end
						if kickSelfSitAllowed or os.clock() < kickGraceUntil then break end
						if not humanoid.Sit and humanoid.SeatPart == nil then break end
						kickUnseat(humanoid, attempt >= 10)
						runService.Heartbeat:Wait()
					end

					recovering = false
				end)
			end

			table.insert(kickConns, humanoid.Seated:Connect(function(active)
				if active then
					checkJump(true)
				end
			end))
			table.insert(kickConns, humanoid:GetPropertyChangedSignal('Sit'):Connect(function()
				if humanoid.Sit then
					checkJump(false)
				end
			end))
			table.insert(kickConns, humanoid:GetPropertyChangedSignal('SeatPart'):Connect(function()
				if humanoid.SeatPart ~= nil then
					checkJump(true)
				end
			end))
			if humanoid.Sit or humanoid.SeatPart ~= nil then
				checkJump(true)
			end
		end

		if lplr.Character then
			task.spawn(bindCharacter, lplr.Character)
		end

		table.insert(kickConns, lplr.CharacterAdded:Connect(bindCharacter))
	end

	local function kickSeatStep(targetPlayer, isActiveFn)
		local selfCharacter = lplr.Character
		local humanoid = selfCharacter and selfCharacter:FindFirstChildOfClass('Humanoid')
		local root = targetPlayer.Character and targetPlayer.Character:FindFirstChild('HumanoidRootPart')
		local carsFolder = workspace:FindFirstChild('CarContainer')

		if humanoid and (humanoid.SeatPart or humanoid.Sit) then
			if not kickSelfSitAllowed and os.clock() >= kickGraceUntil then
				kickUnseat(humanoid, true)
				task.wait(0.1)
			else
				task.wait(0.15)
				return
			end
		end

		if not humanoid or not root or humanoid.SeatPart or humanoid.Health <= 0 then
			task.wait(0.25)
			return
		end

		if not carsFolder then
			task.wait(0.5)
			return
		end

		local targetPositions = { root.Position }
		for _, car in carsFolder:GetChildren() do
			if isActiveFn and not isActiveFn() then return end
			local seat = car:FindFirstChildOfClass('VehicleSeat')
			if not seat or (typeof(isnetworkowner) == 'function' and isnetworkowner(seat)) then continue end

			if targetPlayer.Team and targetPlayer.Team.Name == 'Neutral' then
				seat.CFrame = seat.CFrame * CFrame.new(0, -2, 5)
			end

			local seatPos = seat.Position
			for _, pos in targetPositions do
				if (seatPos - pos).Magnitude < 30 then
					task.wait(0.3)
					if isActiveFn and not isActiveFn() then return end
					for _, thing in car:QueryDescendants('Seat') do
						if not seat.Occupant then
							kickSelfSitAllowed = true
							kickGraceUntil = os.clock() + 0.45
							seat:Sit(humanoid)
							kickTrigger(humanoid)
							kickSelfSitAllowed = false
							task.delay(0.45, function()
								if humanoid and humanoid.Parent and (humanoid.Sit or humanoid.SeatPart ~= nil) then
									kickUnseat(humanoid, false)
									task.wait(0.18)
									if humanoid and humanoid.Parent and (humanoid.Sit or humanoid.SeatPart ~= nil) then
										kickUnseat(humanoid, true)
									end
								end
							end)
							break
						end
					end
				end
			end
		end
	end

	local function kickStart(targetEntity)
		local targetPlayer = targetEntity and targetEntity.Player
		if not targetPlayer or targetPlayer.Parent ~= playersService then return false end
		if targetPlayer == lplr then return false end

		kickStopSession()
		kickActive = true
		kickTarget = targetEntity
		local token = kickToken
		local function isActive()
			return kickActive and token == kickToken and KickMode.Value == 'Forcekick' and targetPlayer.Parent == playersService
		end

		kickAttachSelfSeatGuard(token)
		kickAttachTargetSeatWatchers(targetPlayer, token)
		kickThread = task.spawn(function()
			while isActive() do
				kickSeatStep(targetPlayer, isActive)
				runService.RenderStepped:Wait()
			end
		end)

		kickAttemptThread = task.spawn(function()
			local performBusy = false
			local lastPerformEnd = 0
			while isActive() do
				local selfCharacter = lplr.Character
				local selfHumanoid = selfCharacter and selfCharacter:FindFirstChildOfClass('Humanoid')
				local selfRoot = selfCharacter and selfCharacter:FindFirstChild('HumanoidRootPart')
				if selfHumanoid and not kickSelfSitAllowed and os.clock() >= kickGraceUntil and (selfHumanoid.Sit or selfHumanoid.SeatPart) then
					kickUnseat(selfHumanoid, true)
				end

				local targetCharacter = targetPlayer.Character
				local targetRoot = targetCharacter and targetCharacter:FindFirstChild('HumanoidRootPart')
				local targetHumanoid = targetCharacter and targetCharacter:FindFirstChildOfClass('Humanoid')
				if selfRoot and selfHumanoid and selfHumanoid.Health > 0 and targetRoot and targetHumanoid and targetHumanoid.Health > 0 and not performBusy and (os.clock() - lastPerformEnd) >= 0.35 then
					performBusy = true
					kickPerformThread = task.spawn(function()
						local ok, err = pcall(kickPerform, Vector3.zero, Vector3.zero, nil, targetPlayer, nil, isActive)
						if not ok then
							notif('FlingExploit', 'Kick failed: '..tostring(err), 5)
						end

						kickPerformThread = nil
						local character = lplr.Character
						local humanoid = character and character:FindFirstChildOfClass('Humanoid')
						if humanoid and os.clock() >= kickGraceUntil and (humanoid.Sit or humanoid.SeatPart) then
							kickUnseat(humanoid, true)
						end

						lastPerformEnd = os.clock()
						performBusy = false
					end)
				end

				task.wait(0.15)
			end
		end)

		return true
	end

	FlingExploit = Vanta.Categories.World:CreateModule({
		Name = 'FlingExploit',
		Function = function(callback)
			if callback then
				local dir = 0
				local teamTimer = 0
				local viewing = false

				if Vanta.Modules.AntiFling and not Vanta.Modules.AntiFling.Enabled then
					Vanta.Modules.AntiFling:Toggle()
				end

				FlingExploit:Clean(restoreCamera)
				FlingExploit:Clean(function()
					if kickActive then
						kickStopSession()
					end
				end)
				FlingExploit:Clean(runService.PostSimulation:Connect(setMaxSimRadius))

				FlingExploit:Clean(runService.Heartbeat:Connect(function(dt)
					local now = os.clock()

					if lplr.Team == teams.Neutral then
						if (now - teamTimer) > 0.25 then
							teamTimer = now
							local frame = lplr.PlayerGui:FindFirstChild('TeamsFrame', true)

							if frame then
								local buttons = frame:GetChildren()
								table.sort(buttons, function(a, b)
									return (a.Name == 'Inmates' and 1 or 2) < (b.Name == 'Inmates' and 1 or 2)
								end)

								for _, holder in buttons do
									local button = holder:FindFirstChild('Button')
									if button and button.AutoButtonColor then
										firesignal(button.MouseButton1Click)
										break
									end
								end
							end
						end

						return
					end

					if not entitylib.isAlive then return end

					if Mode.Value == 'Individual' and not next(List.List) then
						notif('FlingExploit', 'No targets left, disabling.', 5)
						FlingExploit:Toggle()
						return
					end

					if KickMode.Value == 'Forcekick' then
						if kickTarget then
							local player = kickTarget.Player
							local pos = kickTarget.RootPart and kickTarget.RootPart.Position

							if not player or not player.Parent then
								notif('FlingExploit', 'Kicked: '..(player and player.Name or 'Unknown'), 5)
								if player then
									lastFling[player.Name] = now
								end
								kickStopSession()
							elseif kickTarget.Health <= 0 or not kickTarget.RootPart or not kickTarget.RootPart:IsDescendantOf(workspace) then
								lastFling[player.Name] = now
								kickStopSession()
							elseif pos and pos.X >= 654 and pos.X <= 1010 and pos.Z >= 2203 and pos.Z <= 2575 then
								notif('FlingExploit', '@'..player.Name..' is inside the protected prison area. Skipped.', 5)
								lastFling[player.Name] = now
								kickStopSession()
							end
						end

						if not kickTarget then
							kickTarget = pickTarget(now)
							if kickTarget and not kickStart(kickTarget) then
								kickTarget = nil
							end
						end

						if kickTarget then
							local humanoid = kickTarget.Humanoid
							if ViewTarget.Enabled and humanoid then
								gameCamera.CameraSubject = humanoid
								viewing = true
							end
						elseif viewing then
							viewing = false
							restoreCamera()
						end

						return
					end

					dir = driveCars(now, dt, dir)

					local sethidden = getgenv().sethiddenproperty
					local instanceHandle = getgenv().InstanceHandle
					local viewed

					for _, seat in workspace.CarContainer:QueryDescendants('VehicleSeat') do
						if typeof(isnetworkowner) == 'function' and not isnetworkowner(seat) then continue end


						local target = getTarget(seat, now)
						if not target then continue end

						local rootPart = target.RootPart
						seat.AssemblyLinearVelocity = Vector3.new(10000, 10000, 0)
						seat.CFrame = CFrame.new(rootPart.Position) * CFrame.new(-2, 0, -12)
						rootPart.AssemblyLinearVelocity = Vector3.zero

						if typeof(sethidden) == 'function' then
							pcall(sethidden, seat, 'PhysicsRepRootPart', rootPart)

							if typeof(instanceHandle) == 'table' then
								pcall(sethidden, seat, 'PhysicsRepRootRef', instanceHandle.new(rootPart))
							end
						end

						local wheels = seat.Parent.Parent:FindFirstChild('Wheels')
						if wheels then
							wheels:Destroy()
						end

						viewed = target.Humanoid
					end

					if ViewTarget.Enabled and viewed then
						gameCamera.CameraSubject = viewed
						viewing = true
					elseif viewing then
						viewing = false
						restoreCamera()
					end
				end))
			else
				if kickActive then
					kickStopSession()
				end

				table.clear(tempList)
				restoreCamera()
			end
		end,
		Tooltip = 'aesthetical cries'
	})
	Mode = FlingExploit:CreateDropdown({
		Name = 'Mode',
		List = {'All', 'Individual'},
		Function = function(val)
			List.Object.Visible = val ~= 'All'
		end
	})
	KickMode = FlingExploit:CreateDropdown({
		Name = 'KickMode',
		List = {'Fling', 'Forcekick'},
		Function = function(val)
			if val ~= 'Forcekick' and kickActive then
				kickStopSession()
			end
		end
	})
	List = FlingExploit:CreateTextList({
		Name = 'Targets',
		Placeholder = 'Roblox username',
		Player = true,
		Visible = false,
		Darker = true
	})
	Movement = FlingExploit:CreateToggle({
		Name = 'Movement',
		Default = true
	})
	ViewTarget = FlingExploit:CreateToggle({
		Name = 'ViewTarget',
		Function = function(callback)
			if not callback then
				restoreCamera()
			end
		end,
		Tooltip = 'Automatically view the target being flung.'
	})
	FlingExploit:Clean(playersService.PlayerRemoving:Connect(clearPlayer))
end)

--World/JoinJobid.lua
run(function()
	local JoinJobid
	local Place
	local JobId

	local places = {
		['Non-VC'] = 155615604,
		VC = 135564683255158
	}

	JoinJobid = Vanta.Categories.World:CreateModule({
		Name = 'JoinJobid',
		Function = function(callback)
			if callback then
				JoinJobid:Toggle()

				local placeId = places[Place.Value] or game.PlaceId
				local id = (JobId.Value or ''):gsub('%s+', '')

				if id ~= '' and id == game.JobId and placeId == game.PlaceId then
					notif('JoinJobid', 'Already in that server.', 5, 'warning')
					return
				end

				notif('JoinJobid', 'Joining '..Place.Value..' server.', 5)
				if id == '' then
					teleportService:Teleport(placeId)
					return
				end

				teleportService:TeleportToPlaceInstance(placeId, id)
				JobId:SetValue('')
			end
		end,
		Tooltip = 'Teleports into a specific server using its job id\nReinjects after the teleport just like ServerHop does.'
	})
	Place = JoinJobid:CreateDropdown({
		Name = 'Place',
		List = {'Non-VC', 'VC'},
		Tooltip = 'Non-VC - 155615604\nVC - 135564683255158'
	})
	JobId = JoinJobid:CreateTextBox({
		Name = 'JobId',
		Placeholder = 'Job id'
	})
	JoinJobid:CreateButton({
		Name = 'Copy JobId',
		Function = function()
			if not setclipboard then
				notif('JoinJobid', 'Your executor does not support clipboard.', 5, 'warning')
				return
			end

			if game.JobId == '' then
				notif('JoinJobid', 'This server has no job id.', 5, 'warning')
				return
			end

			setclipboard(game.JobId)
			notif('JoinJobid', 'Copied job id.', 5)
		end,
		Tooltip = 'Copies the job id of the server you are currently in'
	})
end)

--World/NoDelay.lua
run(function()
	local NoDelay
	local Following
	local Target
	local WheelTP
	local rootPart
	local repRootPart
	local repHandle
	local originalRepPart
	local originalRepRef
	local appliedRoot
	local appliedPart
	local appliedRef
	local cachedValue
	local cachedRoot
	local platformHumanoid
	local previousPlatformStand
	local setHidden = getgenv().sethiddenproperty
	local getHidden = getgenv().gethiddenproperty
	local handleLibrary = getgenv().InstanceHandle or (getrenv and getrenv().InstanceHandle)

	local function readHidden(part, property)
		if typeof(getHidden) ~= 'function' then return end

		local ok, value = pcall(getHidden, part, property)
		return ok and value or nil
	end

	local function restorePlatformStand()
		if platformHumanoid and platformHumanoid.Parent then
			platformHumanoid.PlatformStand = previousPlatformStand
		end

		platformHumanoid = nil
		previousPlatformStand = nil
	end

	local function enforcePlatformStand()
		if not NoDelay.Enabled or not Following or not Following.Enabled or not entitylib or not entitylib.isAlive then
			restorePlatformStand()
			return
		end

		local character = entitylib.character
		local humanoid = character and character.Humanoid
		if not humanoid or not humanoid.Parent then return end

		if platformHumanoid ~= humanoid then
			restorePlatformStand()
			platformHumanoid = humanoid
			previousPlatformStand = humanoid.PlatformStand
		end

		if not humanoid.PlatformStand then
			humanoid.PlatformStand = true
		end
	end

	local function restoreRoot()
		if rootPart and typeof(setHidden) == 'function' then
			pcall(setHidden, rootPart, 'PhysicsRepRootRef', originalRepRef)
			pcall(setHidden, rootPart, 'PhysicsRepRootPart', originalRepPart)
		end

		rootPart = nil
		repRootPart = nil
		repHandle = nil
		originalRepPart = nil
		originalRepRef = nil
		appliedRoot = nil
		appliedPart = nil
		appliedRef = nil
	end

	local function getTargetList()
		local list = {}

		for _, player in playersService:GetPlayers() do
			if player ~= lplr then
				list[#list + 1] = player.DisplayName..' (@'..player.Name..')'
			end
		end

		table.sort(list, function(a, b)
			return a:lower() < b:lower()
		end)
		table.insert(list, 1, 'None')

		return list
	end

	local function refreshTargets()
		if Target then
			Target:Change(getTargetList())
		end
	end

	local function resolveTargetRoot()
		if not Target then return end

		local value = Target.Value
		if not value then
			cachedValue = nil
			cachedRoot = nil
			return
		end

		if value == cachedValue then
			if cachedRoot and cachedRoot.Parent and cachedRoot:IsDescendantOf(workspace) then
				return cachedRoot
			end
			cachedRoot = nil
		end

		cachedValue = value

		local name = value:match('@(.+)%)$')
		if not name then return end

		local player = playersService:FindFirstChild(name)
		if not player or player == lplr then return end

		local character = player.Character
		local targetRoot = character and character:FindFirstChild('HumanoidRootPart')

		if targetRoot and targetRoot:IsA('BasePart') and targetRoot:IsDescendantOf(workspace) then
			cachedRoot = targetRoot
			return targetRoot
		end
	end

	local function syncRepRoot()
		if typeof(setHidden) ~= 'function' or not entitylib or not entitylib.isAlive then
			if rootPart then restoreRoot() end
			return
		end

		local character = entitylib.character
		local root = character and character.RootPart
		if not root or not root.Parent then
			if rootPart then restoreRoot() end
			return
		end

		local targetRoot = resolveTargetRoot()
		if not targetRoot then
			if rootPart then restoreRoot() end
			return
		end

		if rootPart ~= root then
			restoreRoot()
			rootPart = root
			originalRepPart = readHidden(root, 'PhysicsRepRootPart')
			originalRepRef = readHidden(root, 'PhysicsRepRootRef')
		end

		local hasHandleLibrary = typeof(handleLibrary) == 'table' and typeof(handleLibrary.new) == 'function'

		if repRootPart ~= targetRoot or (hasHandleLibrary and repHandle == nil) then
			local handle

			if hasHandleLibrary then
				local ok, value = pcall(handleLibrary.new, targetRoot)
				if ok and value then handle = value end
			end

			repHandle = handle
			repRootPart = (repHandle or not hasHandleLibrary) and targetRoot or nil
			appliedRef = nil
			appliedPart = nil
		end

		if repHandle and (appliedRoot ~= root or appliedRef ~= repHandle) then
			local ok = pcall(setHidden, root, 'PhysicsRepRootRef', repHandle)
			if ok then appliedRef = repHandle end
		end

		if appliedRoot ~= root or appliedPart ~= targetRoot then
			local ok = pcall(setHidden, root, 'PhysicsRepRootPart', targetRoot)
			if ok then appliedPart = targetRoot end
		end

		appliedRoot = root
	end

	local function teleport()
		enforcePlatformStand()

		if not entitylib or not entitylib.isAlive then return end

		local character = entitylib.character
		local root = character and character.RootPart
		if not root or not root.Parent then return end

		local targetRoot = resolveTargetRoot()
		if not targetRoot then return end

		root.CFrame = targetRoot.CFrame
		root.AssemblyLinearVelocity = Vector3.zero
	end

	local wheelParts = {}
	local wheelFolder
	local wheelScanTime = 0
	local wheelAppliedRoot
	local wheelOriginals = {}

	local function applyWheelRep(part, root)
		if typeof(setHidden) ~= 'function' then return end

		local original = wheelOriginals[part]
		if not original then
			original = {
				Part = readHidden(part, 'PhysicsRepRootPart'),
				Ref = readHidden(part, 'PhysicsRepRootRef')
			}
			wheelOriginals[part] = original
		end

		pcall(setHidden, part, 'PhysicsRepRootPart', root)

		if typeof(handleLibrary) == 'table' and typeof(handleLibrary.new) == 'function' then
			local ok, ref = pcall(handleLibrary.new, root)
			if ok and ref then
				pcall(setHidden, part, 'PhysicsRepRootRef', ref)
			end
		end
	end

	local function restoreWheels()
		for part, original in wheelOriginals do
			if part.Parent and typeof(setHidden) == 'function' then
				pcall(setHidden, part, 'PhysicsRepRootPart', original.Part)
				pcall(setHidden, part, 'PhysicsRepRootRef', original.Ref)
			end
		end

		table.clear(wheelOriginals)
		table.clear(wheelParts)
		wheelFolder = nil
		wheelAppliedRoot = nil
		wheelScanTime = 0
	end

	local function scanWheels(root)
		wheelScanTime = os.clock() + 1

		local container = workspace:FindFirstChild('CarContainer')
		if not container then return end

		local nearest, nearestDistance

		for _, car in container:GetChildren() do
			if car:IsA('Model') then
				local wheels = car:FindFirstChild('Wheels')
				if wheels then
					local distance = (car:GetPivot().Position - root.Position).Magnitude
					if not nearestDistance or distance < nearestDistance then
						nearest, nearestDistance = wheels, distance
					end
				end
			end
		end

		table.clear(wheelParts)
		if nearest then
			for _, part in nearest:GetDescendants() do
				if part:IsA('BasePart') then
					wheelParts[#wheelParts + 1] = part
				end
			end
		end

		wheelFolder = nearest
		wheelAppliedRoot = nil
	end

	local function teleportWheels()
		if not WheelTP.Enabled or not NoDelay.Enabled or not entitylib or not entitylib.isAlive then return end

		local character = entitylib.character
		local root = character and character.RootPart
		if not root or not root.Parent then
			if wheelFolder then restoreWheels() end
			return
		end

		if os.clock() >= wheelScanTime or not (wheelFolder and wheelFolder.Parent) then
			scanWheels(root)
		end

		if wheelAppliedRoot ~= root then
			for _, part in wheelParts do
				applyWheelRep(part, root)
			end

			wheelAppliedRoot = root
		end

		for _, part in wheelParts do
			if part.Parent then
				part.CFrame = root.CFrame
				part.AssemblyLinearVelocity = Vector3.zero
			end
		end
	end

	NoDelay = Vanta.Categories.World:CreateModule({
		Name = 'NoDelay',
		Function = function(callback)
			if callback then
				setHidden = getgenv().sethiddenproperty
				getHidden = getgenv().gethiddenproperty
				handleLibrary = getgenv().InstanceHandle or (getrenv and getrenv().InstanceHandle)
				refreshTargets()
				enforcePlatformStand()
				NoDelay:Clean(restorePlatformStand)
				NoDelay:Clean(playersService.PlayerAdded:Connect(refreshTargets))
				NoDelay:Clean(playersService.PlayerRemoving:Connect(refreshTargets))
				NoDelay:Clean(runService.Stepped:Connect(syncRepRoot))
				NoDelay:Clean(runService.Heartbeat:Connect(teleportWheels))
				NoDelay:Clean(runService.PreSimulation:Connect(teleport))
				NoDelay:Clean(runService.RenderStepped:Connect(teleport))
			else
				restorePlatformStand()
				restoreRoot()
				restoreWheels()
			end
		end,
		Tooltip = 'no delay tp to one selected player'
	})
	Following = NoDelay:CreateToggle({
		Name = 'Following',
		Function = function(callback)
			if not callback then
				restorePlatformStand()
			end
		end,
		Tooltip = 'follows someone without a delay'
	})
	Target = NoDelay:CreateDropdown({
		Name = 'Target',
		List = getTargetList(),
		Function = function()
			cachedValue = nil
			cachedRoot = nil
		end,
		Tooltip = 'Select one player to teleport to.',
		Darker = true
	})
	WheelTP = NoDelay:CreateToggle({
		Name = 'Wheels',
		Function = function(callback)
			if not callback then
				restoreWheels()
			end
		end,
		Tooltip = 'tp wheels to ur rootpart'
	})
end)

--Ported Inhaler visuals (Render / Legit / World / AntiFall)
--Ported from the Inhaler fork of Vape V4 (universal modules, CC BY 4.0). Vape V4 itself is CC0 1.0.
local function getTextBounds(text, size, font)
	local params = Instance.new('GetTextBoundsParams')
	params.Text = text
	params.Size = size
	params.Font = typeof(font) == 'Font' and font or Font.fromEnum(Enum.Font.Arial)
	params.Width = 100000

	local success, result = pcall(TextService.GetTextBoundsAsync, TextService, params)
	return success and result or Vector2.new(#text * size * 0.5, size)
end

--Render/ESP.lua
run(function()
	local ESP
	local Targets
	local Color
	local Method
	local BoundingBox
	local Filled
	local HealthBar
	local Name
	local DisplayName
	local Background
	local Teammates
	local Distance
	local DistanceLimit
	local Reference = {}
	local methodused

	local function ESPWorldToViewport(pos)
		local newpos = gameCamera:WorldToViewportPoint(gameCamera.CFrame:pointToWorldSpace(gameCamera.CFrame:PointToObjectSpace(pos)))
		return Vector2.new(newpos.X, newpos.Y)
	end

	local ESPAdded = {
		Drawing2D = function(entity)
			if not Targets.Players.Enabled and entity.Player then return end
			if not Targets.NPCs.Enabled and entity.NPC then return end
			if Teammates.Enabled and (not entity.Targetable) and (not entity.Friend) then return end
			if Vanta.ThreadFix then
				setthreadidentity(8)
			end
			local EntityESP = {}
			EntityESP.Main = Drawing.new('Square')
			EntityESP.Main.Transparency = BoundingBox.Enabled and 1 or 0
			EntityESP.Main.ZIndex = 2
			EntityESP.Main.Filled = false
			EntityESP.Main.Thickness = 1
			EntityESP.Main.Color = entitylib.getEntityColor(entity) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)

			if BoundingBox.Enabled then
				EntityESP.Border = Drawing.new('Square')
				EntityESP.Border.Transparency = 0.35
				EntityESP.Border.ZIndex = 1
				EntityESP.Border.Thickness = 1
				EntityESP.Border.Filled = false
				EntityESP.Border.Color = Color3.new()
				EntityESP.Border2 = Drawing.new('Square')
				EntityESP.Border2.Transparency = 0.35
				EntityESP.Border2.ZIndex = 1
				EntityESP.Border2.Thickness = 1
				EntityESP.Border2.Filled = Filled.Enabled
				EntityESP.Border2.Color = Color3.new()
			end

			if HealthBar.Enabled then
				EntityESP.HealthLine = Drawing.new('Line')
				EntityESP.HealthLine.Thickness = 1
				EntityESP.HealthLine.ZIndex = 2
				EntityESP.HealthLine.Color = Color3.fromHSV(math.clamp(entity.Health / entity.MaxHealth, 0, 1) / 2.5, 0.89, 0.75)
				EntityESP.HealthBorder = Drawing.new('Line')
				EntityESP.HealthBorder.Thickness = 3
				EntityESP.HealthBorder.Transparency = 0.35
				EntityESP.HealthBorder.ZIndex = 1
				EntityESP.HealthBorder.Color = Color3.new()
			end

			if Name.Enabled then
				if Background.Enabled then
					EntityESP.TextBKG = Drawing.new('Square')
					EntityESP.TextBKG.Transparency = 0.35
					EntityESP.TextBKG.ZIndex = 0
					EntityESP.TextBKG.Thickness = 1
					EntityESP.TextBKG.Filled = true
					EntityESP.TextBKG.Color = Color3.new()
				end

				EntityESP.Drop = Drawing.new('Text')
				EntityESP.Drop.Color = Color3.new()
				EntityESP.Drop.Text = entity.Player and whitelist:tag(entity.Player, true)..(DisplayName.Enabled and entity.Player.DisplayName or entity.Player.Name) or entity.Character.Name
				EntityESP.Drop.ZIndex = 1
				EntityESP.Drop.Center = true
				EntityESP.Drop.Size = 20
				EntityESP.Text = Drawing.new('Text')
				EntityESP.Text.Text = EntityESP.Drop.Text
				EntityESP.Text.ZIndex = 2
				EntityESP.Text.Color = EntityESP.Main.Color
				EntityESP.Text.Center = true
				EntityESP.Text.Size = 20
			end

			Reference[entity] = EntityESP
		end,
		Drawing3D = function(entity)
			if not Targets.Players.Enabled and entity.Player then return end
			if not Targets.NPCs.Enabled and entity.NPC then return end
			if Teammates.Enabled and (not entity.Targetable) and (not entity.Friend) then return end
			if Vanta.ThreadFix then
				setthreadidentity(8)
			end

			local EntityESP = {}
			EntityESP.Line1 = Drawing.new('Line')
			EntityESP.Line2 = Drawing.new('Line')
			EntityESP.Line3 = Drawing.new('Line')
			EntityESP.Line4 = Drawing.new('Line')
			EntityESP.Line5 = Drawing.new('Line')
			EntityESP.Line6 = Drawing.new('Line')
			EntityESP.Line7 = Drawing.new('Line')
			EntityESP.Line8 = Drawing.new('Line')
			EntityESP.Line9 = Drawing.new('Line')
			EntityESP.Line10 = Drawing.new('Line')
			EntityESP.Line11 = Drawing.new('Line')
			EntityESP.Line12 = Drawing.new('Line')

			local color = entitylib.getEntityColor(entity) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
			for _, v in EntityESP do
				v.Thickness = 1
				v.Color = color
			end

			Reference[entity] = EntityESP
		end,
		DrawingSkeleton = function(entity)
			if not Targets.Players.Enabled and entity.Player then return end
			if not Targets.NPCs.Enabled and entity.NPC then return end
			if Teammates.Enabled and (not entity.Targetable) and (not entity.Friend) then return end
			if Vanta.ThreadFix then
				setthreadidentity(8)
			end

			local EntityESP = {}
			EntityESP.Head = Drawing.new('Line')
			EntityESP.HeadFacing = Drawing.new('Line')
			EntityESP.Torso = Drawing.new('Line')
			EntityESP.UpperTorso = Drawing.new('Line')
			EntityESP.LowerTorso = Drawing.new('Line')
			EntityESP.LeftArm = Drawing.new('Line')
			EntityESP.RightArm = Drawing.new('Line')
			EntityESP.LeftLeg = Drawing.new('Line')
			EntityESP.RightLeg = Drawing.new('Line')

			local color = entitylib.getEntityColor(entity) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
			for _, v in EntityESP do
				v.Thickness = 2
				v.Color = color
			end

			Reference[entity] = EntityESP
		end
	}

	local ESPRemoved = {
		Drawing2D = function(entity)
			local EntityESP = Reference[entity]
			if EntityESP then
				if Vanta.ThreadFix then
					setthreadidentity(8)
				end

				Reference[entity] = nil
				for _, v in EntityESP do
					pcall(function()
						v.Visible = false
						v:Remove()
					end)
				end
			end
		end
	}
	ESPRemoved.Drawing3D = ESPRemoved.Drawing2D
	ESPRemoved.DrawingSkeleton = ESPRemoved.Drawing2D

	local ESPUpdated = {
		Drawing2D = function(entity)
			local EntityESP = Reference[entity]
			if EntityESP then
				if Vanta.ThreadFix then
					setthreadidentity(8)
				end

				if EntityESP.HealthLine then
					EntityESP.HealthLine.Color = Color3.fromHSV(math.clamp(entity.Health / entity.MaxHealth, 0, 1) / 2.5, 0.89, 0.75)
				end

				if EntityESP.Text then
					EntityESP.Text.Text = entity.Player and whitelist:tag(entity.Player, true)..(DisplayName.Enabled and entity.Player.DisplayName or entity.Player.Name) or entity.Character.Name
					EntityESP.Drop.Text = EntityESP.Text.Text
				end
			end
		end
	}

	local ColorFunc = {
		Drawing2D = function(hue, sat, val)
			local color = Color3.fromHSV(hue, sat, val)
			for entity, v in Reference do
				v.Main.Color = entitylib.getEntityColor(entity) or color

				if v.Text then
					v.Text.Color = v.Main.Color
				end
			end
		end,
		Drawing3D = function(hue, sat, val)
			local color = Color3.fromHSV(hue, sat, val)
			for entity, v in Reference do
				local playercolor = entitylib.getEntityColor(entity) or color

				for _, v2 in v do
					v2.Color = playercolor
				end
			end
		end
	}
	ColorFunc.DrawingSkeleton = ColorFunc.Drawing3D

	local ESPLoop = {
		Drawing2D = function()
			for entity, EntityESP in Reference do
				if Distance.Enabled then
					local distance = entitylib.isAlive and (entitylib.character.RootPart.Position - entity.RootPart.Position).Magnitude or math.huge
					if distance > DistanceLimit.Value then
						for _, obj in EntityESP do
							obj.Visible = false
						end
						continue
					end
				end

				local rootPos, rootVis = gameCamera:WorldToViewportPoint(entity.RootPart.Position)
				for _, obj in EntityESP do
					obj.Visible = rootVis
				end
				if not rootVis then continue end

				local topPos = gameCamera:WorldToViewportPoint((CFrame.lookAlong(entity.RootPart.Position, gameCamera.CFrame.LookVector) * CFrame.new(2, entity.HipHeight, 0)).Position)
				local bottomPos = gameCamera:WorldToViewportPoint((CFrame.lookAlong(entity.RootPart.Position, gameCamera.CFrame.LookVector) * CFrame.new(-2, -entity.HipHeight - 1, 0)).Position)
				local sizex, sizey = topPos.X - bottomPos.X, topPos.Y - bottomPos.Y
				local posx, posy = (rootPos.X - sizex / 2),  ((rootPos.Y - sizey / 2))
				EntityESP.Main.Position = Vector2.new(posx, posy) // 1
				EntityESP.Main.Size = Vector2.new(sizex, sizey) // 1
				if EntityESP.Border then
					EntityESP.Border.Position = Vector2.new(posx - 1, posy + 1) // 1
					EntityESP.Border.Size = Vector2.new(sizex + 2, sizey - 2) // 1
					EntityESP.Border2.Position = Vector2.new(posx + 1, posy - 1) // 1
					EntityESP.Border2.Size = Vector2.new(sizex - 2, sizey + 2) // 1
				end

				if EntityESP.HealthLine then
					local healthposy = sizey * math.clamp(entity.Health / entity.MaxHealth, 0, 1)
					EntityESP.HealthLine.Visible = entity.Health > 0
					EntityESP.HealthLine.From = Vector2.new(posx - 6, posy + (sizey - (sizey - healthposy))) // 1
					EntityESP.HealthLine.To = Vector2.new(posx - 6, posy) // 1
					EntityESP.HealthBorder.From = Vector2.new(posx - 6, posy + 1) // 1
					EntityESP.HealthBorder.To = Vector2.new(posx - 6, (posy + sizey) - 1) // 1
				end

				if EntityESP.Text then
					EntityESP.Text.Position = Vector2.new(posx + (sizex / 2), posy + (sizey - 28)) // 1
					EntityESP.Drop.Position = EntityESP.Text.Position + Vector2.new(1, 1)
					if EntityESP.TextBKG then
						EntityESP.TextBKG.Size = EntityESP.Text.TextBounds + Vector2.new(8, 4)
						EntityESP.TextBKG.Position = EntityESP.Text.Position - Vector2.new(4 + (EntityESP.Text.TextBounds.X / 2), 0)
					end
				end
			end
		end,
		Drawing3D = function()
			for entity, EntityESP in Reference do
				if Distance.Enabled then
					local distance = entitylib.isAlive and (entitylib.character.RootPart.Position - entity.RootPart.Position).Magnitude or math.huge
					if distance > DistanceLimit.Value then
						for _, obj in EntityESP do
							obj.Visible = false
						end
						continue
					end
				end

				local _, rootVis = gameCamera:WorldToViewportPoint(entity.RootPart.Position)
				for _, obj in EntityESP do
					obj.Visible = rootVis
				end
				if not rootVis then continue end

				local point1 = ESPWorldToViewport(entity.RootPart.Position + Vector3.new(1.5, entity.HipHeight, 1.5))
				local point2 = ESPWorldToViewport(entity.RootPart.Position + Vector3.new(1.5, -entity.HipHeight, 1.5))
				local point3 = ESPWorldToViewport(entity.RootPart.Position + Vector3.new(-1.5, entity.HipHeight, 1.5))
				local point4 = ESPWorldToViewport(entity.RootPart.Position + Vector3.new(-1.5, -entity.HipHeight, 1.5))
				local point5 = ESPWorldToViewport(entity.RootPart.Position + Vector3.new(1.5, entity.HipHeight, -1.5))
				local point6 = ESPWorldToViewport(entity.RootPart.Position + Vector3.new(1.5, -entity.HipHeight, -1.5))
				local point7 = ESPWorldToViewport(entity.RootPart.Position + Vector3.new(-1.5, entity.HipHeight, -1.5))
				local point8 = ESPWorldToViewport(entity.RootPart.Position + Vector3.new(-1.5, -entity.HipHeight, -1.5))
				EntityESP.Line1.From = point1
				EntityESP.Line1.To = point2
				EntityESP.Line2.From = point3
				EntityESP.Line2.To = point4
				EntityESP.Line3.From = point5
				EntityESP.Line3.To = point6
				EntityESP.Line4.From = point7
				EntityESP.Line4.To = point8
				EntityESP.Line5.From = point1
				EntityESP.Line5.To = point3
				EntityESP.Line6.From = point1
				EntityESP.Line6.To = point5
				EntityESP.Line7.From = point5
				EntityESP.Line7.To = point7
				EntityESP.Line8.From = point7
				EntityESP.Line8.To = point3
				EntityESP.Line9.From = point2
				EntityESP.Line9.To = point4
				EntityESP.Line10.From = point2
				EntityESP.Line10.To = point6
				EntityESP.Line11.From = point6
				EntityESP.Line11.To = point8
				EntityESP.Line12.From = point8
				EntityESP.Line12.To = point4
			end
		end,
		DrawingSkeleton = function()
			for entity, EntityESP in Reference do
				if Distance.Enabled then
					local distance = entitylib.isAlive and (entitylib.character.RootPart.Position - entity.RootPart.Position).Magnitude or math.huge
					if distance > DistanceLimit.Value then
						for _, obj in EntityESP do
							obj.Visible = false
						end
						continue
					end
				end

				local _, rootVis = gameCamera:WorldToViewportPoint(entity.RootPart.Position)
				for _, obj in EntityESP do
					obj.Visible = rootVis
				end
				if not rootVis then continue end

				local rigcheck = entity.Humanoid.RigType == Enum.HumanoidRigType.R6
				pcall(function()
					local offset = rigcheck and CFrame.new(0, -0.8, 0) or CFrame.identity
					local head = ESPWorldToViewport((entity.Head.CFrame).Position)
					local headfront = ESPWorldToViewport((entity.Head.CFrame * CFrame.new(0, 0, -0.5)).Position)
					local toplefttorso = ESPWorldToViewport((entity.Character[(rigcheck and 'Torso' or 'UpperTorso')].CFrame * CFrame.new(-1.5, 0.8, 0)).Position)
					local toprighttorso = ESPWorldToViewport((entity.Character[(rigcheck and 'Torso' or 'UpperTorso')].CFrame * CFrame.new(1.5, 0.8, 0)).Position)
					local toptorso = ESPWorldToViewport((entity.Character[(rigcheck and 'Torso' or 'UpperTorso')].CFrame * CFrame.new(0, 0.8, 0)).Position)
					local bottomtorso = ESPWorldToViewport((entity.Character[(rigcheck and 'Torso' or 'UpperTorso')].CFrame * CFrame.new(0, -0.8, 0)).Position)
					local bottomlefttorso = ESPWorldToViewport((entity.Character[(rigcheck and 'Torso' or 'UpperTorso')].CFrame * CFrame.new(-0.5, -0.8, 0)).Position)
					local bottomrighttorso = ESPWorldToViewport((entity.Character[(rigcheck and 'Torso' or 'UpperTorso')].CFrame * CFrame.new(0.5, -0.8, 0)).Position)
					local leftarm = ESPWorldToViewport((entity.Character[(rigcheck and 'Left Arm' or 'LeftHand')].CFrame * offset).Position)
					local rightarm = ESPWorldToViewport((entity.Character[(rigcheck and 'Right Arm' or 'RightHand')].CFrame * offset).Position)
					local leftleg = ESPWorldToViewport((entity.Character[(rigcheck and 'Left Leg' or 'LeftFoot')].CFrame * offset).Position)
					local rightleg = ESPWorldToViewport((entity.Character[(rigcheck and 'Right Leg' or 'RightFoot')].CFrame * offset).Position)
					EntityESP.Head.From = toptorso
					EntityESP.Head.To = head
					EntityESP.HeadFacing.From = head
					EntityESP.HeadFacing.To = headfront
					EntityESP.UpperTorso.From = toplefttorso
					EntityESP.UpperTorso.To = toprighttorso
					EntityESP.Torso.From = toptorso
					EntityESP.Torso.To = bottomtorso
					EntityESP.LowerTorso.From = bottomlefttorso
					EntityESP.LowerTorso.To = bottomrighttorso
					EntityESP.LeftArm.From = toplefttorso
					EntityESP.LeftArm.To = leftarm
					EntityESP.RightArm.From = toprighttorso
					EntityESP.RightArm.To = rightarm
					EntityESP.LeftLeg.From = bottomlefttorso
					EntityESP.LeftLeg.To = leftleg
					EntityESP.RightLeg.From = bottomrighttorso
					EntityESP.RightLeg.To = rightleg
				end)
			end
		end
	}

	ESP = Vanta.Categories.Render:CreateModule({
		Name = 'ESP',
		Function = function(callback)
			if callback then
				methodused = 'Drawing'..Method.Value
				if ESPRemoved[methodused] then
					ESP:Clean(entitylib.Events.EntityRemoved:Connect(ESPRemoved[methodused]))
				end
				if ESPAdded[methodused] then
					for _, entity in entitylib.List do
						if Reference[entity] then
							ESPRemoved[methodused](entity)
						end
						ESPAdded[methodused](entity)
					end
					ESP:Clean(entitylib.Events.EntityAdded:Connect(function(entity)
						if Reference[entity] then
							ESPRemoved[methodused](entity)
						end
						ESPAdded[methodused](entity)
					end))
				end
				if ESPUpdated[methodused] then
					ESP:Clean(entitylib.Events.EntityUpdated:Connect(ESPUpdated[methodused]))
					for _, entity in entitylib.List do
						ESPUpdated[methodused](entity)
					end
				end
				if ColorFunc[methodused] then
					ESP:Clean(Vanta.Categories.Friends.ColorUpdate.Event:Connect(function()
						ColorFunc[methodused](Color.Hue, Color.Sat, Color.Value)
					end))
				end
				if ESPLoop[methodused] then
					ESP:Clean(runService.RenderStepped:Connect(ESPLoop[methodused]))
				end
			else
				if ESPRemoved[methodused] then
					for entity in Reference do
						ESPRemoved[methodused](entity)
					end
				end
			end
		end,
		Tooltip = 'Extra Sensory Perception\nRenders an ESP on players.'
	})
	Targets = ESP:CreateTargets({
		Players = true,
		Function = function()
			if ESP.Enabled then
				ESP:Toggle()
				ESP:Toggle()
			end
		end
	})
	Method = ESP:CreateDropdown({
		Name = 'Mode',
		List = {'2D', '3D', 'Skeleton'},
		Function = function(val)
			if ESP.Enabled then
				ESP:Toggle()
				ESP:Toggle()
			end
			BoundingBox.Object.Visible = (val == '2D')
			Filled.Object.Visible = (val == '2D')
			HealthBar.Object.Visible = (val == '2D')
			Name.Object.Visible = (val == '2D')
			DisplayName.Object.Visible = Name.Object.Visible and Name.Enabled
			Background.Object.Visible = Name.Object.Visible and Name.Enabled
		end,
	})
	Color = ESP:CreateColorSlider({
		Name = 'Player Color',
		Function = function(hue, sat, val)
			if ESP.Enabled and ColorFunc[methodused] then
				ColorFunc[methodused](hue, sat, val)
			end
		end
	})
	BoundingBox = ESP:CreateToggle({
		Name = 'Bounding Box',
		Function = function()
			if ESP.Enabled then
				ESP:Toggle()
				ESP:Toggle()
			end
		end,
		Default = true,
		Darker = true
	})
	Filled = ESP:CreateToggle({
		Name = 'Filled',
		Function = function()
			if ESP.Enabled then
				ESP:Toggle()
				ESP:Toggle()
			end
		end,
		Darker = true
	})
	HealthBar = ESP:CreateToggle({
		Name = 'Health Bar',
		Function = function()
			if ESP.Enabled then
				ESP:Toggle()
				ESP:Toggle()
			end
		end,
		Darker = true
	})
	Name = ESP:CreateToggle({
		Name = 'Name',
		Function = function(callback)
			if ESP.Enabled then
				ESP:Toggle()
				ESP:Toggle()
			end
			DisplayName.Object.Visible = callback
			Background.Object.Visible = callback
		end,
		Darker = true
	})
	DisplayName = ESP:CreateToggle({
		Name = 'Use Displayname',
		Function = function()
			if ESP.Enabled then
				ESP:Toggle()
				ESP:Toggle()
			end
		end,
		Default = true,
		Darker = true
	})
	Background = ESP:CreateToggle({
		Name = 'Show Background',
		Function = function()
			if ESP.Enabled then
				ESP:Toggle()
				ESP:Toggle()
			end
		end,
		Darker = true
	})
	Teammates = ESP:CreateToggle({
		Name = 'Priority Only',
		Function = function()
			if ESP.Enabled then
				ESP:Toggle()
				ESP:Toggle()
			end
		end,
		Default = true,
		Tooltip = 'Hides teammates & non targetable entities'
	})
	Distance = ESP:CreateToggle({
		Name = 'Distance Check',
		Function = function(callback)
			DistanceLimit.Object.Visible = callback
		end
	})
	DistanceLimit = ESP:CreateSlider({
		Name = 'Max Distance',
		Min = 1,
		Max = 1000,
		Default = 300,
		Darker = true,
		Visible = false,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
end)

--Render/Tracers.lua
run(function()
	local Tracers
	local Targets
	local Color
	local Transparency
	local StartPosition
	local EndPosition
	local Teammates
	local DistanceColor
	local Distance
	local DistanceLimit
	local Behind
	local Reference = {}

	local function Added(entity)
		if not Targets.Players.Enabled and entity.Player then return end
		if not Targets.NPCs.Enabled and entity.NPC then return end
		if Teammates.Enabled and (not entity.Targetable) and (not entity.Friend) then return end
		if Vanta.ThreadFix then
			setthreadidentity(8)
		end

		local EntityTracer = Drawing.new('Line')
		EntityTracer.Thickness = 1
		EntityTracer.Transparency = 1 - Transparency.Value
		EntityTracer.Color = entitylib.getEntityColor(entity) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
		Reference[entity] = EntityTracer
	end

	local function Removed(entity)
		local v = Reference[entity]
		if v then
			if Vanta.ThreadFix then
				setthreadidentity(8)
			end
			Reference[entity] = nil
			pcall(function()
				v.Visible = false
				v:Remove()
			end)
		end
	end

	local function ColorFunc(hue, sat, val)
		if DistanceColor.Enabled then return end
		local tracerColor = Color3.fromHSV(hue, sat, val)
		for entity, EntityTracer in Reference do
			EntityTracer.Color = entitylib.getEntityColor(entity) or tracerColor
		end
	end

	local function Loop()
		local screenSize = Vanta.gui.AbsoluteSize
		local startVector = StartPosition.Value == 'Mouse' and inputService:GetMouseLocation() or Vector2.new(screenSize.X / 2, (StartPosition.Value == 'Middle' and screenSize.Y / 2 or screenSize.Y))

		for entity, EntityTracer in Reference do
			local distance = entitylib.isAlive and (entitylib.character.RootPart.Position - entity.RootPart.Position).Magnitude
			if Distance.Enabled and distance then
				if distance > DistanceLimit.Value then
					EntityTracer.Visible = false
					continue
				end
			end

			local pos = entity[EndPosition.Value == 'Torso' and 'RootPart' or 'Head'].Position
			local rootPos, rootVis = gameCamera:WorldToViewportPoint(pos)
			if not rootVis and Behind.Enabled then
				local tempPos = gameCamera.CFrame:PointToObjectSpace(pos)
				tempPos = CFrame.Angles(0, 0, (math.atan2(tempPos.Y, tempPos.X) + math.pi)):VectorToWorldSpace((CFrame.Angles(0, math.rad(89.9), 0):VectorToWorldSpace(Vector3.new(0, 0, -1))))
				rootPos = gameCamera:WorldToViewportPoint(gameCamera.CFrame:pointToWorldSpace(tempPos))
				rootVis = true
			end

			local endVector = Vector2.new(rootPos.X, rootPos.Y)
			EntityTracer.Visible = rootVis
			EntityTracer.From = startVector
			EntityTracer.To = endVector

			if DistanceColor.Enabled and distance then
				EntityTracer.Color = Color3.fromHSV(math.min((distance / 128) / 2.8, 0.4), 0.89, 0.75)
			end
		end
	end

	Tracers = Vanta.Categories.Render:CreateModule({
		Name = 'Tracers',
		Function = function(callback)
			if callback then
				Tracers:Clean(entitylib.Events.EntityRemoved:Connect(Removed))
				for _, entity in entitylib.List do
					if Reference[entity] then
						Removed(entity)
					end
					Added(entity)
				end
				Tracers:Clean(entitylib.Events.EntityAdded:Connect(function(entity)
					if Reference[entity] then
						Removed(entity)
					end
					Added(entity)
				end))
				Tracers:Clean(Vanta.Categories.Friends.ColorUpdate.Event:Connect(function()
					ColorFunc(Color.Hue, Color.Sat, Color.Value)
				end))
				Tracers:Clean(runService.RenderStepped:Connect(Loop))
			else
				for entity in Reference do
					Removed(entity)
				end
			end
		end,
		Tooltip = 'Renders tracers on players.'
	})
	Targets = Tracers:CreateTargets({
		Players = true,
		Function = function()
			if Tracers.Enabled then
				Tracers:Toggle()
				Tracers:Toggle()
			end
		end
	})
	StartPosition = Tracers:CreateDropdown({
		Name = 'Start Position',
		List = {'Middle', 'Bottom', 'Mouse'},
		Function = function()
			if Tracers.Enabled then
				Tracers:Toggle()
				Tracers:Toggle()
			end
		end
	})
	EndPosition = Tracers:CreateDropdown({
		Name = 'End Position',
		List = {'Head', 'Torso'},
		Function = function()
			if Tracers.Enabled then
				Tracers:Toggle()
				Tracers:Toggle()
			end
		end
	})
	Color = Tracers:CreateColorSlider({
		Name = 'Player Color',
		Function = function(hue, sat, val)
			if Tracers.Enabled then
				ColorFunc(hue, sat, val)
			end
		end
	})
	Transparency = Tracers:CreateSlider({
		Name = 'Transparency',
		Min = 0,
		Max = 1,
		Function = function(val)
			for _, tracer in Reference do
				tracer.Transparency = 1 - val
			end
		end,
		Decimal = 10
	})
	DistanceColor = Tracers:CreateToggle({
		Name = 'Color by distance',
		Function = function()
			if Tracers.Enabled then
				Tracers:Toggle()
				Tracers:Toggle()
			end
		end
	})
	Distance = Tracers:CreateToggle({
		Name = 'Distance Check',
		Function = function(callback)
			DistanceLimit.Object.Visible = callback
		end
	})
	DistanceLimit = Tracers:CreateSlider({
		Name = 'Max Distance',
		Min = 1,
		Max = 1000,
		Default = 300,
		Darker = true,
		Visible = false,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	Behind = Tracers:CreateToggle({
		Name = 'Behind',
		Default = true
	})
	Teammates = Tracers:CreateToggle({
		Name = 'Priority Only',
		Function = function()
			if Tracers.Enabled then
				Tracers:Toggle()
				Tracers:Toggle()
			end
		end,
		Default = true,
		Tooltip = 'Hides teammates & non targetable entities'
	})
end)

--Render/NameTags.lua
run(function()
	local NameTags
	local Targets
	local Color
	local Background
	local Stroke
	local DisplayName
	local Health
	local Distance
	local DrawingToggle
	local Scale
	local FontOption
	local Teammates
	local FriendBorder
	local DistanceCheck
	local DistanceLimit
	local Strings, Sizes, Reference = {}, {}, {}
	local Folder = Instance.new('Folder')
	Folder.Parent = Vanta.gui
	local methodused

	local Added = {
		Normal = function(entity)
			if not Targets.Players.Enabled and entity.Player then return end
			if not Targets.NPCs.Enabled and entity.NPC then return end
			if Teammates.Enabled and (not entity.Targetable) and (not entity.Friend) then return end
			if Vanta.ThreadFix then
				setthreadidentity(8)
			end

			Strings[entity] = entity.Player and whitelist:tag(entity.Player, true, true)..(DisplayName.Enabled and entity.Player.DisplayName or entity.Player.Name) or entity.Character.Name

			if Health.Enabled then
				local healthColor = Color3.fromHSV(math.clamp(entity.Health / entity.MaxHealth, 0, 1) / 2.5, 0.89, 0.75)
				Strings[entity] = Strings[entity]..' <font color="#'..healthColor:ToHex()..'">'..math.round(entity.Health)..'</font>'
			end

			if Distance.Enabled then
				Strings[entity] = '<font color="#55ff55">[</font><font color="#ffffff">%s</font><font color="#55ff55">]</font> '..Strings[entity]
			end

			local nametag = Instance.new('TextLabel')
			nametag.TextSize = 14 * Scale.Value
			nametag.FontFace = FontOption.Value
			local size = getTextBounds(removeTags(Strings[entity]), nametag.TextSize, nametag.FontFace, Vector2.new(100000, 100000))
			nametag.Name = entity.Player and entity.Player.Name or entity.Character.Name
			nametag.Size = UDim2.fromOffset(size.X + 8, size.Y + 7)
			nametag.AnchorPoint = Vector2.new(0.5, 1)
			nametag.BackgroundColor3 = Color3.new()
			nametag.BackgroundTransparency = Background.Value
			nametag.TextStrokeTransparency = Stroke.Value
			nametag.BorderSizePixel = 0
			nametag.Visible = false
			nametag.Text = Strings[entity]
			nametag.TextColor3 = entitylib.getEntityColor(entity) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
			nametag.RichText = true
			nametag.Parent = Folder

			if FriendBorder.Enabled and not entity.Targetable then
				nametag.BorderSizePixel = 2
				nametag.BorderColor3 = Color3.new(0, 1, 0)
			end

			Reference[entity] = nametag
		end,
		Drawing = function(entity)
			if not Targets.Players.Enabled and entity.Player then return end
			if not Targets.NPCs.Enabled and entity.NPC then return end
			if Teammates.Enabled and (not entity.Targetable) and (not entity.Friend) then return end

			local nametag = {}
			nametag.BG = Drawing.new('Square')
			nametag.BG.Filled = true
			nametag.BG.Transparency = 1 - Background.Value
			nametag.BG.Color = Color3.new()
			nametag.BG.ZIndex = 1
			nametag.Text = Drawing.new('Text')
			nametag.Text.Size = 15 * Scale.Value
			nametag.Text.Font = 0
			nametag.Text.ZIndex = 2
			Strings[entity] = entity.Player and whitelist:tag(entity.Player, true)..(DisplayName.Enabled and entity.Player.DisplayName or entity.Player.Name) or entity.Character.Name

			if Health.Enabled then
				Strings[entity] = Strings[entity]..' '..math.round(entity.Health)
			end

			if Distance.Enabled then
				Strings[entity] = '[%s] '..Strings[entity]
			end

			nametag.Text.Text = Strings[entity]
			nametag.Text.Color = entitylib.getEntityColor(entity) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
			nametag.BG.Size = Vector2.new(nametag.Text.TextBounds.X + 8, nametag.Text.TextBounds.Y + 7)
			Reference[entity] = nametag
		end
	}

	local Removed = {
		Normal = function(entity)
			local v = Reference[entity]
			if v then
				if Vanta.ThreadFix then
					setthreadidentity(8)
				end
				Reference[entity] = nil
				Strings[entity] = nil
				Sizes[entity] = nil
				v:Destroy()
			end
		end,
		Drawing = function(entity)
			local v = Reference[entity]
			if v then
				if Vanta.ThreadFix then
					setthreadidentity(8)
				end
				Reference[entity] = nil
				Strings[entity] = nil
				Sizes[entity] = nil
				for _, obj in v do
					pcall(function()
						obj.Visible = false
						obj:Remove()
					end)
				end
			end
		end
	}

	local Updated = {
		Normal = function(entity)
			local nametag = Reference[entity]
			if nametag then
				if Vanta.ThreadFix then
					setthreadidentity(8)
				end
				Sizes[entity] = nil
				Strings[entity] = entity.Player and whitelist:tag(entity.Player, true, true)..(DisplayName.Enabled and entity.Player.DisplayName or entity.Player.Name) or entity.Character.Name

				if Health.Enabled then
					local color = Color3.fromHSV(math.clamp(entity.Health / entity.MaxHealth, 0, 1) / 2.5, 0.89, 0.75)
					Strings[entity] = Strings[entity]..' <font color="#'..color:ToHex()..'">'..math.round(entity.Health)..'</font>'
				end

				if Distance.Enabled then
					Strings[entity] = '<font color="#55ff55">[</font><font color="#ffffff">%s</font><font color="#55ff55">]</font> '..Strings[entity]
				end

				local size = getTextBounds(removeTags(Strings[entity]), nametag.TextSize, nametag.FontFace, Vector2.new(100000, 100000))
				nametag.Size = UDim2.fromOffset(size.X + 8, size.Y + 7)
				nametag.Text = Strings[entity]
			end
		end,
		Drawing = function(entity)
			local nametag = Reference[entity]
			if nametag then
				if Vanta.ThreadFix then
					setthreadidentity(8)
				end
				Sizes[entity] = nil
				Strings[entity] = entity.Player and whitelist:tag(entity.Player, true)..(DisplayName.Enabled and entity.Player.DisplayName or entity.Player.Name) or entity.Character.Name

				if Health.Enabled then
					Strings[entity] = Strings[entity]..' '..math.round(entity.Health)
				end

				if Distance.Enabled then
					Strings[entity] = '[%s] '..Strings[entity]
					nametag.Text.Text = entitylib.isAlive and string.format(Strings[entity], math.floor((entitylib.character.RootPart.Position - entity.RootPart.Position).Magnitude)) or Strings[entity]
				else
					nametag.Text.Text = Strings[entity]
				end

				nametag.BG.Size = Vector2.new(nametag.Text.TextBounds.X + 8, nametag.Text.TextBounds.Y + 7)
				nametag.Text.Color = entitylib.getEntityColor(entity) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
			end
		end
	}

	local ColorFunc = {
		Normal = function(hue, sat, val)
			local color = Color3.fromHSV(hue, sat, val)
			for entity, v in Reference do
				v.TextColor3 = entitylib.getEntityColor(entity) or color
			end
		end,
		Drawing = function(hue, sat, val)
			local color = Color3.fromHSV(hue, sat, val)
			for entity, v in Reference do
				v.Text.Color = entitylib.getEntityColor(entity) or color
			end
		end
	}

	local Loop = {
		Normal = function()
			for entity, nametag in Reference do
				if DistanceCheck.Enabled then
					local distance = entitylib.isAlive and (entitylib.character.RootPart.Position - entity.RootPart.Position).Magnitude or math.huge
					if distance > DistanceLimit.Value then
						nametag.Visible = false
						continue
					end
				end

				local headPos, headVis = gameCamera:WorldToViewportPoint(entity.RootPart.Position + Vector3.new(0, entity.HipHeight + 1, 0))
				nametag.Visible = headVis
				if not headVis then
					continue
				end

				if Distance.Enabled then
					local mag = entitylib.isAlive and math.floor((entitylib.character.RootPart.Position - entity.RootPart.Position).Magnitude) or 0
					if Sizes[entity] ~= mag then
						nametag.Text = string.format(Strings[entity], mag)
						local ize = getTextBounds(removeTags(nametag.Text), nametag.TextSize, nametag.FontFace, Vector2.new(100000, 100000))
						nametag.Size = UDim2.fromOffset(ize.X + 8, ize.Y + 7)
						Sizes[entity] = mag
					end
				end

				nametag.Position = UDim2.fromOffset(headPos.X, headPos.Y)
			end
		end,
		Drawing = function()
			for entity, nametag in Reference do
				if DistanceCheck.Enabled then
					local distance = entitylib.isAlive and (entitylib.character.RootPart.Position - entity.RootPart.Position).Magnitude or math.huge
					if distance > DistanceLimit.Value then
						nametag.Text.Visible = false
						nametag.BG.Visible = false
						continue
					end
				end

				local headPos, headVis = gameCamera:WorldToViewportPoint(entity.RootPart.Position + Vector3.new(0, entity.HipHeight + 1, 0))
				nametag.Text.Visible = headVis
				nametag.BG.Visible = headVis
				if not headVis then
					continue
				end

				if Distance.Enabled then
					local mag = entitylib.isAlive and math.floor((entitylib.character.RootPart.Position - entity.RootPart.Position).Magnitude) or 0
					if Sizes[entity] ~= mag then
						nametag.Text.Text = string.format(Strings[entity], mag)
						nametag.BG.Size = Vector2.new(nametag.Text.TextBounds.X + 8, nametag.Text.TextBounds.Y + 7)
						Sizes[entity] = mag
					end
				end

				nametag.BG.Position = Vector2.new(headPos.X - (nametag.BG.Size.X / 2), headPos.Y - nametag.BG.Size.Y)
				nametag.Text.Position = nametag.BG.Position + Vector2.new(4, 3)
			end
		end
	}

	NameTags = Vanta.Categories.Render:CreateModule({
		Name = 'NameTags',
		Function = function(callback)
			if callback then
				methodused = DrawingToggle.Enabled and 'Drawing' or 'Normal'
				if Removed[methodused] then
					NameTags:Clean(entitylib.Events.EntityRemoved:Connect(Removed[methodused]))
				end
				if Added[methodused] then
					for _, entity in entitylib.List do
						if Reference[entity] then
							Removed[methodused](entity)
						end
						Added[methodused](entity)
					end
					NameTags:Clean(entitylib.Events.EntityAdded:Connect(function(entity)
						if Reference[entity] then
							Removed[methodused](entity)
						end
						Added[methodused](entity)
					end))
				end
				if Updated[methodused] then
					NameTags:Clean(entitylib.Events.EntityUpdated:Connect(Updated[methodused]))
					for _, entity in entitylib.List do
						Updated[methodused](entity)
					end
				end
				if ColorFunc[methodused] then
					NameTags:Clean(Vanta.Categories.Friends.ColorUpdate.Event:Connect(function()
						ColorFunc[methodused](Color.Hue, Color.Sat, Color.Value)
					end))
				end
				if Loop[methodused] then
					NameTags:Clean(runService.RenderStepped:Connect(Loop[methodused]))
				end
			else
				if Removed[methodused] then
					for entity in Reference do
						Removed[methodused](entity)
					end
				end
			end
		end,
		Tooltip = 'Renders nametags on entities through walls.'
	})
	Targets = NameTags:CreateTargets({
		Players = true,
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end
	})
	FontOption = NameTags:CreateFont({
		Name = 'Font',
		Blacklist = 'Arial',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end
	})
	Color = NameTags:CreateColorSlider({
		Name = 'Player Color',
		Function = function(hue, sat, val)
			if NameTags.Enabled and ColorFunc[methodused] then
				ColorFunc[methodused](hue, sat, val)
			end
		end
	})
	Scale = NameTags:CreateSlider({
		Name = 'Scale',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end,
		Default = 1,
		Min = 0.1,
		Max = 1.5,
		Decimal = 10
	})
	Background = NameTags:CreateSlider({
		Name = 'Transparency',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end,
		Default = 0.5,
		Min = 0,
		Max = 1,
		Decimal = 10
	})
	Stroke = NameTags:CreateSlider({
		Name = 'Stroke Transparency',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end,
		Default = 1,
		Min = 0,
		Max = 1,
		Decimal = 10
	})
	Health = NameTags:CreateToggle({
		Name = 'Health',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end
	})
	Distance = NameTags:CreateToggle({
		Name = 'Distance',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end
	})
	DisplayName = NameTags:CreateToggle({
		Name = 'Use Displayname',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end,
		Default = true
	})
	Teammates = NameTags:CreateToggle({
		Name = 'Priority Only',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end,
		Default = true,
		Tooltip = 'Hides teammates & non targetable entities'
	})
	FriendBorder = NameTags:CreateToggle({
		Name = 'Friendly Border',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end,
		Tooltip = 'Apply an outline over the entire nametag signaling a friendly entity.'
	})
	DrawingToggle = NameTags:CreateToggle({
		Name = 'Drawing',
		Function = function()
			if NameTags.Enabled then
				NameTags:Toggle()
				NameTags:Toggle()
			end
		end
	})
	DistanceCheck = NameTags:CreateToggle({
		Name = 'Distance Check',
		Function = function(callback)
			DistanceLimit.Object.Visible = callback
		end
	})
	DistanceLimit = NameTags:CreateSlider({
		Name = 'Max Distance',
		Min = 1,
		Max = 1000,
		Default = 300,
		Darker = true,
		Visible = false,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
end)

--Render/Chams.lua
run(function()
	local Chams
	local Targets
	local Mode
	local FillColor
	local OutlineColor
	local FillTransparency
	local OutlineTransparency
	local Teammates
	local Walls
	local Reference = {}
	local Threads = {}
	local Folder = Instance.new('Folder')
	Folder.Parent = Vanta.holder
	local Frame

	local function Added(entity)
		if not Targets.Players.Enabled and entity.Player then return end
		if not Targets.NPCs.Enabled and entity.NPC then return end
		if Teammates.Enabled and (not entity.Targetable) and (not entity.Friend) then return end
		if Vanta.ThreadFix then
			setthreadidentity(8)
		end

		if Mode.Value == 'Highlight' then
			local cham = Instance.new('Highlight')
			cham.Adornee = entity.Character
			cham.DepthMode = Enum.HighlightDepthMode[Walls.Enabled and 'AlwaysOnTop' or 'Occluded']
			cham.FillColor = entitylib.getEntityColor(entity) or Color3.fromHSV(FillColor.Hue, FillColor.Sat, FillColor.Value)
			cham.OutlineColor = Color3.fromHSV(OutlineColor.Hue, OutlineColor.Sat, OutlineColor.Value)
			cham.FillTransparency = FillTransparency.Value
			cham.OutlineTransparency = OutlineTransparency.Value
			cham.Parent = Folder
			Reference[entity] = cham
		elseif Mode.Value == 'ViewportFrame' then
			if Threads[entity] then
				task.cancel(Threads[entity])
			end

			Threads[entity] = task.spawn(function()
				if entity.Player and entity.SpawnTime > os.clock() then
					entity.Player.CharacterAppearanceLoaded:Wait()
				end

				entity.Character.Archivable = true
				local clone = entity.Character:Clone()
				for _, scr in clone:GetDescendants() do
					if scr:IsA('LocalScript') or scr:IsA('Tool') then
						scr:Destroy()
					end
				end
				entity.Character.Archivable = false
				clone.Parent = Frame.WorldModel

				local animator = clone:FindFirstChildWhichIsA('Animator', true)
				local oanim = entity.Character:FindFirstChildWhichIsA('Animator', true)
				if animator and oanim then
					animator:SynchronizeWith(oanim)
				end

				Threads[entity] = nil
				Reference[entity] = {
					Character = clone,
					Root = clone:FindFirstChild('HumanoidRootPart')
				}
			end)
		else
			local chams = {}
			for _, part in entity.Character:GetChildren() do
				if part:IsA('BasePart') and (entity.NPC or part.Name:find('Arm') or part.Name:find('Leg') or part.Name:find('Hand') or part.Name:find('Feet') or part.Name:find('Torso') or part.Name == 'Head') then
					local box = Instance.new(part.Name == 'Head' and 'SphereHandleAdornment' or 'BoxHandleAdornment')
					if part.Name == 'Head' then
						box.Radius = 0.75
					else
						box.Size = part.Size
					end

					box.AlwaysOnTop = Walls.Enabled
					box.Adornee = part
					box.ZIndex = 0
					box.Transparency = FillTransparency.Value
					box.Color3 = entitylib.getEntityColor(entity) or Color3.fromHSV(FillColor.Hue, FillColor.Sat, FillColor.Value)
					box.Parent = Folder
					table.insert(chams, box)
				end
			end

			Reference[entity] = chams
		end
	end

	local function Removed(entity)
		if Reference[entity] then
			if Vanta.ThreadFix then
				setthreadidentity(8)
			end

			if Threads[entity] then
				task.cancel(Threads[entity])
				Threads[entity] = nil
			end

			if type(Reference[entity]) == 'table' then
				for _, entry in Reference[entity] do
					entry:Destroy()
				end

				table.clear(Reference[entity])
			else
				Reference[entity]:Destroy()
			end

			Reference[entity] = nil
		end
	end

	Chams = Vanta.Categories.Render:CreateModule({
		Name = 'Chams',
		Function = function(callback)
			if callback then
				if Mode.Value == 'ViewportFrame' then
					Frame = Instance.new('ViewportFrame')
					Frame.BackgroundTransparency = 1
					Frame.CurrentCamera = gameCamera
					Frame.Size = UDim2.fromScale(1, 1)
					Frame.Parent = Vanta.gui
					Chams:Clean(Frame)
					local holder = Instance.new('WorldModel')
					holder.Parent = Frame

					Chams:Clean(runService.RenderStepped:Connect(function()
						for entity, entry in Reference do
							entry.Root.CFrame = entity.RootPart.CFrame
						end
					end))
				end

				Chams:Clean(entitylib.Events.EntityRemoved:Connect(Removed))
				Chams:Clean(entitylib.Events.EntityAdded:Connect(function(ent)
					if Reference[ent] then
						Removed(ent)
					end
					Added(ent)
				end))

				Chams:Clean(Vanta.Categories.Friends.ColorUpdate.Event:Connect(function()
					for entity, entry in Reference do
						local color = entitylib.getEntityColor(entity) or Color3.fromHSV(FillColor.Hue, FillColor.Sat, FillColor.Value)
						if type(entry) == 'table' then
							if entry.Root then continue end
							for _, handle in entry do
								handle.Color3 = color
							end
						else
							entry.FillColor = color
						end
					end
				end))

				for _, entity in entitylib.List do
					if Reference[entity] then
						Removed(entity)
					end

					Added(entity)
				end
			else
				for entity in Reference do
					Removed(entity)
				end

				for _, thread in Threads do
					task.cancel(thread)
				end

				table.clear(Threads)
			end
		end,
		Tooltip = 'Render players through walls.'
	})
	Targets = Chams:CreateTargets({
		Players = true,
		Function = function()
			if Chams.Enabled then
				Chams:Toggle()
				Chams:Toggle()
			end
		end
	})
	Mode = Chams:CreateDropdown({
		Name = 'Mode',
		List = {'Highlight', 'BoxHandles', 'ViewportFrame'},
		Function = function(val)
			OutlineColor.Object.Visible = val == 'Highlight'
			OutlineTransparency.Object.Visible = val == 'Highlight'
			FillTransparency.Object.Visible = val ~= 'ViewportFrame'
			FillColor.Object.Visible = val ~= 'ViewportFrame'
			Walls.Object.Visible = val ~= 'ViewportFrame'

			if Chams.Enabled then
				Chams:Toggle()
				Chams:Toggle()
			end
		end
	})
	FillColor = Chams:CreateColorSlider({
		Name = 'Color',
		Function = function(hue, sat, val)
			for entity, entry in Reference do
				local color = entitylib.getEntityColor(entity) or Color3.fromHSV(hue, sat, val)

				if type(entry) == 'table' then
					if entry.Root then continue end
					for _, handle in entry do
						handle.Color3 = color
					end
				else
					entry.FillColor = color
				end
			end
		end
	})
	OutlineColor = Chams:CreateColorSlider({
		Name = 'Outline Color',
		DefaultSat = 0,
		Function = function(hue, sat, val)
			for _, entry in Reference do
				if type(entry) ~= 'table' then
					entry.OutlineColor = Color3.fromHSV(hue, sat, val)
				end
			end
		end,
		Darker = true
	})
	FillTransparency = Chams:CreateSlider({
		Name = 'Transparency',
		Min = 0,
		Max = 1,
		Default = 0.5,
		Function = function(val)
			for _, entry in Reference do
				if type(entry) == 'table' then
					if entry.Root then continue end
					for _, handle in entry do
						handle.Transparency = val
					end
				else
					entry.FillTransparency = val
				end
			end
		end,
		Decimal = 10
	})
	OutlineTransparency = Chams:CreateSlider({
		Name = 'Outline Transparency',
		Min = 0,
		Max = 1,
		Default = 0.5,
		Function = function(val)
			for _, entry in Reference do
				if type(entry) ~= 'table' then
					entry.OutlineTransparency = val
				end
			end
		end,
		Decimal = 10,
		Darker = true
	})
	Walls = Chams:CreateToggle({
		Name = 'Render Walls',
		Function = function(callback)
			for _, entry in Reference do
				if type(entry) == 'table' then
					if entry.Root then continue end
					for _, handle in entry do
						handle.AlwaysOnTop = callback
					end
				else
					entry.DepthMode = Enum.HighlightDepthMode[callback and 'AlwaysOnTop' or 'Occluded']
				end
			end
		end,
		Default = true
	})
	Teammates = Chams:CreateToggle({
		Name = 'Priority Only',
		Function = function()
			if Chams.Enabled then
				Chams:Toggle()
				Chams:Toggle()
			end
		end,
		Default = true,
		Tooltip = 'Hides teammates & non targetable entities'
	})
end)

--Render/Radar.lua
run(function()
	local radarIcon = ''
	pcall(function()
		radarIcon = Vanta.Libraries.getasset('VantaV2/assets/radar.png') or ''
	end)
	local Radar
	local Targets
	local DotStyle
	local Scale
	local PlayerColor
	local Clamp
	local Reference = {}
	local bkg

	local function Added(entity)
		if not Targets.Players.Enabled and entity.Player then return end
		if not Targets.NPCs.Enabled and entity.NPC then return end
		if (not entity.Targetable) and (not entity.Friend) then return end
		if Vanta.ThreadFix then
			setthreadidentity(8)
		end

		local dot = Instance.new('Frame')
		dot.Size = UDim2.fromOffset(4, 4)
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.BackgroundColor3 = entitylib.getEntityColor(entity) or Color3.fromHSV(PlayerColor.Hue, PlayerColor.Sat, PlayerColor.Value)
		dot.Parent = bkg
		local corner = Instance.new('UICorner')
		corner.CornerRadius = UDim.new(DotStyle.Value == 'Circles' and 1 or 0, 0)
		corner.Parent = dot
		local stroke = Instance.new('UIStroke')
		stroke.Color = Color3.new()
		stroke.Thickness = 1
		stroke.Transparency = 0.8
		stroke.Parent = dot
		Reference[entity] = dot
	end

	local function Removed(entity)
		local v = Reference[entity]
		if v then
			if Vanta.ThreadFix then
				setthreadidentity(8)
			end
			Reference[entity] = nil
			v:Destroy()
		end
	end

	Radar = Vanta:CreateOverlay({
		Name = 'Radar',
		Icon = radarIcon,
		Size = UDim2.fromOffset(14, 14),
		Position = UDim2.fromOffset(12, 13),
		Function = function(callback)
			if callback then
				Radar:Clean(entitylib.Events.EntityRemoved:Connect(Removed))
				for _, entity in entitylib.List do
					if Reference[entity] then
						Removed(entity)
					end
					Added(entity)
				end

				Radar:Clean(entitylib.Events.EntityAdded:Connect(function(entity)
					if Reference[entity] then
						Removed(entity)
					end
					Added(entity)
				end))

				Radar:Clean(Vanta.Categories.Friends.ColorUpdate.Event:Connect(function()
					for entity, dot in Reference do
						dot.BackgroundColor3 = entitylib.getEntityColor(entity) or Color3.fromHSV(PlayerColor.Hue, PlayerColor.Sat, PlayerColor.Value)
					end
				end))

				Radar:Clean(runService.RenderStepped:Connect(function()
					for entity, dot in Reference do
						if entitylib.isAlive then
							local dt = CFrame.lookAlong(entitylib.character.RootPart.Position, gameCamera.CFrame.LookVector * Vector3.new(1, 0, 1)):PointToObjectSpace(entity.RootPart.Position) * Scale.Value
							dot.Position = UDim2.fromOffset(Clamp.Enabled and math.clamp(108 + dt.X, 2, 214) or 108 + dt.X, Clamp.Enabled and math.clamp(108 + dt.Z, 8, 214) or 108 + dt.Z)
						end
					end
				end))
			else
				for entity in Reference do
					Removed(entity)
				end
			end
		end
	})
	Targets = Radar:CreateTargets({
		Players = true,
		Function = function()
			if Radar.Button.Enabled then
				Radar.Button:Toggle()
				Radar.Button:Toggle()
			end
		end
	})
	DotStyle = Radar:CreateDropdown({
		Name = 'Dot Style',
		List = {'Circles', 'Squares'},
		Function = function(val)
			for _, dot in Reference do
				dot.UICorner.CornerRadius = UDim.new(val == 'Circles' and 1 or 0, 0)
			end
		end
	})
	Scale = Radar:CreateSlider({
		Name = 'Scale',
		Min = 0,
		Max = 2,
		Default = 1,
		Decimal = 10
	})
	PlayerColor = Radar:CreateColorSlider({
		Name = 'Player Color',
		Function = function(hue, sat, val)
			for ent, dot in Reference do
				dot.BackgroundColor3 = entitylib.getEntityColor(ent) or Color3.fromHSV(hue, sat, val)
			end
		end
	})
	bkg = Instance.new('Frame')
	bkg.Size = UDim2.fromOffset(216, 216)
	bkg.Position = UDim2.fromOffset(2, 2)
	bkg.BackgroundColor3 = Color3.new()
	bkg.BackgroundTransparency = 0.5
	bkg.ClipsDescendants = true
	bkg.Parent = Radar.Children
	local corner = Instance.new('UICorner')
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = bkg
	local stroke = Instance.new('UIStroke')
	stroke.Thickness = 2
	stroke.Color = Color3.new()
	stroke.Transparency = 0.4
	stroke.Parent = bkg
	local line1 = Instance.new('Frame')
	line1.Size = UDim2.new(0, 2, 1, 0)
	line1.Position = UDim2.fromScale(0.5, 0.5)
	line1.AnchorPoint = Vector2.new(0.5, 0.5)
	line1.ZIndex = 0
	line1.BackgroundColor3 = Color3.new(1, 1, 1)
	line1.BackgroundTransparency = 0.5
	line1.BorderSizePixel = 0
	line1.Parent = bkg
	local line2 = line1:Clone()
	line2.Size = UDim2.new(1, 0, 0, 2)
	line2.Parent = bkg
	local bar = Instance.new('Frame')
	bar.Size = UDim2.new(1, -6, 0, 4)
	bar.Position = UDim2.fromOffset(3, 0)
	bar.BackgroundColor3 = Color3.fromHSV(0.44, 1, 1)
	bar.Parent = bkg
	local barcorner = Instance.new('UICorner')
	barcorner.CornerRadius = UDim.new(0, 8)
	barcorner.Parent = bar
	Radar:CreateColorSlider({
		Name = 'Bar Color',
		Function = function(hue, sat, val)
			bar.BackgroundColor3 = Color3.fromHSV(hue, sat, val)
		end
	})
	Radar:CreateToggle({
		Name = 'Show Background',
		Default = true,
		Function = function(callback)
			bkg.BackgroundTransparency = callback and 0.5 or 1
			bar.BackgroundTransparency = callback and 0 or 1
			stroke.Transparency = callback and 0.4 or 1
		end
	})
	Radar:CreateToggle({
		Name = 'Show Cross',
		Default = true,
		Function = function(callback)
			line1.BackgroundTransparency = callback and 0.5 or 1
			line2.BackgroundTransparency = callback and 0.5 or 1
		end
	})
	Clamp = Radar:CreateToggle({
		Name = 'Clamp Radar',
		Default = true
	})
end)

--Render/Fullbright.lua
run(function()
	local lightingService = cloneref(game:GetService('Lighting'))
	local Fullbright
	local Mode
	local oldsettings = {}
	local flag

	local function ChangeLighting(prop)
		if flag then
			return
		end

		flag = true
		lightingService.Ambient = Color3.new(1, 1, 1)
		lightingService.OutdoorAmbient = Color3.new(1, 1, 1)
		lightingService.Brightness = 3
		runService.RenderStepped:Wait()
		flag = false
	end

	Fullbright = Vanta.Categories.Render:CreateModule({
		Name = 'Fullbright',
		Function = function(callback)
			if callback then
				if Mode.Value == 'Lighting' then
					for _, v in {'Ambient', 'OutdoorAmbient', 'Brightness'} do
						oldsettings[v] = lightingService[v]
					end

					Fullbright:Clean(lightingService.Changed:Connect(ChangeLighting))
					task.spawn(ChangeLighting)
				else
					local inst = Instance.new('PointLight')
					inst.Range = 1000
					Fullbright:Clean(inst)

					repeat
						inst.Parent = entitylib.isAlive and entitylib.character.RootPart or nil
						task.wait(0.1)
					until not Fullbright.Enabled
				end
			else
				flag = false
				for i, v in oldsettings do
					lightingService[i] = v
				end
				table.clear(oldsettings)
			end
		end,
		Tooltip = 'Increase the lighting of the world around you.'
	})
	Mode = Fullbright:CreateDropdown({
		Name = 'Mode',
		List = {'Lighting', 'PointLight'},
		Function = function()
			if Fullbright.Enabled then
				Fullbright:Toggle()
				Fullbright:Toggle()
			end
		end
	})
end)

--Render/Health.lua
run(function()
	local Health
	local Size
	local Stroke
	local Offset
	local FontOption
	local label

	Health = Vanta.Categories.Render:CreateModule({
		Name = 'Health',
		Function = function(callback)
			if callback then
				label = Instance.new('TextLabel')
				label.Size = UDim2.fromOffset(100, 20)
				label.Position = UDim2.new(0.5, 6, 0.5, Offset.Value)
				label.AnchorPoint = Vector2.new(0.5, 0)
				label.BackgroundTransparency = 1
				label.Text = '100 ❤️'
				label.TextSize = Size.Value
				label.TextStrokeTransparency = Stroke.Value
				label.FontFace = FontOption.Value
				label.Parent = Vanta.gui
				Health:Clean(label)

				repeat
					label.Text = entitylib.isAlive and math.round(entitylib.character.Humanoid.Health)..' ❤️' or ''
					label.TextColor3 = entitylib.isAlive and Color3.fromHSV((entitylib.character.Humanoid.Health / entitylib.character.Humanoid.MaxHealth) / 2.8, 0.86, 1) or Color3.new()
					task.wait()
				until not Health.Enabled
			else
				label = nil
			end
		end,
		Tooltip = 'Displays your health in the center of your screen.'
	})
	FontOption = Health:CreateFont({
		Name = 'Font',
		Blacklist = 'Arial',
		Function = function(value)
			if label then
				label.FontFace =value
			end
		end
	})
	Size = Health:CreateSlider({
		Name = 'Size',
		Min = 1,
		Max = 30,
		Default = 18,
		Function = function(value)
			if label then
				label.TextSize = value
			end
		end
	})
	Stroke = Health:CreateSlider({
		Name = 'Stroke Transparency',
		Function = function(value)
			if label then
				label.TextStrokeTransparency = value
			end
		end,
		Default = 1,
		Min = 0,
		Max = 1,
		Decimal = 10
	})
	Offset = Health:CreateSlider({
		Name = 'Y Offset',
		Min = 0,
		Max = 100,
		Default = 30,
		Function = function(value)
			if label then
				label.Position = UDim2.new(0.5, 6, 0.5, value)
			end
		end
	})
end)

--Render/Waypoints.lua
run(function()
	local Waypoints
	local FontOption
	local List
	local Color
	local Scale
	local Background
	local Stroke
	local WaypointFolder = Instance.new('Folder')
	WaypointFolder.Parent = Vanta.holder

	Waypoints = Vanta.Categories.Render:CreateModule({
		Name = 'Waypoints',
		Function = function(callback)
			if callback then
				for _, data in List.ListEnabled do
					local split = data:split('/')
					local tagSize = getTextBounds(removeTags(split[2]), 14 * Scale.Value, FontOption.Value, Vector2.new(100000, 100000))
					local billboard = Instance.new('BillboardGui')
					billboard.AlwaysOnTop = true
					billboard.Size = UDim2.fromOffset(tagSize.X + 8, tagSize.Y + 7)
					billboard.StudsOffsetWorldSpace = Vector3.new(unpack(split[1]:split(',')))
					billboard.Parent = WaypointFolder
					local tag = Instance.new('TextLabel')
					tag.BackgroundColor3 = Color3.new()
					tag.BackgroundTransparency = Background.Value
					tag.BorderSizePixel = 0
					tag.FontFace = FontOption.Value
					tag.RichText = true
					tag.Size = billboard.Size
					tag.Text = split[2]
					tag.TextColor3 = Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
					tag.TextSize = 14 * Scale.Value
					tag.TextStrokeTransparency = Stroke.Value
					tag.Visible = true
					tag.Parent = billboard
				end
			else
				WaypointFolder:ClearAllChildren()
			end
		end,
		Tooltip = 'Mark certain spots with a visual indicator.'
	})
	FontOption = Waypoints:CreateFont({
		Name = 'Font',
		Blacklist = 'Arial',
		Function = function()
			if Waypoints.Enabled then
				Waypoints:Toggle()
				Waypoints:Toggle()
			end
		end,
	})
	List = Waypoints:CreateTextList({
		Name = 'Points',
		Placeholder = '(x, y, z/name)',
		Function = function()
			if Waypoints.Enabled then
				Waypoints:Toggle()
				Waypoints:Toggle()
			end
		end,
		TextFunction = function(text)
			if not text:find('/') then
				local pos = entitylib.character.RootPart.Position // 1
				return pos.X..','..pos.Y..','..pos.Z..'/'..text
			end
		end
	})
	Color = Waypoints:CreateColorSlider({
		Name = 'Color',
		Function = function(hue, sat, val)
			for _, v in WaypointFolder:GetChildren() do
				v.TextLabel.TextColor3 = Color3.fromHSV(hue, sat, val)
			end
		end
	})
	Scale = Waypoints:CreateSlider({
		Name = 'Scale',
		Function = function()
			if Waypoints.Enabled then
				Waypoints:Toggle()
				Waypoints:Toggle()
			end
		end,
		Default = 1,
		Min = 0.1,
		Max = 1.5,
		Decimal = 10
	})
	Background = Waypoints:CreateSlider({
		Name = 'Transparency',
		Function = function()
			if Waypoints.Enabled then
				Waypoints:Toggle()
				Waypoints:Toggle()
			end
		end,
		Default = 0.5,
		Min = 0,
		Max = 1,
		Decimal = 10
	})
	Stroke = Waypoints:CreateSlider({
		Name = 'Stroke Transparency',
		Function = function()
			if Waypoints.Enabled then
				Waypoints:Toggle()
				Waypoints:Toggle()
			end
		end,
		Default = 1,
		Min = 0,
		Max = 1,
		Decimal = 10
	})
end)

--Blatant/AntiFall.lua
run(function()
	local AntiFall
	local Method
	local Mode
	local Material
	local Color
	local Value
	local rayCheck = RaycastParams.new()
	rayCheck.RespectCanCollide = true
	local part

	AntiFall = Vanta.Categories.Blatant:CreateModule({
		Name = 'AntiFall',
		Function = function(callback)
			if callback then
				if Method.Value == 'Part' then
					local debounce = os.clock()
					part = Instance.new('Part')
					part.Anchored = true
					part.Color = Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
					part.CanCollide = Mode.Value == 'Collide'
					part.CanQuery = false
					part.Material = Enum.Material[Material.Value]
					part.Size = Vector3.new(10000, 1, 10000)
					part.Transparency = 1 - Color.Opacity
					part.Parent = workspace

					AntiFall:Clean(part)
					AntiFall:Clean(part.Touched:Connect(function(touched)
						if touched:IsDescendantOf(lplr.Character) and entitylib.isAlive and debounce < os.clock() then
							local root = entitylib.character.RootPart
							debounce = os.clock() + 0.1

							if Mode.Value == 'Velocity' then
								root.AssemblyLinearVelocity = Vector3.new(root.AssemblyLinearVelocity.X, Value.Value, root.AssemblyLinearVelocity.Z)
							elseif Mode.Value == 'Impulse' then
								root:ApplyImpulse(Vector3.new(0, (Value.Value - root.AssemblyLinearVelocity.Y), 0) * root.AssemblyMass)
							end
						end
					end))

					repeat
						if entitylib.isAlive then
							local root = entitylib.character.RootPart
							rayCheck.FilterDescendantsInstances = {gameCamera, lplr.Character, part}
							rayCheck.CollisionGroup = root.CollisionGroup

							local ray = workspace:Raycast(root.Position, Vector3.new(0, -1000, 0), rayCheck)
							if ray then
								part.Position = ray.Position - Vector3.new(0, 15, 0)
							end
						end

						task.wait(0.1)
					until not AntiFall.Enabled
				else
					local lastPos
					AntiFall:Clean(runService.PreSimulation:Connect(function()
						if entitylib.isAlive then
							local root = entitylib.character.RootPart
							lastPos = entitylib.character.Humanoid.FloorMaterial ~= Enum.Material.Air and root.Position or lastPos

							if (root.Position.Y + (root.AssemblyLinearVelocity.Y * 0.016)) <= (workspace.FallenPartsDestroyHeight + 10) then
								lastPos = lastPos or Vector3.new(root.Position.X, (workspace.FallenPartsDestroyHeight + 20), root.Position.Z)
								root.CFrame += (lastPos - root.Position)
								root.AssemblyLinearVelocity *= Vector3.new(1, 0, 1)
							end
						end
					end))
				end
			end
		end,
		Tooltip = 'Help\'s you with your Parkinson\'s\nPrevents you from falling into the void.'
	})
	Method = AntiFall:CreateDropdown({
		Name = 'Method',
		List = {'Part', 'Classic'},
		Function = function(val)
			Mode.Object.Visible = val == 'Part'
			Material.Object.Visible = val == 'Part'
			Color.Object.Visible = val == 'Part'
			Value.Object.Visible = val == 'Part'

			if AntiFall.Enabled then
				AntiFall:Toggle()
				AntiFall:Toggle()
			end
		end,
		Tooltip = 'Part - Moves a part under you that does various methods to stop you from falling\nClassic - Teleports you out of the void after reaching the part destroy plane'
	})
	Mode = AntiFall:CreateDropdown({
		Name = 'Move Mode',
		List = {'Impulse', 'Velocity', 'Collide'},
		Darker = true,
		Function = function(val)
			if part then
				part.CanCollide = val == 'Collide'
			end
		end,
		Tooltip = 'Impulse - Launches you upward after touching using impulse forces\nVelocity - Launches you upward after touching using velocity\nCollide - Allows you to walk on the part'
	})
	local materials = {'ForceField'}
	for _, material in Enum.Material:GetEnumItems() do
		if material.Name ~= 'ForceField' then
			table.insert(materials, material.Name)
		end
	end
	Material = AntiFall:CreateDropdown({
		Name = 'Material',
		List = materials,
		Darker = true,
		Function = function(val)
			if part then
				part.Material = Enum.Material[val]
			end
		end
	})
	Color = AntiFall:CreateColorSlider({
		Name = 'Color',
		DefaultOpacity = 0.5,
		Darker = true,
		Function = function(h, s, v, o)
			if part then
				part.Color = Color3.fromHSV(h, s, v)
				part.Transparency = 1 - o
			end
		end
	})
	Value = AntiFall:CreateSlider({
		Name = 'Bounce velocity',
		Min = 0,
		Max = 200,
		Default = 100,
		Darker = true,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
end)

--World/Xray.lua
run(function()
	local Xray
	local List
	local NoHum
	local modified = setmetatable({}, {
		__mode = 'k'
	})
	local originals = setmetatable({}, {
		__mode = 'k'
	})
	local skip = {}
	local scanToken = 0

	local function rebuildSkip()
		table.clear(skip)
		for _, name in List.ListEnabled do
			skip[name] = true
		end
	end

	local function modifyPart(part)
		if modified[part] then return end

		if NoHum.Enabled and (part.Parent:IsA('Model') and part.Parent:FindFirstChildWhichIsA('Humanoid') or part:FindFirstAncestorWhichIsA('Model'):FindFirstChildWhichIsA('Humanoid')) then
			return
		end

		originals[part] = part.LocalTransparencyModifier
		modified[part] = true
		part.LocalTransparencyModifier = 0.5
	end

	local function restoreParts()
		for part, value in originals do
			if part.Parent then
				part.LocalTransparencyModifier = value
			end
		end

		table.clear(modified)
		table.clear(originals)
	end

	local function startScan()
		scanToken = scanToken + 1
		local token = scanToken

		task.spawn(function()
			local parts = workspace:GetDescendants()
			for index = 1, #parts do
				if scanToken ~= token then return end

				local part = parts[index]
				if part:IsA('BasePart') and not skip[part.Name] then
					modifyPart(part)
				end

				if index % 250 == 0 then
					task.wait()
				end
			end
		end)
	end

	Xray = Vanta.Categories.World:CreateModule({
		Name = 'Xray',
		Function = function(callback)
			if callback then
				rebuildSkip()
				Xray:Clean(workspace.DescendantAdded:Connect(function(part)
					if part:IsA('BasePart') and not skip[part.Name] then
						modifyPart(part)
					end
				end))

				startScan()
			else
				scanToken = scanToken + 1
				restoreParts()
			end
		end,
		Tooltip = 'Renders whitelisted parts through walls.'
	})
	List = Xray:CreateTextList({
		Name = 'Part',
		Function = function()
			if Xray.Enabled then
				Xray:Toggle()
				Xray:Toggle()
			end
		end
	})
	NoHum = Xray:CreateToggle({
		Name = 'No Humanoid',
		Function = function()
			if Xray.Enabled then
				Xray:Toggle()
				Xray:Toggle()
			end
		end,
		Tooltip = 'Ensure that humanoids are unaffected by Xray'
	})
end)

--Legit/FOV.lua
run(function()
	local FOV
	local Value
	local oldfov

	FOV = Vanta.Legit:CreateModule({
		Name = 'Camera FOV',
		Function = function(callback)
			if callback then
				oldfov = gameCamera.FieldOfView

				FOV:Clean(runService.RenderStepped:Connect(function()
					gameCamera.FieldOfView = Value.Value
				end))
			else
				gameCamera.FieldOfView = oldfov
			end
		end,
		Tooltip = 'Adjusts camera vision'
	})
	Value = FOV:CreateSlider({
		Name = 'FOV',
		Min = 30,
		Max = 120
	})
end)

--Legit/TimeChanger.lua
run(function()
	local lightingService = cloneref(game:GetService('Lighting'))
	local TimeChanger
	local Value
	local Loop
	local old

	TimeChanger = Vanta.Legit:CreateModule({
		Name = 'Time Changer',
		Function = function(callback)
			if callback then
				old = lightingService.TimeOfDay
				lightingService.TimeOfDay = Value.Value..':00:00'

				if Loop.Enabled then
					TimeChanger:Clean(runService.RenderStepped:Connect(function()
						lightingService.TimeOfDay = Value.Value..':00:00'
					end))
				end
			else
				lightingService.TimeOfDay = old
				old = nil
			end
		end,
		Tooltip = 'Change the time of the current world'
	})
	Value = TimeChanger:CreateSlider({
		Name = 'Time',
		Min = 0,
		Max = 24,
		Default = 12,
		Function = function(val)
			if TimeChanger.Enabled then
				lightingService.TimeOfDay = val..':00:00'
			end
		end
	})
	Loop = TimeChanger:CreateToggle({
		Name = 'Loop',
		Function = function()
			if TimeChanger.Enabled then
				TimeChanger:Toggle()
				TimeChanger:Toggle()
			end
		end
	})
end)


Vanta:Init()
return Vanta
