-- core/layout/CircleRadius.lua
--
-- How far from the centre a circle interface places its buttons.
--
-- A circle used to take its radius straight from group.circleRadius, or
-- iconSize * 2 when unset, with no regard for how many buttons share the ring.
-- The distance between neighbouring button centres (the chord) is
-- 2 * r * sin(pi / n), so at the default radius the chord drops below one icon
-- width at 13 buttons and the icons overlap. The settings slider had a minimum,
-- but it was the radius at which icons exactly TOUCH, and the layout never
-- applied it, so a saved radius or the default could still crowd a ring.
--
-- The rule now: every circle keeps at least MinGap(iconSize) pixels of empty
-- space between neighbouring icons. If the configured (or default) radius is
-- smaller than that needs, the ring grows; a larger radius is left alone.
-- Everything that needs a circle's radius goes through CircleRadius, so the
-- layout, nested-child positioning and the settings slider agree:
--   core/GUI.lua               circle branch of ApplyLayout
--   modules/nesting/Position.lua  pushes a nested circle's centre out by its radius
--   modules/Properties.lua     the Radius slider's minimum
--
-- Loaded before core/GUI.lua; the functions are read off Wise.Layout at call
-- time, so load order only matters for that one file.

local addonName, Wise = ...

local math = math

local L = Wise.Layout or {}
Wise.Layout = L

-- Empty space between neighbouring icon edges: 7/8 of an icon, never less
-- than 9 px (small icons still need a visible gap). Neighbouring centres are
-- then 1.875 icons apart. This was a quarter icon (1.25 icons centre to
-- centre) until 2026-12-20; the user found that cramped and asked for 50% more.
L.CIRCLE_GAP_FRACTION = 0.875
L.CIRCLE_GAP_MIN_PX = 9

-- Radius of a ring with no saved radius, before any growth: three icons
-- (was two until 2026-12-20, raised with the gap).
L.CIRCLE_DEFAULT_RADIUS_ICONS = 3

function L.CircleMinGap(iconSize)
	return math.max(L.CIRCLE_GAP_MIN_PX, (iconSize or 30) * L.CIRCLE_GAP_FRACTION)
end

function L.CircleDefaultRadius(iconSize)
	return (iconSize or 30) * L.CIRCLE_DEFAULT_RADIUS_ICONS
end

-- Smallest radius that keeps MinGap between neighbours for `count` buttons.
-- One button (or none) sits wherever the radius puts it, so there is no minimum.
function L.CircleMinRadius(iconSize, count)
	iconSize = iconSize or 30
	if not count or count < 2 then
		return 0
	end
	local chord = iconSize + L.CircleMinGap(iconSize)
	return math.ceil(chord / (2 * math.sin(math.pi / count)))
end

-- The radius to actually use: the configured one (or CircleDefaultRadius),
-- raised to the minimum when the ring would otherwise be crowded.
function L.CircleRadius(configured, iconSize, count)
	iconSize = iconSize or 30
	local r = configured or L.CircleDefaultRadius(iconSize)
	local minR = L.CircleMinRadius(iconSize, count)
	if r < minR then
		r = minR
	end
	return r
end
