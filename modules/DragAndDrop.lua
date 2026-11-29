local addonName, Wise = ...

-- ============================================================================
-- Cursor helpers (shared by the options panel and the slot configurator)
-- ============================================================================

-- GetCursorInfo for a spell is ("spell", bookSlot, bookType, spellID). The
-- second value is the spellbook POSITION, not the spell, so read the fourth
-- and fall back to a spellbook lookup only when it is missing.
function Wise:SpellIDFromCursor(bookSlot, bookType, spellID)
	if spellID then
		return spellID
	end
	if not bookSlot then
		return nil
	end
	local book = _G.C_SpellBook
	if book and book.GetSpellBookItemInfo then
		local bank = Enum.SpellBookSpellBank.Player
		if bookType == "pet" or bookType == BOOKTYPE_PET or bookType == Enum.SpellBookSpellBank.Pet then
			bank = Enum.SpellBookSpellBank.Pet
		end
		local info = book.GetSpellBookItemInfo(bookSlot, bank)
		return info and info.spellID
	elseif _G.GetSpellInfo then
		return select(7, _G.GetSpellInfo(bookSlot, bookType))
	end
end

-- A dragged item that is a collected toy becomes a "toy" action, so it gets the
-- toy usability check and stays available in dynamic interfaces (an "item"
-- action counts bag copies, and a toy has none).
--
-- Only a strict PlayerHasToy(id) == true counts: never "the toy API returned
-- data", which is how another addon came to file ordinary items as toys on WoW
-- Forever. Forever keeps the plain item path until a dragged toy is checked
-- there in-client.
function Wise:CursorItemActionType(itemID)
	local hasToy = _G.PlayerHasToy
	if itemID and not Wise.IS_FOREVER and type(hasToy) == "function" then
		local ok, owned = pcall(hasToy, itemID)
		if ok and owned == true then
			return "toy"
		end
	end
	return "item"
end

-- The cursor carries an equipment set as a set ID on some clients and as the
-- set's name on others; Wise stores the name (/equipset <name>). Accept both.
function Wise:EquipmentSetNameFromCursor(value)
	if type(value) == "string" then
		return value ~= "" and value or nil
	end
	local sets = _G.C_EquipmentSet
	if type(value) == "number" and sets and sets.GetEquipmentSetInfo then
		local ok, name = pcall(sets.GetEquipmentSetInfo, value)
		if ok and type(name) == "string" and name ~= "" then
			return name
		end
	end
	return nil
end

-- The spells in a spellbook flyout (Teleports, Portals, Hero's Path, ...), in
-- flyout order. Passive spells are skipped. Spells the player has not learned
-- are left out unless includeUnknown is set (hold ALT while dropping), which
-- lets a bar be built ahead of time, e.g. every dungeon teleport.
-- Returns the spell IDs and how many unknown spells were left out.
function Wise:GetFlyoutSpells(flyoutID, includeUnknown)
	local spells, skipped = {}, 0
	local getInfo, getSlot = _G.GetFlyoutInfo, _G.GetFlyoutSlotInfo
	if not flyoutID or type(getInfo) ~= "function" or type(getSlot) ~= "function" then
		return spells, skipped
	end
	local _, _, numSlots = getInfo(flyoutID)
	local isPassive = (_G.C_Spell and _G.C_Spell.IsSpellPassive) or _G.IsSpellPassive
	for slot = 1, tonumber(numSlots) or 0 do
		local spellID, overrideSpellID, isKnown = getSlot(flyoutID, slot)
		local useID = isKnown and (overrideSpellID or spellID) or spellID
		if useID and not (isPassive and isPassive(useID)) then
			if isKnown or includeUnknown then
				spells[#spells + 1] = useID
			else
				skipped = skipped + 1
			end
		end
	end
	return spells, skipped
end

-- Cursor contents that cannot be dropped into this slot of this interface:
-- the integer (imported) slots of the Cooldowns and Utilities interfaces.
local function IsRestrictedDropSlot(groupName, slotIndex)
	return (groupName == "Cooldowns" or groupName == "Utilities")
		and slotIndex ~= nil
		and math.floor(slotIndex) == slotIndex
end

local function SpellExtra(spellID)
	local category, sourceSpecID = Wise:ResolveSpellCategory(spellID)
	return category, sourceSpecID and { sourceSpecID = sourceSpecID } or {}
end

-- ============================================================================
-- Drag and Drop Handler
-- ============================================================================

-- A drop on "Add New Slot": the cursor's action goes into a brand-new slot. A
-- flyout becomes one new slot per spell.
function Wise:OnDragReceiveNewSlot(groupName)
	if WiseDB.settings.enableDragDrop == false then
		return
	end
	local group = WiseDB.groups[groupName]
	if not group or group.isLocked then
		return
	end
	local cursorType, id = GetCursorInfo()
	if not cursorType then
		return
	end
	Wise:MigrateGroupToActions(group)

	if cursorType ~= "flyout" then
		local slot = Wise:GetNextNewSlotIndex(group)
		Wise:OnDragReceive(groupName, slot, true)
		if group.actions[slot] and #group.actions[slot] > 0 then
			Wise.selectedSlot = slot
			Wise.selectedState = nil
			Wise:UpdateOptionsUI()
		end
		return
	end

	local spells = Wise:GetFlyoutSpells(id, IsAltKeyDown())
	local added = 0
	for _, spellID in ipairs(spells) do
		local slot = Wise:GetNextNewSlotIndex(group)
		if IsRestrictedDropSlot(groupName, slot) then
			break
		end
		local category, extra = SpellExtra(spellID)
		Wise:AddAction(groupName, slot, "spell", spellID, category, extra)
		Wise.selectedSlot = slot
		added = added + 1
	end
	if added > 0 then
		Wise.selectedState = nil
		ClearCursor()
		Wise:UpdateGroupDisplay(groupName)
		Wise:UpdateOptionsUI()
	end
end

function Wise:OnDragReceive(groupName, slotIndex, isAppend, stateIndex)
	if WiseDB.settings.enableDragDrop == false then
		return
	end
	-- NOTE: `type` shadows the Lua built-in for the rest of this function, so never
	-- call type() below this line — use the hoisted `luaType` alias instead.
	local luaType = _G.type
	local type, id, subType, param4 = GetCursorInfo()

	if WiseDB.groups[groupName] and WiseDB.groups[groupName].isLocked then
		return
	end

	if IsRestrictedDropSlot(groupName, slotIndex) then
		return -- Prevent dropping onto integer/default slots for these groups
	end

	-- Helper: route to append, replace-state, or replace-slot.
	-- A drop on the slot body (no stateIndex, not isAppend) used to nuke every
	-- existing state. That's destructive without confirmation, so when the
	-- slot already has states we append instead — only an empty slot gets the
	-- single-action replace path.
	local function applyAction(actionType, actionValue, category, extra)
		if isAppend then
			Wise:AddAction(groupName, slotIndex, actionType, actionValue, category, extra)
			Wise:UpdateGroupDisplay(groupName)
			Wise:UpdateOptionsUI()
		elseif stateIndex then
			Wise:ReplaceStateAction(groupName, slotIndex, stateIndex, actionType, actionValue, category, extra)
		else
			local group = WiseDB.groups[groupName]
			local existing = group and group.actions and group.actions[slotIndex]
			if luaType(existing) == "table" and #existing > 0 then
				Wise:AddAction(groupName, slotIndex, actionType, actionValue, category, extra)
				Wise:UpdateGroupDisplay(groupName)
				Wise:UpdateOptionsUI()
			else
				Wise:ReplaceSlotAction(groupName, slotIndex, actionType, actionValue, category, extra)
			end
		end
	end

	if type == "spell" then
		local finalSpellID = Wise:SpellIDFromCursor(id, subType, param4)
		if finalSpellID then
			-- Categorize the spell by scanning the spellbook for its skill line
			local category, extra = SpellExtra(finalSpellID)
			-- WoW Forever: a lower rank dragged from the book stays on that rank.
			extra.rank = Wise.CastRefs and Wise.CastRefs.GetRankPin(finalSpellID) or nil
			applyAction("spell", finalSpellID, category, extra)
			ClearCursor()
		end
	elseif type == "flyout" then
		-- Every spell of the flyout joins this slot as an extra action; drop on
		-- "Add New Slot" instead for one slot per spell.
		local spells = Wise:GetFlyoutSpells(id, IsAltKeyDown())
		for _, spellID in ipairs(spells) do
			local category, extra = SpellExtra(spellID)
			applyAction("spell", spellID, category, extra)
		end
		if #spells > 0 then
			ClearCursor()
		end
	elseif type == "item" then
		applyAction(Wise:CursorItemActionType(id), id)
		ClearCursor()
	elseif type == "macro" then
		local name = GetMacroInfo(id)
		if name then
			applyAction("macro", name)
			ClearCursor()
		end
	elseif type == "mount" then
		applyAction("mount", id)
		ClearCursor()
	elseif type == "battlepet" then
		applyAction("battlepet", id)
		ClearCursor()
	elseif type == "equipmentset" then
		local name = Wise:EquipmentSetNameFromCursor(id)
		if name then
			applyAction("equipmentset", name)
			ClearCursor()
		end
	end
end

-- ============================================================================
-- Drag and Drop Highlighting
-- ============================================================================

function Wise:StartDragHighlight()
	-- Only if not in combat (secure frames cannot be modified in combat)
	if InCombatLockdown() then
		return
	end
	if WiseDB.settings.enableDragDrop == false then
		return
	end

	Wise.isDragging = true

	for groupName, f in pairs(Wise.frames) do
		if f:IsShown() and f.buttons then
			for _, btn in ipairs(f.buttons) do
				if btn:IsShown() and not (WiseDB.groups[groupName] and WiseDB.groups[groupName].isLocked) then
					local skipHighlight = false
					if (groupName == "Cooldowns" or groupName == "Utilities") and btn.slot then
						if math.floor(btn.slot) == btn.slot then
							skipHighlight = true
						end
					end
					if not skipHighlight then
						if WiseDB.groups[groupName] and WiseDB.groups[groupName].type == "list" and btn.icon then
							Wise:ShowOverlayGlow(btn, btn.icon)
						else
							Wise:ShowOverlayGlow(btn)
						end
					end
				end
			end
		end
	end

	-- Options Interface Highlight
	if
		Wise.OptionsFrame
		and Wise.OptionsFrame:IsShown()
		and Wise.OptionsFrame.Middle
		and Wise.OptionsFrame.Middle.Content
		and Wise.OptionsFrame.Middle.Content.slots
	then
		local isRestrictedGroup = (Wise.selectedGroup == "Cooldowns" or Wise.selectedGroup == "Utilities")
		for _, slot in ipairs(Wise.OptionsFrame.Middle.Content.slots) do
			if slot:IsShown() then
				local isRestrictedSlot = isRestrictedGroup and slot.slotID and (math.floor(slot.slotID) == slot.slotID)

				if not isRestrictedSlot then
					if slot.ActionButtons then
						for _, btn in ipairs(slot.ActionButtons) do
							if btn:IsShown() then
								Wise:ShowOverlayGlow(btn)
							end
						end
					end
					if slot.AddStateBtn and slot.AddStateBtn:IsShown() then
						Wise:ShowOverlayGlow(slot.AddStateBtn)
					end
				end
			end
		end
	end
end

function Wise:StopDragHighlight()
	Wise.isDragging = false

	-- Clear glows from all buttons
	-- Note: This might clear legitimate proc glows too!
	-- We should perhaps only clear if we instigated it, or just refresh usability after drop.

	for groupName, f in pairs(Wise.frames) do
		if f.buttons then
			for _, btn in ipairs(f.buttons) do
				-- Check if this button actually has a proc? If so, don't hide.
				-- For simplicity, hide all, then trigger usability update to restore procs.
				Wise:HideOverlayGlow(btn)
			end
		end
	end

	-- Options Interface Highlight Removal
	if
		Wise.OptionsFrame
		and Wise.OptionsFrame:IsShown()
		and Wise.OptionsFrame.Middle
		and Wise.OptionsFrame.Middle.Content
		and Wise.OptionsFrame.Middle.Content.slots
	then
		for _, slot in ipairs(Wise.OptionsFrame.Middle.Content.slots) do
			if slot:IsShown() then
				-- Restore selected color or default
				if Wise.selectedSlot == slot.slotID then
					slot:SetBackdropBorderColor(1, 0.8, 0, 1) -- Gold Selected
				else
					slot:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
				end

				if slot.ActionButtons then
					for _, btn in ipairs(slot.ActionButtons) do
						if btn:IsShown() then
							Wise:HideOverlayGlow(btn)
						end
					end
				end
				if slot.AddStateBtn and slot.AddStateBtn:IsShown() then
					Wise:HideOverlayGlow(slot.AddStateBtn)
				end
			end
		end
	end

	-- Restore legitimate proc glows
	C_Timer.After(0.1, function()
		Wise:UpdateAllUsability()
	end)
end

-- Record that a Wise button was just pressed. Any cursor change immediately
-- following is attributed to that button's own action (e.g. a spell-targeting
-- macro picking an item up) rather than to the user starting a drag.
function Wise:NoteButtonAction()
	Wise._lastButtonActionAt = GetTime()
end

-- Drag Tracker Frame
local dragTracker = CreateFrame("Frame")
dragTracker:RegisterEvent("CURSOR_CHANGED")
dragTracker:SetScript("OnEvent", function(self, event)
	if InCombatLockdown() then
		return
	end

	local cursorType = GetCursorInfo()
	if cursorType then
		-- Distinguish a genuine user drag from a cursor our OWN button action
		-- loaded. Spell-targeting macros ("/cast Disenchant" + "/use <bag>
		-- <slot>") pick the item up as part of casting; treating that as a drag
		-- makes the next press drop the item into the bar.
		--
		-- Wise:NoteButtonAction() stamps a timestamp on every Wise button press,
		-- so a CURSOR_CHANGED landing in that window is attributed to our own
		-- action rather than to the user.
		local lastAction = Wise._lastButtonActionAt or 0
		local selfInflicted = (GetTime() - lastAction) < 0.5
		Wise.userDragActive = not selfInflicted

		-- Cursor has something tracked
		Wise:StartDragHighlight()
	else
		Wise.userDragActive = false
		Wise:StopDragHighlight()
	end
end)
