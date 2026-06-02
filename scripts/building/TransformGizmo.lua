-- ============================================================================
-- building/TransformGizmo.lua — 变换 Gizmo（移动/缩放/旋转）
-- 在选中设备中心显示坐标轴，支持拖拽变换
-- W = 移动模式, E = 缩放模式, R = 旋转模式
-- ============================================================================

local Helpers = require("utils.Helpers")

local M = {}
M.__index = M

-- Gizmo 模式
M.MODE_TRANSLATE = "translate"
M.MODE_SCALE     = "scale"
M.MODE_ROTATE    = "rotate"

-- 轴枚举
M.AXIS_NONE = 0
M.AXIS_X    = 1
M.AXIS_Y    = 2
M.AXIS_Z    = 3

-- 轴颜色
local AXIS_COLORS = {
    [M.AXIS_X] = { normal = {1.0, 0.2, 0.2}, hover = {1.0, 0.6, 0.3} },   -- 红/橙
    [M.AXIS_Y] = { normal = {0.2, 0.9, 0.2}, hover = {0.6, 1.0, 0.3} },   -- 绿/亮绿
    [M.AXIS_Z] = { normal = {0.2, 0.4, 1.0}, hover = {0.3, 0.6, 1.0} },   -- 蓝/亮蓝
}

-- 轴方向
local AXIS_DIRS = {
    [M.AXIS_X] = Vector3(1, 0, 0),
    [M.AXIS_Y] = Vector3(0, 1, 0),
    [M.AXIS_Z] = Vector3(0, 0, 1),
}

-- 尺寸参数
local SHAFT_LENGTH   = 1.8     -- 轴杆长度
local SHAFT_THICK    = 0.04    -- 轴杆粗细
local TIP_SIZE       = 0.18    -- 箭头/方块端点大小
local ORIGIN_SIZE    = 0.12    -- 原点球大小
local HOVER_DIST_PX  = 20      -- 鼠标悬停判定像素距离
local ROTATE_SEGMENTS = 48     -- 旋转圆环段数
local ROTATE_RADIUS   = 1.6   -- 旋转圆环半径

--- 创建 TransformGizmo
---@param scene Scene
---@param cameraNode Node
---@return table
function M.new(scene, cameraNode)
    local self = setmetatable({}, M)
    self.scene = scene
    self.cameraNode = cameraNode
    self.mode = M.MODE_TRANSLATE

    -- 附着目标
    self.targetNode = nil      -- 当前附着的设备节点
    self.centerOffset = Vector3.ZERO  -- 相对于节点位置的偏移

    -- Gizmo 根节点（独立于设备节点，放在 scene 根下）
    self.gizmoNode = nil
    self.axisShafts = {}       -- { [AXIS_X] = node, ... }
    self.axisTips   = {}
    self.originNode = nil

    -- 交互状态
    self.hoveredAxis = M.AXIS_NONE
    self.dragging = false
    self.dragAxis = M.AXIS_NONE
    self.dragStartMousePos = nil    -- Vector2 屏幕坐标
    self.dragStartWorldPos = nil    -- 拖拽开始时目标节点的世界位置
    self.dragStartScale    = nil    -- 拖拽开始时目标节点的缩放
    self.dragStartRotation = nil    -- 拖拽开始时目标节点的旋转
    self.dragStartAngle    = nil    -- 旋转模式拖拽起始角度

    -- 变换完成回调: function(action) — action = { undo=fn, redo=fn, desc=string }
    self.onTransformComplete = nil

    self:createGizmoNodes()
    self:hideAll()

    return self
end

--- 创建 Gizmo 的 3D 节点
function M:createGizmoNodes()
    self.gizmoNode = self.scene:CreateChild("TransformGizmo")

    -- 原点球
    self.originNode = self.gizmoNode:CreateChild("GizmoOrigin")
    self.originNode.scale = Vector3(ORIGIN_SIZE, ORIGIN_SIZE, ORIGIN_SIZE)
    local oModel = self.originNode:CreateComponent("StaticModel")
    oModel:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    oModel:SetMaterial(Helpers.makeLowpolyMat(1.0, 1.0, 1.0, 0.0, 0.5))
    oModel.castShadows = false

    -- 三条轴
    for axis = M.AXIS_X, M.AXIS_Z do
        local color = AXIS_COLORS[axis].normal
        local dir = AXIS_DIRS[axis]

        -- 轴杆
        local shaft = self.gizmoNode:CreateChild("GizmoShaft" .. axis)
        shaft.position = dir * (SHAFT_LENGTH / 2)
        -- 根据方向设置缩放（杆沿对应轴拉长）
        if axis == M.AXIS_X then
            shaft.scale = Vector3(SHAFT_LENGTH, SHAFT_THICK, SHAFT_THICK)
        elseif axis == M.AXIS_Y then
            shaft.scale = Vector3(SHAFT_THICK, SHAFT_LENGTH, SHAFT_THICK)
        else
            shaft.scale = Vector3(SHAFT_THICK, SHAFT_THICK, SHAFT_LENGTH)
        end
        local sModel = shaft:CreateComponent("StaticModel")
        sModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        sModel:SetMaterial(Helpers.makeLowpolyMat(color[1], color[2], color[3], 0.0, 0.6))
        sModel.castShadows = false
        self.axisShafts[axis] = shaft

        -- 端点（移动模式=锥体/方块，缩放=方块）
        local tip = self.gizmoNode:CreateChild("GizmoTip" .. axis)
        tip.position = dir * (SHAFT_LENGTH + TIP_SIZE / 2)
        tip.scale = Vector3(TIP_SIZE, TIP_SIZE, TIP_SIZE)
        local tModel = tip:CreateComponent("StaticModel")
        tModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        tModel:SetMaterial(Helpers.makeLowpolyMat(color[1], color[2], color[3], 0.0, 0.6))
        tModel.castShadows = false
        self.axisTips[axis] = tip
    end
end

--- 附着到设备节点
---@param node Node
function M:attachTo(node)
    if not node then
        self:hideAll()
        return
    end
    self.targetNode = node
    -- 计算设备中心（使用 boundingBox 或直接用节点位置）
    self.centerOffset = Vector3.ZERO
    self:updatePosition()
    self.gizmoNode:SetEnabledRecursive(true)
    self:updateVisuals()
    print("[Gizmo] 附着到: " .. (node.name or "?") .. " 模式: " .. self.mode)
end

--- 分离
function M:detach()
    self.targetNode = nil
    self:hideAll()
    self:resetDrag()
end

--- 隐藏所有
function M:hideAll()
    if self.gizmoNode then
        self.gizmoNode:SetEnabledRecursive(false)
    end
end

--- 更新 Gizmo 位置到目标节点
function M:updatePosition()
    if not self.targetNode or not self.gizmoNode then return end
    self.gizmoNode.position = self.targetNode.worldPosition + self.centerOffset
end

--- 设置模式
---@param mode string  MODE_TRANSLATE / MODE_SCALE / MODE_ROTATE
function M:setMode(mode)
    if self.mode == mode then return end
    self.mode = mode
    self:resetDrag()
    self:updateVisuals()
    print("[Gizmo] 模式切换: " .. mode)
end

--- 获取当前模式
function M:getMode()
    return self.mode
end

--- 根据模式更新端点视觉
function M:updateVisuals()
    if not self.gizmoNode then return end

    -- 旋转模式下隐藏实体轴，用 DebugRenderer 画圆
    local showShafts = (self.mode ~= M.MODE_ROTATE)
    for axis = M.AXIS_X, M.AXIS_Z do
        if self.axisShafts[axis] then
            self.axisShafts[axis]:SetEnabledRecursive(showShafts)
        end
        if self.axisTips[axis] then
            self.axisTips[axis]:SetEnabledRecursive(showShafts)
        end
    end
    if self.originNode then
        self.originNode:SetEnabledRecursive(true)
    end

    -- 移动模式: 端点用 Cone 形状（用 Box 代替）
    -- 缩放模式: 端点用 Box
    -- 视觉差异通过端点大小区分
    if self.mode == M.MODE_SCALE then
        for axis = M.AXIS_X, M.AXIS_Z do
            if self.axisTips[axis] then
                self.axisTips[axis].scale = Vector3(TIP_SIZE * 1.3, TIP_SIZE * 1.3, TIP_SIZE * 1.3)
            end
        end
    elseif self.mode == M.MODE_TRANSLATE then
        for axis = M.AXIS_X, M.AXIS_Z do
            if self.axisTips[axis] then
                self.axisTips[axis].scale = Vector3(TIP_SIZE, TIP_SIZE, TIP_SIZE)
            end
        end
    end
end

--- 更新轴颜色（高亮悬停轴）
function M:updateAxisColors()
    for axis = M.AXIS_X, M.AXIS_Z do
        local colors = AXIS_COLORS[axis]
        local isHover = (axis == self.hoveredAxis) or (axis == self.dragAxis and self.dragging)
        local c = isHover and colors.hover or colors.normal

        local shaft = self.axisShafts[axis]
        if shaft then
            local model = shaft:GetComponent("StaticModel")
            if model then
                model:SetMaterial(Helpers.makeLowpolyMat(c[1], c[2], c[3], 0.0, 0.6))
            end
        end
        local tip = self.axisTips[axis]
        if tip then
            local model = tip:GetComponent("StaticModel")
            if model then
                model:SetMaterial(Helpers.makeLowpolyMat(c[1], c[2], c[3], 0.0, 0.6))
            end
        end
    end
end

--- 绘制旋转圆环（DebugRenderer）
function M:drawRotateRings()
    if self.mode ~= M.MODE_ROTATE then return end
    if not self.targetNode or not self.gizmoNode then return end

    local dr = self.scene:GetComponent("DebugRenderer")
    if not dr then return end

    local center = self.gizmoNode.worldPosition

    for axis = M.AXIS_X, M.AXIS_Z do
        local colors = AXIS_COLORS[axis]
        local isHover = (axis == self.hoveredAxis) or (axis == self.dragAxis and self.dragging)
        local c = isHover and colors.hover or colors.normal
        local ringColor = Color(c[1], c[2], c[3], 1.0)

        for i = 0, ROTATE_SEGMENTS - 1 do
            local angle1 = (i / ROTATE_SEGMENTS) * math.pi * 2
            local angle2 = ((i + 1) / ROTATE_SEGMENTS) * math.pi * 2

            local p1, p2
            if axis == M.AXIS_X then
                -- YZ 平面
                p1 = center + Vector3(0, math.cos(angle1) * ROTATE_RADIUS, math.sin(angle1) * ROTATE_RADIUS)
                p2 = center + Vector3(0, math.cos(angle2) * ROTATE_RADIUS, math.sin(angle2) * ROTATE_RADIUS)
            elseif axis == M.AXIS_Y then
                -- XZ 平面
                p1 = center + Vector3(math.cos(angle1) * ROTATE_RADIUS, 0, math.sin(angle1) * ROTATE_RADIUS)
                p2 = center + Vector3(math.cos(angle2) * ROTATE_RADIUS, 0, math.sin(angle2) * ROTATE_RADIUS)
            else
                -- XY 平面
                p1 = center + Vector3(math.cos(angle1) * ROTATE_RADIUS, math.sin(angle1) * ROTATE_RADIUS, 0)
                p2 = center + Vector3(math.cos(angle2) * ROTATE_RADIUS, math.sin(angle2) * ROTATE_RADIUS, 0)
            end

            dr:AddLine(p1, p2, ringColor, false)
        end
    end
end

-- ============================================================================
-- 鼠标交互：悬停检测 + 拖拽
-- ============================================================================

--- 获取鼠标在屏幕上的位置
---@return number screenX
---@return number screenY
local function getMouseScreenPos()
    return input.mousePosition.x, input.mousePosition.y
end

--- 世界坐标转屏幕坐标
---@param camera Camera
---@param worldPos Vector3
---@return number sx
---@return number sy
---@return boolean visible
function M:worldToScreen(camera, worldPos)
    -- 先判断点是否在相机前方
    local camNode = camera:GetNode()
    local toPoint = worldPos - camNode.worldPosition
    local forward = camNode.worldDirection
    local dotVal = forward:DotProduct(toPoint)
    local visible = (dotVal > 0)

    local result = camera:WorldToScreenPoint(worldPos)  -- 返回 Vector2（归一化）
    local sw = graphics:GetWidth()
    local sh = graphics:GetHeight()
    local sx = result.x * sw
    local sy = result.y * sh
    return sx, sy, visible
end

--- 点到线段的最短距离（2D 屏幕空间）
local function pointToSegmentDist2D(px, py, ax, ay, bx, by)
    local dx = bx - ax
    local dy = by - ay
    local lenSq = dx * dx + dy * dy
    if lenSq < 0.0001 then
        return math.sqrt((px - ax)^2 + (py - ay)^2)
    end
    local t = ((px - ax) * dx + (py - ay) * dy) / lenSq
    t = math.max(0, math.min(1, t))
    local closestX = ax + t * dx
    local closestY = ay + t * dy
    return math.sqrt((px - closestX)^2 + (py - closestY)^2)
end

--- 检测鼠标悬停在哪条轴上
---@return number  AXIS_NONE / AXIS_X / AXIS_Y / AXIS_Z
function M:detectHoveredAxis()
    if not self.targetNode or not self.gizmoNode then return M.AXIS_NONE end

    local camera = self.cameraNode:GetComponent("Camera")
    if not camera then return M.AXIS_NONE end

    local mx, my = getMouseScreenPos()
    local center = self.gizmoNode.worldPosition

    -- 中心点屏幕坐标
    local cx, cy, cVisible = self:worldToScreen(camera, center)
    if not cVisible then return M.AXIS_NONE end

    local bestAxis = M.AXIS_NONE
    local bestDist = HOVER_DIST_PX

    for axis = M.AXIS_X, M.AXIS_Z do
        local dir = AXIS_DIRS[axis]
        local endPosWorld

        if self.mode == M.MODE_ROTATE then
            -- 旋转模式：检测到圆环附近
            -- 简化判定：使用 8 个采样点
            local minDist = 9999
            for i = 0, 7 do
                local angle = (i / 8) * math.pi * 2
                local p
                if axis == M.AXIS_X then
                    p = center + Vector3(0, math.cos(angle) * ROTATE_RADIUS, math.sin(angle) * ROTATE_RADIUS)
                elseif axis == M.AXIS_Y then
                    p = center + Vector3(math.cos(angle) * ROTATE_RADIUS, 0, math.sin(angle) * ROTATE_RADIUS)
                else
                    p = center + Vector3(math.cos(angle) * ROTATE_RADIUS, math.sin(angle) * ROTATE_RADIUS, 0)
                end
                local sx, sy, vis = self:worldToScreen(camera, p)
                if vis then
                    local d = math.sqrt((mx - sx)^2 + (my - sy)^2)
                    if d < minDist then minDist = d end
                end
            end
            if minDist < bestDist then
                bestDist = minDist
                bestAxis = axis
            end
        else
            -- 移动/缩放模式：检测到轴杆线段
            endPosWorld = center + dir * (SHAFT_LENGTH + TIP_SIZE)
            local ex, ey, eVisible = self:worldToScreen(camera, endPosWorld)
            if eVisible then
                local dist = pointToSegmentDist2D(mx, my, cx, cy, ex, ey)
                if dist < bestDist then
                    bestDist = dist
                    bestAxis = axis
                end
            end
        end
    end

    return bestAxis
end

--- 开始拖拽
function M:startDrag(axis)
    if axis == M.AXIS_NONE or not self.targetNode then return end
    self.dragging = true
    self.dragAxis = axis
    self.dragStartMousePos = Vector2(input.mousePosition.x, input.mousePosition.y)
    self.dragStartWorldPos = Vector3(
        self.targetNode.position.x,
        self.targetNode.position.y,
        self.targetNode.position.z
    )
    self.dragStartScale = Vector3(
        self.targetNode.scale.x,
        self.targetNode.scale.y,
        self.targetNode.scale.z
    )
    self.dragStartRotation = Quaternion(self.targetNode.rotation)

    -- 旋转模式：计算起始角度
    if self.mode == M.MODE_ROTATE then
        local camera = self.cameraNode:GetComponent("Camera")
        if camera then
            local center = self.gizmoNode.worldPosition
            local cx, cy = self:worldToScreen(camera, center)
            local mx, my = getMouseScreenPos()
            self.dragStartAngle = math.atan(my - cy, mx - cx)
        end
    end
end

--- 更新拖拽
function M:updateDrag()
    if not self.dragging or not self.targetNode then return end

    local mx, my = getMouseScreenPos()
    local dx = mx - self.dragStartMousePos.x
    local dy = my - self.dragStartMousePos.y

    local camera = self.cameraNode:GetComponent("Camera")
    if not camera then return end

    if self.mode == M.MODE_TRANSLATE then
        self:updateTranslateDrag(dx, dy, camera)
    elseif self.mode == M.MODE_SCALE then
        self:updateScaleDrag(dx, dy, camera)
    elseif self.mode == M.MODE_ROTATE then
        self:updateRotateDrag(camera)
    end

    self:updatePosition()
end

--- 移动模式拖拽
function M:updateTranslateDrag(dx, dy, camera)
    -- 将屏幕像素偏移量映射到世界空间轴向位移
    local dir = AXIS_DIRS[self.dragAxis]
    local center = self.gizmoNode.worldPosition

    -- 计算轴在屏幕上的方向
    local c_sx, c_sy = self:worldToScreen(camera, center)
    local axisEnd = center + dir
    local e_sx, e_sy = self:worldToScreen(camera, axisEnd)

    local axisDirScreen = Vector2(e_sx - c_sx, e_sy - c_sy)
    local axisLenScreen = axisDirScreen:Length()
    if axisLenScreen < 1 then return end

    -- 鼠标偏移在轴方向上的投影（像素）
    local mouseDelta = Vector2(dx, dy)
    local projection = (mouseDelta.x * axisDirScreen.x + mouseDelta.y * axisDirScreen.y) / axisLenScreen

    -- 像素 → 世界单位 缩放因子（基于相机距离）
    local camDist = (camera.node.worldPosition - center):Length()
    local scaleFactor = camDist * 0.003  -- 经验系数

    local worldDelta = dir * (projection * scaleFactor)
    self.targetNode.position = self.dragStartWorldPos + worldDelta
end

--- 缩放模式拖拽
function M:updateScaleDrag(dx, dy, camera)
    local dir = AXIS_DIRS[self.dragAxis]
    local center = self.gizmoNode.worldPosition

    -- 计算轴在屏幕上的方向
    local c_sx, c_sy = self:worldToScreen(camera, center)
    local axisEnd = center + dir
    local e_sx, e_sy = self:worldToScreen(camera, axisEnd)

    local axisDirScreen = Vector2(e_sx - c_sx, e_sy - c_sy)
    local axisLenScreen = axisDirScreen:Length()
    if axisLenScreen < 1 then return end

    local mouseDelta = Vector2(dx, dy)
    local projection = (mouseDelta.x * axisDirScreen.x + mouseDelta.y * axisDirScreen.y) / axisLenScreen

    -- 缩放因子：每 100 像素 = 1 倍缩放
    local scaleMult = 1.0 + projection * 0.01

    -- 限制最小缩放
    scaleMult = math.max(0.1, scaleMult)

    local newScale = Vector3(self.dragStartScale.x, self.dragStartScale.y, self.dragStartScale.z)
    if self.dragAxis == M.AXIS_X then
        newScale.x = self.dragStartScale.x * scaleMult
    elseif self.dragAxis == M.AXIS_Y then
        newScale.y = self.dragStartScale.y * scaleMult
    else
        newScale.z = self.dragStartScale.z * scaleMult
    end
    self.targetNode.scale = newScale
end

--- 旋转模式拖拽
function M:updateRotateDrag(camera)
    local center = self.gizmoNode.worldPosition
    local cx, cy = self:worldToScreen(camera, center)
    local mx, my = getMouseScreenPos()

    local currentAngle = math.atan(my - cy, mx - cx)
    local angleDiff = currentAngle - (self.dragStartAngle or currentAngle)

    -- 角度转度数
    local degrees = math.deg(angleDiff)

    local axisDir = AXIS_DIRS[self.dragAxis]
    -- 根据相机视角方向决定旋转符号
    local camForward = camera.node.worldDirection
    local dot = camForward:DotProduct(axisDir)
    if dot > 0 then degrees = -degrees end

    local rotation = Quaternion(degrees, axisDir)
    self.targetNode.rotation = rotation * self.dragStartRotation
end

--- 结束拖拽（生成撤销/重做动作）
function M:endDrag()
    -- 生成撤销/重做记录
    if self.targetNode and self.onTransformComplete then
        local node = self.targetNode
        local mode = self.mode
        local axisName = self.dragAxis == M.AXIS_X and "X" or (self.dragAxis == M.AXIS_Y and "Y" or "Z")

        if mode == M.MODE_TRANSLATE and self.dragStartWorldPos then
            local beforePos = Vector3(self.dragStartWorldPos.x, self.dragStartWorldPos.y, self.dragStartWorldPos.z)
            local afterPos = Vector3(node.position.x, node.position.y, node.position.z)
            -- 只有实际发生了变化才记录
            if (afterPos - beforePos):Length() > 0.001 then
                self.onTransformComplete({
                    desc = "移动 " .. axisName .. " 轴",
                    undo = function() node.position = beforePos end,
                    redo = function() node.position = afterPos end,
                })
            end

        elseif mode == M.MODE_SCALE and self.dragStartScale then
            local beforeScale = Vector3(self.dragStartScale.x, self.dragStartScale.y, self.dragStartScale.z)
            local afterScale = Vector3(node.scale.x, node.scale.y, node.scale.z)
            if (afterScale - beforeScale):Length() > 0.001 then
                self.onTransformComplete({
                    desc = "缩放 " .. axisName .. " 轴",
                    undo = function() node.scale = beforeScale end,
                    redo = function() node.scale = afterScale end,
                })
            end

        elseif mode == M.MODE_ROTATE and self.dragStartRotation then
            local beforeRot = Quaternion(self.dragStartRotation)
            local afterRot = Quaternion(node.rotation)
            self.onTransformComplete({
                desc = "旋转 " .. axisName .. " 轴",
                undo = function() node.rotation = beforeRot end,
                redo = function() node.rotation = afterRot end,
            })
        end
    end

    self.dragging = false
    self.dragAxis = M.AXIS_NONE
    self.dragStartMousePos = nil
    self.dragStartWorldPos = nil
    self.dragStartScale = nil
    self.dragStartRotation = nil
    self.dragStartAngle = nil
end

--- 重置拖拽状态
function M:resetDrag()
    self:endDrag()
    self.hoveredAxis = M.AXIS_NONE
end

-- ============================================================================
-- 每帧更新（由 BuildMode 调用）
-- ============================================================================

--- 每帧更新
---@param dt number
---@return boolean  是否消费了鼠标点击（阻止 BuildMode 处理）
function M:update(dt)
    if not self.targetNode then return false end

    self:updatePosition()

    -- 绘制旋转圆环
    self:drawRotateRings()

    -- 拖拽中 → 更新拖拽
    if self.dragging then
        self:updateDrag()

        -- 松开左键结束拖拽
        if not input:GetMouseButtonDown(MOUSEB_LEFT) then
            self:endDrag()
        end
        self:updateAxisColors()
        return true  -- 消费鼠标
    end

    -- 非拖拽：检测悬停
    self.hoveredAxis = self:detectHoveredAxis()
    self:updateAxisColors()

    -- 左键按下且悬停在轴上 → 开始拖拽
    if input:GetMouseButtonPress(MOUSEB_LEFT) and self.hoveredAxis ~= M.AXIS_NONE then
        self:startDrag(self.hoveredAxis)
        return true  -- 消费鼠标
    end

    return false
end

--- 销毁
function M:destroy()
    if self.gizmoNode then
        self.gizmoNode:Remove()
        self.gizmoNode = nil
    end
    self.targetNode = nil
end

return M
