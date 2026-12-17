-- wow-ui-sim tests for the vehicle / override / possess bar macro pipeline.
--
-- Ported from the standalone lua5.1 script tests/test_vehicle_bar_fix.lua, which
-- could not run under the simulator (no `loadfile`) and clobbered globals at file
-- scope. Covers, end to end:
--   Wise:NegateConditional            (modules/States.lua)
--   Wise:ComputeEffectiveConditions   (modules/States.lua)
--   Wise:FilterMacroTextForCharacter  (modules/SlotConfigurator.lua)
--   Wise:ResolveMacroData             (modules/Actions.lua)
--   Wise:GetSecureAttributes          (core/GUI.lua)
--
-- Stubbing rules (see AGENTS.md "Simulator gotchas"): only APIs the code reads
-- at CALL time are stubbed. C_* namespaces are patched field by field, never
-- replaced. Everything a helper stubs is restored afterwards, even on failure.

-- The bar-state APIs ResolveMacroData / ResolveBarActionID read at call time, and
-- the C_ActionBar fields next to them.
local GLOBAL_STUBS = {
	"SecureCmdOptionParse",
	"CanExitVehicle",
	"UnitHasVehicleUI",
	"HasVehicleActionBar",
	"HasOverrideActionBar",
	"HasTempShapeshiftActionBar",
	"GetBonusBarOffset",
	"GetActionTexture",
}
local C_ACTIONBAR_STUBS = {
	"HasVehicleActionBar",
	"HasOverrideActionBar",
	"HasTempShapeshiftActionBar",
	"GetVehicleBarIndex",
	"GetOverrideBarIndex",
	"GetTempShapeshiftBarIndex",
	"IsPossessBarVisible",
}

local SPELLS = {
	[106839] = { spellID = 106839, name = "Skull Bash", iconID = 236302 },
	[740] = { spellID = 740, name = "Tranquility", iconID = 136107 },
	[460002] = { spellID = 460002, name = "Switch Flight Style", iconID = 555666 },
	[361584] = { spellID = 361584, name = "Whirling Surge", iconID = 777888 },
}
local SPELLS_BY_NAME = {}
for _, info in pairs(SPELLS) do
	SPELLS_BY_NAME[info.name] = info
end

-- The TestFramework's assert* helpers take no failure message, so assertions that
-- carry diagnostic detail (the offending value) go through this instead.
local function check(cond, msg)
	if not cond then
		error(msg or "assertion failed", 2)
	end
end

local function trim(s)
	return s and s:match("^%s*(.-)%s*$") or ""
end

-- Run fn(env) with the vehicle/override/possess world faked. `env` is mutable:
-- the stubs read it at call time, so a test can flip env.canexitvehicle etc.
-- between assertions. Fields:
--   vehicleui       in a vehicle UI: [vehicleui], UnitHasVehicleUI, HasVehicleActionBar.
--                   Left unset, it follows canexitvehicle. Set it to false with
--                   canexitvehicle for a vehicle you can leave that shows an
--                   override bar instead of a vehicle UI (Open Sea Fishing's boat).
--   canexitvehicle  [canexitvehicle], CanExitVehicle. A locked-in quest vehicle is
--                   vehicleui without canexitvehicle.
--   overridebar     HasOverrideActionBar
--   possessbar      HasTempShapeshiftActionBar
--   bonusbar5       GetBonusBarOffset() == 5
--   vehiclePage, overridePage, shapeshiftPage
--                   bar indices, default 16 / 18 / 17. Live 12.1.7 says 31 / 33 / 32.
--   textures        { [actionID] = icon } for GetActionTexture
--   buttons         how many OverrideActionBarButton<N> frames exist (default 12)
--   allowActions    Wise:IsActionAllowed returns true for everything
local function withVehicleEnv(env, fn)
	env.textures = env.textures or {}
	local function inVehicleUI()
		if env.vehicleui ~= nil then
			return env.vehicleui and true or false
		end
		return env.canexitvehicle and true or false
	end
	local buttons = env.buttons or 12

	local savedG = {}
	for _, k in ipairs(GLOBAL_STUBS) do
		savedG[k] = _G[k]
	end
	local savedC = {}
	if C_ActionBar then
		for _, k in ipairs(C_ACTIONBAR_STUBS) do
			savedC[k] = C_ActionBar[k]
		end
	end
	local savedSpellInfo = C_Spell.GetSpellInfo
	local savedIsActionAllowed = Wise.IsActionAllowed
	local savedFrames = {}
	for i = 1, 32 do
		savedFrames[i] = _G["OverrideActionBarButton" .. i]
	end

	_G.SecureCmdOptionParse = function(condStr)
		if not condStr or condStr == "" then
			return ""
		end
		local live = {
			vehicleui = inVehicleUI(),
			canexitvehicle = env.canexitvehicle,
			overridebar = env.overridebar,
			possessbar = env.possessbar,
			["bonusbar:5"] = env.bonusbar5,
		}
		for clause in condStr:gmatch("[^;]+") do
			local clean = trim(clause)
			local target = trim((clean:gsub("%b[]", "")))
			if not clean:find("%[") then
				return target
			end
			for group in clean:gmatch("%[([^%]]*)%]") do
				local ok = true
				for token in group:gmatch("[^,]+") do
					token = trim(token)
					local neg = token:sub(1, 2) == "no"
					local base = neg and token:sub(3) or token
					local val = live[base] or false
					if neg then
						val = not val
					end
					if not val then
						ok = false
						break
					end
				end
				if ok then
					return target
				end
			end
		end
		return ""
	end
	_G.CanExitVehicle = function()
		return env.canexitvehicle or false
	end
	_G.UnitHasVehicleUI = function()
		return inVehicleUI()
	end
	_G.HasVehicleActionBar = function()
		return inVehicleUI()
	end
	_G.HasOverrideActionBar = function()
		return env.overridebar or false
	end
	_G.HasTempShapeshiftActionBar = function()
		return env.possessbar or false
	end
	_G.GetBonusBarOffset = function()
		return env.bonusbar5 and 5 or 0
	end
	_G.GetActionTexture = function(actionID)
		return env.textures[actionID]
	end
	if C_ActionBar then
		C_ActionBar.HasVehicleActionBar = _G.HasVehicleActionBar
		C_ActionBar.HasOverrideActionBar = _G.HasOverrideActionBar
		C_ActionBar.HasTempShapeshiftActionBar = _G.HasTempShapeshiftActionBar
		C_ActionBar.GetVehicleBarIndex = function()
			return env.vehiclePage or 16
		end
		C_ActionBar.GetOverrideBarIndex = function()
			return env.overridePage or 18
		end
		C_ActionBar.GetTempShapeshiftBarIndex = function()
			return env.shapeshiftPage or 17
		end
		C_ActionBar.IsPossessBarVisible = function()
			return env.possessbar or false
		end
	end
	C_Spell.GetSpellInfo = function(idOrName)
		return SPELLS[idOrName] or SPELLS_BY_NAME[idOrName]
	end
	if env.allowActions then
		Wise.IsActionAllowed = function()
			return true
		end
	end
	-- Wise:GetOverrideBarButtonCount caches its first non-zero probe, so clear it
	-- around the body to force a re-probe against the stubbed frame set.
	for i = 1, 32 do
		if i <= buttons then
			local name = "OverrideActionBarButton" .. i
			_G[name] = {
				GetName = function()
					return name
				end,
			}
		else
			_G["OverrideActionBarButton" .. i] = nil
		end
	end
	Wise:ResetOverrideBarButtonCount()

	local ok, err = pcall(fn, env)

	for _, k in ipairs(GLOBAL_STUBS) do
		_G[k] = savedG[k]
	end
	if C_ActionBar then
		for _, k in ipairs(C_ACTIONBAR_STUBS) do
			C_ActionBar[k] = savedC[k]
		end
	end
	C_Spell.GetSpellInfo = savedSpellInfo
	Wise.IsActionAllowed = savedIsActionAllowed
	for i = 1, 32 do
		_G["OverrideActionBarButton" .. i] = savedFrames[i]
	end
	Wise:ResetOverrideBarButtonCount()

	if not ok then
		error(err, 0)
	end
end

-- LEGACY per-button macros, as compiled Aug-Dec 2026 before migration V9
-- (vehicle/override line, possess line, then the class fallback). A custom macro
-- the user typed in that form still has to display correctly, so the
-- OverrideActionBarButtonN display path keeps these tests. Current compiled
-- macros click Wise's own buttons: see the "Wise vehicle buttons" tests below.
local btn1Macro =
	"#showtooltip\n/click [overridebar][canexitvehicle] OverrideActionBarButton1\n/click [possessbar][bonusbar:5] ActionButton1\n/cast [nooverridebar,nocanexitvehicle] Tranquility"
local btn2Macro =
	"#showtooltip\n/click [overridebar][canexitvehicle] OverrideActionBarButton2\n/click [possessbar][bonusbar:5] ActionButton2\n/cast [nooverridebar,nocanexitvehicle] Skull Bash"

-- ── NegateConditional ───────────────────────────────────────────────────────

test("NegateConditional: single tokens flip with and without the no prefix", function()
	check(Wise:NegateConditional("[combat]") == "[nocombat]", "combat negate failed")
	check(Wise:NegateConditional("[nocombat]") == "[combat]", "nocombat negate failed")
end)

test("NegateConditional: multiple groups become one AND of negated tokens", function()
	local negated = Wise:NegateConditional("[vehicleui][overridebar]")
	check(negated == "[novehicleui,nooverridebar]", "multi-group negate failed, got: " .. tostring(negated))
end)

test("NegateConditional: bonusbar has no negation form and is omitted", function()
	-- [nobonusbar:5] is invalid syntax in WoW macros and poisons the whole bracket.
	local negatedPos = Wise:NegateConditional("[possessbar][bonusbar:5]")
	check(negatedPos == "[nopossessbar]", "possess negate failed, got: " .. tostring(negatedPos))
	check(not tostring(negatedPos):find("bonusbar", 1, true), "bonusbar must never be negated, got: " .. tostring(negatedPos))
end)

-- ── ComputeEffectiveConditions ──────────────────────────────────────────────

local function specialBarStates()
	return {
		{ type = "action", value = 134, conditions = "[vehicleui][overridebar]", exclusive = true },
		{ type = "action", value = 122, conditions = "[possessbar][bonusbar:5]", exclusive = true },
		{ type = "spell", value = 106839, conditions = "", exclusive = false },
	}
end

test("ComputeEffectiveConditions: special bar states do not negate each other", function()
	local states = specialBarStates()
	local c1 = Wise:ComputeEffectiveConditions(states, 1)
	local c2 = Wise:ComputeEffectiveConditions(states, 2)
	check(c1 == "[vehicleui][overridebar]", "State 1 negated state 2 erroneously: " .. tostring(c1))
	check(c2 == "[possessbar][bonusbar:5]", "State 2 negated state 1 erroneously: " .. tostring(c2))
end)

test("ComputeEffectiveConditions: fallback inherits only valid special bar negations", function()
	local states = specialBarStates()
	local c3 = Wise:ComputeEffectiveConditions(states, 3)
	check(
		c3:find("novehicleui", 1, true)
			and c3:find("nooverridebar", 1, true)
			and c3:find("nopossessbar", 1, true)
			and not c3:find("nobonusbar", 1, true),
		"State 3 must inherit valid special bar negations, got: " .. tostring(c3)
	)
end)

-- ── FilterMacroTextForCharacter ─────────────────────────────────────────────

-- The node's condition is the LEGACY [canexitvehicle] form: the compiler must
-- normalise it, or a slot saved before V9 would still gate on it.
test("FilterMacroTextForCharacter: vehicle line present, class spell gated on novehicleui", function()
	withVehicleEnv({ allowActions = true }, function()
		local compiledAction = {
			type = "misc",
			value = "custom_macro",
			pathNodeIds = { 1, 2, 3 },
		}
		local graph = {
			nodes = {
				{
					id = 1,
					action = { type = "action", value = 134, conditions = "[overridebar][canexitvehicle]", exclusive = true },
					condition = "[overridebar][canexitvehicle]",
				},
				{
					id = 2,
					action = { type = "action", value = 122, conditions = "[possessbar][bonusbar:5]", exclusive = true },
					condition = "[possessbar][bonusbar:5]",
				},
				{
					id = 3,
					action = { type = "spell", value = 106839, conditions = "", exclusive = false },
					condition = "",
				},
			},
		}

		local macroText = Wise:FilterMacroTextForCharacter(compiledAction, graph)
		check(macroText ~= nil, "FilterMacroTextForCharacter returned no macro text")

		check(macroText:find("/click [vehicleui] WiseVehicleBtn2", 1, true), "Vehicle line missing, got: " .. macroText)
		check(
			macroText:find("/click [overridebar,novehicleui] WiseOverrideBtn2", 1, true),
			"Override line missing, got: " .. macroText
		)
		check(
			macroText:find("/cast %[[^%]]*novehicleui[^%]]*%] Skull Bash"),
			"Skull bash must be gated on novehicleui, got: " .. macroText
		)
		check(not macroText:find("canexitvehicle", 1, true), "legacy [canexitvehicle] survived: " .. macroText)
		check(not macroText:find("OverrideActionBarButton", 1, true), "still clicks Blizzard's frame: " .. macroText)
	end)
end)

-- ── ResolveMacroData ────────────────────────────────────────────────────────

test("ResolveMacroData: War Turtle slot 1 resolves the vehicle ability", function()
	-- Slot 1 (181 on vehicle page 16) has Turtle Strike. Base slot 1 holds Wrath,
	-- which must never be picked up while the vehicle is active.
	withVehicleEnv({
		canexitvehicle = true,
		textures = { [181] = 132145, [1] = 222333, [2] = 222444 },
	}, function()
		local t1, v1, i1 = Wise:ResolveMacroData(btn1Macro)
		check(
			t1 == "action" and v1 == 133 and i1 == 132145,
			"Button 1 must resolve Turtle Strike, got: " .. tostring(t1) .. ", " .. tostring(v1) .. ", " .. tostring(i1)
		)
	end)
end)

test("ResolveMacroData: War Turtle empty slot 2 resolves to nil, never base bar spells", function()
	-- Slot 2 (182 on vehicle page 16) is EMPTY. Base slot 2 holds Moonfire.
	withVehicleEnv({
		canexitvehicle = true,
		textures = { [181] = 132145, [182] = nil, [1] = 222333, [2] = 222444 },
	}, function()
		local t2, v2, i2 = Wise:ResolveMacroData(btn2Macro)
		check(
			t2 == nil and v2 == nil and i2 == nil,
			"Button 2 must resolve to nil (empty slot, NEVER Wrath/Moonfire), got: "
				.. tostring(t2)
				.. ", "
				.. tostring(v2)
				.. ", "
				.. tostring(i2)
		)
	end)
end)

test("ResolveMacroData: dismounting the War Turtle falls back to the class spells", function()
	withVehicleEnv({
		canexitvehicle = false,
		textures = { [181] = 132145, [1] = 222333, [2] = 222444 },
	}, function()
		local t1, v1, i1 = Wise:ResolveMacroData(btn1Macro)
		check(
			t1 == "spell" and v1 == 740 and i1 == 136107,
			"Button 1 off vehicle must resolve Tranquility, got: " .. tostring(t1)
		)

		local t2, v2, i2 = Wise:ResolveMacroData(btn2Macro)
		check(
			t2 == "spell" and v2 == 106839 and i2 == 236302,
			"Button 2 off vehicle must resolve Skull Bash, got: " .. tostring(t2)
		)
	end)
end)

test("ResolveMacroData: possess vehicle (possessbar + bonusbar:5 + canexitvehicle)", function()
	withVehicleEnv({
		possessbar = true,
		bonusbar5 = true,
		canexitvehicle = true,
		textures = { [181] = 999111 },
	}, function()
		local t5, v5, i5 = Wise:ResolveMacroData(btn1Macro)
		check(
			t5 == "action" and v5 == 133 and i5 == 999111,
			"Possess vehicle must resolve spell 1, got: " .. tostring(t5) .. ", " .. tostring(v5) .. ", " .. tostring(i5)
		)

		local t5b = Wise:ResolveMacroData(btn2Macro)
		check(t5b == nil, "Possess vehicle slot 2 must be nil (empty), got: " .. tostring(t5b))
	end)
end)

test("ResolveMacroData: skinned vehicle (overridebar + canexitvehicle)", function()
	withVehicleEnv({
		overridebar = true,
		canexitvehicle = true,
		textures = { [181] = 888222 },
	}, function()
		local t6, v6, i6 = Wise:ResolveMacroData(btn1Macro)
		check(
			t6 == "action" and v6 == 133 and i6 == 888222,
			"Skinned vehicle must resolve spell 1, got: " .. tostring(t6) .. ", " .. tostring(v6) .. ", " .. tostring(i6)
		)
	end)
end)

-- ── GetSecureAttributes: slots 7 and 8 ──────────────────────────────────────

test("GetSecureAttributes: slots 7 and 8 click their own vehicle and override buttons (not button 1)", function()
	withVehicleEnv({}, function()
		local cond = Wise.SpecialBar.OVERRIDE_CONDITIONS
		local _, _, s7Val = Wise:GetSecureAttributes({ type = "action", value = 139, conditions = cond }, cond)
		assertEquals("/click [vehicleui] WiseVehicleBtn7\n/click [overridebar,novehicleui] WiseOverrideBtn7", s7Val)

		local _, _, s8Val = Wise:GetSecureAttributes({ type = "action", value = 140, conditions = cond }, cond)
		assertEquals("/click [vehicleui] WiseVehicleBtn8\n/click [overridebar,novehicleui] WiseOverrideBtn8", s8Val)
	end)
end)

-- ── Empty vehicle slots: no question marks ──────────────────────────────────

test("ResolveMacroData: empty vehicle slots resolve to nil icons (no question marks)", function()
	-- Skinned vehicle up, but slots 5 and 7 hold nothing.
	withVehicleEnv({ overridebar = true, canexitvehicle = true }, function()
		local btn5Macro =
			"#showtooltip\n/click [overridebar][canexitvehicle] OverrideActionBarButton5\n/click [possessbar][bonusbar:5] ActionButton5"
		local _, _, i5 = Wise:ResolveMacroData(btn5Macro)
		check(i5 == nil, "Slot 5 icon must be nil (hidden), got: " .. tostring(i5))

		local btn7Macro =
			"#showtooltip\n/click [overridebar][canexitvehicle] OverrideActionBarButton7\n/click [possessbar][bonusbar:5] ActionButton7"
		local _, _, i7 = Wise:ResolveMacroData(btn7Macro)
		check(i7 == nil, "Slot 7 icon must be nil (hidden), got: " .. tostring(i7))
	end)
end)

-- ── Slots 7 and 8 on a vehicle with class fallbacks ─────────────────────────

local slot7FullMacro =
	"#showtooltip\n/click [overridebar][canexitvehicle] OverrideActionBarButton7\n/click [canexitvehicle] OverrideActionBarButton7\n/click [possessbar][bonusbar:5] ActionButton7\n/cast [nooverridebar,nocanexitvehicle,nopossessbar,nobonusbar:5] Switch Flight Style"
local slot8FullMacro =
	"#showtooltip\n/click [overridebar][canexitvehicle] OverrideActionBarButton8\n/click [canexitvehicle] OverrideActionBarButton8\n/click [possessbar][bonusbar:5] ActionButton8\n/cast [nooverridebar,nocanexitvehicle,nopossessbar,nobonusbar:5] Whirling Surge"

test("ResolveMacroData: slots 7 and 8 on a 6-button vehicle never fall through to class spells", function()
	-- Only 6 OverrideActionBarButton frames exist, so 7 and 8 are past the bar.
	withVehicleEnv({ canexitvehicle = true, buttons = 6 }, function()
		local t7, v7, i7 = Wise:ResolveMacroData(slot7FullMacro)
		check(
			t7 == nil and v7 == nil and i7 == nil,
			"Slot 7 on vehicle must be nil/empty, but got: " .. tostring(t7) .. ", " .. tostring(v7)
		)

		local t8, v8, i8 = Wise:ResolveMacroData(slot8FullMacro)
		check(
			t8 == nil and v8 == nil and i8 == nil,
			"Slot 8 on vehicle must be nil/empty, but got: " .. tostring(t8) .. ", " .. tostring(v8)
		)
	end)
end)

test("ResolveMacroData: a texture behind a nonexistent override button is not trusted", function()
	-- Same as above, but the action slots behind buttons 7 and 8 report an icon
	-- (187/188 on vehicle page 16). With no such frame the /click could never
	-- fire, so the display must stay empty rather than show a dead button.
	withVehicleEnv({
		canexitvehicle = true,
		buttons = 6,
		textures = { [187] = 555111, [188] = 555222 },
	}, function()
		local t7, v7, i7 = Wise:ResolveMacroData(slot7FullMacro)
		check(
			t7 == nil and v7 == nil and i7 == nil,
			"Slot 7 past the bar must be nil/empty, but got: " .. tostring(t7) .. ", " .. tostring(v7)
		)
		local t8, v8, i8 = Wise:ResolveMacroData(slot8FullMacro)
		check(
			t8 == nil and v8 == nil and i8 == nil,
			"Slot 8 past the bar must be nil/empty, but got: " .. tostring(t8) .. ", " .. tostring(v8)
		)
	end)
end)

test("ResolveMacroData: slot 7 dismounted resolves the class fallback", function()
	withVehicleEnv({ canexitvehicle = false, buttons = 6 }, function()
		local t7, v7 = Wise:ResolveMacroData(slot7FullMacro)
		check(
			t7 == "spell" and v7 == 460002,
			"Slot 7 dismounted must resolve Switch Flight Style, got: " .. tostring(t7)
		)
	end)
end)

-- ── Wise vehicle buttons (core/SpecialBarButtons.lua) ───────────────────────
--
-- The report these came from: on Open Sea Fishing's boat (Dec 2026) Wise's
-- override slots didn't show or use the boat's abilities. It was first blamed on
-- [canexitvehicle], but the boat turned out to be a skinned override bar you CAN
-- leave (its test below), and why the old route failed there was never pinned
-- down. Routing through Wise's own buttons fixed it in game on 2026-12-13. The
-- general flaws still hold, from Blizzard source: [canexitvehicle] is false on
-- vehicles you can't leave, and OverrideActionBarButtonN's page is set only for
-- skinned bars.

-- Which commands one press runs: every /click, /cast and /use line whose options
-- pass under the stubbed parser, in macro order. Several lines can fire on one
-- press, so the whole list is the thing to check, not just the first match.
local function firedTargets(macroText)
	local fired = {}
	for line in macroText:gmatch("[^\n]+") do
		local cmd, args = line:match("^(/%a+)%s+(.*)$")
		if cmd == "/click" or cmd == "/cast" or cmd == "/use" then
			local target = SecureCmdOptionParse(args)
			if target and target ~= "" then
				fired[#fired + 1] = target
			end
		end
	end
	return table.concat(fired, " + ")
end

-- Wisecraic's real slot 1 (WTF, 2026-12-06): an exclusive override node saved as
-- [overridebar][vehicleui], an exclusive possess node, then Tranquility. Must
-- run inside withVehicleEnv({ allowActions = true }).
local function wisecraicSlot1Macro()
	local graph = {
		nodes = {
			{
				id = 1,
				action = { type = "action", value = 133, conditions = "[overridebar][vehicleui]", exclusive = true },
				condition = "[overridebar][vehicleui]",
			},
			{
				id = 2,
				action = { type = "action", value = 121, conditions = "[possessbar][bonusbar:5]", exclusive = true },
				condition = "[possessbar][bonusbar:5]",
			},
			{
				id = 3,
				action = { type = "spell", value = 740, conditions = "", exclusive = false },
				condition = "",
			},
		},
	}
	return Wise:FilterMacroTextForCharacter({ type = "misc", value = "custom_macro", pathNodeIds = { 1, 2, 3 } }, graph)
end

test("Wise vehicle buttons: Wisecraic slot 1 compiles to the vehicle-first macro", function()
	withVehicleEnv({ allowActions = true }, function()
		local macroText = wisecraicSlot1Macro()
		local lines = {}
		for line in macroText:gmatch("[^\n]+") do
			lines[#lines + 1] = line
		end
		assertEquals("#showtooltip", lines[1])
		assertEquals("/click [vehicleui] WiseVehicleBtn1", lines[2])
		assertEquals("/click [overridebar,novehicleui] WiseOverrideBtn1", lines[3])
		-- The possess node's own vehicle line is a duplicate of line 2, deduplicated.
		assertEquals("/click [possessbar,novehicleui][bonusbar:5,novehicleui] ActionButton1", lines[4])
		check(
			lines[5]
				and lines[5]:find("novehicleui", 1, true)
				and lines[5]:find("nooverridebar", 1, true)
				and lines[5]:find("nopossessbar", 1, true)
				and lines[5]:find("Tranquility", 1, true),
			"class spell line not fully gated: " .. tostring(lines[5])
		)
		assertEquals(5, #lines)
	end)
end)

test("Wise vehicle buttons: a locked-in vehicle fires the vehicle ability only", function()
	withVehicleEnv({ allowActions = true }, function(env)
		local macroText = wisecraicSlot1Macro()
		env.vehicleui = true
		env.canexitvehicle = false
		env.textures = { [181] = 4444, [1] = 136107 }
		assertEquals("WiseVehicleBtn1", firedTargets(macroText))
		local t, v, icon = Wise:ResolveMacroData(macroText)
		check(t == "action" and v == 181 and icon == 4444, "display: " .. tostring(t) .. ", " .. tostring(v) .. ", " .. tostring(icon))
	end)
end)

test("Wise vehicle buttons: a locked-in vehicle's empty slot shows nothing, never the class spell", function()
	withVehicleEnv({ allowActions = true }, function(env)
		local macroText = wisecraicSlot1Macro()
		env.vehicleui = true
		env.textures = { [1] = 136107 }
		local t, v, icon = Wise:ResolveMacroData(macroText)
		check(t == nil and v == nil and icon == nil, "display: " .. tostring(t) .. ", " .. tostring(v) .. ", " .. tostring(icon))
	end)
end)

test("Wise vehicle buttons: an exitable unskinned vehicle (war turtle) fires the vehicle ability only", function()
	withVehicleEnv({ allowActions = true }, function(env)
		local macroText = wisecraicSlot1Macro()
		env.canexitvehicle = true
		assertEquals("WiseVehicleBtn1", firedTargets(macroText))
	end)
end)

test("Wise vehicle buttons: a skinned vehicle raising [overridebar] too (Xeronia) fires once", function()
	withVehicleEnv({ allowActions = true }, function(env)
		local macroText = wisecraicSlot1Macro()
		env.vehicleui = true
		env.overridebar = true
		-- Vehicle page only, as Blizzard shows: not the override button as well.
		assertEquals("WiseVehicleBtn1", firedTargets(macroText))
	end)
end)

test("Wise vehicle buttons: a plain override bar (Stormwind torch) fires the override ability", function()
	withVehicleEnv({ allowActions = true }, function(env)
		local macroText = wisecraicSlot1Macro()
		env.overridebar = true
		env.textures = { [205] = 5555 }
		assertEquals("WiseOverrideBtn1", firedTargets(macroText))
		local t, v, icon = Wise:ResolveMacroData(macroText)
		check(t == "action" and v == 205 and icon == 5555, "display: " .. tostring(t) .. ", " .. tostring(v) .. ", " .. tostring(icon))
	end)
end)

-- Open Sea Fishing's boat exactly as /wise ovrdbg captured it on 2026-12-13
-- (12.1.7): a skinned override bar you can leave, not a vehicle UI. The game
-- says UnitInVehicle, but [vehicleui] is false and [canexitvehicle] is true.
-- The pages are 31 / 32 / 33 now, not 16 / 17 / 18, so the boat's two abilities
-- are on slots 385 and 386. This setup worked in game the same day.
test("Wise vehicle buttons: Open Sea Fishing's boat (exitable override bar, page 33) fires the override ability", function()
	local env = {
		allowActions = true,
		overridebar = true,
		canexitvehicle = true,
		vehicleui = false,
		vehiclePage = 31,
		shapeshiftPage = 32,
		overridePage = 33,
		textures = { [385] = 2065634, [386] = 1851463, [1] = 136107 },
	}
	withVehicleEnv(env, function()
		local macroText = wisecraicSlot1Macro()
		assertEquals("WiseOverrideBtn1", firedTargets(macroText))
		assertEquals(385, Wise.SpecialBar.OverrideSlot(1))
		assertEquals(386, Wise.SpecialBar.OverrideSlot(2))
		local t, v, icon = Wise:ResolveMacroData(macroText)
		check(
			t == "action" and v == 385 and icon == 2065634,
			"display: " .. tostring(t) .. ", " .. tostring(v) .. ", " .. tostring(icon)
		)
	end)
end)

test("Wise vehicle buttons: possess without a vehicle clicks ActionButtonN", function()
	withVehicleEnv({ allowActions = true }, function(env)
		local macroText = wisecraicSlot1Macro()
		env.possessbar = true
		assertEquals("ActionButton1", firedTargets(macroText))
	end)
end)

test("Wise vehicle buttons: a possess vehicle fires the vehicle page only", function()
	withVehicleEnv({ allowActions = true }, function(env)
		local macroText = wisecraicSlot1Macro()
		env.possessbar = true
		env.vehicleui = true
		assertEquals("WiseVehicleBtn1", firedTargets(macroText))
	end)
end)

test("Wise vehicle buttons: with no special bar the class spell fires and shows", function()
	withVehicleEnv({ allowActions = true }, function()
		local macroText = wisecraicSlot1Macro()
		assertEquals("Tranquility", firedTargets(macroText))
		local t, v = Wise:ResolveMacroData(macroText)
		check(t == "spell" and v == 740, "display: " .. tostring(t) .. ", " .. tostring(v))
	end)
end)

test("Wise vehicle buttons: slot 7 on a vehicle shows and fires its own ability", function()
	-- The proxies exist for all 12 indices, so slot 7 is no longer clamped to
	-- the length of Blizzard's override bar frame.
	withVehicleEnv({ vehicleui = true, textures = { [187] = 7777 } }, function()
		local macroText = "#showtooltip\n" .. Wise.SpecialBar.BuildOverrideClickLines(7, "")
		assertEquals("WiseVehicleBtn7", firedTargets(macroText))
		local t, v, icon = Wise:ResolveMacroData(macroText)
		check(t == "action" and v == 187 and icon == 7777, "display: " .. tostring(t) .. ", " .. tostring(v) .. ", " .. tostring(icon))
	end)
end)

test("BuildOverrideClickLines: other conditions merge into both routes", function()
	local SB = Wise.SpecialBar
	assertEquals("/click [vehicleui] WiseVehicleBtn3\n/click [overridebar,novehicleui] WiseOverrideBtn3", SB.BuildOverrideClickLines(3, ""))
	-- One group per (incoming group x route): never a bare caller group, which
	-- would be a separate OR clause that matches with no bar up at all.
	assertEquals(
		"/click [mod:shift,vehicleui] WiseVehicleBtn3\n/click [mod:shift,overridebar,novehicleui] WiseOverrideBtn3",
		SB.BuildOverrideClickLines(3, "[mod:shift]")
	)
	-- Exclusions from an earlier exclusive state stay; duplicate clauses collapse.
	assertEquals(
		"/click [nocombat,vehicleui] WiseVehicleBtn2\n/click [nocombat,overridebar,novehicleui] WiseOverrideBtn2",
		SB.BuildOverrideClickLines(2, "[vehicleui,nocombat][overridebar,nocombat]")
	)
	-- The legacy condition is just another spelling of "a special bar is up".
	assertEquals(SB.BuildOverrideClickLines(1, ""), SB.BuildOverrideClickLines(1, "[overridebar][canexitvehicle]"))
	-- A group that rules vehicles out drops the vehicle route entirely.
	assertEquals("/click [novehicleui,overridebar] WiseOverrideBtn1", SB.BuildOverrideClickLines(1, "[novehicleui]"))
end)

test("BuildPossessClickLines: vehicle first, then ActionButtonN with no vehicle", function()
	local SB = Wise.SpecialBar
	assertEquals(
		"/click [vehicleui] WiseVehicleBtn4\n/click [possessbar,novehicleui][bonusbar:5,novehicleui] ActionButton4",
		SB.BuildPossessClickLines(4, "[possessbar][bonusbar:5]")
	)
	-- Never an unconditional ActionButtonN: that is the player's own bar.
	assertEquals(SB.BuildPossessClickLines(4, "[possessbar][bonusbar:5]"), SB.BuildPossessClickLines(4, ""))
end)

test("GetSecureAttributes: misc override/possess slots click Wise's buttons for every index", function()
	local _, _, ovr = Wise:GetSecureAttributes({ type = "misc", value = "overridebar" }, "", 9)
	assertEquals("/click [vehicleui] WiseVehicleBtn9\n/click [overridebar,novehicleui] WiseOverrideBtn9", ovr)
	local _, _, pos = Wise:GetSecureAttributes({ type = "misc", value = "possessbar" }, "", 2)
	assertEquals("/click [vehicleui] WiseVehicleBtn2\n/click [possessbar,novehicleui] ActionButton2", pos)
end)

test("Wise vehicle buttons: the frames exist and fire their page's slot on a key-up click", function()
	local SB = Wise.SpecialBar
	for i = 1, 12 do
		local veh = _G["WiseVehicleBtn" .. i]
		local ovr = _G["WiseOverrideBtn" .. i]
		check(veh and ovr, "button " .. i .. " missing")
		assertEquals("action", veh:GetAttribute("type"))
		assertEquals(SB.VehicleSlot(i), veh:GetAttribute("action"))
		assertEquals(SB.OverrideSlot(i), ovr:GetAttribute("action"))
		-- /click sends key-up; without this a SecureActionButtonTemplate acts on
		-- key-down only (ActionButtonUseKeyDown) and the click does nothing.
		assertEquals(false, veh:GetAttribute("useOnKeyDown"))
		assertEquals(false, ovr:GetAttribute("useOnKeyDown"))
	end
	withVehicleEnv({}, function()
		-- Vehicle page 16 and override page 18 (stubbed) give 181-192 and 205-216.
		assertEquals(181, SB.VehicleSlot(1))
		assertEquals(216, SB.OverrideSlot(12))
	end)
end)

test("MigrateLegacyConditions: repairs override states in both saved shapes, nothing else", function()
	withVehicleEnv({ allowActions = true }, function()
		local legacy = "[overridebar][canexitvehicle]"
		local groups = {
			ArrayBar = {
				actions = {
					[1] = {
						{ type = "action", value = 133, conditions = legacy, exclusive = true },
						{ type = "action", value = 121, conditions = "[possessbar][bonusbar:5]", exclusive = true },
						-- A user's own [canexitvehicle] spell is not an override state.
						{ type = "spell", value = 740, conditions = "[canexitvehicle]" },
					},
				},
			},
			GraphBar = {
				actions = {
					[1] = {
						graph = {
							nodes = {
								{ id = 1, action = { type = "action", value = 134, conditions = legacy, exclusive = true }, condition = legacy },
								{ id = 2, action = { type = "spell", value = 106839, conditions = "" }, condition = "" },
							},
							connections = { { from = 1, to = 2 } },
						},
					},
				},
			},
		}
		local rewritten, recompiled = Wise.SpecialBar.MigrateLegacyConditions(groups)
		local arr = groups.ArrayBar.actions[1]
		assertEquals(Wise.SpecialBar.OVERRIDE_CONDITIONS, arr[1].conditions)
		assertEquals("[possessbar][bonusbar:5]", arr[2].conditions)
		assertEquals("[canexitvehicle]", arr[3].conditions)
		local node = groups.GraphBar.actions[1].graph.nodes[1]
		assertEquals(Wise.SpecialBar.OVERRIDE_CONDITIONS, node.action.conditions)
		assertEquals(Wise.SpecialBar.OVERRIDE_CONDITIONS, node.condition)
		assertEquals(2, rewritten)
		assertEquals(1, recompiled)
		local compiled = groups.GraphBar.actions[1][1]
		check(
			compiled and compiled.macroText and compiled.macroText:find("WiseVehicleBtn2", 1, true),
			"graph slot not recompiled to Wise's buttons: " .. tostring(compiled and compiled.macroText)
		)
	end)
end)

test("withVehicleEnv: restores every global and field it stubbed", function()
	local before = {}
	for _, k in ipairs(GLOBAL_STUBS) do
		before[k] = _G[k]
	end
	local beforeSpell = C_Spell.GetSpellInfo
	local beforeAllowed = Wise.IsActionAllowed
	local beforeFrame = _G.OverrideActionBarButton1

	withVehicleEnv({ allowActions = true, buttons = 3 }, function()
		check(_G.SecureCmdOptionParse ~= before.SecureCmdOptionParse, "SecureCmdOptionParse was not stubbed")
	end)
	-- Also restored when the body throws.
	local ok = pcall(withVehicleEnv, {}, function()
		error("boom")
	end)
	assertEquals(false, ok)

	for _, k in ipairs(GLOBAL_STUBS) do
		check(_G[k] == before[k], k .. " was not restored")
	end
	check(C_Spell.GetSpellInfo == beforeSpell, "C_Spell.GetSpellInfo was not restored")
	check(Wise.IsActionAllowed == beforeAllowed, "Wise.IsActionAllowed was not restored")
	check(_G.OverrideActionBarButton1 == beforeFrame, "OverrideActionBarButton1 was not restored")
end)
