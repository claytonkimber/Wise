-- Regression tests for the 2026-12-16 hot-path performance pass.
--
--   * Wise.CreateCoalescer (Wise.lua) replaced the pending-flag +
--     C_Timer.After(0, closure) coalescers on the combat paths.
--   * Wise:GetOverrideSpellID skips its taint-strip string round-trip when the
--     spell has no override.
--   * Wise:Text_UpdateCountdown skips the settings lookup, re-layout and
--     SetText when nothing would change.
--
-- The sim doesn't run OnUpdate between test statements, so the coalescer's
-- frame is driven by hand through its OnUpdate script.

local function flush(frame)
	if frame:IsShown() then
		frame:GetScript("OnUpdate")(frame, 0.016)
	end
end

test("CreateCoalescer: a burst of schedules runs fn once", function()
	local runs = 0
	local schedule, frame = Wise.CreateCoalescer(function()
		runs = runs + 1
	end, "TestCoalescer")
	assertFalse(frame:IsShown())
	schedule()
	schedule()
	schedule()
	assertTrue(frame:IsShown())
	flush(frame)
	assertEquals(1, runs)
	assertFalse(frame:IsShown())
	-- Idle: nothing pending, nothing runs.
	flush(frame)
	assertEquals(1, runs)
end)

test("CreateCoalescer: work scheduled from inside fn re-arms for the next frame", function()
	local runs = 0
	local schedule, frame
	schedule, frame = Wise.CreateCoalescer(function()
		runs = runs + 1
		if runs == 1 then
			schedule()
		end
	end, "TestCoalescerRearm")
	schedule()
	flush(frame)
	assertEquals(1, runs)
	assertTrue(frame:IsShown())
	flush(frame)
	assertEquals(2, runs)
	assertFalse(frame:IsShown())
end)

test("CreateCoalescer: a throwing fn can't wedge it", function()
	local runs = 0
	local schedule, frame = Wise.CreateCoalescer(function()
		runs = runs + 1
		error("boom")
	end, "TestCoalescerThrow")
	schedule()
	local ok = pcall(flush, frame)
	assertFalse(ok)
	assertFalse(frame:IsShown())
	schedule()
	assertTrue(frame:IsShown())
	pcall(flush, frame)
	assertEquals(2, runs)
end)

-- Run fn with C_Spell.GetOverrideSpell answering `answer`. Patches the field on
-- the existing table (the sim ignores a replaced C_* namespace).
local function WithOverride(answer, fn)
	local saved = C_Spell.GetOverrideSpell
	C_Spell.GetOverrideSpell = function()
		return answer
	end
	local ok, a = pcall(fn)
	C_Spell.GetOverrideSpell = saved
	if not ok then
		error(a, 0)
	end
	return a
end

test("GetOverrideSpellID: no override returns the input, a real one is returned", function()
	assertEquals(100, WithOverride(100, function()
		return Wise:GetOverrideSpellID(100)
	end))
	assertEquals(100, WithOverride(nil, function()
		return Wise:GetOverrideSpellID(100)
	end))
	local over = WithOverride(200, function()
		return Wise:GetOverrideSpellID(100)
	end)
	assertEquals(200, over)
	assertEquals("number", type(over))
end)

-- Run fn with fixed countdown settings and count the settings lookups and
-- re-layouts it causes.
local function WithCountdownSettings(fn)
	local savedSettings, savedApply = Wise.GetGroupDisplaySettings, Wise.Text_ApplyPosition
	local counts = { settings = 0, layout = 0 }
	Wise.GetGroupDisplaySettings = function()
		counts.settings = counts.settings + 1
		return nil, nil, "Fonts\\FRIZQT__.TTF", nil, nil, nil, nil, nil, 12, "CENTER", nil, nil, nil, nil, nil, true
	end
	Wise.Text_ApplyPosition = function(self, ...)
		counts.layout = counts.layout + 1
		return savedApply(self, ...)
	end
	local ok, err = pcall(fn, counts)
	Wise.GetGroupDisplaySettings, Wise.Text_ApplyPosition = savedSettings, savedApply
	if not ok then
		error(err, 0)
	end
end

test("Text_UpdateCountdown: skips work that would change nothing", function()
	local btn = CreateFrame("Frame", nil, UIParent)
	btn:SetSize(36, 36)
	WithCountdownSettings(function(counts)
		Wise:Text_UpdateCountdown(btn, "TestGroup", "5")
		local fs = btn.countdown
		assertTrue(fs:IsShown())
		assertEquals("5", fs:GetText())
		assertEquals(1, counts.layout)

		-- New text, same layout: no re-layout.
		Wise:Text_UpdateCountdown(btn, "TestGroup", "4")
		assertEquals("4", fs:GetText())
		assertEquals(1, counts.layout)

		-- Clearing hides it; clearing again skips even the settings lookup.
		Wise:Text_UpdateCountdown(btn, "TestGroup", "")
		assertFalse(fs:IsShown())
		local lookups = counts.settings
		Wise:Text_UpdateCountdown(btn, "TestGroup", "")
		assertEquals(lookups, counts.settings)

		-- Shown again after being hidden elsewhere, with the same text: still shown.
		Wise:Text_UpdateCountdown(btn, "TestGroup", "4")
		assertTrue(fs:IsShown())
		fs:Hide()
		Wise:Text_UpdateCountdown(btn, "TestGroup", "4")
		assertTrue(fs:IsShown())
		assertEquals("4", fs:GetText())
	end)
	btn:Hide()
end)
