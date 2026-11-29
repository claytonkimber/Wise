-- Tests for drag-and-drop sources (modules/DragAndDrop.lua, and the slot
-- configurator's Wise:CursorToActionData in modules/SlotConfigurator.lua):
--   * a spell's ID comes from GetCursorInfo's 4th value, not its spellbook slot
--   * a collected toy dropped as an item becomes a toy action (retail only)
--   * an equipment set arrives as an ID or a name; Wise stores the name
--   * a spellbook flyout drops as its spells (ALT includes unlearned ones)
--   * "Add New Slot" accepts drops and makes new slots
--
-- The cursor and every API are stubbed on _G / existing tables and restored
-- afterwards, even when a body fails. UI refreshes are stubbed out.

local GROUP = "__DropSourcesTest"
local FLYOUT_ID = 990830
local TOY_ID, ITEM_ID = 990831, 990832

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

-- Flyout: 111 known, 222 known with override 333, 444 unlearned, 555 passive.
local FLYOUT_SLOTS = {
	{ 111, nil, true },
	{ 222, 333, true },
	{ 444, nil, false },
	{ 555, nil, true },
}

local function withFlyout(fn)
	withFields(_G, {
		GetFlyoutInfo = function(id)
			if id == FLYOUT_ID then
				return "Wise Test Flyout", "", #FLYOUT_SLOTS, true
			end
			return nil, nil, 0, false
		end,
		GetFlyoutSlotInfo = function(id, slot)
			local s = id == FLYOUT_ID and FLYOUT_SLOTS[slot]
			if s then
				return s[1], s[2], s[3]
			end
		end,
	}, function()
		withFields(C_Spell, {
			IsSpellPassive = function(spellID)
				return spellID == 555
			end,
		}, fn)
	end)
end

-- A scratch interface, the cursor holding (cursorType, ...), ALT held or not,
-- and no UI refreshes. Slot 1 already holds an action unless emptyFirst.
local unpackArgs = unpack or table.unpack

local function withDropEnv(cursor, altDown, emptyFirst, fn)
	local saved = WiseDB.groups[GROUP]
	local savedSlot, savedState = Wise.selectedSlot, Wise.selectedState
	WiseDB.groups[GROUP] = {
		actions = emptyFirst and { [1] = {} } or { [1] = { { type = "spell", value = 6603, category = "global" } } },
	}
	local cleared = false
	local ok, err = pcall(function()
		withFields(_G, {
			GetCursorInfo = function()
				if cursor and not cleared then
					return unpackArgs(cursor)
				end
			end,
			ClearCursor = function()
				cleared = true
			end,
			IsAltKeyDown = function()
				return altDown
			end,
		}, function()
			withFields(Wise, {
				UpdateGroupDisplay = function() end,
				UpdateOptionsUI = function() end,
				ResolveSpellCategory = function()
					return "global", nil
				end,
			}, function()
				withFlyout(function()
					fn(WiseDB.groups[GROUP], function()
						return cleared
					end)
				end)
			end)
		end)
	end)
	WiseDB.groups[GROUP] = saved
	Wise.selectedSlot, Wise.selectedState = savedSlot, savedState
	if not ok then
		error(err, 0)
	end
end

local function slotValue(group, slot, state)
	local states = group.actions[slot]
	local action = states and states[state or 1]
	return action and action.value
end

-- ─── Cursor helpers ──────────────────────────────────────────────────

test("Drop: a spell's ID is the cursor's 4th value, not its book slot", function()
	assertEquals(90001, Wise:SpellIDFromCursor(7, "spell", 90001))
	withFields(C_SpellBook, {
		GetSpellBookItemInfo = function(slot)
			if slot == 7 then
				return { spellID = 90002 }
			end
		end,
	}, function()
		assertEquals(90002, Wise:SpellIDFromCursor(7, "spell", nil))
	end)
	assertNil(Wise:SpellIDFromCursor(nil, nil, nil))
end)

test("Drop: only a collected toy becomes a toy, and never on Forever", function()
	local owned = { [TOY_ID] = true, [ITEM_ID] = false }
	withFields(_G, {
		PlayerHasToy = function(id)
			return owned[id]
		end,
	}, function()
		withFields(Wise, { IS_FOREVER = false }, function()
			assertEquals("toy", Wise:CursorItemActionType(TOY_ID))
			assertEquals("item", Wise:CursorItemActionType(ITEM_ID))
			assertEquals("item", Wise:CursorItemActionType(990833)) -- unknown: nil
		end)
		withFields(Wise, { IS_FOREVER = true }, function()
			assertEquals("item", Wise:CursorItemActionType(TOY_ID))
		end)
	end)
	-- A truthy non-true answer is not "owned".
	withFields(_G, {
		PlayerHasToy = function()
			return 1
		end,
	}, function()
		withFields(Wise, { IS_FOREVER = false }, function()
			assertEquals("item", Wise:CursorItemActionType(TOY_ID))
		end)
	end)
end)

test("Drop: an equipment set by ID or by name stores the name", function()
	withFields(C_EquipmentSet, {
		GetEquipmentSetInfo = function(id)
			if id == 3 then
				return "PvP Gear", 132627, 3
			end
		end,
	}, function()
		assertEquals("PvP Gear", Wise:EquipmentSetNameFromCursor(3))
		assertEquals("Raid Gear", Wise:EquipmentSetNameFromCursor("Raid Gear"))
		assertNil(Wise:EquipmentSetNameFromCursor(4))
		assertNil(Wise:EquipmentSetNameFromCursor(""))
		assertNil(Wise:EquipmentSetNameFromCursor(nil))
	end)
end)

test("Drop: a flyout yields its learned, non-passive spells in order", function()
	withFlyout(function()
		local spells, skipped = Wise:GetFlyoutSpells(FLYOUT_ID, false)
		assertEquals(2, #spells)
		assertEquals(111, spells[1])
		assertEquals(333, spells[2]) -- the override, not the base 222
		assertEquals(1, skipped)

		spells, skipped = Wise:GetFlyoutSpells(FLYOUT_ID, true)
		assertEquals(3, #spells)
		assertEquals(444, spells[3])
		assertEquals(0, skipped)

		assertEquals(0, #Wise:GetFlyoutSpells(nil, true))
	end)
end)

-- ─── "Add New Slot" ──────────────────────────────────────────────────

test("New slot: a dropped spell becomes the next slot", function()
	withDropEnv({ "spell", 7, "spell", 90001 }, false, false, function(group, wasCleared)
		Wise:OnDragReceiveNewSlot(GROUP)
		assertEquals(90001, slotValue(group, 2))
		assertEquals(2, Wise.selectedSlot)
		check(wasCleared(), "the cursor should be cleared")
	end)
end)

test("New slot: a flyout becomes one slot per learned spell; ALT adds the rest", function()
	withDropEnv({ "flyout", FLYOUT_ID }, false, false, function(group)
		Wise:OnDragReceiveNewSlot(GROUP)
		assertEquals(111, slotValue(group, 2))
		assertEquals(333, slotValue(group, 3))
		assertNil(group.actions[4])
		assertEquals(3, Wise.selectedSlot)
	end)
	withDropEnv({ "flyout", FLYOUT_ID }, true, false, function(group)
		Wise:OnDragReceiveNewSlot(GROUP)
		assertEquals(444, slotValue(group, 4))
	end)
end)

test("New slot: an unsupported cursor or a locked interface adds nothing", function()
	withDropEnv({ "money", 100 }, false, false, function(group, wasCleared)
		Wise:OnDragReceiveNewSlot(GROUP)
		assertNil(group.actions[2])
		check(not wasCleared(), "an unsupported cursor must be left alone")
	end)
	withDropEnv({ "spell", 7, "spell", 90001 }, false, false, function(group)
		group.isLocked = true
		Wise:OnDragReceiveNewSlot(GROUP)
		assertNil(group.actions[2])
	end)
end)

test("New slot: a lower rank dragged from the book keeps its rank", function()
	withDropEnv({ "spell", 7, "spell", 90001 }, false, false, function(group)
		withFields(Wise.CastRefs, {
			GetRankPin = function(id)
				return id == 90001 and "Rank 2" or nil
			end,
		}, function()
			Wise:OnDragReceiveNewSlot(GROUP)
		end)
		assertEquals("Rank 2", group.actions[2][1].rank)
	end)
end)

test("Slot drop: a flyout on an empty slot fills it with every spell", function()
	withDropEnv({ "flyout", FLYOUT_ID }, false, true, function(group)
		Wise:OnDragReceive(GROUP, 1, false)
		assertEquals(111, slotValue(group, 1, 1))
		assertEquals(333, slotValue(group, 1, 2))
		assertNil(group.actions[2])
	end)
end)

-- ─── Slot configurator ───────────────────────────────────────────────

test("Configurator: cursor contents map to the right action records", function()
	withFields(_G, {
		PlayerHasToy = function(id)
			return id == TOY_ID
		end,
	}, function()
		withFields(Wise, { IS_FOREVER = false }, function()
			withFields(C_EquipmentSet, {
				GetEquipmentSetInfo = function(id)
					return id == 3 and "PvP Gear" or nil
				end,
			}, function()
				local spell = Wise:CursorToActionData("spell", 7, "spell", 90001)
				assertEquals("spell", spell.type)
				assertEquals(90001, spell.value)

				assertEquals("toy", Wise:CursorToActionData("item", TOY_ID).type)
				assertEquals("item", Wise:CursorToActionData("item", ITEM_ID).type)

				local pet = Wise:CursorToActionData("battlepet", "BattlePet-0-000000000001")
				assertEquals("battlepet", pet.type)

				local set = Wise:CursorToActionData("equipmentset", 3)
				assertEquals("equipmentset", set.type)
				assertEquals("PvP Gear", set.value)
				assertNil(Wise:CursorToActionData("equipmentset", 99))
			end)
		end)
	end)
end)
