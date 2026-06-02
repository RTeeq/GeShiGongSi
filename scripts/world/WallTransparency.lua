-- ============================================================================
-- WallTransparency.lua — 根据相机角度动态切换墙壁透明度
-- 相机在某一侧看向房间时，该侧的墙壁自动变透明
-- ============================================================================

local Helpers = require("utils.Helpers")

local M = {}
M.__index = M

--- 墙壁方位定义（相机 yaw 角度对应关系）
-- yaw=0: 相机在 -Z 方向看向 +Z → 后墙(WallBack)挡视线
-- yaw=90: 相机在 -X 方向看向 +X → 右墙(WallRight)挡视线
-- yaw=180: 相机在 +Z 方向看向 -Z → 前方(无墙/FrontEdge)
-- yaw=270/-90: 相机在 +X 方向看向 -X → 左墙(WallLeft)挡视线

--- @param roomBaseNode Node
function M.new(roomBaseNode)
    local self = setmetatable({}, M)

    -- 墙壁颜色（与 RoomBuilder 中 wallMat 一致）
    local WALL_COLOR = { 0.92, 0.88, 0.78 }

    -- 收集墙壁节点
    self.walls = {}
    local wallNames = { "WallBack", "WallLeft", "WallRight" }
    for _, name in ipairs(wallNames) do
        local node = roomBaseNode:GetChild(name, false)
        if node then
            local model = node:GetComponent("StaticModel")
            if model then
                table.insert(self.walls, {
                    node = node,
                    model = model,
                    name = name,
                    origColor = WALL_COLOR,
                    currentAlpha = 1.0,
                    targetAlpha = 1.0,
                })
            end
        end
    end

    self.fadeSpeed = 5.0   -- 透明度变化速度
    return self
end

--- 根据相机 yaw 角度计算每面墙的目标透明度
--- @param cameraYaw number  相机水平旋转角（度）
--- @param dt number
function M:update(cameraYaw, dt)
    -- 归一化 yaw 到 [0, 360)
    local yaw = cameraYaw % 360
    if yaw < 0 then yaw = yaw + 360 end

    for _, wall in ipairs(self.walls) do
        local target = 1.0

        if wall.name == "WallBack" then
            -- 后墙 (Z+)：相机在前方看向后方时挡视线
            -- yaw 接近 0 或 360 时相机在 -Z 看 +Z
            local d = math.abs(self.angleDist(yaw, 0))
            if d < 45 then
                target = self.smoothstep(d, 20, 45)
            end

        elseif wall.name == "WallLeft" then
            -- 左墙 (X-)：相机在右侧看向左侧时挡视线
            -- yaw 接近 270 时相机在 +X 看 -X
            local d = math.abs(self.angleDist(yaw, 270))
            if d < 45 then
                target = self.smoothstep(d, 20, 45)
            end

        elseif wall.name == "WallRight" then
            -- 右墙 (X+)：相机在左侧看向右侧时挡视线
            -- yaw 接近 90 时相机在 -X 看 +X
            local d = math.abs(self.angleDist(yaw, 90))
            if d < 45 then
                target = self.smoothstep(d, 20, 45)
            end
        end

        wall.targetAlpha = math.max(0.15, target)  -- 最低不完全消失

        -- 平滑过渡
        wall.currentAlpha = wall.currentAlpha +
            (wall.targetAlpha - wall.currentAlpha) * math.min(1.0, dt * self.fadeSpeed)

        -- 应用材质
        if wall.currentAlpha > 0.95 then
            -- 不透明：用 PBRNoTexture（性能更好）
            local mat = Helpers.makeLowpolyMat(
                wall.origColor[1], wall.origColor[2], wall.origColor[3], 0.0, 0.95)
            wall.model:SetMaterial(mat)
        else
            -- 半透明：用 Alpha 版本
            local mat = Helpers.makeLowpolyMatAlpha(
                wall.origColor[1], wall.origColor[2], wall.origColor[3],
                wall.currentAlpha, 0.0, 0.95)
            wall.model:SetMaterial(mat)
        end
    end
end

--- 两个角度之间的最短距离 [-180, 180]
function M.angleDist(a, b)
    local d = (a - b) % 360
    if d > 180 then d = d - 360 end
    return d
end

--- 平滑阶梯函数：d < low → 0, d > high → 1, 中间线性过渡
function M.smoothstep(d, low, high)
    if d <= low then return 0 end
    if d >= high then return 1 end
    return (d - low) / (high - low)
end

return M
