-- ============================================================================
-- building/MapSeed.lua — 地图种子导入/导出（紧凑识别码版）
-- 将蓝图模式下的地板和设备序列化为短识别码，如 P8K3-ZQVT-4HNR
-- 向后兼容旧 JSON 种子格式
-- ============================================================================

local M = {}

local Wire = require("wiring.Wire")

local SEED_VERSION = 3 -- v3: 增加线缆序列化

-- 线缆等级编码 (2 bit)
local GRADE_TO_IDX = {
    [Wire.Grade.BASIC]    = 0,
    [Wire.Grade.STANDARD] = 1,
    [Wire.Grade.HEAVY]    = 2,
}
local IDX_TO_GRADE = {
    [0] = Wire.Grade.BASIC,
    [1] = Wire.Grade.STANDARD,
    [2] = Wire.Grade.HEAVY,
}

-- ============================================================================
-- 模板 ID 索引表（固定顺序，只追加不删除）
-- ============================================================================
local TEMPLATE_LIST = {
    -- generators
    "small_generator",    -- 1
    "diesel_generator",   -- 2
    -- pdu
    "basic_pdu",          -- 3
    "heavy_pdu",          -- 4
    -- server
    "basic_server",       -- 5
    "rack_server",        -- 6
    -- cooling
    "small_cooler",       -- 7
    "industrial_cooler",  -- 8
    -- build modules
    "build_generator",    -- 9
    "build_pdu",          -- 10
    "build_server_room",  -- 11
    "build_cooling",      -- 12
    "build_warehouse",    -- 13
    "build_workshop",     -- 14
    "build_corridor",     -- 15
    "build_battery",      -- 16
    -- building (walls)
    "wall_single",        -- 17
    "wall_straight",      -- 18
    "wall_L",             -- 19
    "wall_T",             -- 20
    "wall_cross",         -- 21
    -- decoration
    "ceiling_light",      -- 22
    "floor_lamp",         -- 23
    "potted_plant",       -- 24
    "shelf_unit",         -- 25
    "wall_sign",          -- 26
    -- props
    "crate_small",        -- 27
    "crate_large",        -- 28
    "barrel",             -- 29
    "toolbox",            -- 30
    "pallet",             -- 31
    "build_control_hub",  -- 32
    -- progression (A/P 科技树)
    "ap_raw_material",    -- 33
    "ap_refinery",        -- 34
    "ap_synthesizer",     -- 35
    "ap_accelerator",     -- 36
    "ap_quantum_lab",     -- 37
    "ap_fusion_core",     -- 38
    "ap_nanoforge",       -- 39
    "ap_dark_matter",     -- 40
    "ap_singularity",     -- 41
    "ap_model_node",      -- 42
}

-- 构建双向查找表
local TEMPLATE_TO_IDX = {}
for i, id in ipairs(TEMPLATE_LIST) do
    TEMPLATE_TO_IDX[id] = i - 1 -- 0-based index (6 bit: 0-63)
end

-- ============================================================================
-- 地板网格范围常量
-- ============================================================================
local FLOOR_MIN_GX = -6
local FLOOR_MAX_GX = 17
local FLOOR_MIN_GZ = -6
local FLOOR_MAX_GZ = 15
local FLOOR_COLS   = FLOOR_MAX_GX - FLOOR_MIN_GX + 1 -- 24
local FLOOR_ROWS   = FLOOR_MAX_GZ - FLOOR_MIN_GZ + 1 -- 22
local FLOOR_BITMAP_BITS = FLOOR_COLS * FLOOR_ROWS     -- 528

-- 设备精细网格范围 (地板范围 × 4)
local EQUIP_MIN_GX = FLOOR_MIN_GX * 4 -- -24
local EQUIP_MIN_GZ = FLOOR_MIN_GZ * 4 -- -24
local EQUIP_MAX_GX = (FLOOR_MAX_GX + 1) * 4 - 1 -- 71
local EQUIP_MAX_GZ = (FLOOR_MAX_GZ + 1) * 4 - 1 -- 63
local EQUIP_RANGE_X = EQUIP_MAX_GX - EQUIP_MIN_GX + 1 -- 96 → 7 bit
local EQUIP_RANGE_Z = EQUIP_MAX_GZ - EQUIP_MIN_GZ + 1 -- 88 → 7 bit

-- 列表模式的地板数量阈值：列表 10bit/格 vs 位图 528bit 固定
-- 528 / 10 = 52.8 → ≤52 格用列表更省
local FLOOR_LIST_THRESHOLD = 52

-- ============================================================================
-- BitBuffer: 位级读写器（纯 Lua 5.4 位运算）
-- ============================================================================
local BitBuffer = {}
BitBuffer.__index = BitBuffer

--- 创建写入用 BitBuffer
function BitBuffer.writer()
    return setmetatable({
        bytes = {},    -- byte 数组 (1-based)
        bitPos = 0,    -- 已写入的总 bit 数
    }, BitBuffer)
end

--- 创建读取用 BitBuffer（从 byte 数组）
function BitBuffer.reader(bytes)
    return setmetatable({
        bytes = bytes,
        bitPos = 0,
        totalBits = #bytes * 8,
    }, BitBuffer)
end

--- 写入 n 位（n ≤ 24，value 为无符号整数）
function BitBuffer:write(value, n)
    for i = n - 1, 0, -1 do
        local bit = (value >> i) & 1
        local byteIdx = (self.bitPos >> 3) + 1 -- 1-based
        local bitIdx  = 7 - (self.bitPos & 7)  -- MSB first
        if not self.bytes[byteIdx] then
            self.bytes[byteIdx] = 0
        end
        self.bytes[byteIdx] = self.bytes[byteIdx] | (bit << bitIdx)
        self.bitPos = self.bitPos + 1
    end
end

--- 读取 n 位（n ≤ 24）
function BitBuffer:read(n)
    local value = 0
    for i = 1, n do
        local byteIdx = (self.bitPos >> 3) + 1
        local bitIdx  = 7 - (self.bitPos & 7)
        local byte = self.bytes[byteIdx] or 0
        value = (value << 1) | ((byte >> bitIdx) & 1)
        self.bitPos = self.bitPos + 1
    end
    return value
end

--- 获取字节数组
function BitBuffer:getBytes()
    return self.bytes
end

-- ============================================================================
-- Base32 Crockford 编解码
-- ============================================================================
local B32_ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
local B32_DECODE = {}
for i = 1, 32 do
    B32_DECODE[B32_ALPHABET:sub(i, i)] = i - 1
end
-- 容错映射：常见混淆字符
B32_DECODE["O"] = 0  -- O → 0
B32_DECODE["o"] = 0
B32_DECODE["I"] = 1  -- I → 1
B32_DECODE["i"] = 1
B32_DECODE["L"] = 1  -- L → 1
B32_DECODE["l"] = 1
-- 小写映射
for i = 1, 32 do
    local ch = B32_ALPHABET:sub(i, i)
    B32_DECODE[ch:lower()] = i - 1
end

--- 字节数组 → Base32 字符串（每 4 字符加 -）
local function base32Encode(bytes)
    local buf = BitBuffer.reader(bytes)
    local totalBits = #bytes * 8
    local chars = {}
    while buf.bitPos + 5 <= totalBits do
        local idx = buf:read(5)
        chars[#chars + 1] = B32_ALPHABET:sub(idx + 1, idx + 1)
    end
    -- 处理剩余 bit（不足 5 位补 0）
    local remain = totalBits - buf.bitPos
    if remain > 0 then
        local idx = buf:read(remain) << (5 - remain)
        chars[#chars + 1] = B32_ALPHABET:sub(idx + 1, idx + 1)
    end
    -- 每 4 字符插入 -
    local raw = table.concat(chars)
    local parts = {}
    for i = 1, #raw, 4 do
        parts[#parts + 1] = raw:sub(i, i + 3)
    end
    return table.concat(parts, "-")
end

--- Base32 字符串 → 字节数组
local function base32Decode(str)
    -- 去除分隔符和空白
    str = str:gsub("[%-%s]", "")
    local buf = BitBuffer.writer()
    local totalChars = #str
    for i = 1, totalChars do
        local ch = str:sub(i, i)
        local val = B32_DECODE[ch]
        if not val then
            return nil, "无效字符: " .. ch
        end
        buf:write(val, 5)
    end
    -- 截断到完整字节数：编码时若原始 bit 数不是 5 的倍数，
    -- 最后一个 Base32 字符会带有填充零位，解码后可能多出一个
    -- 不完整字节。用 floor(totalChars * 5 / 8) 还原正确的字节数。
    local allBytes = buf:getBytes()
    local validCount = (totalChars * 5) // 8
    if validCount < #allBytes then
        for i = validCount + 1, #allBytes do
            allBytes[i] = nil
        end
    end
    return allBytes
end

-- ============================================================================
-- 校验和：Rotate-XOR（1 字节）
-- ============================================================================
local function checksum(bytes)
    local ck = 0
    for i = 1, #bytes do
        -- 左旋 1 bit（在 8 bit 范围内）
        ck = ((ck << 1) | (ck >> 7)) & 0xFF
        ck = ck ~ (bytes[i] & 0xFF)
    end
    return ck & 0xFF
end

-- ============================================================================
-- 紧凑导出
-- ============================================================================

--- 导出当前布局为紧凑识别码
---@param floorMgr table FloorManager 实例
---@param equipMgr table EquipmentManager 实例
---@param wiringGraph table|nil WiringGraph 实例（可选）
---@return string 识别码字符串
function M.export(floorMgr, equipMgr, wiringGraph)
    local buf = BitBuffer.writer()

    -- [4 bit] 版本号
    buf:write(SEED_VERSION, 4)

    -- 收集地板
    local floors = floorMgr:getAllCells()
    local floorCount = #floors

    -- 选择编码模式
    local useList = floorCount <= FLOOR_LIST_THRESHOLD

    -- [1 bit] 地板编码模式: 0=列表, 1=位图
    buf:write(useList and 0 or 1, 1)

    if useList then
        -- 列表模式: [10 bit] count + 每格 [5+5=10 bit]
        buf:write(floorCount, 10)
        for _, cell in ipairs(floors) do
            local gx, gz = cell[1], cell[2]
            buf:write(gx - FLOOR_MIN_GX, 5) -- 0-23
            buf:write(gz - FLOOR_MIN_GZ, 5) -- 0-21
        end
    else
        -- 位图模式: 528 bit (24 cols × 22 rows)
        -- 先构建 set
        local floorSet = {}
        for _, cell in ipairs(floors) do
            floorSet[cell[1] .. "," .. cell[2]] = true
        end
        for gz = FLOOR_MIN_GZ, FLOOR_MAX_GZ do
            for gx = FLOOR_MIN_GX, FLOOR_MAX_GX do
                local has = floorSet[gx .. "," .. gz] and 1 or 0
                buf:write(has, 1)
            end
        end
    end

    -- 收集设备（同时建立 equipId → 导出索引映射，供线缆引用）
    local equips = {}
    local equipIdToExportIdx = {} -- equipId → 0-based 导出索引
    for _, eq in pairs(equipMgr.equipments) do
        local idx = TEMPLATE_TO_IDX[eq.templateId]
        if idx then
            equips[#equips + 1] = {
                idx = idx,
                gx = eq.gridX,
                gz = eq.gridZ,
                rot = (eq.rotation or 0) // 90, -- 0-3
                equipId = eq.id,
            }
        else
            print("[MapSeed] 警告: 未知模板 " .. tostring(eq.templateId) .. "，跳过")
        end
    end
    -- 按 equipId 排序以确保导出顺序稳定
    table.sort(equips, function(a, b) return a.equipId < b.equipId end)
    for i, eq in ipairs(equips) do
        equipIdToExportIdx[eq.equipId] = i - 1 -- 0-based
    end

    -- [8 bit] 设备数量
    buf:write(#equips, 8)

    -- 每个设备: [6] templateIdx + [7] gx + [7] gz + [2] rotation = 22 bit
    for _, eq in ipairs(equips) do
        buf:write(eq.idx, 6)
        buf:write(eq.gx - EQUIP_MIN_GX, 7) -- 0-95
        buf:write(eq.gz - EQUIP_MIN_GZ, 7) -- 0-87
        buf:write(eq.rot & 3, 2)
    end

    -- ---- 线缆数据（v3+）----
    local wires = {}
    if wiringGraph then
        for _, w in pairs(wiringGraph:getAllWires()) do
            local fromIdx = equipIdToExportIdx[w.fromId]
            local toIdx   = equipIdToExportIdx[w.toId]
            if fromIdx and toIdx then
                wires[#wires + 1] = {
                    fromIdx = fromIdx,
                    toIdx   = toIdx,
                    gradeIdx = GRADE_TO_IDX[w.grade] or 0,
                }
            end
        end
    end

    -- [10 bit] 线缆数量（最多 1023）
    buf:write(#wires, 10)

    -- 每条线缆: [8] fromIdx + [8] toIdx + [2] grade = 18 bit
    for _, w in ipairs(wires) do
        buf:write(w.fromIdx, 8)
        buf:write(w.toIdx,   8)
        buf:write(w.gradeIdx, 2)
    end

    -- 获取数据字节
    local dataBytes = buf:getBytes()

    -- 计算校验和并追加
    local ck = checksum(dataBytes)
    dataBytes[#dataBytes + 1] = ck

    -- Base32 编码
    local code = base32Encode(dataBytes)

    print("[MapSeed] 导出识别码: " .. code .. " (" .. #code .. " 字符, " .. #dataBytes .. " 字节)")
    return code
end

-- ============================================================================
-- 紧凑导入
-- ============================================================================

--- 导入种子字符串（自动检测格式），重建布局
---@param seedStr string 识别码或 JSON 字符串
---@param floorMgr table FloorManager 实例
---@param equipMgr table EquipmentManager 实例
---@param wiringGraph table|nil WiringGraph 实例（可选）
---@return boolean 是否成功
---@return string|nil 错误信息
function M.import(seedStr, floorMgr, equipMgr, wiringGraph)
    if not seedStr or seedStr == "" then
        return false, "种子字符串为空"
    end

    -- 去除首尾空白
    seedStr = seedStr:match("^%s*(.-)%s*$")

    -- 向后兼容：检测 JSON 格式
    if seedStr:sub(1, 1) == "{" then
        return M._importJSON(seedStr, floorMgr, equipMgr, wiringGraph)
    end

    -- 紧凑格式解码
    return M._importCompact(seedStr, floorMgr, equipMgr, wiringGraph)
end

--- JSON 格式导入（向后兼容）
function M._importJSON(seedStr, floorMgr, equipMgr, wiringGraph)
    local ok, seed = pcall(cjson.decode, seedStr)
    if not ok or type(seed) ~= "table" then
        return false, "种子格式无效"
    end
    if not seed.v then
        return false, "缺少版本号"
    end
    local floors = seed.f
    local equips = seed.e
    if type(floors) ~= "table" then
        return false, "地板数据无效"
    end

    equipMgr:removeAll()
    floorMgr:removeAllFloors()
    if wiringGraph then wiringGraph:clear() end
    floorMgr:batchAddFloor(floors)

    local placedCount = 0
    local failedCount = 0
    local skipOpts = { skipCost = true }
    if type(equips) == "table" then
        for _, item in ipairs(equips) do
            local eq = equipMgr:place(item.t, item.x, item.z, item.r or 0, skipOpts)
            if eq then
                placedCount = placedCount + 1
            else
                failedCount = failedCount + 1
            end
        end
    end
    print("[MapSeed] JSON导入完成: " .. #floors .. " 地板, " .. placedCount .. " 设备")
    return true, nil
end

--- 紧凑格式导入
function M._importCompact(seedStr, floorMgr, equipMgr, wiringGraph)
    -- Base32 解码
    local bytes, err = base32Decode(seedStr)
    if not bytes then
        return false, "识别码解码失败: " .. tostring(err)
    end

    if #bytes < 2 then
        return false, "识别码太短"
    end

    -- 校验和验证
    local ck = bytes[#bytes]
    local dataBytes = {}
    for i = 1, #bytes - 1 do
        dataBytes[i] = bytes[i]
    end
    local expected = checksum(dataBytes)
    if ck ~= expected then
        return false, "识别码校验失败（可能输入有误）"
    end

    -- 位级读取
    local buf = BitBuffer.reader(dataBytes)

    -- [4 bit] 版本号
    local version = buf:read(4)
    if version ~= 1 and version ~= 2 and version ~= 3 then
        return false, "不支持的识别码版本: " .. version
    end
    local tplBits = (version >= 2) and 6 or 5

    -- [1 bit] 地板编码模式
    local floorMode = buf:read(1)

    local floors = {}
    if floorMode == 0 then
        -- 列表模式
        local count = buf:read(10)
        for i = 1, count do
            local gx = buf:read(5) + FLOOR_MIN_GX
            local gz = buf:read(5) + FLOOR_MIN_GZ
            floors[#floors + 1] = { gx, gz }
        end
    else
        -- 位图模式
        for gz = FLOOR_MIN_GZ, FLOOR_MAX_GZ do
            for gx = FLOOR_MIN_GX, FLOOR_MAX_GX do
                local has = buf:read(1)
                if has == 1 then
                    floors[#floors + 1] = { gx, gz }
                end
            end
        end
    end

    -- [8 bit] 设备数量
    local equipCount = buf:read(8)

    local equips = {}
    for i = 1, equipCount do
        local tplIdx = buf:read(tplBits)
        local gx = buf:read(7) + EQUIP_MIN_GX
        local gz = buf:read(7) + EQUIP_MIN_GZ
        local rot = buf:read(2) * 90

        local templateId = TEMPLATE_LIST[tplIdx + 1] -- 1-based
        if templateId then
            equips[#equips + 1] = {
                t = templateId,
                x = gx,
                z = gz,
                r = rot,
            }
        else
            print("[MapSeed] 警告: 未知模板索引 " .. tplIdx .. "，跳过")
        end
    end

    -- ---- 线缆数据（v3+）----
    local wireData = {}
    if version >= 3 then
        local wireCount = buf:read(10)
        for i = 1, wireCount do
            local fromIdx  = buf:read(8)
            local toIdx    = buf:read(8)
            local gradeIdx = buf:read(2)
            wireData[#wireData + 1] = {
                fromIdx  = fromIdx,
                toIdx    = toIdx,
                grade    = IDX_TO_GRADE[gradeIdx] or Wire.Grade.BASIC,
            }
        end
    end

    -- 清除当前布局并重建
    equipMgr:removeAll()
    floorMgr:removeAllFloors()
    if wiringGraph then wiringGraph:clear() end
    floorMgr:batchAddFloor(floors)

    -- 放置设备，记录导出索引 → 新 equipId 映射
    local placedCount = 0
    local failedCount = 0
    local skipOpts = { skipCost = true }
    local exportIdxToEquipId = {} -- 0-based 导出索引 → 新 equipId
    for i, item in ipairs(equips) do
        local eq = equipMgr:place(item.t, item.x, item.z, item.r or 0, skipOpts)
        if eq then
            placedCount = placedCount + 1
            exportIdxToEquipId[i - 1] = eq.id -- i 是 1-based, 导出索引 0-based
        else
            failedCount = failedCount + 1
            print("[MapSeed] 放置失败: " .. item.t .. " @ " .. item.x .. "," .. item.z)
        end
    end

    -- 重建线缆
    local wireOk, wireFail = 0, 0
    if wiringGraph and #wireData > 0 then
        for _, wd in ipairs(wireData) do
            local fromId = exportIdxToEquipId[wd.fromIdx]
            local toId   = exportIdxToEquipId[wd.toIdx]
            if fromId and toId then
                wiringGraph:addWire(fromId, toId, wd.grade)
                wireOk = wireOk + 1
            else
                wireFail = wireFail + 1
            end
        end
    end

    local wireMsg = ""
    if wireOk > 0 or wireFail > 0 then
        wireMsg = ", " .. wireOk .. " 线缆"
        if wireFail > 0 then
            wireMsg = wireMsg .. " (" .. wireFail .. " 跳过)"
        end
    end
    print("[MapSeed] 识别码导入完成: " .. #floors .. " 地板, " .. placedCount .. " 设备" ..
        (failedCount > 0 and (", " .. failedCount .. " 失败") or "") .. wireMsg)
    return true, nil
end

return M
