-- ============================================================================
-- building/UndoManager.lua — 撤销/重做管理器
-- 通用的动作栈，支持 undo/redo 操作
-- ============================================================================

local M = {}
M.__index = M

local MAX_HISTORY = 50  -- 最大历史记录数

function M.new()
    local self = setmetatable({}, M)
    self.undoStack = {}   -- { { undo=fn, redo=fn, desc=string }, ... }
    self.redoStack = {}
    return self
end

--- 记录一个可撤销的动作
---@param action table  { undo = function, redo = function, desc = string }
function M:record(action)
    table.insert(self.undoStack, action)
    -- 新动作清空 redo 栈
    self.redoStack = {}
    -- 限制历史长度
    while #self.undoStack > MAX_HISTORY do
        table.remove(self.undoStack, 1)
    end
    print("[Undo] 记录: " .. (action.desc or "?") .. " (历史:" .. #self.undoStack .. ")")
end

--- 撤销上一步
---@return boolean 是否成功撤销
function M:undo()
    if #self.undoStack == 0 then
        print("[Undo] 无可撤销操作")
        return false
    end
    local action = table.remove(self.undoStack)
    if action.undo then
        action.undo()
    end
    table.insert(self.redoStack, action)
    print("[Undo] 撤销: " .. (action.desc or "?") .. " (剩余:" .. #self.undoStack .. ")")
    return true
end

--- 重做下一步
---@return boolean 是否成功重做
function M:redo()
    if #self.redoStack == 0 then
        print("[Undo] 无可重做操作")
        return false
    end
    local action = table.remove(self.redoStack)
    if action.redo then
        action.redo()
    end
    table.insert(self.undoStack, action)
    print("[Undo] 重做: " .. (action.desc or "?") .. " (历史:" .. #self.undoStack .. ")")
    return true
end

--- 是否可以撤销
function M:canUndo()
    return #self.undoStack > 0
end

--- 是否可以重做
function M:canRedo()
    return #self.redoStack > 0
end

--- 清空所有历史
function M:clear()
    self.undoStack = {}
    self.redoStack = {}
end

return M
