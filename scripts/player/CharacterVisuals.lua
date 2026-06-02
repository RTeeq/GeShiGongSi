-- ============================================================================
-- CharacterVisuals.lua — 角色视觉效果：遮挡物半透明化
-- 当相机→角色之间有物体遮挡时，将遮挡物变为半透明让角色可见
-- 仅对射线直接命中的 drawable 节点做透明，不影响整棵物品树
-- 使用材质替换 + 延迟恢复 防止闪烁
-- ============================================================================

local Helpers = require("utils.Helpers")

---@class CharacterVisuals
local CharacterVisuals = {}
CharacterVisuals.__index = CharacterVisuals

-- ---------- 常量 ----------
local RAYCAST_MARGIN     = 0.3    -- 射线终点缩短距离，避免击中角色自身
local RESTORE_DELAY      = 0.35   -- 节点不再遮挡后延迟恢复的秒数（防止闪烁）
local OCCLUDE_ALPHA      = 0.20   -- 遮挡物的透明度（0=全透明, 1=不透明）
local SPREAD_OFFSETS     = {       -- 多射线偏移量（角色空间），扩大检测范围
    Vector3(0,    0.4, 0),         -- 中心（胶囊中部）
    Vector3(0,    1.0, 0),         -- 头部
    Vector3(0,    0.0, 0),         -- 脚部
    Vector3( 0.35, 0.5, 0),        -- 右侧
    Vector3(-0.35, 0.5, 0),        -- 左侧
}

--- 创建角色视觉效果
---@param pigeonController PigeonController
---@param scene Scene
---@return CharacterVisuals
function CharacterVisuals.new(pigeonController, scene)
    local self = setmetatable({}, CharacterVisuals)
    self.pigeon = pigeonController
    self.scene  = scene
    -- 被遮挡节点追踪: occluded[nodeID] = { node, model, origMats, restoreTimer }
    self.occluded = {}
    -- 缓存半透明材质（复用，不每帧创建）
    self._transMat = Helpers.makeLowpolyMatAlpha(0.6, 0.7, 0.85, OCCLUDE_ALPHA, 0.0, 0.9)
    return self
end

--- 检查节点是否属于角色自身（含子节点）
---@param hitNode Node
---@return boolean
function CharacterVisuals:_isCharacterNode(hitNode)
    local pigeonNode = self.pigeon:getNode()
    local check = hitNode
    while check do
        if check == pigeonNode then return true end
        check = check.parent
    end
    return false
end

--- 对单个 drawable 节点保存原始材质并设为半透明
---@param node Node
---@param model StaticModel|AnimatedModel
function CharacterVisuals:_makeTransparent(node, model)
    local nodeID = node:GetID()
    if self.occluded[nodeID] then
        -- 已在遮挡状态，重置恢复计时器
        self.occluded[nodeID].restoreTimer = 0
        return
    end

    local numGeom = model:GetNumGeometries()
    if numGeom <= 0 then return end

    -- 保存原始材质
    local origMats = {}
    for i = 0, numGeom - 1 do
        local ok, m = pcall(function() return model:GetMaterial(i) end)
        if ok and m then
            origMats[i] = m
        end
    end

    -- 替换为半透明材质
    for i = 0, numGeom - 1 do
        pcall(function() model:SetMaterial(i, self._transMat) end)
    end

    self.occluded[nodeID] = {
        node = node,
        model = model,
        origMats = origMats,
        restoreTimer = 0,
    }
end

--- 恢复单个节点的原始材质
---@param info table
function CharacterVisuals:_restoreOne(info)
    if info.model then
        for slot, mat in pairs(info.origMats) do
            pcall(function() info.model:SetMaterial(slot, mat) end)
        end
    end
end

-- ===================================================================
-- 每帧更新
-- ===================================================================

--- 更新遮挡检测
---@param dt number
---@param cameraNode Node
function CharacterVisuals:update(dt, cameraNode)
    if not self.pigeon or self.pigeon:isDestroyed() then
        self:_restoreAll()
        return
    end

    local charBasePos = self.pigeon:getWorldPosition()
    local camPos      = cameraNode.worldPosition

    -- 太近不检测
    local baseDist = (charBasePos - camPos):Length()
    if baseDist < 1.0 then
        self:_restoreAllGradual(dt)
        return
    end

    ---@type Octree
    local octree = self.scene:GetComponent("Octree")
    if not octree then
        self:_restoreAllGradual(dt)
        return
    end

    -- ---------- 多射线检测，收集所有遮挡的 drawable 节点 ----------
    local hitThisFrame = {}  -- { [nodeID] = true }

    for _, offset in ipairs(SPREAD_OFFSETS) do
        local target = charBasePos + offset
        local toTarget = target - camPos
        local dist = toTarget:Length()
        if dist > 1.0 then
            local dir = toTarget:Normalized()
            local ray = Ray(camPos, dir)
            local results = octree:Raycast(ray, RAY_OBB, dist - RAYCAST_MARGIN, DRAWABLE_GEOMETRY)
            if results then
                for _, result in ipairs(results) do
                    if result and result.drawable then
                        local hitNode = result.drawable:GetNode()
                        if hitNode and not self:_isCharacterNode(hitNode) then
                            local nodeID = hitNode:GetID()
                            hitThisFrame[nodeID] = true

                            -- 获取 drawable 所属的模型组件
                            if not self.occluded[nodeID] then
                                local model = hitNode:GetComponent("StaticModel")
                                if not model then
                                    model = hitNode:GetComponent("AnimatedModel")
                                end
                                if model then
                                    self:_makeTransparent(hitNode, model)
                                end
                            else
                                -- 已经透明，重置计时器
                                self.occluded[nodeID].restoreTimer = 0
                            end
                        end
                    end
                end
            end
        end
    end

    -- ---------- 不再遮挡的节点：延迟恢复 ----------
    local toRemove = {}
    for nodeID, info in pairs(self.occluded) do
        if not hitThisFrame[nodeID] then
            info.restoreTimer = info.restoreTimer + dt
            if info.restoreTimer >= RESTORE_DELAY then
                self:_restoreOne(info)
                table.insert(toRemove, nodeID)
            end
        end
    end

    for _, nodeID in ipairs(toRemove) do
        self.occluded[nodeID] = nil
    end
end

--- 逐步恢复所有（距离太近时调用）
function CharacterVisuals:_restoreAllGradual(dt)
    local toRemove = {}
    for nodeID, info in pairs(self.occluded) do
        info.restoreTimer = info.restoreTimer + (dt or 1.0)
        if info.restoreTimer >= RESTORE_DELAY then
            self:_restoreOne(info)
            table.insert(toRemove, nodeID)
        end
    end
    for _, nodeID in ipairs(toRemove) do
        self.occluded[nodeID] = nil
    end
end

--- 立即恢复所有（销毁时调用）
function CharacterVisuals:_restoreAll()
    for _, info in pairs(self.occluded) do
        self:_restoreOne(info)
    end
    self.occluded = {}
end

--- 销毁
function CharacterVisuals:destroy()
    self:_restoreAll()
    self.pigeon = nil
end

return CharacterVisuals
