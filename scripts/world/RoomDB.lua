-- world/RoomDB.lua  —— 房间模板定义（Step 1.2 扩展）
-- 目前为占位模块，后续将包含多种房间布局模板
local M = {}

-- 默认起始房间模板
M.templates = {
    starter = {
        name = "起始小屋",
        width = 12.0,
        depth = 10.0,
        height = 4.0,
        gridSize = 1.0,
    },
}

function M.get(id)
    return M.templates[id]
end

return M
