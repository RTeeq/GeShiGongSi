-- ============================================================================
-- CraftingQueue.lua — 合成队列（带制作时间）
-- 支持排队多个合成任务，按时间进度逐个完成
-- ============================================================================

local RecipeDB  = require("crafting.RecipeDB")
local ItemDB    = require("crafting.ItemDB")
local EventBus  = require("core.EventBus")

local M = {}
M.__index = M

local MAX_QUEUE = 5  -- 最大排队数

---@param inventory table  Inventory 实例
function M.new(inventory)
    local self = setmetatable({}, M)
    self.inventory = inventory
    self.queue = {}       -- { {outputId, elapsed, duration, outputQty}, ... }
    self.maxQueue = MAX_QUEUE
    return self
end

--- 将合成任务加入队列（立即扣除材料）
---@param outputId string
---@return boolean success
---@return string|nil reason
function M:enqueue(outputId)
    if #self.queue >= self.maxQueue then
        return false, "queue_full"
    end

    local recipe = RecipeDB.get(outputId)
    if not recipe then
        return false, "no_recipe"
    end

    -- 检查材料
    local canDo, _ = RecipeDB.canCraft(self.inventory, outputId)
    if not canDo then
        return false, "missing_materials"
    end

    -- 扣除材料（入队时立即扣除）
    for _, inp in ipairs(recipe.inputs) do
        local ok = self.inventory:removeItem(inp.id, inp.qty)
        if not ok then
            return false, "remove_failed"
        end
    end

    -- 加入队列
    self.queue[#self.queue + 1] = {
        outputId  = outputId,
        outputQty = recipe.outputQty or 1,
        duration  = recipe.craftTime or 3.0,
        elapsed   = 0,
    }

    EventBus.emit("craft_queued", {
        outputId = outputId,
        position = #self.queue,
    })

    return true, nil
end

--- 取消队列中的任务（退还材料）
---@param index number  队列索引 (1-based)
---@return boolean
function M:cancel(index)
    if index < 1 or index > #self.queue then return false end

    local task = self.queue[index]
    local recipe = RecipeDB.get(task.outputId)

    -- 退还材料
    if recipe then
        for _, inp in ipairs(recipe.inputs) do
            self.inventory:addItem(inp.id, inp.qty)
        end
    end

    table.remove(self.queue, index)

    EventBus.emit("craft_cancelled", { outputId = task.outputId })
    return true
end

--- 每帧/tick 更新队列进度
---@param dt number  时间步长（秒）
function M:update(dt)
    if #self.queue == 0 then return end

    -- 只推进队首任务
    local task = self.queue[1]
    task.elapsed = task.elapsed + dt

    if task.elapsed >= task.duration then
        -- 合成完成，产出物品
        local added = self.inventory:addItem(task.outputId, task.outputQty)

        EventBus.emit("craft_completed", {
            outputId  = task.outputId,
            outputQty = task.outputQty,
            added     = added,
        })

        table.remove(self.queue, 1)
    end
end

--- 获取队列状态（给 UI 用）
---@return table { items={{outputId, outputName, outputIcon, progress, elapsed, duration}, ...}, count, max }
function M:getStatus()
    local items = {}
    for i, task in ipairs(self.queue) do
        local tmpl = ItemDB.get(task.outputId)
        items[i] = {
            outputId   = task.outputId,
            outputName = tmpl and tmpl.name or task.outputId,
            outputIcon = tmpl and tmpl.icon or "?",
            outputQty  = task.outputQty,
            elapsed    = task.elapsed,
            duration   = task.duration,
            progress   = math.min(1.0, task.elapsed / task.duration),
        }
    end
    return {
        items = items,
        count = #self.queue,
        max   = self.maxQueue,
    }
end

--- 获取当前队列长度
function M:getCount()
    return #self.queue
end

--- 队列是否已满
function M:isFull()
    return #self.queue >= self.maxQueue
end

return M
