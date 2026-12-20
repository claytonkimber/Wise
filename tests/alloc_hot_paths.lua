-- Regression tests for the 2026-12-19 allocation pass (the dynamic refresh and
-- the cooldown sweep were ~160 KB and ~129 KB of garbage per run).
--
--   * CooldownUtil.applySpellDuration fetches a DurationObject only when the
--     swipe needs repainting.
--   * EvalConditionExact caches the PARSE of a condition string, never its
--     result: the same string must still follow live state.

local CD = Wise.CooldownUtil

-- A stand-in Cooldown widget that records what was painted.
local function FakeCooldown()
	return {
		paints = 0,
		clears = 0,
		SetReverse = function() end,
		SetCooldownFromDurationObject = function(self, obj)
			self.paints = self.paints + 1
			self.lastObj = obj
		end,
		SetCooldown = function(self, s, d)
			if s == 0 and d == 0 then
				self.clears = self.clears + 1
			end
		end,
	}
end

-- Run fn with C_Spell.GetSpellCooldownDuration answering `answer` and counting
-- its calls. Patches the field on the existing table (the sim ignores a replaced
-- C_* namespace).
local function WithDuration(answer, fn)
	local saved = C_Spell.GetSpellCooldownDuration
	local calls = { n = 0 }
	C_Spell.GetSpellCooldownDuration = function()
		calls.n = calls.n + 1
		return answer
	end
	local ok, err = pcall(fn, calls)
	C_Spell.GetSpellCooldownDuration = saved
	if not ok then
		error(err, 0)
	end
end

test("applySpellDuration: no fetch while the swipe is unchanged", function()
	local obj = {}
	WithDuration(obj, function(calls)
		local cd = FakeCooldown()
		CD.applySpellDuration(cd, CD.DUR_COOLDOWN, 100, 10, 30, false)
		assertEquals(1, calls.n)
		assertEquals(1, cd.paints)
		assertEquals(obj, cd.lastObj)

		-- Same tuple: neither fetched nor repainted.
		CD.applySpellDuration(cd, CD.DUR_COOLDOWN, 100, 10, 30, false)
		CD.applySpellDuration(cd, CD.DUR_COOLDOWN, 100, 10, 30, false)
		assertEquals(1, calls.n)
		assertEquals(1, cd.paints)

		-- A new cooldown (or a reverse flip) fetches and repaints.
		CD.applySpellDuration(cd, CD.DUR_COOLDOWN, 100, 50, 30, false)
		assertEquals(2, calls.n)
		assertEquals(2, cd.paints)
		CD.applySpellDuration(cd, CD.DUR_COOLDOWN, 100, 50, 30, true)
		assertEquals(3, calls.n)
		assertEquals(3, cd.paints)
	end)
end)

test("applySpellDuration: no DurationObject clears the swipe", function()
	WithDuration(nil, function(calls)
		local cd = FakeCooldown()
		CD.applySpellDuration(cd, CD.DUR_COOLDOWN, 100, 10, 30, false)
		assertEquals(1, calls.n)
		assertEquals(0, cd.paints)
		assertEquals(1, cd.clears)
	end)
end)

-- Run fn with MailFrame shown or hidden, restoring it afterwards.
local function WithMailbox(shown, fn)
	local mf = _G.MailFrame
	assertTrue(mf ~= nil, "MailFrame missing in the sim")
	local was = mf:IsShown()
	if shown then
		mf:Show()
	else
		mf:Hide()
	end
	local ok, err = pcall(fn)
	if was then
		mf:Show()
	else
		mf:Hide()
	end
	if not ok then
		error(err, 0)
	end
end

test("EvalConditionExact: a cached string still follows live state", function()
	local eval = Wise.CondEngine.EvalConditionExact
	for _ = 1, 2 do
		WithMailbox(false, function()
			assertFalse(eval("[mailbox]"))
			assertTrue(eval("[nomailbox]"))
			assertTrue(eval("[mailbox][nomailbox]"))
		end)
		WithMailbox(true, function()
			assertTrue(eval("[mailbox]"))
			assertFalse(eval("[nomailbox]"))
			assertTrue(eval("[mailbox][nomailbox]"))
		end)
	end
	assertTrue(eval(""))
	assertTrue(eval(nil))
end)

test("EvalConditionExact: native tokens still go through SecureCmdOptionParse", function()
	local eval = Wise.CondEngine.EvalConditionExact
	local expected = SecureCmdOptionParse("[nocombat] true; false") == "true"
	WithMailbox(true, function()
		assertEquals(expected, eval("[mailbox,nocombat]"))
		assertEquals(expected, eval("[mailbox,nocombat]"))
	end)
	WithMailbox(false, function()
		-- The custom token fails first; the native one can't rescue the block.
		assertFalse(eval("[mailbox,nocombat]"))
	end)
end)
