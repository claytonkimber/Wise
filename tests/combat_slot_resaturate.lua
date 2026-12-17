-- wow-ui-sim tests: a [combat] slot built out of combat lights up when combat starts.
--
-- Found 2026-12-17: in the POTS interface (dynamic line) the healthstone, healing
-- potion and a mana-potion graph slot are each gated by [combat]. Built out of
-- combat they are greyed (nothing matches yet). The dynamic refresh is meant to
-- resaturate them on PLAYER_REGEN_DISABLED, but a custom-macro slot (what a
-- graph compiles to) took the custom_macro refresh branch, which never re-checks
-- the condition, so it stayed grey all fight.
--
-- Combat is faked through Wise:EvaluateSlotConditions (resolved at call time).
-- InCombatLockdown and SecureCmdOptionParse are hoisted upvalues and can't be
-- stubbed from here.

local GROUP = "CombatResatGroup"
local ITEM = 999401

local function check(cond, msg)
	if not cond then
		error(msg, 2)
	end
end

local function buttonFor(pred)
	local f = Wise.frames[GROUP]
	if not (f and f.buttons) then
		return nil
	end
	for _, btn in ipairs(f.buttons) do
		local meta = Wise.buttonMeta and Wise.buttonMeta[btn]
		if btn:IsShown() and meta and pred(meta) then
			return btn, meta
		end
	end
end

local function itemButton()
	return buttonFor(function(m)
		return m.actionType == "item" and tonumber(m.actionValue) == ITEM
	end)
end

local function macroButton()
	return buttonFor(function(m)
		return m.actionType == "misc" and m.actionValue == "custom_macro"
	end)
end

-- Builds the group out of combat with every condition unmatched, then flips
-- "combat" on and runs the group's dynamic refresh, as PLAYER_REGEN_DISABLED does.
local function withCombatGroup(body)
	local savedKnown = Wise.IsActionKnown
	local savedEval = Wise.EvaluateSlotConditions
	local inCombat = false
	Wise.IsActionKnown = function(self, actionType, value)
		if actionType == "item" and tonumber(value) == ITEM then
			return true
		end
		return savedKnown(self, actionType, value)
	end
	Wise.EvaluateSlotConditions = function(self, states, ...)
		local onlyCombat = true
		for _, s in ipairs(states) do
			if s.conditions ~= "[combat]" then
				onlyCombat = false
			end
		end
		if onlyCombat then
			return 1, inCombat
		end
		return savedEval(self, states, ...)
	end
	local ok, err = pcall(function()
		Wise:CreateGroup(GROUP, "line")
		local group = WiseDB.groups[GROUP]
		group.dynamic = true
		group.actions = {
			[1] = { { type = "item", value = ITEM, conditions = "[combat]" } },
			[2] = {
				{
					type = "misc",
					value = "custom_macro",
					macroText = "#showtooltip\n/use [combat] item:" .. ITEM,
					conditions = "[combat]",
				},
			},
		}
		Wise:UpdateGroupDisplay(GROUP)
		body(function()
			inCombat = true
			local f = Wise.frames[GROUP]
			check(f._dynamicRefresh, "the group has no dynamic refresh to run on combat entry")
			f._dynamicRefresh()
		end)
	end)
	Wise.IsActionKnown = savedKnown
	Wise.EvaluateSlotConditions = savedEval
	if WiseDB.groups[GROUP] then
		Wise:DeleteGroup(GROUP)
	end
	if not ok then
		error(err, 0)
	end
end

test("CombatResat: [combat] slots are grey out of combat", function()
	withCombatGroup(function()
		local ib = itemButton()
		local mb = macroButton()
		check(ib, "the [combat] item slot is missing out of combat")
		check(mb, "the [combat] custom macro slot is missing out of combat")
		check(ib.icon:IsDesaturated(), "the item slot should be grey before combat")
		check(mb.icon:IsDesaturated(), "the macro slot should be grey before combat")
	end)
end)

test("CombatResat: a [combat] item slot lights up on combat entry", function()
	withCombatGroup(function(enterCombat)
		enterCombat()
		local ib = itemButton()
		check(not ib.icon:IsDesaturated(), "the item slot is still grey in combat")
		check(ib.isValid, "the item slot is still marked invalid in combat")
	end)
end)

test("CombatResat: a [combat] custom macro slot lights up on combat entry", function()
	withCombatGroup(function(enterCombat)
		enterCombat()
		local mb = macroButton()
		check(not mb.icon:IsDesaturated(), "the custom macro slot is still grey in combat")
		check(mb.isValid, "the custom macro slot is still marked invalid in combat")
	end)
end)
