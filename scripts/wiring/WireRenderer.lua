-- ============================================================================
-- wiring/WireRenderer.lua — 线缆 3D 可视化
-- 每条 Wire 用一根 Cylinder 连接两端设备的中心点（Y偏移以避免穿地板）
-- 颜色编码：
--   - 正常: 线缆等级色（铜/蓝/紫）
--   - 过载: 红色闪烁
--   - 选中: 黄色高亮
-- ============================================================================

local Wire        = require("wiring.Wire")
local Helpers     = require("utils.Helpers")
local EquipmentDB = require("equipment.EquipmentDB")

local M = {}
M.__index = M

--- 线缆等级对应的颜色
local GRADE_COLORS = {
    [Wire.Grade.BASIC]    = { 0.85, 0.55, 0.2  },  -- 铜色
    [Wire.Grade.STANDARD] = { 0.2,  0.5,  0.85 },  -- 蓝色
    [Wire.Grade.HEAVY]    = { 0.6,  0.25, 0.8  },  -- 紫色
}

local OVERLOAD_COLOR   = { 0.95, 0.15, 0.1 }
local HIGHLIGHT_COLOR  = { 1.0,  0.9,  0.2 }
local WIRE_RADIUS      = 0.03  -- 线缆半径（米）
local WIRE_Y_OFFSET    = 0.15  -- 线缆 Y 偏移（避免穿入地板）

--- 创建线缆渲染器
---@param wiringGraph table  WiringGraph 实例
---@param equipMgr table     EquipmentManager 实例
---@param parentNode Node    线缆的父场景节点（通常是 roomBaseNode）
---@return table WireRenderer
function M.new(wiringGraph, equipMgr, parentNode)
    local self = setmetatable({}, M)
    self.graph      = wiringGraph
    self.equipMgr   = equipMgr
    self.parentNode = parentNode

    -- wireId -> { node, model, mat }
    self.wireNodes = {}

    -- 高亮的 wireId 集合
    self.highlighted = {}

    -- 是否可见（整体控制）
    self.visible = false

    -- 脏标记：延迟到下一帧 sync，避免批量删除时连锁同步
    self.dirty = false

    -- 容器节点
    self.containerNode = parentNode:CreateChild("WireContainer")

    return self
end

--- 标记需要同步（在下一次 syncIfDirty 时执行，避免批量操作中连锁调用）
function M:markDirty()
    self.dirty = true
end

--- 若脏则同步，适合在帧更新末尾调用
function M:syncIfDirty()
    if self.dirty then
        self.dirty = false
        self:sync()
    end
end

--- 设置整体可见性
---@param v boolean
function M:setVisible(v)
    self.visible = v
    self.containerNode:SetEnabledRecursive(v)
end

--- 高亮指定 wireId（清除之前的高亮）
---@param wireId number|nil  nil 清除所有高亮
function M:setHighlight(wireId)
    -- 还原之前高亮的线缆（清除 colorKey 强制刷新）
    for hid in pairs(self.highlighted) do
        if self.wireNodes[hid] then self.wireNodes[hid].colorKey = nil end
        self:_updateWireColor(hid)
    end
    self.highlighted = {}

    if wireId then
        self.highlighted[wireId] = true
        if self.wireNodes[wireId] then self.wireNodes[wireId].colorKey = nil end
        self:_updateWireColor(wireId)
    end
end

--- 高亮与某设备关联的所有线缆
---@param equipId number
function M:highlightForEquip(equipId)
    for hid in pairs(self.highlighted) do
        if self.wireNodes[hid] then self.wireNodes[hid].colorKey = nil end
        self:_updateWireColor(hid)
    end
    self.highlighted = {}

    local wires = self.graph:getWiresForEquip(equipId)
    for _, w in ipairs(wires) do
        self.highlighted[w.id] = true
        self:_updateWireColor(w.id)
    end
end

--- 清除所有高亮
function M:clearHighlight()
    self:setHighlight(nil)
end

--- 同步渲染：确保场景节点与 WiringGraph 数据一致
--- 每帧或每次图变化后调用
function M:sync()
    -- 收集当前图中的 wireId
    local currentIds = {}
    for _, w in pairs(self.graph.wires) do
        currentIds[w.id] = true
    end

    -- 移除场景中多余的节点（被删除的线缆）
    for wid, info in pairs(self.wireNodes) do
        if not currentIds[wid] then
            if info.node then
                info.node:Remove()
            end
            self.wireNodes[wid] = nil
        end
    end

    -- 为新线缆创建节点 / 更新已有线缆位置
    for _, w in pairs(self.graph.wires) do
        local info = self.wireNodes[w.id]
        if not info then
            info = self:_createWireNode(w)
            self.wireNodes[w.id] = info
        end
        self:_updateWireTransform(w, info)
        self:_updateWireColor(w.id)
    end
end

--- 完全重建所有线缆节点
function M:rebuild()
    -- 清除所有现有节点
    for _, info in pairs(self.wireNodes) do
        if info.node then info.node:Remove() end
    end
    self.wireNodes = {}
    self.highlighted = {}
    self:sync()
end

--- 销毁渲染器
function M:destroy()
    for _, info in pairs(self.wireNodes) do
        if info.node then info.node:Remove() end
    end
    self.wireNodes = {}
    if self.containerNode then
        self.containerNode:Remove()
        self.containerNode = nil
    end
end

-- ============================================================================
-- 内部方法
-- ============================================================================

--- 为一条 Wire 创建 3D 圆柱节点
---@param wire table Wire
---@return table { node, model, mat }
function M:_createWireNode(wire)
    local node = self.containerNode:CreateChild("Wire_" .. wire.id)

    -- 材质（初始颜色）
    local gc = GRADE_COLORS[wire.grade] or GRADE_COLORS[Wire.Grade.BASIC]
    local mat = Helpers.makeLowpolyMat(gc[1], gc[2], gc[3], 0.6, 0.4)

    local model = node:CreateComponent("StaticModel")
    model:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
    model:SetMaterial(mat)
    model.castShadows = false

    return { node = node, model = model, mat = mat, grade = wire.grade }
end

--- 更新线缆的位置和朝向（从 fromEquip → toEquip）
---@param wire table Wire
---@param info table { node, model, mat }
function M:_updateWireTransform(wire, info)
    local fromEq = self.equipMgr:get(wire.fromId)
    local toEq   = self.equipMgr:get(wire.toId)
    if not fromEq or not toEq or not fromEq.node or not toEq.node then
        info.node:SetEnabledRecursive(false)
        return
    end

    info.node:SetEnabledRecursive(self.visible)

    local posA = fromEq.node.worldPosition
    local posB = toEq.node.worldPosition

    -- 线缆连接点：设备中心 + Y 偏移
    local a = Vector3(posA.x, WIRE_Y_OFFSET, posA.z)
    local b = Vector3(posB.x, WIRE_Y_OFFSET, posB.z)

    local diff = b - a
    local dist = diff:Length()

    -- 两端重合时隐藏线缆，避免零向量导致 FromRotationTo 崩溃
    if dist < 0.01 then
        info.node:SetEnabledRecursive(false)
        return
    end

    local mid = (a + b) * 0.5
    info.node.worldPosition = mid

    -- Cylinder 默认沿 Y 轴，需要旋转到 diff 方向
    local dir = diff * (1.0 / dist)  -- 手动归一化，避免 Normalized() 对零向量的未定义行为
    -- 计算从 Y 轴旋转到 dir 的四元数
    local q = Quaternion()
    q:FromRotationTo(Vector3.UP, dir)
    info.node.worldRotation = q

    -- 缩放：Cylinder 默认高度=1, 直径=1
    -- X/Z = 线径, Y = 距离
    info.node.scale = Vector3(WIRE_RADIUS * 2, dist, WIRE_RADIUS * 2)
end

--- 计算线缆当前应有的颜色状态 key
---@param wireId number
---@return string|nil colorKey
function M:_getColorKey(wireId)
    if self.highlighted[wireId] then return "highlight" end
    local wire = self.graph:getWire(wireId)
    if not wire then return nil end
    if wire.overload then return "overload" end
    return wire.grade or "basic"
end

--- 更新线缆颜色（根据状态），仅在颜色状态变化时重建材质
---@param wireId number
function M:_updateWireColor(wireId)
    local info = self.wireNodes[wireId]
    if not info then return end

    local wire = self.graph:getWire(wireId)
    if not wire then return end

    local colorKey = self:_getColorKey(wireId)
    -- 颜色状态未变化，跳过材质重建
    if info.colorKey == colorKey then return end
    info.colorKey = colorKey

    local r, g, b
    if self.highlighted[wireId] then
        r, g, b = HIGHLIGHT_COLOR[1], HIGHLIGHT_COLOR[2], HIGHLIGHT_COLOR[3]
    elseif wire.overload then
        r, g, b = OVERLOAD_COLOR[1], OVERLOAD_COLOR[2], OVERLOAD_COLOR[3]
    else
        local gc = GRADE_COLORS[wire.grade] or GRADE_COLORS[Wire.Grade.BASIC]
        r, g, b = gc[1], gc[2], gc[3]
    end

    local mat = Helpers.makeLowpolyMat(r, g, b, 0.6, 0.4)
    info.model:SetMaterial(mat)
    info.mat = mat
end

return M
