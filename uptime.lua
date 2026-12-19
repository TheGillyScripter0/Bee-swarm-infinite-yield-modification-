--[[
	BSW Uptime V1.05
	24/7 AFK stability companion for Bee Swarm Simulator.

	Runs ALONGSIDE Atlas. Atlas drives progression; this script does not
	farm, convert, move or play. It keeps the session alive and puts it
	back when it falls over.

	Rayfield Interface Suite by Sirius, Apache License 2.0
	https://github.com/SiriusSoftwareLtd/Rayfield

	Every value is stored per Roblox account under
	bsw_uptime/profiles/<UserId>.json, with shared settings merged on
	write, so parallel windows do not overwrite each other.
--]]

if _G.BSW_UPTIME_RUNNING and not _G.BSW_UPTIME_DEBUG then
	warn("[BSW Uptime] already running in this session")
	return
end
_G.BSW_UPTIME_RUNNING = true

local VERSION = "1.05"

--// ---- EDIT THIS ONE LINE IN YOUR HOSTED COPY -----------------------
-- The raw URL this file is served from. It is queued through
-- queue_on_teleport so the script reloads itself after a rejoin.
-- Leave it empty and a rejoined window comes back with nothing loaded.
-- _G.BSW_UPTIME_SELF_URL, if set before this script runs, wins over it.
local SELF_URL = "https://raw.githubusercontent.com/TheGillyScripter0/Bee-swarm-infinite-yield-modification-/main/uptime.lua"
--// -------------------------------------------------------------------

--// ---- services ---------------------------------------------------

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local Stats = game:GetService("Stats")
local CoreGui = game:GetService("CoreGui")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer

--// ---- executor shims ---------------------------------------------
-- Same pattern Infinite Yield uses: take the function if the executor
-- has it under any of its names, otherwise leave it nil and gate the
-- feature that needs it. Nothing here guesses at an API.

local function pick(kind, ...)
	for _, candidate in ipairs({...}) do
		if type(candidate) == kind then return candidate end
	end
	return nil
end

local syn = type(syn) == "table" and syn or nil
local fluxus = type(fluxus) == "table" and fluxus or nil

local F = {}
F.writefile    = pick("function", writefile)
F.readfile     = pick("function", readfile)
F.isfile       = pick("function", isfile)
F.isfolder     = pick("function", isfolder)
F.makefolder   = pick("function", makefolder)
F.delfile      = pick("function", delfile)
F.appendfile   = pick("function", appendfile)
F.setfpscap    = pick("function", setfpscap, set_fps_cap)
F.request      = pick("function", request, http_request,
                      syn and syn.request, fluxus and fluxus.request)
F.queueteleport = pick("function", queue_on_teleport,
                      syn and syn.queue_on_teleport,
                      fluxus and fluxus.queue_on_teleport,
                      queueteleport)

local VirtualUser = nil
pcall(function() VirtualUser = game:GetService("VirtualUser") end)

local function canFile()
	return F.writefile ~= nil and F.readfile ~= nil and F.isfile ~= nil
end

--// ---- store -------------------------------------------------------

local UP = {}
UP.Version = VERSION
UP.Root = "bsw_uptime"
UP.ProfileDir = "bsw_uptime/profiles"
UP.LogDir = "bsw_uptime/logs"
UP.SharedPath = "bsw_uptime/profiles/shared.json"
UP.LockPath = "bsw_uptime/profiles/.lock"
UP.LockStaleSeconds = 10
UP.Ready = false
UP.StartClock = os.time()
UP.Events = {}

UP.InstanceId = "unknown"
pcall(function()
	if LocalPlayer ~= nil and LocalPlayer.UserId ~= nil then
		UP.InstanceId = tostring(LocalPlayer.UserId)
	end
end)
UP.ProfilePath = UP.ProfileDir .. "/" .. UP.InstanceId .. ".json"
UP.LogPath = UP.LogDir .. "/" .. UP.InstanceId .. ".log"

UP.Defaults = {
	instanceLabel = "",

	antiAfk = true,
	antiAfkInterval = 60,

	autoRejoin = true,
	rejoinDelay = 10,
	rejoinMode = "same",
	rejoinMaxRetries = 0,

	watchdog = false,
	watchdogTimeout = 300,
	watchdogGlobal = "",
	watchdogMoveCheck = true,
	watchdogMoveStuds = 15,
	atlasLoader = "",

	perfMode = "off",
	fpsCap = 60,

	memGuard = false,
	memLimitMb = 4000,

	scheduledRestart = false,
	restartHours = 6,

	stagger = true,
	staggerMax = 90,

	logEnabled = true,
}

-- Settings every window should share. Everything else is per account.
UP.SharedKeys = {
	antiAfk = true,
	antiAfkInterval = true,
	autoRejoin = true,
	rejoinDelay = true,
	rejoinMode = true,
	rejoinMaxRetries = true,
	watchdog = true,
	watchdogTimeout = true,
	watchdogMoveCheck = true,
	watchdogMoveStuds = true,
	perfMode = true,
	fpsCap = true,
	memGuard = true,
	memLimitMb = true,
	scheduledRestart = true,
	restartHours = true,
	stagger = true,
	staggerMax = true,
	logEnabled = true,
}

local function deepcopy(v)
	if type(v) ~= "table" then return v end
	local out = {}
	for k, val in pairs(v) do out[k] = deepcopy(val) end
	return out
end
UP.DeepCopy = deepcopy

local function deepequal(a, b)
	if a == b then return true end
	if type(a) ~= type(b) then return false end
	if type(a) ~= "table" then return false end
	for k, v in pairs(a) do
		if not deepequal(v, b[k]) then return false end
	end
	for k, v in pairs(b) do
		if a[k] == nil and v ~= nil then return false end
	end
	return true
end

function UP.ReadRaw(path)
	if not canFile() then return nil end
	local exists = false
	pcall(function() exists = F.isfile(path) end)
	if not exists then return nil end
	local ok, raw = pcall(F.readfile, path)
	if ok and type(raw) == "string" and raw:gsub("%s", "") ~= "" then
		return raw
	end
	return nil
end

function UP.WriteRaw(path, data)
	if F.writefile == nil then return false end
	local ok = pcall(F.writefile, path, data)
	return ok == true
end

function UP.Decode(raw)
	if raw == nil then return nil end
	local ok, out = pcall(function() return HttpService:JSONDecode(raw) end)
	if ok and type(out) == "table" then return out end
	return nil
end

function UP.Encode(tbl)
	local ok, out = pcall(function() return HttpService:JSONEncode(tbl) end)
	if ok and type(out) == "string" then return out end
	return nil
end

function UP.EnsureFolders()
	if F.makefolder == nil or F.isfolder == nil then return false end
	local ok = pcall(function()
		for _, dir in ipairs({UP.Root, UP.ProfileDir, UP.LogDir}) do
			if not F.isfolder(dir) then F.makefolder(dir) end
		end
	end)
	return ok
end

function UP.Normalize(t)
	local out = deepcopy(UP.Defaults)
	if type(t) ~= "table" then return out end
	for key, def in pairs(UP.Defaults) do
		local v = t[key]
		if type(v) == type(def) then out[key] = deepcopy(v) end
	end
	if out.rejoinMode ~= "same" and out.rejoinMode ~= "new" then
		out.rejoinMode = "same"
	end
	if out.perfMode ~= "off" and out.perfMode ~= "low" and out.perfMode ~= "potato" then
		out.perfMode = "off"
	end
	return out
end

-- Advisory lock. Executor filesystems give no atomic rename, so this
-- narrows the window rather than closing it; merge-on-write is what
-- actually keeps a lost race from costing more than one key.
function UP.AcquireLock(timeout)
	if not canFile() then return true end
	local deadline = os.clock() + (timeout or 3)
	local tag = UP.InstanceId .. "." .. tostring(math.random(100000, 999999))
	repeat
		local free = true
		local held = UP.ReadRaw(UP.LockPath)
		if held ~= nil and held ~= "" then
			local stamp = string.match(held, "|(%d+)$")
			if stamp ~= nil and (os.time() - tonumber(stamp)) < UP.LockStaleSeconds then
				free = false
			end
		end
		if free then
			UP.WriteRaw(UP.LockPath, tag .. "|" .. tostring(os.time()))
			task.wait(0.05 + math.random() * 0.1)
			local confirm = UP.ReadRaw(UP.LockPath)
			if confirm ~= nil and string.sub(confirm, 1, #tag) == tag then
				UP.LockTag = tag
				return true
			end
		end
		task.wait(0.1 + math.random() * 0.25)
	until os.clock() > deadline
	return false
end

function UP.ReleaseLock()
	if UP.LockTag == nil then return end
	local held = UP.ReadRaw(UP.LockPath)
	if held == nil or string.sub(held, 1, #UP.LockTag) == UP.LockTag then
		if F.delfile ~= nil then
			pcall(F.delfile, UP.LockPath)
		else
			UP.WriteRaw(UP.LockPath, "")
		end
	end
	UP.LockTag = nil
end

function UP.LoadProfile()
	local json = UP.Decode(UP.ReadRaw(UP.ProfilePath))
	if type(json) ~= "table" then json = {} end
	UP.Cfg = UP.Normalize(json.Config)
	UP.Stats = type(json.Stats) == "table" and json.Stats or {
		rejoins = 0,
		watchdogFires = 0,
		afkPokes = 0,
		lastBoot = 0,
		totalUptimeSeconds = 0,
	}
	UP.Baseline = {}
	for key in pairs(UP.SharedKeys) do
		UP.Baseline[key] = deepcopy(UP.Cfg[key])
	end
end

function UP.SaveProfile()
	if F.writefile == nil then return false end
	local payload = {
		Tool = "BSW-Uptime",
		Version = VERSION,
		InstanceId = UP.InstanceId,
		Config = UP.Cfg,
		Stats = UP.Stats,
		SavedAt = os.time(),
	}
	local raw = UP.Encode(payload)
	if raw == nil then return false end
	return UP.WriteRaw(UP.ProfilePath, raw)
end

-- Shared keys merge on write: re-read disk, patch only what drifted
-- from this window's baseline, write back.
function UP.FlushShared()
	if F.writefile == nil then return false end
	local dirty = {}
	local any = false
	for key in pairs(UP.SharedKeys) do
		if not deepequal(UP.Cfg[key], UP.Baseline[key]) then
			dirty[key] = true
			any = true
		end
	end
	if not any then return true end
	local locked = UP.AcquireLock(3)
	local disk = UP.Decode(UP.ReadRaw(UP.SharedPath))
	if type(disk) ~= "table" then disk = {} end
	for key in pairs(dirty) do
		disk[key] = UP.Cfg[key]
	end
	disk.LastWriter = UP.InstanceId
	disk.Version = VERSION
	local raw = UP.Encode(disk)
	local wrote = false
	if raw ~= nil then
		wrote = UP.WriteRaw(UP.SharedPath, raw)
		if wrote then
			for key in pairs(dirty) do
				UP.Baseline[key] = deepcopy(UP.Cfg[key])
			end
		end
	end
	if locked then UP.ReleaseLock() end
	return wrote
end

function UP.PullShared()
	local json = UP.Decode(UP.ReadRaw(UP.SharedPath))
	if type(json) ~= "table" then return false end
	local changed = false
	for key in pairs(UP.SharedKeys) do
		local v = json[key]
		if v ~= nil and type(v) == type(UP.Defaults[key]) and not deepequal(v, UP.Cfg[key]) then
			UP.Cfg[key] = deepcopy(v)
			UP.Baseline[key] = deepcopy(v)
			changed = true
		end
	end
	return changed
end

function UP.Save()
	UP.SaveProfile()
	UP.FlushShared()
end

--// ---- logging -----------------------------------------------------

function UP.Log(kind, text)
	local line = string.format("[%s] %s: %s", os.date("%Y-%m-%d %H:%M:%S"), tostring(kind), tostring(text))
	UP.Events[#UP.Events + 1] = line
	if #UP.Events > 60 then
		table.remove(UP.Events, 1)
	end
	print("[BSW Uptime] " .. line)
	if UP.Cfg ~= nil and UP.Cfg.logEnabled and canFile() then
		if F.appendfile ~= nil then
			pcall(F.appendfile, UP.LogPath, line .. "\n")
		else
			local prev = UP.ReadRaw(UP.LogPath) or ""
			-- keep the tail only; an unbounded log on a 24/7 box is a disk leak
			if #prev > 200000 then prev = string.sub(prev, -100000) end
			UP.WriteRaw(UP.LogPath, prev .. line .. "\n")
		end
	end
end

function UP.RecentLog(maxLines)
	local n = maxLines or 12
	local first = math.max(1, #UP.Events - n + 1)
	local out = {}
	for i = first, #UP.Events do
		out[#out + 1] = UP.Events[i]
	end
	if #out == 0 then return "(nothing logged yet)" end
	return table.concat(out, "\n")
end

function UP.Uptime()
	return os.time() - UP.StartClock
end

function UP.FormatSeconds(s)
	s = math.floor(tonumber(s) or 0)
	local h = math.floor(s / 3600)
	local m = math.floor((s % 3600) / 60)
	local sec = s % 60
	return string.format("%dh %02dm %02ds", h, m, sec)
end

--// ===================================================================
--// Stability modules
--// ===================================================================

local M = {}
UP.M = M

--// ---- stagger ------------------------------------------------------
-- Twelve windows that all rejoin on the same tick hit the join queue
-- together and come back together. A per-account offset spreads them.

function M.StaggerOffset()
	if not UP.Cfg.stagger then return 0 end
	local maxOff = UP.Cfg.staggerMax
	if type(maxOff) ~= "number" or maxOff <= 0 then return 0 end
	local n = tonumber(UP.InstanceId) or 0
	return n % maxOff
end

--// ---- anti AFK -----------------------------------------------------
-- Roblox kicks an idle client after ~20 minutes. LocalPlayer.Idled fires
-- before that; VirtualUser input resets the idle timer. VirtualUser is
-- gated because not every executor exposes it.

M.AntiAfk = {connection = nil, running = false}

function M.AntiAfk.Start()
	if M.AntiAfk.running then return end
	if VirtualUser == nil then
		UP.Log("antiafk", "VirtualUser unavailable on this executor, anti-AFK disabled")
		return
	end
	M.AntiAfk.running = true
	local ok, conn = pcall(function()
		return LocalPlayer.Idled:Connect(function()
			if not UP.Cfg.antiAfk then return end
			local pokeOk = pcall(function()
				VirtualUser:CaptureController()
				VirtualUser:ClickButton2(Vector2.new())
			end)
			if pokeOk then
				UP.Stats.afkPokes = (UP.Stats.afkPokes or 0) + 1
				UP.Log("antiafk", "idle signal answered, poke " .. tostring(UP.Stats.afkPokes))
				pcall(UP.SaveProfile)
			else
				UP.Log("antiafk", "VirtualUser poke failed")
			end
		end)
	end)
	if ok then
		M.AntiAfk.connection = conn
		UP.Log("antiafk", "armed on LocalPlayer.Idled")
	else
		M.AntiAfk.running = false
		UP.Log("antiafk", "could not connect to Idled: " .. tostring(conn))
	end
end

function M.AntiAfk.Stop()
	if M.AntiAfk.connection ~= nil then
		pcall(function() M.AntiAfk.connection:Disconnect() end)
		M.AntiAfk.connection = nil
	end
	M.AntiAfk.running = false
end

--// ---- rejoin -------------------------------------------------------

M.Rejoin = {inFlight = false, attempts = 0}

-- Re-arm the script after the teleport. Without this the window comes
-- back with nothing loaded and sits there until someone notices.
function M.Rejoin.QueueSelf()
	if F.queueteleport == nil then
		UP.Log("rejoin", "no queue_on_teleport on this executor, script will NOT auto-reload after rejoin")
		return false
	end
	local loader = UP.Cfg.atlasLoader
	local chunks = {}
	local selfUrl = _G.BSW_UPTIME_SELF_URL
	if type(selfUrl) ~= "string" or selfUrl == "" then selfUrl = SELF_URL end
	if type(selfUrl) == "string" and selfUrl ~= "" then
		chunks[#chunks + 1] = string.format(
			"loadstring(game:HttpGet(%q))()", selfUrl)
	end
	if type(loader) == "string" and loader ~= "" then
		chunks[#chunks + 1] = string.format("task.wait(5) loadstring(game:HttpGet(%q))()", loader)
	end
	if #chunks == 0 then
		UP.Log("rejoin", "nothing queued: set SELF_URL at the top of this file, and the Atlas loader URL in the Watchdog tab")
		return false
	end
	local ok = pcall(F.queueteleport, table.concat(chunks, "\n"))
	if ok then
		UP.Log("rejoin", "queued " .. tostring(#chunks) .. " loader(s) for after teleport")
	else
		UP.Log("rejoin", "queue_on_teleport call failed")
	end
	return ok
end

function M.Rejoin.FindOtherServer()
	if F.request == nil then return nil end
	local url = string.format(
		"https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100",
		game.PlaceId)
	local ok, res = pcall(F.request, {Url = url, Method = "GET"})
	if not ok or type(res) ~= "table" or type(res.Body) ~= "string" then
		return nil
	end
	local decoded = UP.Decode(res.Body)
	if type(decoded) ~= "table" or type(decoded.data) ~= "table" then
		return nil
	end
	local candidates = {}
	for _, srv in ipairs(decoded.data) do
		if type(srv) == "table"
			and type(srv.id) == "string"
			and srv.id ~= game.JobId
			and type(srv.playing) == "number"
			and type(srv.maxPlayers) == "number"
			and srv.playing < srv.maxPlayers then
			candidates[#candidates + 1] = srv.id
		end
	end
	if #candidates == 0 then return nil end
	return candidates[math.random(1, #candidates)]
end

function M.Rejoin.Go(reason)
	if M.Rejoin.inFlight then return end
	if not UP.Cfg.autoRejoin then
		UP.Log("rejoin", "auto rejoin is off, staying down (" .. tostring(reason) .. ")")
		return
	end
	local cap = UP.Cfg.rejoinMaxRetries
	if type(cap) == "number" and cap > 0 and M.Rejoin.attempts >= cap then
		UP.Log("rejoin", "retry cap of " .. tostring(cap) .. " reached, staying down")
		return
	end
	M.Rejoin.inFlight = true
	M.Rejoin.attempts = M.Rejoin.attempts + 1
	UP.Stats.rejoins = (UP.Stats.rejoins or 0) + 1
	pcall(UP.SaveProfile)

	local wait = (tonumber(UP.Cfg.rejoinDelay) or 10) + M.StaggerOffset()
	UP.Log("rejoin", string.format("reason=%s attempt=%d waiting %ds",
		tostring(reason), M.Rejoin.attempts, wait))

	task.spawn(function()
		task.wait(wait)
		M.Rejoin.QueueSelf()
		local placeId = game.PlaceId
		local target = nil
		if UP.Cfg.rejoinMode == "new" then
			target = M.Rejoin.FindOtherServer()
			if target == nil then
				UP.Log("rejoin", "no alternate server found, falling back to same place")
			end
		end
		local ok, err
		if target ~= nil then
			ok, err = pcall(function()
				TeleportService:TeleportToPlaceInstance(placeId, target, LocalPlayer)
			end)
		else
			ok, err = pcall(function()
				TeleportService:Teleport(placeId, LocalPlayer)
			end)
		end
		if not ok then
			UP.Log("rejoin", "teleport failed: " .. tostring(err))
			M.Rejoin.inFlight = false
		end
	end)
end

-- Disconnect detection. The error prompt lives in CoreGui and its path
-- has moved between Roblox versions, so every step is gated and a
-- failure here disables only this detector.
M.Disconnect = {watching = false}

function M.Disconnect.Start()
	if M.Disconnect.watching then return end
	M.Disconnect.watching = true

	local ok = pcall(function()
		local prompt = CoreGui:FindFirstChild("RobloxPromptGui")
		if prompt == nil then return end
		local overlay = prompt:FindFirstChild("promptOverlay")
		if overlay == nil then return end
		overlay.ChildAdded:Connect(function(child)
			if child.Name == "ErrorPrompt" or string.find(child.Name, "Error") then
				UP.Log("disconnect", "error prompt detected: " .. tostring(child.Name))
				M.Rejoin.Go("error prompt")
			end
		end)
		UP.Log("disconnect", "watching CoreGui error prompt")
	end)

	if not ok then
		UP.Log("disconnect", "error prompt path unavailable on this client build")
	end

	-- Second signal, independent of CoreGui layout: a teleport that the
	-- engine itself reports as failed.
	pcall(function()
		TeleportService.TeleportInitFailed:Connect(function(player, result, message)
			UP.Log("disconnect", "teleport init failed: " .. tostring(message))
			M.Rejoin.inFlight = false
			M.Rejoin.Go("teleport failed")
		end)
	end)
end

--// ---- watchdog -----------------------------------------------------
-- Atlas's internals are not known here, so the watchdog does not reach
-- into it. It watches for signs the session has stopped doing anything:
-- a global Atlas is asked to update, and whether the character has moved.
-- Either one going quiet past the timeout counts as stalled.

M.Watchdog = {running = false, lastMove = 0, lastPos = nil, lastGlobal = nil, lastGlobalChange = 0}

function M.Watchdog.ReadGlobal()
	local key = UP.Cfg.watchdogGlobal
	if type(key) ~= "string" or key == "" then return nil end
	local env = nil
	pcall(function() env = getgenv() end)
	if type(env) ~= "table" then return nil end
	local v = env[key]
	if type(v) == "table" or type(v) == "function" then return "present" end
	if v == nil then return nil end
	return tostring(v)
end

function M.Watchdog.CharacterPos()
	local char = LocalPlayer.Character
	if char == nil then return nil end
	local root = char:FindFirstChild("HumanoidRootPart")
	if root == nil then return nil end
	return root.Position
end

function M.Watchdog.ReloadAtlas()
	local loader = UP.Cfg.atlasLoader
	if type(loader) ~= "string" or loader == "" then
		UP.Log("watchdog", "stalled, but no Atlas loader URL set - cannot reload")
		return false
	end
	UP.Stats.watchdogFires = (UP.Stats.watchdogFires or 0) + 1
	pcall(UP.SaveProfile)
	UP.Log("watchdog", "reloading Atlas from loader")
	local ok, err = pcall(function()
		loadstring(game:HttpGet(loader))()
	end)
	if not ok then
		UP.Log("watchdog", "Atlas reload failed: " .. tostring(err))
		return false
	end
	UP.Log("watchdog", "Atlas reload issued")
	return true
end

function M.Watchdog.Start()
	if M.Watchdog.running then return end
	M.Watchdog.running = true
	M.Watchdog.lastMove = os.time()
	M.Watchdog.lastGlobalChange = os.time()
	M.Watchdog.lastPos = M.Watchdog.CharacterPos()
	M.Watchdog.lastGlobal = M.Watchdog.ReadGlobal()

	task.spawn(function()
		while M.Watchdog.running do
			task.wait(15)
			if UP.Cfg.watchdog then
				local now = os.time()
				local stalled = true

				if UP.Cfg.watchdogMoveCheck then
					local pos = M.Watchdog.CharacterPos()
					if pos ~= nil and M.Watchdog.lastPos ~= nil then
						local moved = (pos - M.Watchdog.lastPos).Magnitude
						if moved >= (tonumber(UP.Cfg.watchdogMoveStuds) or 15) then
							M.Watchdog.lastMove = now
							M.Watchdog.lastPos = pos
						end
					elseif pos ~= nil then
						M.Watchdog.lastPos = pos
						M.Watchdog.lastMove = now
					end
					if (now - M.Watchdog.lastMove) < (tonumber(UP.Cfg.watchdogTimeout) or 300) then
						stalled = false
					end
				else
					stalled = false
				end

				local g = M.Watchdog.ReadGlobal()
				if g ~= nil then
					if g ~= M.Watchdog.lastGlobal then
						M.Watchdog.lastGlobal = g
						M.Watchdog.lastGlobalChange = now
					end
					if (now - M.Watchdog.lastGlobalChange) < (tonumber(UP.Cfg.watchdogTimeout) or 300) then
						stalled = false
					end
				end

				if stalled then
					UP.Log("watchdog", "no activity for " .. tostring(UP.Cfg.watchdogTimeout) .. "s")
					M.Watchdog.lastMove = now
					M.Watchdog.lastGlobalChange = now
					if not M.Watchdog.ReloadAtlas() then
						M.Rejoin.Go("watchdog stall, no loader")
					end
				end
			end
		end
	end)
	UP.Log("watchdog", "started")
end

function M.Watchdog.Stop()
	M.Watchdog.running = false
end

--// ---- performance --------------------------------------------------
-- A client left up for days accumulates what it renders. Stripping the
-- expensive parts is the difference between a window that survives the
-- night and one that is a slideshow by morning.

M.Perf = {applied = "off"}

function M.Perf.Apply(mode)
	mode = mode or UP.Cfg.perfMode
	M.Perf.applied = mode

	if F.setfpscap ~= nil then
		local cap = tonumber(UP.Cfg.fpsCap) or 60
		if cap > 0 then pcall(F.setfpscap, cap) end
	end

	if mode == "off" then
		UP.Log("perf", "performance mode off, nothing stripped")
		return
	end

	pcall(function()
		settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
	end)

	pcall(function()
		Lighting.GlobalShadows = false
		Lighting.FogEnd = 9e9
		Lighting.Brightness = 1
	end)

	pcall(function()
		for _, effect in ipairs(Lighting:GetChildren()) do
			if effect:IsA("BloomEffect")
				or effect:IsA("SunRaysEffect")
				or effect:IsA("BlurEffect")
				or effect:IsA("DepthOfFieldEffect")
				or effect:IsA("ColorCorrectionEffect") then
				effect.Enabled = false
			end
		end
	end)

	if mode == "potato" then
		pcall(function()
			for _, obj in ipairs(Workspace:GetDescendants()) do
				if obj:IsA("ParticleEmitter") or obj:IsA("Trail") or obj:IsA("Smoke")
					or obj:IsA("Fire") or obj:IsA("Sparkles") or obj:IsA("Beam") then
					obj.Enabled = false
				elseif obj:IsA("Explosion") then
					obj.BlastPressure = 0
				elseif obj:IsA("MeshPart") or obj:IsA("BasePart") then
					obj.CastShadow = false
					obj.Material = Enum.Material.SmoothPlastic
					obj.Reflectance = 0
				end
			end
		end)
		pcall(function()
			for _, obj in ipairs(game:GetService("SoundService"):GetDescendants()) do
				if obj:IsA("Sound") then obj.Volume = 0 end
			end
		end)
	end

	UP.Log("perf", "applied performance mode: " .. tostring(mode))
end

--// ---- memory guard -------------------------------------------------

M.MemGuard = {running = false, lastMb = 0}

function M.MemGuard.CurrentMb()
	local mb = 0
	pcall(function() mb = Stats:GetTotalMemoryUsageMb() end)
	return mb
end

function M.MemGuard.Start()
	if M.MemGuard.running then return end
	M.MemGuard.running = true
	task.spawn(function()
		while M.MemGuard.running do
			task.wait(60)
			local mb = M.MemGuard.CurrentMb()
			M.MemGuard.lastMb = mb
			if UP.Cfg.memGuard then
				local limit = tonumber(UP.Cfg.memLimitMb) or 4000
				if limit > 0 and mb > limit then
					UP.Log("memguard", string.format("%.0fMb over limit %dMb, rejoining to clear", mb, limit))
					M.Rejoin.Go("memory limit")
				end
			end
		end
	end)
	UP.Log("memguard", "started")
end

function M.MemGuard.Stop()
	M.MemGuard.running = false
end

--// ---- scheduled restart --------------------------------------------

M.Restart = {running = false}

function M.Restart.Start()
	if M.Restart.running then return end
	M.Restart.running = true
	task.spawn(function()
		while M.Restart.running do
			task.wait(60)
			if UP.Cfg.scheduledRestart then
				local hours = tonumber(UP.Cfg.restartHours) or 6
				if hours > 0 and UP.Uptime() >= (hours * 3600) then
					UP.Log("restart", "scheduled restart after " .. tostring(hours) .. "h")
					M.Rejoin.Go("scheduled restart")
				end
			end
		end
	end)
	UP.Log("restart", "scheduler started")
end

function M.Restart.Stop()
	M.Restart.running = false
end

--// ---- shared config poller -----------------------------------------

M.Sync = {running = false}

function M.Sync.Start()
	if M.Sync.running then return end
	M.Sync.running = true
	task.spawn(function()
		while M.Sync.running do
			task.wait(10)
			local changed = false
			pcall(function() changed = UP.PullShared() end)
			if changed then
				UP.Log("sync", "picked up shared settings from another window")
				if UP.OnSharedChange ~= nil then
					pcall(UP.OnSharedChange)
				end
			end
		end
	end)
end

function M.Sync.Stop()
	M.Sync.running = false
end

--// ===================================================================
--// Rayfield UI
--// ===================================================================

-- TouchEnabled alone is true on touch laptops that still have a keyboard.
-- Both tests together is what actually means "no keyboard in front of me".
local MOBILE = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled

-- Rayfield does not wrap element titles and the window stays 500px wide
-- whatever the screen is, so long names clip on a phone.
local function lbl(long, short)
	if MOBILE and short ~= nil then return short end
	return long
end

if _G.BSW_UPTIME_UI ~= nil then
	pcall(function() _G.BSW_UPTIME_UI:Destroy() end)
	_G.BSW_UPTIME_UI = nil
end

local okLib, Rayfield = pcall(function()
	return loadstring(game:HttpGet("https://sirius.menu/rayfield"))()
end)

if not okLib or type(Rayfield) ~= "table" then
	warn("[BSW Uptime] Rayfield failed to load: " .. tostring(Rayfield))
	warn("[BSW Uptime] stability modules are running headless; no UI this session")
	Rayfield = nil
end

local E = {}

local function note(title, content, seconds)
	if Rayfield == nil then return end
	pcall(function()
		Rayfield:Notify({Title = title, Content = content, Duration = seconds or 4})
	end)
end

local function save()
	pcall(UP.Save)
end

-- On a phone a slider means dragging for a one-unit change inside a 275px
-- window. Rayfield has no NumbersOnly on Input, so the field validates and
-- clamps here and snaps to the increment the slider would have used.
-- Both branches return a handle with :Set(number).
local function numField(tab, opts)
	if not MOBILE then
		local slider = tab:CreateSlider({
			Name = opts.Name,
			Range = opts.Range,
			Increment = opts.Increment,
			Suffix = opts.Suffix,
			CurrentValue = opts.Current,
			Callback = opts.Callback,
		})
		return {Set = function(_, v) pcall(function() slider:Set(v) end) end}
	end

	local lo, hi = opts.Range[1], opts.Range[2]
	local label = opts.ShortName or opts.Name
	local last = opts.Current
	local input
	input = tab:CreateInput({
		Name = label .. "  (" .. tostring(lo) .. "-" .. tostring(hi) .. " " .. tostring(opts.Suffix or "") .. ")",
		CurrentValue = tostring(opts.Current),
		PlaceholderText = tostring(opts.Current),
		RemoveTextAfterFocusLost = false,
		Callback = function(text)
			local n = tonumber(text)
			if n == nil then
				note(label, "Numbers only", 3)
				pcall(function() input:Set(tostring(last)) end)
				return
			end
			if n < lo then n = lo end
			if n > hi then n = hi end
			local inc = opts.Increment or 1
			if inc > 0 then n = math.floor(n / inc + 0.5) * inc end
			last = n
			opts.Callback(n)
			pcall(function() input:Set(tostring(n)) end)
		end,
	})
	return {
		Set = function(_, v)
			last = v
			pcall(function() input:Set(tostring(v)) end)
		end,
	}
end

local function statusText()
	local mb = UP.M.MemGuard.lastMb
	if mb == 0 then mb = UP.M.MemGuard.CurrentMb() end
	return table.concat({
		"Instance   : " .. UP.InstanceId .. (UP.Cfg.instanceLabel ~= "" and ("  (" .. UP.Cfg.instanceLabel .. ")") or ""),
		"Uptime     : " .. UP.FormatSeconds(UP.Uptime()),
		"Rejoins    : " .. tostring(UP.Stats.rejoins or 0),
		"Watchdog   : " .. tostring(UP.Stats.watchdogFires or 0) .. " fires",
		"AFK pokes  : " .. tostring(UP.Stats.afkPokes or 0),
		"Memory     : " .. string.format("%.0f Mb", mb),
		"Perf mode  : " .. tostring(UP.M.Perf.applied),
		"Stagger    : " .. tostring(UP.M.StaggerOffset()) .. "s",
		"Store      : " .. (UP.Ready and "ready" or "UNAVAILABLE - nothing will persist"),
		"Queue hook : " .. (F.queueteleport ~= nil and "yes" or "NO - will not reload after rejoin"),
		"Self URL   : " .. (((type(_G.BSW_UPTIME_SELF_URL) == "string" and _G.BSW_UPTIME_SELF_URL ~= "") or SELF_URL ~= "") and "set" or "NOT SET - no self reload"),
		"VirtualUser: " .. (VirtualUser ~= nil and "yes" or "NO - anti-AFK disabled"),
	}, "\n")
end

local function buildUI()
	if Rayfield == nil then return end
	_G.BSW_UPTIME_UI = Rayfield

	local Window = Rayfield:CreateWindow({
		Name = MOBILE and "BSW Uptime" or "BSW Uptime  |  24/7 AFK companion",
		LoadingTitle = "BSW Uptime V" .. UP.Version,
		LoadingSubtitle = "instance " .. UP.InstanceId,
		Theme = "Default",
		DisableRayfieldPrompts = true,
		DisableBuildWarnings = true,
		ConfigurationSaving = {Enabled = false},
		Discord = {Enabled = false, Invite = "", RememberJoins = false},
		KeySystem = false,
	})

	---- Status ------------------------------------------------------

	local StatusTab = Window:CreateTab("Status", 4483362458)

	StatusTab:CreateParagraph({
		Title = "What is this?",
		Content = "A tool that keeps Bee Swarm running while you are away. It does not play the game - Atlas does that. This just stops you getting kicked, puts you back in if you get disconnected, and keeps the game running smoothly overnight.\n\nThe numbers below reset each time you rejoin.",
	})

	E.status = StatusTab:CreateParagraph({Title = "Session", Content = statusText()})

	E.log = StatusTab:CreateParagraph({
		Title = "Recent events",
		Content = UP.RecentLog(MOBILE and 6 or 12),
	})

	StatusTab:CreateButton({
		Name = "Refresh",
		Callback = function()
			pcall(function() E.status:Set({Title = "Session", Content = statusText()}) end)
			pcall(function() E.log:Set({Title = "Recent events", Content = UP.RecentLog(MOBILE and 6 or 12)}) end)
		end,
	})

	---- Uptime ------------------------------------------------------

	local UpTab = Window:CreateTab("Uptime", 4483362458)

	UpTab:CreateParagraph({
		Title = "Staying in the game",
		Content = "Anti AFK stops Roblox kicking you for standing still. Auto rejoin puts you back in if you get disconnected or kicked.\n\nIf you are not sure, leave both on.",
	})

	E.antiAfk = UpTab:CreateToggle({
		Name = "Anti AFK",
		CurrentValue = UP.Cfg.antiAfk,
		Callback = function(v)
			UP.Cfg.antiAfk = v
			save()
			if v then UP.M.AntiAfk.Start() end
		end,
	})

	E.autoRejoin = UpTab:CreateToggle({
		Name = lbl("Auto rejoin on disconnect", "Auto rejoin"),
		CurrentValue = UP.Cfg.autoRejoin,
		Callback = function(v) UP.Cfg.autoRejoin = v save() end,
	})

	E.rejoinDelay = numField(UpTab, {
		Name = "Rejoin delay",
		ShortName = "Rejoin delay",
		Range = {0, 300}, Increment = 1, Suffix = "s",
		Current = UP.Cfg.rejoinDelay,
		Callback = function(v) UP.Cfg.rejoinDelay = v save() end,
	})

	E.rejoinMode = UpTab:CreateDropdown({
		Name = lbl("Rejoin into: same = your server, new = a different one", "Rejoin into"),
		Options = {"same", "new"},
		CurrentOption = {UP.Cfg.rejoinMode},
		MultipleOptions = false,
		Callback = function(sel)
			local v = type(sel) == "table" and sel[1] or sel
			if v == "same" or v == "new" then
				UP.Cfg.rejoinMode = v
				save()
			end
		end,
	})

	E.rejoinMaxRetries = numField(UpTab, {
		Name = lbl("Give up after this many failed rejoins (0 = never give up)", "Give up after"),
		ShortName = "Give up after",
		Range = {0, 100}, Increment = 1, Suffix = "",
		Current = UP.Cfg.rejoinMaxRetries,
		Callback = function(v) UP.Cfg.rejoinMaxRetries = v save() end,
	})

	UpTab:CreateButton({
		Name = "Rejoin now",
		Callback = function()
			note("Rejoin", "Rejoining in " .. tostring(UP.Cfg.rejoinDelay + UP.M.StaggerOffset()) .. "s", 4)
			UP.M.Rejoin.Go("manual")
		end,
	})

	---- Watchdog ----------------------------------------------------

	local WdTab = Window:CreateTab("Watchdog", 4483362458)

	WdTab:CreateParagraph({
		Title = "Checking Atlas is still working",
		Content = "Sometimes Atlas stops without the game crashing - you are still in the server, just standing there doing nothing. The watchdog notices and reloads Atlas.\n\nTo use it: paste the Atlas loadstring URL in the box below, then turn the watchdog on. Without that URL it cannot reload anything.",
	})

	E.watchdog = WdTab:CreateToggle({
		Name = lbl("Watchdog enabled", "Watchdog"),
		CurrentValue = UP.Cfg.watchdog,
		Callback = function(v) UP.Cfg.watchdog = v save() end,
	})

	E.watchdogTimeout = numField(WdTab, {
		Name = lbl("Reload Atlas after this long with nothing happening", "Reload after"),
		ShortName = "Reload after",
		Range = {60, 3600}, Increment = 30, Suffix = "s",
		Current = UP.Cfg.watchdogTimeout,
		Callback = function(v) UP.Cfg.watchdogTimeout = v save() end,
	})

	E.watchdogMoveCheck = WdTab:CreateToggle({
		Name = lbl("Count standing still as Atlas being stuck", "Standing still = stuck"),
		CurrentValue = UP.Cfg.watchdogMoveCheck,
		Callback = function(v) UP.Cfg.watchdogMoveCheck = v save() end,
	})

	E.watchdogMoveStuds = numField(WdTab, {
		Name = lbl("How far you must move to count as active", "Must move"),
		ShortName = "Must move",
		Range = {1, 200}, Increment = 1, Suffix = "studs",
		Current = UP.Cfg.watchdogMoveStuds,
		Callback = function(v) UP.Cfg.watchdogMoveStuds = v save() end,
	})

	E.watchdogGlobal = WdTab:CreateInput({
		Name = lbl("Advanced: a value Atlas updates (leave blank if unsure)", "Advanced: Atlas value"),
		CurrentValue = UP.Cfg.watchdogGlobal,
		PlaceholderText = "getgenv() key Atlas updates",
		RemoveTextAfterFocusLost = false,
		Callback = function(text) UP.Cfg.watchdogGlobal = tostring(text) save() end,
	})

	E.atlasLoader = WdTab:CreateInput({
		Name = lbl("Atlas loader URL", "Atlas URL"),
		CurrentValue = UP.Cfg.atlasLoader,
		PlaceholderText = "raw URL the watchdog re-runs",
		RemoveTextAfterFocusLost = false,
		Callback = function(text) UP.Cfg.atlasLoader = tostring(text) save() end,
	})

	WdTab:CreateButton({
		Name = "Reload Atlas now",
		Callback = function()
			if UP.M.Watchdog.ReloadAtlas() then
				note("Watchdog", "Atlas reload issued", 3)
			else
				note("Watchdog", "No loader URL set, or the reload errored", 5)
			end
		end,
	})

	---- Performance -------------------------------------------------

	local PerfTab = Window:CreateTab("Perf", 4483362458)

	PerfTab:CreateParagraph({
		Title = "Making the game lighter",
		Content = "A game left running for days gets slower and slower. These settings turn off things you do not need while AFK.\n\noff = change nothing.  low = no shadows or glow.  potato = also kills particles, sound and textures. Use potato if you run several windows at once.",
	})

	E.perfMode = PerfTab:CreateDropdown({
		Name = lbl("Performance mode", "Perf mode"),
		Options = {"off", "low", "potato"},
		CurrentOption = {UP.Cfg.perfMode},
		MultipleOptions = false,
		Callback = function(sel)
			local v = type(sel) == "table" and sel[1] or sel
			if v == "off" or v == "low" or v == "potato" then
				UP.Cfg.perfMode = v
				save()
				UP.M.Perf.Apply(v)
			end
		end,
	})

	E.fpsCap = numField(PerfTab, {
		Name = "FPS cap",
		ShortName = "FPS cap",
		Range = {5, 240}, Increment = 5, Suffix = "fps",
		Current = UP.Cfg.fpsCap,
		Callback = function(v)
			UP.Cfg.fpsCap = v
			save()
			if F.setfpscap ~= nil then pcall(F.setfpscap, v) end
		end,
	})

	E.memGuard = PerfTab:CreateToggle({
		Name = lbl("Rejoin if the game uses too much memory", "Memory guard"),
		CurrentValue = UP.Cfg.memGuard,
		Callback = function(v) UP.Cfg.memGuard = v save() end,
	})

	E.memLimitMb = numField(PerfTab, {
		Name = "Memory limit",
		ShortName = "Mem limit",
		Range = {500, 16000}, Increment = 100, Suffix = "Mb",
		Current = UP.Cfg.memLimitMb,
		Callback = function(v) UP.Cfg.memLimitMb = v save() end,
	})

	PerfTab:CreateButton({
		Name = lbl("Apply performance mode now", "Apply now"),
		Callback = function()
			UP.M.Perf.Apply(UP.Cfg.perfMode)
			note("Perf", "Applied " .. UP.Cfg.perfMode, 3)
		end,
	})

	---- Schedule ----------------------------------------------------

	local SchedTab = Window:CreateTab("Schedule", 4483362458)

	SchedTab:CreateParagraph({
		Title = "Restarting on a timer",
		Content = "Rejoining every few hours clears out whatever the game has piled up. Six hours is a sensible starting point.\n\nStagger matters if you run more than one window: without it they all rejoin on the same second and queue up behind each other.",
	})

	E.scheduledRestart = SchedTab:CreateToggle({
		Name = lbl("Restart every few hours", "Timed restart"),
		CurrentValue = UP.Cfg.scheduledRestart,
		Callback = function(v) UP.Cfg.scheduledRestart = v save() end,
	})

	E.restartHours = numField(SchedTab, {
		Name = "Restart every",
		ShortName = "Restart every",
		Range = {1, 48}, Increment = 1, Suffix = "h",
		Current = UP.Cfg.restartHours,
		Callback = function(v) UP.Cfg.restartHours = v save() end,
	})

	E.stagger = SchedTab:CreateToggle({
		Name = lbl("Spread rejoins out across windows", "Spread rejoins"),
		CurrentValue = UP.Cfg.stagger,
		Callback = function(v) UP.Cfg.stagger = v save() end,
	})

	E.staggerMax = numField(SchedTab, {
		Name = "Stagger spread",
		ShortName = "Spread over",
		Range = {0, 600}, Increment = 5, Suffix = "s",
		Current = UP.Cfg.staggerMax,
		Callback = function(v) UP.Cfg.staggerMax = v save() end,
	})

	---- Instance ----------------------------------------------------

	local InstTab = Window:CreateTab("Instance", 4483362458)

	InstTab:CreateParagraph({
		Title = "Running more than one account",
		Content = "Settings save separately for each Roblox account, so your windows will not overwrite each other. Change a setting in one window and press Push to send it to the rest; press Pull to take theirs.\n\nThe label is just a name for this window so you can tell them apart.",
	})

	E.instanceLabel = InstTab:CreateInput({
		Name = lbl("Instance label", "Label"),
		CurrentValue = UP.Cfg.instanceLabel,
		PlaceholderText = "alt 3, main, ...",
		RemoveTextAfterFocusLost = false,
		Callback = function(text)
			UP.Cfg.instanceLabel = tostring(text)
			save()
			pcall(function() E.status:Set({Title = "Session", Content = statusText()}) end)
		end,
	})

	E.logEnabled = InstTab:CreateToggle({
		Name = lbl("Save a log file for this window", "Save a log"),
		CurrentValue = UP.Cfg.logEnabled,
		Callback = function(v) UP.Cfg.logEnabled = v save() end,
	})

	InstTab:CreateButton({
		Name = lbl("Push my settings to my other windows", "Push settings"),
		Callback = function()
			local ok = false
			pcall(function() ok = UP.FlushShared() end)
			note("Sync", ok and "Pushed shared settings" or "Nothing changed, or the write failed", 4)
		end,
	})

	InstTab:CreateButton({
		Name = lbl("Pull settings from my other windows", "Pull settings"),
		Callback = function()
			local changed = false
			pcall(function() changed = UP.PullShared() end)
			if changed and UP.OnSharedChange ~= nil then pcall(UP.OnSharedChange) end
			note("Sync", changed and "Pulled shared settings" or "Already up to date", 4)
		end,
	})

	InstTab:CreateParagraph({
		Title = "BSW Uptime V" .. UP.Version,
		Content = "Free to use and share. Menu by Rayfield (Sirius).\n\nYour settings are saved in the " .. UP.Root .. " folder next to your executor.",
	})

	---- live refresh ------------------------------------------------

	task.spawn(function()
		while _G.BSW_UPTIME_UI ~= nil do
			task.wait(10)
			pcall(function() E.status:Set({Title = "Session", Content = statusText()}) end)
			pcall(function() E.log:Set({Title = "Recent events", Content = UP.RecentLog(MOBILE and 6 or 12)}) end)
		end
	end)

	-- when another window changes a shared key, move the controls to match
	UP.OnSharedChange = function()
		pcall(function() E.antiAfk:Set(UP.Cfg.antiAfk) end)
		pcall(function() E.autoRejoin:Set(UP.Cfg.autoRejoin) end)
		pcall(function() E.rejoinDelay:Set(UP.Cfg.rejoinDelay) end)
		pcall(function() E.rejoinMaxRetries:Set(UP.Cfg.rejoinMaxRetries) end)
		pcall(function() E.watchdog:Set(UP.Cfg.watchdog) end)
		pcall(function() E.watchdogTimeout:Set(UP.Cfg.watchdogTimeout) end)
		pcall(function() E.watchdogMoveCheck:Set(UP.Cfg.watchdogMoveCheck) end)
		pcall(function() E.watchdogMoveStuds:Set(UP.Cfg.watchdogMoveStuds) end)
		pcall(function() E.fpsCap:Set(UP.Cfg.fpsCap) end)
		pcall(function() E.memGuard:Set(UP.Cfg.memGuard) end)
		pcall(function() E.memLimitMb:Set(UP.Cfg.memLimitMb) end)
		pcall(function() E.scheduledRestart:Set(UP.Cfg.scheduledRestart) end)
		pcall(function() E.restartHours:Set(UP.Cfg.restartHours) end)
		pcall(function() E.stagger:Set(UP.Cfg.stagger) end)
		pcall(function() E.staggerMax:Set(UP.Cfg.staggerMax) end)
		pcall(function() E.logEnabled:Set(UP.Cfg.logEnabled) end)
		pcall(function() E.status:Set({Title = "Session", Content = statusText()}) end)
	end
end

--// ===================================================================
--// Boot
--// ===================================================================

local function boot()
	if canFile() then
		UP.EnsureFolders()
		UP.LoadProfile()
		UP.PullShared()
		UP.Ready = true
	else
		UP.Cfg = UP.Normalize(nil)
		UP.Stats = {rejoins = 0, watchdogFires = 0, afkPokes = 0, lastBoot = 0, totalUptimeSeconds = 0}
		UP.Baseline = {}
		UP.Ready = false
		warn("[BSW Uptime] executor filesystem unavailable: settings will not persist this session")
	end

	UP.Log("boot", "BSW Uptime V" .. UP.Version .. " on instance " .. UP.InstanceId)

	if not UP.Ready then
		UP.Log("boot", "NO FILESYSTEM - nothing will survive a rejoin")
	end
	if F.queueteleport == nil then
		UP.Log("boot", "no queue_on_teleport: this script will not reload itself after a rejoin")
	end

	-- A rejoin that does not bring the scripts back is a window that dies
	-- silently, so say so at boot rather than at 4am.
	local selfUrl = _G.BSW_UPTIME_SELF_URL
	if type(selfUrl) ~= "string" or selfUrl == "" then selfUrl = SELF_URL end
	if selfUrl == "" then
		UP.Log("boot", "SELF_URL is empty: this script will NOT reload itself after a rejoin")
	else
		UP.Log("boot", "self reload URL set")
	end

	UP.Stats.lastBoot = os.time()
	pcall(UP.SaveProfile)

	UP.M.Perf.Apply(UP.Cfg.perfMode)

	if UP.Cfg.antiAfk then UP.M.AntiAfk.Start() end
	UP.M.Disconnect.Start()
	UP.M.Watchdog.Start()
	UP.M.MemGuard.Start()
	UP.M.Restart.Start()
	UP.M.Sync.Start()

	buildUI()

	-- Namespaced handle so Atlas, a console, or your own code can read
	-- status without reaching into locals. Deliberately not a bare name.
	_G.BSW_UPTIME = UP

	UP.Log("boot", "all modules started")
end

local ok, err = pcall(boot)
if not ok then
	warn("[BSW Uptime] boot failed: " .. tostring(err))
	_G.BSW_UPTIME_RUNNING = nil
end
