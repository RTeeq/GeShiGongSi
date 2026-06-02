-- ============================================================================
-- 鸽子天际攀升模拟器 (Pigeon Sky Ascent Simulator)
-- 模块化入口 — 所有逻辑分散在 config/ core/ player/ world/ camera/ ui/ 等子模块
-- ============================================================================

-- ============== 依赖 ==============
local UI               = require("urhox-libs/UI")
local Config            = require("config.GameConfig")
local EventBus          = require("core.EventBus")
local SceneSetup        = require("core.SceneSetup")
local Camera25D         = require("camera.Camera25D")
local PlayerStats       = require("player.PlayerStats")
local Inventory         = require("player.Inventory")
local ItemDB            = require("crafting.ItemDB")
local RecipeDB          = require("crafting.RecipeDB")
local CraftingEngine    = require("crafting.CraftingEngine")
local CraftingQueue     = require("crafting.CraftingQueue")
local PigeonController  = require("player.PigeonController")
local Interaction       = require("player.Interaction")
local RoomManager       = require("world.RoomManager")
local EquipmentManager  = require("equipment.EquipmentManager")
local SimulationTick    = require("simulation.SimulationTick")
local UIManager         = require("ui.UIManager")
local HUD               = require("ui.HUD")
local Hotbar            = require("ui.Hotbar")
local EquipPanel        = require("ui.EquipPanel")
local HubUI             = require("ui.HubUI")
local DevPanel          = require("ui.DevPanel")
local BuildMode         = require("building.BuildMode")
local BuildToolbar      = require("ui.BuildToolbar")
local FloorManager      = require("building.FloorManager")
local MapSeed           = require("building.MapSeed")
local SeedShare         = require("building.SeedShare")
local SceneItemRegistry = require("building.SceneItemRegistry")
local ResourceMonitor   = require("ui.ResourceMonitor")
local ResourceHUD       = require("ui.ResourceHUD")
local WarehousePanel    = require("ui.WarehousePanel")
local CraftingPanel     = require("ui.CraftingPanel")
local CharacterVisuals  = require("player.CharacterVisuals")
local WiringGraph       = require("wiring.WiringGraph")
local WireRenderer      = require("wiring.WireRenderer")
local WiringEditor      = require("wiring.WiringEditor")


-- ============== 运行时实例 ==============
---@type Scene
local scene_        = nil
local camera_       = nil   -- Camera25D
local stats_        = nil   -- PlayerStats
local inventory_    = nil   -- Inventory
local pigeon_       = nil   -- PigeonController
local interact_     = nil   -- Interaction
local roomMgr_      = nil   -- RoomManager
local equipMgr_     = nil   -- EquipmentManager
local simTick_      = nil   -- SimulationTick
local hud_          = nil   -- HUD
local hotbar_       = nil   -- Hotbar
local equipPanel_   = nil   -- EquipPanel
local hubUI_        = nil   -- HubUI
local devPanel_     = nil   -- DevPanel
local buildMode_    = nil   -- BuildMode
local buildToolbar_ = nil   -- BuildToolbar
local floorMgr_     = nil   -- FloorManager
local sceneItemReg_ = nil   -- SceneItemRegistry
local resMon_       = nil   -- ResourceMonitor
local resHUD_       = nil   -- ResourceHUD
local charVisuals_  = nil   -- CharacterVisuals
local craftEngine_  = nil   -- CraftingEngine
local craftQueue_   = nil   -- CraftingQueue
local warehousePanel_ = nil -- WarehousePanel
local craftPanel_   = nil   -- CraftingPanel
local wiringGraph_  = nil   -- WiringGraph
local wireRenderer_ = nil   -- WireRenderer
local wiringEditor_ = nil   -- WiringEditor
local droneMode_    = false -- 无人机模式

-- ============== Start ==============
function Start()
    -- 1. UI 初始化
    UIManager.init()

    -- 2. 场景
    local sceneObj, roomBaseNode = SceneSetup.create()
    scene_ = sceneObj

    -- 3. 数据层
    stats_    = PlayerStats.new()
    inventory_ = Inventory.new(ItemDB)

    -- 4. 场景物品注册表（蓝图模式射线选中用）
    sceneItemReg_ = SceneItemRegistry.new(sceneObj)

    -- 4.5 地板管理器
    floorMgr_ = FloorManager.new(roomBaseNode)

    -- 4.6 设备系统
    equipMgr_ = EquipmentManager.new(roomBaseNode)
    equipMgr_:setFloorManager(floorMgr_)
    simTick_  = SimulationTick.new(equipMgr_)

    -- 4.7 合成系统
    craftEngine_ = CraftingEngine.new(inventory_)
    craftQueue_  = CraftingQueue.new(inventory_)
    simTick_:setCraftingQueue(craftQueue_)

    -- 4.71 布线系统
    wiringGraph_ = WiringGraph.new()
    simTick_:setWiringGraph(wiringGraph_)
    -- 设备被删除时自动清理关联线缆
    EventBus.on("equipment_removed", function(eq)
        if wiringGraph_ and eq and eq.id then
            local removed = wiringGraph_:removeAllForEquip(eq.id)
            if removed > 0 then
                print("[main] 设备 #" .. eq.id .. " 被删除，清理了 " .. removed .. " 条线缆")
            end
        end
    end)

    -- 4.75 仓库和合成面板
    warehousePanel_ = WarehousePanel.new(inventory_, simTick_:getEconomy())
    craftPanel_     = CraftingPanel.new(craftEngine_, craftQueue_, inventory_)

    -- 4.8 加载初始种子布局（地板+设备）
    -- 本地备用种子（云端拉取失败时使用）
    local FALLBACK_SEED = "3ZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZ4-S02M-CNR0-EC0J-322A-WH25-E8HJ-Q491-BJ4M-NS2C-AWH7-5E8M-2Q4A-9BJ5-8NS2-PAWJ-M4H9-A1GW-JRR2-9G93-7E4K-KB80-9MG0-4R0P-P90C-74J4-JHC5-E8PJ-Q4BH-BJ5W-NS30-AWHH-5E8S-2Q4C-SBJ6-GNS3-69CH-J4P8-RJB4-C15J-5MJS-2R9C-JB4G-S428-M9S5-J4RJ-S2A9-CH14-P8J2-B481-2640-G320-7HH0-3GRG-1MC8-0MP4-09B2-045H-01TR-G0SC-80AP-404B-201N-H00J-RG05-CGR0-24G0-12A0-0H60-08KG-04A0-0257-832K-KHH9-SGRM-WMCA-E865-7332-KH1H-9R8R-P10C-B0E6-5G43-2R1H-HC0G-RP04-CB80-A5R0-52Y0-2HG0-18RG-0MCG-0A6C-0538-02HN-018V-00MD-Y2E6-Z273-FHKH-QS1R-VWMW-DYCE-6Z77-3FM3-HQTQ-RVXF-WDYS-Y6ZD-Z3FQ-FHQV-ZRVY-3WDZ-3Y6Z-JZ3F-SZHM-V9RT-DRWD-6YE6-KG73-9RKH-D2E8-Q174-BRKJ-609S-324W-HM2E-8TH7-4DGK-J5GC-12YP-0HK3-08S1-G4B8-R25R-C12W-9CHB-48RN-J0CA-RY65-CE32-P6HH-8W8R-ME0C-A6Y6-53E3-2HPH-H131-8H1G-M9RR-A4RC-52A6-2H33-08J1-G4GR-J64C-8326-3HH3-1GRH-GMC8-R664-C232-60HH-002R-VYKC-3RR2-1C01-0NG0-G000-RG2F-C019-P2ZN-Z2Y9-CH42-E8M1-749R-KJ68-9S36-4WAG-S05T-RV3X-C9HY-P2RZ-B0GF-0M87-G9W3-R4TH-CVGR-Q5RC-B7SY-6RA3-2D49-H6J2-RK90-G97V-W4KX-Q2B9-315R-HGJY-8RH3-10M1-MW20-T810-Z40G-FGG8-3884-JMW2-9A81-4N10-JAH0-9598-4JN0-00TG"
    local INITIAL_CLOUD_CODE = "27426586236"

    -- 先加载本地备用种子（确保立即有内容显示）
    local seedOk, seedErr = MapSeed.import(FALLBACK_SEED, floorMgr_, equipMgr_, wiringGraph_)
    if seedOk then
        print("[main] 备用种子加载成功")
    else
        print("[main] 备用种子加载失败: " .. tostring(seedErr) .. "，使用默认单格地板")
        floorMgr_:batchAddFloor({{6, 5}})
    end

    -- 异步从云端拉取初始种子（成功则覆盖备用种子）
    SeedShare.download(INITIAL_CLOUD_CODE, floorMgr_, equipMgr_, {
        onSuccess = function()
            print("[main] 云端初始种子加载成功: " .. INITIAL_CLOUD_CODE)
            -- 种子导入后刷新线缆渲染
            if wireRenderer_ then wireRenderer_:sync() end
        end,
        onError = function(msg)
            print("[main] 云端初始种子加载失败: " .. tostring(msg) .. "，保持备用种子")
        end,
    }, wiringGraph_)

    roomMgr_ = RoomManager.new(scene_)
    roomMgr_:createEnvironment()

    -- 5. 相机
    camera_ = Camera25D.new(scene_)
    roomMgr_:setCameraNode(camera_:getNode())

    -- 6. 玩家角色（使用 KCC 物理碰撞，无需手动碰撞提供者）
    pigeon_ = PigeonController.new(scene_)

    -- 6.5 角色视觉效果（描边 + 遮挡半球指示）
    charVisuals_ = CharacterVisuals.new(pigeon_, scene_)

    -- 7. 交互系统（空场景，无可拾取物品和控制中枢）
    interact_ = Interaction.new(pigeon_, inventory_, {}, nil)
    interact_:setEquipmentManager(equipMgr_)

    -- 8. Hub UI
    hubUI_ = HubUI.new(roomMgr_)

    -- 连接交互系统与 Hub UI
    interact_.onShowHub = function()
        hubUI_:show()
    end
    interact_.onHideHub = function()
        hubUI_:hide()
        rebuildGameUI()
    end

    -- 9. 构建游戏 UI
    hud_        = HUD.new(stats_)
    hotbar_     = Hotbar.new(inventory_)
    equipPanel_ = EquipPanel.new(stats_, inventory_)
    devPanel_   = DevPanel.new(pigeon_, camera_, simTick_, equipMgr_, roomMgr_)

    -- 10. 建造模式
    buildMode_    = BuildMode.new(equipMgr_, camera_:getNode(), scene_, camera_)
    buildMode_:setFloorManager(floorMgr_)
    buildMode_:setWiringGraph(wiringGraph_)
    buildMode_:setSceneItemRegistry(sceneItemReg_)
    buildMode_:setPigeonController(pigeon_)
    -- 将经济系统和库存注入设备管理器
    equipMgr_:setEconomy(simTick_:getEconomy())
    equipMgr_:setInventory(inventory_)

    buildToolbar_ = BuildToolbar.new(buildMode_, equipMgr_, simTick_:getEconomy(), inventory_)

    -- 10.2 布线渲染器 + 编辑器
    wireRenderer_ = WireRenderer.new(wiringGraph_, equipMgr_, roomBaseNode)
    wiringEditor_ = WiringEditor.new(wiringGraph_, wireRenderer_, equipMgr_, scene_, camera_:getNode())
    -- 初始同步（种子可能已经加载了线缆）
    wireRenderer_:sync()

    -- 设备被删除时标记需要同步（延迟到帧末，避免批量删除连锁 sync）
    EventBus.on("equipment_removed", function(eq)
        if wireRenderer_ then
            wireRenderer_:markDirty()
        end
    end)

    -- 10.1 注册鸽子为可选中/可编辑/可删除的场景物品
    sceneItemReg_:registerItem({
        node = pigeon_:getNode(),
        name = "鸽子",
        category = "character",
        canDelete = true,
        onDelete = function(item)
            -- 角色被删除前的清理
            if charVisuals_ then
                charVisuals_:destroy()
                charVisuals_ = nil
            end
            if pigeon_ then
                pigeon_:destroy()
            end
            pigeon_ = nil
            interact_:setPigeon(nil)
            buildMode_:setPigeonController(nil)
        end,
    })

    -- 12. 资源监控窗口（传入 roomBaseNode 以遍历场景节点树）
    resMon_ = ResourceMonitor.new(simTick_, equipMgr_, floorMgr_, roomMgr_, roomBaseNode)

    -- 12.1 A/P 资源 HUD（右上角常驻）
    resHUD_ = ResourceHUD.new(simTick_)

    -- 12.5 将模拟系统注入控制中枢 UI（电力/温度/算力仪表）
    hubUI_:setSimulationTick(simTick_)

    -- 13. 清理多余碰撞体（只保留初始碰撞体）
    equipMgr_:trimExtraColliders()
    sceneItemReg_:trimExtraColliders()

    rebuildGameUI()

    -- 10. 事件
    SubscribeToEvent("Update", "HandleUpdate")

    print("[main] 所有模块初始化完成")
end

-- ============== 游戏 UI 组装 ==============
function rebuildGameUI()
    -- 只保留互动提示（角色面板和海拔已移除）
    local elements = hud_:getPromptElements()

    if buildMode_:isActive() then
        -- 建造模式：显示建造工具栏，隐藏普通快捷栏和装备面板
        table.insert(elements, buildToolbar_:getElement())
        -- 编辑模式面板（内部通过 visible 控制显隐）
        local editUI = buildMode_.editModeUI
        if editUI then
            table.insert(elements, editUI:getElement())
        end
        -- 种子弹窗（覆盖层）
        local seedDialog = buildToolbar_:getSeedDialogElement()
        if seedDialog then
            table.insert(elements, seedDialog)
        end
    else
        -- 普通模式
        table.insert(elements, hotbar_:getElement())
        if equipPanel_:isVisible() then
            table.insert(elements, equipPanel_:getElement())
        end
    end

    if devPanel_:isVisible() then
        table.insert(elements, devPanel_:getElement())
    end

    if resMon_:isVisible() then
        table.insert(elements, resMon_:getElement())
    end

    -- A/P 资源 HUD（常驻右上角）
    table.insert(elements, resHUD_:getElement())

    -- 仓库 / 合成面板（全屏覆盖层，放最后保证在最上层）
    if warehousePanel_ and warehousePanel_:isVisible() then
        table.insert(elements, warehousePanel_:getElement())
    end
    if craftPanel_ and craftPanel_:isVisible() then
        table.insert(elements, craftPanel_:getElement())
    end

    UIManager.setRoot(elements)
end

-- ============== 无人机模式 ==============
local function toggleDroneMode()
    droneMode_ = not droneMode_
    if droneMode_ then
        -- 进入无人机模式：冻结鸽子物理，相机自由飞行
        if pigeon_ and not pigeon_:isDestroyed() then
            pigeon_:setBlueprintMode(true)
        end
        camera_:enterFreeMode()
        print("[main] 无人机模式 ON")
    else
        -- 退出无人机模式：恢复鸽子物理，相机跟随
        camera_:exitFreeMode()
        if pigeon_ and not pigeon_:isDestroyed() then
            pigeon_:setBlueprintMode(false)
        end
        print("[main] 无人机模式 OFF")
    end
    rebuildGameUI()
end

-- ============== HandleUpdate ==============
---@param eventType string
---@param eventData UpdateEventData
function HandleUpdate(eventType, eventData)
    local dt = eventData["TimeStep"]:GetFloat()

    -- 模拟系统（电力 → 散热 → 算力）
    simTick_:update(dt)

    -- 攀升 & 环境（建造/蓝图模式下暂停攀升和环境更新，无人机模式照常更新）
    local buildActive = buildMode_:isActive()
    if not buildActive then
        roomMgr_:update(dt, simTick_:getAltitudeBonus())
    end

    -- Hub 打开时锁定玩家
    local locked = hubUI_:isOpen()

    -- L 键切换无人机模式（Hub/建造模式打开时不响应）
    if not locked and not buildActive and input:GetKeyPress(KEY_L) then
        toggleDroneMode()
    end

    -- B 键切换建造模式（Hub/无人机模式时不响应）
    if not locked and not droneMode_ and input:GetKeyPress(KEY_B) then
        -- 退出建造模式时同时退出布线编辑
        if buildMode_:isActive() and wiringEditor_ and wiringEditor_:isActive() then
            wiringEditor_:exit()
        end
        buildMode_:toggle()
        rebuildGameUI()
    end

    -- J 键切换布线编辑模式（仅建造模式内可用）
    if not locked and buildMode_:isActive() and wiringEditor_ and input:GetKeyPress(KEY_J) then
        wiringEditor_:toggle()
        rebuildGameUI()
    end

    -- TAB 键切换背包（仅非建造模式、非无人机模式时）
    if not locked and not droneMode_ and not buildMode_:isActive() and input:GetKeyPress(KEY_TAB) then
        equipPanel_:toggle()
        rebuildGameUI()
    end

    -- I 键切换仓库面板
    if not locked and not droneMode_ and not buildMode_:isActive() and input:GetKeyPress(KEY_I) then
        warehousePanel_:toggle()
        -- 打开仓库时关闭合成面板
        if warehousePanel_:isVisible() and craftPanel_:isVisible() then
            craftPanel_:hide()
        end
        rebuildGameUI()
    end

    -- K 键切换合成面板
    if not locked and not droneMode_ and not buildMode_:isActive() and input:GetKeyPress(KEY_K) then
        craftPanel_:toggle()
        -- 打开合成面板时关闭仓库面板
        if craftPanel_:isVisible() and warehousePanel_:isVisible() then
            warehousePanel_:hide()
        end
        rebuildGameUI()
    end

    buildActive = buildMode_:isActive()

    -- 建造模式或无人机模式激活时锁定玩家移动
    locked = locked or buildActive or droneMode_

    -- C 键切换碰撞体全局显隐（非建造模式；建造模式内部自行处理）
    if not buildActive and input:GetKeyPress(KEY_C) then
        buildMode_:toggleColliders()
    end

    -- 交互检测（建造模式下跳过普通交互）
    if not buildActive then
        interact_:updateNearestItem()
        interact_:updateNearestEquip()
        interact_:updateHubProximity()
        interact_:handleInteraction(locked)
    end

    -- 玩家移动 & 动画（角色可能被删除，需 nil 保护）
    if pigeon_ and not pigeon_:isDestroyed() then
        if not locked then
            pigeon_:handleMovement(dt, camera_:getOrbitYaw(), false)
            interact_:handleEquipInteraction()
            interact_:handleHotbarKeys()
        end
        pigeon_:updateAnimation(dt)
    end

    -- 角色视觉效果更新（描边 / 遮挡半球）
    if charVisuals_ and pigeon_ and not pigeon_:isDestroyed() then
        charVisuals_:update(dt, camera_:getNode())
    end

    -- 建造模式更新
    if buildActive then
        local prevState = buildMode_:getState()
        buildMode_:update(dt)
        buildToolbar_:update(dt)
        -- 布线编辑器更新
        if wiringEditor_ and wiringEditor_:isActive() then
            wiringEditor_:update(dt)
            if wiringEditor_:consumeRebuild() then
                rebuildGameUI()
            end
        end
        -- 标签页切换后需要重建 UI（含种子导入/导出 → 同步线缆渲染）
        if buildToolbar_:consumeRebuild() then
            if wireRenderer_ then wireRenderer_:markDirty() end
            rebuildGameUI()
        end
        -- 延迟同步线缆渲染（合并本帧所有 dirty 标记）
        if wireRenderer_ then wireRenderer_:syncIfDirty() end
        -- 如果状态变为 INACTIVE，重建 UI
        if not buildMode_:isActive() then
            -- 退出建造模式时关闭布线编辑
            if wiringEditor_ and wiringEditor_:isActive() then
                wiringEditor_:exit()
            end
            rebuildGameUI()
        end
    end

    -- 相机（update 内部已调用 handleZoom/handleOrbit）
    local camTarget = (pigeon_ and not pigeon_:isDestroyed())
        and pigeon_:getWorldPosition()
        or camera_:getLastFollowPos()
    camera_:update(dt, camTarget)

    -- DevPanel（F1 切换，独立于 Hub 锁定）
    local devWasVisible = devPanel_:isVisible()
    devPanel_:update(dt)
    if devPanel_:isVisible() ~= devWasVisible then
        rebuildGameUI()
    end

    -- ResourceMonitor（F2 切换，独立于 Hub 锁定）
    local resWasVisible = resMon_:isVisible()
    resMon_:update(dt)
    if resMon_:isVisible() ~= resWasVisible then
        rebuildGameUI()
    end

    -- A/P 资源 HUD 实时更新
    resHUD_:update()

    -- 非建造模式下也处理线缆渲染脏标记（云端种子下载等场景）
    if not buildActive and wireRenderer_ then
        wireRenderer_:syncIfDirty()
    end

    -- HubUI 实时更新（嵌入的系统监控数据刷新）
    hubUI_:update(dt)

    -- 仓库 / 合成面板实时刷新
    if warehousePanel_:isVisible() then
        warehousePanel_:update()
    end
    if craftPanel_:isVisible() then
        craftPanel_:update()
    end

    -- UI 更新（Hub 打开时不更新普通 UI）
    if not locked or buildActive or droneMode_ then
        local promptText
        if droneMode_ then
            promptText = "[无人机模式] WASD移动 | 右键旋转 | 滚轮调速 | Shift加速 | Q/E升降 | L退出"
        elseif buildActive then
            if wiringEditor_ and wiringEditor_:isActive() then
                promptText = wiringEditor_:getPromptText()
            else
                promptText = "[建造模式] J 布线 | B 退出"
            end
        else
            promptText = interact_:getPromptText()
        end
        hud_:update(roomMgr_.currentAltitude, promptText)
        if not buildActive then
            hotbar_:update()
            if equipPanel_:isVisible() then
                equipPanel_:update()
            end
        end
    end
end
