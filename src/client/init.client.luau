--!nonstrict
-- Точка входа клиента: создаёт ScreenGui, инициализирует уведомления,
-- состояние и навигацию. Всю вёрстку делает Navigation (Ui/*, Screens/*).

local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("FortBattle")
local Config = require(Shared:WaitForChild("Config"))
local Net = require(Shared:WaitForChild("Net"))

local Store = require(script:WaitForChild("Store"))
local Navigation = require(script:WaitForChild("Navigation"))
local Notice = require(script.Ui:WaitForChild("Notice"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

-- Прячем рюкзак: в игре нет инструментов, иконки снизу только мешают.
pcall(function()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
end)

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "FortBattle"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.DisplayOrder = 20
screenGui.Parent = playerGui

-- 1. Уведомления (нужны Store для ошибок)
Notice.init(screenGui)

-- 2. Состояние: первый снапшот с сервера (подождите, сервер может грузить профиль)
Store.init()

-- 3. Интерфейс: канвас, топбар, вкладки, экраны
Navigation.init(screenGui)

-- 4. Любое изменение состояния -> перерисовать текущий экран и топбар
Store.subscribe(function(state, feed, kind)
	Navigation.refresh(kind)
end)

-- 5. На всякий случай перерисуем после загрузки профиля
task.delay(1, function()
	Navigation.refresh()
end)

if Config.Debug.Verbose then
	print("[FortBattle] клиент запущен")
end
