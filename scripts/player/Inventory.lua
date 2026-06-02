-- ============================================================================
-- Inventory.lua — 堆叠式背包系统（快捷栏 + 仓库区）
-- ============================================================================

local Config = require("config.GameConfig")
local EventBus = require("core.EventBus")

---@class Inventory
local Inventory = {}
Inventory.__index = Inventory

-- 区域名
Inventory.Section = {
    HOTBAR    = "hotbar",
    WAREHOUSE = "warehouse",
}

local HOTBAR_SLOTS    = Config.Inventory.HOTBAR_SLOTS   -- 8
local WAREHOUSE_SLOTS = 40

---@param itemDB table  crafting/ItemDB 模块引用
---@return Inventory
function Inventory.new(itemDB)
    local self = setmetatable({}, Inventory)
    self.itemDB = itemDB

    -- hotbar[1..8], warehouse[1..40]
    -- 每个槽位: nil | {itemId=string, quantity=number}
    self.hotbar = {}
    for i = 1, HOTBAR_SLOTS do self.hotbar[i] = nil end

    self.warehouse = {}
    for i = 1, WAREHOUSE_SLOTS do self.warehouse[i] = nil end

    self.selectedSlot = 1

    -- 装备槽（向后兼容 EquipPanel）
    self.equipped = {
        head = nil,
        body = nil,
        feet = nil,
        accessory = nil,
    }
    return self
end

-- ============================================================================
-- 内部工具
-- ============================================================================

--- 获取分区表和槽位数
---@param section string "hotbar"|"warehouse"
---@return table, number
function Inventory:_getSectionData(section)
    if section == Inventory.Section.HOTBAR then
        return self.hotbar, HOTBAR_SLOTS
    else
        return self.warehouse, WAREHOUSE_SLOTS
    end
end

--- 获取物品最大堆叠数
---@param itemId string
---@return number
function Inventory:_maxStack(itemId)
    local tmpl = self.itemDB.get(itemId)
    return tmpl and tmpl.maxStack or 64
end

-- ============================================================================
-- 公开 API
-- ============================================================================

--- 添加物品（先尝试堆叠已有同类，再找空位，先 hotbar 后 warehouse）
---@param itemId string
---@param qty number 默认 1
---@return number  实际添加的数量
function Inventory:addItem(itemId, qty)
    qty = qty or 1
    local remaining = qty
    local maxS = self:_maxStack(itemId)

    -- 两轮: 先堆叠已有、再放空位
    local sections = { self.hotbar, self.warehouse }
    local sizes    = { HOTBAR_SLOTS, WAREHOUSE_SLOTS }

    -- Pass 1: 堆叠到已有同类槽
    for si = 1, 2 do
        local slots, sz = sections[si], sizes[si]
        for i = 1, sz do
            if remaining <= 0 then break end
            local slot = slots[i]
            if slot and slot.itemId == itemId then
                local space = maxS - slot.quantity
                if space > 0 then
                    local add = math.min(remaining, space)
                    slot.quantity = slot.quantity + add
                    remaining = remaining - add
                end
            end
        end
        if remaining <= 0 then break end
    end

    -- Pass 2: 放入空位
    if remaining > 0 then
        for si = 1, 2 do
            local slots, sz = sections[si], sizes[si]
            for i = 1, sz do
                if remaining <= 0 then break end
                if slots[i] == nil then
                    local add = math.min(remaining, maxS)
                    slots[i] = { itemId = itemId, quantity = add }
                    remaining = remaining - add
                end
            end
            if remaining <= 0 then break end
        end
    end

    local added = qty - remaining
    if added > 0 then
        EventBus.emit("inventory_changed")
    end
    return added
end

--- 移除物品（从所有区域合计扣除）
---@param itemId string
---@param qty number 默认 1
---@return boolean 是否扣除成功
function Inventory:removeItem(itemId, qty)
    qty = qty or 1
    if self:countItem(itemId) < qty then return false end

    local remaining = qty
    local sections = { self.hotbar, self.warehouse }
    local sizes    = { HOTBAR_SLOTS, WAREHOUSE_SLOTS }

    for si = 1, 2 do
        local slots, sz = sections[si], sizes[si]
        for i = 1, sz do
            if remaining <= 0 then break end
            local slot = slots[i]
            if slot and slot.itemId == itemId then
                local take = math.min(remaining, slot.quantity)
                slot.quantity = slot.quantity - take
                remaining = remaining - take
                if slot.quantity <= 0 then
                    slots[i] = nil
                end
            end
        end
        if remaining <= 0 then break end
    end

    EventBus.emit("inventory_changed")
    return true
end

--- 检查是否有足够物品
---@param itemId string
---@param qty number 默认 1
---@return boolean
function Inventory:hasItem(itemId, qty)
    qty = qty or 1
    return self:countItem(itemId) >= qty
end

--- 统计物品总数
---@param itemId string
---@return number
function Inventory:countItem(itemId)
    local count = 0
    for i = 1, HOTBAR_SLOTS do
        local slot = self.hotbar[i]
        if slot and slot.itemId == itemId then
            count = count + slot.quantity
        end
    end
    for i = 1, WAREHOUSE_SLOTS do
        local slot = self.warehouse[i]
        if slot and slot.itemId == itemId then
            count = count + slot.quantity
        end
    end
    return count
end

--- 获取指定槽位
---@param section string "hotbar"|"warehouse"
---@param index number
---@return table|nil  {itemId, quantity} 或 nil
function Inventory:getSlot(section, index)
    local slots = self:_getSectionData(section)
    return slots[index]
end

--- 移动物品（拖拽）
---@param fromSection string
---@param fromIdx number
---@param toSection string
---@param toIdx number
---@return boolean
function Inventory:moveItem(fromSection, fromIdx, toSection, toIdx)
    local fromSlots = self:_getSectionData(fromSection)
    local toSlots   = self:_getSectionData(toSection)

    local fromSlot = fromSlots[fromIdx]
    local toSlot   = toSlots[toIdx]

    if not fromSlot then return false end

    -- 目标为空 → 直接移动
    if not toSlot then
        toSlots[toIdx]   = fromSlot
        fromSlots[fromIdx] = nil
        EventBus.emit("inventory_changed")
        return true
    end

    -- 同类物品 → 尝试合并
    if toSlot.itemId == fromSlot.itemId then
        local maxS = self:_maxStack(fromSlot.itemId)
        local space = maxS - toSlot.quantity
        if space >= fromSlot.quantity then
            -- 全部合入
            toSlot.quantity = toSlot.quantity + fromSlot.quantity
            fromSlots[fromIdx] = nil
        else
            -- 部分合入
            toSlot.quantity = maxS
            fromSlot.quantity = fromSlot.quantity - space
        end
        EventBus.emit("inventory_changed")
        return true
    end

    -- 不同物品 → 交换
    fromSlots[fromIdx] = toSlot
    toSlots[toIdx]     = fromSlot
    EventBus.emit("inventory_changed")
    return true
end

--- 选中快捷栏槽位
---@param slot number 1-8
function Inventory:selectSlot(slot)
    if slot >= 1 and slot <= HOTBAR_SLOTS and self.selectedSlot ~= slot then
        self.selectedSlot = slot
        EventBus.emit("hotbar_selection_changed", slot)
    end
end

--- 获取当前选中的快捷栏物品
---@return table|nil
function Inventory:getSelectedItem()
    return self.hotbar[self.selectedSlot]
end

--- 获取槽位容量
---@param section string
---@return number
function Inventory:getSlotCount(section)
    if section == Inventory.Section.HOTBAR then
        return HOTBAR_SLOTS
    else
        return WAREHOUSE_SLOTS
    end
end

--- 检查背包是否有空位（快捷栏 + 仓库任一有空）
---@return boolean
function Inventory:hasSpace()
    for i = 1, HOTBAR_SLOTS do
        if self.hotbar[i] == nil then return true end
    end
    for i = 1, WAREHOUSE_SLOTS do
        if self.warehouse[i] == nil then return true end
    end
    return false
end

return Inventory
