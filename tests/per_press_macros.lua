-- Per-press macrotext (modules/MacroPerPress.lua, experimental). The builder is
-- checked in plain Lua; the secure BLOCK and Wise's RESOLVE_BLOCK run in the
-- restricted environment through SecureHandlerExecute. The sim cannot hold a
-- modifier key or dispatch a wrapped PreClick on Click(), so modifier
-- selection is only checked for the no-modifier press here.

local function check(cond, msg)
	if not cond then
		error(msg, 2)
	end
end

-- The Resto mouse-wheel macro from WiseDB, 2026-11-29 (382 characters once
-- #showtooltip goes).
local MOUSE_DOWN = table.concat({
	"#showtooltip",
	"/cast [flying] Second Wind(Skyriding)",
	"/cast [@mouseover,nochanneling,help,mod,noflying] Nature's Cure",
	"/cast [@mouseover,nochanneling,nohelp,mod,noflying] Soothe",
	"/castsequence [@focus,exists,nochanneling] reset=shift/5/combat Lifebloom, NULL; [@target,exists,help,nochanneling] reset=shift/5/combat Lifebloom, NULL; [@mouseover,help,nochanneling] reset=shift/5/combat Lifebloom, NULL",
}, "\n")

local function secureFrame(attrs)
	local f = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate, SecureHandlerBaseTemplate")
	for k, v in pairs(attrs) do
		f:SetAttribute(k, v)
	end
	return f
end

-- The BLOCK's line-mode logic, outside the restricted environment, using the
-- same SecureCmdOptionParse. Used to check the secure run agrees with it.
local function expectedLineText(f, tag)
	local out = ""
	for j = 1, f:GetAttribute("isa_pp_n_" .. tag) or 0 do
		local g = f:GetAttribute("isa_pp_g_" .. tag .. "_" .. j) or ""
		if g == "" or SecureCmdOptionParse(g .. " true; false") == "true" then
			local fit
			for k = f:GetAttribute("isa_pp_v_" .. tag .. "_" .. j) or 1, 1, -1 do
				local l = f:GetAttribute("isa_pp_l_" .. tag .. "_" .. j .. "_" .. k) or ""
				local size = (out == "") and #l or (#out + 1 + #l)
				if l ~= "" and size <= 255 then
					fit = l
					break
				end
			end
			if not fit then
				break
			end
			out = (out == "") and fit or (out .. "\n" .. fit)
		end
	end
	return out
end

test("PerPress: nothing is built when off or when the macro fits", function()
	assertEquals(nil, Wise.PerPress.BuildAttributes(MOUSE_DOWN, "s", "off"))
	assertEquals(nil, Wise.PerPress.BuildAttributes("#showtooltip\n/cast Rejuvenation", "s", "line"))
	-- 258 with #showtooltip and a trailing space, 244 without: fits, no data
	local rejuv =
		"#showtooltip\n/use [@mouseover,nochanneling,dead] item:60854\n/use [combat,mod] 13\n/use [combat,mod] 14\n/target [@mouseover,noharm]\n/cast [combat,mod,nochanneling] Nature's Swiftness\n/castsequence [nochanneling] reset=target/5 Rejuvenation, Rejuvenation, NULL "
	assertEquals(nil, Wise.PerPress.BuildAttributes(rejuv, "s", "mod"))
end)

test("PerPress: gates, option variants and the state-change rule", function()
	local PP = Wise.PerPress
	assertEquals("[flying]", PP.LineGate("/cast [flying] Second Wind(Skyriding)"))
	assertEquals("", PP.LineGate("/cast Rejuvenation"))
	assertEquals("", PP.LineGate("/cast [mod] Swiftmend; Rejuvenation"))
	assertEquals("", PP.LineGate("/run local a = {1}; print(a[1])"))
	assertEquals("[nochanneling]", PP.LineGate("/castsequence [nochanneling] reset=target/5 Rejuvenation, NULL"))
	local v = PP.LineVariants("/cast [a] X; [b] Y; Z")
	assertEquals(3, #v)
	assertEquals("/cast [a] X", v[1])
	assertEquals("/cast [a] X; [b] Y", v[2])
	assertEquals(1, #PP.LineVariants("/run local a = 1; local b = 2"))
	local gates = PP.LineGates({ "/cast [mod] A", "/target [@mouseover,noharm]", "/cast [help] B" })
	assertEquals("[mod]", gates[1])
	assertEquals("", gates[3]) -- after /target the press re-reads options; keep ungated
end)

test("PerPress: modifier variants drop lines the press cannot use", function()
	local attrs = Wise.PerPress.BuildAttributes(MOUSE_DOWN, "s", "mod")
	check(attrs and attrs.isa_pp_mode_s == "mod", "no mod attributes")
	for key in pairs(Wise.PerPress.COMBOS) do
		local t = attrs["isa_pp_mv_s_" .. key]
		check(t and #t <= 255, "variant " .. key .. " is " .. tostring(t and #t))
	end
	check(not attrs.isa_pp_mv_s_n:find("Soothe", 1, true), "no-modifier variant kept a [mod] line")
	check(attrs.isa_pp_mv_s_s:find("Nature's Cure", 1, true), "shift variant lost Nature's Cure")
	check(attrs.isa_pp_mv_s_n:find("@target,exists,help", 1, true), "no-modifier variant lost the target option")
end)

test("PerPress: the secure BLOCK runs restricted and matches the plain logic", function()
	check(not Wise.PerPress.BLOCK:find("function", 1, true), "BLOCK uses the function keyword")
	-- Auto: MOUSE_DOWN is 259 characters with no modifier, so that press goes
	-- line by line and matches line mode.
	for _, mode in ipairs({ "line", "mod", "auto" }) do
		local attrs = Wise.PerPress.BuildAttributes(MOUSE_DOWN, "s", mode)
		local f = secureFrame(attrs)
		SecureHandlerExecute(
			f,
			[[
			local _rv_ref = self
			local _pp_tag = "s"
			local _pp_out = nil
			]] .. Wise.PerPress.BLOCK .. [[
			self:SetAttribute("pp_result", _pp_out)
		]]
		)
		local got = f:GetAttribute("pp_result")
		check(type(got) == "string" and #got <= 255, mode .. ": result " .. tostring(got and #got))
		local want = (mode == "mod") and attrs.isa_pp_mv_s_n or expectedLineText(f, "s")
		check(got == want, mode .. ": secure result differs:\n" .. tostring(got) .. "\n--- expected ---\n" .. tostring(want))
	end
end)

test("PerPress: Wise's RESOLVE_BLOCK uses the per-press text", function()
	check(Wise.RESOLVE_BLOCK and Wise.RESOLVE_BLOCK:find("isa_pp_mode_", 1, true), "RESOLVE_BLOCK has no per-press hook")
	local attrs = Wise.PerPress.BuildAttributes(MOUSE_DOWN, "s", "line")
	attrs.type = "macro"
	attrs.macrotext = Wise:FitMacroText(MOUSE_DOWN)
	attrs.isa_count = 0
	local f = secureFrame(attrs)
	SecureHandlerExecute(
		f,
		[[
		local _rv_ref = self
		local _rv_t, _rv_s, _rv_i, _rv_m
		]] .. Wise.RESOLVE_BLOCK .. [[
		self:SetAttribute("rv_t", _rv_t)
		self:SetAttribute("rv_m", _rv_m)
	]]
	)
	assertEquals("macro", f:GetAttribute("rv_t"))
	check(f:GetAttribute("rv_m") == expectedLineText(f, "s"), "RESOLVE_BLOCK kept the static text: " .. tostring(f:GetAttribute("rv_m")))
	-- A slot without per-press data keeps its own macrotext
	local g = secureFrame({ type = "macro", macrotext = "/cast Rejuvenation", isa_count = 0 })
	SecureHandlerExecute(
		g,
		[[
		local _rv_ref = self
		local _rv_t, _rv_s, _rv_i, _rv_m
		]] .. Wise.RESOLVE_BLOCK .. [[
		self:SetAttribute("rv_m", _rv_m)
	]]
	)
	assertEquals("/cast Rejuvenation", g:GetAttribute("rv_m"))
end)

-- ---------------------------------------------------------------------------
-- The insecure line-mode check behind the red X (PerPress.Evaluate)
-- ---------------------------------------------------------------------------

local function lineModel(text)
	local _, model = Wise.PerPress.BuildAttributes(text, "s", "line")
	check(model, "no line-mode model for a macro over 255 characters")
	return model
end

-- Gates all read true ("every modifier held"); an option string matches only
-- at its first clause that targets @mouseover, standing in for "no focus, no
-- friendly target, a friend under the mouse".
local function allGatesMouseoverOnly(s)
	if s:find(" true; false$") then
		return "true"
	end
	for clause in (s .. ";"):gmatch("([^;]*);") do
		if clause:find("@mouseover", 1, true) then
			return (clause:gsub("%b[]", ""):gsub("^%s+", ""):gsub("%s+$", ""))
		end
	end
	return nil
end

test("PerPress check: Evaluate picks the same text as the secure BLOCK", function()
	local attrs, model = Wise.PerPress.BuildAttributes(MOUSE_DOWN, "s", "line")
	local f = secureFrame(attrs)
	local text = Wise.PerPress.Evaluate(model, nil, true)
	check(text == expectedLineText(f, "s"), "Evaluate differs from BLOCK:\n" .. tostring(text))
end)

test("PerPress check: the test macro fails when off and fits in line mode", function()
	local PP = Wise.PerPress
	local fitted = Wise:FitMacroText(PP.TEST_MACRO)
	check(#PP.TEST_MACRO > 255, "test macro is not over 255 characters")
	check(not fitted:find("Mark of the Wild", 1, true), "off mode should leave Mark of the Wild out")
	check(not fitted:find("Wild Growth", 1, true), "off mode should leave Wild Growth out")
	-- No modifier can be held in the sim: only the [nomod] line applies.
	local text, lost = PP.Evaluate(lineModel(PP.TEST_MACRO), nil, true)
	assertEquals("/cast [nomod,@player] Mark of the Wild", text)
	assertEquals(nil, lost)
end)

test("PerPress check: holding every modifier leaves Wild Growth out", function()
	local PP = Wise.PerPress
	local text, lost, what = PP.Evaluate(lineModel(PP.TEST_MACRO), allGatesMouseoverOnly, true)
	assertEquals(3, lost)
	assertEquals("Wild Growth", what)
	check(#text <= 255 and text:find("Regrowth", 1, true), "Rejuvenation and Regrowth lines should still be sent")
end)

test("PerPress check: a cut option that applies now is reported, a kept one is not", function()
	local PP = Wise.PerPress
	local filler = "/run local wiseFiller = " .. string.rep("1", 170)
	-- Mouseover is the LAST option: cut to fit, and it is the one that applies.
	local late = filler .. "\n/cast [@focus,exists] Lifebloom; [@target,help] Lifebloom; [@mouseover,help] Lifebloom"
	local _, lost, what = PP.Evaluate(lineModel(late), allGatesMouseoverOnly)
	assertEquals(2, lost)
	assertEquals("Lifebloom", what)
	-- Mouseover is the FIRST option: it survives the cut, nothing is lost.
	local early = filler .. "\n/cast [@mouseover,help] Lifebloom; [@focus,exists] Lifebloom; [@target,help] Lifebloom"
	local _, lost2 = PP.Evaluate(lineModel(early), allGatesMouseoverOnly)
	assertEquals(nil, lost2)
end)

test("PerPress check: the red X shows only while line mode loses something", function()
	local PP = Wise.PerPress
	local savedMode = WiseDB.perPressMacros
	local btn = CreateFrame("Button", nil, UIParent)
	btn:SetSize(30, 30)
	btn.icon = btn:CreateTexture(nil, "ARTWORK")
	btn.icon:SetAllPoints()
	local ok, err = pcall(function()
		WiseDB.perPressMacros = "line"
		-- Two ungated 150-character lines: the second can never fit.
		local both = "/run local a = " .. string.rep("1", 135) .. "\n/run local b = " .. string.rep("2", 135)
		btn._wisePerPress = { s = lineModel(both) }
		assertEquals(2, (PP.UpdateIndicator(btn)))
		check(btn.ppFailMark and btn.ppFailMark:IsShown(), "no red X while a line is left out")

		btn._wisePerPress = { s = lineModel(PP.TEST_MACRO) }
		assertEquals(nil, (PP.UpdateIndicator(btn)))
		check(not btn.ppFailMark:IsShown(), "red X stayed on with nothing left out")

		btn._wisePerPress = { s = lineModel(both) }
		WiseDB.perPressMacros = "mod"
		assertEquals(nil, (PP.UpdateIndicator(btn)))
		check(not btn.ppFailMark:IsShown(), "red X shown outside line mode")
	end)
	WiseDB.perPressMacros = savedMode
	PP.Forget(btn)
	btn:Hide()
	if not ok then
		error(err, 0)
	end
end)

test("PerPress test interface: built on F5 with per-press data, never over a user's own", function()
	local PP = Wise.PerPress
	local name = PP.TEST_INTERFACE
	check(WiseDB.groups[name] == nil, "sim already has an interface named " .. name)
	local savedMode = WiseDB.perPressMacros
	local ok, err = pcall(function()
		-- Someone else's "test" interface is left alone.
		WiseDB.groups[name] = { type = "circle", actions = {} }
		check(PP.CreateTestInterface() == false, "overwrote a user's own test interface")
		assertEquals("circle", WiseDB.groups[name].type)
		WiseDB.groups[name] = nil

		WiseDB.perPressMacros = "line"
		check(PP.CreateTestInterface() == true, "test interface was not created")
		local g = WiseDB.groups[name]
		assertEquals("button", g.type)
		assertEquals("F5", g.binding)
		assertEquals("ALWAYS_VISIBLE", g.visibilitySettings.baseVisibility)
		assertEquals(PP.TEST_MACRO, g.actions[1][1].macroText)
		local f = Wise.frames[name]
		local btn = f and f.buttons and f.buttons[1]
		check(btn, "test interface has no button")
		assertEquals("line", btn:GetAttribute("isa_pp_mode_s"))
		check(PP.tracked[btn], "test button is not watched for the red X")
		-- Run again: resets in place instead of refusing.
		check(PP.CreateTestInterface() == true, "second run refused its own interface")
	end)
	WiseDB.perPressMacros = savedMode
	if WiseDB.groups[name] then
		Wise:DeleteGroup(name)
		Wise:UpdateBindings()
	end
	if not ok then
		error(err, 0)
	end
end)

-- ---------------------------------------------------------------------------
-- What the macro editor lets you save in each mode (GetMacroSaveProblem)
-- ---------------------------------------------------------------------------

test("Macro save rule: line mode allows a long macro while every line fits", function()
	local PP = Wise.PerPress
	check(#PP.TEST_MACRO > 255, "test macro is not over 255 characters")
	assertEquals(nil, Wise:GetMacroSaveProblem(PP.TEST_MACRO, "line"))
	local off = Wise:GetMacroSaveProblem(PP.TEST_MACRO, "off")
	check(off and off:find(#PP.TEST_MACRO .. "/255", 1, true), "off mode should refuse the whole macro: " .. tostring(off))
	-- One line over 255 is refused even in line mode, and named by its editor line.
	local tooLong = "#showtooltip\n/cast Rejuvenation\n/run local x = '" .. string.rep("z", 280) .. "'"
	local problem = Wise:GetMacroSaveProblem(tooLong, "line")
	check(problem and problem:find("line 3 is ", 1, true) and problem:find("/255", 1, true), "long line not refused: " .. tostring(problem))
end)

test("Macro save rule: the longest line skips # lines", function()
	local longest, at = Wise:GetLongestMacroLine("#showtooltip " .. string.rep("x", 300) .. "\n/cast A\n/cast Rejuvenation")
	assertEquals(18, longest)
	assertEquals(3, at)
	assertEquals(0, (Wise:GetLongestMacroLine("#showtooltip")))
end)

test("Macro save rule: mod mode checks each modifier combination", function()
	local problem = Wise:GetMacroSaveProblem(Wise.PerPress.TEST_MACRO, "mod")
	-- Only Alt+Ctrl+Shift can use the Rejuvenation, Regrowth and Wild Growth
	-- lines together: 297 characters.
	check(problem and problem:find("Alt+Ctrl+Shift", 1, true) and problem:find("297/255", 1, true), "mod mode result: " .. tostring(problem))
	local fits = "/cast [mod:shift] " .. string.rep("a", 200) .. "\n/cast [nomod] " .. string.rep("b", 200)
	assertEquals(nil, Wise:GetMacroSaveProblem(fits, "mod"))
end)

test("Long macro notice in line mode records no trim", function()
	local savedTrim, savedMode = WiseDB.lastMacroTrim, WiseDB.perPressMacros
	local ok, err = pcall(function()
		WiseDB.lastMacroTrim = nil
		WiseDB.perPressMacros = "line"
		local long = "/cast [mod:shift] Rejuvenation\n" .. string.rep("/run local wiseLineNotice = 2\n", 9) .. "/cast Wild Growth"
		check(#long > 255, "line notice test macro is not over 255 characters")
		Wise:SetMacroFitContext("Line Notice Test", 1, nil)
		Wise:FitMacroTextForButton(long)
		Wise:SetMacroFitContext(nil)
		assertEquals(nil, WiseDB.lastMacroTrim)
	end)
	Wise:SetMacroFitContext(nil)
	WiseDB.lastMacroTrim, WiseDB.perPressMacros = savedTrim, savedMode
	if not ok then
		error(err, 0)
	end
end)

-- ---------------------------------------------------------------------------
-- Auto mode: by modifier where the combination fits, line by line where not
-- ---------------------------------------------------------------------------

-- Line 1 needs no modifier and line 2 always runs: 301 characters with no
-- modifier (line by line), only line 2 with Shift (by modifier).
local AUTO_MIX = "/cast [nomod,@mouseover,help] "
	.. string.rep("a", 200)
	.. "\n/run local wiseAutoFallback = "
	.. string.rep("1", 40)

-- A parse stub for a press with one combination held: every gate reads true
-- and option strings match at their @mouseover clause.
local function holding(key)
	return function(s)
		if s == Wise.PerPress.COMBO_PARSE then
			return key
		end
		return allGatesMouseoverOnly(s)
	end
end

local function runBlock(attrs)
	local f = secureFrame(attrs)
	SecureHandlerExecute(
		f,
		[[
		local _rv_ref = self
		local _pp_tag = "s"
		local _pp_out = nil
		]] .. Wise.PerPress.BLOCK .. [[
		self:SetAttribute("pp_result", _pp_out)
	]]
	)
	return f:GetAttribute("pp_result"), f
end

test("PerPress auto: each combination goes by modifier if it fits, else line by line", function()
	local PP = Wise.PerPress
	local plan = PP.ComboPlan(PP.TEST_MACRO)
	assertEquals("mod", plan.n.how)
	assertEquals("mod", plan.cs.how)
	-- Each of the three lines has a [@player,mod:X] group, so all three apply on
	-- every Alt+Ctrl+Shift press: 297 characters either way.
	assertEquals("neither", plan.acs.how)
	assertEquals(297, plan.acs.sure)
	-- MOUSE_DOWN's [mod] lines also need a friend under the mouse: not certain.
	assertEquals("line", PP.ComboPlan(MOUSE_DOWN).s.how)

	local attrs, model = PP.BuildAttributes(PP.TEST_MACRO, "s", "auto")
	assertEquals("auto", attrs.isa_pp_mode_s)
	assertEquals("/cast [nomod,@player] Mark of the Wild", attrs.isa_pp_mv_s_n)
	assertEquals(nil, attrs.isa_pp_mv_s_acs)
	assertEquals(4, attrs.isa_pp_n_s)
	check(model and model.modFits and model.modFits.cs and not model.modFits.acs, "auto model does not record which combinations fit")

	-- Every combination fits: plain mod attributes, and no model to watch.
	local fits = "/cast [mod:shift] " .. string.rep("a", 200) .. "\n/cast [nomod] " .. string.rep("b", 200)
	local fitAttrs, fitModel = PP.BuildAttributes(fits, "s", "auto")
	assertEquals("mod", fitAttrs.isa_pp_mode_s)
	assertEquals(nil, fitModel)
end)

test("PerPress auto: the secure BLOCK uses the modifier text, or goes line by line without one", function()
	local PP = Wise.PerPress
	local attrs = PP.BuildAttributes(PP.TEST_MACRO, "s", "auto")
	assertEquals("/cast [nomod,@player] Mark of the Wild", (runBlock(attrs)))

	local mix = PP.BuildAttributes(AUTO_MIX, "s", "auto")
	assertEquals("auto", mix.isa_pp_mode_s)
	assertEquals(nil, mix.isa_pp_mv_s_n)
	check(mix.isa_pp_mv_s_s and mix.isa_pp_mv_s_s:find("wiseAutoFallback", 1, true), "Shift should go by modifier")
	-- No modifier in the sim: no modifier text, so line by line, where the
	-- [@mouseover,help] line is skipped and the /run line is sent.
	local got, f = runBlock(mix)
	local want = expectedLineText(f, "s")
	check(want:find("^/run local wiseAutoFallback"), "unexpected line-mode text: " .. tostring(want))
	check(got == want, "secure auto result differs:\n" .. tostring(got) .. "\n--- expected ---\n" .. want)
end)

test("PerPress auto: the red X shows only when a press goes line by line and loses", function()
	local PP = Wise.PerPress
	local savedMode = WiseDB.perPressMacros
	local btn = CreateFrame("Button", nil, UIParent)
	btn:SetSize(30, 30)
	btn.icon = btn:CreateTexture(nil, "ARTWORK")
	btn.icon:SetAllPoints()
	local ok, err = pcall(function()
		WiseDB.perPressMacros = "auto"
		local _, model = PP.BuildAttributes(PP.TEST_MACRO, "s", "auto")
		btn._wisePerPress = { s = model }
		-- Alt+Ctrl+Shift goes line by line and Wild Growth does not fit.
		local lost, what = PP.UpdateIndicator(btn, holding("acs"))
		assertEquals(3, lost)
		assertEquals("Wild Growth", what)
		check(btn.ppFailMark and btn.ppFailMark:IsShown(), "no red X for Alt+Ctrl+Shift")
		-- Ctrl+Shift fits by modifier: nothing is lost even though every gate
		-- reads true.
		assertEquals(nil, (PP.UpdateIndicator(btn, holding("cs"))))
		check(not btn.ppFailMark:IsShown(), "red X for a combination sent by modifier")
		-- The real parse in the sim holds no modifier.
		assertEquals(nil, (PP.UpdateIndicator(btn)))
		WiseDB.perPressMacros = "off"
		assertEquals(nil, (PP.UpdateIndicator(btn, holding("acs"))))
		check(not btn.ppFailMark:IsShown(), "red X shown with per-press off")
	end)
	WiseDB.perPressMacros = savedMode
	PP.Forget(btn)
	btn:Hide()
	if not ok then
		error(err, 0)
	end
end)

test("Macro save rule: auto mode saves a long macro and warns when a combination fits neither way", function()
	local PP = Wise.PerPress
	assertEquals(nil, Wise:GetMacroSaveProblem(PP.TEST_MACRO, "auto"))
	local tooLong = "#showtooltip\n/cast Rejuvenation\n/run local x = '" .. string.rep("z", 280) .. "'"
	local problem = Wise:GetMacroSaveProblem(tooLong, "auto")
	check(problem and problem:find("line 3 is ", 1, true) and problem:find("Auto mode", 1, true), "long line not refused: " .. tostring(problem))

	local summary = Wise:GetAutoModeSummary(PP.TEST_MACRO)
	check(summary and #summary.neither == 1 and summary.neither[1] == "Alt+Ctrl+Shift", "Alt+Ctrl+Shift should fit neither way")
	assertEquals(297, summary.sure)
	assertEquals(0, #summary.byLine)
	-- MOUSE_DOWN is over 255 with every combination (259 with none), and no
	-- line of it is sure to apply: all eight go line by line.
	local mouse = Wise:GetAutoModeSummary(MOUSE_DOWN)
	assertEquals(0, #mouse.neither)
	assertEquals(8, #mouse.byLine)
	assertEquals("no modifier", mouse.byLine[1])
	assertEquals(true, mouse.allByLine)
	assertEquals(false, summary.allByLine)
	assertEquals(nil, Wise:GetAutoModeSummary("/cast Rejuvenation"))
end)

test("Long macro notice in auto mode records no trim", function()
	local savedTrim, savedMode = WiseDB.lastMacroTrim, WiseDB.perPressMacros
	local ok, err = pcall(function()
		WiseDB.lastMacroTrim = nil
		WiseDB.perPressMacros = "auto"
		Wise:SetMacroFitContext("Auto Notice Test", 1, nil)
		Wise:FitMacroTextForButton(AUTO_MIX)
		Wise:SetMacroFitContext(nil)
		assertEquals(nil, WiseDB.lastMacroTrim)
	end)
	Wise:SetMacroFitContext(nil)
	WiseDB.lastMacroTrim, WiseDB.perPressMacros = savedTrim, savedMode
	if not ok then
		error(err, 0)
	end
end)

test("Long macro notice names the interface, slot and state", function()
	local saved = WiseDB.lastMacroTrim
	local ok, err = pcall(function()
		local long = "/cast [mod:shift] Rejuvenation\n" .. string.rep("/run local wiseNoticeTest = 1\n", 9) .. "/cast Wild Growth"
		check(#long > 255, "notice test macro is not over 255 characters")
		Wise:SetMacroFitContext("Notice Test", 4, 2)
		Wise:FitMacroTextForButton(long)
		Wise:SetMacroFitContext(nil)
		local t = WiseDB.lastMacroTrim
		check(t and t.group == "Notice Test", "notice did not record the interface")
		assertEquals(4, t.slot)
		assertEquals(2, t.state)
	end)
	Wise:SetMacroFitContext(nil)
	WiseDB.lastMacroTrim = saved
	if not ok then
		error(err, 0)
	end
end)
