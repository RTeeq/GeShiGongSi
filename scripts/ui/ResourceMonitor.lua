-- ============================================================================
-- ui/ResourceMonitor.lua — 房屋场景实时代码监控窗口（F2 切换）
-- 遍历 roomBaseNode 场景节点树，输出所有节点的坐标、缩放、旋转、模型、材质颜色等
-- ============================================================================

local UI = require("urhox-libs/UI")
local EquipmentDB = require("equipment.EquipmentDB")

---@class ResourceMonitor
local M = {}
M.__index = M

--- @param simTick table  SimulationTick 实例
--- @param equipMgr table  EquipmentManager 实例
--- @param floorMgr table|nil  FloorManager 实例
--- @param roomMgr table  RoomManager 实例
--- @param roomBaseNode Node  房间根节点
function M.new(simTick, equipMgr, floorMgr, roomMgr, roomBaseNode)
    local self = setmetatable({}, M)
    self.visible  = false
    self.simTick  = simTick
    self.equipMgr = equipMgr
    self.floorMgr = floorMgr
    self.roomMgr  = roomMgr
    self.roomBaseNode = roomBaseNode

    self.refreshTimer = 0
    self.refreshInterval = 0.5   -- 场景遍历较重，0.5 秒刷新
    self.lastCode = ""
    self.copyFeedbackTimer = 0
    self.selectMode = false

    self:build()
    return self
end

--- 构建 UI 面板
function M:build()
    local bg     = "rgba(18, 20, 28, 0.92)"
    local border = "rgba(60, 160, 220, 0.4)"

    self.codeLabel = UI.Label {
        text = "-- loading...",
        fontSize = 9,
        fontColor = {180, 200, 220, 230},
        lineHeight = 1.35,
    }

    self.copyBtnLabel = UI.Label {
        text = "复制代码", fontSize = 11,
        fontColor = {255, 255, 255, 230},
        textAlign = "center",
    }

    self.selectBtnLabel = UI.Label {
        text = "标注模型", fontSize = 11,
        fontColor = {255, 255, 255, 230},
        textAlign = "center",
    }

    local selfRef = self
    self.element = UI.Panel {
        position = "absolute",
        top = 8, left = 8,
        width = 340,
        maxHeight = "90%",
        backgroundColor = bg,
        borderRadius = 6,
        borderWidth = 1,
        borderColor = border,
        flexDirection = "column",
        paddingTop = 8, paddingBottom = 8, paddingLeft = 10, paddingRight = 10,
        overflow = "scroll",
        children = {
            -- 标题栏
            UI.Panel {
                flexDirection = "row", justifyContent = "space-between", alignItems = "center",
                marginBottom = 4,
                borderBottomWidth = 1, borderColor = "rgba(60,160,220,0.25)",
                paddingBottom = 4,
                children = {
                    UI.Label { text = "SCENE_DUMP.lua", fontSize = 11,
                        fontColor = {90, 200, 255, 255}, fontWeight = "bold" },
                    UI.Label { text = "F2 close", fontSize = 9, fontColor = {100, 115, 130, 180} },
                },
            },
            self.codeLabel,
            -- 底部按钮栏
            UI.Panel {
                marginTop = 8,
                borderTopWidth = 1, borderColor = "rgba(60,160,220,0.2)",
                paddingTop = 8,
                flexDirection = "row",
                gap = 6,
                children = {
                    UI.Button {
                        width = "50%", height = 32,
                        variant = "outline",
                        onClick = function()
                            selfRef:copyCode()
                        end,
                        children = { self.copyBtnLabel },
                    },
                    UI.Button {
                        width = "50%", height = 32,
                        variant = "outline",
                        onClick = function()
                            selfRef:toggleSelect()
                        end,
                        children = { self.selectBtnLabel },
                    },
                },
            },
        },
    }
end

function M:handleToggle()
    if input:GetKeyPress(KEY_F2) then
        self.visible = not self.visible
    end
end

function M:isVisible()
    return self.visible
end

function M:getElement()
    return self.element
end

--- 复制当前代码到系统剪贴板
function M:copyCode()
    if self.lastCode ~= "" then
        ui.useSystemClipboard = true
        ui:SetClipboardText(self.lastCode)
        self.copyBtnLabel.text = "已复制!"
        self.copyBtnLabel.fontColor = {80, 220, 120, 255}
        self.copyFeedbackTimer = 1.5
        print("[ResourceMonitor] 代码已复制到系统剪贴板")
    end
end

function M:update(dt)
    self:handleToggle()

    -- 标注模式：每帧绘制线框（即使窗口隐藏也保持）
    if self.selectMode then
        self:drawAnnotations()
    end

    if not self.visible then return end

    if self.copyFeedbackTimer > 0 then
        self.copyFeedbackTimer = self.copyFeedbackTimer - dt
        if self.copyFeedbackTimer <= 0 then
            self.copyBtnLabel.text = "复制代码"
            self.copyBtnLabel.fontColor = {255, 255, 255, 230}
        end
    end

    self.refreshTimer = self.refreshTimer + dt
    if self.refreshTimer < self.refreshInterval then return end
    self.refreshTimer = 0

    self.lastCode = self:generateCode()
    self.codeLabel.text = self.lastCode
end

-- ============================================================================
-- 标注模式：DebugRenderer 线框高亮
-- ============================================================================

--- 切换标注模式
function M:toggleSelect()
    self.selectMode = not self.selectMode
    if self.selectMode then
        self.selectBtnLabel.text = "取消标注"
        self.selectBtnLabel.fontColor = {255, 200, 80, 255}
        local scn = self.roomBaseNode:GetScene()
        if scn and not scn:GetComponent("DebugRenderer") then
            scn:CreateComponent("DebugRenderer")
        end
    else
        self.selectBtnLabel.text = "标注模型"
        self.selectBtnLabel.fontColor = {255, 255, 255, 230}
    end
end

--- 标注颜色映射
local ANN_COLORS = {
    floor   = Color(0.2, 0.9, 0.35, 1.0),
    wall    = Color(0.3, 0.55, 1.0, 1.0),
    equip   = Color(1.0, 0.75, 0.15, 1.0),
    prop    = Color(0.9, 0.4, 0.9, 1.0),
    other   = Color(0.85, 0.85, 0.85, 0.7),
}

local function getAnnotationColor(name)
    local lower = name:lower()
    if lower:find("floor") or lower:find("tile") then
        return ANN_COLORS.floor
    elseif lower:find("wall") or lower:find("border") or lower:find("ef_") then
        return ANN_COLORS.wall
    elseif lower:find("equip") or lower:find("server") or lower:find("generator")
        or lower:find("pdu") or lower:find("cool") or lower:find("workshop")
        or lower:find("battery") or lower:find("fan") or lower:find("pipe") then
        return ANN_COLORS.equip
    elseif lower:find("plant") or lower:find("hub") or lower:find("antenna")
        or lower:find("led") or lower:find("screen") or lower:find("window") then
        return ANN_COLORS.prop
    else
        return ANN_COLORS.other
    end
end

function M:drawAnnotations()
    local scn = self.roomBaseNode:GetScene()
    if not scn then return end
    local dr = scn:GetComponent("DebugRenderer")
    if not dr then return end
    self:annotateRecursive(self.roomBaseNode, dr, 0)
end

function M:annotateRecursive(node, dr, depth)
    if depth > 3 then return end
    local n = node:GetNumChildren(false)
    for i = 0, n - 1 do
        local child = node:GetChild(i)
        local name = child.name or ""
        if name ~= "" and not name:find("^Grid") and not name:find("^PlacementGrid") then
            local sm = child:GetComponent("StaticModel")
            if sm then
                local ok, bb = pcall(function() return sm.worldBoundingBox end)
                if ok and bb then
                    local color = getAnnotationColor(name)
                    pcall(function() dr:AddBoundingBox(bb, color, false, false) end)
                end
            end
            self:annotateRecursive(child, dr, depth + 1)
        end
    end
end

-- ============================================================================
-- 代码生成：遍历场景节点树
-- ============================================================================

--- 格式化 Vector3
local function fmtVec3(v)
    return string.format("{%.2f, %.2f, %.2f}", v.x, v.y, v.z)
end

--- 格式化 Quaternion 为欧拉角
local function fmtRot(q)
    local euler = q:EulerAngles()
    -- 跳过接近零的旋转
    if math.abs(euler.x) < 0.1 and math.abs(euler.y) < 0.1 and math.abs(euler.z) < 0.1 then
        return nil
    end
    return string.format("{%.1f, %.1f, %.1f}", euler.x, euler.y, euler.z)
end

--- 从 StaticModel 提取模型和材质信息
local function getModelInfo(node)
    local sm = node:GetComponent("StaticModel")
    if not sm then return nil, nil end

    -- 模型路径
    local modelName = nil
    local mdl = sm:GetModel()
    if mdl then
        modelName = mdl.name or "?"
    end

    -- 材质信息：Material 无 GetShaderParameter，从 technique 推断类型
    local matInfo = nil
    local ok, mat = pcall(function() return sm:GetMaterial(0) end)
    if ok and mat then
        local tok, techName = pcall(function()
            local t = mat:GetTechnique(0)
            return t and (t.name or tostring(t)) or ""
        end)
        if tok and techName and techName ~= "" then
            if techName:find("Alpha") then
                matInfo = "PBR_Alpha"
            elseif techName:find("Unlit") then
                matInfo = "Unlit"
            elseif techName:find("PBR") then
                matInfo = "PBR"
            else
                matInfo = techName
            end
        end
    end

    return modelName, matInfo
end

--- 从节点提取物理体信息
local function getRigidBodyInfo(node)
    local rb = node:GetComponent("RigidBody")
    if not rb then return nil end
    return string.format("mass=%.1f", rb.mass)
end

--- 从节点提取碰撞形状信息
local function getCollisionInfo(node)
    local cs = node:GetComponent("CollisionShape")
    if not cs then return nil end
    local size = cs.size
    if size then
        return string.format("size=" .. fmtVec3(size))
    end
    return "shape"
end

--- 递归遍历节点树，生成代码行
--- @param node Node
--- @param lines table
--- @param indent string
--- @param maxDepth number
--- @param depth number
local function dumpNode(node, lines, indent, maxDepth, depth)
    if depth > maxDepth then return end

    local name = node.name or ""
    -- 跳过引擎内部节点和网格线等
    if name == "" or name:find("^Grid[HV]") then return end

    local pos = node.position
    local scale = node.scale
    local rot = node.rotation

    -- 获取模型和材质
    local modelName, matInfo = getModelInfo(node)
    local rbInfo = getRigidBodyInfo(node)
    local colInfo = getCollisionInfo(node)
    local rotStr = fmtRot(rot)

    -- 颜色标识（与标注线框对应）
    local colorTag = ""
    local lowerName = name:lower()
    if lowerName:find("floor") or lowerName:find("tile") then
        colorTag = "[G]"   -- 绿色
    elseif lowerName:find("wall") or lowerName:find("border") or lowerName:find("ef_") then
        colorTag = "[B]"   -- 蓝色
    elseif lowerName:find("equip") or lowerName:find("server") or lowerName:find("generator")
        or lowerName:find("pdu") or lowerName:find("cool") or lowerName:find("workshop")
        or lowerName:find("battery") or lowerName:find("fan") or lowerName:find("pipe") then
        colorTag = "[Y]"   -- 橙黄
    elseif lowerName:find("plant") or lowerName:find("hub") or lowerName:find("antenna")
        or lowerName:find("led") or lowerName:find("screen") or lowerName:find("window") then
        colorTag = "[P]"   -- 紫色
    end

    -- 节点头
    local add = function(s) lines[#lines + 1] = s end

    add(indent .. colorTag .. '["' .. name .. '"] = {')
    local inner = indent .. "  "

    -- 坐标
    add(inner .. "pos = " .. fmtVec3(pos) .. ",")

    -- 缩放（仅当不是 1,1,1 时显示）
    if math.abs(scale.x - 1) > 0.01 or math.abs(scale.y - 1) > 0.01 or math.abs(scale.z - 1) > 0.01 then
        add(inner .. "scale = " .. fmtVec3(scale) .. ",")
    end

    -- 旋转（仅当不为零时显示）
    if rotStr then
        add(inner .. "rot = " .. rotStr .. ",  -- euler XYZ")
    end

    -- 模型
    if modelName then
        add(inner .. 'model = "' .. modelName .. '",')
    end

    -- 材质类型
    if matInfo then
        add(inner .. 'mat = "' .. matInfo .. '",')
    end

    -- 阴影
    local sm = node:GetComponent("StaticModel")
    if sm then
        add(inner .. "shadow = " .. tostring(sm.castShadows) .. ",")
    end

    -- 物理体
    if rbInfo then
        add(inner .. "rigidBody = { " .. rbInfo .. " },")
    end

    -- 碰撞形状
    if colInfo then
        add(inner .. "collision = { " .. colInfo .. " },")
    end

    -- 子节点
    local numChildren = node:GetNumChildren(false)
    if numChildren > 0 then
        add(inner .. "children = {  -- " .. numChildren .. " nodes")
        local childIndent = inner .. "  "
        for i = 0, numChildren - 1 do
            local child = node:GetChild(i)
            dumpNode(child, lines, childIndent, maxDepth, depth + 1)
        end
        add(inner .. "},")
    end

    add(indent .. "},")
end

--- 生成完整场景代码
function M:generateCode()
    local lines = {}
    local function add(s) lines[#lines + 1] = s end

    -- 头部：世界状态
    local altitude = self.roomMgr.currentAltitude or 0
    local speed = self.roomMgr.ascentSpeed or 0
    local gen, demand, surplus = self.simTick:getPowerData()
    local temp, totalHeat, totalCooling = self.simTick:getThermalData()
    local compute, raw, eff = self.simTick:getComputeData()

    add("-- Scene Dump (realtime)")
    add("-- [G]=Floor [B]=Wall [Y]=Equip [P]=Prop")
    add(string.format("-- altitude=%.1fm  speed=%.2fm/s", altitude, speed))
    add(string.format("-- power: %.0fkW/%.0fkW (%.0f)", gen, demand, surplus))
    add(string.format("-- temp: %.1fC  compute: %.1fGHz", temp, compute))
    add("")

    -- 遍历 roomBaseNode 所有子节点
    add("RoomBase = {")

    local roomNode = self.roomBaseNode
    if roomNode then
        local numChildren = roomNode:GetNumChildren(false)
        add("  -- " .. numChildren .. " top-level nodes")
        add("")

        for i = 0, numChildren - 1 do
            local child = roomNode:GetChild(i)
            dumpNode(child, lines, "  ", 2, 0)  -- 最多遍历 3 层深度
        end
    end

    -- 扩展地板汇总
    if self.floorMgr then
        add("")
        add("  _floor = {")
        add(string.format("    total = %d,", self.floorMgr:getFloorCount()))
        add(string.format("    expanded = %d,", self.floorMgr:getExpandedCount()))
        add("  },")
    end

    -- 设备汇总
    local all = self.equipMgr:getAll()
    local onCount = 0
    for _, eq in ipairs(all) do if eq.enabled then onCount = onCount + 1 end end
    add("")
    add(string.format("  _equipment = {  -- %d placed, %d on", #all, onCount))
    for _, eq in ipairs(all) do
        local tmpl = EquipmentDB.get(eq.templateId)
        local pwStr = ""
        if tmpl then
            if tmpl.powerOutput and tmpl.powerOutput > 0 then
                pwStr = string.format(", pwr=+%.0f", tmpl.powerOutput)
            elseif tmpl.powerDraw and tmpl.powerDraw > 0 then
                pwStr = string.format(", pwr=-%.0f", tmpl.powerDraw)
            end
        end
        local state = eq.enabled and "ON" or "OFF"
        add(string.format('    {id=%d, "%s", grid={%d,%d}, %s%s},',
            eq.id, eq.name, eq.gridX, eq.gridZ, state, pwStr))
    end
    add("  },")

    add("}")

    return table.concat(lines, "\n")
end

return M
