-- core/TalentSpells.lua
--
-- Active abilities granted by the player's SELECTED talents, read from the
-- talent tree rather than the spellbook. Some talent actives (Hammer of Light,
-- most hero-talent buttons) are missing from the spellbook skill lines, so the
-- ability picker and macro-name resolution cannot find them there.
--
-- Walk: active config -> tree IDs -> nodes -> (activeRank > 0) -> entry
-- (activeEntry for a choice node, else the first entry) -> definition ->
-- spell (overriddenSpellID preferred). The walk is type-agnostic: WoW Forever's
-- talent configs use a different Enum.TraitConfigType and need no special case.
--
-- Every API is resolved off _G at call time so tests can patch fields, and every
-- call is guarded: a client missing a namespace yields an empty list, not an error.
--
-- The list is cached and rebuilt lazily after one of the events below. There is
-- no ticker (AGENTS.md Rule 12).

local _, Wise = ...

local TS = {}
Wise.TalentSpells = TS

local cache = nil -- array of { spellID, name, icon }, sorted by name
local byName = nil -- lowercased name -> spellID

local function IsPassive(spellID)
	local cs = _G.C_Spell
	local fn = cs and cs.IsSpellPassive or _G.IsSpellPassive
	if not fn then
		return false
	end
	local ok, passive = pcall(fn, spellID)
	return ok and passive == true
end

-- True when the player can actually use the spell. Any one positive answer wins;
-- a throwing or absent API counts as "no".
local function IsKnown(spellID)
	local csb = _G.C_SpellBook
	local candidates = {
		_G.IsPlayerSpell,
		csb and csb.IsSpellKnownOrOverridesKnown,
		csb and csb.IsSpellKnown,
	}
	for i = 1, 3 do
		local fn = candidates[i]
		if fn then
			local ok, known = pcall(fn, spellID)
			if ok and known then
				return true
			end
		end
	end
	return false
end

-- The spell a node entry grants, or nil.
local function EntrySpellID(traits, configID, entryID)
	local entry = traits.GetEntryInfo(configID, entryID)
	local definitionID = entry and entry.definitionID
	if not definitionID then
		return nil
	end
	local def = traits.GetDefinitionInfo(definitionID)
	if not def then
		return nil
	end
	return def.overriddenSpellID or def.spellID
end

local function ByName(a, b)
	local la, lb = a.name:lower(), b.name:lower()
	if la ~= lb then
		return la < lb
	end
	return a.spellID < b.spellID
end

local function Build()
	local list, index, seen = {}, {}, {}
	local ct, traits, cs = _G.C_ClassTalents, _G.C_Traits, _G.C_Spell
	if
		not (
			ct
			and ct.GetActiveConfigID
			and traits
			and traits.GetConfigInfo
			and traits.GetTreeNodes
			and traits.GetNodeInfo
			and traits.GetEntryInfo
			and traits.GetDefinitionInfo
			and cs
			and cs.GetSpellName
		)
	then
		return list, index
	end

	local configID = ct.GetActiveConfigID()
	if not configID then
		return list, index, true -- no config yet: do not cache this answer
	end
	local config = traits.GetConfigInfo(configID)
	local treeIDs = config and config.treeIDs
	if type(treeIDs) ~= "table" then
		return list, index
	end

	for _, treeID in ipairs(treeIDs) do
		local nodeIDs = traits.GetTreeNodes(treeID)
		for _, nodeID in ipairs(nodeIDs or {}) do
			local node = traits.GetNodeInfo(configID, nodeID)
			if node and (node.activeRank or 0) > 0 then
				local entryID = (node.activeEntry and node.activeEntry.entryID)
					or (node.entryIDs and node.entryIDs[1])
				local spellID = entryID and EntrySpellID(traits, configID, entryID)
				if spellID and spellID ~= 0 and not seen[spellID] then
					seen[spellID] = true
					local name = cs.GetSpellName(spellID)
					if name and name ~= "" and not IsPassive(spellID) and IsKnown(spellID) then
						local icon = cs.GetSpellTexture and cs.GetSpellTexture(spellID) or nil
						list[#list + 1] = { spellID = spellID, name = name, icon = icon }
					end
				end
			end
		end
	end

	table.sort(list, ByName)
	for _, entry in ipairs(list) do
		local key = entry.name:lower()
		if not index[key] then
			index[key] = entry.spellID
		end
	end
	return list, index
end

-- Array of { spellID, name, icon } sorted by name. The returned table is the
-- cache itself: read it, do not mutate it.
function TS.GetActiveSpells()
	if not cache then
		local ok, list, index, skipCache = pcall(Build)
		if not ok then
			return {}
		end
		if skipCache then
			return list
		end
		cache, byName = list, index
	end
	return cache
end

-- spellID for a talent-granted spell name (case-insensitive, exact), or nil.
function TS.FindByName(name)
	if type(name) ~= "string" or name == "" then
		return nil
	end
	TS.GetActiveSpells()
	return byName and byName[name:lower()] or nil
end

function TS.Invalidate()
	cache, byName = nil, nil
end

-- One small event frame, no ticker. Registration is pcall'd per event so a client
-- lacking one of these names cannot take the rest down.
local eventFrame = CreateFrame("Frame")
eventFrame:SetScript("OnEvent", TS.Invalidate)
for _, event in ipairs({
	"TRAIT_CONFIG_UPDATED",
	"ACTIVE_COMBAT_CONFIG_CHANGED",
	"PLAYER_SPECIALIZATION_CHANGED",
	"SPELLS_CHANGED",
	"PLAYER_ENTERING_WORLD",
}) do
	pcall(eventFrame.RegisterEvent, eventFrame, event)
end
TS.eventFrame = eventFrame
