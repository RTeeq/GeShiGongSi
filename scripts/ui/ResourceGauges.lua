-- ============================================================================
-- ResourceGauges.lua — 左下角资源仪表面板
-- 显示 电力(⚡)、温度(🌡)、算力(💻) 三项实时数据
-- ============================================================================

local UI = require("urhox-libs/UI")

---@class ResourceGauges
local M = {}
M.__index = M

function M.new()
    local self = setmetatable({}, M)

    local panelBg     = "rgba(10, 15, 25, 0.82)"
    local panelBorder = "rgba(60, 70, 90, 0.6)"

    -- 电力条
    self.powerBar = UI.ProgressBar {
        value = 0, max = 100,
        height = 10, width = "100%",
        fillColor = "#F0C040", backgroundColor = "rgba(60,50,10,0.8)",
        borderRadius = 3,
    }
    self.powerLabel = UI.Label {
        text = "0 / 0 kW", fontSize = 9,
        fontColor = {240,200,80,220},
    }

    -- 温度条
    self.tempBar = UI.ProgressBar {
        value = 15, max = 80,
        height = 10, width = "100%",
        fillColor = "#E06040", backgroundColor = "rgba(60,20,10,0.8)",
        borderRadius = 3,
    }
    self.tempLabel = UI.Label {
        text = "15°C", fontSize = 9,
        fontColor = {220,120,80,220},
    }

    -- 算力条
    self.computeBar = UI.ProgressBar {
        value = 0, max = 100,
        height = 10, width = "100%",
        fillColor = "#40C0E0", backgroundColor = "rgba(10,40,60,0.8)",
        borderRadius = 3,
    }
    self.computeLabel = UI.Label {
        text = "0 GHz", fontSize = 9,
        fontColor = {80,200,230,220},
    }

    -- 警告标签
    self.warningLabel = UI.Label {
        text = "", fontSize = 10,
        fontColor = {255,100,80,240},
    }

    -- 组装面板
    self.element = UI.Panel {
        position = "absolute",
        bottom = 80,
        left = 10,
        width = 170,
        backgroundColor = panelBg,
        borderRadius = 8,
        borderWidth = 1,
        borderColor = panelBorder,
        flexDirection = "column",
        paddingTop = 8, paddingBottom = 8, paddingLeft = 10, paddingRight = 10,
        pointerEvents = "box-none",
        children = {
            -- 标题
            UI.Label {
                text = "系统监控", fontSize = 11,
                fontColor = {180,200,220,200}, marginBottom = 6,
            },
            -- 电力行
            self:makeRow("⚡", self.powerBar, self.powerLabel),
            -- 温度行
            self:makeRow("🌡", self.tempBar, self.tempLabel),
            -- 算力行
            self:makeRow("💻", self.computeBar, self.computeLabel),
            -- 警告
            self.warningLabel,
        },
    }

    return self
end

--- 构造一行仪表：icon + bar + label
function M:makeRow(icon, bar, label)
    return UI.Panel {
        flexDirection = "column", marginBottom = 5, width = "100%",
        children = {
            UI.Panel {
                flexDirection = "row", alignItems = "center", marginBottom = 2,
                children = {
                    UI.Label { text = icon, fontSize = 11, width = 18 },
                    UI.Panel { flexGrow = 1, flexShrink = 1, children = { bar } },
                },
            },
            UI.Panel {
                flexDirection = "row", justifyContent = "flex-end",
                children = { label },
            },
        },
    }
end

--- 返回 UI 元素
function M:getElement()
    return self.element
end

--- 每帧更新（从 SimulationTick 读取数据）
---@param simTick table SimulationTick 实例
function M:update(simTick)
    if not simTick then return end

    -- 电力
    local gen, demand, surplus = simTick:getPowerData()
    local powerMax = math.max(gen, demand, 1)
    self.powerBar.max   = powerMax
    self.powerBar.value = gen
    self.powerLabel.text = string.format("%.0f / %.0f kW", gen, demand)

    -- 根据盈余着色
    if surplus < 0 then
        self.powerBar.fillColor = "#E05050"   -- 缺电：红色
    elseif surplus < gen * 0.2 then
        self.powerBar.fillColor = "#F0C040"   -- 富余少：黄色
    else
        self.powerBar.fillColor = "#50C878"   -- 充足：绿色
    end

    -- 温度
    local roomTemp, heat, cooling = simTick:getThermalData()
    self.tempBar.value = math.min(roomTemp, 80)
    self.tempLabel.text = string.format("%.1f°C", roomTemp)

    -- 根据温度着色
    if roomTemp > 55 then
        self.tempBar.fillColor = "#E03030"    -- 危险高温
    elseif roomTemp > 40 then
        self.tempBar.fillColor = "#E09040"    -- 偏高
    else
        self.tempBar.fillColor = "#50B060"    -- 正常
    end

    -- 算力
    local compute, raw, efficiency = simTick:getComputeData()
    local compMax = math.max(raw, compute, 1)
    self.computeBar.max   = compMax
    self.computeBar.value = compute
    self.computeLabel.text = string.format("%.0f GHz (%.0f%%)", compute, efficiency * 100)

    -- 警告
    local warnings = {}
    if surplus < 0 then
        table.insert(warnings, "⚠ 电力不足!")
    end
    if roomTemp > 45 then
        table.insert(warnings, "⚠ 过热!")
    end
    self.warningLabel.text = table.concat(warnings, " ")
end

return M
