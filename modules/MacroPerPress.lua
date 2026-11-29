-- modules/MacroPerPress.lua
-- Experimental (2026-11-29): fit macros longer than WoW's 255-character
-- macrotext cap by choosing, on each press, which lines go into the macrotext.
-- Off unless /wise perpress picks a mode. In line mode a red X on the button
-- shows when a press made now would leave something out (PerPress.Evaluate),
-- and /wise perpress test builds an interface to try it on.
--
-- Why per press: since 11.0 a secure button runs only 255 characters of
-- macrotext, and a macro button may not /click another button that runs a
-- macro (warcraft.wiki.gg SecureActionButtonTemplate). Wise's PreClick snippet
-- already rewrites "macrotext" on every press (RESOLVE_BLOCK, core/GUI.lua),
-- so the text it writes can be chosen from a longer source.
--
-- Two modes, both prepared out of combat and read by PerPress.BLOCK in the
-- secure PreClick:
--   "mod"  - one fitted text per modifier combination (none, shift, ctrl, alt
--            and their mixes). Lines that need a modifier the press does not
--            have are left out. Modifiers cannot change during a press, so this
--            is exact.
--   "line" - each line carries its own options as a gate; the press keeps the
--            lines whose gate is true right now. Covers [flying], [mod],
--            [help] and the rest. Gates are read before any line runs, so after
--            a line that can change the target or form every later line is
--            kept ungated (see STATE_CHANGERS).
--
-- Native "shift-macrotext" attributes were considered and not used: the client
-- prefers a modifier-prefixed attribute over the plain "macrotext" that the
-- PreClick writes, so the two would fight, and whether each prefixed attribute
-- gets its own 255 is undocumented.

local addonName, Wise = ...

local PerPress = {}
Wise.PerPress = PerPress

local LIMIT = Wise.MACRO_TEXT_LIMIT or 255

PerPress.MODES = { off = true, mod = true, line = true }

function PerPress.GetMode()
	local m = WiseDB and WiseDB.perPressMacros
	if m and PerPress.MODES[m] then
		return m
	end
	return "off"
end

-- Commands whose text after the command is not macro options. Their lines are
-- never gated, and never split at ";" (in /run that is Lua).
local NO_OPTIONS = {
	["/run"] = true,
	["/script"] = true,
	["/dump"] = true,
	["/say"] = true,
	["/s"] = true,
	["/yell"] = true,
	["/y"] = true,
	["/party"] = true,
	["/p"] = true,
	["/raid"] = true,
	["/ra"] = true,
	["/rw"] = true,
	["/instance"] = true,
	["/i"] = true,
	["/guild"] = true,
	["/g"] = true,
	["/emote"] = true,
	["/e"] = true,
	["/whisper"] = true,
	["/w"] = true,
	["/tell"] = true,
	["/t"] = true,
	["/print"] = true,
}

-- Lines that can change what a LATER line's options would read (the target,
-- focus, form or auras) within the same press. Gates are evaluated before any
-- line runs, so every line after one of these is kept without a gate.
local STATE_CHANGERS = {
	["/target"] = true,
	["/tar"] = true,
	["/targetexact"] = true,
	["/targetenemy"] = true,
	["/targetenemyplayer"] = true,
	["/targetfriend"] = true,
	["/targetfriendplayer"] = true,
	["/targetparty"] = true,
	["/targetraid"] = true,
	["/targetlasttarget"] = true,
	["/targetlastenemy"] = true,
	["/targetlastfriend"] = true,
	["/cleartarget"] = true,
	["/assist"] = true,
	["/focus"] = true,
	["/clearfocus"] = true,
	["/cancelform"] = true,
	["/cancelaura"] = true,
	["/dismount"] = true,
	["/leavevehicle"] = true,
}

local function Trim(s)
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function CommandOf(line)
	local cmd, rest = line:match("^(/%S+)%s*(.*)$")
	if not cmd then
		return nil, line
	end
	return cmd:lower(), rest
end

-- Executable lines of a macro: no blank lines, no "#" directives (the client
-- does not run them, and Wise draws its own icon and tooltip), trailing spaces
-- stripped. A single line longer than the cap keeps its leading ";" options.
function PerPress.Lines(text)
	local out = {}
	for raw in (text or ""):gmatch("[^\n]+") do
		local line = raw:gsub("%s+$", "")
		if line ~= "" and line:sub(1, 1) ~= "#" then
			if string.len(line) > LIMIT and Wise.FitMacroText then
				line = Wise:FitMacroText(line) or ""
			end
			if line ~= "" then
				out[#out + 1] = line
			end
		end
	end
	return out
end

-- Splits the text after a command into its ";" options, each as a list of its
-- leading [..] groups. A clause with no groups is an empty list.
local function ParseClauses(rest)
	local clauses = {}
	for clause in (rest .. ";"):gmatch("([^;]*);") do
		local c = Trim(clause)
		local groups = {}
		while true do
			local g, after = c:match("^(%b[])%s*(.*)$")
			if not g then
				break
			end
			groups[#groups + 1] = g
			c = after
		end
		clauses[#clauses + 1] = groups
	end
	return clauses
end

-- The options that decide whether a line can do anything, as one string for
-- SecureCmdOptionParse ("[a][b]" means a OR b). "" means always keep the line:
-- a clause with no options always runs.
function PerPress.LineGate(line)
	local cmd, rest = CommandOf(line)
	if not cmd or NO_OPTIONS[cmd] then
		return ""
	end
	local all = {}
	for _, groups in ipairs(ParseClauses(rest)) do
		if #groups == 0 then
			return ""
		end
		for _, g in ipairs(groups) do
			all[#all + 1] = g
		end
	end
	return table.concat(all)
end

-- Gates for each line, with the state-change rule applied.
function PerPress.LineGates(lines)
	local gates, ungated = {}, false
	for i, line in ipairs(lines) do
		gates[i] = ungated and "" or PerPress.LineGate(line)
		local cmd = CommandOf(line)
		if cmd and STATE_CHANGERS[cmd] then
			ungated = true
		end
	end
	return gates
end

-- Modifier combinations, keyed as BLOCK's SecureCmdOptionParse returns them.
PerPress.COMBOS = {
	n = {},
	s = { s = true },
	c = { c = true },
	a = { a = true },
	cs = { c = true, s = true },
	as = { a = true, s = true },
	ac = { a = true, c = true },
	acs = { a = true, c = true, s = true },
}

local MOD_KEYS = { shift = "s", ctrl = "c", alt = "a" }

-- true/false when a condition token is a modifier test this combination
-- decides, nil for anything else (including lshift/rshift, which one key held
-- cannot settle, and modifier action names like SELFCAST).
local function ModTokenValue(token, combo)
	local t = Trim(token):lower()
	local neg = false
	if t:sub(1, 2) == "no" then
		neg = true
		t = t:sub(3)
	end
	local base, args = t:match("^([^:]+):?(.*)$")
	if base ~= "mod" and base ~= "modifier" then
		return nil
	end
	local v
	if args == "" then
		v = (combo.s or combo.c or combo.a) and true or false
	else
		v = false
		for a in args:gmatch("[^/]+") do
			local k = MOD_KEYS[a]
			if not k then
				return nil
			end
			if combo[k] then
				v = true
			end
		end
	end
	if neg then
		v = not v
	end
	return v
end

local function GroupPossible(group, combo)
	for token in group:sub(2, -2):gmatch("[^,]+") do
		if ModTokenValue(token, combo) == false then
			return false
		end
	end
	return true
end

-- Whether a line can do anything when exactly this combination is held.
function PerPress.LinePossible(line, combo)
	local cmd, rest = CommandOf(line)
	if not cmd or NO_OPTIONS[cmd] then
		return true
	end
	for _, groups in ipairs(ParseClauses(rest)) do
		if #groups == 0 then
			return true
		end
		for _, g in ipairs(groups) do
			if GroupPossible(g, combo) then
				return true
			end
		end
	end
	return false
end

-- Commands whose ";" options are tried left to right, first match wins, so a
-- line cut after its first k options still behaves the same for those options.
-- Matches CLAUSE_COMMANDS in modules/Macro.lua.
local CLAUSE_COMMANDS = {
	["/cast"] = true,
	["/use"] = true,
	["/castsequence"] = true,
	["/castrandom"] = true,
	["/userandom"] = true,
}

-- The line cut after 1, 2, ... n of its ";" options; the last entry is the
-- line itself. Lines that cannot be cut give a single entry.
function PerPress.LineVariants(line)
	local cmd, rest = CommandOf(line)
	if not cmd or not CLAUSE_COMMANDS[cmd] or not rest:find(";", 1, true) then
		return { line }
	end
	local clauses = {}
	for clause in (rest .. ";"):gmatch("([^;]*);") do
		clauses[#clauses + 1] = Trim(clause)
	end
	local variants = {}
	for k = 1, #clauses - 1 do
		variants[k] = line:match("^(/%S+)") .. " " .. table.concat(clauses, "; ", 1, k)
	end
	variants[#clauses] = line
	return variants
end

local function Fit(text)
	if Wise.FitMacroText then
		return (Wise:FitMacroText(text))
	end
	return text:sub(1, LIMIT)
end

-- The insecure copy of line mode's data for PerPress.Evaluate. Gates carry the
-- " true; false" suffix BLOCK adds, and rests[j][k] is variant k without its
-- command, ready for SecureCmdOptionParse.
local function BuildModel(lines, gates)
	local model = { lines = lines, gates = {}, variants = {}, rests = {} }
	for j, line in ipairs(lines) do
		model.gates[j] = (gates[j] ~= "") and (gates[j] .. " true; false") or ""
		local variants = PerPress.LineVariants(line)
		model.variants[j] = variants
		if #variants > 1 then
			local rests = {}
			for k, v in ipairs(variants) do
				rests[k] = v:match("^/%S+%s*(.*)$") or ""
			end
			model.rests[j] = rests
		end
	end
	return model
end

-- Attributes for one macro text, or nil when per-press handling is off or not
-- needed (the text already fits). tag names the source: "s" for a slot's own
-- macrotext, the state index for a multi-state slot's isa_macrotext_N.
-- Line mode also returns the model PerPress.Evaluate reads.
function PerPress.BuildAttributes(text, tag, mode)
	mode = mode or PerPress.GetMode()
	if mode == "off" or type(text) ~= "string" then
		return nil
	end
	local lines = PerPress.Lines(text)
	if string.len(table.concat(lines, "\n")) <= LIMIT then
		return nil
	end
	local attrs = { ["isa_pp_mode_" .. tag] = mode }
	if mode == "mod" then
		for key, combo in pairs(PerPress.COMBOS) do
			local kept = {}
			for _, line in ipairs(lines) do
				if PerPress.LinePossible(line, combo) then
					kept[#kept + 1] = line
				end
			end
			attrs["isa_pp_mv_" .. tag .. "_" .. key] = Fit(table.concat(kept, "\n"))
		end
	else
		local gates = PerPress.LineGates(lines)
		attrs["isa_pp_n_" .. tag] = #lines
		for j, line in ipairs(lines) do
			local variants = PerPress.LineVariants(line)
			attrs["isa_pp_v_" .. tag .. "_" .. j] = #variants
			for k, v in ipairs(variants) do
				attrs["isa_pp_l_" .. tag .. "_" .. j .. "_" .. k] = v
			end
			attrs["isa_pp_g_" .. tag .. "_" .. j] = gates[j]
		end
		return attrs, BuildModel(lines, gates)
	end
	return attrs
end

-- ============================================================================
-- Line-mode check for the UI (insecure)
-- ============================================================================
-- BLOCK picks each press's lines inside the secure PreClick and cannot report
-- what it left out. Evaluate runs the same selection in normal Lua with the same
-- SecureCmdOptionParse, so the button can show a red X whenever line mode would
-- leave out something that applies right now. The two copies must agree;
-- tests/per_press_macros.lua checks Evaluate's text against the secure BLOCK's.

-- What a line casts or uses, for chat: the command, [..] groups and reset=
-- dropped ("Wild Growth", "Lifebloom, NULL").
local function Describe(text)
	local s = (text or ""):gsub("^%s*/%S*%s*", ""):gsub("%b[]", ""):gsub("reset=%S+%s*", "")
	return Trim(s)
end

-- Returns, for a press made now: the text line mode would send (only when
-- wantText is true, to keep the polled path allocation-free), then, when it
-- leaves out something that applies now, the line number and what is left
-- out. Two cases count:
--   * a line whose gate is true cannot fit at all (BLOCK stops there), or
--   * a line had to lose ";" options to fit, and the option that would match
--     now is one of those lost.
-- parse defaults to SecureCmdOptionParse; tests pass their own.
function PerPress.Evaluate(model, parse, wantText)
	parse = parse or SecureCmdOptionParse
	local size = 0
	local parts = wantText and {} or nil
	local lostLine, lostWhat
	for j = 1, #model.lines do
		local gate = model.gates[j]
		if gate == "" or parse(gate) == "true" then
			local variants = model.variants[j]
			local sep = (size > 0) and 1 or 0
			local fitK
			for k = #variants, 1, -1 do
				if size + sep + #variants[k] <= LIMIT then
					fitK = k
					break
				end
			end
			if not fitK then
				if not lostLine then
					lostLine, lostWhat = j, Describe(model.lines[j])
				end
				break
			end
			if fitK < #variants and not lostLine then
				local rests = model.rests[j]
				local full = parse(rests[#variants])
				if full ~= nil and parse(rests[fitK]) == nil then
					lostLine, lostWhat = j, Describe(full)
				end
			end
			size = size + sep + #variants[fitK]
			if parts then
				parts[#parts + 1] = variants[fitK]
			end
		end
	end
	return parts and table.concat(parts, "\n"), lostLine, lostWhat
end

-- Buttons whose current source has a line-mode model, so the driver below has
-- something to check.
local tracked = {}
PerPress.tracked = tracked

local FAIL_MARK_TEXTURE = "Interface\\RaidFrame\\ReadyCheck-NotReady"
local warnedLoss = {}

local function SetFailMark(btn, shown)
	if Wise.SetIconBadge then
		Wise:SetIconBadge(btn, "ppFailMark", FAIL_MARK_TEXTURE, "TOPLEFT", shown)
		local meta = Wise.buttonMeta and Wise.buttonMeta[btn]
		Wise:SetIconBadge((meta and meta.visualClone) or btn.visualClone, "ppFailMark", FAIL_MARK_TEXTURE, "TOPLEFT", shown)
	end
end

-- Shows or hides the red X on one button, and says in chat (once per distinct
-- case) what line mode leaves out and where.
function PerPress.UpdateIndicator(btn)
	local models = btn._wisePerPress
	local model
	if models then
		local meta = Wise.buttonMeta and Wise.buttonMeta[btn]
		model = models.s or models[(meta and meta.activeState) or 1]
	end
	local lostLine, lostWhat
	if model and PerPress.GetMode() == "line" then
		local _
		_, lostLine, lostWhat = PerPress.Evaluate(model)
	end
	SetFailMark(btn, lostLine ~= nil)
	-- Only a change of case can need a chat line; skip the string work otherwise.
	local changed = (btn._ppLostLine ~= lostLine) or (btn._ppLostWhat ~= lostWhat)
	btn._ppLostLine, btn._ppLostWhat = lostLine, lostWhat
	if lostLine and changed then
		local parent = btn.GetParent and btn:GetParent()
		local where = string.format('interface "%s", slot %s', tostring(parent and parent.groupName or "?"), tostring(btn.slot or "?"))
		local key = where .. "\n" .. lostLine .. "\n" .. lostWhat
		if not warnedLoss[key] then
			warnedLoss[key] = true
			print(
				string.format(
					'|cff00ccffWise|r: per-press line mode leaves "%s" out of this press (%s, line %d): it does not fit in %d characters.',
					lostWhat,
					where,
					lostLine,
					LIMIT
				)
			)
		end
	end
	return lostLine, lostWhat
end

-- One gated driver for every tracked button (Rule 12 #4: [mod], mouseover and
-- [flying] have no complete set of events). It runs only while some button is
-- in line mode with per-press data, checks only visible buttons, and also
-- answers modifier and target events at once.
local driver = CreateFrame("Frame")
driver:Hide()
local POLL_SECONDS = 0.2
local sincePoll = 0
local function RefreshTracked()
	if PerPress.GetMode() ~= "line" then
		-- Mode changed without a rebuild reaching every button: clear and idle.
		for btn in pairs(tracked) do
			SetFailMark(btn, false)
		end
		driver:Hide()
		return
	end
	for btn in pairs(tracked) do
		if btn:IsVisible() then
			PerPress.UpdateIndicator(btn)
		end
	end
end
PerPress.RefreshTracked = RefreshTracked
driver:SetScript("OnUpdate", function(_, elapsed)
	sincePoll = sincePoll + elapsed
	if sincePoll >= POLL_SECONDS then
		sincePoll = 0
		RefreshTracked()
	end
end)
local quickEvents = CreateFrame("Frame")
for _, event in ipairs({
	"MODIFIER_STATE_CHANGED",
	"PLAYER_TARGET_CHANGED",
	"PLAYER_FOCUS_CHANGED",
	"UPDATE_MOUSEOVER_UNIT",
}) do
	pcall(quickEvents.RegisterEvent, quickEvents, event)
end
quickEvents:SetScript("OnEvent", function()
	if driver:IsShown() then
		RefreshTracked()
	end
end)

local function UpdateDriver()
	driver:SetShown(next(tracked) ~= nil)
end

-- Drops a button's per-press model and its red X. UpdateGroupDisplay calls
-- this before rebuilding the button's action.
function PerPress.Forget(btn)
	if btn._wisePerPress or tracked[btn] then
		btn._wisePerPress = nil
		tracked[btn] = nil
		SetFailMark(btn, false)
		UpdateDriver()
	end
end

-- Sets the attributes on a secure button out of combat and records the keys in
-- btn._wiseExtraAttrKeys, which UpdateGroupDisplay clears on the next rebuild.
function Wise:ApplyPerPressAttributes(btn, text, tag)
	if InCombatLockdown() then
		return
	end
	local attrs, model = PerPress.BuildAttributes(text, tag)
	if not attrs then
		return
	end
	local keys = btn._wiseExtraAttrKeys or {}
	for k, v in pairs(attrs) do
		btn:SetAttribute(k, v)
		keys[#keys + 1] = k
	end
	btn._wiseExtraAttrKeys = keys
	if model then
		btn._wisePerPress = btn._wisePerPress or {}
		btn._wisePerPress[tag] = model
		tracked[btn] = true
		UpdateDriver()
		PerPress.UpdateIndicator(btn)
	end
end

-- ============================================================================
-- Test interface (/wise perpress test)
-- ============================================================================
-- A visible one-button interface on F5 whose macro is 336 characters once
-- "#showtooltip" goes. With per-press off, the fitted text keeps only the Shift
-- and Ctrl lines, so a plain press does nothing and Alt does nothing. Line mode
-- keeps only the lines the press can use: plain = Mark of the Wild on you,
-- Shift = Rejuvenation, Ctrl = Regrowth, Alt = Wild Growth. Holding all three
-- needs 297 characters, so line mode leaves Wild Growth out and the red X
-- shows. Spells are Restoration Druid ones.
PerPress.TEST_INTERFACE = "test"
PerPress.TEST_KEY = "F5"
PerPress.TEST_MACRO = table.concat({
	"#showtooltip",
	"/cast [@mouseover,help,nodead,mod:shift][@target,help,nodead,mod:shift][@player,mod:shift] Rejuvenation",
	"/cast [@mouseover,help,nodead,mod:ctrl][@target,help,nodead,mod:ctrl][@player,mod:ctrl] Regrowth",
	"/cast [@mouseover,help,nodead,mod:alt][@target,help,nodead,mod:alt][@player,mod:alt] Wild Growth",
	"/cast [nomod,@player] Mark of the Wild",
}, "\n")

-- Owners of a key elsewhere in Wise, as "interface X" / "interface X, slot N".
local function KeyOwners(key, except)
	local owners = {}
	for gName, g in pairs(WiseDB.groups or {}) do
		if gName ~= except then
			if g.binding == key then
				owners[#owners + 1] = string.format('interface "%s"', gName)
			end
			for slot, list in pairs(g.actions or {}) do
				if type(list) == "table" and list.keybind == key then
					owners[#owners + 1] = string.format('interface "%s", slot %s', gName, tostring(slot))
				end
			end
		end
	end
	return owners
end

-- Creates (or resets) the test interface. Refuses to touch an interface named
-- "test" that it did not make. Returns true when the interface is ready.
function PerPress.CreateTestInterface()
	local name, key = PerPress.TEST_INTERFACE, PerPress.TEST_KEY
	if InCombatLockdown() then
		print("|cff00ccffWise|r: make the per-press test interface out of combat.")
		return false
	end
	local existing = WiseDB.groups and WiseDB.groups[name]
	if existing and not existing.perPressTest then
		print(
			string.format(
				'|cff00ccffWise|r: you already have an interface named "%s"; rename or delete it, then run /wise perpress test again.',
				name
			)
		)
		return false
	end
	local owners = KeyOwners(key, name)
	if #owners > 0 then
		print(
			string.format(
				"|cff00ccffWise|r: %s is also bound on %s. Unbind it there, or the two will fight over the key.",
				key,
				table.concat(owners, "; ")
			)
		)
	end

	if not existing then
		Wise:CreateGroup(name, "button")
	end
	local g = WiseDB.groups[name]
	g.perPressTest = true
	g.type = "button"
	g.dynamic = false
	g.binding = key
	g.interaction = "toggle"
	g.keybindSettings = { trigger = "press", nested = false }
	g.visibilitySettings = {
		baseVisibility = "ALWAYS_VISIBLE",
		held = false,
		hideOnUse = false,
		toggleOnPress = false,
		customShow = "",
		customHide = "",
	}
	if not existing then
		g.anchor = { point = "CENTER", relativePoint = "CENTER", x = 0, y = -150 }
	end
	g.actions = {
		{
			{
				type = "misc",
				value = "custom_macro",
				macroText = PerPress.TEST_MACRO,
				name = "Per-press test",
				category = "global",
				conditions = "",
			},
		},
	}
	g.buttons = nil
	g.migratedToActions = true

	Wise:UpdateGroupDisplay(name)
	Wise:UpdateBindings()
	if Wise.UpdateOptionsUI then
		Wise:UpdateOptionsUI()
	end
	print(
		string.format(
			'|cff00ccffWise|r: interface "%s" is on %s (per-press mode: %s). Plain press = Mark of the Wild on you, Shift = Rejuvenation, Ctrl = Regrowth, Alt = Wild Growth. A red X means line mode is leaving something out.',
			name,
			key,
			PerPress.GetMode()
		)
	)
	return true
end

-- Restricted-environment block (no "function" keyword). Expects locals
-- _rv_ref (the slot button), _pp_tag and _pp_out in the enclosing snippet;
-- sets _pp_out to the macrotext for this press, or leaves it nil when the
-- source has no per-press data.
PerPress.BLOCK = [[
        do
            local _ppm = _rv_ref:GetAttribute("isa_pp_mode_" .. _pp_tag)
            if _ppm == "mod" then
                local _ppk = SecureCmdOptionParse("[mod:alt,mod:ctrl,mod:shift] acs; [mod:ctrl,mod:shift] cs; [mod:alt,mod:shift] as; [mod:alt,mod:ctrl] ac; [mod:shift] s; [mod:ctrl] c; [mod:alt] a; n")
                _pp_out = _rv_ref:GetAttribute("isa_pp_mv_" .. _pp_tag .. "_" .. _ppk)
            elseif _ppm == "line" then
                local _ppn = _rv_ref:GetAttribute("isa_pp_n_" .. _pp_tag) or 0
                local _ppo = ""
                for _ppj = 1, _ppn do
                    local _ppg = _rv_ref:GetAttribute("isa_pp_g_" .. _pp_tag .. "_" .. _ppj) or ""
                    local _ppkeep = true
                    if _ppg ~= "" then
                        _ppkeep = SecureCmdOptionParse(_ppg .. " true; false") == "true"
                    end
                    if _ppkeep then
                        -- Longest form of the line (all its ; options, then fewer)
                        -- that still fits. None fits: stop, as FitMacroText does.
                        local _ppvn = _rv_ref:GetAttribute("isa_pp_v_" .. _pp_tag .. "_" .. _ppj) or 1
                        local _ppfit = nil
                        for _ppk = _ppvn, 1, -1 do
                            local _ppl = _rv_ref:GetAttribute("isa_pp_l_" .. _pp_tag .. "_" .. _ppj .. "_" .. _ppk) or ""
                            local _ppsz = #_ppl
                            if _ppo ~= "" then
                                _ppsz = #_ppo + 1 + #_ppl
                            end
                            if _ppl ~= "" and _ppsz <= 255 then
                                _ppfit = _ppl
                                break
                            end
                        end
                        if not _ppfit then
                            break
                        end
                        if _ppo == "" then
                            _ppo = _ppfit
                        else
                            _ppo = _ppo .. "\n" .. _ppfit
                        end
                    end
                end
                _pp_out = _ppo
            end
        end
]]
