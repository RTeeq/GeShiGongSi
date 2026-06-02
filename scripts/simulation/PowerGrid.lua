-- simulation/PowerGrid.lua  —— 电力系统
-- 每 tick 计算电力供需，处理发电机燃料消耗和欠压保护
local EquipmentDB = require("equipment.EquipmentDB")

local M = {}
M.__index = M

function M.new()
    local self = setmetatable({}, M)
    self.totalGeneration = 0    -- 当前总发电量 (kW)
    self.totalDemand = 0        -- 当前总用电量 (kW)
    self.surplus = 0            -- 盈余（正=有余电，负=缺电）
    self.fuelWarning = false    -- 有发电机即将耗尽燃料
    return self
end

--- 每 tick 计算电力供需
--- @param equipments table[]  所有设备实例
--- @param dt number  时间步长
function M:tick(equipments, dt)
    self.totalGeneration = 0
    self.totalDemand = 0
    self.fuelWarning = false

    -- 第一遍：计算发电量
    for _, eq in ipairs(equipments) do
        if eq:isOperational() and eq.category == EquipmentDB.Category.GENERATOR then
            if eq.fuel > 0 then
                eq.fuel = math.max(0, eq.fuel - eq.fuelRate * dt)
                self.totalGeneration = self.totalGeneration + eq.powerOutput
                -- 燃料低于 20% 警告
                if eq.fuelCapacity > 0 and eq.fuel / eq.fuelCapacity < 0.2 then
                    self.fuelWarning = true
                end
            end
            -- 燃料耗尽的发电机不产电（但仍 enabled）
        end
    end

    -- 第二遍：计算用电需求
    for _, eq in ipairs(equipments) do
        if eq:isOperational() and eq.category ~= EquipmentDB.Category.GENERATOR then
            self.totalDemand = self.totalDemand + eq.powerDraw
        end
    end

    self.surplus = self.totalGeneration - self.totalDemand

    -- 欠压保护：电力不足时，用电设备效率降低（不直接关机，让热系统/算力系统处理）
    -- 通过 surplus < 0 标记，由各子系统根据 surplus 自行处理
end

return M
