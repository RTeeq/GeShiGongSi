-- simulation/ResourceEconomy.lua  —— A/P 双资源经济系统
-- A = 基础物质（由进阶设备生产）
-- P = 电力点数（由电力盈余转换）
-- "初代物理大模型"每秒消耗 1A + 1P，驱动攀升速度
local EquipmentDB = require("equipment.EquipmentDB")

local M = {}
M.__index = M

-- 电力盈余 → P 的转换率 (1 kW surplus = 0.1 P/s)
local P_CONVERSION_RATE = 0.1

-- 每个"初代物理大模型"每秒消耗的 A 和 P
local MODEL_CONSUME_A = 1.0
local MODEL_CONSUME_P = 1.0

-- 每消耗 1A+1P 产生的攀升速度加成 (m/s)
local ALTITUDE_PER_CONSUME = 0.5

function M.new()
    local self = setmetatable({}, M)
    -- 累计资源
    self.amountA = 0        -- 当前 A 储量
    self.amountP = 0        -- 当前 P 储量

    -- 速率（上一 tick 的统计，供 UI 显示）
    self.rateA = 0          -- A 净收入/s
    self.rateP = 0          -- P 净收入/s
    self.incomeA = 0        -- A 总产出/s
    self.incomeP = 0        -- P 总产出/s
    self.consumeA = 0       -- A 总消耗/s
    self.consumeP = 0       -- P 总消耗/s

    -- 攀升加成
    self.altitudeGain = 0   -- m/s

    -- 模型运行计数
    self.activeModels = 0
    return self
end

--- 每 tick 更新资源经济
--- @param equipments table[]  所有设备实例
--- @param powerSurplus number  电力盈余 (kW)
--- @param dt number  tick 步长 (秒)
function M:tick(equipments, powerSurplus, dt)
    -- 1. 计算 P 收入（电力盈余转换）
    local pIncome = 0
    if powerSurplus > 0 then
        pIncome = powerSurplus * P_CONVERSION_RATE
    end

    -- 2. 计算 A 收入（进阶设备产出）
    local aIncome = 0
    for _, eq in ipairs(equipments) do
        if eq:isOperational() and eq.apOutput and eq.apOutput > 0 then
            aIncome = aIncome + eq.apOutput
        end
    end

    -- 3. 计算模型消耗（SERVER 类别中 isPhysicsModel 的设备）
    local modelCount = 0
    for _, eq in ipairs(equipments) do
        if eq:isOperational() and eq.isPhysicsModel then
            modelCount = modelCount + 1
        end
    end
    self.activeModels = modelCount

    local aConsume = modelCount * MODEL_CONSUME_A
    local pConsume = modelCount * MODEL_CONSUME_P

    -- 4. 如果资源不足以维持所有模型消耗，按比例降低
    local actualAConsume = math.min(aConsume, self.amountA / dt + aIncome)
    local actualPConsume = math.min(pConsume, self.amountP / dt + pIncome)
    -- 取两者中更低的比例
    local ratio = 1.0
    if aConsume > 0 then
        ratio = math.min(ratio, actualAConsume / aConsume)
    end
    if pConsume > 0 then
        ratio = math.min(ratio, actualPConsume / pConsume)
    end
    actualAConsume = aConsume * ratio
    actualPConsume = pConsume * ratio

    -- 5. 更新储量
    self.amountA = math.max(0, self.amountA + (aIncome - actualAConsume) * dt)
    self.amountP = math.max(0, self.amountP + (pIncome - actualPConsume) * dt)

    -- 6. 记录速率（供 UI 显示）
    self.incomeA = aIncome
    self.incomeP = pIncome
    self.consumeA = actualAConsume
    self.consumeP = actualPConsume
    self.rateA = aIncome - actualAConsume
    self.rateP = pIncome - actualPConsume

    -- 7. 攀升速度 = 实际消耗量 × 系数
    self.altitudeGain = math.min(actualAConsume, actualPConsume) * ALTITUDE_PER_CONSUME
end

--- 检查是否能负担建造成本
--- @param costA number
--- @param costP number
--- @return boolean
function M:canAfford(costA, costP)
    return self.amountA >= (costA or 0) and self.amountP >= (costP or 0)
end

--- 扣除建造成本
--- @param costA number
--- @param costP number
--- @return boolean  成功返回 true
function M:spend(costA, costP)
    costA = costA or 0
    costP = costP or 0
    if not self:canAfford(costA, costP) then
        return false
    end
    self.amountA = self.amountA - costA
    self.amountP = self.amountP - costP
    return true
end

--- 获取攀升速度加成 (m/s)
function M:getAltitudeGain()
    return self.altitudeGain
end

--- 获取 A/P 数据（供 UI 显示）
function M:getData()
    return {
        amountA = self.amountA,
        amountP = self.amountP,
        rateA = self.rateA,
        rateP = self.rateP,
        incomeA = self.incomeA,
        incomeP = self.incomeP,
        consumeA = self.consumeA,
        consumeP = self.consumeP,
        activeModels = self.activeModels,
    }
end

return M
