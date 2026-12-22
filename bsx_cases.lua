--[[
	BloxStrike Case Module V1.05
	Auto-buys and auto-opens cases, reports to a Discord bot, and takes
	commands back from it.

	Runs alongside Uptime and alongside whatever plays the game.

	Every remote path and case id in here was read off the running game,
	not guessed. The one thing that could not be read is what arguments
	PurchaseCase and OpenCase take - a ModuleScript's source is not
	readable at runtime - so the script watches you open one case by hand
	and replays exactly what the game sent. See the Learn tab.

	Threading, which this script is unusually strict about: once a thread
	calls into the game's own ModuleScripts it permanently loses the
	capability Rayfield needs, and every later UI call on that thread
	fails with "cannot access 'Instance' (lacking capability Plugin)".
	Measured, not assumed. So threads are split by role:

	  reader threads touch the game and never touch the UI
	  the UI thread touches Rayfield and never touches the game

	They pass data through BSX.Mail, a plain table. Any UI callback that
	needs to act on the game spawns a reader thread for it and leaves the
	answer in Mail for the UI loop to pick up.

	Rayfield Interface Suite by Sirius, Apache License 2.0
--]]

if _G.BSX_CASES_RUNNING and not _G.BSX_CASES_DEBUG then
	warn("[BSX] already running in this session")
	return
end
_G.BSX_CASES_RUNNING = true

local VERSION = "1.05"

--// ---- services ---------------------------------------------------

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")
local LocalPlayer = Players.LocalPlayer

--// ---- executor shims ---------------------------------------------

local function pick(kind, ...)
	for _, candidate in ipairs({...}) do
		if type(candidate) == kind then return candidate end
	end
	return nil
end

local syn = type(syn) == "table" and syn or nil
local fluxus = type(fluxus) == "table" and fluxus or nil

local F = {}
F.writefile  = pick("function", writefile)
F.readfile   = pick("function", readfile)
F.isfile     = pick("function", isfile)
F.isfolder   = pick("function", isfolder)
F.makefolder = pick("function", makefolder)
F.request    = pick("function", request, http_request,
                    syn and syn.request, fluxus and fluxus.request)
F.hookmeta   = pick("function", hookmetamethod)
F.getnamecall = pick("function", getnamecallmethod)
F.checkcaller = pick("function", checkcaller)
F.newcclosure = pick("function", newcclosure)

local function canFile()
	return F.writefile ~= nil and F.readfile ~= nil and F.isfile ~= nil
end

--// ---- store ------------------------------------------------------

local BSX = {}
BSX.Version = VERSION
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

	-- learned remote signatures, filled by the Learn tab
	learnedPurchase = "",
	learnedOpen = "",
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
		Version = VERSION,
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

function G.DescribeArgs(args)
	local bits = {}
	for i, v in ipairs(args) do
		local t = type(v)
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
	if F.hookmeta == nil or F.getnamecall == nil then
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
	old = F.hookmeta(game, "__namecall", function(self, ...)
		local method = F.getnamecall()
		if G.Learn.watching and (method == "FireServer" or method == "InvokeServer") then
			if self == purchase or self == open then
				local args = {...}
				local which = (self == purchase) and "purchase" or "open"
				local desc = G.DescribeArgs(args)
				local encoded = BSX.Encode(args)
				if encoded ~= nil then
					BSX.Cfg["learned" .. (which == "purchase" and "Purchase" or "Open")] = encoded
					pcall(BSX.Save)
				end
				BSX.Log("learn", which .. " -> " .. desc)
				if G.OnLearned ~= nil then pcall(G.OnLearned, which, desc) end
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

function G.LearnedArgs(which)
	local raw = BSX.Cfg["learned" .. (which == "purchase" and "Purchase" or "Open")]
	if type(raw) ~= "string" or raw == "" then return nil end
	local t = BSX.Decode(raw)
	if type(t) ~= "table" then return nil end
	return t
end

-- Replays the learned call with the case id substituted wherever the
-- recorded arguments carried the id that was learned.
function G.BuildArgs(which, caseId)
	local learned = G.LearnedArgs(which)
	if learned == nil then return nil end
	local out = {}
	for i, v in ipairs(learned) do
		if type(v) == "string" and G.CaseById(v) ~= nil then
			out[i] = caseId
		elseif type(v) == "table" then
			local copy = {}
			for k2, v2 in pairs(v) do
				if type(v2) == "string" and G.CaseById(v2) ~= nil then
					copy[k2] = caseId
				else
					copy[k2] = v2
				end
			end
			out[i] = copy
		else
			out[i] = v
		end
	end
	return out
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

	local args = BSX.G.BuildArgs("purchase", caseId)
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
	local args = BSX.G.BuildArgs("open", caseId)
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
		learnedPurchase = BSX.Cfg.learnedPurchase ~= "",
		learnedOpen = BSX.Cfg.learnedOpen ~= "",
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

local MOBILE = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled

local function lbl(long, short)
	if MOBILE and short ~= nil then return short end
	return long
end

if _G.BSX_UI ~= nil then
	pcall(function() _G.BSX_UI:Destroy() end)
	_G.BSX_UI = nil
end

local okLib, Rayfield = pcall(function()
	return loadstring(game:HttpGet("https://sirius.menu/rayfield"))()
end)

if not okLib or type(Rayfield) ~= "table" then
	warn("[BSX] Rayfield failed to load: " .. tostring(Rayfield))
	Rayfield = nil
end

local E = {}

-- Rayfield's element:Set() fires that element's Callback again, so a
-- callback that corrects its own control recurses until the stack dies.
local reentry = {}
local function setQuietly(key, element, value)
	if reentry[key] then return end
	reentry[key] = true
	pcall(function() element:Set(value) end)
	reentry[key] = false
end

local function note(title, content, seconds)
	if Rayfield == nil then return end
	pcall(function()
		Rayfield:Notify({Title = title, Content = content, Duration = seconds or 4})
	end)
end

local function save() pcall(BSX.Save) end

local function numField(tab, opts)
	if not MOBILE then
		local slider = tab:CreateSlider({
			Name = opts.Name, Range = opts.Range, Increment = opts.Increment,
			Suffix = opts.Suffix, CurrentValue = opts.Current, Callback = opts.Callback,
		})
		return {Set = function(_, v) pcall(function() slider:Set(v) end) end}
	end
	local lo, hi = opts.Range[1], opts.Range[2]
	local label = opts.ShortName or opts.Name
	local last = opts.Current
	local input
	local busy = false
	local function writeBack(text)
		if busy then return end
		busy = true
		pcall(function() input:Set(text) end)
		busy = false
	end
	input = tab:CreateInput({
		Name = label .. "  (" .. tostring(lo) .. "-" .. tostring(hi) .. ")",
		CurrentValue = tostring(opts.Current),
		PlaceholderText = tostring(opts.Current),
		RemoveTextAfterFocusLost = false,
		Callback = function(text)
			if busy then return end
			local n = tonumber(text)
			if n == nil then note(label, "Numbers only", 3) writeBack(tostring(last)) return end
			if n < lo then n = lo end
			if n > hi then n = hi end
			local inc = opts.Increment or 1
			if inc > 0 then n = math.floor(n / inc + 0.5) * inc end
			last = n
			opts.Callback(n)
			writeBack(tostring(n))
		end,
	})
	return {Set = function(_, v) last = v writeBack(tostring(v)) end}
end

-- Called on a timer and from buttons, never while Rayfield is building.
local function statusText()
	local s = BSX.A.StatusTable()
	return table.concat({
		"Player   : " .. s.player,
		"Credits  : " .. (s.creditsKnown and tostring(s.credits) or "unknown on this build"),
		"Case     : " .. s.case .. (s.casePrice > 0 and ("  (" .. tostring(s.casePrice) .. ")") or ""),
		"Loop     : " .. (s.looping and "running" or "stopped"),
		"Learned  : buy=" .. (s.learnedPurchase and "yes" or "NO") ..
			"  open=" .. (s.learnedOpen and "yes" or "NO"),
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

local function buildUI()
	if Rayfield == nil then return end
	_G.BSX_UI = Rayfield

	local Window = Rayfield:CreateWindow({
		Name = MOBILE and "BSX Cases" or "BSX Cases  |  BloxStrike",
		LoadingTitle = "BSX Cases V" .. BSX.Version,
		LoadingSubtitle = "instance " .. BSX.InstanceId,
		Theme = "Default",
		DisableRayfieldPrompts = true,
		DisableBuildWarnings = true,
		ConfigurationSaving = {Enabled = false},
		Discord = {Enabled = false, Invite = "", RememberJoins = false},
		KeySystem = false,
	})

	---- Status ------------------------------------------------------

	local StatusTab = Window:CreateTab("Status", 4483362458)

	E.status = StatusTab:CreateParagraph({Title = "Session", Content = "reading the game..."})
	E.log = StatusTab:CreateParagraph({Title = "Recent", Content = BSX.RecentLog(MOBILE and 6 or 12)})

	local function refresh()
		pcall(function() E.status:Set({Title = "Session", Content = statusText()}) end)
		pcall(function() E.log:Set({Title = "Recent", Content = BSX.RecentLog(MOBILE and 6 or 12)}) end)
	end

	StatusTab:CreateButton({Name = "Refresh", Callback = refresh})

	---- Learn -------------------------------------------------------

	local LearnTab = Window:CreateTab("Learn", 4483362458)

	LearnTab:CreateParagraph({
		Title = "Do this once, first",
		Content = "The game's own code is not readable from here, so this script does not know what a purchase looks like until it sees one.\n\nPress Start watching, then buy and open ONE case by hand in the game's store. It records exactly what the game sent and reuses it. You only ever do this once per account.",
	})

	E.learned = LearnTab:CreateParagraph({
		Title = "Learned so far",
		Content = "buy: " .. (BSX.Cfg.learnedPurchase ~= "" and "yes" or "not yet") ..
			"\nopen: " .. (BSX.Cfg.learnedOpen ~= "" and "yes" or "not yet"),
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
			BSX.Cfg.learnedPurchase = ""
			BSX.Cfg.learnedOpen = ""
			save()
			pcall(function() E.learned:Set({Title = "Learned so far", Content = "buy: not yet\nopen: not yet"}) end)
			note("Learn", "Cleared", 3)
		end,
	})

	---- Cases -------------------------------------------------------

	local CaseTab = Window:CreateTab("Cases", 4483362458)

	-- Deliberately built empty. Reading the case list calls into the
	-- game, which costs this thread its capabilities, and Rayfield still
	-- has elements to build. The list is filled in afterwards.
	E.casePick = CaseTab:CreateDropdown({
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
					save()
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

	E.buyCount = numField(CaseTab, {
		Name = "How many per run", ShortName = "How many",
		Range = {1, 100}, Increment = 1, Suffix = "",
		Current = BSX.Cfg.buyCount,
		Callback = function(v) BSX.Cfg.buyCount = v save() end,
	})

	E.openAfterBuy = CaseTab:CreateToggle({
		Name = lbl("Open each case after buying it", "Open after buying"),
		CurrentValue = BSX.Cfg.openAfterBuy,
		Callback = function(v) BSX.Cfg.openAfterBuy = v save() end,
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

	E.loopDelay = numField(CaseTab, {
		Name = "Wait between runs", ShortName = "Wait",
		Range = {1, 600}, Increment = 1, Suffix = "s",
		Current = BSX.Cfg.loopDelay,
		Callback = function(v) BSX.Cfg.loopDelay = v save() end,
	})

	E.loop = CaseTab:CreateToggle({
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

	E.keepCredits = numField(LimitTab, {
		Name = "Never spend below this many credits", ShortName = "Keep at least",
		Range = {0, 1000000}, Increment = 100, Suffix = "",
		Current = BSX.Cfg.keepCredits,
		Callback = function(v) BSX.Cfg.keepCredits = v save() end,
	})

	E.maxSpendSession = numField(LimitTab, {
		Name = "Stop after spending this much (0 = no limit)", ShortName = "Max spend",
		Range = {0, 1000000}, Increment = 100, Suffix = "",
		Current = BSX.Cfg.maxSpendSession,
		Callback = function(v) BSX.Cfg.maxSpendSession = v save() end,
	})

	E.maxCasesSession = numField(LimitTab, {
		Name = "Stop after this many cases (0 = no limit)", ShortName = "Max cases",
		Range = {0, 10000}, Increment = 1, Suffix = "",
		Current = BSX.Cfg.maxCasesSession,
		Callback = function(v) BSX.Cfg.maxCasesSession = v save() end,
	})

	LimitTab:CreateButton({
		Name = lbl("Reset this session's counters", "Reset counters"),
		Callback = function()
			BSX.Session.bought, BSX.Session.opened = 0, 0
			BSX.Session.spent, BSX.Session.denied, BSX.Session.errors = 0, 0, 0
			note("Limits", "Session counters reset", 3)
			refresh()
		end,
	})

	---- Bot ---------------------------------------------------------

	local BotTab = Window:CreateTab("Bot", 4483362458)

	BotTab:CreateParagraph({
		Title = "Discord link",
		Content = "A Discord webhook only sends one way, so this talks to a small relay you run instead. The bot sits on the other side of it.\n\nPaste the relay's address and the key you set in its .env. The bot token never goes in this script.",
	})

	E.relayUrl = BotTab:CreateInput({
		Name = lbl("Relay address", "Relay URL"),
		CurrentValue = BSX.Cfg.relayUrl,
		PlaceholderText = "http://your-host:8787",
		RemoveTextAfterFocusLost = false,
		Callback = function(t) BSX.Cfg.relayUrl = tostring(t) save() end,
	})

	E.relayKey = BotTab:CreateInput({
		Name = lbl("Relay key", "Relay key"),
		CurrentValue = BSX.Cfg.relayKey,
		PlaceholderText = "the same key as the relay's .env",
		RemoveTextAfterFocusLost = false,
		Callback = function(t) BSX.Cfg.relayKey = tostring(t) save() end,
	})

	E.botEnabled = BotTab:CreateToggle({
		Name = lbl("Talk to the bot", "Bot enabled"),
		CurrentValue = BSX.Cfg.botEnabled,
		Callback = function(v)
			BSX.Cfg.botEnabled = v
			save()
			if v then BSX.B.Start() end
			refresh()
		end,
	})

	E.pollSeconds = numField(BotTab, {
		Name = "Check for commands every", ShortName = "Poll every",
		Range = {2, 120}, Increment = 1, Suffix = "s",
		Current = BSX.Cfg.pollSeconds,
		Callback = function(v) BSX.Cfg.pollSeconds = v save() end,
	})

	E.reportSeconds = numField(BotTab, {
		Name = "Send status every", ShortName = "Report every",
		Range = {10, 3600}, Increment = 10, Suffix = "s",
		Current = BSX.Cfg.reportSeconds,
		Callback = function(v) BSX.Cfg.reportSeconds = v save() end,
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
				pcall(function() E.casePick:Refresh(BSX.Mail.caseNames) end)
				for _, c in ipairs(BSX.Mail.cases) do
					if c.id == BSX.Cfg.caseId then
						pcall(function()
							E.casePick:Set({string.format("%s (%d)", c.name, c.price)})
						end)
						break
					end
				end
			end

			if BSX.Mail.notice ~= nil then
				local text = BSX.Mail.notice
				BSX.Mail.notice = nil
				note("BSX", text, 6)
			end

			if BSX.Mail.learnSeen ~= nil and BSX.Mail.learnSeen ~= shownLearn then
				shownLearn = BSX.Mail.learnSeen
				pcall(function()
					E.learned:Set({
						Title = "Learned so far",
						Content = "buy: " .. (BSX.Cfg.learnedPurchase ~= "" and "yes" or "not yet") ..
							"\nopen: " .. (BSX.Cfg.learnedOpen ~= "" and "yes" or "not yet") ..
							"\n\nlast seen " .. tostring(shownLearn),
					})
				end)
			end

			refresh()
		end
	end)

	BSX.OnRemoteChange = function()
		pcall(function() E.buyCount:Set(BSX.Cfg.buyCount) end)
		pcall(function() E.loopDelay:Set(BSX.Cfg.loopDelay) end)
		pcall(function() E.keepCredits:Set(BSX.Cfg.keepCredits) end)
		pcall(function() E.maxSpendSession:Set(BSX.Cfg.maxSpendSession) end)
		pcall(function() E.maxCasesSession:Set(BSX.Cfg.maxCasesSession) end)
		pcall(function() setQuietly("openAfterBuy", E.openAfterBuy, BSX.Cfg.openAfterBuy) end)
		pcall(function() setQuietly("loop", E.loop, BSX.Cfg.loopEnabled) end)
		refresh()
	end

	BSX.OnResult = function() refresh() end
end

--// ===================================================================
--// Boot
--// ===================================================================

-- Thread discipline, measured on a live client rather than assumed:
-- a thread that calls into the game's ModuleScripts permanently loses
-- the capability Rayfield needs. So the UI is built on a thread that
-- never touches game code, and the game is read on threads that never
-- touch the UI.

local function boot()
	BSX.Load()
	BSX.Log("boot", "BSX Cases V" .. BSX.Version .. " on instance " .. BSX.InstanceId)

	if not BSX.Ready then
		warn("[BSX] no filesystem on this executor - nothing will be saved")
	end

	-- 1. Reader threads. These own all game access.
	BSX.G.StartReader()
	task.spawn(function()
		pcall(BSX.A.WatchResults)
		if BSX.Cfg.learnedPurchase == "" or BSX.Cfg.learnedOpen == "" then
			BSX.Log("boot", "nothing learned yet - open the Learn tab before using Buy")
		end
		-- Wait for the reader's first pass rather than a fixed second,
		-- or the summary prints mid-read and reports -1 remotes.
		local waited = 0
		while BSX.Mail.lastRead == 0 and waited < 10 do
			task.wait(0.25)
			waited = waited + 0.25
		end
		if BSX.Mail.storeRemotes <= 0 then
			BSX.Log("boot", "NetworkRemotes.Store not found - wrong game, or it moved")
		else
			BSX.Log("boot", "store remotes: " .. tostring(BSX.Mail.storeRemotes) ..
				"   cases: " .. tostring(#BSX.Mail.cases))
		end
		if not BSX.Mail.creditsKnown then
			BSX.Log("boot", "credits not readable - spend limits will use case count only")
		end
	end)

	-- 2. The UI, on this thread, which has touched no game code.
	local okUI, errUI = pcall(buildUI)
	if not okUI then
		warn("[BSX] the menu could not be built: " .. tostring(errUI))
		warn("[BSX] everything else is still running; use the bot or _G.BSX")
	end

	-- 3. The bot bridge only makes HTTP calls, so it is safe anywhere.
	task.spawn(function() pcall(BSX.B.Start) end)

	_G.BSX = BSX
	BSX.Log("boot", "ready")
end

local ok, err = pcall(boot)
if not ok then
	warn("[BSX] boot failed: " .. tostring(err))
	_G.BSX_CASES_RUNNING = nil
end
