# FortBattle for Roblox — архитектура и контракты

Это **единственный документ, который связывает части проекта**. Если ты пишешь файл,
не меняй чужие файлы и не меняй публичные сигнатуры ниже — на них завязаны другие модули.
Механики и числа — в `docs/GAME_DESIGN.md`.

## 1. Как это устроено

```
Client (StarterPlayerScripts)                 Server (ServerScriptService)
┌───────────────────────────┐   Request     ┌──────────────────────────────┐
│ Store (копия состояния)   │ ─RemoteFn──▶  │ Router: action → Service      │
│ Navigation (экраны)       │               │ Services (вся экономика)      │
│ Topbar / Notice / Anim    │ ◀─State/Feed──│ Profile (DataStore)           │
│ Screens/*  (чистый UI)    │  RemoteEvent  │ Drops / Leaderboard           │
└───────────────────────────┘               └──────────────────────────────┘
```

Никакой экономики и случайности на клиенте. Клиент может только рисовать и просить.

## 2. Структура файлов и кто их пишет

```
default.project.json                     (Lead)
dist/FortBattle.rbxlx                    (сборка, Lead)
docs/*                                   (Lead)
tools/build.ps1, tools/check.ps1          (Lead)
tests/*.luau                             (Lead)

src/shared/          → ReplicatedStorage.FortBattle
  Config.luau        (Lead)  константы, лимиты, админы, награды, квесты
  Rarity.luau        (Lead)  порядок/названия/hex редкостей
  Items.luau         (Lead)  40 предметов {id,n,t,r,p}
  Cases.luau         (Lead)  6 кейсов {id,n,p,w,theme,free,hue,desc}
  Formulas.luau      (Lead)  чистые формулы (доступны и клиенту для превью)
  FairRng.luau       (Lead)  SHA-256 + float/hash-утилиты
  Net.luau           (Lead)  имена ремоутов + конструктор

src/server/          → ServerScriptService.FortBattle (Script = init.server.luau)
  init.server.luau   (Lead)  bootstrap: сервисы, ремоуты, игроки
  Router.luau        (Lead)  dispatch, валидация, rate limit, push state
  Lobby.luau         (Lead)  лобби из партов (пол, неон, пилоны, вывеска)
  Services/init.luau (Lead)  реестр сервисов (require всех ниже)
  Services/Profile.luau     (T1) загрузка/сохранение, сессии, миграции, fallback без API
  Services/Economy.luau     (T1) баланс, инвентарь, продажа
  Services/Meta.luau        (T1) XP/уровни, квесты, дейли, free-кейс таймер
  Services/Drops.luau       (T1) лента дропов, онлайн
  Services/Leaderboard.luau (T1) топы по 4 метрикам
  Services/Cases.luau       (T2) открытие кейсов (1..10)
  Services/Upgrade.luau     (T2) апгрейд
  Services/Wheel.luau       (T2) колесо
  Services/Contract.luau    (T2) контракты
  Services/Battle.luau      (T3) баттлы с ботом
  Services/Miner.luau       (T3) минёр (сессия игры)
  Services/Cards.luau       (T3) карточки
  Services/Admin.luau       (T3) оверрайды шансов (только админы)

src/client/          → StarterPlayer.StarterPlayerScripts.FortBattle (LocalScript = init.client.luau)
  init.client.luau   (Lead)  bootstrap клиента
  Store.luau         (Lead)  состояние, запросы, подписки
  Ui/Theme.luau      (Lead)  цвета/шрифты/отступы
  Ui/Util.luau       (Lead)  фабрики элементов (кнопки/панели/скроллы/...)
  Ui/Art.luau        (T4)    процедурный арт: предметы, кейсы, иконки
  Ui/Notice.luau     (T4)    тосты и модалки
  Ui/Topbar.luau     (T4)    верхняя панель (лого, баланс, уровень, онлайн, дейли)
  Navigation.luau    (T4)    канвас, UIScale, рельса вкладок, роутинг экранов
  Anim.luau          (T4)    анимации: лента кейса, стрелка апгрейда, колесо, вспышки
  Screens/Home.luau      (T4)
  Screens/Cases.luau     (T5)
  Screens/Upgrade.luau   (T5)
  Screens/Wheel.luau     (T5)
  Screens/Battles.luau   (T6)
  Screens/Contracts.luau (T6)
  Screens/Miner.luau     (T6)
  Screens/Cards.luau     (T6)
  Screens/Profile.luau   (T6)
  Screens/Admin.luau     (T6)
```

`Сервер` пишет в `Services/<Name>.luau`; `клиент` — в свои экраны. Файлы друг друга не трогаем.

## 3. Правила кода

- Luau, в начале файла `--!nonstrict`. Без внешних библиотек и `require` от Roblox-моделей.
- **`src/shared/*` обязан быть чистым Lua**: никаких `game`, `Instance`, `Color3`, `Enum`,
  `task`, `wait`. Это позволяет гонять его локальными юнит-тестами через `luau.exe`.
  Цвета — строки `"#rrggbb"`, время — числа.
- Сервисы не создают UI и не шлют напрямую клиенту: только возвращают `result`, Router сам
  пушит новое состояние.
- Любое действие клиента валидируется на сервере (типы, диапазоны, владение предметами).
- Русские тексты — в UI и данных; идентификаторы — английские.
- Никаких названий/ассетов Fortnite, Epic, Telegram. Только наши 40 предметов и процедурный арт.
- Комментарии — по-русски, коротко, по делу.

## 4. Модель профиля (server truth)

```lua
profile = {
  v = 1,
  createdAt = os.time(), updatedAt = os.time(),
  coins = 500,
  xp = 0,
  inventory = { {u = 1, id = 3}, ... },   -- u уникален, id = Items[id].id
  nextUid = 1,
  stats = {
    opened = 0, spent = 0, best = 0, upT = 0, upW = 0, spins = 0,
    cards = 0, battles = 0, battlesW = 0, contracts = 0, mines = 0, drops = 0,
  },
  quests = { date = "2026-11-22", progress = {open=0, up=0, wheel=0}, claimed = {} },
  daily = { lastDay = "", streak = 0 },
  freeCaseMs = 0,                          -- os.time в мс последнего бесплатного кейса
  seeds = { serverSeed = "…32 hex…", serverSeedHash = "…64 hex…",
            clientSeed = "…8 hex…", nonce = 0, prevSeed = nil, prevHash = nil },
  history = { {t = "Кейс «Сумерки»: …", d = 120, ts = 0}, ... },  -- до 40, новые в начале
  miner = nil,                             -- активная игра минёра (см. Miner.luau)
}
```

Всё, что видит клиент, приходит в **снапшоте** (см. §6); `seeds.serverSeed` клиенту не уходит
(только `serverSeedHash`).

## 5. Экономика: API сервисов

`ctx` (создаёт Router) передаётся первым аргументом во все методы:

```lua
ctx = {
  Config = <shared.Config>,
  Economy = <Services.Economy>,
  Meta = <Services.Meta>,
  Drops = <Services.Drops>,
  Leaderboard = <Services.Leaderboard>,
  Profile = <Services.Profile>,
  Remotes = { Request = RemoteFunction, State = RemoteEvent, Feed = RemoteEvent },
  pushState = function(player) end,
  pushFeed = function() end,
  log = function(...) end,
}
```

### Services/Economy.luau (T1)
```lua
Economy.addCoins(profile, n)              -- начислить n (>=0)
Economy.spend(profile, n) -> boolean      -- списать, если хватает
Economy.addItem(profile, itemId) -> uid   -- в инвентарь, обновляет stats.best
Economy.removeItems(profile, uids) -> {count, value}  -- только реально принадлежащие
Economy.sumValue(profile, uids) -> sum    -- сумма цен принадлежащих предметов
Economy.sellItems(profile, uids) -> sum   -- удалить и зачислить
Economy.inventoryValue(profile) -> sum
Economy.addXp(profile, xp)                -- вызывает Meta.levelUp внутри
```
`Economy` зависит от `Meta` (XP). Порядок инициализации: Meta → Economy.

### Services/Meta.luau (T1)
```lua
Meta.levelFromXp(xp) -> number
Meta.levelBounds(xp) -> {level, start, next, progress, toNext}
Meta.addXp(profile, xp) -> {levels = n, reward = coins}
Meta.ensureQuests(profile)                -- сброс по смене дня
Meta.progressQuest(profile, key, amount)  -- key: "open"|"up"|"wheel"
Meta.claimQuest(profile, key) -> {ok, reward, err}
Meta.claimDaily(profile) -> {ok, reward, streak, err}
Meta.dailyState(profile) -> {streak, claimable, nextReward, dayIndex}
Meta.freeCaseReady(profile) -> boolean, msLeft
Meta.touchFreeCase(profile)
```

### Services/Drops.luau (T1)
```lua
Drops.push(player, itemId)                -- добавить в ленту
Drops.feed() -> { {name, itemId, ts, uid}, ... }   -- до 40, новые первые
Drops.onlineCount() -> number
Drops.periodic()                          -- чистит старое, дергает pushFeed
```
Внутренний кэш в модуле (не в DataStore): лента живёт в памяти сервера.

### Services/Leaderboard.luau (T1)
```lua
Leaderboard.update(profile, playerName)              -- обновить запись игрока
Leaderboard.top(kind, limit) -> { {name, value}, ... }  -- kind: "drops"|"cases"|"up"|"lvl"
```

### Services/Cases.luau (T2)
```lua
Cases.open(ctx, player, {caseId = string, count = number}) -> result
-- result = {caseId, count, items = {itemId,...}, uids = {..}, cost, balance}
```
Сервис сам: проверяет кейс/лимит/ивент/free-таймер, списывает, крутит RNG, кладёт предметы,
обновляет статистику, квесты, XP, историю, ленту дропов.

### Services/Upgrade.luau (T2)
```lua
Upgrade.upgrade(ctx, player, {uids = {..}, targetId = number}) -> result
-- result = {win, roll, chance, targetId, got, burned = {itemId..}, srcValue, tgtValue}
```
Валидация: 1..20 предметов, все принадлежат игроку, цель дороже `src*1.05`.

### Services/Wheel.luau (T2)
```lua
Wheel.spin(ctx, player, {bet = number}) -> result
-- result = {index, mult, bet, payout, balance}
```

### Services/Contract.luau (T2)
```lua
Contract.sign(ctx, player, {uids = {..}}) -> result
-- result = {factor, targetValue, rewardId, count, value}
```

### Services/Battle.luau (T3)
```lua
Battle.start(ctx, player, {caseId = string, rounds = number}) -> result
-- result = {caseId, rounds, cost, mine = {itemId..}, theirs = {itemId..},
--           mineSum, theirsSum, win = 1|0|-1}
```

### Services/Miner.luau (T3)
```lua
Miner.start(ctx, player, {bet = number, mines = number}) -> result
-- result = {bet, mines, opened = {}, safeTotal, mult}  (позиции мин клиенту не уходят!)
Miner.pick(ctx, player, {cell = number}) -> result
-- result = {cell, hit = bool, opened = {...}, mult, payout?, balance?}
Miner.cashout(ctx, player) -> result
-- result = {opened, mult, payout, balance}
```
Активная игра хранится в `profile.miner` (переживает перезаход; при загрузке — считаем проигрыш).
`profile.miner.bombs` — серверное поле, в снапшот не попадает.

### Services/Cards.luau (T3)
```lua
Cards.deal(ctx, player, {pick = number}) -> result
-- result = {items = {itemId x5}, picked = 1..5, prize = number, balance}
```

### Services/Admin.luau (T3)
```lua
Admin.state(ctx, player) -> {admin = bool, overrides = {...}}
Admin.save(ctx, player, overrides) -> {ok, err}
-- overrides = {cases = { [caseId] = { w = {r=..,e=..}, items = {[itemId]=weight}, pool = {ids} } }}
```
Доступ только `Config.AdminUserIds`. Router дополнительно проверяет `admin` в снапшоте.

## 6. Протокол клиент ↔ сервер

### RemoteFunction `Request`
```lua
Request:InvokeServer(action, data) -> {ok = true, data = ...}
                                   | {ok = false, err = "reason", errText = "по-русски"}
```
`action` — строка. Список:

| action | data | ответ |
|---|---|---|
| `"snapshot"` | `{}` | снапшот (см. ниже) |
| `"openCase"` | `{caseId, count}` | результат Cases |
| `"upgrade"` | `{uids, targetId}` | результат Upgrade |
| `"wheel"` | `{bet}` | результат Wheel |
| `"contract"` | `{uids}` | результат Contract |
| `"battle"` | `{caseId, rounds}` | результат Battle |
| `"minerStart"` | `{bet, mines}` | результат Miner.start |
| `"minerPick"` | `{cell}` | результат Miner.pick |
| `"minerCashout"` | `{}` | результат Miner.cashout |
| `"cardDeal"` | `{pick}` | результат Cards |
| `"sell"` | `{uids}` | `{sold, balance}` |
| `"sellAll"` | `{}` | `{sold, balance}` |
| `"quest"` | `{key}` | `{reward, balance}` |
| `"daily"` | `{}` | `{reward, streak, balance}` |
| `"leaderboard"` | `{kind}` | `{kind, rows}` |
| `"resetSeeds"` | `{}` | `{seeds}` (ротация seed) |
| `"adminState"` | `{}` | Admin.state |
| `"adminSave"` | `{overrides}` | Admin.save |

Rate limit на сервере: не чаще 1 запроса / 120 мс на игрока (кроме `snapshot`),
плюс глобальный лимит одновременных запросов.

### RemoteEvent `State` (server → client)
Полный снапшот при входе и после каждого успешного действия:
```lua
{
  coins, xp, level, levelStart, levelNext,
  inventory = { {u, id}, ... },
  stats = {...}, history = {...},
  quests = {date, progress = {open,up,wheel}, claimed = {..}},
  daily = {streak, claimable, nextReward, dayIndex},
  freeCaseReadyMs = number,        -- 0 если готов
  seeds = {serverSeedHash, clientSeed, nonce},
  miner = nil | {bet, mines, opened = {..}, mult},
  admin = boolean,
  name = "DisplayName", userName = "@Name",
  serverTime = number,
}
```
### RemoteEvent `Feed` (server → client)
```lua
{ drops = {{name, itemId, ts}, ...}, online = number,
  tops = {drops = {{name,value}..}, cases = {...}, up = {...}, lvl = {...}} }
```
Пушится раз в 5-10 секунд и после «громких» дропов (цена ≥ 1000).

## 7. Клиент

### Store.luau (Lead) — единственный источник состояния
```lua
Store.init()                     -- ждёт ремоуты, первый snapshot; вызывает Navigation
Store.state() -> snapshot|nil
Store.feed() -> feed|nil
Store.player -> Player
Store.request(action, data) -> ok:boolean, data|errText   -- может yield'ить
Store.subscribe(fn) -> token      -- fn(state, feed); возвращает токен
Store.unsubscribe(token)
Store.on(kind, fn)                -- kind: "state"|"feed"
Store.notify(kind)
Store.isAdmin() -> boolean
Store.inventory() -> {{u,id}..}   -- отсортирован по цене убыв.
Store.itemById(id) -> itemDef
Store.coins() / Store.level() / Store.quests() / ...
```
`Store.request` сам оборачивает ошибки и показывает тост (`Notice.error`), если не `{silent=true}`.

### Ui/Theme.luau (Lead)
```lua
Theme.Colors = { bg, bgDeep, bgGlow, surface, surface2, surface3, line, lineSoft,
                 text, textDim, muted, accent, accent2, good, bad, warn, gold, halloween }
Theme.Rarity = {c=Color3, r=…, e=…, l=…, m=…}
Theme.RarityOrder = {"c","r","e","l","m"}
Theme.Font = {display = Enum.Font.GothamBlack, bold = GothamBold, body = GothamMedium, mono = RobotoMono}
Theme.Radius = {xs=4, sm=6, md=10, lg=14, xl=20}
Theme.Pad = {xs=4, sm=8, md=12, lg=18, xl=26}
Theme.Canvas = {w = 1180, h = 680}
Theme.rarityColor(key) -> Color3
Theme.rarityName(key) -> string
Theme.withAlpha(color, a) -> Color3   -- через прозрачность нельзя, поэтому просто пересчёт
Theme.gradient(a, b, rotation?) -> UIGradient
Theme.stroke(parent, color, thickness, transparency?) -> UIStroke
Theme.corner(parent, radius) -> UICorner
```

### Ui/Util.luau (Lead)
```lua
-- create(className, props, children)
Util.create("Frame", {Size = UDim2.fromScale(1,1), BackgroundColor3 = Theme.Colors.surface}, {child1, child2})
--   поддерживает плюс-ключи: Corner = 10, Padding = {8, 12}, Stroke = {Theme.Colors.line, 1},
--   Gradient = {Theme.Colors.accent, Theme.Colors.accent2, 90}, List = {padding, "Vertical"},
--   Text/TextColor3/TextSize/Font/TextXAlignment/TextYAlignment — как обычные пропсы.

Util.panel(parent, opts?) -> Frame        -- панель surface + corner + stroke
Util.label(parent, props) -> TextLabel
Util.button(parent, {Text, Variant = "primary"|"ghost"|"small"|"danger"|"good", Size, OnClick}) -> TextButton
Util.chip(parent, {Text, Active, OnClick}) -> TextButton
Util.iconButton(parent, {Glyph, OnClick}) -> TextButton
Util.list(parent, {Padding = 8, Direction = "Vertical"|"Horizontal", Align = "Left", Sort = true}) -> UIListLayout
Util.grid(parent, {CellSize, Padding, FillDirectionMaxCells}) -> UIGridLayout
Util.pad(parent, x, y) / Util.corner / Util.stroke / Util.gradient
Util.scroll(parent, {Padding, Direction}) -> ScrollingFrame  (UISizeConstraint не нужен)
Util.hover(button)                        -- подсветка при наведении, press-анимация
Util.fmt(n) -> "1 234 567"
Util.money(n) -> "1 234 FC"
Util.short(n) -> "12.3K"
Util.clear(inst)                          -- удалить всех детей (кроме layout'ов)
Util.separator(parent)
Util.progressBar(parent, {height = 6, color}) -> {SetProgress = fn(0..1)}
Util.badge(parent, {text, color}) -> Frame
Util.hint(inst, text)                     -- подсказка при наведении
Util.tween(inst, time, props) -> yields
```

### Ui/Art.luau (T4) — используется всеми экранами
```lua
Art.itemTile(itemId, opts) -> Frame
--   opts = {Width = 132, Height = 176, ShowName = true, ShowPrice = true, Big = false}
--   внутри: рамка цвета редкости, арт, название, цена; карточка готова к LayoutOrder.
Art.itemArt(itemId, sizeUdim2, parent) -> Frame   -- только арт (без рамки/подписей)
Art.caseCard(caseId, opts) -> Frame               -- иконка кейса + имя + цена + шансы
Art.caseIcon(caseId, px) -> Frame                 -- только иконка (урна/сундук/призрак по теме)
Art.rarityTag(rarityKey) -> Frame                 -- плашка «Легендарный»
Art.coin(sizePx) -> Frame                         -- монета FC
Art.gem(sizePx) / Art.bomb(sizePx) -> Frame
Art.oddsBar(caseId, widthPx) -> Frame             -- полоска шансов по редкостям
```
ВАЖНО: **никаких `rbxassetid`** — только Frame/TextLabel/UICorner/UIGradient. Рисуем силуэты
из нескольких прямоугольников/кругов; цвет — от редкости и `itemId % 6` (вариант силуэта).

### Ui/Notice.luau (T4)
```lua
Notice.init(guiParent)
Notice.show(text, kind?)          -- kind: "info"(по умолчанию)|"good"|"bad"|"warn"
Notice.error(text) / Notice.success(text)
Notice.modal({title, text, buttons = {{text, variant, onClick}}, onClose})
Notice.closeModal()
Notice.confirm(text, onYes, onNo)
```

### Navigation.luau (T4)
```lua
Navigation.init(gui, hostFrame)   -- создаёт канвас с UIScale, топбар, рельсу, контейнер экранов
Navigation.go(screenId)           -- переключить экран
Navigation.current() -> screenId
Navigation.refresh()              -- перерисовать текущий экран (после изменений состояния)
Navigation.register(screenModule) -- экраны регистрируются сами из списка
```
Список экранов (порядок вкладок): `home, cases, upgrade, wheel, battles, contracts, miner, cards, profile`
(+ `admin`, только для админа).

### Интерфейс экрана (T4/T5/T6)
Каждый `Screens/<Name>.luau` возвращает таблицу:
```lua
return {
  id = "cases",              -- уникальный id
  title = "Кейсы",           -- подпись вкладки
  order = 2,                 -- позиция
  create = function(parent, api)
    -- parent — контейнер экранов (Frame ~1000x560 внутри канваса)
    -- api    — { go = function(screenId) end }  (навигация без циклического require)
    self.page = Util.create(...) ; return self.page
  end,
  render = function(state, feed)  -- вызывать при каждом открытии/изменении состояния
  end,
  onHide = function() end,   -- опционально
}
```
**Важно:** требовать `Navigation.luau` из экрана нельзя (циклический require). Для перехода
между вкладками используй `api.go("cases")`.
`create` получает `parent` (контейнер экранов), возвращает свой корневой Frame.
`render` НЕ пересоздаёт всё дерево, а обновляет значения (баланс, список, проценты) —
исключение: списки/сетки, где допустимо `Util.clear` + перестроить.

### Покупка/выбор: как экран делает действие

```lua
local ok, result = Store.request("openCase", { caseId = "start", count = 1 })
if not ok then return end          -- Store сам показал тост с ошибкой
-- result = {items = {itemId...}, uids = {...}, cost = 50}
```
Пока идёт запрос, кнопки лучше выключать: `button:SetEnabled(false)` и обратно в блоке
`task.spawn(function() ... end)` или просто после `Store.request` (запрос yield'ит).

### Anim.luau (T4)
```lua
Anim.caseStrip(container, caseId, results, opts)  -- лента прокрутки, yields; results = {itemId..}
Anim.reels(container, caseId, results, opts)      -- мультиоткрытие
Anim.upgradeArrow(ringFrame, roll, chance)        -- yields ~4 c
Anim.wheel(wheelFrame, segmentIndex)              -- yields ~5 c
Anim.pop(inst) / Anim.pulse(inst, color) / Anim.shake(inst) / Anim.flash(guiFrame, color)
Anim.countUp(textLabel, from, to, duration)
Anim.burst(parent, color, count)
```
Тайминги в Studio сокращаются: `Config.Debug.FastAnimations = true` → всё в 3-5 раз быстрее
(проверять `require(Config).Debug.FastAnimations`).

## 8. Ошибки и сообщения

`Router` возвращает `{ok=false, err="code", errText="Не хватает FC"}`. Коды:
`badRequest, notFound, noBalance, noItem, invalidCase, eventEnded, cooldown,
minerActive, minerInactive, rateLimited, notAdmin, internal`.
Клиент показывает `errText` тостом; `err` оставляем для отладки.

## 9. Что считается «готово»

1. `rojo build` собирает `dist/FortBattle.rbxlx` без ошибок.
2. `luau-analyze` по всем `src/**/*.luau` — без синтаксических ошибок (warnings допустимы).
3. `tests/run.ps1` — юнит-тесты `Formulas`, `FairRng`, `Items`, `Cases` проходят на `luau.exe`.
4. В Studio: спавн → лобби → все 9 вкладок открываются, кейс открывается и предмет падает
   в инвентарь, апгрейд/колесо/контракт/баттл/минёр/карточки/дейли/квесты/продажа работают,
   баланс и прогресс сохраняются после rejoin.

---

# ПРИЛОЖЕНИЕ: фактическое состояние каркаса (читать обязательно)

Каркас уже собран и проверен. Ниже — реальные сигнатуры, они имеют приоритет над §5-§7.
Всё, что помечено «Lead», менять нельзя: другие модули на это завязаны.

## A1. Пути и require

- Shared: `local Shared = game:GetService("ReplicatedStorage"):WaitForChild("FortBattle")`
  дальше `require(Shared:WaitForChild("Config"))`, `Items`, `Cases`, `Formulas`, `FairRng`, `Net`, `Rarity`.
- Серверные сервисы (`src/server/Services/<Name>.luau`): siblings доступны как `script.Parent.<Name>`,
  ctx приходит аргументом. **Сервис — модуль**, возвращает таблицу.
- Клиентские экраны (`src/client/Screens/<Name>.luau`): `script.Parent` = папка Screens,
  `script.Parent.Parent` = LocalScript FortBattle, поэтому:
  `local Util = require(script.Parent.Parent.Ui.Util)`, `local Art = require(script.Parent.Parent.Ui.Art)`,
  `local Store = require(script.Parent.Parent.Store)`, `local Anim = require(script.Parent.Parent.Anim)`,
  `local Theme = require(script.Parent.Parent.Ui.Theme)`, `local Notice = require(script.Parent.Parent.Ui.Notice)`.
- Клиентский `Ui/*` (это родитель): `local Theme = require(script.Parent.Theme)`,
  `local Shared = game:GetService("ReplicatedStorage"):WaitForChild("FortBattle")`.
  `Navigation.luau`/`Store.luau`/`Anim.luau` лежат рядом с LocalScript: `script.Ui`, `script.Screens`, `script.Store`, `script.Anim`.
- В `Navigation.luau` экран подключается так:
  `local module = require(script.Screens.Cases)` (см. готовый список в §A8).

## A2. Server: как вызывается сервис

Router вызывает методы как `Service.method(ctx, player, data, profile)`. `profile` — 4-й аргумент,
`data` — уже провалидированная таблица (см. A3). Возврат метода — обычная таблица результата;
чтобы вернуть клиенту ошибку — `ctx.fail("code", "текст по-русски")` (прерывает вызов).

Необязательные хуки сервиса (Router/bootstrap вызывает, если есть):
```lua
function Service.init(ctx) end                       -- один раз при старте сервера
function Service.onPlayerReady(ctx, player, profile) end   -- профиль загружен
function Service.onPlayerRemoving(ctx, player, profile) end -- перед сохранением
```
`data` в Router уже нормализован:
- `openCase`: `{caseId = string, count = integer 1..10}`
- `upgrade`: `{uids = {array valid uids}, targetId = integer}`
- `wheel`: `{bet = integer >= 0}`
- `contract`: `{uids = {array valid uids}}`
- `battle`: `{caseId = string, rounds = integer 1..3}`
- `minerStart`: `{bet = integer, mines = integer 1..15}`
- `minerPick`: `{cell = integer 1..25}`
- `cardDeal`: `{pick = integer 1..5}`
- `sell`: `{uids}`, `sellAll`: `{}`, `quest`: `{key}`, `daily`: `{}`, `leaderboard`: `{kind}`
- `adminSave`: `{overrides}`

## A3. ctx — что доступно сервисам

```lua
ctx.Config            -- shared Config
ctx.Formulas          -- shared Formulas (все формулы, см. GAME_DESIGN)
ctx.Items             -- shared Items (Items.list, Items.get(id), Items.ofRarity(r), Items.sortedByPrice())
ctx.Cases             -- shared Cases
ctx.Net               -- shared Net (имена действий)
ctx.Profile, ctx.Meta, ctx.Economy, ctx.Drops, ctx.Leaderboard, ctx.Admin   -- сервисы
ctx.Remotes           -- {Request=RemoteFunction, State=RemoteEvent, Feed=RemoteEvent}

ctx.fail(code, errText)             -- вернуть ошибку клиенту (см. §8 коды)
ctx.rolls(profile, count) -> {float}-- count чисел из provably-fair цепочки (nonce растёт)
ctx.roll(profile) -> float          -- одно число
ctx.addHistory(profile, text, delta)-- запись в историю (обрезает до 40)
ctx.addXp(profile, amount) -> {levels, reward}  -- опыт + награда за уровни
ctx.touch(profile)                  -- обновить updatedAt
ctx.nowMs() -> number               -- миллисекунды
ctx.nowSec() -> number              -- os.time()
ctx.uint(value, default, max)       -- нормализация числа
ctx.uids(value) -> {array}          -- нормализация списка uid
ctx.getOverride(caseId) -> table|nil-- админские оверрайды шансов кейса
ctx.getProfile(player) -> profile|nil
ctx.log(...)                        -- print (включается Config.Debug.Verbose)
```

## A4. Экономика и мета (T1) — точные сигнатуры

```lua
-- Profile (T1) — ещё и кэш профилей
Profile.load(player) -> profile|nil   -- yields (DataStore), fallback в память
Profile.get(player) -> profile|nil    -- только из кэша, без yield
Profile.release(player)               -- сохранить и забыть
Profile.save(player, profile) -> bool
-- ВАЖНО: bootstrap сам зовёт Profile.load/get/release, Router — Profile.get.

-- Meta (T1)
Meta.levelFromXp(xp) -> number
Meta.addXp(profile, xp) -> {levels = n, reward = coins}
Meta.ensureQuests(profile)
Meta.progressQuest(profile, key, amount)          -- "open" | "up" | "wheel"
Meta.claimQuest(profile, key) -> {ok, reward} | {ok=false, err, errText}
Meta.claimDaily(profile) -> {ok, reward, streak} | {ok=false, err, errText}
Meta.dailyState(profile) -> {streak, claimable, nextReward, dayIndex}
Meta.freeCaseReady(profile) -> ready:boolean, msLeft:number
Meta.touchFreeCase(profile)

-- Economy (T1)
Economy.addCoins(profile, n)
Economy.spend(profile, n) -> boolean
Economy.addItem(profile, itemId) -> uid
Economy.removeItems(profile, uids) -> {count, value}   -- только принадлежащие
Economy.sumValue(profile, uids) -> number
Economy.sellItems(profile, uids) -> number
Economy.inventoryValue(profile) -> number

-- Drops (T1)
Drops.init(ctx)
Drops.push(player, itemId)            -- в ленту (обновляет stats.drops)
Drops.feed() -> {{name, itemId, ts}}  -- до 40, новые первые
Drops.onlineCount() -> number
Drops.periodic()                      -- раз в 5 с: чистит старое

-- Leaderboard (T1)
Leaderboard.init(ctx)
Leaderboard.update(profile, playerName)
Leaderboard.remove(playerName)
Leaderboard.top(kind, limit) -> {{name, value}}   -- "drops"|"cases"|"up"|"lvl"
```

Профиль (точная схема — §4): обязательно `coins, xp, inventory, nextUid, stats, quests,
daily, freeCaseMs, seeds, history`. `seeds` создаёт Profile при первом входе через
`FairRng.sha256(serverSeed)`; initial serverSeed = 32 hex, clientSeed = 8 hex, nonce = 0.
Router.snapshot сам читает: `profile.coins/xp/stats/history/quests/daily/seeds/miner/freeCaseMs`
и вызывает `Meta.ensureQuests`, `Meta.dailyState`, `Meta.freeCaseReady`.

## A5. Клиент: Store (Lead, не менять)

```lua
Store.init()
Store.state() -> snapshot|nil      Store.feed() -> table|nil
Store.request(action, data, opts) -> true,data | false,err   -- opts = {silent=true}
Store.subscribe(fn) -> token       Store.unsubscribe(token)
Store.applyState(snapshot)         Store.notify(kind)
Store.player()                     Store.isPending() -> boolean
Store.coins() Store.level() Store.isAdmin() Store.name() Store.userName()
Store.itemDef(id) Store.itemPrice(id)
Store.inventory()   -- {{u,id}} по цене убыв.
Store.invValue() Store.inventoryCount() Store.hasItem(uid)
Store.quests() Store.daily() Store.stats() Store.miner() Store.freeCaseReady()
```

## A6. Ui/Theme (Lead, не менять)

`Theme.Colors` (bg, bgDeep, bgGlow, surface, surface2, surface3, line, lineSoft, text, textDim,
muted, accent, accent2, accentSoft, good, bad, warn, gold, halloween, halloweenDeep),
`Theme.Rarity[key]` (Color3), `Theme.RarityOrder`, `Theme.Font` (display/bold/body/mono),
`Theme.Radius` (xs..pill), `Theme.Pad` (xs..xxl), `Theme.Canvas = {w=1180,h=680}`.
Функции: `Theme.rarityColor(key)`, `Theme.rarityName(key)`, `Theme.fade(color, amount)`,
`Theme.mix(a,b,t)`, `Theme.corner(parent, radius)`, `Theme.stroke(parent, color, thickness, transparency)`,
`Theme.gradient(parent, from, to, rotation)`, `Theme.padding(parent, top, right, bottom, left)`.
Альфа-канала у Color3 нет — для «полупрозрачных» панелей используй `BackgroundTransparency` + `Theme.fade`.

## A7. Ui/Util (Lead, не менять)

```lua
Util.create(className, props, children)
--  props — обычные свойства Roblox + спец-ключи:
--  Corner = 12, Stroke = {Theme.Colors.line, 1, 0.2}, Gradient = {c1, c2, 90},
--  Padding = {8,12} | 8, List = {Padding=8, Direction="Horizontal", Align=Enum.HorizontalAlignment.Left},
--  Grid = {CellSize=UDim2, CellPadding=UDim2, MaxCells=8}, AspectRatio = 1.5
Util.apply(inst, props) Util.add(parent, ...) Util.clear(inst) Util.remove(inst)
Util.list(parent, {Padding, Direction="Vertical"|"Horizontal", Align, VerticalAlign, SortOrder})
Util.grid(parent, {CellSize, CellPadding, Direction, MaxCells, Align})
Util.row(parent, {Gap, Pad, Size, LayoutOrder, AutomaticSize})      -- горизонтальный контейнер
Util.column(parent, {Gap, Pad, Size, LayoutOrder, AutomaticSize})   -- вертикальный
Util.scroll(parent, {Size, Padding, Direction, LayoutOrder, Pad})
Util.panel(parent, {Size, BackgroundColor3, BackgroundTransparency, Corner, StrokeColor,
                    StrokeThickness, StrokeTransparency, Stroke=false, Gradient={c1,c2,rot},
                    Pad, List={...}, Visible, LayoutOrder, AutomaticSize})
Util.label(parent, {Text, Size, TextColor3, TextSize, Font, Align="Left"|"Center"|"Right",
                    VerticalAlign="Top"|"Center"|"Bottom", Wrapped, RichText, LayoutOrder, Stroke={...}})
Util.heading(parent, {Title, Subtitle, TitleSize, LayoutOrder}) -> колонка
Util.separator(parent, {Color, Transparency, LayoutOrder})
Util.empty(parent, text)
Util.button(parent, {Text, Variant="primary"|"ghost"|"danger"|"good"|"dark"|"gold",
                     Size, LayoutOrder, OnClick, Enabled, TextSize, Corner, Font, Wrapped})
   -- ВАЖНО: инстансам нельзя добавлять поля/методы (button.SetEnabled = fn падает в рантайме),
   -- поэтому состояние "выключена" ставится ТОЛЬКО через Util.setEnabled(button, boolean).
Util.chip(parent, {Text, Active, OnClick, LayoutOrder, TextSize})   -- плашка-переключатель
Util.textInput(parent, {Text, Placeholder, Numeric, OnChanged, Size, LayoutOrder})
Util.badge(parent, {Text, Color, TextColor, Transparency, LayoutOrder})
Util.progressBar(parent, {Size, Height, Color, Color2, TrackColor}) -> {Track, Fill, SetProgress(a), SetColor(c)}
Util.setEnabled(button, enabled)   -- включить/выключить кнопку (вместо несуществующего :SetEnabled)
Util.hover(button) Util.tween(inst, time, props, style, direction)
Util.fmt(n) -> "1 234 567"   Util.money(n) -> "1 234 FC"   Util.short(n) -> "12.3K"
```
Важно: у всех элементов есть `LayoutOrder` — задавай его, если лежит в `List`/`Grid`.

## A8. Navigation (T4), экраны и Anim

`Navigation.init(gui)` — создаёт канвас, топбар, рельсу вкладок; `Navigation.go(id)`,
`Navigation.refresh(kind)`, `Navigation.current()`.
`init.client.luau` (Lead) уже вызывает: `Navigation.init(screenGui)`, и на каждое изменение
состояния — `Navigation.refresh(kind)`. Список экранов и их требования — §7 (интерфейс экрана).
`Navigation.init` сам подключает `script.Screens.<Name>`; новых файлов экранов не добавляй.

## A9. Проверка перед сдачей задачи

Из папки `fortbattle-roblox`:
```
C:\Users\Даниил\Documents\deepseek-harness\default-workspace\_tools\luau-compile.exe --null src/...твой_файл.luau
```
(путь к exe можно передавать, а вот сами файлы — только относительными путями, иначе кириллица ломается).
Или весь проект: `powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools/check.ps1 -SkipBuild`
(это гоняет 32 юнит-теста shared и синтаксис всех файлов; чужие незаконченные файлы могут шуметь —
тогда проверяй только свои через luau-compile).

## A10. Запрещено

- Менять файлы вне своей зоны (список в §2), особенно `src/shared/*`, `Store.luau`, `Theme.luau`,
  `Util.luau`, `Router.luau`, `init.server.luau`, `init.client.luau`, `default.project.json`.
- Добавлять `rbxassetid`/внешние ассеты, `HttpService`, сторонние библиотеки.
- Писать экономику/случайность на клиенте: только `Store.request`.
- Использовать `wait()` (только `task.wait`), `--!strict`, `:Destroy()` на родителе без нужды.
