-- core/effects/MotionThemes.lua
--
-- The motion themes: how rings open, close and show selection, and how the
-- options window opens. Pure data plus small curve functions; the driver that
-- plays them is core/effects/Motion.lua.
--
-- Each theme ports one card of the design gallery (_dev_/design/
-- wise-motion-themes.html) with the same timings and curves, so the gallery
-- is the visual reference for this file. Change both together.
--
-- Shape of a theme:
--   open / close   phase timing in ms: dur (per button), st (stagger between
--                  buttons), ord ("cw", "ccw" or nil = all together), del
--                  (delay before the first button).
--   item(p, i, closing, n) -> r, a, s, o
--                  per-button state at progress p (0..1) of its own phase:
--                  r = radius factor (1 = its slot), a = extra angle in
--                  degrees clockwise round the ring centre, s = scale,
--                  o = alpha. Must allocate nothing (it runs every frame).
--   ring(P, closing) -> s, o   optional whole-ring scale and alpha at phase
--                  progress P.
--   hub, rune, pulse, draw, wave   ring decor switches (Motion.lua draws them).
--   sel            selection: t = "glow" | "lift" | "pointer" | "wedge" |
--                  "beam", sc = extra icon scale on hover (0 = Wise's default
--                  5%), m = "exp" | "lin" | "spring", k = speed.
--   panel          options window open: dur (s), s0 = start scale {x, y},
--                  origin = scale origin point, sm = WoW smoothing.
--
-- Loaded before Motion.lua.

local addonName, Wise = ...

local M = Wise.Motion or {}
Wise.Motion = M

local exp, cos = math.exp, math.cos

local function oc(t)
	return 1 - (1 - t) ^ 3
end
local function oq(t)
	return 1 - (1 - t) ^ 4
end
local function ic(t)
	return t * t * t
end
local function ob(t)
	local c = 1.70158
	return 1 + (c + 1) * (t - 1) ^ 3 + c * (t - 1) ^ 2
end
local function ib(t)
	local c = 1.70158
	return (c + 1) * t * t * t - c * t * t
end
local function sp(t)
	if t >= 1 then
		return 1
	end
	return 1 - exp(-6.5 * t) * cos(13 * t)
end
local function upTo1(x)
	return x > 1 and 1 or x
end
-- OPie's zoom curve (RingView.lua OnUpdate_ZoomIn): r is time remaining, 1 -> 0.
local function opie(r, k)
	return 1 + k * 0.375 * r / (1.375 - r)
end

M.Ease = { oc = oc, ic = ic, ioc = function(t)
	if t < 0.5 then
		return 4 * t * t * t
	end
	return 1 - ((-2 * t + 2) ^ 3) / 2
end }

local T = {}

T.slide = {
	name = "Slide",
	desc = "Wise's original: buttons travel straight out from the centre. No fade.",
	hue = { 0.79, 0.83, 0.81 },
	open = { dur = 150, st = 0 },
	close = { dur = 150, st = 0 },
	item = function(p, i, closing)
		if closing then
			return 1 - oc(p), 0, 1, 1
		end
		return oc(p), 0, 1, 1
	end,
	sel = { t = "glow", sc = 0, m = "exp", k = 22 },
}

T.zoom = {
	name = "Zoom",
	desc = "From OPie. The ring drops in from oversize and lands softly; closing spins the buttons away as the ring grows and fades. A pointer follows your aim.",
	hue = { 0.50, 0.85, 1.0 },
	open = { dur = 250, st = 0 },
	close = { dur = 250, st = 0 },
	item = function(p, i, closing)
		if closing then
			return 1, -60 * p, 1, 1
		end
		return 1, 0, 1, 1
	end,
	ring = function(P, closing)
		if closing then
			return 1 + 0.6 * P, 1 - P
		end
		local r = 1 - P
		return opie(r, 0.8), r > 0.4 and 1 - (r - 0.4) / 0.6 or 1
	end,
	hub = true,
	sel = { t = "pointer", sc = 0.10, m = "lin", k = 10 },
	panel = { dur = 0.25, s0 = { 1.25, 1.25 }, sm = "OUT" },
}

T.halo = {
	name = "Halo",
	desc = "From ConsolePort. A quick fade and scale-up over a slowly turning rune circle; a soft wedge slides to whatever you point at.",
	hue = { 0.61, 0.89, 0.76 },
	open = { dur = 180, st = 0 },
	close = { dur = 120, st = 0 },
	item = function()
		return 1, 0, 1, 1
	end,
	ring = function(P, closing)
		if closing then
			return 1 - 0.08 * P, 1 - P
		end
		local e = oc(P)
		return 0.86 + 0.14 * e, e
	end,
	hub = true,
	rune = true,
	pulse = true,
	sel = { t = "wedge", sc = 0.15, m = "exp", k = 18 },
	panel = { dur = 0.18, s0 = { 0.96, 0.96 }, sm = "OUT" },
}

T.bloom = {
	name = "Bloom",
	desc = "Buttons pop out one after another, clockwise, with a small overshoot. Closing runs the other way.",
	hue = { 1.0, 0.70, 0.42 },
	open = { dur = 260, st = 28, ord = "cw" },
	close = { dur = 150, st = 18, ord = "ccw" },
	item = function(p, i, closing)
		if closing then
			local e = ic(p)
			return 1 - 0.4 * e, 0, 1 - 0.5 * e, 1 - p
		end
		return 0.35 + 0.65 * oc(p), 0, ob(p), upTo1(p * 3)
	end,
	hub = true,
	sel = { t = "lift", sc = 0.18, m = "exp", k = 14 },
	panel = { dur = 0.26, s0 = { 0.9, 0.9 }, sm = "OUT" },
}

T.spiral = {
	name = "Spiral",
	desc = "Buttons swirl into place along a curved path as they grow.",
	hue = { 0.84, 0.65, 1.0 },
	open = { dur = 340, st = 0 },
	close = { dur = 220, st = 0 },
	item = function(p, i, closing)
		if closing then
			local e = ic(p)
			return 1 - 0.8 * e, 70 * e, 1 - 0.4 * p, 1 - p
		end
		local e = oq(p)
		return e, -110 * (1 - e), 0.5 + 0.5 * e, upTo1(p * 2)
	end,
	hub = true,
	sel = { t = "glow", sc = 0.12, m = "exp", k = 16 },
	panel = { dur = 0.28, s0 = { 0.92, 0.92 }, sm = "OUT" },
}

T.ripple = {
	name = "Ripple",
	desc = "A shockwave rings out from the centre and the buttons pop in as it passes.",
	hue = { 0.44, 0.88, 0.91 },
	open = { dur = 200, st = 12, del = 140, ord = "cw" },
	close = { dur = 160, st = 0 },
	item = function(p, i, closing)
		if closing then
			return 1 - 0.3 * p, 0, 1 - 0.6 * p, 1 - p
		end
		return 1, 0, ob(p), upTo1(p * 2)
	end,
	hub = true,
	wave = true,
	sel = { t = "glow", sc = 0.10, m = "exp", k = 14 },
	panel = { dur = 0.32, s0 = { 0.6, 0.6 }, origin = "TOPLEFT", sm = "OUT" },
}

T.glass = {
	name = "Glass",
	desc = "Barely there: a fast fade with a hint of scale. Also what Reduce motion and low frame rates fall back to.",
	hue = { 0.91, 0.95, 1.0 },
	open = { dur = 120, st = 0 },
	close = { dur = 80, st = 0 },
	item = function(p, i, closing)
		if closing then
			return 1, 0, 1, 1 - p
		end
		local e = oc(p)
		return 0.96 + 0.04 * e, 0, 0.94 + 0.06 * e, e
	end,
	sel = { t = "glow", sc = 0.06, m = "exp", k = 20 },
	panel = { dur = 0.14, s0 = { 0.98, 0.98 }, sm = "OUT" },
}

T.sigil = {
	name = "Sigil",
	desc = "A circle is drawn round the ring and each button lights up as the line reaches it. A beam from the centre points at your choice.",
	hue = { 0.71, 0.55, 1.0 },
	open = { dur = 200, st = 40, del = 60, ord = "cw" },
	close = { dur = 220, st = 0 },
	item = function(p, i, closing)
		if closing then
			return 1, 0, 1 + 0.15 * p, 1 - p
		end
		local e = oc(p)
		return 1, 0, 1.25 - 0.25 * e, e
	end,
	hub = true,
	rune = true,
	draw = true,
	sel = { t = "beam", sc = 0.12, m = "exp", k = 16 },
	panel = { dur = 0.30, s0 = { 0.02, 1 }, sm = "IN_OUT" },
}

T.spring = {
	name = "Spring",
	desc = "Buttons are flung out and wobble into place; the selected button bounces.",
	hue = { 0.55, 0.94, 0.54 },
	open = { dur = 520, st = 10, ord = "cw" },
	close = { dur = 170, st = 0 },
	item = function(p, i, closing)
		if closing then
			return 1 - ib(p), 0, 1 - 0.3 * p, 1 - ic(p)
		end
		local e = sp(p)
		return e, 0, 0.6 + 0.4 * e, upTo1(p * 4)
	end,
	hub = true,
	sel = { t = "lift", sc = 0.20, m = "spring" },
	panel = { dur = 0.32, s0 = { 0.94, 0.94 }, sm = "OUT" },
}

T.fan = {
	name = "Fan",
	desc = "Buttons unfold clockwise from the first slot like a hand of cards, then fold back up.",
	hue = { 1.0, 0.56, 0.56 },
	open = { dur = 320, st = 0 },
	close = { dur = 200, st = 0 },
	item = function(p, i, closing, n)
		local step = 360 / (n > 0 and n or 1)
		if closing then
			local e = ic(p)
			return 1 - 0.15 * e, -(i - 1) * step * e, 1 - 0.2 * e, 1 - e
		end
		local e = oc(p)
		return 0.85 + 0.15 * e, -(i - 1) * step * (1 - e), 0.8 + 0.2 * e, upTo1(p * 4)
	end,
	hub = true,
	sel = { t = "wedge", sc = 0.14, m = "exp", k = 16 },
	panel = { dur = 0.26, s0 = { 1, 0.02 }, origin = "TOP", sm = "OUT" },
}

for id, th in pairs(T) do
	th.id = id
end

M.THEMES = T
-- Picker order. "none" is not a theme table: it means "no animation".
M.ORDER = { "none", "slide", "zoom", "halo", "bloom", "spiral", "ripple", "glass", "sigil", "spring", "fan" }
M.DEFAULT = "slide"
M.FALLBACK = "glass"
