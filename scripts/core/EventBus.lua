-- ============================================================================
-- EventBus.lua — 简易发布/订阅事件总线（模块间解耦通信）
-- ============================================================================

---@class EventBus
local EventBus = {}
EventBus.__index = EventBus

local listeners_ = {}

--- 订阅事件
---@param event string
---@param callback function
function EventBus.on(event, callback)
    if not listeners_[event] then
        listeners_[event] = {}
    end
    table.insert(listeners_[event], callback)
end

--- 发布事件
---@param event string
---@param ... any
function EventBus.emit(event, ...)
    local cbs = listeners_[event]
    if cbs then
        for _, cb in ipairs(cbs) do
            cb(...)
        end
    end
end

--- 清除某事件的所有监听器
---@param event string|nil 传 nil 清除所有
function EventBus.clear(event)
    if event then
        listeners_[event] = nil
    else
        listeners_ = {}
    end
end

return EventBus
