-- ============================================================================
-- building/SeedShare.lua — 地图种子云端分享（11 位数字码）
-- 导出：完整种子 → 上传云端 → 生成 11 位数字码
-- 导入：11 位数字码 → 从云端拉取 → 解码还原地图
-- ============================================================================

local MapSeed = require("building.MapSeed")

local M = {}

local CODE_LEN = 11
local KEY_PREFIX_DATA  = "mseed_"   -- values 存种子数据
local KEY_PREFIX_INDEX = "msidx_"   -- iscores 存时间戳（用于 GetRankList 跨用户查找）

-- ============================================================================
-- 生成随机 11 位数字码（首位不为 0）
-- ============================================================================
local function generateCode()
    local digits = {}
    digits[1] = tostring(math.random(1, 9))  -- 首位 1-9
    for i = 2, CODE_LEN do
        digits[i] = tostring(math.random(0, 9))
    end
    return table.concat(digits)
end

-- ============================================================================
-- 导出：序列化地图 → 上传云端 → 返回 11 位码
-- ============================================================================

--- 导出当前地图到云端，生成 11 位分享码
---@param floorMgr table FloorManager
---@param equipMgr table EquipmentManager
---@param callbacks table { onSuccess = function(code), onError = function(msg) }
---@param wiringGraph table|nil WiringGraph 实例（可选）
function M.upload(floorMgr, equipMgr, callbacks, wiringGraph)
    callbacks = callbacks or {}

    -- 1. 用现有 MapSeed 导出为紧凑字符串
    local seedStr = MapSeed.export(floorMgr, equipMgr, wiringGraph)
    if not seedStr or seedStr == "" then
        if callbacks.onError then callbacks.onError("种子序列化失败") end
        return
    end

    -- 2. 生成 11 位随机码
    local code = generateCode()
    local dataKey  = KEY_PREFIX_DATA .. code
    local indexKey = KEY_PREFIX_INDEX .. code

    -- 3. 上传到云端（values 存种子数据，iscores 存时间戳用于跨用户查找）
    local timestamp = math.floor(os.time())

    clientCloud:BatchSet()
        :Set(dataKey, seedStr)
        :SetInt(indexKey, timestamp)
        :Save("地图种子分享", {
            ok = function()
                print("[SeedShare] 上传成功，分享码: " .. code)
                if callbacks.onSuccess then callbacks.onSuccess(code) end
            end,
            error = function(errCode, reason)
                print("[SeedShare] 上传失败: " .. tostring(reason))
                if callbacks.onError then callbacks.onError("上传失败: " .. tostring(reason)) end
            end,
            timeout = function()
                print("[SeedShare] 上传超时")
                if callbacks.onError then callbacks.onError("上传超时，请检查网络") end
            end,
        })
end

-- ============================================================================
-- 导入：11 位码 → 从云端拉取 → 还原地图
-- ============================================================================

--- 用 11 位分享码从云端下载并导入地图
---@param code string 11 位数字码
---@param floorMgr table FloorManager
---@param equipMgr table EquipmentManager
---@param callbacks table { onSuccess = function(), onError = function(msg) }
---@param wiringGraph table|nil WiringGraph 实例（可选）
function M.download(code, floorMgr, equipMgr, callbacks, wiringGraph)
    callbacks = callbacks or {}

    -- 校验码格式
    if not code or #code ~= CODE_LEN or not code:match("^%d+$") then
        if callbacks.onError then callbacks.onError("请输入 " .. CODE_LEN .. " 位数字码") end
        return
    end

    local dataKey  = KEY_PREFIX_DATA .. code
    local indexKey = KEY_PREFIX_INDEX .. code

    -- 用 GetRankList 跨用户查找：按 indexKey 排行，附带 dataKey 的 values
    clientCloud:GetRankList(indexKey, 0, 1, {
        ok = function(rankList)
            if not rankList or #rankList == 0 then
                print("[SeedShare] 未找到分享码: " .. code)
                if callbacks.onError then callbacks.onError("分享码不存在或已失效") end
                return
            end

            -- 取第一条（按时间戳排序的最高者 = 上传者）
            local entry = rankList[1]
            local seedStr = entry.score and entry.score[dataKey]

            if not seedStr or seedStr == "" then
                print("[SeedShare] 云端数据为空: " .. code)
                if callbacks.onError then callbacks.onError("种子数据为空") end
                return
            end

            -- 用 MapSeed 导入
            local ok, err = MapSeed.import(seedStr, floorMgr, equipMgr, wiringGraph)
            if ok then
                print("[SeedShare] 导入成功，分享码: " .. code)
                if callbacks.onSuccess then callbacks.onSuccess() end
            else
                print("[SeedShare] 种子解码失败: " .. tostring(err))
                if callbacks.onError then callbacks.onError("种子解码失败: " .. tostring(err)) end
            end
        end,
        error = function(errCode, reason)
            print("[SeedShare] 查询失败: " .. tostring(reason))
            if callbacks.onError then callbacks.onError("查询失败: " .. tostring(reason)) end
        end,
        timeout = function()
            print("[SeedShare] 查询超时")
            if callbacks.onError then callbacks.onError("查询超时，请检查网络") end
        end,
    }, dataKey)  -- 附加字段：同时获取种子数据
end

return M
