-- ============================================================================
-- Camera25D.lua — 2.5D 固定俯视相机（缩放 + 水平旋转 + 跟随）
-- ============================================================================

local Config = require("config.GameConfig")

---@class Camera25D
local Camera25D = {}
Camera25D.__index = Camera25D

--- 创建相机
---@param scene Scene
---@return Camera25D
function Camera25D.new(scene)
    local self = setmetatable({}, Camera25D)

    self.cameraNode = scene:CreateChild("Camera")
    self.cameraNode.position = Config.Camera.OFFSET
    self.cameraNode.rotation = Quaternion(Config.Camera.DEFAULT_PITCH, 0, 0)

    local camera = self.cameraNode:CreateComponent("Camera")
    camera.nearClip = 0.5
    camera.farClip = 500.0
    camera.fov = 45.0

    local viewport = Viewport:new(scene, camera)
    renderer:SetViewport(0, viewport)
    renderer.hdrRendering = true

    -- 缩放状态
    self.zoomLevel = 1.0
    self.zoomTarget = 1.0

    -- 轨道旋转状态（2.5D 模式：pitch 锁定，只允许 yaw 旋转）
    self.orbitYaw = 0.0
    self.orbitPitch = Config.Camera.DEFAULT_PITCH   -- 固定俯视角
    self.isDragging = false

    -- 普通游玩模式锁定水平旋转
    self.orbitLocked = true

    -- 缓存最后跟随位置（角色被删除后相机可停留在最后位置）
    self.lastFollowPos = Vector3.ZERO

    return self
end

---@return Node
function Camera25D:getNode()
    return self.cameraNode
end

---@return number
function Camera25D:getOrbitYaw()
    return self.orbitYaw
end

---@return number
function Camera25D:getOrbitPitch()
    return self.orbitPitch
end

--- 获取最后跟随位置（角色被删除后用于相机回退）
---@return Vector3
function Camera25D:getLastFollowPos()
    return self.lastFollowPos
end

--- 处理鼠标滚轮缩放
---@param dt number
function Camera25D:handleZoom(dt)
    local wheel = input.mouseMoveWheel
    if wheel ~= 0 then
        self.zoomTarget = self.zoomTarget - wheel * Config.Camera.ZOOM_SPEED
        self.zoomTarget = math.max(Config.Camera.ZOOM_MIN, math.min(Config.Camera.ZOOM_MAX, self.zoomTarget))
    end
    self.zoomLevel = self.zoomLevel + (self.zoomTarget - self.zoomLevel) * math.min(1.0, dt * 8.0)
end

--- 处理鼠标中键拖拽水平旋转（2.5D 模式：只旋转 yaw，不改 pitch）
--- 普通游玩时禁用旋转（orbitLocked = true）
---@param dt number
function Camera25D:handleOrbit(dt)
    if self.orbitLocked then
        self.isDragging = false
        return
    end
    if input:GetMouseButtonDown(MOUSEB_MIDDLE) then
        local dx = input.mouseMoveX
        if dx ~= 0 then
            self.orbitYaw = self.orbitYaw + dx * Config.Camera.ORBIT_SENSITIVITY
        end
        -- 2.5D 模式不允许调整俯仰
        self.isDragging = true
    else
        self.isDragging = false
    end
end

--- 更新相机跟随目标
---@param dt number
---@param targetWorldPos Vector3
function Camera25D:update(dt, targetWorldPos)
    -- 轨道编辑模式：围绕目标旋转（优先级最高）
    if self.orbitEditMode then
        self:updateOrbitCamera(dt)
        return
    end

    -- 自由视角模式：独立控制，不跟随角色
    if self.freeMode then
        self:updateFreeCamera(dt)
        return
    end

    self:handleZoom(dt)
    self:handleOrbit(dt)

    -- 缓存跟随位置
    self.lastFollowPos = targetWorldPos

    -- 球面坐标计算相机偏移
    local dist = Config.Camera.OFFSET:Length() * self.zoomLevel
    local pitchRad = math.rad(self.orbitPitch)
    local yawRad = math.rad(self.orbitYaw)

    local offsetY = dist * math.sin(pitchRad)
    local horizontal = dist * math.cos(pitchRad)
    local offsetX = horizontal * math.sin(yawRad)
    local offsetZ = -horizontal * math.cos(yawRad)

    local targetPos = targetWorldPos + Vector3(offsetX, offsetY, offsetZ)

    -- 直接跟随（消除平滑插值导致的抖动）
    self.cameraNode.position = targetPos

    -- 始终看向目标
    local lookTarget = targetWorldPos + Vector3(0, 1.0, 0)
    self.cameraNode:LookAt(lookTarget)
end

-- ============================================================================
-- 自由视角模式（蓝图/建造模式）
-- ============================================================================

--- 进入自由视角模式：记录当前状态，从当前位置/朝向开始
function Camera25D:enterFreeMode()
    if self.freeMode then return end
    self.freeMode = true

    -- 保存跟随模式的状态以便恢复
    self.savedZoomLevel  = self.zoomLevel
    self.savedZoomTarget = self.zoomTarget
    self.savedOrbitYaw   = self.orbitYaw
    self.savedOrbitPitch = self.orbitPitch

    -- 从当前相机旋转提取 yaw/pitch
    local rot = self.cameraNode.rotation
    local euler = rot:EulerAngles()
    self.freeYaw   = euler.y
    self.freePitch = euler.x
    -- 限制 pitch
    self.freePitch = math.max(-89, math.min(89, self.freePitch))

    self.freeMoveSpeed = 10.0    -- 移动速度 m/s
    self.freeFastMult  = 3.0     -- Shift 加速倍率
end

--- 退出自由视角模式：恢复到跟随模式
function Camera25D:exitFreeMode()
    if not self.freeMode then return end
    self.freeMode = false

    -- 恢复跟随模式参数
    self.zoomLevel  = self.savedZoomLevel  or 1.0
    self.zoomTarget = self.savedZoomTarget or 1.0
    self.orbitYaw   = self.savedOrbitYaw   or 0.0
    self.orbitPitch = self.savedOrbitPitch  or Config.Camera.DEFAULT_PITCH
end

--- 是否处于自由视角模式
function Camera25D:isFreeMode()
    return self.freeMode == true
end

-- ============================================================================
-- 轨道模式（物体编辑模式：围绕目标点旋转）
-- ============================================================================

--- 进入轨道模式：围绕指定中心点旋转
---@param center Vector3  轨道中心（物体世界坐标中心）
---@param distance number 初始轨道距离
function Camera25D:enterOrbitMode(center, distance)
    if self.orbitEditMode then return end
    self.orbitEditMode = true

    -- 轨道参数
    self.orbitEditCenter   = Vector3(center.x, center.y, center.z)
    self.orbitEditDistance  = distance or 5.0
    self.orbitEditYaw      = 30.0
    self.orbitEditPitch    = 30.0
    self.orbitEditPanOffset = Vector3.ZERO

    -- 距离限制
    self.orbitEditDistMin = math.max(0.5, distance * 0.15)
    self.orbitEditDistMax = distance * 5.0
end

--- 退出轨道模式
function Camera25D:exitOrbitMode()
    if not self.orbitEditMode then return end
    self.orbitEditMode = false
end

--- 是否处于轨道编辑模式
function Camera25D:isOrbitEditMode()
    return self.orbitEditMode == true
end

--- 更新轨道相机
---@param dt number
function Camera25D:updateOrbitCamera(dt)
    -- 1) 右键拖拽旋转
    if input:GetMouseButtonDown(MOUSEB_RIGHT) then
        local dx = input.mouseMoveX
        local dy = input.mouseMoveY
        self.orbitEditYaw   = self.orbitEditYaw   + dx * 0.3
        self.orbitEditPitch = self.orbitEditPitch  - dy * 0.3
        self.orbitEditPitch = math.max(-89, math.min(89, self.orbitEditPitch))
    end

    -- 2) 滚轮缩放距离
    local wheel = input.mouseMoveWheel
    if wheel ~= 0 then
        self.orbitEditDistance = self.orbitEditDistance - wheel * self.orbitEditDistance * 0.1
        self.orbitEditDistance = math.max(self.orbitEditDistMin,
            math.min(self.orbitEditDistMax, self.orbitEditDistance))
    end

    -- 3) 中键拖拽平移
    if input:GetMouseButtonDown(MOUSEB_MIDDLE) then
        local dx = input.mouseMoveX
        local dy = input.mouseMoveY
        local panSpeed = self.orbitEditDistance * 0.002
        -- 相机右方向和上方向做平移
        local rot = Quaternion(self.orbitEditPitch, self.orbitEditYaw, 0)
        local right = rot * Vector3.RIGHT
        local up = rot * Vector3.UP
        self.orbitEditPanOffset = self.orbitEditPanOffset - right * dx * panSpeed + up * dy * panSpeed
    end

    -- 4) 球面坐标计算相机位置
    local pitchRad = math.rad(self.orbitEditPitch)
    local yawRad   = math.rad(self.orbitEditYaw)

    local offsetY = self.orbitEditDistance * math.sin(pitchRad)
    local horizontal = self.orbitEditDistance * math.cos(pitchRad)
    local offsetX = horizontal * math.sin(yawRad)
    local offsetZ = -horizontal * math.cos(yawRad)

    local center = self.orbitEditCenter + self.orbitEditPanOffset
    self.cameraNode.position = center + Vector3(offsetX, offsetY, offsetZ)
    self.cameraNode:LookAt(center)
end

--- 每帧更新自由视角（右键拖拽旋转 + WASD 移动 + 滚轮调速）
---@param dt number
function Camera25D:updateFreeCamera(dt)
    -- 1) 滚轮调节移动速度
    local wheel = input.mouseMoveWheel
    if wheel ~= 0 then
        self.freeMoveSpeed = math.max(2.0, math.min(50.0, self.freeMoveSpeed + wheel * 2.0))
    end

    -- 2) 右键拖拽旋转视角
    if input:GetMouseButtonDown(MOUSEB_RIGHT) then
        local dx = input.mouseMoveX
        local dy = input.mouseMoveY
        self.freeYaw   = self.freeYaw   + dx * 0.25
        self.freePitch = self.freePitch + dy * 0.25
        self.freePitch = math.max(-89, math.min(89, self.freePitch))
    end

    -- 应用旋转
    self.cameraNode.rotation = Quaternion(self.freePitch, self.freeYaw, 0)

    -- 3) WASD / QE 移动
    local speed = self.freeMoveSpeed
    if input:GetKeyDown(KEY_SHIFT) then
        speed = speed * self.freeFastMult
    end

    local move = Vector3.ZERO
    if input:GetKeyDown(KEY_W) then move = move + Vector3.FORWARD end
    if input:GetKeyDown(KEY_S) then move = move + Vector3.BACK    end
    if input:GetKeyDown(KEY_A) then move = move + Vector3.LEFT    end
    if input:GetKeyDown(KEY_D) then move = move + Vector3.RIGHT   end
    if input:GetKeyDown(KEY_E) then move = move + Vector3.UP      end
    if input:GetKeyDown(KEY_Q) then move = move + Vector3.DOWN    end

    if move:Length() > 0.001 then
        move = move:Normalized()
        -- 将移动方向从相机本地空间转到世界空间
        local worldMove = self.cameraNode.rotation * (move * speed * dt)
        self.cameraNode.position = self.cameraNode.position + worldMove
    end
end

return Camera25D
