-- equipment/Equipment.lua  —— 设备运行时实例（Step 1.2 扩展）
-- 每个已放置的设备对应一个 Equipment 实例
local M = {}
M.__index = M

local nextId = 1

--- 从模板创建设备实例
--- @param template table  来自 EquipmentDB 的模板
--- @param gridX number    放置网格坐标 X
--- @param gridZ number    放置网格坐标 Z
function M.new(template, gridX, gridZ)
    local self = setmetatable({}, M)
    self.id = nextId
    nextId = nextId + 1
    self.templateId = template.id
    self.name = template.name
    self.category = template.category
    self.gridX = gridX
    self.gridZ = gridZ
    self.gridW = template.gridW or 1
    self.gridD = template.gridD or 1
    self.rotation = 0  -- 放置旋转角度（0/90/180/270）

    -- 运行状态
    self.enabled = false
    self.health = 100
    self.fuel = template.fuelCapacity or 0
    self.temperature = 22  -- 当前温度(°C)

    -- 缓存模板数值
    self.powerOutput   = template.powerOutput or 0
    self.powerDraw     = template.powerDraw or 0
    self.computeUnits  = template.computeUnits or 0
    self.heatOutput    = template.heatOutput or 0
    self.coolingPower  = template.coolingPower or 0
    self.fuelCapacity  = template.fuelCapacity or 0
    self.fuelRate      = template.fuelRate or 0
    self.maxLoad       = template.maxLoad or 0
    self.optimalTemp   = template.optimalTemp or 22
    self.maxTemp       = template.maxTemp or 60

    -- A/P 经济系统字段
    self.apOutput      = template.apOutput or 0       -- 每秒 A 产出
    self.costA         = template.costA or 0           -- 建造成本 A
    self.costP         = template.costP or 0           -- 建造成本 P
    self.isPhysicsModel = template.isPhysicsModel or false  -- 是否为物理大模型（消耗A/P）
    self.prerequisite  = template.prerequisite          -- 前置设备 templateId

    -- 3D 节点引用（Step 1.2 设置）
    ---@type Node
    self.node = nil

    return self
end

function M:toggle()
    self.enabled = not self.enabled
end

function M:isOperational()
    return self.enabled and self.health > 0
end

return M
