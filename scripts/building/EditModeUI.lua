-- ============================================================================
-- building/EditModeUI.lua — Blender 风格物体编辑模式 UI 面板
-- 功能: 子节点列表、变换属性(只读)、材质滑块
-- ============================================================================

local UI = require("urhox-libs/UI")

---@class EditModeUI
local M = {}
M.__index = M

-- ========== 配色 ==========
local BG          = "rgba(12, 14, 24, 0.92)"
local BORDER      = "rgba(80, 140, 255, 0.35)"
local TITLE_COLOR = {80, 160, 255, 255}
local LABEL_COLOR = {190, 200, 210, 220}
local DIM_COLOR   = {120, 130, 145, 170}
local ACCENT      = {60, 130, 255, 255}
local SEL_BG      = "rgba(60, 130, 255, 0.25)"
local ITEM_BG     = "rgba(30, 35, 50, 0.6)"
local ITEM_BORDER = "rgba(60, 70, 90, 0.4)"
local SECTION_BORDER = "rgba(80, 140, 255, 0.2)"
local SLIDER_TRACK = {40, 50, 70, 255}
local SLIDER_FILL  = {60, 130, 255, 255}

-- ========== 面板尺寸 ==========
local PANEL_WIDTH = 260

--- 创建 EditModeUI 实例
---@param objectEditMode table  ObjectEditMode 实例引用
function M.new(objectEditMode)
    local self = setmetatable({}, M)
    self.editMode = objectEditMode
    self.visible  = false

    -- 动态标签引用
    self.titleLabel   = nil
    self.subNodeBtns  = {}      -- 子节点按钮列表
    self.subNodeList  = nil     -- 子节点列表容器
    self.selectedIdx  = nil     -- 当前选中子节点索引

    -- 变换属性标签
    self.posLabels = {}   -- {x, y, z}
    self.rotLabels = {}
    self.sclLabels = {}

    -- 材质滑块
    self.metallicSlider  = nil
    self.roughnessSlider = nil

    -- 材质信息标签
    self.matInfoLabel = nil

    -- 根 UI 元素
    self.element = nil

    self:build()
    return self
end

-- ============================================================================
-- UI 构建
-- ============================================================================

function M:build()
    -- 标题
    self.titleLabel = UI.Label {
        text = "编辑模式",
        fontSize = 13,
        fontColor = TITLE_COLOR,
        fontWeight = "bold",
        flexShrink = 1,
    }

    -- 子节点列表容器（稍后动态填充）
    self.subNodeList = UI.Panel {
        flexDirection = "column",
        gap = 2,
        maxHeight = 200,
        overflow = "scroll",
    }

    -- 变换属性（只读显示）
    self.posLabels.x = self:makeValueLabel("--")
    self.posLabels.y = self:makeValueLabel("--")
    self.posLabels.z = self:makeValueLabel("--")
    self.rotLabels.x = self:makeValueLabel("--")
    self.rotLabels.y = self:makeValueLabel("--")
    self.rotLabels.z = self:makeValueLabel("--")
    self.sclLabels.x = self:makeValueLabel("--")
    self.sclLabels.y = self:makeValueLabel("--")
    self.sclLabels.z = self:makeValueLabel("--")

    -- 材质滑块
    self.metallicSlider = UI.Slider {
        value = 0, min = 0, max = 100,
        width = "100%", height = 20,
        trackColor = SLIDER_TRACK,
        fillColor = SLIDER_FILL,
        onChangeEnd = function(_, v)
            self:onMaterialChange("metallic", v / 100)
        end,
    }
    self.roughnessSlider = UI.Slider {
        value = 50, min = 0, max = 100,
        width = "100%", height = 20,
        trackColor = SLIDER_TRACK,
        fillColor = SLIDER_FILL,
        onChangeEnd = function(_, v)
            self:onMaterialChange("roughness", v / 100)
        end,
    }

    self.matInfoLabel = UI.Label {
        text = "选中子节点后显示材质",
        fontSize = 10, fontColor = DIM_COLOR,
    }

    -- 提示标签
    local hintLabel = UI.Label {
        text = "W 移动 | E 缩放 | R 旋转 | ESC 退出",
        fontSize = 9, fontColor = DIM_COLOR,
        textAlign = "center",
        marginTop = 4,
    }

    -- 退出按钮
    local exitBtn = UI.Button {
        text = "退出编辑模式",
        fontSize = 11, height = 30,
        width = "100%",
        variant = "outline",
        marginTop = 6,
        onClick = function()
            if self.editMode and self.editMode:isActive() then
                self.editMode:exit()
            end
        end,
    }

    -- ========== 组装面板 ==========
    self.element = UI.Panel {
        position = "absolute",
        top = 8, right = 8,
        width = PANEL_WIDTH,
        maxHeight = "90%",
        backgroundColor = BG,
        borderRadius = 8,
        borderWidth = 1,
        borderColor = BORDER,
        flexDirection = "column",
        paddingTop = 8, paddingBottom = 10,
        paddingLeft = 10, paddingRight = 10,
        overflow = "scroll",
        visible = false,
        children = {
            -- 标题栏
            UI.Panel {
                flexDirection = "row", justifyContent = "space-between",
                alignItems = "center", marginBottom = 6,
                children = {
                    self.titleLabel,
                    UI.Label { text = "TAB 退出", fontSize = 9, fontColor = DIM_COLOR },
                },
            },

            -- 子节点列表
            self:makeSection("子节点"),
            self.subNodeList,

            -- 变换属性
            self:makeSection("变换"),
            self:makeTransformRow("位置", self.posLabels, {255, 100, 100, 200}, {100, 255, 100, 200}, {100, 150, 255, 200}),
            self:makeTransformRow("旋转", self.rotLabels, {255, 100, 100, 200}, {100, 255, 100, 200}, {100, 150, 255, 200}),
            self:makeTransformRow("缩放", self.sclLabels, {255, 100, 100, 200}, {100, 255, 100, 200}, {100, 150, 255, 200}),

            -- 材质
            self:makeSection("材质"),
            self.matInfoLabel,
            self:makeSliderRow("金属度", self.metallicSlider),
            self:makeSliderRow("粗糙度", self.roughnessSlider),

            -- 底部
            UI.Panel { width = "100%", height = 1, backgroundColor = SECTION_BORDER, marginTop = 8, marginBottom = 4 },
            hintLabel,
            exitBtn,
        },
    }
end

-- ============================================================================
-- 公开 API
-- ============================================================================

--- 显示编辑面板并填充子节点列表
---@param objectName string
---@param subNodes table[]  { {node=, name=, index=} }
function M:show(objectName, subNodes)
    self.visible = true
    self.selectedIdx = nil
    self.titleLabel.text = objectName or "编辑模式"

    -- 重建子节点列表
    self:rebuildSubNodeList(subNodes)

    -- 重置变换/材质
    self:clearTransform()
    self:clearMaterial()

    -- 显示面板
    if self.element then
        self.element.visible = true
    end
end

--- 隐藏编辑面板
function M:hide()
    self.visible = false
    self.selectedIdx = nil
    if self.element then
        self.element.visible = false
    end
end

--- 选中某个子节点（高亮列表项 + 加载属性）
---@param idx number|nil  1-based 索引，nil 表示取消选中
function M:selectSubNode(idx)
    -- 更新列表项高亮
    for i, btn in ipairs(self.subNodeBtns) do
        if btn and btn.backgroundColor then
            -- 仅通过外部状态跟踪选中
        end
    end
    self.selectedIdx = idx

    if idx and self.editMode then
        -- 加载变换属性
        local subNodes = self.editMode.subNodes
        if subNodes[idx] then
            local node = subNodes[idx].node
            self:refreshTransform(
                node.position,
                node.rotation:EulerAngles(),
                node.scale
            )
        end

        -- 加载材质属性
        local matInfo = self.editMode:getSelectedMaterialInfo()
        if matInfo then
            self.matInfoLabel.text = ""
            self.metallicSlider.value = math.floor(matInfo.metallic * 100 + 0.5)
            self.roughnessSlider.value = math.floor(matInfo.roughness * 100 + 0.5)
        else
            self:clearMaterial()
        end
    else
        self:clearTransform()
        self:clearMaterial()
    end

    -- 刷新列表项样式
    self:refreshListHighlight()
end

--- 刷新变换属性显示
---@param pos Vector3
---@param rot Vector3  EulerAngles
---@param scl Vector3
function M:refreshTransform(pos, rot, scl)
    if pos then
        self.posLabels.x.text = string.format("%.2f", pos.x)
        self.posLabels.y.text = string.format("%.2f", pos.y)
        self.posLabels.z.text = string.format("%.2f", pos.z)
    end
    if rot then
        self.rotLabels.x.text = string.format("%.1f", rot.x)
        self.rotLabels.y.text = string.format("%.1f", rot.y)
        self.rotLabels.z.text = string.format("%.1f", rot.z)
    end
    if scl then
        self.sclLabels.x.text = string.format("%.2f", scl.x)
        self.sclLabels.y.text = string.format("%.2f", scl.y)
        self.sclLabels.z.text = string.format("%.2f", scl.z)
    end
end

--- 获取 UI 元素
function M:getElement()
    return self.element
end

--- 是否可见
function M:isVisible()
    return self.visible
end

--- 显示网格编辑模式提示
---@param modeName string  "顶点"/"边"/"面"
function M:showMeshEditHint(modeName)
    if not self.meshHintLabel then
        self.meshHintLabel = UI.Label {
            text = "",
            fontSize = 10,
            fontColor = {255, 200, 80, 255},
            textAlign = "center",
            marginTop = 4,
        }
        -- 插入到面板底部（退出按钮之前）
        if self.element then
            self.element:AddChild(self.meshHintLabel)
        end
    end
    self.meshHintLabel.text = "网格编辑: " .. modeName .. " | 1顶点 2边 3面 | G移动 | 0退出"
    self.meshHintLabel.visible = true
end

--- 隐藏网格编辑提示
function M:hideMeshEditHint()
    if self.meshHintLabel then
        self.meshHintLabel.visible = false
    end
end

-- ============================================================================
-- 内部方法
-- ============================================================================

--- 重建子节点按钮列表
function M:rebuildSubNodeList(subNodes)
    self.subNodeBtns = {}

    local children = {}
    if not subNodes or #subNodes == 0 then
        table.insert(children, UI.Label {
            text = "(无可编辑子节点)",
            fontSize = 10, fontColor = DIM_COLOR,
            paddingLeft = 4, paddingTop = 4, paddingBottom = 4,
        })
    else
        for i, sub in ipairs(subNodes) do
            local capturedIdx = i
            local btn = UI.Button {
                text = sub.name or ("Part_" .. i),
                fontSize = 10, height = 26,
                width = "100%",
                variant = "ghost",
                textAlign = "left",
                paddingLeft = 8,
                marginBottom = 0,
                onClick = function()
                    if self.editMode then
                        self.editMode:selectSubNode(capturedIdx)
                    end
                end,
            }
            self.subNodeBtns[i] = btn
            table.insert(children, btn)
        end
    end

    -- 正确更新: 先清除旧子节点，再逐个添加
    self.subNodeList:ClearChildren()
    for _, child in ipairs(children) do
        self.subNodeList:AddChild(child)
    end
end

--- 刷新列表高亮
function M:refreshListHighlight()
    for i, btn in ipairs(self.subNodeBtns) do
        if btn then
            if i == self.selectedIdx then
                btn.backgroundColor = SEL_BG
                btn.fontColor = ACCENT
            else
                btn.backgroundColor = "transparent"
                btn.fontColor = LABEL_COLOR
            end
        end
    end
end

--- 清空变换显示
function M:clearTransform()
    for _, axis in ipairs({"x", "y", "z"}) do
        self.posLabels[axis].text = "--"
        self.rotLabels[axis].text = "--"
        self.sclLabels[axis].text = "--"
    end
end

--- 清空材质显示
function M:clearMaterial()
    self.matInfoLabel.text = "选中子节点后显示材质"
    self.metallicSlider.value = 0
    self.roughnessSlider.value = 50
end

--- 材质滑块变化回调
function M:onMaterialChange(prop, value)
    if not self.editMode or not self.editMode.selectedSubNode then return end
    self.editMode:setSelectedMaterialProp(prop, value)
end

-- ============================================================================
-- UI 组件工厂
-- ============================================================================

--- 创建分区标题
function M:makeSection(title)
    return UI.Panel {
        marginTop = 8, marginBottom = 3,
        borderBottomWidth = 1, borderColor = SECTION_BORDER,
        paddingBottom = 2,
        children = {
            UI.Label { text = title, fontSize = 10, fontColor = ACCENT, fontWeight = "bold" },
        },
    }
end

--- 创建值标签
function M:makeValueLabel(text)
    return UI.Label {
        text = text or "--",
        fontSize = 10,
        fontColor = LABEL_COLOR,
        width = 52,
        textAlign = "right",
    }
end

--- 创建变换属性行 (X/Y/Z)
function M:makeTransformRow(label, labels, xColor, yColor, zColor)
    return UI.Panel {
        flexDirection = "row", alignItems = "center",
        marginBottom = 2, paddingLeft = 2,
        children = {
            UI.Label { text = label, fontSize = 10, fontColor = DIM_COLOR, width = 30 },
            UI.Label { text = "X", fontSize = 9, fontColor = xColor, marginLeft = 4, width = 10 },
            labels.x,
            UI.Label { text = "Y", fontSize = 9, fontColor = yColor, marginLeft = 4, width = 10 },
            labels.y,
            UI.Label { text = "Z", fontSize = 9, fontColor = zColor, marginLeft = 4, width = 10 },
            labels.z,
        },
    }
end

--- 创建滑块行
function M:makeSliderRow(label, slider)
    return UI.Panel {
        flexDirection = "row", alignItems = "center",
        marginBottom = 3, marginTop = 2,
        children = {
            UI.Label { text = label, fontSize = 10, fontColor = DIM_COLOR, width = 44 },
            UI.Panel { flexGrow = 1, children = { slider } },
        },
    }
end

return M
