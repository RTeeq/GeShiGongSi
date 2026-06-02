-- ============================================================================
-- ui/ResourceHUD.lua — A/P 资源 HUD（右上角常驻显示）
-- 显示 A/P 储量、净收入速率、活跃物理大模型数
-- ============================================================================

local UI = require("urhox-libs/UI")

---@class ResourceHUD
local M = {}
M.__index = M

--- @param simTick table SimulationTick 实例（提供 getEconomyData）
function M.new(simTick)
    local self = setmetatable({}, M)
    self.simTick = simTick

    -- 可更新的标签
    self.labelA = UI.Label {
        text = "A: 0", fontSize = 13,
        fontColor = {120, 220, 255, 240},
    }
    self.labelP = UI.Label {
        text = "P: 0", fontSize = 13,
        fontColor = {255, 200, 80, 240},
    }
    self.labelRateA = UI.Label {
        text = "+0.0/s", fontSize = 10,
        fontColor = {100, 180, 220, 180},
    }
    self.labelRateP = UI.Label {
        text = "+0.0/s", fontSize = 10,
        fontColor = {220, 170, 60, 180},
    }
    self.labelModels = UI.Label {
        text = "", fontSize = 10,
        fontColor = {180, 160, 220, 180},
    }

    self.panel = UI.Panel {
        position = "absolute", top = 10, right = 10,
        backgroundColor = "rgba(10, 15, 28, 0.82)",
        borderRadius = 8,
        borderWidth = 1,
        borderColor = "rgba(60, 120, 180, 0.5)",
        paddingTop = 6, paddingBottom = 6,
        paddingLeft = 10, paddingRight = 10,
        flexDirection = "column",
        alignItems = "flex-end",
        children = {
            -- A 行
            UI.Panel {
                flexDirection = "row", alignItems = "center",
                marginBottom = 2,
                children = {
                    UI.Label {
                        text = "⚗️", fontSize = 12,
                        marginRight = 4,
                    },
                    self.labelA,
                    UI.Panel { width = 6, height = 1 },
                    self.labelRateA,
                },
            },
            -- P 行
            UI.Panel {
                flexDirection = "row", alignItems = "center",
                marginBottom = 2,
                children = {
                    UI.Label {
                        text = "⚡", fontSize = 12,
                        marginRight = 4,
                    },
                    self.labelP,
                    UI.Panel { width = 6, height = 1 },
                    self.labelRateP,
                },
            },
            -- 模型行
            self.labelModels,
        },
    }

    return self
end

--- 格式化速率：+1.5/s 或 -0.3/s
local function fmtRate(v)
    if v >= 0 then
        return string.format("+%.1f/s", v)
    else
        return string.format("%.1f/s", v)
    end
end

--- 每帧更新标签文本
function M:update()
    local data = self.simTick:getEconomyData()
    if not data then return end

    self.labelA.text = string.format("A: %.0f", data.amountA)
    self.labelP.text = string.format("P: %.0f", data.amountP)
    self.labelRateA.text = fmtRate(data.rateA)
    self.labelRateP.text = fmtRate(data.rateP)

    -- 速率颜色
    self.labelRateA.fontColor = data.rateA >= 0
        and {100, 220, 160, 200} or {255, 100, 80, 200}
    self.labelRateP.fontColor = data.rateP >= 0
        and {220, 200, 80, 200} or {255, 100, 80, 200}

    -- 活跃模型
    if data.activeModels and data.activeModels > 0 then
        self.labelModels.text = string.format("🖥️ 模型×%d", data.activeModels)
        self.labelModels.display = "flex"
    else
        self.labelModels.text = ""
        self.labelModels.display = "none"
    end
end

function M:getElement()
    return self.panel
end

return M
