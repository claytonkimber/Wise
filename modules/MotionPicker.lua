-- modules/MotionPicker.lua
--
-- Settings UI for the motion themes (core/effects/Motion*.lua):
--   * Wise:BuildMotionPicker   the global picker in Settings > Global Visual
--     Settings: a live preview ring, one button per theme, a short
--     description, Replay / Window preview buttons and Reduce motion.
--   * Wise:CreateGroupMotionButton   the per-interface "Animation" choice in
--     the properties panel (Use global, None, or a theme).
--
-- The preview ring is a plain insecure frame flagged isMotionPreview, so the
-- driver plays the full theme on it even in combat and ignores Reduce motion
-- (it shows what the theme looks like, not what the rings will do now).

local addonName, Wise = ...

local W = 330
local PREVIEW = 150
local PREVIEW_R = 52
local PREVIEW_BTN = 26
local ICONS = {
	"Interface\\Icons\\Spell_Nature_Rejuvenation",
	"Interface\\Icons\\Spell_Nature_HealingTouch",
	"Interface\\Icons\\Spell_Fire_Fireball02",
	"Interface\\Icons\\Spell_Frost_FrostBolt02",
	"Interface\\Icons\\Spell_Nature_Lightning",
	"Interface\\Icons\\Ability_Druid_CatForm",
	"Interface\\Icons\\Spell_Holy_PowerWordShield",
	"Interface\\Icons\\Spell_Shadow_ShadowWordPain",
}

local function themeName(id)
	if id == "none" then
		return "None"
	end
	local th = Wise.Motion.THEMES[id]
	return th and th.name or id
end

local function themeDesc(id)
	if id == "none" then
		return "No animation: rings and the options window appear and vanish instantly."
	end
	local th = Wise.Motion.THEMES[id]
	return th and th.desc or ""
end

---------------------------------------------------------------------------
-- Preview ring
---------------------------------------------------------------------------
local function buildPreview(parent)
	local p = CreateFrame("Frame", nil, parent)
	p:SetSize(PREVIEW, PREVIEW)
	p.isMotionPreview = true
	p.effectiveDisplayType = "circle"
	p.buttons = {}

	local bg = p:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.03, 0.05, 0.06, 0.6)

	local n = #ICONS
	for i = 1, n do
		local b = CreateFrame("Frame", nil, p)
		b:SetSize(PREVIEW_BTN, PREVIEW_BTN)
		local a = math.rad((i - 1) * 360 / n)
		b.targetX, b.targetY = math.sin(a) * PREVIEW_R, math.cos(a) * PREVIEW_R
		b:SetPoint("CENTER", b.targetX, b.targetY)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetAllPoints()
		b.icon:SetTexture(ICONS[i])
		b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		b:EnableMouse(true)
		b:SetScript("OnEnter", function(self)
			Wise.Motion:HoverScale(self, Wise.Effects and Wise.Effects.HOVER_SCALE or 1.05)
		end)
		b:SetScript("OnLeave", function(self)
			Wise.Motion:HoverScale(self, 1)
		end)
		p.buttons[i] = b
	end
	return p
end

local function setButtonsShown(p, shown)
	for _, b in ipairs(p.buttons) do
		b:SetShown(shown)
	end
end

-- Open, point at three slots, close, then open again and stay open.
local function playCycle(picker)
	local p = picker.preview
	local M = Wise.Motion
	picker.token = (picker.token or 0) + 1
	local token = picker.token
	local function alive()
		return picker.token == token and p:IsVisible()
	end
	M:Stop(p)
	for _, b in ipairs(p.buttons) do
		M:HoverScale(b, 1)
	end
	setButtonsShown(p, true)
	p.motionPreviewId = picker.selected
	if not M:PlayOpen(p) then
		return
	end
	local seq = { 1, 3, 6, 0 }
	local t = 0.75
	for k, idx in ipairs(seq) do
		C_Timer.After(t + (k - 1) * 0.45, function()
			if not alive() then
				return
			end
			for i, b in ipairs(p.buttons) do
				M:HoverScale(b, i == idx and 1.05 or 1)
			end
		end)
	end
	C_Timer.After(t + #seq * 0.45 + 0.2, function()
		if not alive() then
			return
		end
		M:PlayClose(p, function()
			setButtonsShown(p, false)
			C_Timer.After(0.45, function()
				if not alive() then
					return
				end
				setButtonsShown(p, true)
				M:PlayOpen(p)
			end)
		end)
	end)
end

---------------------------------------------------------------------------
-- Global picker
---------------------------------------------------------------------------
local function refresh(picker)
	for id, b in pairs(picker.themeButtons) do
		if id == picker.selected then
			b:LockHighlight()
			b:SetText("|cffffd200" .. themeName(id) .. "|r")
		else
			b:UnlockHighlight()
			b:SetText(themeName(id))
		end
	end
	picker.desc:SetText(themeDesc(picker.selected))
	picker.reduce:SetChecked(WiseDB.settings.reduceMotion or false)
end

local function buildPicker()
	local M = Wise.Motion
	local f = CreateFrame("Frame")
	f:SetSize(W, 300)

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	title:SetPoint("TOPLEFT", 0, 0)
	title:SetText("Motion Theme:")
	local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
	sub:SetText("|cffaaaaaaHow rings and this window open, select and close.|r")

	f.preview = buildPreview(f)
	f.preview:SetPoint("TOPLEFT", 0, -36)
	f.preview:SetScript("OnHide", function()
		f.token = (f.token or 0) + 1
	end)

	f.themeButtons = {}
	local bw, bh = 82, 22
	for i, id in ipairs(M.ORDER) do
		local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		b:SetSize(bw, bh)
		local col = (i - 1) % 2
		local row = math.floor((i - 1) / 2)
		b:SetPoint("TOPLEFT", PREVIEW + 10 + col * (bw + 4), -36 - row * (bh + 3))
		b:SetScript("OnClick", function()
			f.selected = id
			WiseDB.settings.motionTheme = id
			refresh(f)
			playCycle(f)
		end)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(themeName(id))
			GameTooltip:AddLine(themeDesc(id), 1, 1, 1, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function()
			GameTooltip:Hide()
		end)
		f.themeButtons[id] = b
	end

	f.desc = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.desc:SetPoint("TOPLEFT", 0, -36 - PREVIEW - 8)
	f.desc:SetWidth(W)
	f.desc:SetJustifyH("LEFT")
	f.desc:SetHeight(40)
	f.desc:SetJustifyV("TOP")

	local replay = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	replay:SetSize(100, 22)
	replay:SetPoint("TOPLEFT", 0, -36 - PREVIEW - 52)
	replay:SetText("Replay")
	replay:SetScript("OnClick", function()
		playCycle(f)
	end)

	local win = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	win:SetSize(140, 22)
	win:SetPoint("LEFT", replay, "RIGHT", 6, 0)
	win:SetText("Preview window")
	win:SetScript("OnClick", function()
		if Wise.OptionsFrame and f.selected ~= "none" then
			M:PlayPanel(Wise.OptionsFrame, f.selected)
		end
	end)

	local reduce = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
	reduce:SetPoint("TOPLEFT", 0, -36 - PREVIEW - 80)
	reduce.text = reduce:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	reduce.text:SetPoint("LEFT", reduce, "RIGHT", 2, 0)
	reduce.text:SetText("Reduce motion (every ring uses a quick fade)")
	reduce:SetScript("OnClick", function(self)
		WiseDB.settings.reduceMotion = self:GetChecked() or nil
	end)
	f.reduce = reduce

	f:SetHeight(36 + PREVIEW + 80 + 30)
	return f
end

--- Place the global picker in a settings content frame. addFn is the
--- settings view's AddToContent(content, child, x, y). Returns the new y.
function Wise:BuildMotionPicker(panel, content, x, y, addFn)
	if not Wise.Motion then
		return y
	end
	local picker = panel.motionPicker
	if not picker then
		picker = buildPicker()
		panel.motionPicker = picker
	end
	addFn(content, picker, x, y)
	picker:Show()
	picker.selected = Wise.Motion:GetGlobalId()
	refresh(picker)
	playCycle(picker)
	return y - picker:GetHeight() - 10
end

---------------------------------------------------------------------------
-- Per-interface choice
---------------------------------------------------------------------------
local function groupLabel(group)
	local id = group.motion
	if id == nil then
		return "Animation: Global (" .. themeName(Wise.Motion:GetGlobalId()) .. ")"
	end
	return "Animation: " .. themeName(id)
end

--- A button that sets group.motion (nil = use the global theme).
function Wise:CreateGroupMotionButton(parent, group)
	local M = Wise.Motion
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(220, 22)
	b:SetText(groupLabel(group))
	local function set(id)
		group.motion = (id ~= "global") and id or nil
		b:SetText(groupLabel(group))
	end
	b:SetScript("OnClick", function(self)
		if MenuUtil and MenuUtil.CreateContextMenu then
			MenuUtil.CreateContextMenu(self, function(_, root)
				root:CreateTitle("Animation")
				local function isSel(id)
					return (group.motion or "global") == id
				end
				root:CreateRadio("Use global (" .. themeName(M:GetGlobalId()) .. ")", isSel, set, "global")
				for _, id in ipairs(M.ORDER) do
					root:CreateRadio(themeName(id), isSel, set, id)
				end
			end)
		else
			-- Clients without MenuUtil: cycle global -> none -> themes.
			local list = { "global" }
			for _, id in ipairs(M.ORDER) do
				list[#list + 1] = id
			end
			local cur = group.motion or "global"
			local nextId = list[1]
			for i, id in ipairs(list) do
				if id == cur then
					nextId = list[i % #list + 1]
					break
				end
			end
			set(nextId)
		end
	end)
	return b
end
