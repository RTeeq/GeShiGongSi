-- simulation/SimulationTick.lua  —— 模拟主循环调度器
-- 按固定步长驱动 电力→散热→算力→经济 四大子系统
local PowerGrid         = require("simulation.PowerGrid")
local ThermalSystem     = require("simulation.ThermalSystem")
local ComputeSystem     = require("simulation.ComputeSystem")
local ResourceEconomy   = require("simulation.ResourceEconomy")
local WiringPowerSolver = require("wiring.WiringPowerSolver")
local EventBus          = require("core.EventBus")

local M = {}
M.__index = M

function M.new(equipmentMgr)
    local self = setmetatable({}, M)
    self.equipmentMgr = equipmentMgr
    self.power   = PowerGrid.new()
    self.thermal = ThermalSystem.new()
    self.compute = ComputeSystem.new()
    self.economy = ResourceEconomy.new()
    self.craftingQueue = nil     -- 合成队列（外部注入）
    self.wiringGraph   = nil     -- 布线图（外部注入，nil 时使用 PowerGrid）
    self.wiringSolver  = nil     -- 布线功率求解器
    self.tickInterval = 0.5     -- 模拟步长（秒）
    self.accumulator  = 0
    self.tickCount    = 0
    return self
end

--- 注入合成队列（由 main.lua 调用）
---@param queue table  CraftingQueue 实例
function M:setCraftingQueue(queue)
    self.craftingQueue = queue
end

--- 注入布线图（由 main.lua 调用，启用基于拓扑的电力分配）
---@param graph table  WiringGraph 实例
function M:setWiringGraph(graph)
    self.wiringGraph  = graph
    self.wiringSolver = WiringPowerSolver.new(graph)
end

--- 获取布线求解器（供 UI 层读取设备供电状态）
---@return table|nil  WiringPowerSolver 或 nil
function M:getWiringSolver()
    return self.wiringSolver
end

--- 获取布线图引用
---@return table|nil  WiringGraph 或 nil
function M:getWiringGraph()
    return self.wiringGraph
end

--- 每帧调用，内部按固定步长驱动模拟
function M:update(dt)
    self.accumulator = self.accumulator + dt
    if self.accumulator < self.tickInterval then return end
    self.accumulator = self.accumulator - self.tickInterval

    local all = self.equipmentMgr:getAll()
    local tickDt = self.tickInterval

    -- 顺序：电力 → 散热 → 算力 → 经济
    -- 如果有布线图，使用拓扑感知的求解器；否则退回全局汇总
    if self.wiringSolver and self.wiringGraph and self.wiringGraph:wireCount() > 0 then
        self.wiringSolver:tick(all, tickDt)
        -- 同步到 self.power 以保持下游兼容
        self.power.totalGeneration = self.wiringSolver.totalGeneration
        self.power.totalDemand     = self.wiringSolver.totalDemand
        self.power.surplus         = self.wiringSolver.surplus
        self.power.fuelWarning     = self.wiringSolver.fuelWarning
    else
        self.power:tick(all, tickDt)
    end
    self.thermal:tick(all, tickDt)
    self.compute:tick(all, self.power.surplus, tickDt)
    self.economy:tick(all, self.power.surplus, tickDt)

    -- 合成队列推进
    if self.craftingQueue then
        self.craftingQueue:update(tickDt)
    end

    self.tickCount = self.tickCount + 1

    -- 每 10 tick (5秒) 广播一次状态
    if self.tickCount % 10 == 0 then
        local ecoData = self.economy:getData()
        EventBus.emit("simulation_status", {
            power       = self.power.totalGeneration,
            demand      = self.power.totalDemand,
            surplus     = self.power.surplus,
            roomTemp    = self.thermal.roomTemp,
            compute     = self.compute.totalCompute,
            efficiency  = self.compute.efficiency,
            altBonus    = self.economy:getAltitudeGain(),
            fuelWarning = self.power.fuelWarning,
            overheating = self.thermal.overheating,
            amountA     = ecoData.amountA,
            amountP     = ecoData.amountP,
            rateA       = ecoData.rateA,
            rateP       = ecoData.rateP,
            activeModels = ecoData.activeModels,
        })
    end
end

--- 获取 A/P 经济驱动的攀升速度
function M:getAltitudeBonus()
    return self.economy:getAltitudeGain()
end

--- 获取 A/P 经济数据（供 UI 使用）
function M:getEconomyData()
    return self.economy:getData()
end

--- 获取 economy 实例引用（供 EquipmentManager 使用）
function M:getEconomy()
    return self.economy
end

--- 获取电力数据（供 UI 使用）
function M:getPowerData()
    return self.power.totalGeneration, self.power.totalDemand, self.power.surplus
end

--- 获取温度数据
function M:getThermalData()
    return self.thermal.roomTemp, self.thermal.totalHeat, self.thermal.totalCooling
end

--- 获取算力数据
function M:getComputeData()
    return self.compute.totalCompute, self.compute.rawCompute, self.compute.efficiency
end

return M
