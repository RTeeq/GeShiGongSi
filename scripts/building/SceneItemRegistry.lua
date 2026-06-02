-- ============================================================================
-- building/SceneItemRegistry.lua — 场景物品注册表
-- 管理 RoomBuilder 创建的初始物品（墙壁、家具、道具等），
-- 支持 Octree 射线选中，将子节点命中映射到父物品节点。
-- ============================================================================

local Helpers = require("utils.Helpers")

local M = {}
M.__index = M

--- 获取节点上的可绘制模型组件（优先 AnimatedModel，其次 StaticModel）
---@param node Node
---@return any|nil 模型组件
local function getDrawableModel(node)
    local am = node:GetComponent("AnimatedModel")
    if am then return am end
    return node:GetComponent("StaticModel")
end

--- 创建场景物品注册表
---@param scene Scene
---@return table
function M.new(scene)
    local self = setmetatable({}, M)
    self.scene = scene
    ---@type table[] { node, name, category, canDelete }
    self.items = {}
    --- 子节点 ID → items 索引的映射（加速射线命中查找）
    ---@type table<number, number>
    self.childToItemIdx = {}
    return self
end

--- 注册一批场景物品
---@param itemList table[] { {node, name, category, canDelete?}, ... }
function M:registerItems(itemList)
    for _, item in ipairs(itemList) do
        self:registerItem(item)
    end
end

--- 注册单个场景物品
---@param item table { node, name, category, canDelete? }
function M:registerItem(item)
    if not item or not item.node then return end
    -- 默认 canDelete = true
    if item.canDelete == nil then item.canDelete = true end
    table.insert(self.items, item)
    local idx = #self.items
    -- 映射节点自身和所有子孙节点
    self:mapNodeRecursive(item.node, idx)
    -- 自动创建初始碰撞体（基于节点包围盒）
    self:_createAutoCollider(item)
end

--- 递归映射节点及其所有子孙到物品索引
---@param node Node
---@param itemIdx number
function M:mapNodeRecursive(node, itemIdx)
    self.childToItemIdx[node:GetID()] = itemIdx
    local childCount = node:GetNumChildren(false)
    for i = 0, childCount - 1 do
        local child = node:GetChild(i)
        self:mapNodeRecursive(child, itemIdx)
    end
end

--- 通过射线查找场景物品
---@param cameraNode Node 含 Camera 组件的节点
---@return table|nil item  被命中的场景物品 { node, name, category, canDelete }
function M:raycastFind(cameraNode)
    local camera = cameraNode:GetComponent("Camera")
    if not camera then return nil end

    local gw = graphics:GetWidth()
    local gh = graphics:GetHeight()
    if gw <= 0 or gh <= 0 then return nil end

    local mx = input.mousePosition.x
    local my = input.mousePosition.y
    local normX = mx / gw
    local normY = my / gh

    local ray = camera:GetScreenRay(normX, normY)

    -- 使用 Octree 做射线检测
    local octree = self.scene:GetComponent("Octree")
    if not octree then return nil end

    local result = octree:RaycastSingle(ray, RAY_OBB, 200.0, DRAWABLE_GEOMETRY)
    if not result or not result.node then return nil end

    -- 沿节点层级向上查找注册的物品
    local hitNode = result.node
    local itemIdx = self:findItemByNode(hitNode)
    if not itemIdx then return nil end

    return self.items[itemIdx]
end

--- 根据命中节点查找对应的注册物品索引
---@param node Node
---@return number|nil
function M:findItemByNode(node)
    -- 先查直接映射
    local idx = self.childToItemIdx[node:GetID()]
    if idx then return idx end
    -- 沿父节点向上查找（处理动态子节点未注册的情况）
    local parent = node:GetParent()
    while parent do
        idx = self.childToItemIdx[parent:GetID()]
        if idx then return idx end
        parent = parent:GetParent()
    end
    return nil
end

--- 获取所有注册的物品
---@return table[]
function M:getAllItems()
    return self.items
end

--- 获取指定类别的物品
---@param category string "structure"|"furniture"|"prop"
---@return table[]
function M:getItemsByCategory(category)
    local result = {}
    for _, item in ipairs(self.items) do
        if item.category == category then
            table.insert(result, item)
        end
    end
    return result
end

--- 高亮/取消高亮场景物品（递归遍历所有子节点的 StaticModel）
---@param item table
---@param on boolean
function M:highlightItem(item, on)
    if not item or not item.node then return end
    -- 保存/恢复材质
    if on then
        item._savedMaterials = {}
        self:collectMaterials(item.node, item._savedMaterials)
        self:applyHighlight(item.node, true)
    else
        self:applyHighlight(item.node, false)
        -- 恢复原材质
        if item._savedMaterials then
            self:restoreMaterials(item.node, item._savedMaterials)
            item._savedMaterials = nil
        end
    end
end

--- 收集节点树中所有可绘制模型的材质（支持 AnimatedModel + StaticModel）
function M:collectMaterials(node, bag)
    local model = getDrawableModel(node)
    if model then
        local matCount = model:GetNumGeometries()
        local mats = {}
        for i = 0, matCount - 1 do
            mats[i] = model:GetMaterial(i)
        end
        bag[node:GetID()] = mats
    end
    local n = node:GetNumChildren(false)
    for i = 0, n - 1 do
        self:collectMaterials(node:GetChild(i), bag)
    end
end

--- 恢复节点树中所有可绘制模型的材质（支持 AnimatedModel + StaticModel）
function M:restoreMaterials(node, bag)
    local mats = bag[node:GetID()]
    if mats then
        local model = getDrawableModel(node)
        if model then
            for i, mat in pairs(mats) do
                model:SetMaterial(i, mat)
            end
        end
    end
    local n = node:GetNumChildren(false)
    for i = 0, n - 1 do
        self:restoreMaterials(node:GetChild(i), bag)
    end
end

--- 递归给节点树中所有可绘制模型设置高亮/恢复材质（支持 AnimatedModel + StaticModel）
function M:applyHighlight(node, on)
    local model = getDrawableModel(node)
    if model then
        if on then
            local hlMat = Helpers.makeLowpolyMatAlpha(0.2, 0.7, 1.0, 0.6, 0.0, 0.3)
            local matCount = model:GetNumGeometries()
            for i = 0, matCount - 1 do
                model:SetMaterial(i, hlMat)
            end
        end
        -- 取消高亮由 restoreMaterials 处理
    end
    local n = node:GetNumChildren(false)
    for i = 0, n - 1 do
        self:applyHighlight(node:GetChild(i), on)
    end
end

-- ============================================================================
-- 自动碰撞体生成（注册时根据包围盒自动创建初始碰撞体）
-- ============================================================================

--- 递归收集节点树中所有可绘制模型的世界空间 AABB（支持 AnimatedModel + StaticModel）
---@param node Node
---@param parentWorldPos Vector3 物品根节点的世界坐标
---@param minV table {x,y,z}
---@param maxV table {x,y,z}
function M:_collectBounds(node, parentWorldPos, minV, maxV)
    local model = getDrawableModel(node)
    if model then
        local wp = node.worldPosition
        local ws = node.worldScale
        -- 使用 boundingBox 获取模型实际范围（适用于任意模型，不再假设 ±0.5）
        local bb = model.boundingBox
        local bbMin = bb.min
        local bbMax = bb.max
        local hx = math.abs(ws.x) * (bbMax.x - bbMin.x) * 0.5
        local hy = math.abs(ws.y) * (bbMax.y - bbMin.y) * 0.5
        local hz = math.abs(ws.z) * (bbMax.z - bbMin.z) * 0.5
        -- 包围盒中心偏移（模型原点不在中心的情况）
        local cx = wp.x + ws.x * (bbMin.x + bbMax.x) * 0.5
        local cy = wp.y + ws.y * (bbMin.y + bbMax.y) * 0.5
        local cz = wp.z + ws.z * (bbMin.z + bbMax.z) * 0.5
        local lx = cx - hx
        local ly = cy - hy
        local lz = cz - hz
        local ux = cx + hx
        local uy = cy + hy
        local uz = cz + hz
        if lx < minV.x then minV.x = lx end
        if ly < minV.y then minV.y = ly end
        if lz < minV.z then minV.z = lz end
        if ux > maxV.x then maxV.x = ux end
        if uy > maxV.y then maxV.y = uy end
        if uz > maxV.z then maxV.z = uz end
    end
    local n = node:GetNumChildren(false)
    for i = 0, n - 1 do
        self:_collectBounds(node:GetChild(i), parentWorldPos, minV, maxV)
    end
end

--- 为场景物品自动创建初始碰撞体（包围盒）
---@param item table 场景物品
function M:_createAutoCollider(item)
    if not item or not item.node then return end

    local node = item.node
    local wp = node.worldPosition

    -- 收集所有子 StaticModel 的世界空间包围盒
    local minV = { x = math.huge, y = math.huge, z = math.huge }
    local maxV = { x = -math.huge, y = -math.huge, z = -math.huge }
    self:_collectBounds(node, wp, minV, maxV)

    -- 无可见模型则跳过
    if minV.x > maxV.x then return end

    -- 计算包围盒在世界空间的中心和尺寸
    local cx = (minV.x + maxV.x) * 0.5
    local cy = (minV.y + maxV.y) * 0.5
    local cz = (minV.z + maxV.z) * 0.5
    local sx = maxV.x - minV.x
    local sy = maxV.y - minV.y
    local sz = maxV.z - minV.z

    -- 最小尺寸保护
    sx = math.max(sx, 0.05)
    sy = math.max(sy, 0.05)
    sz = math.max(sz, 0.05)

    -- 将世界空间的中心转为相对于物品根节点的偏移
    local offX = cx - wp.x
    local offY = cy - wp.y
    local offZ = cz - wp.z

    -- 调用 addCollider 创建碰撞体节点
    local colliderDef = {
        shape = "box",
        size = { sx, sy, sz },
        offset = { offX, offY, offZ },
    }
    self:addCollider(item, colliderDef)

    -- 默认隐藏，等用户按 C 才显示
    if item._colliderNodes then
        for _, colNode in ipairs(item._colliderNodes) do
            colNode:SetEnabledRecursive(false)
        end
    end
end

-- ============================================================================
-- 碰撞体管理（场景物品的碰撞体可视化节点）
-- ============================================================================

--- 为场景物品添加碰撞体
---@param item table 场景物品
---@param colliderDef table { shape="box"|"cylinder"|"sphere", size={...}, offset={x,y,z} }
---@return number|nil 碰撞体索引
function M:addCollider(item, colliderDef)
    if not item or not item.node then return nil end

    -- 获取父节点 scale 用于归一化
    local ps = item.node.scale
    local parentScaleX = math.abs(ps.x) > 0.001 and ps.x or 1.0
    local parentScaleY = math.abs(ps.y) > 0.001 and ps.y or 1.0
    local parentScaleZ = math.abs(ps.z) > 0.001 and ps.z or 1.0

    if not item._colliderNodes then item._colliderNodes = {} end
    local idx = #item._colliderNodes + 1

    local colNode = item.node:CreateChild("Collider_" .. idx)
    local off = colliderDef.offset or { 0, 0, 0 }
    colNode.position = Vector3(
        off[1] / parentScaleX,
        off[2] / parentScaleY,
        off[3] / parentScaleZ
    )

    local vizNode = colNode:CreateChild("ColliderViz_" .. idx)
    local colliderMat = Helpers.makeLowpolyMatAlpha(0.9, 0.15, 0.1, 0.35, 0.0, 0.8)
    local vizModel = vizNode:CreateComponent("StaticModel")

    if colliderDef.shape == "box" then
        vizNode.scale = Vector3(
            colliderDef.size[1] / parentScaleX,
            colliderDef.size[2] / parentScaleY,
            colliderDef.size[3] / parentScaleZ
        )
        vizModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    elseif colliderDef.shape == "cylinder" then
        vizNode.scale = Vector3(
            colliderDef.size[1] / parentScaleX,
            colliderDef.size[2] / parentScaleY,
            colliderDef.size[1] / parentScaleZ
        )
        vizModel:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
    elseif colliderDef.shape == "sphere" then
        vizNode.scale = Vector3(
            colliderDef.size[1] / parentScaleX,
            colliderDef.size[1] / parentScaleY,
            colliderDef.size[1] / parentScaleZ
        )
        vizModel:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    end

    vizModel:SetMaterial(colliderMat)
    vizModel.castShadows = false

    -- 注意：viz 节点仅做可视化标记，不添加物理碰撞体
    -- 真正的物理碰撞由 RoomBuilder 直接添加到结构节点上

    -- 新碰撞体默认显示（正在编辑时）
    colNode:SetEnabledRecursive(true)

    item._colliderNodes[idx] = colNode
    -- 映射新子节点到物品索引
    local itemIdx = self:findItemByNode(item.node)
    if itemIdx then
        self:mapNodeRecursive(colNode, itemIdx)
    end
    print("[SceneItemReg] 添加碰撞体 #" .. idx .. " → " .. (item.name or "?"))
    return idx
end

--- 移除场景物品的指定碰撞体
---@param item table 场景物品
---@param colliderIdx number 碰撞体索引
function M:removeCollider(item, colliderIdx)
    if not item or not item._colliderNodes then return end
    local colNode = item._colliderNodes[colliderIdx]
    if colNode then
        self:unmapNodeRecursive(colNode)
        colNode:Remove()
        table.remove(item._colliderNodes, colliderIdx)
        print("[SceneItemReg] 移除碰撞体 #" .. colliderIdx .. " ← " .. (item.name or "?"))
    end
end

--- 获取场景物品碰撞体数量
---@param item table
---@return number
function M:getColliderCount(item)
    if not item or not item._colliderNodes then return 0 end
    return #item._colliderNodes
end

--- 获取场景物品碰撞体节点列表
---@param item table
---@return table
function M:getColliderNodes(item)
    if not item then return {} end
    return item._colliderNodes or {}
end

--- 设置所有场景物品碰撞体的显隐
---@param visible boolean
function M:setCollidersVisible(visible)
    for _, item in ipairs(self.items) do
        self:setItemCollidersVisible(item, visible)
    end
end

--- 设置单个场景物品碰撞体的显隐
---@param item table
---@param visible boolean
function M:setItemCollidersVisible(item, visible)
    if not item or not item._colliderNodes then return end
    for _, colNode in ipairs(item._colliderNodes) do
        colNode:SetEnabledRecursive(visible)
    end
end

--- 清理所有场景物品手动添加的多余碰撞体（只保留注册时自动创建的 1 个初始碰撞体）
function M:trimExtraColliders()
    local totalRemoved = 0
    for _, item in ipairs(self.items) do
        if item._colliderNodes then
            while #item._colliderNodes > 1 do
                local idx = #item._colliderNodes
                local colNode = item._colliderNodes[idx]
                if colNode then
                    self:unmapNodeRecursive(colNode)
                    colNode:Remove()
                end
                table.remove(item._colliderNodes, idx)
                totalRemoved = totalRemoved + 1
            end
        end
    end
    if totalRemoved > 0 then
        print("[SceneItemReg] 清理了 " .. totalRemoved .. " 个多余碰撞体")
    end
    return totalRemoved
end

--- 删除场景物品（移除节点并从注册表清除）
---@param item table
---@return boolean
function M:removeItem(item)
    if not item or not item.canDelete then return false end
    -- 找到并移除
    for i, it in ipairs(self.items) do
        if it == item then
            -- 调用 onDelete 回调（在节点移除前，清理外部引用）
            if it.onDelete then
                it.onDelete(it)
            end
            -- 清除子节点映射
            self:unmapNodeRecursive(it.node)
            -- 移除 3D 节点
            it.node:Remove()
            -- 从列表移除
            table.remove(self.items, i)
            -- 重建映射索引（因为 table.remove 后索引变了）
            self:rebuildChildMap()
            return true
        end
    end
    return false
end

--- 递归清除节点映射
function M:unmapNodeRecursive(node)
    self.childToItemIdx[node:GetID()] = nil
    local n = node:GetNumChildren(false)
    for i = 0, n - 1 do
        self:unmapNodeRecursive(node:GetChild(i))
    end
end

--- 重建所有子节点到物品索引的映射
function M:rebuildChildMap()
    self.childToItemIdx = {}
    for idx, item in ipairs(self.items) do
        self:mapNodeRecursive(item.node, idx)
    end
end

return M
