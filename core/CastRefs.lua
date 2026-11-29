-- core/CastRefs.lua
--
-- What a secure button is told to cast, in the two cases where the obvious
-- answer ("/cast <spell name>") does the wrong thing. Both are WoW Forever
-- rules; on retail every function here is a no-op.
--
--   * Spell ranks. Forever's spellbook lists every rank of a spell, and casting
--     by name always fires the top rank. A spell the player deliberately added
--     at a LOWER rank (dragged from the book) carries action.rank, the rank's
--     subtext such as "Rank 3", and is cast as "Name(Rank 3)". A spell added at
--     its top rank carries no pin, so it keeps casting the top rank as new ranks
--     are trained. That is why the pin is taken when the action is added and
--     never inferred later: a stored ID that has since become a lower rank must
--     not freeze on it.
--   * Mounting while shapeshifted. Under Forever's Classic rules a Druid cannot
--     summon a mount from a shapeshift form, so a Druid's mount button leaves
--     the form first.
--
-- Read by GetSecureAttributes (core/GUI.lua) and by the drop handlers
-- (modules/DragAndDrop.lua, modules/SlotConfigurator.lua). Every API is read
-- off _G at call time, so tests can stub it.

local addonName, Wise = ...

local _G = _G
local type = type
local pcall = pcall
local select = select

local CR = {}
Wise.CastRefs = CR

-- The client runs only the first 255 characters of a button's macrotext
-- (AGENTS.md, "Graph Slots / Compiled custom_macro Steps").
CR.MACROTEXT_LIMIT = 255

-- ─── Spell ranks ─────────────────────────────────────────────────────

-- The rank subtext ("Rank 3") when spellID is a lower rank of a spell in the
-- player's spellbook; nil for a top rank, an unranked spell, or a client with
-- no ranks. Forever hides lower ranks in its book unless the ShowAllSpellRanks
-- CVar is on, so the slot lookup includes hidden items.
function CR.GetRankPin(spellID)
	local book = _G.C_SpellBook
	if
		not spellID
		or type(book) ~= "table"
		or type(book.IsSpellBookItemLowRank) ~= "function"
		or type(book.FindSpellBookSlotForSpell) ~= "function"
	then
		return nil
	end
	local okSlot, slot, bank = pcall(book.FindSpellBookSlotForSpell, spellID, true)
	if not okSlot or not slot then
		return nil
	end
	if bank == nil and _G.Enum and _G.Enum.SpellBookSpellBank then
		bank = _G.Enum.SpellBookSpellBank.Player
	end
	local okLow, isLow = pcall(book.IsSpellBookItemLowRank, slot, bank)
	if not okLow or isLow ~= true then
		return nil
	end

	local subtext
	local spellAPI = _G.C_Spell
	if type(spellAPI) == "table" and type(spellAPI.GetSpellSubtext) == "function" then
		local ok, text = pcall(spellAPI.GetSpellSubtext, spellID)
		subtext = ok and text or nil
	end
	if (type(subtext) ~= "string" or subtext == "") and type(book.GetSpellBookItemInfo) == "function" then
		local ok, info = pcall(book.GetSpellBookItemInfo, slot, bank)
		subtext = ok and type(info) == "table" and info.subName or nil
	end
	-- The subtext is localized ("Rank 3", "Rang 3", ...), so require a number
	-- rather than the English word.
	if type(subtext) == "string" and subtext:find("%d") then
		return subtext
	end
	return nil
end

-- "Fireball(Rank 3)" for a pinned rank; the name unchanged otherwise.
function CR.WithRank(name, rank)
	if type(name) ~= "string" or name == "" or type(rank) ~= "string" or rank == "" then
		return name
	end
	if name:find("%(") then
		return name -- already qualified (e.g. "(Skyriding)"); never stack two
	end
	return name .. "(" .. rank .. ")"
end

-- ─── Mounting while shapeshifted ─────────────────────────────────────

local function PlayerClassToken()
	local classBase = _G.UnitClassBase
	if type(classBase) == "function" then
		return (classBase("player"))
	end
	local unitClass = _G.UnitClass
	if type(unitClass) == "function" then
		return select(2, unitClass("player"))
	end
end

-- The line that leaves a shapeshift form before a mount is summoned, or nil
-- when none is needed (any client but Forever, any class but Druid). The slot's
-- own conditions are folded in, so the form is only dropped when the mount
-- would actually be cast: "[nocombat][mod]" becomes "[form,nocombat][form,mod]".
function CR.MountFormCancelLine(conditions)
	if not Wise.IS_FOREVER or PlayerClassToken() ~= "DRUID" then
		return nil
	end
	if type(conditions) == "string" and conditions:find("%[") then
		local merged = conditions:gsub("%[", "[form,"):gsub("%[form,%s*%]", "[form]")
		return "/cancelform " .. merged
	end
	return "/cancelform [form]"
end

-- Rewrites a mount button's secure attributes to leave a form first, when
-- MountFormCancelLine asks for it. castName is the mount's spell name (needed
-- when the button was a plain spell button). Returns the attributes unchanged
-- if no cancel is needed, or if the result would not fit the macrotext limit:
-- a cut there would drop the summon line and keep only the cancel.
function CR.WithMountFormCancel(secureType, secureAttr, secureValue, conditions, castName)
	local cancel = CR.MountFormCancelLine(conditions)
	if not cancel then
		return secureType, secureAttr, secureValue
	end
	local castLine
	if secureAttr == "macrotext" and type(secureValue) == "string" and secureValue ~= "" then
		castLine = secureValue
	elseif type(castName) == "string" and castName ~= "" then
		castLine = "/cast " .. castName
	end
	if not castLine then
		return secureType, secureAttr, secureValue
	end
	local text = cancel .. "\n" .. castLine
	if #text > CR.MACROTEXT_LIMIT then
		return secureType, secureAttr, secureValue
	end
	return "macro", "macrotext", text
end
