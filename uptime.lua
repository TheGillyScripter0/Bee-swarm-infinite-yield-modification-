--[[
	Uptime V1.15
	24/7 AFK stability companion. Works in any Roblox game.

	Runs ALONGSIDE whatever script actually plays the game. This one does
	not play: it keeps the session alive, puts it back after a disconnect
	or a crash, and waits out an internet outage instead of giving up.

	Rayfield Interface Suite by Sirius, Apache License 2.0
	https://github.com/SiriusSoftwareLtd/Rayfield

	Every value is stored per Roblox account under
	uptime/profiles/<UserId>.json, with shared settings merged on
	write, so parallel windows do not overwrite each other.
--]]

if _G.UPTIME_RUNNING and not _G.UPTIME_DEBUG then
	warn("[Uptime] already running in this session")
	return
end
_G.UPTIME_RUNNING = true

local VERSION = "1.15"

--// ---- EDIT THIS ONE LINE IN YOUR HOSTED COPY -----------------------
-- The raw URL this file is served from. It is queued through
-- queue_on_teleport so the script reloads itself after a rejoin.
-- Leave it empty and a rejoined window comes back with nothing loaded.
-- _G.UPTIME_SELF_URL, if set before this script runs, wins over it.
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
	alwaysNewServer = false,

	watchdog = true,
	rejoinAfterOutage = true,
	outageRejoinSeconds = 20,
	verifyJoin = true,
	joinGraceSeconds = 30,
	joinVerifySeconds = 90,
	serverHopTries = 3,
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
	alwaysNewServer = true,
	watchdog = true,
	rejoinAfterOutage = true,
	outageRejoinSeconds = true,
	verifyJoin = true,
	joinGraceSeconds = true,
	joinVerifySeconds = true,
	serverHopTries = true,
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
	-- The toggle is what the user sets; rejoinMode is kept in step with
	-- it so older profiles and the bot's set command still work.
	if out.alwaysNewServer then
		out.rejoinMode = "new"
	elseif out.rejoinMode == "new" then
		out.alwaysNewServer = true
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
		badJoins = 0,
		outageRejoins = 0,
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

-- Asks Roblox which public servers exist and picks one that is not the
-- one we were just in and is not full. Retried, because a single failed
-- request should not quietly drop us back into the server we are trying
-- to leave.
function M.Rejoin.FindOtherServer()
	if F.request == nil then
		UP.Log("rejoin", "this executor has no request function, cannot look up other servers")
		return nil
	end
	local tries = math.max(1, tonumber(UP.Cfg.serverHopTries) or 3)
	for attempt = 1, tries do
		local url = string.format(
			"https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Desc&limit=100",
			game.PlaceId)
		local ok, res = pcall(F.request, {Url = url, Method = "GET"})
		if ok and type(res) == "table" and type(res.Body) == "string" then
			local decoded = UP.Decode(res.Body)
			if type(decoded) == "table" and type(decoded.data) == "table" then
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
				if #candidates > 0 then
					UP.Log("rejoin", string.format("found %d other servers, picking one at random", #candidates))
					return candidates[math.random(1, #candidates)]
				end
				UP.Log("rejoin", "the server list came back with nowhere else to go (try " ..
					tostring(attempt) .. " of " .. tostring(tries) .. ")")
			end
		else
			UP.Log("rejoin", "server list request failed (try " ..
				tostring(attempt) .. " of " .. tostring(tries) .. ")")
		end
		if attempt < tries then task.wait(3) end
	end
	return nil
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
		-- Every disconnect goes through here - error prompt, dead server
		-- link, memory ceiling, scheduled restart, manual - so the
		-- toggle covers all of them rather than one of them.
		if UP.Cfg.alwaysNewServer or UP.Cfg.rejoinMode == "new" then
			target = M.Rejoin.FindOtherServer()
			if target == nil then
				-- Coming back to the same server is still better than not
				-- coming back, but it is not what was asked for, so say so.
				UP.Log("rejoin", "could not find another server - rejoining the same place instead")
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
-- A full server is not a reason to stop: it is a reason to pick another
-- one. Observed as "Requested experience is full" when rejoining the
-- same JobId we were just dropped from.
function M.Rejoin.OnTeleportFailure(message)
	local text = string.lower(tostring(message or ""))
	if string.find(text, "full", 1, true) ~= nil then
		if not UP.Cfg.alwaysNewServer then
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

--// ---- watchdog ------------------------------------------------------
-- Two jobs the other detectors do not cover.
--
-- One: an internet outage. The ping-stall detector stands down while the
-- connection is down, because the outage path is supposed to own that -
-- but the outage path only runs once a rejoin has already been asked
-- for. Nothing asks. So a dropped connection with no error prompt left
-- the window sitting there dead. This watches for the connection coming
-- back after a real outage and treats the session as gone.
--
-- Two: whether the rejoin actually worked. A teleport can land at the
-- menu, stall on the loading screen, or put the character nowhere. The
-- script would report itself running the whole time.

M.Watch = {running = false, verifying = false, joinedAt = 0, verdict = "not checked yet"}

function M.Watch.SessionLooksAlive()
	-- Each of these can be false for a moment during a normal join, so
	-- they are only meaningful after the grace period.
	local reasons = {}

	local plr = LocalPlayer
	if plr == nil then
		reasons[#reasons + 1] = "no LocalPlayer"
		return false, reasons
	end

	local char = plr.Character
	if char == nil then
		reasons[#reasons + 1] = "no character"
	else
		local root = char:FindFirstChild("HumanoidRootPart")
		if root == nil then reasons[#reasons + 1] = "no root part" end
	end

	local loaded = true
	pcall(function() loaded = game:IsLoaded() end)
	if not loaded then reasons[#reasons + 1] = "game not loaded" end

	-- A readable ping means the client is still talking to a server.
	if M.Link.available == true then
		local stall = M.Link.StallSeconds()
		if stall >= 0 and stall > (tonumber(UP.Cfg.pingStallSeconds) or 45) then
			reasons[#reasons + 1] = "ping frozen for " .. tostring(stall) .. "s"
		end
	end

	return #reasons == 0, reasons
end

-- Runs once per session, a little after boot.
function M.Watch.VerifyJoin()
	if not UP.Cfg.verifyJoin or not UP.Cfg.watchdog then return end
	if M.Watch.verifying then return end
	M.Watch.verifying = true
	M.Watch.joinedAt = os.time()

	task.spawn(function()
		local grace = math.max(5, tonumber(UP.Cfg.joinGraceSeconds) or 30)
		task.wait(grace)

		local deadline = os.time() + math.max(10, tonumber(UP.Cfg.joinVerifySeconds) or 90)
		local lastReasons = {"not checked"}
		while os.time() < deadline do
			local alive, reasons = M.Watch.SessionLooksAlive()
			if alive then
				M.Watch.verdict = "in, verified after " .. UP.FormatSeconds(os.time() - M.Watch.joinedAt)
				UP.Log("watchdog", M.Watch.verdict)
				M.Watch.verifying = false
				return
			end
			lastReasons = reasons
			task.wait(5)
		end

		UP.Stats.badJoins = (UP.Stats.badJoins or 0) + 1
		M.Watch.verdict = "never came up: " .. table.concat(lastReasons, ", ")
		UP.Log("watchdog", "this join never came up (" .. table.concat(lastReasons, ", ") ..
			") - treating it as a failed join")
		pcall(UP.SaveProfile)
		M.Watch.verifying = false
		M.Rejoin.Go("join never came up")
	end)
end

-- Watches the connection itself rather than waiting for Roblox to say
-- something. A short blip is not worth a rejoin; a real outage means the
-- session is almost certainly gone even if nothing on screen says so.
function M.Watch.StartConnectionWatch()
	if M.Watch.running then return end
	M.Watch.running = true
	task.spawn(function()
		local wasOffline = false
		local offlineFor = 0
		while M.Watch.running do
			task.wait(5)
			if UP.Cfg.watchdog and UP.Cfg.rejoinAfterOutage and UP.Cfg.checkInternet then
				if not M.Net.online then
					wasOffline = true
					offlineFor = M.Net.OfflineSeconds()
				elseif wasOffline then
					wasOffline = false
					local threshold = math.max(5, tonumber(UP.Cfg.outageRejoinSeconds) or 20)
					if offlineFor >= threshold then
						UP.Stats.outageRejoins = (UP.Stats.outageRejoins or 0) + 1
						pcall(UP.SaveProfile)
						UP.Log("watchdog", string.format(
							"internet was gone for %s - the session will not have survived that, rejoining",
							UP.FormatSeconds(offlineFor)))
						M.Rejoin.Go("internet outage")
					else
						UP.Log("watchdog", string.format(
							"internet blipped for %ds, under the %ds threshold - leaving it alone",
							offlineFor, threshold))
					end
					offlineFor = 0
				end
			end
		end
	end)
	UP.Log("watchdog", "watching the connection and the join")
end

function M.Watch.Stop()
	M.Watch.running = false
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
		"Crashes    : " .. tostring(UP.Stats.crashes or 0),
		"Dropouts   : " .. tostring(UP.Stats.dropouts or 0) .. " (connection)  " ..
			tostring(UP.Stats.shortSessions or 0) .. " (died fast)",
		"Lua heap   : " .. string.format("%.0f Mb", UP.M.Crash.LuaHeapMb()),
		"Breaker    : " .. (UP.Stats.breakerTripped == true and "TRIPPED - not rejoining" or "ok"),
		"Rejoin to  : " .. (UP.Cfg.alwaysNewServer and "a different server" or "the same server"),
		"Internet   : " .. (UP.M.Net.online and "up" or ("DOWN for " .. UP.FormatSeconds(UP.M.Net.OfflineSeconds()))),
		"Watchdog   : " .. (UP.Cfg.watchdog and "on" or "off") ..
			(UP.Stats.outageRejoins ~= nil and UP.Stats.outageRejoins > 0
				and ("  (" .. tostring(UP.Stats.outageRejoins) .. " outage rejoins)") or ""),
		"This join  : " .. tostring(UP.M.Watch.verdict) ..
			((UP.Stats.badJoins ~= nil and UP.Stats.badJoins > 0)
				and ("  (" .. tostring(UP.Stats.badJoins) .. " failed before)") or ""),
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
		Name = MOBILE and "Uptime" or "Uptime  |  24/7 AFK companion",
		LoadingTitle = "Uptime V" .. UP.Version,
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

	E.alwaysNewServer = UpTab:CreateToggle({
		Name = lbl("Always come back in a different server", "Different server"),
		CurrentValue = UP.Cfg.alwaysNewServer,
		Callback = function(v)
			UP.Cfg.alwaysNewServer = v
			UP.Cfg.rejoinMode = v and "new" or "same"
			save()
		end,
	})

	E.serverHopTries = numField(UpTab, {
		Name = "How hard to look for another server",
		ShortName = "Server tries",
		Range = {1, 10}, Increment = 1, Suffix = "tries",
		Current = UP.Cfg.serverHopTries,
		Callback = function(v) UP.Cfg.serverHopTries = v save() end,
	})

	UpTab:CreateParagraph({
		Title = "Coming back somewhere else",
		Content = "With this on, every way of being disconnected puts you in a different server - kicked, dropped, server shut down, memory ceiling, scheduled restart, or the Rejoin now button.\n\nIt asks Roblox for the public server list and picks one at random that is not the one you just left and is not full. If that lookup fails it still brings you back, into the same place rather than nowhere, and says so in the log.",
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

	---- Watchdog ----------------------------------------------------

	local WatchTab = Window:CreateTab("Watchdog", 4483362458)

	WatchTab:CreateParagraph({
		Title = "What this is for",
		Content = "Two things the other checks miss.\n\nWhen your internet drops, Roblox does not always put an error on screen - sometimes the window just sits there, connected to nothing. The other detectors stand down during an outage because they assume something else is handling it. This is the something else: it watches the connection itself, and when it comes back after a real outage it rejoins, because the session will not have survived.\n\nThe second thing is checking you actually landed. A rejoin can drop you at the menu, stall on the loading screen, or put you in with no character. Without this the script would sit there reporting itself happily running while you are nowhere. It waits for the session to settle, then confirms you are really in, and rejoins again if you are not.",
	})

	E.watchdog = WatchTab:CreateToggle({
		Name = lbl("Watchdog on", "Watchdog"),
		CurrentValue = UP.Cfg.watchdog,
		Callback = guarded("watchdog", function(v)
			UP.Cfg.watchdog = v
			save()
			if v then UP.M.Watch.StartConnectionWatch() else UP.M.Watch.Stop() end
		end),
	})

	WatchTab:CreateSection("After an internet drop")

	E.rejoinAfterOutage = WatchTab:CreateToggle({
		Name = lbl("Rejoin when the internet comes back", "Rejoin after outage"),
		CurrentValue = UP.Cfg.rejoinAfterOutage,
		Callback = guarded("rejoinAfterOutage", function(v)
			UP.Cfg.rejoinAfterOutage = v
			save()
		end),
	})

	E.outageRejoinSeconds = numField(WatchTab, {
		Name = "How long the internet has to be gone first",
		ShortName = "Outage length",
		Range = {5, 300}, Increment = 5, Suffix = "s",
		Current = UP.Cfg.outageRejoinSeconds,
		Callback = function(v) UP.Cfg.outageRejoinSeconds = v save() end,
	})

	WatchTab:CreateParagraph({
		Title = "Why there is a threshold",
		Content = "Your wifi dipping for three seconds does not kill a Roblox session - the client rides that out. Rejoining every time would cost you more than it saves. Past about twenty seconds the server has almost certainly dropped you, whatever the screen says.\n\nIf your connection drops often but briefly, raise this. If you come back to dead windows, lower it. The log says which way it went each time, so you can tune it off what actually happened rather than guessing.\n\nThis needs Check internet on, in the Uptime tab - that is what does the looking.",
	})

	WatchTab:CreateSection("Checking you actually got in")

	E.verifyJoin = WatchTab:CreateToggle({
		Name = lbl("Check the join worked", "Check join"),
		CurrentValue = UP.Cfg.verifyJoin,
		Callback = guarded("verifyJoin", function(v)
			UP.Cfg.verifyJoin = v
			save()
		end),
	})

	E.joinGraceSeconds = numField(WatchTab, {
		Name = "Wait this long before checking",
		ShortName = "Settle time",
		Range = {5, 180}, Increment = 5, Suffix = "s",
		Current = UP.Cfg.joinGraceSeconds,
		Callback = function(v) UP.Cfg.joinGraceSeconds = v save() end,
	})

	E.joinVerifySeconds = numField(WatchTab, {
		Name = "Give up after",
		ShortName = "Give up after",
		Range = {10, 600}, Increment = 10, Suffix = "s",
		Current = UP.Cfg.joinVerifySeconds,
		Callback = function(v) UP.Cfg.joinVerifySeconds = v save() end,
	})

	WatchTab:CreateParagraph({
		Title = "What counts as being in",
		Content = "Your character exists and has a root part, the game reports itself loaded, and the ping is still moving. All of those are briefly false during a normal join, which is what the settle time is for - checking too early would fail every join.\n\nAfter the settle time it rechecks every five seconds until it is satisfied or runs out. If it runs out it writes down what was still missing and rejoins. The Status tab shows the verdict for the join you are in now.\n\nOn a slow connection or a heavy game, raise the settle time. The default assumes you are in within half a minute.",
	})

	WatchTab:CreateButton({
		Name = "Check right now",
		Callback = function()
			local alive, reasons = UP.M.Watch.SessionLooksAlive()
			if alive then
				note("Watchdog", "You are in. Everything it looks at is healthy.", 5)
			else
				note("Watchdog", "Not healthy: " .. table.concat(reasons, ", "), 7)
			end
			UP.Log("watchdog", alive and "manual check: in"
				or ("manual check: " .. table.concat(reasons, ", ")))
		end,
	})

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
		pcall(function() E.serverHopTries:Set(UP.Cfg.serverHopTries) end)
		pcall(function() setQuietly("alwaysNew", E.alwaysNewServer, UP.Cfg.alwaysNewServer) end)
		pcall(function() setQuietly("watchdog", E.watchdog, UP.Cfg.watchdog) end)
		pcall(function() setQuietly("rejoinAfterOutage", E.rejoinAfterOutage, UP.Cfg.rejoinAfterOutage) end)
		pcall(function() setQuietly("verifyJoin", E.verifyJoin, UP.Cfg.verifyJoin) end)
		pcall(function() E.outageRejoinSeconds:Set(UP.Cfg.outageRejoinSeconds) end)
		pcall(function() E.joinGraceSeconds:Set(UP.Cfg.joinGraceSeconds) end)
		pcall(function() E.joinVerifySeconds:Set(UP.Cfg.joinVerifySeconds) end)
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
--// Boot
--// ===================================================================

local function boot()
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
		UP.Stats = {rejoins = 0, afkPokes = 0, lastBoot = 0, totalUptimeSeconds = 0}
		UP.Baseline = {}
		UP.Ready = false
		warn("[Uptime] executor filesystem unavailable: settings will not persist this session")
	end

	UP.Log("boot", "Uptime V" .. UP.Version .. " on instance " .. UP.InstanceId)

	if not UP.Ready then
		UP.Log("boot", "NO FILESYSTEM - nothing will survive a rejoin")
	end
	if F.queueteleport == nil then
		UP.Log("boot", "no queue_on_teleport: this script will not reload itself after a rejoin")
	end

	-- A rejoin that does not bring the scripts back is a window that dies
	-- silently, so say so at boot rather than at 4am.
	local selfUrl = _G.UPTIME_SELF_URL
	if type(selfUrl) ~= "string" or selfUrl == "" then selfUrl = SELF_URL end
	if selfUrl == "" then
		UP.Log("boot", "SELF_URL is empty: this script will NOT reload itself after a rejoin")
	else
		UP.Log("boot", "self reload URL set")
	end

	UP.Stats.lastBoot = os.time()
	pcall(UP.Save)
	UP.StartAutosave()

	UP.M.Perf.Apply(UP.Cfg.perfMode)

	-- Queue now rather than at rejoin time. queue_on_teleport fires on any
	-- teleport, so this also catches a server shutdown or a teleport the
	-- game starts itself - neither of which runs our rejoin code.
	UP.M.Rejoin.QueueSelf()

	if UP.Cfg.antiAfk then UP.M.AntiAfk.Start() end
	UP.M.Disconnect.Start()
	UP.M.MemGuard.Start()
	UP.M.Ram.Sweep(false)
	UP.M.Ram.StartSweeper()

	-- Order matters: read the breadcrumb from the last session before the
	-- new one starts overwriting it.
	UP.M.Crash.DetectPreviousCrash()
	UP.M.Crash.StartBreadcrumb()
	UP.M.Crash.StartErrorLog()
	UP.M.Crash.StartEmergencyGuard()
	UP.M.Net.StartMonitor()
	UP.M.Watch.StartConnectionWatch()
	UP.M.Watch.VerifyJoin()
	UP.M.Link.StartWatch()
	if UP.Cfg.hideRobloxUi then UP.M.Crash.HideRobloxUi(true) end
	if UP.Cfg.killNewEffects then UP.M.Crash.KillNewEffects(true) end
	if UP.Stats.breakerTripped == true then
		UP.Log("crash", "breaker is still tripped from a previous session - auto rejoin is held")
	end
	UP.M.Restart.Start()
	UP.M.Sync.Start()

	buildUI()

	-- Namespaced handle so another script, a console, or your own code can read
	-- status without reaching into locals. Deliberately not a bare name.
	_G.UPTIME = UP
	_G.BSW_UPTIME = UP -- old name, kept so anything referencing it still works

	UP.Log("boot", "all modules started")
end

local ok, err = pcall(boot)
if not ok then
	warn("[Uptime] boot failed: " .. tostring(err))
	_G.UPTIME_RUNNING = nil
end
