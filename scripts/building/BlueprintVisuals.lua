-- ============================================================================
-- building/BlueprintVisuals.lua — 蓝图模式视觉效果
-- 从 BuildMode.lua 拆分: 网格创建/销毁、环境隐藏/恢复、灯光线球、背景色
-- ============================================================================

local Helpers = require("utils.Helpers")

local M = {}
M.__index = M

--- @param scene Scene
--- @param equipMgr table EquipmentManager
function M.new(scene, equipMgr)
    local self = setmetatable({}, M)
    self.scene = scene
    self.equipMgr = equipMgr

    self.hiddenEnvNodes = {}
    self.hiddenRoomHelpers = {}
    self.savedFogColor = nil
    self.customBlueprintBgColor = nil
    self.blueprintGridNode = nil

    -- 外部注入
    self.pigeonController = nil
    self.sceneItemRegistry = nil

    return self
end

--- 注入鸽子控制器
function M:setPigeonController(controller)
    self.pigeonController = controller
end

--- 注入场景物品注册表
function M:setSceneItemRegistry(registry)
    self.sceneItemRegistry = registry
end

-- ============================================================================
-- 进入/退出蓝图视觉
-- ============================================================================

--- 进入蓝图视觉：隐藏环境节点、替换背景色
function M:enter()
    self.hiddenEnvNodes = {}

    local n = self.scene:GetNumChildren(false)
    for i = 0, n - 1 do
        local child = self.scene:GetChild(i)
        local name = child.name or ""
        if name:find("^Cloud") or name:find("^LowCloud") or name:find("^HighCloud")
           or name:find("^Star_") or name == "Earth" or name == "Atmosphere" then
            if child.enabled then
                child:SetEnabled(false)
                table.insert(self.hiddenEnvNodes, child)
            end
        end
    end

    -- 隐藏 roomBase 下辅助网格节点
    local roomBase = self.equipMgr.roomBaseNode
    self.hiddenRoomHelpers = {}
    if roomBase then
        local helperNames = { "PlacementGrid", "ExpandFrame", "BuildGrid", "BuildAxis" }
        for _, hName in ipairs(helperNames) do
            local hNode = roomBase:GetChild(hName, false)
            if hNode and hNode.enabled then
                hNode:SetEnabled(false)
                table.insert(self.hiddenRoomHelpers, hNode)
            end
        end
    end

    -- 保存当前雾色，替换为深蓝蓝图底色
    self.savedFogColor = Color(
        renderer.defaultZone.fogColor.r,
        renderer.defaultZone.fogColor.g,
        renderer.defaultZone.fogColor.b,
        renderer.defaultZone.fogColor.a
    )
    if self.customBlueprintBgColor then
        local c = self.customBlueprintBgColor
        renderer.defaultZone.fogColor = Color(c[1], c[2], c[3], 1.0)
    else
        renderer.defaultZone.fogColor = Color(0.06, 0.08, 0.16, 1.0)
    end

    -- 冻结鸽子物理
    if self.pigeonController and not self.pigeonController:isDestroyed() then
        self.pigeonController:setBlueprintMode(true)
    end

    -- 创建蓝图网格
    self:createBlueprintGrid()

    print("[BlueprintVisuals] 蓝图视觉 ON")
end

--- 退出蓝图视觉：恢复环境节点和背景色
function M:exit()
    for _, node in ipairs(self.hiddenEnvNodes) do
        pcall(function() node:SetEnabled(true) end)
    end
    self.hiddenEnvNodes = {}

    if self.hiddenRoomHelpers then
        for _, hNode in ipairs(self.hiddenRoomHelpers) do
            pcall(function() hNode:SetEnabled(true) end)
        end
        self.hiddenRoomHelpers = {}
    end

    if self.savedFogColor then
        renderer.defaultZone.fogColor = self.savedFogColor
        self.savedFogColor = nil
    end

    if self.pigeonController and not self.pigeonController:isDestroyed() then
        self.pigeonController:setBlueprintMode(false)
    end

    self:destroyBlueprintGrid()

    print("[BlueprintVisuals] 蓝图视觉 OFF")
end

-- ============================================================================
-- 蓝图网格
-- ============================================================================

--- 创建蓝图网格（三级：0.25m/0.5m/1.0m）
function M:createBlueprintGrid()
    self:destroyBlueprintGrid()

    local halfSize = 20
    local step = 0.25
    local y = 0.005
    local lineH = 0.004
    local totalLen = halfSize * 2

    local gridMatFine = Helpers.makeLowpolyMatAlpha(1.0, 1.0, 1.0, 0.15, 0.0, 0.9)
    local gridMatMid  = Helpers.makeLowpolyMatAlpha(1.0, 1.0, 1.0, 0.30, 0.0, 0.9)
    local gridMatMain = Helpers.makeLowpolyMatAlpha(1.0, 1.0, 1.0, 0.50, 0.0, 0.9)
    local boxModel = cache:GetResource("Model", "Models/Box.mdl")

    self.blueprintGridNode = self.scene:CreateChild("BlueprintGrid")
    self.blueprintGridNode.position = Vector3(0, y, 0)

    local lineIdx = 0

    local function getLineStyle(coord)
        if math.abs(coord - math.floor(coord + 0.5)) < 0.01 then
            return 0.025, gridMatMain
        elseif math.abs(coord * 2 - math.floor(coord * 2 + 0.5)) < 0.01 then
            return 0.018, gridMatMid
        else
            return 0.012, gridMatFine
        end
    end

    for i = -halfSize / step, halfSize / step do
        local z = i * step
        local w, mat = getLineStyle(z)
        local line = self.blueprintGridNode:CreateChild("BGH" .. lineIdx)
        lineIdx = lineIdx + 1
        line.position = Vector3(0, 0, z)
        line.scale = Vector3(totalLen, lineH, w)
        local m = line:CreateComponent("StaticModel")
        m:SetModel(boxModel)
        m:SetMaterial(mat)
        m.castShadows = false
    end

    for i = -halfSize / step, halfSize / step do
        local x = i * step
        local w, mat = getLineStyle(x)
        local line = self.blueprintGridNode:CreateChild("BGV" .. lineIdx)
        lineIdx = lineIdx + 1
        line.position = Vector3(x, 0, 0)
        line.scale = Vector3(w, lineH, totalLen)
        local m = line:CreateComponent("StaticModel")
        m:SetModel(boxModel)
        m:SetMaterial(mat)
        m.castShadows = false
    end
end

--- 销毁蓝图网格
function M:destroyBlueprintGrid()
    if self.blueprintGridNode then
        self.blueprintGridNode:Remove()
        self.blueprintGridNode = nil
    end
end

-- ============================================================================
-- 背景色
-- ============================================================================

--- 设置蓝图背景色
---@param color table|nil  { r, g, b } 0-1，nil 恢复默认
function M:setBlueprintBgColor(color)
    if color then
        self.customBlueprintBgColor = { color[1], color[2], color[3] }
    else
        self.customBlueprintBgColor = nil
    end
    if self.savedFogColor then
        if self.customBlueprintBgColor then
            local c = self.customBlueprintBgColor
            renderer.defaultZone.fogColor = Color(c[1], c[2], c[3], 1.0)
        else
            renderer.defaultZone.fogColor = Color(0.06, 0.08, 0.16, 1.0)
        end
    end
end

-- ============================================================================
-- 灯光线球可视化
-- ============================================================================

--- 绘制所有灯光的线球（DebugRenderer 每帧自动清除，需每帧调用）
function M:drawLightSpheres()
    local dr = self.scene:GetComponent("DebugRenderer")
    if not dr then return end

    local lightColor = Color(1.0, 0.9, 0.3, 1.0)

    for eqId, eq in pairs(self.equipMgr.equipments) do
        local light = self.equipMgr:getLightComponent(eqId)
        if light and eq.node then
            local pos = eq.node:GetWorldPosition()
            local range = light.range
            dr:AddSphere(Sphere(pos, range), lightColor, false)
        end
    end

    if self.sceneItemRegistry and self.sceneItemRegistry.items then
        for _, item in ipairs(self.sceneItemRegistry.items) do
            if item.isLight and item.node then
                local node = item.node
                local light = node:GetComponent("Light")
                if not light then
                    local nc = node:GetNumChildren(false)
                    for i = 0, nc - 1 do
                        light = node:GetChild(i):GetComponent("Light")
                        if light then break end
                    end
                end
                if light then
                    local pos = light.node:GetWorldPosition()
                    local range = light.range
                    dr:AddSphere(Sphere(pos, range), lightColor, false)
                end
            end
        end
    end
end

return M
