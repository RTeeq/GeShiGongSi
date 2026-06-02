-- ui/HubUI.lua  —— 控制中枢 UI 面板（房屋正视图 + 系统监控仪表）
local UI = require("urhox-libs/UI")
local Config = require("config.GameConfig")
local EventBus = require("core.EventBus")

local M = {}
M.__index = M

--- @param roomMgr table  RoomManager (provides altitude / ascentSpeed)
function M.new(roomMgr)
    local self = setmetatable({}, M)
    self.roomMgr = roomMgr
    self.simTick = nil    -- SimulationTick 引用（后续注入）
    self.root = nil
    self.open = false
    -- 动态标签（show 时创建）
    self.powerBar = nil
    self.powerLabel = nil
    self.tempBar = nil
    self.tempLabel = nil
    self.computeBar = nil
    self.computeLabel = nil
    self.warningLabel = nil
    self.powerDetailLabel = nil
    self.tempDetailLabel = nil
    self.computeDetailLabel = nil
    return self
end

--- 注入 SimulationTick 引用
function M:setSimulationTick(simTick)
    self.simTick = simTick
end

function M:isOpen()
    return self.open
end

--- 构造一行仪表：icon + 名称 + bar + label
function M:_makeGaugeRow(icon, name, bar, label)
    return UI.Panel {
        flexDirection = "column", marginBottom = 8, width = "100%",
        children = {
            UI.Panel {
                flexDirection = "row", alignItems = "center", marginBottom = 3,
                children = {
                    UI.Label { text = icon, fontSize = 14, width = 22 },
                    UI.Label { text = name, fontSize = 11, fontColor = {180,200,220,200}, marginRight = 8 },
                    UI.Panel { flexGrow = 1 },
                    label,
                },
            },
            bar,
        },
    }
end

function M:show()
    if self.root then return end
    self.open = true
    EventBus.emit("hub_opened")

    local lineColor = "rgba(0, 220, 255, 0.8)"
    local lineDim   = "rgba(0, 160, 200, 0.4)"
    local bgDark    = "rgba(5, 15, 30, 0.95)"

    -- 创建仪表组件
    self.powerBar = UI.ProgressBar {
        value = 0, max = 100, height = 12, width = "100%",
        fillColor = "#50C878", backgroundColor = "rgba(60,50,10,0.8)", borderRadius = 4,
    }
    self.powerLabel = UI.Label {
        text = "0 / 0 kW", fontSize = 11, fontColor = {240,200,80,230},
    }
    self.powerDetailLabel = UI.Label {
        text = "", fontSize = 9, fontColor = {160,170,180,180}, marginTop = 2,
    }

    self.tempBar = UI.ProgressBar {
        value = 15, max = 80, height = 12, width = "100%",
        fillColor = "#50B060", backgroundColor = "rgba(60,20,10,0.8)", borderRadius = 4,
    }
    self.tempLabel = UI.Label {
        text = "15°C", fontSize = 11, fontColor = {220,120,80,230},
    }
    self.tempDetailLabel = UI.Label {
        text = "", fontSize = 9, fontColor = {160,170,180,180}, marginTop = 2,
    }

    self.computeBar = UI.ProgressBar {
        value = 0, max = 100, height = 12, width = "100%",
        fillColor = "#40C0E0", backgroundColor = "rgba(10,40,60,0.8)", borderRadius = 4,
    }
    self.computeLabel = UI.Label {
        text = "0 GHz", fontSize = 11, fontColor = {80,200,230,230},
    }
    self.computeDetailLabel = UI.Label {
        text = "", fontSize = 9, fontColor = {160,170,180,180}, marginTop = 2,
    }

    self.warningLabel = UI.Label {
        text = "", fontSize = 12, fontColor = {255,100,80,240}, textAlign = "center",
    }

    -- 立即刷新一次
    self:_refreshGauges()

    -- 系统监控面板
    local monitorPanel = UI.Panel {
        width = "100%", flexGrow = 1,
        flexDirection = "column",
        children = {
            UI.Panel {
                flexDirection = "row", alignItems = "center", marginBottom = 8,
                borderBottomWidth = 1, borderColor = "rgba(60,160,220,0.25)", paddingBottom = 6,
                children = {
                    UI.Label { text = "SYSTEM MONITOR", fontSize = 12,
                        fontColor = {90, 200, 255, 255}, fontWeight = "bold" },
                    UI.Panel { flexGrow = 1 },
                    UI.Label { text = "REALTIME", fontSize = 8, fontColor = {100, 160, 200, 150} },
                },
            },
            -- 电力
            self:_makeGaugeRow("⚡", "电力", self.powerBar, self.powerLabel),
            self.powerDetailLabel,
            -- 温度
            self:_makeGaugeRow("🌡", "温度", self.tempBar, self.tempLabel),
            self.tempDetailLabel,
            -- 算力
            self:_makeGaugeRow("💻", "算力", self.computeBar, self.computeLabel),
            self.computeDetailLabel,
            -- 分隔
            UI.Panel { width = "100%", height = 1, backgroundColor = "rgba(60,160,220,0.2)", marginTop = 6, marginBottom = 6 },
            -- 警告
            self.warningLabel,
        },
    }

    self.root = UI.Panel {
        id = "hubUI",
        width = "100%", height = "100%",
        justifyContent = "center", alignItems = "center",
        backgroundColor = "rgba(0, 0, 0, 0.55)",
        children = {
            UI.Panel {
                width = "60%", height = "70%",
                minWidth = 480, minHeight = 420,
                backgroundColor = bgDark,
                borderRadius = 8, borderWidth = 2, borderColor = lineColor,
                flexDirection = "row",
                children = {
                    -- 左侧：房屋正视图 + 基础数据
                    UI.Panel {
                        width = "42%", height = "100%",
                        flexDirection = "column", alignItems = "center",
                        paddingTop = 16, paddingBottom = 12, paddingLeft = 14, paddingRight = 14,
                        borderRightWidth = 1, borderColor = lineDim,
                        children = {
                            UI.Label {
                                text = "[ 控制中枢 ]", fontSize = 20,
                                fontColor = { 0, 220, 255, 255 }, textAlign = "center", marginBottom = 10,
                            },
                            -- 房屋正视图
                            UI.Panel {
                                width = "90%", flexGrow = 1,
                                backgroundColor = "rgba(0, 20, 40, 0.8)",
                                borderRadius = 4, borderWidth = 1, borderColor = lineDim,
                                flexDirection = "column", alignItems = "center", justifyContent = "flex-end",
                                paddingBottom = 8, paddingTop = 8, marginBottom = 10,
                                children = {
                                    UI.Label {
                                        text = "FRONT ELEVATION", fontSize = 9,
                                        fontColor = { 0, 160, 200, 150 }, textAlign = "center",
                                        position = "absolute", top = 5, left = 0, right = 0,
                                    },
                                    UI.Label {
                                        text = "/‾‾‾‾‾‾‾‾‾‾‾‾\\", fontSize = 16,
                                        fontColor = { 0, 220, 255, 200 }, textAlign = "center", marginBottom = 0,
                                    },
                                    UI.Panel {
                                        width = "60%", height = "55%",
                                        backgroundColor = "rgba(0, 0, 0, 0)",
                                        borderWidth = 2, borderColor = lineColor,
                                        flexDirection = "row", justifyContent = "space-around", alignItems = "center",
                                        paddingLeft = 6, paddingRight = 6,
                                        children = {
                                            UI.Panel {
                                                width = "25%", aspectRatio = 1.0,
                                                backgroundColor = "rgba(0,0,0,0)",
                                                borderWidth = 1, borderColor = lineColor,
                                                justifyContent = "center", alignItems = "center",
                                                children = { UI.Label { text = "+", fontSize = 12, fontColor = {0,200,240,160} } },
                                            },
                                            UI.Panel {
                                                width = "22%", height = "70%",
                                                backgroundColor = "rgba(0,0,0,0)",
                                                borderWidth = 1, borderColor = lineColor,
                                                alignSelf = "flex-end",
                                                justifyContent = "center", alignItems = "center",
                                                children = {
                                                    UI.Label {
                                                        text = "o", fontSize = 9,
                                                        fontColor = {0,200,240,160},
                                                        position = "absolute", right = 3, top = "40%",
                                                    },
                                                },
                                            },
                                            UI.Panel {
                                                width = "25%", aspectRatio = 1.0,
                                                backgroundColor = "rgba(0,0,0,0)",
                                                borderWidth = 1, borderColor = lineColor,
                                                justifyContent = "center", alignItems = "center",
                                                children = { UI.Label { text = "+", fontSize = 12, fontColor = {0,200,240,160} } },
                                            },
                                        },
                                    },
                                    UI.Panel { width = "70%", height = 2, backgroundColor = lineColor, marginTop = 0 },
                                },
                            },
                            -- 基础数据
                            self:_buildDataPanel(),
                            UI.Label {
                                text = "[ 按 F 关闭 ]", fontSize = 12,
                                fontColor = { 100, 130, 150, 180 }, textAlign = "center", marginTop = 6,
                            },
                        },
                    },
                    -- 右侧：系统监控仪表
                    UI.Panel {
                        width = "58%", height = "100%",
                        flexDirection = "column",
                        paddingTop = 16, paddingBottom = 12, paddingLeft = 14, paddingRight = 14,
                        children = {
                            monitorPanel,
                        },
                    },
                },
            },
        },
    }

    UI.SetRoot(self.root)
end

--- 构建数据面板（海拔、速度、区域）
function M:_buildDataPanel()
    local alt = self.roomMgr and self.roomMgr.currentAltitude or 50
    local spd = self.roomMgr and self.roomMgr.ascentSpeed or 2.0
    local altText = string.format("%.0f", alt)
    local speedText = string.format("%.1f", spd)

    local zoneText = "海洋上空"
    if alt < 100 then
        zoneText = "低空 - 海面可见"
    elseif alt < 500 then
        zoneText = "中空 - 云层之间"
    elseif alt < 2000 then
        zoneText = "高空 - 云海之上"
    elseif alt < 10000 then
        zoneText = "平流层 - 天际边缘"
    else
        zoneText = "太空边缘 - 无尽天际"
    end

    return UI.Panel {
        width = "100%", flexDirection = "row", justifyContent = "space-around", flexWrap = "wrap",
        children = {
            UI.Panel {
                flexDirection = "column", alignItems = "center", marginBottom = 4,
                children = {
                    UI.Label { text = "海拔", fontSize = 10, fontColor = {100,170,200,200}, marginBottom = 1 },
                    UI.Label { text = altText .. " m", fontSize = 18, fontColor = {0,255,180,255} },
                },
            },
            UI.Panel {
                flexDirection = "column", alignItems = "center", marginBottom = 4,
                children = {
                    UI.Label { text = "速度", fontSize = 10, fontColor = {100,170,200,200}, marginBottom = 1 },
                    UI.Label { text = speedText .. " m/s", fontSize = 18, fontColor = {180,220,255,255} },
                },
            },
            UI.Panel {
                flexDirection = "column", alignItems = "center", marginBottom = 4,
                children = {
                    UI.Label { text = "区域", fontSize = 10, fontColor = {100,170,200,200}, marginBottom = 1 },
                    UI.Label { text = zoneText, fontSize = 13, fontColor = {200,200,200,220} },
                },
            },
        },
    }
end

--- 刷新仪表数据
function M:_refreshGauges()
    if not self.simTick then return end
    if not self.powerBar then return end

    -- 电力
    local gen, demand, surplus = self.simTick:getPowerData()
    local powerMax = math.max(gen, demand, 1)
    self.powerBar.max   = powerMax
    self.powerBar.value = gen
    self.powerLabel.text = string.format("%.0f / %.0f kW", gen, demand)
    self.powerDetailLabel.text = string.format("发电 %.0fkW  需求 %.0fkW  盈余 %.0fkW", gen, demand, surplus)

    if surplus < 0 then
        self.powerBar.fillColor = "#E05050"
    elseif surplus < gen * 0.2 then
        self.powerBar.fillColor = "#F0C040"
    else
        self.powerBar.fillColor = "#50C878"
    end

    -- 温度
    local roomTemp, heat, cooling = self.simTick:getThermalData()
    self.tempBar.value = math.min(roomTemp, 80)
    self.tempLabel.text = string.format("%.1f°C", roomTemp)
    self.tempDetailLabel.text = string.format("产热 %.0fkW  散热 %.0fkW", heat, cooling)

    if roomTemp > 55 then
        self.tempBar.fillColor = "#E03030"
    elseif roomTemp > 40 then
        self.tempBar.fillColor = "#E09040"
    else
        self.tempBar.fillColor = "#50B060"
    end

    -- 算力
    local compute, raw, efficiency = self.simTick:getComputeData()
    local compMax = math.max(raw, compute, 1)
    self.computeBar.max   = compMax
    self.computeBar.value = compute
    self.computeLabel.text = string.format("%.0f GHz", compute)
    self.computeDetailLabel.text = string.format("原始 %.0fGHz  效率 %.0f%%", raw, efficiency * 100)

    -- 警告
    local warnings = {}
    if surplus < 0 then table.insert(warnings, "⚠ 电力不足!") end
    if roomTemp > 45 then table.insert(warnings, "⚠ 温度过高!") end
    if efficiency < 0.5 and raw > 0 then table.insert(warnings, "⚠ 算力效率低!") end
    self.warningLabel.text = table.concat(warnings, "  ")
end

--- 每帧更新（刷新系统监控仪表）
function M:update(dt)
    if not self.open then return end
    self:_refreshGauges()
end

function M:hide()
    self.open = false
    self.root = nil
    self.powerBar = nil
    self.powerLabel = nil
    self.tempBar = nil
    self.tempLabel = nil
    self.computeBar = nil
    self.computeLabel = nil
    self.warningLabel = nil
    self.powerDetailLabel = nil
    self.tempDetailLabel = nil
    self.computeDetailLabel = nil
    EventBus.emit("hub_closed")
end

return M
