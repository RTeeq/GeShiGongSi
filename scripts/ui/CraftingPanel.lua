-- ============================================================================
-- CraftingPanel.lua — 合成面板 (K 键切换)
-- 左侧：分层级 Tab 配方列表
-- 右侧：选中配方详情 + 材料需求 + 合成按钮
-- 底部：合成队列进度条
-- ============================================================================

local UI            = require("urhox-libs/UI")
local ItemDB        = require("crafting.ItemDB")
local RecipeDB      = require("crafting.RecipeDB")

---@class CraftingPanel
local CraftingPanel = {}
CraftingPanel.__index = CraftingPanel

-- 颜色方案
local C = {
    panelBg     = "rgba(10, 15, 25, 0.92)",
    panelBorder = "rgba(60, 70, 90, 0.6)",
    tabActive   = "rgba(60, 80, 140, 0.8)",
    tabNormal   = "rgba(30, 35, 50, 0.8)",
    recipeBg    = "rgba(25, 30, 45, 0.8)",
    recipeHover = "rgba(40, 50, 70, 0.8)",
    recipeSel   = "rgba(50, 70, 120, 0.9)",
    detailBg    = "rgba(15, 20, 35, 0.8)",
    matEnough   = {100, 220, 120, 255},
    matMissing  = {220, 100, 100, 255},
    gold        = {200, 180, 100, 255},
    white       = {220, 220, 230, 255},
    dim         = {120, 130, 150, 170},
    green       = {100, 220, 120, 255},
    red         = {220, 100, 100, 255},
    blue        = {100, 160, 255, 255},
    cyan        = {80, 200, 220, 255},
    queueBg     = "rgba(20, 25, 40, 0.9)",
    progressBg  = "rgba(40, 40, 60, 0.8)",
    progressFill = "rgba(80, 160, 255, 0.9)",
    section     = "rgba(80, 80, 100, 0.4)",
}

-- Tier Tab 配置
local TIER_TABS = {
    { id = "component",  label = "元件",  tier = ItemDB.Tier.COMPONENT },
    { id = "part",       label = "部件",  tier = ItemDB.Tier.PART },
    { id = "module",     label = "模块",  tier = ItemDB.Tier.MODULE },
    { id = "device",     label = "设备",  tier = ItemDB.Tier.DEVICE },
}

---@param craftEngine table CraftingEngine 实例
---@param craftQueue table CraftingQueue 实例
---@param inventory table Inventory 实例
---@return CraftingPanel
function CraftingPanel.new(craftEngine, craftQueue, inventory)
    local self = setmetatable({}, CraftingPanel)
    self.craftEngine = craftEngine
    self.craftQueue = craftQueue
    self.inventory = inventory
    self.visible = false
    self.currentTier = TIER_TABS[1].tier
    self.selectedRecipeId = nil

    self:_build()
    return self
end

function CraftingPanel:_build()
    -- ---- Tier Tab 按钮 ----
    self.tabButtons = {}
    local tabChildren = {}
    for _, tabDef in ipairs(TIER_TABS) do
        local tabBtn = UI.Button {
            text = tabDef.label, fontSize = 12,
            paddingLeft = 10, paddingRight = 10, paddingTop = 5, paddingBottom = 5,
            backgroundColor = tabDef.tier == self.currentTier and C.tabActive or C.tabNormal,
            borderRadius = 4,
            onClick = function()
                self:_switchTier(tabDef.tier)
            end,
        }
        self.tabButtons[tabDef.tier] = tabBtn
        tabChildren[#tabChildren + 1] = tabBtn
    end

    -- ---- 配方列表（左侧，动态重建） ----
    self.recipeListContainer = UI.Panel {
        flexDirection = "column", flexGrow = 1, flexBasis = 0, gap = 2,
    }

    -- ---- 详情面板（右侧） ----
    self.detailTitle = UI.Label {
        text = "选择一个配方", fontSize = 16, fontColor = C.gold, marginBottom = 8,
    }
    self.detailIcon = UI.Label {
        text = "", fontSize = 32, textAlign = "center", marginBottom = 6,
    }
    self.detailDesc = UI.Label {
        text = "", fontSize = 11, fontColor = C.dim, whiteSpace = "normal", marginBottom = 10,
    }
    self.materialListContainer = UI.Panel {
        flexDirection = "column", gap = 4, marginBottom = 10,
    }
    self.craftTimeLabel = UI.Label {
        text = "", fontSize = 12, fontColor = C.cyan, marginBottom = 6,
    }
    self.craftButton = UI.Button {
        text = "加入合成队列", fontSize = 13,
        variant = "primary",
        paddingTop = 8, paddingBottom = 8,
        width = "100%",
        disabled = true,
        onClick = function()
            self:_onCraft()
        end,
    }
    self.craftStatusLabel = UI.Label {
        text = "", fontSize = 11, fontColor = C.dim, textAlign = "center", marginTop = 4,
    }

    -- ---- 合成队列（底部） ----
    self.queueContainer = UI.Panel {
        flexDirection = "column", gap = 4,
    }
    self.queueTitle = UI.Label {
        text = "合成队列 (0/5)", fontSize = 13, fontColor = C.cyan, marginBottom = 4,
    }

    -- ---- 组装面板 ----
    self.panel = UI.Panel {
        position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        backgroundColor = "rgba(0, 0, 0, 0.5)",
        justifyContent = "center", alignItems = "center",
        onClick = function(widget, event)
            self:hide()
        end,
        children = {
            UI.Panel {
                width = "88%", maxWidth = 780, minWidth = 440,
                maxHeight = "92%",
                backgroundColor = C.panelBg, borderRadius = 10,
                borderWidth = 1, borderColor = C.panelBorder,
                flexDirection = "column",
                paddingTop = 12, paddingBottom = 12, paddingLeft = 14, paddingRight = 14,
                onClick = function(widget, event)
                    event:StopPropagation()
                end,
                children = {
                    -- 标题栏
                    UI.Panel {
                        flexDirection = "row", justifyContent = "space-between",
                        alignItems = "center", marginBottom = 8,
                        children = {
                            UI.Label { text = "🔧 合成工坊", fontSize = 17, fontColor = C.gold },
                            UI.Label { text = "K 关闭", fontSize = 11, fontColor = C.dim },
                        },
                    },
                    -- Tier Tab 栏
                    UI.Panel {
                        flexDirection = "row", gap = 4, marginBottom = 8,
                        children = tabChildren,
                    },
                    -- 主内容区（左配方列表 + 右详情）
                    UI.Panel {
                        flexDirection = "row", flexGrow = 1, flexBasis = 0, gap = 10,
                        children = {
                            -- 左：配方列表
                            UI.ScrollView {
                                flexGrow = 1, flexBasis = 0, scrollY = true, showScrollbar = true,
                                children = { self.recipeListContainer },
                            },
                            -- 分隔
                            UI.Panel { width = 1, backgroundColor = C.section },
                            -- 右：详情
                            UI.Panel {
                                width = 240, flexShrink = 0, flexDirection = "column",
                                backgroundColor = C.detailBg, borderRadius = 6,
                                paddingTop = 10, paddingBottom = 10, paddingLeft = 10, paddingRight = 10,
                                children = {
                                    self.detailIcon,
                                    self.detailTitle,
                                    self.detailDesc,
                                    UI.Panel { width = "100%", height = 1, backgroundColor = C.section, marginBottom = 8 },
                                    UI.Label { text = "所需材料", fontSize = 13, fontColor = C.white, marginBottom = 4 },
                                    self.materialListContainer,
                                    self.craftTimeLabel,
                                    self.craftButton,
                                    self.craftStatusLabel,
                                },
                            },
                        },
                    },
                    -- 底部：合成队列
                    UI.Panel { width = "100%", height = 1, backgroundColor = C.section, marginTop = 8, marginBottom = 6 },
                    self.queueTitle,
                    self.queueContainer,
                },
            },
        },
    }

    -- 初始刷新
    self:_refreshRecipeList()
end

--- 切换层级 Tab
function CraftingPanel:_switchTier(tier)
    self.currentTier = tier
    self.selectedRecipeId = nil

    -- 更新 Tab 样式
    for t, btn in pairs(self.tabButtons) do
        btn:SetStyle({
            backgroundColor = (t == tier) and C.tabActive or C.tabNormal,
        })
    end

    self:_refreshRecipeList()
    self:_refreshDetail()
end

--- 刷新配方列表
function CraftingPanel:_refreshRecipeList()
    self.recipeListContainer:ClearChildren()

    local recipes = RecipeDB.getByTier(self.currentTier)
    for _, recipe in ipairs(recipes) do
        local tmpl = ItemDB.get(recipe.outputId)
        if tmpl then
            local canCraft, _ = RecipeDB.canCraft(self.inventory, recipe.outputId)
            local outputId = recipe.outputId

            local statusIcon = canCraft and "✅" or "❌"
            local nameColor = canCraft and C.green or C.white

            local row = UI.Panel {
                flexDirection = "row", alignItems = "center",
                paddingTop = 6, paddingBottom = 6, paddingLeft = 8, paddingRight = 8,
                backgroundColor = (outputId == self.selectedRecipeId) and C.recipeSel or C.recipeBg,
                borderRadius = 4, marginBottom = 2,
                children = {
                    UI.Label {
                        text = tmpl.icon, fontSize = 18, width = 28, textAlign = "center",
                        pointerEvents = "none",
                    },
                    UI.Panel {
                        flexDirection = "column", flexGrow = 1, marginLeft = 6,
                        children = {
                            UI.Label {
                                text = tmpl.name .. (recipe.outputQty > 1 and (" ×" .. recipe.outputQty) or ""),
                                fontSize = 13, fontColor = nameColor, pointerEvents = "none",
                            },
                            UI.Label {
                                text = string.format("%.1fs", recipe.craftTime),
                                fontSize = 10, fontColor = C.dim, pointerEvents = "none",
                            },
                        },
                    },
                    UI.Label {
                        text = statusIcon, fontSize = 14, pointerEvents = "none",
                    },
                },
                onClick = function()
                    self:_selectRecipe(outputId)
                end,
                onPointerEnter = function(event, widget)
                    if outputId ~= self.selectedRecipeId then
                        widget:SetStyle({ backgroundColor = C.recipeHover })
                    end
                end,
                onPointerLeave = function(event, widget)
                    if outputId ~= self.selectedRecipeId then
                        widget:SetStyle({ backgroundColor = C.recipeBg })
                    end
                end,
            }
            self.recipeListContainer:AddChild(row)
        end
    end
end

--- 选择配方
function CraftingPanel:_selectRecipe(outputId)
    self.selectedRecipeId = outputId
    self:_refreshRecipeList()
    self:_refreshDetail()
end

--- 刷新详情面板
function CraftingPanel:_refreshDetail()
    if not self.selectedRecipeId then
        self.detailTitle:SetText("选择一个配方")
        self.detailIcon:SetText("")
        self.detailDesc:SetText("")
        self.materialListContainer:ClearChildren()
        self.craftTimeLabel:SetText("")
        self.craftButton:SetDisabled(true)
        self.craftStatusLabel:SetText("")
        return
    end

    local status = self.craftEngine:getRecipeStatus(self.selectedRecipeId)
    if not status then return end

    self.detailIcon:SetText(status.outputIcon)
    self.detailTitle:SetText(status.outputName ..
        (status.outputQty > 1 and (" ×" .. status.outputQty) or ""))

    local tmpl = ItemDB.get(self.selectedRecipeId)
    self.detailDesc:SetText(tmpl and tmpl.desc or "")

    -- 材料列表
    self.materialListContainer:ClearChildren()
    for _, mat in ipairs(status.inputs) do
        local matColor = mat.enough and C.matEnough or C.matMissing
        local matRow = UI.Panel {
            flexDirection = "row", alignItems = "center", marginBottom = 2,
            children = {
                UI.Label {
                    text = mat.icon, fontSize = 14, width = 22, textAlign = "center",
                },
                UI.Label {
                    text = mat.name, fontSize = 12, fontColor = C.white,
                    flexGrow = 1, marginLeft = 4,
                },
                UI.Label {
                    text = mat.have .. "/" .. mat.need,
                    fontSize = 12, fontColor = matColor,
                },
            },
        }
        self.materialListContainer:AddChild(matRow)
    end

    self.craftTimeLabel:SetText("⏱ 制作时间: " .. string.format("%.1fs", status.craftTime))

    -- 合成按钮状态
    local queueFull = self.craftQueue:isFull()
    local canDo = status.canCraft and not queueFull
    self.craftButton:SetDisabled(not canDo)

    if queueFull then
        self.craftStatusLabel:SetText("队列已满 (最多5个)")
        self.craftStatusLabel:SetFontColor(C.red)
    elseif not status.canCraft then
        self.craftStatusLabel:SetText("材料不足")
        self.craftStatusLabel:SetFontColor(C.red)
    else
        self.craftStatusLabel:SetText("可以合成")
        self.craftStatusLabel:SetFontColor(C.green)
    end
end

--- 点击合成按钮
function CraftingPanel:_onCraft()
    if not self.selectedRecipeId then return end

    local ok, reason = self.craftQueue:enqueue(self.selectedRecipeId)
    if ok then
        self.craftStatusLabel:SetText("已加入队列!")
        self.craftStatusLabel:SetFontColor(C.green)
    else
        local msgs = {
            queue_full = "队列已满",
            no_recipe = "配方不存在",
            missing_materials = "材料不足",
            remove_failed = "扣除材料失败",
        }
        self.craftStatusLabel:SetText(msgs[reason] or "合成失败")
        self.craftStatusLabel:SetFontColor(C.red)
    end

    -- 刷新（材料已扣除）
    self:_refreshRecipeList()
    self:_refreshDetail()
    self:_refreshQueue()
end

--- 刷新合成队列显示
function CraftingPanel:_refreshQueue()
    self.queueContainer:ClearChildren()

    local queueStatus = self.craftQueue:getStatus()
    self.queueTitle:SetText("合成队列 (" .. queueStatus.count .. "/" .. queueStatus.max .. ")")

    for i, task in ipairs(queueStatus.items) do
        local progressPct = math.floor(task.progress * 100)
        local taskIdx = i

        local queueRow = UI.Panel {
            flexDirection = "row", alignItems = "center", gap = 6,
            paddingTop = 4, paddingBottom = 4, paddingLeft = 6, paddingRight = 6,
            backgroundColor = C.queueBg, borderRadius = 4,
            children = {
                -- 图标+名称
                UI.Label {
                    text = task.outputIcon, fontSize = 14, width = 22, textAlign = "center",
                },
                UI.Label {
                    text = task.outputName ..
                        (task.outputQty > 1 and (" ×" .. task.outputQty) or ""),
                    fontSize = 12, fontColor = C.white, flexGrow = 1,
                },
                -- 进度条
                UI.Panel {
                    width = 100, height = 14,
                    backgroundColor = C.progressBg, borderRadius = 7,
                    overflow = "hidden",
                    children = {
                        UI.Panel {
                            width = tostring(math.max(1, progressPct)) .. "%",
                            height = "100%",
                            backgroundColor = C.progressFill, borderRadius = 7,
                        },
                    },
                },
                -- 进度文字
                UI.Label {
                    text = progressPct .. "%",
                    fontSize = 11, fontColor = C.cyan, width = 36, textAlign = "right",
                },
                -- 取消按钮
                UI.Button {
                    text = "✕", fontSize = 10,
                    paddingLeft = 4, paddingRight = 4, paddingTop = 2, paddingBottom = 2,
                    variant = "danger",
                    onClick = function()
                        self.craftQueue:cancel(taskIdx)
                        self:_refreshRecipeList()
                        self:_refreshDetail()
                        self:_refreshQueue()
                    end,
                },
            },
        }
        self.queueContainer:AddChild(queueRow)
    end

    if queueStatus.count == 0 then
        self.queueContainer:AddChild(UI.Label {
            text = "暂无合成任务", fontSize = 11, fontColor = C.dim, textAlign = "center",
        })
    end
end

--- 每帧更新
function CraftingPanel:update()
    -- 刷新详情（材料数量可能变化）
    self:_refreshDetail()
    -- 刷新队列（进度变化）
    self:_refreshQueue()
end

--- 切换显隐
function CraftingPanel:toggle()
    self.visible = not self.visible
    if self.visible then
        self:_refreshRecipeList()
        self:_refreshDetail()
        self:_refreshQueue()
    end
end

function CraftingPanel:isVisible()
    return self.visible
end

function CraftingPanel:show()
    self.visible = true
    self:_refreshRecipeList()
    self:_refreshDetail()
    self:_refreshQueue()
end

function CraftingPanel:hide()
    self.visible = false
end

---@return table
function CraftingPanel:getElement()
    return self.panel
end

return CraftingPanel
