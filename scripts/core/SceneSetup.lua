-- ============================================================================
-- SceneSetup.lua — 场景创建（灯光、天空、室内灯）
-- ============================================================================

local SceneSetup = {}

--- 创建场景并返回 scene 和 roomBaseNode
---@return Scene, Node
function SceneSetup.create()
    local scene = Scene()
    scene:CreateComponent("Octree")
    scene:CreateComponent("DebugRenderer")

    -- 物理世界（重力 -9.81 m/s²）
    local physWorld = scene:CreateComponent("PhysicsWorld")
    physWorld.gravity = Vector3(0, -9.81, 0)

    -- 白天光照（太阳光）
    local lightGroupFile = cache:GetResource("XMLFile", "LightGroup/Daytime.xml")
    local lightGroup = scene:CreateChild("LightGroup")
    lightGroup:LoadXML(lightGroupFile:GetRoot())

    -- 房间根节点（整个房间随攀升一起移动）
    local roomBaseNode = scene:CreateChild("RoomBase")
    roomBaseNode.position = Vector3(0, 0, 0)

    -- 天空色（浅蓝渐变）
    renderer.defaultZone.fogColor = Color(0.55, 0.75, 0.95, 1.0)

    return scene, roomBaseNode
end

return SceneSetup
