-- wow-ui-sim tests: a circle interface keeps a gap between neighbouring icons,
-- growing its radius when it has too many buttons for the configured one.
--
-- Regression (2026-12-17): the "One Button" ring (13 slots, OPie OneRing port)
-- drew its icons overlapping. A circle took group.circleRadius, or iconSize * 2
-- when unset, whatever its button count; at 13 buttons that radius puts
-- neighbouring centres less than one icon apart. core/layout/CircleRadius.lua
-- now raises the radius so neighbours keep Wise.Layout.CircleMinGap(iconSize).

local NAME = "CircleGapTest"

local function check(cond, msg)
	if not cond then
		error(msg, 2)
	end
end

-- Smallest edge-to-edge gap between neighbouring buttons of a laid-out circle.
local function smallestGap(frame, count, iconSize)
	local smallest = math.huge
	for i = 1, count do
		local a = frame.buttons[i]
		local b = frame.buttons[(i % count) + 1]
		local dx, dy = a.targetX - b.targetX, a.targetY - b.targetY
		local gap = math.sqrt(dx * dx + dy * dy) - iconSize
		if gap < smallest then
			smallest = gap
		end
	end
	return smallest
end

-- Build a static circle of `count` always-known macro slots, run `body`,
-- and always delete the group, even when an assertion fails.
local function withCircle(count, radius, body)
	Wise:CreateGroup(NAME, "circle")
	local g = WiseDB.groups[NAME]
	g.dynamic = false
	g.iconSize = 30
	g.circleRadius = radius
	g.actions = {}
	for i = 1, count do
		g.actions[i] = { { type = "macro", value = "/say " .. i, name = "S" .. i, icon = 134400 } }
	end
	Wise:UpdateGroupDisplay(NAME)
	local ok, err = pcall(body, Wise.frames[NAME])
	Wise:DeleteGroup(NAME)
	if not ok then
		error(err, 0)
	end
end

test("CircleRadius: a crowded ring grows past the configured radius", function()
	local L = Wise.Layout
	local gap = L.CircleMinGap(30)
	-- 2026-12-20: the user asked for 50% more room than the first fix's
	-- 1.25-icon centre spacing, so neighbours sit at least 1.875 icons apart.
	check(30 + gap >= 1.5 * 37.5 - 0.01, ("centre spacing %.1f px, want at least 56.25"):format(30 + gap))
	-- 13 icons of 30 px at the old default (60) overlap: chord ~28.7 px.
	local r = L.CircleRadius(nil, 30, 13)
	local chord = 2 * r * math.sin(math.pi / 13)
	check(chord - 30 >= gap - 0.01, ("13 icons at radius %d leave %.1f px, want %.1f"):format(r, chord - 30, gap))
end)

test("CircleRadius: a roomy ring keeps the radius it was given", function()
	local L = Wise.Layout
	-- No saved radius: three icons out (was two before 2026-12-20).
	assertEquals(90, L.CircleRadius(nil, 30, 4))
	assertEquals(150, L.CircleRadius(150, 30, 13))
	assertEquals(40, L.CircleRadius(40, 30, 1))
end)

test("CircleRadius: a 13-slot ring is laid out with a gap between icons", function()
	withCircle(13, nil, function(frame)
		check(frame, "the circle frame should exist")
		local gap = smallestGap(frame, 13, 30)
		local want = Wise.Layout.CircleMinGap(30)
		check(gap >= want - 0.5, ("smallest gap %.1f px, want at least %.1f"):format(gap, want))
		check(frame._wiseCircleRadius > 90, "the radius should have grown past the 90 px default")
	end)
end)

test("CircleRadius: a saved radius too small for the slot count is overridden", function()
	withCircle(16, 40, function(frame)
		local gap = smallestGap(frame, 16, 30)
		check(gap >= Wise.Layout.CircleMinGap(30) - 0.5, ("saved radius 40 still crowds 16 icons: gap %.1f"):format(gap))
	end)
end)
