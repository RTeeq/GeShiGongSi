-- ============================================================================
-- building/FloorManager.lua — 地板格子管理器
-- 跟踪已有地板格、创建 3D 地板节点、计算可扩展位置、显示扩展线框
-- ============================================================================

local Config  = require("config.GameConfig")
local Helpers = require("utils.Helpers")

local M = {}
M.__index = M

local GRID = Config.Room.GRID_SIZE  -- 1.0m

-- 最大允许网格范围（相对于初始房间原点，向四个方向可扩展）
local MAX_EXPAND = 6  -- 每个方向最多多扩展 6 格

--- 初始房间网格范围 (0-based)
local INIT_COLS = math.floor(Config.Room.WIDTH / GRID)   -- 12
local INIT_ROWS = math.floor(Config.Room.DEPTH / GRID)   -- 10

-- 扩展后最大范围
local MIN_GX = -MAX_EXPAND
local MIN_GZ = -MAX_EXPAND
local MAX_GX = INIT_COLS + MAX_EXPAND - 1   -- 17
local MAX_GZ = INIT_ROWS + MAX_EXPAND - 1   -- 15

--- @param roomBaseNode Node
function M.new(roomBaseNode)
    local self = setmetatable({}, M)
    self.roomBaseNode = roomBaseNode
    self.floorCells = {}         -- "gx,gz" -> true
    self.floorNodes = {}         -- "gx,gz" -> Node (扩展的地板3D节点)
    self.expandFrameVisible = false  -- 扩展线框可见状态
    self.expandCells = {}        -- 缓存：可扩展位置列表

    -- 不预标记任何格子，所有地板由 batchAddFloor/addFloor 动态创建

    return self
end

--- 批量扩展地板（跳过已有地板，不要求相邻，直接放置）
--- 使用行合并优化：同一 gz 上连续的 gx 合并为一个大 StaticModel，大幅减少节点数
--- @param cells table  { {gx, gz}, ... }
function M:batchAddFloor(cells)
    -- 先标记所有格子
    local newCells = {}
    for _, cell in ipairs(cells) do
        local gx, gz = cell[1], cell[2]
        local key = gx .. "," .. gz
        if not self.floorCells[key] and self:inBounds(gx, gz) then
            self.floorCells[key] = true
            table.insert(newCells, { gx = gx, gz = gz })
        end
    end

    -- 按 gz 分组
    local rowMap = {}
    for _, c in ipairs(newCells) do
        if not rowMap[c.gz] then rowMap[c.gz] = {} end
        table.insert(rowMap[c.gz], c.gx)
    end

    -- 每行内排序后合并连续段
    for gz, gxList in pairs(rowMap) do
        table.sort(gxList)
        local i = 1
        while i <= #gxList do
            local startGx = gxList[i]
            local endGx = startGx
            while i + 1 <= #gxList and gxList[i + 1] == endGx + 1 do
                i = i + 1
                endGx = gxList[i]
            end
            -- 创建合并地板 [startGx..endGx] × gz
            self:createMergedFloorStrip(startGx, endGx, gz)
            i = i + 1
        end
    end

    self:refreshExpandCells()
end

--- 格子坐标 → 世界 XZ（格子中心）
function M:gridToWorld(gx, gz)
    local W = Config.Room.WIDTH
    local D = Config.Room.DEPTH
    local x = -W / 2 + gx * GRID + GRID / 2
    local z = -D / 2 + gz * GRID + GRID / 2
    return x, z
end

--- 是否有地板
function M:hasFloor(gx, gz)
    return self.floorCells[gx .. "," .. gz] == true
end

--- 是否在最大范围内
function M:inBounds(gx, gz)
    return gx >= MIN_GX and gx <= MAX_GX and gz >= MIN_GZ and gz <= MAX_GZ
end

--- 添加一个地板格子
function M:addFloor(gx, gz)
    local key = gx .. "," .. gz
    if self.floorCells[key] then return false end  -- 已有
    if not self:inBounds(gx, gz) then return false end

    -- 必须与已有地板相邻
    if not self:isAdjacentToFloor(gx, gz) then return false end

    self.floorCells[key] = true
    self:createFloorTile(gx, gz)
    self:refreshExpandCells()
    return true
end

--- 检查 (gx,gz) 是否与已有地板相邻
function M:isAdjacentToFloor(gx, gz)
    local dirs = { {1,0}, {-1,0}, {0,1}, {0,-1} }
    for _, d in ipairs(dirs) do
        if self.floorCells[(gx + d[1]) .. "," .. (gz + d[2])] then
            return true
        end
    end
    return false
end

--- 创建合并后的地板条（多个连续 gx 合并为一个 StaticModel）
--- @param startGx number 起始网格 X
--- @param endGx number 结束网格 X（含）
--- @param gz number 网格 Z
function M:createMergedFloorStrip(startGx, endGx, gz)
    local count = endGx - startGx + 1
    -- 中心点 gx 的世界坐标
    local centerGx = (startGx + endGx) / 2
    local wx, wz = self:gridToWorld(math.floor(centerGx), gz)
    -- 修正中心偏移（当 count 为偶数时需要 +0.5 格）
    if count % 2 == 0 then
        wx = wx + GRID / 2
    end
    -- 精确计算中心
    local W = Config.Room.WIDTH
    wx = -W / 2 + startGx * GRID + count * GRID / 2

    local mat = Helpers.makeLowpolyMat(0.72, 0.58, 0.38, 0.0, 0.8)
    local stripKey = startGx .. "_" .. endGx .. "," .. gz
    local node = self.roomBaseNode:CreateChild("FloorStrip_" .. stripKey)
    node.position = Vector3(wx, -0.05, wz)
    node.scale = Vector3(GRID * count, 0.1, GRID)
    local model = node:CreateComponent("StaticModel")
    model:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    model:SetMaterial(mat)
    model.castShadows = false

    -- 添加静态碰撞体
    Helpers.addStaticBoxCollider(node)

    -- 所有格子指向同一个合并节点（方便后续单格扩展时查找）
    for gx = startGx, endGx do
        self.floorNodes[gx .. "," .. gz] = node
    end
end

--- 创建单个地板的 3D 方块
function M:createFloorTile(gx, gz)
    local key = gx .. "," .. gz
    if self.floorNodes[key] then return end

    local wx, wz = self:gridToWorld(gx, gz)
    local mat = Helpers.makeLowpolyMat(0.72, 0.58, 0.38, 0.0, 0.8)
    local node = self.roomBaseNode:CreateChild("FloorTile_" .. key)
    node.position = Vector3(wx, -0.05, wz)
    node.scale = Vector3(GRID, 0.1, GRID)
    local model = node:CreateComponent("StaticModel")
    model:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    model:SetMaterial(mat)
    model.castShadows = false

    -- 添加静态碰撞体
    Helpers.addStaticBoxCollider(node)

    self.floorNodes[key] = node
end

--- 计算所有可扩展位置（与已有地板相邻且无地板的空位）
function M:refreshExpandCells()
    self.expandCells = {}
    local checked = {}
    local dirs = { {1,0}, {-1,0}, {0,1}, {0,-1} }

    for key, _ in pairs(self.floorCells) do
        local gx, gz = key:match("^(-?%d+),(-?%d+)$")
        gx = tonumber(gx)
        gz = tonumber(gz)
        for _, d in ipairs(dirs) do
            local nx, nz = gx + d[1], gz + d[2]
            local nkey = nx .. "," .. nz
            if not self.floorCells[nkey] and not checked[nkey] and self:inBounds(nx, nz) then
                checked[nkey] = true
                table.insert(self.expandCells, { gx = nx, gz = nz })
            end
        end
    end
end

--- 获取可扩展位置列表
function M:getExpandCells()
    if #self.expandCells == 0 then
        self:refreshExpandCells()
    end
    return self.expandCells
end

--- 获取总地板格数
function M:getFloorCount()
    local n = 0
    for _ in pairs(self.floorCells) do n = n + 1 end
    return n
end

--- 获取扩展地板格数（不含初始房间）
function M:getExpandedCount()
    local n = 0
    for key in pairs(self.floorCells) do
        local gx, gz = key:match("^(-?%d+),(-?%d+)$")
        gx = tonumber(gx)
        gz = tonumber(gz)
        if gx < 0 or gx >= INIT_COLS or gz < 0 or gz >= INIT_ROWS then
            n = n + 1
        end
    end
    return n
end

-- ============================================================================
-- 扩展线框可视化
-- ============================================================================

--- 标记扩展线框可见（实际绘制在 drawExpandFrame 中通过 DebugRenderer 每帧进行）
function M:showExpandFrame()
    self.expandFrameVisible = true
    self:refreshExpandCells()
end

--- 隐藏扩展线框
function M:hideExpandFrame()
    self.expandFrameVisible = false
end

--- 每帧绘制扩展位置线框（使用 DebugRenderer，无 StaticModel 节点开销）
--- 由外部在 BuildMode:updateFloorPlacing 中调用
function M:drawExpandFrame()
    if not self.expandFrameVisible then return end
    local scn = self.roomBaseNode:GetScene()
    if not scn then return end
    local dr = scn:GetComponent("DebugRenderer")
    if not dr then return end

    local frameColor = Color(0.3, 0.9, 0.4, 0.6)
    local y = 0.02

    for _, cell in ipairs(self.expandCells) do
        local wx, wz = self:gridToWorld(cell.gx, cell.gz)
        local half = GRID / 2
        -- 画方格四条边
        local p1 = Vector3(wx - half, y, wz - half)
        local p2 = Vector3(wx + half, y, wz - half)
        local p3 = Vector3(wx + half, y, wz + half)
        local p4 = Vector3(wx - half, y, wz + half)
        dr:AddLine(p1, p2, frameColor, false)
        dr:AddLine(p2, p3, frameColor, false)
        dr:AddLine(p3, p4, frameColor, false)
        dr:AddLine(p4, p1, frameColor, false)
    end
end

--- 删除一个地板格子
function M:removeFloor(gx, gz)
    local key = gx .. "," .. gz
    if not self.floorCells[key] then return false end

    self.floorCells[key] = nil

    -- 移除 3D 节点
    local node = self.floorNodes[key]
    if node then
        -- 收集共享同一节点的其他格子（先清 table 引用再操作节点）
        local siblings = {}
        for k, n in pairs(self.floorNodes) do
            if n == node then
                table.insert(siblings, k)
                self.floorNodes[k] = nil  -- 先断开所有引用
            end
        end

        -- 移除旧的合并节点（所有引用已断开，安全删除）
        node:Remove()

        -- 为剩余共享格子重建单独的地板节点（跳过被删除的格子）
        for _, sKey in ipairs(siblings) do
            if sKey ~= key then
                local sgx, sgz = sKey:match("^(-?%d+),(-?%d+)$")
                if sgx then
                    self:createFloorTile(tonumber(sgx), tonumber(sgz))
                end
            end
        end
    end

    self:refreshExpandCells()
    return true
end

--- 检查指定格子是否为可扩展位置
function M:isExpandCell(gx, gz)
    if self.floorCells[gx .. "," .. gz] then return false end
    if not self:inBounds(gx, gz) then return false end
    return self:isAdjacentToFloor(gx, gz)
end

--- 获取所有地板坐标列表 {{gx,gz}, ...}
function M:getAllCells()
    local result = {}
    for key in pairs(self.floorCells) do
        local gx, gz = key:match("^(-?%d+),(-?%d+)$")
        table.insert(result, { tonumber(gx), tonumber(gz) })
    end
    return result
end

--- 清空所有地板
function M:removeAllFloors()
    -- 先收集所有唯一节点到数组中，再清空 table 引用，最后批量删除节点
    local uniqueNodes = {}
    local seen = {}
    for key, node in pairs(self.floorNodes) do
        if node and not seen[node] then
            seen[node] = true
            uniqueNodes[#uniqueNodes + 1] = node
        end
    end

    -- 先断开所有引用
    self.floorCells = {}
    self.floorNodes = {}

    -- 再安全删除节点
    for _, node in ipairs(uniqueNodes) do
        node:Remove()
    end

    self:refreshExpandCells()
end

return M
