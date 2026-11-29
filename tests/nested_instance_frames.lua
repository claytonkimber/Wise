-- wow-ui-sim tests: a nested child interface ("jump" mode) keeps ONE frame per
-- instance across the per-event update passes and parent rebuilds.
--
-- Regression (found 2026-11-29 chasing steadily rising Wise memory):
-- UpdateAllCooldowns/Charges/Usability/States dropped every Wise.frames key that
-- was not a group name. A nested child is keyed by its instance id
-- ("Parent_1_Child"), so the first cooldown or aura pass dropped it and the
-- parent's next rebuild built a whole new child frame tree. WoW never frees
-- frames, so every parent rebuild leaked one tree, and WiseAddonStateDriver's
-- frameCount (which the secure UpdateAll snippet loops over) grew with it.

local PARENT, CHILD = "NestLeakParent", "NestLeakChild"

local function check(cond, msg)
	if not cond then
		error(msg, 2)
	end
end

local function instanceKey()
	local pattern = "^" .. PARENT .. "_%d+_" .. CHILD .. "$"
	for key in pairs(Wise.frames) do
		if type(key) == "string" and key:find(pattern) then
			return key
		end
	end
end

local function runPasses()
	Wise:UpdateAllCooldowns()
	Wise:UpdateAllCharges()
	Wise:UpdateAllUsability()
	Wise:UpdateAllStates()
end

local function teardown()
	if WiseDB.groups[PARENT] then
		Wise:DeleteGroup(PARENT)
	end
	if WiseDB.groups[CHILD] then
		Wise:DeleteGroup(CHILD)
	end
	-- Both groups are gone, so the passes prune the leftover instance frame.
	runPasses()
end

-- Build Parent (slot 1 = interface slot pointing at Child, default jump mode),
-- run `body`, and always tear down, even when an assertion fails.
local function withNestedGroups(body)
	Wise:CreateGroup(CHILD, "circle")
	WiseDB.groups[CHILD].actions = { [1] = { { type = "spell", value = 1 } } }
	Wise:CreateGroup(PARENT, "line")
	WiseDB.groups[PARENT].actions = { [1] = { { type = "interface", value = CHILD } } }
	Wise:UpdateGroupDisplay(PARENT)

	local ok, err = pcall(body)
	teardown()
	if not ok then
		error(err, 0)
	end
end

test("NestedInstance: the update passes keep a nested child's frame", function()
	withNestedGroups(function()
		local key = instanceKey()
		check(key, "the parent rebuild should register a nested child instance frame")
		local child = Wise.frames[key]

		runPasses()

		check(Wise.frames[key] == child, "an update pass dropped the nested child (" .. key .. ")")
	end)
end)

test("NestedInstance: parent rebuilds reuse the child frame instead of making new ones", function()
	withNestedGroups(function()
		local key = instanceKey()
		check(key, "no nested child instance frame registered")
		local child = Wise.frames[key]
		local driverCount = WiseAddonStateDriver:GetAttribute("frameCount")

		for _ = 1, 3 do
			runPasses()
			Wise:UpdateGroupDisplay(PARENT)
		end

		check(Wise.frames[key] == child, "a parent rebuild replaced the nested child frame")
		local after = WiseAddonStateDriver:GetAttribute("frameCount")
		check(after == driverCount, "group frames were created: driver frameCount " .. tostring(driverCount) .. " -> " .. tostring(after))
	end)
end)

test("NestedInstance: deleting the child group still prunes its instance frame", function()
	local key
	withNestedGroups(function()
		key = instanceKey()
		check(key, "no nested child instance frame registered")
		Wise:DeleteGroup(CHILD)
		runPasses()
		check(Wise.frames[key] == nil, "the instance frame of a deleted group was kept")
	end)
	check(Wise.frames[key] == nil, "teardown left the instance frame registered")
end)
