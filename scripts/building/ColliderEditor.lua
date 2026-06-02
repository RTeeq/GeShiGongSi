-- ============================================================================
-- building/ColliderEditor.lua — 碰撞体编辑器
-- 功能：碰撞体的添加、删除、选中高亮
-- 支持设备碰撞体（EquipmentManager）和场景物品碰撞体（SceneItemRegistry）
-- 通过 C 键开关碰撞体显隐，选中后可增删碰撞体
-- ============================================================================

local EquipmentDB = require("equipment.EquipmentDB")
local Helpers     = require("utils.Helpers")

local M = {}
M.__index = M

-- 默认碰撞体模板（添加时使用）
M.DEFAULT_COLLIDERS = {
    { shape = "box",      label = "方形",   size = { 0.6, 0.6, 0.6 }, offset = { 0, 0.3, 0 } },
    { shape = "cylinder", label = "圆柱",   size = { 0.5, 1.0 },      offset = { 0, 0.5, 0 } },
    { shape = "sphere",   label = "球形",   size = { 0.5 },            offset = { 0, 0.25, 0 } },
}

--- @param equipMgr table EquipmentManager 实例
function M.new(equipMgr)
    local self = setmetatable({}, M)
    self.equipMgr = equipMgr
    self.sceneItemReg = nil         -- SceneItemRegistry 实例（外部注入）
    self.visible = false            -- 碰撞体全局显隐
    self.selectedColliderIdx = nil  -- 当前选中的碰撞体索引
    self.editingEqId = nil          -- 当前编辑碰撞体的设备 ID
    self.editingSceneItem = nil     -- 当前编辑碰撞体的场景物品
    return self
end

--- 注入 SceneItemRegistry
function M:setSceneItemRegistry(reg)
    self.sceneItemReg = reg
end

-- ============================================================================
-- 内部路由：根据当前编辑目标分发到正确的后端
-- ============================================================================

--- 获取当前编辑目标的碰撞体节点列表
---@return table
function M:_getColliderNodes()
    if self.editingEqId then
        return self.equipMgr:getColliderNodes(self.editingEqId)
    elseif self.editingSceneItem and self.sceneItemReg then
        return self.sceneItemReg:getColliderNodes(self.editingSceneItem)
    end
    return {}
end

--- 获取当前编辑目标的碰撞体数量
---@return number
function M:_getColliderCount()
    if self.editingEqId then
        return self.equipMgr:getColliderCount(self.editingEqId)
    elseif self.editingSceneItem and self.sceneItemReg then
        return self.sceneItemReg:getColliderCount(self.editingSceneItem)
    end
    return 0
end

--- 向当前编辑目标添加碰撞体
---@param colliderDef table
---@return number|nil
function M:_addColliderToTarget(colliderDef)
    if self.editingEqId then
        return self.equipMgr:addCollider(self.editingEqId, colliderDef)
    elseif self.editingSceneItem and self.sceneItemReg then
        return self.sceneItemReg:addCollider(self.editingSceneItem, colliderDef)
    end
    return nil
end

--- 从当前编辑目标移除碰撞体
---@param colliderIdx number
function M:_removeColliderFromTarget(colliderIdx)
    if self.editingEqId then
        self.equipMgr:removeCollider(self.editingEqId, colliderIdx)
    elseif self.editingSceneItem and self.sceneItemReg then
        self.sceneItemReg:removeCollider(self.editingSceneItem, colliderIdx)
    end
end

-- ============================================================================
-- 公开接口
-- ============================================================================

--- 切换碰撞体全局显隐
function M:toggleVisible()
    self.visible = not self.visible
    self.equipMgr:setCollidersVisible(self.visible)
    if self.sceneItemReg then
        self.sceneItemReg:setCollidersVisible(self.visible)
    end
    print("[ColliderEditor] 碰撞体显示: " .. (self.visible and "ON" or "OFF"))
    return self.visible
end

--- 设置碰撞体全局显隐
function M:setVisible(vis)
    self.visible = vis
    self.equipMgr:setCollidersVisible(vis)
    if self.sceneItemReg then
        self.sceneItemReg:setCollidersVisible(vis)
    end
end

--- 开始编辑某个设备的碰撞体
function M:startEditing(eqId)
    -- 结束上一个编辑
    self:stopEditing()

    self.editingEqId = eqId
    self.editingSceneItem = nil
    self.selectedColliderIdx = nil

    -- 确保碰撞体可见
    if not self.visible then
        self.visible = true
        self.equipMgr:setCollidersVisible(true)
        if self.sceneItemReg then
            self.sceneItemReg:setCollidersVisible(true)
        end
    end

    -- 高亮当前设备的碰撞体
    self:highlightEditingColliders(true)
    print("[ColliderEditor] 开始编辑设备碰撞体: " .. tostring(eqId))
end

--- 开始编辑某个场景物品的碰撞体
function M:startEditingSceneItem(item)
    -- 结束上一个编辑
    self:stopEditing()

    self.editingSceneItem = item
    self.editingEqId = nil
    self.selectedColliderIdx = nil

    -- 确保碰撞体可见
    if not self.visible then
        self.visible = true
        self.equipMgr:setCollidersVisible(true)
        if self.sceneItemReg then
            self.sceneItemReg:setCollidersVisible(true)
        end
    end

    -- 高亮当前场景物品的碰撞体
    self:highlightEditingColliders(true)
    print("[ColliderEditor] 开始编辑场景物品碰撞体: " .. tostring(item and item.name))
end

--- 停止编辑碰撞体
function M:stopEditing()
    if self.editingEqId or self.editingSceneItem then
        self:highlightEditingColliders(false)
        self.editingEqId = nil
        self.editingSceneItem = nil
        self.selectedColliderIdx = nil
    end
end

--- 高亮/取消高亮正在编辑的碰撞体
function M:highlightEditingColliders(on)
    if not self.editingEqId and not self.editingSceneItem then return end
    local nodes = self:_getColliderNodes()
    for i, colNode in ipairs(nodes) do
        local vizNode = colNode:GetChild("ColliderViz_" .. i, false)
        if vizNode then
            local model = vizNode:GetComponent("StaticModel")
            if model then
                if on then
                    -- 编辑模式：更亮的红色
                    model:SetMaterial(Helpers.makeLowpolyMatAlpha(1.0, 0.2, 0.15, 0.5, 0.0, 0.6))
                else
                    -- 恢复默认红色半透明
                    model:SetMaterial(Helpers.makeLowpolyMatAlpha(0.9, 0.15, 0.1, 0.35, 0.0, 0.8))
                end
            end
        end
    end
end

--- 选中指定碰撞体（高亮黄色）
function M:selectCollider(idx)
    -- 取消旧选中
    if self.selectedColliderIdx then
        self:setColliderHighlight(self.selectedColliderIdx, false)
    end

    self.selectedColliderIdx = idx

    -- 高亮新选中
    if idx then
        self:setColliderHighlight(idx, true)
    end
end

--- 设置碰撞体选中高亮
function M:setColliderHighlight(idx, on)
    if not self.editingEqId and not self.editingSceneItem then return end
    local nodes = self:_getColliderNodes()
    local colNode = nodes[idx]
    if not colNode then return end

    local vizNode = colNode:GetChild("ColliderViz_" .. idx, false)
    if not vizNode then return end
    local model = vizNode:GetComponent("StaticModel")
    if not model then return end

    if on then
        -- 选中：黄色半透明
        model:SetMaterial(Helpers.makeLowpolyMatAlpha(1.0, 0.9, 0.1, 0.6, 0.0, 0.5))
    else
        -- 编辑模式亮红
        model:SetMaterial(Helpers.makeLowpolyMatAlpha(1.0, 0.2, 0.15, 0.5, 0.0, 0.6))
    end
end

--- 为当前编辑目标添加碰撞体
---@param shapeIdx number  DEFAULT_COLLIDERS 中的索引 (1=box, 2=cylinder, 3=sphere)
---@return number|nil 新碰撞体索引
function M:addCollider(shapeIdx)
    if not self.editingEqId and not self.editingSceneItem then return nil end
    local def = M.DEFAULT_COLLIDERS[shapeIdx or 1]
    if not def then return nil end

    local colliderDef = {
        shape = def.shape,
        size = { table.unpack(def.size) },
        offset = { table.unpack(def.offset) },
    }

    local idx = self:_addColliderToTarget(colliderDef)
    if idx then
        -- 选中新添加的碰撞体
        self:selectCollider(idx)
    end
    return idx
end

--- 删除当前选中的碰撞体
function M:deleteSelectedCollider()
    if (not self.editingEqId and not self.editingSceneItem) or not self.selectedColliderIdx then
        return false
    end

    self:_removeColliderFromTarget(self.selectedColliderIdx)
    self.selectedColliderIdx = nil
    print("[ColliderEditor] 已删除碰撞体")
    return true
end

--- 获取当前编辑状态信息
function M:getEditInfo()
    if not self.editingEqId and not self.editingSceneItem then return nil end
    local count = self:_getColliderCount()
    return {
        eqId = self.editingEqId,
        sceneItem = self.editingSceneItem,
        colliderCount = count,
        selectedIdx = self.selectedColliderIdx,
    }
end

--- 是否正在编辑碰撞体
function M:isEditing()
    return self.editingEqId ~= nil or self.editingSceneItem ~= nil
end

return M
