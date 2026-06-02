-- ============================================================================
-- Interaction.lua — 物品拾取 + 控制中枢交互 + 设备交互(E键) + 快捷栏按键
-- ============================================================================

local Config = require("config.GameConfig")
local EquipmentDB = require("equipment.EquipmentDB")

---@class Interaction
local Interaction = {}
Interaction.__index = Interaction

---@param pigeonController PigeonController
---@param inventory Inventory
---@param items table[] 可拾取物品列表 { node, name }
---@param hubNode Node 控制中枢节点
---@return Interaction
function Interaction.new(pigeonController, inventory, items, hubNode)
    local self = setmetatable({}, Interaction)
    self.pigeon = pigeonController
    self.inventory = inventory
    self.pickableItems = items or {}
    self.nearestItem = nil

    -- 控制中枢
    self.hubNode = hubNode
    self.nearHub = false
    self.hubOpen = false

    -- 设备交互
    self.equipMgr = nil         -- 后续通过 setEquipmentManager 注入
    self.nearestEquip = nil     -- 最近的设备实例
    self.nearestEquipDist = 999
    self.equipInteractDist = 2.0  -- 设备交互距离

    -- 回调
    self.onShowHub = nil
    self.onHideHub = nil
    return self
end

--- 注入设备管理器（在 main.lua 中调用）
function Interaction:setEquipmentManager(equipMgr)
    self.equipMgr = equipMgr
end

--- 设置/清除鸽子角色引用（角色被删除时传 nil）
function Interaction:setPigeon(pigeon)
    self.pigeon = pigeon
end

--- 每帧更新最近物品
function Interaction:updateNearestItem()
    self.nearestItem = nil
    if self.hubOpen then return end
    if not self.pigeon then return end

    local pigeonPos = self.pigeon.node.position
    local minDist = Config.Inventory.PICK_DISTANCE
    for _, item in ipairs(self.pickableItems) do
        if item.node ~= nil and item.node:IsEnabled() then
            local dist = (item.node.position - pigeonPos):Length()
            if dist < minDist then
                minDist = dist
                self.nearestItem = item
            end
        end
    end
end

--- 每帧更新控制中枢距离
function Interaction:updateHubProximity()
    if not self.pigeon or not self.hubNode or not self.pigeon.node then
        self.nearHub = false
        return
    end
    local pigeonPos = self.pigeon.node.position
    local hubPos = self.hubNode.position
    local dist = (Vector3(pigeonPos.x, 0, pigeonPos.z) - Vector3(hubPos.x, 0, hubPos.z)):Length()
    self.nearHub = (dist < Config.Hub.INTERACT_DISTANCE)
end

--- 每帧更新最近设备
function Interaction:updateNearestEquip()
    self.nearestEquip = nil
    self.nearestEquipDist = 999
    self.nearControlHub = false
    if self.hubOpen or not self.equipMgr then return end
    if not self.pigeon then return end

    local pigeonPos = self.pigeon:getWorldPosition()
    local eq, dist = self.equipMgr:findNearest(pigeonPos, self.equipInteractDist)
    if eq and eq.category ~= EquipmentDB.Category.BUILDING then
        -- 检测是否是控制中枢设备
        local tmpl = EquipmentDB.get(eq.templateId)
        if tmpl and tmpl.isControlHub then
            self.nearControlHub = true
        end
        self.nearestEquip = eq
        self.nearestEquipDist = dist
    end
end

--- 处理 F 键交互（控制中枢 + 物品拾取）
---@param locked boolean 是否被外部锁定（如 Hub UI 打开）
function Interaction:handleInteraction(locked)
    if not input:GetKeyPress(KEY_F) then return end

    if self.hubOpen then
        -- 关闭控制中枢
        self.hubOpen = false
        if self.onHideHub then self.onHideHub() end
        return
    end

    if self.nearHub or self.nearControlHub then
        -- 打开控制中枢（场景中的中枢节点或放置的控制中枢设备）
        self.hubOpen = true
        if self.onShowHub then self.onShowHub() end
        return
    end

    -- 拾取物品（场景物品需要 itemId 字段）
    if self.nearestItem then
        local itemId = self.nearestItem.itemId or self.nearestItem.name
        local added = self.inventory:addItem(itemId, 1)
        if added > 0 then
            self.nearestItem.node:SetEnabled(false)
            print("Picked up: " .. (self.nearestItem.name or itemId))
        else
            print("背包已满，无法拾取: " .. (self.nearestItem.name or itemId))
        end
    end
end

--- 处理 E 键设备交互（开关设备）
function Interaction:handleEquipInteraction()
    if self.hubOpen then return end
    if not input:GetKeyPress(KEY_E) then return end

    if self.nearestEquip and self.equipMgr then
        self.equipMgr:toggleEquipment(self.nearestEquip.id)
    end
end

--- 处理快捷栏数字键
function Interaction:handleHotbarKeys()
    local keyMap = { KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8 }
    for i, key in ipairs(keyMap) do
        if input:GetKeyPress(key) then
            self.inventory:selectSlot(i)
            break
        end
    end
end

--- 获取提示文本
---@return string
function Interaction:getPromptText()
    if self.nearHub or self.nearControlHub then
        return "按 F 打开控制中枢"
    elseif self.nearestEquip then
        local eq = self.nearestEquip
        local stateText = eq.enabled and "关闭" or "开启"
        return string.format("按 E %s %s", stateText, eq.name)
    elseif self.nearestItem then
        return "按 F 捡起 " .. self.nearestItem.name
    end
    return ""
end

return Interaction
