--!nonstrict
-- Константы игры. Модуль чистый: только данные и чистые функции (без Roblox API).

local Config = {}

Config.Version = "1.0.0"
Config.GameTitle = "FortBattle"
Config.Currency = "FC"
Config.StartBalance = 500

-- Кому доступна админ-панель (оваррайды шансов). Вписать свои UserId.
Config.AdminUserIds = {}

-- Отладка. FastAnimations = true ускоряет все прокрутки (удобно в Studio).
Config.Debug = {
	-- true — анимации в 4 раза быстрее (удобно при отладке), false — полные, как в оригинале
	FastAnimations = false,
	Verbose = false,
}

Config.Limits = {
	InventoryMax = 400,
	CaseMaxCount = 10,
	UpgradeMaxSources = 20,
	UpgradeMaxChance = 0.90,
	UpgradeMinChance = 0.01,
	ContractMin = 3,
	ContractMax = 10,
	BattleRoundsMax = 3,
	BetMax = 1e9,
	HistoryMax = 40,
	RequestCooldownMs = 140,
	MinerCells = 25,
	MinerMinMines = 1,
	MinerMaxMines = 15,
	MinerMinBet = 1,
	WheelSegments = 20,
	LeaderboardSize = 10,
	FeedSize = 40,
	FeedKeepMs = 6 * 3600 * 1000,
}

Config.Save = {
	DataStoreName = "FortBattle_Profiles_v1",
	AutosaveSeconds = 60,
	LockSeconds = 90,
	MaxRetries = 3,
}

Config.FreeCaseCooldownMs = 24 * 3600 * 1000

-- Колесо: 20 секторов, множители ставки
Config.WheelSegments = { 0, 0.5, 0, 1.5, 0, 0.5, 0, 3, 0, 0.5, 0, 2, 0, 0.5, 0, 1.5, 0, 8, 0, 0.5 }

-- Карточки
Config.CardPrice = 30
Config.CardValues = { 5, 5, 10, 30, 50 }

-- Сколько 32-битных чисел берётся из одного SHA-256 хеша
Config.RollsPerHash = 8

-- Ежедневный бонус, дни 1..7
Config.DailyRewards = { 20, 30, 40, 60, 80, 100, 200 }

-- Квесты дня
Config.Quests = {
	{ key = "open", text = "Открой 3 кейса", goal = 3, reward = 40 },
	{ key = "up", text = "Сделай 2 апгрейда", goal = 2, reward = 60 },
	{ key = "wheel", text = "Крутани колесо 3 раза", goal = 3, reward = 30 },
}

-- Ключевые слова тем кейсов (RU + EN): по ним фильтруется пул предметов кейса.
Config.ThemeKeys = {
	daily = { "бегун", "ледоруб", "скаут", "дозор", "молот", "кирка", "дрон", "scout", "trooper" },
	start = { "рыцарь", "волк", "топор", "клинок", "лис", "клык", "гром", "заря", "squire", "brite" },
	dusk = { "ноч", "тень", "туман", "бездн", "маск", "сумер", "лун", "мрак", "пепел", "вен", "dark", "void", "shadow" },
	hall = { "тыкв", "кост", "скелет", "призрак", "паук", "ведьм", "зомби", "жут", "хэллоу", "мрак", "смерт", "череп", "pumpkin", "skull", "ghost" },
	uv = { "неон", "кристалл", "лазур", "звёзд", "хрусталь", "радуж", "сфер", "хрон", "алмаз", "сия", "neon", "chrome", "galaxy" },
	legend = { "король", "страж", "повелител", "алмаз", "вечност", "жнец", "хрон", "пламя", "легенд" },
}

-- Ивенты. hall-кейс доступен, пока enabled = true.
Config.Event = {
	id = "halloween",
	enabled = true,
	title = "Хэллоуин",
}

-- Ключ дня (локальная дата) для квестов и дейли.
function Config.dayKey(timestamp)
	local t = os.date("*t", timestamp or os.time())
	return string.format("%04d-%02d-%02d", t.year, t.month, t.day)
end

function Config.previousDayKey(timestamp)
	local t = os.date("*t", (timestamp or os.time()) - 86400)
	return string.format("%04d-%02d-%02d", t.year, t.month, t.day)
end

function Config.isAdmin(userId)
	for _, id in ipairs(Config.AdminUserIds) do
		if id == userId then
			return true
		end
	end
	return false
end

return Config
