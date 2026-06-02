-- equipment/EquipmentManager.lua  —— 设备实例管理器（网格/放置/查询/碰撞体/灯光）
-- 3D 节点生成委托给 EquipNodeFactory，幽灵预览委托给 EquipGhostManager
local Equipment      = require("equipment.Equipment")
local EquipmentDB    = require("equipment.EquipmentDB")
local EventBus       = require("core.EventBus")
local Config         = require("config.GameConfig")
local Helpers        = require("utils.Helpers")
local NodeFactory    = require("equipment.EquipNodeFactory")
local GhostMgr       = require("equipment.EquipGhostManager")

local M = {}
M.__index = M

-- ============================================================================
-- 网格 ↔ 世界坐标转换
-- ============================================================================

local GRID  = Config.Room.GRID_SIZE   -- 1.0 米（地板用大格）
local ESTEP = GRID / 4               -- 0.25 米（设备用小格）
local W     = Config.Room.WIDTH       -- 12
local D     = Config.Room.DEPTH       -- 10

--- 小格坐标 → 世界 XZ（单小格中心）
local function gridToWorld(gx, gz)
    local x = -W / 2 + gx * ESTEP + ESTEP / 2
    local z = -D / 2 + gz * ESTEP + ESTEP / 2
    return x, z
end

--- 多小格设备中心 → 世界 XZ（gwf/gdf 为小格数）
local function equipCenterWorld(gx, gz, gwf, gdf)
    local x = -W / 2 + gx * ESTEP + (gwf * ESTEP) / 2
    local z = -D / 2 + gz * ESTEP + (gdf * ESTEP) / 2
    return x, z
end

--- 小格坐标 → 对应的地板大格坐标
local function fineToFloorGrid(ex, ez)
    return math.floor(ex * ESTEP / GRID), math.floor(ez * ESTEP / GRID)
end

--- 获取模板在给定旋转下实际占用的格子偏移列表
--- @param tmpl table  模板定义
--- @param rotation number  旋转角度（0/90/180/270）
--- @return table  { {dx, dz}, ... } 偏移列表
--- @return number  旋转后的包围盒宽度（小格数）
--- @return number  旋转后的包围盒深度（小格数）
local function getOccupiedCells(tmpl, rotation)
    local origW = tmpl.gridW or 1
    local origD = tmpl.gridD or 1
    rotation = rotation or 0

    if not tmpl.occupiedCells then
        local gw, gd = origW, origD
        if rotation == 90 or rotation == 270 then gw, gd = gd, gw end
        local cells = {}
        for dx = 0, gw - 1 do
            for dz = 0, gd - 1 do
                cells[#cells + 1] = { dx, dz }
            end
        end
        return cells, gw, gd
    end

    -- 自定义占位：对每个 cell 应用旋转
    local cells = {}
    local rw, rd = origW, origD
    for _, c in ipairs(tmpl.occupiedCells) do
        local dx, dz = c[1], c[2]
        local rx, rz
        if rotation == 0 then
            rx, rz = dx, dz
        elseif rotation == 90 then
            rx, rz = origD - 1 - dz, dx
            rw, rd = origD, origW
        elseif rotation == 180 then
            rx, rz = origW - 1 - dx, origD - 1 - dz
        elseif rotation == 270 then
            rx, rz = dz, origW - 1 - dx
            rw, rd = origD, origW
        else
            rx, rz = dx, dz
        end
        cells[#cells + 1] = { rx, rz }
    end
    return cells, rw, rd
end

-- ============================================================================
-- 构造
-- ============================================================================

--- @param roomBaseNode Node  房间根节点，设备 3D 节点挂在这下面
function M.new(roomBaseNode)
    local self = setmetatable({}, M)
    self.equipments = {}    -- id -> Equipment
    self.grid = {}          -- "gx,gz" -> equipmentId  (碰撞网格)
    self.roomBaseNode = roomBaseNode
    self.gridCols = math.floor(W / GRID)   -- 12
    self.gridRows = math.floor(D / GRID)   -- 10
    self.floorMgr = nil     -- FloorManager 引用（可选）
    self.economy = nil      -- ResourceEconomy 引用（可选，成本扣除用）
    return self
end

--- 设置 FloorManager 引用（启用动态地板检测）
function M:setFloorManager(floorMgr)
    self.floorMgr = floorMgr
end

--- 设置 ResourceEconomy 引用（启用建造成本扣除）
function M:setEconomy(economy)
    self.economy = economy
end

--- 设置 Inventory 引用（启用 craftItemId 模式的库存消耗）
function M:setInventory(inventory)
    self.inventory = inventory
end

--- 检查某模板的前置设备是否已被放置
--- @param templateId string
--- @return boolean
function M:isPrerequisiteMet(templateId)
    local tmpl = EquipmentDB.get(templateId)
    if not tmpl or not tmpl.prerequisite then return true end
    -- 遍历已放置设备，检查是否存在前置模板
    for _, eq in pairs(self.equipments) do
        if eq.templateId == tmpl.prerequisite then
            return true
        end
    end
    return false
end

-- ============================================================================
-- 放置 / 移除
-- ============================================================================

--- 在网格位置放置设备
--- @param templateId string
--- @param gx number  网格列 (0-based)
--- @param gz number  网格行 (0-based)
--- @param rotation number|nil  旋转角度（0/90/180/270），默认 0
--- @param opts table|nil  额外选项 { skipCost = bool }
--- @return table|nil  Equipment 实例，若无法放置返回 nil
function M:place(templateId, gx, gz, rotation, opts)
    local tmpl = EquipmentDB.get(templateId)
    if not tmpl then
        print("[EquipMgr] 未知模板: " .. tostring(templateId))
        return nil
    end

    opts = opts or {}
    rotation = rotation or 0
    local cells, bw, bd = getOccupiedCells(tmpl, rotation)

    -- 前置设备检查（skipCost 时也跳过前置检查，用于种子导入）
    if not opts.skipCost and tmpl.prerequisite then
        if not self:isPrerequisiteMet(templateId) then
            local prereq = EquipmentDB.get(tmpl.prerequisite)
            local prereqName = prereq and prereq.name or tmpl.prerequisite
            print("[EquipMgr] 前置不满足: 需要先放置 " .. prereqName)
            return nil
        end
    end

    -- 成本扣除：craftItemId 优先（消耗库存），否则走 A/P 经济
    if not opts.skipCost then
        if tmpl.craftItemId and self.inventory then
            -- 需要从背包消耗 1 个对应的设备成品
            if not self.inventory:hasItem(tmpl.craftItemId, 1) then
                print("[EquipMgr] 库存不足: 需要 " .. tmpl.craftItemId)
                return nil
            end
            if not self.inventory:removeItem(tmpl.craftItemId, 1) then
                print("[EquipMgr] 库存扣除失败: " .. tmpl.craftItemId)
                return nil
            end
        elseif self.economy then
            local costA = tmpl.costA or 0
            local costP = tmpl.costP or 0
            if costA > 0 or costP > 0 then
                if not self.economy:spend(costA, costP) then
                    print("[EquipMgr] 资源不足: 需要 A=" .. costA .. " P=" .. costP)
                    return nil
                end
            end
        end
    end

    -- 边界+地板+碰撞检查
    for _, cell in ipairs(cells) do
        local cx, cz = gx + cell[1], gz + cell[2]
        if self.floorMgr then
            local fx, fz = fineToFloorGrid(cx, cz)
            if not self.floorMgr:hasFloor(fx, fz) then
                print("[EquipMgr] 无地板: fine(" .. cx .. "," .. cz .. ") → floor(" .. fx .. "," .. fz .. ")")
                return nil
            end
        else
            local fx, fz = fineToFloorGrid(cx, cz)
            if fx < 0 or fz < 0 or fx >= self.gridCols or fz >= self.gridRows then
                print("[EquipMgr] 超出网格范围: " .. cx .. "," .. cz)
                return nil
            end
        end
        local key = cx .. "," .. cz
        if self.grid[key] then
            print("[EquipMgr] 网格已占用: " .. key)
            return nil
        end
    end

    -- 创建数据实例
    local eq = Equipment.new(tmpl, gx, gz)
    eq.rotation = rotation
    eq.gridW = bw
    eq.gridD = bd
    eq._occupiedCells = cells
    self.equipments[eq.id] = eq

    -- 占位网格
    for _, cell in ipairs(cells) do
        local key = (gx + cell[1]) .. "," .. (gz + cell[2])
        self.grid[key] = eq.id
    end

    -- 创建 3D 视觉（委托给 NodeFactory）
    NodeFactory.createEquipNode(eq, self.roomBaseNode)

    print("[EquipMgr] 放置: " .. eq.name .. " @ (" .. gx .. "," .. gz .. ") id=" .. eq.id)
    EventBus.emit("equipment_placed", eq)
    return eq
end

--- 移除设备
function M:remove(eqId)
    local eq = self.equipments[eqId]
    if not eq then return end

    -- 清理网格
    if eq._occupiedCells then
        for _, cell in ipairs(eq._occupiedCells) do
            self.grid[(eq.gridX + cell[1]) .. "," .. (eq.gridZ + cell[2])] = nil
        end
    else
        for dx = 0, eq.gridW - 1 do
            for dz = 0, eq.gridD - 1 do
                self.grid[(eq.gridX + dx) .. "," .. (eq.gridZ + dz)] = nil
            end
        end
    end

    if eq.node then
        eq.node:Remove()
        eq.node = nil
    end

    self.equipments[eqId] = nil
    print("[EquipMgr] 移除: " .. eq.name .. " id=" .. eqId)
    EventBus.emit("equipment_removed", eq)
end

--- 清除所有设备
function M:removeAll()
    -- 收集所有设备 ID，然后逐个安全移除
    local ids = {}
    for id in pairs(self.equipments) do
        ids[#ids + 1] = id
    end
    -- 逐个移除（remove 内部会清理 grid、node、equipments 表）
    for i = #ids, 1, -1 do
        self:remove(ids[i])
    end
end

--- 切换设备开关并更新指示灯
function M:toggleEquipment(eqId)
    local eq = self.equipments[eqId]
    if not eq then return end
    eq:toggle()
    NodeFactory.updateStatusLed(eq)
    print("[EquipMgr] " .. eq.name .. " → " .. (eq.enabled and "开启" or "关闭"))
    EventBus.emit("equipment_toggled", eq)
end

-- ============================================================================
-- 查询
-- ============================================================================

--- 按类别获取所有设备
function M:getByCategory(cat)
    local result = {}
    for _, eq in pairs(self.equipments) do
        if eq.category == cat then
            result[#result + 1] = eq
        end
    end
    return result
end

--- 获取所有设备列表
function M:getAll()
    local result = {}
    for _, eq in pairs(self.equipments) do
        result[#result + 1] = eq
    end
    return result
end

--- 通过网格坐标查找设备
function M:getAtGrid(gx, gz)
    local key = gx .. "," .. gz
    local eqId = self.grid[key]
    if eqId then
        return self.equipments[eqId]
    end
    return nil
end

--- 通过 3D 射线检测查找鼠标点击的设备
function M:raycastEquip(cameraNode)
    local camera = cameraNode:GetComponent("Camera")
    if not camera then return nil end

    local gw = graphics:GetWidth()
    local gh = graphics:GetHeight()
    if gw <= 0 or gh <= 0 then return nil end

    local mx = input.mousePosition.x
    local my = input.mousePosition.y
    local ray = camera:GetScreenRay(mx / gw, my / gh)

    local scene = self.roomBaseNode:GetScene()
    if not scene then return nil end
    local octree = scene:GetComponent("Octree")
    if not octree then return nil end

    local roomBaseId = self.roomBaseNode:GetID()

    local result = octree:RaycastSingle(ray, RAY_OBB, 200.0, DRAWABLE_GEOMETRY)
    if not result or not result.node then return nil end

    local eq = self:_findEquipByNode(result.node, roomBaseId)
    if eq then return eq end

    return nil
end

--- 从命中节点沿父链向上查找设备
function M:_findEquipByNode(hitNode, roomBaseId)
    local node = hitNode
    while node do
        local parent = node:GetParent()
        if not parent then break end
        if parent:GetID() == roomBaseId then
            local name = node.name or ""
            if name:sub(1, 6) == "Equip_" then
                local eqId = tonumber(name:sub(7))
                return self.equipments[eqId]
            end
            break
        end
        node = parent
    end
    return nil
end

--- 查找距离世界坐标最近的设备
function M:findNearest(worldPos, maxDist)
    local best = nil
    local bestDist = maxDist or 999
    for _, eq in pairs(self.equipments) do
        if eq.node then
            local ok, dist = pcall(function()
                return (eq.node.worldPosition - worldPos):Length()
            end)
            if ok and dist < bestDist then
                bestDist = dist
                best = eq
            end
        end
    end
    return best, bestDist
end

--- 网格坐标转世界坐标（单格中心）
function M.gridToWorld(gx, gz)
    return gridToWorld(gx, gz)
end

--- 多格设备中心世界坐标
function M.equipCenterWorld(gx, gz, gw, gd)
    return equipCenterWorld(gx, gz, gw, gd)
end

--- 世界坐标转小格坐标
function M.worldToGrid(wx, wz)
    local gx = math.floor((wx + W / 2) / ESTEP)
    local gz = math.floor((wz + D / 2) / ESTEP)
    return gx, gz
end

--- 世界坐标转地板大格坐标
function M.worldToFloorGrid(wx, wz)
    local gx = math.floor((wx + W / 2) / GRID)
    local gz = math.floor((wz + D / 2) / GRID)
    return gx, gz
end

-- ============================================================================
-- 建造模式扩展
-- ============================================================================

--- 检查能否在指定网格放置
function M:canPlace(templateId, gx, gz, ignoreId, rotation)
    local tmpl = EquipmentDB.get(templateId)
    if not tmpl then return false end

    if rotation == true then rotation = 90
    elseif rotation == false or rotation == nil then rotation = 0 end

    local cells = getOccupiedCells(tmpl, rotation)

    for _, cell in ipairs(cells) do
        local cx, cz = gx + cell[1], gz + cell[2]
        if self.floorMgr then
            local fx, fz = fineToFloorGrid(cx, cz)
            if not self.floorMgr:hasFloor(fx, fz) then
                return false
            end
        else
            local fx, fz = fineToFloorGrid(cx, cz)
            if fx < 0 or fz < 0 or fx >= self.gridCols or fz >= self.gridRows then
                return false
            end
        end
        local key = cx .. "," .. cz
        local occupant = self.grid[key]
        if occupant and occupant ~= ignoreId then
            return false
        end
    end
    return true
end

--- 移动已有设备到新网格位置
function M:move(eqId, newGx, newGz)
    local eq = self.equipments[eqId]
    if not eq then return false end
    local rotation = eq.rotation or 0
    if not self:canPlace(eq.templateId, newGx, newGz, eqId, rotation) then
        return false
    end
    -- 清除旧格
    if eq._occupiedCells then
        for _, cell in ipairs(eq._occupiedCells) do
            self.grid[(eq.gridX + cell[1]) .. "," .. (eq.gridZ + cell[2])] = nil
        end
    else
        for dx = 0, eq.gridW - 1 do
            for dz = 0, eq.gridD - 1 do
                self.grid[(eq.gridX + dx) .. "," .. (eq.gridZ + dz)] = nil
            end
        end
    end
    -- 设置新位置
    eq.gridX = newGx
    eq.gridZ = newGz
    local moveTmpl = EquipmentDB.get(eq.templateId)
    if moveTmpl then
        local cells, bw, bd = getOccupiedCells(moveTmpl, rotation)
        eq._occupiedCells = cells
        eq.gridW = bw
        eq.gridD = bd
    end
    -- 占新格
    if eq._occupiedCells then
        for _, cell in ipairs(eq._occupiedCells) do
            self.grid[(newGx + cell[1]) .. "," .. (newGz + cell[2])] = eqId
        end
    end
    -- 更新 3D 节点位置
    if eq.node then
        local vis = moveTmpl and moveTmpl.visual or {}
        local h = vis.height or 1.0
        local cx, cz = equipCenterWorld(newGx, newGz, eq.gridW, eq.gridD)
        eq.node.position = Vector3(cx, h / 2, cz)
    end
    print("[EquipMgr] 移动: " .. eq.name .. " → (" .. newGx .. "," .. newGz .. ")")
    EventBus.emit("equipment_moved", eq)
    return true
end

-- ============================================================================
-- 幽灵预览（委托给 GhostMgr）
-- ============================================================================

function M:createGhost(templateId)
    return GhostMgr.createGhost(templateId, self.roomBaseNode)
end

function M:updateGhost(ghostNode, templateId, gx, gz, valid, rotation)
    GhostMgr.updateGhost(ghostNode, templateId, gx, gz, valid, rotation)
end

function M:removeGhost(ghostNode)
    GhostMgr.removeGhost(ghostNode)
end

-- ============================================================================
-- 高亮设备
-- ============================================================================

function M:highlightEquip(eqId, on)
    local eq = self.equipments[eqId]
    if not eq or not eq.node then return end
    local tmpl = EquipmentDB.get(eq.templateId)
    if not tmpl or not tmpl.visual then return end
    local vis = tmpl.visual
    local model = eq.node:GetComponent("StaticModel")
    if not model then return end

    if on then
        local tint = Config.Build.SELECT_TINT
        model:SetMaterial(Helpers.makeLowpolyMat(tint[1], tint[2], tint[3], vis.metallic or 0.5, vis.roughness or 0.5))
    else
        model:SetMaterial(Helpers.makeLowpolyMat(vis.color[1], vis.color[2], vis.color[3], vis.metallic or 0.5, vis.roughness or 0.5))
    end
end

-- ============================================================================
-- 碰撞体可视化控制
-- ============================================================================

function M:setCollidersVisible(visible)
    for _, eq in pairs(self.equipments) do
        self:setEquipCollidersVisible(eq.id, visible)
    end
end

function M:setEquipCollidersVisible(eqId, visible)
    local eq = self.equipments[eqId]
    if not eq or not eq._colliderNodes then return end
    for _, colNode in ipairs(eq._colliderNodes) do
        colNode:SetEnabledRecursive(visible)
    end
end

--- 为设备添加碰撞体（运行时）
function M:addCollider(eqId, colliderDef)
    local eq = self.equipments[eqId]
    if not eq or not eq.node then return nil end

    local tmpl = EquipmentDB.get(eq.templateId)
    local vis = (tmpl and tmpl.visual) or {}
    local h = vis.height or 1.0
    local gw = (tmpl and tmpl.gridW) or 1
    local gd = (tmpl and tmpl.gridD) or 1
    local depthRatio = (tmpl and tmpl.visualDepthRatio) or 1.0
    local gap = (tmpl and tmpl.visualDepthRatio) and 1.0 or 0.9
    local parentScaleX = gw * ESTEP * gap
    local parentScaleY = h
    local parentScaleZ = gd * ESTEP * gap * depthRatio

    if not eq._colliderNodes then eq._colliderNodes = {} end
    local idx = #eq._colliderNodes + 1

    local off = colliderDef.offset or { 0, 0, 0 }
    local localPosX = off[1] / parentScaleX
    local localPosY = (off[2] - h / 2) / parentScaleY
    local localPosZ = off[3] / parentScaleZ

    -- 真实物理碰撞体
    local shape = eq.node:CreateComponent("CollisionShape")
    if colliderDef.shape == "box" then
        shape:SetBox(
            Vector3(colliderDef.size[1] / parentScaleX, colliderDef.size[2] / parentScaleY, colliderDef.size[3] / parentScaleZ),
            Vector3(localPosX, localPosY, localPosZ)
        )
    elseif colliderDef.shape == "cylinder" then
        shape:SetCylinder(
            colliderDef.size[1] / parentScaleX,
            colliderDef.size[2] / parentScaleY,
            Vector3(localPosX, localPosY, localPosZ)
        )
    elseif colliderDef.shape == "sphere" then
        shape:SetSphere(
            colliderDef.size[1] / parentScaleX,
            Vector3(localPosX, localPosY, localPosZ)
        )
    end

    -- 红色可视化
    local colNode = eq.node:CreateChild("Collider_" .. idx)
    colNode.position = Vector3(localPosX, localPosY, localPosZ)

    local colliderMat = Helpers.makeLowpolyMatAlpha(0.9, 0.15, 0.1, 0.35, 0.0, 0.8)
    local vizModel = colNode:CreateComponent("StaticModel")

    if colliderDef.shape == "box" then
        colNode.scale = Vector3(colliderDef.size[1] / parentScaleX, colliderDef.size[2] / parentScaleY, colliderDef.size[3] / parentScaleZ)
        vizModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    elseif colliderDef.shape == "cylinder" then
        colNode.scale = Vector3(colliderDef.size[1] / parentScaleX, colliderDef.size[2] / parentScaleY, colliderDef.size[1] / parentScaleZ)
        vizModel:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
    elseif colliderDef.shape == "sphere" then
        colNode.scale = Vector3(colliderDef.size[1] / parentScaleX, colliderDef.size[1] / parentScaleY, colliderDef.size[1] / parentScaleZ)
        vizModel:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    end

    vizModel:SetMaterial(colliderMat)
    vizModel.castShadows = false
    colNode:SetEnabledRecursive(true)

    eq._colliderNodes[idx] = colNode
    print("[EquipMgr] 添加碰撞体 #" .. idx .. " → " .. eq.name)
    return idx
end

--- 移除设备的指定碰撞体
function M:removeCollider(eqId, colliderIdx)
    local eq = self.equipments[eqId]
    if not eq or not eq._colliderNodes then return end
    local colNode = eq._colliderNodes[colliderIdx]
    if colNode then
        colNode:Remove()
        table.remove(eq._colliderNodes, colliderIdx)
        print("[EquipMgr] 移除碰撞体 #" .. colliderIdx .. " ← " .. eq.name)
    end
end

--- 获取设备碰撞体数量
function M:getColliderCount(eqId)
    local eq = self.equipments[eqId]
    if not eq or not eq._colliderNodes then return 0 end
    return #eq._colliderNodes
end

--- 获取设备碰撞体节点列表
function M:getColliderNodes(eqId)
    local eq = self.equipments[eqId]
    if not eq then return {} end
    return eq._colliderNodes or {}
end

-- ============================================================================
-- 灯光组件访问
-- ============================================================================

function M:getLightComponent(eqId)
    local eq = self.equipments[eqId]
    if not eq then return nil end
    return eq._lightComponent
end

function M:setLightProperty(eqId, prop, value)
    local light = self:getLightComponent(eqId)
    if not light then return end
    if prop == "color" then
        light.color = Color(value[1], value[2], value[3])
    elseif prop == "brightness" then
        light.brightness = value
    elseif prop == "range" then
        light.range = value
    elseif prop == "castShadows" then
        light.castShadows = value
    end
end

function M:isLightEquipment(eqId)
    local eq = self.equipments[eqId]
    if not eq then return false end
    return eq._lightComponent ~= nil
end

--- 清理所有设备上手动添加的多余碰撞体
function M:trimExtraColliders()
    local totalRemoved = 0
    for eqId, eq in pairs(self.equipments) do
        if eq._colliderNodes then
            local tmpl = EquipmentDB.get(eq.templateId)
            local initCount = (tmpl and tmpl.colliders) and #tmpl.colliders or 0
            while #eq._colliderNodes > initCount do
                local idx = #eq._colliderNodes
                local colNode = eq._colliderNodes[idx]
                if colNode then
                    colNode:Remove()
                end
                table.remove(eq._colliderNodes, idx)
                totalRemoved = totalRemoved + 1
            end
        end
    end
    if totalRemoved > 0 then
        print("[EquipMgr] 清理了 " .. totalRemoved .. " 个多余碰撞体")
    end
    return totalRemoved
end

return M
