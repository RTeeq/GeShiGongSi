-- ============================================================================
-- UIManager.lua — UI 初始化 + 根布局管理（静态模块）
-- ============================================================================

local UI = require("urhox-libs/UI")

local UIManager = {}

--- 初始化 UI 框架
function UIManager.init()
    UI.Init({
        fonts = {
            { family = "sans", weights = {
                normal = "Fonts/MiSans-Regular.ttf",
            } }
        },
        scale = UI.Scale.DEFAULT,
    })
end

--- 关闭 UI
function UIManager.shutdown()
    UI.Shutdown()
end

--- 构建并设置根 UI
---@param children table[]
function UIManager.setRoot(children)
    local uiRoot = UI.Panel {
        id = "gameUI",
        width = "100%",
        height = "100%",
        pointerEvents = "box-none",
        children = children,
    }
    UI.SetRoot(uiRoot)
end

--- 获取 UI 库引用（供子模块使用）
---@return table
function UIManager.getUI()
    return UI
end

return UIManager
