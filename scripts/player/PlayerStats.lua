-- ============================================================================
-- PlayerStats.lua — 角色属性（HP/SP/EXP/攻防速）
-- ============================================================================

local Config = require("config.GameConfig")

---@class PlayerStats
local PlayerStats = {}
PlayerStats.__index = PlayerStats

---@return PlayerStats
function PlayerStats.new()
    local self = setmetatable({}, PlayerStats)
    self.name = Config.Stats.NAME
    self.level = Config.Stats.LEVEL
    self.hp = Config.Stats.MAX_HP
    self.maxHp = Config.Stats.MAX_HP
    self.stamina = Config.Stats.MAX_STAMINA
    self.maxStamina = Config.Stats.MAX_STAMINA
    self.exp = 0
    self.maxExp = Config.Stats.MAX_EXP
    self.attack = Config.Stats.ATTACK
    self.defense = Config.Stats.DEFENSE
    self.speed = Config.Player.SPEED
    return self
end

return PlayerStats
