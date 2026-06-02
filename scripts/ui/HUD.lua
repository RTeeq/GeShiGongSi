-- ============================================================================
-- HUD.lua — 左上角角色面板（HP/SP/EXP）+ 海拔显示 + 互动提示
-- ============================================================================

local UI = require("urhox-libs/UI")

---@class HUD
local HUD = {}
HUD.__index = HUD

---@param stats PlayerStats
---@return HUD
function HUD.new(stats)
    local self = setmetatable({}, HUD)
    self.stats = stats

    local panelBg = "rgba(10, 15, 25, 0.82)"
    local panelBorder = "rgba(60, 70, 90, 0.6)"

    -- 进度条
    self.hpBar = UI.ProgressBar {
        value = stats.hp, max = stats.maxHp,
        height = 10, width = "100%",
        fillColor = "#E05050", backgroundColor = "rgba(60,20,20,0.8)",
        borderRadius = 3, marginBottom = 3,
    }
    self.staminaBar = UI.ProgressBar {
        value = stats.stamina, max = stats.maxStamina,
        height = 8, width = "100%",
        fillColor = "#50C878", backgroundColor = "rgba(20,50,20,0.8)",
        borderRadius = 3, marginBottom = 3,
    }
    self.expBar = UI.ProgressBar {
        value = stats.exp, max = stats.maxExp,
        height = 6, width = "100%",
        fillColor = "#6090E0", backgroundColor = "rgba(20,20,50,0.8)",
        borderRadius = 3,
    }

    -- 角色面板
    self.panel = UI.Panel {
        position = "absolute", top = 10, left = 10, width = 160,
        backgroundColor = panelBg, borderRadius = 8,
        borderWidth = 1, borderColor = panelBorder,
        flexDirection = "column",
        paddingTop = 8, paddingBottom = 8, paddingLeft = 10, paddingRight = 10,
        children = {
            UI.Panel {
                flexDirection = "row", alignItems = "center", marginBottom = 6,
                children = {
                    UI.Panel {
                        width = 32, height = 32, borderRadius = 16,
                        backgroundColor = "rgba(100,80,60,0.8)",
                        borderWidth = 2, borderColor = "rgba(200,180,100,0.7)",
                        justifyContent = "center", alignItems = "center", marginRight = 8,
                        children = { UI.Label { text = "🐦", fontSize = 16 } },
                    },
                    UI.Panel {
                        flexDirection = "column", flexShrink = 1,
                        children = {
                            UI.Label { text = stats.name, fontSize = 15, fontColor = {255,255,255,255}, marginBottom = 2 },
                            UI.Label { text = "Lv." .. stats.level, fontSize = 11, fontColor = {180,200,220,180} },
                        },
                    },
                },
            },
            -- HP
            UI.Panel { flexDirection = "row", alignItems = "center", marginBottom = 2, children = {
                UI.Label { text = "HP", fontSize = 9, fontColor = {220,100,100,200}, width = 22 },
                UI.Panel { flexGrow = 1, children = { self.hpBar } },
            }},
            -- SP
            UI.Panel { flexDirection = "row", alignItems = "center", marginBottom = 2, children = {
                UI.Label { text = "SP", fontSize = 9, fontColor = {100,200,120,200}, width = 22 },
                UI.Panel { flexGrow = 1, children = { self.staminaBar } },
            }},
            -- EXP
            UI.Panel { flexDirection = "row", alignItems = "center", children = {
                UI.Label { text = "EX", fontSize = 9, fontColor = {100,140,220,200}, width = 22 },
                UI.Panel { flexGrow = 1, children = { self.expBar } },
            }},
        },
    }

    -- 海拔标签
    self.altitudeLabel = UI.Label {
        text = "海拔: 50m", fontSize = 13,
        fontColor = {180,230,255,200},
        position = "absolute", top = 8, right = 14,
        textStroke = { width = 1, color = "#000000" },
    }

    -- 互动提示（屏幕中间偏上固定位置，角色头顶附近）
    self.promptLabel = UI.Label {
        text = "", fontSize = 16,
        fontColor = {255,255,220,230}, textAlign = "center",
        position = "absolute", top = "50%", left = "50%",
        width = 300,
        marginLeft = -150,  -- 水平居中修正（width/2）
        textStroke = { width = 2, color = "#000000" },
    }
    -- 无文本时默认隐藏
    self.promptLabel.display = "none"

    return self
end

--- 每帧更新
---@param altitude number
---@param promptText string
function HUD:update(altitude, promptText)
    self.hpBar.value = self.stats.hp
    self.staminaBar.value = self.stats.stamina
    self.expBar.value = self.stats.exp
    self.altitudeLabel.text = string.format("海拔: %.0fm", altitude)

    if promptText and promptText ~= "" then
        self.promptLabel.text = promptText
        self.promptLabel.display = "flex"
    else
        self.promptLabel.text = ""
        self.promptLabel.display = "none"
    end
end

--- 返回需要添加到根 UI 的子元素列表（完整）
---@return table[]
function HUD:getElements()
    return { self.panel, self.altitudeLabel, self.promptLabel }
end

--- 只返回互动提示元素（不含角色面板和海拔）
---@return table[]
function HUD:getPromptElements()
    return { self.promptLabel }
end

return HUD
