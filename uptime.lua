--[[
	Uptime V2.01
	One loader. A universal AFK core, plus game modules that appear only
	in the games they belong to.

	Universal, works anywhere:
	  Status · Uptime · Perf · RAM · Emulator · Schedule · Crash · Instance

	Game modules, added when the game is recognised:
	  BloxStrike -> Cases · Learn · Bot

	Threading, which this script is strict about because it was measured
	rather than assumed: a thread that calls into a game's own
	ModuleScripts permanently loses the capability Rayfield needs, and
	every later UI call on that thread fails with
	"cannot access 'Instance' (lacking capability Plugin)". So:

	  reader threads touch the game and never touch the UI
	  the UI thread touches Rayfield and never touches the game

	Settings live in two folders, uptime/ and bsx_cases/, kept apart so an
	upgrade from either of the two older scripts loses nothing.

	Rayfield Interface Suite by Sirius, Apache License 2.0
	https://github.com/SiriusSoftwareLtd/Rayfield
--]]

if _G.UPTIME_SUITE_RUNNING and not _G.UPTIME_DEBUG then
	warn("[Uptime] already running in this session")
	return
end
_G.UPTIME_SUITE_RUNNING = true
_G.UPTIME_RUNNING = true
_G.BSX_CASES_RUNNING = true

local SUITE_VERSION = "2.01"

--// ---- EDIT THIS ONE LINE IN YOUR HOSTED COPY -----------------------
-- The raw URL this file is served from. It is queued through
-- queue_on_teleport so the script reloads itself after a rejoin.
local SELF_URL = "https://raw.githubusercontent.com/TheGillyScripter0/Bee-swarm-infinite-yield-modification-/main/uptime.lua"
--// -------------------------------------------------------------------

--// ===================================================================
--// Universal core
--// ===================================================================

local VERSION = SUITE_VERSION

--// ---- services ---------------------------------------------------

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local RS = game:GetService("ReplicatedStorage")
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
UP.Root = "uptime"
UP.ProfileDir = "uptime/profiles"
UP.LogDir = "uptime/logs"
UP.SharedPath = "uptime/profiles/shared.json"
UP.LockPath = "uptime/profiles/.lock"
UP.LegacyRoot = "bsw_uptime"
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

	companionLoader = "",

	perfMode = "off",
	fpsCap = 60,

	unloadTextures = false,
	stripSounds = false,
	hideOtherPlayers = false,
	lowMeshDetail = false,
	noTerrainDecoration = false,
	stop3dRendering = false,
	resweepSeconds = 120,

	hideRobloxUi = false,
	killNewEffects = false,
	emergencyMb = 0,
	checkInternet = true,
	netProbeUrl = "https://www.gstatic.com/generate_204",
	netProbeSeconds = 15,
	netMaxWaitMin = 0,
	logErrors = false,
	crashBreaker = true,
	minHealthySeconds = 90,
	pingStallDetect = true,
	pingStallSeconds = 45,
	breakerMax = 5,
	breakerWindowMin = 10,
	backoffBase = 10,
	backoffMax = 300,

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
	perfMode = true,
	fpsCap = true,
	unloadTextures = true,
	stripSounds = true,
	hideOtherPlayers = true,
	lowMeshDetail = true,
	noTerrainDecoration = true,
	stop3dRendering = true,
	resweepSeconds = true,
	hideRobloxUi = true,
	killNewEffects = true,
	emergencyMb = true,
	checkInternet = true,
	netProbeUrl = true,
	netProbeSeconds = true,
	netMaxWaitMin = true,
	logErrors = false,
	crashBreaker = true,
	minHealthySeconds = 90,
	pingStallDetect = true,
	pingStallSeconds = 45,
	breakerMax = true,
	breakerWindowMin = true,
	backoffBase = true,
	backoffMax = true,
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

-- Cheap content fingerprint. Not a hash in any serious sense, just
-- enough to notice that a table changed without re-encoding and
-- comparing whole strings every 30 seconds.
function UP.Signature(raw)
	if type(raw) ~= "string" then return "" end
	local sum = 0
	local len = #raw
	for i = 1, len, 7 do
		sum = (sum + string.byte(raw, i)) % 2147483647
	end
	return tostring(len) .. ":" .. tostring(sum)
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

-- One-time carry-over from the old folder name. Reads the old per-account
-- file if the new one does not exist yet, so nobody loses their settings
-- to a rename.
function UP.MigrateLegacy()
	if not canFile() then return false end
	local already = false
	pcall(function() already = F.isfile(UP.ProfilePath) end)
	if already then return false end
	local oldProfile = UP.LegacyRoot .. "/profiles/" .. UP.InstanceId .. ".json"
	local raw = UP.ReadRaw(oldProfile)
	if raw == nil then return false end
	UP.WriteRaw(UP.ProfilePath, raw)
	local oldShared = UP.ReadRaw(UP.LegacyRoot .. "/profiles/shared.json")
	if oldShared ~= nil then
		local haveShared = false
		pcall(function() haveShared = F.isfile(UP.SharedPath) end)
		if not haveShared then UP.WriteRaw(UP.SharedPath, oldShared) end
	end
	return true
end

function UP.LoadProfile()
	local json = UP.Decode(UP.ReadRaw(UP.ProfilePath))
	if type(json) ~= "table" then json = {} end
	-- old key name, kept so an upgrade does not blank the loader URL
	if type(json.Config) == "table" and json.Config.companionLoader == nil
		and type(json.Config.atlasLoader) == "string" then
		json.Config.companionLoader = json.Config.atlasLoader
	end
	UP.Cfg = UP.Normalize(json.Config)
	UP.Stats = type(json.Stats) == "table" and json.Stats or {
		rejoins = 0,
		afkPokes = 0,
		lastBoot = 0,
		totalUptimeSeconds = 0,
		crashes = 0,
		shortSessions = 0,
		dropouts = 0,
		lastAlive = 0,
		cleanExit = true,
		recentRejoins = {},
		breakerTripped = false,
	}
	UP.Baseline = {}
	for key in pairs(UP.SharedKeys) do
		UP.Baseline[key] = deepcopy(UP.Cfg[key])
	end
end

function UP.SaveProfile()
	if F.writefile == nil then return false end
	local payload = {
		Tool = "Uptime",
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

UP.LastSaved = 0
UP.LastSig = ""

-- Cheap fingerprint of the live settings. The autosave loop compares it
-- rather than writing every 30 seconds whether anything changed or not.
function UP.ConfigSignature()
	local raw = UP.Encode(UP.Cfg)
	if raw == nil then return "" end
	return UP.Signature(raw)
end

function UP.Save()
	UP.SaveProfile()
	UP.FlushShared()
	UP.LastSaved = os.time()
	UP.LastSig = UP.ConfigSignature()
end

-- Safety net. Every control already saves on change, but Rayfield's text
-- boxes only fire when focus leaves them: type a URL, rejoin without
-- clicking away, and the value was never committed. This catches that
-- and anything else a callback misses.
function UP.StartAutosave()
	if UP.autosaving then return end
	UP.autosaving = true
	task.spawn(function()
		while UP.autosaving do
			task.wait(30)
			if UP.Ready then
				local sig = UP.ConfigSignature()
				if sig ~= "" and sig ~= UP.LastSig then
					UP.Save()
					UP.Log("save", "settings changed outside a control, saved")
				end
			end
		end
	end)
end

function UP.SinceSaved()
	if UP.LastSaved == 0 then return -1 end
	return os.time() - UP.LastSaved
end

--// ---- logging -----------------------------------------------------

function UP.Log(kind, text)
	local line = string.format("[%s] %s: %s", os.date("%Y-%m-%d %H:%M:%S"), tostring(kind), tostring(text))
	UP.Events[#UP.Events + 1] = line
	if #UP.Events > 60 then
		table.remove(UP.Events, 1)
	end
	print("[Uptime] " .. line)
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
-- queue_on_teleport fires on ANY teleport, not only one we start, so
-- queueing at boot also covers server shutdowns and game-initiated
-- teleports. Called again after each rejoin because most executors
-- clear the queue once it has run.
function M.Rejoin.QueueSelf()
	if F.queueteleport == nil then
		UP.Log("rejoin", "no queue_on_teleport on this executor, script will NOT auto-reload after rejoin")
		return false
	end
	local loader = UP.Cfg.companionLoader
	local chunks = {}
	local selfUrl = _G.UPTIME_SELF_URL
	if type(selfUrl) ~= "string" or selfUrl == "" then selfUrl = SELF_URL end
	if type(selfUrl) == "string" and selfUrl ~= "" then
		chunks[#chunks + 1] = string.format(
			"loadstring(game:HttpGet(%q))()", selfUrl)
	end
	if type(loader) == "string" and loader ~= "" then
		chunks[#chunks + 1] = string.format("task.wait(5) loadstring(game:HttpGet(%q))()", loader)
	end
	if #chunks == 0 then
		UP.Log("rejoin", "nothing queued: set SELF_URL at the top of this file, and the companion URL in the Uptime tab")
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

	task.spawn(function()
		-- An outage parks here, for hours if it has to. Nothing below runs
		-- until the connection is back, so waiting costs no retries and
		-- never trips the breaker. This is the whole difference between
		-- "the internet went out" and "this game keeps crashing".
		if UP.Cfg.checkInternet then
			local back = M.Net.WaitForInternet()
			if not back then
				UP.Log("rejoin", "still offline at the maximum wait, giving up on this attempt")
				M.Rejoin.inFlight = false
				return
			end
		end

		-- Only now is this a real attempt, so only now does it count.
		if M.Crash.BreakerTripped() then
			UP.Log("rejoin", "breaker is tripped, not rejoining. Reset it in the Crash tab.")
			M.Rejoin.inFlight = false
			return
		end

		M.Rejoin.attempts = M.Rejoin.attempts + 1
		UP.Stats.rejoins = (UP.Stats.rejoins or 0) + 1
		M.Crash.RecordRejoin()

		local base = tonumber(UP.Cfg.rejoinDelay) or 10
		local backoff = M.Crash.BackoffSeconds(M.Rejoin.attempts)
		local wait = math.max(base, backoff) + M.StaggerOffset()
		UP.Log("rejoin", string.format("reason=%s attempt=%d backoff=%ds waiting %ds",
			tostring(reason), M.Rejoin.attempts, backoff, wait))

		task.wait(wait)

		-- The connection can drop again during the backoff.
		if UP.Cfg.checkInternet and not M.Net.Check() then
			UP.Log("rejoin", "dropped again while waiting, going back to waiting for the connection")
			M.Rejoin.inFlight = false
			M.Rejoin.Go(reason)
			return
		end

		M.Rejoin.QueueSelf()
		-- Our own teleport is not a crash; say so before we go.
		M.Crash.MarkCleanExit()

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

-- A full server is not a reason to stop: it is a reason to pick another
-- one. Observed as "Requested experience is full" when rejoining the
-- same JobId we were just dropped from.
function M.Rejoin.OnTeleportFailure(message)
	local text = tostring(message or "")
	if string.find(text, "full", 1, true) ~= nil
		or string.find(text, "Full", 1, true) ~= nil then
		if UP.Cfg.rejoinMode ~= "new" then
			UP.Log("rejoin", "that server is full - switching to a different one for this attempt")
			UP.Cfg.rejoinMode = "new"
			pcall(UP.Save)
		end
	end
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
			M.Rejoin.OnTeleportFailure(message)
			M.Rejoin.inFlight = false
			M.Rejoin.Go("teleport failed")
		end)
	end)
end

--// ---- companion script ----------------------------------------------
-- Whatever script actually plays the game. This only re-runs it. The URL
-- matters most after a rejoin, where queue_on_teleport brings it back.

M.Companion = {}

function M.Companion.Reload()
	local loader = UP.Cfg.companionLoader
	if type(loader) ~= "string" or loader == "" then
		UP.Log("companion", "no companion script URL set - nothing to start")
		return false
	end
	local ok, err = pcall(function()
		loadstring(game:HttpGet(loader))()
	end)
	if not ok then
		UP.Log("companion", "reload failed: " .. tostring(err))
		return false
	end
	UP.Log("companion", "reload issued")
	return true
end

--// ---- autoexec -----------------------------------------------------
-- queue_on_teleport covers teleports. It cannot cover a client crash or
-- a fresh Roblox launch, because no teleport happens. For those the
-- executor has to run us on every join, which means a file in its
-- autoexec folder. One switch writes it, one switch removes it.

M.Autoexec = {}

-- Executors disagree on the folder name. Nothing here guesses a name
-- that is not checked against the filesystem first.
M.Autoexec.Candidates = {
	"autoexec",
	"Autoexec",
	"AutoExec",
	"AUTOEXEC",
	"auto exec",
	"auto_exec",
	"autoexecute",
	"autoexecs",
	"AutoExecute",
	"workspace/autoexec",
	"scripts/autoexec",
	"Scripts/autoexec",
	"autoexec/scripts",
}

-- Some executors only create the folder the first time you use their own
-- autoexec feature, so there is nothing to find on a clean install. If
-- none of the names above exists, make the usual one rather than
-- refusing - a stray empty folder is cheap, a dead switch is not.
function M.Autoexec.EnsureFolder()
	if F.makefolder == nil or F.isfolder == nil then return nil end
	local found = M.Autoexec.Folder()
	if found ~= nil then return found end
	local ok = pcall(function() F.makefolder("autoexec") end)
	if ok then
		local now = M.Autoexec.Folder()
		if now ~= nil then
			UP.Log("autoexec", "no autoexec folder existed, created one")
			return now
		end
	end
	return nil
end

M.Autoexec.FileName = "uptime_autoexec.lua"
-- Anyone who flipped the switch before the rename has this sitting there.
-- Left alone it keeps loading the script while the toggle reads OFF.
M.Autoexec.LegacyFileNames = {"bsw_uptime_autoexec.lua"}

function M.Autoexec.Folder()
	if F.isfolder == nil then return nil end
	for _, dir in ipairs(M.Autoexec.Candidates) do
		local exists = false
		pcall(function() exists = F.isfolder(dir) end)
		if exists then return dir end
	end
	return nil
end

function M.Autoexec.Path()
	local dir = M.Autoexec.Folder()
	if dir == nil then return nil end
	return dir .. "/" .. M.Autoexec.FileName
end

function M.Autoexec.SelfUrl()
	local url = _G.UPTIME_SELF_URL
	if type(url) ~= "string" or url == "" then url = SELF_URL end
	if type(url) ~= "string" then return "" end
	return url
end

-- Installed means the file is there AND still loads something. An
-- executor with no delfile gets the file blanked instead of deleted, so
-- checking existence alone would report ON after the user switched it off.
function M.Autoexec.LegacyPaths()
	local dir = M.Autoexec.Folder()
	local out = {}
	if dir == nil then return out end
	for _, name in ipairs(M.Autoexec.LegacyFileNames) do
		out[#out + 1] = dir .. "/" .. name
	end
	return out
end

local function loadsSomething(path)
	local body = UP.ReadRaw(path)
	if body == nil then return false end
	return string.find(body, "loadstring", 1, true) ~= nil
end

function M.Autoexec.Installed()
	local path = M.Autoexec.Path()
	if path ~= nil and loadsSomething(path) then return true end
	for _, old in ipairs(M.Autoexec.LegacyPaths()) do
		if loadsSomething(old) then return true end
	end
	return false
end

local function removeOne(path)
	if not loadsSomething(path) then return true end
	if F.delfile ~= nil then
		local ok = pcall(F.delfile, path)
		if ok and not loadsSomething(path) then return true end
	end
	return UP.WriteRaw(path, "-- Uptime autoexec disabled\n")
end

-- Why it cannot be switched on, in words the user can act on.
function M.Autoexec.Blocker()
	if F.writefile == nil or F.isfolder == nil or F.isfile == nil then
		return "your executor does not give scripts file access"
	end
	-- Checks only. Blocker runs every time the Status line is drawn, so it
	-- must not have side effects - creating the folder belongs in Install.
	if M.Autoexec.Folder() == nil and F.makefolder == nil then
		return "no autoexec folder next to your executor, and none can be created"
	end
	if M.Autoexec.SelfUrl() == "" then
		return "SELF_URL is not set in this copy of the script"
	end
	return nil
end

function M.Autoexec.Install()
	local blocker = M.Autoexec.Blocker()
	if blocker ~= nil then
		UP.Log("autoexec", "cannot install: " .. blocker)
		return false, blocker
	end
	if M.Autoexec.EnsureFolder() == nil then
		UP.Log("autoexec", "cannot install: no autoexec folder and none could be created")
		return false, "no autoexec folder next to your executor, and one could not be created"
	end
	local path = M.Autoexec.Path()
	local body = table.concat({
		"-- Uptime autoexec loader",
		"-- Written by the Uptime menu. Delete this file, or switch",
		"-- 'Start automatically' off in the menu, to stop it running.",
		string.format("loadstring(game:HttpGet(%q))()", M.Autoexec.SelfUrl()),
	}, "\n")
	local ok = UP.WriteRaw(path, body)
	if ok then
		for _, old in ipairs(M.Autoexec.LegacyPaths()) do
			if loadsSomething(old) then
				removeOne(old)
				UP.Log("autoexec", "cleared the old " .. old)
			end
		end
		UP.Log("autoexec", "installed at " .. path)
		return true, nil
	end
	UP.Log("autoexec", "write failed at " .. path)
	return false, "the write was refused by your executor"
end

function M.Autoexec.Remove()
	local path = M.Autoexec.Path()
	if path == nil then return true end
	local allOk = removeOne(path)
	-- A leftover from the old name would keep loading us regardless.
	for _, old in ipairs(M.Autoexec.LegacyPaths()) do
		if not removeOne(old) then allOk = false end
	end
	if allOk then
		UP.Log("autoexec", "auto start removed")
	else
		UP.Log("autoexec", "could not remove the autoexec file - delete it by hand")
	end
	return allOk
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

--// ---- RAM reduction -------------------------------------------------
-- What a script can actually free inside its own client. Roblox's Luau
-- only allows collectgarbage("count"), so there is no "clear memory"
-- button here - nothing can force a collection. What works is giving the
-- engine less to hold: textures, sounds, other players' meshes.
-- New content streams in as you move, so a sweep repeats on a timer.

M.Ram = {sweeping = false, lastSweep = 0, freed = {}}

function M.Ram.Platform()
	local p = nil
	pcall(function() p = UserInputService:GetPlatform() end)
	if p == nil then return "unknown" end
	return tostring(p):gsub("^Enum%.Platform%.", "")
end

-- Android inside an emulator still reports as Android, so this is a hint
-- about which defaults suit, never a claim about the host machine.
function M.Ram.LooksMobile()
	local p = M.Ram.Platform()
	return p == "Android" or p == "IOS"
end

function M.Ram.StripTextures(root)
	local n = 0
	pcall(function()
		for _, obj in ipairs(root:GetDescendants()) do
			if obj:IsA("MeshPart") and obj.TextureID ~= "" then
				obj.TextureID = ""
				n = n + 1
			elseif obj:IsA("SurfaceAppearance") then
				obj:Destroy()
				n = n + 1
			elseif obj:IsA("Decal") or obj:IsA("Texture") then
				obj.Transparency = 1
				n = n + 1
			end
		end
	end)
	return n
end

function M.Ram.StripSounds()
	local n = 0
	pcall(function()
		for _, svc in ipairs({Workspace, game:GetService("SoundService")}) do
			for _, obj in ipairs(svc:GetDescendants()) do
				if obj:IsA("Sound") then
					obj:Stop()
					obj:Destroy()
					n = n + 1
				end
			end
		end
	end)
	return n
end

function M.Ram.LowMeshDetail(root)
	local n = 0
	pcall(function()
		for _, obj in ipairs(root:GetDescendants()) do
			if obj:IsA("MeshPart") and obj.RenderFidelity ~= Enum.RenderFidelity.Performance then
				obj.RenderFidelity = Enum.RenderFidelity.Performance
				n = n + 1
			end
		end
	end)
	return n
end

-- Other players' characters are meshes, textures and animations this
-- client is holding for no benefit while farming. Off by default: if
-- anything you run reads other players, this takes it away.
function M.Ram.HideOtherPlayers()
	local n = 0
	pcall(function()
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr ~= LocalPlayer and plr.Character ~= nil then
				plr.Character:Destroy()
				n = n + 1
			end
		end
	end)
	return n
end

function M.Ram.TerrainDecoration(off)
	local ok = pcall(function()
		Workspace.Terrain.Decoration = not off
	end)
	return ok
end

-- Security-locked on a normal client. Some executors run with enough
-- identity for it, most do not, so the result is reported rather than
-- assumed.
function M.Ram.Set3d(enabled)
	local ok = pcall(function()
		RunService:Set3dRenderingEnabled(enabled)
	end)
	return ok
end

function M.Ram.Sweep(manual)
	local before = M.MemGuard.CurrentMb()
	local counts = {}

	if UP.Cfg.unloadTextures then
		counts.textures = M.Ram.StripTextures(Workspace)
	end
	if UP.Cfg.stripSounds then
		counts.sounds = M.Ram.StripSounds()
	end
	if UP.Cfg.lowMeshDetail then
		counts.meshes = M.Ram.LowMeshDetail(Workspace)
	end
	if UP.Cfg.hideOtherPlayers then
		counts.players = M.Ram.HideOtherPlayers()
	end
	if UP.Cfg.noTerrainDecoration then
		M.Ram.TerrainDecoration(true)
	end
	if UP.Cfg.stop3dRendering then
		counts.render3d = M.Ram.Set3d(false)
	end

	M.Ram.lastSweep = os.time()
	M.Ram.freed = counts

	local after = M.MemGuard.CurrentMb()
	M.Ram.lastDelta = before - after
	local parts = {}
	for k, v in pairs(counts) do
		parts[#parts + 1] = k .. "=" .. tostring(v)
	end
	table.sort(parts)
	if #parts > 0 or manual then
		UP.Log("ram", string.format("sweep %s  %.0fMb -> %.0fMb",
			(#parts > 0 and table.concat(parts, " ") or "nothing enabled"), before, after))
	end
	return before, after
end

-- Measured on a real session, repeat sweeps freed nothing: the game
-- recreates what we strip, and Roblox does not hand the memory back. So
-- the sweeper watches its own results and stops rather than spending CPU
-- on it forever. One manual sweep still runs whenever asked.
M.Ram.uselessSweeps = 0
M.Ram.paused = false
M.Ram.UselessLimit = 5
M.Ram.WorthwhileMb = 20

function M.Ram.StartSweeper()
	if M.Ram.sweeping then return end
	M.Ram.sweeping = true
	task.spawn(function()
		while M.Ram.sweeping do
			local every = tonumber(UP.Cfg.resweepSeconds) or 120
			if every <= 0 or M.Ram.paused then
				task.wait(10)
			else
				task.wait(every)
				pcall(M.Ram.Sweep, false)
				local freed = tonumber(M.Ram.lastDelta) or 0
				if freed < M.Ram.WorthwhileMb then
					M.Ram.uselessSweeps = M.Ram.uselessSweeps + 1
					if M.Ram.uselessSweeps >= M.Ram.UselessLimit then
						M.Ram.paused = true
						UP.Log("ram", string.format(
							"%d sweeps in a row freed under %dMb - this game does not give the memory back, pausing the timer. Sweep now still works.",
							M.Ram.uselessSweeps, M.Ram.WorthwhileMb))
					end
				else
					M.Ram.uselessSweeps = 0
				end
			end
		end
	end)
end

function M.Ram.ResumeSweeper()
	M.Ram.paused = false
	M.Ram.uselessSweeps = 0
	UP.Log("ram", "sweep timer resumed")
end

function M.Ram.StopSweeper()
	M.Ram.sweeping = false
end

-- One button for a window you are not looking at.
function M.Ram.ApplyEmulatorPreset()
	UP.Cfg.perfMode = "potato"
	UP.Cfg.fpsCap = 20
	UP.Cfg.unloadTextures = true
	UP.Cfg.stripSounds = true
	UP.Cfg.lowMeshDetail = true
	UP.Cfg.noTerrainDecoration = true
	UP.Cfg.resweepSeconds = 120
	UP.Cfg.memGuard = true
	UP.Save()
	M.Perf.Apply("potato")
	if F.setfpscap ~= nil then pcall(F.setfpscap, 20) end
	M.Ram.Sweep(true)
	UP.Log("ram", "applied the background-window preset")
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

--// ---- network -------------------------------------------------------
-- An internet outage and a crash loop look identical to a retry counter:
-- repeated failures, fast. They need opposite responses. A crash loop
-- must stop; an outage must keep waiting, because the fix arrives on its
-- own. So connectivity is checked before a rejoin, and time spent
-- offline is not charged to the breaker.

M.Net = {online = true, offlineSince = 0, lastCheck = 0, waiting = false}

function M.Net.Probe()
	local url = UP.Cfg.netProbeUrl
	if type(url) ~= "string" or url == "" then return true end
	-- The executor's request() reports status without throwing; HttpGet
	-- throwing is itself the signal when request() is unavailable.
	if F.request ~= nil then
		local ok, res = pcall(F.request, {Url = url, Method = "GET"})
		if ok and type(res) == "table" then
			local code = tonumber(res.StatusCode) or 0
			return code > 0
		end
		return false
	end
	local ok = pcall(function() game:HttpGet(url) end)
	return ok == true
end

function M.Net.Check()
	local up = M.Net.Probe()
	M.Net.lastCheck = os.time()
	if up ~= M.Net.online then
		M.Net.online = up
		if up then
			local down = M.Net.offlineSince > 0 and (os.time() - M.Net.offlineSince) or 0
			UP.Log("net", "internet is back after " .. UP.FormatSeconds(down))
			M.Net.offlineSince = 0
		else
			M.Net.offlineSince = os.time()
			UP.Log("net", "internet looks down")
		end
	end
	return up
end

function M.Net.OfflineSeconds()
	if M.Net.online or M.Net.offlineSince == 0 then return 0 end
	return os.time() - M.Net.offlineSince
end

-- Blocks until the probe succeeds. Returns false only if a maximum wait
-- was set and reached; 0 means wait forever, which is what an unattended
-- window actually wants.
function M.Net.WaitForInternet()
	if not UP.Cfg.checkInternet then return true end
	if M.Net.Check() then return true end
	M.Net.waiting = true
	local started = os.time()
	local maxWait = (tonumber(UP.Cfg.netMaxWaitMin) or 0) * 60
	local every = tonumber(UP.Cfg.netProbeSeconds) or 15
	if every < 5 then every = 5 end
	UP.Log("net", "waiting for the internet to come back before rejoining")
	while true do
		task.wait(every)
		if M.Net.Check() then
			M.Net.waiting = false
			return true
		end
		if maxWait > 0 and (os.time() - started) >= maxWait then
			M.Net.waiting = false
			UP.Log("net", "gave up waiting after " .. UP.FormatSeconds(os.time() - started))
			return false
		end
	end
end

-- Independent of the CoreGui error prompt, whose path moves between
-- Roblox versions. If the probe fails for long enough, the connection is
-- gone whether or not a prompt appeared.
function M.Net.StartMonitor()
	if M.Net.monitoring then return end
	M.Net.monitoring = true
	task.spawn(function()
		while M.Net.monitoring do
			local every = tonumber(UP.Cfg.netProbeSeconds) or 15
			if every < 5 then every = 5 end
			task.wait(every)
			if UP.Cfg.checkInternet and not M.Net.waiting then
				pcall(M.Net.Check)
			end
		end
	end)
	UP.Log("net", "watching the connection")
end

--// ---- server connection ---------------------------------------------
-- The error prompt lives in CoreGui and its path moves between Roblox
-- versions, so it cannot be the only way we notice a drop. Ping to the
-- server is a second, independent signal: if the number stops changing
-- while the internet is still up, the connection to the server is gone
-- even though nothing visible has happened yet.

M.Link = {lastPing = nil, lastChange = 0, available = nil, watching = false}

function M.Link.Ping()
	local v = nil
	pcall(function()
		local Stats = game:GetService("Stats")
		v = Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
	end)
	return v
end

function M.Link.StartWatch()
	if M.Link.watching then return end
	M.Link.watching = true
	M.Link.lastChange = os.time()

	local probe = M.Link.Ping()
	M.Link.available = (probe ~= nil)
	if not M.Link.available then
		UP.Log("link", "ping is not readable on this client, using the error prompt alone")
		return
	end
	M.Link.lastPing = probe

	task.spawn(function()
		while M.Link.watching do
			task.wait(5)
			if UP.Cfg.pingStallDetect and not M.Rejoin.inFlight then
				local v = M.Link.Ping()
				if v ~= nil then
					if v ~= M.Link.lastPing then
						M.Link.lastPing = v
						M.Link.lastChange = os.time()
					else
						local stalled = os.time() - M.Link.lastChange
						local limit = tonumber(UP.Cfg.pingStallSeconds) or 45
						if limit > 0 and stalled >= limit then
							-- Only meaningful while the internet itself is up;
							-- if it is down, the outage path owns this.
							local netUp = true
							if UP.Cfg.checkInternet then netUp = M.Net.Check() end
							if netUp then
								UP.Log("link", string.format(
									"ping has not moved for %ds but the internet is fine - the server connection is gone", stalled))
								M.Link.lastChange = os.time()
								M.Rejoin.Go("server connection stalled")
							else
								M.Link.lastChange = os.time()
							end
						end
					end
				end
			end
		end
	end)
	UP.Log("link", "watching the server connection")
end

function M.Link.StallSeconds()
	if M.Link.available ~= true then return -1 end
	return os.time() - M.Link.lastChange
end

--// ---- anti crash ----------------------------------------------------
-- Three different jobs under one heading: stop the client doing work it
-- does not need, notice when it died, and refuse to loop forever if it
-- keeps dying.

M.Crash = {}

--// --- 1. give the client less to do ---

-- The Roblox topbar, chat, playerlist and backpack are all rendered UI
-- that an unattended window has no use for.
function M.Crash.HideRobloxUi(hide)
	local ok = pcall(function()
		local StarterGui = game:GetService("StarterGui")
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, not hide)
	end)
	if not ok then
		UP.Log("crash", "could not change the Roblox interface")
	end
	return ok
end

-- The RAM sweep runs on a timer, so effects that spawn between sweeps
-- are rendered until the next one. This kills them as they appear.
M.Crash.effectHook = nil

function M.Crash.KillNewEffects(on)
	if M.Crash.effectHook ~= nil then
		pcall(function() M.Crash.effectHook:Disconnect() end)
		M.Crash.effectHook = nil
	end
	if not on then return true end
	local ok = pcall(function()
		M.Crash.effectHook = Workspace.DescendantAdded:Connect(function(obj)
			if obj:IsA("ParticleEmitter") or obj:IsA("Trail") or obj:IsA("Smoke")
				or obj:IsA("Fire") or obj:IsA("Sparkles") or obj:IsA("Beam") then
				pcall(function() obj.Enabled = false end)
			elseif obj:IsA("Sound") and UP.Cfg.stripSounds then
				pcall(function() obj:Stop() obj:Destroy() end)
			end
		end)
	end)
	if ok then
		UP.Log("crash", "killing new effects as they spawn")
	end
	return ok
end

--// --- 2. notice when it died ---

function M.Crash.LuaHeapMb()
	local kb = 0
	pcall(function() kb = collectgarbage("count") end)
	return kb / 1024
end

-- A breadcrumb written every 30s. On the next boot, a recent breadcrumb
-- plus cleanExit = false means the client died rather than left.
function M.Crash.StartBreadcrumb()
	if M.Crash.crumbing then return end
	M.Crash.crumbing = true
	task.spawn(function()
		while M.Crash.crumbing do
			task.wait(30)
			UP.Stats.lastAlive = os.time()
			UP.Stats.cleanExit = false
			pcall(UP.SaveProfile)
		end
	end)
end

-- Called before any teleport we start, so our own rejoin is not counted
-- as a crash on the way back in.
function M.Crash.MarkCleanExit()
	UP.Stats.cleanExit = true
	UP.Stats.lastAlive = os.time()
	pcall(UP.SaveProfile)
end

-- Run once at boot, before the breadcrumb loop starts.
function M.Crash.DetectPreviousCrash()
	local last = tonumber(UP.Stats.lastAlive) or 0
	local clean = UP.Stats.cleanExit
	if last == 0 then return false end
	if clean == true then return false end
	local gap = os.time() - last
	-- A gap under two minutes means the client was alive moments before
	-- this boot, without ever marking a clean exit.
	if gap >= 0 and gap < 120 then
		UP.Stats.crashes = (UP.Stats.crashes or 0) + 1
		UP.Log("crash", string.format("previous session ended without warning %ds ago (crash %d)",
			gap, UP.Stats.crashes))
		pcall(UP.SaveProfile)
		return true
	end
	return false
end

-- ScriptContext.Error catches everything the client throws, and a busy
-- game throws constantly - the panel fills with the game's own errors
-- and ours are lost in it. Rate limited, and ours are marked.
M.Crash.errorsThisMinute = 0
M.Crash.errorMinute = 0

function M.Crash.StartErrorLog()
	if not UP.Cfg.logErrors then return end
	pcall(function()
		local ScriptContext = game:GetService("ScriptContext")
		ScriptContext.Error:Connect(function(message, trace, src)
			local minute = math.floor(os.time() / 60)
			if minute ~= M.Crash.errorMinute then
				M.Crash.errorMinute = minute
				M.Crash.errorsThisMinute = 0
			end
			M.Crash.errorsThisMinute = M.Crash.errorsThisMinute + 1
			if M.Crash.errorsThisMinute == 11 then
				UP.Log("error", "...more than 10 errors this minute, holding the rest back")
				return
			end
			if M.Crash.errorsThisMinute > 10 then return end
			local text = tostring(message)
			local mine = string.find(text, "Uptime", 1, true) ~= nil
				or string.find(tostring(trace), "Uptime", 1, true) ~= nil
			UP.Log("error", (mine and "[ours] " or "[game] ") .. text)
		end)
	end)
	UP.Log("crash", "logging script errors (the game's included)")
end

function M.Crash.StartEmergencyGuard()
	if M.Crash.guarding then return end
	M.Crash.guarding = true
	task.spawn(function()
		while M.Crash.guarding do
			task.wait(20)
			local limit = tonumber(UP.Cfg.emergencyMb) or 0
			if limit > 0 then
				local mb = M.MemGuard.CurrentMb()
				if mb > limit then
					UP.Log("crash", string.format("emergency ceiling %dMb passed at %.0fMb, sweeping", limit, mb))
					M.Ram.Sweep(true)
					task.wait(3)
					if M.MemGuard.CurrentMb() > limit then
						UP.Log("crash", "still over after a sweep, rejoining before the client dies")
						M.Rejoin.Go("emergency memory ceiling")
					end
				end
			end
		end
	end)
end

--// --- 3. refuse to loop forever ---
-- A rejoin loop was survivable when it died with the process. With the
-- autoexec switch on it re-arms every launch, so it needs a hard stop.

-- Entries are {t = when, short = was the session before it brief}.
-- Older builds stored a bare number; those are read as short so an
-- upgrade does not silently forget a loop in progress.
local function entryTime(e)
	if type(e) == "number" then return e end
	if type(e) == "table" then return tonumber(e.t) or 0 end
	return 0
end

local function entryShort(e)
	if type(e) == "number" then return true end
	if type(e) == "table" then return e.short == true end
	return false
end

function M.Crash.PruneRejoins()
	local window = (tonumber(UP.Cfg.breakerWindowMin) or 10) * 60
	local now = os.time()
	local kept = {}
	local shortCount = 0
	if type(UP.Stats.recentRejoins) == "table" then
		for _, e in ipairs(UP.Stats.recentRejoins) do
			local t = entryTime(e)
			if t > 0 and (now - t) < window then
				kept[#kept + 1] = e
				if entryShort(e) then shortCount = shortCount + 1 end
			end
		end
	end
	UP.Stats.recentRejoins = kept
	return shortCount, #kept
end

-- A crash loop dies within seconds of coming back. Flaky wifi gives you
-- a healthy session and then drops it. Both produce frequent rejoins, so
-- frequency alone cannot tell them apart - session length can, and only
-- the short ones are evidence of a loop.
function M.Crash.RecordRejoin()
	M.Crash.PruneRejoins()
	local lived = UP.Uptime()
	local healthy = tonumber(UP.Cfg.minHealthySeconds) or 90
	local wasShort = lived < healthy
	if wasShort then
		UP.Stats.shortSessions = (UP.Stats.shortSessions or 0) + 1
	else
		UP.Stats.dropouts = (UP.Stats.dropouts or 0) + 1
	end
	UP.Stats.recentRejoins[#UP.Stats.recentRejoins + 1] = {t = os.time(), short = wasShort}
	while #UP.Stats.recentRejoins > 30 do
		table.remove(UP.Stats.recentRejoins, 1)
	end
	UP.Log("rejoin", string.format("session lasted %s - counted as %s",
		UP.FormatSeconds(lived), wasShort and "a short session" or "a dropout, not a loop"))
	pcall(UP.SaveProfile)
end

-- True means stop. Counts persist in the profile, so the breaker holds
-- across a rejoin instead of resetting every launch.
function M.Crash.BreakerTripped()
	if not UP.Cfg.crashBreaker then return false end
	if UP.Stats.breakerTripped == true then return true end
	local shortCount, total = M.Crash.PruneRejoins()
	local maxN = tonumber(UP.Cfg.breakerMax) or 5
	if maxN > 0 and shortCount >= maxN then
		UP.Stats.breakerTripped = true
		pcall(UP.SaveProfile)
		UP.Log("crash", string.format(
			"BREAKER TRIPPED: %d sessions died within %ss, inside %s minutes. That is a loop, not a bad connection. Reset it in the Crash tab.",
			shortCount, tostring(UP.Cfg.minHealthySeconds), tostring(UP.Cfg.breakerWindowMin)))
		return true
	end
	if total > shortCount and total >= maxN then
		UP.Log("crash", string.format(
			"%d rejoins recently but only %d were short - treating this as a flaky connection, not a loop",
			total, shortCount))
	end
	return false
end

function M.Crash.ResetBreaker()
	UP.Stats.breakerTripped = false
	UP.Stats.recentRejoins = {}
	pcall(UP.SaveProfile)
	UP.Log("crash", "breaker reset")
end

-- Each consecutive rejoin waits longer, so a server that drops us
-- instantly is not hit once every ten seconds forever.
function M.Crash.BackoffSeconds(attempt)
	local base = tonumber(UP.Cfg.backoffBase) or 10
	local cap = tonumber(UP.Cfg.backoffMax) or 300
	if base <= 0 then return 0 end
	local n = math.max(0, (tonumber(attempt) or 1) - 1)
	if n > 10 then n = 10 end
	local wait = base * (2 ^ n)
	if wait > cap then wait = cap end
	return math.floor(wait)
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
--// Game modules
--// Detection runs on a reader thread before the UI is built, and
--// records a plain string. The UI then reads that string, never the
--// game, so building tabs cannot cost the UI thread its capabilities.
--// ===================================================================

local SUITE = {}
SUITE.Version = SUITE_VERSION
SUITE.Game = nil
SUITE.GameName = "unrecognised"
SUITE.Detected = false

SUITE.Registry = {
	{
		id = "bloxstrike",
		name = "BloxStrike",
		-- Instance lookups only. No require, no module calls.
		detect = function()
			local nr = RS:FindFirstChild("NetworkRemotes")
			if nr == nil then return false end
			local store = nr:FindFirstChild("Store")
			if store == nil then return false end
			return store:FindFirstChild("PurchaseCase") ~= nil
				and store:FindFirstChild("OpenCase") ~= nil
		end,
	},
}

function SUITE.Detect()
	for _, entry in ipairs(SUITE.Registry) do
		local ok, hit = pcall(entry.detect)
		if ok and hit then
			SUITE.Game = entry.id
			SUITE.GameName = entry.name
			SUITE.Detected = true
			return entry.id
		end
	end
	SUITE.Game = nil
	SUITE.GameName = "unrecognised"
	SUITE.Detected = true
	return nil
end

function SUITE.Has(id)
	return SUITE.Game == id
end

--// ===================================================================
--// Game module: BloxStrike cases
--// ===================================================================

--// ---- executor shims ---------------------------------------------

-- Uptime's shims cover most of this; these two are only used here.
local BF = {}
BF.hookmeta = pick("function", hookmetamethod)
BF.getnamecall = pick("function", getnamecallmethod)

--// ---- store ------------------------------------------------------

local BSX = {}
BSX.Version = SUITE_VERSION
BSX.Root = "bsx_cases"
BSX.ProfileDir = "bsx_cases/profiles"
BSX.Events = {}
BSX.Session = {bought = 0, opened = 0, spent = 0, denied = 0, errors = 0, started = os.time()}

BSX.InstanceId = "unknown"
pcall(function()
	if LocalPlayer ~= nil and LocalPlayer.UserId ~= nil then
		BSX.InstanceId = tostring(LocalPlayer.UserId)
	end
end)
BSX.ProfilePath = BSX.ProfileDir .. "/" .. BSX.InstanceId .. ".json"

BSX.Defaults = {
	-- buying and opening
	enabled = false,
	caseId = "",
	buyCount = 1,
	openAfterBuy = true,
	loopEnabled = false,
	loopDelay = 5,

	-- limits. These exist so a loop cannot empty an account overnight.
	keepCredits = 0,
	maxSpendSession = 0,
	maxCasesSession = 0,

	-- bot link
	relayUrl = "",
	relayKey = "",
	pollSeconds = 5,
	reportSeconds = 60,
	botEnabled = false,

	-- Learned call captures, keyed by case id:
	--   learned[caseId] = {purchase = "<json>", open = "<json>"}
	-- Per case because the id is sealed inside a buffer and cannot be
	-- swapped out of a capture.
	learned = {},
}

--// ---- mailbox ------------------------------------------------------
-- The only thing that crosses between a reader thread and the UI
-- thread. Plain values only; no Instances, no functions.

BSX.Mail = {
	cases = {},
	caseNames = {"loading..."},
	credits = nil,
	creditsKnown = false,
	storeRemotes = -1,
	lastRead = 0,
	notice = nil,
	casesDirty = true,
}

function BSX.Notice(text)
	BSX.Mail.notice = text
end

function BSX.Log(kind, text)
	local line = string.format("[%s] %s: %s", os.date("%H:%M:%S"), tostring(kind), tostring(text))
	BSX.Events[#BSX.Events + 1] = line
	if #BSX.Events > 80 then table.remove(BSX.Events, 1) end
	print("[BSX] " .. line)
end

function BSX.RecentLog(n)
	n = n or 12
	local first = math.max(1, #BSX.Events - n + 1)
	local out = {}
	for i = first, #BSX.Events do out[#out + 1] = BSX.Events[i] end
	if #out == 0 then return "(nothing yet)" end
	return table.concat(out, "\n")
end

function BSX.Encode(t)
	local ok, s = pcall(function() return HttpService:JSONEncode(t) end)
	if ok then return s end
	return nil
end

function BSX.Decode(s)
	if type(s) ~= "string" then return nil end
	local ok, t = pcall(function() return HttpService:JSONDecode(s) end)
	if ok and type(t) == "table" then return t end
	return nil
end

function BSX.ReadRaw(path)
	if not canFile() then return nil end
	local exists = false
	pcall(function() exists = F.isfile(path) end)
	if not exists then return nil end
	local ok, raw = pcall(F.readfile, path)
	if ok and type(raw) == "string" and raw ~= "" then return raw end
	return nil
end

function BSX.WriteRaw(path, data)
	if F.writefile == nil then return false end
	return pcall(F.writefile, path, data) == true
end

function BSX.Normalize(t)
	local out = {}
	for k, def in pairs(BSX.Defaults) do out[k] = def end
	if type(t) ~= "table" then return out end
	for k, def in pairs(BSX.Defaults) do
		if type(t[k]) == type(def) then out[k] = t[k] end
	end
	return out
end

function BSX.Load()
	if canFile() then
		pcall(function()
			if not F.isfolder(BSX.Root) then F.makefolder(BSX.Root) end
			if not F.isfolder(BSX.ProfileDir) then F.makefolder(BSX.ProfileDir) end
		end)
	end
	local json = BSX.Decode(BSX.ReadRaw(BSX.ProfilePath))
	BSX.Cfg = BSX.Normalize(json and json.Config)
	BSX.Totals = (json and type(json.Totals) == "table") and json.Totals
		or {bought = 0, opened = 0, spent = 0}
	BSX.Ready = canFile()
end

function BSX.Save()
	if F.writefile == nil then return false end
	local raw = BSX.Encode({
		Tool = "BSX-Cases",
		Version = SUITE_VERSION,
		InstanceId = BSX.InstanceId,
		Config = BSX.Cfg,
		Totals = BSX.Totals,
		SavedAt = os.time(),
	})
	if raw == nil then return false end
	return BSX.WriteRaw(BSX.ProfilePath, raw)
end

--// ===================================================================
--// Game bindings. Every path below was read off the running build.
--// ===================================================================

local G = {}
BSX.G = G

-- Confirmed on place 114234929420007:
--   ReplicatedStorage.NetworkRemotes.Store.{PurchaseCase, OpenCase,
--   CaseOpened, CaseOpenDenied, CaseOpenSequenceFinished, ...}
G.StorePath = {"NetworkRemotes", "Store"}
G.CasesPath = {"Database", "Components", "Libraries", "Cases"}
G.DataPath  = {"Controllers", "DataController"}

local function resolve(parts)
	local obj = RS
	for _, part in ipairs(parts) do
		if obj == nil then return nil end
		obj = obj:FindFirstChild(part)
	end
	return obj
end

function G.StoreFolder()
	return resolve(G.StorePath)
end

function G.Remote(name)
	local folder = G.StoreFolder()
	if folder == nil then return nil end
	local r = folder:FindFirstChild(name)
	if r ~= nil and (r:IsA("RemoteEvent") or r:IsA("RemoteFunction")) then return r end
	return nil
end

--// ---- case library ------------------------------------------------

G.casesModule = nil

function G.Cases()
	if G.casesModule ~= nil then return G.casesModule end
	local m = resolve(G.CasesPath)
	if m == nil then return nil end
	local ok, mod = pcall(require, m)
	if ok and type(mod) == "table" then
		G.casesModule = mod
		return mod
	end
	return nil
end

-- Returns {id = ..., name = ..., price = ..., enabled = ...} for each
-- case the game currently lists. 37 of them on the build this was
-- written against; read live rather than hardcoded so a new case or a
-- price change needs no edit here.
function G.CaseList()
	local Cases = G.Cases()
	if Cases == nil then return {} end
	local ok, raw = pcall(Cases.GetCases)
	if not ok or type(raw) ~= "table" then return {} end
	local out = {}
	for key, c in pairs(raw) do
		if type(c) == "table" then
			local id = c.caseId or (type(key) == "string" and key or nil)
			if id ~= nil then
				local enabled = true
				if c.isEnabled ~= nil then enabled = c.isEnabled == true end
				out[#out + 1] = {
					id = tostring(id),
					name = tostring(c.name or id),
					price = tonumber(c.price) or 0,
					enabled = enabled,
					rarity = tostring(c.caseRarity or ""),
					status = tostring(c.status or ""),
				}
			end
		end
	end
	table.sort(out, function(a, b)
		if a.price == b.price then return a.name < b.name end
		return a.price < b.price
	end)
	return out
end

function G.CaseById(id)
	for _, c in ipairs(G.CaseList()) do
		if c.id == id then return c end
	end
	return nil
end

function G.CaseNames()
	local names = {}
	for _, c in ipairs(G.CaseList()) do
		if c.enabled then
			names[#names + 1] = string.format("%s (%d)", c.name, c.price)
		end
	end
	if #names == 0 then names[1] = "no cases readable" end
	return names
end

function G.CaseFromLabel(label)
	for _, c in ipairs(G.CaseList()) do
		if string.format("%s (%d)", c.name, c.price) == label then return c end
	end
	return nil
end

--// ---- credits -----------------------------------------------------
-- DataController.Get takes a key; calling it bare returns nil. The key
-- name is not readable from here, so the candidates below are tried once
-- and whichever yields a number is remembered. If none does, credits
-- read as unknown and spend limits fall back to case count.

G.creditKey = nil
G.CreditKeys = {"Credits", "credits", "Currency", "currency", "Balance", "balance", "Money", "money"}

function G.DataGet(key)
	local m = resolve(G.DataPath)
	if m == nil then return nil end
	local ok, mod = pcall(require, m)
	if not ok or type(mod) ~= "table" or type(mod.Get) ~= "function" then return nil end
	local ok2, res = offThread(mod.Get, key)
	if ok2 then return res end
	return nil
end

function G.Credits()
	if G.creditKey ~= nil then
		local v = G.DataGet(G.creditKey)
		if type(v) == "number" then return v end
		local n = tonumber(v)
		if n ~= nil then return n end
	end
	for _, key in ipairs(G.CreditKeys) do
		local v = G.DataGet(key)
		local n = type(v) == "number" and v or tonumber(v)
		if n ~= nil then
			G.creditKey = key
			BSX.Log("credits", "reading credits from DataController key '" .. key .. "'")
			return n
		end
		if type(v) == "table" then
			for _, inner in ipairs(G.CreditKeys) do
				-- A game table can carry a metatable that errors on an
				-- unknown index, which would throw straight out of the
				-- reader and leave the rest of a pass undone.
				local okIdx, n2 = pcall(function() return tonumber(v[inner]) end)
				if okIdx and n2 ~= nil then
					G.creditKey = key
					BSX.Log("credits", "reading credits from DataController '" .. key .. "." .. inner .. "'")
					G.creditSubKey = inner
					return n2
				end
			end
		end
	end
	return nil
end

--// ---- learn mode --------------------------------------------------
-- A ModuleScript's source cannot be read at runtime, so the arguments
-- PurchaseCase and OpenCase expect are not knowable from here. Rather
-- than invent a signature, the outbound call is hooked once while the
-- user buys a case by hand, and exactly what the game sent is recorded
-- and replayed later.

G.Learn = {hooked = false, watching = false}

-- BloxStrike serialises the case id into a buffer before sending, so a
-- captured call cannot be stored as JSON and the id cannot be swapped
-- out of it. Buffers are kept as their raw bytes instead and rebuilt on
-- replay, which means a capture only ever replays the case it was
-- learned from - hence learning per case.
local function packValue(v, depth)
	depth = (depth or 0) + 1
	if depth > 6 then return nil end
	local t = typeof ~= nil and typeof(v) or type(v)
	if t == "buffer" then
		local ok, bytes = pcall(function() return buffer.tostring(v) end)
		if ok then return {__buf = bytes} end
		return nil
	end
	if t == "table" then
		local out = {__tbl = {}}
		for k, val in pairs(v) do
			if type(k) == "string" or type(k) == "number" then
				local packed = packValue(val, depth)
				if packed ~= nil then out.__tbl[tostring(k)] = packed end
			end
		end
		return out
	end
	if t == "string" or t == "number" or t == "boolean" then
		return {__raw = v}
	end
	-- Instances, userdata and functions are not storable. Replay of a
	-- call containing one is refused rather than silently sending nil.
	return {__unsupported = t}
end

local function unpackValue(v)
	if type(v) ~= "table" then return nil, "bad record" end
	if v.__buf ~= nil then
		local ok, buf = pcall(function() return buffer.fromstring(v.__buf) end)
		if ok then return buf end
		return nil, "could not rebuild the buffer"
	end
	if v.__raw ~= nil then return v.__raw end
	if v.__unsupported ~= nil then return nil, "the call carries a " .. tostring(v.__unsupported) .. ", which cannot be replayed" end
	if v.__tbl ~= nil then
		local out = {}
		for k, inner in pairs(v.__tbl) do
			local val, err = unpackValue(inner)
			if err ~= nil then return nil, err end
			local nk = tonumber(k)
			out[nk ~= nil and nk or k] = val
		end
		return out
	end
	return nil, "unknown record"
end

function G.PackArgs(args)
	local out = {}
	for i, v in ipairs(args) do out[i] = packValue(v) end
	return out
end

function G.UnpackArgs(packed)
	local out = {}
	for i, v in ipairs(packed) do
		local val, err = unpackValue(v)
		if err ~= nil then return nil, err end
		out[i] = val
	end
	return out
end

function G.DescribeArgs(args)
	local bits = {}
	for i, v in ipairs(args) do
		local t = typeof ~= nil and typeof(v) or type(v)
		if t == "table" then
			bits[#bits + 1] = i .. ":table"
		else
			bits[#bits + 1] = i .. ":" .. t .. "=" .. tostring(v)
		end
	end
	if #bits == 0 then return "(no arguments)" end
	return table.concat(bits, "  ")
end

function G.StartLearn()
	if G.Learn.hooked then
		G.Learn.watching = true
		BSX.Log("learn", "watching - buy and open one case by hand now")
		return true
	end
	if BF.hookmeta == nil or BF.getnamecall == nil then
		BSX.Log("learn", "this executor has no hookmetamethod, learn mode is unavailable")
		return false
	end

	local purchase = G.Remote("PurchaseCase")
	local open = G.Remote("OpenCase")
	if purchase == nil or open == nil then
		BSX.Log("learn", "Store remotes not found, cannot learn")
		return false
	end

	local old
	old = BF.hookmeta(game, "__namecall", function(self, ...)
		local method = BF.getnamecall()
		if G.Learn.watching and (method == "FireServer" or method == "InvokeServer") then
			if self == purchase or self == open then
				local args = {...}
				local which = (self == purchase) and "purchase" or "open"
				local desc = G.DescribeArgs(args)
				local caseId = BSX.Cfg.caseId
				if caseId == nil or caseId == "" then
					BSX.Log("learn", "captured a " .. which ..
						" but no case is selected - pick one on the Buy tab first, then learn again")
					if G.OnLearned ~= nil then pcall(G.OnLearned, which, "no case selected") end
				else
					local encoded = BSX.Encode(G.PackArgs(args))
					if encoded ~= nil then
						BSX.Cfg.learned = BSX.Cfg.learned or {}
						BSX.Cfg.learned[caseId] = BSX.Cfg.learned[caseId] or {}
						BSX.Cfg.learned[caseId][which] = encoded
						pcall(BSX.Save)
						BSX.Log("learn", caseId .. " " .. which .. " -> " .. desc)
					else
						BSX.Log("learn", "could not store the " .. which .. " call")
					end
					if G.OnLearned ~= nil then pcall(G.OnLearned, which, caseId .. ": " .. desc) end
				end
			end
		end
		return old(self, ...)
	end)

	G.Learn.hooked = true
	G.Learn.watching = true
	BSX.Log("learn", "watching - buy and open one case by hand now")
	return true
end

function G.StopLearn()
	G.Learn.watching = false
	BSX.Log("learn", "stopped watching")
end

function G.LearnedArgs(which, caseId)
	local all = BSX.Cfg.learned
	if type(all) ~= "table" then return nil end
	local forCase = all[caseId]
	if type(forCase) ~= "table" then return nil end
	local raw = forCase[which]
	if type(raw) ~= "string" or raw == "" then return nil end
	local packed = BSX.Decode(raw)
	if type(packed) ~= "table" then return nil end
	return packed
end

function G.HasLearned(which, caseId)
	return G.LearnedArgs(which, caseId) ~= nil
end

function G.LearnedCases()
	local out = {}
	local all = BSX.Cfg.learned
	if type(all) ~= "table" then return out end
	for id, rec in pairs(all) do
		if type(rec) == "table" and rec.purchase ~= nil then out[#out + 1] = id end
	end
	table.sort(out)
	return out
end

-- The case id lives inside the buffer, so there is nothing to swap: a
-- capture replays exactly the case it was learned from.
function G.BuildArgs(which, caseId)
	local packed = G.LearnedArgs(which, caseId)
	if packed == nil then
		return nil, "nothing learned for " .. tostring(caseId) ..
			" - pick that case, press Start watching, and buy one by hand"
	end
	return G.UnpackArgs(packed)
end


--// ---- reader -------------------------------------------------------
-- Runs on its own thread forever. Everything here touches the game, so
-- nothing here may ever touch Rayfield - it leaves results in BSX.Mail
-- and the UI loop picks them up.

-- Each field is read under its own pcall. V1.03 read them in sequence
-- and an error in the credits hunt left storeRemotes reporting -1
-- forever, which looked like a missing Store folder that was there all
-- along.
function G.ReadOnce()
	pcall(G.ReadCases)
	pcall(G.ReadCredits)
	pcall(G.ReadStore)
	BSX.Mail.lastRead = os.time()
end

function G.ReadCases()
	local list = G.CaseList()
	if #list > 0 then
		BSX.Mail.cases = list
		local names = {}
		for _, c in ipairs(list) do
			if c.enabled then
				names[#names + 1] = string.format("%s (%d)", c.name, c.price)
			end
		end
		if #names == 0 then names[1] = "no cases enabled" end
		BSX.Mail.caseNames = names
		BSX.Mail.casesDirty = true
	end
end

function G.ReadCredits()
	local credits = G.Credits()
	BSX.Mail.credits = credits
	BSX.Mail.creditsKnown = credits ~= nil
end

function G.ReadStore()
	local store = G.StoreFolder()
	if store == nil then
		BSX.Mail.storeRemotes = 0
		return
	end
	local n = 0
	for _ in ipairs(store:GetChildren()) do n = n + 1 end
	BSX.Mail.storeRemotes = n
end

G.readerRunning = false

function G.StartReader()
	if G.readerRunning then return end
	G.readerRunning = true
	task.spawn(function()
		pcall(G.ReadOnce)
		while G.readerRunning do
			task.wait(20)
			pcall(G.ReadOnce)
		end
	end)
end

-- Runs a piece of game work on a fresh reader thread and leaves a line
-- in Mail for the UI. Never returns a value to the caller, because the
-- caller is usually the UI thread and must not wait on game code.
function G.Do(label, fn)
	task.spawn(function()
		local ok, result = pcall(fn)
		if ok then
			if type(result) == "string" and result ~= "" then
				BSX.Notice(result)
			end
		else
			BSX.Notice(label .. " failed: " .. tostring(result))
			BSX.Log(label, tostring(result))
		end
		pcall(G.ReadOnce)
	end)
end

--// ===================================================================
--// Buying and opening
--// ===================================================================

local A = {}
BSX.A = A

A.busy = false
A.looping = false
A.lastResult = "nothing yet"

-- Every limit is checked before each individual case, not once per
-- batch. A loop left running overnight with no ceiling is how an
-- account ends up empty, so maxSpendSession and keepCredits are the
-- things standing between a typo and that.
function A.CheckLimits(price)
	local c = BSX.Cfg
	if c.maxCasesSession > 0 and BSX.Session.bought >= c.maxCasesSession then
		return false, "session case limit reached (" .. tostring(c.maxCasesSession) .. ")"
	end
	if c.maxSpendSession > 0 and (BSX.Session.spent + price) > c.maxSpendSession then
		return false, "session spend limit reached (" .. tostring(c.maxSpendSession) .. ")"
	end
	-- Called from reader threads only, so reading the game here is fine.
	local credits = BSX.G.Credits()
	if credits ~= nil then
		if (credits - price) < c.keepCredits then
			return false, string.format("would drop below the %d credits you asked to keep (have %d)",
				c.keepCredits, credits)
		end
	end
	return true, nil
end

function A.FireStore(remoteName, args)
	local remote = BSX.G.Remote(remoteName)
	if remote == nil then
		return false, "remote " .. remoteName .. " not found"
	end
	if args == nil then
		return false, "no learned arguments for this call - run Learn first"
	end
	local ok, err = pcall(function()
		if remote:IsA("RemoteFunction") then
			remote:InvokeServer(table.unpack(args))
		else
			remote:FireServer(table.unpack(args))
		end
	end)
	if not ok then return false, tostring(err) end
	return true, nil
end

function A.BuyOne(caseId)
	local case = BSX.G.CaseById(caseId)
	if case == nil then return false, "no case with id " .. tostring(caseId) end
	if not case.enabled then return false, case.name .. " is not enabled right now" end

	local allowed, why = A.CheckLimits(case.price)
	if not allowed then return false, why end

	local args, why2 = BSX.G.BuildArgs("purchase", caseId)
	if args == nil then return false, why2 end
	local ok, err = A.FireStore("PurchaseCase", args)
	if not ok then
		BSX.Session.errors = BSX.Session.errors + 1
		return false, err
	end

	BSX.Session.bought = BSX.Session.bought + 1
	BSX.Session.spent = BSX.Session.spent + case.price
	BSX.Totals.bought = (BSX.Totals.bought or 0) + 1
	BSX.Totals.spent = (BSX.Totals.spent or 0) + case.price
	pcall(BSX.Save)
	BSX.Log("buy", case.name .. " for " .. tostring(case.price))
	return true, nil
end

function A.OpenOne(caseId)
	local args, why2 = BSX.G.BuildArgs("open", caseId)
	if args == nil then return false, why2 end
	local ok, err = A.FireStore("OpenCase", args)
	if not ok then
		BSX.Session.errors = BSX.Session.errors + 1
		return false, err
	end
	BSX.Session.opened = BSX.Session.opened + 1
	BSX.Totals.opened = (BSX.Totals.opened or 0) + 1
	pcall(BSX.Save)
	BSX.Log("open", "opened " .. tostring(caseId))
	return true, nil
end

function A.Run(caseId, count)
	if A.busy then return false, "already working" end
	caseId = caseId or BSX.Cfg.caseId
	if caseId == nil or caseId == "" then return false, "pick a case first" end
	count = math.max(1, tonumber(count) or BSX.Cfg.buyCount or 1)

	A.busy = true
	local done, failReason = 0, nil
	for _ = 1, count do
		local ok, why = A.BuyOne(caseId)
		if not ok then failReason = why break end
		if BSX.Cfg.openAfterBuy then
			task.wait(0.6)
			local ok2, why2 = A.OpenOne(caseId)
			if not ok2 then failReason = why2 break end
		end
		done = done + 1
		task.wait(0.4)
	end
	A.busy = false

	if failReason ~= nil then
		A.lastResult = string.format("%d done, then stopped: %s", done, failReason)
		BSX.Log("run", A.lastResult)
		return false, failReason
	end
	A.lastResult = string.format("%d case(s) done", done)
	return true, nil
end

function A.StartLoop()
	if A.looping then return end
	A.looping = true
	BSX.Cfg.loopEnabled = true
	pcall(BSX.Save)
	BSX.Log("loop", "started")
	task.spawn(function()
		while A.looping and BSX.Cfg.loopEnabled do
			local ok, why = A.Run(BSX.Cfg.caseId, BSX.Cfg.buyCount)
			if not ok then
				BSX.Log("loop", "stopping: " .. tostring(why))
				A.looping = false
				BSX.Cfg.loopEnabled = false
				pcall(BSX.Save)
				break
			end
			local delay = math.max(1, tonumber(BSX.Cfg.loopDelay) or 5)
			task.wait(delay)
		end
	end)
end

function A.StopLoop()
	A.looping = false
	BSX.Cfg.loopEnabled = false
	pcall(BSX.Save)
	BSX.Log("loop", "stopped")
end

-- Results come back on their own remotes, so what actually happened is
-- reported by the server rather than assumed from a successful fire.
function A.WatchResults()
	local opened = BSX.G.Remote("CaseOpened")
	if opened ~= nil then
		pcall(function()
			opened.OnClientEvent:Connect(function(...)
				local args = {...}
				local desc = BSX.G.DescribeArgs(args)
				A.lastResult = desc
				BSX.Log("result", desc)
				if BSX.OnResult ~= nil then pcall(BSX.OnResult, desc) end
			end)
		end)
	end
	local denied = BSX.G.Remote("CaseOpenDenied")
	if denied ~= nil then
		pcall(function()
			denied.OnClientEvent:Connect(function(...)
				BSX.Session.denied = BSX.Session.denied + 1
				local desc = BSX.G.DescribeArgs({...})
				A.lastResult = "denied: " .. desc
				BSX.Log("denied", desc)
				-- The server refusing is a reason to stop, not to retry
				-- harder: it usually means out of credits or rate limited.
				if A.looping then
					BSX.Log("loop", "stopping because the server denied an open")
					A.StopLoop()
				end
			end)
		end)
	end
end

-- Reads BSX.Mail only. The UI thread calls this, and a single game read
-- here would cost that thread every later Rayfield call.
function A.StatusTable()
	local credits = BSX.Mail.credits
	local case = nil
	for _, c in ipairs(BSX.Mail.cases) do
		if c.id == BSX.Cfg.caseId then case = c break end
	end
	return {
		version = BSX.Version,
		instance = BSX.InstanceId,
		player = (LocalPlayer and LocalPlayer.Name) or "?",
		credits = credits,
		creditsKnown = BSX.Mail.creditsKnown,
		case = case and case.name or "(none picked)",
		caseId = BSX.Cfg.caseId,
		casePrice = case and case.price or 0,
		looping = A.looping,
		busy = A.busy,
		learnedPurchase = BSX.G.HasLearned("purchase", BSX.Cfg.caseId),
		learnedOpen = BSX.G.HasLearned("open", BSX.Cfg.caseId),
		learnedCases = BSX.G.LearnedCases(),
		session = {
			bought = BSX.Session.bought,
			opened = BSX.Session.opened,
			spent = BSX.Session.spent,
			denied = BSX.Session.denied,
			errors = BSX.Session.errors,
			uptime = os.time() - BSX.Session.started,
		},
		totals = BSX.Totals,
		lastResult = A.lastResult,
	}
end

--// ===================================================================
--// Discord bridge
--// A webhook only goes one way, so this talks to a small relay you run.
--// The script POSTs status to it and polls it for commands; the Discord
--// bot sits on the other side of the same relay. The bot token never
--// touches this script - it lives in the relay's .env on your machine.
--// ===================================================================

local B = {}
BSX.B = B

B.running = false
B.lastPost = 0
B.lastPoll = 0
B.lastError = ""
B.connected = false

local function endpoint(path)
	local base = BSX.Cfg.relayUrl
	if type(base) ~= "string" or base == "" then return nil end
	base = string.gsub(base, "/+$", "")
	return base .. path
end

function B.Post(path, body)
	if F.request == nil then
		B.lastError = "this executor has no request function"
		return nil
	end
	local url = endpoint(path)
	if url == nil then
		B.lastError = "no relay URL set"
		return nil
	end
	local payload = BSX.Encode(body or {})
	local ok, res = pcall(F.request, {
		Url = url,
		Method = "POST",
		Headers = {
			["Content-Type"] = "application/json",
			["X-BSX-Key"] = tostring(BSX.Cfg.relayKey or ""),
			["X-BSX-Instance"] = BSX.InstanceId,
		},
		Body = payload,
	})
	if not ok or type(res) ~= "table" then
		B.lastError = "relay unreachable"
		B.connected = false
		return nil
	end
	local code = tonumber(res.StatusCode) or 0
	if code < 200 or code >= 300 then
		B.lastError = "relay returned " .. tostring(code)
		B.connected = false
		return nil
	end
	B.connected = true
	B.lastError = ""
	return BSX.Decode(res.Body)
end

function B.Report()
	local status = BSX.A.StatusTable()
	status.log = BSX.RecentLog(8)
	local res = B.Post("/status", status)
	B.lastPost = os.time()
	return res
end

--// ---- commands ----------------------------------------------------
-- Anything the menu can do, the bot can do. Each command names what it
-- changed so the bot can echo it back into the channel.

B.Handlers = {}

B.Handlers["status"] = function()
	return true, "status sent"
end

B.Handlers["start"] = function()
	BSX.A.StartLoop()
	return true, "loop started"
end

B.Handlers["stop"] = function()
	BSX.A.StopLoop()
	return true, "loop stopped"
end

B.Handlers["buy"] = function(args)
	local n = tonumber(args and args.count) or BSX.Cfg.buyCount
	local caseId = (args and args.caseId ~= nil and args.caseId ~= "") and args.caseId or BSX.Cfg.caseId
	local ok, why = BSX.A.Run(caseId, n)
	if ok then return true, string.format("bought %s x%d", tostring(caseId), n) end
	return false, tostring(why)
end

B.Handlers["open"] = function(args)
	local n = math.max(1, tonumber(args and args.count) or 1)
	local caseId = (args and args.caseId ~= nil and args.caseId ~= "") and args.caseId or BSX.Cfg.caseId
	local done = 0
	for _ = 1, n do
		local ok, why = BSX.A.OpenOne(caseId)
		if not ok then return false, string.format("opened %d then: %s", done, tostring(why)) end
		done = done + 1
		task.wait(0.5)
	end
	return true, string.format("opened %s x%d", tostring(caseId), done)
end

B.Handlers["cases"] = function()
	local list = BSX.G.CaseList()
	local bits = {}
	for _, c in ipairs(list) do
		if c.enabled then
			bits[#bits + 1] = string.format("%s = %s (%d)", c.id, c.name, c.price)
		end
	end
	return true, table.concat(bits, "\n")
end

B.Handlers["set"] = function(args)
	local key = args and args.key
	if type(key) ~= "string" or BSX.Defaults[key] == nil then
		return false, "unknown setting: " .. tostring(key)
	end
	local def = BSX.Defaults[key]
	local raw = args.value
	local value
	if type(def) == "boolean" then
		local s = string.lower(tostring(raw))
		value = (s == "true" or s == "1" or s == "on" or s == "yes")
	elseif type(def) == "number" then
		value = tonumber(raw)
		if value == nil then return false, key .. " expects a number" end
	else
		value = tostring(raw)
	end
	BSX.Cfg[key] = value
	pcall(BSX.Save)
	if BSX.OnRemoteChange ~= nil then pcall(BSX.OnRemoteChange) end
	return true, string.format("%s = %s", key, tostring(value))
end

B.Handlers["get"] = function(args)
	local key = args and args.key
	if type(key) == "string" and BSX.Defaults[key] ~= nil then
		return true, string.format("%s = %s", key, tostring(BSX.Cfg[key]))
	end
	local bits = {}
	local keys = {}
	for k in pairs(BSX.Defaults) do keys[#keys + 1] = k end
	table.sort(keys)
	for _, k in ipairs(keys) do
		-- the relay key is a shared secret; it is not echoed into a channel
		if k ~= "relayKey" then
			bits[#bits + 1] = string.format("%s = %s", k, tostring(BSX.Cfg[k]))
		end
	end
	return true, table.concat(bits, "\n")
end

B.Handlers["learn"] = function()
	local ok = BSX.G.StartLearn()
	if ok then return true, "learn mode on - buy and open one case by hand" end
	return false, "learn mode unavailable on this executor"
end

function B.Execute(cmd)
	if type(cmd) ~= "table" or type(cmd.name) ~= "string" then
		return false, "bad command"
	end
	local handler = B.Handlers[string.lower(cmd.name)]
	if handler == nil then
		return false, "unknown command: " .. tostring(cmd.name)
	end
	local ok, result = handler(cmd.args)
	return ok, tostring(result)
end

function B.Poll()
	local res = B.Post("/poll", {instance = BSX.InstanceId})
	B.lastPoll = os.time()
	if type(res) ~= "table" or type(res.commands) ~= "table" then return end
	for _, cmd in ipairs(res.commands) do
		local ok, result = B.Execute(cmd)
		BSX.Log("bot", tostring(cmd.name) .. " -> " .. tostring(result))
		B.Post("/ack", {
			instance = BSX.InstanceId,
			id = cmd.id,
			ok = ok,
			result = result,
		})
	end
end

function B.Start()
	if B.running then return end
	B.running = true
	task.spawn(function()
		while B.running do
			local poll = math.max(2, tonumber(BSX.Cfg.pollSeconds) or 5)
			task.wait(poll)
			if BSX.Cfg.botEnabled and BSX.Cfg.relayUrl ~= "" then
				pcall(B.Poll)
				local every = math.max(10, tonumber(BSX.Cfg.reportSeconds) or 60)
				if (os.time() - B.lastPost) >= every then
					pcall(B.Report)
				end
			end
		end
	end)
end

function B.Stop()
	B.running = false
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

if _G.UPTIME_UI ~= nil then
	pcall(function() _G.UPTIME_UI:Destroy() end)
	_G.UPTIME_UI = nil
end

local okLib, Rayfield = pcall(function()
	return loadstring(game:HttpGet("https://sirius.menu/rayfield"))()
end)

if not okLib or type(Rayfield) ~= "table" then
	warn("[Uptime] Rayfield failed to load: " .. tostring(Rayfield))
	warn("[Uptime] stability modules are running headless; no UI this session")
	Rayfield = nil
end

local E = {}

-- Rayfield's element:Set() fires that element's Callback again. A
-- callback that corrects its own control therefore calls itself:
-- Callback -> Set -> Callback -> Set, until the stack dies. Seen in the
-- wild as "Callback Error :732: stack overflow". Anything that sets its
-- own control wraps the Set in this.
local reentry = {}
local function setQuietly(key, element, value)
	if reentry[key] then return end
	reentry[key] = true
	pcall(function() element:Set(value) end)
	reentry[key] = false
end
local function guarded(key, fn)
	return function(...)
		if reentry[key] then return end
		return fn(...)
	end
end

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
	-- Same trap as the toggles: writing the cleaned-up number back into
	-- the box re-fires this callback, which cleans it up and writes it
	-- back again. On a phone that is every numeric field in the menu.
	local busy = false
	local function writeBack(text)
		if busy then return end
		busy = true
		pcall(function() input:Set(text) end)
		busy = false
	end
	input = tab:CreateInput({
		Name = label .. "  (" .. tostring(lo) .. "-" .. tostring(hi) .. " " .. tostring(opts.Suffix or "") .. ")",
		CurrentValue = tostring(opts.Current),
		PlaceholderText = tostring(opts.Current),
		RemoveTextAfterFocusLost = false,
		Callback = function(text)
			if busy then return end
			local n = tonumber(text)
			if n == nil then
				note(label, "Numbers only", 3)
				writeBack(tostring(last))
				return
			end
			if n < lo then n = lo end
			if n > hi then n = hi end
			local inc = opts.Increment or 1
			if inc > 0 then n = math.floor(n / inc + 0.5) * inc end
			last = n
			opts.Callback(n)
			writeBack(tostring(n))
		end,
	})
	return {
		Set = function(_, v)
			last = v
			writeBack(tostring(v))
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
		"AFK pokes  : " .. tostring(UP.Stats.afkPokes or 0),
		"Memory     : " .. string.format("%.0f Mb", mb),
		"Perf mode  : " .. tostring(UP.M.Perf.applied),
		"Sweeps     : " .. (UP.M.Ram.paused and "paused, not freeing anything"
			or ("last freed " .. string.format("%.0f Mb", tonumber(UP.M.Ram.lastDelta) or 0))),
		"Platform   : " .. UP.M.Ram.Platform(),
		"Game       : " .. SUITE.GameName ..
			(SUITE.Game ~= nil and "  (extra tabs loaded)" or "  (universal tabs only)"),
		"Crashes    : " .. tostring(UP.Stats.crashes or 0),
		"Dropouts   : " .. tostring(UP.Stats.dropouts or 0) .. " (connection)  " ..
			tostring(UP.Stats.shortSessions or 0) .. " (died fast)",
		"Lua heap   : " .. string.format("%.0f Mb", UP.M.Crash.LuaHeapMb()),
		"Breaker    : " .. (UP.Stats.breakerTripped == true and "TRIPPED - not rejoining" or "ok"),
		"Internet   : " .. (UP.M.Net.online and "up" or ("DOWN for " .. UP.FormatSeconds(UP.M.Net.OfflineSeconds()))),
		"Server link: " .. (UP.M.Link.available ~= true and "ping unreadable"
			or ("ping moved " .. tostring(UP.M.Link.StallSeconds()) .. "s ago")),
		"Stagger    : " .. tostring(UP.M.StaggerOffset()) .. "s",
		"Store      : " .. (UP.Ready and "ready" or "UNAVAILABLE - nothing will persist"),
		"Queue hook : " .. (F.queueteleport ~= nil and "yes" or "NO - will not reload after rejoin"),
		"Self URL   : " .. (((type(_G.UPTIME_SELF_URL) == "string" and _G.UPTIME_SELF_URL ~= "") or SELF_URL ~= "") and "set" or "NOT SET - no self reload"),
		"Auto start : " .. (UP.M.Autoexec.Installed() and "on" or (UP.M.Autoexec.Blocker() or "off")),
		"VirtualUser: " .. (VirtualUser ~= nil and "yes" or "NO - anti-AFK disabled"),
	}, "\n")
end

local function buildUI()
	if Rayfield == nil then return end
	_G.UPTIME_UI = Rayfield

	local Window = Rayfield:CreateWindow({
		Name = MOBILE and "Uptime" or ("Uptime  |  " .. SUITE.GameName),
		LoadingTitle = "Uptime V" .. UP.Version,
		LoadingSubtitle = SUITE.GameName .. "  |  instance " .. UP.InstanceId,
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
		Content = "Keeps any Roblox game running while you are away. It does not play the game - whatever script you use for that still does. This stops you getting kicked, puts you back in if you get disconnected or your internet drops, and keeps things running overnight.\n\nThe numbers below reset each time you rejoin.",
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

	UpTab:CreateParagraph({
		Title = "If your internet drops",
		Content = "An outage and a crash loop look the same to a retry counter, but they need opposite answers: a crash loop has to stop, an outage has to keep waiting.\n\nWith this on, the tool checks the connection before rejoining and simply waits while it is down. Waiting costs no retries and never trips the breaker, so it comes back whenever your internet does - minutes or hours later.",
	})

	E.checkInternet = UpTab:CreateToggle({
		Name = lbl("Wait for the internet instead of giving up", "Wait out outages"),
		CurrentValue = UP.Cfg.checkInternet,
		Callback = function(v) UP.Cfg.checkInternet = v save() end,
	})

	E.netProbeSeconds = numField(UpTab, {
		Name = "Check the connection every",
		ShortName = "Check every",
		Range = {5, 300}, Increment = 5, Suffix = "s",
		Current = UP.Cfg.netProbeSeconds,
		Callback = function(v) UP.Cfg.netProbeSeconds = v save() end,
	})

	E.netMaxWaitMin = numField(UpTab, {
		Name = "Give up waiting after (0 = wait forever)",
		ShortName = "Wait at most",
		Range = {0, 1440}, Increment = 10, Suffix = "min",
		Current = UP.Cfg.netMaxWaitMin,
		Callback = function(v) UP.Cfg.netMaxWaitMin = v save() end,
	})

	UpTab:CreateParagraph({
		Title = "If your wifi is unreliable",
		Content = "Some connections blip just long enough that Roblox gives up while the internet itself is fine. That means frequent but perfectly normal rejoins.\n\nThe tool tells that apart from a real crash loop by how long the session lasted. Dying within a minute and a half looks like a loop; dropping after a good run looks like wifi. Only the first kind counts toward stopping.",
	})

	E.minHealthySeconds = numField(UpTab, {
		Name = "A session shorter than this looks like a crash",
		ShortName = "Healthy after",
		Range = {10, 900}, Increment = 10, Suffix = "s",
		Current = UP.Cfg.minHealthySeconds,
		Callback = function(v) UP.Cfg.minHealthySeconds = v save() end,
	})

	E.pingStallDetect = UpTab:CreateToggle({
		Name = lbl("Notice a dead server connection by watching ping", "Watch ping"),
		CurrentValue = UP.Cfg.pingStallDetect,
		Callback = function(v) UP.Cfg.pingStallDetect = v save() end,
	})

	E.pingStallSeconds = numField(UpTab, {
		Name = "Rejoin if ping stops moving for",
		ShortName = "Ping frozen for",
		Range = {15, 600}, Increment = 5, Suffix = "s",
		Current = UP.Cfg.pingStallSeconds,
		Callback = function(v) UP.Cfg.pingStallSeconds = v save() end,
	})

	UpTab:CreateButton({
		Name = lbl("Test the connection now", "Test connection"),
		Callback = function()
			local up = UP.M.Net.Check()
			note("Internet", up and "Connection is up" or "Cannot reach the internet", 4)
			pcall(function() E.status:Set({Title = "Session", Content = statusText()}) end)
		end,
	})

	E.rejoinMaxRetries = numField(UpTab, {
		Name = lbl("Give up after this many failed rejoins (0 = never give up)", "Give up after"),
		ShortName = "Give up after",
		Range = {0, 100}, Increment = 1, Suffix = "",
		Current = UP.Cfg.rejoinMaxRetries,
		Callback = function(v) UP.Cfg.rejoinMaxRetries = v save() end,
	})

	UpTab:CreateParagraph({
		Title = "Coming back on its own",
		Content = "After a rejoin or a server shutdown this tool restarts itself and your other script automatically - nothing to set up.\n\nIt cannot do that if Roblox crashes or you close and reopen it, because nothing is running to notice. The switch below handles that by asking your executor to run this script every time you join.",
	})

	E.autoexec = UpTab:CreateToggle({
		Name = lbl("Start automatically every time I join", "Start automatically"),
		CurrentValue = UP.M.Autoexec.Installed(),
		Callback = guarded("autoexec", function(v)
			if v then
				local ok, why = UP.M.Autoexec.Install()
				if ok then
					note("Auto start", "On. This will run by itself from now on.", 4)
				else
					note("Auto start", "Could not turn on: " .. tostring(why), 7)
					setQuietly("autoexec", E.autoexec, false)
				end
			else
				local ok = UP.M.Autoexec.Remove()
				note("Auto start", ok and "Off." or "Could not remove the file - delete it by hand.", 5)
				setQuietly("autoexec", E.autoexec, UP.M.Autoexec.Installed())
			end
			pcall(function() E.status:Set({Title = "Session", Content = statusText()}) end)
		end),
	})

	UpTab:CreateParagraph({
		Title = "Your other script",
		Content = "If you run another script that actually plays the game, paste its loadstring URL below. After a rejoin this tool starts it again - otherwise you come back to an empty game with nothing running.\n\nLeave it blank if you only want this tool.",
	})

	E.companionLoader = UpTab:CreateInput({
		Name = lbl("Script URL (restarted after a rejoin)", "Script URL"),
		CurrentValue = UP.Cfg.companionLoader,
		PlaceholderText = "loadstring link, or leave blank",
		RemoveTextAfterFocusLost = false,
		Callback = function(text) UP.Cfg.companionLoader = tostring(text) save() end,
	})

	UpTab:CreateButton({
		Name = lbl("Start that script now", "Start script now"),
		Callback = function()
			if UP.M.Companion.Reload() then
				note("Uptime", "Started", 3)
			else
				note("Uptime", "No URL set, or it errored", 5)
			end
		end,
	})

	UpTab:CreateButton({
		Name = "Rejoin now",
		Callback = function()
			note("Rejoin", "Rejoining in " .. tostring(UP.Cfg.rejoinDelay + UP.M.StaggerOffset()) .. "s", 4)
			UP.M.Rejoin.Go("manual")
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

	---- RAM ---------------------------------------------------------

	local RamTab = Window:CreateTab("RAM", 4483362458)

	RamTab:CreateParagraph({
		Title = "Using less memory",
		Content = "These give the game less to hold onto. Safe to turn all of them on for a window you are not looking at.\n\nNew scenery loads as you move around, so a sweep runs again on a timer. Nothing here can force Roblox to release memory - it can only stop it holding things it does not need.",
	})

	RamTab:CreateButton({
		Name = lbl("Set everything for a background window", "Background preset"),
		Callback = function()
			UP.M.Ram.ApplyEmulatorPreset()
			note("RAM", "potato graphics, 20 fps, textures and sounds off", 5)
			if UP.OnSharedChange ~= nil then pcall(UP.OnSharedChange) end
		end,
	})

	E.unloadTextures = RamTab:CreateToggle({
		Name = lbl("Unload textures", "Unload textures"),
		CurrentValue = UP.Cfg.unloadTextures,
		Callback = function(v) UP.Cfg.unloadTextures = v save() if v then UP.M.Ram.Sweep(true) end end,
	})

	E.stripSounds = RamTab:CreateToggle({
		Name = lbl("Remove sounds instead of muting", "Remove sounds"),
		CurrentValue = UP.Cfg.stripSounds,
		Callback = function(v) UP.Cfg.stripSounds = v save() if v then UP.M.Ram.Sweep(true) end end,
	})

	E.lowMeshDetail = RamTab:CreateToggle({
		Name = lbl("Lowest detail on 3D models", "Low mesh detail"),
		CurrentValue = UP.Cfg.lowMeshDetail,
		Callback = function(v) UP.Cfg.lowMeshDetail = v save() if v then UP.M.Ram.Sweep(true) end end,
	})

	E.noTerrainDecoration = RamTab:CreateToggle({
		Name = lbl("Turn off grass and terrain decoration", "No terrain grass"),
		CurrentValue = UP.Cfg.noTerrainDecoration,
		Callback = function(v) UP.Cfg.noTerrainDecoration = v save() if v then UP.M.Ram.Sweep(true) end end,
	})

	E.hideOtherPlayers = RamTab:CreateToggle({
		Name = lbl("Remove other players (saves the most, read the note)", "Remove other players"),
		CurrentValue = UP.Cfg.hideOtherPlayers,
		Callback = function(v)
			UP.Cfg.hideOtherPlayers = v
			save()
			if v then
				note("RAM", "Other players removed from your view only. Turn off if your other script needs them.", 7)
				UP.M.Ram.Sweep(true)
			end
		end,
	})

	E.stop3dRendering = RamTab:CreateToggle({
		Name = lbl("Stop drawing the game entirely", "Stop drawing"),
		CurrentValue = UP.Cfg.stop3dRendering,
		Callback = guarded("stop3d", function(v)
			UP.Cfg.stop3dRendering = v
			save()
			local worked = UP.M.Ram.Set3d(not v)
			if v and not worked then
				note("RAM", "Your executor is not allowed to do this one. Everything else still works.", 7)
				UP.Cfg.stop3dRendering = false
				save()
				setQuietly("stop3d", E.stop3dRendering, false)
			elseif v then
				note("RAM", "Screen goes black. The game keeps running. Turn off to see it again.", 7)
			end
		end),
	})

	E.resweepSeconds = numField(RamTab, {
		Name = "Sweep again every",
		ShortName = "Sweep every",
		Range = {0, 900}, Increment = 10, Suffix = "s",
		Current = UP.Cfg.resweepSeconds,
		Callback = function(v) UP.Cfg.resweepSeconds = v save() end,
	})

	RamTab:CreateButton({
		Name = lbl("Restart the sweep timer", "Resume sweeps"),
		Callback = function()
			UP.M.Ram.ResumeSweeper()
			note("RAM", "Sweep timer running again", 3)
		end,
	})

	RamTab:CreateButton({
		Name = "Sweep now",
		Callback = function()
			local before, after = UP.M.Ram.Sweep(true)
			note("RAM", string.format("%.0f Mb -> %.0f Mb", before, after), 5)
			pcall(function() E.status:Set({Title = "Session", Content = statusText()}) end)
		end,
	})

	---- Crash -------------------------------------------------------

	local CrashTab = Window:CreateTab("Crash", 4483362458)

	CrashTab:CreateParagraph({
		Title = "Staying alive",
		Content = "The less the client is doing, the less there is to go wrong overnight. Turning the game's own graphics off entirely lives on the RAM tab as 'Stop drawing'.\n\nThe bottom half is about not making things worse: if the game keeps dying, this stops trying rather than restarting it all night.",
	})

	E.hideRobloxUi = CrashTab:CreateToggle({
		Name = lbl("Hide the Roblox interface (chat, topbar, backpack)", "Hide Roblox UI"),
		CurrentValue = UP.Cfg.hideRobloxUi,
		Callback = function(v)
			UP.Cfg.hideRobloxUi = v
			save()
			local ok = UP.M.Crash.HideRobloxUi(v)
			if not ok then note("Crash", "Your executor is not allowed to change that", 5) end
		end,
	})

	E.killNewEffects = CrashTab:CreateToggle({
		Name = lbl("Kill particles and effects the moment they appear", "Kill new effects"),
		CurrentValue = UP.Cfg.killNewEffects,
		Callback = function(v)
			UP.Cfg.killNewEffects = v
			save()
			UP.M.Crash.KillNewEffects(v)
		end,
	})

	E.emergencyMb = numField(CrashTab, {
		Name = "Rejoin before crashing if memory passes (0 = off)",
		ShortName = "Panic at",
		Range = {0, 16000}, Increment = 100, Suffix = "Mb",
		Current = UP.Cfg.emergencyMb,
		Callback = function(v) UP.Cfg.emergencyMb = v save() end,
	})

	E.logErrors = CrashTab:CreateToggle({
		Name = lbl("Log script errors (noisy - includes the game's own)", "Log errors"),
		CurrentValue = UP.Cfg.logErrors,
		Callback = function(v) UP.Cfg.logErrors = v save() end,
	})

	CrashTab:CreateParagraph({
		Title = "If it keeps crashing",
		Content = "With 'Start automatically' on, a crash loop restarts itself every launch. Nothing else here would stop that.\n\nOnly sessions that died fast count toward it. Rejoins after a healthy run are treated as a bad connection and are not held against you, so unreliable wifi will not stop the tool.",
	})

	E.crashBreaker = CrashTab:CreateToggle({
		Name = lbl("Stop trying if it keeps rejoining", "Crash breaker"),
		CurrentValue = UP.Cfg.crashBreaker,
		Callback = function(v) UP.Cfg.crashBreaker = v save() end,
	})

	E.breakerMax = numField(CrashTab, {
		Name = "Stop after this many short sessions",
		ShortName = "Stop after",
		Range = {2, 50}, Increment = 1, Suffix = "rejoins",
		Current = UP.Cfg.breakerMax,
		Callback = function(v) UP.Cfg.breakerMax = v save() end,
	})

	E.breakerWindowMin = numField(CrashTab, {
		Name = "...within this many minutes",
		ShortName = "within",
		Range = {1, 120}, Increment = 1, Suffix = "min",
		Current = UP.Cfg.breakerWindowMin,
		Callback = function(v) UP.Cfg.breakerWindowMin = v save() end,
	})

	E.backoffBase = numField(CrashTab, {
		Name = "Each retry waits longer, starting at",
		ShortName = "Backoff from",
		Range = {0, 120}, Increment = 1, Suffix = "s",
		Current = UP.Cfg.backoffBase,
		Callback = function(v) UP.Cfg.backoffBase = v save() end,
	})

	E.backoffMax = numField(CrashTab, {
		Name = "...up to a maximum of",
		ShortName = "up to",
		Range = {30, 1800}, Increment = 30, Suffix = "s",
		Current = UP.Cfg.backoffMax,
		Callback = function(v) UP.Cfg.backoffMax = v save() end,
	})

	CrashTab:CreateButton({
		Name = lbl("Reset the breaker and try again", "Reset breaker"),
		Callback = function()
			UP.M.Crash.ResetBreaker()
			UP.M.Rejoin.attempts = 0
			note("Crash", "Breaker reset. Auto rejoin is live again.", 4)
			pcall(function() E.status:Set({Title = "Session", Content = statusText()}) end)
		end,
	})

	---- Emulator ----------------------------------------------------

	local EmuTab = Window:CreateTab("Emulator", 4483362458)

	EmuTab:CreateParagraph({
		Title = "Running on MuMu or another emulator",
		Content = "This script runs inside Roblox, so it cannot change your emulator's settings. The numbers below are MuMu's own recommendations - you set them in MuMu, not here.\n\nWhat this tab can do is press the right in-game buttons for you.",
	})

	EmuTab:CreateButton({
		Name = lbl("Set this window up for an emulator", "Apply emulator preset"),
		Callback = function()
			UP.M.Ram.ApplyEmulatorPreset()
			note("Emulator", "Applied. Now set the MuMu numbers below in MuMu itself.", 6)
			if UP.OnSharedChange ~= nil then pcall(UP.OnSharedChange) end
		end,
	})

	EmuTab:CreateParagraph({
		Title = "In MuMu Multi-instance Manager",
		Content = "Per instance, MuMu's own guide says to start at 2 CPU cores and 2048 MB memory, then adjust to your PC.\n\nTheir multi-instance FAQ wants at least 8 GB system RAM plus an SSD, and virtualisation (VT-x or AMD-V) switched on in your BIOS. Without VT on, every instance is slow no matter what you set here.",
	})

	EmuTab:CreateParagraph({
		Title = "Also in MuMu settings",
		Content = "Audio - 'Close system sound'. MuMu's own performance page lists this as a CPU saving.\n\nLower the resolution and the frame rate limit per instance too. A window you never look at does not need 1080p or 60 fps.",
	})

	EmuTab:CreateParagraph({
		Title = "Rough maths",
		Content = "Work out how many instances fit before you start them: leave about 4 GB for Windows, then divide what is left by the memory you gave each instance.\n\nGoing over is worse than running fewer windows - the host starts swapping to disk and every instance crawls.",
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

	InstTab:CreateParagraph({
		Title = "Saving",
		Content = "Settings save by themselves the moment you change them, and again every 30 seconds as a backstop.\n\nOne thing to know: a text box only counts once you click away from it. If you type something and rejoin straight away without clicking off, press Save now first.",
	})

	InstTab:CreateButton({
		Name = lbl("Save now", "Save now"),
		Callback = function()
			UP.Save()
			note("Settings", UP.Ready and "Saved" or "Cannot save - your executor has no file access", 4)
			pcall(function() E.status:Set({Title = "Session", Content = statusText()}) end)
		end,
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
		Title = "Uptime V" .. UP.Version,
		Content = "Works in any Roblox game. Free to use and share. Menu by Rayfield (Sirius).\n\nYour settings are saved in the " .. UP.Root .. " folder next to your executor.",
	})

	-- Game modules get the same window. They build with placeholders
	-- only; their own reader threads fill the content in afterwards.
	if SUITE.Game == "bloxstrike" then
		local okTabs, errTabs = pcall(function() BSX.BuildTabs(Window) end)
		if okTabs then
			UP.Log("suite", "BloxStrike tabs added")
		else
			UP.Log("suite", "BloxStrike tabs failed: " .. tostring(errTabs))
		end
	end

	---- live refresh ------------------------------------------------

	task.spawn(function()
		while _G.UPTIME_UI ~= nil do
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
		pcall(function() E.fpsCap:Set(UP.Cfg.fpsCap) end)
		pcall(function() E.unloadTextures:Set(UP.Cfg.unloadTextures) end)
		pcall(function() E.stripSounds:Set(UP.Cfg.stripSounds) end)
		pcall(function() E.lowMeshDetail:Set(UP.Cfg.lowMeshDetail) end)
		pcall(function() E.noTerrainDecoration:Set(UP.Cfg.noTerrainDecoration) end)
		pcall(function() E.hideOtherPlayers:Set(UP.Cfg.hideOtherPlayers) end)
		pcall(function() E.stop3dRendering:Set(UP.Cfg.stop3dRendering) end)
		pcall(function() E.resweepSeconds:Set(UP.Cfg.resweepSeconds) end)
		pcall(function() E.hideRobloxUi:Set(UP.Cfg.hideRobloxUi) end)
		pcall(function() E.killNewEffects:Set(UP.Cfg.killNewEffects) end)
		pcall(function() E.emergencyMb:Set(UP.Cfg.emergencyMb) end)
		pcall(function() E.logErrors:Set(UP.Cfg.logErrors) end)
		pcall(function() E.crashBreaker:Set(UP.Cfg.crashBreaker) end)
		pcall(function() E.breakerMax:Set(UP.Cfg.breakerMax) end)
		pcall(function() E.breakerWindowMin:Set(UP.Cfg.breakerWindowMin) end)
		pcall(function() E.backoffBase:Set(UP.Cfg.backoffBase) end)
		pcall(function() E.backoffMax:Set(UP.Cfg.backoffMax) end)
		pcall(function() E.checkInternet:Set(UP.Cfg.checkInternet) end)
		pcall(function() E.netProbeSeconds:Set(UP.Cfg.netProbeSeconds) end)
		pcall(function() E.netMaxWaitMin:Set(UP.Cfg.netMaxWaitMin) end)
		pcall(function() E.minHealthySeconds:Set(UP.Cfg.minHealthySeconds) end)
		pcall(function() E.pingStallDetect:Set(UP.Cfg.pingStallDetect) end)
		pcall(function() E.pingStallSeconds:Set(UP.Cfg.pingStallSeconds) end)
		pcall(function() E.perfMode:Set(UP.Cfg.perfMode) end)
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
--// BloxStrike tabs. Built into the shared window, not a window of its
--// own, and only when SUITE.Game says we are in BloxStrike.
--// ===================================================================

local BE = {}

local function bnote(title, content, seconds)
	note(title, content, seconds)
end

local function bsave() pcall(BSX.Save) end

-- Reads BSX.Mail only; the UI thread calls it.
local function bbstatusText()
	local s = BSX.A.StatusTable()
	return table.concat({
		"Player   : " .. s.player,
		"Credits  : " .. (s.creditsKnown and tostring(s.credits) or "unknown on this build"),
		"Case     : " .. s.case .. (s.casePrice > 0 and ("  (" .. tostring(s.casePrice) .. ")") or ""),
		"Loop     : " .. (s.looping and "running" or "stopped"),
		"Learned  : this case buy=" .. (s.learnedPurchase and "yes" or "NO") ..
			"  open=" .. (s.learnedOpen and "yes" or "NO"),
		"Learned  : " .. tostring(#(s.learnedCases or {})) .. " case(s) total" ..
			(#(s.learnedCases or {}) > 0 and ("  [" .. table.concat(s.learnedCases, ", ") .. "]") or ""),
		"Session  : " .. tostring(s.session.bought) .. " bought, " ..
			tostring(s.session.opened) .. " opened, " .. tostring(s.session.spent) .. " spent",
		"Denied   : " .. tostring(s.session.denied) .. "   errors: " .. tostring(s.session.errors),
		"All time : " .. tostring(s.totals.bought or 0) .. " bought, " ..
			tostring(s.totals.spent or 0) .. " spent",
		"Bot      : " .. (BSX.Cfg.botEnabled and (BSX.B.connected and "connected" or
			("not connected" .. (BSX.B.lastError ~= "" and (" - " .. BSX.B.lastError) or ""))) or "off"),
		"Last     : " .. tostring(s.lastResult),
	}, "\n")
end

function BSX.BuildTabs(Window)
	---- Status ------------------------------------------------------

	local StatusTab = Window:CreateTab("Cases", 4483362458)

	BE.status = StatusTab:CreateParagraph({Title = "BloxStrike", Content = "reading the game..."})
	BE.log = StatusTab:CreateParagraph({Title = "Recent", Content = BSX.RecentLog(MOBILE and 6 or 12)})

	local function brefresh()
		pcall(function() BE.status:Set({Title = "BloxStrike", Content = bstatusText()}) end)
		pcall(function() BE.log:Set({Title = "Recent", Content = BSX.RecentLog(MOBILE and 6 or 12)}) end)
	end

	StatusTab:CreateButton({Name = "Refresh", Callback = brefresh})

	---- Learn -------------------------------------------------------

	local LearnTab = Window:CreateTab("Learn", 4483362458)

	LearnTab:CreateParagraph({
		Title = "Do this once, first",
		Content = "BloxStrike packs the case id into a buffer before sending it, so the script cannot build a purchase itself - and it cannot swap the id out of one it recorded either.\n\nSo it learns per case:\n\n1. Buy tab - pick the case you want\n2. Here - press Start watching\n3. In the game's store, buy and open ONE of that case by hand\n\nIt keeps those exact bytes and replays them. Repeat for each case you want to farm.",
	})

	BE.learned = LearnTab:CreateParagraph({
		Title = "Learned so far",
		Content = "selected case buy: " .. (BSX.G.HasLearned("purchase", BSX.Cfg.caseId) and "yes" or "not yet") ..
			"\nselected case open: " .. (BSX.G.HasLearned("open", BSX.Cfg.caseId) and "yes" or "not yet"),
	})

	-- Fires from the metamethod hook, i.e. on a game thread. It may only
	-- leave a message behind; the UI loop does the drawing.
	BSX.G.OnLearned = function(which, desc)
		BSX.Mail.learnSeen = which .. ": " .. desc
		BSX.Notice("recorded the " .. which .. " call")
	end

	LearnTab:CreateButton({
		Name = lbl("Start watching", "Start watching"),
		Callback = function()
			BSX.G.Do("learn", function()
				if BSX.G.StartLearn() then
					return "watching - buy and open one case by hand now"
				end
				return "learn mode is not available on this executor"
			end)
		end,
	})

	LearnTab:CreateButton({
		Name = lbl("Stop watching", "Stop watching"),
		Callback = function()
			BSX.G.Do("learn", function() BSX.G.StopLearn() return "stopped watching" end)
		end,
	})

	LearnTab:CreateButton({
		Name = lbl("Forget what was learned", "Forget"),
		Callback = function()
			BSX.Cfg.learned = {}
			bsave()
			pcall(function() BE.learned:Set({Title = "Learned so far", Content = "nothing learned for any case"}) end)
			bnote("Learn", "Cleared", 3)
		end,
	})

	---- Cases -------------------------------------------------------

	local CaseTab = Window:CreateTab("Buy", 4483362458)

	-- Deliberately built empty. Reading the case list calls into the
	-- game, which costs this thread its capabilities, and Rayfield still
	-- has elements to build. The list is filled in afterwards.
	BE.casePick = CaseTab:CreateDropdown({
		Name = lbl("Case to buy", "Case"),
		Options = {"loading..."},
		CurrentOption = {},
		MultipleOptions = false,
		Callback = function(sel)
			local label = type(sel) == "table" and sel[1] or sel
			-- CaseFromLabel reads the game, so it cannot run here.
			for _, c in ipairs(BSX.Mail.cases) do
				if string.format("%s (%d)", c.name, c.price) == label then
					BSX.Cfg.caseId = c.id
					bsave()
					break
				end
			end
		end,
	})

	CaseTab:CreateButton({
		Name = lbl("Reload the case list", "Reload cases"),
		Callback = function()
			BSX.G.Do("reload", function()
				BSX.G.casesModule = nil
				BSX.G.ReadOnce()
				return tostring(#BSX.Mail.cases) .. " cases read from the game"
			end)
		end,
	})

	BE.buyCount = numField(CaseTab, {
		Name = "How many per run", ShortName = "How many",
		Range = {1, 100}, Increment = 1, Suffix = "",
		Current = BSX.Cfg.buyCount,
		Callback = function(v) BSX.Cfg.buyCount = v bsave() end,
	})

	BE.openAfterBuy = CaseTab:CreateToggle({
		Name = lbl("Open each case after buying it", "Open after buying"),
		CurrentValue = BSX.Cfg.openAfterBuy,
		Callback = function(v) BSX.Cfg.openAfterBuy = v bsave() end,
	})

	CaseTab:CreateButton({
		Name = lbl("Buy and open now", "Buy now"),
		Callback = function()
			BSX.G.Do("buy", function()
				local ok, why = BSX.A.Run(BSX.Cfg.caseId, BSX.Cfg.buyCount)
				return ok and BSX.A.lastResult or tostring(why)
			end)
		end,
	})

	CaseTab:CreateSection(lbl("Keep going on its own", "Loop"))

	BE.loopDelay = numField(CaseTab, {
		Name = "Wait between runs", ShortName = "Wait",
		Range = {1, 600}, Increment = 1, Suffix = "s",
		Current = BSX.Cfg.loopDelay,
		Callback = function(v) BSX.Cfg.loopDelay = v bsave() end,
	})

	BE.loop = CaseTab:CreateToggle({
		Name = lbl("Keep buying and opening", "Loop"),
		CurrentValue = BSX.Cfg.loopEnabled,
		Callback = function(v)
			BSX.G.Do("loop", function()
				if v then BSX.A.StartLoop() return "loop started" end
				BSX.A.StopLoop()
				return "loop stopped"
			end)
		end,
	})

	---- Limits ------------------------------------------------------

	local LimitTab = Window:CreateTab("Limits", 4483362458)

	LimitTab:CreateParagraph({
		Title = "Stops before you run out",
		Content = "These are checked before every single case, not once per batch. A loop left running all night with no ceiling is how an account ends up empty.\n\nSet at least one of them.",
	})

	BE.keepCredits = numField(LimitTab, {
		Name = "Never spend below this many credits", ShortName = "Keep at least",
		Range = {0, 1000000}, Increment = 100, Suffix = "",
		Current = BSX.Cfg.keepCredits,
		Callback = function(v) BSX.Cfg.keepCredits = v bsave() end,
	})

	BE.maxSpendSession = numField(LimitTab, {
		Name = "Stop after spending this much (0 = no limit)", ShortName = "Max spend",
		Range = {0, 1000000}, Increment = 100, Suffix = "",
		Current = BSX.Cfg.maxSpendSession,
		Callback = function(v) BSX.Cfg.maxSpendSession = v bsave() end,
	})

	BE.maxCasesSession = numField(LimitTab, {
		Name = "Stop after this many cases (0 = no limit)", ShortName = "Max cases",
		Range = {0, 10000}, Increment = 1, Suffix = "",
		Current = BSX.Cfg.maxCasesSession,
		Callback = function(v) BSX.Cfg.maxCasesSession = v bsave() end,
	})

	LimitTab:CreateButton({
		Name = lbl("Reset this session's counters", "Reset counters"),
		Callback = function()
			BSX.Session.bought, BSX.Session.opened = 0, 0
			BSX.Session.spent, BSX.Session.denied, BSX.Session.errors = 0, 0, 0
			bnote("Limits", "Session counters reset", 3)
			brefresh()
		end,
	})

	---- Bot ---------------------------------------------------------

	local BotTab = Window:CreateTab("Bot", 4483362458)

	BotTab:CreateParagraph({
		Title = "Discord link",
		Content = "A Discord webhook only sends one way, so this talks to a small relay you run instead. The bot sits on the other side of it.\n\nPaste the relay's address and the key you set in its .env. The bot token never goes in this script.",
	})

	BE.relayUrl = BotTab:CreateInput({
		Name = lbl("Relay address", "Relay URL"),
		CurrentValue = BSX.Cfg.relayUrl,
		PlaceholderText = "http://your-host:8787",
		RemoveTextAfterFocusLost = false,
		Callback = function(t) BSX.Cfg.relayUrl = tostring(t) bsave() end,
	})

	BE.relayKey = BotTab:CreateInput({
		Name = lbl("Relay key", "Relay key"),
		CurrentValue = BSX.Cfg.relayKey,
		PlaceholderText = "the same key as the relay's .env",
		RemoveTextAfterFocusLost = false,
		Callback = function(t) BSX.Cfg.relayKey = tostring(t) bsave() end,
	})

	BE.botEnabled = BotTab:CreateToggle({
		Name = lbl("Talk to the bot", "Bot enabled"),
		CurrentValue = BSX.Cfg.botEnabled,
		Callback = function(v)
			BSX.Cfg.botEnabled = v
			bsave()
			if v then BSX.B.Start() end
			brefresh()
		end,
	})

	BE.pollSeconds = numField(BotTab, {
		Name = "Check for commands every", ShortName = "Poll every",
		Range = {2, 120}, Increment = 1, Suffix = "s",
		Current = BSX.Cfg.pollSeconds,
		Callback = function(v) BSX.Cfg.pollSeconds = v bsave() end,
	})

	BE.reportSeconds = numField(BotTab, {
		Name = "Send status every", ShortName = "Report every",
		Range = {10, 3600}, Increment = 10, Suffix = "s",
		Current = BSX.Cfg.reportSeconds,
		Callback = function(v) BSX.Cfg.reportSeconds = v bsave() end,
	})

	BotTab:CreateButton({
		Name = lbl("Send status now", "Send status"),
		Callback = function()
			BSX.G.Do("bot", function()
				local res = BSX.B.Report()
				return res ~= nil and "status sent" or ("failed: " .. tostring(BSX.B.lastError))
			end)
		end,
	})

	---- live refresh -------------------------------------------------

	-- Now that every Rayfield element exists, it is safe to read the game.
	-- The UI thread. It reads BSX.Mail and writes Rayfield, and it never
	-- calls game code - one such call and every later element update on
	-- this thread throws the capability error.
	task.spawn(function()
		local shownLearn = nil
		while _G.BSX_UI ~= nil do
			task.wait(2)

			if BSX.Mail.casesDirty then
				BSX.Mail.casesDirty = false
				pcall(function() BE.casePick:Refresh(BSX.Mail.caseNames) end)
				for _, c in ipairs(BSX.Mail.cases) do
					if c.id == BSX.Cfg.caseId then
						pcall(function()
							BE.casePick:Set({string.format("%s (%d)", c.name, c.price)})
						end)
						break
					end
				end
			end

			if BSX.Mail.notice ~= nil then
				local text = BSX.Mail.notice
				BSX.Mail.notice = nil
				bnote("BSX", text, 6)
			end

			if BSX.Mail.learnSeen ~= nil and BSX.Mail.learnSeen ~= shownLearn then
				shownLearn = BSX.Mail.learnSeen
				pcall(function()
					BE.learned:Set({
						Title = "Learned so far",
						Content = "buy: " .. (BSX.G.HasLearned("purchase", BSX.Cfg.caseId) and "yes" or "not yet") ..
							"\nopen: " .. (BSX.G.HasLearned("open", BSX.Cfg.caseId) and "yes" or "not yet") ..
							"\n\nlast seen " .. tostring(shownLearn),
					})
				end)
			end

			brefresh()
		end
	end)

	BSX.OnRemoteChange = function()
		pcall(function() BE.buyCount:Set(BSX.Cfg.buyCount) end)
		pcall(function() BE.loopDelay:Set(BSX.Cfg.loopDelay) end)
		pcall(function() BE.keepCredits:Set(BSX.Cfg.keepCredits) end)
		pcall(function() BE.maxSpendSession:Set(BSX.Cfg.maxSpendSession) end)
		pcall(function() BE.maxCasesSession:Set(BSX.Cfg.maxCasesSession) end)
		pcall(function() setQuietly("openAfterBuy", BE.openAfterBuy, BSX.Cfg.openAfterBuy) end)
		pcall(function() setQuietly("loop", BE.loop, BSX.Cfg.loopEnabled) end)
		brefresh()
	end

	BSX.OnResult = function() brefresh() end
end

--// ===================================================================
--// Boot
--// ===================================================================

local function boot()
	-- 1. Universal store first; nothing here touches game modules.
	if canFile() then
		UP.EnsureFolders()
		if UP.MigrateLegacy() then
			UP.Log("boot", "carried settings over from the old bsw_uptime folder")
		end
		UP.LoadProfile()
		UP.PullShared()
		UP.Ready = true
	else
		UP.Cfg = UP.Normalize(nil)
		UP.Stats = {rejoins = 0, afkPokes = 0, lastBoot = 0, totalUptimeSeconds = 0,
			crashes = 0, shortSessions = 0, dropouts = 0, lastAlive = 0,
			cleanExit = true, recentRejoins = {}, breakerTripped = false}
		UP.Baseline = {}
		UP.Ready = false
		warn("[Uptime] executor filesystem unavailable: settings will not persist this session")
	end

	UP.Log("boot", "Uptime V" .. SUITE_VERSION .. " on instance " .. UP.InstanceId)

	local selfUrl = _G.UPTIME_SELF_URL
	if type(selfUrl) ~= "string" or selfUrl == "" then selfUrl = SELF_URL end
	if selfUrl == "" then
		UP.Log("boot", "SELF_URL is empty: this script will NOT reload itself after a rejoin")
	end

	-- 2. Work out which game this is, on a reader thread, and wait for
	-- the answer. The UI needs it, and the UI must not look for itself.
	task.spawn(function() pcall(SUITE.Detect) end)
	local waited = 0
	while not SUITE.Detected and waited < 5 do
		task.wait(0.1)
		waited = waited + 0.1
	end
	UP.Log("boot", "game: " .. SUITE.GameName)

	-- 3. Game module stores, before the UI asks them anything.
	if SUITE.Game == "bloxstrike" then
		pcall(BSX.Load)
		BSX.G.StartReader()
		task.spawn(function()
			pcall(BSX.A.WatchResults)
			pcall(BSX.B.Start)
		end)
	end

	UP.Stats.lastBoot = os.time()
	pcall(UP.Save)
	UP.StartAutosave()

	UP.M.Perf.Apply(UP.Cfg.perfMode)
	UP.M.Rejoin.QueueSelf()

	if UP.Cfg.antiAfk then UP.M.AntiAfk.Start() end
	UP.M.Disconnect.Start()
	UP.M.MemGuard.Start()
	UP.M.Ram.Sweep(false)
	UP.M.Ram.StartSweeper()
	UP.M.Crash.DetectPreviousCrash()
	UP.M.Crash.StartBreadcrumb()
	UP.M.Crash.StartErrorLog()
	UP.M.Crash.StartEmergencyGuard()
	UP.M.Net.StartMonitor()
	UP.M.Link.StartWatch()
	if UP.Cfg.hideRobloxUi then UP.M.Crash.HideRobloxUi(true) end
	if UP.Cfg.killNewEffects then UP.M.Crash.KillNewEffects(true) end
	UP.M.Restart.Start()
	UP.M.Sync.Start()
	if UP.Stats.breakerTripped == true then
		UP.Log("boot", "breaker is still tripped from a previous session - auto rejoin is held")
	end

	-- 4. The UI last, on this thread, which has read no game modules.
	local okUI, errUI = pcall(buildUI)
	if not okUI then
		warn("[Uptime] the menu could not be built: " .. tostring(errUI))
		warn("[Uptime] everything else is still running")
	end

	_G.UPTIME = UP
	_G.BSW_UPTIME = UP
	_G.SUITE = SUITE
	if SUITE.Game == "bloxstrike" then _G.BSX = BSX end

	UP.Log("boot", "all modules started")
end

local ok, err = pcall(boot)
if not ok then
	warn("[Uptime] boot failed: " .. tostring(err))
	_G.UPTIME_SUITE_RUNNING = nil
end
