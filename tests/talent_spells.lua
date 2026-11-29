-- tests/talent_spells.lua
-- core/TalentSpells.lua (Wise.TalentSpells) and its two consumers in
-- modules/Actions.lua: the spell picker (Wise:GetSpell) and macro-name
-- resolution (Wise:ResolveMacroData).
--
-- C_ClassTalents / C_Traits / C_Spell / C_SpellBook cannot be replaced from test
-- code, so FIELDS are patched on the existing tables and restored afterwards,
-- even when the body throws.

local TS = Wise.TalentSpells

local NIL = {}
local function check(cond, msg)
	if not cond then
		error(msg, 2)
	end
end

-- Patch tbl fields for the duration of fn (NIL installs nil); always restore.
local function withFields(tbl, fields, fn)
	local saved = {}
	for k, v in pairs(fields) do
		saved[k] = { value = tbl[k] }
		if v == NIL then
			tbl[k] = nil
		else
			tbl[k] = v
		end
	end
	local ok, err = pcall(fn)
	for k, s in pairs(saved) do
		tbl[k] = s.value
	end
	if not ok then
		error(err, 0)
	end
end

-- Make sure the namespace exists (a client without it is the "missing" case).
local function ensureNamespace(name, fn)
	local created = false
	if not _G[name] then
		_G[name] = {}
		created = true
	end
	local ok, err = pcall(fn, _G[name])
	if created then
		_G[name] = nil
	end
	if not ok then
		error(err, 0)
	end
end

-- Install a fake talent tree + spell data. `m` is mutable between calls:
--   m.nodes   [nodeID] = { activeRank, activeEntry = {entryID}, entryIDs = {...} }
--   m.entries [entryID] = definitionID
--   m.defs    [defID] = { spellID, overriddenSpellID }
--   m.spells  [spellID] = { name, icon, passive, known }
-- m.calls.config counts GetActiveConfigID calls.
local function withTree(m, fn)
	m.calls = { config = 0 }
	m.config = m.config or 1
	ensureNamespace("C_ClassTalents", function(ct)
		ensureNamespace("C_Traits", function(traits)
			withFields(ct, {
				GetActiveConfigID = function()
					m.calls.config = m.calls.config + 1
					return m.config
				end,
			}, function()
				withFields(traits, {
					GetConfigInfo = function()
						return { treeIDs = { 100 } }
					end,
					GetTreeNodes = function()
						local ids = {}
						for id in pairs(m.nodes) do
							ids[#ids + 1] = id
						end
						table.sort(ids)
						return ids
					end,
					GetNodeInfo = function(_, nodeID)
						return m.nodes[nodeID]
					end,
					GetEntryInfo = function(_, entryID)
						return m.entries[entryID] and { definitionID = m.entries[entryID] } or nil
					end,
					GetDefinitionInfo = function(defID)
						return m.defs[defID]
					end,
				}, function()
					withFields(C_Spell, {
						GetSpellName = function(id)
							local s = m.spells[id]
							if s then
								return s.name
							end
							return nil
						end,
						GetSpellTexture = function(id)
							local s = m.spells[id]
							return s and s.icon or nil
						end,
						GetSpellDescription = function(id)
							local s = m.spells[id]
							return s and (s.description or "") or ""
						end,
						IsSpellPassive = function(id)
							local s = m.spells[id]
							return s and s.passive or false
						end,
					}, function()
						withFields(C_SpellBook, {
							IsSpellKnown = function()
								return false
							end,
							IsSpellKnownOrOverridesKnown = function()
								return false
							end,
						}, function()
							withFields(_G, {
								IsPlayerSpell = function(id)
									local s = m.spells[id]
									return s and s.known == true or false
								end,
							}, function()
								TS.Invalidate()
								local ok, err = pcall(fn)
								TS.Invalidate()
								if not ok then
									error(err, 0)
								end
							end)
						end)
					end)
				end)
			end)
		end)
	end)
end

-- A small model used by most tests.
local function baseModel()
	return {
		nodes = {
			[1] = { activeRank = 1, entryIDs = { 11 } }, -- plain active talent
			[2] = { activeRank = 1, activeEntry = { entryID = 22 }, entryIDs = { 21, 22 } }, -- choice, picks 22
			[3] = { activeRank = 0, entryIDs = { 31 } }, -- unspent
			[4] = { activeRank = 1, entryIDs = { 41 } }, -- passive
			[5] = { activeRank = 1, entryIDs = { 51 } }, -- not known
			[6] = { activeRank = 1, entryIDs = { 61 } }, -- same spell as node 1
		},
		entries = { [11] = 111, [21] = 121, [22] = 122, [31] = 131, [41] = 141, [51] = 151, [61] = 161 },
		defs = {
			[111] = { spellID = 9001 },
			[121] = { spellID = 9002 },
			[122] = { spellID = 9003 },
			[131] = { spellID = 9004 },
			[141] = { spellID = 9005 },
			[151] = { spellID = 9006 },
			[161] = { spellID = 9001 },
		},
		spells = {
			[9001] = { name = "Zeta Strike", icon = 1001, known = true },
			[9002] = { name = "Choice Left", icon = 1002, known = true },
			[9003] = { name = "Alpha Choice Right", icon = 1003, known = true },
			[9004] = { name = "Unspent Talent", icon = 1004, known = true },
			[9005] = { name = "Passive Talent", icon = 1005, known = true, passive = true },
			[9006] = { name = "Unknown Talent", icon = 1006, known = false },
		},
	}
end

local function idsOf(list)
	local out = {}
	for _, e in ipairs(list) do
		out[#out + 1] = e.spellID
	end
	return out
end

test("TalentSpells: published with an event frame and no ticker API", function()
	check(type(TS) == "table", "Wise.TalentSpells missing")
	check(type(TS.GetActiveSpells) == "function", "GetActiveSpells missing")
	check(type(TS.FindByName) == "function", "FindByName missing")
	check(type(TS.Invalidate) == "function", "Invalidate missing")
	check(TS.eventFrame ~= nil, "eventFrame missing")
end)

test("TalentSpells: walks active nodes, choice node uses activeEntry, sorted by name", function()
	local m = baseModel()
	withTree(m, function()
		local list = TS.GetActiveSpells()
		-- Kept: 9003 (choice pick, "Alpha Choice Right") and 9001 ("Zeta Strike").
		assertEquals(2, #list)
		assertEquals(9003, list[1].spellID)
		assertEquals("Alpha Choice Right", list[1].name)
		assertEquals(1003, list[1].icon)
		assertEquals(9001, list[2].spellID)
	end)
end)

test("TalentSpells: rank-0, passive and unknown spells are skipped; the unchosen choice entry too", function()
	local m = baseModel()
	withTree(m, function()
		local ids = idsOf(TS.GetActiveSpells())
		for _, bad in ipairs({ 9002, 9004, 9005, 9006 }) do
			for _, id in ipairs(ids) do
				check(id ~= bad, "spell " .. bad .. " must not be listed")
			end
		end
	end)
end)

test("TalentSpells: duplicate spellIDs collapse to one entry", function()
	local m = baseModel()
	withTree(m, function()
		local n = 0
		for _, e in ipairs(TS.GetActiveSpells()) do
			if e.spellID == 9001 then
				n = n + 1
			end
		end
		assertEquals(1, n)
	end)
end)

test("TalentSpells: overriddenSpellID is preferred over spellID", function()
	local m = baseModel()
	m.defs[111] = { spellID = 9001, overriddenSpellID = 9010 }
	m.nodes[6] = nil -- the duplicate-granting node would keep 9001 listed
	m.spells[9010] = { name = "Overridden Form", icon = 1010, known = true }
	withTree(m, function()
		local ids = idsOf(TS.GetActiveSpells())
		local has9010, has9001 = false, false
		for _, id in ipairs(ids) do
			has9010 = has9010 or id == 9010
			has9001 = has9001 or id == 9001
		end
		check(has9010, "overriding spell 9010 should be listed")
		check(not has9001, "base spell 9001 should be replaced by its override")
	end)
end)

test("TalentSpells: missing C_Traits API gives an empty list and no error", function()
	local m = baseModel()
	withTree(m, function()
		withFields(C_Traits, { GetNodeInfo = NIL }, function()
			TS.Invalidate()
			local list = TS.GetActiveSpells()
			assertEquals(0, #list)
			assertNil(TS.FindByName("Zeta Strike"))
		end)
		withFields(C_ClassTalents, { GetActiveConfigID = function() return nil end }, function()
			TS.Invalidate()
			assertEquals(0, #TS.GetActiveSpells())
		end)
	end)
end)

test("TalentSpells: a throwing API is contained", function()
	local m = baseModel()
	withTree(m, function()
		withFields(C_Traits, {
			GetEntryInfo = function()
				error("boom")
			end,
		}, function()
			TS.Invalidate()
			local ok, list = pcall(TS.GetActiveSpells)
			check(ok, "GetActiveSpells must not throw")
			assertEquals(0, #list)
		end)
	end)
end)

test("TalentSpells: cache served until Invalidate", function()
	local m = baseModel()
	withTree(m, function()
		TS.GetActiveSpells()
		local after1 = m.calls.config
		TS.GetActiveSpells()
		TS.FindByName("zeta strike")
		assertEquals(after1, m.calls.config)
		-- Change the underlying data: still served from cache.
		m.nodes[2].activeRank = 0
		assertEquals(2, #TS.GetActiveSpells())
		TS.Invalidate()
		assertEquals(1, #TS.GetActiveSpells())
	end)
end)

test("TalentSpells: each invalidating event clears the cache", function()
	local handler = TS.eventFrame:GetScript("OnEvent")
	check(handler, "event frame has no OnEvent handler")
	local m = baseModel()
	withTree(m, function()
		for _, event in ipairs({
			"TRAIT_CONFIG_UPDATED",
			"ACTIVE_COMBAT_CONFIG_CHANGED",
			"PLAYER_SPECIALIZATION_CHANGED",
			"SPELLS_CHANGED",
			"PLAYER_ENTERING_WORLD",
		}) do
			m.nodes[2].activeRank = 1
			TS.Invalidate()
			assertEquals(2, #TS.GetActiveSpells())
			m.nodes[2].activeRank = 0
			handler(TS.eventFrame, event)
			if #TS.GetActiveSpells() ~= 1 then
				error(event .. " did not invalidate the cache", 0)
			end
		end
	end)
end)

test("TalentSpells: FindByName is case-insensitive exact match", function()
	local m = baseModel()
	withTree(m, function()
		assertEquals(9001, TS.FindByName("zeta strike"))
		assertEquals(9001, TS.FindByName("ZETA STRIKE"))
		assertNil(TS.FindByName("Zeta"))
		assertNil(TS.FindByName("Passive Talent"))
		assertNil(TS.FindByName(nil))
		assertNil(TS.FindByName(""))
	end)
end)

test("TalentSpells: picker lists a talent spell the spellbook did not", function()
	local m = baseModel()
	withTree(m, function()
		local savedFilter = Wise.PickerSpellFilter
		withFields(C_SpellBook, {
			GetNumSpellBookSkillLines = function()
				return 0
			end,
		}, function()
			Wise.PickerSpellFilter = "In-Spec"
			local ok, err = pcall(function()
				local spells = Wise:GetSpell(nil)
				local found
				for _, s in ipairs(spells) do
					if s.value == 9001 then
						found = s
					end
				end
				check(found, "talent spell 9001 missing from picker")
				assertEquals("Zeta Strike", found.name)
				assertEquals("spell", found.type)
				assertEquals("class", found.category)
				assertEquals(1001, found.icon)

				-- Text filter is respected (callers pass it lowercased).
				local filtered = Wise:GetSpell("alpha")
				assertEquals(1, #filtered)
				assertEquals(9003, filtered[1].value)
				assertEquals(0, #Wise:GetSpell("nomatchxyz"))

				-- Not duplicated when the spellbook loop already produced the name.
				local again = Wise:GetSpell(nil)
				local n = 0
				for _, s in ipairs(again) do
					if s.name == "Zeta Strike" then
						n = n + 1
					end
				end
				assertEquals(1, n)
			end)
			Wise.PickerSpellFilter = savedFilter
			if not ok then
				error(err, 0)
			end
		end)
	end)
end)

test("TalentSpells: ResolveMacroData resolves a talent spell name the lookup misses", function()
	local m = baseModel()
	withTree(m, function()
		local realInfo = C_Spell.GetSpellInfo
		withFields(C_Spell, {
			GetSpellInfo = function(ref)
				if type(ref) == "number" and m.spells[ref] then
					return { spellID = ref, name = m.spells[ref].name, iconID = m.spells[ref].icon }
				end
				if type(ref) == "string" and ref:lower() == "zeta strike" then
					return nil -- the spellbook-bound name lookup fails
				end
				return realInfo(ref)
			end,
		}, function()
			local t, v, icon = Wise:ResolveMacroData("/cast Zeta Strike")
			assertEquals("spell", t)
			assertEquals(9001, v)
			assertEquals(1001, icon)
			-- Case-insensitive, and a name that is not a talent spell stays unresolved.
			t, v = Wise:ResolveMacroData("/cast zeta STRIKE")
			assertEquals(9001, v)
			t, v = Wise:ResolveMacroData("/cast Passive Talent")
			assertNil(t)
		end)
	end)
end)
