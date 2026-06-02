-- ============================================================================
-- building/MeshEditor.lua — 网格编辑器（顶点/边/面模式）
-- 功能: 解析模型数据、拓扑构建、可视化覆盖、元素选择、顶点移动
-- ============================================================================

local M = {}
M.__index = M

-- 编辑模式常量
M.MODE_VERTEX = 1
M.MODE_EDGE   = 2
M.MODE_FACE   = 3

-- 可视化颜色
local COLOR_VERTEX       = Color(0.0, 1.0, 0.5, 1.0)
local COLOR_VERTEX_SEL   = Color(1.0, 0.8, 0.0, 1.0)
local COLOR_EDGE         = Color(0.3, 0.7, 1.0, 0.6)
local COLOR_EDGE_SEL     = Color(1.0, 0.6, 0.0, 1.0)
local COLOR_FACE         = Color(0.2, 0.5, 1.0, 0.15)
local COLOR_FACE_SEL     = Color(1.0, 0.5, 0.0, 0.3)
local COLOR_NORMAL       = Color(0.5, 0.5, 1.0, 0.4)

-- 选择阈值
local VERTEX_PICK_RADIUS = 12  -- 屏幕像素半径
local EDGE_PICK_DIST     = 8   -- 屏幕像素距离

--- 创建 MeshEditor 实例
---@param scene Scene
---@param cameraNode Node
function M.new(scene, cameraNode)
    local self = setmetatable({}, M)
    self.scene      = scene
    self.cameraNode = cameraNode
    self.active     = false
    self.mode       = M.MODE_VERTEX

    -- 编辑目标
    self.targetNode = nil
    self.targetSm   = nil  -- StaticModel/AnimatedModel

    -- 解析后的网格数据
    self.vertices   = {}   -- { {pos=Vector3, normal=Vector3, worldPos=Vector3} }
    self.indices    = {}   -- { int, int, int, ... } 三角形顶点索引（1-based）
    self.edges      = {}   -- { {v1=int, v2=int} } 唯一边（1-based 顶点索引）
    self.faces      = {}   -- { {v1=int, v2=int, v3=int} } 三角形面（1-based 顶点索引）

    -- 原始缓冲区引用
    self.vertexBuffer = nil
    self.indexBuffer  = nil
    self.vertexSize   = 0   -- 单顶点字节数
    self.posOffset    = 0   -- 位置属性偏移
    self.normalOffset = -1  -- 法线属性偏移（-1=无）
    self.vertexStart  = 0   -- geometry 顶点起始

    -- 选择状态
    self.selectedVertices = {} -- { [vertIdx]=true }
    self.selectedEdges    = {} -- { [edgeIdx]=true }
    self.selectedFaces    = {} -- { [faceIdx]=true }

    -- 拖拽状态
    self.dragging      = false
    self.dragStartPos  = nil   -- Vector3 世界坐标
    self.dragOffset    = nil   -- 拖拽方向 (沿相机平面)

    -- 回调
    self.onModeChange = nil  -- function(mode)

    return self
end

--- 是否处于活跃状态
function M:isActive()
    return self.active
end

--- 获取当前模式
function M:getMode()
    return self.mode
end

--- 获取模式名称
function M:getModeName()
    if self.mode == M.MODE_VERTEX then return "顶点"
    elseif self.mode == M.MODE_EDGE then return "边"
    elseif self.mode == M.MODE_FACE then return "面"
    end
    return "?"
end

-- ============================================================================
-- 进入/退出
-- ============================================================================

--- 进入网格编辑模式
---@param node Node 目标节点（含 StaticModel/AnimatedModel）
function M:enter(node)
    if self.active then self:exit() end
    if not node then return false end

    local sm = node:GetComponent("StaticModel")
    if not sm then sm = node:GetComponent("AnimatedModel") end
    if not sm then
        print("[MeshEditor] 目标节点无模型组件")
        return false
    end

    self.targetNode = node
    self.targetSm   = sm
    self.active     = true
    self.mode       = M.MODE_VERTEX

    -- 解析模型数据
    local ok = self:_parseModelData()
    if not ok then
        print("[MeshEditor] 模型数据解析失败")
        self.active = false
        return false
    end

    -- 构建拓扑（边列表）
    self:_buildTopology()

    -- 更新世界坐标
    self:_updateWorldPositions()

    print("[MeshEditor] 进入网格编辑: " .. #self.vertices .. " 顶点, "
          .. #self.faces .. " 面, " .. #self.edges .. " 边")
    return true
end

--- 退出网格编辑模式
function M:exit()
    if not self.active then return end

    self.active = false
    self.targetNode = nil
    self.targetSm   = nil
    self.vertices   = {}
    self.indices    = {}
    self.edges      = {}
    self.faces      = {}
    self.vertexBuffer = nil
    self.indexBuffer  = nil
    self.selectedVertices = {}
    self.selectedEdges    = {}
    self.selectedFaces    = {}
    self.dragging    = false

    print("[MeshEditor] 退出网格编辑")
end

--- 设置编辑模式
---@param mode number  MODE_VERTEX / MODE_EDGE / MODE_FACE
function M:setMode(mode)
    if mode < M.MODE_VERTEX or mode > M.MODE_FACE then return end
    self.mode = mode
    -- 清除选择
    self.selectedVertices = {}
    self.selectedEdges    = {}
    self.selectedFaces    = {}
    self.dragging = false
    if self.onModeChange then
        self.onModeChange(mode)
    end
    print("[MeshEditor] 切换模式: " .. self:getModeName())
end

-- ============================================================================
-- 模型数据解析
-- ============================================================================

--- 解析 StaticModel 的顶点和索引数据
---@return boolean 成功
function M:_parseModelData()
    local model = nil
    pcall(function() model = self.targetSm:GetModel() end)
    if not model then return false end

    local numGeom = model:GetNumGeometries()
    if numGeom < 1 then return false end

    -- 取第一个 geometry 的 LOD 0
    local geom = nil
    pcall(function() geom = model:GetGeometry(0, 0) end)
    if not geom then return false end

    -- 获取 VertexBuffer
    local vb = nil
    pcall(function() vb = geom:GetVertexBuffer(0) end)
    if not vb then return false end

    -- 获取 IndexBuffer
    local ib = nil
    pcall(function() ib = geom:GetIndexBuffer() end)
    if not ib then return false end

    -- 检查顶点属性
    local hasPos = vb:HasElement(SEM_POSITION, 0)
    if not hasPos then
        print("[MeshEditor] 顶点缓冲无位置属性")
        return false
    end

    self.vertexBuffer = vb
    self.indexBuffer  = ib
    self.vertexSize   = vb:GetVertexSize()
    self.posOffset    = vb:GetElementOffset(SEM_POSITION, 0)
    self.vertexStart  = geom:GetVertexStart()

    -- 法线偏移
    if vb:HasElement(SEM_NORMAL, 0) then
        self.normalOffset = vb:GetElementOffset(SEM_NORMAL, 0)
    else
        self.normalOffset = -1
    end

    -- 读取顶点位置
    local vCount = vb:GetVertexCount()
    local vData = vb:GetData()
    self.vertices = {}

    for i = 0, vCount - 1 do
        local byteOffset = i * self.vertexSize + self.posOffset
        vData:Seek(byteOffset)
        local pos = vData:ReadVector3()

        local normal = Vector3(0, 1, 0)
        if self.normalOffset >= 0 then
            vData:Seek(i * self.vertexSize + self.normalOffset)
            normal = vData:ReadVector3()
        end

        self.vertices[i + 1] = {
            pos    = pos,
            normal = normal,
            worldPos = Vector3(0, 0, 0),  -- 稍后更新
        }
    end

    -- 读取索引
    local iCount = geom:GetIndexCount()
    local iStart = geom:GetIndexStart()
    local iSize = ib:GetIndexSize()
    local iData = ib:GetData()
    self.indices = {}
    self.faces   = {}

    iData:Seek(iStart * iSize)
    for i = 1, iCount do
        local idx
        if iSize == 2 then
            idx = iData:ReadUShort()
        else
            idx = iData:ReadUInt()
        end
        -- 转换为 1-based 并减去 vertexStart
        self.indices[i] = idx - self.vertexStart + 1
    end

    -- 构建面列表（每3个索引=1个三角形）
    for i = 1, #self.indices - 2, 3 do
        table.insert(self.faces, {
            v1 = self.indices[i],
            v2 = self.indices[i + 1],
            v3 = self.indices[i + 2],
        })
    end

    print("[MeshEditor] 解析完成: " .. #self.vertices .. " 顶点, " .. #self.faces .. " 面")
    return true
end

-- ============================================================================
-- 拓扑构建
-- ============================================================================

--- 从面列表提取唯一边
function M:_buildTopology()
    self.edges = {}
    local edgeSet = {} -- key="min_max" → edgeIndex

    for _, face in ipairs(self.faces) do
        local verts = { face.v1, face.v2, face.v3 }
        for j = 1, 3 do
            local a = verts[j]
            local b = verts[(j % 3) + 1]
            local lo = math.min(a, b)
            local hi = math.max(a, b)
            local key = lo .. "_" .. hi
            if not edgeSet[key] then
                table.insert(self.edges, { v1 = lo, v2 = hi })
                edgeSet[key] = #self.edges
            end
        end
    end
end

--- 更新所有顶点的世界坐标
function M:_updateWorldPositions()
    if not self.targetNode then return end
    local transform = self.targetNode.worldTransform
    for _, vert in ipairs(self.vertices) do
        vert.worldPos = transform * vert.pos
    end
end

-- ============================================================================
-- 每帧绘制覆盖层
-- ============================================================================

--- 绘制网格覆盖（每帧调用）
function M:drawOverlay()
    if not self.active then return end

    local dbg = self.scene:GetComponent("DebugRenderer")
    if not dbg then return end

    -- 更新世界坐标
    self:_updateWorldPositions()

    if self.mode == M.MODE_VERTEX then
        self:_drawVertices(dbg)
    elseif self.mode == M.MODE_EDGE then
        self:_drawEdges(dbg)
    elseif self.mode == M.MODE_FACE then
        self:_drawFaces(dbg)
    end
end

--- 绘制顶点模式覆盖
---@param dbg DebugRenderer
function M:_drawVertices(dbg)
    for i, vert in ipairs(self.vertices) do
        local color = self.selectedVertices[i] and COLOR_VERTEX_SEL or COLOR_VERTEX
        dbg:AddCross(vert.worldPos, 0.04, color, false)
    end
end

--- 绘制边模式覆盖
---@param dbg DebugRenderer
function M:_drawEdges(dbg)
    for i, edge in ipairs(self.edges) do
        local v1 = self.vertices[edge.v1]
        local v2 = self.vertices[edge.v2]
        if v1 and v2 then
            local color = self.selectedEdges[i] and COLOR_EDGE_SEL or COLOR_EDGE
            dbg:AddLine(v1.worldPos, v2.worldPos, color, false)
        end
    end
end

--- 绘制面模式覆盖
---@param dbg DebugRenderer
function M:_drawFaces(dbg)
    for i, face in ipairs(self.faces) do
        local v1 = self.vertices[face.v1]
        local v2 = self.vertices[face.v2]
        local v3 = self.vertices[face.v3]
        if v1 and v2 and v3 then
            local color = self.selectedFaces[i] and COLOR_FACE_SEL or COLOR_FACE
            dbg:AddTriangle(v1.worldPos, v2.worldPos, v3.worldPos, color, false)
            -- 边框线
            local lineColor = self.selectedFaces[i] and COLOR_EDGE_SEL or COLOR_EDGE
            dbg:AddLine(v1.worldPos, v2.worldPos, lineColor, false)
            dbg:AddLine(v2.worldPos, v3.worldPos, lineColor, false)
            dbg:AddLine(v3.worldPos, v1.worldPos, lineColor, false)
        end
    end
end

-- ============================================================================
-- 元素选择（屏幕空间拾取）
-- ============================================================================

--- 处理鼠标点击选择
---@param shiftDown boolean  是否按住 Shift（追加选择）
---@return boolean  是否命中了元素
function M:pick(shiftDown)
    if not self.active then return false end

    local camera = self.cameraNode:GetComponent("Camera")
    if not camera then return false end

    local gw = graphics:GetWidth()
    local gh = graphics:GetHeight()
    if gw <= 0 or gh <= 0 then return false end

    local mx = input.mousePosition.x
    local my = input.mousePosition.y

    if self.mode == M.MODE_VERTEX then
        return self:_pickVertex(camera, mx, my, gw, gh, shiftDown)
    elseif self.mode == M.MODE_EDGE then
        return self:_pickEdge(camera, mx, my, gw, gh, shiftDown)
    elseif self.mode == M.MODE_FACE then
        return self:_pickFace(camera, mx, my, gw, gh, shiftDown)
    end
    return false
end

--- 拾取顶点
function M:_pickVertex(camera, mx, my, gw, gh, shiftDown)
    local bestIdx = nil
    local bestDist = VERTEX_PICK_RADIUS * VERTEX_PICK_RADIUS

    for i, vert in ipairs(self.vertices) do
        local screenPos = camera:WorldToScreenPoint(vert.worldPos)
        local sx = screenPos.x * gw
        local sy = screenPos.y * gh
        -- 检查是否在相机前方（z > 0）
        if screenPos.z > 0 then
            local dx = sx - mx
            local dy = sy - my
            local distSq = dx * dx + dy * dy
            if distSq < bestDist then
                bestDist = distSq
                bestIdx = i
            end
        end
    end

    if bestIdx then
        if shiftDown then
            -- 切换选择
            if self.selectedVertices[bestIdx] then
                self.selectedVertices[bestIdx] = nil
            else
                self.selectedVertices[bestIdx] = true
            end
        else
            self.selectedVertices = { [bestIdx] = true }
        end
        return true
    else
        if not shiftDown then
            self.selectedVertices = {}
        end
        return false
    end
end

--- 拾取边（屏幕空间点到线段距离）
function M:_pickEdge(camera, mx, my, gw, gh, shiftDown)
    local bestIdx = nil
    local bestDist = EDGE_PICK_DIST

    for i, edge in ipairs(self.edges) do
        local v1 = self.vertices[edge.v1]
        local v2 = self.vertices[edge.v2]
        if v1 and v2 then
            local s1 = camera:WorldToScreenPoint(v1.worldPos)
            local s2 = camera:WorldToScreenPoint(v2.worldPos)
            if s1.z > 0 and s2.z > 0 then
                local dist = self:_pointToSegmentDist(
                    mx, my,
                    s1.x * gw, s1.y * gh,
                    s2.x * gw, s2.y * gh
                )
                if dist < bestDist then
                    bestDist = dist
                    bestIdx = i
                end
            end
        end
    end

    if bestIdx then
        if shiftDown then
            if self.selectedEdges[bestIdx] then
                self.selectedEdges[bestIdx] = nil
            else
                self.selectedEdges[bestIdx] = true
            end
        else
            self.selectedEdges = { [bestIdx] = true }
        end
        return true
    else
        if not shiftDown then
            self.selectedEdges = {}
        end
        return false
    end
end

--- 拾取面（射线与三角形相交）
function M:_pickFace(camera, mx, my, gw, gh, shiftDown)
    local ray = camera:GetScreenRay(mx / gw, my / gh)

    local bestIdx = nil
    local bestT = math.huge

    for i, face in ipairs(self.faces) do
        local v1 = self.vertices[face.v1]
        local v2 = self.vertices[face.v2]
        local v3 = self.vertices[face.v3]
        if v1 and v2 and v3 then
            local t = self:_rayTriangleIntersect(
                ray.origin, ray.direction,
                v1.worldPos, v2.worldPos, v3.worldPos
            )
            if t and t > 0 and t < bestT then
                bestT = t
                bestIdx = i
            end
        end
    end

    if bestIdx then
        if shiftDown then
            if self.selectedFaces[bestIdx] then
                self.selectedFaces[bestIdx] = nil
            else
                self.selectedFaces[bestIdx] = true
            end
        else
            self.selectedFaces = { [bestIdx] = true }
        end
        return true
    else
        if not shiftDown then
            self.selectedFaces = {}
        end
        return false
    end
end

-- ============================================================================
-- 顶点移动
-- ============================================================================

--- 获取选中的顶点索引列表（所有模式汇总到顶点层）
---@return table  { int, int, ... } 1-based 顶点索引
function M:getSelectedVertexIndices()
    local result = {}
    local added = {}

    if self.mode == M.MODE_VERTEX then
        for idx, _ in pairs(self.selectedVertices) do
            if not added[idx] then
                table.insert(result, idx)
                added[idx] = true
            end
        end
    elseif self.mode == M.MODE_EDGE then
        for edgeIdx, _ in pairs(self.selectedEdges) do
            local edge = self.edges[edgeIdx]
            if edge then
                if not added[edge.v1] then table.insert(result, edge.v1); added[edge.v1] = true end
                if not added[edge.v2] then table.insert(result, edge.v2); added[edge.v2] = true end
            end
        end
    elseif self.mode == M.MODE_FACE then
        for faceIdx, _ in pairs(self.selectedFaces) do
            local face = self.faces[faceIdx]
            if face then
                if not added[face.v1] then table.insert(result, face.v1); added[face.v1] = true end
                if not added[face.v2] then table.insert(result, face.v2); added[face.v2] = true end
                if not added[face.v3] then table.insert(result, face.v3); added[face.v3] = true end
            end
        end
    end

    return result
end

--- 移动选中的顶点（世界空间偏移）
---@param worldDelta Vector3  世界坐标偏移量
function M:moveSelectedVertices(worldDelta)
    if not self.active or not self.targetNode then return end

    local selected = self:getSelectedVertexIndices()
    if #selected == 0 then return end

    -- 将世界偏移转换为本地偏移
    local invTransform = self.targetNode.worldTransform:Inverse()
    local localOrigin = invTransform * Vector3(0, 0, 0)
    local localDelta = invTransform * worldDelta - localOrigin

    -- 更新顶点位置
    for _, idx in ipairs(selected) do
        local vert = self.vertices[idx]
        if vert then
            vert.pos = vert.pos + localDelta
        end
    end

    -- 写回 VertexBuffer
    self:_commitMeshData(selected)
end

--- 写回修改的顶点数据到 VertexBuffer
---@param modifiedIndices table  修改过的顶点索引列表（1-based）
function M:_commitMeshData(modifiedIndices)
    if not self.vertexBuffer then return end

    local vData = self.vertexBuffer:GetData()
    if not vData then return end

    for _, idx in ipairs(modifiedIndices) do
        local vert = self.vertices[idx]
        if vert then
            local byteOffset = (idx - 1) * self.vertexSize + self.posOffset
            vData:Seek(byteOffset)
            vData:WriteVector3(vert.pos)
        end
    end

    -- 将修改后的数据写回 buffer
    self.vertexBuffer:SetData(vData)
end

-- ============================================================================
-- 拖拽处理
-- ============================================================================

--- 开始拖拽选中的顶点
---@return boolean 是否开始了拖拽
function M:beginDrag()
    local selected = self:getSelectedVertexIndices()
    if #selected == 0 then return false end

    self.dragging = true

    -- 保存拖拽前的顶点位置（用于撤销）
    self.dragOrigPositions = {}
    for _, idx in ipairs(selected) do
        local vert = self.vertices[idx]
        if vert then
            self.dragOrigPositions[idx] = Vector3(vert.pos.x, vert.pos.y, vert.pos.z)
        end
    end

    return true
end

--- 结束拖拽
---@return table|nil  撤销动作 { undo=fn, redo=fn, desc=string }
function M:endDrag()
    if not self.dragging then return nil end
    self.dragging = false

    -- 构建撤销动作
    local origPos = self.dragOrigPositions
    self.dragOrigPositions = nil

    if not origPos then return nil end

    -- 收集当前位置作为 redo 数据
    local newPos = {}
    for idx, _ in pairs(origPos) do
        local vert = self.vertices[idx]
        if vert then
            newPos[idx] = Vector3(vert.pos.x, vert.pos.y, vert.pos.z)
        end
    end

    local selfRef = self
    return {
        desc = "移动 " .. self:getModeName(),
        undo = function()
            if not selfRef.active then return end
            for idx, pos in pairs(origPos) do
                local vert = selfRef.vertices[idx]
                if vert then
                    vert.pos = pos
                end
            end
            local idxList = {}
            for idx, _ in pairs(origPos) do table.insert(idxList, idx) end
            selfRef:_commitMeshData(idxList)
        end,
        redo = function()
            if not selfRef.active then return end
            for idx, pos in pairs(newPos) do
                local vert = selfRef.vertices[idx]
                if vert then
                    vert.pos = pos
                end
            end
            local idxList = {}
            for idx, _ in pairs(newPos) do table.insert(idxList, idx) end
            selfRef:_commitMeshData(idxList)
        end,
    }
end

-- ============================================================================
-- 数学工具
-- ============================================================================

--- 点到线段的距离（2D 屏幕空间）
function M:_pointToSegmentDist(px, py, ax, ay, bx, by)
    local dx = bx - ax
    local dy = by - ay
    local lenSq = dx * dx + dy * dy
    if lenSq < 0.001 then
        local ex = px - ax
        local ey = py - ay
        return math.sqrt(ex * ex + ey * ey)
    end

    local t = ((px - ax) * dx + (py - ay) * dy) / lenSq
    t = math.max(0, math.min(1, t))
    local projX = ax + t * dx
    local projY = ay + t * dy
    local ex = px - projX
    local ey = py - projY
    return math.sqrt(ex * ex + ey * ey)
end

--- 射线与三角形相交（Möller–Trumbore）
---@return number|nil  交点的 t 值（沿射线方向），nil=不相交
function M:_rayTriangleIntersect(orig, dir, v0, v1, v2)
    local EPSILON = 1e-7
    local edge1 = v1 - v0
    local edge2 = v2 - v0
    local h = dir:CrossProduct(edge2)
    local a = edge1:DotProduct(h)

    if a > -EPSILON and a < EPSILON then return nil end

    local f = 1.0 / a
    local s = orig - v0
    local u = f * s:DotProduct(h)
    if u < 0 or u > 1 then return nil end

    local q = s:CrossProduct(edge1)
    local v = f * dir:DotProduct(q)
    if v < 0 or u + v > 1 then return nil end

    local t = f * edge2:DotProduct(q)
    if t > EPSILON then return t end
    return nil
end

return M
