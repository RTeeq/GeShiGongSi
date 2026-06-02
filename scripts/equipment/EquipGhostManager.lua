-- ============================================================================
-- equipment/EquipGhostManager.lua — 设备幽灵预览管理
-- 从 EquipmentManager.lua 拆分: 创建/更新/删除 Ghost 节点
-- ============================================================================

local EquipmentDB = require("equipment.EquipmentDB")
local Config      = require("config.GameConfig")
local Helpers     = require("utils.Helpers")

local M = {}

local GRID  = Config.Room.GRID_SIZE
local ESTEP = GRID / 4
local W     = Config.Room.WIDTH
local D     = Config.Room.DEPTH

--- 多小格设备中心 → 世界 XZ
local function equipCenterWorld(gx, gz, gwf, gdf)
    local x = -W / 2 + gx * ESTEP + (gwf * ESTEP) / 2
    local z = -D / 2 + gz * ESTEP + (gdf * ESTEP) / 2
    return x, z
end

--- 创建半透明幽灵预览节点
---@param templateId string
---@param roomBaseNode Node
---@return Node|nil
function M.createGhost(templateId, roomBaseNode)
    local tmpl = EquipmentDB.get(templateId)
    if not tmpl or not tmpl.visual then return nil end
    local vis = tmpl.visual
    local gw = tmpl.gridW or 1
    local gd = tmpl.gridD or 1
    local h = vis.height or 1.0
    local depthRatio = tmpl.visualDepthRatio or 1.0
    local gap = (tmpl.visualDepthRatio) and 1.0 or 0.9

    local node = roomBaseNode:CreateChild("Ghost_" .. templateId)
    node.scale = Vector3(gw * ESTEP * gap, h, gd * ESTEP * gap * depthRatio)

    local buildCfg = Config.Build
    local mat = Helpers.makeLowpolyMatAlpha(
        buildCfg.GHOST_VALID_COLOR[1], buildCfg.GHOST_VALID_COLOR[2], buildCfg.GHOST_VALID_COLOR[3],
        buildCfg.GHOST_ALPHA, 0.0, 0.8
    )

    if tmpl.visualShape == "L" then
        local armThick = 0.25 * 0.5
        local armCenter = -0.375
        local armRight = armCenter + armThick / 2

        local armXLen = 0.5 - armRight
        local armXCenter = armRight + armXLen / 2
        local arm1 = node:CreateChild("GhostArmX")
        arm1.position = Vector3(armXCenter, 0, armCenter)
        arm1.scale = Vector3(armXLen, 1.0, armThick)
        local m1 = arm1:CreateComponent("StaticModel")
        m1:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        m1:SetMaterial(mat)
        m1.castShadows = false

        local armLeft = armCenter - armThick / 2
        local armZLen = 0.5 - armLeft
        local armZCenter = armLeft + armZLen / 2
        local arm2 = node:CreateChild("GhostArmZ")
        arm2.position = Vector3(armCenter, 0, armZCenter)
        arm2.scale = Vector3(armThick, 1.0, armZLen)
        local m2 = arm2:CreateComponent("StaticModel")
        m2:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        m2:SetMaterial(mat)
        m2.castShadows = false

    elseif tmpl.visualShape == "T" then
        -- T 形预览：横臂 + 竖干，厚度 0.125m，横臂居中于第一行单元格中心
        local parentW = gw * ESTEP * gap
        local parentD = gd * ESTEP * gap * depthRatio
        local wallThick = 0.125
        local normThickZ = wallThick / parentD
        local normThickX = wallThick / parentW

        local barCenter = -0.375
        local barInner = barCenter + normThickZ / 2

        local hBar = node:CreateChild("GhostHBar")
        hBar.position = Vector3(0, 0, barCenter)
        hBar.scale = Vector3(1.0, 1.0, normThickZ)
        local m1 = hBar:CreateComponent("StaticModel")
        m1:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        m1:SetMaterial(mat)
        m1.castShadows = false

        local stemLen = 0.5 - barInner
        local stemCenter = barInner + stemLen / 2
        local vBar = node:CreateChild("GhostVBar")
        vBar.position = Vector3(0, 0, stemCenter)
        vBar.scale = Vector3(normThickX, 1.0, stemLen)
        local m2 = vBar:CreateComponent("StaticModel")
        m2:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        m2:SetMaterial(mat)
        m2.castShadows = false

    elseif tmpl.visualShape == "cross" then
        -- 十字形预览：横臂 + 竖臂，厚度 0.125m
        local parentW = gw * ESTEP * gap
        local parentD = gd * ESTEP * gap * depthRatio
        local wallThick = 0.125
        local normThickX = wallThick / parentW
        local normThickZ = wallThick / parentD

        local hBar = node:CreateChild("GhostHBar")
        hBar.position = Vector3(0, 0, 0)
        hBar.scale = Vector3(1.0, 1.0, normThickZ)
        local m1 = hBar:CreateComponent("StaticModel")
        m1:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        m1:SetMaterial(mat)
        m1.castShadows = false

        local vBar = node:CreateChild("GhostVBar")
        vBar.position = Vector3(0, 0, 0)
        vBar.scale = Vector3(normThickX, 1.0, 1.0)
        local m2 = vBar:CreateComponent("StaticModel")
        m2:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        m2:SetMaterial(mat)
        m2.castShadows = false

    else
        local model = node:CreateComponent("StaticModel")
        model:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        model:SetMaterial(mat)
        model.castShadows = false
    end

    node:SetEnabledRecursive(false)
    return node
end

--- 更新幽灵预览位置和颜色
---@param ghostNode Node
---@param templateId string
---@param gx number
---@param gz number
---@param valid boolean
---@param rotation number|nil
function M.updateGhost(ghostNode, templateId, gx, gz, valid, rotation)
    if not ghostNode then return end
    local tmpl = EquipmentDB.get(templateId)
    if not tmpl then return end
    local gw = tmpl.gridW or 1
    local gd = tmpl.gridD or 1
    local h = (tmpl.visual and tmpl.visual.height) or 1.0
    local depthRatio = tmpl.visualDepthRatio or 1.0
    local gap = (tmpl.visualDepthRatio) and 1.0 or 0.9

    rotation = rotation or 0
    local rotated = (rotation == 90 or rotation == 270)
    local pgw, pgd = gw, gd
    if rotated then pgw, pgd = pgd, pgw end

    local cx, cz = equipCenterWorld(gx, gz, pgw, pgd)
    ghostNode.position = Vector3(cx, h / 2, cz)
    ghostNode.scale = Vector3(gw * ESTEP * gap, h, gd * ESTEP * gap * depthRatio)
    ghostNode.rotation = Quaternion(rotation, Vector3.UP)
    ghostNode:SetEnabledRecursive(true)

    local buildCfg = Config.Build
    local c = valid and buildCfg.GHOST_VALID_COLOR or buildCfg.GHOST_INVALID_COLOR
    local ghostMat = Helpers.makeLowpolyMatAlpha(c[1], c[2], c[3], buildCfg.GHOST_ALPHA, 0.0, 0.8)
    local model = ghostNode:GetComponent("StaticModel")
    if model then
        model:SetMaterial(ghostMat)
    end
    local nc = ghostNode:GetNumChildren(false)
    for i = 0, nc - 1 do
        local child = ghostNode:GetChild(i)
        local cm = child:GetComponent("StaticModel")
        if cm then cm:SetMaterial(ghostMat) end
    end
end

--- 删除幽灵节点
function M.removeGhost(ghostNode)
    if ghostNode then
        ghostNode:Remove()
    end
end

return M
