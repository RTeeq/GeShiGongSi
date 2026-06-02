-- ============================================================================
-- building/LightEditor.lua — 灯光编辑器
-- 功能：统一路由设备灯光和场景物品灯光的属性读写
-- 架构参考 ColliderEditor：内部路由模式（设备 vs 场景物品）
-- ============================================================================

local M = {}
M.__index = M

--- @param equipMgr table EquipmentManager 实例
function M.new(equipMgr)
    local self = setmetatable({}, M)
    self.equipMgr = equipMgr
    self.sceneItemReg = nil         -- SceneItemRegistry 实例（外部注入）
    self.editingEqId = nil          -- 当前编辑灯光的设备 ID
    self.editingSceneItem = nil     -- 当前编辑灯光的场景物品
    return self
end

--- 注入 SceneItemRegistry
function M:setSceneItemRegistry(reg)
    self.sceneItemReg = reg
end

-- ============================================================================
-- 内部路由：获取当前编辑目标的 Light 组件
-- ============================================================================

--- 获取当前编辑目标的 Light 组件
---@return Light|nil
function M:_getLight()
    if self.editingEqId then
        return self.equipMgr:getLightComponent(self.editingEqId)
    elseif self.editingSceneItem then
        local node = self.editingSceneItem.node
        if not node then return nil end
        -- 场景物品：直接在节点上查找 Light 组件
        local light = node:GetComponent("Light")
        if light then return light end
        -- 可能 Light 在子节点上
        local n = node:GetNumChildren(false)
        for i = 0, n - 1 do
            local child = node:GetChild(i)
            light = child:GetComponent("Light")
            if light then return light end
        end
    end
    return nil
end

--- 检查当前编辑目标是否有灯光
---@return boolean
function M:_hasLight()
    return self:_getLight() ~= nil
end

-- ============================================================================
-- 公开接口
-- ============================================================================

--- 开始编辑某个设备的灯光
function M:startEditing(eqId)
    self:stopEditing()
    if not self.equipMgr:isLightEquipment(eqId) then return end
    self.editingEqId = eqId
    self.editingSceneItem = nil
end

--- 开始编辑某个场景物品的灯光
function M:startEditingSceneItem(item)
    self:stopEditing()
    if not item or not item.isLight then return end
    self.editingSceneItem = item
    self.editingEqId = nil
end

--- 停止编辑
function M:stopEditing()
    self.editingEqId = nil
    self.editingSceneItem = nil
end

--- 是否正在编辑灯光
function M:isEditing()
    return self:_hasLight()
end

--- 获取当前灯光属性（供 UI 读取）
---@return table|nil  { color={r,g,b}, brightness, range, castShadows }
function M:getLightInfo()
    local light = self:_getLight()
    if not light then return nil end
    return {
        color = { light.color.r, light.color.g, light.color.b },
        brightness = light.brightness,
        range = light.range,
        castShadows = light.castShadows,
    }
end

--- 设置灯光颜色
---@param r number 0-1
---@param g number 0-1
---@param b number 0-1
function M:setColor(r, g, b)
    if self.editingEqId then
        self.equipMgr:setLightProperty(self.editingEqId, "color", { r, g, b })
    elseif self.editingSceneItem then
        local light = self:_getLight()
        if light then light.color = Color(r, g, b) end
    end
end

--- 设置灯光亮度
---@param value number
function M:setBrightness(value)
    if self.editingEqId then
        self.equipMgr:setLightProperty(self.editingEqId, "brightness", value)
    elseif self.editingSceneItem then
        local light = self:_getLight()
        if light then light.brightness = value end
    end
end

--- 设置灯光范围
---@param value number
function M:setRange(value)
    if self.editingEqId then
        self.equipMgr:setLightProperty(self.editingEqId, "range", value)
    elseif self.editingSceneItem then
        local light = self:_getLight()
        if light then light.range = value end
    end
end

--- 设置灯光是否投射阴影
---@param value boolean
function M:setCastShadows(value)
    if self.editingEqId then
        self.equipMgr:setLightProperty(self.editingEqId, "castShadows", value)
    elseif self.editingSceneItem then
        local light = self:_getLight()
        if light then light.castShadows = value end
    end
end

--- 获取编辑状态信息
function M:getEditInfo()
    if not self.editingEqId and not self.editingSceneItem then return nil end
    local light = self:_getLight()
    if not light then return nil end
    return {
        eqId = self.editingEqId,
        sceneItem = self.editingSceneItem,
        hasLight = true,
    }
end

return M
