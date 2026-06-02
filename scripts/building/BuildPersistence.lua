-- ============================================================================
-- building/BuildPersistence.lua — 建造布局保存/加载
-- 从 BuildMode.lua 拆分
-- ============================================================================

local M = {}

local SAVE_FILE = "build_layout.json"

--- 保存当前所有设备的布局到文件
---@param equipMgr table EquipmentManager
---@return number 保存的设备数量
function M.save(equipMgr)
    local data = {}
    for eqId, eq in pairs(equipMgr.equipments) do
        local pos = eq.node.position
        local scl = eq.node.scale
        local rot = eq.node.rotation

        local collidersData = nil
        if eq._colliderNodes and #eq._colliderNodes > 0 then
            collidersData = {}
            for i, colNode in ipairs(eq._colliderNodes) do
                local vizNode = colNode:GetChild("ColliderViz_" .. i, false)
                if vizNode then
                    local vizScale = vizNode.scale
                    local colPos = colNode.position
                    table.insert(collidersData, {
                        position = { colPos.x, colPos.y, colPos.z },
                        scale = { vizScale.x, vizScale.y, vizScale.z },
                    })
                end
            end
        end

        table.insert(data, {
            id         = eqId,
            templateId = eq.templateId,
            name       = eq.name,
            gridX      = eq.gridX,
            gridZ      = eq.gridZ,
            position   = { pos.x, pos.y, pos.z },
            scale      = { scl.x, scl.y, scl.z },
            rotation   = { rot.w, rot.x, rot.y, rot.z },
            enabled    = eq.enabled,
            colliders  = collidersData,
        })
    end
    local jsonStr = cjson.encode(data)
    local f = File(SAVE_FILE, FILE_WRITE)
    f:WriteString(jsonStr)
    f:Close()
    print("[BuildPersistence] 布局已保存 (" .. #data .. " 个设备)")
    return #data
end

--- 从文件加载布局
---@param equipMgr table EquipmentManager
---@return boolean 是否成功
function M.load(equipMgr)
    if not fileSystem:FileExists(SAVE_FILE) then
        print("[BuildPersistence] 无存档文件")
        return false
    end
    local f = File(SAVE_FILE, FILE_READ)
    local jsonStr = f:ReadString()
    f:Close()
    if not jsonStr or jsonStr == "" then
        print("[BuildPersistence] 存档文件为空")
        return false
    end
    local ok, data = pcall(cjson.decode, jsonStr)
    if not ok or type(data) ~= "table" then
        print("[BuildPersistence] 存档解析失败")
        return false
    end
    for _, item in ipairs(data) do
        local eq = equipMgr.equipments[item.id]
        if eq and eq.node then
            if item.position then
                eq.node.position = Vector3(item.position[1], item.position[2], item.position[3])
            end
            if item.scale then
                eq.node.scale = Vector3(item.scale[1], item.scale[2], item.scale[3])
            end
            if item.rotation then
                eq.node.rotation = Quaternion(item.rotation[1], item.rotation[2], item.rotation[3], item.rotation[4])
            end
            if item.colliders and eq._colliderNodes then
                for i, colData in ipairs(item.colliders) do
                    local colNode = eq._colliderNodes[i]
                    if colNode and colData.position then
                        colNode.position = Vector3(colData.position[1], colData.position[2], colData.position[3])
                    end
                    if colNode and colData.scale then
                        local vizNode = colNode:GetChild("ColliderViz_" .. i, false)
                        if vizNode then
                            vizNode.scale = Vector3(colData.scale[1], colData.scale[2], colData.scale[3])
                        end
                    end
                end
            end
        end
    end
    print("[BuildPersistence] 布局已加载 (" .. #data .. " 个设备)")
    return true
end

return M
