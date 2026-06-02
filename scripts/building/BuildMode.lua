-- ============================================================================
-- building/BuildMode.lua — 建造模式状态机（精简版）
-- 子模块: SelectionManager / BlueprintVisuals / BuildPersistence
-- 状态: INACTIVE / IDLE / PLACING / SELECTED / MOVING / FLOOR_PLACING
-- ============================================================================

local EquipmentDB       = require("equipment.EquipmentDB")
local EquipmentManager  = require("equipment.EquipmentManager")
local Config            = require("config.GameConfig")
local Helpers           = require("utils.Helpers")
local TransformGizmo    = require("building.TransformGizmo")
local UndoManager       = require("building.UndoManager")
local ColliderEditor    = require("building.ColliderEditor")
local LightEditor       = require("building.LightEditor")
local SelectionManager  = require("building.SelectionManager")
local BlueprintVisuals  = require("building.BlueprintVisuals")
local BuildPersistence  = require("building.BuildPersistence")
local MapSeed           = require("building.MapSeed")
local SeedShare         = require("building.SeedShare")
local ObjectEditMode    = require("building.ObjectEditMode")
local EditModeUI        = require("building.EditModeUI")

local M = {}
M.__index = M

-- 状态常量
M.STATE_INACTIVE      = "INACTIVE"
M.STATE_IDLE          = "IDLE"
M.STATE_PLACING       = "PLACING"
M.STATE_SELECTED      = "SELECTED"
M.STATE_MOVING        = "MOVING"
M.STATE_FLOOR_PLACING = "FLOOR_PLACING"
M.STATE_EDITING       = "EDITING"

--- @param equipMgr table  EquipmentManager 实例
--- @param cameraNode Node 相机节点（含 Camera 组件）
--- @param scene Scene
--- @param camera25d table|nil Camera25D 实例（自由视角模式）
function M.new(equipMgr, cameraNode, scene, camera25d)
    local self = setmetatable({}, M)
    self.equipMgr = equipMgr
    self.cameraNode = cameraNode
    self.scene = scene
    self.camera25d = camera25d
    self.state = M.STATE_INACTIVE

    -- 放置状态
    self.placingTemplateId = nil
    self.ghostNode = nil
    self.ghostGx = -1
    self.ghostGz = -1
    self.ghostValid = false
    self.placingRotation = 0

    -- 移动状态
    self.movingEqId = nil
    self.moveGhostNode = nil

    -- 碰撞体/灯光编辑器
    self.colliderEditor = ColliderEditor.new(equipMgr)
    self.lightEditor = LightEditor.new(equipMgr)

    -- 撤销/重做
    self.undoMgr = UndoManager.new()

    -- 选择管理器（委托多选/单选/全选/复制/删除）
    self.selMgr = SelectionManager.new(equipMgr, scene, cameraNode, self.colliderEditor, self.lightEditor)
    self.selMgr:setGizmoCallback(function(action)
        self.undoMgr:record(action)
    end)

    -- 蓝图视觉（委托网格/环境/灯光线球）
    self.blueprintVisuals = BlueprintVisuals.new(scene, equipMgr)

    -- 碰撞体显隐切换回调（供 BuildToolbar 调用）
    self.onColliderToggle = function(visible)
        self.colliderEditor:setVisible(visible)
    end

    -- 鸽子节点引用
    self.pigeonNode = nil
    self.pigeonController = nil

    -- 地板扩展
    self.floorMgr = nil
    self.floorGhostNode = nil

    -- UI 回调
    self.onStateChange = nil
    self.onStatusText  = nil

    -- 物体编辑模式
    self.objectEditMode = ObjectEditMode.new(scene, camera25d, equipMgr, cameraNode)
    self.editModeUI = EditModeUI.new(self.objectEditMode)
    self.objectEditMode:setEditUI(self.editModeUI)
    self.objectEditMode:setUndoManager(self.undoMgr)
    self.objectEditMode.onExit = function()
        self:exitEditing()
    end

    return self
end

-- ============================================================================
-- 注入依赖
-- ============================================================================

--- 注入鸽子控制器
function M:setPigeonController(controller)
    self.pigeonController = controller
    self.pigeonNode = controller and controller:getNode() or nil
    self.selMgr:setPigeonRefs(controller, self.pigeonNode)
    self.blueprintVisuals:setPigeonController(controller)
    -- 编辑模式下隐藏鸽子
    if self.objectEditMode then
        self.objectEditMode:setPigeonNode(self.pigeonNode)
    end
end

--- 注入 FloorManager
function M:setFloorManager(floorMgr)
    self.floorMgr = floorMgr
end

function M:setWiringGraph(wiringGraph)
    self.wiringGraph = wiringGraph
end

--- 注入 SceneItemRegistry
function M:setSceneItemRegistry(registry)
    self.selMgr:setSceneItemRegistry(registry)
    self.blueprintVisuals:setSceneItemRegistry(registry)
    if self.colliderEditor then
        self.colliderEditor:setSceneItemRegistry(registry)
    end
    if self.lightEditor then
        self.lightEditor:setSceneItemRegistry(registry)
    end
end

-- ============================================================================
-- 状态查询/切换
-- ============================================================================

function M:getState() return self.state end
function M:isActive() return self.state ~= M.STATE_INACTIVE end

function M:toggle()
    if self.state == M.STATE_INACTIVE then
        self:enterIdle()
    else
        self:deactivate()
    end
end

function M:enterIdle()
    self:clearState()
    self.state = M.STATE_IDLE
    self:showBuildVisuals()
    self:notify("IDLE")
    self:setStatus("建造模式 | 点击模块放置 | 点击设备选中 | B 退出")
end

function M:deactivate()
    self:clearState()
    self:hideBuildVisuals()
    self.state = M.STATE_INACTIVE
    self:notify("INACTIVE")
    self:setStatus("")
end

--- 从工具栏选择模块开始放置
function M:startPlacing(templateId)
    if self.state == M.STATE_INACTIVE then return end
    self:clearState()
    self.state = M.STATE_PLACING
    self.placingTemplateId = templateId
    self.placingRotation = 0
    self.lastPlacedGx = nil
    self.lastPlacedGz = nil
    self.ghostNode = self.equipMgr:createGhost(templateId)
    self:notify("PLACING")
    local tmpl = EquipmentDB.get(templateId)
    self:setStatus("放置: " .. (tmpl and tmpl.name or templateId) .. " | 左键放置 | 右键/ESC 取消")
end

--- 取消当前操作回到 IDLE
function M:cancelAction()
    if self.state == M.STATE_PLACING or self.state == M.STATE_SELECTED
       or self.state == M.STATE_MOVING or self.state == M.STATE_FLOOR_PLACING then
        self.selMgr:deselectAll()
        if self.movingEqId then
            self.equipMgr:highlightEquip(self.movingEqId, false)
        end
        self:enterIdle()
    end
end

--- 进入物体编辑模式（TAB 键触发）
function M:enterEditing()
    if not self.selMgr then return end

    -- 确定编辑目标节点和信息
    local targetNode, targetInfo

    if self.selMgr.selectedEqId then
        local eq = self.equipMgr.equipments[self.selMgr.selectedEqId]
        if eq and eq.node then
            targetNode = eq.node
            targetInfo = { type = "equip", id = eq.id, name = eq.name or "Equipment" }
        end
    elseif self.selMgr.selectedSceneItem then
        local item = self.selMgr.selectedSceneItem
        if item and item.node then
            targetNode = item.node
            targetInfo = { type = "sceneItem", name = item.name or "SceneItem" }
        end
    end

    if not targetNode then
        self:setStatus("请先选中一个物体再按 TAB 进入编辑模式")
        return
    end

    -- 停止碰撞体/灯光编辑器
    self.colliderEditor:stopEditing()
    self.lightEditor:stopEditing()

    -- 分离 BuildMode 的 gizmo
    if self.selMgr.gizmo then
        self.selMgr.gizmo:detach()
    end

    -- 切换状态
    self.state = M.STATE_EDITING
    self.objectEditMode:enter(targetNode, targetInfo)
    self:notify("EDITING")
    self:setStatus("编辑模式: " .. (targetInfo.name or "?") .. " | TAB/ESC 退出")
end

--- 退出物体编辑模式（回到 SELECTED 或 IDLE）
function M:exitEditing()
    if self.state ~= M.STATE_EDITING then return end

    self.objectEditMode:exit()
    self:enterIdle()
end

--- 删除选中的设备或场景物品
function M:deleteSelected()
    self:deleteAllSelected()
end

--- 进入地板放置模式
function M:startFloorPlacing()
    if self.state == M.STATE_INACTIVE then return end
    if not self.floorMgr then return end
    self:clearState()
    self.state = M.STATE_FLOOR_PLACING
    self.floorMgr:showExpandFrame()
    self.floorGhostNode = self.equipMgr.roomBaseNode:CreateChild("FloorGhost")
    self.floorGhostNode.scale = Vector3(Config.Room.GRID_SIZE, 0.1, Config.Room.GRID_SIZE)
    -- 预创建四种状态材质（缓存，避免每帧 new Material 导致 WASM 内存溢出）
    self.floorGhostMats = {
        expand  = Helpers.makeLowpolyMatAlpha(0.3, 0.9, 0.4, 0.5, 0.0, 0.8),  -- 绿：可扩展
        occupy  = Helpers.makeLowpolyMatAlpha(0.3, 0.5, 0.9, 0.3, 0.0, 0.8),  -- 蓝：已有地板
        invalid = Helpers.makeLowpolyMatAlpha(0.9, 0.2, 0.15, 0.5, 0.0, 0.8), -- 红：无效位置
        erase   = Helpers.makeLowpolyMatAlpha(1.0, 0.15, 0.1, 0.7, 0.0, 0.8), -- 亮红：擦除中
    }
    local model = self.floorGhostNode:CreateComponent("StaticModel")
    model:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    model:SetMaterial(self.floorGhostMats.expand)
    model.castShadows = false
    self.floorGhostNode:SetEnabledRecursive(false)
    self:notify("FLOOR_PLACING")
    self:setStatus("地板扩展 | 左键刷填 | 右键删除 | 中键刷删 | ESC 取消")
end

--- 进入移动模式
function M:startMoving()
    if self.state ~= M.STATE_SELECTED or not self.selMgr.selectedEqId then return end
    local eq = self.equipMgr.equipments[self.selMgr.selectedEqId]
    if not eq then return end
    self.state = M.STATE_MOVING
    self.movingEqId = self.selMgr.selectedEqId
    self.selMgr.selectedEqId = nil
    self.moveGhostNode = self.equipMgr:createGhost(eq.templateId)
    self:notify("MOVING")
    self:setStatus("移动: " .. eq.name .. " | 左键确认 | 右键/ESC 取消")
end

-- ============================================================================
-- 射线投射 → 网格坐标
-- ============================================================================

---@return Vector3|nil
function M:getMouseHitY0()
    local camera = self.cameraNode:GetComponent("Camera")
    if not camera then return nil end
    local gw = graphics:GetWidth()
    local gh = graphics:GetHeight()
    if gw <= 0 or gh <= 0 then return nil end
    local mx = input.mousePosition.x
    local my = input.mousePosition.y
    local ray = camera:GetScreenRay(mx / gw, my / gh)
    if math.abs(ray.direction.y) < 0.0001 then return nil end
    local t = -ray.origin.y / ray.direction.y
    if t < 0 then return nil end
    return ray.origin + ray.direction * t
end

function M:getMouseGridPos()
    local hit = self:getMouseHitY0()
    if not hit then return nil, nil end
    return EquipmentManager.worldToGrid(hit.x, hit.z)
end

function M:getMouseFloorGridPos()
    local hit = self:getMouseHitY0()
    if not hit then return nil, nil end
    return EquipmentManager.worldToFloorGrid(hit.x, hit.z)
end

function M:getMouseEquip()
    return self.equipMgr:raycastEquip(self.cameraNode)
end

-- ============================================================================
-- 每帧更新
-- ============================================================================

function M:update(dt)
    if self.state == M.STATE_INACTIVE then return end

    -- 编辑模式独占更新（ESC/TAB 由 ObjectEditMode 自行处理）
    if self.state == M.STATE_EDITING then
        self.objectEditMode:update(dt)
        return
    end

    if input:GetKeyPress(KEY_ESCAPE) then
        self:cancelAction()
        return
    end

    if input:GetKeyPress(KEY_C) then
        local vis = self.colliderEditor:toggleVisible()
        self:setStatus("碰撞体显示: " .. (vis and "ON" or "OFF"))
        return
    end

    -- Ctrl 快捷键
    local ctrlDown = input:GetQualifierDown(QUAL_CTRL)
    if ctrlDown then
        if input:GetKeyPress(KEY_Z) then self.undoMgr:undo(); return end
        if input:GetKeyPress(KEY_Y) then self.undoMgr:redo(); return end
        if input:GetKeyPress(KEY_S) then self:saveLayout(); return end
        if input:GetKeyPress(KEY_D) then self:duplicateSelected(); return end
        if input:GetKeyPress(KEY_A) then self:selectAll(); return end
    end

    if self.state == M.STATE_IDLE then
        self:updateIdle(dt)
    elseif self.state == M.STATE_PLACING then
        self:updatePlacing(dt)
    elseif self.state == M.STATE_SELECTED then
        self:updateSelected(dt)
    elseif self.state == M.STATE_MOVING then
        self:updateMoving(dt)
    elseif self.state == M.STATE_FLOOR_PLACING then
        self:updateFloorPlacing(dt)
    end

    -- 绘制灯光线球
    self.blueprintVisuals:drawLightSpheres()
end

-- ============================================================================
-- 状态更新
-- ============================================================================

function M:updateIdle(dt)
    local shiftDown = input:GetQualifierDown(QUAL_SHIFT)
    if input:GetMouseButtonPress(MOUSEB_LEFT) then
        local eq = self:getMouseEquip()
        if eq then
            if shiftDown then
                if self.selMgr.selectedEqIds[eq.id] then
                    self.selMgr:removeFromSelection(eq.id)
                else
                    self.selMgr:addToSelection(eq.id)
                end
                if self.selMgr:getSelectionCount() > 0 then
                    self.state = M.STATE_SELECTED
                    self:notify("SELECTED")
                end
                self:updateSelectionStatus()
            else
                self.selMgr:selectEquip(eq.id)
                self.state = M.STATE_SELECTED
                self:notify("SELECTED")
                self:updateSelectionStatus()
            end
            return
        end
        -- 射线检测场景物品
        local registry = self.selMgr.sceneItemRegistry
        if registry then
            local item = registry:raycastFind(self.cameraNode)
            if item then
                if shiftDown then
                    if self.selMgr.selectedSceneItems[item] then
                        self.selMgr:removeFromSelectionSceneItem(item)
                    else
                        self.selMgr:addSceneItemToSelection(item)
                    end
                    if self.selMgr:getSelectionCount() > 0 then
                        self.state = M.STATE_SELECTED
                        self:notify("SELECTED")
                    end
                    self:updateSelectionStatus()
                else
                    self.selMgr:selectSceneItem(item)
                    self.state = M.STATE_SELECTED
                    self:notify("SELECTED")
                    self:updateSelectionStatus()
                end
                return
            end
        end
    end
end

function M:updatePlacing(dt)
    if input:GetKeyPress(KEY_R) then
        self.placingRotation = (self.placingRotation + 90) % 360
        print("[BuildMode] 旋转: " .. self.placingRotation .. "°")
    end

    local gx, gz = self:getMouseGridPos()
    if gx and self.placingTemplateId then
        self.ghostGx = gx
        self.ghostGz = gz
        self.ghostValid = self.equipMgr:canPlace(self.placingTemplateId, gx, gz, nil, self.placingRotation)
        self.equipMgr:updateGhost(self.ghostNode, self.placingTemplateId, gx, gz, self.ghostValid, self.placingRotation)
    end

    if input:GetMouseButtonDown(MOUSEB_LEFT) then
        if self.ghostValid and self.placingTemplateId then
            local newPos = (self.ghostGx ~= self.lastPlacedGx or self.ghostGz ~= self.lastPlacedGz)
            if newPos then
                local eq = self.equipMgr:place(self.placingTemplateId, self.ghostGx, self.ghostGz, self.placingRotation, { skipCost = true })
                if eq then
                    if eq.category ~= EquipmentDB.Category.BUILDING then
                        self.equipMgr:toggleEquipment(eq.id)
                    end
                    self.lastPlacedGx = self.ghostGx
                    self.lastPlacedGz = self.ghostGz
                    print("[BuildMode] 放置成功: " .. eq.name .. " (" .. self.placingRotation .. "°)")
                end
            end
        end
    end
end

function M:updateSelected(dt)
    local shiftDown = input:GetQualifierDown(QUAL_SHIFT)

    if input:GetKeyPress(KEY_DELETE) or input:GetKeyPress(KEY_BACKSPACE) then
        self:deleteAllSelected()
        return
    end

    -- 碰撞体编辑快捷键（仅单选时可用）
    if self.selMgr:getSelectionCount() == 1 and (self.selMgr.selectedEqId or self.selMgr.selectedSceneItem) then
        if input:GetKeyPress(KEY_1) then self.colliderEditor:addCollider(1); self:setStatus("添加方形碰撞体"); return end
        if input:GetKeyPress(KEY_2) then self.colliderEditor:addCollider(2); self:setStatus("添加圆柱碰撞体"); return end
        if input:GetKeyPress(KEY_3) then self.colliderEditor:addCollider(3); self:setStatus("添加球形碰撞体"); return end
        if input:GetKeyPress(KEY_X) then
            if self.colliderEditor:deleteSelectedCollider() then self:setStatus("已删除碰撞体") end
            return
        end
        if input:GetKeyPress(KEY_BACKQUOTE) then
            local info = self.colliderEditor:getEditInfo()
            if info and info.colliderCount > 0 then
                local nextIdx = ((info.selectedIdx or 0) % info.colliderCount) + 1
                self.colliderEditor:selectCollider(nextIdx)
                self:setStatus("碰撞体 #" .. nextIdx .. "/" .. info.colliderCount)
            end
            return
        end
        -- TAB → 进入物体编辑模式
        if input:GetKeyPress(KEY_TAB) then
            self:enterEditing()
            return
        end
    end

    -- W/E/R 切换 Gizmo 模式（仅单选时有效）
    local gizmo = self.selMgr.gizmo
    if gizmo and self.selMgr:getSelectionCount() == 1 then
        local modeChanged = false
        if input:GetKeyPress(KEY_W) then gizmo:setMode(TransformGizmo.MODE_TRANSLATE); modeChanged = true
        elseif input:GetKeyPress(KEY_E) then gizmo:setMode(TransformGizmo.MODE_SCALE); modeChanged = true
        elseif input:GetKeyPress(KEY_R) then gizmo:setMode(TransformGizmo.MODE_ROTATE); modeChanged = true
        end
        if modeChanged then self:updateSelectionStatus() end

        local consumed = gizmo:update(dt)
        if consumed then return end
    end

    -- 右键取消
    if input:GetMouseButtonPress(MOUSEB_RIGHT) then
        self.selMgr:deselectAll()
        self:enterIdle()
        return
    end

    -- 左键点击
    if input:GetMouseButtonPress(MOUSEB_LEFT) then
        local eq = self:getMouseEquip()
        if eq then
            if shiftDown then
                if self.selMgr.selectedEqIds[eq.id] then
                    self.selMgr:removeFromSelection(eq.id)
                else
                    self.selMgr:addToSelection(eq.id)
                end
                if self.selMgr:getSelectionCount() == 0 then
                    self:enterIdle()
                else
                    self:updateSelectionStatus()
                end
            else
                self.selMgr:selectEquip(eq.id)
                self:updateSelectionStatus()
            end
            return
        end
        local registry = self.selMgr.sceneItemRegistry
        if registry then
            local item = registry:raycastFind(self.cameraNode)
            if item then
                if shiftDown then
                    if self.selMgr.selectedSceneItems[item] then
                        self.selMgr:removeFromSelectionSceneItem(item)
                    else
                        self.selMgr:addSceneItemToSelection(item)
                    end
                    if self.selMgr:getSelectionCount() == 0 then
                        self:enterIdle()
                    else
                        self:updateSelectionStatus()
                    end
                else
                    self.selMgr:selectSceneItem(item)
                    self:updateSelectionStatus()
                end
                return
            end
        end
        -- 点击空地
        self.selMgr:deselectAll()
        self:enterIdle()
    end
end

function M:updateMoving(dt)
    local gx, gz = self:getMouseGridPos()
    if gx and self.movingEqId then
        local eq = self.equipMgr.equipments[self.movingEqId]
        if eq then
            local valid = self.equipMgr:canPlace(eq.templateId, gx, gz, self.movingEqId, eq.rotation or 0)
            self.equipMgr:updateGhost(self.moveGhostNode, eq.templateId, gx, gz, valid, eq.rotation)
            self.ghostGx = gx
            self.ghostGz = gz
            self.ghostValid = valid
        end
    end
    if input:GetMouseButtonPress(MOUSEB_LEFT) then
        if self.ghostValid and self.movingEqId then
            self.equipMgr:move(self.movingEqId, self.ghostGx, self.ghostGz)
            self.equipMgr:highlightEquip(self.movingEqId, false)
            self:cleanupGhost()
            self.movingEqId = nil
            self:enterIdle()
        end
    end
end

function M:updateFloorPlacing(dt)
    if not self.floorMgr then self:enterIdle(); return end
    self.floorMgr:drawExpandFrame()

    local gx, gz = self:getMouseFloorGridPos()
    if gx and self.floorGhostNode then
        local hasFloor = self.floorMgr:hasFloor(gx, gz)
        local canExpand = self.floorMgr:isExpandCell(gx, gz)
        local wx, wz = self.floorMgr:gridToWorld(gx, gz)
        self.floorGhostNode.position = Vector3(wx, -0.02, wz)
        self.floorGhostNode:SetEnabledRecursive(true)

        local midDown = input:GetMouseButtonDown(MOUSEB_MIDDLE)
        local mats = self.floorGhostMats
        local model = self.floorGhostNode:GetComponent("StaticModel")
        if model and mats then
            if midDown and hasFloor then
                model:SetMaterial(mats.erase)
            elseif canExpand then
                model:SetMaterial(mats.expand)
            elseif hasFloor then
                model:SetMaterial(mats.occupy)
            else
                model:SetMaterial(mats.invalid)
            end
        end

        -- 左键按住：连续刷放置地板
        if input:GetMouseButtonDown(MOUSEB_LEFT) and canExpand then
            self.floorMgr:addFloor(gx, gz)
            self.floorMgr:showExpandFrame()
        end
        -- 右键单击：删除单个地板
        if input:GetMouseButtonPress(MOUSEB_RIGHT) and hasFloor then
            self.floorMgr:removeFloor(gx, gz)
            self.floorMgr:showExpandFrame()
        end
        -- 中键按住：连续刷删除地板
        if input:GetMouseButtonDown(MOUSEB_MIDDLE) and hasFloor then
            self.floorMgr:removeFloor(gx, gz)
            self.floorMgr:showExpandFrame()
        end
    end
end

-- ============================================================================
-- 批量操作代理（委托给 SelectionManager）
-- ============================================================================

function M:selectAll()
    if self.state == M.STATE_INACTIVE then return end
    local count = self.selMgr:selectAll()
    if count > 0 then
        self.state = M.STATE_SELECTED
        self:notify("SELECTED")
        self:updateSelectionStatus()
    end
end

function M:duplicateSelected()
    if self.state ~= M.STATE_SELECTED then return end
    local count = self.selMgr:duplicateSelected()
    if count > 0 then
        self.state = M.STATE_SELECTED
        self:notify("SELECTED")
        self:updateSelectionStatus()
        self:setStatus("已复制 " .. count .. " 个设备")
    else
        self:setStatus("无可复制的设备")
    end
end

function M:deleteAllSelected()
    if self.state ~= M.STATE_SELECTED then return end
    local deleted = self.selMgr:deleteAllSelected()
    -- 同步鸽子引用
    if not self.selMgr.pigeonController then
        self.pigeonController = nil
        self.pigeonNode = nil
    end
    print("[BuildMode] 批量删除: " .. deleted .. " 个对象")
    self:enterIdle()
end

-- ============================================================================
-- 状态栏更新
-- ============================================================================

function M:updateSelectionStatus()
    local count = self.selMgr:getSelectionCount()
    if count == 0 then
        self:setStatus("建造模式 | 点击模块放置 | 点击设备选中 | B 退出")
    elseif count == 1 then
        if self.selMgr.selectedEqId then
            local eq = self.equipMgr.equipments[self.selMgr.selectedEqId]
            local modeLabel = self.selMgr:getGizmoModeLabel()
            self:setStatus("已选中: " .. (eq and eq.name or "?") .. " | " .. modeLabel .. " | Del 删除 | ESC 取消")
        elseif self.selMgr.selectedSceneItem then
            local item = self.selMgr.selectedSceneItem
            local delText = item.canDelete and " | Del 删除" or ""
            self:setStatus("已选中: " .. (item.name or "?") .. delText .. " | ESC 取消")
        end
    else
        self:setStatus("已选中 " .. count .. " 个对象 | Del 批量删除 | Ctrl+D 复制 | 右键取消")
    end
end

-- ============================================================================
-- 保存/加载代理
-- ============================================================================

function M:saveLayout()
    local n = BuildPersistence.save(self.equipMgr)
    self:setStatus("已保存! (" .. n .. " 个设备)")
end

function M:loadLayout()
    return BuildPersistence.load(self.equipMgr)
end

--- 导出地图种子
---@return string|nil 种子字符串
function M:exportSeed()
    if not self.floorMgr then
        self:setStatus("导出失败: 未初始化地板管理器")
        return nil
    end
    local seedStr = MapSeed.export(self.floorMgr, self.equipMgr, self.wiringGraph)
    self:setStatus("地图种子已导出!")
    return seedStr
end

--- 导入地图种子
---@param seedStr string 种子字符串
---@return boolean
function M:importSeed(seedStr)
    if not self.floorMgr then
        self:setStatus("导入失败: 未初始化地板管理器")
        return false
    end
    self:clearState()
    local ok, err = MapSeed.import(seedStr, self.floorMgr, self.equipMgr, self.wiringGraph)
    if ok then
        self:setStatus("地图种子已导入!")
        self:enterIdle()
    else
        self:setStatus("导入失败: " .. (err or "未知错误"))
    end
    return ok
end

--- 云端导出：上传种子到云端，生成 11 位分享码
---@param callbacks table { onSuccess = function(code), onError = function(msg) }
function M:cloudExportSeed(callbacks)
    if not self.floorMgr then
        self:setStatus("导出失败: 未初始化地板管理器")
        if callbacks and callbacks.onError then callbacks.onError("未初始化") end
        return
    end
    self:setStatus("正在上传...")
    SeedShare.upload(self.floorMgr, self.equipMgr, {
        onSuccess = function(code)
            self:setStatus("分享码: " .. code)
            if callbacks and callbacks.onSuccess then callbacks.onSuccess(code) end
        end,
        onError = function(msg)
            self:setStatus("上传失败: " .. msg)
            if callbacks and callbacks.onError then callbacks.onError(msg) end
        end,
    }, self.wiringGraph)
end

--- 云端导入：用 11 位分享码从云端下载种子并还原
---@param code string 11 位数字码
---@param callbacks table { onSuccess = function(), onError = function(msg) }
function M:cloudImportSeed(code, callbacks)
    if not self.floorMgr then
        self:setStatus("导入失败: 未初始化地板管理器")
        if callbacks and callbacks.onError then callbacks.onError("未初始化") end
        return
    end
    self:setStatus("正在下载...")
    self:clearState()
    SeedShare.download(code, self.floorMgr, self.equipMgr, {
        onSuccess = function()
            self:setStatus("地图已导入!")
            self:enterIdle()
            if callbacks and callbacks.onSuccess then callbacks.onSuccess() end
        end,
        onError = function(msg)
            self:setStatus("导入失败: " .. msg)
            if callbacks and callbacks.onError then callbacks.onError(msg) end
        end,
    }, self.wiringGraph)
end

-- ============================================================================
-- 视觉辅助代理
-- ============================================================================

function M:showBuildVisuals()
    self.blueprintVisuals:enter()
    if self.camera25d and self.camera25d.enterFreeMode then
        self.camera25d:enterFreeMode()
    end
end

function M:hideBuildVisuals()
    self.blueprintVisuals:exit()
    if self.camera25d and self.camera25d.exitFreeMode then
        self.camera25d:exitFreeMode()
    end
end

function M:setBlueprintBgColor(color)
    self.blueprintVisuals:setBlueprintBgColor(color)
end

-- ============================================================================
-- 公开访问（保持外部 API 兼容）
-- ============================================================================

--- 获取选中设备/物品信息（供 UI 显示）
function M:getSelectedInfo()
    return self.selMgr:getSelectedInfo()
end

--- 切换碰撞体全局显隐
function M:toggleColliders()
    return self.colliderEditor:toggleVisible()
end

-- 兼容属性: 外部可能直接读 selectedEqId / selectedSceneItem / gizmo
-- 通过 __index 元方法透传到 selMgr
local _origIndex = M.__index
M.__index = function(t, k)
    if k == "selectedEqId" then return t.selMgr and t.selMgr.selectedEqId end
    if k == "selectedSceneItem" then return t.selMgr and t.selMgr.selectedSceneItem end
    if k == "selectedEqIds" then return t.selMgr and t.selMgr.selectedEqIds end
    if k == "selectedSceneItems" then return t.selMgr and t.selMgr.selectedSceneItems end
    if k == "gizmo" then return t.selMgr and t.selMgr.gizmo end
    return _origIndex[k]
end

-- ============================================================================
-- 内部工具
-- ============================================================================

function M:clearState()
    -- 如果在编辑模式中，先退出
    if self.objectEditMode and self.objectEditMode:isActive() then
        self.objectEditMode:exit()
    end
    self:cleanupGhost()
    self.colliderEditor:stopEditing()
    self.lightEditor:stopEditing()
    self.selMgr:deselectAll()
    if self.movingEqId then
        self.equipMgr:highlightEquip(self.movingEqId, false)
        self.movingEqId = nil
    end
    self.placingTemplateId = nil
    self.lastPlacedGx = nil
    self.lastPlacedGz = nil
    if self.floorGhostNode then
        self.floorGhostNode:Remove()
        self.floorGhostNode = nil
    end
    self.floorGhostMats = nil
    if self.floorMgr then
        self.floorMgr:hideExpandFrame()
    end
end

function M:cleanupGhost()
    if self.ghostNode then
        self.equipMgr:removeGhost(self.ghostNode)
        self.ghostNode = nil
    end
    if self.moveGhostNode then
        self.equipMgr:removeGhost(self.moveGhostNode)
        self.moveGhostNode = nil
    end
end

function M:notify(state)
    if self.onStateChange then self.onStateChange(state) end
end

function M:setStatus(text)
    if self.onStatusText then self.onStatusText(text) end
end

return M
