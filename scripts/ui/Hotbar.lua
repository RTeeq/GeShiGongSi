-- ============================================================================
-- Hotbar.lua — 底部快捷栏（8格）
-- ============================================================================

local UI = require("urhox-libs/UI")
local Config = require("config.GameConfig")
local ItemDB = require("crafting.ItemDB")

---@class Hotbar
local Hotbar = {}
Hotbar.__index = Hotbar

local SLOT_BG = "rgba(20, 20, 30, 0.75)"
local SLOT_BORDER = "rgba(80, 80, 100, 0.6)"
local SLOT_SELECTED = "rgba(0, 200, 255, 0.8)"
local PANEL_BORDER = "rgba(60, 70, 90, 0.6)"

-- 图标从 ItemDB 动态获取

---@param inventory Inventory
---@return Hotbar
function Hotbar.new(inventory)
    local self = setmetatable({}, Hotbar)
    self.inventory = inventory
    self.slots = {}

    local hotbarChildren = {}
    for i = 1, Config.Inventory.HOTBAR_SLOTS do
        local isSelected = (i == inventory.selectedSlot)
        local slotLabel = UI.Label {
            text = "", fontSize = 18,
            fontColor = {255,255,255,220}, textAlign = "center",
        }
        local slot = UI.Panel {
            width = 50, height = 50,
            backgroundColor = isSelected and "rgba(0, 160, 220, 0.3)" or SLOT_BG,
            borderWidth = isSelected and 2 or 1,
            borderColor = isSelected and SLOT_SELECTED or SLOT_BORDER,
            borderRadius = 6,
            justifyContent = "center", alignItems = "center",
            marginLeft = 2, marginRight = 2,
            children = {
                UI.Label { text = tostring(i), fontSize = 9, fontColor = {150,150,170,150},
                    position = "absolute", top = 2, left = 4 },
                slotLabel,
            },
        }
        self.slots[i] = { panel = slot, label = slotLabel }
        table.insert(hotbarChildren, slot)
    end

    self.panel = UI.Panel {
        position = "absolute", bottom = 12, left = 0, right = 0,
        flexDirection = "row", justifyContent = "center",
        pointerEvents = "box-none",
        children = {
            UI.Panel {
                flexDirection = "row", alignItems = "center",
                backgroundColor = "rgba(5, 10, 20, 0.7)",
                borderRadius = 10, borderWidth = 1, borderColor = PANEL_BORDER,
                paddingTop = 6, paddingBottom = 6, paddingLeft = 8, paddingRight = 8,
                children = hotbarChildren,
            },
        },
    }

    return self
end

--- 更新快捷栏显示
function Hotbar:update()
    for i = 1, Config.Inventory.HOTBAR_SLOTS do
        if self.slots[i] then
            -- 高亮
            local isSelected = (i == self.inventory.selectedSlot)
            self.slots[i].panel.backgroundColor = isSelected and "rgba(0, 160, 220, 0.3)" or SLOT_BG
            self.slots[i].panel.borderWidth = isSelected and 2 or 1
            self.slots[i].panel.borderColor = isSelected and SLOT_SELECTED or SLOT_BORDER
            -- 图标 + 数量
            local slot = self.inventory.hotbar[i]
            if slot then
                local tmpl = ItemDB.get(slot.itemId)
                local icon = tmpl and tmpl.icon or "■"
                local qtyText = slot.quantity > 1 and tostring(slot.quantity) or ""
                self.slots[i].label.text = icon .. qtyText
            else
                self.slots[i].label.text = ""
            end
        end
    end
end

---@return table
function Hotbar:getElement()
    return self.panel
end

return Hotbar
