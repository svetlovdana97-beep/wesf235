--!nonstrict
-- Реестр сервисов. Порядок важен: Profile -> Meta -> Economy, дальше остальные.

local Services = {}

Services.Profile = require(script:WaitForChild("Profile"))
Services.Meta = require(script:WaitForChild("Meta"))
Services.Economy = require(script:WaitForChild("Economy"))
Services.Drops = require(script:WaitForChild("Drops"))
Services.Leaderboard = require(script:WaitForChild("Leaderboard"))
Services.Cases = require(script:WaitForChild("Cases"))
Services.Upgrade = require(script:WaitForChild("Upgrade"))
Services.Wheel = require(script:WaitForChild("Wheel"))
Services.Contract = require(script:WaitForChild("Contract"))
Services.Battle = require(script:WaitForChild("Battle"))
Services.Miner = require(script:WaitForChild("Miner"))
Services.Cards = require(script:WaitForChild("Cards"))
Services.Admin = require(script:WaitForChild("Admin"))

return Services
