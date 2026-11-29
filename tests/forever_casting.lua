-- Tests for the WoW Forever casting rules and panels:
--   * spell rank pins: Wise.CastRefs.GetRankPin / WithRank, and the cast name
--     GetSecureAttributes builds for a pinned spell (core/CastRefs.lua, core/GUI.lua)
--   * a Druid's mount button leaving a shapeshift form first
--   * the Legacy panel and the Forever Menu Bar defaults
--
-- Wise.IS_FOREVER is a plain field read at call time, so tests flip it. API
-- fields are swapped on their existing tables and restored afterwards.

local CR = Wise.CastRefs
local SPELL_ID, SPELL_NAME = 990821, "Wise Rank Test Bolt"
local MOUNT_ID, MOUNT_SPELL, MOUNT_NAME = 990822, 990823, "Wise Test Steed"

local NIL = {}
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

local function check(cond, msg)
	if not cond then
		error(msg, 2)
	end
end

-- A spellbook where SPELL_ID sits in slot 7 and is (or is not) a lower rank.
local function withRankedBook(isLow, subtext, bookSubName, fn, seen)
	withFields(C_SpellBook, {
		FindSpellBookSlotForSpell = function(id, includeHidden)
			if seen then
				seen.includeHidden = includeHidden
			end
			if id == SPELL_ID then
				return 7, Enum.SpellBookSpellBank.Player
			end
		end,
		IsSpellBookItemLowRank = function(slot)
			return slot == 7 and isLow
		end,
		GetSpellBookItemInfo = function(slot)
			if slot == 7 then
				return { spellID = SPELL_ID, name = SPELL_NAME, subName = bookSubName }
			end
		end,
	}, function()
		withFields(C_Spell, {
			GetSpellSubtext = function(id)
				if id == SPELL_ID then
					return subtext
				end
			end,
		}, fn)
	end)
end

-- ─── Rank pins ───────────────────────────────────────────────────────

test("CastRefs: a lower rank pins its subtext; the top rank pins nothing", function()
	local seen = {}
	withRankedBook(true, "Rank 3", nil, function()
		assertEquals("Rank 3", CR.GetRankPin(SPELL_ID))
	end, seen)
	assertEquals(true, seen.includeHidden)
	withRankedBook(false, "Rank 5", nil, function()
		assertNil(CR.GetRankPin(SPELL_ID))
	end)
	withRankedBook(true, "Rank 3", nil, function()
		assertNil(CR.GetRankPin(990999)) -- not in the book
		assertNil(CR.GetRankPin(nil))
	end)
end)

test("CastRefs: localized subtext and the spellbook fallback", function()
	withRankedBook(true, "Rang 2", nil, function()
		assertEquals("Rang 2", CR.GetRankPin(SPELL_ID))
	end)
	-- No spell subtext: read the spellbook item's subName instead.
	withRankedBook(true, nil, "Rank 4", function()
		assertEquals("Rank 4", CR.GetRankPin(SPELL_ID))
	end)
	-- A subtext with no number is not a rank.
	withRankedBook(true, "Passive", nil, function()
		assertNil(CR.GetRankPin(SPELL_ID))
	end)
end)

test("CastRefs: no rank API (retail) means no pin", function()
	withFields(C_SpellBook, { IsSpellBookItemLowRank = NIL }, function()
		assertNil(CR.GetRankPin(SPELL_ID))
	end)
end)

test("CastRefs: WithRank qualifies once", function()
	assertEquals("Fireball(Rank 3)", CR.WithRank("Fireball", "Rank 3"))
	assertEquals("Fireball", CR.WithRank("Fireball", nil))
	assertEquals("Fireball", CR.WithRank("Fireball", ""))
	assertEquals("Whirling Surge(Skyriding)", CR.WithRank("Whirling Surge(Skyriding)", "Rank 3"))
end)

local function withTestSpell(fn)
	local realInfo = C_Spell.GetSpellInfo
	withFields(C_Spell, {
		GetSpellInfo = function(ref)
			if ref == SPELL_ID or ref == SPELL_NAME then
				return { spellID = SPELL_ID, name = SPELL_NAME, iconID = 136243 }
			end
			if ref == MOUNT_SPELL then
				return { spellID = MOUNT_SPELL, name = MOUNT_NAME, iconID = 132261 }
			end
			return realInfo(ref)
		end,
	}, fn)
end

test("GetSecureAttributes: a pinned rank is cast as Name(Rank N)", function()
	withTestSpell(function()
		local action = { type = "spell", value = SPELL_ID, rank = "Rank 3" }
		local sType, sAttr, sValue = Wise:GetSecureAttributes(action, "[nocombat]")
		assertEquals("macro", sType)
		assertEquals("macrotext", sAttr)
		assertEquals("/cast [nocombat] " .. SPELL_NAME .. "(Rank 3)", sValue)

		sType, sAttr, sValue = Wise:GetSecureAttributes(action, "")
		assertEquals("spell", sType)
		assertEquals(SPELL_NAME .. "(Rank 3)", sValue)

		-- No pin: the bare name, which casts the top rank.
		local _, _, plain = Wise:GetSecureAttributes({ type = "spell", value = SPELL_ID }, "")
		assertEquals(SPELL_NAME, plain)
	end)
end)

-- ─── Mounting while shapeshifted ─────────────────────────────────────

local function withMountAs(isForever, classToken, fn)
	withFields(Wise, { IS_FOREVER = isForever }, function()
		withFields(_G, {
			UnitClassBase = function()
				return classToken, 0
			end,
		}, function()
			withFields(C_MountJournal, {
				GetMountInfoByID = function(id)
					if id == MOUNT_ID then
						return MOUNT_NAME, MOUNT_SPELL
					end
				end,
			}, function()
				withTestSpell(fn)
			end)
		end)
	end)
end

test("CastRefs: only a Forever Druid gets a cancel line", function()
	withMountAs(false, "DRUID", function()
		assertNil(CR.MountFormCancelLine(nil))
	end)
	withMountAs(true, "WARRIOR", function()
		assertNil(CR.MountFormCancelLine(nil))
	end)
	withMountAs(true, "DRUID", function()
		assertEquals("/cancelform [form]", CR.MountFormCancelLine(nil))
		assertEquals("/cancelform [form]", CR.MountFormCancelLine(""))
		assertEquals("/cancelform [form,nocombat]", CR.MountFormCancelLine("[nocombat]"))
		assertEquals("/cancelform [form,nocombat][form,mod:shift]", CR.MountFormCancelLine("[nocombat][mod:shift]"))
		assertEquals("/cancelform [form]", CR.MountFormCancelLine("[]"))
	end)
end)

test("GetSecureAttributes: a Forever Druid's mount leaves the form first", function()
	withMountAs(true, "DRUID", function()
		local sType, sAttr, sValue = Wise:GetSecureAttributes({ type = "mount", value = MOUNT_ID }, "")
		assertEquals("macro", sType)
		assertEquals("macrotext", sAttr)
		assertEquals("/cancelform [form]\n/cast " .. MOUNT_NAME, sValue)

		sType, sAttr, sValue = Wise:GetSecureAttributes({ type = "mount", value = MOUNT_ID }, "[nocombat]")
		assertEquals("/cancelform [form,nocombat]\n/cast [nocombat] " .. MOUNT_NAME, sValue)
	end)
end)

test("GetSecureAttributes: other classes and retail keep the plain mount button", function()
	withMountAs(true, "WARRIOR", function()
		local sType, sAttr, sValue = Wise:GetSecureAttributes({ type = "mount", value = MOUNT_ID }, "")
		assertEquals("spell", sType)
		assertEquals(MOUNT_SPELL, sValue)
	end)
	withMountAs(false, "DRUID", function()
		local sType, _, sValue = Wise:GetSecureAttributes({ type = "mount", value = MOUNT_ID }, "")
		assertEquals("spell", sType)
		assertEquals(MOUNT_SPELL, sValue)
	end)
end)

test("CastRefs: a cancel that would not fit the macrotext limit is dropped", function()
	withMountAs(true, "DRUID", function()
		local longCast = "/cast [nocombat] " .. string.rep("x", 240)
		local sType, sAttr, sValue = CR.WithMountFormCancel("macro", "macrotext", longCast, "[nocombat]", MOUNT_NAME)
		assertEquals("macro", sType)
		assertEquals(longCast, sValue)
		check(#sValue <= 255 or sValue == longCast, "the summon line must survive")
	end)
end)

-- ─── Legacy panel and Menu Bar ───────────────────────────────────────

local function hasPanel(items, value)
	for _, item in ipairs(items) do
		if item.value == value then
			return true
		end
	end
	return false
end

test("Panels: Legacy is offered on Forever only", function()
	withFields(Wise, { IS_FOREVER = true }, function()
		check(hasPanel(Wise:GetUIpanel(nil), "legacy"), "Forever picker should offer Legacy")
	end)
	withFields(Wise, { IS_FOREVER = false }, function()
		check(not hasPanel(Wise:GetUIpanel(nil), "legacy"), "retail picker must not offer Legacy")
	end)
end)

test("Panels: the Legacy button opens the legacy system", function()
	if _G.LegacyMicroButton then
		return -- a real micro button would be clicked instead; nothing to check here
	end
	local sType, sAttr, sValue = Wise:GetSecureAttributes({ type = "uipanel", value = "legacy" }, "")
	assertEquals("macro", sType)
	assertEquals("macrotext", sAttr)
	check(type(sValue) == "string" and sValue:find("ToggleLegacySystemUI", 1, true), "got " .. tostring(sValue))
	assertEquals("Legacy", Wise:GetActionName("uipanel", "legacy"))
end)

local function seededPanels(isForever)
	local panels = {}
	withFields(Wise, { IS_FOREVER = isForever }, function()
		local group = { actions = {} }
		Wise:SeedMenuBar(group)
		for _, states in pairs(group.actions) do
			for _, action in ipairs(states) do
				panels[action.value] = true
			end
		end
	end)
	return panels
end

test("Menu Bar: Forever also seeds Spellbook and Legacy", function()
	local forever = seededPanels(true)
	check(forever.spellbook and forever.legacy, "Forever bar should hold spellbook and legacy")
	check(forever.character and forever.menu, "Forever bar keeps the shared defaults")
	local retail = seededPanels(false)
	check(not retail.spellbook and not retail.legacy, "retail bar must not gain them")
end)
