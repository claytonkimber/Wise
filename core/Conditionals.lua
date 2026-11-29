-- Conditionals.lua
local addonName, Wise = ...

local _G = _G
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local string = string
local table = table
local type = type
-- WoW APIs
local GetRealZoneText = GetRealZoneText
local GetInstanceInfo = GetInstanceInfo
local UnitName = UnitName
local UnitClass = UnitClass
-- Namespaced, never the bare globals: those are retail deprecation shims,
-- absent on WoW Forever (see core/Client.lua).
local GetSpecialization = C_SpecializationInfo and C_SpecializationInfo.GetSpecialization
local GetSpecializationInfo = C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo
local UnitLevel = UnitLevel
local UnitRace = UnitRace
local GetBuildInfo = GetBuildInfo
local GetShapeshiftForm = GetShapeshiftForm
local GetActionBarPage = GetActionBarPage
local UnitExists = UnitExists
local UnitFactionGroup = UnitFactionGroup
local IsFalling = IsFalling
local GetUnitSpeed = GetUnitSpeed
local HasPetUI = HasPetUI
local SecureCmdOptionParse = SecureCmdOptionParse
local InCombatLockdown = InCombatLockdown
local C_PvP = C_PvP
local GetWeaponEnchantInfo = GetWeaponEnchantInfo
local PanelTemplates_GetSelectedTab = PanelTemplates_GetSelectedTab
local MailFrame = MailFrame

-- Precompute Action Bar Check String (1-18) to avoid constructing it every frame
local ACTION_BAR_CHECK_STRING
do
	local parts = {}
	for i = 1, 18 do
		table.insert(parts, string.format("[actionbar:%d] %d;", i, i))
	end
	ACTION_BAR_CHECK_STRING = table.concat(parts, " ")
end

-- Comprehensive Whitelist of Valid Visibility Conditionals
-- Includes standard secure macro conditionals and Wise-specific custom keywords.
local VALID_CONDITIONALS = {
	-- Standard WoW Conditionals (SecureStateDriver compatible)
	["actionbar"] = true,
	["bonusbar"] = true,
	["btn"] = true,
	["button"] = true,
	["canexitvehicle"] = true,
	["channeling"] = true,
	["combat"] = true,
	["cursor"] = true,
	["dead"] = true,
	["equipped"] = true,
	["exists"] = true,
	["extrabar"] = true,
	["flyable"] = true,
	["flying"] = true,
	["form"] = true,
	["group"] = true,
	["harm"] = true,
	["help"] = true,
	["indoors"] = true,
	["known"] = true,
	["mod"] = true,
	["modifier"] = true,
	["mounted"] = true,
	["outdoors"] = true,
	["overridebar"] = true,
	["party"] = true,
	["pet"] = true,
	["petbattle"] = true,
	["possessbar"] = true,
	["pvpcombat"] = true,
	["raid"] = true,
	["resting"] = true,
	["spec"] = true,
	["stance"] = true,
	["stealth"] = true,
	["swimming"] = true,
	["talent"] = true,
	["target"] = true,
	["unithasvehicleui"] = true,
	["vehicleui"] = true,
	["worn"] = true,
	["advflyable"] = true,
	["bar"] = true, -- native alias of actionbar
	["shapeshift"] = true,

	-- Target Modifiers (base names)
	["@player"] = true,
	["@target"] = true,
	["@cursor"] = true,
	["@mouseover"] = true,
	["@focus"] = true,
	["@pet"] = true,
	["@vehicle"] = true,
	["@targettarget"] = true,

	-- Wise Custom Conditionals (Handled via Lua/Custom State)
	--
	-- Every entry below must also appear in CUSTOM_VIS_CONDITIONALS in core/GUI.lua,
	-- which is what actually dispatches the token at runtime. A token accepted here
	-- but missing there validates fine, falls through to SecureCmdOptionParse, and
	-- silently evaluates false forever.
	["guildbank"] = true,
	["bank"] = true,
	["mailbox"] = true,
	["auctionhouse"] = true,
	["always"] = true,
	["zoneability"] = true,
	["undermouse"] = true,
	["available"] = true,

	-- Location and character identity.
	["zone"] = true,
	["instance"] = true,
	["in"] = true,
	["me"] = true,
	["level"] = true,
	["race"] = true,
	["game"] = true,
	["horde"] = true,
	["alliance"] = true,
	["mercenary"] = true,
	["merc"] = true,
	["prof"] = true,
	["hero"] = true,
	["holiday"] = true,
	["encounter"] = true,
	["encount"] = true,

	-- Extended content-state conditionals.
	["warbank"] = true,
	["prey"] = true,
	["housereturn"] = true,
	["myth"] = true,
	["coven"] = true,
	["covenant"] = true,
	["uslot"] = true,
	["superflyable"] = true,
	["blockedflyable"] = true,
	["anyflyable"] = true,
	["worldhover"] = true,

	-- Pet and weapon state.
	["havepet"] = true,
	["petcontrol"] = true,
	["imbuedmh"] = true,
	["imbuedoh"] = true,

	-- Combat-sampled (frozen at combat entry, see COMBAT_SAMPLED).
	["moving"] = true,
	["falling"] = true,
	["ready"] = true,
	["have"] = true,
	["buff"] = true,
	["debuff"] = true,
	["ownbuff"] = true,
	["owndebuff"] = true,
	["selfbuff"] = true,
	["selfdebuff"] = true,
	["combo"] = true,
}

-- Built-in Conditionals List
Wise.builtinConditionals = {
	-- Targeted Conditionals
	{ type = "header", text = "Targeted Conditionals (Reference Only)" },
	{ name = "@player", desc = "Cast on yourself", skipeval = true },
	{ name = "@target", desc = "Cast on your current target", skipeval = true },
	{ name = "@cursor", desc = "Cast at the mouse cursor location", skipeval = true },
	{ name = "@mouseover", desc = "Cast on the unit under your mouse", skipeval = true },
	{ name = "@focus", desc = "Cast on your focus target", skipeval = true },
	{ name = "@pet", desc = "Cast on your pet", skipeval = true },
	{ name = "@vehicle", desc = "Cast on your vehicle", skipeval = true },
	{ name = "@targettarget", desc = "Cast on your target's target", skipeval = true },
	{ name = "@boss1", desc = "Cast on boss 1 (also boss2, boss3, etc)", skipeval = true },
	{ name = "@arena1", desc = "Cast on arena enemy 1 (also arena2, arena3, etc)", skipeval = true },
	{ name = "@party1", desc = "Cast on party member 1 (also party2, etc)", skipeval = true },
	{ name = "@raid1", desc = "Cast on raid member 1 (also raid2, etc)", skipeval = true },

	-- Target
	{ type = "header", text = "Evaluated against the temporary target (default: @target)" },
	{ name = "exists", desc = "The unit exists" },
	{ name = "help", desc = "Target is friendly (can assist)" },
	{ name = "harm", desc = "Target is hostile (can attack)" },
	{ name = "dead", desc = "Target is dead" },
	{ name = "party", desc = "Target is in your party" },
	{ name = "raid", desc = "Target is in your raid" },
	{ name = "unithasvehicleui", desc = "Target is in a vehicle" },

	-- Player
	{ type = "header", text = "Evaluated against the player only (always @player)" },
	{ name = "advflyable", desc = "Area supports advanced flying" },
	{ name = "canexitvehicle", desc = "In a vehicle and able to exit" },
	{ name = "channeling", desc = "Channeling any spell" },
	{ name = "channeling:spellName", desc = "Channeling a specific spell", skipeval = true },
	{ name = "combat", desc = "In combat" },
	{ name = "equipped:type", desc = "Item type is equipped", skipeval = true },
	{ name = "worn:type", desc = "Item type is worn (same as equipped)", skipeval = true },
	{ name = "flyable", desc = "Area supports flying" },
	{ name = "flying", desc = "Mounted/Flight form and in the air" },
	-- Forms 1-7
	{ name = "form:1", desc = "Shapeshift form 1" },
	{ name = "form:2", desc = "Shapeshift form 2" },
	{ name = "form:3", desc = "Shapeshift form 3" },
	{ name = "form:4", desc = "Shapeshift form 4" },
	{ name = "form:5", desc = "Shapeshift form 5" },
	{ name = "form:6", desc = "Shapeshift form 6" },
	{ name = "form:7", desc = "Shapeshift form 7" },

	{ name = "group", desc = "In any group" },
	{ name = "group:party", desc = "In a party" },
	{ name = "group:raid", desc = "In a raid" },
	{ name = "indoors", desc = "Player is indoors" },
	{ name = "outdoors", desc = "Player is outdoors" },
	{ name = "known:name", desc = "Knows spell by name", skipeval = true },
	{ name = "known:spellID", desc = "Knows spell by ID", skipeval = true },
	{ name = "mounted", desc = "Player is mounted" },
	{ name = "pet:name", desc = "Pet matches name", skipeval = true },
	{ name = "pet:family", desc = "Pet matches family", skipeval = true },
	{ name = "petbattle", desc = "In a pet battle" },
	{ name = "pvpcombat", desc = "PvP talents are usable" },
	{ name = "resting", desc = "In a rested zone" },
	-- Spec 1-4
	{ name = "spec:1", desc = "Specialization 1 active" },
	{ name = "spec:2", desc = "Specialization 2 active" },
	{ name = "spec:3", desc = "Specialization 3 active" },
	{ name = "spec:4", desc = "Specialization 4 active" },

	{ name = "stealth", desc = "Player is stealthed" },
	{ name = "swimming", desc = "Player is swimming" },

	-- UI
	{ type = "header", text = "Evaluated against the user interface" },
	{ name = "actionbar:n", desc = "Action bar page n is active", skipeval = true },

	-- Bonus Bars (Stances/Forms)
	{ name = "bonusbar:1/2/3/4/5", desc = "Any Bonus Bar is active" },
	{ name = "bonusbar:1", desc = "Bonus Bar 1 (Stealth / Cat Form)" },
	{ name = "bonusbar:2", desc = "Bonus Bar 2 (Tree of Life / Spirit)" },
	{ name = "bonusbar:3", desc = "Bonus Bar 3 (Bear Form)" },
	{ name = "bonusbar:4", desc = "Bonus Bar 4 (Moonkin Form)" },
	{ name = "bonusbar:5", desc = "Bonus Bar 5 (Dragonriding / Skyriding)" },

	{ name = "overridebar", desc = "Override Bar is active (Bar 11)" },
	{ name = "possessbar", desc = "Possess Bar is active (Bar 12)" },
	{ name = "shapeshift", desc = "Shapeshift Bar is active" },
	{ name = "vehicleui", desc = "Vehicle UI is active" },

	{ name = "button:n", desc = "Mouse button n pressed", skipeval = true },
	{ name = "cursor", desc = "Dragging an item/spell" },
	{ name = "extrabar", desc = "Extra action bar is visible" },
	{ name = "modifier", desc = "Any modifier key held" },
	{ name = "mod", desc = "Any modifier key held (alias)" },
	{ name = "mod:shift", desc = "Shift key held" },
	{ name = "mod:ctrl", desc = "Ctrl key held" },
	{ name = "mod:alt", desc = "Alt key held" },
}

-- Extended Wise Conditionals List
Wise.extendedConditionals = {
	{ type = "header", text = "Evaluated against location and player status" },

	-- Location
	{ name = "zone:name", desc = "Real Zone, Sub Zone, or Zone text", skipeval = true },
	{
		name = "instance:type",
		desc = "Instance type: none, party, raid, pvp, arena, scenario, or delve (delve is a Wise-only synonym matching just Delves; scenario still matches all scenario content)",
		skipeval = true,
	},
	{ name = "in:type", desc = "Alias for instance", skipeval = true },

	-- Player Status
	{ name = "me:name", desc = "Player Name, Class, or Class ID", skipeval = true },
	{ name = "spec:id/name", desc = "Specialization ID or Name", skipeval = true },
	{ name = "level:n", desc = "Player level >= n", skipeval = true },
	{ name = "race:name", desc = "Player Race", skipeval = true },
	{ name = "hero", desc = "A hero talent tree is active" },
	{ name = "hero:name", desc = "Active hero talent tree (name or ID)", skipeval = true },
	{
		name = "game:version",
		desc = "Game flavor: modern (retail), remix (Timerunning), forever (WoW Forever), hc (Forever Hardcore)",
		skipeval = true,
	},
	{ name = "holiday", desc = "A world event (Brewfest, Winter Veil, ...) is running" },
	{
		name = "holiday:event",
		desc = "A holiday is running: veil, brew, hend, fire, east, luna, love (or the long name, ID, or calendar title)",
		skipeval = true,
	},
	{ name = "encounter", desc = "A boss encounter is in progress (alias: encount)" },
	{
		name = "encounter:id",
		desc = "A specific boss encounter is in progress: encounter ID (e.g. 2837 or e-2837) or name. Names with commas can't be written in a conditional, so prefer the ID",
		skipeval = true,
	},
	{ name = "horde", desc = "Player faction is Horde" },
	{ name = "alliance", desc = "Player faction is Alliance" },
	{ name = "mercenary", desc = "Player is in mercenary mode" },

	-- Forms / Stances (Extended)
	{ name = "form:token", desc = "Shapeshift form token (e.g. cat, bear, stealth)", skipeval = true },
	{ name = "stance:token", desc = "Alias for form", skipeval = true },

	-- Pet
	{ name = "petcontrol", desc = "Player has a pet/control bar" },
	{ name = "havepet", desc = "Player has a summoned pet" },
	{ name = "havepet:name", desc = "Player has specific pet", skipeval = true },

	-- Items / Equipment
	{ name = "imbuedmh", desc = "Main hand has temporary enchant" },
	{ name = "imbuedoh", desc = "Off hand has temporary enchant" },

	-- Professions
	{ name = "prof:skill", desc = "Profession skill level (tail, lw, alch, etc)", skipeval = true },

	-- Bank & Storage
	{ type = "header", text = "Bank & Storage" },
	{ name = "bank", desc = "Bank interface is open" },
	{ name = "guildbank", desc = "Guild Bank interface is open" },
	{ name = "mailbox", desc = "Mailbox is open" },
	{ name = "auctionhouse", desc = "Auction House is open" },

	-- Zone & Extra Abilities
	{ type = "header", text = "Zone & Extra Abilities" },
	{ name = "zoneability", desc = "Zone ability is available (garrison, covenant, etc)" },
	{ name = "aml:slot name", desc = "Addon Loading Magic slot is active", skipeval = true },

	-- Flight. Three tokens because "can I fly here" is not one question: the zone
	-- may allow it, the character may have skyriding, and it may be suppressed
	-- despite both.
	{ type = "header", text = "Flight" },
	{ name = "superflyable", desc = "Skyriding / advanced flight available here" },
	{ name = "blockedflyable", desc = "Flyable zone, but flight is currently suppressed" },
	{ name = "anyflyable", desc = "Any form of flight is usable here" },

	-- Content state
	{ type = "header", text = "Content State" },
	{ name = "warbank", desc = "Warband bank is reachable" },
	{ name = "prey", desc = "Currently hunting Prey" },
	{ name = "prey:questID", desc = "Hunting a specific Prey quest", skipeval = true },
	{ name = "myth", desc = "A Mythic+ keystone run is active" },
	{ name = "myth:map", desc = "M+ run in a specific dungeon (map ID or name)", skipeval = true },
	{ name = "housereturn", desc = "Can return after visiting a house" },
	{ name = "coven:name", desc = "Shadowlands covenant (kyrian/venthyr/fae/necro)", skipeval = true },
	{ name = "uslot:slot", desc = "Equipped item with an on-use effect (trinket1, head, ...)", skipeval = true },
	{ name = "worldhover", desc = "Mouse is over the 3D world, not the UI" },

	-- Combat-sampled. These evaluate live out of combat. On entering combat their
	-- value is frozen and held until combat ends, because Wise drives visibility
	-- from insecure Lua and cannot write secure attributes during lockdown.
	{ type = "header", text = "Combat-Sampled Conditionals (frozen at combat entry)" },
	{ name = "moving", desc = "Player is moving", combatRestricted = true },
	{ name = "falling", desc = "Player is falling", combatRestricted = true },
	{ name = "ready:spell", desc = "Spell/Item cooldown is ready", combatRestricted = true },
	{ name = "have:item", desc = "Player has item in bags", combatRestricted = true },
	{ name = "buff:name", desc = "Target has helpful aura", combatRestricted = true },
	{ name = "debuff:name", desc = "Target has harmful aura", combatRestricted = true },
	{ name = "ownbuff:name", desc = "Target has a helpful aura you cast", combatRestricted = true },
	{ name = "owndebuff:name", desc = "Target has a harmful aura you cast", combatRestricted = true },
	{ name = "selfbuff:name", desc = "Player has helpful aura", combatRestricted = true },
	{ name = "selfdebuff:name", desc = "Player has harmful aura", combatRestricted = true },
	{ name = "combo:n", desc = "Combo points >= n", combatRestricted = true },
	-- [near:] and [bar:] are intentionally absent: [near:] would need an object
	-- proximity scanner Wise doesn't have, and [bar:] future-aware paging. Use the
	-- native [actionbar:n] for the latter. Listing them here without an
	-- implementation is what made the whole tab untrustworthy.

	-- UI Interaction
	{ type = "header", text = "UI Interaction" },
	{ name = "undermouse", desc = "Mouse is over the interface", combatRestricted = false },
	{
		name = "available",
		desc = "Interface has something actionable right now (e.g. items to disenchant/convert)",
		combatRestricted = true,
	},
	{
		name = "available:slot",
		desc = "One named slot of a generated interface has something actionable",
		combatRestricted = true,
		skipeval = true,
	},
}

function Wise:UpdateConditionalsTab()
	local container = Wise.OptionsFrame.Views.Conditionals.Content
	local parent = Wise.OptionsFrame.Views.Conditionals

	-- Create Tabs if needed
	if not parent.TabFrame then
		parent.TabFrame = CreateFrame("Frame", nil, parent)
		parent.TabFrame:SetPoint("TOPLEFT", 10, -5)
		parent.TabFrame:SetPoint("TOPRIGHT", -10, -5)
		parent.TabFrame:SetHeight(30)

		parent.tabs = {}
		local tabData = {
			{ name = "Built-in Macro Conditionals", id = "builtin" },
			{ name = "Wise Conditionals", id = "wise" },
		}

		local totalWidth = 410 -- 2 * 200 + 10 padding
		local startX = (parent.TabFrame:GetWidth() - totalWidth) / 2

		for i, t in ipairs(tabData) do
			local btn = CreateFrame("Button", nil, parent.TabFrame, "GameMenuButtonTemplate")
			btn:SetSize(200, 24)
			-- Center alignment
			if i == 1 then
				btn:SetPoint("RIGHT", parent.TabFrame, "CENTER", -5, 0)
			else
				btn:SetPoint("LEFT", parent.TabFrame, "CENTER", 5, 0)
			end

			btn:SetText(t.name)

			btn:SetScript("OnClick", function()
				Wise.conditionalsSubTab = t.id
				Wise:UpdateConditionalsTab()
			end)

			parent.tabs[t.id] = btn
		end

		-- Repoint main scroll frame down
		if Wise.OptionsFrame.Views.Conditionals.Scroll then
			Wise.OptionsFrame.Views.Conditionals.Scroll:SetPoint("TOPLEFT", 10, -40)
		end
		if Wise.OptionsFrame.Views.Conditionals.Title then
			Wise.OptionsFrame.Views.Conditionals.Title:Hide() -- Hide old title
		end
	end

	-- Default subtab
	if not Wise.conditionalsSubTab then
		Wise.conditionalsSubTab = "builtin"
	end

	-- Update Tab State
	for id, btn in pairs(parent.tabs) do
		if Wise.conditionalsSubTab == id then
			btn:Disable()
		else
			btn:Enable()
		end
	end

	-- Select List
	local list
	if Wise.conditionalsSubTab == "wise" then
		list = {}
		for _, item in ipairs(Wise.extendedConditionals) do
			table.insert(list, item)
		end

		-- Append dynamically generated interface conditionals
		local hasInterfaceConditionals = false

		if WiseDB and WiseDB.groups then
			for groupName, groupData in pairs(WiseDB.groups) do
				if not hasInterfaceConditionals then
					table.insert(list, { type = "header", text = "Interface conditionals" })
					hasInterfaceConditionals = true
				end
				table.insert(list, {
					name = "wise:" .. groupName,
					desc = "Interface: " .. groupName,
					isInterface = true,
					groupName = groupName,
				})
			end
		end

		if WiseDB and WiseDB.addonMagicSlots then
			for _, slot in ipairs(WiseDB.addonMagicSlots) do
				if slot.name then
					if not hasInterfaceConditionals then
						table.insert(list, { type = "header", text = "Interface conditionals" })
						hasInterfaceConditionals = true
					end
					table.insert(list, {
						name = "aml:" .. slot.name,
						desc = "Addon Loading Magic: " .. slot.name,
						isAddonMagic = true,
						slotName = slot.name,
					})
				end
			end
		end
	else
		list = Wise.builtinConditionals
	end
	container.conditionalsList = list

	-- Create/Update Rows
	container.rows = container.rows or {}
	local y = -10

	for i, item in ipairs(container.conditionalsList) do
		local row = container.rows[i]
		if not row then
			row = CreateFrame("Frame", nil, container)
			row:SetSize(760, 25)

			-- Striping Logic
			row.bg = row:CreateTexture(nil, "BACKGROUND")
			row.bg:SetAllPoints(row)
			row.bg:SetColorTexture(1, 1, 1, 0.05) -- Very faint white
			row.bg:Hide()

			row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
			row.name:SetPoint("LEFT", 0, 0)
			row.name:SetWidth(250)
			row.name:SetJustifyH("RIGHT")

			row.desc = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.desc:SetPoint("LEFT", row.name, "RIGHT", 20, 0)
			row.desc:SetWidth(350)
			row.desc:SetJustifyH("LEFT")

			row.status = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			row.status:SetPoint("RIGHT", -10, 0)
			row.status:SetWidth(120)
			row.status:SetJustifyH("RIGHT")

			-- Header style
			row.header = row:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
			row.header:SetPoint("CENTER", 0, 0)
			row.header:SetWidth(760)
			row.header:SetJustifyH("CENTER")
			row.header:Hide()

			tinsert(container.rows, row)
		end
		row:Show()
		row:SetPoint("TOPLEFT", 20, y)

		-- Apply striping
		if item.type ~= "header" and (i % 2 == 0) then
			if row.bg then
				row.bg:Show()
			end
		else
			if row.bg then
				row.bg:Hide()
			end
		end

		if item.type == "header" then
			row.name:Hide()
			row.desc:Hide()
			row.status:Hide()
			row.header:Show()
			row.header:SetText(item.text)
			y = y - 45 -- Extra padding for headers
		else
			row.header:Hide()
			row.name:Show()
			row.desc:Show()
			row.status:Show()

			row.name:SetText("[" .. item.name .. "]")
			row.desc:SetText(item.desc)
			row.status:SetText("-")
			row.status:SetTextColor(1, 1, 1)

			if item.combatRestricted then
				row.status:SetText("combat only")
				row.status:SetTextColor(1, 1, 1)
			end

			y = y - 25
		end
	end

	-- Hide unused rows
	for i = #container.conditionalsList + 1, #container.rows do
		container.rows[i]:Hide()
	end

	container:SetHeight(math.abs(y) + 20)

	-- Start Live Update (if not already running)
	if not Wise.conditionalsTimerInitialized then
		local updateTimer = 0
		Wise.OptionsFrame.Views.Conditionals:SetScript("OnUpdate", function(self, elapsed)
			updateTimer = updateTimer + elapsed
			if updateTimer > 0.1 then
				Wise:UpdateConditionalsValues()
				updateTimer = 0
			end
		end)
		Wise.conditionalsTimerInitialized = true
	end

	Wise:UpdateConditionalsValues()
end

function Wise:GetConditionalValue(name)
	local base = name:lower():match("^([^:]+)") or name:lower()

	if base:sub(1, 1) == "@" then
		return "Reference"
	elseif base == "zone" then
		return GetRealZoneText() or "Unknown"
	elseif base == "hero" then
		local engine = Wise.CondEngine
		local id, nameLower
		if engine and engine.GetActiveHeroTree then
			id, nameLower = engine.GetActiveHeroTree()
		end
		if not id then
			return "None"
		end
		return nameLower and string.format("%s (%d)", nameLower, id) or tostring(id)
	elseif base == "instance" or base == "in" then
		local _, instanceType = GetInstanceInfo()
		-- Delves report as "scenario" like several other content types; show the
		-- more specific "delve" here so the display matches what [instance:delve]
		-- actually tests for (see EvalCustomToken in core/GUI.lua).
		if instanceType == "scenario" and C_DelvesUI and C_DelvesUI.HasActiveDelve then
			local ok, isDelve = pcall(C_DelvesUI.HasActiveDelve)
			if ok and isDelve then
				return "delve"
			end
		end
		return instanceType or "none"
	elseif base == "me" then
		local name = UnitName("player")
		local _, class = UnitClass("player")
		return string.format("%s (%s)", name, class)
	elseif base == "spec" then
		local idx = GetSpecialization()
		if not idx then
			return "None"
		end
		local id, name = GetSpecializationInfo(idx)
		return string.format("%s (%d)", name or "Unknown", id or 0)
	elseif base == "level" then
		return tostring(UnitLevel("player"))
	elseif base == "race" then
		local _, race = UnitRace("player")
		return race
	elseif base == "game" then
		local version = GetBuildInfo()
		local engine = Wise.CondEngine
		if engine and engine.GetGameFlavor then
			return string.format("%s (%s)", engine.GetGameFlavor(), tostring(version))
		end
		return version
	elseif base == "holiday" then
		local engine = Wise.CondEngine
		if not (engine and engine.GetActiveHolidays) then
			return "None"
		end
		local _, tracked = engine.GetActiveHolidays()
		return #tracked > 0 and table.concat(tracked, ", ") or "None"
	elseif base == "encounter" or base == "encount" then
		local engine = Wise.CondEngine
		if not (engine and engine.GetActiveEncounter) then
			return "None"
		end
		local id, nameLower, active = engine.GetActiveEncounter()
		if not active then
			return "None"
		end
		if not id then
			return "In progress"
		end
		return string.format("%s (%d)", nameLower or "?", id)
	elseif base == "form" or base == "stance" then
		return tostring(GetShapeshiftForm())
	elseif base == "actionbar" then
		local page = SecureCmdOptionParse(ACTION_BAR_CHECK_STRING)
		return page or tostring(GetActionBarPage())
	elseif base == "pet" then
		return UnitName("pet") or "No Pet"
	elseif base == "aml" then
		return "Loaded Status"
	end

	return nil
end

function Wise:EvaluateCustomCondition(name, args)
	local check = name:lower()
	local param = args and args:lower()

	-- Faction
	if check == "horde" then
		return UnitFactionGroup("player") == "Horde"
	elseif check == "alliance" then
		return UnitFactionGroup("player") == "Alliance"
	elseif check == "mercenary" then
		return C_PvP and C_PvP.IsMercenary and C_PvP.IsMercenary()

	-- Pet
	elseif check == "havepet" then
		return UnitExists("pet")
	elseif check == "petcontrol" then
		return HasPetUI and HasPetUI()

	-- Items (Basic Check)
	elseif check == "imbuedmh" then
		local hasEnchant = select(1, GetWeaponEnchantInfo())
		return hasEnchant
	elseif check == "imbuedoh" then
		local _, _, _, _, hasEnchant = GetWeaponEnchantInfo()
		return hasEnchant

	-- Combat Restricted (OOC only checks)
	elseif check == "moving" then
		-- GetUnitSpeed is absent under wow-ui-sim (not stubbed outside its Mists
		-- bootstrap); calling it unguarded threw and took the whole options-tab
		-- refresh down with it. Missing API = "not moving".
		local speedFn = GetUnitSpeed or _G.GetUnitSpeed
		return speedFn and (speedFn("player") or 0) > 0 or false
	elseif check == "falling" then
		return IsFalling and IsFalling() or false

	-- Bank Checks
	elseif check == "bank" then
		return BankFrame and BankFrame:IsShown()
	elseif check == "guildbank" then
		return GuildBankFrame and GuildBankFrame:IsShown()
	elseif check == "mailbox" then
		return MailFrame and MailFrame:IsShown()
	elseif check == "auctionhouse" then
		return AuctionHouseFrame and AuctionHouseFrame:IsShown()

	-- Zone Ability (works even if ZoneAbilityFrame is hidden by Wise settings)
	elseif check == "zoneability" then
		local zoneBtn = Wise:GetZoneAbilitySpellButton()
		return zoneBtn and zoneBtn.spellID ~= nil
	end

	return false
end

function Wise:ValidateVisibilityCondition(str)
	if not str or str == "" then
		return true, nil
	end

	-- 1. Bracket Validation
	local depth = 0
	for i = 1, #str do
		local c = str:sub(i, i)
		if c == "[" then
			depth = depth + 1
			if depth > 1 then
				return false, "Nested brackets are not allowed."
			end
		elseif c == "]" then
			depth = depth - 1
			if depth < 0 then
				return false, "Unbalanced closing bracket."
			end
		end
	end
	if depth > 0 then
		return false, "Unbalanced opening bracket."
	end

	-- 2. Text Outside Brackets Validation
	local stripped = str:gsub("%b[]", "")
	if stripped:match("%S") then
		return false, "Text outside brackets is not allowed."
	end

	-- 3. Token Validation
	for block in str:gmatch("%[(.-)%]") do
		-- Split by comma (AND conditions)
		for token in block:gmatch("[^,]+") do
			-- Trim whitespace
			token = token:match("^%s*(.-)%s*$")
			if token ~= "" then
				-- Check for 'wise:' prefix (Custom Dependency)
				if token:match("^wise:") then
					-- Valid
					-- Check for 'aml:' prefix (Addon Loading Magic)
				elseif token:lower():match("^aml:") then
					-- Valid
					-- Check for 'target=' prefix
				elseif token:lower():match("^target=") then
					-- Valid
					-- Check for '@' prefix (Target shorthand)
				elseif token:sub(1, 1) == "@" then
					-- Accept if it's in the valid list OR looks like numbered unit
					if not VALID_CONDITIONALS[token:lower()] then
						local unit = token:sub(2):lower()
						if
							not (
								unit:match("^raid%d+$")
								or unit:match("^party%d+$")
								or unit:match("^boss%d+$")
								or unit:match("^arena%d+$")
							)
						then
							return false, "Unknown target: " .. token
						end
					end
				else
					-- Standard Conditional
					-- Extract base name (before :)
					local base = token:match("^([^:]+)")
					if not base then
						base = token
					end

					-- Strip 'no' prefix if it exists and base isn't valid as-is
					local check = base:lower()
					if not VALID_CONDITIONALS[check] and check:sub(1, 2) == "no" then
						check = check:sub(3)
					end

					if not VALID_CONDITIONALS[check] then
						return false, "Unknown conditional: " .. base
					end
				end
			end
		end
	end

	return true, nil
end

function Wise:HasVisibilityErrors(groupName)
	local group = WiseDB.groups[groupName]
	if not group then
		return false
	end

	if group.visibilitySettings then
		local showStr = group.visibilitySettings.customShow
		local hideStr = group.visibilitySettings.customHide

		local valid, _ = Wise:ValidateVisibilityCondition(showStr)
		if not valid then
			return true
		end

		local valid2, _ = Wise:ValidateVisibilityCondition(hideStr)
		if not valid2 then
			return true
		end
	end

	if group.actions then
		for _, slot in pairs(group.actions) do
			for _, action in ipairs(slot) do
				if action.conditions then
					local valid, _ = Wise:ValidateVisibilityCondition(action.conditions)
					if not valid then
						return true
					end
				end
			end
		end
	end

	return false
end

function Wise:UpdateConditionalsValues()
	local container = Wise.OptionsFrame.Views.Conditionals.Content
	if not container or not container.rows or not container.conditionalsList then
		return
	end

	local inCombat = InCombatLockdown()
	local isWiseTab = (Wise.conditionalsSubTab == "wise")

	for i, item in ipairs(container.conditionalsList) do
		local row = container.rows[i]
		if row and row:IsShown() and item.type ~= "header" then
			local isActive = false
			local isRestricted = false
			local isSkipped = false

			if item.combatRestricted and inCombat then
				isRestricted = true
			elseif item.isInterface then
				local frame = Wise.frames and Wise.frames[item.groupName]
				isActive = frame and frame:IsShown()
			elseif item.isAddonMagic then
				-- Active set, not IsAddOnLoaded: with overlapping slots an
				-- unpressed slot's addons can be loaded because a DIFFERENT slot
				-- pulled them in, which must not read as active here.
				isActive = false
				if WiseDB and WiseDB.addonMagicSlots then
					for i, slot in ipairs(WiseDB.addonMagicSlots) do
						if slot.name == item.slotName then
							isActive = Wise:IsAddonMagicSlotActive(i)
							break
						end
					end
				end
			elseif item.skipeval then
				local val = Wise:GetConditionalValue(item.name)
				if val then
					row.status:SetText(val)
					row.status:SetTextColor(1, 1, 1) -- White
				else
					row.status:SetText("-")
					row.status:SetTextColor(0.5, 0.5, 0.5)
				end
				isSkipped = true
			elseif isWiseTab then
				isActive = Wise:EvaluateCustomCondition(item.name)
			else
				local result = SecureCmdOptionParse(string.format("[%s] true; false", item.name))
				isActive = (result == "true")
			end

			if isRestricted then
				row.status:SetText("combat only")
				row.status:SetTextColor(1, 1, 1) -- White
			elseif isSkipped then
				-- Already updated above
			else
				if isActive then
					row.status:SetText("ACTIVE")
					row.status:SetTextColor(0, 1, 0)
				else
					row.status:SetText("Inactive")
					row.status:SetTextColor(0.5, 0.5, 0.5)
				end
			end
		end
	end
end

-- ═══════════════════════════════════════════════════════════════
-- Condition String <-> Structured Groups Conversion
-- ═══════════════════════════════════════════════════════════════
-- Parses "[combat,flying][mounted]" into { {tokens}, {tokens} }
-- Each token: { token = "combat", negated = false }
function Wise:ParseConditionString(maybeStr)
	local str = (type(self) == "string" and self) or (type(maybeStr) == "string" and maybeStr) or ""
	if str == "" then
		return { {} } -- one empty group
	end

	local groups = {}
	for bracket in string.gmatch(str, "%[([^%]]*)%]") do
		local group = {}
		for part in string.gmatch(bracket, "[^,]+") do
			part = part:match("^%s*(.-)%s*$") -- trim
			if part ~= "" then
				local negated = false
				local token = part
				-- Detect "no" prefix (but not "none", not targets like @...)
				if not string.find(part, "^@") and string.sub(part, 1, 2) == "no" then
					-- Check it's not a real conditional that starts with "no"
					local stripped = string.sub(part, 3)
					if stripped ~= "" and stripped ~= "ne" then
						negated = true
						token = stripped
					end
				end
				table.insert(group, { token = token, negated = negated })
			end
		end
		table.insert(groups, group)
	end

	-- If nothing was parsed (no brackets found), treat whole string as a single token
	if #groups == 0 then
		if str ~= "" then
			groups = { { { token = str, negated = false } } }
		else
			groups = { {} }
		end
	end

	return groups
end

-- Converts structured groups back to bracket string
function Wise:BuildConditionString(groups)
	if not groups or #groups == 0 then
		return ""
	end

	local parts = {}
	for _, group in ipairs(groups) do
		if #group > 0 then
			local tokens = {}
			for _, item in ipairs(group) do
				local t = item.token
				if item.negated then
					t = "no" .. t
				end
				table.insert(tokens, t)
			end
			table.insert(parts, "[" .. table.concat(tokens, ",") .. "]")
		end
	end

	return table.concat(parts, "")
end

