--!nonstrict
-- Мета: опыт и уровни, квесты дня, ежедневный бонус, таймер бесплатного кейса.
-- Контракт: docs/ARCHITECTURE.md A4. Числа — docs/GAME_DESIGN.md §11-§13.
-- ctx приходит из Router через Meta.init: нужен, чтобы addXp/claimQuest начисляли FC.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("FortBattle")
local Config = require(Shared:WaitForChild("Config"))
local Formulas = require(Shared:WaitForChild("Formulas"))

local Meta = {}

-- ctx от Router (Meta.init), чтобы начислять FC через Economy
local ctx = nil

-- Быстрый поиск квеста по ключу
local QUESTS = {}
for _, quest in ipairs(Config.Quests) do
	QUESTS[quest.key] = quest
end

local MAX_XP = 1e12
local DAILY_DAYS = #Config.DailyRewards

--------------------------------------------------------------------------------
-- Утилиты
--------------------------------------------------------------------------------

local function intOr(value, default)
	local number = tonumber(value)
	if not number or number ~= number or number == math.huge or number == -math.huge then
		return default
	end
	return math.floor(number)
end

local function nowMs()
	if ctx and ctx.nowMs then
		local ok, value = pcall(ctx.nowMs)
		if ok and type(value) == "number" and value == value then
			return value
		end
	end
	return os.time() * 1000
end

-- Начисление FC: через Economy, если он уже подключён, иначе напрямую (bootstrap-порядок)
local function addCoins(profile, amount)
	amount = intOr(amount, 0)
	if amount <= 0 then
		return
	end
	if ctx and ctx.Economy and ctx.Economy.addCoins then
		ctx.Economy.addCoins(profile, amount)
	else
		local coins = intOr(profile.coins, (Config.StartBalance or 500))
		profile.coins = math.max(0, coins + amount)
	end
end

--------------------------------------------------------------------------------
-- Инициализация
--------------------------------------------------------------------------------

function Meta.init(context)
	ctx = context
end

--------------------------------------------------------------------------------
-- Опыт и уровни (§11)
--------------------------------------------------------------------------------

function Meta.levelFromXp(xp)
	return Formulas.levelFromXp(math.max(0, intOr(xp, 0)))
end

function Meta.levelBounds(xp)
	return Formulas.levelBounds(math.max(0, intOr(xp, 0)))
end

-- Начисляет опыт, за каждый новый уровень — FC, возвращает {levels, reward}
function Meta.addXp(profile, xp)
	if type(profile) ~= "table" then
		return { levels = 0, reward = 0 }
	end
	local amount = intOr(xp, 0)
	if amount <= 0 then
		return { levels = 0, reward = 0 }
	end

	local oldXp = math.max(0, intOr(profile.xp, 0))
	local oldLevel = Formulas.levelFromXp(oldXp)
	local newXp = math.min(MAX_XP, oldXp + amount)
	profile.xp = newXp
	local newLevel = Formulas.levelFromXp(newXp)

	local levels = newLevel - oldLevel
	if levels <= 0 then
		return { levels = 0, reward = 0 }
	end

	local reward = math.max(0, intOr(Formulas.levelUpReward(oldLevel, newLevel), 0))
	if reward > 0 then
		addCoins(profile, reward)
	end
	return { levels = levels, reward = reward }
end

--------------------------------------------------------------------------------
-- Квесты дня (§13)
--------------------------------------------------------------------------------

-- Сброс квестов при смене календарного дня, нормализация полей
function Meta.ensureQuests(profile)
	if type(profile) ~= "table" then
		return
	end
	local quests = profile.quests
	if type(quests) ~= "table" then
		quests = { date = "", progress = {}, claimed = {} }
		profile.quests = quests
	end

	local today = Config.dayKey()
	if quests.date ~= today then
		quests.date = today
		quests.progress = {}
		quests.claimed = {}
	end

	local progress = quests.progress
	if type(progress) ~= "table" then
		progress = {}
		quests.progress = progress
	end
	for _, quest in ipairs(Config.Quests) do
		local value = intOr(progress[quest.key], 0)
		if value < 0 then
			value = 0
		elseif value > quest.goal then
			value = quest.goal
		end
		progress[quest.key] = value
	end

	if type(quests.claimed) ~= "table" then
		quests.claimed = {}
	end
end

-- Прогресс квеста: key = "open" | "up" | "wheel", не больше цели
function Meta.progressQuest(profile, key, amount)
	if type(profile) ~= "table" then
		return
	end
	local quest = QUESTS[key]
	if not quest then
		return
	end
	Meta.ensureQuests(profile)
	local progress = profile.quests.progress
	local current = intOr(progress[key], 0)
	if current >= quest.goal then
		return
	end
	amount = intOr(amount, 0)
	if amount <= 0 then
		return
	end
	progress[key] = math.min(quest.goal, current + amount)
end

-- Забрать награду за квест: {ok = true, reward} | {ok = false, err, errText}
function Meta.claimQuest(profile, key)
	if type(profile) ~= "table" then
		return { ok = false, err = "internal", errText = "Профиль не загружен" }
	end
	local quest = QUESTS[key]
	if not quest then
		return { ok = false, err = "badRequest", errText = "Неизвестный квест" }
	end
	Meta.ensureQuests(profile)

	if profile.quests.claimed[key] then
		return { ok = false, err = "cooldown", errText = "Награда за этот квест уже получена" }
	end
	local current = intOr(profile.quests.progress[key], 0)
	if current < quest.goal then
		return {
			ok = false,
			err = "badRequest",
			errText = string.format("Квест ещё не выполнен (%d из %d)", current, quest.goal),
		}
	end

	profile.quests.claimed[key] = true
	local reward = math.max(0, intOr(quest.reward, 0))
	if reward > 0 then
		addCoins(profile, reward)
	end
	return { ok = true, reward = reward }
end

--------------------------------------------------------------------------------
-- Ежедневный бонус (§12)
--------------------------------------------------------------------------------

-- Индекс дня в цикле 1..7 и награда за него
local function dailyIndex(streak)
	local days = DAILY_DAYS
	if days <= 0 then
		return 1, 0
	end
	local index = ((streak - 1) % days) + 1
	if index < 1 then
		index = 1
	elseif index > days then
		index = days
	end
	return index, intOr(Config.DailyRewards[index], 0)
end

-- Состояние дейли для снапшота: {streak, claimable, nextReward, dayIndex}
function Meta.dailyState(profile)
	local daily = (type(profile) == "table" and type(profile.daily) == "table") and profile.daily or nil
	local today = Config.dayKey()
	local yesterday = Config.previousDayKey()

	local lastDay = daily and type(daily.lastDay) == "string" and daily.lastDay or ""
	local streak = daily and math.max(0, intOr(daily.streak, 0)) or 0

	local claimable = lastDay ~= today
	-- Серия жива, только если заходили сегодня или вчера
	local effectiveStreak = 0
	local nextStreak = 1
	if lastDay == today then
		effectiveStreak = streak
		nextStreak = streak + 1
	elseif lastDay == yesterday then
		effectiveStreak = streak
		nextStreak = streak + 1
	end
	if nextStreak < 1 then
		nextStreak = 1
	end
	local dayIndex, nextReward = dailyIndex(nextStreak)

	return {
		streak = effectiveStreak,
		claimable = claimable,
		nextReward = nextReward,
		dayIndex = dayIndex,
	}
end

-- Забрать ежедневный бонус: {ok = true, reward, streak} | {ok = false, err, errText}
function Meta.claimDaily(profile)
	if type(profile) ~= "table" then
		return { ok = false, err = "internal", errText = "Профиль не загружен" }
	end
	local daily = profile.daily
	if type(daily) ~= "table" then
		daily = { lastDay = "", streak = 0 }
		profile.daily = daily
	end

	local today = Config.dayKey()
	local yesterday = Config.previousDayKey()
	local lastDay = type(daily.lastDay) == "string" and daily.lastDay or ""

	if lastDay == today then
		return { ok = false, err = "cooldown", errText = "Сегодня бонус уже получен, приходи завтра" }
	end

	local streak = math.max(0, intOr(daily.streak, 0))
	local newStreak = 1
	if lastDay == yesterday and streak > 0 then
		newStreak = streak + 1
	end
	if newStreak < 1 then
		newStreak = 1
	end

	local dayIndex, reward = dailyIndex(newStreak)
	daily.lastDay = today
	daily.streak = newStreak

	if reward > 0 then
		addCoins(profile, reward)
	end
	return { ok = true, reward = reward, streak = newStreak, dayIndex = dayIndex }
end

--------------------------------------------------------------------------------
-- Бесплатный кейс (§4: freeCaseMs — os.time в миллисекундах)
--------------------------------------------------------------------------------

-- Готов ли бесплатный кейс: ready:boolean, msLeft:number
function Meta.freeCaseReady(profile)
	local cooldown = intOr(Config.FreeCaseCooldownMs, 0)
	if type(profile) ~= "table" or cooldown <= 0 then
		return true, 0
	end
	local last = intOr(profile.freeCaseMs, 0)
	if last <= 0 then
		return true, 0
	end

	local elapsed = nowMs() - last
	if elapsed < 0 then
		-- часы сервера ушли назад: не блокируем навсегда, но и спамить не даём
		return false, cooldown
	end
	if elapsed >= cooldown then
		return true, 0
	end
	return false, cooldown - elapsed
end

-- Отметить выдачу бесплатного кейса (сейчас)
function Meta.touchFreeCase(profile)
	if type(profile) ~= "table" then
		return
	end
	profile.freeCaseMs = math.max(0, math.floor(nowMs()))
end

return Meta
