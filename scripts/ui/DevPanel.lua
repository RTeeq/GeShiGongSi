-- ============================================================================
-- DevPanel.lua — 开发者调试面板（F1 切换显示）
-- 显示：FPS、角色坐标、相机信息、模拟数据、设备列表，快捷操作按钮
-- ============================================================================

local UI = require("urhox-libs/UI")
local EquipmentDB = require("equipment.EquipmentDB")

---@class DevPanel
local M = {}
M.__index = M

---@param pigeonCtrl PigeonController
---@param camera25D Camera25D
---@param simTick table
---@param equipMgr table
---@param roomMgr table
function M.new(pigeonCtrl, camera25D, simTick, equipMgr, roomMgr)
    local self = setmetatable({}, M)
    self.visible = false
    self.pigeon  = pigeonCtrl
    self.camera  = camera25D
    self.simTick = simTick
    self.equipMgr = equipMgr
    self.roomMgr  = roomMgr

    -- 经济系统引用
    self.economy = simTick and simTick.getEconomy and simTick:getEconomy() or nil

    -- 帧率统计
    self.frameCount = 0
    self.fpsTimer   = 0
    self.fps        = 0

    -- 放置网格位置（默认值）
    self.placeGX = 5
    self.placeGZ = 3

    self:build()
    return self
end

--- 构建 UI
function M:build()
    local bg = "rgba(5, 10, 20, 0.88)"
    local border = "rgba(0, 200, 255, 0.35)"
    local titleColor = {0, 200, 255, 255}
    local labelColor = {200, 210, 220, 230}
    local dimColor   = {140, 150, 160, 180}

    -- ========== 数据标签（每帧更新） ==========
    self.fpsLabel      = UI.Label { text = "FPS: --",      fontSize = 11, fontColor = labelColor }
    self.posLabel      = UI.Label { text = "Pos: --",      fontSize = 10, fontColor = labelColor }
    self.yawLabel      = UI.Label { text = "Yaw: --",      fontSize = 10, fontColor = labelColor }
    self.camLabel      = UI.Label { text = "Cam: --",      fontSize = 10, fontColor = labelColor }
    self.altLabel      = UI.Label { text = "Alt: --",      fontSize = 10, fontColor = labelColor }
    self.speedLabel    = UI.Label { text = "Speed: --",    fontSize = 10, fontColor = labelColor }
    self.powerLabel    = UI.Label { text = "Power: --",    fontSize = 10, fontColor = labelColor }
    self.thermalLabel  = UI.Label { text = "Temp: --",     fontSize = 10, fontColor = labelColor }
    self.computeLabel  = UI.Label { text = "Compute: --",  fontSize = 10, fontColor = labelColor }
    self.equipCountLabel = UI.Label { text = "Equip: --",  fontSize = 10, fontColor = labelColor }
    self.ecoLabel      = UI.Label { text = "A: 0 | P: 0", fontSize = 10, fontColor = {120,220,255,230} }
    self.ecoRateLabel  = UI.Label { text = "Rate: --",     fontSize = 10, fontColor = labelColor }
    self.gridLabel     = UI.Label { text = "Grid: 5, 3",   fontSize = 10, fontColor = dimColor }

    -- ========== 快捷放置按钮 ==========
    local placeButtons = {}
    local templates = {"small_generator", "diesel_generator", "basic_pdu", "heavy_pdu",
                       "basic_server", "rack_server", "small_cooler", "industrial_cooler"}
    for _, tid in ipairs(templates) do
        local tmpl = EquipmentDB.get(tid)
        local shortName = tmpl and tmpl.name or tid
        local capturedTid = tid
        table.insert(placeButtons, UI.Button {
            text = "+ " .. shortName,
            fontSize = 9, height = 24,
            variant = "outline",
            marginBottom = 2,
            onClick = function()
                self:quickPlace(capturedTid)
            end,
        })
    end

    -- 网格坐标调节行
    local gridAdjustRow = UI.Panel {
        flexDirection = "row", alignItems = "center", marginBottom = 4,
        children = {
            UI.Label { text = "放置坐标:", fontSize = 9, fontColor = dimColor, marginRight = 4 },
            UI.Button { text = "X-", fontSize = 9, width = 26, height = 20, variant = "outline",
                onClick = function() self.placeGX = math.max(0, self.placeGX - 1); self:updateGridLabel() end },
            UI.Button { text = "X+", fontSize = 9, width = 26, height = 20, variant = "outline", marginRight = 4,
                onClick = function() self.placeGX = math.min(11, self.placeGX + 1); self:updateGridLabel() end },
            UI.Button { text = "Z-", fontSize = 9, width = 26, height = 20, variant = "outline",
                onClick = function() self.placeGZ = math.max(0, self.placeGZ - 1); self:updateGridLabel() end },
            UI.Button { text = "Z+", fontSize = 9, width = 26, height = 20, variant = "outline",
                onClick = function() self.placeGZ = math.min(9, self.placeGZ + 1); self:updateGridLabel() end },
            self.gridLabel,
        },
    }

    -- ========== 功能按钮 ==========
    local actionButtons = UI.Panel {
        flexDirection = "column", marginTop = 4,
        children = {
            self:makeSection("快捷操作"),
            UI.Button { text = "全部开启设备", fontSize = 10, height = 26, variant = "primary", marginBottom = 3,
                onClick = function() self:toggleAllEquip(true) end },
            UI.Button { text = "全部关闭设备", fontSize = 10, height = 26, variant = "outline", marginBottom = 3,
                onClick = function() self:toggleAllEquip(false) end },
            UI.Button { text = "清除所有设备", fontSize = 10, height = 26, variant = "danger", marginBottom = 3,
                onClick = function() self:removeAllEquip() end },
        },
    }

    -- ========== 主面板 ==========
    self.element = UI.Panel {
        position = "absolute",
        top = 8, right = 8,
        width = 220,
        maxHeight = "90%",
        backgroundColor = bg,
        borderRadius = 8,
        borderWidth = 1,
        borderColor = border,
        flexDirection = "column",
        paddingTop = 8, paddingBottom = 8, paddingLeft = 10, paddingRight = 10,
        overflow = "scroll",
        children = {
            -- 标题栏
            UI.Panel {
                flexDirection = "row", justifyContent = "space-between", alignItems = "center",
                marginBottom = 6,
                children = {
                    UI.Label { text = "DEV PANEL", fontSize = 12, fontColor = titleColor,
                        fontWeight = "bold" },
                    UI.Label { text = "F1 关闭", fontSize = 9, fontColor = dimColor },
                },
            },

            -- 性能
            self:makeSection("性能"),
            self.fpsLabel,

            -- 角色
            self:makeSection("角色"),
            self.posLabel,
            self.yawLabel,

            -- 相机
            self:makeSection("相机"),
            self.camLabel,

            -- 世界
            self:makeSection("世界"),
            self.altLabel,
            self.speedLabel,

            -- 模拟
            self:makeSection("模拟系统"),
            self.powerLabel,
            self.thermalLabel,
            self.computeLabel,
            self.equipCountLabel,

            -- A/P 资源
            self:makeSection("A/P 资源"),
            self.ecoLabel,
            self.ecoRateLabel,
            UI.Panel {
                flexDirection = "row", alignItems = "center", marginTop = 3, marginBottom = 2,
                children = {
                    UI.Label { text = "A:", fontSize = 9, fontColor = dimColor, marginRight = 3 },
                    UI.Button { text = "+10", fontSize = 9, width = 36, height = 20, variant = "outline",
                        onClick = function() self:addResource("A", 10) end },
                    UI.Button { text = "+100", fontSize = 9, width = 40, height = 20, variant = "outline",
                        onClick = function() self:addResource("A", 100) end },
                    UI.Button { text = "+1k", fontSize = 9, width = 36, height = 20, variant = "outline",
                        onClick = function() self:addResource("A", 1000) end },
                    UI.Button { text = "+10k", fontSize = 9, width = 40, height = 20, variant = "primary",
                        onClick = function() self:addResource("A", 10000) end },
                },
            },
            UI.Panel {
                flexDirection = "row", alignItems = "center", marginBottom = 2,
                children = {
                    UI.Label { text = "P:", fontSize = 9, fontColor = dimColor, marginRight = 3 },
                    UI.Button { text = "+10", fontSize = 9, width = 36, height = 20, variant = "outline",
                        onClick = function() self:addResource("P", 10) end },
                    UI.Button { text = "+100", fontSize = 9, width = 40, height = 20, variant = "outline",
                        onClick = function() self:addResource("P", 100) end },
                    UI.Button { text = "+1k", fontSize = 9, width = 36, height = 20, variant = "outline",
                        onClick = function() self:addResource("P", 1000) end },
                    UI.Button { text = "+10k", fontSize = 9, width = 40, height = 20, variant = "primary",
                        onClick = function() self:addResource("P", 10000) end },
                },
            },

            -- 放置设备
            self:makeSection("放置设备"),
            gridAdjustRow,
            table.unpack(placeButtons),

            -- 操作按钮
            actionButtons,
        },
    }
end

function M:makeSection(title)
    return UI.Panel {
        marginTop = 6, marginBottom = 3,
        borderBottomWidth = 1, borderColor = "rgba(0,200,255,0.2)",
        paddingBottom = 2,
        children = {
            UI.Label { text = title, fontSize = 10, fontColor = {0, 180, 230, 200},
                fontWeight = "bold" },
        },
    }
end

function M:updateGridLabel()
    self.gridLabel.text = string.format("(%d, %d)", self.placeGX, self.placeGZ)
end

--- 快捷放置设备
function M:quickPlace(templateId)
    local eq = self.equipMgr:place(templateId, self.placeGX, self.placeGZ)
    if eq then
        self.equipMgr:toggleEquipment(eq.id)
        print("[DevPanel] Placed & enabled: " .. templateId ..
              " at grid(" .. self.placeGX .. "," .. self.placeGZ .. ")")
    else
        print("[DevPanel] Failed to place: " .. templateId ..
              " at grid(" .. self.placeGX .. "," .. self.placeGZ .. ") - collision or out of bounds")
    end
end

--- 开启/关闭所有设备
function M:toggleAllEquip(enable)
    for _, eq in pairs(self.equipMgr:getAll()) do
        if eq.enabled ~= enable then
            self.equipMgr:toggleEquipment(eq.id)
        end
    end
end

--- 开发者增加 A/P 资源
function M:addResource(which, amount)
    if not self.economy then
        print("[DevPanel] economy not available")
        return
    end
    if which == "A" then
        self.economy.amountA = self.economy.amountA + amount
        print(string.format("[DevPanel] A +%d → %.0f", amount, self.economy.amountA))
    elseif which == "P" then
        self.economy.amountP = self.economy.amountP + amount
        print(string.format("[DevPanel] P +%d → %.0f", amount, self.economy.amountP))
    end
end

--- 清除所有设备
function M:removeAllEquip()
    local ids = {}
    for id, _ in pairs(self.equipMgr:getAll()) do
        table.insert(ids, id)
    end
    for _, id in ipairs(ids) do
        self.equipMgr:remove(id)
    end
    print("[DevPanel] All equipment removed")
end

--- 处理 F1 键切换
function M:handleToggle()
    if input:GetKeyPress(KEY_F1) then
        self.visible = not self.visible
    end
end

--- 是否显示
function M:isVisible()
    return self.visible
end

--- 获取 UI 元素（仅在可见时返回）
function M:getElement()
    return self.element
end

--- 每帧更新数据
function M:update(dt)
    self:handleToggle()
    if not self.visible then return end

    -- FPS
    self.frameCount = self.frameCount + 1
    self.fpsTimer = self.fpsTimer + dt
    if self.fpsTimer >= 0.5 then
        self.fps = math.floor(self.frameCount / self.fpsTimer + 0.5)
        self.frameCount = 0
        self.fpsTimer = 0
    end
    self.fpsLabel.text = string.format("FPS: %d", self.fps)

    -- 角色
    local pos = self.pigeon:getWorldPosition()
    self.posLabel.text = string.format("Pos: %.1f, %.1f, %.1f", pos.x, pos.y, pos.z)
    self.yawLabel.text = string.format("Yaw: %.1f°", self.pigeon.yaw or 0)

    -- 相机
    self.camLabel.text = string.format("Orbit: %.0f°  Zoom: %.2f",
        self.camera:getOrbitYaw(), self.camera.zoomFactor or 1)

    -- 世界
    self.altLabel.text = string.format("Alt: %.0f m", self.roomMgr.currentAltitude)
    self.speedLabel.text = string.format("Speed: %.2f m/s", self.roomMgr.ascentSpeed or 0)

    -- 模拟
    local gen, demand, surplus = self.simTick:getPowerData()
    self.powerLabel.text = string.format("Power: %.0f/%.0f kW (%.0f)", gen, demand, surplus)

    local temp = self.simTick:getThermalData()
    self.thermalLabel.text = string.format("Temp: %.1f°C", temp)

    local compute, raw, eff = self.simTick:getComputeData()
    self.computeLabel.text = string.format("Compute: %.0f/%.0f GHz (%.0f%%)", compute, raw, eff * 100)

    -- 设备数
    local count = 0
    local enabledCount = 0
    for _, eq in pairs(self.equipMgr:getAll()) do
        count = count + 1
        if eq.enabled then enabledCount = enabledCount + 1 end
    end
    self.equipCountLabel.text = string.format("Equip: %d total, %d on", count, enabledCount)

    -- A/P 经济
    if self.economy then
        local d = self.economy:getData()
        self.ecoLabel.text = string.format("A: %.0f | P: %.0f", d.amountA, d.amountP)
        self.ecoRateLabel.text = string.format("Rate: A %+.1f/s  P %+.1f/s", d.rateA, d.rateP)
    end
end

return M
