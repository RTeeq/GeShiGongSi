-- ============================================================================
-- ui/BuildToolbar.lua — 建造模式底部工具栏（标签页版）
-- 切换标签页时整体重建 panel，避免 View 超限
-- ============================================================================

local UI = require("urhox-libs/UI")
local EquipmentDB = require("equipment.EquipmentDB")

---@class BuildToolbar
local M = {}
M.__index = M

-- 模块图标 emoji
local FALLBACK_ICONS = {
    build_generator    = "⚡",
    build_pdu          = "🔌",
    build_server_room  = "🖥️",
    build_cooling      = "❄️",
    build_warehouse    = "📦",
    build_workshop     = "🔧",
    build_corridor     = "🚪",
    build_battery      = "🔋",
    wall_straight      = "🧱",
    wall_corner        = "🔲",
    pillar             = "🏛️",
    platform           = "⬜",
    ramp               = "📐",
    ceiling_light      = "💡",
    floor_lamp         = "🕯️",
    potted_plant       = "🌱",
    shelf_unit         = "📚",
    wall_sign          = "🪧",
    crate_small        = "📦",
    crate_large        = "🗃️",
    barrel             = "🛢️",
    toolbox            = "🧰",
    pallet             = "🪵",
    -- 进阶设备
    ap_raw_material    = "🧪",
    ap_refinery        = "⚗️",
    ap_synthesizer     = "🔬",
    ap_accelerator     = "💫",
    ap_quantum_lab     = "🌀",
    ap_fusion_core     = "☀️",
    ap_nanoforge       = "🔥",
    ap_dark_matter     = "🌑",
    ap_singularity     = "🕳️",
    ap_model_node      = "⭐",
}

--- @param buildMode table BuildMode 实例
--- @param equipMgr table|nil EquipmentManager 实例（用于前置检查）
--- @param economy table|nil ResourceEconomy 实例（用于成本检查）
--- @param inventory table|nil Inventory 实例（用于 craftItemId 库存检查）
function M.new(buildMode, equipMgr, economy, inventory)
    local self = setmetatable({}, M)
    self.buildMode = buildMode
    self.equipMgr = equipMgr
    self.economy = economy
    self.inventory = inventory
    self.visible = false
    self.statusText = ""
    self.activeTabIdx = 1
    self.collidersVisible = false
    self.needsRebuild = false

    -- 灯光编辑面板状态
    self.wasLightEditing = false

    -- 前置条件刷新定时器（每秒重建按钮面板以反映前置解锁变化）
    self.prereqRefreshTimer = 0
    self.prereqRefreshInterval = 1.0

    -- 地图种子弹窗状态
    self.seedDialogMode = nil   -- nil / "export" / "import"
    self.seedText = ""

    buildMode.onStatusText = function(text)
        self.statusText = text
    end

    self:buildElement()
    return self
end

--- 创建单个模板按钮
function M:makeTemplateButton(templateId)
    local tmpl = EquipmentDB.get(templateId)
    if not tmpl then return UI.Panel { width = 0, height = 0 } end

    local icon = FALLBACK_ICONS[templateId] or "📦"
    local c = tmpl.visual and tmpl.visual.color or {0.5, 0.5, 0.5}

    -- 前置检查
    local locked = false
    if self.equipMgr and tmpl.prerequisite then
        locked = not self.equipMgr:isPrerequisiteMet(templateId)
    end

    -- 蓝图模式：所有设备免费直接建造
    local canAfford = true

    -- 背景色：锁定→灰色，买不起/无库存→暗淡，正常→设备色
    local bgColor
    if locked then
        bgColor = "rgba(40,40,45,0.7)"
    elseif not canAfford then
        bgColor = string.format("rgba(%d,%d,%d,0.3)",
            math.floor(c[1]*180), math.floor(c[2]*180), math.floor(c[3]*180))
    else
        bgColor = string.format("rgba(%d,%d,%d,0.6)",
            math.floor(c[1]*255), math.floor(c[2]*255), math.floor(c[3]*255))
    end

    local tid = templateId
    local bm = self.buildMode

    -- 子元素
    local children = {}
    if locked then
        -- 锁定状态：锁图标 + 名称
        table.insert(children, UI.Label { text = "🔒", fontSize = 18, textAlign = "center" })
        table.insert(children, UI.Label {
            text = tmpl.name, fontSize = 9,
            fontColor = {120,120,130,180}, textAlign = "center",
            marginTop = 2,
        })
        -- 显示前置需求名称
        local prereqTmpl = EquipmentDB.get(tmpl.prerequisite)
        if prereqTmpl then
            table.insert(children, UI.Label {
                text = "需:" .. prereqTmpl.name, fontSize = 7,
                fontColor = {200,140,80,180}, textAlign = "center",
            })
        end
    else
        -- 正常/买不起状态
        local iconAlpha = canAfford and 255 or 140
        local nameAlpha = canAfford and 220 or 130
        table.insert(children, UI.Label {
            text = icon, fontSize = 20, textAlign = "center",
            fontColor = {255,255,255,iconAlpha},
        })
        table.insert(children, UI.Label {
            text = tmpl.name, fontSize = 9,
            fontColor = {255,255,255,nameAlpha}, textAlign = "center",
            marginTop = 2,
        })
        -- 尺寸信息
        table.insert(children, UI.Label {
            text = tmpl.gridW .. "x" .. (tmpl.gridD or 1), fontSize = 8,
            fontColor = {180,180,180,180}, textAlign = "center",
        })
    end

    local btnHeight = 72
    return UI.Panel {
        width = 64, height = btnHeight,
        backgroundColor = bgColor,
        borderWidth = 1,
        borderColor = locked and "rgba(80,80,90,0.4)"
            or (canAfford and "rgba(200,200,200,0.4)" or "rgba(180,80,60,0.4)"),
        borderRadius = 8,
        justifyContent = "center", alignItems = "center",
        marginLeft = 3, marginRight = 3,
        cursor = locked and "default" or "pointer",
        onClick = (not locked) and function()
            bm:startPlacing(tid)
        end or nil,
        children = children,
    }
end

--- 切换标签页：重建整个 panel，标记需要 rebuildGameUI
function M:switchTab(tabIdx)
    if tabIdx == self.activeTabIdx then return end
    self.activeTabIdx = tabIdx
    self:buildElement()
    self.needsRebuild = true
end

--- 构建整个工具栏 panel（只含当前激活标签页的按钮）
function M:buildElement()
    -- 每次重建时创建新的 label 节点（UI 节点不可跨父树复用）
    self.statusLabel = UI.Label {
        text = self.statusText or "", fontSize = 13,
        fontColor = {220, 220, 200, 230},
        textAlign = "center",
    }
    self.infoLabel = UI.Label {
        text = "", fontSize = 12,
        fontColor = {180, 200, 255, 200},
        textAlign = "center",
    }
    self.colliderToggleLabel = UI.Label {
        text = self.collidersVisible and "碰撞体: 显示" or "碰撞体: 隐藏",
        fontSize = 11,
        fontColor = {200, 200, 200, 200},
    }

    local categories = EquipmentDB.buildCategories

    -- 当前标签页的物品按钮
    local cat = categories[self.activeTabIdx]
    local itemButtons = {}
    if cat then
        for _, templateId in ipairs(cat.items) do
            table.insert(itemButtons, self:makeTemplateButton(templateId))
        end
    end

    -- 标签按钮行
    local tabBtnChildren = {}
    for tabIdx, c in ipairs(categories) do
        local isActive = (tabIdx == self.activeTabIdx)
        local idx = tabIdx
        table.insert(tabBtnChildren, UI.Panel {
            flexDirection = "row", alignItems = "center", justifyContent = "center",
            paddingLeft = 10, paddingRight = 10, paddingTop = 5, paddingBottom = 5,
            marginLeft = 2, marginRight = 2,
            borderRadius = 6,
            borderWidth = 1,
            backgroundColor = isActive and "rgba(80,120,200,0.8)" or "rgba(40,45,60,0.7)",
            borderColor = isActive and "rgba(120,160,255,0.9)" or "rgba(80,90,120,0.5)",
            cursor = "pointer",
            onClick = function()
                self:switchTab(idx)
            end,
            children = {
                UI.Label {
                    text = c.icon .. " " .. c.label,
                    fontSize = 12,
                    fontColor = isActive and {255,255,255,255} or {180,180,200,200},
                },
            },
        })
    end

    -- 碰撞体显隐切换按钮
    table.insert(tabBtnChildren, UI.Panel {
        flexDirection = "row", alignItems = "center", justifyContent = "center",
        paddingLeft = 8, paddingRight = 8, paddingTop = 5, paddingBottom = 5,
        marginLeft = 12,
        borderRadius = 6,
        borderWidth = 1,
        backgroundColor = "rgba(80,30,30,0.7)",
        borderColor = "rgba(180,60,60,0.6)",
        cursor = "pointer",
        onClick = function()
            self.collidersVisible = not self.collidersVisible
            if self.buildMode.onColliderToggle then
                self.buildMode.onColliderToggle(self.collidersVisible)
            end
            self.colliderToggleLabel.text = self.collidersVisible and "碰撞体: 显示" or "碰撞体: 隐藏"
        end,
        children = { self.colliderToggleLabel },
    })

    -- 背景色按钮
    table.insert(tabBtnChildren, UI.Panel {
        flexDirection = "row", alignItems = "center", justifyContent = "center",
        paddingLeft = 8, paddingRight = 8, paddingTop = 5, paddingBottom = 5,
        marginLeft = 4,
        borderRadius = 6,
        borderWidth = 1,
        backgroundColor = "rgba(30,60,80,0.7)",
        borderColor = "rgba(60,140,180,0.6)",
        cursor = "pointer",
        children = {
            UI.Label {
                text = "🎨 背景色",
                fontSize = 11,
                fontColor = {200, 220, 240, 200},
            },
            UI.ColorPicker {
                value = { 15, 20, 41, 255 },  -- 默认深蓝 (0.06, 0.08, 0.16)
                showAlpha = false,
                onChange = function(_, color)
                    if color then
                        self.buildMode:setBlueprintBgColor({
                            color.r / 255, color.g / 255, color.b / 255
                        })
                    end
                end,
            },
        },
    })

    -- 组装完整面板
    self.panel = UI.Panel {
        position = "absolute", bottom = 8, left = 0, right = 0,
        alignItems = "center",
        pointerEvents = "box-none",
        children = {
            -- 状态文字
            UI.Panel {
                backgroundColor = "rgba(0,0,0,0.65)",
                borderRadius = 6,
                paddingLeft = 16, paddingRight = 16, paddingTop = 4, paddingBottom = 4,
                marginBottom = 4,
                children = { self.statusLabel },
            },
            -- 标签栏 + 碰撞体开关
            UI.Panel {
                flexDirection = "row", justifyContent = "center", alignItems = "center",
                marginBottom = 4,
                children = tabBtnChildren,
            },
            -- 物品面板（只含当前标签页）
            UI.Panel {
                backgroundColor = "rgba(15,18,30,0.85)",
                borderRadius = 10,
                borderWidth = 1,
                borderColor = "rgba(100,120,180,0.5)",
                paddingLeft = 4, paddingRight = 4, paddingTop = 4, paddingBottom = 4,
                minHeight = 80,
                children = {
                    UI.Panel {
                        flexDirection = "row", justifyContent = "center",
                        flexWrap = "wrap",
                        paddingLeft = 4, paddingRight = 4, paddingTop = 4, paddingBottom = 4,
                        children = itemButtons,
                    },
                },
            },
            -- 选中信息
            UI.Panel {
                marginTop = 3,
                children = { self.infoLabel },
            },
            -- 灯光编辑面板（仅在选中灯光时显示）
            self:buildLightPanel(),
            -- 操作按钮行
            UI.Panel {
                flexDirection = "row", justifyContent = "center", alignItems = "center",
                marginTop = 4,
                children = {
                    UI.Button {
                        text = "🏗️ 地板扩展", variant = "primary",
                        width = 100, height = 28, fontSize = 11,
                        onClick = function()
                            self.buildMode:startFloorPlacing()
                        end,
                    },
                    UI.Panel { width = 6, height = 1 },
                    UI.Button {
                        text = "🗑️ 删除", variant = "danger",
                        width = 80, height = 28, fontSize = 11,
                        onClick = function()
                            self.buildMode:deleteSelected()
                        end,
                    },
                    UI.Panel { width = 6, height = 1 },
                    UI.Button {
                        text = "↕️ 移动", variant = "secondary",
                        width = 80, height = 28, fontSize = 11,
                        onClick = function()
                            self.buildMode:startMoving()
                        end,
                    },
                    UI.Panel { width = 6, height = 1 },
                    UI.Button {
                        text = "✖ 取消", variant = "secondary",
                        width = 80, height = 28, fontSize = 11,
                        onClick = function()
                            self.buildMode:cancelAction()
                        end,
                    },
                    UI.Panel { width = 16, height = 1 },
                    UI.Button {
                        text = "导出种子", variant = "secondary",
                        width = 90, height = 28, fontSize = 11,
                        onClick = function()
                            self:showExportDialog()
                        end,
                    },
                    UI.Panel { width = 6, height = 1 },
                    UI.Button {
                        text = "导入种子", variant = "secondary",
                        width = 90, height = 28, fontSize = 11,
                        onClick = function()
                            self:showImportDialog()
                        end,
                    },
                },
            },
        },
    }
end

--- 构建灯光编辑面板（条件性）
function M:buildLightPanel()
    local le = self.buildMode.lightEditor
    if not le or not le:isEditing() then
        return UI.Panel { width = 0, height = 0 }  -- 占位空面板
    end

    local lightInfo = le:getLightInfo()
    if not lightInfo then
        return UI.Panel { width = 0, height = 0 }
    end

    -- 灯光颜色（0-1 → 0-255）
    local cr = math.floor(lightInfo.color[1] * 255)
    local cg = math.floor(lightInfo.color[2] * 255)
    local cb = math.floor(lightInfo.color[3] * 255)

    -- 亮度标签（实时更新用）
    self.lightBrightnessLabel = UI.Label {
        text = string.format("亮度: %d", lightInfo.brightness),
        fontSize = 11, fontColor = {220,220,200,220},
    }
    -- 范围标签
    self.lightRangeLabel = UI.Label {
        text = string.format("范围: %.1f m", lightInfo.range),
        fontSize = 11, fontColor = {220,220,200,220},
    }

    return UI.Panel {
        backgroundColor = "rgba(20,30,50,0.9)",
        borderRadius = 8,
        borderWidth = 1,
        borderColor = "rgba(255,200,80,0.6)",
        paddingLeft = 12, paddingRight = 12, paddingTop = 8, paddingBottom = 8,
        marginTop = 4,
        minWidth = 320,
        children = {
            -- 标题
            UI.Label {
                text = "💡 灯光编辑",
                fontSize = 13, fontColor = {255,220,100,240},
                marginBottom = 6,
            },
            -- 颜色行
            UI.Panel {
                flexDirection = "row", alignItems = "center",
                marginBottom = 6,
                children = {
                    UI.Label {
                        text = "颜色:",
                        fontSize = 11, fontColor = {200,200,200,200},
                        width = 40,
                    },
                    UI.ColorPicker {
                        value = { cr, cg, cb, 255 },
                        showAlpha = false,
                        onChange = function(_, color)
                            if color and le:isEditing() then
                                le:setColor(color.r/255, color.g/255, color.b/255)
                            end
                        end,
                    },
                },
            },
            -- 亮度行
            UI.Panel {
                flexDirection = "row", alignItems = "center",
                marginBottom = 6,
                children = {
                    self.lightBrightnessLabel,
                    UI.Panel { width = 8, height = 1 },
                    UI.Slider {
                        value = lightInfo.brightness,
                        min = 0, max = 500, step = 5,
                        width = 180,
                        onChange = function(_, v)
                            if le:isEditing() then
                                le:setBrightness(v)
                                if self.lightBrightnessLabel then
                                    self.lightBrightnessLabel.text = string.format("亮度: %d", v)
                                end
                            end
                        end,
                    },
                },
            },
            -- 范围行
            UI.Panel {
                flexDirection = "row", alignItems = "center",
                marginBottom = 6,
                children = {
                    self.lightRangeLabel,
                    UI.Panel { width = 8, height = 1 },
                    UI.Slider {
                        value = lightInfo.range,
                        min = 1, max = 30, step = 0.5,
                        width = 180,
                        onChange = function(_, v)
                            if le:isEditing() then
                                le:setRange(v)
                                if self.lightRangeLabel then
                                    self.lightRangeLabel.text = string.format("范围: %.1f m", v)
                                end
                            end
                        end,
                    },
                },
            },
            -- 阴影行
            UI.Panel {
                flexDirection = "row", alignItems = "center",
                children = {
                    UI.Label {
                        text = "投射阴影:",
                        fontSize = 11, fontColor = {200,200,200,200},
                        marginRight = 8,
                    },
                    UI.Toggle {
                        checked = lightInfo.castShadows,
                        onChange = function(_, checked)
                            if le:isEditing() then
                                le:setCastShadows(checked)
                            end
                        end,
                    },
                },
            },
        },
    }
end

function M:update(dt)
    self.statusLabel.text = self.statusText

    -- 定期刷新按钮面板以反映前置解锁变化
    if self.equipMgr then
        self.prereqRefreshTimer = self.prereqRefreshTimer + dt
        if self.prereqRefreshTimer >= self.prereqRefreshInterval then
            self.prereqRefreshTimer = 0
            self:buildElement()
            self.needsRebuild = true
        end
    end

    -- 检测灯光编辑状态变化 → 触发 UI 重建
    local le = self.buildMode.lightEditor
    local isLightEditing = le and le:isEditing() or false
    if isLightEditing ~= self.wasLightEditing then
        self.wasLightEditing = isLightEditing
        self:buildElement()
        self.needsRebuild = true
    end

    local info = self.buildMode:getSelectedInfo()
    if info then
        if info.type == "sceneItem" then
            local pos = string.format("(%.1f, %.1f, %.1f)", info.posX or 0, info.posY or 0, info.posZ or 0)
            local del = info.canDelete and "" or " [不可删除]"
            self.infoLabel.text = info.name .. " [" .. (info.category or "?") .. "] " .. pos .. del
        else
            self.infoLabel.text = info.name .. " (" .. info.gridW .. "x" .. info.gridD .. ") @ [" ..
                info.gridX .. "," .. info.gridZ .. "] " .. (info.enabled and "运行中" or "已关闭")
        end
    else
        self.infoLabel.text = ""
    end
end

--- 检查是否需要外部 rebuildGameUI
function M:consumeRebuild()
    if self.needsRebuild then
        self.needsRebuild = false
        return true
    end
    return false
end

function M:getElement()
    return self.panel
end

function M:isVisible()
    return self.visible
end

function M:setVisible(v)
    self.visible = v
end

function M:isCollidersVisible()
    return self.collidersVisible
end

-- ============================================================================
-- 地图种子弹窗
-- ============================================================================

--- 显示导出弹窗（云端上传，生成 11 位分享码）
function M:showExportDialog()
    self.seedText = ""
    self.seedStatusText = "正在上传..."
    self.seedUploading = true
    self.seedDialogMode = "export"
    self:buildElement()
    self.needsRebuild = true

    -- 异步上传
    self.buildMode:cloudExportSeed({
        onSuccess = function(code)
            self.seedText = code
            self.seedStatusText = "上传成功！分享码已复制到剪贴板"
            self.seedUploading = false
            -- 复制到剪贴板
            ui.clipboardText = code
            ui.useSystemClipboard = true
            self:buildElement()
            self.needsRebuild = true
        end,
        onError = function(msg)
            self.seedStatusText = "上传失败: " .. msg
            self.seedUploading = false
            self:buildElement()
            self.needsRebuild = true
        end,
    })
end

--- 显示导入弹窗
function M:showImportDialog()
    self.seedText = ""
    self.seedStatusText = nil
    self.seedUploading = false
    self.seedDialogMode = "import"
    self:buildElement()
    self.needsRebuild = true
end

--- 关闭弹窗
function M:closeSeedDialog()
    self.seedDialogMode = nil
    self.seedText = ""
    self.seedStatusText = nil
    self.seedUploading = false
    self:buildElement()
    self.needsRebuild = true
end

--- 格式化 11 位码为 XXX-XXXX-XXXX 便于阅读
local function formatCode(code)
    if not code or #code ~= 11 then return code or "" end
    return code:sub(1,3) .. "-" .. code:sub(4,7) .. "-" .. code:sub(8,11)
end

--- 去除分隔符，提取纯数字
local function cleanCode(str)
    return (str or ""):gsub("[^%d]", "")
end

--- 构建种子弹窗面板（覆盖在工具栏上方）
function M:buildSeedDialog()
    if not self.seedDialogMode then
        return nil
    end

    local isExport = (self.seedDialogMode == "export")
    local title = isExport and "导出分享码" or "导入分享码"

    local dialogChildren = {
        -- 标题
        UI.Label {
            text = title, fontSize = 18,
            fontColor = {255, 255, 255, 240},
            marginBottom = 10,
        },
    }

    if isExport then
        -- 导出模式：显示 11 位分享码
        local displayCode = self.seedUploading and "..." or formatCode(self.seedText)
        table.insert(dialogChildren, UI.Label {
            text = "分享码",
            fontSize = 12, fontColor = {140, 160, 180, 200}, marginBottom = 6,
        })
        -- 大号显示分享码
        table.insert(dialogChildren, UI.Panel {
            backgroundColor = "rgba(0,0,0,0.4)", borderRadius = 8,
            borderWidth = 1, borderColor = "rgba(100,180,255,0.5)",
            paddingTop = 12, paddingBottom = 12, paddingLeft = 20, paddingRight = 20,
            marginBottom = 8, justifyContent = "center", alignItems = "center",
            children = {
                UI.Label {
                    text = displayCode,
                    fontSize = 28, fontColor = {100, 220, 255, 255},
                    textAlign = "center",
                },
            },
        })
        -- 状态提示
        if self.seedStatusText then
            table.insert(dialogChildren, UI.Label {
                text = self.seedStatusText,
                fontSize = 11, fontColor = {160, 200, 160, 200},
                marginBottom = 8, textAlign = "center",
            })
        end
        -- 按钮行
        local btnRow = {}
        if not self.seedUploading and self.seedText ~= "" then
            table.insert(btnRow, UI.Button {
                text = "复制", variant = "primary",
                width = 80, height = 34, fontSize = 13,
                onClick = function()
                    ui.clipboardText = self.seedText
                    ui.useSystemClipboard = true
                    self.seedStatusText = "已复制到剪贴板!"
                    self:buildElement()
                    self.needsRebuild = true
                end,
            })
            table.insert(btnRow, UI.Panel { width = 10, height = 1 })
        end
        table.insert(btnRow, UI.Button {
            text = "关闭", variant = "secondary",
            width = 80, height = 34, fontSize = 13,
            onClick = function() self:closeSeedDialog() end,
        })
        table.insert(dialogChildren, UI.Panel {
            flexDirection = "row", justifyContent = "center", children = btnRow,
        })
    else
        -- 导入模式：输入 11 位分享码
        table.insert(dialogChildren, UI.Label {
            text = "输入 11 位数字分享码",
            fontSize = 12, fontColor = {140, 160, 180, 200}, marginBottom = 8,
        })
        table.insert(dialogChildren, UI.TextField {
            value = self.seedText,
            placeholder = "如 123-4567-8901",
            width = 280, height = 40,
            fontSize = 20,
            marginBottom = 6,
            onChange = function(_, v)
                self.seedText = cleanCode(v)
            end,
        })
        -- 状态提示
        if self.seedStatusText then
            local isErr = self.seedStatusText:find("失败") or self.seedStatusText:find("错误")
            table.insert(dialogChildren, UI.Label {
                text = self.seedStatusText,
                fontSize = 11,
                fontColor = isErr and {255, 120, 100, 220} or {160, 200, 160, 200},
                marginBottom = 6, textAlign = "center",
            })
        end
        -- 按钮行
        local importing = self.seedUploading
        local btnRow = {}
        table.insert(btnRow, UI.Button {
            text = importing and "导入中..." or "导入",
            variant = "primary",
            width = 100, height = 34, fontSize = 13,
            disabled = importing,
            onClick = function()
                local code = cleanCode(self.seedText)
                if #code ~= 11 then
                    self.seedStatusText = "请输入 11 位数字码"
                    self:buildElement()
                    self.needsRebuild = true
                    return
                end
                self.seedUploading = true
                self.seedStatusText = "正在下载..."
                self:buildElement()
                self.needsRebuild = true
                self.buildMode:cloudImportSeed(code, {
                    onSuccess = function()
                        self.seedUploading = false
                        self:closeSeedDialog()
                    end,
                    onError = function(msg)
                        self.seedUploading = false
                        self.seedStatusText = msg
                        self:buildElement()
                        self.needsRebuild = true
                    end,
                })
            end,
        })
        table.insert(btnRow, UI.Panel { width = 10, height = 1 })
        table.insert(btnRow, UI.Button {
            text = "关闭", variant = "secondary",
            width = 80, height = 34, fontSize = 13,
            onClick = function() self:closeSeedDialog() end,
        })
        table.insert(dialogChildren, UI.Panel {
            flexDirection = "row", justifyContent = "center", marginTop = 4, children = btnRow,
        })
    end

    return UI.Panel {
        position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0,
        backgroundColor = "rgba(0,0,0,0.6)",
        justifyContent = "center", alignItems = "center",
        onClick = function()
            if not self.seedUploading then self:closeSeedDialog() end
        end,
        children = {
            UI.Panel {
                backgroundColor = "rgba(20, 28, 45, 0.95)",
                borderRadius = 12,
                borderWidth = 1,
                borderColor = "rgba(80, 140, 220, 0.7)",
                paddingLeft = 28, paddingRight = 28,
                paddingTop = 20, paddingBottom = 20,
                minWidth = 340,
                alignItems = "center",
                onClick = function() end,
                children = dialogChildren,
            },
        },
    }
end

--- 获取种子弹窗元素（供外部叠加到 UI 树）
function M:getSeedDialogElement()
    return self:buildSeedDialog()
end

--- 是否有弹窗显示中
function M:isSeedDialogOpen()
    return self.seedDialogMode ~= nil
end

return M
