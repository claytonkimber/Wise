-- Actions.lua
local addonName, addon = ...
Wise = addon

local _G = _G
local pairs = pairs
local ipairs = ipairs
local type = type
local tostring = tostring
local tonumber = tonumber
local string = string
local table = table
-- WoW APIs
local C_Spell = C_Spell
local C_Item = C_Item
local C_MountJournal = C_MountJournal
local C_PetJournal = C_PetJournal
local C_ToyBox = C_ToyBox
local C_Container = C_Container
local C_SpellBook = C_SpellBook
local C_EquipmentSet = C_EquipmentSet
local GetRecipeInfo = GetRecipeInfo
local GetInventoryItemID = GetInventoryItemID
local GameTooltip = GameTooltip

-- API Compatibility
local GetSpellBaseCooldown = (C_Spell and C_Spell.GetSpellBaseCooldown) or GetSpellBaseCooldown
local GetItemSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell
local GetFlyoutInfo = GetFlyoutInfo
local GetFlyoutSlotInfo = GetFlyoutSlotInfo
-- Namespaced, never the bare globals: those are retail deprecation shims,
-- absent on WoW Forever (see core/Client.lua).
local GetSpecialization = C_SpecializationInfo and C_SpecializationInfo.GetSpecialization
local GetSpecializationInfo = C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo
local GetItemCount = C_Item and C_Item.GetItemCount

local function IsSpellPassive(spellId)
	if not spellId then
		return false
	end
	if C_Spell.IsSpellPassive(spellId) then
		return true
	end
	-- Check resolved override (e.g. Efflorescence overridden by Lifetreading)
	if Wise and Wise.GetOverrideSpellID then
		local overrideId = Wise:GetOverrideSpellID(spellId)
		if overrideId and overrideId ~= spellId and C_Spell.IsSpellPassive(overrideId) then
			return true
		end
	end
	local name = C_Spell.GetSpellName(spellId)
	if name then
		local lowerName = string.lower(name)
		if lowerName == "lifetreading" then
			return true
		end
	end
	return false
end

-- ═══════════════════════════════════════════════════════════════
-- Drag-to-Reorder Infrastructure
-- ═══════════════════════════════════════════════════════════════

local DRAG_THRESHOLD = 8 -- pixels of movement before drag activates

-- Forward declarations (defined after helpers)
local FinalizeSlotReorder
local FinalizeStateReorder
local CleanupDrag
local ReorderDrag_OnUpdate

local reorderDrag = {
	active = false, -- true once drag threshold is met
	pending = false, -- true between mousedown and threshold
	dragType = nil, -- "slot" or "state"
	sourceSlotID = nil, -- the data key in group.actions
	sourceVisualIdx = nil, -- 1-based visual index of source slot
	sourceStateIdx = nil, -- for state drag: index within states array
	targetVisualIdx = nil, -- computed during drag
	targetStateIdx = nil, -- computed during drag (state)
	container = nil,
	sourceFrame = nil, -- the frame that was mousedown'd
	startX = nil, -- cursor position at mousedown
	startY = nil,
}

local function GetOrCreateInsertIndicator(container)
	if container.slotInsertIndicator then
		return container.slotInsertIndicator
	end
	local ind = container:CreateTexture(nil, "OVERLAY")
	ind:SetColorTexture(0, 0.8, 1, 0.9)
	ind:SetSize(260, 3)
	ind:Hide()
	container.slotInsertIndicator = ind
	return ind
end

local function GetOrCreateStateInsertIndicator(slotFrame)
	if slotFrame.stateInsertIndicator then
		return slotFrame.stateInsertIndicator
	end
	local ind = slotFrame:CreateTexture(nil, "OVERLAY")
	ind:SetColorTexture(1, 0.8, 0, 0.9)
	ind:SetSize(240, 2)
	ind:Hide()
	slotFrame.stateInsertIndicator = ind
	return ind
end

-- Floating ghost frame that follows cursor during drag
local dragGhost = nil
local function GetOrCreateDragGhost()
	if dragGhost then
		return dragGhost
	end
	dragGhost = CreateFrame("Frame", "WiseDragGhost", UIParent, "BackdropTemplate")
	dragGhost:SetFrameStrata("TOOLTIP")
	dragGhost:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true,
		tileSize = 16,
		edgeSize = 10,
		insets = { left = 2, right = 2, top = 2, bottom = 2 },
	})
	dragGhost:SetBackdropColor(0.15, 0.15, 0.15, 0.85)
	dragGhost:SetBackdropBorderColor(0, 0.8, 1, 1)
	dragGhost:EnableMouse(false)
	dragGhost:Hide()

	dragGhost.icon = dragGhost:CreateTexture(nil, "ARTWORK")
	dragGhost.icon:SetSize(24, 24)
	dragGhost.icon:SetPoint("LEFT", 4, 0)

	dragGhost.label = dragGhost:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	dragGhost.label:SetPoint("LEFT", dragGhost.icon, "RIGHT", 4, 0)
	dragGhost.label:SetPoint("RIGHT", -4, 0)
	dragGhost.label:SetJustifyH("LEFT")

	return dragGhost
end

local function ShowDragGhost(sourceFrame, dragType)
	local ghost = GetOrCreateDragGhost()

	if dragType == "slot" then
		-- Show "Slot N" with border color
		ghost:SetSize(160, 28)
		ghost:SetBackdropBorderColor(0, 0.8, 1, 1)
		ghost.icon:Hide()
		ghost.label:ClearAllPoints()
		ghost.label:SetPoint("CENTER")
		ghost.label:SetText(sourceFrame.Header and sourceFrame.Header:GetText() or "Slot")
	elseif dragType == "state" then
		-- Show icon + name from the action button
		ghost:SetSize(180, 30)
		ghost:SetBackdropBorderColor(1, 0.8, 0, 1)
		if sourceFrame.icon and sourceFrame.icon:GetTexture() then
			ghost.icon:SetTexture(sourceFrame.icon:GetTexture())
			ghost.icon:Show()
			ghost.label:ClearAllPoints()
			ghost.label:SetPoint("LEFT", ghost.icon, "RIGHT", 4, 0)
			ghost.label:SetPoint("RIGHT", -4, 0)
		else
			ghost.icon:Hide()
			ghost.label:ClearAllPoints()
			ghost.label:SetPoint("CENTER")
		end
		ghost.label:SetText(sourceFrame.label and sourceFrame.label:GetText() or "State")
	end

	ghost:Show()
end

local function UpdateDragGhostPosition(cx, cy)
	if not dragGhost or not dragGhost:IsShown() then
		return
	end
	dragGhost:ClearAllPoints()
	dragGhost:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx + 20, cy - 10)
end

CleanupDrag = function(container)
	if not container then
		container = reorderDrag.container
	end
	-- Hide slot indicator
	if container and container.slotInsertIndicator then
		container.slotInsertIndicator:Hide()
	end
	-- Hide state indicators and restore alpha on all slots
	if container and container.slots then
		for _, slot in ipairs(container.slots) do
			if slot:IsShown() then
				slot:SetAlpha(1)
				if slot.stateInsertIndicator then
					slot.stateInsertIndicator:Hide()
				end
				for _, ab in ipairs(slot.ActionButtons) do
					if ab:IsShown() then
						ab:SetAlpha(1)
					end
				end
			end
		end
	end
	-- Hide drag ghost
	if dragGhost then
		dragGhost:Hide()
	end
	-- Stop OnUpdate
	if container then
		container:SetScript("OnUpdate", nil)
	end
	-- Reset state
	reorderDrag.active = false
	reorderDrag.pending = false
	reorderDrag.dragType = nil
	reorderDrag.sourceSlotID = nil
	reorderDrag.sourceVisualIdx = nil
	reorderDrag.sourceStateIdx = nil
	reorderDrag.targetVisualIdx = nil
	reorderDrag.targetStateIdx = nil
	reorderDrag.container = nil
	reorderDrag.sourceFrame = nil
	reorderDrag.startX = nil
	reorderDrag.startY = nil
end

local function UpdateSlotInsertIndicator(container, cursorY)
	local ind = GetOrCreateInsertIndicator(container)
	local slots = container.slots
	local bestIdx = nil
	local anchorSlot = nil
	local anchorPoint = nil -- "TOP" = place at top of anchorSlot, "BOTTOM" = place at bottom

	-- Collect visible slots in order
	local visibleSlots = {}
	for _, slot in ipairs(slots) do
		if slot:IsShown() then
			visibleSlots[#visibleSlots + 1] = slot
		end
	end

	if #visibleSlots == 0 then
		ind:Hide()
		return
	end

	-- Determine insertion point by comparing cursor to midpoints
	for i, slot in ipairs(visibleSlots) do
		local top = slot:GetTop()
		local bottom = slot:GetBottom()
		if top and bottom then
			local mid = (top + bottom) / 2
			if cursorY > mid then
				-- Insert before this slot (indicator at its top edge)
				bestIdx = i
				anchorSlot = slot
				anchorPoint = "TOP"
				break
			end
		end
	end

	-- If cursor is below all slots, insert after last
	if not bestIdx then
		bestIdx = #visibleSlots + 1
		anchorSlot = visibleSlots[#visibleSlots]
		anchorPoint = "BOTTOM"
	end

	-- Hide indicator for no-op (dropping at same position)
	local srcVis = reorderDrag.sourceVisualIdx
	if bestIdx == srcVis or bestIdx == srcVis + 1 then
		ind:Hide()
		reorderDrag.targetVisualIdx = nil
		return
	end

	reorderDrag.targetVisualIdx = bestIdx
	ind:ClearAllPoints()
	if anchorPoint == "TOP" then
		ind:SetPoint("BOTTOM", anchorSlot, "TOP", 0, 5)
	else
		ind:SetPoint("TOP", anchorSlot, "BOTTOM", 0, -5)
	end
	ind:Show()
end

local function UpdateStateInsertIndicator(container, cursorY)
	-- Find the source slot frame
	local sourceSlotFrame = nil
	if container.slots then
		for _, slot in ipairs(container.slots) do
			if slot:IsShown() and slot.slotID == reorderDrag.sourceSlotID then
				sourceSlotFrame = slot
				break
			end
		end
	end
	if not sourceSlotFrame then
		return
	end

	local ind = GetOrCreateStateInsertIndicator(sourceSlotFrame)
	local buttons = sourceSlotFrame.ActionButtons

	-- Collect visible buttons in order
	local visibleBtns = {}
	for _, ab in ipairs(buttons) do
		if ab:IsShown() then
			visibleBtns[#visibleBtns + 1] = ab
		end
	end

	if #visibleBtns == 0 then
		ind:Hide()
		return
	end

	local bestIdx = nil
	local anchorBtn = nil
	local anchorPoint = nil

	for i, ab in ipairs(visibleBtns) do
		local top = ab:GetTop()
		local bottom = ab:GetBottom()
		if top and bottom then
			local mid = (top + bottom) / 2
			if cursorY > mid then
				bestIdx = i
				anchorBtn = ab
				anchorPoint = "TOP"
				break
			end
		end
	end

	if not bestIdx then
		bestIdx = #visibleBtns + 1
		anchorBtn = visibleBtns[#visibleBtns]
		anchorPoint = "BOTTOM"
	end

	-- Hide for no-op
	local srcState = reorderDrag.sourceStateIdx
	if bestIdx == srcState or bestIdx == srcState + 1 then
		ind:Hide()
		reorderDrag.targetStateIdx = nil
		return
	end

	reorderDrag.targetStateIdx = bestIdx
	ind:ClearAllPoints()
	if anchorPoint == "TOP" then
		ind:SetPoint("BOTTOM", anchorBtn, "TOP", 0, 1)
	else
		ind:SetPoint("TOP", anchorBtn, "BOTTOM", 0, -1)
	end
	ind:Show()
end

ReorderDrag_OnUpdate = function(self, elapsed)
	if not reorderDrag.pending and not reorderDrag.active then
		return
	end
	local scale = self:GetEffectiveScale()
	local cx, cy = GetCursorPosition()
	cx, cy = cx / scale, cy / scale

	local mouseDown = IsMouseButtonDown("LeftButton")

	-- Check threshold before activating
	if reorderDrag.pending and not reorderDrag.active then
		-- If mouse released before threshold, cancel pending
		if not mouseDown then
			reorderDrag.pending = false
			reorderDrag.dragType = nil
			reorderDrag.container = nil
			reorderDrag.sourceFrame = nil
			self:SetScript("OnUpdate", nil)
			return
		end
		local dx = cx - (reorderDrag.startX or cx)
		local dy = cy - (reorderDrag.startY or cy)
		if (dx * dx + dy * dy) < (DRAG_THRESHOLD * DRAG_THRESHOLD) then
			return -- not enough movement yet
		end
		-- Threshold met — activate drag
		reorderDrag.active = true
		reorderDrag.pending = false

		if reorderDrag.sourceFrame then
			reorderDrag.sourceFrame:SetAlpha(0.4)
			ShowDragGhost(reorderDrag.sourceFrame, reorderDrag.dragType)
		end
	end

	if reorderDrag.active then
		-- Update ghost position (use raw screen coords for UIParent-anchored ghost)
		local rawCx, rawCy = GetCursorPosition()
		local uiScale = UIParent:GetEffectiveScale()
		UpdateDragGhostPosition(rawCx / uiScale, rawCy / uiScale)

		-- Check for mouse release to finalize
		if not mouseDown then
			if reorderDrag.dragType == "slot" then
				FinalizeSlotReorder()
			elseif reorderDrag.dragType == "state" then
				FinalizeStateReorder()
			else
				CleanupDrag(self)
			end
			return
		end

		-- Update indicator position
		if reorderDrag.dragType == "slot" then
			UpdateSlotInsertIndicator(self, cy)
		elseif reorderDrag.dragType == "state" then
			UpdateStateInsertIndicator(self, cy)
		end
	end
end

FinalizeSlotReorder = function()
	local container = reorderDrag.container
	local groupName = Wise.selectedGroup
	if not groupName or not WiseDB.groups[groupName] then
		CleanupDrag(container)
		return
	end
	local group = WiseDB.groups[groupName]

	local targetVis = reorderDrag.targetVisualIdx
	if not targetVis then
		CleanupDrag(container)
		return
	end

	-- Collect sorted keys
	local keys = {}
	for k in pairs(group.actions) do
		keys[#keys + 1] = k
	end
	table.sort(keys)

	local srcVis = reorderDrag.sourceVisualIdx
	if not srcVis or srcVis < 1 or srcVis > #keys then
		CleanupDrag(container)
		return
	end

	if group.propertyType == "CooldownWiser" then
		-- CooldownWiser: preserve integer slot keys, assign decimal keys for moved custom slots
		local sourceKey = keys[srcVis]
		local movedData = group.actions[sourceKey]

		-- Only allow reordering custom (decimal) slots, not imported integer slots
		if sourceKey == math.floor(sourceKey) then
			CleanupDrag(container)
			return
		end

		-- Remove the source slot
		group.actions[sourceKey] = nil
		local movedSlotName = group.slotNames and group.slotNames[sourceKey]
		if group.slotNames then
			group.slotNames[sourceKey] = nil
		end

		-- Determine the new decimal key based on target visual position
		-- Adjust target for removal shift
		local adjustedTarget = targetVis
		if targetVis > srcVis then
			adjustedTarget = adjustedTarget - 1
		end
		if adjustedTarget < 1 then
			adjustedTarget = 1
		end

		-- Rebuild sorted keys without the source
		local remainingKeys = {}
		for k in pairs(group.actions) do
			remainingKeys[#remainingKeys + 1] = k
		end
		table.sort(remainingKeys)

		-- Find the neighboring keys at the insertion point
		local prevKey, nextKey
		if adjustedTarget <= #remainingKeys then
			nextKey = remainingKeys[adjustedTarget]
		end
		if adjustedTarget > 1 then
			prevKey = remainingKeys[adjustedTarget - 1]
		end

		-- Compute the new decimal key between prevKey and nextKey
		local newKey
		if not prevKey then
			-- Inserting before everything: use half of the first key
			newKey = (nextKey or 1) - 0.5
			if newKey <= 0 then
				newKey = 0.1
			end
		elseif not nextKey then
			-- Inserting after everything
			local baseInt = math.floor(prevKey)
			local decimal = 1
			while group.actions[baseInt + decimal * 0.1] do
				decimal = decimal + 1
			end
			newKey = baseInt + decimal * 0.1
		else
			-- Insert between prevKey and nextKey
			newKey = (prevKey + nextKey) / 2
			-- If that key already exists, nudge it
			local attempts = 0
			while group.actions[newKey] and attempts < 100 do
				newKey = newKey + 0.01
				attempts = attempts + 1
			end
		end

		group.actions[newKey] = movedData
		if movedSlotName then
			group.slotNames = group.slotNames or {}
			group.slotNames[newKey] = movedSlotName
		end

		-- Update selection tracking
		if Wise.selectedSlot == sourceKey then
			Wise.selectedSlot = newKey
		end
	else
		-- Standard groups: rebuild with sequential integer keys
		-- Build ordered list of action table references
		local ordered = {}
		for i, k in ipairs(keys) do
			ordered[i] = group.actions[k]
		end

		-- Build ordered list of slot names
		local orderedNames = {}
		if group.slotNames then
			for i, k in ipairs(keys) do
				orderedNames[i] = group.slotNames[k]
			end
		end

		-- Remove source from ordered list
		local movedData = table.remove(ordered, srcVis)
		local movedName = table.remove(orderedNames, srcVis)

		-- Adjust target for removal shift
		local insertAt = targetVis
		if targetVis > srcVis then
			insertAt = insertAt - 1
		end

		-- Clamp
		if insertAt < 1 then
			insertAt = 1
		end
		if insertAt > #ordered + 1 then
			insertAt = #ordered + 1
		end

		table.insert(ordered, insertAt, movedData)
		table.insert(orderedNames, insertAt, movedName)

		-- Rebuild group.actions with sequential keys
		local newActions = {}
		for i, data in ipairs(ordered) do
			newActions[i] = data
		end
		group.actions = newActions

		-- Rebuild group.slotNames with sequential keys
		local newSlotNames = {}
		local hasAny = false
		for i, name in ipairs(orderedNames) do
			if name then
				newSlotNames[i] = name
				hasAny = true
			end
		end
		group.slotNames = hasAny and newSlotNames or nil

		-- Update selection tracking
		if Wise.selectedSlot == reorderDrag.sourceSlotID then
			Wise.selectedSlot = insertAt
		end
	end

	CleanupDrag(container)
	Wise:RefreshActionsView(container)
	Wise:RefreshPropertiesPanel()
	C_Timer.After(0, function()
		if not InCombatLockdown() then
			Wise:UpdateGroupDisplay(groupName)
		end
	end)
end

local function EnsureStateReorderWarningPopup()
	if not StaticPopupDialogs["WISE_STATE_REORDER_WARNING"] then
		StaticPopupDialogs["WISE_STATE_REORDER_WARNING"] = {
			text = "Dragging to reorder spells directly is not recommended because the Slot Configurator maintains a structured layout.\n\nUse the Slot Configurator instead?",
			button1 = "Open Configurator",
			button2 = "Cancel",
			OnAccept = function(self, data)
				if data and data.groupName and data.slotID then
					Wise:OpenSlotConfigurator(data.groupName, data.slotID)
				end
			end,
			timeout = 0,
			whileDead = true,
			hideOnEscape = true,
		}
	end
end

FinalizeStateReorder = function()
	local container = reorderDrag.container
	local groupName = Wise.selectedGroup
	if not groupName or not WiseDB.groups[groupName] then
		CleanupDrag(container)
		return
	end

	local slotID = reorderDrag.sourceSlotID
	local targetIdx = reorderDrag.targetStateIdx
	if not targetIdx then
		CleanupDrag(container)
		return
	end

	CleanupDrag(container)

	EnsureStateReorderWarningPopup()
	StaticPopup_Show("WISE_STATE_REORDER_WARNING", nil, nil, { groupName = groupName, slotID = slotID })
end

-- ═══════════════════════════════════════════════════════════════
-- End Drag-to-Reorder Infrastructure
-- ═══════════════════════════════════════════════════════════════

Wise.ActionTypes = {
	"spell",
	"item",
	"macro",
	"toy",
	"mount",
	"battlepet",
	"equipmentset",
	"raidmarker",
	"worldmarker",
	"uipanel",
	"uivisibility",
	"skyriding",
	"professions",
	"misc",
}

-- ... (existing code) ...

local targetSkyridingSpells = {
	"Switch Flight Style",
	"Skyward Ascent",
	"Surge Forward",
	"Whirling Surge",
	"Bronze Timelock",
	"Second Wind",
	"Airborne Tumbling",
	"Lightning Rush",
	"Aerial Halt",
}
local cachedSkyridingSpellInfo = {}

function Wise:GetSkyriding(filter)
	local spells = {}
	local seen = {}

	-- Iterate General Spellbook Tab to find Skyriding spells dynamically
	-- Skyriding spells are usually in the "General" tab
	-- Alternatively, they might be marked with a specific label or category in C_SpellBook?
	-- For now, let's combine a known list with a scan of the General tab for keywords.

	local targetSpells = {
		"Switch Flight Style",
		"Skyward Ascent",
		"Surge Forward",
		"Whirling Surge",
		"Bronze Timelock",
		"Second Wind",
		"Airborne Tumbling",
		"Lightning Rush",
		"Aerial Halt",
	}

	-- Add from hardcoded list first
	for _, spellName in ipairs(targetSpells) do
		local info = C_Spell.GetSpellInfo(spellName)
		if info then
			if not seen[info.name] and (not filter or string.find(string.lower(info.name), filter, 1, true)) then
				table.insert(spells, {
					type = "spell",
					value = info.spellID,
					name = info.name,
					icon = info.iconID,
					category = "Skyriding",
				})
				seen[info.name] = true
			end
		end
	end

	-- Scan General Tab (Skill Line 1 usually)
	-- This helps find racial specific ones like Soar (Dracthyr) if they are in General
	local numSkillLines = C_SpellBook.GetNumSpellBookSkillLines()
	for i = 1, numSkillLines do
		local info = C_SpellBook.GetSpellBookSkillLineInfo(i)
		if info and info.name == "General" then
			local offset = info.itemIndexOffset
			local count = info.numSpellBookItems
			for j = 1, count do
				local index = offset + j
				local spellType, spellId = C_SpellBook.GetSpellBookItemType(index, Enum.SpellBookSpellBank.Player)
				if spellType == Enum.SpellBookItemType.Spell then
					local sName = C_Spell.GetSpellName(spellId)
					-- Heuristic: Check if known skyriding spell but missed by list?
					-- hard to detect generically without a "Skyriding" tag.
					-- For now, trust the list + "Switch Flight Style".

					-- Check for "Ride" or "Sky" in name? Too risky.
					-- Let's stick to the list + ensuring Dracthyr Soar is there.
					if sName == "Soar" or sName == "Lift Off" then
						if not seen[sName] and (not filter or string.find(string.lower(sName), filter, 1, true)) then
							local icon = C_Spell.GetSpellTexture(spellId)
							table.insert(
								spells,
								{ type = "spell", value = spellId, name = sName, icon = icon, category = "Skyriding" }
							)
							seen[sName] = true
						end
					end
				end
			end
		end
	end

	table.sort(spells, function(a, b)
		return a.name < b.name
	end)
	return spells
end

function Wise:GetTransportation(filter)
	local items = {}
	local seen = {}

	-- 1. Spells (Teleport, Portal, Hero's Path, etc.)
	local numSkillLines = C_SpellBook.GetNumSpellBookSkillLines()
	for i = 1, numSkillLines do
		local info = C_SpellBook.GetSpellBookSkillLineInfo(i)
		if info then
			local offset = info.itemIndexOffset
			local count = info.numSpellBookItems
			for j = 1, count do
				local index = offset + j
				local spellType, spellId = C_SpellBook.GetSpellBookItemType(index, Enum.SpellBookSpellBank.Player)
				if spellType == Enum.SpellBookItemType.Spell then
					if not IsSpellPassive(spellId) then
						local sName = C_Spell.GetSpellName(spellId)
						local sIcon = C_Spell.GetSpellTexture(spellId)
						if sName then
							local isTransport = false
							local displayName = sName

							-- Check keywords
							if
								string.match(sName, "^Teleport:")
								or string.match(sName, "^Portal:")
								or sName == "Dreamwalk"
								or sName == "Astral Recall"
								or sName == "Zen Pilgrimage"
								or sName == "Death Gate"
							then
								isTransport = true
							elseif string.find(sName, "Hero's Path:") then
								isTransport = true
								-- Remove "Hero's Path: " or "Hero's Path:"
								displayName = string.gsub(sName, "Hero's Path:%s*", "")
							end

							if
								isTransport and (not filter or string.find(string.lower(displayName), filter, 1, true))
							then
								if not seen[displayName] then
									table.insert(items, {
										type = "spell",
										value = spellId,
										name = displayName,
										icon = sIcon,
										category = "Transportation",
									})
									seen[displayName] = true
								end
							end
						end
					end
				elseif spellType == Enum.SpellBookItemType.Flyout then
					local flyoutID = spellId
					local flyoutName, _, numSlots, isKnown = GetFlyoutInfo(flyoutID)
					if isKnown and numSlots > 0 then
						for s = 1, numSlots do
							local flyoutSpellID, overrideSpellID, isKnownSlot = GetFlyoutSlotInfo(flyoutID, s)
							if isKnownSlot and flyoutSpellID then
								local actualSpellID = overrideSpellID or flyoutSpellID
								if not IsSpellPassive(actualSpellID) then
									local sName = C_Spell.GetSpellName(actualSpellID)
									local sIcon = C_Spell.GetSpellTexture(actualSpellID)
									if sName then
										local isTransport = false
										local displayName = sName

										if
											string.match(sName, "^Teleport:")
											or string.match(sName, "^Portal:")
											or sName == "Dreamwalk"
											or sName == "Astral Recall"
											or sName == "Zen Pilgrimage"
											or sName == "Death Gate"
										then
											isTransport = true
										elseif string.find(sName, "Hero's Path:") then
											isTransport = true
											-- Remove "Hero's Path: " or "Hero's Path:"
											displayName = string.gsub(sName, "Hero's Path:%s*", "")
										elseif flyoutName and string.find(flyoutName, "Hero's Path:") then
											isTransport = true
										end

										if
											isTransport
											and (not filter or string.find(string.lower(displayName), filter, 1, true))
										then
											if not seen[displayName] then
												table.insert(items, {
													type = "spell",
													value = actualSpellID,
													name = displayName,
													icon = sIcon,
													category = "Transportation",
												})
												seen[displayName] = true
											end
										end
									end
								end
							end
						end
					end
				end
			end
		end
	end

	-- 2. Items (Hearthstones, teleport items in bags)
	for bag = 0, 4 do
		local numSlots = C_Container.GetContainerNumSlots(bag)
		for slot = 1, numSlots do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and info.itemID then
				local name = C_Item.GetItemNameByID(info.itemID)
				if name then
					local isTransportItem = false

					local lName = string.lower(name)
					if string.match(lName, "hearthstone") then
						isTransportItem = true
					else
						-- Check if item casts a teleport spell
						local spellID
						if GetItemSpell then
							local _, sID = GetItemSpell(info.itemID)
							spellID = sID
						end
						if not spellID and C_Item and C_Item.GetItemSpell then
							local res = C_Item.GetItemSpell(info.itemID)
							if res and res.spellID then
								spellID = res.spellID
							end
						end

						if spellID then
							local sName = C_Spell.GetSpellName(spellID)
							if sName and (string.match(sName, "^Teleport:") or string.match(sName, "^Portal:")) then
								isTransportItem = true
							end
						end
					end

					if isTransportItem and (not filter or string.find(lName, filter, 1, true)) then
						if not seen[name] then
							table.insert(items, {
								type = "item",
								value = info.itemID,
								name = name,
								icon = info.iconFileID,
								category = "Transportation",
							})
							seen[name] = true
						end
					end
				end
			end
		end
	end

	-- 3. Toys (Hearthstones, Wormholes, etc.)
	if C_ToyBox then
		local wasCollectedShown = C_ToyBox.GetCollectedShown()
		local wasUncollectedShown = C_ToyBox.GetUncollectedShown()
		C_ToyBox.SetCollectedShown(true)
		C_ToyBox.SetUncollectedShown(false)
		for i = 1, C_ToyBox.GetNumFilteredToys() do
			local itemID = C_ToyBox.GetToyFromIndex(i)
			if itemID ~= -1 then
				local _, name, icon = C_ToyBox.GetToyInfo(itemID)
				if name then
					local isTransportToy = false
					local lName = string.lower(name)

					if
						string.match(lName, "hearthstone")
						or string.match(lName, "wormhole")
						or string.match(lName, "generator")
						or string.match(lName, "transporter")
					then
						isTransportToy = true
					else
						-- Check if toy casts a teleport spell
						local spellID
						if GetItemSpell then
							local _, sID = GetItemSpell(itemID)
							spellID = sID
						end
						if not spellID and C_Item and C_Item.GetItemSpell then
							local res = C_Item.GetItemSpell(itemID)
							if res and res.spellID then
								spellID = res.spellID
							end
						end

						if spellID then
							local sName = C_Spell.GetSpellName(spellID)
							if sName and (string.match(sName, "^Teleport:") or string.match(sName, "^Portal:")) then
								isTransportToy = true
							end
						end
					end

					if isTransportToy and (not filter or string.find(lName, filter, 1, true)) then
						if not seen[name] then
							table.insert(items, {
								type = "toy",
								value = itemID,
								name = name,
								icon = icon,
								category = "Transportation",
							})
							seen[name] = true
						end
					end
				end
			end
		end
		C_ToyBox.SetCollectedShown(wasCollectedShown)
		C_ToyBox.SetUncollectedShown(wasUncollectedShown)
	end

	table.sort(items, function(a, b)
		return a.name < b.name
	end)
	return items
end

function Wise:GetInterface(filter)
	local allowedWiser = { ["Specs"] = true, ["Professions"] = true, ["Forms"] = true, ["Menu Bar"] = true }

	local items = {}

	-- Context: Who is the parent?
	-- Wise.selectedGroup is the interface we are editing (the parent)
	local parentName = Wise.selectedGroup
	local parentGroup = parentName and WiseDB.groups[parentName]

	if not parentGroup then
		-- Fallback if no selected group (e.g. testing?), list all
		for name, group in pairs(WiseDB.groups) do
			if
				(not group.isWiser or allowedWiser[name])
				and (not filter or string.find(string.lower(name), filter, 1, true))
			then
				local icon = Wise:GetActionIcon("interface", name)
				table.insert(
					items,
					{ type = "interface", value = name, name = name, icon = icon, category = "Interface" }
				)
			end
		end
		table.sort(items, function(a, b)
			return a.name < b.name
		end)
		return items
	end

	local parentType = parentGroup.type or "circle"
	-- Check fixedAxis for "Line" determination
	local parentAxis = parentGroup.fixedAxis or "x"

	for name, group in pairs(WiseDB.groups) do
		-- Base Filters:
		-- 1. Not Wiser (Wiser Interfaces can't be selected)
		-- 2. Not Self (Cannot nest inside itself)
		if (not group.isWiser or allowedWiser[name]) and name ~= parentName then
			-- Filter by text
			if not filter or string.find(string.lower(name), filter, 1, true) then
				-- All nesting allowed initially since child mode can be overridden
				local allowed = true

				if allowed then
					local icon = Wise:GetActionIcon("interface", name)
					table.insert(items, {
						type = "interface",
						value = name,
						name = name,
						icon = icon,
						category = "Interface",
					})
				end
			end
		end
	end

	table.sort(items, function(a, b)
		return a.name < b.name
	end)
	return items
end

-- ============================================================================
-- Data Management
-- ============================================================================

-- Migrate a group to the new numbered slot structure
function Wise:MigrateGroupToActions(group)
	if group.migratedToActions and group.actions then
		return
	end

	if not group.actions and group.buttons then
		group.actions = {}
		for i, btnData in ipairs(group.buttons) do
			-- Assign to slot 'i'
			group.actions[i] = { btnData }
		end
		-- Clear oldButtons to avoid confusion (but maybe keep backup?)
		-- group.buttons = nil -- Keep for safety for now?
	end
	group.actions = group.actions or {}

	-- Migrate old talent/build restrictions and new visibility enables/disables
	for _, slotStates in pairs(group.actions) do
		for _, action in ipairs(slotStates) do
			-- Talent migration
			if action.category == "talent_build" or action.category == "build" then
				action.category = "talent"
			end
			if action.addedByTalentBuild then
				action.talentRequirements = action.addedByTalentBuild
				action.addedByTalentBuild = nil
			elseif action.talentBuildRestriction then
				action.talentRequirements = action.talentBuildRestriction
				action.talentBuildRestriction = nil
			end

			local function AddUniqueTag(tbl, tag)
				for _, t in ipairs(tbl) do
					if t == tag then
						return
					end
				end
				table.insert(tbl, tag)
			end

			-- Ensure tables exist
			action.visibilityEnable = action.visibilityEnable or {}
			action.visibilityDisable = action.visibilityDisable or {}

			-- Convert old category/addedBy logic to visibilityEnable / visibilityDisable
			-- Global arrays ALWAYS migrate regardless of the category string
			if type(action.roleRequirements) == "table" then
				for _, r in ipairs(action.roleRequirements) do
					AddUniqueTag(action.visibilityEnable, "role:" .. r)
				end
			end
			if type(action.specRequirements) == "table" and #action.specRequirements > 0 then
				for _, sp in ipairs(action.specRequirements) do
					AddUniqueTag(action.visibilityEnable, "spec:" .. sp)
				end
			end
			if type(action.talentRequirements) == "table" then
				for _, t in ipairs(action.talentRequirements) do
					AddUniqueTag(action.visibilityEnable, "talent:" .. t)
				end
			end

			-- Legacy strict strings only apply based on the initial category
			if action.category then
				local cat = action.category
				if cat == "class" then
					local cls = action.addedByClass or action.classRestriction
					if cls then
						AddUniqueTag(action.visibilityEnable, "class:" .. cls)
					end
				elseif cat == "spec" then
					local sp = action.addedBySpec or action.specRestriction
					if sp and not (type(action.specRequirements) == "table" and #action.specRequirements > 0) then
						AddUniqueTag(action.visibilityEnable, "spec:" .. sp)
					end
				elseif cat == "character" then
					local ch = action.addedByCharacter or action.characterRestriction
					if ch then
						AddUniqueTag(action.visibilityEnable, "char:" .. ch)
					end
				end
			end
		end
	end
	group.migratedToActions = true
end

-- Build a fully-populated action record (no slot insertion). Shared between
-- AddAction (outer Options panel) and the Slot Configurator's pick/drop paths
-- so configurator-added states get the same visibilityEnable/category/
-- addedByClass/addedBySpec/talentRequirements metadata as panel-added ones.
function Wise:BuildActionRecord(actionType, actionValue, category, extraData)
	local _, playerClass = UnitClass("player")
	local currentSpec = GetSpecialization()
	local specID = currentSpec and GetSpecializationInfo(currentSpec) or nil
	local talentBuildName = nil

	if Wise.characterInfo and Wise.characterInfo.talentBuild then
		talentBuildName = Wise.characterInfo.talentBuild
	else
		if C_ClassTalents and C_ClassTalents.GetActiveConfigID then
			if C_ClassTalents.GetStarterBuildActive and C_ClassTalents.GetStarterBuildActive() then
				talentBuildName = "Starter Build"
			else
				local specID_val = GetSpecialization()
				local specInfoID = specID_val and GetSpecializationInfo(specID_val)
				local configID = C_ClassTalents.GetLastSelectedSavedConfigID
					and specInfoID
					and C_ClassTalents.GetLastSelectedSavedConfigID(specInfoID)

				if not configID then
					configID = C_ClassTalents.GetLastSelectedConfigID
						and specInfoID
						and C_ClassTalents.GetLastSelectedConfigID(specInfoID)
				end

				if not configID then
					configID = C_ClassTalents.GetActiveConfigID()
				end

				if configID and C_Traits and C_Traits.GetConfigInfo then
					local configInfo = C_Traits.GetConfigInfo(configID)
					if type(configInfo) == "table" and configInfo.name then
						talentBuildName = configInfo.name
					end
				end
			end
		end
	end

	local resolvedCategory = "global"
	if category and category ~= "global" then
		resolvedCategory = category
	end
	if extraData and extraData.category then
		resolvedCategory = extraData.category
	end

	if actionType == "spell" and resolvedCategory == "global" and Wise.ResolveSpellCategory then
		local detectedCat, detectedSpecID = Wise:ResolveSpellCategory(actionValue)
		if detectedCat ~= "global" then
			resolvedCategory = detectedCat
			if detectedSpecID and not (extraData and extraData.sourceSpecID) then
				extraData = extraData or {}
				extraData.sourceSpecID = detectedSpecID
			end
		end
	end

	local resolvedSpecID = specID
	if extraData and extraData.sourceSpecID then
		resolvedSpecID = extraData.sourceSpecID
	end
	if resolvedCategory == "class" then
		resolvedSpecID = nil
	end

	local newAction = {
		type = actionType,
		value = actionValue,
		category = resolvedCategory,
		visibilityEnable = {},
		visibilityDisable = {},
		addedByCharacter = UnitName("player") .. "-" .. GetRealmName(),
		addedByClass = playerClass,
		addedBySpec = resolvedSpecID,
		talentRequirements = talentBuildName,
	}

	if resolvedCategory == "class" and playerClass then
		table.insert(newAction.visibilityEnable, "class:" .. playerClass)
	elseif resolvedCategory == "spec" and resolvedSpecID then
		table.insert(newAction.visibilityEnable, "spec:" .. resolvedSpecID)
	end

	if extraData then
		if extraData.icon then
			newAction.icon = extraData.icon
		end
		if extraData.name then
			newAction.name = extraData.name
		end
		if extraData.conditions then
			newAction.conditions = extraData.conditions
		end
		if extraData.rank then
			newAction.rank = extraData.rank
		end
	end

	return newAction
end

-- Add an action to a specific slot (and state index)
-- If slot is nil, find next available
-- The slot index "Add New Slot" fills next. A CooldownWiser interface inserts a
-- decimal slot after the selected slot (or the last integer slot): selected 2
-- gives 2.1, then 2.2. Its integer slots are imported cooldowns. Any other
-- interface appends after its highest slot.
function Wise:GetNextNewSlotIndex(group)
	if group.propertyType == "CooldownWiser" then
		local baseSlot = Wise.selectedSlot
		if not baseSlot or not group.actions[baseSlot] then
			baseSlot = 0
			for k in pairs(group.actions) do
				if type(k) == "number" and k == math.floor(k) and k > baseSlot then
					baseSlot = k
				end
			end
		end
		local baseInt = math.floor(baseSlot)
		local decimal = 1
		while group.actions[baseInt + decimal * 0.1] do
			decimal = decimal + 1
		end
		return baseInt + decimal * 0.1
	end
	local nextSlot = 0
	for k in pairs(group.actions) do
		if type(k) == "number" and k > nextSlot then
			nextSlot = k
		end
	end
	return nextSlot + 1
end

function Wise:AddAction(groupName, slotIndex, actionType, actionValue, category, extraData, insertIndex)
	local group = WiseDB.groups[groupName]
	if not group then
		return
	end

	Wise:MigrateGroupToActions(group)

	local newAction = Wise:BuildActionRecord(actionType, actionValue, category, extraData)

	if Wise.DebugPrint then
		Wise:DebugPrint(
			"Wise:AddAction - TalentBuild: "
				.. tostring(newAction.talentRequirements)
				.. " | ActionValue: "
				.. tostring(actionValue)
		)
	end

	if not slotIndex then
		-- Find next available slot
		slotIndex = 1
		while group.actions[slotIndex] and #group.actions[slotIndex] > 0 do
			slotIndex = slotIndex + 1
		end
	end

	-- Ensure slot exists
	if not group.actions[slotIndex] then
		group.actions[slotIndex] = {}
	end

	if insertIndex then
		table.insert(group.actions[slotIndex], insertIndex, newAction)
	else
		table.insert(group.actions[slotIndex], newAction)
	end

	return slotIndex
end

-- Whether a slot is managed by a wiser interface, which stops the user deleting
-- it. Which slots are managed depends on how the interface refreshes:
--   CooldownWiser   integer keys are imported; the user's own slots are decimals
--   keepsUserSlots  none: seeded once, then every slot is the user's (wiser/MenuBar.lua)
--   anything else   rebuilt from scratch on every refresh, so every slot
function Wise:IsAutoImportedSlot(group, slotIdx)
	if not group.isWiser or group.keepsUserSlots then
		return false
	end
	if group.propertyType == "CooldownWiser" then
		return type(slotIdx) == "number" and slotIdx == math.floor(slotIdx)
	end
	return true
end

-- The same rule for one action (state) within a slot.
function Wise:IsAutoImportedAction(group, slotIdx, action)
	if not group.isWiser or group.keepsUserSlots then
		return false
	end
	if group.propertyType == "CooldownWiser" then
		local imported = action ~= nil and action.autoLoaded == true
		return imported and type(slotIdx) == "number" and slotIdx == math.floor(slotIdx)
	end
	return true
end

function Wise:RemoveSlot(groupName, slotIndex)
	local group = WiseDB.groups[groupName]
	if group and group.actions then
		if Wise:IsAutoImportedSlot(group, slotIndex) then
			return
		end

		-- Remove the slot
		group.actions[slotIndex] = nil
		if group.slotNames then
			group.slotNames[slotIndex] = nil
		end

		-- CooldownWiser: don't shift slots — integer keys are import-stable, decimals are custom
		if group.propertyType == "CooldownWiser" then
			return
		end

		-- Standard groups: shift subsequent slots down to fill the gap
		local maxSlot = 0
		for k in pairs(group.actions) do
			if type(k) == "number" and k > maxSlot then
				maxSlot = k
			end
		end

		for i = slotIndex, maxSlot do
			if group.actions[i + 1] then
				group.actions[i] = group.actions[i + 1]
				group.actions[i + 1] = nil
			end
			-- Shift slot names along with actions
			if group.slotNames then
				group.slotNames[i] = group.slotNames[i + 1]
				group.slotNames[i + 1] = nil
			end
		end
	end
end

function Wise:ReplaceSlotAction(groupName, slotIndex, actionType, actionValue, category, extraData)
	local group = WiseDB.groups[groupName]
	if not group then
		return
	end

	Wise:MigrateGroupToActions(group)

	-- Clear existing actions in this slot
	group.actions[slotIndex] = {}

	-- Add the new action as the only action (default priority/state)
	Wise:AddAction(groupName, slotIndex, actionType, actionValue, category, extraData)

	-- Refresh UI
	Wise:UpdateGroupDisplay(groupName)
	Wise:UpdateOptionsUI()
end

function Wise:ReplaceStateAction(groupName, slotIndex, stateIndex, actionType, actionValue, category, extraData)
	local group = WiseDB.groups[groupName]
	if not group then
		return
	end

	Wise:MigrateGroupToActions(group)

	if not group.actions[slotIndex] or not group.actions[slotIndex][stateIndex] then
		return
	end

	-- Remove the old state and insert the new one at the same position
	table.remove(group.actions[slotIndex], stateIndex)
	Wise:AddAction(groupName, slotIndex, actionType, actionValue, category, extraData, stateIndex)

	-- Refresh UI
	Wise:UpdateGroupDisplay(groupName)
	Wise:UpdateOptionsUI()
end

function Wise:RemoveActionFromSlot(groupName, slotIndex, actionIndex)
	local group = WiseDB.groups[groupName]
	if group and group.actions and group.actions[slotIndex] then
		if Wise:IsAutoImportedAction(group, slotIndex, group.actions[slotIndex][actionIndex]) then
			return
		end
		table.remove(group.actions[slotIndex], actionIndex)
		-- If slot is empty, WE KEEP IT (User Requirement: Explicit Delete only)
		-- if #group.actions[slotIndex] == 0 then
		--      Wise:RemoveSlot(groupName, slotIndex)
		-- end
	end
end

-- ============================================================================
-- Helper Functions (Ported from Action.lua)
-- ============================================================================

-- Resolve a single macro target token (the part after "/cast", "/use", or a
-- "/click <button>") into a (type, value, icon) triple for DISPLAY. Handles the
-- /click override/possess action buttons so an override-bar macro line shows the
-- live encounter ability's icon (e.g. Throw Torch), then falls back to spell, item,
-- and numeric-ID resolution. Returns nil when the token resolves to nothing.
local function ResolveMacroTarget(result)
	if not result or result == "" then
		return nil
	end

	-- /click of an override/possess action button: resolve the live paged slot so
	-- the icon reflects the current encounter ability rather than the empty 133/121
	-- base slot. ResolveBarActionID maps to the active override/vehicle/shapeshift page.
	-- ONLY while such a bar is actually up: these /click lines are conditional
	-- ([overridebar]/[vehicleui]/[possessbar]) and the caller's strip-conditions
	-- fallback hands us the bare token even when the condition failed. Resolving the
	-- base slot then reads whatever ordinarily lives at that action id — on druids
	-- the FORM bars occupy those slots (e.g. slot 134 = Moonfire on the bear page),
	-- which put a Moonfire tooltip/cooldown on the Skull Bash interrupt slot. With
	-- no special bar up, fall through to the macro's next line instead.
	-- /click of Wise's own vehicle or override button (core/SpecialBarButtons.lua):
	-- show the exact slot that button fires. Same gate as below, per bar kind. A
	-- vehicle counts by its vehicle UI, NOT CanExitVehicle(), which is false on
	-- quest vehicles that lock you in. The raw page slot (361+ / 385+ on 12.1.7) is
	-- returned, not 133+N: it is what the click fires, and ResolveBarActionID
	-- passes it through.
	local proxyKind, _, proxySlot = Wise.SpecialBar.ParseButtonName(result)
	if proxyKind then
		local barUp
		if proxyKind == "vehicle" then
			barUp = (HasVehicleActionBar and HasVehicleActionBar()) or (UnitHasVehicleUI and UnitHasVehicleUI("player"))
		else
			barUp = HasOverrideActionBar and HasOverrideActionBar()
		end
		if not barUp then
			return nil
		end
		local icon = GetActionTexture(proxySlot)
		if icon then
			return "action", proxySlot, icon
		end
		-- The bar is up but this button is empty: stop here, as below, so the slot
		-- doesn't fall through to the character's own spell.
		return "empty_override", proxySlot, nil
	end

	local overrideIdx = result:match("OverrideActionBarButton(%d+)")
	if overrideIdx then
		local barUp = (HasOverrideActionBar and HasOverrideActionBar())
			or (HasVehicleActionBar and HasVehicleActionBar())
			or (HasTempShapeshiftActionBar and HasTempShapeshiftActionBar())
			or (C_ActionBar and C_ActionBar.IsPossessBarVisible and C_ActionBar.IsPossessBarVisible())
			or (IsPossessBarVisible and IsPossessBarVisible())
			or (UnitHasVehicleUI and UnitHasVehicleUI("player"))
			or (CanExitVehicle and CanExitVehicle())
		if not barUp then
			return nil
		end
		local actionID = 132 + tonumber(overrideIdx)
		local realID = Wise:ResolveBarActionID(actionID)
		local icon = realID and GetActionTexture(realID)
		if icon and Wise:IsValidOverrideBarIndex(overrideIdx) then
			return "action", actionID, icon
		end
		-- Special bar is up, but this button is empty (or beyond the bar frame's count).
		-- Return empty_override so ResolveMacroData knows this button was the live match
		-- and does not fall through to non-vehicle fallback lines.
		return "empty_override", actionID, nil
	end
	local possessIdx = result:match("^PossessButton(%d+)$")
	if possessIdx then
		local possessUp = (HasTempShapeshiftActionBar and HasTempShapeshiftActionBar())
			or (C_ActionBar and C_ActionBar.IsPossessBarVisible and C_ActionBar.IsPossessBarVisible())
			or (IsPossessBarVisible and IsPossessBarVisible())
			or (GetBonusBarOffset and GetBonusBarOffset() == 5)
		if not possessUp then
			return nil
		end
		local actionID = 120 + tonumber(possessIdx)
		local realID = Wise:ResolveBarActionID(actionID)
		local icon = GetActionTexture(realID)
			or (GetPossessInfo and select(2, GetPossessInfo(tonumber(possessIdx))))
		if icon then
			return "action", actionID, icon
		end
		return "empty_override", actionID, nil
	end
	local actionIdx = result:match("^ActionButton(%d+)$")
	if actionIdx then
		-- Same gate: a "/click [possessbar] ActionButtonN" line is only meaningful
		-- while a possess/temp-shapeshift bar is up; otherwise ActionButtonN is just
		-- the player's own main bar and must not hijack the slot's display.
		local possessUp = (HasTempShapeshiftActionBar and HasTempShapeshiftActionBar())
			or (C_ActionBar and C_ActionBar.IsPossessBarVisible and C_ActionBar.IsPossessBarVisible())
			or (IsPossessBarVisible and IsPossessBarVisible())
			or (GetBonusBarOffset and GetBonusBarOffset() == 5)
		if not possessUp then
			return nil
		end
		local actionID = 120 + tonumber(actionIdx)
		local realID = Wise:ResolveBarActionID(actionID)
		local icon = GetActionTexture(realID)
			or (GetPossessInfo and select(2, GetPossessInfo(tonumber(actionIdx))))
		if icon then
			return "action", actionID, icon
		end
		return "empty_override", actionID, nil
	end

	-- Try Spell first (most common)
	local sInfo = C_Spell.GetSpellInfo(result)
	if sInfo then
		return "spell", sInfo.spellID, sInfo.iconID
	end

	-- A name that fails the lookup above may still be a talent-granted spell the
	-- spellbook omits (e.g. a hero-talent active): resolve it from the talent tree.
	local talentSpellID = Wise.TalentSpells and Wise.TalentSpells.FindByName(result)
	if talentSpellID then
		sInfo = C_Spell.GetSpellInfo(talentSpellID)
		if sInfo then
			return "spell", sInfo.spellID, sInfo.iconID
		end
	end

	-- Try Item
	local iIcon = select(10, C_Item.GetItemInfo(result))
	if iIcon then
		local iID = C_Item.GetItemInfoInstant(result) -- Get ID reliably
		return "item", iID, iIcon
	end

	-- Fallback: numeric ID (spell or item)
	local id = tonumber(result)
	if id then
		sInfo = C_Spell.GetSpellInfo(id)
		if sInfo then
			return "spell", sInfo.spellID, sInfo.iconID
		end
		local icon = C_Item.GetItemIconByID(id)
		if icon then
			return "item", id, icon
		end
	end

	return nil
end

-- Macro commands whose argument names what a slot should DISPLAY. "any" lines
-- resolve through ResolveMacroTarget (action button, spell, item, numeric ID).
-- The ping commands (patch 12.1) ping instead of casting, so they resolve more
-- narrowly and tag the result with feedback = "ping": the button shows the
-- spell or item, but its usable state means "can I ping right now"
-- (core/effects/PingFeedback.lua). Bare /ping names a ping TYPE (attack,
-- warning, ...), not a spell, so it resolves to the pseudo-type "ping".
local MACRO_DISPLAY_KINDS = {
	["/cast"] = "any",
	["/use"] = "any",
	["/castsequence"] = "any",
	["/randomcast"] = "any",
	["/castrandom"] = "any",
	["/click"] = "any",
	["/ping"] = "ping",
	["/pingspell"] = "pingspell",
	["/pingitem"] = "pingitem",
}

-- Other spellings of the ping commands from the client's SLASH_PING* globals,
-- merged in once on first use. The English names above always work.
local pingAliasesMerged = false
local PING_SLASH_PREFIXES = {
	SLASH_PING = "ping",
	SLASH_PING_SPELL = "pingspell",
	SLASH_PING_ITEM = "pingitem",
}
local function MergePingAliases()
	pingAliasesMerged = true
	for prefix, kind in pairs(PING_SLASH_PREFIXES) do
		for i = 1, 8 do
			local name = _G[prefix .. i]
			if type(name) == "string" and name ~= "" then
				name = name:lower()
				if not MACRO_DISPLAY_KINDS[name] then
					MACRO_DISPLAY_KINDS[name] = kind
				end
			end
		end
	end
end

-- Resolve the argument of a ping line into (type, value, icon), or nil when a
-- /pingspell or /pingitem argument names nothing this client knows. Bare /ping
-- always resolves: it pings whatever its target is, so there is nothing to look
-- up and the slot keeps its own icon.
local function ResolvePingTarget(kind, result)
	if kind == "ping" then
		return "ping", nil, nil
	end
	if not result or result == "" then
		return nil
	end
	local ref = tonumber(result) or result
	if kind == "pingspell" then
		local ok, sInfo = pcall(C_Spell.GetSpellInfo, ref)
		if ok and sInfo then
			return "spell", sInfo.spellID, sInfo.iconID
		end
		return nil
	end
	-- /pingitem: an item ID, a link, or the name of an item the client has cached.
	local ok, itemID, _, _, _, icon = pcall(C_Item.GetItemInfoInstant, ref)
	if ok and itemID then
		return "item", itemID, icon or C_Item.GetItemIconByID(itemID)
	end
	return nil
end

-- Strip a resolved macro argument down to the spell/item name: drop a leading
-- reset=..., keep the first comma item (castsequence), trim. nil for empty.
local function CleanMacroTarget(result)
	if not result or result == "" then
		return nil
	end
	if result:match("^reset=") then
		result = result:gsub("^reset=%S+%s*", "")
	end
	if result:match(",") then
		result = result:match("^([^,]+)")
	end
	return strtrim(result)
end

-- Parse cache for ResolveMacroData. The dynamic refresh calls it for every
-- custom-macro button on each mouseover, target and cooldown event, and the
-- line splitting below allocated tables, closures and strings each time. All of
-- it depends only on the (token-expanded) macro text, plus MACRO_DISPLAY_KINDS,
-- which changes once: MergePingAliases runs before the first parse. Only
-- SecureCmdOptionParse and the target lookups stay live.
local macroParseCache = {}
local macroParseCount = 0
local MACRO_PARSE_CACHE_MAX = 500 -- macro texts come from config; this only guards editor churn

-- Collect candidate target lines in priority order: an explicit #show(tooltip)
-- argument first, otherwise every display line (/cast, /use, /click, the ping
-- commands, …). ResolveMacroData tries each in turn and returns the FIRST that
-- resolves to a real spell/item/action — this matches how a real macro picks its
-- #showtooltip icon and is the behavior normal slots (e.g. [combat] Abundance)
-- and override /click lines both rely on. kinds[i] is candidates[i]'s
-- MACRO_DISPLAY_KINDS entry. fallbacks[i] is pass 2's target for that line: the
-- first clause with its [conditions] stripped, then cleaned (false when none).
local function ParseMacroDisplayLines(macroText)
	local candidates = {}
	local kinds = {}
	local fallbacks = {}
	local explicitTarget = nil

	for line in string.gmatch(macroText, "[^\r\n]+") do
		local clean = strtrim(line)
		if clean:match("^#showtooltip") then
			local args = clean:match("^#showtooltip%s+(.*)")
			if args then
				explicitTarget = args
				break
			end
			-- #showtooltip with no args: fall through to the first castable line
		elseif clean:match("^#show") then
			local args = clean:match("^#show%s+(.*)")
			if args then
				explicitTarget = args
				break
			end
		end
	end

	if explicitTarget then
		candidates[1] = explicitTarget
		kinds[1] = "any"
	else
		for line in string.gmatch(macroText, "[^\r\n]+") do
			local clean = strtrim(line)
			local cmd, args = clean:match("^(%S+)%s*(.*)$")
			local kind = cmd and MACRO_DISPLAY_KINDS[string.lower(cmd)]
			-- Only bare /ping is meaningful with no argument (it pings the target).
			if kind and (args ~= "" or kind == "ping") then
				candidates[#candidates + 1] = args
				kinds[#kinds + 1] = kind
			end
		end
	end

	for i = 1, #candidates do
		local strippedTarget = nil
		for clause in string.gmatch(candidates[i], "[^;]+") do
			local stripped = strtrim((clause:gsub("%b[]", "")))
			if stripped ~= "" then
				strippedTarget = stripped
				break
			end
		end
		fallbacks[i] = (strippedTarget and CleanMacroTarget(strippedTarget)) or false
	end

	return { candidates = candidates, kinds = kinds, fallbacks = fallbacks }
end

-- Returns type, value, icon, feedback. `feedback` is "ping" when the line that
-- resolved is a ping command (see MACRO_DISPLAY_KINDS), nil otherwise; callers
-- that only read the first three values are unaffected.
function Wise:ResolveMacroData(macroText)
	if not macroText or macroText == "" then
		return nil, nil, nil
	end

	-- Expand durable tokens before parsing, or a tokenized macro resolves its icon
	-- from the literal "{{spell:133}}" and shows the question mark.
	if Wise.Retoken and Wise.Retoken:HasTokens(macroText) then
		macroText = Wise.Retoken:Expand(macroText)
	end

	if not pingAliasesMerged then
		MergePingAliases()
	end

	-- The text-only part of the work (candidate lines, kinds, pass-2 fallbacks)
	-- is cached per macro text; see ParseMacroDisplayLines.
	local parsed = macroParseCache[macroText]
	if not parsed then
		if macroParseCount >= MACRO_PARSE_CACHE_MAX then
			wipe(macroParseCache)
			macroParseCount = 0
		end
		parsed = ParseMacroDisplayLines(macroText)
		macroParseCache[macroText] = parsed
		macroParseCount = macroParseCount + 1
	end
	local candidates, kinds, fallbacks = parsed.candidates, parsed.kinds, parsed.fallbacks
	local cleanTarget = CleanMacroTarget

	-- PASS 1: Live conditional matching via SecureCmdOptionParse.
	-- If any line's condition matches right now, that is the authoritative line.
	for i, targetLine in ipairs(candidates) do
		local kind = kinds[i]
		-- A bare "/ping" has no options to parse and always fires.
		local result = (targetLine == "" and kind == "ping") and "" or SecureCmdOptionParse(targetLine)
		if kind ~= "any" then
			-- Ping line whose conditions pass. Bare /ping parses to "", which is
			-- still a match: it pings the line's target.
			if result then
				local rType, rVal, rIcon = ResolvePingTarget(kind, cleanTarget(result))
				if rType then
					return rType, rVal, rIcon, "ping"
				end
			end
		elseif result and result ~= "" then
			result = cleanTarget(result)
			local rType, rVal, rIcon = ResolveMacroTarget(result)
			if rType == "empty_override" then
				-- Live vehicle/override bar is active and this slot is empty on the bar:
				-- stop and return nil, nil, nil (do not fall through to un-matching class spells).
				return nil, nil, nil
			elseif rType then
				return rType, rVal, rIcon
			end
		end
	end

	-- PASS 2: Fallback when NO live condition matched (e.g. out of combat with [combat] Spell).
	-- Strip [conditions] from candidates and find the first valid target.
	for i = 1, #candidates do
		local kind = kinds[i]
		-- fallbacks[i]: the first condition-stripped clause, already cleaned, or
		-- false when the line has none (precomputed in ParseMacroDisplayLines).
		local cleanedTarget = fallbacks[i] or nil

		if kind ~= "any" then
			local rType, rVal, rIcon = ResolvePingTarget(kind, cleanedTarget)
			if rType then
				return rType, rVal, rIcon, "ping"
			end
		elseif cleanedTarget then
			local rType, rVal, rIcon = ResolveMacroTarget(cleanedTarget)
			if rType and rType ~= "empty_override" then
				return rType, rVal, rIcon
			end
		end
	end

	return nil, nil, nil
end

-- Resolve the primary spell of a graph-compiled custom_macro state from its SOURCE
-- graph nodes, for display metadata (cooldown swipe, usability tint, charges).
-- ResolveMacroData can't always be relied on for this: it re-resolves spell NAMES
-- out of the macro text via C_Spell.GetSpellInfo, which fails for names outside
-- this character's spellbook (live probe: RMD -> type=nil for "/cast Abundance"),
-- leaving meta.spellID nil — no cooldown swipe or usability feedback. The graph
-- node stores the numeric spell id the user picked; trust it directly.
--
-- MUST mirror macro execution order: walk the path ROOT -> LEAF (macro lines are
-- emitted in that order) over spell nodes this character can actually use
-- (IsActionAllowed), preferring the first whose macro condition currently passes
-- (EvalConditionExact) — that is the line a press would fire. Falls back to the
-- first allowed spell node when no condition matches right now. (A leaf-first
-- walk picked the wrong spell on stacked multi-line paths: the multi-class
-- interrupt slot tracked its LAST line, Ursol's Vortex, instead of the Skull Bash
-- line that fires on a Guardian.)
function Wise:ResolveCompiledStateSpellID(state, slotStates)
	if type(state) ~= "table" or type(state.pathNodeIds) ~= "table" then
		return nil
	end
	local graph = (slotStates and slotStates.graph) or state.graph
	if not graph or type(graph.nodes) ~= "table" then
		return nil
	end
	local byId = {}
	for _, n in ipairs(graph.nodes) do
		if n.id ~= nil then
			byId[n.id] = n
		end
	end
	local function nodeSpellID(a)
		local sid = tonumber(a.value)
		if sid then
			return sid
		end
		local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(a.value)
		return info and info.spellID or nil
	end
	local firstAllowed = nil
	for i = 1, #state.pathNodeIds do
		local node = byId[state.pathNodeIds[i]]
		local a = node and node.action
		if a and a.type == "spell" and a.value and (not Wise.IsActionAllowed or Wise:IsActionAllowed(a)) then
			local sid = nodeSpellID(a)
			if sid then
				firstAllowed = firstAllowed or sid
				local cond = node.condition
				if type(cond) ~= "string" or cond == "" then
					-- Unconditional line: this is what fires. Done.
					return sid
				end
				if Wise.EvalConditionExact and Wise:EvalConditionExact(cond) then
					return sid
				end
			end
		end
	end
	return firstAllowed
end

function Wise:GetActionName(actionType, value, extraData)
	if extraData and extraData.customName then
		return extraData.customName
	end

	-- For spells, always resolve dynamically (overrides change with spec/talents)
	if extraData and extraData.name and actionType ~= "spell" then
		return extraData.name
	end

	if actionType == "action" then
		if tonumber(value) then
			local actionTypeStr, id, subType = GetActionInfo(tonumber(value))
			if actionTypeStr == "spell" and id then
				local info = C_Spell.GetSpellInfo(id)
				return info and info.name or "Action " .. value
			elseif actionTypeStr == "item" and id then
				return C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(id) or "Action " .. value
			elseif actionTypeStr == "macro" and id then
				return GetMacroInfo(id) or "Action " .. value
			end
			return "Action " .. value
		end
		return "Unknown Action"
	elseif actionType == "spell" then
		local overrideValue = Wise:GetOverrideSpellID(value) or value
		if C_Spell and C_Spell.GetSpellInfo then
			local info = C_Spell.GetSpellInfo(overrideValue)
			return info and info.name or value
		end
		local name = GetSpellInfo(overrideValue)
		return name or value
	elseif actionType == "item" or actionType == "toy" or actionType == "equipped" then
		-- No bare GetItemInfo fallback: on retail it was only a deprecation shim
		-- aliasing this same function, and on WoW Forever it does not exist.
		local name = C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(value)
		return name or value
	elseif actionType == "macro" then
		local name = GetMacroInfo(value)
		return name or value
	elseif actionType == "raidmarker" then
		local names = {
			"Star (Unit)",
			"Circle (Unit)",
			"Diamond (Unit)",
			"Triangle (Unit)",
			"Moon (Unit)",
			"Square (Unit)",
			"Cross (Unit)",
			"Skull (Unit)",
		}
		return names[value] or "Marker " .. value
	elseif actionType == "worldmarker" then
		local wmNames = {
			[1] = "Square (Ground)",
			[2] = "Triangle (Ground)",
			[3] = "Diamond (Ground)",
			[4] = "Cross (Ground)",
			[5] = "Star (Ground)",
			[6] = "Circle (Ground)",
			[7] = "Moon (Ground)",
			[8] = "Skull (Ground)",
		}
		return wmNames[value] or "Ground Marker " .. value
	elseif actionType == "equipmentset" then
		return value -- Name is the value
	elseif actionType == "mount" then
		if C_MountJournal then
			local name = C_MountJournal.GetMountInfoByID(value)
			return name or value
		end
	elseif actionType == "battlepet" then
		if C_PetJournal then
			local _, _, _, _, _, _, _, name = C_PetJournal.GetPetInfoByPetID(value)
			return name or value
		end
	elseif actionType == "misc" then
		if value == "extrabutton" then
			return "Extra Button"
		end
		if value == "zoneability" then
			return "Zone Ability"
		end
		if value == "overridebar" then
			return "Override Bar"
		end
		if value == "possessbar" then
			return "Possess Bar"
		end
		if value == "leave_vehicle" then
			return "Leave Vehicle"
		end
		if value == "custom_macro" then
			return "Custom Macro"
		end
		if value == "toggle_sound" then
			return "Toggle Sound"
		end
		if value == "toggle_sfx" then
			return "Toggle Sound Effects"
		end
		if value == "vol_up" then
			return "Volume Up"
		end
		if value == "vol_down" then
			return "Volume Down"
		end
		if type(value) == "string" and string.sub(value, 1, 12) == "addon_magic_" then
			local slotIdx = tonumber(string.sub(value, 13))
			if slotIdx and WiseDB.addonMagicSlots and WiseDB.addonMagicSlots[slotIdx] then
				return WiseDB.addonMagicSlots[slotIdx].name or ("Slot " .. slotIdx)
			end
			return "AM Slot " .. (slotIdx or "?")
		end
		if type(value) == "string" and string.sub(value, 1, 5) == "spec_" then
			local val = tonumber(string.sub(value, 6))
			if val then
				local name
				if val <= 10 then
					_, name = GetSpecializationInfo(val)
				else
					_, name = GetSpecializationInfoByID(val)
				end
				return name or ("Spec " .. val)
			end
		end
		if type(value) == "string" and string.sub(value, 1, 5) == "form_" then
			local formIndex = tonumber(string.sub(value, 6))
			if formIndex then
				local icon, _, _, spellID = GetShapeshiftFormInfo(formIndex)
				if spellID then
					local info = C_Spell.GetSpellInfo(spellID)
					if info and info.name then
						return info.name
					end
				end
				return "Form " .. formIndex
			end
		end
		if type(value) == "string" and string.sub(value, 1, 9) == "lootspec_" then
			local specID = tonumber(string.sub(value, 10))
			if specID then
				local _, name = GetSpecializationInfoByID(specID)
				return "Loot: " .. (name or specID)
			end
		end
	elseif actionType == "uivisibility" then
		local element, state = string.match(value, "^(.-):(.+)$")
		if element and state then
			if element == "editmode" then
				return "Edit Mode: " .. state
			end

			local eName = element:gsub("^%l", string.upper)
			if element == "xpbar" then
				eName = "XP Bar"
			elseif element == "repbar" then
				eName = "Reputation Bar"
			elseif element == "micromenu" then
				eName = "Micro Menu"
			elseif element == "minimap" then
				eName = "Minimap"
			elseif element == "bags" then
				eName = "Bags Bar"
			elseif element == "friendlynameplates" then
				eName = "Friendly Nameplates"
			elseif element == "enemynameplates" then
				eName = "Enemy Nameplates"
			end

			local sName = state:gsub("^%l", string.upper)
			return eName .. ": " .. sName
		end
		return value
	elseif actionType == "uipanel" then
		local names = {
			character = "Character",
			spellbook = "Spellbook",
			talents = "Talents",
			specialization = "Specialization",
			collections = "Collections",
			groupfinder = "Group Finder",
			adventureguide = "Adventure Guide",
			achievements = "Achievements",
			guild = "Guild",
			map = "Map",
			menu = "Game Menu",
			shop = "Shop",
			questlog = "Quest Log",
			professions = "Professions",
			housing = "Housing",
			legacy = "Legacy",
			bag_backpack = "Toggle Backpack",
			bag_1 = "Toggle Bag 1",
			bag_2 = "Toggle Bag 2",
			bag_3 = "Toggle Bag 3",
			bag_4 = "Toggle Bag 4",
			bag_reagent = "Toggle Reagent Bag",
			bag_all = "Open All Bags",
			collections_mounts = "Mount Journal",
			collections_pets = "Pet Journal",
			collections_toys = "Toy Box",
			collections_heirlooms = "Heirlooms",
			collections_appearances = "Appearances",
			social = "Social Panel",
			social_friends = "Friends List",
			social_who = "Who",
			social_raid = "Raid",
			pvp = "PVP Panel",
			dungeons = "Dungeons & Raids",
			mythicplus = "Mythic+",
			reputation = "Reputation",
			currency = "Currency",
			statistics = "Statistics",
			map_size = "World Map Size",
			map_zone = "Zone Map",
			map_minimap = "Toggle Minimap",
			garrison = "Garrison Report",
			omnium_folio = "Omnium Folio",
		}
		return names[value] or value
	elseif actionType == "interface" then
		return value -- The value is the interface name
	elseif actionType == "empty" then
		return "Empty Slot"
	end

	return value
end

function Wise:GetActionIcon(actionType, value, extraData)
	-- For spells, always resolve dynamically (overrides change with spec/talents)
	if extraData and extraData.icon and actionType ~= "spell" then
		return extraData.icon
	end

	local texture = 134400 -- Default Question Mark

	if actionType == "action" then
		local aID = tonumber(value)
		if aID then
			local realID = Wise:ResolveBarActionID(aID)
			local icon = GetActionTexture(realID)
			if icon then
				return icon
			end
			-- Empty override/possess bar slots return nil to hide the icon
			if aID >= 121 and aID <= 144 then
				return nil
			end
		end
		return 134400
	elseif actionType == "spell" then
		local overrideValue = Wise:GetOverrideSpellID(value) or value
		if C_Spell and C_Spell.GetSpellInfo then
			local spellInfo = C_Spell.GetSpellInfo(overrideValue)
			if spellInfo and spellInfo.iconID then
				texture = spellInfo.iconID
			elseif extraData and extraData.icon then
				-- Spell not currently known (e.g. unlearned talent) — use the stored icon.
				texture = extraData.icon
			end
		else
			local _, _, icon = GetSpellInfo(overrideValue)
			if icon then
				texture = icon
			elseif extraData and extraData.icon then
				texture = extraData.icon
			end
		end
	elseif actionType == "item" or actionType == "toy" or actionType == "equipped" then
		local icon = nil
		-- No bare GetItemIcon fallback: on retail it was only a deprecation shim
		-- aliasing GetItemIconByID (so it could never succeed where this failed),
		-- and on WoW Forever it does not exist.
		if C_Item and C_Item.GetItemIconByID then
			icon = C_Item.GetItemIconByID(value)
		end
		if icon then
			texture = icon
		end

		if actionType == "equipped" and type(value) == "number" and value <= 19 then
			local itemIcon = GetInventoryItemTexture("player", value)
			if itemIcon then
				texture = itemIcon
			end
		end
	elseif actionType == "macro" then
		local _, icon = GetMacroInfo(value)
		if icon then
			texture = icon
		end
	elseif actionType == "mount" then
		if C_MountJournal then
			local name, spellID, icon = C_MountJournal.GetMountInfoByID(value)
			if icon then
				texture = icon
			end
		end
	elseif actionType == "battlepet" then
		if C_PetJournal then
			local _, _, _, _, _, _, _, _, icon = C_PetJournal.GetPetInfoByPetID(value)
			if icon then
				texture = icon
			end
		end
	elseif actionType == "equipmentset" then
		if C_EquipmentSet then
			if type(value) == "string" then
				local id = C_EquipmentSet.GetEquipmentSetID(value)
				if id then
					local _, i = C_EquipmentSet.GetEquipmentSetInfo(id)
					texture = i
				end
			end
		end
	elseif actionType == "raidmarker" then
		texture = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. value
	elseif actionType == "worldmarker" then
		-- Map back from /wm index to the UI-RaidTargetingIcon index for the icon
		-- /wm mapping: 1=Square(6), 2=Triangle(4), 3=Diamond(3), 4=Cross(7), 5=Star(1), 6=Circle(2), 7=Moon(5), 8=Skull(8)
		local iconIndex = value
		if value == 1 then
			iconIndex = 6
		elseif value == 2 then
			iconIndex = 4
		elseif value == 3 then
			iconIndex = 3
		elseif value == 4 then
			iconIndex = 7
		elseif value == 5 then
			iconIndex = 1
		elseif value == 6 then
			iconIndex = 2
		elseif value == 7 then
			iconIndex = 5
		elseif value == 8 then
			iconIndex = 8
		end
		texture = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. iconIndex
	elseif actionType == "uivisibility" then
		-- Generic Icons based on element
		local element = string.match(value, "^(.-):")
		if element == "minimap" then
			texture = "Interface\\Icons\\INV_Misc_Spyglass_03"
		elseif element == "micromenu" then
			texture = "Interface\\Icons\\INV_Misc_EngGizmos_17"
		elseif element == "editmode" then
			texture = "Interface\\Icons\\INV_Misc_EngGizmos_17"
		elseif element == "bags" then
			texture = "Interface\\Icons\\INV_Misc_Bag_08"
		elseif element == "xpbar" then
			texture = "Interface\\Icons\\Spell_Holy_DivineProvidence"
		elseif element == "repbar" then
			texture = "Interface\\Icons\\Achievement_Reputation_01"
		elseif element == "chat" then
			texture = "Interface\\Icons\\Spell_Holy_Silence"
		elseif element == "objectives" then
			texture = "Interface\\Icons\\INV_Misc_Book_07"
		elseif element == "player" then
			texture = "Interface\\Icons\\Achievement_Character_Human_Male"
		elseif element == "target" then
			texture = "Interface\\Icons\\Ability_Hunter_SniperShot"
		elseif element == "buffs" then
			texture = "Interface\\Icons\\Spell_Holy_WordFortitude"
		elseif element == "debuffs" then
			texture = "Interface\\Icons\\Spell_Shadow_CurseOfTounges"
		elseif element == "social" then
			texture = "Interface\\Icons\\Achievement_GuildPerk_EverybodysFriend"
		elseif element == "chatchannels" then
			texture = "Interface\\Icons\\Ability_Warrior_RallyingCry"
		elseif element == "quickchat" then
			texture = "Interface\\Icons\\INV_Misc_ChatBubble"
		elseif element == "friendlynameplates" then
			texture = "Interface\\Icons\\Achievement_ReputationCity_Friendly"
		elseif element == "enemynameplates" then
			texture = "Interface\\Icons\\Ability_Creature_Cursed_02"
		else
			texture = "Interface\\Icons\\INV_Misc_QuestionMark"
		end
	elseif actionType == "uipanel" then
		local icons = {
			character = "Interface\\Icons\\Achievement_Level_100",
			spellbook = "Interface\\Icons\\INV_Misc_Book_09",
			talents = "Interface\\Icons\\Ability_Marksmanship",
			specialization = "Interface\\Icons\\ClassIcon_Warrior",
			collections = "Interface\\Icons\\MountJournalPortrait",
			groupfinder = "Interface\\Icons\\INV_Helmet_06",
			adventureguide = "Interface\\Icons\\INV_Misc_Book_01",
			achievements = "Interface\\Icons\\Achievement_Quests_Completed_01",
			guild = "Interface\\Icons\\Achievement_GuildPerk_MassResurrection",
			map = "Interface\\Icons\\INV_Misc_Map_01",
			menu = "Interface\\Icons\\INV_Misc_EngGizmos_17",
			shop = "Interface\\Icons\\WoW_Token01",
			questlog = "Interface\\Icons\\INV_Misc_Book_07",
			professions = "Interface\\Icons\\Trade_Engineering",
			housing = "Interface\\Icons\\Garrison_Building_Storehouse",
			legacy = "Interface\\Icons\\INV_Misc_Book_11",
			bag_backpack = "Interface\\Icons\\INV_Misc_Bag_08",
			bag_1 = "Interface\\Icons\\INV_Misc_Bag_10_Blue",
			bag_2 = "Interface\\Icons\\INV_Misc_Bag_10_Green",
			bag_3 = "Interface\\Icons\\INV_Misc_Bag_10_Red",
			bag_4 = "Interface\\Icons\\INV_Misc_Bag_10",
			bag_reagent = "Interface\\Icons\\INV_Enchant_DustArcane",
			bag_all = "Interface\\Icons\\INV_Misc_Bag_17",
			collections_mounts = "Interface\\Icons\\MountJournalPortrait",
			collections_pets = "Interface\\Icons\\INV_Box_PetCarrier_01",
			collections_toys = "Interface\\Icons\\INV_Misc_Toy_10",
			collections_heirlooms = "Interface\\Icons\\INV_Misc_Book_01",
			collections_appearances = "Interface\\Icons\\INV_Chest_Cloth_17",
			social = "Interface\\Icons\\Ability_Warrior_RallyingCry",
			social_friends = "Interface\\Icons\\Ability_Warrior_RallyingCry",
			social_who = "Interface\\Icons\\INV_Misc_GroupLooking",
			social_raid = "Interface\\Icons\\Ability_TrueShot",
			pvp = "Interface\\Icons\\Achievement_BG_WinWSG",
			dungeons = "Interface\\Icons\\INV_Helmet_06",
			mythicplus = "Interface\\Icons\\INV_Relics_Hourglass",
			reputation = "Interface\\Icons\\Achievement_Reputation_01",
			currency = "Interface\\Icons\\INV_Misc_Coin_01",
			statistics = "Interface\\Icons\\Achievement_Quests_Completed_01",
			map_size = "Interface\\Icons\\INV_Misc_Map_01",
			map_zone = "Interface\\Icons\\INV_Misc_Map02",
			map_minimap = "Interface\\Icons\\INV_Misc_Spyglass_03",
			garrison = "Interface\\Icons\\Achievement_Garrison_Horde_PVE",
			omnium_folio = "Interface\\Icons\\INV_Misc_Book_17",
		}
		if icons[value] then
			texture = icons[value]
		end
	elseif actionType == "interface" then
		-- Try to get the first icon from the interface
		texture = "Interface\\Icons\\INV_Misc_Folder01" -- Default Folder Icon
		if WiseDB and WiseDB.groups and WiseDB.groups[value] then
			local group = WiseDB.groups[value]

			-- Migrate if needed
			if Wise.MigrateGroupToActions then
				Wise:MigrateGroupToActions(group)
			end

			if group.actions then
				-- Identify the first valid slot (usually slot 1)
				-- We need to find the lowest index
				local slots = {}
				for k in pairs(group.actions) do
					if type(k) == "number" then
						table.insert(slots, k)
					end
				end
				table.sort(slots)

				for _, slotIdx in ipairs(slots) do
					local states = group.actions[slotIdx]
					if states and #states > 0 then
						-- Filter Valid States (Class/Spec)
						local validStates = {}
						validStates.conflictStrategy = states.conflictStrategy
						for _, state in ipairs(states) do
							if Wise:IsActionAllowed(state) then
								table.insert(validStates, state)
							end
						end

						if #validStates > 0 then
							-- Evaluate Conditions to find active state
							local conflictStrategy = validStates.conflictStrategy or "priority"
							local chosenIdx = 1
							if Wise.EvaluateSlotConditions then
								chosenIdx = Wise:EvaluateSlotConditions(validStates, conflictStrategy, nil)
							end
							local actionData = validStates[chosenIdx] or validStates[1]

							if actionData then
								texture = Wise:GetActionIcon(actionData.type, actionData.value, actionData)
								break -- Found our icon
							end
						end
					end
				end
			elseif group.buttons and group.buttons[1] then
				texture = Wise:GetActionIcon(group.buttons[1].type, group.buttons[1].value)
			end
		end
	elseif actionType == "misc" then
		if value == "extrabutton" then
			texture = GetActionTexture(Wise.EXTRA_ACTION_BUTTON_SLOT) or "Interface\\Icons\\Temp"
		end
		if value == "zoneability" then
			local zoneBtn = Wise:GetZoneAbilitySpellButton()
			if zoneBtn and zoneBtn.spellID then
				local info = C_Spell.GetSpellInfo(zoneBtn.spellID)
				if info then
					texture = info.iconID
				end
			end
			texture = texture or "Interface\\Icons\\Temp"
		end
		if value == "overridebar" then
			local realID = Wise:ResolveBarActionID(133)
			texture = GetActionTexture(realID)
		end
		if value == "possessbar" then
			local realID = Wise:ResolveBarActionID(121)
			texture = GetActionTexture(realID)
		end
		if value == "leave_vehicle" then
			texture = "Interface\\Vehicles\\UI-Vehicles-Button-Exit-Up"
		end
		if value == "custom_macro" then
			texture = 134400
		end
		if value == "toggle_sound" then
			texture = "Interface\\AddOns\\Wise\\Media\\SoundToggle.tga"
		end
		if value == "toggle_sfx" then
			texture = "Interface\\AddOns\\Wise\\Media\\SFXToggle.tga"
		end
		if value == "vol_up" then
			texture = "Interface\\AddOns\\Wise\\Media\\VolUp.tga"
		end
		if value == "vol_down" then
			texture = "Interface\\AddOns\\Wise\\Media\\VolDown.tga"
		end
		if type(value) == "string" and string.sub(value, 1, 5) == "spec_" then
			local specIndex = tonumber(string.sub(value, 6))
			if specIndex then
				local _, _, _, icon = GetSpecializationInfo(specIndex)
				if icon then
					texture = icon
				end
			end
		end
		if type(value) == "string" and string.sub(value, 1, 5) == "form_" then
			local formIndex = tonumber(string.sub(value, 6))
			if formIndex then
				local icon = GetShapeshiftFormInfo(formIndex)
				if icon then
					texture = icon
				end
			end
		end
		if type(value) == "string" and string.sub(value, 1, 9) == "lootspec_" then
			local specID = tonumber(string.sub(value, 10))
			if specID then
				local _, _, _, icon = GetSpecializationInfoByID(specID)
				if icon then
					texture = icon
				end
			end
		end
	elseif actionType == "icon" then
		texture = value
	elseif actionType == "empty" then
		return nil
	end

	return texture
end

-- Flat list of (itemIndexOffset, numSpellBookItems) pairs for the spellbook
-- lines IsActionKnown searches: lines with no spec, plus the current spec's.
-- Rebuilt lazily after any event that can change the book or the spec; reading
-- it otherwise costs nothing (GetSpellBookSkillLineInfo returns a new table per
-- line, which IsActionKnown used to pay on every call).
local bookRanges, bookRangeCount, bookRangesDirty = {}, 0, true

local function GetSpellBookLineRanges()
	if bookRangesDirty then
		bookRangesDirty = false
		bookRangeCount = 0
		if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines then
			local currentSpec = GetSpecialization()
			local currentSpecID = currentSpec and GetSpecializationInfo(currentSpec) or nil
			for i = 1, C_SpellBook.GetNumSpellBookSkillLines() do
				local info = C_SpellBook.GetSpellBookSkillLineInfo(i)
				if info and ((not info.specID) or info.specID == currentSpecID) then
					bookRanges[bookRangeCount + 1] = info.itemIndexOffset
					bookRanges[bookRangeCount + 2] = info.numSpellBookItems
					bookRangeCount = bookRangeCount + 2
				end
			end
		end
	end
	return bookRanges, bookRangeCount
end

do
	local f = CreateFrame("Frame")
	for _, e in ipairs({
		"SPELLS_CHANGED",
		"LEARNED_SPELL_IN_SKILL_LINE",
		"PLAYER_SPECIALIZATION_CHANGED",
		"ACTIVE_TALENT_GROUP_CHANGED",
		"PLAYER_ENTERING_WORLD",
	}) do
		pcall(f.RegisterEvent, f, e)
	end
	f:SetScript("OnEvent", function()
		bookRangesDirty = true
	end)
end

-- Exposed for tests: force the next IsActionKnown to re-read the spellbook layout.
function Wise:InvalidateSpellBookLineRanges()
	bookRangesDirty = true
end

function Wise:IsActionKnown(actionType, value)
	if actionType == "spell" then
		local spellID = value
		if type(value) == "string" then
			if C_Spell and C_Spell.GetSpellInfo then
				local spellInfo = C_Spell.GetSpellInfo(value)
				if spellInfo then
					spellID = spellInfo.spellID
				else
					return false
				end
			else
				local _, _, _, _, _, _, id = GetSpellInfo(value)
				if id then
					spellID = id
				else
					return false
				end
			end
		end
		if not spellID or type(spellID) ~= "number" then
			return false
		end

		-- Also resolve the override of the stored spellID (e.g. skyriding talent → active spell)
		local storedOverride = Wise:GetOverrideSpellID(spellID)

		-- Switch Flight Style (460002 / 460003) is an account-wide collections toggle
		-- and returns false for IsPlayerSpell/IsSpellKnown once overridden on use.
		if spellID == 460002 or spellID == 460003 or storedOverride == 460002 or storedOverride == 460003 then
			return UnitLevel("player") >= 20
		end

		-- The direct checks run BEFORE the spellbook walk. Both only ever return
		-- true, so the order doesn't change the answer, but the walk is the costly
		-- part (one call per book item) and the direct checks settle most known
		-- spells. The dynamic refresh asks this for every slot on each mouseover,
		-- target and cooldown event.
		if IsPlayerSpell and IsPlayerSpell(spellID) then
			return true
		end
		if IsSpellKnownOrOverridesKnown and IsSpellKnownOrOverridesKnown(spellID) then
			return true
		end
		if IsSpellKnown and IsSpellKnown(spellID) then
			return true
		end
		if storedOverride and storedOverride ~= spellID then
			if IsPlayerSpell and IsPlayerSpell(storedOverride) then
				return true
			end
			if IsSpellKnownOrOverridesKnown and IsSpellKnownOrOverridesKnown(storedOverride) then
				return true
			end
			if IsSpellKnown and IsSpellKnown(storedOverride) then
				return true
			end
		end

		-- Spellbook walk over the current spec's lines (and the general ones),
		-- matching the spell or its override (e.g. Maul -> Raze), never a passive.
		-- The line layout comes from GetSpellBookLineRanges (cached per spellbook
		-- change), not a GetSpellBookSkillLineInfo table per line per call.
		local ranges, numRanges = GetSpellBookLineRanges()
		local bank = Enum.SpellBookSpellBank.Player
		local spellItemType = Enum.SpellBookItemType.Spell
		for r = 1, numRanges, 2 do
			local offset = ranges[r]
			for j = 1, ranges[r + 1] do
				local spellType, bookSpellID = C_SpellBook.GetSpellBookItemType(offset + j, bank)
				if spellType == spellItemType then
					local overrideID = Wise:GetOverrideSpellID(bookSpellID)
					if
						bookSpellID == spellID
						or overrideID == spellID
						or (storedOverride and (bookSpellID == storedOverride or overrideID == storedOverride))
					then
						if not IsSpellPassive(bookSpellID) then
							return true
						end
					end
				end
			end
		end
		return false
	elseif actionType == "item" then
		if type(value) == "number" or type(value) == "string" then
			local count = GetItemCount(value, true)
			return count and count > 0
		end
	elseif actionType == "toy" then
		local toyID = tonumber(value)
		if not toyID then
			return false
		end
		-- Must be collected first
		if PlayerHasToy and not PlayerHasToy(toyID) then
			return false
		end
		-- Check profession/faction/class restrictions
		if C_ToyBox and C_ToyBox.IsToyUsable then
			return C_ToyBox.IsToyUsable(toyID)
		end
		-- API unavailable, fall back to collected-only check
		return PlayerHasToy and PlayerHasToy(toyID) or false
	elseif actionType == "mount" then
		if C_MountJournal then
			local _, _, _, _, _, _, _, _, _, _, isCollected = C_MountJournal.GetMountInfoByID(value)
			return isCollected or false
		end
	elseif actionType == "battlepet" then
		if C_PetJournal then
			local speciesID = C_PetJournal.GetPetInfoByPetID(value)
			return speciesID ~= nil
		end
	elseif actionType == "macro" then
		if type(value) == "string" and string.sub(value, 1, 1) == "/" then
			return true
		end
		-- An Addons slot with no command assigned yet is still a valid button —
		-- it just does nothing until the user picks a slash command. Treat it as
		-- known so it isn't filtered out of the interface.
		if value == nil or value == "" then
			return true
		end
		return GetMacroInfo(value) ~= nil
	elseif actionType == "equipmentset" then
		if C_EquipmentSet then
			return C_EquipmentSet.GetEquipmentSetID(value) ~= nil
		end
	elseif actionType == "equipped" then
		return GetInventoryItemID("player", value) ~= nil
	elseif actionType == "raidmarker" or actionType == "worldmarker" or actionType == "uipanel" then
		return true
	elseif actionType == "misc" then
		-- For dynamic groups, these misc sub-types have knowable availability.
		-- HasExtraActionBar() checks if the bar is currently active, not just if the slot has data.
		-- HasAction() retains stale data after the bar disappears, so we can't use it here.
		if value == "extrabutton" then
			return HasExtraActionBar and HasExtraActionBar() or false
		elseif value == "zoneability" then
			-- Use the shared, C_ZoneAbility-backed check. The button alone is unreliable:
			-- child buttons keep a stale .spellID and stay :IsShown() after the zone
			-- ability goes away (e.g. exiting the G-99 Breakneck), which left this slot
			-- stuck visible. Wise:IsZoneAbilityActive cross-checks GetActiveAbilities().
			if Wise.IsZoneAbilityActive then
				return Wise:IsZoneAbilityActive()
			end
			-- Fallback (shouldn't happen — GUI.lua defines it): legacy shown-only check.
			local zoneFrame = _G["ZoneAbilityFrame"]
			if not zoneFrame or not zoneFrame.SpellButtonContainer then
				return false
			end
			local children = { zoneFrame.SpellButtonContainer:GetChildren() }
			for _, child in ipairs(children) do
				if child.spellID and child:IsShown() then
					return true
				end
			end
			return false
		elseif value == "overridebar" or value == "possessbar" then
			return (HasOverrideActionBar and HasOverrideActionBar())
				or (HasVehicleActionBar and HasVehicleActionBar())
				or (HasTempShapeshiftActionBar and HasTempShapeshiftActionBar())
				or false
		elseif type(value) == "string" and string.sub(value, 1, 11) == "spec_equip_" then
			local slotIdx = tonumber(string.sub(value, 12))
			if slotIdx and WiseDB and WiseDB.specEquipSlots then
				local slot = WiseDB.specEquipSlots[slotIdx]
				if slot and slot.class then
					local _, playerClass = UnitClass("player")
					if slot.class ~= playerClass then
						return false
					end
				end
			end
		end
		return true
	elseif actionType == "interface" then
		return WiseDB and WiseDB.groups and WiseDB.groups[value] ~= nil
	elseif actionType == "action" then
		return tonumber(value) and HasAction(tonumber(value)) or true
	elseif actionType == "empty" then
		return true
	end

	return true
end

-- Secret-value-safe readers (core/cooldown/SecretValues.lua, loaded before this
-- file). Bound once: IsActionOnCooldown runs per slot on every dynamic refresh.
local SafeReadField = Wise.CooldownUtil.SafeReadField
local SafeReadFlag = Wise.CooldownUtil.SafeReadFlag
local CleanSecretNumber = Wise.CooldownUtil.CleanSecretNumber

-- A cooldown at or under this length is treated as the global cooldown.
local GCD_WINDOW = 1.5
-- The global cooldown's own spell; its isActive flag says whether a GCD is running.
local GCD_SPELL_ID = 61304

local function TimesOnCooldown(start, duration)
	if duration <= GCD_WINDOW then
		return false
	end
	return (start + duration) - GetTime() > GCD_WINDOW
end

-- On-cooldown verdict for a SpellCooldownInfo, ignoring the GCD.
-- Returns onCooldown, known. known=false means the client hid everything the
-- verdict needs; onCooldown is then false, the answer this function always gave.
--
-- 12.x can make startTime/duration secret ("SecretWhenCooldownsRestricted" in
-- Blizzard's API docs). The old code compared them inside a pcall, so a secret
-- made the comparison throw and EVERY spell read "off cooldown" -- the waterfall
-- icon, dynamic-group filtering and the indicator "available"/"cooldown"
-- metrics all believed it. isActive and isOnGCD are documented NeverSecret, so
-- the yes/no answer survives when the remaining time does not. Difference from
-- the timed path: with flags only, a spell's own cooldown counts until it ends
-- rather than until its last 1.5s.
local function SpellInfoOnCooldown(info)
	local start = CleanSecretNumber(SafeReadField(info, "startTime"))
	local duration = CleanSecretNumber(SafeReadField(info, "duration"))
	if start and duration then
		return TimesOnCooldown(start, duration), true
	end
	local active = SafeReadFlag(info, "isActive")
	if active == false then
		return false, true
	elseif active == nil then
		return false, false
	end
	-- Something is running on this spell. With no GCD running, it can only be
	-- the spell's own cooldown.
	local gcdInfo = C_Spell.GetSpellCooldown(GCD_SPELL_ID)
	if gcdInfo and SafeReadFlag(gcdInfo, "isActive") == false then
		return true, true
	end
	-- A GCD is running too, so the spell's own flag decides. Blizzard notes
	-- isOnGCD is only guaranteed fresh inside SPELL_UPDATE_COOLDOWN; a stale
	-- value can mislead only until that GCD ends, when the check above takes over.
	local onGCD = SafeReadFlag(info, "isOnGCD")
	if onGCD == nil then
		return false, false
	end
	return not onGCD, true
end

-- Items carry no never-secret flags, so a hidden time is simply unknown.
local function ItemOnCooldown(itemID)
	local start, duration = C_Item.GetItemCooldown(itemID)
	start, duration = CleanSecretNumber(start), CleanSecretNumber(duration)
	if start and duration then
		return TimesOnCooldown(start, duration), true
	end
	return false, false
end

-- Is the action on cooldown, ignoring the GCD (> 1.5s remaining)?
-- Returns onCooldown, known. Callers that only read the first value get the same
-- "false when unknown" default as before; callers that must not guess (indicator
-- rules) check `known`. See SpellInfoOnCooldown for the secret-value handling.
function Wise:IsActionOnCooldown(actionType, value, actionData)
	if actionType == "spell" then
		local spellID = value
		if type(value) == "string" then
			local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(value)
			if info then
				spellID = info.spellID
			end
		end
		spellID = tonumber(spellID)
		if spellID then
			local overrideID = Wise:GetOverrideSpellID(spellID)
			-- Wise.ReadSpellCooldown (core/GUI.lua) shares one read per spell per
			-- frame with the cooldown sweep; the dynamic refresh calls this per slot.
			local read = Wise.ReadSpellCooldown or C_Spell.GetSpellCooldown
			local info = read(overrideID or spellID)
			if info then
				return SpellInfoOnCooldown(info)
			end
		end
	elseif actionType == "item" or actionType == "toy" then
		local itemID = tonumber(value)
		if itemID then
			return ItemOnCooldown(itemID)
		end
	end
	-- Mounts and other action types have no cooldown worth filtering on.
	return false, true
end

-- Extract the runnable macro body for an action so its GCD can be judged by what
-- it actually casts. Handles saved WoW macros (type "macro", value = index) and
-- the configurator's inline macros (type "misc"/value "custom_macro", or any
-- action carrying a .macroText). Returns "" when there's no body to inspect.
local function GetActionMacroBody(actionType, value, actionData)
	if actionData and type(actionData.macroText) == "string" and actionData.macroText ~= "" then
		return actionData.macroText
	end
	if actionType == "macro" then
		local idx = tonumber(value)
		if idx and GetMacroBody then
			local body = GetMacroBody(idx)
			if body and body ~= "" then
				return body
			end
		end
		if idx and GetMacroInfo then
			local _, _, body = GetMacroInfo(idx)
			if body and body ~= "" then
				return body
			end
		end
	end
	return ""
end

-- actionData (optional) is the full action record; it lets macro-type actions be
-- judged by their actual /cast or /use line rather than assumed off-GCD. A macro
-- that only targets/focuses/stops-casting stays off-GCD; one that casts a spell
-- inherits that spell's GCD.
function Wise:GetCastTimeText(actionType, value, actionData)
	local spellID

	-- Resolve macros (saved or inline) down to the spell/item they actually
	-- cast, if any, so the GCD reflects the embedded action. A macro with no
	-- castable line falls through and is treated as off-GCD below.
	local isMacroAction = actionType == "macro"
		or (actionType == "misc" and value == "custom_macro")
		or (actionData and type(actionData.macroText) == "string" and actionData.macroText ~= "")
	if isMacroAction then
		local body = GetActionMacroBody(actionType, value, actionData)
		if body ~= "" then
			local rType, rID, _, feedback = Wise:ResolveMacroData(body)
			if feedback == "ping" then
				-- /pingspell Fireball pings the spell, it never casts it: instant, off-GCD.
				return "Inst", "Off-GCD", true
			elseif rType == "spell" then
				-- Recurse with the resolved spell so cast time + GCD come from it.
				return Wise:GetCastTimeText("spell", rID)
			elseif rType == "item" then
				return Wise:GetCastTimeText("item", rID)
			end
		end
		-- No castable line (pure /target, /focus, /stopcasting, …): off-GCD.
		return "Inst", "Off-GCD", true
	end

	if actionType == "spell" then
		-- Resolve overrides for accurate cast time (e.g. Maul -> Raze)
		local resolvedValue = Wise:GetOverrideSpellID(value) or value
		if type(resolvedValue) == "number" then
			spellID = resolvedValue
		elseif type(resolvedValue) == "string" and C_Spell and C_Spell.GetSpellInfo then
			local info = C_Spell.GetSpellInfo(resolvedValue)
			if info then
				spellID = info.spellID
			end
		end
	elseif actionType == "item" or actionType == "toy" then
		local itemID = tonumber(value)
		if itemID then
			local _, sID = GetItemSpell(itemID)
			if sID then
				spellID = sID
			end
			-- Fallback to C_Item if available
			if not spellID and C_Item and C_Item.GetItemSpell then
				local res = C_Item.GetItemSpell(itemID)
				if res and res.spellID then
					spellID = res.spellID
				end
			end
		end
	elseif actionType == "equipped" then
		local slotID = value
		local itemID = GetInventoryItemID("player", slotID)
		if itemID then
			local _, sID = GetItemSpell(itemID)
			if sID then
				spellID = sID
			end
		end
	elseif actionType == "mount" then
		if C_MountJournal then
			local _, sID = C_MountJournal.GetMountInfoByID(value)
			if sID then
				spellID = sID
			end
		end
	end

	if not spellID then
		-- Items/equipped/toys without a resolvable spell (trinkets, engineering tools, etc.)
		-- are typically off-GCD on-use effects
		if actionType == "item" or actionType == "toy" or actionType == "equipped" then
			return nil, "Off-GCD", true
		end
		return nil, nil, false
	end

	local info = C_Spell.GetSpellInfo(spellID)
	if not info then
		return nil, nil, false
	end

	local castTime = info.castTime
	local gcdMS = 0
	if GetSpellBaseCooldown then
		local _cdMS, _gcdMS = GetSpellBaseCooldown(spellID)
		gcdMS = _gcdMS or 0
	end

	-- Format Cast Time
	local castText
	if castTime == 0 then
		castText = "Inst"
	else
		castText = string.format("%.1fs", castTime / 1000)
	end

	-- Format GCD
	local gcdText
	local isOffGCD = false

	-- Items, toys, and equipped slots are always treated as off-GCD for stacking purposes.
	-- In WoW macros, /use lines (especially conditional ones) don't block subsequent /cast lines.
	if actionType == "item" or actionType == "toy" or actionType == "equipped" then
		isOffGCD = true
	end

	if not gcdMS or gcdMS == 0 or gcdMS < 10 then -- Tolerance for tiny dummy values
		gcdText = "Off-GCD"
		isOffGCD = true
	else
		gcdText = string.format("%.1fs", gcdMS / 1000)
	end

	return castText, gcdText, isOffGCD
end

function Wise:CreateCastReadout(parent)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(1, 20) -- Width will be set dynamically in SetCastReadout

	f.CastTime = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.CastTime:SetTextColor(0.5, 0.5, 0.5)
	f.CastTime:SetJustifyH("RIGHT")

	f.Sep = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.Sep:SetTextColor(0.5, 0.5, 0.5)
	f.Sep:SetText("/")

	f.GCDTime = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.GCDTime:SetTextColor(0.5, 0.5, 0.5)
	f.GCDTime:SetJustifyH("LEFT")

	f.Strike = f:CreateTexture(nil, "OVERLAY")
	f.Strike:SetColorTexture(0.5, 0.5, 0.5, 0.8)
	f.Strike:SetHeight(1)
	f.Strike:SetPoint("LEFT", f.GCDTime, "LEFT", -1, 0)
	f.Strike:SetPoint("RIGHT", f.GCDTime, "RIGHT", 1, 0)
	f.Strike:Hide()

	return f
end

function Wise:SetCastReadout(f, actionType, value, groupName, actionData)
	local castText, gcdText, isOffGCD = Wise:GetCastTimeText(actionType, value, actionData)

	local showGCD = true
	if Wise.GetGroupDisplaySettings then
		local _, _, _, _, _, _, _, _, _, _, _, _, _, sGCD = Wise:GetGroupDisplaySettings(groupName)
		if sGCD ~= nil then
			showGCD = sGCD
		end
	elseif WiseDB and WiseDB.settings then
		if WiseDB.settings.showGCD ~= nil then
			showGCD = WiseDB.settings.showGCD
		end
	end

	if castText then
		f:Show()
		f.CastTime:SetText(castText)
		f.CastTime:Show()

		if showGCD and gcdText then
			f.GCDTime:SetText(gcdText)
			f.GCDTime:Show()
			f.Sep:Show()
			if isOffGCD then
				f.Strike:Show()
			else
				f.Strike:Hide()
			end

			-- Measure text widths and size the frame to fit
			local castW = f.CastTime:GetStringWidth() or 20
			local sepW = f.Sep:GetStringWidth() or 5
			local gcdW = f.GCDTime:GetStringWidth() or 20
			local totalW = castW + 4 + sepW + 4 + gcdW
			f:SetWidth(totalW)

			-- Layout: CastTime | Sep | GCDTime, all inside the frame
			f.CastTime:ClearAllPoints()
			f.CastTime:SetPoint("LEFT", f, "LEFT", 0, 0)
			f.Sep:ClearAllPoints()
			f.Sep:SetPoint("LEFT", f.CastTime, "RIGHT", 4, 0)
			f.GCDTime:ClearAllPoints()
			f.GCDTime:SetPoint("LEFT", f.Sep, "RIGHT", 4, 0)
		else
			f.GCDTime:Hide()
			f.Strike:Hide()
			f.Sep:Hide()

			local castW = f.CastTime:GetStringWidth() or 20
			f:SetWidth(castW)

			f.CastTime:ClearAllPoints()
			f.CastTime:SetPoint("RIGHT", f, "RIGHT", 0, 0)
		end

		return true
	else
		f:Hide()
		return false
	end
end

-- IsSpellPassive helper has been moved to the top of the file

local function IsSpellInMacro(macroText, spellName)
	if not macroText or not spellName then
		return false
	end
	local lowerMacro = string.lower(macroText)
	local lowerSpell = string.lower(spellName)

	local startIdx = string.find(lowerMacro, lowerSpell, 1, true)
	while startIdx do
		local endIdx = startIdx + string.len(lowerSpell) - 1
		local charBefore = startIdx > 1 and string.sub(lowerMacro, startIdx - 1, startIdx - 1) or nil
		local charAfter = endIdx < string.len(lowerMacro) and string.sub(lowerMacro, endIdx + 1, endIdx + 1) or nil

		local beforeOk = not charBefore or not string.match(charBefore, "[%a%d]")
		local afterOk = not charAfter or not string.match(charAfter, "[%a%d]")

		if beforeOk and afterOk then
			return true
		end
		startIdx = string.find(lowerMacro, lowerSpell, endIdx + 1, true)
	end
	return false
end

function Wise:GetActiveRotationSpells()
	local boundSpells = {}
	local boundSpellIDs = {}
	local activeMacroTexts = {}

	if not WiseDB or not WiseDB.groups then
		return boundSpells, boundSpellIDs, activeMacroTexts
	end

	local function AddBoundSpell(value)
		local spellID = tonumber(value)
		local spellName
		if spellID then
			boundSpellIDs[spellID] = true
			spellName = C_Spell.GetSpellName(spellID)
		else
			spellName = value
			local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(value)
			if info and info.spellID then
				boundSpellIDs[info.spellID] = true
			end
		end
		if spellName then
			boundSpells[string.lower(spellName)] = true
		end
	end

	for groupName, group in pairs(WiseDB.groups) do
		if Wise:IsGroupAvailable(groupName) and not group.isWiser then
			if Wise.MigrateGroupToActions then
				Wise:MigrateGroupToActions(group)
			end

			if group.actions then
				for _, slotStates in pairs(group.actions) do
					-- Graph-authored slots (slot configurator) compile every node into
					-- misc/custom_macro states, so their spells never appear as plain
					-- spell states below. Walk the source graph so a spell placed on a
					-- node registers as bound (directly used), not merely macro-referenced.
					if type(slotStates) == "table" and slotStates.graph and type(slotStates.graph.nodes) == "table" then
						for _, node in ipairs(slotStates.graph.nodes) do
							local a = node.action
							if a and a.type == "spell" and a.value and Wise:ShouldLoadAction(a, group) then
								AddBoundSpell(a.value)
							end
						end
					end
					for _, action in ipairs(slotStates) do
						if Wise:ShouldLoadAction(action, group) then
							if action.type == "spell" and action.value then
								AddBoundSpell(action.value)
							elseif
								action.type == "macro" or (action.type == "misc" and action.value == "custom_macro")
							then
								local macroText = ""
								if action.macroText and action.macroText ~= "" then
									macroText = Wise:ExpandMacroTokens(action.macroText) -- or a token never matches a name
								elseif action.value then
									if string.sub(action.value, 1, 1) == "/" then
										macroText = action.value
									else
										if GetMacroBody then
											macroText = GetMacroBody(action.value) or ""
										end
										if macroText == "" and GetMacroInfo then
											local _, _, b = GetMacroInfo(action.value)
											macroText = b or ""
										end
									end
								end
								if macroText ~= "" then
									table.insert(activeMacroTexts, macroText)
								end
							end
						end
					end
				end
			end
		end
	end

	return boundSpells, boundSpellIDs, activeMacroTexts
end

function Wise:CreateEmbeddedPicker(parent)
	local ep = Wise.EmbeddedPicker

	-- If picker elements already exist and are parented to this container, just show them
	if ep and ep.parent == parent then
		ep.CategoryBtn:Show()
		ep.FilterFrame:Show()
		ep.Search:Show()
		ep.Scroll:Show()
		ep.CancelBtn:Show()
		Wise:PickerSelectCategory(Wise.PickerCurrentCategory or "Spell")
		return
	end

	-- Build new picker UI into parent
	ep = {}
	ep.parent = parent

	-- Cancel / Back button
	ep.CancelBtn = CreateFrame("Button", nil, parent, "GameMenuButtonTemplate")
	ep.CancelBtn:SetSize(80, 22)
	ep.CancelBtn:SetPoint("TOPLEFT", 10, -20)
	ep.CancelBtn:SetText("< Back")
	ep.CancelBtn:SetScript("OnClick", function()
		Wise.pickingAction = false
		Wise:RefreshPropertiesPanel()
	end)
	tinsert(parent.controls, ep.CancelBtn)

	-- Category dropdown button
	ep.CategoryBtn = CreateFrame("Button", nil, parent, "BackdropTemplate")
	ep.CategoryBtn:SetHeight(24) -- Match standard height
	-- ep.CategoryBtn:SetWidth(200) -- Rmoved fixed width
	ep.CategoryBtn:SetPoint("LEFT", ep.CancelBtn, "RIGHT", 10, 0)
	ep.CategoryBtn:SetPoint("RIGHT", parent, "RIGHT", -10, 0)

	ep.CategoryBtn:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true,
		tileSize = 16,
		edgeSize = 16,
		insets = { left = 4, right = 4, top = 4, bottom = 4 },
	})
	ep.CategoryBtn:SetBackdropColor(0.15, 0.15, 0.15, 1)
	ep.CategoryBtn:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
	tinsert(parent.controls, ep.CategoryBtn)

	ep.CategoryLabel = ep.CategoryBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	ep.CategoryLabel:SetPoint("LEFT", 10, 0)
	ep.CategoryLabel:SetText("Spell")

	local arrow = ep.CategoryBtn:CreateTexture(nil, "OVERLAY")
	arrow:SetSize(16, 16)
	arrow:SetPoint("RIGHT", -5, 0)
	arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")

	-- Category dropdown menu
	ep.CategoryMenu = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	ep.CategoryMenu:SetPoint("TOPLEFT", ep.CategoryBtn, "BOTTOMLEFT", 0, 0)
	ep.CategoryMenu:SetPoint("TOPRIGHT", ep.CategoryBtn, "BOTTOMRIGHT", 0, 0)
	ep.CategoryMenu:SetFrameLevel(parent:GetFrameLevel() + 20)
	ep.CategoryMenu:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true,
		tileSize = 16,
		edgeSize = 16,
		insets = { left = 4, right = 4, top = 4, bottom = 4 },
	})
	ep.CategoryMenu:SetBackdropColor(0.15, 0.15, 0.15, 1)
	ep.CategoryMenu:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
	ep.CategoryMenu:Hide()
	tinsert(parent.controls, ep.CategoryMenu)

	local categories = {
		"Spell",
		"Items",
		"Equipped",
		"Battle pets",
		"Mounts",
		"Macros",
		"Equipment sets",
		"Raid markers",
		"Toys",
		"UI panel",
		"UI Visibility",
		"Skyriding",
		"Professions",
		"Interface",
		"Addons",
		"Miscellaneous",
		"Special Action bars",
		"Transportation",
	}

	local prevItem
	for _, cat in ipairs(categories) do
		local btn = CreateFrame("Button", nil, ep.CategoryMenu)
		btn:SetHeight(20)
		-- Width will be set dynamically or anchored to left/right
		btn:SetPoint("LEFT", 6, 0)
		btn:SetPoint("RIGHT", -6, 0)

		if prevItem then
			btn:SetPoint("TOP", prevItem, "BOTTOM", 0, 0)
		else
			btn:SetPoint("TOP", 0, -6)
		end
		local catText = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		catText:SetPoint("LEFT", 4, 0)
		catText:SetText(cat)

		btn:SetScript("OnEnter", function()
			catText:SetTextColor(1, 0.8, 0)
		end)
		btn:SetScript("OnLeave", function()
			catText:SetTextColor(1, 1, 1)
		end)
		btn:SetScript("OnClick", function()
			Wise:PickerSelectCategory(cat)
			ep.CategoryMenu:Hide()
		end)
		prevItem = btn
	end
	ep.CategoryMenu:SetHeight(#categories * 20 + 12)

	ep.CategoryBtn:SetScript("OnClick", function()
		if ep.CategoryMenu:IsShown() then
			ep.CategoryMenu:Hide()
		else
			ep.CategoryMenu:Show()
		end
	end)

	-- Filter frame (shared by spell filters and collection filters)
	ep.FilterFrame = CreateFrame("Frame", nil, parent)
	ep.FilterFrame:SetSize(280, 24)
	ep.FilterFrame:SetPoint("TOPLEFT", ep.CancelBtn, "BOTTOMLEFT", 0, -8)
	tinsert(parent.controls, ep.FilterFrame)

	-- Spell filter buttons: In-Spec / Off-Spec / All / CDM
	ep.SpellFilterButtons = {}
	local spellFilters = { "In-Spec", "Off-Spec", "All", "CDM" }
	local filterX = 0
	for _, filterName in ipairs(spellFilters) do
		local filterBtn = CreateFrame("Button", nil, ep.FilterFrame, "BackdropTemplate")
		filterBtn:SetSize(68, 22)
		filterBtn:SetPoint("LEFT", filterX, 0)
		filterBtn:SetBackdrop({
			bgFile = "Interface\\Buttons\\WHITE8X8",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true,
			tileSize = 16,
			edgeSize = 12,
			insets = { left = 2, right = 2, top = 2, bottom = 2 },
		})

		filterBtn.label = filterBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		filterBtn.label:SetPoint("CENTER")
		filterBtn.label:SetText(filterName)

		filterBtn.filterName = filterName
		filterBtn:SetScript("OnClick", function(self)
			Wise.PickerSpellFilter = self.filterName
			Wise:UpdatePickerFilterButtons()
			Wise:PickerRefresh(ep.Search:GetText())
		end)

		ep.SpellFilterButtons[filterName] = filterBtn
		filterX = filterX + 70
	end

	-- Collection filter buttons: All / Favorites
	ep.CollectionFilterButtons = {}
	local collFilters = { "All", "Favorites" }
	filterX = 0
	for _, filterName in ipairs(collFilters) do
		local filterBtn = CreateFrame("Button", nil, ep.FilterFrame, "BackdropTemplate")
		filterBtn:SetSize(80, 22)
		filterBtn:SetPoint("LEFT", filterX, 0)
		filterBtn:SetBackdrop({
			bgFile = "Interface\\Buttons\\WHITE8X8",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true,
			tileSize = 16,
			edgeSize = 12,
			insets = { left = 2, right = 2, top = 2, bottom = 2 },
		})

		filterBtn.label = filterBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		filterBtn.label:SetPoint("CENTER")
		filterBtn.label:SetText(filterName)

		filterBtn.filterName = filterName
		filterBtn:SetScript("OnClick", function(self)
			Wise.PickerCollectionFilter = self.filterName
			Wise:UpdatePickerFilterButtons()
			Wise:PickerRefresh(ep.Search:GetText())
		end)

		ep.CollectionFilterButtons[filterName] = filterBtn
		filterX = filterX + 82
	end

	-- Macro filter buttons: All / Global / Character
	ep.MacroFilterButtons = {}
	local macroFilters = { "All", "Global", "Character" }
	filterX = 0
	for _, filterName in ipairs(macroFilters) do
		local filterBtn = CreateFrame("Button", nil, ep.FilterFrame, "BackdropTemplate")
		filterBtn:SetSize(80, 22)
		filterBtn:SetPoint("LEFT", filterX, 0)
		filterBtn:SetBackdrop({
			bgFile = "Interface\\Buttons\\WHITE8X8",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true,
			tileSize = 16,
			edgeSize = 12,
			insets = { left = 2, right = 2, top = 2, bottom = 2 },
		})

		filterBtn.label = filterBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		filterBtn.label:SetPoint("CENTER")
		filterBtn.label:SetText(filterName)

		filterBtn.filterName = filterName
		filterBtn:SetScript("OnClick", function(self)
			Wise.PickerMacroFilter = self.filterName
			Wise:UpdatePickerFilterButtons()
			Wise:PickerRefresh(ep.Search:GetText())
		end)

		ep.MacroFilterButtons[filterName] = filterBtn
		filterX = filterX + 82
	end

	-- Search box
	ep.Search = CreateFrame("EditBox", nil, parent, "SearchBoxTemplate")
	ep.Search:SetHeight(20)
	-- ep.Search:SetSize(210, 20) -- Width dynamic now
	ep.Search:SetPoint("TOPLEFT", ep.FilterFrame, "BOTTOMLEFT", 5, -6) -- Indent slightly for search icon? Standard SearchBox has inset.
	-- Actually standard SearchBoxTemplate usually usually needs some width.
	-- Let's stick to sticking to left.
	-- The SearchBoxTemplate has the magnifying glass on the left.
	-- If we align TOPLEFT to FilterFrame BOTTOMLEFT, it should be fine.

	-- Correction: SearchBoxTemplate texture often extends a bit.
	-- Let's just use 0,-6.
	ep.Search:SetPoint("TOPLEFT", ep.FilterFrame, "BOTTOMLEFT", 0, -4)
	ep.Search:SetPoint("RIGHT", parent, "RIGHT", -10, 0)

	local function UpdateSearchInstructions(self)
		local instr = self.Instructions
		if not instr then
			for _, region in ipairs({ self:GetRegions() }) do
				if
					region:IsObjectType("FontString") and (region:GetText() == SEARCH or region:GetText() == "Search")
				then
					instr = region
					self.Instructions = region
					break
				end
			end
		end
		if instr then
			instr:SetShown(self:GetText() == "")
		end
	end

	ep.Search:HookScript("OnTextChanged", function(self)
		UpdateSearchInstructions(self)
		Wise:PickerRefresh(self:GetText())
	end)

	ep.Search:HookScript("OnEditFocusGained", function(self)
		UpdateSearchInstructions(self)
	end)

	ep.Search:HookScript("OnEditFocusLost", function(self)
		UpdateSearchInstructions(self)
	end)

	UpdateSearchInstructions(ep.Search)
	tinsert(parent.controls, ep.Search)

	-- Scroll list
	ep.Scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
	ep.Scroll:SetPoint("TOPLEFT", ep.Search, "BOTTOMLEFT", 0, -4)
	ep.Scroll:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -25, 10)
	tinsert(parent.controls, ep.Scroll)

	ep.Content = CreateFrame("Frame", nil, ep.Scroll)
	ep.Content:SetSize(200, 400)
	ep.Scroll:SetScrollChild(ep.Content)

	Wise.EmbeddedPicker = ep
	Wise.PickerSpellFilter = Wise.PickerSpellFilter or "In-Spec"
	Wise.PickerCollectionFilter = Wise.PickerCollectionFilter or "All"
	Wise.PickerMacroFilter = Wise.PickerMacroFilter or "All"

	Wise:PickerSelectCategory("Spell")
end

function Wise:UpdatePickerFilterButtons()
	local ep = Wise.EmbeddedPicker
	if not ep then
		return
	end

	-- Spell filter buttons
	for filterName, btn in pairs(ep.SpellFilterButtons) do
		if filterName == Wise.PickerSpellFilter then
			btn:SetBackdropColor(0.2, 0.5, 0.8, 1)
			btn.label:SetTextColor(1, 1, 1)
		else
			btn:SetBackdropColor(0.15, 0.15, 0.15, 1)
			btn.label:SetTextColor(0.7, 0.7, 0.7)
		end
	end

	-- Collection filter buttons
	for filterName, btn in pairs(ep.CollectionFilterButtons) do
		if filterName == Wise.PickerCollectionFilter then
			btn:SetBackdropColor(0.2, 0.5, 0.8, 1)
			btn.label:SetTextColor(1, 1, 1)
		else
			btn:SetBackdropColor(0.15, 0.15, 0.15, 1)
			btn.label:SetTextColor(0.7, 0.7, 0.7)
		end
	end

	-- Macro filter buttons
	for filterName, btn in pairs(ep.MacroFilterButtons) do
		if filterName == Wise.PickerMacroFilter then
			btn:SetBackdropColor(0.2, 0.5, 0.8, 1)
			btn.label:SetTextColor(1, 1, 1)
		else
			btn:SetBackdropColor(0.15, 0.15, 0.15, 1)
			btn.label:SetTextColor(0.7, 0.7, 0.7)
		end
	end
end

function Wise:OpenPicker(callback)
	Wise.pickingAction = true
	Wise.PickerCallback = callback
	Wise.PickerCurrentCategory = "Spell"
	Wise:RefreshPropertiesPanel()
end

function Wise:PickerSelectCategory(catName)
	Wise.PickerCurrentCategory = catName
	local ep = Wise.EmbeddedPicker
	if not ep then
		return
	end

	if ep.CategoryLabel then
		ep.CategoryLabel:SetText(catName)
	end

	-- Show/hide appropriate filter buttons
	local isSpell = (catName == "Spell")
	local isCollection = (catName == "Mounts" or catName == "Battle pets" or catName == "Toys")
	local isMacro = (catName == "Macros")

	for _, btn in pairs(ep.SpellFilterButtons) do
		if isSpell then
			btn:Show()
		else
			btn:Hide()
		end
	end
	for _, btn in pairs(ep.CollectionFilterButtons) do
		if isCollection then
			btn:Show()
		else
			btn:Hide()
		end
	end
	for _, btn in pairs(ep.MacroFilterButtons) do
		if isMacro then
			btn:Show()
		else
			btn:Hide()
		end
	end

	if isSpell then
		ep.FilterFrame:SetSize(280, 24)
		Wise:UpdatePickerFilterButtons()
	elseif isCollection then
		ep.FilterFrame:SetSize(170, 24)
		Wise.PickerCollectionFilter = Wise.PickerCollectionFilter or "All"
		Wise:UpdatePickerFilterButtons()
	elseif isMacro then
		ep.FilterFrame:SetSize(250, 24)
		Wise.PickerMacroFilter = Wise.PickerMacroFilter or "All"
		Wise:UpdatePickerFilterButtons()
	else
		ep.FilterFrame:SetSize(220, 1)
	end

	Wise:PickerRefresh(ep.Search and ep.Search:GetText() or "")
	if ep.Scroll then
		ep.Scroll:SetVerticalScroll(0)
	end
end

function Wise:PickerRefresh(filter)
	local ep = Wise.EmbeddedPicker
	if not ep or not ep.Content then
		return
	end

	local container = ep.Content
	filter = filter and filter ~= "" and string.lower(filter) or nil

	if container.buttons then
		for _, btn in pairs(container.buttons) do
			btn:Hide()
		end
	else
		container.buttons = {}
	end

	local items = {}
	local catKey = string.gsub(Wise.PickerCurrentCategory, " ", "")
	local method = Wise["Get" .. catKey]
	if method then
		local favoritesOnly = (Wise.PickerCollectionFilter == "Favorites")
		local macroCategory = (Wise.PickerMacroFilter or "All")
		if catKey == "Macros" then
			items = method(Wise, filter, macroCategory)
		else
			items = method(Wise, filter, favoritesOnly)
		end
	end

	local boundSpells, boundSpellIDs, activeMacroTexts
	if Wise.PickerCurrentCategory == "Spell" then
		boundSpells, boundSpellIDs, activeMacroTexts = Wise:GetActiveRotationSpells()
	end

	local btnHeight = 32
	local btnWidth = container:GetParent():GetWidth() - 20
	if btnWidth < 100 then
		btnWidth = 200
	end
	local padding = 2
	local y = 0

	for i, data in ipairs(items) do
		local btn = container.buttons[i]
		if not btn then
			btn = CreateFrame("Button", nil, container, "BackdropTemplate")
			btn:SetSize(btnWidth, btnHeight)

			btn.iconFrame = CreateFrame("Button", nil, btn)
			btn.iconFrame:SetSize(24, 24)
			btn.iconFrame:SetPoint("LEFT", 14, 0)
			btn.iconFrame:EnableMouse(false)

			btn.dot = btn:CreateTexture(nil, "OVERLAY")
			btn.dot:SetSize(6, 6)
			btn.dot:SetPoint("CENTER", btn, "LEFT", 8, 0)
			btn.dot:SetTexture("Interface\\Buttons\\WHITE8X8")

			local mask = btn:CreateMaskTexture()
			mask:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
			mask:SetAllPoints(btn.dot)
			btn.dot:AddMaskTexture(mask)
			btn.dot:Hide()

			btn.icon = btn.iconFrame:CreateTexture(nil, "ARTWORK")
			btn.icon:SetAllPoints()
			btn.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

			if Wise.MasqueGroup then
				Wise.MasqueGroup:AddButton(btn.iconFrame, { Icon = btn.icon })
			end

			btn.castReadout = Wise:CreateCastReadout(btn)
			btn.castReadout:SetPoint("RIGHT", -10, 0)

			btn.label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			btn.label:SetPoint("LEFT", btn.iconFrame, "RIGHT", 8, 0)
			btn.label:SetPoint("RIGHT", -4, 0)
			btn.label:SetJustifyH("LEFT")

			btn:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")

			btn:SetScript("OnEnter", function(self)
				Wise:ShowActionTooltip(self, self.data.type, self.data.value, self.data, "ANCHOR_RIGHT")
			end)
			btn:SetScript("OnLeave", function()
				GameTooltip:Hide()
			end)

			btn:SetScript("OnClick", function(self)
				if Wise.PickerCallback then
					local extra = {}
					if self.data.icon then
						extra.icon = self.data.icon
					end
					if self.data.name then
						extra.name = self.data.name
					end
					if self.data.category then
						extra.category = self.data.category
					end
					if self.data.sourceSpecID then
						extra.sourceSpecID = self.data.sourceSpecID
					end
					if self.data.conditions then
						extra.conditions = self.data.conditions
					end
					if self.data.addonName then
						extra.addonName = self.data.addonName
					end
					if self.data.availableCommands then
						extra.availableCommands = self.data.availableCommands
					end
					-- Alternate entry points the properties picker offers
					-- alongside the plain slash commands
					extra.optionsCommand = self.data.optionsCommand
					extra.optionsLabel = self.data.optionsLabel
					extra.compartmentCommand = self.data.compartmentCommand
					extra.compartmentLabel = self.data.compartmentLabel
					extra.ldbCommand = self.data.ldbCommand
					extra.ldbLabel = self.data.ldbLabel
					Wise.PickerCallback(self.data.type, self.data.value, extra)
				end
				Wise.pickingAction = false
				Wise:RefreshPropertiesPanel()
			end)

			table.insert(container.buttons, btn)
		end

		btn:SetSize(btnWidth, btnHeight)
		btn:Show()
		btn.data = data
		btn.icon:SetTexture(data.icon)
		btn.label:SetText(data.name or "Unknown")

		-- Update usage dot for spells
		if data.type == "spell" and boundSpells and boundSpellIDs then
			local isBound = false
			local normalizedName = string.lower(data.name or "")
			if boundSpellIDs[data.value] or boundSpells[normalizedName] then
				isBound = true
			end

			if isBound then
				if btn.dot then
					btn.dot:Hide()
				end
			else
				local inMacro = false
				if data.name then
					for _, macroText in ipairs(activeMacroTexts) do
						if IsSpellInMacro(macroText, data.name) then
							inMacro = true
							break
						end
					end
				end

				if btn.dot then
					if inMacro then
						btn.dot:SetVertexColor(1, 0.8, 0) -- Yellow
						btn.dot:Show()
					else
						btn.dot:SetVertexColor(1, 0.2, 0.2) -- Red
						btn.dot:Show()
					end
				end
			end
		else
			if btn.dot then
				btn.dot:Hide()
			end
		end

		local hasReadout = Wise:SetCastReadout(btn.castReadout, data.type, data.value, Wise.selectedGroup, data)
		btn.label:ClearAllPoints()
		btn.label:SetPoint("LEFT", btn.iconFrame, "RIGHT", 8, 0)
		if hasReadout then
			btn.castReadout:ClearAllPoints()
			btn.castReadout:SetPoint("RIGHT", -10, 0)
			btn.label:SetPoint("RIGHT", btn.castReadout, "LEFT", -4, 0)
		else
			btn.castReadout:Hide()
			btn.label:SetPoint("RIGHT", -4, 0)
		end

		btn:SetPoint("TOPLEFT", 0, -y)
		y = y + btnHeight + padding
	end

	container:SetHeight(math.max(y, 10))
end

-- ============================================================================
-- Picker Data Sources (Ported from Picker.lua)
-- ============================================================================
-- NOTE: I am abbreviating these slightly for brevity if they are identical,
-- but I will copy the logic 1:1.

-- Spells the Cooldown Manager tracks as Tracked Buffs / Tracked Bars.
-- These are often passive auras, so we deliberately skip the IsSpellPassive
-- check used for spellbook entries.
function Wise:GetCDMTrackedSpells(filter)
	local spells = {}
	local seen = {}
	if not (C_CooldownViewer and C_CooldownViewer.GetCooldownViewerCategorySet and Enum.CooldownViewerCategory) then
		return spells
	end

	local categories = {
		Enum.CooldownViewerCategory.TrackedBuff,
		Enum.CooldownViewerCategory.TrackedBar,
	}
	for _, category in ipairs(categories) do
		local cooldownIDs = C_CooldownViewer.GetCooldownViewerCategorySet(category)
		if cooldownIDs then
			for _, cooldownID in ipairs(cooldownIDs) do
				local info = C_CooldownViewer.GetCooldownViewerCooldownInfo(cooldownID)
				local spellID = info and info.spellID
				if spellID then
					local displayId = Wise:GetOverrideSpellID(spellID) or spellID
					local name = C_Spell.GetSpellName(displayId)
					local icon = C_Spell.GetSpellTexture(displayId)
					if name and not seen[name] and (not filter or string.find(string.lower(name), filter, 1, true)) then
						seen[name] = true
						table.insert(spells, {
							type = "spell",
							value = spellID,
							name = name,
							icon = icon,
							category = "cdm",
						})
					end
				end
			end
		end
	end

	table.sort(spells, function(a, b)
		return a.name < b.name
	end)
	return spells
end

function Wise:GetSpell(filter)
	if Wise.PickerSpellFilter == "CDM" then
		return Wise:GetCDMTrackedSpells(filter)
	end

	local spells = {}
	local seen = {}
	local currentSpec = GetSpecialization()
	local currentSpecID = currentSpec and GetSpecializationInfo(currentSpec) or nil

	local numSkillLines = C_SpellBook.GetNumSpellBookSkillLines()
	for i = 1, numSkillLines do
		local info = C_SpellBook.GetSpellBookSkillLineInfo(i)
		if info then
			local offset = info.itemIndexOffset
			local count = info.numSpellBookItems
			local skillLineName = info.name
			local specID = info.specID

			local displayCategory = "All"
			local realCategory = "global"
			local sourceSpecID = nil

			if specID and specID == currentSpecID then
				displayCategory = "In-Spec"
				realCategory = "spec"
				sourceSpecID = specID
			elseif specID and specID ~= currentSpecID then
				displayCategory = "Off-Spec"
				realCategory = "spec"
				sourceSpecID = specID
			elseif skillLineName == "General" or skillLineName == "Warbands" then
				displayCategory = "All"
				realCategory = "global"
			else
				-- Class Spells (No SpecID, not General)
				-- We show them in "In-Spec" list because they are usable by current spec
				displayCategory = "In-Spec"
				realCategory = "class"
			end

			local showSpell = false
			if Wise.PickerSpellFilter == displayCategory then
				showSpell = true
			end

			if showSpell then
				for j = 1, count do
					local index = offset + j
					local spellType, spellId = C_SpellBook.GetSpellBookItemType(index, Enum.SpellBookSpellBank.Player)
					-- WoW Forever's spellbook lists every rank of a spell. Offer the
					-- top rank only: it is cast by name, so it keeps up as ranks are
					-- trained. A lower rank is pinned by dragging it from the book.
					local isLowRank = C_SpellBook.IsSpellBookItemLowRank
						and C_SpellBook.IsSpellBookItemLowRank(index, Enum.SpellBookSpellBank.Player)
					if spellType == Enum.SpellBookItemType.Spell and isLowRank ~= true then
						if not IsSpellPassive(spellId) then
							-- Resolve spell overrides for display (e.g. Maul -> Raze)
							local displayId = Wise:GetOverrideSpellID(spellId) or spellId
							local name = C_Spell.GetSpellName(displayId)
							local icon = C_Spell.GetSpellTexture(displayId)
							local description = C_Spell.GetSpellDescription(displayId) or ""
							if
								name
								and (
									not filter
									or string.find(string.lower(name), filter, 1, true)
									or string.find(string.lower(description), filter, 1, true)
								)
							then
								if not seen[name] then
									table.insert(spells, {
										type = "spell",
										value = spellId, -- Store base ID; overrides resolved dynamically
										name = name,
										icon = icon,
										category = realCategory,
										sourceSpecID = sourceSpecID,
									})
									seen[name] = true
								end
							end
						end
					elseif spellType == Enum.SpellBookItemType.Flyout then
						local flyoutID = spellId
						local _, _, numSlots, isKnown = GetFlyoutInfo(flyoutID)
						if isKnown and numSlots > 0 then
							for s = 1, numSlots do
								local flyoutSpellID, overrideSpellID, isKnownSlot = GetFlyoutSlotInfo(flyoutID, s)
								if isKnownSlot and flyoutSpellID then
									local actualSpellID = overrideSpellID or flyoutSpellID
									if not IsSpellPassive(actualSpellID) then
										local sName = C_Spell.GetSpellName(actualSpellID)
										local sIcon = C_Spell.GetSpellTexture(actualSpellID)
										local description = C_Spell.GetSpellDescription(actualSpellID) or ""
										if
											sName
											and (
												not filter
												or string.find(string.lower(sName), filter, 1, true)
												or string.find(string.lower(description), filter, 1, true)
											)
										then
											if not seen[sName] then
												table.insert(spells, {
													type = "spell",
													value = actualSpellID,
													name = sName,
													icon = sIcon,
													category = realCategory,
													sourceSpecID = sourceSpecID,
												})
												seen[sName] = true
											end
										end
									end
								end
							end
						end
					end
				end
			end
		end
	end

	-- Talent-granted actives the spellbook omits (e.g. Hammer of Light, hero-talent
	-- buttons), read from the selected talents by core/TalentSpells.lua. Like the
	-- class spells above they belong to the current spec, so they show under
	-- "In-Spec" and "All" with the "class" category. This replaced a hardcoded
	-- Hammer of Light entry: the enumerator covers it for every class and spec.
	if Wise.TalentSpells and (Wise.PickerSpellFilter == "In-Spec" or Wise.PickerSpellFilter == "All") then
		local seenIDs = {}
		for _, s in ipairs(spells) do
			seenIDs[s.value] = true
		end
		for _, t in ipairs(Wise.TalentSpells.GetActiveSpells()) do
			local name = t.name
			if not seen[name] and not seenIDs[t.spellID] then
				local description = C_Spell.GetSpellDescription(t.spellID) or ""
				if
					not filter
					or string.find(string.lower(name), filter, 1, true)
					or string.find(string.lower(description), filter, 1, true)
				then
					table.insert(spells, {
						type = "spell",
						value = t.spellID,
						name = name,
						icon = t.icon,
						category = "class",
					})
					seen[name] = true
					seenIDs[t.spellID] = true
				end
			end
		end
	end

	-- Manual Exclusions/Inclusions
	if Wise.PickerSpellFilter == "All" then
		-- Assist (often missed by spellbook iterators)
		if not seen["Assist"] then
			local info = C_Spell.GetSpellInfo("Assist")
			if info then
				table.insert(
					spells,
					{ type = "spell", value = "Assist", name = info.name, icon = info.iconID, category = "global" }
				)
				seen["Assist"] = true
			end
		end
		-- Attack
		if not seen["Attack"] then
			local info = C_Spell.GetSpellInfo("Attack")
			if info then
				table.insert(
					spells,
					{ type = "spell", value = "Attack", name = info.name, icon = info.iconID, category = "global" }
				)
				seen["Attack"] = true
			end
		end
		-- Single-Button Assistant
		if not seen["Single-Button Assistant"] then
			local info = C_Spell.GetSpellInfo("Single-Button Assistant")
			if info then
				table.insert(
					spells,
					{ type = "spell", value = info.spellID, name = info.name, icon = info.iconID, category = "global" }
				)
				seen[info.name] = true
			end
		end
	end

	table.sort(spells, function(a, b)
		return a.name < b.name
	end)
	return spells
end

function Wise:GetMacros(filter, categoryFilter)
	local macros = {}
	local numGlobal, numPerChar = GetNumMacros()
	local MAX_ACCOUNT_MACROS = MAX_ACCOUNT_MACROS or 120

	local showGlobal = (categoryFilter == "All" or categoryFilter == "Global")
	local showChar = (categoryFilter == "All" or categoryFilter == "Character")

	-- Global Macros
	if showGlobal then
		for i = 1, numGlobal do
			local name, icon = GetMacroInfo(i)
			if name and (not filter or string.find(string.lower(name), filter, 1, true)) then
				table.insert(macros, { type = "macro", value = name, name = name, icon = icon })
			end
		end
	end

	-- Character Macros
	if showChar then
		for i = 1, numPerChar do
			local index = MAX_ACCOUNT_MACROS + i
			local name, icon = GetMacroInfo(index)
			if name and (not filter or string.find(string.lower(name), filter, 1, true)) then
				table.insert(macros, { type = "macro", value = name, name = name, icon = icon })
			end
		end
	end

	table.sort(macros, function(a, b)
		return a.name < b.name
	end)
	return macros
end

function Wise:GetItems(filter)
	local items = {}
	local seen = {}
	for bag = 0, 4 do
		local numSlots = C_Container.GetContainerNumSlots(bag)
		for slot = 1, numSlots do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and info.itemID then
				local name = C_Item.GetItemNameByID(info.itemID)
				if name and (not filter or string.find(string.lower(name), filter, 1, true)) then
					if not seen[info.itemID] then
						table.insert(items, { type = "item", value = info.itemID, name = name, icon = info.iconFileID })
						seen[info.itemID] = true
					end
				end
			end
		end
	end
	return items
end

function Wise:GetEquipped(filter)
	local items = {}
	local slots = {
		"HeadSlot",
		"NeckSlot",
		"ShoulderSlot",
		"BackSlot",
		"ChestSlot",
		"ShirtSlot",
		"TabardSlot",
		"WristSlot",
		"HandsSlot",
		"WaistSlot",
		"LegsSlot",
		"FeetSlot",
		"Finger0Slot",
		"Finger1Slot",
		"Trinket0Slot",
		"Trinket1Slot",
		"MainHandSlot",
		"SecondaryHandSlot",
	}
	for _, slotName in ipairs(slots) do
		local slotId, texture = GetInventorySlotInfo(slotName)
		if texture then
			if not filter or string.find(string.lower(slotName), filter, 1, true) then
				table.insert(items, { type = "equipped", value = slotId, name = slotName, icon = texture })
			end
		end
	end
	return items
end

function Wise:GetBattlepets(filter, favoritesOnly)
	local items = {}
	if not C_PetJournal then
		return items
	end
	local numPets = C_PetJournal.GetNumPets()
	for i = 1, numPets do
		local petID, speciesID, owned, customName, _, _, _, speciesName, icon = C_PetJournal.GetPetInfoByIndex(i)
		if owned then
			if favoritesOnly and C_PetJournal.PetIsFavorite and not C_PetJournal.PetIsFavorite(petID) then
				-- skip non-favorites
			else
				local name = customName or speciesName
				if name and (not filter or string.find(string.lower(name), filter, 1, true)) then
					table.insert(items, { type = "battlepet", value = petID, name = name, icon = icon })
				end
			end
		end
	end
	return items
end

function Wise:GetMounts(filter, favoritesOnly)
	local items = {}
	if not C_MountJournal then
		return items
	end
	-- Iterate IDs directly to bypass any filters in the mount journal UI
	for i = 1, 4200 do
		local name, spellID, icon, active, isUsable, sourceType, isFavorite, isFactionSpecific, faction, hideOnChar, isCollected, mountID =
			C_MountJournal.GetMountInfoByID(i)

		if name and isCollected then
			local match = true
			if favoritesOnly and not isFavorite then
				match = false
			end

			if match and (not filter or string.find(string.lower(name), filter, 1, true)) then
				table.insert(items, { type = "mount", value = mountID, name = name, icon = icon })
			end
		end
	end
	return items
end

function Wise:GetEquipmentsets(filter)
	local items = {}
	if not C_EquipmentSet then
		return items
	end
	local setIDs = C_EquipmentSet.GetEquipmentSetIDs()
	for _, setID in ipairs(setIDs) do
		local name, icon = C_EquipmentSet.GetEquipmentSetInfo(setID)
		if name and (not filter or string.find(string.lower(name), filter, 1, true)) then
			table.insert(items, { type = "equipmentset", value = name, name = name, icon = icon })
		end
	end
	return items
end

function Wise:GetRaidmarkers(filter)
	local items = {}
	local markers = { "Star", "Circle", "Diamond", "Triangle", "Moon", "Square", "Cross", "Skull" }
	-- Map each marker to its corresponding World Marker (/wm) index
	-- WoW /wm indexes: 1=Square, 2=Triangle, 3=Diamond, 4=Cross, 5=Star, 6=Circle, 7=Moon, 8=Skull
	local wmMap = {
		["Star"] = 5,
		["Circle"] = 6,
		["Diamond"] = 3,
		["Triangle"] = 2,
		["Moon"] = 7,
		["Square"] = 1,
		["Cross"] = 4,
		["Skull"] = 8,
	}

	local iconPath = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_"
	for i, name in ipairs(markers) do
		local unitName = name .. " (Unit)"
		local groundName = name .. " (Ground)"

		if not filter or string.find(string.lower(unitName), filter, 1, true) then
			table.insert(items, { type = "raidmarker", value = i, name = unitName, icon = iconPath .. i })
		end

		if not filter or string.find(string.lower(groundName), filter, 1, true) then
			local wmIndex = wmMap[name]
			table.insert(items, { type = "worldmarker", value = wmIndex, name = groundName, icon = iconPath .. i })
		end
	end
	return items
end

function Wise:GetToys(filter, favoritesOnly)
	local items = {}
	if not C_ToyBox then
		return items
	end
	C_ToyBox.SetCollectedShown(true)
	C_ToyBox.SetUncollectedShown(false)
	for i = 1, C_ToyBox.GetNumFilteredToys() do
		local itemID = C_ToyBox.GetToyFromIndex(i)
		if itemID ~= -1 then
			if favoritesOnly and C_ToyBox.GetIsFavorite and not C_ToyBox.GetIsFavorite(itemID) then
				-- skip non-favorites
			else
				local _, name, icon = C_ToyBox.GetToyInfo(itemID)
				if name and (not filter or string.find(string.lower(name), filter, 1, true)) then
					table.insert(items, { type = "toy", value = itemID, name = name, icon = icon })
				end
			end
		end
	end
	return items
end

function Wise:GetUIVisibility(filter)
	local items = {}
	local elements = {
		{ id = "minimap", name = "Minimap", icon = "Interface\\Icons\\INV_Misc_Spyglass_03" },
		{ id = "micromenu", name = "Micro Menu", icon = "Interface\\Icons\\INV_Misc_EngGizmos_17" },
		{ id = "bags", name = "Bags Bar", icon = "Interface\\Icons\\INV_Misc_Bag_08" },
		{ id = "xpbar", name = "XP Bar", icon = "Interface\\Icons\\Spell_Holy_DivineProvidence" },
		{ id = "repbar", name = "Reputation Bar", icon = "Interface\\Icons\\Achievement_Reputation_01" },
		{ id = "chat", name = "Chat Frame", icon = "Interface\\Icons\\Spell_Holy_Silence" },
		{ id = "objectives", name = "Objective Tracker", icon = "Interface\\Icons\\INV_Misc_Book_07" },
		{ id = "player", name = "Player Frame", icon = "Interface\\Icons\\Achievement_Character_Human_Male" },
		{ id = "target", name = "Target Frame", icon = "Interface\\Icons\\Ability_Hunter_SniperShot" },
		{ id = "buffs", name = "Buffs", icon = "Interface\\Icons\\Spell_Holy_WordFortitude" },
		{ id = "debuffs", name = "Debuffs", icon = "Interface\\Icons\\Spell_Shadow_CurseOfTounges" },
		{ id = "social", name = "Social Button", icon = "Interface\\Icons\\Achievement_GuildPerk_EverybodysFriend" },
		{ id = "chatchannels", name = "Chat Channels", icon = "Interface\\Icons\\Ability_Warrior_RallyingCry" },
		{ id = "quickchat", name = "Quick Chat", icon = "Interface\\Icons\\INV_Misc_ChatBubble" },
		{
			id = "friendlynameplates",
			name = "Friendly Nameplates",
			icon = "Interface\\Icons\\Achievement_ReputationCity_Friendly",
		},
		{ id = "enemynameplates", name = "Enemy Nameplates", icon = "Interface\\Icons\\Ability_Creature_Cursed_02" },
	}

	local states = { "On", "Off", "Toggle" }
	local stateKeys = { On = "show", Off = "hide", Toggle = "toggle" }

	for _, el in ipairs(elements) do
		for _, state in ipairs(states) do
			local fullName = el.name .. ": " .. state
			if not filter or string.find(string.lower(fullName), filter, 1, true) then
				local val = el.id .. ":" .. stateKeys[state]
				table.insert(items, { type = "uivisibility", value = val, name = fullName, icon = el.icon })
			end
		end
	end

	if C_EditMode and C_EditMode.GetLayouts then
		local layoutInfo = C_EditMode.GetLayouts()
		if layoutInfo and layoutInfo.layouts then
			for _, layout in ipairs(layoutInfo.layouts) do
				if layout.layoutName then
					local fullName = "Edit Mode: " .. layout.layoutName
					if not filter or string.find(string.lower(fullName), filter, 1, true) then
						table.insert(items, {
							type = "uivisibility",
							value = "editmode:" .. layout.layoutName,
							name = fullName,
							icon = "Interface\\Icons\\INV_Misc_EngGizmos_17",
						})
					end
				end
			end
		end
	end

	return items
end

function Wise:GetUIpanel(filter)
	local items = {}
	local panels = {
		-- Core Panels
		{ name = "Game Menu", val = "menu", icon = "Interface\\Icons\\INV_Misc_EngGizmos_17" },
		{ name = "Character", val = "character", icon = "Interface\\Icons\\Achievement_Level_100" },
		{ name = "Spellbook", val = "spellbook", icon = "Interface\\Icons\\INV_Misc_Book_09" },
		{ name = "Talents", val = "talents", icon = "Interface\\Icons\\Ability_Marksmanship" },
		{ name = "Specialization", val = "specialization", icon = "Interface\\Icons\\ClassIcon_Warrior" },
		{ name = "Collections", val = "collections", icon = "Interface\\Icons\\MountJournalPortrait" },
		{ name = "Group Finder", val = "groupfinder", icon = "Interface\\Icons\\INV_Helmet_06" },
		{ name = "Adventure Guide", val = "adventureguide", icon = "Interface\\Icons\\INV_Misc_Book_01" },
		{ name = "Achievements", val = "achievements", icon = "Interface\\Icons\\Achievement_Quests_Completed_01" },
		{ name = "Guild", val = "guild", icon = "Interface\\Icons\\Achievement_GuildPerk_MassResurrection" },
		{ name = "Map", val = "map", icon = "Interface\\Icons\\INV_Misc_Map_01" },
		{ name = "Shop", val = "shop", icon = "Interface\\Icons\\WoW_Token01" },
		{ name = "Quest Log", val = "questlog", icon = "Interface\\Icons\\INV_Misc_Book_07" },
		{ name = "Professions", val = "professions", icon = "Interface\\Icons\\Trade_Engineering" },
		{ name = "Housing", val = "housing", icon = "Interface\\Icons\\Garrison_Building_Storehouse" },
		-- Bags
		{ name = "Toggle Backpack", val = "bag_backpack", icon = "Interface\\Icons\\INV_Misc_Bag_08" },
		{ name = "Toggle Bag 1", val = "bag_1", icon = "Interface\\Icons\\INV_Misc_Bag_10_Blue" },
		{ name = "Toggle Bag 2", val = "bag_2", icon = "Interface\\Icons\\INV_Misc_Bag_10_Green" },
		{ name = "Toggle Bag 3", val = "bag_3", icon = "Interface\\Icons\\INV_Misc_Bag_10_Red" },
		{ name = "Toggle Bag 4", val = "bag_4", icon = "Interface\\Icons\\INV_Misc_Bag_10" },
		{ name = "Toggle Reagent Bag", val = "bag_reagent", icon = "Interface\\Icons\\INV_Enchant_DustArcane" },
		{ name = "Open All Bags", val = "bag_all", icon = "Interface\\Icons\\INV_Misc_Bag_17" },
		-- Collection Tabs
		{ name = "Mount Journal", val = "collections_mounts", icon = "Interface\\Icons\\MountJournalPortrait" },
		{ name = "Pet Journal", val = "collections_pets", icon = "Interface\\Icons\\INV_Box_PetCarrier_01" },
		{ name = "Toy Box", val = "collections_toys", icon = "Interface\\Icons\\INV_Misc_Toy_10" },
		{ name = "Heirlooms", val = "collections_heirlooms", icon = "Interface\\Icons\\INV_Misc_Book_01" },
		{ name = "Appearances", val = "collections_appearances", icon = "Interface\\Icons\\INV_Chest_Cloth_17" },
		-- Social
		{ name = "Social Panel", val = "social", icon = "Interface\\Icons\\Ability_Warrior_RallyingCry" },
		{ name = "Friends List", val = "social_friends", icon = "Interface\\Icons\\Ability_Warrior_RallyingCry" },
		{ name = "Who", val = "social_who", icon = "Interface\\Icons\\INV_Misc_GroupLooking" },
		{ name = "Raid", val = "social_raid", icon = "Interface\\Icons\\Ability_TrueShot" },
		-- PVP & Dungeons
		{ name = "PVP Panel", val = "pvp", icon = "Interface\\Icons\\Achievement_BG_WinWSG" },
		{ name = "Dungeons & Raids", val = "dungeons", icon = "Interface\\Icons\\INV_Helmet_06" },
		{ name = "Mythic+", val = "mythicplus", icon = "Interface\\Icons\\INV_Relics_Hourglass" },
		-- Reputation & Currency
		{ name = "Reputation", val = "reputation", icon = "Interface\\Icons\\Achievement_Reputation_01" },
		{ name = "Currency", val = "currency", icon = "Interface\\Icons\\INV_Misc_Coin_01" },
		-- Statistics
		{ name = "Statistics", val = "statistics", icon = "Interface\\Icons\\Achievement_Quests_Completed_01" },
		-- Maps
		{ name = "World Map Size", val = "map_size", icon = "Interface\\Icons\\INV_Misc_Map_01" },
		{ name = "Zone Map", val = "map_zone", icon = "Interface\\Icons\\INV_Misc_Map02" },
		{ name = "Toggle Minimap", val = "map_minimap", icon = "Interface\\Icons\\INV_Misc_Spyglass_03" },
		-- Garrison / Mission Report
		{ name = "Garrison Report", val = "garrison", icon = "Interface\\Icons\\Achievement_Garrison_Horde_PVE" },
		-- Omnium Folio
		{ name = "Omnium Folio", val = "omnium_folio", icon = "Interface\\Icons\\INV_Misc_Book_17" },
	}
	if Wise.IS_FOREVER then
		-- WoW Forever's account-progress panel (Blizzard_LegacySystem).
		table.insert(panels, 4, { name = "Legacy", val = "legacy", icon = "Interface\\Icons\\INV_Misc_Book_11" })
	end
	for _, p in ipairs(panels) do
		if not filter or string.find(string.lower(p.name), filter, 1, true) then
			table.insert(items, { type = "uipanel", value = p.val, name = p.name, icon = p.icon })
		end
	end
	return items
end

function Wise:GetProfessions(filter)
	local items = {}
	local profs = { GetProfessions() }
	local seen = {}

	for _, index in ipairs(profs) do
		if index then
			local name, icon, _, _, numAbilities, spellOffset, skillLine = GetProfessionInfo(index)
			if name then
				-- 1. Main Toggle Button (The "Profession" itself)
				local showMain = true
				if filter and not string.find(string.lower(name), filter, 1, true) then
					showMain = false
				end

				if showMain then
					local macroText = string.format(
						"/run local i=C_TradeSkillUI.GetBaseProfessionInfo(); if i and i.professionID==%d then C_TradeSkillUI.CloseTradeSkill() else C_TradeSkillUI.OpenTradeSkill(%d) end",
						skillLine,
						skillLine
					)

					table.insert(items, {
						type = "macro",
						value = macroText,
						name = name,
						icon = icon,
						category = "Professions",
						tooltipFunc = function()
							GameTooltip:SetText(name .. " (Toggle)")
						end,
					})
					seen[name] = true
				end

				-- 2. Spells
				if numAbilities and spellOffset then
					for j = 1, numAbilities do
						local slotIndex = spellOffset + j
						local spellType, spellID =
							C_SpellBook.GetSpellBookItemType(slotIndex, Enum.SpellBookSpellBank.Player)
						if spellType == Enum.SpellBookItemType.Spell then
							local sName = C_Spell.GetSpellName(spellID)
							local sIcon = C_Spell.GetSpellTexture(spellID)

							if sName and (not filter or string.find(string.lower(sName), filter, 1, true)) then
								-- Avoid duplicate if spell name == profession name (assuming we prefer the toggle macro)
								if sName ~= name then
									if not seen[sName] then
										table.insert(items, {
											type = "spell",
											value = spellID,
											name = sName,
											icon = sIcon,
											category = "Professions",
										})
										seen[sName] = true
									end
								end
							end
						elseif spellType == Enum.SpellBookItemType.Flyout then
							local flyoutID = spellID
							local _, _, numSlots, isKnown = GetFlyoutInfo(flyoutID)
							if isKnown and numSlots > 0 then
								for s = 1, numSlots do
									local flyoutSpellID, overrideSpellID, isKnownSlot = GetFlyoutSlotInfo(flyoutID, s)
									if isKnownSlot and flyoutSpellID then
										local actualSpellID = overrideSpellID or flyoutSpellID
										if not IsSpellPassive(actualSpellID) then
											local sName = C_Spell.GetSpellName(actualSpellID)
											local sIcon = C_Spell.GetSpellTexture(actualSpellID)
											if
												sName
												and (not filter or string.find(string.lower(sName), filter, 1, true))
											then
												if not seen[sName] then
													table.insert(items, {
														type = "spell",
														value = actualSpellID,
														name = sName,
														icon = sIcon,
														category = "Professions",
													})
													seen[sName] = true
												end
											end
										end
									end
								end
							end
						end
					end
				end
			end
		end
	end

	table.sort(items, function(a, b)
		return a.name < b.name
	end)
	return items
end

-- Strip color escapes / trailing whitespace from a TOC Title
local function CleanTitle(title)
	if not title or title == "" then
		return nil
	end
	title = string.gsub(title, "|c%x%x%x%x%x%x%x%x", "")
	title = string.gsub(title, "|r", "")
	title = string.gsub(title, "|T.-|t", "")
	return strtrim(title)
end

-- Build the set of addons that are top-level (deserve their own slot) versus
-- nested modules of another addon (never get a slot).
--
-- No single signal is reliable: of the addons installed here only ~1/3 declare
-- Dependencies, and popular suites (BigWigs) declare none at all. So combine:
--   1. Dependencies/RequiredDeps naming another *installed* addon
--   2. LoadOnDemand modules whose name prefix is an installed addon
--   3. "Parent_Child" folder naming where Parent is itself installed
--   4. Title prefix matching a loaded parent's title (BigWigs [Core])
local function BuildAddonHierarchy()
	local installed = {}
	local titles = {}
	local numAddons = C_AddOns.GetNumAddOns()

	for i = 1, numAddons do
		local name = C_AddOns.GetAddOnInfo(i)
		if name then
			installed[name] = i
			titles[name] = CleanTitle(C_AddOns.GetAddOnMetadata(name, "Title")) or name
		end
	end

	local parentOf = {}

	for name in pairs(installed) do
		local parent

		-- 1. Explicit dependency on an installed addon
		if C_AddOns.GetAddOnDependencies then
			local deps = { C_AddOns.GetAddOnDependencies(name) }
			for _, dep in ipairs(deps) do
				if type(dep) == "string" and installed[dep] and dep ~= name then
					parent = dep
					break
				end
			end
		end

		-- 2/3. Underscore-nested folder whose prefix is an installed addon
		if not parent then
			local prefix = string.match(name, "^(.+)_[^_]+$")
			while prefix and not parent do
				if installed[prefix] and prefix ~= name then
					parent = prefix
				else
					prefix = string.match(prefix, "^(.+)_[^_]+$")
				end
			end
		end

		-- 4. Title-prefix match (BigWigs [Core] -> BigWigs), used when the
		-- folder name gives nothing away.
		if not parent then
			local myTitle = titles[name]
			if myTitle then
				for other, otherTitle in pairs(titles) do
					if
						other ~= name
						and #otherTitle >= 4
						and #myTitle > #otherTitle
						and string.sub(myTitle, 1, #otherTitle) == otherTitle
					then
						-- Only treat as nested if the remainder is a separator +
						-- module name, not just a longer word (Bag vs Bagnon)
						local rest = string.sub(myTitle, #otherTitle + 1)
						if string.match(rest, "^[%s%[%(%-_:|]") then
							parent = other
							break
						end
					end
				end
			end
		end

		if parent then
			parentOf[name] = parent
		end
	end

	-- Collapse chains so a module of a module resolves to the real root
	local rootOf = {}
	for name in pairs(installed) do
		local root, guard = name, 0
		while parentOf[root] and guard < 16 do
			root = parentOf[root]
			guard = guard + 1
		end
		rootOf[name] = root
	end

	return installed, titles, parentOf, rootOf
end

-- Resolve the Settings/Interface options category registered for an addon, if
-- any. Returns a macro body that opens it, plus the category display name.
local function GetOptionsPanelCommand(addonName, title)
	if not (Settings and Settings.OpenToCategory) then
		return nil
	end

	local candidates = { addonName }
	if title and title ~= addonName then
		table.insert(candidates, title)
	end

	for _, want in ipairs(candidates) do
		-- Blizzard matches categories by display name; verify one exists so we
		-- don't hand out a button that silently does nothing.
		if Settings.GetCategory then
			local ok, category = pcall(Settings.GetCategory, want)
			if ok and category then
				return string.format('/run Settings.OpenToCategory("%s")', want), want
			end
		end
	end

	return nil
end

function Wise:GetAddons(filter)
	local items = {}
	local seen = {}
	-- Canonical dedup: one slot per addon, keyed by TOC folder name. LDB and
	-- compartment entries merge into the owning addon's slot instead of adding
	-- their own (previously an addon whose LDB label differed from its Title
	-- produced two slots).
	local slotByAddon = {}

	local installed, addonTitles, parentOf, rootOf = BuildAddonHierarchy()

	-- Map a free-form display name (LDB / compartment label) onto an addon
	-- folder. Titles are filled in first so an exact folder-name match always
	-- wins over another addon's title that happens to collide with it.
	local nameToAddon = {}
	for name, title in pairs(addonTitles) do
		if title then
			nameToAddon[string.lower(title)] = name
		end
	end
	for name in pairs(installed) do
		nameToAddon[string.lower(name)] = name
	end

	-- 1. LibDataBroker — also build icon lookup for use in section 2
	local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
	local ldbIcons = {}
	local ldbClicks = {}
	if ldb then
		for name, dataObj in ldb:DataObjectIterator() do
			local lName = string.lower(name)
			if dataObj.icon then
				ldbIcons[lName] = dataObj.icon
			end
			if dataObj.OnClick then
				ldbClicks[lName] = name
			end
		end
	end

	-- Build addon compartment icon lookup
	local compartmentIcons = {}
	if AddonCompartmentFrame and AddonCompartmentFrame.registeredAddons then
		for _, entry in ipairs(AddonCompartmentFrame.registeredAddons) do
			if entry.text and entry.icon then
				compartmentIcons[string.lower(entry.text)] = entry.icon
			end
		end
	end

	-- 2. All loaded addons (one button per addon)
	-- Pre-calculate Slash commands: collect ALL variants per entry (SLASH_X1, SLASH_X2, etc.)
	local slashCmds = {}
	if SlashCmdList then
		for k, _ in pairs(SlashCmdList) do
			local variants = {}
			for n = 1, 20 do
				local cmdVar = "SLASH_" .. k .. n
				if _G[cmdVar] then
					table.insert(variants, _G[cmdVar])
				else
					break
				end
			end
			if #variants > 0 then
				slashCmds[string.upper(k)] = variants
			end
		end
	end

	-- Keywords that indicate an options/config command (preferred default)
	local optionsKeywords = { "option", "config", "setting", "setup", "menu", "panel", "pref" }
	local function ScoreCommand(cmd)
		local lower = string.lower(cmd)
		for _, kw in ipairs(optionsKeywords) do
			if string.find(lower, kw, 1, true) then
				return 2
			end
		end
		return 1
	end

	-- Initialize user overrides tables
	WiseDB.addonSlashOverrides = WiseDB.addonSlashOverrides or {}
	WiseDB.addonSlashArgs = WiseDB.addonSlashArgs or {}
	-- Commands typed in by the user for addons where none could be detected
	WiseDB.addonCustomCommands = WiseDB.addonCustomCommands or {}

	if C_AddOns and C_AddOns.GetNumAddOns then
		for i = 1, C_AddOns.GetNumAddOns() do
			local addonName = C_AddOns.GetAddOnInfo(i)
			if addonName and not string.find(addonName, "^Blizzard_") and C_AddOns.IsAddOnLoaded(addonName) then
				local title = C_AddOns.GetAddOnMetadata(addonName, "Title") or addonName
				-- Clean up title (remove color codes)
				title = string.gsub(title, "|c%x%x%x%x%x%x%x%x", "")
				title = string.gsub(title, "|r", "")

				local lName = string.lower(title)
				local lAddonName = string.lower(addonName)
				if not filter or string.find(lName, filter, 1, true) or string.find(lAddonName, filter, 1, true) then
					-- Nested modules never get their own map button. Classification
					-- comes from TOC metadata (see BuildAddonHierarchy), not from
					-- iteration order, so it no longer matters which of a suite's
					-- addons the scan reaches first.
					local isSubAddon = parentOf[addonName] ~= nil

					if not isSubAddon and not slotByAddon[addonName] then
						-- Find ALL matching slash commands for this addon
						local allCommands = {}
						local allCommandsSeen = {}
						-- Commands the addon registers itself, as opposed to ones
						-- rolled up from its nested modules. A module's command
						-- must never outrank the addon's own when picking a
						-- default, or BigWigs would default to /bwoptions.
						local ownCommand = {}
						local upperName = string.upper(addonName)
						local upperTitle = string.upper(title)

						-- Direct match
						if slashCmds[upperName] then
							for _, cmd in ipairs(slashCmds[upperName]) do
								if not allCommandsSeen[cmd] then
									table.insert(allCommands, cmd)
									allCommandsSeen[cmd] = true
								end
								ownCommand[cmd] = true
							end
						end

						-- Fuzzy match — only match when the slash command key
						-- contains the addon name/title (command derived from addon),
						-- or the addon name/title contains the full command key AND the
						-- key is long enough to be meaningful (>=4 chars to avoid
						-- short keys like "TI" matching everything)
						local function CollectFuzzy(matchName, matchTitle, isOwn)
							local uName, uTitle = string.upper(matchName), string.upper(matchTitle or matchName)
							for k, variants in pairs(slashCmds) do
								local matched = false
								-- Command key contains addon name (e.g. key "ADVANCEDINTERFACEOPTIONS" contains addon "ADVANCED")
								if string.find(k, uName, 1, true) or string.find(k, uTitle, 1, true) then
									matched = true
								-- Addon name contains command key, but only if key is long enough
								elseif
									#k >= 4
									and (string.find(uName, k, 1, true) or string.find(uTitle, k, 1, true))
								then
									matched = true
								end
								if matched then
									-- Fuzzy matches are ambiguous for ownership: the key
									-- BIGWIGSOPTIONS contains BIGWIGS, so a module's
									-- command would otherwise be credited to the parent.
									-- Only claim it when the key isn't a better (longer)
									-- match for one of this addon's own modules.
									local claimOwn = isOwn
									if claimOwn then
										-- Slash keys drop separators (BigWigs_Options
										-- registers BIGWIGSOPTIONS), so compare with
										-- underscores stripped from the module name.
										for child, root in pairs(rootOf) do
											if root == addonName and child ~= addonName then
												local childKey = string.upper(string.gsub(child, "[_%s]", ""))
												if #childKey >= 4 and string.find(k, childKey, 1, true) then
													claimOwn = false
													break
												end
											end
										end
									end
									for _, cmd in ipairs(variants) do
										if not allCommandsSeen[cmd] then
											table.insert(allCommands, cmd)
											allCommandsSeen[cmd] = true
										end
										if claimOwn then
											ownCommand[cmd] = true
										end
									end
								end
							end
						end

						CollectFuzzy(addonName, title, true)

						-- Roll up commands registered by this addon's nested modules
						-- (BigWigs_Options owns /bwoptions, but only BigWigs has a slot)
						for child, root in pairs(rootOf) do
							if root == addonName and child ~= addonName then
								if slashCmds[string.upper(child)] then
									for _, cmd in ipairs(slashCmds[string.upper(child)]) do
										if not allCommandsSeen[cmd] then
											table.insert(allCommands, cmd)
											allCommandsSeen[cmd] = true
										end
									end
								end
								CollectFuzzy(child, addonTitles[child])
							end
						end

						-- Options panel fallback: an addon with no slash command may
						-- still register a Settings category we can open.
						local optionsCmd, optionsLabel = GetOptionsPanelCommand(addonName, title)

						-- A command the user typed in for an addon we couldn't detect
						local customCmd = WiseDB.addonCustomCommands[addonName]
						if customCmd and customCmd ~= "" and not allCommandsSeen[customCmd] then
							table.insert(allCommands, customCmd)
							allCommandsSeen[customCmd] = true
						end

						-- Every top-level loaded addon gets exactly one slot, even
						-- with no command yet — the properties panel lets the user
						-- assign one. Previously such addons were silently dropped.
						do
							-- Pick the best default. The saved override wins
							-- unconditionally: the old code required it to appear in
							-- the freshly-scanned command list, so a late-registering
							-- addon would fail that guard and the scoring heuristic
							-- would silently overwrite the user's choice.
							local foundCmd = nil
							local userOverride = WiseDB.addonSlashOverrides[addonName]
							if userOverride and userOverride ~= "" then
								foundCmd = userOverride
								if not allCommandsSeen[userOverride] then
									table.insert(allCommands, userOverride)
									allCommandsSeen[userOverride] = true
								end
							elseif #allCommands > 0 then
								-- Score commands and pick the best one (favoring options/config
								-- commands), but rank the addon's own commands above any
								-- rolled up from its nested modules.
								local bestScore = -1
								for _, cmd in ipairs(allCommands) do
									local score = ScoreCommand(cmd)
									if ownCommand[cmd] then
										score = score + 10
									end
									if score > bestScore then
										bestScore = score
										foundCmd = cmd
									end
								end
							elseif optionsCmd then
								foundCmd = optionsCmd
							end

							-- Resolve icon: TOC IconTexture > AddonCompartment > LDB > default
							local icon = C_AddOns.GetAddOnMetadata(addonName, "IconTexture")
							if not icon or icon == "" then
								icon = compartmentIcons[lAddonName] or compartmentIcons[lName]
							end
							if not icon or icon == "" then
								icon = ldbIcons[lAddonName] or ldbIcons[lName]
							end
							if not icon or icon == "" then
								icon = "Interface\\Icons\\INV_Misc_Gear_01"
							end
							local savedArgs = WiseDB.addonSlashArgs[addonName]
							local item = {
								type = "macro",
								value = foundCmd,
								name = title,
								icon = icon,
								category = "Addons",
								addonName = addonName,
								availableCommands = allCommands,
								optionsCommand = optionsCmd,
								optionsLabel = optionsLabel,
								slashArgs = savedArgs,
								hasCommand = foundCmd ~= nil,
							}
							item.tooltipFunc = function()
								local active = item.value
								if active and active ~= "" then
									local shown = active
									if item.slashArgs and item.slashArgs ~= "" then
										shown = active .. " " .. item.slashArgs
									end
									if item.optionsCommand and active == item.optionsCommand then
										GameTooltip:SetText(
											title .. "\nOpens options: " .. (item.optionsLabel or title)
										)
									else
										GameTooltip:SetText(title .. "\nCommand: " .. shown)
									end
								else
									GameTooltip:SetText(
										title .. "\n|cffff8080No command assigned|r\n|cffaaaaaaClick to choose one|r"
									)
								end
							end

							table.insert(items, item)
							slotByAddon[addonName] = item
							seen[lName] = true
							seen[lAddonName] = true
						end
					end
				end
			end
		end
	end

	-- 3. Addons registered in Blizzard's Addon Compartment.
	-- These merge into the owning addon's existing slot when we can identify it,
	-- so a compartment registration no longer produces a second button for an
	-- addon that already has one.
	if AddonCompartmentFrame and AddonCompartmentFrame.registeredAddons then
		for _, entry in ipairs(AddonCompartmentFrame.registeredAddons) do
			if entry.text then
				local name = entry.text
				local lName = string.lower(name)
				local macroText = string.format(
					'/run if AddonCompartmentFrame and AddonCompartmentFrame.registeredAddons then for _, e in ipairs(AddonCompartmentFrame.registeredAddons) do if e.text == "%s" and e.func then e.func("%s", "LeftButton") break end end end',
					name,
					name
				)

				-- Does this belong to an addon that already has a slot?
				local ownerAddon = nameToAddon[lName]
				local ownerRoot = ownerAddon and rootOf[ownerAddon] or nil
				local ownerItem = ownerRoot and slotByAddon[ownerRoot] or nil

				if ownerItem then
					-- Offer it as a selectable command on the owner's slot, and use
					-- it as the default if nothing better was found.
					ownerItem.compartmentCommand = macroText
					ownerItem.compartmentLabel = name
					if not ownerItem.hasCommand and not ownerItem.value then
						ownerItem.value = macroText
						ownerItem.hasCommand = true
					end
				elseif not seen[lName] then
					if not filter or string.find(lName, filter, 1, true) then
						local icon = entry.icon or "Interface\\Icons\\INV_Misc_Gear_01"
						table.insert(items, {
							type = "macro",
							value = macroText,
							name = name,
							icon = icon,
							category = "Addons",
							hasCommand = true,
							tooltipFunc = function()
								GameTooltip:SetText(name .. " (Compartment)")
							end,
						})
						seen[lName] = true
					end
				end
			end
		end
	end

	-- 4. LibDataBroker plugins that did not map onto any addon slot.
	-- LDB objects owned by an addon that already has a slot are attached to it
	-- as an alternate command rather than becoming a duplicate button.
	for lName, displayName in pairs(ldbClicks) do
		local macroText = string.format(
			'/run local o=LibStub("LibDataBroker-1.1"):GetDataObjectByName("%s"); if o and o.OnClick then o.OnClick(UIParent, "LeftButton") end',
			displayName
		)
		local ownerAddon = nameToAddon[lName]
		local ownerRoot = ownerAddon and rootOf[ownerAddon] or nil
		local ownerItem = ownerRoot and slotByAddon[ownerRoot] or nil

		if ownerItem then
			ownerItem.ldbCommand = macroText
			ownerItem.ldbLabel = displayName
			if not ownerItem.hasCommand and not ownerItem.value then
				ownerItem.value = macroText
				ownerItem.hasCommand = true
			end
		elseif not seen[lName] then
			if not filter or string.find(lName, filter, 1, true) then
				table.insert(items, {
					type = "macro",
					value = macroText,
					name = displayName,
					icon = ldbIcons[lName] or "Interface\\Icons\\INV_Misc_EngGizmos_20",
					category = "Addons",
					hasCommand = true,
					tooltipFunc = function()
						GameTooltip:SetText(displayName .. " (LDB Plugin)")
					end,
				})
				seen[lName] = true
			end
		end
	end

	table.sort(items, function(a, b)
		return a.name < b.name
	end)
	return items
end

-- Open the options panel straight onto one addon's slot in the Addons wiser
-- interface, with its action (state 1) selected so the "Slash Command" picker
-- is already on screen. Clicking a command-less Addons button in the world
-- calls this instead of doing nothing — the old behavior was a dead button
-- plus a tooltip telling the user to go find the panel themselves.
function Wise:OpenAddonCommandPicker(addonName, actionName)
	if InCombatLockdown() then
		-- Showing the options frame taints/errors in combat; say so rather than
		-- failing silently on a press the user deliberately made.
		print("|cff00ccffWise|r: Can't open the options panel in combat.")
		return false
	end

	if not Wise.OptionsFrame then
		if not Wise.CreateOptionsFrame then
			return false
		end
		Wise:CreateOptionsFrame()
	end
	if not Wise.OptionsFrame then
		return false
	end

	Wise.OptionsFrame:Show()
	if Wise.SetTab then
		Wise:SetTab("Editor")
	end

	-- Clear any picker overlay left over from a previous session in the panel,
	-- or the properties panel renders that instead of the slot's properties.
	Wise.pickingAction = false
	Wise.pickingCondition = false
	Wise.pickingIcon = false
	Wise.pickingRestrictions = false
	Wise.pickingTalents = false
	Wise.pickingSpecs = false

	Wise.selectedGroup = "Addons"

	-- Locate the slot by addon identity, not by a remembered index: the Addons
	-- group rebuilds its slot list on every scan, so indices shift as addons
	-- load. Fall back to the display name for slots with no addonName
	-- (compartment/LDB-only entries).
	local group = WiseDB and WiseDB.groups and WiseDB.groups["Addons"]
	local foundSlot
	if group and group.actions then
		for slotIdx, states in pairs(group.actions) do
			local action = type(states) == "table" and states[1]
			if action then
				if addonName and action.addonName == addonName then
					foundSlot = slotIdx
					break
				elseif not addonName and actionName and action.name == actionName then
					foundSlot = slotIdx
					break
				end
			end
		end
	end

	Wise.selectedSlot = foundSlot
	-- State 1 is the addon's single action; RenderActionProperties is the view
	-- that carries the slash-command picker (RenderSlotProperties does not).
	Wise.selectedState = foundSlot and 1 or nil

	if Wise.RefreshGroupList then
		Wise:RefreshGroupList()
	end
	if Wise.RefreshActionsView and Wise.OptionsFrame.Middle then
		Wise:RefreshActionsView(Wise.OptionsFrame.Middle.Content)
	end
	if Wise.RefreshPropertiesPanel then
		Wise:RefreshPropertiesPanel()
	end

	if foundSlot then
		Wise:ScrollActionsViewToSlot(foundSlot)
	end

	return foundSlot ~= nil
end

-- Scroll the Middle slot list so the given slot is visible. The Addons list is
-- long (one slot per loaded addon), so selecting a slot off-screen would look
-- like nothing happened.
function Wise:ScrollActionsViewToSlot(slotIdx)
	local f = Wise.OptionsFrame
	local scroll = f and f.Middle and f.Middle.Scroll
	local content = f and f.Middle and f.Middle.Content
	if not scroll or not content or not content.slots then
		return
	end

	local target
	for _, slotFrame in ipairs(content.slots) do
		if slotFrame:IsShown() and slotFrame.slotID == slotIdx then
			target = slotFrame
			break
		end
	end
	if not target then
		return
	end

	-- Slot frames are anchored TOPLEFT of the content frame at a negative y, so
	-- -offsetY is the distance from the top of the scroll range.
	local _, _, _, _, offsetY = target:GetPoint(1)
	if not offsetY then
		return
	end

	-- Run next frame: the scroll range isn't recalculated until after the
	-- refresh that just re-laid-out the content frame has been rendered.
	C_Timer.After(0, function()
		if not scroll:IsShown() then
			return
		end
		local maxScroll = scroll:GetVerticalScrollRange() or 0
		local desired = math.max(0, math.min(-offsetY - 20, maxScroll))
		scroll:SetVerticalScroll(desired)
	end)
end

function Wise:GetSpecialActionbars(filter)
	local items = {}

	local overrideBarName = "Override Bar Button "
	for i = 1, 12 do
		local name = overrideBarName .. i
		if not filter or string.find(string.lower(name), filter, 1, true) then
			-- Override bar action IDs are 133-144
			local actionID = 132 + i
			table.insert(items, {
				type = "action",
				value = actionID,
				name = name,
				icon = "Interface\\Icons\\INV_Misc_QuestionMark",
				category = "Special Action bars",
				conditions = Wise.SpecialBar.OVERRIDE_CONDITIONS,
				exclusive = true,
			})
		end
	end

	local possessBarName = "Possess Bar Button "
	for i = 1, 12 do
		local name = possessBarName .. i
		if not filter or string.find(string.lower(name), filter, 1, true) then
			-- Possess bar usually maps over ActionButton1-12 which map to 1-12 or 121-132
			-- Let's use 121-132 for explicit possess bar slots
			local actionID = 120 + i
			table.insert(items, {
				type = "action",
				value = actionID,
				name = name,
				icon = "Interface\\Icons\\INV_Misc_QuestionMark",
				category = "Special Action bars",
				conditions = "[possessbar][bonusbar:5]",
				exclusive = true,
			})
		end
	end

	if not filter or string.find("leave vehicle", filter, 1, true) then
		table.insert(items, {
			type = "misc",
			value = "leave_vehicle",
			name = "Leave Vehicle",
			icon = "Interface\\Vehicles\\UI-Vehicles-Button-Exit-Up",
			category = "Special Action bars",
		})
	end

	local specialActionMisc = {
		{ name = "Extra Action Button 1", val = "extrabutton", icon = "Interface\\Icons\\Temp" },
		{ name = "Zone Ability", val = "zoneability", icon = "Interface\\Icons\\Temp" },
		{ name = "Override Bar", val = "overridebar", icon = "Interface\\Icons\\Temp" },
		{ name = "Possess Bar", val = "possessbar", icon = "Interface\\Icons\\Temp" },
	}
	for _, m in ipairs(specialActionMisc) do
		if not filter or string.find(string.lower(m.name), filter, 1, true) then
			table.insert(
				items,
				{ type = "misc", value = m.val, name = m.name, icon = m.icon, category = "Special Action bars" }
			)
		end
	end

	return items
end

function Wise:GetMiscellaneous(filter)
	local items = {}
	local misc = {
		{ name = "New Custom Macro", val = "custom_macro", icon = "Interface\\Icons\\Macro_Create" },
		{ name = "Toggle Sound", val = "toggle_sound", icon = "Interface\\AddOns\\Wise\\Media\\SoundToggle.tga" },
		{ name = "Toggle Sound Effects", val = "toggle_sfx", icon = "Interface\\AddOns\\Wise\\Media\\SFXToggle.tga" },
		{ name = "Volume Up", val = "vol_up", icon = "Interface\\AddOns\\Wise\\Media\\VolUp.tga" },
		{ name = "Volume Down", val = "vol_down", icon = "Interface\\AddOns\\Wise\\Media\\VolDown.tga" },
	}
	local numSpecs = GetNumSpecializations()
	for i = 1, numSpecs do
		local id, name, _, icon = GetSpecializationInfo(i)
		if id then
			table.insert(misc, { name = "Activate " .. name, val = "spec_" .. id, icon = icon })
			table.insert(misc, { name = "Loot Spec: " .. name, val = "lootspec_" .. id, icon = icon })
		end
	end
	-- Empty Slot utility — lets users explicitly clear a slot
	if not filter or string.find("empty slot", filter, 1, true) then
		table.insert(
			items,
			{ type = "empty", value = nil, name = "Empty Slot", icon = "Interface\\PaperDoll\\UI-Backpack-EmptySlot" }
		)
	end

	for _, m in ipairs(misc) do
		if not filter or string.find(string.lower(m.name), filter, 1, true) then
			table.insert(items, { type = "misc", value = m.val, name = m.name, icon = m.icon })
		end
	end
	return items
end

-- ============================================================================
-- Options UI: Actions View Checklist
-- ============================================================================

-- This is the new "Middle" panel logic replacing RefreshActionList in Options.lua
function Wise:RefreshActionsView(container)
	local groupName = Wise.selectedGroup

	-- Cleanup
	if container.slots then
		for _, slot in ipairs(container.slots) do
			slot:Hide()
		end
	end
	if container.emptyLabel then
		container.emptyLabel:Hide()
	end
	container.slots = container.slots or {}

	-- Update the sticky AddSlotBtn script to use current groupName
	local addSlotBtn = Wise.OptionsFrame and Wise.OptionsFrame.Middle and Wise.OptionsFrame.Middle.AddSlotBtn

	if addSlotBtn then
		if not groupName or not WiseDB.groups[groupName] then
			addSlotBtn:Disable()
			addSlotBtn:SetScript("OnClick", nil)
			addSlotBtn:SetScript("OnReceiveDrag", nil)
		else
			addSlotBtn:Enable()
			-- Dropping a spell, item, toy, mount, pet, macro, equipment set or
			-- spellbook flyout here makes it a new slot (modules/DragAndDrop.lua).
			addSlotBtn:SetScript("OnReceiveDrag", function()
				Wise:OnDragReceiveNewSlot(groupName)
			end)
			addSlotBtn:SetScript("OnClick", function()
				if GetCursorInfo() then
					Wise:OnDragReceiveNewSlot(groupName)
					return
				end
				-- 1. Determine next slot index
				local group = WiseDB.groups[groupName]
				Wise:MigrateGroupToActions(group)

				local nextSlot = Wise:GetNextNewSlotIndex(group)

				-- 2. Create the empty slot immediately
				if not group.actions[nextSlot] then
					group.actions[nextSlot] = {} -- Empty state list
				end

				-- 3. Select this new slot
				Wise.selectedSlot = nextSlot
				Wise.selectedState = nil

				-- 4. Refresh View to show the new empty slot
				Wise:RefreshActionsView(container)

				-- 5. Open Picker for this new slot
				Wise.pickingAction = true
				Wise.PickerCallback = function(type, value, extra)
					Wise:AddAction(groupName, nextSlot, type, value, nil, extra)
					Wise:RefreshActionsView(container)
					Wise:RefreshPropertiesPanel()
					C_Timer.After(0, function()
						if not InCombatLockdown() then
							Wise:UpdateGroupDisplay(Wise.selectedGroup)
						end
					end)
				end
				Wise.PickerCurrentCategory = "Spell"
				Wise:RefreshPropertiesPanel()
			end)
		end
	end

	if not groupName or not WiseDB.groups[groupName] then
		return
	end

	local group = WiseDB.groups[groupName]
	Wise:MigrateGroupToActions(group)

	local y = -10

	-- Find max slot
	local maxSlot = 0
	for k, v in pairs(group.actions or {}) do
		if type(k) == "number" and k > maxSlot then
			maxSlot = k
		end
	end

	if maxSlot == 0 then
		if not container.emptyLabel then
			container.emptyLabel = container:CreateFontString(nil, "OVERLAY", "GameFontDisable")
			container.emptyLabel:SetText("No slots defined.")
		end
		container.emptyLabel:SetPoint("TOP", 0, y)
		container.emptyLabel:Show()
		return
	end

	-- Render Slots 1 to Max
	-- (User might have gaps if they deleted slot 2 but kept 3. We show them spaced or just iterate?)
	-- "clearly delineated divider between each number."

	local slotIndex = 0

	-- Sort keys to iterate
	local keys = {}
	for k in pairs(group.actions) do
		tinsert(keys, k)
	end
	table.sort(keys)

	for _, sIdx in ipairs(keys) do
		local actions = group.actions[sIdx]

		slotIndex = slotIndex + 1
		local slotFrame = container.slots[slotIndex]

		if not slotFrame then
			slotFrame = CreateFrame("Button", nil, container, "BackdropTemplate")
			slotFrame:SetBackdrop({
				bgFile = "Interface\\Buttons\\WHITE8X8",
				edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
				tile = true,
				tileSize = 16,
				edgeSize = 12,
				insets = { left = 2, right = 2, top = 2, bottom = 2 },
			})
			slotFrame:SetBackdropColor(0.1, 0.1, 0.1, 0.5)
			slotFrame:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)

			slotFrame.Header = slotFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
			slotFrame.Header:SetPoint("TOPLEFT", 5, -5)

			slotFrame.kbLabel = slotFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			slotFrame.kbLabel:SetPoint("TOPRIGHT", -5, -5)
			slotFrame.kbLabel:SetTextColor(1, 1, 1, 1) -- White

			-- State container
			slotFrame.ActionButtons = {}

			-- Add State Button (deprecated): all action editing now happens in the
			-- slot configurator, so this "+" is hidden. The frame is still created so
			-- the cached OnClick/OnReceiveDrag handlers below have a valid target.
			slotFrame.AddStateBtn = CreateFrame("Button", nil, slotFrame, "GameMenuButtonTemplate")
			slotFrame.AddStateBtn:SetSize(20, 20)
			slotFrame.AddStateBtn:SetText("+")
			slotFrame.AddStateBtn:Hide()

			tinsert(container.slots, slotFrame)
		end
		slotFrame:Show()
		slotFrame.slotID = sIdx
		slotFrame.AddStateBtn.slotID = sIdx

		slotFrame.AddStateBtn.slotID = sIdx

		-- Selection Highlight
		if Wise.selectedSlot == sIdx then
			slotFrame:SetBackdropBorderColor(1, 0.8, 0, 1) -- Gold Selected
		else
			slotFrame:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
		end

		-- Slot Drag-to-Reorder (mousedown + movement threshold)
		local capturedVisualIdx = slotIndex
		slotFrame:SetScript("OnMouseDown", function(self, button)
			if button ~= "LeftButton" then
				return
			end
			if reorderDrag.active or reorderDrag.pending then
				return
			end
			local grp = WiseDB.groups[groupName]
			if grp and grp.isLocked then
				return
			end
			if GetCursorInfo() then
				return
			end

			local scale = container:GetEffectiveScale()
			local cx, cy = GetCursorPosition()

			reorderDrag.pending = true
			reorderDrag.dragType = "slot"
			reorderDrag.sourceSlotID = self.slotID
			reorderDrag.sourceVisualIdx = capturedVisualIdx
			reorderDrag.targetVisualIdx = nil
			reorderDrag.container = container
			reorderDrag.sourceFrame = self
			reorderDrag.startX = cx / scale
			reorderDrag.startY = cy / scale

			container:SetScript("OnUpdate", ReorderDrag_OnUpdate)
		end)

		slotFrame.AddStateBtn:SetScript("OnClick", function(self)
			local capturedSlotID = self.slotID
			local type = GetCursorInfo()
			if type then
				Wise:OnDragReceive(groupName, capturedSlotID, true)
			else
				Wise.pickingAction = true
				Wise.PickerCallback = function(type, value, extra)
					-- Pass nil for category so Wise:AddAction resolves it from extra (or defaults to global)
					Wise:AddAction(groupName, capturedSlotID, type, value, nil, extra)
					Wise:RefreshActionsView(container)
					Wise:RefreshPropertiesPanel()
					C_Timer.After(0, function()
						if not InCombatLockdown() then
							Wise:UpdateGroupDisplay(Wise.selectedGroup)
						end
					end)
				end
				Wise.PickerCurrentCategory = "Spell"
				Wise:RefreshPropertiesPanel()
			end
		end)
		slotFrame.AddStateBtn:SetScript("OnReceiveDrag", function(self)
			local capturedSlotID = self.slotID
			Wise:OnDragReceive(groupName, capturedSlotID, true)
		end)

		-- OPTIONS PANEL DRAG AND DROP
		slotFrame:SetScript("OnReceiveDrag", function(self)
			Wise:OnDragReceive(groupName, self.slotID, false)
		end)
		slotFrame:SetScript("OnMouseUp", function(self, button)
			if button ~= "LeftButton" then
				return
			end
			if reorderDrag.active then
				return
			end
			-- If pending (threshold not met), cancel and treat as normal click
			if reorderDrag.pending then
				reorderDrag.pending = false
				reorderDrag.dragType = nil
				reorderDrag.container = nil
				reorderDrag.sourceFrame = nil
				container:SetScript("OnUpdate", nil)
			end
			-- Check if cursor has something to drop
			local type = GetCursorInfo()
			if type then
				Wise:OnDragReceive(groupName, self.slotID, false)
			else
				-- Normal click logic (select slot)
				Wise.selectedSlot = self.slotID
				Wise.selectedState = nil
				Wise.pickingIcon = false
				Wise:RefreshActionsView(container)
				Wise:RefreshPropertiesPanel()
			end
		end)

		local displayActions = actions
		if actions.graph and actions.graph.nodes then
			displayActions = {}
			local orderedNodes = Wise.GetOrderedGraphNodes and Wise:GetOrderedGraphNodes(actions.graph)
				or actions.graph.nodes
			for _, node in ipairs(orderedNodes) do
				local actCopy = {}
				for k, v in pairs(node.action) do
					actCopy[k] = v
				end
				actCopy.conditions = node.condition
				actCopy.nodeId = node.id
				tinsert(displayActions, actCopy)
			end
		end

		local totalStates = #displayActions

		-- Slot Frame Tooltip
		slotFrame:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			local title = Wise:GetSlotDisplayName(group, sIdx)
			GameTooltip:SetText(title, 1, 0.82, 0)
			local kb = Wise:GetKeybind(groupName, sIdx)
			if kb then
				GameTooltip:AddLine("Keybind: |cffffffff" .. kb .. "|r", 0.8, 0.8, 0.8)
			end
			if totalStates == 0 then
				GameTooltip:AddLine("Empty slot — no actions configured.", 0.7, 0.7, 0.7)
			else
				GameTooltip:AddLine(
					totalStates .. (totalStates == 1 and " action" or " actions") .. " configured",
					0.8,
					0.8,
					0.8
				)
			end
			GameTooltip:AddLine("Drag to reorder slots. Click to select.", 0.5, 0.8, 1, true)
			GameTooltip:Show()
		end)
		slotFrame:SetScript("OnLeave", function()
			GameTooltip:Hide()
		end)

		-- Format slot header (show custom name if set)
		local slotDisplayName = Wise:GetSlotDisplayName(group, sIdx)
		if sIdx ~= math.floor(sIdx) then
			slotFrame.Header:SetText(slotDisplayName .. " |cff66ccff(custom)|r")
		else
			slotFrame.Header:SetText(slotDisplayName)
		end

		-- Keybind
		local keyText = Wise:GetKeybind(groupName, sIdx)
		if keyText then
			slotFrame.kbLabel:SetText(keyText)
			slotFrame.kbLabel:Show()
		else
			slotFrame.kbLabel:Hide()
		end

		-- Render States
		local innerY = -25

		-- Cleanup inner buttons
		for _, b in ipairs(slotFrame.ActionButtons) do
			b:Hide()
		end

		for aIdx, action in ipairs(displayActions) do
			local btn = slotFrame.ActionButtons[aIdx]
			if not btn then
				btn = CreateFrame("Button", nil, slotFrame, "BackdropTemplate")
				btn:SetSize(240, 36)
				btn:SetBackdrop({
					bgFile = "Interface\\Buttons\\WHITE8X8",
					edgeFile = nil,
					tile = false,
					tileSize = 0,
					edgeSize = 0,
					insets = { left = 0, right = 0, top = 0, bottom = 0 },
				})
				btn:SetBackdropColor(0.2, 0.2, 0.2, 1)

				btn.iconFrame = CreateFrame("Button", nil, btn)
				btn.iconFrame:SetSize(28, 28)
				btn.iconFrame:SetPoint("LEFT", 4, 0)
				btn.iconFrame:EnableMouse(false)

				btn.icon = btn.iconFrame:CreateTexture(nil, "ARTWORK")
				btn.icon:SetAllPoints()

				if Wise.MasqueGroup then
					Wise.MasqueGroup:AddButton(btn.iconFrame, { Icon = btn.icon })
				end

				btn.castReadout = Wise:CreateCastReadout(btn)

				btn.label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				btn.label:SetJustifyH("LEFT")

				btn.suffix = btn:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
				btn.suffix:SetJustifyH("LEFT")

				btn.errorIcon = btn:CreateTexture(nil, "OVERLAY")
				btn.errorIcon:SetSize(16, 16)
				btn.errorIcon:SetPoint("BOTTOMRIGHT", btn.iconFrame, "BOTTOMRIGHT", 4, -4)
				btn.errorIcon:SetTexture("Interface\\RAIDFRAME\\ReadyCheck-NotReady")
				btn.errorIcon:Hide()

				tinsert(slotFrame.ActionButtons, btn)
			end

			-- Filtering Check
			if Wise:ShouldShowAction(action) then
				btn:Show()
				btn:SetPoint("TOPLEFT", 10, innerY)

				local isValidCond, condErr = Wise:ValidateVisibilityCondition(action.conditions)
				if isValidCond then
					btn.errorIcon:Hide()
					btn.condError = nil
				else
					btn.errorIcon:Show()
					btn.condError = condErr
				end

				local icon = Wise:GetActionIcon(action.type, action.value, action)
				local name = Wise:GetActionName(action.type, action.value, action)

				btn.icon:SetTexture(icon)

				-- Build suffix text from visibility arrays (shared with node cards)
				local suffixText = Wise:GetActionVisibilitySummary(action)

				-- Addon Magic: show addon count as suffix
				if
					action.type == "misc"
					and type(action.value) == "string"
					and action.value:sub(1, 12) == "addon_magic_"
				then
					local amIdx = tonumber(action.value:sub(13))
					if amIdx and WiseDB.addonMagicSlots and WiseDB.addonMagicSlots[amIdx] then
						local count = WiseDB.addonMagicSlots[amIdx].addons and #WiseDB.addonMagicSlots[amIdx].addons
							or 0
						if count == 0 then
							suffixText = "No addons selected"
						elseif count == 1 then
							suffixText = "1 addon"
						else
							suffixText = count .. " addons"
						end

						local amState, amMissing = Wise:GetAddonMagicSlotState(amIdx)
						if amState == "missing" then
							suffixText = suffixText .. " |cffff4040(" .. #amMissing .. " missing)|r"
						end
					end
				end

				-- Handle Layout & Cast Text
				btn.label:ClearAllPoints()
				btn.label:SetPoint("TOPLEFT", btn.iconFrame, "TOPRIGHT", 5, -2)

				local hasReadout = Wise:SetCastReadout(btn.castReadout, action.type, action.value, groupName, action)
				local rightOffset = -15

				if hasReadout then
					btn.castReadout:ClearAllPoints()
					btn.castReadout:SetPoint("RIGHT", rightOffset, 0)
					btn.label:SetPoint("RIGHT", btn.castReadout, "LEFT", -5, 0)
				else
					btn.castReadout:Hide()
					btn.label:SetPoint("RIGHT", rightOffset, 0)
				end

				if isValidCond then
					btn.label:SetText(name)
				else
					btn.label:SetText("|cffff0000" .. name .. "|r")
				end

				btn.suffix:ClearAllPoints()
				btn.suffix:SetPoint("TOPLEFT", btn.label, "BOTTOMLEFT", 0, -1)

				if hasReadout then
					btn.suffix:SetPoint("RIGHT", btn.castReadout, "LEFT", -5, 0)
				else
					btn.suffix:SetPoint("RIGHT", rightOffset, 0)
				end

				if suffixText ~= "" then
					btn.suffix:SetText("|cffaaaaaa(" .. suffixText .. ")|r")
					btn.suffix:Show()
				else
					btn.suffix:SetText("")
					btn.suffix:Hide()
				end

				-- Click to Select (for properties)
				if Wise.selectedSlot == sIdx and Wise.selectedState == aIdx then
					btn:SetBackdropColor(0.5, 0.5, 0.2, 1)
				else
					btn:SetBackdropColor(0.2, 0.2, 0.2, 1)
				end

				local capturedSlotForDrag = sIdx
				local capturedStateForDrag = aIdx
				-- Set only for rows built from a slot graph (see displayActions above);
				-- nil for plain action lists.
				local capturedNodeId = action.nodeId

				btn:SetScript("OnReceiveDrag", function()
					Wise:OnDragReceive(groupName, capturedSlotForDrag, false, capturedStateForDrag)
				end)

				-- State Drag-to-Reorder (mousedown + movement threshold)
				btn:SetScript("OnMouseDown", function(self, button)
					if button ~= "LeftButton" then
						return
					end
					if reorderDrag.active or reorderDrag.pending then
						return
					end
					if GetCursorInfo() then
						return
					end
					local grp = WiseDB.groups[groupName]
					if grp and grp.isLocked then
						return
					end

					local scale = container:GetEffectiveScale()
					local cx, cy = GetCursorPosition()

					reorderDrag.pending = true
					reorderDrag.dragType = "state"
					reorderDrag.sourceSlotID = capturedSlotForDrag
					reorderDrag.sourceStateIdx = capturedStateForDrag
					reorderDrag.targetStateIdx = nil
					reorderDrag.container = container
					reorderDrag.sourceFrame = self
					reorderDrag.startX = cx / scale
					reorderDrag.startY = cy / scale

					container:SetScript("OnUpdate", ReorderDrag_OnUpdate)
				end)
				btn:SetScript("OnMouseUp", function(self, button)
					if button ~= "LeftButton" then
						return
					end
					if reorderDrag.active then
						return
					end
					-- If pending (threshold not met), cancel and treat as normal click
					if reorderDrag.pending then
						reorderDrag.pending = false
						reorderDrag.dragType = nil
						reorderDrag.container = nil
						reorderDrag.sourceFrame = nil
						container:SetScript("OnUpdate", nil)
					end
					-- Normal click / WoW cursor drop
					if GetCursorInfo() then
						Wise:OnDragReceive(groupName, capturedSlotForDrag, false, capturedStateForDrag)
						return
					end
					Wise.selectedSlot = sIdx
					Wise.pickingIcon = false

					-- Node of a visually-configured slot: open the configurator with this
					-- node's Properties already showing. Selecting the state instead would
					-- render a panel holding only this condition and an "Open Slot
					-- Configurator" button, a strict subset of what Properties shows.
					if capturedNodeId then
						Wise.selectedState = nil
						Wise:RefreshActionsView(container)
						Wise:OpenSlotConfiguratorAtNode(groupName, sIdx, capturedNodeId)
						return
					end

					Wise.selectedState = aIdx
					Wise:RefreshActionsView(container)
					Wise:RefreshPropertiesPanel()
				end)

				btn:SetScript("OnEnter", function(self)
					Wise:ShowActionTooltip(self, action.type, action.value, action, "ANCHOR_RIGHT")
					if action.conditions and action.conditions ~= "" then
						GameTooltip:AddLine(" ")
						GameTooltip:AddLine("Condition: |cff00ccff" .. action.conditions .. "|r", 0.8, 0.8, 0.8, true)
					end
					if self.condError then
						GameTooltip:AddLine(" ")
						GameTooltip:AddLine("Invalid Condition: " .. self.condError, 1, 0.2, 0.2, true)
					end
					GameTooltip:Show()
				end)
				btn:SetScript("OnLeave", function()
					GameTooltip:Hide()
				end)

				innerY = innerY - 38
			else
				-- Hidden
				btn:Hide()
			end
		end

		-- The per-slot "+" (add action) button is intentionally not laid out here;
		-- it stays hidden because action editing now lives in the slot configurator.
		slotFrame.AddStateBtn:Hide()

		-- Sizing
		local slotHeight = math.abs(innerY) + 5
		slotFrame:SetSize(260, slotHeight)

		slotFrame:ClearAllPoints()
		slotFrame:SetPoint("TOPLEFT", 0, y)
		y = y - slotHeight - 10
	end

	-- Hide unused slots
	for k = slotIndex + 1, #container.slots do
		container.slots[k]:Hide()
	end

	container:SetHeight(math.abs(y) + 50)
end

-- Helper to create the Icon Picker UI
function Wise:CreateIconPicker(parent)
	local ip = Wise.IconPicker

	-- If picker elements already exist and are parented to this container, just show them
	if ip and ip.parent == parent then
		ip.Frame:Show()
		ip.Frame.iconSelector:Show()
		ip.Frame.iconSelector:SetSelectedAsset(nil)
		ip.Frame.iconSelector:FocusManualInput()
		return
	end

	-- Build new picker UI into parent
	ip = {}
	ip.parent = parent
	Wise.IconPicker = ip

	-- Cancel / Back button
	ip.CancelBtn = CreateFrame("Button", nil, parent, "GameMenuButtonTemplate")
	ip.CancelBtn:SetSize(80, 22)
	ip.CancelBtn:SetPoint("TOPLEFT", 10, -20)
	ip.CancelBtn:SetText("< Back")
	ip.CancelBtn:SetScript("OnClick", function()
		Wise.pickingIcon = false
		Wise:RefreshPropertiesPanel()
	end)
	-- Start with this button hidden if we want cleaner init, but parent logic handles it

	-- Container for the icon selector widget
	ip.Frame = CreateFrame("Frame", nil, parent)
	ip.Frame:SetPoint("TOPLEFT", 10, -50)
	ip.Frame:SetPoint("BOTTOMRIGHT", -10, 10)
	-- ip.Frame is NOT inserted into parent.controls because we manage it manually in RefreshPropertiesPanel overlay logic

	-- Create IconSelector widget
	-- We assume Wise.exUI is available (attached in Libs/exui/exui.lua)
	if Wise.exUI then
		local isd = Wise.exUI:Create("IconSelector", nil, ip.Frame)
		isd:SetPoint("TOPLEFT", 0, 0)
		isd:SetPoint("BOTTOMRIGHT", 0, 0)
		-- Compute grid dimensions from available space.
		-- ip.Frame padding: 10L+10R, 50T+10B relative to parent.
		-- IconSelector internal padding: 12L+31R (scrollbar), 32T+12B.
		local hostW, hostH = parent:GetWidth(), parent:GetHeight()
		local clipW = hostW - 20 - 43 -- ip.Frame insets + IconSelector padding
		local clipH = hostH - 60 - 44
		local cols = math.max(1, math.floor(clipW / 36))
		local rows = math.max(1, math.floor(clipH / 36))
		isd:SetGridSize(rows, cols)
		isd:SetManualInputHintText("Search icons...")
		isd:Show() -- Ensure it is visible (factory hides it by default)

		isd:SetScript("OnIconSelect", function(_, asset)
			if Wise.PickerCallback then
				Wise.PickerCallback("icon", asset)
				Wise.pickingIcon = false
				Wise:RefreshPropertiesPanel()
			end
		end)

		-- Hide the close button built into IconSelector if we want to rely on our Back button
		-- or keep it. The sample code hides it often.
		if isd.closeButton then
			isd.closeButton:Hide()
		end

		ip.Frame.iconSelector = isd
	else
		local err = ip.Frame:CreateFontString(nil, "OVERLAY", "GameFontRed")
		err:SetPoint("CENTER")
		err:SetText("Error: exUI library not loaded.")
	end
end
