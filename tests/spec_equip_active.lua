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
    -- world.counts[name] = { items, worn, inBags, lost } adds the counts the
    -- client returns after isEquipped; without it they are nil.
    ES.GetEquipmentSetInfo = function(setID)
        for name, id in pairs(world.sets or {}) do
            if id == setID then
                local c = world.counts and world.counts[name]
                if c then
                    return name, 0, id, (world.equipped and world.equipped[name]) or false, c[1], c[2], c[3], c[4], 0
                end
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

-- Measured on Wisecraic 2026-11-29: every set had one item the client could
-- not find, so isEquipped was false for all of them and no slot was ever lit.
-- Counts are { items, worn, inBags, lost }.
local WISECRAIC_IN_RESTO = {
    Restoration = { 17, 16, 0, 1 },
    Guardian = { 17, 12, 4, 1 },
    naked = { 1, 0, 0, 1 },
}

test("SpecEquip highlight: a set with a lost item still counts when the rest is worn", function()
    local slots = {
        { specIndex = 3, talentConfigID = 50550579, equipmentSetName = "Guardian" },
        { specIndex = 3, talentConfigID = 27440803, equipmentSetName = "naked" },
        { specIndex = 4, talentConfigID = 47473926, equipmentSetName = "Restoration" },
        { specIndex = 4, talentConfigID = 57702124, equipmentSetName = "Restoration" },
    }
    local world = { spec = 4, loadout = 57702124, sets = SETS, equipped = {}, counts = WISECRAIC_IN_RESTO }
    withWorld(world, slots, function()
        check(Wise:IsSpecEquipSlotActive(4) == true, "Resto / Icy Veins Raid should be active with 16 of 17 worn and 1 lost")
        check(Wise:IsSpecEquipSlotActive(3) == false, "the other Resto loadout must not be active")
        check(Wise:IsSpecEquipSlotActive(1) == false, "Guardian is another spec")
    end)
    -- In Guardian with method M+, Guardian gear on (the 4 bag items moved on),
    -- Resto pieces now in the bags.
    world.spec, world.loadout = 3, 50550579
    world.counts = { Guardian = { 17, 16, 0, 1 }, Restoration = { 17, 12, 4, 1 }, naked = { 1, 0, 0, 1 } }
    withWorld(world, slots, function()
        check(Wise:IsSpecEquipSlotActive(1) == true, "Guardian / method M+ should be active")
        check(Wise:IsSpecEquipSlotActive(2) == false, "Elune loadout is not selected")
    end)
    -- Guardian set items still in the bags: not on.
    world.counts.Guardian = { 17, 12, 4, 1 }
    withWorld(world, slots, function()
        check(Wise:IsSpecEquipSlotActive(1) == false, "a set with items in the bags is not on")
    end)
end)

test("SpecEquip highlight: set worn rule edge cases", function()
    local worn = Wise.IsSpecEquipSetWorn
    check(worn(true) == true, "isEquipped true is always on")
    check(worn(false, 1, 0, 0, 1) == true, "a set whose items are all lost does not block")
    check(worn(false, 17, 0, 0, 0) == false, "nothing worn and nothing lost is not on")
    check(worn(false) == false, "without counts only isEquipped decides")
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

-- C_ClassTalents.LoadConfig does not record the selected loadout; Blizzard's
-- talent frame does that itself. A Wise switch must record it, or
-- GetLastSelectedSavedConfigID keeps naming the loadout last picked in that
-- frame and the wrong slot (or none) is lit.
local function withLoadoutCalls(loadResult, fn)
    local CT = C_ClassTalents
    local saved = { load = CT.LoadConfig, update = CT.UpdateLastSelectedSavedConfigID }
    local calls = { loads = {}, records = {} }
    CT.LoadConfig = function(configID, autoApply)
        table.insert(calls.loads, { configID, autoApply })
        return loadResult
    end
    CT.UpdateLastSelectedSavedConfigID = function(specID, configID)
        table.insert(calls.records, { specID, configID })
    end
    local ok, err = pcall(fn, calls)
    CT.LoadConfig, CT.UpdateLastSelectedSavedConfigID = saved.load, saved.update
    if not ok then
        error(err, 0)
    end
end

local LCR = (Enum and Enum.LoadConfigResult) or { Error = 0, NoChangesNecessary = 1, LoadInProgress = 2 }

test("SpecEquip loadout: a Wise load records the loadout for the current spec", function()
    for _, result in ipairs({ LCR.LoadInProgress, LCR.NoChangesNecessary }) do
        withWorld({ spec = 3, sets = SETS }, guardianSlots(), function()
            withLoadoutCalls(result, function(calls)
                check(Wise:LoadSpecEquipLoadout(50550579) == true, "load should report success")
                check(#calls.loads == 1 and calls.loads[1][1] == 50550579, "LoadConfig not called with the loadout")
                check(calls.loads[1][2] == true, "LoadConfig must auto-apply")
                check(#calls.records == 1, "loadout was not recorded as selected (result " .. tostring(result) .. ")")
                check(calls.records[1][1] == 104 and calls.records[1][2] == 50550579, "recorded for the wrong spec or loadout")
            end)
        end)
    end
end)

test("SpecEquip loadout: a failed load records nothing", function()
    withWorld({ spec = 3, sets = SETS }, guardianSlots(), function()
        withLoadoutCalls(LCR.Error, function(calls)
            check(Wise:LoadSpecEquipLoadout(50550579) == false, "a failed load must report failure")
            check(#calls.records == 0, "a failed load must not be recorded as selected")
        end)
    end)
end)

test("SpecEquip loadout: pressing a same-spec slot loads and records its loadout", function()
    withWorld({ spec = 3, sets = SETS }, { { specIndex = 3, talentConfigID = 27440803 } }, function()
        withLoadoutCalls(LCR.LoadInProgress, function(calls)
            Wise:ExecuteSpecEquip(1)
            check(#calls.loads == 1 and calls.loads[1][1] == 27440803, "the slot's loadout was not loaded")
            check(#calls.records == 1 and calls.records[1][2] == 27440803, "the slot's loadout was not recorded")
        end)
    end)
end)

-- The slot in effect gets a green tick on top of the faint square, which was
-- easy to miss beside the hover glow. Only spec and spec-equip slots get it.
test("SpecEquip highlight: the active slot gets a tick, others and non-choice slots do not", function()
    local function realButton(value)
        local btn = CreateFrame("Button", nil, UIParent)
        btn:SetSize(30, 30)
        btn.icon = btn:CreateTexture(nil, "ARTWORK")
        btn.icon:SetAllPoints()
        btn.activeHighlight = btn:CreateTexture(nil, "OVERLAY")
        Wise.buttonMeta[btn] = { actionType = "misc", actionValue = value }
        return btn
    end
    local m, n, other = realButton("spec_equip_1"), realButton("spec_equip_2"), realButton("custom_macro")

    local ok, err = pcall(function()
        local world = { spec = 3, loadout = 50550579, sets = SETS, equipped = { Guardian = true } }
        withWorld(world, guardianSlots(), function()
            for _, b in ipairs({ m, n, other }) do
                Wise:UpdateButtonState(b)
            end
            check(m.activeTick and m.activeTick:IsShown(), "active slot has no visible tick")
            check(not (n.activeTick and n.activeTick:IsShown()), "inactive slot shows a tick")
            check(other.activeTick == nil, "a non-choice slot got a tick")

            world.loadout, world.equipped = 27440803, { naked = true }
            Wise:UpdateButtonState(m)
            Wise:UpdateButtonState(n)
            check(not m.activeTick:IsShown(), "tick stayed on the old slot after the swap")
            check(n.activeTick and n.activeTick:IsShown(), "tick did not move to the new slot")
        end)
    end)

    for _, b in ipairs({ m, n, other }) do
        Wise.buttonMeta[b] = nil
        b:Hide()
    end
    if not ok then
        error(err, 0)
    end
end)
