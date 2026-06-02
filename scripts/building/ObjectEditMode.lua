-- ============================================================================
-- building/ObjectEditMode.lua — Blender 风格物体编辑模式
-- 功能: 物体隔离显示、轨道相机、子节点选择、变换/材质编辑
-- ============================================================================

local TransformGizmo = require("building.TransformGizmo")
local MeshEditor     = require("building.MeshEditor")
local Helpers        = require("utils.Helpers")

local M = {}
M.__index = M

--- 创建编辑模式实例
---@param scene Scene
---@param camera25d table   Camera25D 实例
---@param equipMgr table    EquipmentManager 实例
---@param cameraNode Node   相机节点
function M.new(scene, camera25d, equipMgr, cameraNode)
    local self = setmetatable({}, M)
    self.scene      = scene
    self.camera25d  = camera25d
    self.equipMgr   = equipMgr
    self.cameraNode = cameraNode

    -- 编辑状态
    self.active       = false
    self.targetNode   = nil     -- 编辑中的目标节点
    self.targetInfo   = nil     -- { type="equip"|"sceneItem", id=..., name=... }
    self.hiddenNodes  = {}      -- 被隐藏的节点列表
    self.hiddenEnvNodes = {}    -- 被隐藏的环境节点

    -- 子节点编辑
    self.subNodes       = {}    -- 可编辑子节点列表 { {node=, name=, index=} }
    self.selectedSubIdx = nil   -- 当前选中的子节点索引
    self.selectedSubNode = nil  -- 当前选中的子节点

    -- Gizmo（独立实例，不影响 BuildMode 的 gizmo）
    self.gizmo = TransformGizmo.new(scene, cameraNode)

    -- 高亮材质备份
    self.savedSubMats = {}

    -- 材质属性本地缓存（因 Lua 绑定无 GetShaderParameter，用只写模式跟踪）
    self.matPropCache = {}  -- key = nodeID, value = { metallic, roughness, color, emissive }

    -- 隐藏碰撞体/灯光可视化节点
    self.hiddenColliderNodes = {}

    -- 隐藏角色节点
    self.pigeonNode = nil
    self.pigeonWasVisible = false

    -- 撤销/重做
    self.undoMgr = nil

    -- 网格编辑器（按需创建）
    self.meshEditor = nil

    -- 回调
    self.onExit = nil           -- 退出时回调
    self.onSubNodeSelect = nil  -- 子节点选中回调 (index, subNode)

    -- UI 引用（外部注入）
    self.editUI = nil

    -- 接入 gizmo 变换撤销
    self.gizmo.onTransformComplete = function(action)
        if self.undoMgr then
            self.undoMgr:record(action)
        end
    end

    return self
end

--- 注入 EditModeUI
function M:setEditUI(ui)
    self.editUI = ui
end

--- 注入鸽子节点（编辑模式下隐藏）
function M:setPigeonNode(node)
    self.pigeonNode = node
end

--- 注入撤销管理器
function M:setUndoManager(mgr)
    self.undoMgr = mgr
end

--- 是否处于编辑模式
function M:isActive()
    return self.active
end

-- ============================================================================
-- 进入/退出编辑模式
-- ============================================================================

--- 进入编辑模式
---@param targetNode Node   要编辑的目标节点
---@param targetInfo table  { type="equip"|"sceneItem", id=number|nil, name=string }
function M:enter(targetNode, targetInfo)
    if self.active then return end
    if not targetNode then return end

    self.active     = true
    self.targetNode = targetNode
    self.targetInfo = targetInfo or { type = "unknown", name = "Object" }

    print("[ObjectEditMode] 进入编辑: " .. (self.targetInfo.name or "?"))

    -- 1) 隔离物体：隐藏 roomBaseNode 下其它子节点
    self:_isolateTarget()

    -- 2) 隐藏环境节点（云、星空等）
    self:_hideEnvironment()

    -- 3) 隐藏碰撞体/灯光可视化节点
    self:_hideColliders()

    -- 4) 隐藏鸽子角色
    self:_hideCharacters()

    -- 5) 计算物体中心和大小，设置轨道相机
    self:_setupOrbitCamera()

    -- 6) 扫描子节点
    self:_scanSubNodes()

    -- 7) 显示 UI
    if self.editUI then
        self.editUI:show(self.targetInfo.name or "Object", self.subNodes)
    end
end

--- 退出编辑模式
function M:exit()
    if not self.active then return end

    print("[ObjectEditMode] 退出编辑")

    -- 取消子节点选择
    self:_deselectSubNode()

    -- 分离 gizmo
    self.gizmo:detach()

    -- 退出网格编辑器（如果活跃）
    if self.meshEditor and self.meshEditor:isActive() then
        self.meshEditor:exit()
    end

    -- 恢复隐藏的节点
    self:_restoreCharacters()
    self:_restoreColliders()
    self:_restoreIsolation()
    self:_restoreEnvironment()

    -- 退出轨道相机
    if self.camera25d then
        self.camera25d:exitOrbitMode()
    end

    -- 隐藏 UI
    if self.editUI then
        self.editUI:hide()
    end

    -- 清理状态
    self.active       = false
    self.targetNode   = nil
    self.targetInfo   = nil
    self.subNodes     = {}
    self.selectedSubIdx = nil
    self.selectedSubNode = nil
    self.savedSubMats = {}
    self.matPropCache = {}
    self.hiddenColliderNodes = {}
    self.pigeonWasVisible = false

    -- 通知回调
    if self.onExit then
        self.onExit()
    end
end

-- ============================================================================
-- 每帧更新
-- ============================================================================

---@param dt number
function M:update(dt)
    if not self.active then return end

    -- ESC / TAB → 退出编辑模式
    if input:GetKeyPress(KEY_ESCAPE) or input:GetKeyPress(KEY_TAB) then
        if self.onExit then
            self.onExit()
        end
        return
    end

    -- Ctrl+Z / Ctrl+Y → 撤销/重做
    local ctrlDown = input:GetQualifierDown(QUAL_CTRL)
    if ctrlDown then
        if input:GetKeyPress(KEY_Z) then
            if self.undoMgr then self.undoMgr:undo() end
            return
        end
        if input:GetKeyPress(KEY_Y) then
            if self.undoMgr then self.undoMgr:redo() end
            return
        end
    end

    -- =================== 网格编辑模式 ===================
    -- 1/2/3 → 进入顶点/边/面编辑模式（需要有选中的子节点）
    if self.selectedSubNode then
        local meshModeKey = nil
        if input:GetKeyPress(KEY_1) then meshModeKey = MeshEditor.MODE_VERTEX
        elseif input:GetKeyPress(KEY_2) then meshModeKey = MeshEditor.MODE_EDGE
        elseif input:GetKeyPress(KEY_3) then meshModeKey = MeshEditor.MODE_FACE
        end

        if meshModeKey then
            if not self.meshEditor then
                -- 首次进入：创建并启动 MeshEditor
                self.meshEditor = MeshEditor.new(self.scene, self.cameraNode)
                local ok = self.meshEditor:enter(self.selectedSubNode)
                if ok then
                    self.meshEditor:setMode(meshModeKey)
                    -- 分离 gizmo（网格编辑时不需要物体级 gizmo）
                    self.gizmo:detach()
                    if self.editUI then
                        self.editUI:showMeshEditHint(self.meshEditor:getModeName())
                    end
                else
                    self.meshEditor = nil
                    print("[ObjectEditMode] 网格编辑初始化失败")
                end
            elseif self.meshEditor:isActive() then
                -- 已在网格编辑中：切换模式
                self.meshEditor:setMode(meshModeKey)
                if self.editUI then
                    self.editUI:showMeshEditHint(self.meshEditor:getModeName())
                end
            end
            return
        end
    end

    -- 网格编辑器活跃时的更新
    if self.meshEditor and self.meshEditor:isActive() then
        -- 绘制覆盖
        self.meshEditor:drawOverlay()

        -- 0 键退出网格编辑模式
        if input:GetKeyPress(KEY_0) then
            self.meshEditor:exit()
            self.meshEditor = nil
            -- 重新附着 gizmo
            if self.selectedSubNode then
                self.gizmo:attachTo(self.selectedSubNode)
            end
            if self.editUI then
                self.editUI:hideMeshEditHint()
            end
            return
        end

        -- G 键开始/结束拖拽移动
        if input:GetKeyPress(KEY_G) then
            if not self.meshEditor.dragging then
                self.meshEditor:beginDrag()
                self._meshDragLastMouse = Vector2(input.mousePosition.x, input.mousePosition.y)
            end
            return
        end

        -- 拖拽中：鼠标移动 → 顶点移动
        if self.meshEditor.dragging then
            local camera = self.cameraNode:GetComponent("Camera")
            if camera then
                local curMouse = Vector2(input.mousePosition.x, input.mousePosition.y)
                if self._meshDragLastMouse then
                    local dx = (curMouse.x - self._meshDragLastMouse.x) * 0.005
                    local dy = (curMouse.y - self._meshDragLastMouse.y) * -0.005
                    -- 沿相机平面移动
                    local camRight = self.cameraNode.worldRight
                    local camUp = self.cameraNode.worldUp
                    local worldDelta = camRight * dx + camUp * dy
                    self.meshEditor:moveSelectedVertices(worldDelta)
                end
                self._meshDragLastMouse = curMouse
            end

            -- 左键确认拖拽
            if input:GetMouseButtonPress(MOUSEB_LEFT) then
                local action = self.meshEditor:endDrag()
                if action and self.undoMgr then
                    self.undoMgr:record(action)
                end
                self._meshDragLastMouse = nil
                return
            end
            -- 右键取消拖拽（撤销本次移动）
            if input:GetMouseButtonPress(MOUSEB_RIGHT) then
                local action = self.meshEditor:endDrag()
                if action then
                    action.undo() -- 立即撤销
                end
                self._meshDragLastMouse = nil
                return
            end
            return
        end

        -- 左键 → 选择元素
        local shiftDown = input:GetQualifierDown(QUAL_SHIFT)
        if input:GetMouseButtonPress(MOUSEB_LEFT) then
            self.meshEditor:pick(shiftDown)
            return
        end

        -- 右键 → 清除选择
        if input:GetMouseButtonPress(MOUSEB_RIGHT) then
            self.meshEditor.selectedVertices = {}
            self.meshEditor.selectedEdges = {}
            self.meshEditor.selectedFaces = {}
            return
        end

        return -- 网格编辑模式下不处理物体级操作
    end

    -- =================== 物体级操作 ===================
    -- W/E/R → 切换 gizmo 模式（仅当选中子节点时）
    if self.selectedSubNode then
        if input:GetKeyPress(KEY_W) then
            self.gizmo:setMode(TransformGizmo.MODE_TRANSLATE)
        elseif input:GetKeyPress(KEY_E) then
            self.gizmo:setMode(TransformGizmo.MODE_SCALE)
        elseif input:GetKeyPress(KEY_R) then
            self.gizmo:setMode(TransformGizmo.MODE_ROTATE)
        end

        -- 更新 gizmo 拖拽
        local consumed = self.gizmo:update(dt)
        if consumed then
            -- 刷新 UI 属性面板
            self:_refreshUITransform()
            return
        end
    end

    -- 右键 → 取消子节点选择（不退出编辑模式）
    if input:GetMouseButtonPress(MOUSEB_RIGHT) then
        self:_deselectSubNode()
        return
    end

    -- 左键 → 选中子节点
    if input:GetMouseButtonPress(MOUSEB_LEFT) then
        self:_handleSubNodeClick()
        return
    end
end

-- ============================================================================
-- 子节点选择
-- ============================================================================

--- 通过 raycast 选择子节点
function M:_handleSubNodeClick()
    local camera = self.cameraNode:GetComponent("Camera")
    if not camera then return end

    local gw = graphics:GetWidth()
    local gh = graphics:GetHeight()
    if gw <= 0 or gh <= 0 then return end

    local mx = input.mousePosition.x
    local my = input.mousePosition.y
    local ray = camera:GetScreenRay(mx / gw, my / gh)

    -- 使用 Octree raycast
    local octree = self.scene:GetComponent("Octree")
    if not octree then return end

    local result = octree:RaycastSingle(ray, RAY_TRIANGLE, 200.0, DRAWABLE_GEOMETRY)
    if not result or not result.drawable then return end

    local hitNode = result.drawable:GetNode()
    if not hitNode then return end

    -- 判断是否命中目标节点子树中的可编辑子节点
    local matchIdx = self:_findSubNodeIndex(hitNode)
    if matchIdx then
        self:selectSubNode(matchIdx)
    end
end

--- 在 subNodes 列表中查找命中节点（包括其祖先）
---@param hitNode Node
---@return number|nil 匹配的子节点索引
function M:_findSubNodeIndex(hitNode)
    -- 从命中节点向上遍历，找到最近的可编辑子节点
    local node = hitNode
    while node and node ~= self.targetNode and node ~= self.scene do
        for i, sub in ipairs(self.subNodes) do
            if sub.node == node then
                return i
            end
        end
        node = node:GetParent()
    end

    -- 也检查命中节点本身是否就是目标节点（根节点也可选中）
    if hitNode == self.targetNode then
        for i, sub in ipairs(self.subNodes) do
            if sub.node == self.targetNode then
                return i
            end
        end
    end

    return nil
end

--- 选中指定索引的子节点
---@param idx number 1-based 索引
function M:selectSubNode(idx)
    if idx < 1 or idx > #self.subNodes then return end

    -- 先取消之前的选中
    self:_deselectSubNode()

    self.selectedSubIdx  = idx
    self.selectedSubNode = self.subNodes[idx].node

    -- 高亮选中节点
    self:_highlightSubNode(self.selectedSubNode, true)

    -- 附着 gizmo
    self.gizmo:attachTo(self.selectedSubNode)

    -- 通知 UI
    if self.editUI then
        self.editUI:selectSubNode(idx)
    end

    -- 回调
    if self.onSubNodeSelect then
        self.onSubNodeSelect(idx, self.subNodes[idx])
    end

    print("[ObjectEditMode] 选中子节点: " .. self.subNodes[idx].name)
end

--- 取消子节点选择
function M:_deselectSubNode()
    if self.selectedSubNode then
        self:_highlightSubNode(self.selectedSubNode, false)
        self.gizmo:detach()
    end
    self.selectedSubIdx  = nil
    self.selectedSubNode = nil

    if self.editUI then
        self.editUI:selectSubNode(nil)
    end
end

-- ============================================================================
-- 物体隔离
-- ============================================================================

--- 隐藏除目标外的 roomBaseNode 子节点
function M:_isolateTarget()
    local roomBaseNode = self.equipMgr.roomBaseNode
    if not roomBaseNode then return end

    self.hiddenNodes = {}

    local n = roomBaseNode:GetNumChildren(false)
    for i = 0, n - 1 do
        local child = roomBaseNode:GetChild(i)
        if child and child ~= self.targetNode and child.enabled then
            -- 检查目标节点是否是该子节点的子代（场景物品可能嵌套）
            if not self:_isAncestorOf(child, self.targetNode) then
                child:SetEnabled(false)
                table.insert(self.hiddenNodes, child)
            end
        end
    end
end

--- 检查 ancestor 是否是 node 的祖先
---@param ancestor Node
---@param node Node
---@return boolean
function M:_isAncestorOf(ancestor, node)
    local current = node:GetParent()
    while current do
        if current == ancestor then return true end
        current = current:GetParent()
    end
    return false
end

--- 恢复隔离的节点
function M:_restoreIsolation()
    for _, node in ipairs(self.hiddenNodes) do
        pcall(function() node:SetEnabled(true) end)
    end
    self.hiddenNodes = {}
end

--- 隐藏环境节点（与 BlueprintVisuals 类似）
function M:_hideEnvironment()
    self.hiddenEnvNodes = {}
    local n = self.scene:GetNumChildren(false)
    for i = 0, n - 1 do
        local child = self.scene:GetChild(i)
        local name = child.name or ""
        if name:find("^Cloud") or name:find("^LowCloud") or name:find("^HighCloud")
           or name:find("^Star_") or name == "Earth" or name == "Atmosphere"
           or name == "BlueprintGrid" then
            if child.enabled then
                child:SetEnabled(false)
                table.insert(self.hiddenEnvNodes, child)
            end
        end
    end
end

--- 恢复环境节点
function M:_restoreEnvironment()
    for _, node in ipairs(self.hiddenEnvNodes) do
        pcall(function() node:SetEnabled(true) end)
    end
    self.hiddenEnvNodes = {}
end

-- ============================================================================
-- 碰撞体/灯光可视化隐藏
-- ============================================================================

--- 隐藏目标节点子树中的碰撞体可视化节点
function M:_hideColliders()
    self.hiddenColliderNodes = {}
    if self.targetNode then
        self:_hideColliderNodesRecursive(self.targetNode)
    end
    print("[ObjectEditMode] 隐藏碰撞体可视化节点: " .. #self.hiddenColliderNodes .. " 个")
end

--- 递归查找并隐藏碰撞体/灯光/状态灯可视化节点
---@param node Node
function M:_hideColliderNodesRecursive(node)
    local n = node:GetNumChildren(false)
    for i = 0, n - 1 do
        local child = node:GetChild(i)
        local name = child.name or ""
        if name:find("^Collider_") or name:find("^ColliderViz_")
           or name:find("^LightViz_") or name:find("^StatusLed") then
            if child.enabled then
                child:SetEnabled(false)
                table.insert(self.hiddenColliderNodes, child)
            end
        else
            -- 继续递归非碰撞体节点
            self:_hideColliderNodesRecursive(child)
        end
    end
end

--- 恢复隐藏的碰撞体可视化节点
function M:_restoreColliders()
    for _, node in ipairs(self.hiddenColliderNodes) do
        pcall(function() node:SetEnabled(true) end)
    end
    self.hiddenColliderNodes = {}
end

-- ============================================================================
-- 角色模型隐藏
-- ============================================================================

--- 隐藏鸽子角色（编辑非角色物体时）
function M:_hideCharacters()
    if not self.pigeonNode then return end

    -- 检查目标节点是否就是鸽子自身（编辑角色本身时不隐藏）
    if self.targetNode == self.pigeonNode then return end
    -- 也检查目标是否是鸽子的子节点
    local current = self.targetNode
    while current do
        if current == self.pigeonNode then return end
        current = current:GetParent()
    end

    -- 隐藏鸽子
    if self.pigeonNode.enabled then
        self.pigeonWasVisible = true
        self.pigeonNode:SetEnabled(false)
    else
        self.pigeonWasVisible = false
    end
end

--- 恢复鸽子角色可见性
function M:_restoreCharacters()
    if self.pigeonNode and self.pigeonWasVisible then
        pcall(function() self.pigeonNode:SetEnabled(true) end)
    end
    self.pigeonWasVisible = false
end

-- ============================================================================
-- 轨道相机设置
-- ============================================================================

--- 根据目标物体的包围盒设置轨道相机
function M:_setupOrbitCamera()
    if not self.camera25d or not self.targetNode then return end

    -- 获取世界包围盒
    local center, size = self:_getTargetBounds()

    -- 计算合适的轨道距离
    local maxDim = math.max(size.x, size.y, size.z)
    local distance = math.max(2.0, maxDim * 2.5)

    self.camera25d:enterOrbitMode(center, distance)
end

--- 获取目标节点的世界包围盒中心和尺寸
---@return Vector3 center, Vector3 size
function M:_getTargetBounds()
    -- 用 Lua table 收集 min/max（避免 Vector3 userdata 逐字段赋值问题）
    local bounds = { minX = 1e10, minY = 1e10, minZ = 1e10, maxX = -1e10, maxY = -1e10, maxZ = -1e10 }

    self:_collectBounds(self.targetNode, bounds)

    -- 如果没找到任何 drawable，使用节点位置
    if bounds.minX > bounds.maxX then
        local pos = self.targetNode.worldPosition
        return pos, Vector3(1, 1, 1)
    end

    local center = Vector3(
        (bounds.minX + bounds.maxX) * 0.5,
        (bounds.minY + bounds.maxY) * 0.5,
        (bounds.minZ + bounds.maxZ) * 0.5
    )
    local size = Vector3(
        bounds.maxX - bounds.minX,
        bounds.maxY - bounds.minY,
        bounds.maxZ - bounds.minZ
    )
    return center, size
end

--- 递归收集子树中所有 drawable 的世界包围盒
---@param node Node
---@param bounds table  { minX, minY, minZ, maxX, maxY, maxZ }
function M:_collectBounds(node, bounds)
    local sm = node:GetComponent("StaticModel")
    if not sm then sm = node:GetComponent("AnimatedModel") end
    if sm then
        local ok, bb = pcall(function() return sm.worldBoundingBox end)
        if ok and bb then
            local bMin = bb.min
            local bMax = bb.max
            if bMin.x < bounds.minX then bounds.minX = bMin.x end
            if bMin.y < bounds.minY then bounds.minY = bMin.y end
            if bMin.z < bounds.minZ then bounds.minZ = bMin.z end
            if bMax.x > bounds.maxX then bounds.maxX = bMax.x end
            if bMax.y > bounds.maxY then bounds.maxY = bMax.y end
            if bMax.z > bounds.maxZ then bounds.maxZ = bMax.z end
        end
    end

    local n = node:GetNumChildren(false)
    for i = 0, n - 1 do
        self:_collectBounds(node:GetChild(i), bounds)
    end
end

-- ============================================================================
-- 子节点扫描
-- ============================================================================

--- 扫描目标节点子树，收集可编辑子节点
function M:_scanSubNodes()
    self.subNodes = {}

    -- 首先添加目标节点自身（如果有模型）
    local rootModel = self.targetNode:GetComponent("StaticModel")
    if not rootModel then rootModel = self.targetNode:GetComponent("AnimatedModel") end
    if rootModel then
        table.insert(self.subNodes, {
            node  = self.targetNode,
            name  = self.targetNode.name or "Root",
            index = 1,
        })
    end

    -- 递归扫描子节点
    self:_scanSubNodesRecursive(self.targetNode)

    print("[ObjectEditMode] 扫描到 " .. #self.subNodes .. " 个可编辑子节点")
end

--- 递归扫描子节点
function M:_scanSubNodesRecursive(parentNode)
    local n = parentNode:GetNumChildren(false)
    for i = 0, n - 1 do
        local child = parentNode:GetChild(i)
        local name = child.name or ""

        -- 跳过碰撞体可视化节点和灯光节点
        if not name:find("^Collider_") and not name:find("^LightViz_") and not name:find("^StatusLed") then
            local sm = child:GetComponent("StaticModel")
            if not sm then sm = child:GetComponent("AnimatedModel") end
            if sm then
                table.insert(self.subNodes, {
                    node  = child,
                    name  = name ~= "" and name or ("Part_" .. (#self.subNodes + 1)),
                    index = #self.subNodes + 1,
                })
            end
            -- 继续递归
            self:_scanSubNodesRecursive(child)
        end
    end
end

-- ============================================================================
-- 子节点高亮
-- ============================================================================

--- 高亮/取消高亮子节点
---@param node Node
---@param on boolean
function M:_highlightSubNode(node, on)
    local sm = node:GetComponent("StaticModel")
    if not sm then sm = node:GetComponent("AnimatedModel") end
    if not sm then return end

    local key = tostring(node:GetID())

    if on then
        -- 保存原始材质（使用 GetNumGeometries 限制范围，避免越界访问）
        local saved = {}
        local numGeom = sm:GetNumGeometries()
        for i = 0, numGeom - 1 do
            local ok, origMat = pcall(function() return sm:GetMaterial(i) end)
            if not ok or not origMat then break end
            saved[i] = origMat
            -- 创建高亮材质克隆
            local cloneOk, hlMat = pcall(function() return origMat:Clone() end)
            if cloneOk and hlMat then
                pcall(function()
                    hlMat:SetShaderParameter("MatEmissiveColor", Variant(Color(0.15, 0.4, 0.8, 1.0)))
                    sm:SetMaterial(i, hlMat)
                end)
            end
        end
        self.savedSubMats[key] = saved
    else
        -- 恢复原始材质
        local saved = self.savedSubMats[key]
        if saved then
            for i, mat in pairs(saved) do
                pcall(function() sm:SetMaterial(i, mat) end)
            end
            self.savedSubMats[key] = nil
        end
    end
end

-- ============================================================================
-- UI 属性刷新
-- ============================================================================

--- 刷新 UI 上的变换数据
function M:_refreshUITransform()
    if not self.editUI or not self.selectedSubNode then return end

    local node = self.selectedSubNode
    self.editUI:refreshTransform(
        node.position,
        node.rotation:EulerAngles(),
        node.scale
    )
end

--- 获取选中子节点的材质信息（从本地缓存读取，Lua 绑定无 GetShaderParameter）
---@return table|nil { color={r,g,b,a}, metallic=number, roughness=number, emissive={r,g,b} }
function M:getSelectedMaterialInfo()
    if not self.selectedSubNode then return nil end

    local sm = self.selectedSubNode:GetComponent("StaticModel")
    if not sm then sm = self.selectedSubNode:GetComponent("AnimatedModel") end
    if not sm then return nil end

    -- 从本地缓存返回（首次访问返回默认值）
    local key = tostring(self.selectedSubNode:GetID())
    local cached = self.matPropCache[key]
    if cached then
        return {
            color    = { cached.color[1], cached.color[2], cached.color[3], cached.color[4] },
            metallic = cached.metallic,
            roughness = cached.roughness,
            emissive = { cached.emissive[1], cached.emissive[2], cached.emissive[3] },
        }
    end

    -- 默认值
    return {
        color    = { 1, 1, 1, 1 },
        metallic = 0.0,
        roughness = 0.5,
        emissive = { 0, 0, 0 },
    }
end

--- 获取或初始化某节点的材质属性缓存
---@param nodeID string
---@return table
function M:_getOrCreateMatCache(nodeID)
    if not self.matPropCache[nodeID] then
        self.matPropCache[nodeID] = {
            color    = { 1, 1, 1, 1 },
            metallic = 0.0,
            roughness = 0.5,
            emissive = { 0, 0, 0 },
        }
    end
    return self.matPropCache[nodeID]
end

--- 应用材质属性到 shader（内部使用，不记录撤销）
---@param sm table StaticModel 或 AnimatedModel
---@param cache table 材质属性缓存
---@param prop string
---@param value number
function M:_applyMaterialProp(sm, cache, prop, value)
    local ok, mat = pcall(function() return sm:GetMaterial(0) end)
    if not ok or not mat then return end

    pcall(function()
        if prop == "metallic" then
            cache.metallic = value
            mat:SetShaderParameter("Metallic", Variant(value))
        elseif prop == "roughness" then
            cache.roughness = value
            mat:SetShaderParameter("Roughness", Variant(value))
        elseif prop == "colorR" or prop == "colorG" or prop == "colorB" or prop == "colorA" then
            local color = Color(cache.color[1], cache.color[2], cache.color[3], cache.color[4])
            if prop == "colorR" then color.r = value; cache.color[1] = value
            elseif prop == "colorG" then color.g = value; cache.color[2] = value
            elseif prop == "colorB" then color.b = value; cache.color[3] = value
            elseif prop == "colorA" then color.a = value; cache.color[4] = value
            end
            mat:SetShaderParameter("MatDiffColor", Variant(color))
        elseif prop == "emissiveR" or prop == "emissiveG" or prop == "emissiveB" then
            local ec = Color(cache.emissive[1], cache.emissive[2], cache.emissive[3], 1)
            if prop == "emissiveR" then ec.r = value; cache.emissive[1] = value
            elseif prop == "emissiveG" then ec.g = value; cache.emissive[2] = value
            elseif prop == "emissiveB" then ec.b = value; cache.emissive[3] = value
            end
            mat:SetShaderParameter("MatEmissiveColor", Variant(ec))
        end
    end)
end

--- 从缓存中读取指定属性值
---@param cache table
---@param prop string
---@return number
function M:_getMatCacheValue(cache, prop)
    if prop == "metallic" then return cache.metallic
    elseif prop == "roughness" then return cache.roughness
    elseif prop == "colorR" then return cache.color[1]
    elseif prop == "colorG" then return cache.color[2]
    elseif prop == "colorB" then return cache.color[3]
    elseif prop == "colorA" then return cache.color[4]
    elseif prop == "emissiveR" then return cache.emissive[1]
    elseif prop == "emissiveG" then return cache.emissive[2]
    elseif prop == "emissiveB" then return cache.emissive[3]
    end
    return 0
end

--- 修改选中子节点的材质属性（带撤销支持）
---@param prop string "metallic"|"roughness"|"emissiveR"|"emissiveG"|"emissiveB"|"colorR"|"colorG"|"colorB"
---@param value number
function M:setSelectedMaterialProp(prop, value)
    if not self.selectedSubNode then return end

    local sm = self.selectedSubNode:GetComponent("StaticModel")
    if not sm then sm = self.selectedSubNode:GetComponent("AnimatedModel") end
    if not sm then return end

    -- 更新本地缓存
    local key = tostring(self.selectedSubNode:GetID())
    local cache = self:_getOrCreateMatCache(key)

    -- 记录旧值（用于撤销）
    local oldValue = self:_getMatCacheValue(cache, prop)

    -- 应用新值
    self:_applyMaterialProp(sm, cache, prop, value)

    -- 记录撤销动作
    if self.undoMgr and oldValue ~= value then
        local capturedSm = sm
        local capturedKey = key
        local capturedProp = prop
        local capturedOld = oldValue
        local capturedNew = value
        local selfRef = self
        self.undoMgr:record({
            desc = "材质 " .. prop,
            undo = function()
                local c = selfRef:_getOrCreateMatCache(capturedKey)
                selfRef:_applyMaterialProp(capturedSm, c, capturedProp, capturedOld)
            end,
            redo = function()
                local c = selfRef:_getOrCreateMatCache(capturedKey)
                selfRef:_applyMaterialProp(capturedSm, c, capturedProp, capturedNew)
            end,
        })
    end
end

return M
