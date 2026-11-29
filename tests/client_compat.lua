-- Tests for the untested-client notice and the bug report's error hint:
--   * Wise.Client.FormatInterface / GetUndeclaredInterface (core/Client.lua)
--   * Wise:GetBugReportErrorHint / GetBugReportClientLines (modules/BugReport.lua)
--
-- API fields are swapped on their existing tables and restored afterwards, even
-- when the body fails (tests share one Lua state).

local Client = Wise.Client

local NIL = {}
local function withFields(tbl, fields, fn)
	local saved = {}
	for k, v in pairs(fields) do
		saved[k] = { value = tbl[k] }
		if v == NIL then
			tbl[k] = nil
		else
			tbl[k] = v
		end
	end
	local ok, err = pcall(fn)
	for k, s in pairs(saved) do
		tbl[k] = s.value
	end
	if not ok then
		error(err, 0)
	end
end

local function check(cond, msg)
	if not cond then
		error(msg, 2)
	end
end

-- Pretend Wise.toc matched `declared` while the client runs `current`.
local function withInterfaces(declared, current, fn)
	withFields(C_AddOns, {
		GetAddOnInterfaceVersion = function()
			return declared
		end,
	}, function()
		withFields(_G, {
			GetBuildInfo = function()
				return "x", "1", "date", current
			end,
		}, fn)
	end)
end

test("Client: FormatInterface reads like a game version", function()
	assertEquals("12.1.5", Client.FormatInterface(120105))
	assertEquals("12.1.0", Client.FormatInterface(120100))
	assertEquals("1.60.1", Client.FormatInterface(16001))
	assertEquals("?", Client.FormatInterface(nil))
	assertEquals("?", Client.FormatInterface("junk"))
end)

test("Client: a newer client in the same family is undeclared", function()
	withInterfaces(120100, 120105, function()
		local current, declared = Client.GetUndeclaredInterface()
		assertEquals(120105, current)
		assertEquals(120100, declared)
	end)
	withInterfaces(16001, 16002, function()
		local current, declared = Client.GetUndeclaredInterface()
		assertEquals(16002, current)
		assertEquals(16001, declared)
	end)
end)

test("Client: a listed, older or other-family client is not flagged", function()
	withInterfaces(120105, 120105, function()
		assertNil(Client.GetUndeclaredInterface())
	end)
	-- Wise newer than the client (an old client): nothing to warn about.
	withInterfaces(120107, 120105, function()
		assertNil(Client.GetUndeclaredInterface())
	end)
	-- The client matched a number from another family: "can't tell".
	withInterfaces(16001, 120105, function()
		assertNil(Client.GetUndeclaredInterface())
	end)
	withInterfaces(120100, 16001, function()
		assertNil(Client.GetUndeclaredInterface())
	end)
end)

test("Client: missing, throwing or empty APIs mean no notice", function()
	withFields(C_AddOns, { GetAddOnInterfaceVersion = NIL }, function()
		assertNil(Client.GetUndeclaredInterface())
	end)
	withFields(C_AddOns, {
		GetAddOnInterfaceVersion = function()
			error("boom")
		end,
	}, function()
		assertNil(Client.GetUndeclaredInterface())
	end)
	withInterfaces(0, 120105, function()
		assertNil(Client.GetUndeclaredInterface())
	end)
	withInterfaces(nil, 120105, function()
		assertNil(Client.GetUndeclaredInterface())
	end)
end)

-- ─── Bug report ──────────────────────────────────────────────────────

local function withErrorDisplay(shown, loadedAddons, fn)
	withFields(C_CVar, {
		GetCVarBool = function(name)
			if name == "scriptErrors" then
				return shown
			end
			return false
		end,
	}, function()
		withFields(C_AddOns, {
			IsAddOnLoaded = function(name)
				return loadedAddons[name] == true
			end,
		}, fn)
	end)
end

test("BugReport: hint only when errors are hidden and nothing catches them", function()
	withErrorDisplay(false, {}, function()
		local hint = Wise:GetBugReportErrorHint()
		check(type(hint) == "string" and hint:find("error display is off"), "expected the hint, got " .. tostring(hint))
	end)
	withErrorDisplay(true, {}, function()
		assertNil(Wise:GetBugReportErrorHint())
	end)
	withErrorDisplay(false, { ["!BugGrabber"] = true }, function()
		assertNil(Wise:GetBugReportErrorHint())
	end)
	withErrorDisplay(false, { BugSack = true }, function()
		assertNil(Wise:GetBugReportErrorHint())
	end)
end)

test("BugReport: environment lines carry the interface gap and error visibility", function()
	withErrorDisplay(false, {}, function()
		withInterfaces(120100, 120105, function()
			local lines = table.concat(Wise:GetBugReportClientLines(), "\n")
			check(lines:find("Interface: 120105 %(Wise tested up to 120100%)"), "interface line missing: " .. lines)
			check(lines:find("Lua errors visible: no"), "visibility line wrong: " .. lines)
		end)
	end)
	withErrorDisplay(true, {}, function()
		withInterfaces(120105, 120105, function()
			local lines = table.concat(Wise:GetBugReportClientLines(), "\n")
			check(not lines:find("Interface:"), "no interface line expected: " .. lines)
			check(lines:find("Lua errors visible: yes"), "visibility line wrong: " .. lines)
		end)
	end)
end)

test("BugReport: the window shows the hint, and clicking it turns errors on", function()
	local setTo
	withErrorDisplay(false, {}, function()
		withFields(C_CVar, {
			SetCVar = function(name, value)
				if name == "scriptErrors" then
					setTo = value
				end
			end,
		}, function()
			Wise:ShowBugReportWindow()
			local f = Wise.BugReportFrame
			local ok, err = pcall(function()
				check(f.ErrorHint:IsShown(), "hint should be shown")
				f.ErrorHint:GetScript("OnClick")(f.ErrorHint, "LeftButton")
				assertEquals("1", setTo)
				check(not f.ErrorHint:IsShown(), "hint should hide after the click")
			end)
			f:Hide()
			if not ok then
				error(err, 0)
			end
		end)
	end)
	withErrorDisplay(true, {}, function()
		Wise:ShowBugReportWindow()
		local f = Wise.BugReportFrame
		local shown = f.ErrorHint:IsShown()
		f:Hide()
		check(not shown, "hint must stay hidden while errors are visible")
	end)
end)
