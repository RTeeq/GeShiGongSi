-- ============================================================================
-- RoomBuilder.lua — 3D 房间生成（墙壁、地板、门、窗、家具）
-- 每组家具/结构体均使用父节点包裹，便于蓝图模式整体选中/移动
-- ============================================================================

local Config = require("config.GameConfig")
local Helpers = require("utils.Helpers")

local RoomBuilder = {}

--- 创建房间结构（地板、墙壁、窗户）
--- 返回 sceneItems 列表: { {node, name, category}, ... }
---@param roomBaseNode Node
---@return table[]
function RoomBuilder.createRoom(roomBaseNode)
    local W = Config.Room.WIDTH
    local D = Config.Room.DEPTH
    local H = Config.Room.HEIGHT
    local T = Config.Room.WALL_THICKNESS

    local items = {}

    -- 地板（含物理碰撞）
    local floorMat = Helpers.makeLowpolyMat(0.82, 0.68, 0.45, 0.0, 0.8)
    local floorNode = Helpers.makeBox(roomBaseNode, "Floor", Vector3(0, -0.05, 0), Vector3(W, 0.1, D), floorMat, false)
    Helpers.addStaticBoxCollider(floorNode)
    table.insert(items, { node = floorNode, name = "地板", category = "structure", canDelete = true })

    -- 墙壁材质
    local wallMat = Helpers.makeLowpolyMat(0.92, 0.88, 0.78, 0.0, 0.95)

    -- 后墙（含物理碰撞）
    local wallBack = Helpers.makeBox(roomBaseNode, "WallBack",
        Vector3(0, H / 2, D / 2 + T / 2),
        Vector3(W + T * 2, H, T), wallMat)
    Helpers.addStaticBoxCollider(wallBack)
    table.insert(items, { node = wallBack, name = "后墙", category = "structure", canDelete = true })

    -- 前墙边缘（含物理碰撞）
    local edgeMat = Helpers.makeLowpolyMat(0.75, 0.72, 0.65, 0.0, 0.9)
    local frontEdge = Helpers.makeBox(roomBaseNode, "FrontEdge",
        Vector3(0, 0.1, -(D / 2 + T / 2)),
        Vector3(W + T * 2, 0.2, T), edgeMat)
    Helpers.addStaticBoxCollider(frontEdge)
    table.insert(items, { node = frontEdge, name = "前墙边缘", category = "structure", canDelete = true })

    -- 左墙（含物理碰撞）
    local wallLeft = Helpers.makeBox(roomBaseNode, "WallLeft",
        Vector3(-(W / 2 + T / 2), H / 2, 0),
        Vector3(T, H, D), wallMat)
    Helpers.addStaticBoxCollider(wallLeft)
    table.insert(items, { node = wallLeft, name = "左墙", category = "structure", canDelete = true })

    -- 右墙（含物理碰撞）
    local wallRight = Helpers.makeBox(roomBaseNode, "WallRight",
        Vector3(W / 2 + T / 2, H / 2, 0),
        Vector3(T, H, D), wallMat)
    Helpers.addStaticBoxCollider(wallRight)
    table.insert(items, { node = wallRight, name = "右墙", category = "structure", canDelete = true })

    -- 窗户
    local windowMat = Helpers.makeLowpolyMatAlpha(0.6, 0.8, 0.95, 0.4, 0.0, 0.1)
    local windowNode = roomBaseNode:CreateChild("Window")
    windowNode.position = Vector3(-(W / 2 + T / 2 - 0.01), 2.5, 1.0)
    windowNode.scale = Vector3(0.05, 1.5, 2.0)
    local windowModel = windowNode:CreateComponent("StaticModel")
    windowModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    windowModel:SetMaterial(windowMat)
    windowModel.castShadows = false
    table.insert(items, { node = windowNode, name = "窗户", category = "structure", canDelete = true })

    return items
end

--- 创建家具（使用父节点包裹每组家具，便于整体操作）
--- 返回 sceneItems 列表: { {node, name, category}, ... }
---@param roomBaseNode Node
---@return table[]
function RoomBuilder.createFurniture(roomBaseNode)
    local H = Helpers
    local items = {}

    -- === 桌子 (中心: 3.0, 0, 2.0) ===
    local tableNode = roomBaseNode:CreateChild("Table")
    tableNode.position = Vector3(3.0, 0, 2.0)
    local tableLegMat = H.makeLowpolyMat(0.55, 0.35, 0.18, 0.0, 0.8)
    local tableTopMat = H.makeLowpolyMat(0.70, 0.50, 0.25, 0.0, 0.75)
    H.makeBox(tableNode, "TableTop", Vector3(0, 0.7, 0), Vector3(1.8, 0.08, 1.0), tableTopMat)
    H.makeBox(tableNode, "TableLeg1", Vector3(-0.7, 0.35, -0.4), Vector3(0.08, 0.7, 0.08), tableLegMat)
    H.makeBox(tableNode, "TableLeg2", Vector3(0.7, 0.35, -0.4), Vector3(0.08, 0.7, 0.08), tableLegMat)
    H.makeBox(tableNode, "TableLeg3", Vector3(-0.7, 0.35, 0.4), Vector3(0.08, 0.7, 0.08), tableLegMat)
    H.makeBox(tableNode, "TableLeg4", Vector3(0.7, 0.35, 0.4), Vector3(0.08, 0.7, 0.08), tableLegMat)
    table.insert(items, { node = tableNode, name = "桌子", category = "furniture" })

    -- === 书柜 (中心: -4.5, 0, 4.2) ===
    local shelfNode = roomBaseNode:CreateChild("Bookshelf")
    shelfNode.position = Vector3(-4.5, 0, 4.2)
    local shelfMat = H.makeLowpolyMat(0.40, 0.25, 0.12, 0.0, 0.85)
    local bookMat1 = H.makeLowpolyMat(0.8, 0.2, 0.15, 0.0, 0.9)
    local bookMat2 = H.makeLowpolyMat(0.15, 0.5, 0.7, 0.0, 0.9)
    local bookMat3 = H.makeLowpolyMat(0.7, 0.65, 0.1, 0.0, 0.9)
    H.makeBox(shelfNode, "ShelfFrame", Vector3(0, 1.2, 0), Vector3(2.0, 2.4, 0.5), shelfMat)
    H.makeBox(shelfNode, "Book1", Vector3(-0.5, 0.5, -0.05), Vector3(0.15, 0.4, 0.35), bookMat1)
    H.makeBox(shelfNode, "Book2", Vector3(-0.2, 0.5, -0.05), Vector3(0.12, 0.35, 0.35), bookMat2)
    H.makeBox(shelfNode, "Book3", Vector3(0.05, 0.5, -0.05), Vector3(0.15, 0.45, 0.35), bookMat3)
    H.makeBox(shelfNode, "Book4", Vector3(-0.5, 1.2, -0.05), Vector3(0.15, 0.35, 0.35), bookMat2)
    H.makeBox(shelfNode, "Book5", Vector3(-0.2, 1.2, -0.05), Vector3(0.12, 0.4, 0.35), bookMat1)
    table.insert(items, { node = shelfNode, name = "书柜", category = "furniture" })

    -- === 沙发 (中心: -3.0, 0, -3.0) ===
    local sofaNode = roomBaseNode:CreateChild("Sofa")
    sofaNode.position = Vector3(-3.0, 0, -3.0)
    local sofaMat = H.makeLowpolyMat(0.85, 0.35, 0.15, 0.0, 0.9)
    local sofaCushionMat = H.makeLowpolyMat(0.9, 0.45, 0.2, 0.0, 0.95)
    H.makeBox(sofaNode, "SofaSeat", Vector3(0, 0.3, 0), Vector3(3.0, 0.6, 1.2), sofaMat)
    H.makeBox(sofaNode, "SofaBack", Vector3(0, 0.75, -0.55), Vector3(3.0, 0.5, 0.3), sofaMat)
    H.makeBox(sofaNode, "SofaArmL", Vector3(-1.4, 0.45, 0), Vector3(0.3, 0.9, 1.2), sofaMat)
    H.makeBox(sofaNode, "SofaArmR", Vector3(1.4, 0.45, 0), Vector3(0.3, 0.9, 1.2), sofaMat)
    H.makeBox(sofaNode, "Cushion1", Vector3(-0.8, 0.65, -0.2), Vector3(0.5, 0.4, 0.35), sofaCushionMat)
    H.makeBox(sofaNode, "Cushion2", Vector3(0.8, 0.65, -0.2), Vector3(0.5, 0.4, 0.35), sofaCushionMat)
    table.insert(items, { node = sofaNode, name = "沙发", category = "furniture" })

    -- === 地毯 (独立) ===
    local rugMat = H.makeLowpolyMat(0.75, 0.18, 0.12, 0.0, 0.95)
    local rugNode = H.makeBox(roomBaseNode, "Rug", Vector3(0, 0.01, -0.5), Vector3(4.0, 0.02, 3.0), rugMat, false)
    table.insert(items, { node = rugNode, name = "地毯", category = "furniture" })

    -- === 小方凳 (独立) ===
    local stoolMat = H.makeLowpolyMat(0.6, 0.75, 0.2, 0.0, 0.85)
    local stoolNode = H.makeBox(roomBaseNode, "Stool", Vector3(1.5, 0.22, 0.5), Vector3(0.5, 0.44, 0.5), stoolMat)
    table.insert(items, { node = stoolNode, name = "方凳", category = "furniture" })

    -- === 花盆 + 植物 (中心: 4.5, 0, 3.5) ===
    local flowerGroup = roomBaseNode:CreateChild("FlowerGroup")
    flowerGroup.position = Vector3(4.5, 0, 3.5)
    local potMat = H.makeLowpolyMat(0.7, 0.3, 0.15, 0.0, 0.9)
    local plantMat = H.makeLowpolyMat(0.2, 0.7, 0.25, 0.0, 0.85)
    H.makeBox(flowerGroup, "FlowerPot", Vector3(0, 0.2, 0), Vector3(0.5, 0.4, 0.5), potMat)
    local plantNode = flowerGroup:CreateChild("Plant")
    plantNode.position = Vector3(0, 0.6, 0)
    plantNode.scale = Vector3(0.4, 0.6, 0.4)
    local plantModel = plantNode:CreateComponent("StaticModel")
    plantModel:SetModel(cache:GetResource("Model", "Models/Cone.mdl"))
    plantModel:SetMaterial(plantMat)
    plantModel.castShadows = true
    table.insert(items, { node = flowerGroup, name = "花盆", category = "furniture" })

    return items
end

--- 创建控制中枢
---@param roomBaseNode Node
---@return Node hubNode
---@return table sceneItem
function RoomBuilder.createControlHub(roomBaseNode)
    local H = Helpers
    local hubNode = roomBaseNode:CreateChild("ControlHub")
    hubNode.position = Vector3(4.0, 0, -2.5)

    -- 基座
    local baseMat = H.makeLowpolyMat(0.3, 0.32, 0.35, 0.5, 0.5)
    local baseNode = hubNode:CreateChild("HubBase")
    baseNode.position = Vector3(0, 0.5, 0)
    baseNode.scale = Vector3(1.0, 1.0, 0.6)
    local baseModel = baseNode:CreateComponent("StaticModel")
    baseModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    baseModel:SetMaterial(baseMat)
    baseModel.castShadows = true

    -- 屏幕面板
    local screenMat = H.makeLowpolyMat(0.05, 0.08, 0.12, 0.0, 0.2)
    local screenNode = hubNode:CreateChild("HubScreen")
    screenNode.position = Vector3(0, 1.05, -0.15)
    screenNode.rotation = Quaternion(-20, Vector3.RIGHT)
    screenNode.scale = Vector3(0.7, 0.5, 0.05)
    local screenModel = screenNode:CreateComponent("StaticModel")
    screenModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    screenModel:SetMaterial(screenMat)
    screenModel.castShadows = true

    -- 屏幕边框
    local frameMat = H.makeLowpolyMat(0.45, 0.48, 0.5, 0.7, 0.4)
    local frameNode = hubNode:CreateChild("HubFrame")
    frameNode.position = Vector3(0, 1.05, -0.17)
    frameNode.rotation = Quaternion(-20, Vector3.RIGHT)
    frameNode.scale = Vector3(0.78, 0.56, 0.03)
    local frameModel = frameNode:CreateComponent("StaticModel")
    frameModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    frameModel:SetMaterial(frameMat)
    frameModel.castShadows = false

    -- 天线
    local antMat = H.makeLowpolyMat(0.5, 0.52, 0.55, 0.8, 0.3)
    local antNode = hubNode:CreateChild("HubAntenna")
    antNode.position = Vector3(0.35, 1.3, 0.1)
    antNode.scale = Vector3(0.04, 0.6, 0.04)
    local antModel = antNode:CreateComponent("StaticModel")
    antModel:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
    antModel:SetMaterial(antMat)
    antModel.castShadows = true

    -- 天线顶端小球
    local tipNode = hubNode:CreateChild("AntennaTip")
    tipNode.position = Vector3(0.35, 1.65, 0.1)
    tipNode.scale = Vector3(0.1, 0.1, 0.1)
    local tipModel = tipNode:CreateComponent("StaticModel")
    tipModel:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    tipModel:SetMaterial(H.makeLowpolyMat(0.2, 0.85, 0.4, 0.0, 0.5))
    tipModel.castShadows = false

    -- 指示灯
    local ledNode = hubNode:CreateChild("LED")
    ledNode.position = Vector3(-0.3, 0.85, -0.31)
    ledNode.scale = Vector3(0.06, 0.06, 0.02)
    local ledModel = ledNode:CreateComponent("StaticModel")
    ledModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    ledModel:SetMaterial(H.makeLowpolyMat(0.1, 0.9, 0.3, 0.0, 0.3))
    ledModel.castShadows = false

    local sceneItem = { node = hubNode, name = "控制中枢", category = "furniture" }
    return hubNode, sceneItem
end

--- 创建可拾取物品
---@param roomBaseNode Node
---@return table[] items 交互系统用的 items 列表
---@return table[] sceneItems 蓝图系统用的 sceneItems 列表
function RoomBuilder.createPickableItems(roomBaseNode)
    local H = Helpers
    local items = {}
    local sceneItems = {}

    local function addItem(name, pos, scale, modelPath, mat)
        local node = roomBaseNode:CreateChild(name)
        node.position = pos
        node.scale = scale
        local model = node:CreateComponent("StaticModel")
        model:SetModel(cache:GetResource("Model", modelPath))
        model:SetMaterial(mat)
        model.castShadows = true
        table.insert(items, { node = node, name = name, originalPos = pos })
        table.insert(sceneItems, { node = node, name = name, category = "prop" })
    end

    addItem("玩具球", Vector3(-1.0, 0.15, 1.5), Vector3(0.3, 0.3, 0.3),
        "Models/Sphere.mdl", H.makeLowpolyMat(0.9, 0.2, 0.15, 0.0, 0.5))

    addItem("金色积木", Vector3(2.0, 0.1, -1.0), Vector3(0.2, 0.2, 0.2),
        "Models/Box.mdl", H.makeLowpolyMat(0.95, 0.8, 0.2, 0.7, 0.25))

    addItem("蓝色杯子", Vector3(3.5, 0.78, 1.8), Vector3(0.15, 0.2, 0.15),
        "Models/Cylinder.mdl", H.makeLowpolyMat(0.25, 0.5, 0.9, 0.0, 0.35))

    addItem("小松树", Vector3(-4.0, 0.2, 1.0), Vector3(0.3, 0.4, 0.3),
        "Models/Cone.mdl", H.makeLowpolyMat(0.15, 0.7, 0.2, 0.0, 0.85))

    addItem("紫宝石", Vector3(0.5, 0.12, 3.0), Vector3(0.2, 0.25, 0.2),
        "Models/Sphere.mdl", H.makeLowpolyMat(0.6, 0.2, 0.8, 0.1, 0.2))

    return items, sceneItems
end

--- 创建网格地板线条（帮助玩家定位设备放置位置）
---@param roomBaseNode Node
function RoomBuilder.createPlacementGrid(roomBaseNode)
    local W = Config.Room.WIDTH
    local D = Config.Room.DEPTH
    local G = Config.Room.GRID_SIZE
    local cols = math.floor(W / G)
    local rows = math.floor(D / G)

    local gridMat = Helpers.makeLowpolyMatAlpha(0.5, 0.6, 0.7, 0.15, 0.0, 0.9)
    local gridParent = roomBaseNode:CreateChild("PlacementGrid")
    gridParent.position = Vector3(0, 0.02, 0)  -- 略高于地板避免 z-fighting

    -- 横线 (沿 X 方向)
    for row = 0, rows do
        local z = -D / 2 + row * G
        local line = gridParent:CreateChild("GridH" .. row)
        line.position = Vector3(0, 0, z)
        line.scale = Vector3(W, 0.005, 0.02)
        local m = line:CreateComponent("StaticModel")
        m:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        m:SetMaterial(gridMat)
        m.castShadows = false
    end

    -- 竖线 (沿 Z 方向)
    for col = 0, cols do
        local x = -W / 2 + col * G
        local line = gridParent:CreateChild("GridV" .. col)
        line.position = Vector3(x, 0, 0)
        line.scale = Vector3(0.02, 0.005, D)
        local m = line:CreateComponent("StaticModel")
        m:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        m:SetMaterial(gridMat)
        m.castShadows = false
    end
end

return RoomBuilder
