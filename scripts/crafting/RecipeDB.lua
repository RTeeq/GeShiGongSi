-- ============================================================================
-- RecipeDB.lua — 合成配方注册表
-- 定义所有物品的合成配方：原材料 → 元件 → 部件 → 模块 → 设备
-- ============================================================================

local M = {}

--- 配方模板 (id -> recipe)
M.recipes = {}

--- 注册配方
---@param outputId string 产出物品 ID
---@param recipe table {inputs={{id,qty},...}, outputQty, craftTime, tier}
function M.register(outputId, recipe)
    recipe.outputId = outputId
    recipe.outputQty = recipe.outputQty or 1
    recipe.craftTime = recipe.craftTime or 3.0   -- 默认 3 秒
    M.recipes[outputId] = recipe
end

--- 获取指定产出物品的配方
---@param outputId string
---@return table|nil
function M.get(outputId)
    return M.recipes[outputId]
end

--- 获取所有配方
function M.all()
    return M.recipes
end

--- 获取指定层级的配方列表
---@param tier string  ItemDB.Tier 值
---@return table[]
function M.getByTier(tier)
    local result = {}
    for _, r in pairs(M.recipes) do
        if r.tier == tier then
            result[#result + 1] = r
        end
    end
    table.sort(result, function(a, b) return a.outputId < b.outputId end)
    return result
end

--- 检查背包是否满足配方材料需求
---@param inventory table  Inventory 实例
---@param outputId string  要合成的物品 ID
---@return boolean canCraft
---@return table|nil missing  缺少的材料 {{id, need, have}, ...}
function M.canCraft(inventory, outputId)
    local recipe = M.recipes[outputId]
    if not recipe then return false, nil end

    local missing = {}
    local allOk = true
    for _, inp in ipairs(recipe.inputs) do
        local have = inventory:countItem(inp.id)
        if have < inp.qty then
            allOk = false
            missing[#missing + 1] = { id = inp.id, need = inp.qty, have = have }
        end
    end
    return allOk, (not allOk) and missing or nil
end

-- ============================================================================
-- 元件配方 (raw_material → component)
-- ============================================================================

M.register("copper_wire", {
    tier = "component",
    inputs = {
        { id = "copper_ore", qty = 2 },
    },
    outputQty = 3,
    craftTime = 2.0,
})

M.register("insulated_plastic", {
    tier = "component",
    inputs = {
        { id = "rubber_raw", qty = 2 },
    },
    outputQty = 3,
    craftTime = 2.0,
})

M.register("conductive_alloy", {
    tier = "component",
    inputs = {
        { id = "copper_ore", qty = 1 },
        { id = "iron_ore",   qty = 1 },
    },
    outputQty = 2,
    craftTime = 3.0,
})

M.register("silicon_wafer", {
    tier = "component",
    inputs = {
        { id = "silicon_raw", qty = 2 },
    },
    outputQty = 2,
    craftTime = 3.0,
})

M.register("iron_plate", {
    tier = "component",
    inputs = {
        { id = "iron_ore", qty = 2 },
    },
    outputQty = 2,
    craftTime = 2.5,
})

M.register("aluminum_frame", {
    tier = "component",
    inputs = {
        { id = "aluminum_ore", qty = 3 },
    },
    outputQty = 1,
    craftTime = 3.0,
})

-- ============================================================================
-- 部件配方 (component → part)
-- ============================================================================

M.register("insulated_cable", {
    tier = "part",
    inputs = {
        { id = "copper_wire",       qty = 2 },
        { id = "insulated_plastic", qty = 1 },
    },
    outputQty = 2,
    craftTime = 4.0,
})

M.register("basic_circuit", {
    tier = "part",
    inputs = {
        { id = "silicon_wafer",     qty = 1 },
        { id = "copper_wire",       qty = 2 },
        { id = "conductive_alloy",  qty = 1 },
    },
    outputQty = 1,
    craftTime = 5.0,
})

M.register("heat_sink", {
    tier = "part",
    inputs = {
        { id = "aluminum_frame", qty = 2 },
        { id = "copper_wire",    qty = 1 },
    },
    outputQty = 1,
    craftTime = 4.0,
})

M.register("capacitor", {
    tier = "part",
    inputs = {
        { id = "conductive_alloy",  qty = 2 },
        { id = "insulated_plastic", qty = 1 },
    },
    outputQty = 2,
    craftTime = 3.5,
})

M.register("steel_beam", {
    tier = "part",
    inputs = {
        { id = "iron_plate", qty = 3 },
    },
    outputQty = 1,
    craftTime = 4.0,
})

-- ============================================================================
-- 模块配方 (part → module)
-- ============================================================================

M.register("power_module", {
    tier = "module",
    inputs = {
        { id = "insulated_cable", qty = 3 },
        { id = "capacitor",       qty = 2 },
        { id = "basic_circuit",   qty = 1 },
    },
    outputQty = 1,
    craftTime = 8.0,
})

M.register("control_module", {
    tier = "module",
    inputs = {
        { id = "basic_circuit",   qty = 2 },
        { id = "insulated_cable", qty = 1 },
        { id = "capacitor",       qty = 1 },
    },
    outputQty = 1,
    craftTime = 8.0,
})

M.register("cooling_module", {
    tier = "module",
    inputs = {
        { id = "heat_sink",      qty = 2 },
        { id = "insulated_cable", qty = 1 },
        { id = "basic_circuit",   qty = 1 },
    },
    outputQty = 1,
    craftTime = 7.0,
})

M.register("compute_module", {
    tier = "module",
    inputs = {
        { id = "basic_circuit",   qty = 3 },
        { id = "capacitor",       qty = 2 },
        { id = "heat_sink",       qty = 1 },
    },
    outputQty = 1,
    craftTime = 10.0,
})

M.register("structural_module", {
    tier = "module",
    inputs = {
        { id = "steel_beam",      qty = 2 },
        { id = "iron_plate",      qty = 2 },
        { id = "aluminum_frame",  qty = 1 },
    },
    outputQty = 1,
    craftTime = 6.0,
})

-- ============================================================================
-- 设备配方 (module → device)
-- ============================================================================

M.register("device_generator", {
    tier = "device",
    inputs = {
        { id = "power_module",      qty = 2 },
        { id = "structural_module", qty = 1 },
        { id = "control_module",    qty = 1 },
    },
    outputQty = 1,
    craftTime = 15.0,
})

M.register("device_pdu", {
    tier = "device",
    inputs = {
        { id = "power_module",      qty = 1 },
        { id = "control_module",    qty = 1 },
        { id = "insulated_cable",   qty = 4 },
    },
    outputQty = 1,
    craftTime = 10.0,
})

M.register("device_server_room", {
    tier = "device",
    inputs = {
        { id = "compute_module",    qty = 3 },
        { id = "cooling_module",    qty = 2 },
        { id = "power_module",      qty = 1 },
        { id = "structural_module", qty = 1 },
    },
    outputQty = 1,
    craftTime = 25.0,
})

M.register("device_cooling", {
    tier = "device",
    inputs = {
        { id = "cooling_module",    qty = 2 },
        { id = "structural_module", qty = 1 },
        { id = "power_module",      qty = 1 },
    },
    outputQty = 1,
    craftTime = 12.0,
})

M.register("device_warehouse", {
    tier = "device",
    inputs = {
        { id = "structural_module", qty = 2 },
        { id = "control_module",    qty = 1 },
        { id = "steel_beam",        qty = 3 },
    },
    outputQty = 1,
    craftTime = 12.0,
})

M.register("device_workshop", {
    tier = "device",
    inputs = {
        { id = "structural_module", qty = 1 },
        { id = "control_module",    qty = 1 },
        { id = "power_module",      qty = 1 },
    },
    outputQty = 1,
    craftTime = 10.0,
})

M.register("device_corridor", {
    tier = "device",
    inputs = {
        { id = "structural_module", qty = 1 },
        { id = "steel_beam",        qty = 2 },
    },
    outputQty = 1,
    craftTime = 6.0,
})

M.register("device_battery", {
    tier = "device",
    inputs = {
        { id = "power_module",      qty = 2 },
        { id = "capacitor",         qty = 4 },
        { id = "structural_module", qty = 1 },
    },
    outputQty = 1,
    craftTime = 12.0,
})

M.register("device_control_hub", {
    tier = "device",
    inputs = {
        { id = "compute_module",    qty = 2 },
        { id = "control_module",    qty = 2 },
        { id = "power_module",      qty = 1 },
        { id = "structural_module", qty = 1 },
    },
    outputQty = 1,
    craftTime = 20.0,
})

return M
