-- ============================================================================
-- wiring/Wire.lua — 单条线缆数据
-- 连接两个设备（Equipment），方向为 fromId → toId（电力流向）
-- ============================================================================

local M = {}
M.__index = M

local nextWireId = 1

--- 线缆质量等级（影响容量和电阻）
M.Grade = {
    BASIC    = "basic",     -- 铜线  - 容量 100kW
    STANDARD = "standard",  -- 绝缘电缆 - 容量 250kW
    HEAVY    = "heavy",     -- 重型电缆 - 容量 500kW
}

--- 各等级的默认参数
M.GradeParams = {
    [M.Grade.BASIC]    = { capacity = 100, loss = 0.02 },
    [M.Grade.STANDARD] = { capacity = 250, loss = 0.01 },
    [M.Grade.HEAVY]    = { capacity = 500, loss = 0.005 },
}

--- 创建线缆
---@param fromId number  起始设备 Equipment.id
---@param toId number    目标设备 Equipment.id
---@param grade string|nil  线缆等级（默认 BASIC）
---@return table Wire
function M.new(fromId, toId, grade)
    local g = grade or M.Grade.BASIC
    local params = M.GradeParams[g] or M.GradeParams[M.Grade.BASIC]

    local self = setmetatable({}, M)
    self.id       = nextWireId
    nextWireId    = nextWireId + 1

    self.fromId   = fromId      -- 源设备 ID（发电 / PDU 输出端）
    self.toId     = toId        -- 目标设备 ID（用电设备 / PDU 输入端）
    self.grade    = g
    self.capacity = params.capacity   -- 最大传输功率 (kW)
    self.loss     = params.loss       -- 传输损耗比 (0.02 = 2%)

    -- 运行时状态（每 tick 由 Solver 写入）
    self.flow     = 0           -- 当前实际传输功率 (kW)
    self.overload = false       -- 是否过载（flow > capacity）

    return self
end

--- 序列化为纯表（供 MapSeed 保存）
---@return table
function M:serialize()
    return {
        fromId = self.fromId,
        toId   = self.toId,
        grade  = self.grade,
    }
end

--- 从纯表反序列化
---@param data table { fromId, toId, grade }
---@param idMap table|nil  旧 id → 新 id 映射（种子导入用）
---@return table Wire
function M.deserialize(data, idMap)
    local fromId = data.fromId
    local toId   = data.toId
    if idMap then
        fromId = idMap[fromId] or fromId
        toId   = idMap[toId]   or toId
    end
    return M.new(fromId, toId, data.grade)
end

--- 重置 ID 计数器（测试用）
function M._resetIdCounter()
    nextWireId = 1
end

return M
