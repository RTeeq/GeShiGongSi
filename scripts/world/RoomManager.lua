-- ============================================================================
-- RoomManager.lua — 环境管理（地球球体、云层、大气层、太空）
-- 用一个巨大球体模拟地球，飞高后可以看到地球弧度
-- 高度参考真实地球大气层分层：
--   0-2000m    低空（蓝天白云、地表可见）
--   2000-6000m 中空（穿越云海，云层在脚下）
--   6000-12000m 高空（深蓝天空，稀薄云层，地球弧度可见）
--   12000-40000m 平流层（天空变暗，地球全貌逐渐可见）
--   40000-100000m 中间层（近黑色天空，星星出现）
--   100000m+   太空（纯黑背景，星空，地球成为远处的球）
-- ============================================================================

local Config = require("config.GameConfig")
local Helpers = require("utils.Helpers")

---@class RoomManager
local RoomManager = {}
RoomManager.__index = RoomManager

-- 大气层高度常量（米）
local ALT_LOW       = 2000     -- 低空上界
local ALT_CLOUD_SEA = 4000     -- 云海中心
local ALT_MID       = 6000     -- 中空上界
local ALT_HIGH      = 12000    -- 高空上界
local ALT_STRATO    = 40000    -- 平流层上界
local ALT_MESO      = 100000   -- 中间层上界（卡门线）
local ALT_SPACE     = 150000   -- 完全进入太空

-- 地球参数
local EARTH_RADIUS  = 6000     -- 地球半径（米），视觉比例
local EARTH_CENTER_Y = -EARTH_RADIUS  -- 球心 Y 坐标（玩家起始在球面顶部 Y=0）

---@param scene Scene
---@return RoomManager
function RoomManager.new(scene)
    local self = setmetatable({}, RoomManager)
    self.scene = scene
    self.currentAltitude = Config.Ascent.INITIAL_ALTITUDE
    self.ascentSpeed = Config.Ascent.INITIAL_SPEED
    self.earthNode = nil
    self.cloudNodes = {}
    self.starNodes = {}
    self.cameraNode = nil  -- 外部注入
    return self
end

--- 注入相机节点
function RoomManager:setCameraNode(camNode)
    self.cameraNode = camNode
end

--- 创建地球、云层、星空
function RoomManager:createEnvironment()
    -- 地球球体
    self.earthNode = self.scene:CreateChild("Earth")
    -- Sphere 模型直径 1.0（半径 0.5），缩放到 EARTH_RADIUS*2 使其半径 = EARTH_RADIUS
    local earthDiameter = EARTH_RADIUS * 2
    self.earthNode.scale = Vector3(earthDiameter, earthDiameter, earthDiameter)
    self.earthNode.position = Vector3(0, EARTH_CENTER_Y, 0)
    local earthModel = self.earthNode:CreateComponent("StaticModel")
    earthModel:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    -- 海洋蓝色地球
    earthModel:SetMaterial(Helpers.makeLowpolyMat(0.05, 0.28, 0.58, 0.3, 0.25))
    earthModel.castShadows = false

    -- 大气光圈（略大于地球的半透明球）
    self.atmosNode = self.scene:CreateChild("Atmosphere")
    local atmosDiameter = earthDiameter * 1.02  -- 比地球大 2%
    self.atmosNode.scale = Vector3(atmosDiameter, atmosDiameter, atmosDiameter)
    self.atmosNode.position = Vector3(0, EARTH_CENTER_Y, 0)
    local atmosModel = self.atmosNode:CreateComponent("StaticModel")
    atmosModel:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    atmosModel:SetMaterial(Helpers.makeLowpolyMatAlpha(0.5, 0.7, 1.0, 0.15, 0.0, 1.0))
    atmosModel.castShadows = false
    self.atmosNode:SetEnabled(false)  -- 低空不显示，高空才显示

    -- 低空云层（白色蓬松，0-2000m 范围）
    self:createCloudLayer("LowCloud", 40, -50, 80, 200, {0.95, 0.96, 1.0}, {0.5, 0.8})

    -- 云海层（密集云层，2000-6000m）
    self:createCloudLayer("CloudSea", 60, ALT_LOW, ALT_MID - ALT_LOW, 300, {0.98, 0.98, 1.0}, {0.6, 0.9})

    -- 高空卷云（稀薄，6000-12000m）
    self:createCloudLayer("HighCloud", 15, ALT_MID, ALT_HIGH - ALT_MID, 400, {0.85, 0.88, 0.95}, {0.2, 0.4})

    -- 星空粒子（太空环境，40000m+）
    self:createStars(200)
end

--- 创建一层云
function RoomManager:createCloudLayer(prefix, count, baseAlt, altRange, spread, color, alphaRange)
    for i = 1, count do
        local cloudNode = self.scene:CreateChild(prefix .. "_" .. i)
        local cx = math.random() * spread * 2 - spread
        local cy = baseAlt + math.random() * altRange
        local cz = math.random() * spread * 2 - spread
        cloudNode.position = Vector3(cx, cy, cz)

        local sw = 8 + math.random() * 25
        local sd = 5 + math.random() * 15
        local sh = 1 + math.random() * 3
        cloudNode.scale = Vector3(sw, sh, sd)

        local cloudModel = cloudNode:CreateComponent("StaticModel")
        cloudModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        local a = alphaRange[1] + math.random() * (alphaRange[2] - alphaRange[1])
        cloudModel:SetMaterial(Helpers.makeLowpolyMatAlpha(color[1], color[2], color[3], a, 0.0, 1.0))
        cloudModel.castShadows = false

        table.insert(self.cloudNodes, {
            node = cloudNode,
            baseAlt = cy,
            spread = spread,
            prefix = prefix,
        })
    end
end

--- 创建星空（远距离小方块）
function RoomManager:createStars(count)
    for i = 1, count do
        local starNode = self.scene:CreateChild("Star_" .. i)
        -- 星星分布在球壳上，距离角色很远
        local dist = 800 + math.random() * 400
        local theta = math.random() * math.pi * 2
        local phi = math.random() * math.pi
        local sx = dist * math.sin(phi) * math.cos(theta)
        local sy = dist * math.cos(phi)
        local sz = dist * math.sin(phi) * math.sin(theta)
        starNode.position = Vector3(sx, sy, sz)

        local starSize = 0.3 + math.random() * 0.8
        starNode.scale = Vector3(starSize, starSize, starSize)

        local starModel = starNode:CreateComponent("StaticModel")
        starModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        -- 白色/淡黄色星星，无光照发光效果
        local brightness = 0.7 + math.random() * 0.3
        local tint = math.random()
        local sr, sg, sb
        if tint < 0.6 then
            sr, sg, sb = brightness, brightness, brightness  -- 白色
        elseif tint < 0.8 then
            sr, sg, sb = brightness, brightness * 0.9, brightness * 0.7  -- 淡黄
        else
            sr, sg, sb = brightness * 0.7, brightness * 0.8, brightness  -- 淡蓝
        end
        starModel:SetMaterial(Helpers.makeLowpolyMat(sr, sg, sb, 0.0, 1.0))
        starModel.castShadows = false

        starNode:SetEnabled(false)  -- 默认隐藏，高空才显示

        table.insert(self.starNodes, {
            node = starNode,
            relPos = Vector3(sx, sy, sz),  -- 相对偏移
        })
    end
end

--- 每帧更新攀升和环境
--- @param dt number
--- @param altitudeBonus number|nil  算力带来的额外攀升加成 (m/s)
function RoomManager:update(dt, altitudeBonus)
    -- 基础攀升速度（随高度加速）
    local baseSpeed = Config.Ascent.INITIAL_SPEED
    if self.currentAltitude > Config.Ascent.ACCELERATION_THRESHOLD then
        baseSpeed = Config.Ascent.INITIAL_SPEED +
            (self.currentAltitude - Config.Ascent.ACCELERATION_THRESHOLD) * Config.Ascent.ACCELERATION_RATE
    end

    -- 叠加算力加成
    self.ascentSpeed = math.min(baseSpeed + (altitudeBonus or 0), Config.Ascent.MAX_SPEED)
    self.currentAltitude = self.currentAltitude + self.ascentSpeed * dt

    local alt = self.currentAltitude

    -- 地球球体：随攀升往下移（视觉上角色在上升）
    if self.earthNode then
        self.earthNode.position = Vector3(0, EARTH_CENTER_Y - alt, 0)
        -- 远离地球后隐藏（太远了渲染无意义）
        self.earthNode:SetEnabled(alt < ALT_SPACE)
    end

    -- 大气光圈：高空时显示
    if self.atmosNode then
        self.atmosNode.position = Vector3(0, EARTH_CENTER_Y - alt, 0)
        -- 高空（能看到弧度时）才显示大气光圈
        local showAtmos = alt > ALT_HIGH * 0.5 and alt < ALT_SPACE
        self.atmosNode:SetEnabled(showAtmos)
        -- 随高度调整大气透明度（越高越明显）—— 复用缓存材质，仅更新颜色参数
        if showAtmos then
            local atmosT = math.min(1.0, (alt - ALT_HIGH * 0.5) / ALT_STRATO)
            local atmosAlpha = 0.08 + atmosT * 0.15  -- 0.08 → 0.23
            if not self._atmosMat then
                self._atmosMat = Helpers.makeLowpolyMatAlpha(0.4, 0.65, 1.0, atmosAlpha, 0.0, 1.0)
                local atmosModel = self.atmosNode:GetComponent("StaticModel")
                if atmosModel then
                    atmosModel:SetMaterial(self._atmosMat)
                end
            else
                self._atmosMat:SetShaderParameter("MatDiffColor", Variant(Color(0.4, 0.65, 1.0, atmosAlpha)))
            end
        end
    end

    -- 云层：随攀升往下移（视觉上角色在上升）
    for _, cloud in ipairs(self.cloudNodes) do
        local node = cloud.node
        local relativeY = cloud.baseAlt - alt
        local pos = node.position
        pos.y = relativeY
        node.position = pos

        -- 云层可见范围：相对高度 -200 到 +800 之间
        local visible = relativeY > -200 and relativeY < 800
        if node.enabled ~= visible then
            node:SetEnabled(visible)
        end
    end

    -- 星空：高空后渐显，跟随角色位置
    local starVisible = alt > ALT_STRATO * 0.7
    for _, star in ipairs(self.starNodes) do
        if starVisible then
            star.node:SetEnabled(true)
            star.node.position = Vector3(star.relPos.x, star.relPos.y, star.relPos.z)
        else
            if star.node.enabled then
                star.node:SetEnabled(false)
            end
        end
    end

    -- 天空/雾色：分层渐变
    self:updateSkyColor(alt)

    -- 太阳光亮度：高空后减弱
    self:updateSunBrightness(alt)
end

--- 根据高度更新天空颜色（雾色）
function RoomManager:updateSkyColor(alt)
    local r, g, b

    if alt < ALT_LOW then
        -- 低空：明亮蓝天
        r, g, b = 0.53, 0.73, 0.95
    elseif alt < ALT_CLOUD_SEA then
        -- 穿越云层：偏白雾蒙蒙
        local t = (alt - ALT_LOW) / (ALT_CLOUD_SEA - ALT_LOW)
        r = 0.53 + t * 0.35   -- → 0.88
        g = 0.73 + t * 0.20   -- → 0.93
        b = 0.95 + t * 0.03   -- → 0.98
    elseif alt < ALT_MID then
        -- 云海之上：回归深蓝
        local t = (alt - ALT_CLOUD_SEA) / (ALT_MID - ALT_CLOUD_SEA)
        r = 0.88 - t * 0.53   -- → 0.35
        g = 0.93 - t * 0.43   -- → 0.50
        b = 0.98 - t * 0.08   -- → 0.90
    elseif alt < ALT_HIGH then
        -- 高空：深蓝天空
        local t = (alt - ALT_MID) / (ALT_HIGH - ALT_MID)
        r = 0.35 - t * 0.20   -- → 0.15
        g = 0.50 - t * 0.25   -- → 0.25
        b = 0.90 - t * 0.20   -- → 0.70
    elseif alt < ALT_STRATO then
        -- 平流层：天空变暗
        local t = (alt - ALT_HIGH) / (ALT_STRATO - ALT_HIGH)
        r = 0.15 - t * 0.12   -- → 0.03
        g = 0.25 - t * 0.20   -- → 0.05
        b = 0.70 - t * 0.50   -- → 0.20
    elseif alt < ALT_MESO then
        -- 中间层：接近黑色
        local t = (alt - ALT_STRATO) / (ALT_MESO - ALT_STRATO)
        r = 0.03 - t * 0.02   -- → 0.01
        g = 0.05 - t * 0.04   -- → 0.01
        b = 0.20 - t * 0.15   -- → 0.05
    else
        -- 太空：纯黑
        r, g, b = 0.01, 0.01, 0.02
    end

    renderer.defaultZone.fogColor = Color(r, g, b, 1.0)
end

--- 根据高度调整太阳光亮度
function RoomManager:updateSunBrightness(alt)
    -- 找到 LightGroup 节点下的方向光
    local lightGroup = self.scene:GetChild("LightGroup", false)
    if not lightGroup then return end

    -- 缓存查找结果
    if not self._sunLight then
        self._sunLight = self:findDirectionalLight(lightGroup)
    end
    if not self._sunLight then return end

    -- 太空中光源方向不变但稍微减弱，模拟失去大气散射
    if alt < ALT_HIGH then
        self._sunLight.brightness = 1.0
    elseif alt < ALT_STRATO then
        local t = (alt - ALT_HIGH) / (ALT_STRATO - ALT_HIGH)
        self._sunLight.brightness = 1.0 - t * 0.3  -- → 0.7
    elseif alt < ALT_MESO then
        local t = (alt - ALT_STRATO) / (ALT_MESO - ALT_STRATO)
        self._sunLight.brightness = 0.7 - t * 0.2  -- → 0.5
    else
        self._sunLight.brightness = 0.5
    end
end

--- 递归查找方向光组件
function RoomManager:findDirectionalLight(node)
    local light = node:GetComponent("Light")
    if light and light.lightType == LIGHT_DIRECTIONAL then
        return light
    end
    local n = node:GetNumChildren(false)
    for i = 0, n - 1 do
        local found = self:findDirectionalLight(node:GetChild(i))
        if found then return found end
    end
    return nil
end

return RoomManager
