-- equipment/EquipmentDB.lua  —— 设备模板注册表
-- 定义所有可放置设备的静态模板数据（含视觉参数）
local M = {}

-- 设备类别
M.Category = {
    GENERATOR  = "generator",
    PDU        = "pdu",
    SERVER     = "server",
    COOLING    = "cooling",
    STORAGE    = "storage",
    WAREHOUSE  = "warehouse",
    WORKSHOP   = "workshop",
    CORRIDOR   = "corridor",
    BATTERY    = "battery",
    BUILDING   = "building",
    DECORATION = "decoration",
    PROP       = "prop",
    PROGRESSION = "progression",
}

-- 设备模板 (id -> template)
M.templates = {}

function M.register(id, template)
    template.id = id
    M.templates[id] = template
end

function M.get(id)
    return M.templates[id]
end

function M.all()
    return M.templates
end

-- ============================================================================
-- 设备模板注册
-- visual: { color={r,g,b}, height=高度(米), metallic, roughness }
-- gridW/gridD: 占用小格数（每小格 0.25m）
-- ============================================================================

-- ---------- 发电设备 ----------

M.register("small_generator", {
    name = "小型发电机",
    desc = "基础燃油发电机，输出稳定但需要燃料",
    category = M.Category.GENERATOR,
    gridW = 8, gridD = 8,
    powerOutput = 100,
    fuelCapacity = 50,
    fuelRate = 1.0,
    heatOutput = 20,
    visual = {
        color = { 0.9, 0.55, 0.1 },
        height = 1.2,
        metallic = 0.6,
        roughness = 0.45,
    },
})

M.register("diesel_generator", {
    name = "柴油发电机",
    desc = "大功率柴油发电机，高输出高油耗",
    category = M.Category.GENERATOR,
    gridW = 12, gridD = 8,
    powerOutput = 250,
    fuelCapacity = 100,
    fuelRate = 2.5,
    heatOutput = 45,
    visual = {
        color = { 0.85, 0.4, 0.05 },
        height = 1.5,
        metallic = 0.7,
        roughness = 0.4,
    },
})

-- ---------- 配电设备 ----------

M.register("basic_pdu", {
    name = "基础配电箱",
    desc = "将发电机电力分配给其他设备",
    category = M.Category.PDU,
    gridW = 4, gridD = 4,
    maxLoad = 200,
    powerDraw = 2,
    heatOutput = 3,
    visual = {
        color = { 0.25, 0.45, 0.85 },
        height = 1.0,
        metallic = 0.5,
        roughness = 0.5,
    },
})

M.register("heavy_pdu", {
    name = "重型配电柜",
    desc = "高容量工业配电柜",
    category = M.Category.PDU,
    gridW = 8, gridD = 4,
    maxLoad = 500,
    powerDraw = 5,
    heatOutput = 8,
    visual = {
        color = { 0.15, 0.3, 0.75 },
        height = 1.6,
        metallic = 0.6,
        roughness = 0.4,
    },
})

-- ---------- 计算设备 ----------

M.register("basic_server", {
    name = "基础服务器",
    desc = "入门级计算节点，提供少量算力",
    category = M.Category.SERVER,
    gridW = 4, gridD = 8,
    powerDraw = 30,
    computeUnits = 10,
    heatOutput = 15,
    optimalTemp = 22,
    maxTemp = 40,
    visual = {
        color = { 0.15, 0.7, 0.25 },
        height = 1.8,
        metallic = 0.4,
        roughness = 0.55,
    },
})

M.register("rack_server", {
    name = "机架服务器",
    desc = "标准服务器机架，高算力高发热",
    category = M.Category.SERVER,
    gridW = 4, gridD = 8,
    powerDraw = 80,
    computeUnits = 35,
    heatOutput = 40,
    optimalTemp = 20,
    maxTemp = 38,
    visual = {
        color = { 0.1, 0.55, 0.2 },
        height = 2.0,
        metallic = 0.5,
        roughness = 0.45,
    },
})

-- ---------- 散热设备 ----------

M.register("small_cooler", {
    name = "小型散热器",
    desc = "基础风冷散热器",
    category = M.Category.COOLING,
    gridW = 4, gridD = 4,
    powerDraw = 10,
    coolingPower = 30,
    heatOutput = 0,
    visual = {
        color = { 0.2, 0.75, 0.85 },
        height = 0.8,
        metallic = 0.45,
        roughness = 0.5,
    },
})

M.register("industrial_cooler", {
    name = "工业冷却塔",
    desc = "大功率液冷散热系统",
    category = M.Category.COOLING,
    gridW = 8, gridD = 8,
    powerDraw = 25,
    coolingPower = 80,
    heatOutput = 0,
    visual = {
        color = { 0.1, 0.6, 0.75 },
        height = 1.4,
        metallic = 0.55,
        roughness = 0.4,
    },
})

-- ============================================================================
-- 建造模式模块（Build Mode Modules）
-- ============================================================================

M.register("build_generator", {
    name = "发电舱",
    desc = "独立发电模块，为整个基地提供电力",
    category = M.Category.GENERATOR,
    gridW = 8, gridD = 8,
    powerOutput = 150,
    fuelCapacity = 80,
    fuelRate = 1.5,
    heatOutput = 30,
    craftItemId = "device_generator",
    visual = {
        color = { 0.95, 0.6, 0.1 },
        height = 1.4,
        metallic = 0.65,
        roughness = 0.4,
    },
})

M.register("build_pdu", {
    name = "配电舱",
    desc = "电力分配中枢，连接发电与用电设备",
    category = M.Category.PDU,
    gridW = 4, gridD = 4,
    maxLoad = 350,
    powerDraw = 3,
    heatOutput = 5,
    craftItemId = "device_pdu",
    visual = {
        color = { 0.3, 0.5, 0.9 },
        height = 1.1,
        metallic = 0.55,
        roughness = 0.45,
    },
})

M.register("build_server_room", {
    name = "初代物理大模型",
    desc = "消耗 1A+1P/s 驱动攀升，算力的终极应用",
    category = M.Category.SERVER,
    gridW = 12, gridD = 12,
    powerDraw = 120,
    computeUnits = 60,
    heatOutput = 55,
    optimalTemp = 20,
    maxTemp = 36,
    isPhysicsModel = true,
    craftItemId = "device_server_room",
    visual = {
        color = { 0.12, 0.65, 0.3 },
        height = 2.2,
        metallic = 0.5,
        roughness = 0.45,
    },
})

M.register("build_cooling", {
    name = "散热舱",
    desc = "大型液冷循环散热系统",
    category = M.Category.COOLING,
    gridW = 8, gridD = 8,
    powerDraw = 20,
    coolingPower = 65,
    heatOutput = 0,
    craftItemId = "device_cooling",
    visual = {
        color = { 0.15, 0.75, 0.85 },
        height = 1.3,
        metallic = 0.5,
        roughness = 0.4,
    },
})

M.register("build_warehouse", {
    name = "仓库",
    desc = "存储燃料和备件，提升基地续航能力",
    category = M.Category.WAREHOUSE,
    gridW = 12, gridD = 8,
    powerDraw = 5,
    heatOutput = 2,
    storageCapacity = 200,
    craftItemId = "device_warehouse",
    visual = {
        color = { 0.65, 0.45, 0.2 },
        height = 1.6,
        metallic = 0.35,
        roughness = 0.6,
    },
})

M.register("build_workshop", {
    name = "维修工坊",
    desc = "修复受损设备，降低维护成本",
    category = M.Category.WORKSHOP,
    gridW = 8, gridD = 8,
    powerDraw = 15,
    heatOutput = 8,
    repairRate = 5,
    craftItemId = "device_workshop",
    visual = {
        color = { 0.9, 0.78, 0.15 },
        height = 1.4,
        metallic = 0.45,
        roughness = 0.5,
    },
})

M.register("build_corridor", {
    name = "通道走廊",
    desc = "连接各模块的通行通道",
    category = M.Category.CORRIDOR,
    gridW = 4, gridD = 8,
    powerDraw = 1,
    heatOutput = 0,
    craftItemId = "device_corridor",
    visual = {
        color = { 0.6, 0.6, 0.62 },
        height = 0.6,
        metallic = 0.4,
        roughness = 0.55,
    },
})

M.register("build_battery", {
    name = "储能舱",
    desc = "存储多余电力，在发电不足时释放",
    category = M.Category.BATTERY,
    gridW = 8, gridD = 4,
    powerDraw = 2,
    heatOutput = 4,
    energyCapacity = 500,
    craftItemId = "device_battery",
    visual = {
        color = { 0.55, 0.25, 0.8 },
        height = 1.2,
        metallic = 0.6,
        roughness = 0.4,
    },
})

M.register("build_control_hub", {
    name = "控制中枢",
    desc = "基地核心控制模块，集成系统监控与管理功能",
    category = M.Category.SERVER,
    gridW = 8, gridD = 8,
    powerDraw = 15,
    computeUnits = 5,
    heatOutput = 10,
    optimalTemp = 22,
    maxTemp = 40,
    isControlHub = true,
    craftItemId = "device_control_hub",
    visual = {
        color = { 0.0, 0.7, 0.85 },
        height = 1.6,
        metallic = 0.7,
        roughness = 0.3,
    },
})

-- ============================================================================
-- 建造类（Building）
-- ============================================================================

M.register("wall_single", {
    name = "单格墙",
    desc = "最小墙体单元，占1格",
    category = M.Category.BUILDING,
    gridW = 1, gridD = 1,
    visualDepthRatio = 0.5,
    visual = {
        color = { 0.75, 0.72, 0.68 },
        height = 2.5,
        metallic = 0.2,
        roughness = 0.7,
    },
    colliders = {
        { shape = "box", size = { 0.25, 2.5, 0.125 }, offset = { 0, 1.25, 0 } },
    },
})

M.register("wall_straight", {
    name = "直墙段",
    desc = "标准直墙，可拼接组合",
    category = M.Category.BUILDING,
    gridW = 4, gridD = 1,
    visualDepthRatio = 0.5,  -- 视觉深度只占半格
    visual = {
        color = { 0.75, 0.72, 0.68 },
        height = 2.5,
        metallic = 0.2,
        roughness = 0.7,
    },
    colliders = {
        { shape = "box", size = { 1.0, 2.5, 0.25 }, offset = { 0, 1.25, 0 } },
    },
})

M.register("wall_L", {
    name = "直角墙",
    desc = "90度L型直角墙，占7格",
    category = M.Category.BUILDING,
    gridW = 4, gridD = 4,          -- 包围盒 4×4
    visualDepthRatio = 1.0,        -- 父节点不缩深度（L形自己处理臂厚）
    visualShape = "L",             -- 标记 L 形视觉
    occupiedCells = {
        -- 底部水平臂（沿 X 方向 4 格）
        {0,0}, {1,0}, {2,0}, {3,0},
        -- 左侧垂直臂（沿 Z 方向 3 格，角格已含）
        {0,1}, {0,2}, {0,3},
    },
    visual = {
        color = { 0.75, 0.72, 0.68 },
        height = 2.5,
        metallic = 0.2,
        roughness = 0.7,
    },
    colliders = {
        -- 水平臂: 从垂直臂右边界(-0.3125)到右侧(0.5), 长 0.8125m, 中心 0.09375
        { shape = "box", size = { 0.8125, 2.5, 0.125 }, offset = { 0.09375, 1.25, -0.375 } },
        -- 垂直臂: 从底边(-0.4375)到顶(0.5), 长 0.9375m, 中心 0.03125
        { shape = "box", size = { 0.125, 2.5, 0.9375 }, offset = { -0.375, 1.25, 0.03125 } },
    },
})

M.register("wall_T", {
    name = "T字墙",
    desc = "T型墙体，占10格（横臂7+竖干3）",
    category = M.Category.BUILDING,
    gridW = 7, gridD = 4,          -- 包围盒 7×4
    visualDepthRatio = 1.0,
    visualShape = "T",
    occupiedCells = {
        -- 顶部横臂（沿 X 方向 7 格，z=0）
        {0,0}, {1,0}, {2,0}, {3,0}, {4,0}, {5,0}, {6,0},
        -- 竖干（x=3 居中，z=1~3）
        {3,1}, {3,2}, {3,3},
    },
    visual = {
        color = { 0.75, 0.72, 0.68 },
        height = 2.5,
        metallic = 0.2,
        roughness = 0.7,
    },
    colliders = {
        -- 横臂碰撞体 (沿 X 方向全宽 1.75m)
        { shape = "box", size = { 1.75, 2.5, 0.125 }, offset = { 0, 1.25, -0.375 } },
        -- 竖干碰撞体 (x=3 居中，z=1~3，长 0.75m)
        { shape = "box", size = { 0.125, 2.5, 0.75 }, offset = { 0, 1.25, 0.125 } },
    },
})

M.register("wall_cross", {
    name = "十字墙",
    desc = "十字型墙体，占13格（横臂7+竖臂7-交叉1）",
    category = M.Category.BUILDING,
    gridW = 7, gridD = 7,
    visualDepthRatio = 1.0,
    visualShape = "cross",
    occupiedCells = {
        -- 竖臂（沿 Z 方向，x=3）
        {3,0}, {3,1}, {3,2},
        -- 横臂（沿 X 方向，z=3）
        {0,3}, {1,3}, {2,3}, {3,3}, {4,3}, {5,3}, {6,3},
        -- 竖臂下半段
        {3,4}, {3,5}, {3,6},
    },
    visual = {
        color = { 0.75, 0.72, 0.68 },
        height = 2.5,
        metallic = 0.2,
        roughness = 0.7,
    },
    colliders = {
        -- 横臂碰撞体
        { shape = "box", size = { 1.75, 2.5, 0.125 }, offset = { 0, 1.25, 0 } },
        -- 竖臂碰撞体
        { shape = "box", size = { 0.125, 2.5, 1.75 }, offset = { 0, 1.25, 0 } },
    },
})

-- ============================================================================
-- 装饰类（Decoration）
-- ============================================================================

M.register("ceiling_light", {
    name = "吊灯",
    desc = "顶部照明灯具",
    category = M.Category.DECORATION,
    gridW = 4, gridD = 4,
    isLight = true,
    lightConfig = {
        lightType = LIGHT_POINT,
        color = { 1.0, 0.95, 0.85 },
        brightness = 150,
        range = 10.0,
        castShadows = true,
        offset = { 0, -0.2, 0 },  -- 灯泡在吊灯下方
    },
    visual = {
        color = { 0.95, 0.92, 0.7 },
        height = 0.3,
        metallic = 0.6,
        roughness = 0.3,
    },
    colliders = {
        { shape = "box", size = { 0.6, 0.15, 0.6 }, offset = { 0, 0.15, 0 } },
    },
})

M.register("floor_lamp", {
    name = "落地灯",
    desc = "工业风格落地照明灯",
    category = M.Category.DECORATION,
    gridW = 4, gridD = 4,
    isLight = true,
    lightConfig = {
        lightType = LIGHT_POINT,
        color = { 1.0, 0.9, 0.7 },
        brightness = 100,
        range = 8.0,
        castShadows = false,
        offset = { 0, 0.8, 0 },  -- 灯泡在灯顶部
    },
    visual = {
        color = { 0.85, 0.75, 0.4 },
        height = 1.8,
        metallic = 0.5,
        roughness = 0.4,
    },
    colliders = {
        { shape = "cylinder", size = { 0.3, 1.8 }, offset = { 0, 0.9, 0 } },
    },
})

M.register("potted_plant", {
    name = "盆栽",
    desc = "绿色植物装饰，改善环境",
    category = M.Category.DECORATION,
    gridW = 4, gridD = 4,
    visual = {
        color = { 0.2, 0.7, 0.25 },
        height = 0.8,
        metallic = 0.1,
        roughness = 0.8,
    },
    colliders = {
        { shape = "cylinder", size = { 0.4, 0.8 }, offset = { 0, 0.4, 0 } },
    },
})

M.register("shelf_unit", {
    name = "置物架",
    desc = "多层置物架，可放置杂物",
    category = M.Category.DECORATION,
    gridW = 8, gridD = 4,
    visual = {
        color = { 0.5, 0.35, 0.2 },
        height = 1.6,
        metallic = 0.2,
        roughness = 0.7,
    },
    colliders = {
        { shape = "box", size = { 2.0, 1.6, 0.5 }, offset = { 0, 0.8, 0 } },
    },
})

M.register("wall_sign", {
    name = "标牌",
    desc = "可悬挂的信息标牌",
    category = M.Category.DECORATION,
    gridW = 4, gridD = 4,
    visual = {
        color = { 0.3, 0.5, 0.8 },
        height = 0.5,
        metallic = 0.3,
        roughness = 0.5,
    },
    colliders = {
        { shape = "box", size = { 0.8, 0.5, 0.05 }, offset = { 0, 0.25, 0 } },
    },
})

-- ============================================================================
-- 道具类（Prop）
-- ============================================================================

M.register("crate_small", {
    name = "小箱子",
    desc = "小型木质储物箱",
    category = M.Category.PROP,
    gridW = 4, gridD = 4,
    visual = {
        color = { 0.65, 0.5, 0.25 },
        height = 0.5,
        metallic = 0.1,
        roughness = 0.8,
    },
    colliders = {
        { shape = "box", size = { 0.6, 0.5, 0.6 }, offset = { 0, 0.25, 0 } },
    },
})

M.register("crate_large", {
    name = "大箱子",
    desc = "大型金属货箱",
    category = M.Category.PROP,
    gridW = 8, gridD = 4,
    visual = {
        color = { 0.45, 0.48, 0.5 },
        height = 1.0,
        metallic = 0.5,
        roughness = 0.5,
    },
    colliders = {
        { shape = "box", size = { 1.8, 1.0, 0.9 }, offset = { 0, 0.5, 0 } },
    },
})

M.register("barrel", {
    name = "圆桶",
    desc = "工业用圆形储存桶",
    category = M.Category.PROP,
    gridW = 4, gridD = 4,
    visual = {
        color = { 0.4, 0.55, 0.3 },
        height = 0.9,
        metallic = 0.4,
        roughness = 0.55,
    },
    colliders = {
        { shape = "cylinder", size = { 0.6, 0.9 }, offset = { 0, 0.45, 0 } },
    },
})

M.register("toolbox", {
    name = "工具箱",
    desc = "便携式维修工具箱",
    category = M.Category.PROP,
    gridW = 4, gridD = 4,
    visual = {
        color = { 0.85, 0.2, 0.15 },
        height = 0.35,
        metallic = 0.6,
        roughness = 0.4,
    },
    colliders = {
        { shape = "box", size = { 0.5, 0.35, 0.3 }, offset = { 0, 0.175, 0 } },
    },
})

M.register("pallet", {
    name = "货板",
    desc = "木质运输托盘",
    category = M.Category.PROP,
    gridW = 8, gridD = 8,
    visual = {
        color = { 0.6, 0.45, 0.2 },
        height = 0.15,
        metallic = 0.1,
        roughness = 0.85,
    },
    colliders = {
        { shape = "box", size = { 1.8, 0.15, 1.8 }, offset = { 0, 0.075, 0 } },
    },
})

-- ============================================================================
-- 进阶设备（Progression） —— A/P 经济科技树
-- 线性前置链：基础原料舱 → … → 初代模型极限节点
-- ============================================================================

M.register("ap_raw_material", {
    name = "基础原料舱",
    desc = "从大气中提取基础物质，生产少量 A 资源",
    category = M.Category.PROGRESSION,
    gridW = 4, gridD = 4,
    powerDraw = 10,
    heatOutput = 5,
    apOutput = 0.5,
    costA = 0, costP = 10,
    visual = {
        color = { 0.7, 0.75, 0.8 },
        height = 1.0,
        metallic = 0.4,
        roughness = 0.55,
    },
})

M.register("ap_refinery", {
    name = "精炼工坊",
    desc = "将原料精炼为高纯度物质，提升 A 产出",
    category = M.Category.PROGRESSION,
    gridW = 8, gridD = 4,
    powerDraw = 18,
    heatOutput = 10,
    apOutput = 1.0,
    costA = 5, costP = 20,
    prerequisite = "ap_raw_material",
    visual = {
        color = { 0.8, 0.65, 0.3 },
        height = 1.2,
        metallic = 0.5,
        roughness = 0.45,
    },
})

M.register("ap_synthesizer", {
    name = "合成器",
    desc = "分子级合成工艺，高效产出 A 资源",
    category = M.Category.PROGRESSION,
    gridW = 8, gridD = 8,
    powerDraw = 30,
    heatOutput = 18,
    apOutput = 2.0,
    costA = 15, costP = 40,
    prerequisite = "ap_refinery",
    visual = {
        color = { 0.4, 0.7, 0.9 },
        height = 1.4,
        metallic = 0.55,
        roughness = 0.4,
    },
})

M.register("ap_accelerator", {
    name = "粒子加速室",
    desc = "高能粒子碰撞产生稀有物质",
    category = M.Category.PROGRESSION,
    gridW = 8, gridD = 8,
    powerDraw = 45,
    heatOutput = 28,
    apOutput = 3.5,
    costA = 30, costP = 80,
    prerequisite = "ap_synthesizer",
    visual = {
        color = { 0.3, 0.5, 0.85 },
        height = 1.6,
        metallic = 0.6,
        roughness = 0.35,
    },
})

M.register("ap_quantum_lab", {
    name = "量子实验室",
    desc = "量子纠缠技术实现超距物质传输",
    category = M.Category.PROGRESSION,
    gridW = 12, gridD = 8,
    powerDraw = 60,
    heatOutput = 35,
    apOutput = 5.0,
    costA = 60, costP = 150,
    prerequisite = "ap_accelerator",
    visual = {
        color = { 0.5, 0.3, 0.8 },
        height = 1.8,
        metallic = 0.65,
        roughness = 0.3,
    },
})

M.register("ap_fusion_core", {
    name = "聚变核心",
    desc = "微型聚变反应堆，大量产出 A 资源",
    category = M.Category.PROGRESSION,
    gridW = 12, gridD = 8,
    powerDraw = 80,
    heatOutput = 45,
    apOutput = 8.0,
    costA = 100, costP = 250,
    prerequisite = "ap_quantum_lab",
    visual = {
        color = { 0.9, 0.4, 0.2 },
        height = 2.0,
        metallic = 0.7,
        roughness = 0.3,
    },
})

M.register("ap_nanoforge", {
    name = "纳米锻造炉",
    desc = "原子级精密制造，极高效率",
    category = M.Category.PROGRESSION,
    gridW = 12, gridD = 12,
    powerDraw = 100,
    heatOutput = 55,
    apOutput = 12.0,
    costA = 180, costP = 400,
    prerequisite = "ap_fusion_core",
    visual = {
        color = { 0.85, 0.7, 0.15 },
        height = 2.0,
        metallic = 0.75,
        roughness = 0.25,
    },
})

M.register("ap_dark_matter", {
    name = "暗物质提取器",
    desc = "从虚空中提取暗物质转化为资源",
    category = M.Category.PROGRESSION,
    gridW = 12, gridD = 12,
    powerDraw = 130,
    heatOutput = 65,
    apOutput = 18.0,
    costA = 300, costP = 600,
    prerequisite = "ap_nanoforge",
    visual = {
        color = { 0.15, 0.1, 0.35 },
        height = 2.2,
        metallic = 0.8,
        roughness = 0.2,
    },
})

M.register("ap_singularity", {
    name = "奇点引擎",
    desc = "驾驭微型黑洞的力量，近乎无限的物质转化",
    category = M.Category.PROGRESSION,
    gridW = 12, gridD = 12,
    powerDraw = 170,
    heatOutput = 80,
    apOutput = 25.0,
    costA = 500, costP = 1000,
    prerequisite = "ap_dark_matter",
    visual = {
        color = { 0.05, 0.05, 0.15 },
        height = 2.4,
        metallic = 0.85,
        roughness = 0.15,
    },
})

M.register("ap_model_node", {
    name = "初代模型极限节点",
    desc = "物理大模型的终极增幅节点，巨量 A 产出",
    category = M.Category.PROGRESSION,
    gridW = 12, gridD = 12,
    powerDraw = 200,
    heatOutput = 100,
    apOutput = 35.0,
    costA = 800, costP = 1500,
    prerequisite = "ap_singularity",
    visual = {
        color = { 1.0, 0.85, 0.0 },
        height = 2.6,
        metallic = 0.9,
        roughness = 0.1,
    },
})

-- ============================================================================
-- 分类标签（工具栏用）
-- ============================================================================

--- 建造模块 ID 有序列表 (向后兼容)
M.buildModuleIds = {
    "build_generator",
    "build_pdu",
    "build_server_room",
    "build_cooling",
    "build_warehouse",
    "build_workshop",
    "build_corridor",
    "build_battery",
    "build_control_hub",
}

--- 进阶设备 ID 有序列表（科技树顺序）
M.progressionIds = {
    "ap_raw_material",
    "ap_refinery",
    "ap_synthesizer",
    "ap_accelerator",
    "ap_quantum_lab",
    "ap_fusion_core",
    "ap_nanoforge",
    "ap_dark_matter",
    "ap_singularity",
    "ap_model_node",
}

--- 分类标签页配置（BuildToolbar 使用）
M.buildCategories = {
    {
        id = "modules",
        label = "模块",
        icon = "🏭",
        items = M.buildModuleIds,
    },
    {
        id = "progression",
        label = "进阶",
        icon = "🔬",
        items = M.progressionIds,
    },
    {
        id = "building",
        label = "建造",
        icon = "🧱",
        items = { "wall_single", "wall_straight", "wall_L", "wall_T", "wall_cross" },
    },
    {
        id = "decoration",
        label = "装饰",
        icon = "🌿",
        items = { "ceiling_light", "floor_lamp", "potted_plant", "shelf_unit", "wall_sign" },
    },
    {
        id = "prop",
        label = "道具",
        icon = "📦",
        items = { "crate_small", "crate_large", "barrel", "toolbox", "pallet" },
    },
}

return M
