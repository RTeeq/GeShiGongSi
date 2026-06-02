-- ============================================================================
-- CraftingEngine.lua — 合成引擎
-- 负责合成操作的执行逻辑：检查材料、扣材料、产出物品
-- ============================================================================

local RecipeDB  = require("crafting.RecipeDB")
local ItemDB    = require("crafting.ItemDB")
local EventBus  = require("core.EventBus")

local M = {}
M.__index = M

---@param inventory table  Inventory 实例
function M.new(inventory)
    local self = setmetatable({}, M)
    self.inventory = inventory
    return self
end

--- 检查是否可以合成指定物品
---@param outputId string
---@return boolean canCraft
---@return table|nil missing  缺少材料列表 {{id, need, have}, ...}
function M:canCraft(outputId)
    return RecipeDB.canCraft(self.inventory, outputId)
end

--- 执行合成：扣除材料，产出物品
---@param outputId string
---@return boolean success
---@return string|nil reason  失败原因
function M:craft(outputId)
    local recipe = RecipeDB.get(outputId)
    if not recipe then
        return false, "no_recipe"
    end

    -- 检查材料
    local canDo, missing = RecipeDB.canCraft(self.inventory, outputId)
    if not canDo then
        return false, "missing_materials"
    end

    -- 检查背包空间（预判）
    local tmpl = ItemDB.get(outputId)
    if not tmpl then
        return false, "unknown_item"
    end

    -- 检查是否能放入产出物品
    local outputQty = recipe.outputQty or 1
    -- 简单判断：先看现有堆叠能否容纳，再看有无空槽
    local currentCount = self.inventory:countItem(outputId)
    local maxStack = tmpl.maxStack or 64
    local canStack = maxStack - (currentCount % maxStack)
    if canStack >= maxStack then canStack = 0 end  -- 没有已有堆叠时 canStack=0
    local needNewSlots = 0
    if outputQty > canStack then
        local remaining = outputQty - canStack
        needNewSlots = math.ceil(remaining / maxStack)
    end

    if needNewSlots > 0 and not self.inventory:hasSpace() then
        return false, "inventory_full"
    end

    -- 扣除材料
    for _, inp in ipairs(recipe.inputs) do
        local ok = self.inventory:removeItem(inp.id, inp.qty)
        if not ok then
            -- 理论上不会走到这里（已通过 canCraft 检查）
            return false, "remove_failed"
        end
    end

    -- 产出物品
    local added = self.inventory:addItem(outputId, outputQty)

    -- 广播合成完成事件
    EventBus.emit("craft_completed", {
        outputId  = outputId,
        outputQty = outputQty,
        added     = added,
    })

    return true, nil
end

--- 获取配方的材料状态（给 UI 用）
---@param outputId string
---@return table|nil  { inputs={{id, name, icon, need, have, enough},...}, canCraft, craftTime, outputQty }
function M:getRecipeStatus(outputId)
    local recipe = RecipeDB.get(outputId)
    if not recipe then return nil end

    local allOk = true
    local inputs = {}
    for _, inp in ipairs(recipe.inputs) do
        local tmpl = ItemDB.get(inp.id)
        local have = self.inventory:countItem(inp.id)
        local enough = have >= inp.qty
        if not enough then allOk = false end
        inputs[#inputs + 1] = {
            id     = inp.id,
            name   = tmpl and tmpl.name or inp.id,
            icon   = tmpl and tmpl.icon or "?",
            need   = inp.qty,
            have   = have,
            enough = enough,
        }
    end

    local outTmpl = ItemDB.get(outputId)
    return {
        outputId   = outputId,
        outputName = outTmpl and outTmpl.name or outputId,
        outputIcon = outTmpl and outTmpl.icon or "?",
        outputQty  = recipe.outputQty or 1,
        craftTime  = recipe.craftTime or 3.0,
        inputs     = inputs,
        canCraft   = allOk,
    }
end

return M
