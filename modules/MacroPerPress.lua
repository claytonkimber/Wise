-- modules/MacroPerPress.lua
-- Experimental (2026-11-29, branch experiment/per-press-macros): fit macros
-- longer than WoW's 255-character macrotext cap by choosing, on each press,
-- which lines go into the macrotext. Off unless /wise perpress picks a mode.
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

-- Attributes for one macro text, or nil when per-press handling is off or not
-- needed (the text already fits). tag names the source: "s" for a slot's own
-- macrotext, the state index for a multi-state slot's isa_macrotext_N.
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
	end
	return attrs
end

-- Sets the attributes on a secure button out of combat and records the keys in
-- btn._wiseExtraAttrKeys, which UpdateGroupDisplay clears on the next rebuild.
function Wise:ApplyPerPressAttributes(btn, text, tag)
	if InCombatLockdown() then
		return
	end
	local attrs = PerPress.BuildAttributes(text, tag)
	if not attrs then
		return
	end
	local keys = btn._wiseExtraAttrKeys or {}
	for k, v in pairs(attrs) do
		btn:SetAttribute(k, v)
		keys[#keys + 1] = k
	end
	btn._wiseExtraAttrKeys = keys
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
