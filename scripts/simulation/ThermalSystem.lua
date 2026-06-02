-- simulation/ThermalSystem.lua  —— 散热系统
-- 每 tick 计算室温变化：设备发热 vs 散热器冷却 vs 自然散热
local EquipmentDB = require("equipment.EquipmentDB")

local M = {}
M.__index = M

--- 环境基准温度（高空越高越冷）
local BASE_AMBIENT = 15.0

function M.new()
    local self = setmetatable({}, M)
    self.roomTemp = 22.0        -- 当前室温 (°C)
    self.totalHeat = 0          -- 本 tick 总产热
    self.totalCooling = 0       -- 本 tick 总冷却
    self.overheating = false    -- 过热警告
    return self
end

--- 每 tick 计算温度变化
--- @param equipments table[]
--- @param dt number
function M:tick(equipments, dt)
    self.totalHeat = 0
    self.totalCooling = 0

    for _, eq in ipairs(equipments) do
        if eq:isOperational() then
            self.totalHeat    = self.totalHeat    + eq.heatOutput
            self.totalCooling = self.totalCooling + eq.coolingPower
        end
    end

    -- 净热量影响室温（系数控制变化速率）
    local netHeat = self.totalHeat - self.totalCooling
    self.roomTemp = self.roomTemp + netHeat * 0.02 * dt

    -- 自然散热（趋向环境温度）
    self.roomTemp = self.roomTemp + (BASE_AMBIENT - self.roomTemp) * 0.01 * dt

    -- 钳制范围
    self.roomTemp = math.max(0.0, math.min(80.0, self.roomTemp))

    -- 过热警告
    self.overheating = (self.roomTemp > 45.0)

    -- 更新各设备自身温度（趋近室温）
    for _, eq in ipairs(equipments) do
        eq.temperature = eq.temperature + (self.roomTemp - eq.temperature) * 0.15 * dt
    end
end

return M
