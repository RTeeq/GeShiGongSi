-- ============================================================================
-- wiring/WiringGraph.lua — 设备布线图（有向邻接表）
-- 管理所有 Wire 连接，提供拓扑查询和子图遍历
-- ============================================================================

local Wire     = require("wiring.Wire")
local EventBus = require("core.EventBus")

local M = {}
M.__index = M

function M.new()
    local self = setmetatable({}, M)
    self.wires    = {}      -- wireId -> Wire
    self.outEdges = {}      -- equipId -> { wireId, wireId, ... }  出边
    self.inEdges  = {}      -- equipId -> { wireId, wireId, ... }  入边
    return self
end

-- ============================================================================
-- 增 / 删
-- ============================================================================

--- 添加线缆（fromId → toId）
---@param fromId number
---@param toId number
---@param grade string|nil
---@return table|nil Wire, string|nil errorMsg
function M:addWire(fromId, toId, grade)
    if fromId == toId then
        return nil, "不能连接自身"
    end
    -- 检查重复
    if self:hasWire(fromId, toId) then
        return nil, "已存在相同连接"
    end

    local wire = Wire.new(fromId, toId, grade)
    self.wires[wire.id] = wire

    -- 更新出/入边索引
    if not self.outEdges[fromId] then self.outEdges[fromId] = {} end
    table.insert(self.outEdges[fromId], wire.id)

    if not self.inEdges[toId] then self.inEdges[toId] = {} end
    table.insert(self.inEdges[toId], wire.id)

    EventBus.emit("wire_added", wire)
    return wire
end

--- 移除线缆
---@param wireId number
function M:removeWire(wireId)
    local wire = self.wires[wireId]
    if not wire then return end

    -- 清理出边索引
    local out = self.outEdges[wire.fromId]
    if out then
        for i = #out, 1, -1 do
            if out[i] == wireId then
                table.remove(out, i)
                break
            end
        end
    end

    -- 清理入边索引
    local inE = self.inEdges[wire.toId]
    if inE then
        for i = #inE, 1, -1 do
            if inE[i] == wireId then
                table.remove(inE, i)
                break
            end
        end
    end

    self.wires[wireId] = nil
    EventBus.emit("wire_removed", wire)
end

--- 移除与某设备相关的所有线缆（设备被删除时调用）
---@param equipId number
---@return number removedCount
function M:removeAllForEquip(equipId)
    local removed = 0
    -- 收集要删除的 wireId（避免遍历中修改）
    local toRemove = {}

    local out = self.outEdges[equipId]
    if out then
        for _, wid in ipairs(out) do
            toRemove[wid] = true
        end
    end

    local inE = self.inEdges[equipId]
    if inE then
        for _, wid in ipairs(inE) do
            toRemove[wid] = true
        end
    end

    for wid in pairs(toRemove) do
        self:removeWire(wid)
        removed = removed + 1
    end
    return removed
end

-- ============================================================================
-- 查询
-- ============================================================================

--- 检查 fromId → toId 是否已有线缆
---@return boolean
function M:hasWire(fromId, toId)
    local out = self.outEdges[fromId]
    if not out then return false end
    for _, wid in ipairs(out) do
        local w = self.wires[wid]
        if w and w.toId == toId then return true end
    end
    return false
end

--- 获取单条线缆
---@param wireId number
---@return table|nil Wire
function M:getWire(wireId)
    return self.wires[wireId]
end

--- 获取所有线缆列表
---@return table[] Wire[]
function M:getAllWires()
    local result = {}
    for _, w in pairs(self.wires) do
        result[#result + 1] = w
    end
    return result
end

--- 获取某设备的所有出边线缆
---@param equipId number
---@return table[] Wire[]
function M:getOutWires(equipId)
    local result = {}
    local out = self.outEdges[equipId]
    if out then
        for _, wid in ipairs(out) do
            local w = self.wires[wid]
            if w then result[#result + 1] = w end
        end
    end
    return result
end

--- 获取某设备的所有入边线缆
---@param equipId number
---@return table[] Wire[]
function M:getInWires(equipId)
    local result = {}
    local inE = self.inEdges[equipId]
    if inE then
        for _, wid in ipairs(inE) do
            local w = self.wires[wid]
            if w then result[#result + 1] = w end
        end
    end
    return result
end

--- 获取与某设备相关的所有线缆（出边 + 入边）
---@param equipId number
---@return table[] Wire[]
function M:getWiresForEquip(equipId)
    local seen = {}
    local result = {}
    local function collect(list)
        if not list then return end
        for _, wid in ipairs(list) do
            if not seen[wid] then
                seen[wid] = true
                local w = self.wires[wid]
                if w then result[#result + 1] = w end
            end
        end
    end
    collect(self.outEdges[equipId])
    collect(self.inEdges[equipId])
    return result
end

--- BFS 获取从指定设备可达的连通分量（忽略方向）
---@param startId number  起始设备 ID
---@return table  { equipId = true, ... }
function M:getConnectedComponent(startId)
    local visited = {}
    local queue = { startId }
    visited[startId] = true

    while #queue > 0 do
        local current = table.remove(queue, 1)

        -- 出边
        local out = self.outEdges[current]
        if out then
            for _, wid in ipairs(out) do
                local w = self.wires[wid]
                if w and not visited[w.toId] then
                    visited[w.toId] = true
                    queue[#queue + 1] = w.toId
                end
            end
        end

        -- 入边
        local inE = self.inEdges[current]
        if inE then
            for _, wid in ipairs(inE) do
                local w = self.wires[wid]
                if w and not visited[w.fromId] then
                    visited[w.fromId] = true
                    queue[#queue + 1] = w.fromId
                end
            end
        end
    end

    return visited
end

--- 获取线缆总数
---@return number
function M:wireCount()
    local n = 0
    for _ in pairs(self.wires) do n = n + 1 end
    return n
end

--- 获取图中涉及的所有设备 ID
---@return table { equipId = true, ... }
function M:getAllEquipIds()
    local ids = {}
    for _, w in pairs(self.wires) do
        ids[w.fromId] = true
        ids[w.toId] = true
    end
    return ids
end

-- ============================================================================
-- 序列化
-- ============================================================================

--- 序列化整个图
---@return table[]
function M:serialize()
    local result = {}
    for _, w in pairs(self.wires) do
        result[#result + 1] = w:serialize()
    end
    return result
end

--- 从序列化数据重建图
---@param dataList table[]
---@param idMap table|nil  旧 id → 新 id 映射
function M:deserialize(dataList, idMap)
    for _, data in ipairs(dataList or {}) do
        local wire = Wire.deserialize(data, idMap)
        self.wires[wire.id] = wire
        -- 重建索引
        if not self.outEdges[wire.fromId] then self.outEdges[wire.fromId] = {} end
        table.insert(self.outEdges[wire.fromId], wire.id)
        if not self.inEdges[wire.toId] then self.inEdges[wire.toId] = {} end
        table.insert(self.inEdges[wire.toId], wire.id)
    end
end

--- 清空所有数据
function M:clear()
    self.wires    = {}
    self.outEdges = {}
    self.inEdges  = {}
end

return M
