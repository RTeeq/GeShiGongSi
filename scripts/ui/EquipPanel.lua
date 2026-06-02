-- ============================================================================
-- EquipPanel.lua — 右侧面板（装备 + 属性 + 背包）
-- 占屏幕宽度 1/3，TAB 键切换显隐，默认关闭
-- ============================================================================

local UI = require("urhox-libs/UI")
local Config = require("config.GameConfig")
local ItemDB = require("crafting.ItemDB")

---@class EquipPanel
local EquipPanel = {}
EquipPanel.__index = EquipPanel

local SLOT_BG = "rgba(20, 20, 30, 0.75)"
local SLOT_BORDER = "rgba(80, 80, 100, 0.6)"
local PANEL_BG = "rgba(10, 15, 25, 0.85)"
local PANEL_BORDER = "rgba(60, 70, 90, 0.6)"
local EQUIP_BORDER = "rgba(200, 180, 100, 0.5)"
local SECTION_LINE = "rgba(80, 80, 100, 0.4)"

local WAREHOUSE_SLOTS = 40

---@param stats PlayerStats
---@param inventory Inventory
---@return EquipPanel
function EquipPanel.new(stats, inventory)
    local self = setmetatable({}, EquipPanel)
    self.stats = stats
    self.inventory = inventory
    self.visible = false  -- 默认关闭

    -- ---- 装备槽 ----
    local equipSlotNames = { "头部", "身体", "脚部", "饰品" }
    local equipSlotKeys  = { "head", "body", "feet", "accessory" }
    self.equipSlotLabels = {}
    local equipChildren  = {}
    for i, slotName in ipairs(equipSlotNames) do
        local eqLabel = UI.Label {
            text = "--", fontSize = 14, fontColor = {200, 200, 210, 220}, flexShrink = 1,
        }
        self.equipSlotLabels[equipSlotKeys[i]] = eqLabel
        table.insert(equipChildren, UI.Panel {
            flexDirection = "row", alignItems = "center", marginBottom = 4,
            children = {
                UI.Panel {
                    width = 36, height = 36,
                    backgroundColor = SLOT_BG, borderWidth = 1,
                    borderColor = EQUIP_BORDER, borderRadius = 5,
                    justifyContent = "center", alignItems = "center", marginRight = 8,
                    children = { UI.Label { text = slotName, fontSize = 12, fontColor = {180, 160, 110, 220} } },
                },
                eqLabel,
            },
        })
    end

    -- ---- 属性标签 ----
    self.atkLabel = UI.Label { text = "ATK: " .. stats.attack, fontSize = 14, fontColor = {220, 150, 150, 220}, marginBottom = 2 }
    self.defLabel = UI.Label { text = "DEF: " .. stats.defense, fontSize = 14, fontColor = {150, 180, 220, 220}, marginBottom = 2 }
    self.spdLabel = UI.Label { text = "SPD: " .. string.format("%.1f", stats.speed), fontSize = 14, fontColor = {150, 220, 150, 220} }

    -- ---- 仓库格子 ----
    self.bagCountLabel = UI.Label {
        text = "仓库 (0/" .. WAREHOUSE_SLOTS .. ")",
        fontSize = 15, fontColor = {180, 200, 150, 255}, textAlign = "center", marginBottom = 6,
    }
    self.bagSlotLabels = {}
    local bagChildren = {}
    for i = 1, WAREHOUSE_SLOTS do
        local bagLabel = UI.Label { text = "", fontSize = 16, fontColor = {255, 255, 255, 220}, textAlign = "center" }
        self.bagSlotLabels[i] = bagLabel
        table.insert(bagChildren, UI.Panel {
            width = 38, height = 38,
            backgroundColor = SLOT_BG, borderWidth = 1, borderColor = SLOT_BORDER, borderRadius = 4,
            justifyContent = "center", alignItems = "center",
            children = { bagLabel },
        })
    end

    -- ---- 组装面板（屏幕 1/3 宽度） ----
    self.panel = UI.Panel {
        position = "absolute", top = 10, right = 10,
        width = "33%", maxWidth = 420, minWidth = 200,
        backgroundColor = PANEL_BG, borderRadius = 8,
        borderWidth = 1, borderColor = PANEL_BORDER,
        flexDirection = "column",
        paddingTop = 12, paddingBottom = 12, paddingLeft = 14, paddingRight = 14,
        children = {
            -- 标题栏
            UI.Panel {
                flexDirection = "row", justifyContent = "space-between", alignItems = "center", marginBottom = 8,
                children = {
                    UI.Label { text = "装备与背包", fontSize = 16, fontColor = {200, 180, 100, 255} },
                    UI.Label { text = "TAB 关闭", fontSize = 11, fontColor = {120, 130, 150, 170} },
                },
            },
            -- 装备槽区域
            UI.Panel { flexDirection = "column", marginBottom = 8, children = equipChildren },
            -- 分隔线
            UI.Panel { width = "100%", height = 1, backgroundColor = SECTION_LINE, marginBottom = 8 },
            -- 属性
            UI.Label { text = "属性", fontSize = 15, fontColor = {100, 180, 220, 255}, textAlign = "center", marginBottom = 4 },
            self.atkLabel, self.defLabel, self.spdLabel,
            -- 分隔线
            UI.Panel { width = "100%", height = 1, backgroundColor = SECTION_LINE, marginTop = 8, marginBottom = 8 },
            -- 背包
            self.bagCountLabel,
            UI.SimpleGrid { columns = 8, gap = 3, children = bagChildren },
        },
    }

    return self
end

--- 每帧更新
function EquipPanel:update()
    -- 属性
    self.atkLabel.text = "ATK: " .. self.stats.attack
    self.defLabel.text = "DEF: " .. self.stats.defense
    self.spdLabel.text = "SPD: " .. string.format("%.1f", self.stats.speed)

    -- 装备槽
    local equipSlotKeys = { "head", "body", "feet", "accessory" }
    for _, key in ipairs(equipSlotKeys) do
        if self.equipSlotLabels[key] then
            self.equipSlotLabels[key].text = self.inventory.equipped[key] and self.inventory.equipped[key].name or "--"
        end
    end

    -- 仓库
    local usedSlots = 0
    for i = 1, WAREHOUSE_SLOTS do
        local slot = self.inventory:getSlot("warehouse", i)
        if self.bagSlotLabels[i] then
            if slot then
                usedSlots = usedSlots + 1
                local tmpl = ItemDB.get(slot.itemId)
                local icon = tmpl and tmpl.icon or "■"
                local qtyText = slot.quantity > 1 and tostring(slot.quantity) or ""
                self.bagSlotLabels[i].text = icon .. qtyText
            else
                self.bagSlotLabels[i].text = ""
            end
        end
    end
    self.bagCountLabel.text = "仓库 (" .. usedSlots .. "/" .. WAREHOUSE_SLOTS .. ")"
end

--- 切换背包显隐
function EquipPanel:toggle()
    self.visible = not self.visible
end

function EquipPanel:isVisible()
    return self.visible
end

function EquipPanel:show()
    self.visible = true
end

function EquipPanel:hide()
    self.visible = false
end

---@return table
function EquipPanel:getElement()
    return self.panel
end

return EquipPanel
