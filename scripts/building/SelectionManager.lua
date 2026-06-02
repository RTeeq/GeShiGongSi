-- ============================================================================
-- building/SelectionManager.lua — 多选/单选管理器
-- 从 BuildMode.lua 拆分: 选中、取消选中、多选、全选、复制、删除
-- ============================================================================

local TransformGizmo = require("building.TransformGizmo")

local M = {}
M.__index = M

--- @param equipMgr table  EquipmentManager
--- @param scene Scene
--- @param cameraNode Node
--- @param colliderEditor table
--- @param lightEditor table
function M.new(equipMgr, scene, cameraNode, colliderEditor, lightEditor)
    local self = setmetatable({}, M)
    self.equipMgr = equipMgr
    self.scene = scene
    self.cameraNode = cameraNode
    self.colliderEditor = colliderEditor
    self.lightEditor = lightEditor

    -- 单选引用（供 Gizmo 附着）
    self.selectedEqId = nil
    self.selectedSceneItem = nil

    -- 多选集合
    self.selectedEqIds = {}         -- { [eqId] = true }
    self.selectedSceneItems = {}    -- { [item] = true }

    -- 场景物品注册表（外部注入）
    self.sceneItemRegistry = nil

    -- 变换 Gizmo
    self.gizmo = TransformGizmo.new(scene, cameraNode)

    -- 外部引用（蓝图模式删除鸽子时需要）
    self.pigeonController = nil
    self.pigeonNode = nil

    return self
end

--- 注入 SceneItemRegistry
function M:setSceneItemRegistry(registry)
    self.sceneItemRegistry = registry
end

--- 注入鸽子引用
function M:setPigeonRefs(controller, node)
    self.pigeonController = controller
    self.pigeonNode = node
end

--- 设置 Gizmo 变换完成回调
function M:setGizmoCallback(onTransformComplete)
    self.gizmo.onTransformComplete = onTransformComplete
end

-- ============================================================================
-- 单选
-- ============================================================================

--- 选中设备（单选：先清空已有选中，再选中此设备）
function M:selectEquip(eqId)
    self:deselectAll()
    self.selectedEqIds[eqId] = true
    self.selectedEqId = eqId
    self.selectedSceneItem = nil
    self.equipMgr:highlightEquip(eqId, true)
    local eq = self.equipMgr.equipments[eqId]
    if eq and eq.node and self.gizmo then
        self.gizmo:attachTo(eq.node)
    end
    self.colliderEditor:startEditing(eqId)
    self.lightEditor:startEditing(eqId)
end

--- 选中场景物品（单选）
function M:selectSceneItem(item)
    self:deselectAll()
    self.selectedSceneItems[item] = true
    self.selectedSceneItem = item
    self.selectedEqId = nil
    if self.sceneItemRegistry then
        self.sceneItemRegistry:highlightItem(item, true)
    end
    if item.node and self.gizmo then
        self.gizmo:attachTo(item.node)
    end
    self.colliderEditor:startEditingSceneItem(item)
    self.lightEditor:startEditingSceneItem(item)
end

-- ============================================================================
-- 多选
-- ============================================================================

--- 添加设备到多选集合
function M:addToSelection(eqId)
    self.selectedEqIds[eqId] = true
    self.equipMgr:highlightEquip(eqId, true)
    self.selectedEqId = eqId
    self.selectedSceneItem = nil
    self:updateGizmoForSelection()
end

--- 添加场景物品到多选集合
function M:addSceneItemToSelection(item)
    self.selectedSceneItems[item] = true
    if self.sceneItemRegistry then
        self.sceneItemRegistry:highlightItem(item, true)
    end
    self.selectedSceneItem = item
    self.selectedEqId = nil
    self:updateGizmoForSelection()
end

--- 从多选集合移除设备
function M:removeFromSelection(eqId)
    if self.selectedEqIds[eqId] then
        self.selectedEqIds[eqId] = nil
        self.equipMgr:highlightEquip(eqId, false)
        if self.selectedEqId == eqId then
            self.selectedEqId = nil
        end
        self:updateGizmoForSelection()
    end
end

--- 从多选集合移除场景物品
function M:removeFromSelectionSceneItem(item)
    if self.selectedSceneItems[item] then
        self.selectedSceneItems[item] = nil
        if self.sceneItemRegistry then
            self.sceneItemRegistry:highlightItem(item, false)
        end
        if self.selectedSceneItem == item then
            self.selectedSceneItem = nil
        end
        self:updateGizmoForSelection()
    end
end

-- ============================================================================
-- 取消选中
-- ============================================================================

--- 取消所有选中
function M:deselectAll()
    for eqId in pairs(self.selectedEqIds) do
        self.equipMgr:highlightEquip(eqId, false)
    end
    self.selectedEqIds = {}
    for item in pairs(self.selectedSceneItems) do
        if self.sceneItemRegistry then
            self.sceneItemRegistry:highlightItem(item, false)
        end
    end
    self.selectedSceneItems = {}
    self.selectedEqId = nil
    self.selectedSceneItem = nil
    self.colliderEditor:stopEditing()
    self.lightEditor:stopEditing()
    if self.gizmo then
        self.gizmo:detach()
    end
end

-- ============================================================================
-- 查询
-- ============================================================================

--- 获取当前多选总数
function M:getSelectionCount()
    local n = 0
    for _ in pairs(self.selectedEqIds) do n = n + 1 end
    for _ in pairs(self.selectedSceneItems) do n = n + 1 end
    return n
end

--- 获取选中设备/物品信息（供 UI 显示）
function M:getSelectedInfo()
    if self.selectedEqId then
        local EquipmentDB = require("equipment.EquipmentDB")
        local eq = self.equipMgr.equipments[self.selectedEqId]
        if not eq then return nil end
        local tmpl = EquipmentDB.get(eq.templateId)
        return {
            type = "equipment",
            name = eq.name,
            desc = tmpl and tmpl.desc or "",
            gridX = eq.gridX,
            gridZ = eq.gridZ,
            gridW = eq.gridW,
            gridD = eq.gridD,
            enabled = eq.enabled,
            templateId = eq.templateId,
        }
    elseif self.selectedSceneItem then
        local item = self.selectedSceneItem
        local pos = item.node and item.node.position or Vector3.ZERO
        return {
            type = "sceneItem",
            name = item.name or "未命名",
            category = item.category or "unknown",
            canDelete = item.canDelete,
            posX = pos.x,
            posY = pos.y,
            posZ = pos.z,
        }
    end
    return nil
end

-- ============================================================================
-- 批量操作
-- ============================================================================

--- 全选所有设备和场景物品
function M:selectAll()
    self:deselectAll()
    for eqId, eq in pairs(self.equipMgr.equipments) do
        self.selectedEqIds[eqId] = true
        self.equipMgr:highlightEquip(eqId, true)
    end
    if self.sceneItemRegistry and self.sceneItemRegistry.items then
        for _, item in ipairs(self.sceneItemRegistry.items) do
            self.selectedSceneItems[item] = true
            self.sceneItemRegistry:highlightItem(item, true)
        end
    end
    local count = self:getSelectionCount()
    if count > 0 then
        if self.gizmo then self.gizmo:detach() end
        self.colliderEditor:stopEditing()
        self.lightEditor:stopEditing()
        print("[SelectionMgr] 全选: " .. count .. " 个对象")
    end
    return count
end

--- 原地复制当前选中的所有设备
--- @return number 复制的数量, table 新设备ID列表
function M:duplicateSelected()
    local duplicated = 0
    local newEqIds = {}

    for eqId in pairs(self.selectedEqIds) do
        local eq = self.equipMgr.equipments[eqId]
        if eq then
            local offsetGx = eq.gridX + 2
            local offsetGz = eq.gridZ
            local newEq = self.equipMgr:place(eq.templateId, offsetGx, offsetGz, eq.rotation or 0)
            if newEq then
                if eq.node and newEq.node then
                    newEq.node.scale = eq.node.scale
                end
                duplicated = duplicated + 1
                table.insert(newEqIds, newEq.id)
                print("[SelectionMgr] 复制设备: " .. eq.name)
            end
        end
    end

    -- 复制完成后选中新副本
    if duplicated > 0 then
        self:deselectAll()
        for _, newId in ipairs(newEqIds) do
            self.selectedEqIds[newId] = true
            self.equipMgr:highlightEquip(newId, true)
        end
        self.selectedEqId = newEqIds[#newEqIds]
        self:updateGizmoForSelection()
    end

    return duplicated, newEqIds
end

--- 删除所有选中的设备和场景物品
--- @return number 删除的数量
function M:deleteAllSelected()
    local deleted = 0

    local eqIdsToDelete = {}
    for eqId in pairs(self.selectedEqIds) do
        table.insert(eqIdsToDelete, eqId)
    end
    for _, eqId in ipairs(eqIdsToDelete) do
        self.equipMgr:remove(eqId)
        deleted = deleted + 1
    end

    local itemsToDelete = {}
    for item in pairs(self.selectedSceneItems) do
        if item.canDelete then
            table.insert(itemsToDelete, item)
        end
    end
    for _, item in ipairs(itemsToDelete) do
        if self.sceneItemRegistry then
            local isPigeon = (self.pigeonNode and item.node == self.pigeonNode)
            self.sceneItemRegistry:removeItem(item)
            if isPigeon then
                self.pigeonController = nil
                self.pigeonNode = nil
            end
            deleted = deleted + 1
        end
    end

    -- 清空选中集合
    self.selectedEqIds = {}
    self.selectedSceneItems = {}
    self.selectedEqId = nil
    self.selectedSceneItem = nil
    if self.gizmo then self.gizmo:detach() end
    self.colliderEditor:stopEditing()
    self.lightEditor:stopEditing()

    print("[SelectionMgr] 批量删除: " .. deleted .. " 个对象")
    return deleted
end

-- ============================================================================
-- 内部: Gizmo/编辑器联动
-- ============================================================================

--- 根据多选状态更新 Gizmo 和编辑器
function M:updateGizmoForSelection()
    local count = self:getSelectionCount()
    if count == 0 then
        if self.gizmo then self.gizmo:detach() end
        self.colliderEditor:stopEditing()
        self.lightEditor:stopEditing()
    elseif count == 1 then
        if self.selectedEqId then
            local eq = self.equipMgr.equipments[self.selectedEqId]
            if eq and eq.node and self.gizmo then
                self.gizmo:attachTo(eq.node)
            end
            self.colliderEditor:startEditing(self.selectedEqId)
            self.lightEditor:startEditing(self.selectedEqId)
        elseif self.selectedSceneItem then
            local item = self.selectedSceneItem
            if item.node and self.gizmo then
                self.gizmo:attachTo(item.node)
            end
            self.colliderEditor:startEditingSceneItem(item)
            self.lightEditor:startEditingSceneItem(item)
        end
    else
        if self.gizmo then self.gizmo:detach() end
        self.colliderEditor:stopEditing()
        self.lightEditor:stopEditing()
    end
end

--- 获取 Gizmo 当前模式标签（供状态栏显示）
function M:getGizmoModeLabel()
    if not self.gizmo then return "" end
    local modeKey = self.gizmo:getMode()
    if modeKey == "translate" then return "移动(W)"
    elseif modeKey == "scale" then return "缩放(E)"
    elseif modeKey == "rotate" then return "旋转(R)"
    end
    return ""
end

return M
