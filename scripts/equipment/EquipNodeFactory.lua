-- ============================================================================
-- equipment/EquipNodeFactory.lua — 设备 3D 节点生成工厂
-- 从 EquipmentManager.lua 拆分: createEquipNode + 碰撞体/装饰/灯光生成
-- ============================================================================

local EquipmentDB = require("equipment.EquipmentDB")
local Config      = require("config.GameConfig")
local Helpers     = require("utils.Helpers")

local M = {}

local GRID  = Config.Room.GRID_SIZE
local ESTEP = GRID / 4

-- ============================================================================
-- 碰撞体节点创建
-- ============================================================================

--- 为设备创建真实物理碰撞体 + 红色半透明可视化
---@param eq table Equipment 实例
---@param roomBaseNode Node
---@return boolean 是否创建了碰撞体
function M.createColliderNodes(eq, roomBaseNode)
    local tmpl = EquipmentDB.get(eq.templateId)
    if not tmpl or not tmpl.colliders then return false end
    if not eq.node then return false end

    local vis = tmpl.visual or {}
    local h = vis.height or 1.0
    local gw = tmpl.gridW or 1
    local gd = tmpl.gridD or 1
    local depthRatio = tmpl.visualDepthRatio or 1.0
    local gap = (tmpl.visualDepthRatio) and 1.0 or 0.9
    local parentScaleX = gw * ESTEP * gap
    local parentScaleY = h
    local parentScaleZ = gd * ESTEP * gap * depthRatio

    local body = eq.node:CreateComponent("RigidBody")
    body.collisionLayer = CollisionLayerStatic
    body.collisionMask = CollisionMaskStatic

    eq._colliderNodes = {}

    for i, col in ipairs(tmpl.colliders) do
        local off = col.offset or { 0, 0, 0 }
        local localPosX = off[1] / parentScaleX
        local localPosY = (off[2] - h / 2) / parentScaleY
        local localPosZ = off[3] / parentScaleZ

        -- 真实物理碰撞体
        local shape = eq.node:CreateComponent("CollisionShape")
        if col.shape == "box" then
            shape:SetBox(
                Vector3(col.size[1] / parentScaleX, col.size[2] / parentScaleY, col.size[3] / parentScaleZ),
                Vector3(localPosX, localPosY, localPosZ)
            )
        elseif col.shape == "cylinder" then
            shape:SetCylinder(
                col.size[1] / parentScaleX,
                col.size[2] / parentScaleY,
                Vector3(localPosX, localPosY, localPosZ)
            )
        elseif col.shape == "sphere" then
            shape:SetSphere(
                col.size[1] / parentScaleX,
                Vector3(localPosX, localPosY, localPosZ)
            )
        end

        -- 红色半透明可视化
        local colNode = eq.node:CreateChild("Collider_" .. i)
        colNode.position = Vector3(localPosX, localPosY, localPosZ)

        local colliderMat = Helpers.makeLowpolyMatAlpha(0.9, 0.15, 0.1, 0.35, 0.0, 0.8)
        local vizModel = colNode:CreateComponent("StaticModel")

        if col.shape == "box" then
            colNode.scale = Vector3(col.size[1] / parentScaleX, col.size[2] / parentScaleY, col.size[3] / parentScaleZ)
            vizModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        elseif col.shape == "cylinder" then
            colNode.scale = Vector3(col.size[1] / parentScaleX, col.size[2] / parentScaleY, col.size[1] / parentScaleZ)
            vizModel:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
        elseif col.shape == "sphere" then
            colNode.scale = Vector3(col.size[1] / parentScaleX, col.size[1] / parentScaleY, col.size[1] / parentScaleZ)
            vizModel:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
        end

        vizModel:SetMaterial(colliderMat)
        vizModel.castShadows = false
        colNode:SetEnabledRecursive(false)

        eq._colliderNodes[i] = colNode
    end
    return true
end

-- ============================================================================
-- 设备 3D 节点创建
-- ============================================================================

--- 多小格设备中心 → 世界 XZ
local function equipCenterWorld(gx, gz, gwf, gdf)
    local W = Config.Room.WIDTH
    local D = Config.Room.DEPTH
    local x = -W / 2 + gx * ESTEP + (gwf * ESTEP) / 2
    local z = -D / 2 + gz * ESTEP + (gdf * ESTEP) / 2
    return x, z
end

--- 为设备创建完整 3D 节点（主体 + 装饰 + 状态灯 + 灯光 + 碰撞体）
---@param eq table Equipment 实例
---@param roomBaseNode Node
function M.createEquipNode(eq, roomBaseNode)
    local tmpl = EquipmentDB.get(eq.templateId)
    if not tmpl or not tmpl.visual then return end

    local vis = tmpl.visual
    local cx, cz = equipCenterWorld(eq.gridX, eq.gridZ, eq.gridW, eq.gridD)
    local h = vis.height or 1.0
    local depthRatio = tmpl.visualDepthRatio or 1.0
    local gap = (tmpl.visualDepthRatio) and 1.0 or 0.9
    local tgw = tmpl.gridW or 1
    local tgd = tmpl.gridD or 1

    -- 创建设备父节点
    local node = roomBaseNode:CreateChild("Equip_" .. eq.id)
    node.position = Vector3(cx, h / 2, cz)
    node.scale = Vector3(tgw * ESTEP * gap, h, tgd * ESTEP * gap * depthRatio)
    if eq.rotation and eq.rotation ~= 0 then
        node.rotation = Quaternion(eq.rotation, Vector3.UP)
    end

    -- 主体材质
    local mat = Helpers.makeLowpolyMat(
        vis.color[1], vis.color[2], vis.color[3],
        vis.metallic or 0.5, vis.roughness or 0.5
    )

    if tmpl.visualShape == "L" then
        -- L 形墙：两臂组合
        local armThick = 0.25 * 0.5
        local armCenter = -0.375
        local armLeft = armCenter - armThick / 2
        local armRight = armCenter + armThick / 2

        local armXLen = 0.5 - armRight
        local armXCenter = armRight + armXLen / 2
        local arm1 = node:CreateChild("ArmX")
        arm1.position = Vector3(armXCenter, 0, armCenter)
        arm1.scale = Vector3(armXLen, 1.0, armThick)
        local arm1Model = arm1:CreateComponent("StaticModel")
        arm1Model:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        arm1Model:SetMaterial(mat)
        arm1Model.castShadows = true

        local armZLen = 0.5 - armLeft
        local armZCenter = armLeft + armZLen / 2
        local arm2 = node:CreateChild("ArmZ")
        arm2.position = Vector3(armCenter, 0, armZCenter)
        arm2.scale = Vector3(armThick, 1.0, armZLen)
        local arm2Model = arm2:CreateComponent("StaticModel")
        arm2Model:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        arm2Model:SetMaterial(mat)
        arm2Model.castShadows = true

    elseif tmpl.visualShape == "T" then
        -- T 形墙：横臂7格(沿X全宽) + 竖干1格(x=3)×3格(z=1~3)
        -- 墙壁统一厚度 0.125m（与直墙、直角墙一致）
        -- 横臂居中于第一行单元格中心（与 L 形墙 armCenter=-0.375 一致）
        local parentW = tgw * ESTEP * gap                   -- 1.75
        local parentD = tgd * ESTEP * gap * depthRatio      -- 1.0
        local wallThick = 0.125
        local normThickZ = wallThick / parentD              -- 0.125
        local normThickX = wallThick / parentW              -- ~0.0714

        -- 横臂：居中于第一行单元格中心 -0.375（与 L 形墙对齐）
        local barCenter = -0.375
        local barInner = barCenter + normThickZ / 2         -- -0.3125

        local hBar = node:CreateChild("HBar")
        hBar.position = Vector3(0, 0, barCenter)
        hBar.scale = Vector3(1.0, 1.0, normThickZ)
        local hBarModel = hBar:CreateComponent("StaticModel")
        hBarModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        hBarModel:SetMaterial(mat)
        hBarModel.castShadows = true

        -- 竖干：从横臂内边到包围盒远端
        local stemLen = 0.5 - barInner                      -- 0.8125
        local stemCenter = barInner + stemLen / 2            -- 0.09375
        local vBar = node:CreateChild("VBar")
        vBar.position = Vector3(0, 0, stemCenter)
        vBar.scale = Vector3(normThickX, 1.0, stemLen)
        local vBarModel = vBar:CreateComponent("StaticModel")
        vBarModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        vBarModel:SetMaterial(mat)
        vBarModel.castShadows = true

    elseif tmpl.visualShape == "cross" then
        -- 十字形墙：横臂 + 竖臂在中心交叉
        -- 墙壁统一厚度 0.125m（与直墙、直角墙一致）
        local parentW = tgw * ESTEP * gap                   -- 1.75
        local parentD = tgd * ESTEP * gap * depthRatio      -- 1.75
        local wallThick = 0.125
        local normThickX = wallThick / parentW              -- ~0.0714
        local normThickZ = wallThick / parentD              -- ~0.0714

        -- 横臂：x 方向全宽，z 方向居中
        local hBar = node:CreateChild("HBar")
        hBar.position = Vector3(0, 0, 0)
        hBar.scale = Vector3(1.0, 1.0, normThickZ)
        local hBarModel = hBar:CreateComponent("StaticModel")
        hBarModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        hBarModel:SetMaterial(mat)
        hBarModel.castShadows = true

        -- 竖臂：z 方向全高，x 方向居中
        local vBar = node:CreateChild("VBar")
        vBar.position = Vector3(0, 0, 0)
        vBar.scale = Vector3(normThickX, 1.0, 1.0)
        local vBarModel = vBar:CreateComponent("StaticModel")
        vBarModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        vBarModel:SetMaterial(mat)
        vBarModel.castShadows = true

    else
        local model = node:CreateComponent("StaticModel")
        model:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        model:SetMaterial(mat)
        model.castShadows = true
    end

    -- 类别装饰
    local cat = eq.category
    local isBuilding = (cat == EquipmentDB.Category.BUILDING)

    if cat == EquipmentDB.Category.GENERATOR then
        local pipe = node:CreateChild("Pipe")
        pipe.position = Vector3(0.25, 0.45, 0)
        pipe.scale = Vector3(0.15 / (tgw * ESTEP * gap), 0.3 / h, 0.15 / (tgd * ESTEP * gap))
        local pipeModel = pipe:CreateComponent("StaticModel")
        pipeModel:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
        pipeModel:SetMaterial(Helpers.makeLowpolyMat(0.35, 0.35, 0.38, 0.8, 0.3))
        pipeModel.castShadows = true

    elseif cat == EquipmentDB.Category.COOLING then
        local fan = node:CreateChild("Fan")
        fan.position = Vector3(0, 0.4, 0)
        fan.scale = Vector3(0.5 / (tgw * ESTEP * gap), 0.1 / h, 0.5 / (tgd * ESTEP * gap))
        local fanModel = fan:CreateComponent("StaticModel")
        fanModel:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
        fanModel:SetMaterial(Helpers.makeLowpolyMat(0.7, 0.72, 0.75, 0.6, 0.35))
        fanModel.castShadows = false

    elseif cat == EquipmentDB.Category.SERVER then
        for i = 1, 3 do
            local led = node:CreateChild("LED" .. i)
            local lx = -0.2 + (i - 1) * 0.2
            led.position = Vector3(lx, 0.2, -0.51)
            led.scale = Vector3(0.06 / (tgw * ESTEP * gap), 0.04 / h, 0.01 / (tgd * ESTEP * gap))
            local ledModel = led:CreateComponent("StaticModel")
            ledModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
            ledModel:SetMaterial(Helpers.makeLowpolyMat(0.1, 0.9, 0.2, 0.0, 0.3))
            ledModel.castShadows = false
        end
    end

    -- 状态指示灯（建筑类不需要）
    if not isBuilding then
        local statusLed = node:CreateChild("StatusLED")
        statusLed.position = Vector3(-0.35, 0.45, -0.51)
        statusLed.scale = Vector3(0.05 / (tgw * ESTEP * gap), 0.05 / h, 0.01 / (tgd * ESTEP * gap))
        local statusModel = statusLed:CreateComponent("StaticModel")
        statusModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        statusModel:SetMaterial(Helpers.makeLowpolyMat(0.8, 0.15, 0.1, 0.0, 0.3))
        statusModel.castShadows = false
        eq._statusLedModel = statusModel
    end

    eq.node = node

    -- 灯光子节点
    if tmpl.isLight and tmpl.lightConfig then
        local lc = tmpl.lightConfig
        local lightChild = node:CreateChild("LightSource")
        local off = lc.offset or { 0, 0, 0 }
        lightChild.position = Vector3(
            off[1] / (tgw * ESTEP * gap),
            off[2] / h,
            off[3] / (tgd * ESTEP * gap)
        )
        local light = lightChild:CreateComponent("Light")
        light.lightType = lc.lightType or LIGHT_POINT
        light.color = Color(lc.color[1], lc.color[2], lc.color[3])
        light.brightness = lc.brightness or 100
        light.range = lc.range or 8.0
        light.castShadows = lc.castShadows or false
        eq._lightComponent = light
        eq._lightNode = lightChild
    end

    -- 碰撞体
    local hasCustomColliders = M.createColliderNodes(eq, roomBaseNode)
    if not hasCustomColliders then
        Helpers.addStaticBoxCollider(node)
    end
end

--- 更新设备状态指示灯颜色
function M.updateStatusLed(eq)
    if not eq._statusLedModel then return end
    if eq.enabled then
        eq._statusLedModel:SetMaterial(Helpers.makeLowpolyMat(0.1, 0.9, 0.2, 0.0, 0.3))
    else
        eq._statusLedModel:SetMaterial(Helpers.makeLowpolyMat(0.8, 0.15, 0.1, 0.0, 0.3))
    end
end

return M
