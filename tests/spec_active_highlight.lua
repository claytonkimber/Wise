-- wow-ui-sim tests: the Specs interface highlights the active spec.
--
-- The Specs wiser interface used to leave the active spec out, so the player
-- had to work out which spec they were in from the one that was missing. It now
-- lists every spec and UpdateButtonState lights the active one with
-- btn.activeHighlight, as Forms does for the current form.
--
-- "spec_<n>" values come in two forms: n <= 10 is a spec INDEX (the Specs
-- interface), larger n is a spec ID ("Activate <spec>" in the misc picker).

-- Patches fields on the real C_SpecializationInfo (the namespace itself cannot
-- be replaced in the sim) and restores them even if fn errors.
local function withSpec(currentIndex, specIDByIndex, fn)
    local S = C_SpecializationInfo
    local realGet, realInfo = S.GetSpecialization, S.GetSpecializationInfo
    S.GetSpecialization = function()
        return currentIndex
    end
    S.GetSpecializationInfo = function(i)
        return specIDByIndex[i]
    end

    local ok, err = pcall(fn)

    S.GetSpecialization, S.GetSpecializationInfo = realGet, realInfo
    if not ok then
        error(err, 0)
    end
end

-- Druid: Balance 102, Feral 103, Guardian 104, Restoration 105.
local DRUID = { 102, 103, 104, 105 }

local function check(cond, msg)
    if not cond then
        error(msg, 2)
    end
end

test("Specs highlight: a spec index matches only the active spec", function()
    withSpec(3, DRUID, function()
        check(Wise:IsSpecActionActive(3) == true, "index 3 should be active in spec 3")
        check(Wise:IsSpecActionActive(1) == false, "index 1 should not be active in spec 3")
        check(Wise:IsSpecActionActive("3") == true, "a string index from the value pattern should work")
    end)
end)

test("Specs highlight: a spec ID matches only the active spec", function()
    withSpec(3, DRUID, function()
        check(Wise:IsSpecActionActive(104) == true, "spec ID 104 (Guardian) should be active in spec 3")
        check(Wise:IsSpecActionActive(105) == false, "spec ID 105 should not be active in spec 3")
    end)
end)

test("Specs highlight: no spec (low level) highlights nothing", function()
    withSpec(nil, DRUID, function()
        check(Wise:IsSpecActionActive(1) == false, "nil spec must not highlight index 1")
    end)
    withSpec(0, DRUID, function()
        check(Wise:IsSpecActionActive(1) == false, "spec 0 must not highlight index 1")
    end)
end)

-- End to end through UpdateButtonState: the highlight follows a spec change,
-- and a Spec and Equipment Changer slot ("spec_equip_<n>") is not mistaken for
-- a spec button.
test("Specs highlight: UpdateButtonState lights the active spec button", function()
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

    local guardian = fakeButton("spec_3")
    local resto = fakeButton("spec_4")
    local seSlot = fakeButton("spec_equip_3")
    -- No Spec and Equipment Changer slots, so spec_equip_3 can only light up by
    -- being misread as spec 3 (its own highlight is tested in spec_equip_active).
    local savedSlots = WiseDB.specEquipSlots
    WiseDB.specEquipSlots = {}

    local ok, err = pcall(function()
        withSpec(3, DRUID, function()
            Wise:UpdateButtonState(guardian)
            Wise:UpdateButtonState(resto)
            Wise:UpdateButtonState(seSlot)
        end)
        check(guardian.activeHighlight.shown == true, "Guardian button should be highlighted in spec 3")
        check(resto.activeHighlight.shown == false, "Resto button should not be highlighted in spec 3")
        check(seSlot.activeHighlight.shown == false, "spec_equip_3 must not read as spec 3")

        withSpec(4, DRUID, function()
            Wise:UpdateButtonState(guardian)
            Wise:UpdateButtonState(resto)
        end)
        check(guardian.activeHighlight.shown == false, "Guardian highlight should clear after switching to spec 4")
        check(resto.activeHighlight.shown == true, "Resto button should be highlighted in spec 4")
    end)

    WiseDB.specEquipSlots = savedSlots
    Wise.buttonMeta[guardian] = nil
    Wise.buttonMeta[resto] = nil
    Wise.buttonMeta[seSlot] = nil
    if not ok then
        error(err, 0)
    end
end)
