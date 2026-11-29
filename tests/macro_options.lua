-- Tests for macro option validation and the 255-character macrotext limit
-- (modules/Macro.lua: FindMacroOptionProblems, GetMacroSaveProblem, FitMacroText,
-- FitMacroTextForButton; core/GUI.lua: GetSecureAttributes custom_macro branch).
--
-- The long macro below is the real compiled step that produced
-- "Unknown macro option: overri" in-game (2026-11-27): 442 characters, and the
-- client's cut at 255 landed inside "[nooverridebar".

local GUARD = "[nooverridebar,nocanexitvehicle,nopossessbar]"
local LONG_MACRO = table.concat({
	"#showtooltip",
	"/click [overridebar][canexitvehicle] OverrideActionBarButton1",
	"/click [canexitvehicle] OverrideActionBarButton1",
	"/click [possessbar][bonusbar:5] ActionButton1",
	"/cast " .. GUARD .. " Prismatic Barrier",
	"/cast " .. GUARD .. " Blazing Barrier",
	"/cast " .. GUARD .. " Tranquility",
	"/cast " .. GUARD .. " Ultimate Penitence",
}, "\n")

local function check(cond, msg)
	if not cond then
		error(msg, 2)
	end
end

test("MacroOptions: the real compiled macro is valid text but over the limit", function()
	assertEquals(442, #LONG_MACRO)
	check(Wise:FindMacroOptionProblems(LONG_MACRO) == nil, "valid options were flagged")
	local problem = Wise:GetMacroSaveProblem(LONG_MACRO)
	check(problem and problem:find("442/255", 1, true), "length not reported: " .. tostring(problem))
end)

test("MacroOptions: a raw cut at 255 reproduces the in-game error token", function()
	local cut = LONG_MACRO:sub(1, 255)
	local problems = Wise:FindMacroOptionProblems(cut)
	check(problems and problems[1].kind == "unclosed", "unclosed bracket not found")
	check(problems[1].option:find("[nooverri", 1, true) == 1, "cut token was " .. tostring(problems[1].option))
end)

test("MacroOptions: FitMacroText cuts at a whole line", function()
	local fitted, dropped = Wise:FitMacroText(LONG_MACRO)
	check(#fitted <= 255, "fitted text is " .. #fitted)
	check(Wise:FindMacroOptionProblems(fitted) == nil, "fitted text still has a broken option")
	check(fitted:sub(-#"Prismatic Barrier") == "Prismatic Barrier", "last kept line: " .. fitted:match("[^\n]*$"))
	assertEquals(3, #dropped)
	check(dropped[1]:find("Blazing Barrier", 1, true), "first dropped line: " .. dropped[1])
	local same, none = Wise:FitMacroText("/cast Fireball")
	assertEquals("/cast Fireball", same)
	assertEquals(nil, none)
end)

test("MacroOptions: unknown, Wise-only and negated options", function()
	local p = Wise:FindMacroOptionProblems("/cast [combat,nooverri] Fireball")
	check(p and p[1].option == "nooverri" and p[1].kind == "unknown", "nooverri not flagged")
	p = Wise:FindMacroOptionProblems("/cast [bank] Fireball")
	check(p and p[1].kind == "wise", "Wise token not flagged as wise")
	check(
		Wise:FindMacroOptionProblems("/cast [nocombat,mod:shift/ctrl,@mouseover,harm,nodead][] Fireball") == nil,
		"valid options flagged"
	)
	check(Wise:FindMacroOptionProblems("/cast [target=focus,exists] Polymorph; [@Wisecraic] Rejuvenation") == nil, "unit targets flagged")
	check(Wise:FindMacroOptionProblems("#showtooltip [mod:alt] Hearthstone; Fireball") == nil, "#showtooltip flagged")
	p = Wise:FindMacroOptionProblems("/cast [mod] A; [comabt] B")
	check(p and p[1].option == "comabt", "second clause not checked")
end)

test("MacroOptions: brackets in chat and script lines are not options", function()
	check(Wise:FindMacroOptionProblems("/p [Kick] on me") == nil, "chat text flagged")
	check(Wise:FindMacroOptionProblems("/run local t={1} print(t[1])") == nil, "Lua indexing flagged")
end)

test("MacroOptions: save problem reports the line number", function()
	local problem = Wise:GetMacroSaveProblem("#showtooltip\n/cast [overri] Fireball")
	check(problem and problem:find("line 2", 1, true), "problem: " .. tostring(problem))
	assertEquals(nil, Wise:GetMacroSaveProblem("#showtooltip\n/cast [combat] Fireball"))
end)

-- Prints one "Wise: a macro is 442 characters" notice into the test output; that
-- is expected. (print is deliberately not stubbed: the runner reports through it.)
test("MacroOptions: secure attributes never carry more than 255 characters", function()
	local sType, sAttr, sValue = Wise:GetSecureAttributes({ type = "misc", value = "custom_macro", macroText = LONG_MACRO }, "")
	assertEquals("macro", sType)
	assertEquals("macrotext", sAttr)
	check(#sValue <= 255, "macrotext is " .. #sValue)
	check(Wise:FindMacroOptionProblems(sValue) == nil, "macrotext has a broken option")
end)

test("MacroOptions: conditions with unknown options are not savable", function()
	check(Wise.IsSavableCondition("[combat,nomod:shift]"), "valid condition refused")
	check(Wise.IsSavableCondition("[bank][shapeshift]"), "custom/native condition refused")
	check(Wise.IsSavableCondition(""), "empty condition refused")
	check(not Wise.IsSavableCondition("[nooverri]"), "unknown condition accepted")
end)
