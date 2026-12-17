-------------------------------------------------------------------------------
--  DualSpecBars (WoW Forever)
--  Keeps one action bar layout per spec group (Primary / Secondary). While you
--  play, the active group's layout is saved whenever a bar slot changes. When
--  the active spec group changes, the new group's saved layout is put back.
--
--  /dsb          status
--  /dsb save     save the current bars for the active spec now
--  /dsb restore  put the active spec's saved bars back
--  /dsb reset    forget both saved layouts for this character
-------------------------------------------------------------------------------

local ADDON = ...
local PREFIX = "|cff33ccffDualSpecBars:|r "

-- Action slots 1-120 (main bar pages, stance/form bars, bars 2-5) and
-- 145-180 (bars 6-8). 121-144 are the game's override / skyriding pages.
local SLOTS = {}
for s = 1, 120 do SLOTS[#SLOTS + 1] = s end
for s = 145, 180 do SLOTS[#SLOTS + 1] = s end

local RANDOM_FAVORITE_MOUNT = 268435455
local SAVE_DELAY = 1.0      -- seconds after the last slot change before saving
local RESTORE_DELAY = 0.5   -- seconds after a spec swap before restoring
local VERIFY_DELAY = 0.7    -- seconds after placing before checking the result
local MAX_ATTEMPTS = 3      -- spells of the new spec can take a moment to load

local issecret = issecretvalue or function() return false end

local db                    -- DualSpecBarsDB, per character
local lastGroup             -- spec group the bars currently belong to
local restoring = false     -- true while we are placing actions ourselves
local saveGen = 0           -- bumps to cancel a pending debounced save
local pendingRestore        -- spec group to restore once combat ends

local function Print(msg) print(PREFIX .. msg) end

local function ActiveGroup()
    local f = (C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup) or GetActiveSpecGroup
    if not f then return nil end
    local ok, g = pcall(f)
    if ok and type(g) == "number" and not issecret(g) then return g end
end

local function GroupName(g)
    if g == 1 then return "Primary" elseif g == 2 then return "Secondary" end
    return "spec group " .. tostring(g)
end

-------------------------------------------------------------------------------
--  Reading and placing one slot
-------------------------------------------------------------------------------
local function Entry(slot)
    if not HasAction(slot) then return nil end
    local t, id, sub = GetActionInfo(slot)
    if not t or issecret(t) or issecret(id) then return nil end
    if t == "macro" then
        local name = GetActionText(slot)
        if issecret(name) then name = nil end
        return { t = "macro", id = id, name = name, sub = sub }
    elseif t == "summonmount" then
        local spellID
        if C_MountJournal and C_MountJournal.GetMountInfoByID and id ~= RANDOM_FAVORITE_MOUNT then
            local _, sid = C_MountJournal.GetMountInfoByID(id)
            spellID = sid
        end
        return { t = t, id = id, spell = spellID }
    end
    return { t = t, id = id }
end

local function Same(cur, want)
    if not cur and not want then return true end
    if not cur or not want then return false end
    if want.t == "macro" then
        if cur.t ~= "macro" then return false end
        if want.name then return GetMacroIndexByName(want.name) > 0 and cur.name == want.name end
        return cur.id == want.id
    elseif want.t == "summonmount" then
        return (cur.t == "summonmount" and cur.id == want.id)
            or (want.spell ~= nil and cur.t == "spell" and cur.id == want.spell)
    end
    return cur.t == want.t and cur.id == want.id
end

-- Types we know how to put back. Anything else (flyouts, ...) is left alone.
local PICKUP = {
    spell = function(e)
        if C_Spell and C_Spell.PickupSpell then C_Spell.PickupSpell(e.id) else PickupSpell(e.id) end
    end,
    item = function(e)
        if C_Item and C_Item.PickupItem then C_Item.PickupItem(e.id) else PickupItem(e.id) end
    end,
    macro = function(e)
        local index = e.name and GetMacroIndexByName(e.name) or 0
        if index == 0 and not e.name and (e.sub == nil or e.sub == "") then index = e.id end
        if index and index > 0 then PickupMacro(index) end
    end,
    summonmount = function(e)
        if e.id == RANDOM_FAVORITE_MOUNT then
            C_MountJournal.Pickup(0)
        elseif e.spell then
            if C_Spell and C_Spell.PickupSpell then C_Spell.PickupSpell(e.spell) else PickupSpell(e.spell) end
        end
    end,
    summonpet = function(e) C_PetJournal.PickupPet(e.id) end,
    equipmentset = function(e)
        local setID = e.id
        if type(setID) == "string" then setID = C_EquipmentSet.GetEquipmentSetID(setID) end
        if setID then C_EquipmentSet.PickupEquipmentSet(setID) end
    end,
}

local function Describe(e)
    if e.t == "spell" then
        return (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(e.id)) or ("spell " .. tostring(e.id))
    elseif e.t == "item" then
        return (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(e.id)) or ("item " .. tostring(e.id))
    elseif e.t == "macro" then
        return "macro " .. (e.name or tostring(e.id))
    end
    return e.t .. " " .. tostring(e.id)
end

-------------------------------------------------------------------------------
--  Whole layouts
-------------------------------------------------------------------------------
local function Snapshot()
    local layout = {}
    for _, slot in ipairs(SLOTS) do layout[slot] = Entry(slot) end
    return layout
end

local function SaveCurrent()
    if restoring or pendingRestore or not lastGroup or ActiveGroup() ~= lastGroup then return end
    db.layouts[lastGroup] = Snapshot()
end

local function QueueSave()
    saveGen = saveGen + 1
    local gen = saveGen
    C_Timer.After(SAVE_DELAY, function()
        if gen == saveGen then SaveCurrent() end
    end)
end

-- One placing pass: every slot that differs from the layout is cleared and,
-- where the layout has something we can pick up, given that action.
local function ApplyPass(layout)
    ClearCursor()
    for _, slot in ipairs(SLOTS) do
        local want = layout[slot]
        local cur = Entry(slot)
        local canPlace = want == nil or PICKUP[want.t] ~= nil
        local curMovable = cur == nil or PICKUP[cur.t] ~= nil
        if canPlace and curMovable and not Same(cur, want) then
            if HasAction(slot) then
                PickupAction(slot)
                ClearCursor()
            end
            if want then
                pcall(PICKUP[want.t], want)
                if GetCursorInfo() then PlaceAction(slot) end
                ClearCursor()
            end
        end
    end
end

local function Restore(group, attempt)
    attempt = attempt or 1
    if ActiveGroup() ~= group then return end
    local layout = db.layouts[group]
    if not layout then return end
    if InCombatLockdown() then
        pendingRestore = group
        Print("in combat, your " .. GroupName(group) .. " bars will load when combat ends.")
        return
    end
    restoring = true
    ApplyPass(layout)
    C_Timer.After(VERIFY_DELAY, function()
        if ActiveGroup() ~= group then restoring = false return end
        local missing = {}
        for _, slot in ipairs(SLOTS) do
            local want = layout[slot]
            if want and PICKUP[want.t] and not Same(Entry(slot), want) then
                missing[#missing + 1] = Describe(want)
            end
        end
        if #missing > 0 and attempt < MAX_ATTEMPTS and not InCombatLockdown() then
            C_Timer.After(1.5, function() Restore(group, attempt + 1) end)
            return
        end
        -- Let the slot change events from our own placing settle before
        -- saving resumes, so a half-placed layout is never saved over.
        C_Timer.After(1, function()
            restoring = false
            QueueSave()
        end)
        if #missing > 0 then
            Print("loaded " .. GroupName(group) .. " bars, but could not place: " .. table.concat(missing, ", ") .. ".")
        else
            Print("loaded your " .. GroupName(group) .. " bars.")
        end
    end)
end

-------------------------------------------------------------------------------
--  Spec group changes
-------------------------------------------------------------------------------
local function CheckGroup()
    local g = ActiveGroup()
    if not g or not lastGroup or g == lastGroup then return false end
    local old = lastGroup
    lastGroup = g
    saveGen = saveGen + 1 -- cancel a pending save; it would now read the wrong spec
    if not db.layouts[old] then db.layouts[old] = Snapshot() end
    if db.layouts[g] then
        pendingRestore = g -- holds saving off until the restore runs
        C_Timer.After(RESTORE_DELAY, function()
            if pendingRestore == g and not InCombatLockdown() then pendingRestore = nil end
            Restore(g)
        end)
    else
        db.layouts[g] = Snapshot()
        Print("first time on your " .. GroupName(g) .. " spec. Set up your bars now and they will be remembered for it.")
    end
    return true
end

-------------------------------------------------------------------------------
--  Titan Panel / LibDataBroker plugin: shows the active spec (its leading
--  talent tree) and switches to the other spec group on left-click.
-------------------------------------------------------------------------------
local TREE_ICONS = {
    WARRIOR = { "Ability_Rogue_Eviscerate", "Ability_Warrior_InnerRage", "INV_Shield_06" },
    PALADIN = { "Spell_Holy_HolyBolt", "Spell_Holy_DevotionAura", "Spell_Holy_AuraOfLight" },
    HUNTER  = { "Ability_Hunter_BeastTaming", "Ability_Marksmanship", "Ability_Hunter_SwiftStrike" },
    ROGUE   = { "Ability_Rogue_Eviscerate", "Ability_BackStab", "Ability_Stealth" },
    PRIEST  = { "Spell_Holy_WordFortitude", "Spell_Holy_HolyBolt", "Spell_Shadow_ShadowWordPain" },
    SHAMAN  = { "Spell_Nature_Lightning", "Spell_Nature_LightningShield", "Spell_Nature_MagicImmunity" },
    MAGE    = { "Spell_Holy_MagicalSentry", "Spell_Fire_FireBolt02", "Spell_Frost_FrostBolt02" },
    WARLOCK = { "Spell_Shadow_DeathCoil", "Spell_Shadow_Metamorphosis", "Spell_Shadow_RainOfFire" },
    DRUID   = { "Spell_Nature_StarFall", "Ability_Racial_BearForm", "Spell_Nature_HealingTouch" },
}
local DEFAULT_ICON = "Interface\\Icons\\Ability_Marksmanship"

local function NumGroups()
    local f = (C_SpecializationInfo and C_SpecializationInfo.GetNumSpecGroups) or GetNumSpecGroups
    if not f then return 1 end
    local ok, n = pcall(f)
    if ok and type(n) == "number" and not issecret(n) and n > 0 then return n end
    return 1
end

-- A spec group's talents: { trees = { { name, spent }, ... }, lead = index }
-- or nil. Forever keeps the three vanilla trees as trait groups of one tree.
local function ReadGroup(group)
    local configID = C_SpecializationInfo.GetCombatConfigIDForSpecGroup(group)
    if not configID then return nil end
    local config = C_Traits.GetConfigInfo(configID)
    local treeID = config and config.treeIDs and config.treeIDs[1]
    if not treeID then return nil end
    local groups = C_Traits.GetGroupDisplayInfoByTreeID(treeID)
    if not groups or #groups == 0 then return nil end
    table.sort(groups, function(a, b) return a.orderIndex < b.orderIndex end)
    local ids = {}
    for i, g in ipairs(groups) do ids[i] = g.groupID end
    local spent = {}
    for _, g in ipairs(C_Traits.GetGroupCurrencyInfo(configID, ids) or {}) do
        local c = g.currencyInfos and g.currencyInfos[1]
        if c then spent[g.traitNodeGroupID] = c.spent end
    end
    local trees, lead, best = {}, nil, 0
    for i, g in ipairs(groups) do
        local n = spent[g.groupID] or 0
        trees[i] = { name = g.displayName, spent = n }
        if n > best then lead, best = i, n end
    end
    return { trees = trees, lead = lead }
end

local function GroupTalents(group)
    local ok, d = pcall(ReadGroup, group)
    if ok then return d end
end

local function CustomName(group)
    local n = db and db.names and db.names[group]
    if type(n) == "string" and n ~= "" then return n end
end

-- Your own name for the spec, else its leading talent tree, else Primary/Secondary
local function SpecName(group, d)
    local custom = CustomName(group)
    if custom then return custom end
    if d and d.lead then return d.trees[d.lead].name end
    return GroupName(group)
end

local function SpecIcon(d)
    local _, class = UnitClass("player")
    local icons = TREE_ICONS[class]
    if d and d.lead and icons and icons[d.lead] then return "Interface\\Icons\\" .. icons[d.lead] end
    return DEFAULT_ICON
end

local function PointsText(d)
    if not d then return "" end
    local p = {}
    for i, t in ipairs(d.trees) do p[i] = tostring(t.spent) end
    return table.concat(p, "/")
end

local function SwitchSpec()
    local g = ActiveGroup()
    if not g then return end
    if NumGroups() < 2 then
        Print("Dual Specialization is not learned.")
        return
    end
    if InCombatLockdown() then
        Print("you can't change spec in combat.")
        return
    end
    local target = g == 1 and 2 or 1
    local f = (C_SpecializationInfo and C_SpecializationInfo.SetActiveSpecGroup) or SetActiveSpecGroup
    if not f or not pcall(f, target) then
        Print("could not switch spec.")
    end
end

local broker
local UpdateBroker -- defined below

local function SetName(group, name)
    db.names = db.names or {}
    name = name and strtrim(name) or ""
    db.names[group] = name ~= "" and name or nil
    UpdateBroker()
end

local function EditBoxOf(popup)
    return popup.editBox or popup.EditBox or (popup.GetEditBox and popup:GetEditBox())
end

StaticPopupDialogs["DUALSPECBARS_RENAME"] = {
    text = "Name for your %s spec (leave empty to use the talent tree's name):",
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    hasEditBox = true,
    maxLetters = 32,
    OnShow = function(self, data)
        local eb = EditBoxOf(self)
        if eb then
            eb:SetText(CustomName(data) or "")
            eb:HighlightText()
            eb:SetFocus()
        end
    end,
    OnAccept = function(self, data)
        local eb = EditBoxOf(self)
        if eb then SetName(data, eb:GetText()) end
    end,
    EditBoxOnEnterPressed = function(self)
        local popup = self:GetParent()
        local eb = EditBoxOf(popup) or self
        SetName(popup.data, eb:GetText())
        popup:Hide()
    end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local function Rename(group)
    StaticPopup_Show("DUALSPECBARS_RENAME", GroupName(group), nil, group)
end

local function ShowSettingsMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) or not db then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("DualSpecBars")
        for g = 1, 2 do
            local d = GroupTalents(g)
            root:CreateButton(("Rename %s spec  |cff888888(%s)|r"):format(GroupName(g), SpecName(g, d)),
                function() Rename(g) end)
        end
        if CustomName(1) or CustomName(2) then
            root:CreateDivider()
            root:CreateButton("Use talent tree names", function()
                SetName(1, nil)
                SetName(2, nil)
            end)
        end
    end)
end

UpdateBroker = function()
    if not broker then return end
    local g = ActiveGroup()
    if not g then return end
    local d = GroupTalents(g)
    broker.icon = SpecIcon(d)
    broker.text = SpecName(g, d)
end

local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
if LDB then
    broker = LDB:NewDataObject("DualSpecBars", {
        type = "data source",
        label = "Spec",
        text = "",
        icon = DEFAULT_ICON,
        OnClick = function(self, button)
            GameTooltip:Hide()
            if button == "LeftButton" then
                SwitchSpec()
            elseif button == "RightButton" then
                ShowSettingsMenu(self)
            end
        end,
        OnTooltipShow = function(tt)
            tt:AddLine("DualSpecBars")
            local active, n = ActiveGroup(), NumGroups()
            for g = 1, math.max(n, active or 1) do
                local d = GroupTalents(g)
                local name = GroupName(g) .. ": " .. SpecName(g, d)
                if g == active then
                    tt:AddDoubleLine("|cff33ff33" .. name .. " (active)|r", PointsText(d), 1, 1, 1, 1, 1, 1)
                else
                    tt:AddDoubleLine(name, PointsText(d), 1, 1, 1, 1, 1, 1)
                end
            end
            tt:AddLine(" ")
            if n < 2 then
                tt:AddLine("Dual Specialization is not learned.", 0.6, 0.6, 0.6)
            elseif InCombatLockdown() then
                tt:AddLine("Can't change spec in combat.", 0.6, 0.6, 0.6)
            else
                tt:AddLine("|cffaaaaaaLeft-click: switch to your " .. GroupName(active == 1 and 2 or 1) .. " spec|r")
            end
            tt:AddLine("|cffaaaaaaRight-click: rename your specs|r")
        end,
    })
end

-------------------------------------------------------------------------------
--  Events and slash command
-------------------------------------------------------------------------------
local frame = CreateFrame("Frame")
local function Register(event)
    if C_EventUtils and C_EventUtils.IsEventValid and not C_EventUtils.IsEventValid(event) then return end
    frame:RegisterEvent(event)
end

frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:RegisterEvent("PLAYER_LOGOUT")
Register("ACTIONBAR_SLOT_CHANGED")
Register("ACTIVE_TALENT_GROUP_CHANGED")
Register("PLAYER_TALENT_UPDATE")
Register("ACTIVE_COMBAT_CONFIG_CHANGED")
Register("SPELLS_CHANGED")
Register("TRAIT_CONFIG_UPDATED")
Register("CHARACTER_POINTS_CHANGED")

frame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        DualSpecBarsDB = DualSpecBarsDB or {}
        db = DualSpecBarsDB
        db.layouts = db.layouts or {}
        return
    end
    if not db then return end
    if event ~= "ACTIONBAR_SLOT_CHANGED" and event ~= "PLAYER_LOGOUT" then
        UpdateBroker() -- spec or talents may have changed
    end
    if event == "PLAYER_ENTERING_WORLD" then
        if not lastGroup then
            lastGroup = ActiveGroup()
            if lastGroup and not db.layouts[lastGroup] then db.layouts[lastGroup] = Snapshot() end
        else
            CheckGroup()
        end
    elseif event == "ACTIONBAR_SLOT_CHANGED" then
        if not restoring and not pendingRestore and not CheckGroup() then QueueSave() end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingRestore then
            local g = pendingRestore
            pendingRestore = nil
            Restore(g)
        end
    elseif event == "PLAYER_LOGOUT" then
        SaveCurrent()
    else
        CheckGroup()
    end
end)

local SlashRaw -- the command as typed, for names with capitals
SLASH_DUALSPECBARS1 = "/dsb"
SLASH_DUALSPECBARS2 = "/dualspecbars"
SlashCmdList.DUALSPECBARS = function(msg)
    SlashRaw = msg
    msg = strlower(strtrim(msg or ""))
    if not db then return end
    local g = ActiveGroup()
    if msg == "save" then
        if g then
            lastGroup = g
            db.layouts[g] = Snapshot()
            Print("saved your current bars as your " .. GroupName(g) .. " bars.")
        end
    elseif msg == "restore" then
        if g and db.layouts[g] then Restore(g) else Print("nothing saved for this spec yet.") end
    elseif msg:match("^name") then
        local which, name = msg:match("^name%s+(%S+)%s*(.*)$")
        local grp = (which == "1" or which == "primary") and 1 or (which == "2" or which == "secondary") and 2 or nil
        if not grp then
            Print("/dsb name 1|2 <name>  (no name: use the talent tree's name)")
        else
            -- keep the original capitalisation of the name
            local raw = strtrim(SlashRaw or "")
            local rawName = raw:match("^%S+%s+%S+%s+(.+)$")
            SetName(grp, rawName)
            Print(GroupName(grp) .. " spec is now called: " .. SpecName(grp, GroupTalents(grp)))
        end
    elseif msg == "reset" then
        wipe(db.layouts)
        if g then lastGroup = g; db.layouts[g] = Snapshot() end
        Print("forgot both layouts. Your current bars are saved for this spec.")
    else
        local function count(l)
            local n = 0
            if l then for _ in pairs(l) do n = n + 1 end end
            return n
        end
        Print(("active: %s. Saved: Primary %d actions, Secondary %d actions."):format(
            g and GroupName(g) or "unknown", count(db.layouts[1]), count(db.layouts[2])))
        Print("/dsb save | /dsb restore | /dsb reset | /dsb name 1|2 <name>")
    end
end
