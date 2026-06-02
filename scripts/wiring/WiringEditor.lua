-- ============================================================================
-- wiring/WiringEditor.lua — 布线编辑器
-- J 键切换进入/退出布线模式（仅在建造模式下可用）
-- 操作流程：
--   1. 左键点击设备 A → 标记为线缆起点
--   2. 左键点击设备 B → 在 A→B 之间创建线缆
--   3. 右键 / ESC → 取消当前选择
--   4. 数字键 1/2/3 → 切换线缆等级（basic/standard/heavy）
--   5. X 键 → 删除光标下的线缆
-- ============================================================================

local Wire        = require("wiring.Wire")
local EquipmentDB = require("equipment.EquipmentDB")
local EventBus    = require("core.EventBus")

local M = {}
M.__index = M

--- 创建布线编辑器
---@param wiringGraph table   WiringGraph 实例
---@param wireRenderer table  WireRenderer 实例
---@param equipMgr table      EquipmentManager 实例
---@param scene Scene
---@param cameraNode Node
---@return table WiringEditor
function M.new(wiringGraph, wireRenderer, equipMgr, scene, cameraNode)
    local self = setmetatable({}, M)
    self.graph        = wiringGraph
    self.renderer     = wireRenderer
    self.equipMgr     = equipMgr
    self.scene        = scene
    self.cameraNode   = cameraNode

    -- 编辑状态
    self.active       = false    -- 布线模式是否激活
    self.fromEquipId  = nil      -- 线缆起点设备 ID（nil = 未选择）
    self.currentGrade = Wire.Grade.BASIC  -- 当前线缆等级

    -- 悬停的设备 ID
    self.hoverEquipId = nil

    -- 提示文字
    self.promptText   = ""

    -- 需要 UI 重建标记
    self._needRebuild = false

    return self
end

--- 进入布线模式
function M:enter()
    if self.active then return end
    self.active = true
    self.fromEquipId = nil
    self.hoverEquipId = nil
    self.renderer:setVisible(true)
    self.renderer:sync()
    self:_updatePrompt()
    self._needRebuild = true
    print("[WiringEditor] 布线模式 ON")
end

--- 退出布线模式
function M:exit()
    if not self.active then return end
    self.active = false
    self.fromEquipId = nil
    self.hoverEquipId = nil
    self.renderer:clearHighlight()
    self.renderer:setVisible(false)
    self:_updatePrompt()
    self._needRebuild = true
    print("[WiringEditor] 布线模式 OFF")
end

--- 切换布线模式
function M:toggle()
    if self.active then
        self:exit()
    else
        self:enter()
    end
end

--- 是否处于布线模式
---@return boolean
function M:isActive()
    return self.active
end

--- 获取提示文字
---@return string
function M:getPromptText()
    return self.promptText
end

--- 消费重建标记
---@return boolean
function M:consumeRebuild()
    if self._needRebuild then
        self._needRebuild = false
        return true
    end
    return false
end

--- 每帧更新（在建造模式 update 之后调用）
---@param dt number
function M:update(dt)
    if not self.active then return end

    -- 线缆等级切换（数字键 1/2/3）
    if input:GetKeyPress(KEY_1) then
        self.currentGrade = Wire.Grade.BASIC
        self:_updatePrompt()
    elseif input:GetKeyPress(KEY_2) then
        self.currentGrade = Wire.Grade.STANDARD
        self:_updatePrompt()
    elseif input:GetKeyPress(KEY_3) then
        self.currentGrade = Wire.Grade.HEAVY
        self:_updatePrompt()
    end

    -- ESC / 右键取消当前选择
    if input:GetKeyPress(KEY_ESCAPE) or input:GetMouseButtonPress(MOUSEB_RIGHT) then
        if self.fromEquipId then
            self.fromEquipId = nil
            self.renderer:clearHighlight()
            self:_updatePrompt()
        else
            self:exit()
        end
        return
    end

    -- 射线检测悬停的设备
    self.hoverEquipId = self:_raycastEquipment()

    -- 高亮悬停设备的关联线缆（如果未选中起点）
    if not self.fromEquipId and self.hoverEquipId then
        self.renderer:highlightForEquip(self.hoverEquipId)
    end

    -- X 键删除悬停设备关联的线缆（删除模式）
    if input:GetKeyPress(KEY_X) and self.hoverEquipId then
        local removed = self.graph:removeAllForEquip(self.hoverEquipId)
        if removed > 0 then
            print("[WiringEditor] 删除设备 #" .. self.hoverEquipId .. " 的 " .. removed .. " 条线缆")
            self.renderer:sync()
        end
    end

    -- 左键点击设备
    if input:GetMouseButtonPress(MOUSEB_LEFT) then
        local clickId = self.hoverEquipId
        if clickId then
            if not self.fromEquipId then
                -- 选择起点
                self.fromEquipId = clickId
                self.renderer:highlightForEquip(clickId)
                self:_updatePrompt()
                print("[WiringEditor] 起点: 设备 #" .. clickId)
            else
                -- 选择终点 → 创建线缆
                if clickId == self.fromEquipId then
                    print("[WiringEditor] 不能连接自身")
                else
                    local wire, err = self.graph:addWire(self.fromEquipId, clickId, self.currentGrade)
                    if wire then
                        print("[WiringEditor] 连线: #" .. self.fromEquipId .. " → #" .. clickId
                              .. " (" .. wire.grade .. ")")
                        self.renderer:sync()
                    else
                        print("[WiringEditor] 连线失败: " .. tostring(err))
                    end
                end
                -- 连完重置（可继续从同一设备开始连线）
                self.fromEquipId = nil
                self.renderer:clearHighlight()
                self:_updatePrompt()
            end
        end
    end

    -- 持续同步渲染（线缆可能因 solver 过载状态变化）
    self.renderer:sync()
end

-- ============================================================================
-- 内部方法
-- ============================================================================

--- 射线检测光标下的设备
---@return number|nil  设备 equipId 或 nil
function M:_raycastEquipment()
    local camera = self.cameraNode:GetComponent("Camera")
    if not camera then return nil end

    local mx = input.mousePosition.x
    local my = input.mousePosition.y
    local ray = camera:GetScreenRay(
        mx / graphics:GetWidth(),
        my / graphics:GetHeight()
    )

    -- Octree raycast
    local result = self.scene:GetComponent("Octree"):RaycastSingle(
        ray, RAY_TRIANGLE, 100.0, DRAWABLE_GEOMETRY
    )
    if not result or not result.node then return nil end

    -- 沿父链查找设备节点（名称以 "Equip_" 开头）
    local node = result.node
    while node do
        local name = node.name or ""
        if name:sub(1, 6) == "Equip_" then
            local idStr = name:sub(7)
            local eqId = tonumber(idStr)
            if eqId and self.equipMgr:get(eqId) then
                return eqId
            end
        end
        local parent = node:GetParent()
        if not parent or parent == self.scene then break end
        node = parent
    end
    return nil
end

--- 更新提示文字
function M:_updatePrompt()
    if not self.active then
        self.promptText = ""
        return
    end

    local gradeNames = {
        [Wire.Grade.BASIC]    = "铜线(100kW)",
        [Wire.Grade.STANDARD] = "电缆(250kW)",
        [Wire.Grade.HEAVY]    = "重型(500kW)",
    }
    local gradeName = gradeNames[self.currentGrade] or "铜线"

    if self.fromEquipId then
        local eq = self.equipMgr:get(self.fromEquipId)
        local name = eq and eq.name or ("#" .. self.fromEquipId)
        self.promptText = "[布线模式] 起点: " .. name
            .. " | 点击目标设备连线 | 右键取消 | 等级: " .. gradeName .. " (1/2/3切换)"
    else
        self.promptText = "[布线模式] 点击设备选择起点 | X删除线缆 | 等级: "
            .. gradeName .. " (1/2/3切换) | J退出"
    end
end

return M
