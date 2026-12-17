-- Wise edit mode must follow the game's Edit Mode out, however the game's
-- panel closes (modules/editmode.lua).
--
-- Bug (2026-12-13): entering Wise edit mode through the game's Edit Mode and
-- then exiting left Wise in edit mode. Blizzard's ExitEditMode clears
-- editModeActive first and fires "EditMode.Exit" last; in the live client a
-- taint / secret-value error in between hides the panel without ever firing
-- the callback. The fix is a watcher frame (Wise._gameEditModeWatcher) that
-- runs only while the game's Edit Mode is on and exits Wise once the game's
-- editModeActive flag drops. The sim doesn't run OnUpdate between test
-- statements, so tick() calls it by hand.

local EMF = EditModeManagerFrame

local function tick()
	local w = Wise._gameEditModeWatcher
	if w:IsShown() then
		w:GetScript("OnUpdate")(w, 0.016)
	end
end

local function exitButton()
	local ef = Wise.ExitEditModeFrame
	if not ef then
		return nil
	end
	for _, c in ipairs({ ef:GetChildren() }) do
		if c.GetText and c:GetText() == "Exit Edit Mode" then
			return c
		end
	end
end

-- Leave the panel closed and Wise out of edit mode, whatever a test did.
local function reset()
	if EMF.ClearEditModeLockState then
		EMF:ClearEditModeLockState()
	end
	if EMF:IsShown() then
		EMF:Hide()
	end
	if Wise.editMode then
		Wise:ExitEditMode()
	end
	Wise._gameEditModeWatcher:Hide()
	Wise._editModeExitPending = nil
end

-- The floating exit frame only exists while Wise's options window is closed,
-- and earlier test files leave that window open. Returns a restore function.
local function hideOptions()
	local shown = Wise.OptionsFrame and Wise.OptionsFrame:IsShown()
	if shown then
		Wise.OptionsFrame:Hide()
	end
	return function()
		if shown then
			Wise.OptionsFrame:Show()
		end
	end
end

-- Run fn, then put back what it changed even if an assertion throws.
local function guarded(fn, restore)
	local ok, err = pcall(fn)
	if restore then
		restore()
	end
	reset()
	if not ok then
		error(err, 0)
	end
end

test("editmode exit: the game's Edit Mode takes Wise in and out", function()
	guarded(function()
		reset()
		EMF:Show()
		assertTrue(Wise.editMode == true, "showing the game's Edit Mode enters Wise edit mode")
		assertTrue(Wise._gameEditModeWatcher:IsShown(), "watcher runs while the game's Edit Mode is on")
		tick()
		assertTrue(Wise.editMode == true, "watcher leaves an active Edit Mode alone")
		EMF:Hide()
		assertTrue(Wise.editMode == false, "hiding it exits Wise edit mode")
		local before = Wise.editModeExitBackstopCount or 0
		tick()
		assertTrue(not Wise._gameEditModeWatcher:IsShown(), "watcher switches itself off")
		assertEquals(before, Wise.editModeExitBackstopCount or 0, "backstop not needed after a normal exit")
	end)
end)

test("editmode exit: Wise-only edit mode does not start the watcher", function()
	guarded(function()
		reset()
		Wise:ToggleWiseOnlyEditMode()
		assertTrue(Wise.editMode == true)
		assertTrue(not Wise._gameEditModeWatcher:IsShown(), "no watcher without the game's Edit Mode")
		Wise:ToggleWiseOnlyEditMode()
		assertTrue(Wise.editMode == false)
	end)
end)

test("editmode exit: Wise's Exit button closes both when the game's Edit Mode is open", function()
	local restoreOptions = hideOptions()
	guarded(function()
		reset()
		EMF:Show()
		local btn = exitButton()
		assertNotNil(btn, "floating Exit Edit Mode button exists")
		assertTrue(Wise.ExitEditModeFrame:IsShown(), "floating exit frame is shown in edit mode")
		btn:GetScript("OnClick")(btn, "LeftButton", false)
		assertTrue(not EMF:IsShown(), "game Edit Mode closed")
		assertTrue(Wise.editMode == false, "Wise edit mode exited")
		assertTrue(not Wise.ExitEditModeFrame:IsShown(), "floating exit frame hidden")
	end, restoreOptions)
end)

test("editmode exit: Wise still exits when Blizzard's exit dies before EditMode.Exit", function()
	local orig = EMF.ExitEditMode
	local restoreOptions = hideOptions()
	guarded(function()
		reset()
		EMF:Show()
		assertTrue(Wise.editMode == true)
		-- What a taint / secret-value error does in the live client: the flag
		-- is already cleared, then the error skips the callback.
		EMF.ExitEditMode = function(self)
			self.editModeActive = false
			error("simulated failure before EditMode.Exit")
		end
		local before = Wise.editModeExitBackstopCount or 0
		EMF:Hide()
		EMF.ExitEditMode = orig
		assertTrue(Wise.editMode == true, "the failure really skipped the callback")
		tick()
		assertTrue(Wise.editMode == false, "backstop exited Wise edit mode")
		assertTrue(not Wise.ExitEditModeFrame:IsShown(), "floating exit frame hidden")
		assertEquals(before + 1, Wise.editModeExitBackstopCount or 0)
	end, function()
		EMF.ExitEditMode = orig
		restoreOptions()
	end)
end)

test("editmode exit: a suspended (locked) hide does not exit Wise", function()
	guarded(function()
		reset()
		EMF:Show()
		-- CheckHideAndLockEditMode: Blizzard hides the panel while Settings etc.
		-- is open and keeps Edit Mode active, then re-shows it.
		EMF:SetEditModeLockState("hideSelections")
		EMF:Hide()
		tick()
		assertTrue(Wise.editMode == true, "Wise stays in edit mode while the game's is suspended")
		EMF:Show()
		-- The real OnShow clears the lock; the sim's copy errors in
		-- AccountSettings / ShowSystemSelections first and leaves it set.
		if EMF:IsEditModeLocked() then
			EMF:ClearEditModeLockState()
		end
		assertTrue(Wise.editMode == true)
		EMF:Hide()
		assertTrue(Wise.editMode == false, "a real exit afterwards still exits Wise")
	end)
end)

test("editmode exit: an exit during combat finishes when combat ends", function()
	local origLockdown = _G.InCombatLockdown
	guarded(function()
		reset()
		EMF:Show()
		assertTrue(Wise.editMode == true)
		_G.InCombatLockdown = function()
			return true
		end
		EMF:Hide()
		tick() -- the watcher also asks to exit; must not double-queue
		assertTrue(Wise.editMode == true, "no frame changes in combat")
		assertTrue(Wise._editModeExitPending == true, "exit queued")
		_G.InCombatLockdown = origLockdown
		FireEvent("PLAYER_REGEN_ENABLED")
		assertTrue(Wise.editMode == false, "exit finished after combat")
		assertTrue(Wise._editModeExitPending == nil)
	end, function()
		_G.InCombatLockdown = origLockdown
	end)
end)
