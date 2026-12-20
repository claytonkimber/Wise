-- wiser/vdc/Baganator.lua
--
-- Exposes the Disenchant slot's verdict to Baganator as a plain-text search
-- word, so a Baganator custom category with the search `de-worthy` collects
-- every bag item this wiser would disenchant.
-- See wiser/vdc/Core.lua for the wiser's design notes.
--
-- WHY AN ITEM-SET SOURCE: Syndicator (Baganator's search engine) keeps its
-- `#keyword` table private, so no outside addon can add a `#disenchant`
-- keyword without patching Syndicator (and CurseForge updates would undo that).
-- What IS public is Baganator.API.RegisterItemSetSource. Syndicator appends
-- every set name an item belongs to onto that item's plain-text search words
-- (Syndicator/Search/CheckItem.lua, GetTooltipSpecialTerms), so reporting the
-- item as a member of a set named DE_TAG makes the word searchable.
--
-- Keeping it from LOOKING like an equipment set:
--   * no iconTexture in the entry -> Baganator draws no set corner icon
--     (Baganator/API/ItemButton.lua only shows it when iconTexture is set);
--   * no getAllSetNames callback -> the "Equipment Sets" auto category builds
--     sections only from listed names, so no DE-worthy section appears there.
--     Exception: a character with ZERO Blizzard sets makes that category fall
--     back to searching `#equipment set`, which would match these items. Put
--     the DE-worthy category above Equipment Sets to win that tie.
--   * Unavoidable: these items match `#set` / `#equipment set` searches,
--     because Syndicator's SetCheck is just `setInfo ~= nil`.
--
-- The tag uses the SAME rule as the Disenchant slot (Scan.lua): DE value beats
-- max(vendor, auction) (or vendor only with ignoreMarket), the slot's filters
-- pass, the item is not right-click-skipped, and it is not in a saved equipment
-- set. It is published from ScanBags BEFORE the maxItems truncation, so the bag
-- category is not capped at the slot's queue length.
--
-- Keyed by item GUID, not bag/slot: between an item moving and the debounced
-- rescan, a bag/slot key would briefly tag whatever moved into that slot.
-- Only backpack + equipped bags + reagent bag are scanned, so bank items are
-- never tagged.
--
-- Loaded after Scan.lua.

local addonName, Wise = ...

local VDC = Wise.VDC

local DE_TAG = "DE-worthy"
VDC.BAGANATOR_DE_TAG = DE_TAG

-- Shared and never mutated: Baganator copies the ENTRIES into its own result
-- array (tAppendAll), so returning one constant table costs no allocation on
-- the per-button hot path (AGENTS.md Rule 12, zero-allocation hot loops).
local DE_TAG_SETINFO = { { name = DE_TAG } }

local taggedGUIDs = {}
local registered = false

local function GetItemSetInfo(_, guid)
	if guid and taggedGUIDs[guid] then
		return DE_TAG_SETINFO
	end
	return nil
end

local function TryRegister()
	if registered then
		return true
	end
	if not (Baganator and Baganator.API and Baganator.API.RegisterItemSetSource) then
		return false
	end
	-- getAllSetNames deliberately omitted; see header.
	local ok = pcall(Baganator.API.RegisterItemSetSource, "Wise: " .. DE_TAG, "wise_de_worthy", GetItemSetInfo)
	registered = ok and true or false
	return registered
end

-- Called by ScanBags with the untruncated disenchant list. Rebuilds the GUID
-- set and asks Baganator to refresh only when membership actually changed, so
-- an ordinary bag update with no verdict change costs Baganator nothing.
function VDC:PublishBaganatorTags(disenchant)
	local fresh = {}
	local count = 0
	for i = 1, #disenchant do
		local entry = disenchant[i]
		local ok, guid = pcall(C_Item.GetItemGUID, { bagID = entry.bag, slotIndex = entry.slot })
		if ok and guid then
			if not fresh[guid] then
				count = count + 1
			end
			fresh[guid] = true
		end
	end

	local changed = false
	local oldCount = 0
	for guid in pairs(taggedGUIDs) do
		oldCount = oldCount + 1
		if not fresh[guid] then
			changed = true
			break
		end
	end
	if not changed and oldCount ~= count then
		changed = true
	end

	taggedGUIDs = fresh
	self.baganatorTagCount = count

	if changed and TryRegister() and Baganator.API.RequestItemButtonsRefresh then
		-- Default reasons are ItemWidgets + Searches. Searches is the one that
		-- matters: it resets Baganator's per-item caches (BagLayout:Layout ->
		-- ItemsPreparation:ResetCaches), and those caches hold Syndicator's
		-- computed search words, which would otherwise keep the old tag.
		pcall(Baganator.API.RequestItemButtonsRefresh)
	end
end

function VDC:IsBaganatorTagged(guid)
	return guid ~= nil and taggedGUIDs[guid] == true
end

-- Baganator is not a dependency and may load after Wise.
if not TryRegister() then
	local loader = CreateFrame("Frame")
	loader:RegisterEvent("ADDON_LOADED")
	loader:SetScript("OnEvent", function(frame, _, name)
		if name == "Baganator" and TryRegister() then
			frame:UnregisterEvent("ADDON_LOADED")
			if next(taggedGUIDs) and Baganator.API.RequestItemButtonsRefresh then
				pcall(Baganator.API.RequestItemButtonsRefresh)
			end
		end
	end)
end
