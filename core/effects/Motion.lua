-- core/effects/Motion.lua
--
-- Plays the motion themes in MotionThemes.lua: ring open and close, the hover
-- (selection) scale, and the options window opening. See AGENTS.md
-- "Motion Themes (core/effects/Motion*.lua)" for the rules this follows.
--
-- How it moves secure buttons safely:
--   * Buttons always rest at their slot (btn.targetX/Y). A run moves them
--     away and back with SetPoint/SetScale, frame by frame, and finishRun puts
--     them back at the slot, so the next open in combat finds them in place.
--   * SetPoint/SetScale on a secure button are blocked in combat, so a run that
--     starts in combat only changes alpha (Wise already sets button alpha in
--     combat for empty slots). PLAYER_REGEN_DISABLED fires before lockdown,
--     and FinishAll snaps every running animation to its end there.
--   * One shared driver frame runs OnUpdate only while something is animating
--     (Rule 12): runs, hover easing or ring decor. Hidden = off.
--
-- Settings: WiseDB.settings.motionTheme (global id, default M.DEFAULT),
-- WiseDB.settings.reduceMotion, group.motion (per group: nil = global,
-- "none" or a theme id). Nested rings without their own choice use their
-- parent ring's theme.
--
-- Loaded after MotionThemes.lua and before MotionDecor.lua and core/GUI.lua.

local addonName, Wise = ...

local M = Wise.Motion
local T = M.THEMES

local GetTime, InCombatLockdown, GetFramerate = GetTime, InCombatLockdown, GetFramerate
local rad, sin, cos, max, abs = math.rad, math.sin, math.cos, math.max, math.abs
local ipairs, pairs, wipe = ipairs, pairs, wipe

local LOW_FPS = 20 -- OPie's MIN_ANIMATION_FPS
local EMPTY = {}

local driver = CreateFrame("Frame")
driver:Hide()
local runs, hovering = {}, {}
M._decorActive = {}
local decorActive = M._decorActive

local function wake()
	driver:Show()
end
M._Wake = wake

---------------------------------------------------------------------------
-- Theme resolution
---------------------------------------------------------------------------
local function settings()
	return WiseDB and WiseDB.settings or EMPTY
end

function M:GetGlobalId()
	local id = settings().motionTheme
	if id == "none" or (id and T[id]) then
		return id
	end
	return M.DEFAULT
end

function M:ResolveId(frame, depth)
	if frame.isMotionPreview then
		return frame.motionPreviewId or M:GetGlobalId()
	end
	local groups = WiseDB and WiseDB.groups
	local group = groups and frame.groupName and groups[frame.groupName]
	local id = group and group.motion
	if id == nil and frame.parentInstanceId and (depth or 0) < 8 then
		local parent = Wise.frames and Wise.frames[frame.parentInstanceId]
		if parent and parent ~= frame then
			return M:ResolveId(parent, (depth or 0) + 1)
		end
	end
	if id == "none" or (id and T[id]) then
		return id
	end
	return M:GetGlobalId()
end

-- The theme that will actually play: nil for "none", Glass under Reduce
-- motion or below LOW_FPS (OPie turns its animation off there; a quick fade
-- still reads better than a pop).
function M:EffectiveTheme(id, isPreview)
	if id == "none" then
		return nil
	end
	local th = T[id] or T[M.DEFAULT]
	if not isPreview and (settings().reduceMotion or GetFramerate() < LOW_FPS) then
		return T[M.FALLBACK]
	end
	return th
end

local function frameTheme(frame)
	return M:EffectiveTheme(M:ResolveId(frame), frame.isMotionPreview)
end

---------------------------------------------------------------------------
-- Runs (ring open / close)
---------------------------------------------------------------------------
local function itemP(ph, i, n, tm)
	local k = 0
	if ph.ord == "cw" then
		k = i - 1
	elseif ph.ord == "ccw" then
		k = n - i
	end
	local p = (tm - (ph.del or 0) - (ph.st or 0) * k) / ph.dur
	return p < 0 and 0 or p > 1 and 1 or p
end

local function stepRun(run, now)
	local th = run.theme
	local closing = run.closing
	local ph = closing and th.close or th.open
	local tm = (now - run.t0) * 1000
	local P = tm / run.total
	if P > 1 then
		P = 1
	end
	local rs, ro = 1, 1
	if th.ring then
		rs, ro = th.ring(P, closing)
	end
	local alphaOnly = run.alphaOnly or (not run.insecure and InCombatLockdown())
	local n, list, item, circle = run.n, run.list, th.item, run.circle
	for i = 1, n do
		local btn = list[i]
		local ip = itemP(ph, i, n, tm)
		local r, a, s, o = item(ip, i, closing, n)
		if circle then
			o = o * ro
		else
			-- Lists, lines and boxes animate in place: nothing travels out of
			-- the anchor (a bottom-anchored list's centre is its anchor), and
			-- each button fades at its own slot in the theme's cascade.
			r, s = 1, 1
			o = o * (closing and (1 - ip) or ip)
		end
		o = o < 0 and 0 or o > 1 and 1 or o
		btn:SetAlpha((btn._mBaseA or 1) * o)
		if not alphaOnly then
			local tx, ty = btn.targetX or 0, btn.targetY or 0
			local x, y
			if circle and a ~= 0 then
				local ar = rad(a)
				local ca, sa = cos(ar), sin(ar)
				-- clockwise turn in WoW's y-up space
				x, y = (tx * ca + ty * sa) * r * rs, (ty * ca - tx * sa) * r * rs
			else
				x, y = tx * r * rs, ty * r * rs
			end
			local sc = s * rs
			if not circle then
				x, y, sc = tx, ty, 1
			end
			if sc < 0.01 then
				sc = 0.01
			end
			btn:SetScale(sc)
			btn:ClearAllPoints()
			-- SetPoint offsets are in the button's own (scaled) units
			btn:SetPoint("CENTER", x / sc, y / sc)
		end
	end
	if run.decor then
		M._DecorStep(run, P, tm, rs, ro)
	end
	return tm >= run.total
end

local function finishRun(run)
	local frame = run.frame
	runs[frame] = nil
	local cb = run.onComplete
	run.onComplete = nil
	-- A close hides the frame first, so the reset below happens out of sight.
	if cb then
		cb()
	end
	local canMove = not run.alphaOnly and (run.insecure or not InCombatLockdown())
	for i = 1, run.n do
		local btn = run.list[i]
		btn:SetAlpha(btn._mBaseA or 1)
		btn._mBaseA = nil
		if canMove then
			btn:SetScale(1)
			btn:ClearAllPoints()
			btn:SetPoint("CENTER", btn.targetX or 0, btn.targetY or 0)
		end
	end
	if run.decor then
		M._DecorFinish(run)
	end
	run.n = 0
	wipe(run.list)
end

local function start(frame, th, closing, onComplete)
	local run = frame._mRun
	if not run then
		run = { list = {} }
		frame._mRun = run
	end
	wipe(run.list)
	local n = 0
	for _, btn in ipairs(frame.buttons or EMPTY) do
		if btn:IsShown() then
			n = n + 1
			run.list[n] = btn
		end
	end
	if n == 0 then
		if onComplete then
			onComplete()
		end
		return false
	end
	local ph = closing and th.close or th.open
	run.frame, run.theme, run.closing, run.onComplete, run.n = frame, th, closing, onComplete, n
	run.insecure = frame.isMotionPreview
	run.alphaOnly = not run.insecure and InCombatLockdown()
	run.circle = (frame.effectiveDisplayType or "circle") == "circle"
	run.total = max(1, (ph.del or 0) + ph.dur + (ph.st or 0) * (n - 1))
	run.t0 = GetTime()
	for i = 1, n do
		local btn = run.list[i]
		btn._mBaseA = btn:GetAlpha()
	end
	run.decor = M._DecorStart and M._DecorStart(run) or nil
	runs[frame] = run
	if stepRun(run, run.t0) then
		finishRun(run)
	else
		wake()
	end
	return true
end

--- Stop any run on this frame and put its buttons back at their slots.
--- The run's onComplete is dropped.
function M:Stop(frame)
	local run = runs[frame]
	if run then
		run.onComplete = nil
		finishRun(run)
	end
end

function M:FinishAll()
	for _, run in pairs(runs) do
		finishRun(run)
	end
end

--- Open animation. Returns true if one is playing.
function M:PlayOpen(frame)
	M:Stop(frame)
	local th = frameTheme(frame)
	frame._mTheme = th or false
	if not th then
		if M._DecorHide then
			M._DecorHide(frame)
		end
		return false
	end
	return start(frame, th, false, nil)
end

--- Whether a hide of this frame should be delayed for a close animation.
function M:WillAnimateClose(frame)
	if InCombatLockdown() and not frame.isMotionPreview then
		return false
	end
	return frameTheme(frame) ~= nil
end

--- Close animation; onComplete runs when it ends (or at once if none plays).
function M:PlayClose(frame, onComplete)
	M:Stop(frame)
	local th = frameTheme(frame)
	if not th then
		if onComplete then
			onComplete()
		end
		return false
	end
	return start(frame, th, true, onComplete)
end

function M:IsPlaying(frame)
	return runs[frame] ~= nil
end

---------------------------------------------------------------------------
-- Hover (selection) easing on the icon, hotkey and count regions -- never the
-- secure button itself, so it works in combat (see HoverIndication.lua).
---------------------------------------------------------------------------
local function setIconScale(btn, v)
	if btn.icon then
		btn.icon:SetScale(v)
	end
	if btn.hotkey then
		btn.hotkey:SetScale(v)
	end
	if btn.count then
		btn.count:SetScale(v)
	end
end

local function stepHover(btn, dt)
	local sel = btn._mTh and btn._mTh.sel
	local target, cur = btn._mSelT or 1, btn._mSel or 1
	local v = btn._mSelV or 0
	if not sel then
		cur = target
	elseif sel.m == "lin" then
		local step = (sel.k or 10) * max(sel.sc or 0.05, 0.05) * dt
		local d = target - cur
		cur = abs(d) <= step and target or cur + (d > 0 and step or -step)
	elseif sel.m == "spring" then
		local acc = 380 * (target - cur) - 16 * v
		v = v + acc * dt
		cur = cur + v * dt
	else
		local f = dt * (sel.k or 16)
		cur = cur + (target - cur) * (f > 1 and 1 or f)
	end
	local done = abs(target - cur) < 0.002 and abs(v) < 0.02
	if done then
		cur, v = target, 0
	end
	btn._mSel, btn._mSelV = cur, v
	setIconScale(btn, cur)
	return done
end

--- Called by HoverIndication's ApplyHoverScale. scale > 1 means "hovered".
function M:HoverScale(btn, scale)
	local frame = btn:GetParent()
	local th = frame and frame._mTheme
	if th == nil and frame and (frame.groupName or frame.isMotionPreview) then
		th = frameTheme(frame)
	end
	if not th then
		hovering[btn] = nil
		btn._mSel, btn._mSelV = scale, 0
		setIconScale(btn, scale)
		return
	end
	local on = scale > 1
	local target = 1
	if on then
		target = (th.sel and th.sel.sc or 0) > 0 and 1 + th.sel.sc or scale
	end
	btn._mTh, btn._mSelT = th, target
	hovering[btn] = true
	wake()
	if M._DecorPoint then
		M._DecorPoint(frame, btn, on)
	end
end

---------------------------------------------------------------------------
-- Options window (insecure): an AnimationGroup per theme, open only. The
-- close stays instant: delaying it means re-showing the window inside its
-- own OnHide, which re-fires every OnShow/OnHide hook on it.
---------------------------------------------------------------------------
local function buildPanelAG(f, spec)
	local ag = f:CreateAnimationGroup()
	ag:SetToFinalAlpha(true)
	local a = ag:CreateAnimation("Alpha")
	a:SetFromAlpha(0)
	a:SetToAlpha(1)
	a:SetDuration(spec.dur)
	a:SetSmoothing("OUT")
	if spec.s0 then
		local s = ag:CreateAnimation("Scale")
		s:SetScaleFrom(spec.s0[1], spec.s0[2])
		s:SetScaleTo(1, 1)
		s:SetDuration(spec.dur)
		s:SetSmoothing(spec.sm or "OUT")
		if spec.origin then
			s:SetOrigin(spec.origin, 0, 0)
		end
	end
	return ag
end

function M:PlayPanel(f, id)
	f._mPanelAG = f._mPanelAG or {}
	for _, ag in pairs(f._mPanelAG) do
		ag:Stop()
	end
	local th
	if id then
		th = T[id]
	else
		th = M:EffectiveTheme(M:GetGlobalId())
	end
	if not th or not th.panel then
		f:SetAlpha(1)
		return
	end
	local ag = f._mPanelAG[th.id]
	if not ag then
		ag = buildPanelAG(f, th.panel)
		f._mPanelAG[th.id] = ag
	end
	ag:Play()
end

function M:AttachPanel(f)
	if f._mPanelHooked then
		return
	end
	f._mPanelHooked = true
	f:HookScript("OnShow", function(self)
		M:PlayPanel(self)
	end)
end

---------------------------------------------------------------------------
-- Driver
---------------------------------------------------------------------------
driver:SetScript("OnUpdate", function(self, elapsed)
	local now = GetTime()
	for _, run in pairs(runs) do
		if stepRun(run, now) then
			finishRun(run)
		end
	end
	local dt = elapsed > 0.05 and 0.05 or elapsed
	for btn in pairs(hovering) do
		if stepHover(btn, dt) then
			hovering[btn] = nil
		end
	end
	for d in pairs(decorActive) do
		if M._DecorTick(d, dt) then
			decorActive[d] = nil
		end
	end
	if next(runs) == nil and next(hovering) == nil and next(decorActive) == nil then
		self:Hide()
	end
end)

-- Fires before combat lockdown starts: the last moment buttons may move.
driver:RegisterEvent("PLAYER_REGEN_DISABLED")
driver:SetScript("OnEvent", function()
	M:FinishAll()
end)
