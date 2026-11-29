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
	for _, mode in ipairs({ "line", "mod" }) do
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
		local want = (mode == "line") and expectedLineText(f, "s") or attrs.isa_pp_mv_s_n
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
