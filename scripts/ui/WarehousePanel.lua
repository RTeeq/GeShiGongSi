-- ============================================================================
-- WarehousePanel.lua — 仓库面板 (I 键切换)
-- 左侧：仓库格子 40 槽 (8×5) 带拖放
-- 右侧：空间站商店（购买原材料，消耗 A 资源）
-- ============================================================================

local UI       = require("urhox-libs/UI")
local ItemDB   = require("crafting.ItemDB")
local EventBus = require("core.EventBus")

---@class WarehousePanel
local WarehousePanel = {}
WarehousePanel.__index = WarehousePanel

-- 颜色方案
local C = {
    panelBg     = "rgba(10, 15, 25, 0.92)",
    panelBorder = "rgba(60, 70, 90, 0.6)",
    slotBg      = "rgba(20, 20, 30, 0.75)",
    slotBorder  = "rgba(80, 80, 100, 0.6)",
    slotHover   = "rgba(60, 80, 120, 0.5)",
    slotSelect  = "rgba(100, 150, 255, 0.4)",
    shopBg      = "rgba(15, 20, 35, 0.8)",
    shopItem    = "rgba(25, 30, 45, 0.8)",
    shopHover   = "rgba(40, 50, 70, 0.8)",
    gold        = {200, 180, 100, 255},
    white       = {220, 220, 230, 255},
    dim         = {120, 130, 150, 170},
    green       = {100, 220, 120, 255},
    red         = {220, 100, 100, 255},
    blue        = {100, 160, 255, 255},
    section     = "rgba(80, 80, 100, 0.4)",
}

local WAREHOUSE_SLOTS = 40
local GRID_COLS = 8

---@param inventory table Inventory 实例
---@param economy table ResourceEconomy 实例
---@return WarehousePanel
function WarehousePanel.new(inventory, economy)
    local self = setmetatable({}, WarehousePanel)
    self.inventory = inventory
    self.economy = economy
    self.visible = false
    self.selectedSlot = nil  -- 选中的槽位（用于移动/交换）

    self:_build()
    return self
end

function WarehousePanel:_build()
    -- ---- 仓库格子 ----
    self.slotWidgets = {}
    self.slotLabels = {}
    local slotChildren = {}

    for i = 1, WAREHOUSE_SLOTS do
        local slotLabel = UI.Label {
            text = "", fontSize = 16, fontColor = C.white,
            textAlign = "center", pointerEvents = "none",
        }
        self.slotLabels[i] = slotLabel

        local slotIdx = i
        local slotWidget = UI.Panel {
            width = 42, height = 42,
            backgroundColor = C.slotBg,
            borderWidth = 1, borderColor = C.slotBorder, borderRadius = 4,
            justifyContent = "center", alignItems = "center",
            children = { slotLabel },
            onClick = function(widget)
                self:_onSlotClick(slotIdx)
            end,
            onPointerEnter = function(event, widget)
                if slotIdx ~= self.selectedSlot then
                    widget:SetStyle({ backgroundColor = C.slotHover })
                end
            end,
            onPointerLeave = function(event, widget)
                if slotIdx ~= self.selectedSlot then
                    widget:SetStyle({ backgroundColor = C.slotBg })
                end
            end,
        }
        self.slotWidgets[i] = slotWidget
        slotChildren[#slotChildren + 1] = slotWidget
    end

    self.warehouseCountLabel = UI.Label {
        text = "仓库 (0/" .. WAREHOUSE_SLOTS .. ")",
        fontSize = 14, fontColor = C.gold, textAlign = "center", marginBottom = 6,
    }

    -- 提示文字
    self.hintLabel = UI.Label {
        text = "点击选中物品，再点击目标位置移动",
        fontSize = 11, fontColor = C.dim, textAlign = "center", marginTop = 4,
    }

    -- ---- 商店（原材料购买） ----
    self.shopItemWidgets = {}
    self.shopPriceLabels = {}
    local shopChildren = {}

    local buyableItems = ItemDB.getBuyable()
    for idx, tmpl in ipairs(buyableItems) do
        local priceLabel = UI.Label {
            text = tmpl.buyPriceA .. "A",
            fontSize = 12, fontColor = C.green,
            pointerEvents = "none",
        }
        self.shopPriceLabels[idx] = priceLabel

        local itemTmpl = tmpl  -- closure capture
        local shopRow = UI.Panel {
            flexDirection = "row", alignItems = "center",
            paddingTop = 6, paddingBottom = 6, paddingLeft = 8, paddingRight = 8,
            backgroundColor = C.shopItem, borderRadius = 4, marginBottom = 3,
            children = {
                UI.Label {
                    text = tmpl.icon, fontSize = 18,
                    width = 28, textAlign = "center", pointerEvents = "none",
                },
                UI.Panel {
                    flexDirection = "column", flexGrow = 1, marginLeft = 6,
                    children = {
                        UI.Label {
                            text = tmpl.name, fontSize = 13, fontColor = C.white,
                            pointerEvents = "none",
                        },
                        UI.Label {
                            text = tmpl.desc or "", fontSize = 10, fontColor = C.dim,
                            pointerEvents = "none", whiteSpace = "normal",
                        },
                    },
                },
                priceLabel,
                UI.Button {
                    text = "购买", fontSize = 11,
                    paddingLeft = 8, paddingRight = 8, paddingTop = 3, paddingBottom = 3,
                    marginLeft = 6,
                    variant = "primary",
                    onClick = function()
                        self:_buyItem(itemTmpl)
                    end,
                },
            },
            onPointerEnter = function(event, widget)
                widget:SetStyle({ backgroundColor = C.shopHover })
            end,
            onPointerLeave = function(event, widget)
                widget:SetStyle({ backgroundColor = C.shopItem })
            end,
        }
        self.shopItemWidgets[idx] = shopRow
        shopChildren[#shopChildren + 1] = shopRow
    end

    -- 当前 A 资源显示
    self.resourceLabel = UI.Label {
        text = "A: 0",
        fontSize = 14, fontColor = C.green, textAlign = "right", marginBottom = 6,
    }

    -- ---- 组装面板 ----
    self.panel = UI.Panel {
        position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        backgroundColor = "rgba(0, 0, 0, 0.5)",
        justifyContent = "center", alignItems = "center",
        onClick = function(widget, event)
            -- 点击遮罩区域关闭
            self:hide()
        end,
        children = {
            UI.Panel {
                width = "85%", maxWidth = 720, minWidth = 400,
                maxHeight = "90%",
                backgroundColor = C.panelBg, borderRadius = 10,
                borderWidth = 1, borderColor = C.panelBorder,
                flexDirection = "column",
                paddingTop = 14, paddingBottom = 14, paddingLeft = 16, paddingRight = 16,
                onClick = function(widget, event)
                    -- 阻止冒泡到遮罩
                    event:StopPropagation()
                end,
                children = {
                    -- 标题栏
                    UI.Panel {
                        flexDirection = "row", justifyContent = "space-between",
                        alignItems = "center", marginBottom = 10,
                        children = {
                            UI.Label { text = "📦 仓库与商店", fontSize = 17, fontColor = C.gold },
                            UI.Label { text = "I 关闭", fontSize = 11, fontColor = C.dim },
                        },
                    },
                    -- 内容区（左仓库 + 右商店）
                    UI.Panel {
                        flexDirection = "row", flexGrow = 1, flexBasis = 0, gap = 12,
                        children = {
                            -- 左侧仓库
                            UI.Panel {
                                flexGrow = 1, flexBasis = 0, flexDirection = "column",
                                children = {
                                    self.warehouseCountLabel,
                                    UI.SimpleGrid { columns = GRID_COLS, gap = 3, children = slotChildren },
                                    self.hintLabel,
                                },
                            },
                            -- 分隔
                            UI.Panel { width = 1, backgroundColor = C.section },
                            -- 右侧商店
                            UI.Panel {
                                width = 240, flexDirection = "column", flexShrink = 0,
                                children = {
                                    UI.Panel {
                                        flexDirection = "row", justifyContent = "space-between",
                                        alignItems = "center", marginBottom = 6,
                                        children = {
                                            UI.Label { text = "🛒 空间站商店", fontSize = 14, fontColor = C.blue },
                                            self.resourceLabel,
                                        },
                                    },
                                    UI.ScrollView {
                                        flexGrow = 1, flexBasis = 0,
                                        scrollY = true, showScrollbar = true,
                                        children = shopChildren,
                                    },
                                },
                            },
                        },
                    },
                },
            },
        },
    }
end

--- 购买原材料
function WarehousePanel:_buyItem(tmpl)
    local ecoData = self.economy:getData()
    local price = tmpl.buyPriceA or 0

    if ecoData.amountA < price then
        self.hintLabel:SetText("A 资源不足！需要 " .. price .. " A")
        self.hintLabel:SetFontColor(C.red)
        return
    end

    if not self.inventory:hasSpace() then
        self.hintLabel:SetText("仓库已满！")
        self.hintLabel:SetFontColor(C.red)
        return
    end

    -- 扣除 A 资源
    self.economy:spend(price, 0)

    -- 添加物品
    local added = self.inventory:addItem(tmpl.id, 1)
    if added > 0 then
        self.hintLabel:SetText("购买成功: " .. tmpl.icon .. " " .. tmpl.name)
        self.hintLabel:SetFontColor(C.green)
        EventBus.emit("item_purchased", { itemId = tmpl.id, price = price })
    end

    self:_refreshSlots()
end

--- 槽位点击（选择/移动）
function WarehousePanel:_onSlotClick(index)
    if self.selectedSlot == nil then
        -- 没有选中：选中此槽
        local slot = self.inventory:getSlot("warehouse", index)
        if slot then
            self.selectedSlot = index
            self.slotWidgets[index]:SetStyle({
                backgroundColor = C.slotSelect,
                borderColor = "rgba(100, 150, 255, 0.8)",
            })
            local tmpl = ItemDB.get(slot.itemId)
            self.hintLabel:SetText("已选: " .. (tmpl and tmpl.icon or "") .. " " .. (tmpl and tmpl.name or slot.itemId) .. " ×" .. slot.quantity)
            self.hintLabel:SetFontColor(C.blue)
        end
    elseif self.selectedSlot == index then
        -- 再次点击同一槽：取消选择
        self:_clearSelection()
    else
        -- 点击另一个槽：执行移动/交换
        self.inventory:moveItem("warehouse", self.selectedSlot, "warehouse", index)
        self:_clearSelection()
        self:_refreshSlots()
    end
end

function WarehousePanel:_clearSelection()
    if self.selectedSlot and self.slotWidgets[self.selectedSlot] then
        self.slotWidgets[self.selectedSlot]:SetStyle({
            backgroundColor = C.slotBg,
            borderColor = C.slotBorder,
        })
    end
    self.selectedSlot = nil
    self.hintLabel:SetText("点击选中物品，再点击目标位置移动")
    self.hintLabel:SetFontColor(C.dim)
end

--- 刷新仓库格子显示
function WarehousePanel:_refreshSlots()
    local usedSlots = 0
    for i = 1, WAREHOUSE_SLOTS do
        local slot = self.inventory:getSlot("warehouse", i)
        if slot then
            usedSlots = usedSlots + 1
            local tmpl = ItemDB.get(slot.itemId)
            local icon = tmpl and tmpl.icon or "■"
            local qtyText = slot.quantity > 1 and tostring(slot.quantity) or ""
            self.slotLabels[i]:SetText(icon .. qtyText)
        else
            self.slotLabels[i]:SetText("")
        end
    end
    self.warehouseCountLabel:SetText("仓库 (" .. usedSlots .. "/" .. WAREHOUSE_SLOTS .. ")")

    -- 更新 A 资源显示
    local ecoData = self.economy:getData()
    self.resourceLabel:SetText("A: " .. string.format("%.0f", ecoData.amountA))
end

--- 每帧更新（面板打开时调用）
function WarehousePanel:update()
    self:_refreshSlots()
end

--- 切换显隐
function WarehousePanel:toggle()
    self.visible = not self.visible
    if self.visible then
        self:_clearSelection()
        self:_refreshSlots()
    end
end

function WarehousePanel:isVisible()
    return self.visible
end

function WarehousePanel:show()
    self.visible = true
    self:_clearSelection()
    self:_refreshSlots()
end

function WarehousePanel:hide()
    self.visible = false
    self:_clearSelection()
end

---@return table
function WarehousePanel:getElement()
    return self.panel
end

return WarehousePanel
