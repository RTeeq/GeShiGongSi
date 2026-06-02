-- ============================================================================
-- PigeonController.lua — 鸽子角色控制器（带骨骼动画版）
-- 使用 KinematicCharacterController 三组件模式 + AnimationStateMachine
-- ============================================================================

local Config = require("config.GameConfig")
local Helpers = require("utils.Helpers")

---@class PigeonController
local PigeonController = {}
PigeonController.__index = PigeonController



--- 创建鸽子（KCC 物理 + AnimatedModel + FSM 动画）
---@param parentNode Node  场景节点
---@return PigeonController
function PigeonController.new(parentNode)
    local self = setmetatable({}, PigeonController)

    self.node = parentNode:CreateChild("Pigeon")
    self.node.position = Vector3(0.5, 0.5, 0.5)  -- 对齐起始地板中心，略高于地面让 KCC 落下
    self.isMoving = false

    -- ====================================================================
    -- KCC 三组件模式（参考 scaffold-3d-character.lua）
    -- ====================================================================

    -- 1) RigidBody（仅用于碰撞事件）
    local body = self.node:CreateComponent("RigidBody")
    body:SetCollisionLayerAndMask(CollisionLayerCharacter, CollisionMaskCharacter)
    body:SetMass(1)
    body:SetLinearFactor(Vector3.ZERO)
    body:SetAngularFactor(Vector3.ZERO)
    body:SetCollisionEventMode(COLLISION_ALWAYS)

    -- 2) CollisionShape（胶囊体）
    local shape = self.node:CreateComponent("CollisionShape")
    shape:SetCapsule(
        Config.Player.CAPSULE_DIAMETER,
        Config.Player.CAPSULE_HEIGHT,
        Vector3(0, Config.Player.CAPSULE_HEIGHT * 0.5, 0)
    )

    -- 3) KinematicCharacterController
    local kcc = self.node:CreateComponent("KinematicCharacterController")
    kcc:SetCollisionLayerAndMask(CollisionLayerKinematic, CollisionMaskKinematic)
    kcc:SetJumpSpeed(0.06)
    self.kcc = kcc

    -- 4) CharacterComponent（高层角色控制封装）
    local character = self.node:CreateComponent("CharacterComponent")
    character.walkSpeed = Config.Player.SPEED
    character.runSpeed = Config.Player.RUN_SPEED
    character.autoRotateToMoveDir = true
    character.rotationSpeed = 540.0
    character.airControlFactor = 0.3
    self.character = character

    -- ====================================================================
    -- 视觉：AnimatedModel + AnimationStateMachine
    -- ====================================================================
    local modelNode = self.node:CreateChild("PigeonModel")
    modelNode.scale = Vector3.ONE * Config.Player.MODEL_SCALE
    modelNode.position = Vector3(0, Config.Player.MODEL_Y_OFFSET, 0)

    -- 旋转调整节点（标准双足模型朝向修正）
    local adjustNode = modelNode:CreateChild("AdjustNode")
    adjustNode.rotation = Quaternion(Config.Player.MODEL_YAW_OFFSET, Vector3.UP)

    -- 尝试从预制体加载（推荐，包含 uuid 引用）
    local prefabLoaded = false
    if Config.Player.PREFAB then
        local prefabFile = cache:GetResource("XMLFile", Config.Player.PREFAB)
        if prefabFile then
            prefabLoaded = adjustNode:LoadXML(prefabFile:GetRoot())
            if prefabLoaded then
                print("[PigeonController] 预制体加载成功: " .. Config.Player.PREFAB)
            end
        end
    end

    -- 预制体加载失败时，手动创建模型
    if not prefabLoaded then
        print("[PigeonController] 预制体未找到，手动创建模型")
        local animModel = adjustNode:CreateComponent("AnimatedModel")
        local mdlRes = cache:GetResource("Model", Config.Player.MODEL)
        if mdlRes then
            animModel:SetModel(mdlRes)
        else
            print("[PigeonController] ERROR: 模型文件未找到: " .. Config.Player.MODEL)
        end
        local matRes = cache:GetResource("Material", Config.Player.MATERIAL)
        if matRes then
            animModel:SetMaterial(0, matRes)
        else
            print("[PigeonController] ERROR: 材质文件未找到: " .. Config.Player.MATERIAL)
            animModel:SetMaterial(0, Helpers.makeLowpolyMat(0.7, 0.7, 0.7))
        end
        animModel.castShadows = true
    end

    -- 验证 AnimatedModel 所有材质槽是否有效（防止空材质导致渲染崩溃）
    local function verifyModelMaterials(node)
        local am = node:GetComponent("AnimatedModel")
        if am then
            local numGeom = am:GetNumGeometries()
            local fallbackMat = nil
            for gi = 0, numGeom - 1 do
                local ok, mat = pcall(function() return am:GetMaterial(gi) end)
                if not ok or not mat then
                    if not fallbackMat then
                        fallbackMat = cache:GetResource("Material", Config.Player.MATERIAL)
                            or Helpers.makeLowpolyMat(0.7, 0.7, 0.7)
                    end
                    print("[PigeonController] WARN: 材质槽 " .. gi .. " 为空，设置回退材质")
                    pcall(function() am:SetMaterial(gi, fallbackMat) end)
                end
            end
            print("[PigeonController] AnimatedModel 验证完成: " .. numGeom .. " 个几何体")
        end
        -- 递归检查子节点
        local n = node:GetNumChildren(false)
        for ci = 0, n - 1 do
            verifyModelMaterials(node:GetChild(ci))
        end
    end
    verifyModelMaterials(adjustNode)

    -- 确保有 AnimationController
    modelNode:GetOrCreateComponent("AnimationController")

    -- 创建 AnimationStateMachine
    local fsmFile = cache:GetResource("JSONFile", Config.Player.FSM)
    if fsmFile then
        ---@type AnimationStateMachine
        local stateMachine = modelNode:CreateComponent("AnimationStateMachine")
        stateMachine:LoadFromJSONFile(fsmFile)
        stateMachine:Start()
        self.stateMachine = stateMachine
        print("[PigeonController] FSM 动画状态机已启动")
    else
        print("[PigeonController] 警告: FSM 文件未找到: " .. Config.Player.FSM)
    end

    self.modelNode = modelNode

    -- 脚下阴影
    local shadowNode = self.node:CreateChild("ShadowCircle")
    shadowNode.position = Vector3(0, 0.01, 0)
    shadowNode.scale = Vector3(Config.Player.SHADOW_SCALE, 0.01, Config.Player.SHADOW_SCALE)
    local shadowModel = shadowNode:CreateComponent("StaticModel")
    shadowModel:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
    shadowModel:SetMaterial(Helpers.makeLowpolyMatAlpha(0, 0, 0, 0.2, 0.0, 1.0))
    shadowModel.castShadows = false

    self._debugTimer = 0
    print("[PigeonController] 鸽子已创建（AnimatedModel + FSM） pos=" .. tostring(self.node.position))
    return self
end

--- 处理移动输入（通过 CharacterComponent.controls 注入）
---@param dt number
---@param orbitYaw number 相机轨道偏航角
---@param locked boolean 是否锁定移动
function PigeonController:handleMovement(dt, orbitYaw, locked)
    local controls = self.character.controls

    if locked then
        controls:Set(CTRL_FORWARD, false)
        controls:Set(CTRL_BACK, false)
        controls:Set(CTRL_LEFT, false)
        controls:Set(CTRL_RIGHT, false)
        controls:Set(CTRL_JUMP, false)
        controls:Set(CTRL_RUN, false)
        self.isMoving = false
        return
    end

    controls.yaw = orbitYaw
    controls:Set(CTRL_FORWARD, input:GetKeyDown(KEY_W))
    controls:Set(CTRL_BACK, input:GetKeyDown(KEY_S))
    controls:Set(CTRL_LEFT, input:GetKeyDown(KEY_A))
    controls:Set(CTRL_RIGHT, input:GetKeyDown(KEY_D))
    controls:Set(CTRL_JUMP, input:GetKeyDown(KEY_SPACE))
    controls:Set(CTRL_RUN, input:GetKeyDown(KEY_SHIFT))

    self.isMoving = self.character.moving
end

--- 更新动画状态机参数（在 PostUpdate 中调用）
---@param dt number
function PigeonController:updateAnimation(dt)
    self:_debugPosition(dt)

    if not self.stateMachine then return end

    local moveSpeed = self.character:GetMoveSpeed()
    local isGrounded = self.character:IsOnGround()
    local isJumping = self.character:IsJumping()

    -- 判断是否正在奔跑（Shift 键 + 正在移动）
    self.isRunning = self.isMoving and self.character.controls:IsDown(CTRL_RUN)

    -- 跳跃触发
    if self.character:IsJumpStarted() then
        self.stateMachine:SetTrigger("jump")
    end

    -- 当正在跳跃且还没离地时，强制 isGrounded 为 false
    local effectiveGrounded = isGrounded and not isJumping

    -- 设置 FSM 参数
    self.stateMachine:SetFloat("moveSpeed", moveSpeed)
    self.stateMachine:SetBool("isGrounded", effectiveGrounded)
    self.stateMachine:SetBool("isJumping", isJumping)
    self.stateMachine:SetBool("isRunning", self.isRunning)
end

--- 调试：每秒打印一次位置
function PigeonController:_debugPosition(dt)
    self._debugTimer = self._debugTimer + dt
    if self._debugTimer >= 1.0 then
        self._debugTimer = 0
        local p = self.node.worldPosition
        local onGround = self.character.onGround
        print(string.format("[Pigeon] pos=(%.2f, %.2f, %.2f) onGround=%s moving=%s",
            p.x, p.y, p.z, tostring(onGround), tostring(self.isMoving)))
    end
end

--- 进入/退出蓝图编辑模式（禁用物理，保持模型可见）
---@param enabled boolean
function PigeonController:setBlueprintMode(enabled)
    if enabled then
        local body = self.node:GetComponent("RigidBody")
        if body then body.enabled = false end
        local shape = self.node:GetComponent("CollisionShape")
        if shape then shape.enabled = false end
        if self.kcc then self.kcc.enabled = false end
        if self.character then self.character.enabled = false end
        if self.stateMachine then
            self.stateMachine:SetFloat("moveSpeed", 0)
        end
    else
        local body = self.node:GetComponent("RigidBody")
        if body then body.enabled = true end
        local shape = self.node:GetComponent("CollisionShape")
        if shape then shape.enabled = true end
        if self.kcc then self.kcc.enabled = true end
        if self.character then self.character.enabled = true end
    end
    self._blueprintMode = enabled
end

--- 删除前清理（由 onDelete 回调调用）
function PigeonController:destroy()
    self._destroyed = true
    self.kcc = nil
    self.character = nil
    self.stateMachine = nil
    self.modelNode = nil
end

--- 是否已被销毁
function PigeonController:isDestroyed()
    return self._destroyed == true
end

--- 获取世界坐标
---@return Vector3
function PigeonController:getWorldPosition()
    return self.node.worldPosition
end

--- 获取头顶世界坐标（用于 UI 提示定位）
--- 角色模型高约 0.9m（0.3 bounding × 3.0 scale），加少量偏移
---@return Vector3
function PigeonController:getHeadWorldPosition()
    return self.node.worldPosition + Vector3(0, 1.0, 0)
end

--- 获取节点引用
---@return Node
function PigeonController:getNode()
    return self.node
end

return PigeonController
