-- wow-ui-sim tests: what a dynamic interface does with a slot on cooldown.
--
-- Found 2026-12-05: quest items embedded in a dynamic ring (ActionRing slot 3 ->
-- "Quest&Midnight", embedded style) never showed a cooldown. A dynamic interface
-- dropped every slot that was on cooldown, and a dynamic ring rebuilds each time
-- it opens out of combat, so an item on cooldown was simply gone from the ring.
--
-- group.hideOnCooldown (default on, the old behaviour) now controls that drop.
-- With it off, a dynamic interface still hides unknown/unavailable slots but keeps
-- a slot on cooldown and paints its swipe.

local PARENT, CHILD = "DynCDParent", "DynCDChild"
local READY_ITEM, CD_ITEM = 999301, 999302
local CD_ELAPSED, CD_LENGTH = 5, 60

local function check(cond, msg)
	if not cond then
		error(msg, 2)
	end
end

-- The shown button of `groupName` whose cooldown tracks `itemID`, if any.
local function itemButton(groupName, itemID)
	local f = Wise.frames[groupName]
	if not (f and f.buttons) then
		return nil
	end
	for _, btn in ipairs(f.buttons) do
		local meta = Wise.buttonMeta and Wise.buttonMeta[btn]
		if btn:IsShown() and meta and tonumber(meta.itemID) == itemID then
			return btn
		end
	end
end

local function itemSlots()
	return {
		[1] = { { type = "item", value = READY_ITEM } },
		[2] = { { type = "item", value = CD_ITEM } },
	}
end

-- Both items are "in the bags"; CD_ITEM is 5s into a 60s cooldown. Patches fields
-- on the existing tables (the sim ignores replaced C_* namespaces), restores them
-- and deletes the test groups even when an assertion fails.
local function withItems(body)
	local savedKnown = Wise.IsActionKnown
	local savedCD = C_Item.GetItemCooldown
	local start = GetTime() - CD_ELAPSED
	Wise.IsActionKnown = function(self, actionType, value)
		local id = tonumber(value)
		if actionType == "item" and (id == READY_ITEM or id == CD_ITEM) then
			return true
		end
		return savedKnown(self, actionType, value)
	end
	C_Item.GetItemCooldown = function(id)
		if tonumber(id) == CD_ITEM then
			return start, CD_LENGTH, 1
		end
		return 0, 0, 1
	end
	local ok, err = pcall(body, start)
	Wise.IsActionKnown = savedKnown
	C_Item.GetItemCooldown = savedCD
	for _, name in ipairs({ PARENT, CHILD }) do
		if WiseDB.groups[name] then
			Wise:DeleteGroup(name)
		end
	end
	if not ok then
		error(err, 0)
	end
end

-- The button shows CD_ITEM's real cooldown, not a cleared one. The start time is
-- compared with a tolerance: CleanSecretNumber strips taint with a string round
-- trip, which drops float precision.
local function checkSwipe(btn, start)
	local last = btn.cooldown and btn.cooldown._wiseLastCD
	check(last, "the cooldown item's button never had its cooldown set")
	check(
		last.duration == CD_LENGTH and math.abs((last.start or 0) - start) < 0.01,
		"the cooldown item's swipe is " .. tostring(last.start) .. "/" .. tostring(last.duration)
			.. ", expected " .. tostring(start) .. "/" .. CD_LENGTH
	)
end

-- A dynamic ring whose slot 1 embeds a static child holding both items, like
-- ActionRing -> Quest&Midnight.
local function buildEmbeddedRing(hideOnCooldown)
	Wise:CreateGroup(CHILD, "circle")
	WiseDB.groups[CHILD].actions = itemSlots()
	Wise:CreateGroup(PARENT, "circle")
	local parent = WiseDB.groups[PARENT]
	parent.dynamic = true
	parent.hideOnCooldown = hideOnCooldown
	parent.actions = {
		[1] = { { type = "interface", value = CHILD, nestingOptions = { rotationMode = "embedded" } } },
	}
	Wise:UpdateGroupDisplay(PARENT)
end

test("DynamicCooldown: by default a dynamic ring still drops an embedded item on cooldown", function()
	withItems(function()
		buildEmbeddedRing(nil)
		check(itemButton(PARENT, READY_ITEM), "the ready item should be in the ring")
		check(not itemButton(PARENT, CD_ITEM), "the default should keep hiding a slot on cooldown")
	end)
end)

test("DynamicCooldown: hideOnCooldown=false keeps an embedded item on cooldown and shows its swipe", function()
	withItems(function(start)
		buildEmbeddedRing(false)
		check(itemButton(PARENT, READY_ITEM), "the ready item should be in the ring")
		local btn = itemButton(PARENT, CD_ITEM)
		check(btn, "the item on cooldown was dropped from the ring")
		checkSwipe(btn, start)
	end)
end)

test("DynamicCooldown: hideOnCooldown=false keeps a direct item slot on cooldown", function()
	withItems(function(start)
		Wise:CreateGroup(PARENT, "line")
		local group = WiseDB.groups[PARENT]
		group.dynamic = true
		group.hideOnCooldown = false
		group.actions = itemSlots()
		Wise:UpdateGroupDisplay(PARENT)
		local btn = itemButton(PARENT, CD_ITEM)
		check(btn, "the item on cooldown was dropped from the dynamic bar")
		checkSwipe(btn, start)
	end)
end)

test("DynamicCooldown: a static interface shows an item's cooldown swipe", function()
	withItems(function(start)
		Wise:CreateGroup(PARENT, "line")
		WiseDB.groups[PARENT].actions = itemSlots()
		Wise:UpdateGroupDisplay(PARENT)
		local btn = itemButton(PARENT, CD_ITEM)
		check(btn, "a static interface lost its item slot")
		checkSwipe(btn, start)
	end)
end)
