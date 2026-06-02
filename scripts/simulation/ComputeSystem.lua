-- simulation/ComputeSystem.lua  —— 算力系统
-- 每 tick 计算总算力（受过热/欠压影响），转化为海拔攀升加成
local EquipmentDB = require("equipment.EquipmentDB")

local M = {}
M.__index = M

function M.new()
    local self = setmetatable({}, M)
    self.totalCompute = 0       -- 当前有效总算力 (GHz)
    self.rawCompute = 0         -- 满效率总算力
    self.efficiency = 1.0       -- 综合效率 (0~1)
    self.altitudeGain = 0       -- 算力带来的攀升速度加成 (m/s)
    return self
end

--- 每 tick 计算总算力 → 攀升增量
--- @param equipments table[]
--- @param powerSurplus number  电力盈余（负值=缺电）
--- @param dt number
function M:tick(equipments, powerSurplus, dt)
    self.totalCompute = 0
    self.rawCompute = 0

    -- 欠压效率惩罚
    local powerEff = 1.0
    if powerSurplus < 0 then
        -- 缺电越多效率越低，缺 100kW 时降到 0
        powerEff = math.max(0, 1.0 + powerSurplus / 100)
    end

    for _, eq in ipairs(equipments) do
        if eq:isOperational() and eq.category == EquipmentDB.Category.SERVER then
            self.rawCompute = self.rawCompute + eq.computeUnits

            -- 温度效率：超过最佳温度后线性衰减
            local tempEff = 1.0
            if eq.temperature > eq.optimalTemp then
                local overTemp = eq.temperature - eq.optimalTemp
                local range = eq.maxTemp - eq.optimalTemp
                if range > 0 then
                    tempEff = math.max(0, 1.0 - overTemp / range)
                end
            end

            local finalEff = tempEff * powerEff
            self.totalCompute = self.totalCompute + eq.computeUnits * finalEff
        end
    end

    -- 综合效率（用于 UI 显示）
    if self.rawCompute > 0 then
        self.efficiency = self.totalCompute / self.rawCompute
    else
        self.efficiency = 1.0
    end

    -- 算力 → 攀升速度加成 (每 10 GHz = 1 m/s 加成)
    self.altitudeGain = self.totalCompute * 0.1
end

return M
