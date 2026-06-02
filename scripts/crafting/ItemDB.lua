-- ============================================================================
-- ItemDB.lua — 物品模板注册表
-- 5 层级: raw_material → component → part → module → device
-- ============================================================================

local M = {}

-- 物品层级
M.Tier = {
    RAW_MATERIAL = "raw_material",  -- 原材料（空间站购买）
    COMPONENT    = "component",     -- 电子元件
    PART         = "part",          -- 线缆/电路等部件
    MODULE       = "module",        -- 功能模块
    DEVICE       = "device",        -- 完整设备（对应 EquipmentDB）
}

-- 物品分类（UI Tab 用）
M.Category = {
    MATERIAL   = "material",    -- 金属/化学原料
    ELECTRONIC = "electronic",  -- 电子类
    STRUCTURAL = "structural",  -- 结构件
    POWER      = "power",       -- 电力相关
    THERMAL    = "thermal",     -- 散热相关
    COMPUTE    = "compute",     -- 计算相关
    EQUIPMENT  = "equipment",   -- 最终设备
}

-- 物品模板 (id -> template)
M.templates = {}

--- 注册物品模板
---@param id string
---@param template table {name, icon, tier, category, maxStack, desc, buyPriceA?}
function M.register(id, template)
    template.id = id
    template.maxStack = template.maxStack or 64
    M.templates[id] = template
end

--- 获取物品模板
---@param id string
---@return table|nil
function M.get(id)
    return M.templates[id]
end

--- 获取所有物品
function M.all()
    return M.templates
end

--- 按层级获取物品列表
---@param tier string
---@return table[]
function M.getByTier(tier)
    local result = {}
    for _, tmpl in pairs(M.templates) do
        if tmpl.tier == tier then
            result[#result + 1] = tmpl
        end
    end
    table.sort(result, function(a, b) return a.id < b.id end)
    return result
end

--- 按分类获取物品列表
---@param category string
---@return table[]
function M.getByCategory(category)
    local result = {}
    for _, tmpl in pairs(M.templates) do
        if tmpl.category == category then
            result[#result + 1] = tmpl
        end
    end
    table.sort(result, function(a, b) return a.id < b.id end)
    return result
end

-- ============================================================================
-- 原材料 (raw_material) — 从空间站购买，消耗 A 资源
-- ============================================================================

M.register("copper_ore", {
    name = "铜矿石",
    icon = "🟤",
    tier = M.Tier.RAW_MATERIAL,
    category = M.Category.MATERIAL,
    maxStack = 99,
    desc = "含铜量较高的矿石，可提炼铜线",
    buyPriceA = 2,
})

M.register("iron_ore", {
    name = "铁矿石",
    icon = "⬛",
    tier = M.Tier.RAW_MATERIAL,
    category = M.Category.MATERIAL,
    maxStack = 99,
    desc = "工业基础金属原料",
    buyPriceA = 2,
})

M.register("rubber_raw", {
    name = "橡胶",
    icon = "⚫",
    tier = M.Tier.RAW_MATERIAL,
    category = M.Category.MATERIAL,
    maxStack = 99,
    desc = "天然绝缘材料",
    buyPriceA = 1,
})

M.register("silicon_raw", {
    name = "硅",
    icon = "🔷",
    tier = M.Tier.RAW_MATERIAL,
    category = M.Category.MATERIAL,
    maxStack = 99,
    desc = "半导体核心原料",
    buyPriceA = 3,
})

M.register("aluminum_ore", {
    name = "铝矿石",
    icon = "⬜",
    tier = M.Tier.RAW_MATERIAL,
    category = M.Category.MATERIAL,
    maxStack = 99,
    desc = "轻质结构金属原料",
    buyPriceA = 2,
})

M.register("coolant_fluid", {
    name = "冷却液",
    icon = "💧",
    tier = M.Tier.RAW_MATERIAL,
    category = M.Category.THERMAL,
    maxStack = 99,
    desc = "设备散热用导热流体",
    buyPriceA = 3,
})

-- ============================================================================
-- 电子元件 (component)
-- ============================================================================

M.register("copper_wire", {
    name = "铜线",
    icon = "🟠",
    tier = M.Tier.COMPONENT,
    category = M.Category.ELECTRONIC,
    maxStack = 99,
    desc = "基础导电材料",
})

M.register("insulated_plastic", {
    name = "绝缘塑料",
    icon = "🟡",
    tier = M.Tier.COMPONENT,
    category = M.Category.MATERIAL,
    maxStack = 99,
    desc = "绝缘外皮材料",
})

M.register("conductive_alloy", {
    name = "导电合金",
    icon = "🔶",
    tier = M.Tier.COMPONENT,
    category = M.Category.ELECTRONIC,
    maxStack = 99,
    desc = "高导电率合金",
})

M.register("silicon_wafer", {
    name = "硅片",
    icon = "💎",
    tier = M.Tier.COMPONENT,
    category = M.Category.ELECTRONIC,
    maxStack = 99,
    desc = "集成电路基板",
})

M.register("iron_plate", {
    name = "铁板",
    icon = "🔲",
    tier = M.Tier.COMPONENT,
    category = M.Category.STRUCTURAL,
    maxStack = 99,
    desc = "结构加固用金属板",
})

M.register("aluminum_frame", {
    name = "铝框架",
    icon = "🔳",
    tier = M.Tier.COMPONENT,
    category = M.Category.STRUCTURAL,
    maxStack = 64,
    desc = "轻质结构框架",
})

-- ============================================================================
-- 部件 (part)
-- ============================================================================

M.register("insulated_cable", {
    name = "绝缘电缆",
    icon = "🔌",
    tier = M.Tier.PART,
    category = M.Category.POWER,
    maxStack = 64,
    desc = "安全输电线缆",
})

M.register("basic_circuit", {
    name = "基础电路板",
    icon = "🟩",
    tier = M.Tier.PART,
    category = M.Category.ELECTRONIC,
    maxStack = 64,
    desc = "基础逻辑控制板",
})

M.register("heat_sink", {
    name = "散热片",
    icon = "❄️",
    tier = M.Tier.PART,
    category = M.Category.THERMAL,
    maxStack = 64,
    desc = "铝质翅片散热器",
})

M.register("capacitor", {
    name = "电容器",
    icon = "🔋",
    tier = M.Tier.PART,
    category = M.Category.ELECTRONIC,
    maxStack = 64,
    desc = "储能稳压元件",
})

M.register("steel_beam", {
    name = "钢梁",
    icon = "🏗️",
    tier = M.Tier.PART,
    category = M.Category.STRUCTURAL,
    maxStack = 32,
    desc = "高强度结构支撑",
})

-- ============================================================================
-- 功能模块 (module)
-- ============================================================================

M.register("power_module", {
    name = "电力模块",
    icon = "⚡",
    tier = M.Tier.MODULE,
    category = M.Category.POWER,
    maxStack = 16,
    desc = "集成供配电单元",
})

M.register("control_module", {
    name = "控制模块",
    icon = "🎛️",
    tier = M.Tier.MODULE,
    category = M.Category.COMPUTE,
    maxStack = 16,
    desc = "集成控制逻辑单元",
})

M.register("cooling_module", {
    name = "冷却模块",
    icon = "🧊",
    tier = M.Tier.MODULE,
    category = M.Category.THERMAL,
    maxStack = 16,
    desc = "主动液冷循环单元",
})

M.register("compute_module", {
    name = "计算模块",
    icon = "🖥️",
    tier = M.Tier.MODULE,
    category = M.Category.COMPUTE,
    maxStack = 16,
    desc = "高性能运算单元",
})

M.register("structural_module", {
    name = "结构模块",
    icon = "🧱",
    tier = M.Tier.MODULE,
    category = M.Category.STRUCTURAL,
    maxStack = 16,
    desc = "标准化建筑框架单元",
})

-- ============================================================================
-- 设备 (device) — 对应 EquipmentDB 中的可放置设备
-- ============================================================================

M.register("device_generator", {
    name = "发电舱成品",
    icon = "🏭",
    tier = M.Tier.DEVICE,
    category = M.Category.EQUIPMENT,
    maxStack = 4,
    desc = "完整的发电舱模块",
    equipmentId = "build_generator",
})

M.register("device_pdu", {
    name = "配电舱成品",
    icon = "🔌",
    tier = M.Tier.DEVICE,
    category = M.Category.EQUIPMENT,
    maxStack = 4,
    desc = "完整的配电舱模块",
    equipmentId = "build_pdu",
})

M.register("device_server_room", {
    name = "物理大模型成品",
    icon = "🖥️",
    tier = M.Tier.DEVICE,
    category = M.Category.EQUIPMENT,
    maxStack = 2,
    desc = "完整的初代物理大模型",
    equipmentId = "build_server_room",
})

M.register("device_cooling", {
    name = "散热舱成品",
    icon = "❄️",
    tier = M.Tier.DEVICE,
    category = M.Category.EQUIPMENT,
    maxStack = 4,
    desc = "完整的大型散热系统",
    equipmentId = "build_cooling",
})

M.register("device_warehouse", {
    name = "仓库成品",
    icon = "📦",
    tier = M.Tier.DEVICE,
    category = M.Category.EQUIPMENT,
    maxStack = 4,
    desc = "完整的存储仓库模块",
    equipmentId = "build_warehouse",
})

M.register("device_workshop", {
    name = "维修工坊成品",
    icon = "🔧",
    tier = M.Tier.DEVICE,
    category = M.Category.EQUIPMENT,
    maxStack = 4,
    desc = "完整的维修工坊模块",
    equipmentId = "build_workshop",
})

M.register("device_corridor", {
    name = "通道走廊成品",
    icon = "🚪",
    tier = M.Tier.DEVICE,
    category = M.Category.EQUIPMENT,
    maxStack = 8,
    desc = "完整的通行通道模块",
    equipmentId = "build_corridor",
})

M.register("device_battery", {
    name = "储能舱成品",
    icon = "🔋",
    tier = M.Tier.DEVICE,
    category = M.Category.EQUIPMENT,
    maxStack = 4,
    desc = "完整的储能模块",
    equipmentId = "build_battery",
})

M.register("device_control_hub", {
    name = "控制中枢成品",
    icon = "📡",
    tier = M.Tier.DEVICE,
    category = M.Category.EQUIPMENT,
    maxStack = 2,
    desc = "完整的控制中枢模块",
    equipmentId = "build_control_hub",
})

-- ============================================================================
-- 辅助查询
-- ============================================================================

--- 根据 equipmentId 查找对应的 device 物品
---@param equipmentId string
---@return table|nil
function M.getDeviceForEquipment(equipmentId)
    for _, tmpl in pairs(M.templates) do
        if tmpl.equipmentId == equipmentId then
            return tmpl
        end
    end
    return nil
end

--- 获取可购买的原材料列表
---@return table[]
function M.getBuyable()
    local result = {}
    for _, tmpl in pairs(M.templates) do
        if tmpl.buyPriceA and tmpl.buyPriceA > 0 then
            result[#result + 1] = tmpl
        end
    end
    table.sort(result, function(a, b) return (a.buyPriceA or 0) < (b.buyPriceA or 0) end)
    return result
end

return M
