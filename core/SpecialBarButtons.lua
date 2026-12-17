-- SpecialBarButtons.lua: Wise-owned click targets for vehicle and override bar
-- abilities.
--
-- Override/possess slots used to /click Blizzard's frames by name
-- (OverrideActionBarButtonN, ActionButtonN). Neither is right for every vehicle,
-- and no macro conditional can tell which one is (12.1.7 source,
-- Blizzard_ActionBarController and Blizzard_OverrideActionBar):
--
--   * A SKINNED vehicle or override bar shows OverrideActionBar. Its buttons'
--     page comes from OverrideActionBar's "actionpage" attribute, which is set
--     ONLY in OverrideActionBarMixin:Setup(), which runs only for skinned bars.
--   * An UNSKINNED vehicle never touches OverrideActionBar. Blizzard repages
--     MainActionBar instead, so the abilities sit on ActionButtonN, and
--     OverrideActionBarButtonN fires a stale or default page (the player's own
--     bar).
--
-- [vehicleui] is true for both kinds, and [canexitvehicle] is false on any
-- vehicle you can't step off, which is most quest vehicles. Both kinds keep
-- their abilities on GetVehicleBarIndex() though, and a plain override bar keeps
-- its own on GetOverrideBarIndex(). So these buttons skip Blizzard's frames and
-- fire the action slot directly: WiseVehicleBtnN fires vehicle page slot N,
-- WiseOverrideBtnN fires override page slot N.
--
-- Verified in game 2026-12-13 on Open Sea Fishing's boat (Coiled Isle weekly).
-- The game says you are in a vehicle there, but the boat shows a skinned
-- override bar you can leave ([overridebar]=1, [vehicleui]=0,
-- [canexitvehicle]=1), so WiseOverrideBtnN fires it. Live 12.1.7 pages are
-- vehicle 31, temp shapeshift 32, override 33 (slots 361+, 373+, 385+): always
-- read them from C_ActionBar, never assume a number.
local addonName, Wise = ...

local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local UIParent = UIParent
local tonumber = tonumber
local ipairs = ipairs

local SpecialBar = {}
Wise.SpecialBar = SpecialBar

local NUM_BUTTONS = NUM_ACTIONBAR_BUTTONS or 12
SpecialBar.NUM_BUTTONS = NUM_BUTTONS

SpecialBar.VEHICLE_PREFIX = "WiseVehicleBtn"
SpecialBar.OVERRIDE_PREFIX = "WiseOverrideBtn"

-- Stored conditions for an override-bar state and a possess-bar state. A slot's
-- stored conditions build its visibility driver, so they must cover every bar
-- its click macro routes to, or the slot hides while its button would work.
-- [vehicleui] covers every vehicle; [canexitvehicle] (used Aug-Dec 2026) missed
-- the ones you can't leave. The possess state must NOT carry [vehicleui] too:
-- exclusive states with identical conditions can't be told apart.
SpecialBar.OVERRIDE_CONDITIONS = "[vehicleui][overridebar]"
SpecialBar.POSSESS_CONDITIONS = "[possessbar][bonusbar:5]"

-- The 12.0.7 page numbers, used only if the API is missing (old client, test
-- stubs). Live 12.1.7 returns 31 and 33.
local VEHICLE_PAGE_FALLBACK = 16
local OVERRIDE_PAGE_FALLBACK = 18

local function VehiclePage()
	local get = C_ActionBar and C_ActionBar.GetVehicleBarIndex or GetVehicleBarIndex
	return (get and tonumber(get())) or VEHICLE_PAGE_FALLBACK
end

local function OverridePage()
	local get = C_ActionBar and C_ActionBar.GetOverrideBarIndex or GetOverrideBarIndex
	return (get and tonumber(get())) or OVERRIDE_PAGE_FALLBACK
end

--- True if idx names one of the proxy buttons (1..NUM_ACTIONBAR_BUTTONS).
-- Unlike OverrideActionBarButtonN, the proxies don't depend on how many buttons
-- Blizzard's override bar frame has, so every button index is valid.
function SpecialBar.IsValidIndex(idx)
	idx = tonumber(idx)
	return idx ~= nil and idx >= 1 and idx <= NUM_BUTTONS and idx == math.floor(idx)
end

--- Action slot that vehicle button idx fires (vehicle page, slot idx).
function SpecialBar.VehicleSlot(idx)
	return (VehiclePage() - 1) * NUM_BUTTONS + idx
end

--- Action slot that override button idx fires (override page, slot idx).
function SpecialBar.OverrideSlot(idx)
	return (OverridePage() - 1) * NUM_BUTTONS + idx
end

-- Click routes in Blizzard's priority order. ActionBarController_UpdateAll and
-- OverrideActionBarMixin:UpdateSkin both check the vehicle bar FIRST: a skinned
-- vehicle can raise [overridebar] too (the Xeronia drake in Archival Assault),
-- and its abilities are on the vehicle page then.
local ROUTES = {
	{ token = "vehicleui", prefix = SpecialBar.VEHICLE_PREFIX },
	{ token = "overridebar", prefix = SpecialBar.OVERRIDE_PREFIX },
}

-- Positive tokens that only say "a special bar is up". Each route supplies its
-- own, so these are dropped from incoming groups before merging. canexitvehicle
-- is here because saved slots from the Aug 2026 rewrite still carry it.
local ROUTING_TOKENS = {
	vehicleui = true,
	overridebar = true,
	canexitvehicle = true,
}

-- Split "[a,b][c]" into { {"a","b"}, {"c"} }. No brackets at all means one
-- unconditional group.
local function ParseGroups(cond)
	local groups = {}
	if cond and cond ~= "" then
		for inner in cond:gmatch("%[([^%]]*)%]") do
			local tokens = {}
			for token in inner:gmatch("[^,]+") do
				token = token:match("^%s*(.-)%s*$")
				if token ~= "" then
					tokens[#tokens + 1] = token
				end
			end
			groups[#groups + 1] = tokens
		end
	end
	if #groups == 0 then
		groups[1] = {}
	end
	return groups
end

-- AND extra tokens into every group of an already-parsed condition. Returns the
-- "[..][..]" clause string, or nil if every group contradicts (can never match).
-- drop[lower] = true removes those tokens from the incoming groups first;
-- contradicts[lower] = true marks a token that rules a group out entirely.
local function MergeGroups(groups, extra, drop, contradicts)
	local clauses, seen = {}, {}
	for _, tokens in ipairs(groups) do
		local merged, dead = {}, false
		for _, token in ipairs(tokens) do
			local lower = token:lower()
			if contradicts[lower] then
				dead = true
				break
			elseif not drop[lower] then
				merged[#merged + 1] = token
			end
		end
		if not dead then
			local have = {}
			for _, token in ipairs(merged) do
				have[token:lower()] = true
			end
			for _, token in ipairs(extra) do
				if not have[token] then
					merged[#merged + 1] = token
				end
			end
			local clause = "[" .. table.concat(merged, ",") .. "]"
			if not seen[clause] then
				seen[clause] = true
				clauses[#clauses + 1] = clause
			end
		end
	end
	if #clauses == 0 then
		return nil
	end
	return table.concat(clauses)
end

--- Build the /click lines for override-bar button idx under cond.
-- Returns one line per route (vehicle first), joined by "\n", or "" if no route
-- can ever match. Bracket groups are an OR, so each incoming group is ANDed with
-- each route by merging tokens into ONE group, never by putting groups side by
-- side: "[mod:shift]" becomes "[mod:shift,vehicleui]" and
-- "[mod:shift,overridebar,novehicleui]". A later route also carries the negation
-- of every earlier one, so a vehicle that raises [overridebar] too fires only
-- the vehicle button, as Blizzard shows only the vehicle page. Negated tokens
-- already in cond (the exclusions an earlier exclusive state adds) are kept. A
-- group that negates the route's own token can never match it and is dropped.
function SpecialBar.BuildOverrideClickLines(idx, cond)
	idx = tonumber(idx) or 1
	local groups = ParseGroups(cond)
	local lines = {}
	local earlier = {}
	for _, route in ipairs(ROUTES) do
		local extra = { route.token }
		for _, token in ipairs(earlier) do
			extra[#extra + 1] = "no" .. token
		end
		local clauses = MergeGroups(groups, extra, ROUTING_TOKENS, { ["no" .. route.token] = true })
		if clauses then
			lines[#lines + 1] = "/click " .. clauses .. " " .. route.prefix .. idx
		end
		earlier[#earlier + 1] = route.token
	end
	return table.concat(lines, "\n")
end

--- The vehicle half on its own, for possess slots: a possess vehicle raises
-- [vehicleui] as well as [possessbar], and its abilities are on the vehicle page.
function SpecialBar.VehicleClickLine(idx)
	return "/click [vehicleui] " .. SpecialBar.VEHICLE_PREFIX .. (tonumber(idx) or 1)
end

--- Build the /click lines for possess-bar button idx under cond: the vehicle
-- line first, then ActionButtonN for a possess or bonus bar with no vehicle UI.
-- That second route gets "novehicleui" merged into each group, so a possess
-- vehicle (which raises both) fires the vehicle page only, matching Blizzard's
-- vehicle-first order. A group that requires [vehicleui] is dropped from it:
-- the vehicle line already covers that case.
function SpecialBar.BuildPossessClickLines(idx, cond)
	idx = tonumber(idx) or 1
	if not cond or cond == "" then
		-- Never leave the ActionButtonN half unconditional: with no special bar up
		-- it is the player's own bar.
		cond = "[possessbar][bonusbar:5]"
	end
	local lines = { SpecialBar.VehicleClickLine(idx) }
	local clauses = MergeGroups(ParseGroups(cond), { "novehicleui" }, {}, { vehicleui = true })
	if clauses then
		lines[#lines + 1] = "/click " .. clauses .. " ActionButton" .. idx
	end
	return table.concat(lines, "\n")
end

--- If name is one of the proxy buttons, return its kind ("vehicle" or
-- "override"), index and the action slot it fires. Otherwise nil.
function SpecialBar.ParseButtonName(name)
	if type(name) ~= "string" then
		return nil
	end
	local idx = name:match("^" .. SpecialBar.VEHICLE_PREFIX .. "(%d+)$")
	if idx and SpecialBar.IsValidIndex(idx) then
		idx = tonumber(idx)
		return "vehicle", idx, SpecialBar.VehicleSlot(idx)
	end
	idx = name:match("^" .. SpecialBar.OVERRIDE_PREFIX .. "(%d+)$")
	if idx and SpecialBar.IsValidIndex(idx) then
		idx = tonumber(idx)
		return "override", idx, SpecialBar.OverrideSlot(idx)
	end
	return nil
end

-- ─── Saved-data repair (migration V9 in Wise.lua) ────────────────────

local function IsLegacyCondition(c)
	return type(c) == "string" and c:find("canexitvehicle", 1, true) ~= nil
end

-- Rewrite one saved state/node if it is an override-bar state with the old
-- [canexitvehicle] condition. Both saved shapes nest the action under .action
-- (graph nodes and array entries alike) with a sibling .condition, and a bare
-- array entry IS the action. Returns true if anything changed.
local function FixLegacyEntry(entry)
	if type(entry) ~= "table" then
		return false
	end
	local a = type(entry.action) == "table" and entry.action or entry
	local v = tonumber(a.value)
	local isOverride = (a.type == "action" and v and v >= 133 and v <= 144)
		or (a.type == "misc" and a.value == "overridebar")
	if not isOverride then
		return false
	end
	local changed = false
	if IsLegacyCondition(a.conditions) then
		a.conditions = SpecialBar.OVERRIDE_CONDITIONS
		changed = true
	end
	if IsLegacyCondition(entry.condition) then
		entry.condition = SpecialBar.OVERRIDE_CONDITIONS
		changed = true
	end
	if entry ~= a and IsLegacyCondition(entry.conditions) then
		entry.conditions = SpecialBar.OVERRIDE_CONDITIONS
		changed = true
	end
	return changed
end

--- Repair every slot in a WiseDB.groups-shaped table: override-bar states
-- saved with [overridebar][canexitvehicle] get the canonical condition, in BOTH
-- saved shapes (plain array and graph nodes). The stored condition builds the
-- slot's visibility driver, so the old one hid the slot on locked-in vehicles.
-- Every graph slot is then recompiled so its macro clicks Wise's own buttons.
-- Returns (states rewritten, slots recompiled).
function SpecialBar.MigrateLegacyConditions(groups)
	local rewritten, recompiled = 0, 0
	if type(groups) ~= "table" then
		return rewritten, recompiled
	end
	for _, g in pairs(groups) do
		if type(g) == "table" and type(g.actions) == "table" then
			for slotKey, slotActions in pairs(g.actions) do
				if type(slotKey) == "number" and type(slotActions) == "table" then
					for _, st in ipairs(slotActions) do
						if FixLegacyEntry(st) then
							rewritten = rewritten + 1
						end
					end
					local graph = slotActions.graph
					if type(graph) == "table" and type(graph.nodes) == "table" then
						for _, node in ipairs(graph.nodes) do
							if FixLegacyEntry(node) then
								rewritten = rewritten + 1
							end
						end
						if Wise.RepairCompiledSlotFromGraph and Wise:RepairCompiledSlotFromGraph(slotActions) then
							recompiled = recompiled + 1
						end
					end
				end
			end
		end
	end
	return rewritten, recompiled
end

-- ─── The buttons ─────────────────────────────────────────────────────

local function SetButtonSlot(btn, slot)
	btn:SetAttribute("type", "action")
	btn:SetAttribute("action", slot)
end

local function MakeButton(name, slot)
	local btn = _G[name]
	if not btn then
		btn = CreateFrame("Button", name, UIParent, "SecureActionButtonTemplate")
		-- /click sends a key-UP press (SlashCommands.lua: down defaults to false).
		-- A plain SecureActionButtonTemplate acts on key-DOWN while the
		-- ActionButtonUseKeyDown CVar is on (the default), so without this the
		-- click is silently ignored. Blizzard's own action buttons get the same
		-- effect from TriggerSecureClick's isSecureAction=true.
		btn:SetAttribute("useOnKeyDown", false)
		btn:RegisterForClicks("AnyUp")
		btn:Hide()
	end
	SetButtonSlot(btn, slot)
	return btn
end

local created = false

--- Create (or re-point) all proxy buttons. Secure attributes can't be written
-- in combat, so callers defer to PLAYER_REGEN_ENABLED when locked down.
function SpecialBar.EnsureButtons()
	if InCombatLockdown() then
		return false
	end
	for i = 1, NUM_BUTTONS do
		MakeButton(SpecialBar.VEHICLE_PREFIX .. i, SpecialBar.VehicleSlot(i))
		MakeButton(SpecialBar.OVERRIDE_PREFIX .. i, SpecialBar.OverrideSlot(i))
	end
	created = true
	return true
end

function SpecialBar.ButtonsExist()
	return created
end

-- Create at load (an addon normally loads out of combat). A /reload in combat
-- leaves them for PLAYER_REGEN_ENABLED. PLAYER_ENTERING_WORLD re-points them in
-- case the page numbers ever differ from load time; the attributes are cheap.
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:SetScript("OnEvent", function(self, event)
	if event == "PLAYER_REGEN_ENABLED" and created then
		self:UnregisterEvent("PLAYER_REGEN_ENABLED")
		return
	end
	if SpecialBar.EnsureButtons() then
		self:UnregisterEvent("PLAYER_REGEN_ENABLED")
	end
end)
SpecialBar.EnsureButtons()
