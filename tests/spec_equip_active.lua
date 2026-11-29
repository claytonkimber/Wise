-- wow-ui-sim tests: the Spec and Equipment Changer highlights its active slot.
--
-- A slot is active when every part it sets (spec, talent loadout, equipment
-- set) is in effect; parts it leaves unset are ignored. Two slots can share a
-- spec (one Guardian slot for M+, one for leveling), so the spec alone must not
-- light both: the loadout and the gear decide which one is active.

local function check(cond, msg)
    if not cond then
        error(msg, 2)
    end
end

-- Druid: Balance 102, Feral 103, Guardian 104, Restoration 105.
local DRUID = { 102, 103, 104, 105 }

-- Installs `slots` and a fake world, runs fn, restores everything even on
-- error. world = { spec = index, loadout = saved config ID or nil,
-- sets = { name = setID }, equipped = { name = true } }.
-- Only FIELDS of the C_* namespaces are patched; the sim will not let a test
-- replace the namespaces themselves.
local function withWorld(world, slots, fn)
    local S, CT, ES = C_SpecializationInfo, C_ClassTalents, C_EquipmentSet
    check(S and CT and ES, "sim lacks a C_* namespace this test patches")
    local saved = {
        slots = WiseDB.specEquipSlots,
        getSpec = S.GetSpecialization,
        specInfo = S.GetSpecializationInfo,
        lastSaved = CT.GetLastSelectedSavedConfigID,
        setID = ES.GetEquipmentSetID,
        setInfo = ES.GetEquipmentSetInfo,
    }

    WiseDB.specEquipSlots = slots
    S.GetSpecialization = function()
        return world.spec
    end
    S.GetSpecializationInfo = function(i)
        return DRUID[i]
    end
    -- Not `x and nil or f`: that always yields f.
    if world.noLoadoutAPI then
        CT.GetLastSelectedSavedConfigID = nil
    else
        CT.GetLastSelectedSavedConfigID = function(specID)
            if specID == DRUID[world.spec] then
                return world.loadout
            end
        end
    end
    ES.GetEquipmentSetID = function(name)
        return world.sets and world.sets[name]
    end
    ES.GetEquipmentSetInfo = function(setID)
        for name, id in pairs(world.sets or {}) do
            if id == setID then
                return name, 0, id, (world.equipped and world.equipped[name]) or false
            end
        end
    end

    local ok, err = pcall(fn)

    WiseDB.specEquipSlots = saved.slots
    S.GetSpecialization, S.GetSpecializationInfo = saved.getSpec, saved.specInfo
    CT.GetLastSelectedSavedConfigID = saved.lastSaved
    ES.GetEquipmentSetID, ES.GetEquipmentSetInfo = saved.setID, saved.setInfo
    if not ok then
        error(err, 0)
    end
end

-- The live setup this was built for: two Guardian slots, one Resto slot.
local function guardianSlots()
    return {
        { specIndex = 3, talentConfigID = 50550579, equipmentSetName = "Guardian", name = "Guardian M+" },
        { specIndex = 3, talentConfigID = 27440803, equipmentSetName = "naked", name = "Guardian naked" },
        { specIndex = 4, talentConfigID = 47473926, equipmentSetName = "Restoration", name = "Resto" },
    }
end
local SETS = { Guardian = 11, naked = 12, Restoration = 13 }

test("SpecEquip highlight: only the slot whose spec, loadout and gear all match", function()
    local world = { spec = 3, loadout = 50550579, sets = SETS, equipped = { Guardian = true } }
    withWorld(world, guardianSlots(), function()
        check(Wise:IsSpecEquipSlotActive(1) == true, "Guardian M+ slot should be active")
        check(Wise:IsSpecEquipSlotActive(2) == false, "Guardian naked shares the spec but not the loadout/gear")
        check(Wise:IsSpecEquipSlotActive(3) == false, "Resto slot is a different spec")
    end)
end)

test("SpecEquip highlight: right spec and loadout but gear not on is not active", function()
    local world = { spec = 3, loadout = 50550579, sets = SETS, equipped = {} }
    withWorld(world, guardianSlots(), function()
        check(Wise:IsSpecEquipSlotActive(1) == false, "gear set is not equipped")
    end)
end)

test("SpecEquip highlight: right spec and gear but another loadout is not active", function()
    local world = { spec = 3, loadout = 27440803, sets = SETS, equipped = { Guardian = true } }
    withWorld(world, guardianSlots(), function()
        check(Wise:IsSpecEquipSlotActive(1) == false, "loadout is the naked slot's, not this one's")
    end)
end)

test("SpecEquip highlight: unset parts are ignored", function()
    local slots = {
        { specIndex = 3 }, -- spec only
        { equipmentSetName = "Guardian" }, -- gear only
        { talentConfigID = 50550579 }, -- loadout only, current spec
    }
    local world = { spec = 3, loadout = 50550579, sets = SETS, equipped = { Guardian = true } }
    withWorld(world, slots, function()
        check(Wise:IsSpecEquipSlotActive(1) == true, "spec-only slot should be active in that spec")
        check(Wise:IsSpecEquipSlotActive(2) == true, "gear-only slot should be active with that gear on")
        check(Wise:IsSpecEquipSlotActive(3) == true, "loadout-only slot should be active with that loadout")
    end)
end)

test("SpecEquip highlight: empty, missing and other-class slots are never active", function()
    local _, playerClass = UnitClass("player")
    local otherClass = (playerClass == "DRUID") and "PRIEST" or "DRUID"
    local slots = {
        {}, -- sets nothing
        { specIndex = 3, class = otherClass },
        { specIndex = 3, class = playerClass },
    }
    withWorld({ spec = 3, sets = SETS }, slots, function()
        check(Wise:IsSpecEquipSlotActive(1) == false, "a slot that sets nothing is never active")
        check(Wise:IsSpecEquipSlotActive(9) == false, "a missing slot index is not active")
        check(Wise:IsSpecEquipSlotActive(2) == false, "another class's slot is never active")
        check(Wise:IsSpecEquipSlotActive(3) == true, "this class's slot should be active")
    end)
end)

test("SpecEquip highlight: a loadout that cannot be confirmed is not claimed", function()
    local world = { spec = 3, loadout = 50550579, sets = SETS, equipped = { Guardian = true }, noLoadoutAPI = true }
    withWorld(world, guardianSlots(), function()
        check(Wise:IsSpecEquipSlotActive(1) == false, "no loadout API: must not guess the slot is active")
    end)
end)

-- End to end through UpdateButtonState: the highlight follows a loadout and
-- gear swap between the two Guardian slots.
test("SpecEquip highlight: UpdateButtonState follows a swap between same-spec slots", function()
    local function fakeButton(value)
        local btn = {
            activeHighlight = {
                SetShown = function(self, v)
                    self.shown = v
                end,
            },
        }
        Wise.buttonMeta[btn] = { actionType = "misc", actionValue = value }
        return btn
    end
    local m, n = fakeButton("spec_equip_1"), fakeButton("spec_equip_2")

    local ok, err = pcall(function()
        local world = { spec = 3, loadout = 50550579, sets = SETS, equipped = { Guardian = true } }
        withWorld(world, guardianSlots(), function()
            Wise:UpdateButtonState(m)
            Wise:UpdateButtonState(n)
            check(m.activeHighlight.shown == true, "M+ slot should be lit")
            check(n.activeHighlight.shown == false, "naked slot should not be lit")

            world.loadout, world.equipped = 27440803, { naked = true }
            Wise:UpdateButtonState(m)
            Wise:UpdateButtonState(n)
            check(m.activeHighlight.shown == false, "M+ highlight should clear after the swap")
            check(n.activeHighlight.shown == true, "naked slot should be lit after the swap")
        end)
    end)

    Wise.buttonMeta[m], Wise.buttonMeta[n] = nil, nil
    if not ok then
        error(err, 0)
    end
end)
