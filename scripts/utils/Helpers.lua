-- ============================================================================
-- Helpers.lua — 通用工具函数
-- ============================================================================

local Helpers = {}

-- 缓存 Technique 资源（仅加载一次，避免重复查找 + 可检测加载失败）
local _cachedTechPBR = nil
local _cachedTechPBRAlpha = nil
local _techCacheInited = false

--- 初始化/获取缓存的 Technique 资源
local function ensureTechCache()
    if _techCacheInited then return end
    _techCacheInited = true
    _cachedTechPBR = cache:GetResource("Technique", "Techniques/PBR/PBRNoTexture.xml")
    _cachedTechPBRAlpha = cache:GetResource("Technique", "Techniques/PBR/PBRNoTextureAlpha.xml")
    if not _cachedTechPBR then
        print("[Helpers] ERROR: PBRNoTexture.xml technique failed to load!")
    end
    if not _cachedTechPBRAlpha then
        print("[Helpers] ERROR: PBRNoTextureAlpha.xml technique failed to load!")
    end
end

--- 创建 Lowpoly 不透明 PBR 材质
---@param r number
---@param g number
---@param b number
---@param metallic number|nil
---@param roughness number|nil
---@return Material
function Helpers.makeLowpolyMat(r, g, b, metallic, roughness)
    ensureTechCache()
    local mat = Material:new()
    if _cachedTechPBR then
        mat:SetTechnique(0, _cachedTechPBR)
    else
        -- 紧急回退：尝试 NoTextureUnlit 避免 0-technique 崩溃
        local fallback = cache:GetResource("Technique", "Techniques/NoTextureUnlit.xml")
        if fallback then
            mat:SetTechnique(0, fallback)
            print("[Helpers] WARN: using Unlit fallback for opaque mat")
        else
            print("[Helpers] CRITICAL: no technique available, material may crash renderer!")
        end
    end
    mat:SetShaderParameter("MatDiffColor", Variant(Color(r, g, b, 1.0)))
    mat:SetShaderParameter("Metallic", Variant(metallic or 0.0))
    mat:SetShaderParameter("Roughness", Variant(roughness or 0.85))
    return mat
end

--- 创建 Lowpoly 半透明 PBR 材质
---@param r number
---@param g number
---@param b number
---@param a number
---@param metallic number|nil
---@param roughness number|nil
---@return Material
function Helpers.makeLowpolyMatAlpha(r, g, b, a, metallic, roughness)
    ensureTechCache()
    local mat = Material:new()
    if _cachedTechPBRAlpha then
        mat:SetTechnique(0, _cachedTechPBRAlpha)
    else
        -- 紧急回退：尝试不透明 PBR 避免 0-technique 崩溃
        local fallback = _cachedTechPBR or cache:GetResource("Technique", "Techniques/NoTextureUnlit.xml")
        if fallback then
            mat:SetTechnique(0, fallback)
            print("[Helpers] WARN: using fallback for alpha mat (transparency may not work)")
        else
            print("[Helpers] CRITICAL: no technique available, material may crash renderer!")
        end
    end
    mat:SetShaderParameter("MatDiffColor", Variant(Color(r, g, b, a)))
    mat:SetShaderParameter("Metallic", Variant(metallic or 0.0))
    mat:SetShaderParameter("Roughness", Variant(roughness or 0.85))
    return mat
end

--- 在指定父节点下创建方块
---@param parent Node
---@param name string
---@param pos Vector3
---@param scale Vector3
---@param mat Material
---@param castShadows boolean|nil
---@return Node
function Helpers.makeBox(parent, name, pos, scale, mat, castShadows)
    local node = parent:CreateChild(name)
    node.position = pos
    node.scale = scale
    local model = node:CreateComponent("StaticModel")
    model:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    model:SetMaterial(mat)
    model.castShadows = (castShadows ~= false)
    return node
end

--- 为已存在的 Box 节点添加静态物理碰撞体（mass=0，静态刚体）
--- 节点的 scale 定义了 Box 的尺寸，CollisionShape 使用 Vector3.ONE 让引擎根据 scale 自动计算
---@param node Node
function Helpers.addStaticBoxCollider(node)
    local body = node:CreateComponent("RigidBody")
    body.collisionLayer = CollisionLayerStatic
    body.collisionMask = CollisionMaskStatic
    local shape = node:CreateComponent("CollisionShape")
    shape:SetBox(Vector3.ONE)
end

--- 角度差归一化到 [-180, 180]
---@param diff number
---@return number
function Helpers.normalizeAngleDiff(diff)
    while diff > 180 do diff = diff - 360 end
    while diff < -180 do diff = diff + 360 end
    return diff
end

return Helpers
