-- ============================================================================
-- wiring/WiringPowerSolver.lua — 基于布线拓扑的电力分配求解器
--
-- 替代 PowerGrid 的简单全局汇总，实现"发电机 → 线缆 → 用电设备"的
-- 有向功率分配，考虑线缆容量限制和传输损耗。
--
-- 接口契约（与 PowerGrid 兼容）：
--   solver.totalGeneration  -- 总发电量 (kW)
--   solver.totalDemand      -- 总用电需求 (kW)
--   solver.surplus          -- 盈余 (kW)，正=有余电，负=缺电
--   solver.fuelWarning      -- 有发电机即将耗尽燃料
--
-- 额外功能：
--   solver.equipPowerState[equipId] = { supplied, demand, ratio }
--   solver:isEquipPowered(equipId)  -- ratio >= 1.0 表示满功率
-- ============================================================================

local EquipmentDB = require("equipment.EquipmentDB")

local M = {}
M.__index = M

--- 创建求解器
---@param wiringGraph table  WiringGraph 实例
---@return table WiringPowerSolver
function M.new(wiringGraph)
    local self = setmetatable({}, M)
    self.graph = wiringGraph

    -- 与 PowerGrid 兼容的输出
    self.totalGeneration = 0
    self.totalDemand     = 0
    self.surplus         = 0
    self.fuelWarning     = false

    -- 每设备供电状态：equipId -> { supplied, demand, ratio }
    self.equipPowerState = {}

    return self
end

--- 每 tick 求解电力分配
--- 算法概述：
---   1. 遍历所有设备，分类为发电机 / 用电设备
---   2. 处理发电机燃料消耗，计算可用发电量
---   3. 对每个用电设备，沿入边追溯到发电源头，分配功率
---   4. 未被线缆连接的用电设备视为无电（supplied=0）
---   5. 发电机未连线缆也产电，但无人消费（功率浪费）
---
---@param equipments table[]  所有设备实例（来自 EquipmentManager:getAll()）
---@param dt number  时间步长
function M:tick(equipments, dt)
    -- 重置输出
    self.totalGeneration = 0
    self.totalDemand     = 0
    self.fuelWarning     = false
    self.equipPowerState = {}

    -- ----------------------------------------------------------------
    -- Pass 1: 分类设备，处理发电机燃料，计算可用功率
    -- ----------------------------------------------------------------
    local generators   = {}   -- equipId -> { eq, available }
    local consumers    = {}   -- equipId -> { eq, demand }
    local equipById    = {}   -- equipId -> eq

    for _, eq in ipairs(equipments) do
        equipById[eq.id] = eq

        if not eq:isOperational() then
            self.equipPowerState[eq.id] = { supplied = 0, demand = 0, ratio = 0 }
            goto continue_equip
        end

        if eq.category == EquipmentDB.Category.GENERATOR then
            local available = 0
            if eq.fuel > 0 then
                eq.fuel = math.max(0, eq.fuel - eq.fuelRate * dt)
                available = eq.powerOutput
                self.totalGeneration = self.totalGeneration + available
                -- 燃料低于 20% 警告
                if eq.fuelCapacity > 0 and eq.fuel / eq.fuelCapacity < 0.2 then
                    self.fuelWarning = true
                end
            end
            generators[eq.id] = { eq = eq, available = available, allocated = 0 }
            self.equipPowerState[eq.id] = { supplied = 0, demand = 0, ratio = 1.0 }
        else
            local demand = eq.powerDraw or 0
            if demand > 0 then
                consumers[eq.id] = { eq = eq, demand = demand }
                self.totalDemand = self.totalDemand + demand
            else
                -- 无功耗设备，视为满功率
                self.equipPowerState[eq.id] = { supplied = 0, demand = 0, ratio = 1.0 }
            end
        end

        ::continue_equip::
    end

    -- ----------------------------------------------------------------
    -- Pass 2: 基于布线拓扑为每个用电设备分配电力
    --
    -- 策略：对每个用电设备（consumer），BFS 沿入边（反向追溯）
    -- 找到所有可达的发电机，按"距离近优先"分配。
    -- 每条线缆的传输量不超过其容量，并扣除传输损耗。
    -- ----------------------------------------------------------------

    -- 先将所有 wire.flow 清零
    for _, wire in pairs(self.graph.wires) do
        wire.flow = 0
        wire.overload = false
    end

    -- 对每个用电设备进行供电求解
    for consumerId, cInfo in pairs(consumers) do
        local remaining = cInfo.demand   -- 还需要多少 kW
        local supplied  = 0              -- 已获得的 kW

        -- BFS：从 consumer 沿入边反向搜索，找到可达发电机
        -- 同时记录路径上的线缆链（用于分配流量和计算损耗）
        local paths = self:_findPowerPaths(consumerId, generators, equipById)

        -- 按路径损耗从低到高排序（优先走效率高的路径）
        table.sort(paths, function(a, b) return a.totalLoss < b.totalLoss end)

        -- 沿各路径分配
        for _, path in ipairs(paths) do
            if remaining <= 0 then break end

            local gen = generators[path.genId]
            if not gen then goto continue_path end

            -- 发电机剩余可用功率
            local genRemain = gen.available - gen.allocated
            if genRemain <= 0 then goto continue_path end

            -- 路径上线缆的最小剩余容量
            local pathCap = genRemain
            for _, wireInfo in ipairs(path.wires) do
                local wire = wireInfo.wire
                local wireRemain = wire.capacity - wire.flow
                if wireRemain < pathCap then
                    pathCap = wireRemain
                end
            end
            if pathCap <= 0 then goto continue_path end

            -- 考虑传输损耗后到达消费端的实际功率
            local lossFactor = 1.0 - path.totalLoss
            if lossFactor <= 0 then goto continue_path end

            -- 需要从发电机端发出多少才能在消费端得到 remaining
            local needed = math.min(remaining / lossFactor, pathCap)
            local deliver = needed * lossFactor

            -- 分配
            gen.allocated = gen.allocated + needed
            supplied  = supplied  + deliver
            remaining = remaining - deliver

            -- 更新每条线缆的 flow
            for _, wireInfo in ipairs(path.wires) do
                wireInfo.wire.flow = wireInfo.wire.flow + needed
                if wireInfo.wire.flow > wireInfo.wire.capacity then
                    wireInfo.wire.overload = true
                end
            end

            ::continue_path::
        end

        -- 记录此设备的供电状态
        local ratio = (cInfo.demand > 0) and (supplied / cInfo.demand) or 1.0
        self.equipPowerState[consumerId] = {
            supplied = supplied,
            demand   = cInfo.demand,
            ratio    = math.min(ratio, 1.0),
        }
    end

    -- ----------------------------------------------------------------
    -- Pass 3: 汇总
    -- ----------------------------------------------------------------
    self.surplus = self.totalGeneration - self.totalDemand
end

--- 检查某设备是否满功率供电
---@param equipId number
---@return boolean
function M:isEquipPowered(equipId)
    local state = self.equipPowerState[equipId]
    if not state then return false end
    return state.ratio >= 0.999
end

--- 获取某设备的供电比率 (0.0 ~ 1.0)
---@param equipId number
---@return number
function M:getEquipPowerRatio(equipId)
    local state = self.equipPowerState[equipId]
    if not state then return 0.0 end
    return state.ratio
end

-- ============================================================================
-- 内部：BFS 寻找从 consumer 到各 generator 的路径
-- ============================================================================

--- BFS 沿入边反向搜索，找到消费者到各发电机的路径
--- 返回路径列表：{ genId, totalLoss, wires = {{wire, direction}, ...} }
---@param consumerId number
---@param generators table  { [genId] = { eq, available, allocated } }
---@param equipById table   { [equipId] = eq }
---@return table[]
function M:_findPowerPaths(consumerId, generators, equipById)
    local paths = {}

    -- BFS 状态：{ equipId, pathWires = {{wire},...}, visitedSet, cumulativeLoss }
    local queue = {
        { id = consumerId, wires = {}, visited = { [consumerId] = true }, loss = 0 }
    }
    local maxDepth = 20  -- 防止超长链路

    while #queue > 0 do
        local cur = table.remove(queue, 1)

        -- 获取当前节点的入边（谁 → 当前节点）
        local inWires = self.graph:getInWires(cur.id)

        for _, wire in ipairs(inWires) do
            local srcId = wire.fromId
            if cur.visited[srcId] then goto continue_wire end

            local newLoss = cur.loss + wire.loss
            local newWires = {}
            for _, w in ipairs(cur.wires) do
                newWires[#newWires + 1] = w
            end
            newWires[#newWires + 1] = { wire = wire }

            -- 如果源头是发电机，记录这条路径
            if generators[srcId] then
                paths[#paths + 1] = {
                    genId     = srcId,
                    totalLoss = newLoss,
                    wires     = newWires,
                }
            end

            -- 如果源头是 PDU 或其他中继设备，继续搜索
            -- （PDU 是中转节点，不消耗功率用于分配——其自身 powerDraw 作为独立 consumer 处理）
            if not generators[srcId] and #newWires < maxDepth then
                local newVisited = {}
                for k, v in pairs(cur.visited) do newVisited[k] = v end
                newVisited[srcId] = true
                queue[#queue + 1] = {
                    id = srcId,
                    wires = newWires,
                    visited = newVisited,
                    loss = newLoss,
                }
            end

            ::continue_wire::
        end
    end

    return paths
end

return M
