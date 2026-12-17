local addonName, Wise = ...

-- Macro.lua: Handles Custom Macro logic and UI

function Wise:GetMacroText(action)
	return action.macroText or ""
end

-- ============================================================================
-- Slash command validation
-- ============================================================================
--
-- Catches typos (/taget, /casst) that would otherwise compile into a macro that
-- silently does nothing when pressed.
--
-- WHY IT IS NOT A LIST: /cast, /use, /target and friends live in SecureCmdList,
-- a C-side table that enumerates as EMPTY (`for k in pairs(SecureCmdList)` yields
-- 0 keys on 12.1), so the valid set cannot be walked. IsSecureCmd(cmd) probes it
-- one name at a time instead.
-- Addon commands come from SlashCmdList, whose aliases are NOT table keys but
-- numbered globals (SLASH_TARGET2 == "/tar"), so those need expanding.
--
-- WHY IT IS LAZY: addons register their slash commands while loading, so a table
-- built at PLAYER_LOGIN would miss them and false-warn on valid commands. This
-- builds on first use — the macro editor, which is only reachable from the
-- options panel, long after every addon has loaded.
local aliasCache, aliasCacheBuilt = {}, false

local function BuildAliasCache()
	aliasCache, aliasCacheBuilt = {}, true
	if type(SlashCmdList) ~= "table" then
		return
	end
	for k in pairs(SlashCmdList) do
		for n = 1, 20 do
			local v = _G["SLASH_" .. k .. n]
			if type(v) ~= "string" then
				break
			end
			aliasCache[v:lower()] = true
		end
	end
end

-- Rebuilt on demand: an addon loaded on demand (LoadOnDemand) can add commands
-- after the cache was built, so the options panel drops it to stay accurate.
function Wise:InvalidateSlashCommandCache()
	aliasCacheBuilt = false
end

-- True if `cmd` (leading slash included) is a command the client will act on.
function Wise:IsKnownSlashCommand(cmd)
	if type(cmd) ~= "string" or cmd == "" then
		return false
	end
	cmd = cmd:lower()
	-- Secure/macro commands (/cast, /target, /use …) — probe, cannot enumerate.
	if IsSecureCmd and IsSecureCmd(cmd) then
		return true
	end
	if type(SlashCmdList) == "table" and SlashCmdList[cmd:sub(2):upper()] then
		return true
	end
	if not aliasCacheBuilt then
		BuildAliasCache()
	end
	return aliasCache[cmd] == true
end

-- Every unrecognized command in a macro body, in order, deduped.
-- Returns nil when everything is recognized (or nothing looks like a command),
-- so callers can treat "no news" as good news.
function Wise:FindUnknownSlashCommands(macroText)
	if type(macroText) ~= "string" then
		return nil
	end
	local unknown, seen
	for line in macroText:gmatch("[^\r\n]+") do
		local cmd = line:match("^%s*(/%a[%w]*)")
		if cmd then
			local lower = cmd:lower()
			seen = seen or {}
			if not seen[lower] and not Wise:IsKnownSlashCommand(cmd) then
				seen[lower] = true
				unknown = unknown or {}
				table.insert(unknown, cmd)
			end
		end
	end
	return unknown
end

-- ============================================================================
-- Macro options and the 255-character limit
-- ============================================================================
--
-- WoW prints "Unknown macro option: <name>" to CHAT when a macro line uses an
-- option it does not know. It is not a Lua error, so no pcall can catch it at
-- run time. Bad text has to be stopped before it is saved.
--
-- This is the client's own vocabulary only. Wise's tokens ([bank], [moving],
-- [zone:...]) work in a slot's Conditions field, which Wise evaluates itself;
-- inside a macro body they go straight to the client, which does not know them.
-- VALID_CONDITIONALS in core/Conditionals.lua mixes both kinds, so it cannot be
-- reused here.
local NATIVE_MACRO_OPTIONS = {
	actionbar = true,
	advflyable = true,
	bar = true,
	bonusbar = true,
	btn = true,
	button = true,
	canexitvehicle = true,
	channeling = true,
	combat = true,
	cursor = true,
	dead = true,
	equipped = true,
	exists = true,
	extrabar = true,
	flyable = true,
	flying = true,
	form = true,
	group = true,
	harm = true,
	help = true,
	indoors = true,
	known = true,
	mod = true,
	modifier = true,
	mounted = true,
	outdoors = true,
	overridebar = true,
	party = true,
	pet = true,
	petbattle = true,
	possessbar = true,
	pvpcombat = true,
	raid = true,
	resting = true,
	shapeshift = true,
	spec = true,
	stance = true,
	stealth = true,
	swimming = true,
	talent = true,
	unithasvehicleui = true,
	vehicleui = true,
	worn = true,
}

-- Since 11.0 the client runs only the first 255 characters of a secure button's
-- macrotext and silently drops the rest, even mid-word. A cut inside
-- "[nooverridebar" leaves "[nooverri", which the client reports as
-- "Unknown macro option: overri" (it strips the "no" before looking it up).
Wise.MACRO_TEXT_LIMIT = 255
local MACRO_TEXT_LIMIT = Wise.MACRO_TEXT_LIMIT

-- Commands whose arguments the client parses for options. These are always
-- checked; any other command is checked only if IsSecureCmd says it is secure.
-- Chat commands are never checked: in "/p [Kick] on me" the brackets are text.
local OPTION_COMMANDS = {
	["/cast"] = true,
	["/use"] = true,
	["/castsequence"] = true,
	["/castrandom"] = true,
	["/userandom"] = true,
	["/click"] = true,
	["/target"] = true,
	["/focus"] = true,
	["/stopmacro"] = true,
	["#show"] = true,
	["#showtooltip"] = true,
}

local function CommandTakesOptions(cmd)
	cmd = cmd:lower()
	if OPTION_COMMANDS[cmd] then
		return true
	end
	if cmd:sub(1, 1) ~= "/" then
		return false
	end
	return (IsSecureCmd and IsSecureCmd(cmd)) and true or false
end

-- Classifies one option token as typed inside [...]. Returns nil when the client
-- accepts it, else "unknown" or "wise" (a Wise-only token the client rejects).
local function ClassifyOption(token)
	local lower = token:lower()
	-- Unit targets are free-form: "@Wisecraic" and "@nameplate3" are both valid.
	if lower:sub(1, 1) == "@" or lower:match("^target%s*=") then
		return nil
	end
	if lower:match("^wise:") or lower:match("^aml:") then
		return "wise"
	end
	local base = lower:match("^([^:]+)") or lower
	base = base:match("^%s*(.-)%s*$")
	local check = base
	if not NATIVE_MACRO_OPTIONS[check] and check:sub(1, 2) == "no" then
		check = check:sub(3)
	end
	if NATIVE_MACRO_OPTIONS[check] then
		return nil
	end
	local engine = Wise.CondEngine
	local custom = engine and engine.CUSTOM_VIS_CONDITIONALS
	if custom and (custom[check] or custom[base]) then
		return "wise"
	end
	return "unknown"
end

-- Every option problem in a macro body, in order. Each entry is
-- { line = <1-based line number>, option = <token as typed>, kind = ... } where
-- kind is "unknown", "wise" or "unclosed". Returns nil when there are none.
-- Only the [...] groups that open each ;-separated clause are options, so a
-- bracket inside a spell or item name is never mistaken for one.
function Wise:FindMacroOptionProblems(macroText)
	if type(macroText) ~= "string" then
		return nil
	end
	local problems
	local function add(lineNo, option, kind)
		problems = problems or {}
		table.insert(problems, { line = lineNo, option = option, kind = kind })
	end
	local lineNo = 0
	for line in (macroText .. "\n"):gmatch("([^\n]*)\n") do
		lineNo = lineNo + 1
		local cmd, args = line:match("^%s*([/#]%S*)%s*(.-)%s*$")
		if cmd and CommandTakesOptions(cmd) then
			for clause in (args .. ";"):gmatch("([^;]*);") do
				local rest = clause:match("^%s*(.*)$")
				while rest:sub(1, 1) == "[" do
					local close = rest:find("]", 2, true)
					if not close then
						add(lineNo, rest, "unclosed")
						break
					end
					for token in rest:sub(2, close - 1):gmatch("[^,]+") do
						token = token:match("^%s*(.-)%s*$")
						if token ~= "" then
							local kind = ClassifyOption(token)
							if kind then
								add(lineNo, token, kind)
							end
						end
					end
					rest = rest:sub(close + 1):match("^%s*(.*)$")
				end
			end
		end
	end
	return problems
end

-- The per-press mode that decides how long a macro may be
-- (modules/MacroPerPress.lua): "off", "mod", "line" or "auto".
local function PerPressMode()
	return (Wise.PerPress and Wise.PerPress.GetMode()) or "off"
end

-- How auto mode sends a macro over 255 characters (PerPress.ComboPlan), as
-- lists of combination names: byLine (checked line by line on every press)
-- and neither (over 255 even line by line), plus the largest always-kept size
-- among the neither ones, and allByLine when byLine holds every combination.
-- nil when the macro fits or per-press is missing.
function Wise:GetAutoModeSummary(text)
	local PP = Wise.PerPress
	if not PP or type(text) ~= "string" or string.len(text) <= MACRO_TEXT_LIMIT then
		return nil
	end
	local plan = PP.ComboPlan(text)
	local summary = { byLine = {}, neither = {}, sure = 0 }
	for _, key in ipairs(PP.COMBO_ORDER) do
		local p = plan[key]
		if p.how == "neither" then
			summary.neither[#summary.neither + 1] = PP.COMBO_NAMES[key]
			summary.sure = math.max(summary.sure, p.sure)
		elseif p.how == "line" then
			summary.byLine[#summary.byLine + 1] = PP.COMBO_NAMES[key]
		end
	end
	summary.allByLine = (#summary.byLine == #PP.COMBO_ORDER)
	return summary
end

-- "Shift, Alt+Ctrl" or, past three, "5 key combinations".
local function ComboList(names)
	if #names > 3 then
		return #names .. " key combinations"
	end
	return table.concat(names, ", ")
end

-- Length and editor line number of a macro's longest line that WoW runs.
-- "#" lines are skipped: the client does not send them, and per-press line
-- mode leaves them out. Returns 0, nil for a macro with no such line.
function Wise:GetLongestMacroLine(text)
	local longest, at, n = 0, nil, 0
	for line in ((text or "") .. "\n"):gmatch("([^\n]*)\n") do
		n = n + 1
		local trimmed = line:gsub("%s+$", "")
		if trimmed ~= "" and trimmed:sub(1, 1) ~= "#" and string.len(trimmed) > longest then
			longest, at = string.len(trimmed), n
		end
	end
	return longest, at
end

-- Why a macro body must not be saved, as one readable sentence, or nil when it
-- is fine. Over-length and option problems both mean the client would not run
-- the macro as written. In per-press line and auto modes the whole macro may
-- pass 255, because each press sends only the lines that apply; then only a
-- single line over 255 is a problem (auto mode goes line by line for any
-- combination over 255, and that line is in one). A combination that fits
-- neither way is a warning, not a refusal (GetAutoModeSummary). mode defaults
-- to the current one.
function Wise:GetMacroSaveProblem(macroText, mode)
	if type(macroText) ~= "string" then
		return nil
	end
	-- Judge what WoW receives: {{spell:id}} tokens expanded (core/Retoken.lua).
	macroText = Wise:ExpandMacroTokens(macroText)
	mode = mode or PerPressMode()
	local len = string.len(macroText)
	if mode == "line" or mode == "auto" then
		local longest, at = Wise:GetLongestMacroLine(macroText)
		if longest > MACRO_TEXT_LIMIT then
			return string.format(
				"line %d is %d/%d characters. %s, so each line must be %d or fewer.",
				at,
				longest,
				MACRO_TEXT_LIMIT,
				(mode == "auto") and "Auto mode may send it line by line" or "Line mode sends whole lines",
				MACRO_TEXT_LIMIT
			)
		end
	elseif mode == "mod" and len > MACRO_TEXT_LIMIT and Wise.PerPress then
		-- Mod mode sends, per modifier combination, the lines that combination
		-- can use; each of those texts must fit.
		local PP = Wise.PerPress
		local plan = PP.ComboPlan(macroText)
		for _, key in ipairs(PP.COMBO_ORDER) do
			if plan[key].size > MACRO_TEXT_LIMIT then
				return string.format(
					"with %s the macro is %d/%d characters. Mod mode gives each modifier combination 255.",
					PP.COMBO_NAMES[key],
					plan[key].size,
					MACRO_TEXT_LIMIT
				)
			end
		end
	elseif len > MACRO_TEXT_LIMIT then
		return string.format(
			"%d/%d characters. WoW only runs the first %d, so the end would be cut off.",
			len,
			MACRO_TEXT_LIMIT,
			MACRO_TEXT_LIMIT
		)
	end
	local problems = Wise:FindMacroOptionProblems(macroText)
	local p = problems and problems[1]
	if not p then
		return nil
	end
	if p.kind == "unclosed" then
		return string.format('line %d has a "[" that is never closed.', p.line)
	elseif p.kind == "wise" then
		return string.format(
			"line %d: [%s] is a Wise conditional. Put it in the Conditions field, not in the macro.",
			p.line,
			p.option
		)
	end
	return string.format('line %d: "%s" is not a WoW macro option.', p.line, p.option)
end

-- Before dropping a line, squeeze out characters that change nothing on a
-- secure button: trailing spaces, then a bare "#showtooltip" (Wise draws the
-- button's icon and tooltip itself, from actionData, not from this text). A
-- compiled step a few characters over the limit then keeps its last line;
-- that last line is usually the heal the button exists for (Rejuvenation,
-- 2026-11-29).
local function CompactMacroText(text)
	text = text:gsub("[ \t]+\n", "\n"):gsub("[ \t]+$", "")
	if string.len(text) > MACRO_TEXT_LIMIT then
		local lines = {}
		for line in text:gmatch("[^\n]+") do
			if not line:match("^#showtooltip%s*$") then
				lines[#lines + 1] = line
			end
		end
		text = table.concat(lines, "\n")
	end
	return text
end

-- Commands whose ";" options are tried left to right, first match wins. Cutting
-- trailing options only removes fallbacks, so the options kept behave exactly
-- as before. /run and friends are absent: ";" there is Lua.
local CLAUSE_COMMANDS = {
	["/cast"] = true,
	["/use"] = true,
	["/castsequence"] = true,
	["/castrandom"] = true,
	["/userandom"] = true,
}

-- The longest run of whole ";" options from the start of the line that fits in
-- room, plus the options left out. nil when not even the first option fits.
local function FitLineClauses(line, room)
	local cmd, rest = line:match("^(/%a+)%s+(.*)$")
	if not cmd or not CLAUSE_COMMANDS[cmd:lower()] or not rest:find(";", 1, true) then
		return nil
	end
	local best, bestEnd
	local pos = 1
	while true do
		local semi = rest:find(";", pos, true)
		if not semi then
			break
		end
		local candidate = cmd .. " " .. (rest:sub(1, semi - 1):gsub("%s+$", ""))
		if string.len(candidate) > room then
			break
		end
		best, bestEnd = candidate, semi
		pos = semi + 1
	end
	if not best then
		return nil
	end
	return best, cmd .. " " .. (rest:sub(bestEnd + 1):gsub("^%s+", ""))
end

-- Cuts macro text down to what fits the client's limit. Returns the fitted text
-- plus the list of dropped lines (nil when nothing was cut). Never cuts inside a
-- ";" option, so the client never sees half an option. Once a line does not
-- fit, every later line is dropped too: running line 6 without line 5 would
-- change what the macro does.
function Wise:FitMacroText(text)
	if type(text) ~= "string" or string.len(text) <= MACRO_TEXT_LIMIT then
		return text, nil
	end
	text = CompactMacroText(text)
	if string.len(text) <= MACRO_TEXT_LIMIT then
		return text, nil
	end
	local kept, dropped, size = {}, {}, 0
	for line in text:gmatch("[^\n]+") do
		local sep = (#kept == 0) and 0 or 1
		local add = string.len(line) + sep
		if #dropped == 0 and size + add <= MACRO_TEXT_LIMIT then
			kept[#kept + 1] = line
			size = size + add
		else
			-- The first line that does not fit may keep its leading options
			-- (Lifebloom on focus, 2026-11-29); everything after it still goes.
			local part, rest
			if #dropped == 0 then
				part, rest = FitLineClauses(line, MACRO_TEXT_LIMIT - size - sep)
			end
			if part then
				kept[#kept + 1] = part
				size = size + string.len(part) + sep
				dropped[#dropped + 1] = rest
			else
				dropped[#dropped + 1] = line
			end
		end
	end
	return table.concat(kept, "\n"), dropped
end

-- FitMacroText for text about to become a secure button's macrotext. Says once
-- per session (per distinct text) what was left out, and keeps the last case in
-- WiseDB.lastMacroTrim with a stack, so the code path that sent an over-long
-- macro can be read back from SavedVariables after a /reload.
-- Callers that know which interface, slot and state they are building say so
-- here before GetSecureAttributes (UpdateGroupDisplay does), and pass nil
-- after, so the chat line below can name where the macro is.
function Wise:SetMacroFitContext(groupName, slot, state)
	self._macroFitGroup, self._macroFitSlot, self._macroFitState = groupName, slot, state
end

local warnedTrim = {}
function Wise:FitMacroTextForButton(text)
	local fitted, dropped = Wise:FitMacroText(text)
	if not dropped then
		return fitted
	end
	local group, slot, state = Wise._macroFitGroup, Wise._macroFitSlot, Wise._macroFitState
	local where
	if group then
		where = string.format('interface "%s", slot %s', group, tostring(slot or "?"))
		if state then
			where = where .. ", state " .. tostring(state)
		end
	end
	-- Once per macro per place. A call that cannot say where stays quiet if the
	-- same macro was already reported.
	local key = where and (where .. "\n" .. text) or text
	if warnedTrim[key] or (not where and warnedTrim[text]) then
		return fitted
	end
	warnedTrim[key], warnedTrim[text] = true, true

	local mode = PerPressMode()
	-- Line and auto modes replace this fitted text on every press
	-- (MacroPerPress.lua), so nothing is left out up front. Say where the long
	-- macro is and how it is sent, and record no trim. A line over 255 is still
	-- cut, so that case falls through.
	if (mode == "line" or mode == "auto") and Wise:GetLongestMacroLine(text) <= MACRO_TEXT_LIMIT then
		local how
		local summary = (mode == "auto") and Wise:GetAutoModeSummary(text)
		if not summary then
			how = string.format(
				"Line mode checks its conditions on every press and sends only the lines that apply (each line up to %d).",
				MACRO_TEXT_LIMIT
			)
		elseif #summary.neither > 0 then
			how = string.format(
				"Auto mode: with %s, even the lines that always apply come to %d, so those presses leave something out (a red X shows when they do).",
				table.concat(summary.neither, " or "),
				summary.sure
			)
		elseif summary.allByLine then
			how = string.format(
				"Auto mode checks its conditions line by line on every press: it is over %d with every Shift/Ctrl/Alt combination.",
				MACRO_TEXT_LIMIT
			)
		elseif #summary.byLine > 0 then
			how = string.format(
				"Auto mode sends it by modifier, and checks the conditions line by line on every press with %s.",
				table.concat(summary.byLine, ", ")
			)
		else
			how = string.format("Auto mode sends it by modifier: each Shift/Ctrl/Alt combination fits in %d.", MACRO_TEXT_LIMIT)
		end
		print(string.format("|cff00ccffWise|r: the macro in %s is %d characters. %s", where or "a slot", string.len(text), how))
		return fitted
	end

	local names = {}
	for _, line in ipairs(dropped) do
		local what = line:gsub("^%s*[/#]%S*%s*", ""):gsub("%b[]", ""):match("^%s*(.-)%s*$")
		if what and what ~= "" then
			names[#names + 1] = what
		end
	end
	print(
		string.format(
			"|cff00ccffWise|r: the macro in %s is %d characters, but WoW only runs %d. Left out: %s%s",
			where or "a slot",
			string.len(text),
			MACRO_TEXT_LIMIT,
			(#names > 0) and table.concat(names, ", ") or (#dropped .. " line(s)"),
			(mode ~= "off") and string.format(' (per-press "%s" mode picks the lines on each press)', mode) or ""
		)
	)
	if WiseDB then
		WiseDB.lastMacroTrim = {
			length = string.len(text),
			firstLine = text:match("^[^\n]*"),
			dropped = dropped,
			group = group,
			slot = slot,
			state = state,
			stack = debugstack and debugstack(2, 8, 0) or nil,
		}
	end
	return fitted
end

function Wise:SetMacroText(action, text)
	action.macroText = text
	-- Auto-rename if currently default
	if not action.name or action.name == "Custom Macro" then
		local class = UnitClass("player")
		local spec = C_SpecializationInfo.GetSpecialization()
		local specID = spec and C_SpecializationInfo.GetSpecializationInfo(spec)
		local _, specName = specID and GetSpecializationInfoByID(specID)
		if class and specName then
			action.name = string.format("Macro - %s %s", class, specName)
		end
	end
end

function Wise:CreateMacroEditor(panel, action, y)
	-- 1. Macro Name Editor
	local nameLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	nameLabel:SetPoint("TOPLEFT", 10, y)
	nameLabel:SetText("Macro Name:")
	table.insert(panel.controls, nameLabel)

	y = y - 20
	local nameEdit = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
	nameEdit:SetSize(220, 20)
	nameEdit:SetPoint("TOPLEFT", 14, y)
	nameEdit:SetAutoFocus(false)
	nameEdit:SetText(action.name or "Custom Macro")
	nameEdit:SetCursorPosition(0)

	nameEdit:SetScript("OnTextChanged", function(self, isUserInput)
		if not isUserInput then
			return
		end
		local text = self:GetText()
		if text and text ~= "" then
			action.name = text
		else
			action.name = nil -- Revert to default
		end

		-- Targeted refresh to avoid focus loss in properties panel
		if Wise.OptionsFrame and Wise.OptionsFrame:IsShown() then
			Wise:RefreshGroupList()
			if Wise.OptionsFrame.Middle and Wise.OptionsFrame.Middle.Content then
				Wise:RefreshActionsView(Wise.OptionsFrame.Middle.Content)
			end
		end
	end)

	nameEdit:SetScript("OnEnterPressed", function(self)
		self:ClearFocus()
	end)

	table.insert(panel.controls, nameEdit)
	y = y - 35

	-- 1.5 Icon Picker
	local iconLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	iconLabel:SetPoint("TOPLEFT", 10, y)
	iconLabel:SetText("Icon:")
	table.insert(panel.controls, iconLabel)

	local iconBtn = CreateFrame("Button", nil, panel, "BackdropTemplate")
	iconBtn:SetSize(32, 32)
	iconBtn:SetPoint("LEFT", iconLabel, "RIGHT", 10, 0)

	iconBtn.icon = iconBtn:CreateTexture(nil, "ARTWORK")
	iconBtn.icon:SetAllPoints()

	local function UpdateIconDisplay()
		local tex = action.icon
		if not tex then
			tex = Wise:GetActionIcon(action.type, action.value, action)
		end
		iconBtn.icon:SetTexture(tex)
	end
	UpdateIconDisplay()

	iconBtn:SetScript("OnClick", function()
		Wise:OpenIconPicker(function(type, value)
			-- The icon picker returns "icon" as type and the texture path/ID as value.
			-- A nil value means resetting to the default/dynamic icon.
			if type == "icon" then
				action.icon = value
				UpdateIconDisplay()
				Wise:UpdateGroupDisplay(Wise.selectedGroup)
				if Wise.UpdateOptionsUI then
					Wise:UpdateOptionsUI()
				end
			end
		end)
	end)
	iconBtn:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square")
	table.insert(panel.controls, iconBtn)

	y = y - 40

	-- 2. Macro Body Editor
	local bodyLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	bodyLabel:SetPoint("TOPLEFT", 10, y)
	bodyLabel:SetText("Macro Command:")
	table.insert(panel.controls, bodyLabel)

	-- How long the macro may be depends on the per-press mode, so say which
	-- rule applies. The mode is read when the panel is built.
	local mode = PerPressMode()
	local modeHint = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	modeHint:SetPoint("TOPLEFT", 10, y - 16)
	modeHint:SetWidth(225)
	modeHint:SetJustifyH("LEFT")
	if mode == "line" then
		modeHint:SetText(
			"Line mode: each line, conditions included, can be up to 255 characters. Wise checks the conditions on every press and sends only the lines that apply."
		)
	elseif mode == "auto" then
		modeHint:SetText(
			"Auto mode: each Shift/Ctrl/Alt combination gets its own 255 characters. One that needs more is checked line by line on every press, so each line can be up to 255."
		)
	elseif mode == "mod" then
		modeHint:SetText("Mod mode: each Shift/Ctrl/Alt combination gets its own 255 characters.")
	else
		modeHint:SetText("WoW runs at most 255 characters of a macro.")
	end
	table.insert(panel.controls, modeHint)
	local hintHeight = math.ceil(modeHint:GetStringHeight() or 0)
	if hintHeight <= 0 then
		hintHeight = 12
	end

	y = y - 20 - hintHeight - 2

	local scrollFrame = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
	scrollFrame:SetSize(200, 150)
	scrollFrame:SetPoint("TOPLEFT", 10, y)

	local editBox = CreateFrame("EditBox", nil, scrollFrame)
	editBox:SetMultiLine(true)
	editBox:SetSize(180, 200)
	-- Replace editBox:SetFont(...) with this:
	editBox:SetFontObject("ChatFontNormal")
	editBox:SetTextColor(1, 1, 1, 1)
	-- Ensure the cursor and shadow don't interfere
	editBox:SetShadowOffset(1, -1)
	editBox:SetShadowColor(0, 0, 0, 0.5)
	editBox:Enable()
	editBox:SetAutoFocus(false)
	editBox:SetTextInsets(5, 5, 5, 5)

	-- Background for EditBox
	local bg = CreateFrame("Frame", nil, scrollFrame, "BackdropTemplate")
	bg:SetPoint("TOPLEFT", -5, 5)
	bg:SetPoint("BOTTOMRIGHT", 25, -5) -- Extend to cover scrollbar area
	bg:SetBackdrop({
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true,
		tileSize = 16,
		edgeSize = 16,
		insets = { left = 4, right = 4, top = 4, bottom = 4 },
	})
	bg:SetBackdropColor(0.1, 0.1, 0.1, 1)
	bg:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)

	scrollFrame:SetScrollChild(editBox)

	-- FORCE the editbox to a higher level so it's not behind the background
	editBox:SetFrameLevel(scrollFrame:GetFrameLevel() + 2)
	editBox:SetText(action.macroText or "")

	-- Character Count
	local charCount = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	charCount:SetPoint("TOPRIGHT", bg, "BOTTOMRIGHT", -5, -2)
	charCount:SetText("0/255")
	table.insert(panel.controls, charCount)

	-- Notice line under the body box; only takes space when there is something
	-- to say. Two severities:
	--  * Unknown slash COMMAND: yellow, WARNS only, the macro still saves. Such a
	--    command is far more likely an addon command registered late than a real
	--    mistake.
	--  * Unknown macro OPTION, unclosed "[", or over 255 characters: red, BLOCKS
	--    the save. The option vocabulary is fixed by the client (addons cannot
	--    add to it), and the client would mangle the macro anyway. The text stays
	--    in the box so nothing typed is lost; the action keeps its last valid
	--    text until the problem is fixed.
	local cmdWarning = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	cmdWarning:SetPoint("TOPLEFT", bg, "BOTTOMLEFT", 5, -2)
	cmdWarning:SetPoint("RIGHT", charCount, "LEFT", -6, 0)
	cmdWarning:SetJustifyH("LEFT")
	cmdWarning:SetTextColor(1, 0.82, 0)
	cmdWarning:SetText("")
	table.insert(panel.controls, cmdWarning)

	-- Returns the blocking problem (a string) when the text must not be saved.
	local function UpdateCommandWarning(text)
		local problem = Wise.GetMacroSaveProblem and Wise:GetMacroSaveProblem(text)
		if problem then
			-- Text already stored (e.g. saved before this check existed) is not
			-- "not saved"; it is saved and broken.
			local prefix = (text == (action.macroText or "")) and "WoW will reject this: " or "Not saved: "
			cmdWarning:SetTextColor(1, 0.25, 0.25)
			cmdWarning:SetText(prefix .. problem)
			return problem
		end
		cmdWarning:SetTextColor(1, 0.82, 0)
		local unknown = Wise.FindUnknownSlashCommands and Wise:FindUnknownSlashCommands(text)
		if unknown and #unknown > 0 then
			cmdWarning:SetText(
				(#unknown == 1 and "Unrecognized command: " or "Unrecognized commands: ")
					.. table.concat(unknown, ", ")
			)
		elseif PerPressMode() == "line" and string.len(text or "") > MACRO_TEXT_LIMIT then
			-- Not a problem in line mode, but say the total and how it is sent.
			cmdWarning:SetTextColor(0.5, 0.8, 1)
			cmdWarning:SetText(string.len(text) .. " in all, sent line by line")
		elseif PerPressMode() == "auto" and string.len(text or "") > MACRO_TEXT_LIMIT then
			-- Saves either way; orange when some combination fits neither way.
			local summary = Wise:GetAutoModeSummary(text)
			if summary and #summary.neither > 0 then
				cmdWarning:SetTextColor(1, 0.5, 0)
				cmdWarning:SetText(
					string.format(
						"%s: %d/%d even line by line, so something is left out",
						ComboList(summary.neither),
						summary.sure,
						MACRO_TEXT_LIMIT
					)
				)
			else
				cmdWarning:SetTextColor(0.5, 0.8, 1)
				if summary and summary.allByLine then
					cmdWarning:SetText(string.len(text) .. " in all, sent line by line")
				elseif summary and #summary.byLine > 0 then
					cmdWarning:SetText(string.format("%d in all; %s line by line", string.len(text), ComboList(summary.byLine)))
				else
					cmdWarning:SetText(string.len(text) .. " in all, sent by modifier")
				end
			end
		else
			cmdWarning:SetText("")
		end
		return nil
	end

	-- Returns the blocking problem, if any (see UpdateCommandWarning). Line and
	-- auto modes count the longest line, the thing that has to fit; other modes
	-- count the whole macro.
	local function UpdateCharCount(text)
		local m = PerPressMode()
		-- Count what WoW receives: {{spell:id}} tokens expanded.
		local sent = Wise:ExpandMacroTokens(text or "")
		local count = string.len(sent)
		if m == "line" or m == "auto" then
			count = Wise:GetLongestMacroLine(sent)
			charCount:SetText("longest line " .. count .. "/" .. MACRO_TEXT_LIMIT)
		else
			charCount:SetText(count .. "/" .. MACRO_TEXT_LIMIT)
		end
		local problem = UpdateCommandWarning(text)
		-- Mod mode may pass 255 in all; red only when the save check refuses it.
		local over = count > MACRO_TEXT_LIMIT and (m ~= "mod" or problem ~= nil)
		if over then
			charCount:SetTextColor(1, 0, 0, 1) -- Red
		else
			charCount:SetTextColor(1, 1, 1, 1) -- White
		end
		return problem
	end

	-- Helper: Strip colors for saving
	function Wise:StripMacroColors(text)
		if not text then
			return ""
		end
		text = text:gsub("|c%x%x%x%x%x%x%x%x", "")
		text = text:gsub("|r", "")
		return text
	end

	editBox:SetScript("OnTextChanged", function(self, isUserInput)
		local rawText = self:GetText()

		-- Tokens are NOT expanded here. An earlier version swapped {{spell:ID}}
		-- for the coloured name and saved the result, so a token was replaced by
		-- the localized name the moment it was typed or pasted, defeating it.
		-- Stored text keeps its tokens; they are expanded on read
		-- (core/Retoken.lua).

		-- Clean text for storage
		local cleanText = Wise:StripMacroColors(rawText)

		-- Text WoW would reject is not saved; the red notice says why.
		if UpdateCharCount(cleanText) then
			return
		end

		Wise:SetMacroText(action, cleanText)

		-- Auto-rename text field if it changed
		if action.name and nameEdit:GetText() ~= action.name then
			nameEdit:SetText(action.name)
		end

		Wise:UpdateGroupDisplay(Wise.selectedGroup)

		-- If user is typing, we might want to refresh the list if the name auto-changed
		if isUserInput then
			-- We don't want to refresh the whole properties panel here as it would lose focus
			-- but we MUST refresh the list if the name changed.
			if Wise.OptionsFrame and Wise.OptionsFrame:IsShown() then
				Wise:RefreshGroupList()
				if Wise.OptionsFrame.Middle and Wise.OptionsFrame.Middle.Content then
					Wise:RefreshActionsView(Wise.OptionsFrame.Middle.Content)
				end
			end
		end
	end)

	-- Initial update: show the stored text AS STORED, tokens included. This used
	-- to expand tokens and write the result back, so merely opening the editor
	-- on a tokenized macro destroyed its tokens.
	local initialText = action.macroText or ""
	editBox:SetText(initialText)
	UpdateCharCount(initialText)

	editBox:SetScript("OnCursorChanged", function(self, x, y, w, h)
		-- Handle scrolling
	end)
	editBox:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
	end)

	table.insert(panel.controls, scrollFrame)
	table.insert(panel.controls, bg) -- Add bg to controls to hide it later

	y = y - 160

	-- ── Durable tokens (core/Retoken.lua) ───────────────────────────────────
	--
	-- The box shows {{spell:id}} tokens raw, so this line says what they turn
	-- into on this character. Without it a mistyped id looks the same as a
	-- working one.
	local tokenStatus = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	tokenStatus:SetPoint("TOPLEFT", 10, y)
	tokenStatus:SetWidth(260)
	tokenStatus:SetJustifyH("LEFT")
	tokenStatus:SetWordWrap(true)
	table.insert(panel.controls, tokenStatus)

	local function UpdateTokenStatus()
		local R = Wise.Retoken
		local text = Wise:StripMacroColors(editBox:GetText())
		if not R or not R:HasTokens(text) then
			tokenStatus:SetText("")
			return
		end
		local expanded, _, unresolved = R:Expand(text)
		if unresolved > 0 then
			-- Name the ones that don't resolve: a typo and a spell this character
			-- doesn't have look the same, and the id is the only way to tell.
			local missing = {}
			for _, entry in ipairs(R:Inspect(text)) do
				if not entry.resolved then
					missing[#missing + 1] = entry.kind .. ":" .. entry.arg
				end
			end
			tokenStatus:SetText(
				string.format("|cffff8800Not found on this character:|r %s", table.concat(missing, ", "))
			)
		else
			tokenStatus:SetText("|cff00ccffResolves to:|r " .. (expanded:gsub("\n", " | ")))
		end
	end
	UpdateTokenStatus()
	y = y - 34

	-- Converts typed spell names to tokens. Only runs when clicked.
	local tokenBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	tokenBtn:SetSize(150, 22)
	tokenBtn:SetPoint("TOPLEFT", 10, y)
	tokenBtn:SetText("Make Durable")
	tokenBtn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine("Make Durable")
		GameTooltip:AddLine(
			"Replaces spell names in /cast, /castsequence, /castrandom and #showtooltip lines"
				.. " with {{spell:id}}, so the macro keeps working in another language"
				.. " and when Blizzard changes a spell's ID.",
			1,
			1,
			1,
			true
		)
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("/use lines are left alone: many items share a name with a spell,", 1, 0.82, 0, true)
		GameTooltip:AddLine("so converting them could pick the wrong one.", 1, 0.82, 0, true)
		GameTooltip:Show()
	end)
	tokenBtn:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	tokenBtn:SetScript("OnClick", function()
		local R = Wise.Retoken
		if not R then
			return
		end
		local converted, count = R:Tokenize(Wise:StripMacroColors(editBox:GetText()))
		if count > 0 then
			-- Through OnTextChanged, so the same save check applies as for typing:
			-- text it refuses stays in the box, unsaved, with the red notice.
			editBox:SetText(converted)
			print(string.format("|cff33ff99Wise|r: changed %d spell name(s) to {{spell:id}}.", count))
		else
			print("|cff33ff99Wise|r: no spell names this character knows were found to change.")
		end
	end)
	table.insert(panel.controls, tokenBtn)

	-- Keep the preview in step with typing.
	editBox:HookScript("OnTextChanged", function()
		UpdateTokenStatus()
	end)

	y = y - 30

	return y
end
