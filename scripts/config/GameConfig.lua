-- ============================================================================
-- GameConfig.lua — 全局常量配置（不含任何运行时状态）
-- ============================================================================

local GameConfig = {}

-- 鸽子（玩家角色）
GameConfig.Player = {
    SPEED = 0.03,
    RUN_SPEED = 0.055,
    MODEL_YAW_OFFSET = 180.0,    -- 标准双足模型朝向修正
    MODEL_SCALE = 3.0,           -- 包围盒高 0.3m × 3.0 = 0.9m
    MODEL_Y_OFFSET = 0.0,       -- 新模型底部已在 Y=0，无需偏移
    SHADOW_SCALE = 0.6,
    -- 新模型路径（带骨骼的低多边形鸽子）
    PREFAB = "Prefabs/pigeon_rigged.prefab",
    MODEL = "Meshes/pigeon_rigged.mdl",
    MATERIAL = "Materials/pigeon_rigged_00_tripo_material_250ec0ab-55d4-4f0f-875d-903dcdc73527.xml",
    -- 动画状态机 FSM（使用默认男性 FSM，动画自动重定向）
    FSM = "urhox-libs/Animation/FSM/DefaultMale_Normal.fsm",
    -- 碰撞胶囊
    CAPSULE_DIAMETER = 0.4,
    CAPSULE_HEIGHT = 0.8,
}

-- 角色初始属性
GameConfig.Stats = {
    NAME = "咕咕",
    LEVEL = 1,
    MAX_HP = 100,
    MAX_STAMINA = 80,
    MAX_EXP = 100,
    ATTACK = 5,
    DEFENSE = 3,
}

-- 背包/物品
GameConfig.Inventory = {
    MAX_INVENTORY = 20,
    HOTBAR_SLOTS = 8,
    PICK_DISTANCE = 1.8,
}

-- 房间尺寸
GameConfig.Room = {
    WIDTH = 12.0,
    DEPTH = 10.0,
    HEIGHT = 4.0,
    WALL_THICKNESS = 0.3,
    GRID_SIZE = 1.0,     -- 网格尺寸（米），用于设备放置
}

-- 相机
GameConfig.Camera = {
    OFFSET = Vector3(0, 12, -8),
    DEFAULT_PITCH = 55.0,
    ZOOM_MIN = 0.35,
    ZOOM_MAX = 1.8,
    ZOOM_SPEED = 0.08,
    ORBIT_SENSITIVITY = 0.3,
    ORBIT_PITCH_SENSITIVITY = 0.2,
    ORBIT_PITCH_MIN = 10.0,
    ORBIT_PITCH_MAX = 85.0,
    FOLLOW_SPEED = 5.0,
}

-- 攀升系统
GameConfig.Ascent = {
    INITIAL_ALTITUDE = 408.9,
    INITIAL_SPEED = 2.0,
    MAX_SPEED = 20.0,
    ACCELERATION_THRESHOLD = 500,   -- 超过此高度开始加速
    ACCELERATION_RATE = 0.002,
}

-- 环境（高度分层参考真实大气层）
GameConfig.Environment = {
    -- 云层数量由 RoomManager 内部控制
    -- 低空云(40) + 云海(60) + 高空卷云(15) + 星星(200)
}

-- 控制中枢
GameConfig.Hub = {
    INTERACT_DISTANCE = 2.0,
}

-- 建造模式
GameConfig.Build = {
    GHOST_VALID_COLOR   = { 0.2, 0.9, 0.3 },   -- 可放置预览颜色（绿）
    GHOST_INVALID_COLOR = { 0.9, 0.2, 0.15 },   -- 不可放置预览颜色（红）
    GHOST_ALPHA         = 0.45,
    SELECT_TINT         = { 1.0, 0.85, 0.2 },   -- 选中高亮色（金黄）
}

-- 模拟系统（Step 1.3 使用）
GameConfig.Simulation = {
    TICK_RATE = 1.0,            -- 模拟刷新间隔（秒）
    POWER_UNIT = "kW",
    HEAT_UNIT = "°C",
    COMPUTE_UNIT = "GHz",
}

return GameConfig
