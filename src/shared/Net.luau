--!nonstrict
-- Имена ремоутов и общие константы сетевого слоя.
-- Конструкторы (Instance.new) живут в server/init.server.luau и client/Store.luau,
-- чтобы этот модуль оставался чистым.

local Net = {}

Net.FolderName = "FortBattleRemotes"
Net.RequestName = "Request" -- RemoteFunction: client -> server
Net.StateName = "State" -- RemoteEvent:  server -> client (снапшот)
Net.FeedName = "Feed" -- RemoteEvent:  server -> client (лента/онлайн/топы)

-- Список действий. Должен совпадать с Router.ACTIONS на сервере.
Net.Actions = {
	Snapshot = "snapshot",
	OpenCase = "openCase",
	Upgrade = "upgrade",
	Wheel = "wheel",
	Contract = "contract",
	Battle = "battle",
	MinerStart = "minerStart",
	MinerPick = "minerPick",
	MinerCashout = "minerCashout",
	CardDeal = "cardDeal",
	Sell = "sell",
	SellAll = "sellAll",
	Quest = "quest",
	Daily = "daily",
	Leaderboard = "leaderboard",
	ResetSeeds = "resetSeeds",
	AdminState = "adminState",
	AdminSave = "adminSave",
}

return Net
