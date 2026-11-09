# Дизайн v3 на настоящих данных: план реализации

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Цель:** перевести экраны дизайна v3 (`App/Design`) с примерных данных `Sample` на API сайта Life OS, не меняя вида, и подключить к разметке Ани ее настоящий разговор.

**Архитектура:** у каждого экрана своя модель в `App/Data` по образцу `TodayModel`: `phase`, `reload()`, снимок `Snapshot` с чистыми функциями сборки из ответов API, демо-снимок для `-demo 1`. Чтение через `Link.get`, запись в моменте через `Outbox` с `Effect`, который модель накладывает на свежий ответ. `Shell` держит модели, считает `load` для вкладки и перезагружает их. Разбор фразы и Ани подключаются последними, потому что зависят от двух решений владельца (раздел «Решения»).

**Стек:** Swift 6, SwiftUI, iOS 18, Observation, XcodeGen 2.46, Xcode 27.2, Swift Testing для юнит-тестов, VisionKit для штрихкода, Speech для диктовки.

**Спецификация:** `docs/design/handoff.md` (что финальное, маршруты API, правила), `docs/design/brief.md` (решения дизайна), снимки `docs/design/shots/`. Схемы ответов: `life-os-cpp/docs/openapi.yaml`, коммит сайта 96fa6e1 (v1.61.1). В плане поля даны как на проводе (snake_case); `Wire.decode` переводит их в camelCase.

## Где сейчас работа

Ветка `design-v3` стоит на d2bb295. Шаг 1 хендоффа (слой данных, вход, «Сегодня» из API) уже сделан в ветке `claude/compassionate-tesla-e98c60`, коммит b86b60e, в worktree `.claude/worktrees/compassionate-tesla-e98c60`. Это прямой потомок d2bb295, сборка в симуляторе проходит. План начинается с переноса этого коммита в `design-v3` и строится на его интерфейсах:

1. `Link.shared.get<T>(_ path: String, _ query: [String: String]) async throws -> T` (кэш последнего ответа, `offline`).
2. `Link.shared.outbox.send(_ write: Write)`, `Write(_ method, _ path, query:, json:, effect:)`, `enum Effect`, `outbox.effects`.
3. `LifeOS.shared.call(_ method, _ path, query:, body:) async throws -> Data` (прямой вызов без кэша).
4. `TodayModel`: `phase: Phase`, `day: Snapshot`, `reload()`, `init(demo:)`, `Snapshot.demo`.
5. `Shell`: `demo`, `forcedLoad`, `load` (вычисляемый), `offline`, `queued`, `start()`, `refresh()`, `signOut()`, `knob`, `open(_ kind:)`.
6. `Day` (даты и часы), `Words` (валюты, погода), `Num.trim`.

## Глобальные ограничения

1. Вид экранов не меняется: после каждой задачи `tools/shots.sh light && tools/shots.sh dark`, снимки в `docs/design/shots` совпадают с коммитом d93d50f (`-demo 1` дает те же числа).
2. Мед (`Palette.honey`, `honeySoft`) только для Ани.
3. Суммы разных валют не складываются; `GET money/summary` не используется.
4. Карточка только вокруг списка для касаний; никаких колец прогресса.
5. Частые действия: зона касания от 44 pt.
6. Запись в моменте не ждет сети: показать сразу, отправить через `Outbox`, при ошибке оставить в очереди.
7. Все пути относительно `https://life-os.tarassov.me/api/v1/`; ответы в обертке `{data}`, кроме `GET auth/me` (`{user}`).
8. Тексты интерфейса на русском, как в дизайне; в коде и коммитах английский, как в репозитории. Без трейлеров `Co-Authored-By` в коммитах.
9. Swift 6 strict concurrency: модели `@MainActor @Observable`, чистые функции сборки статические, чтобы тесты звали их без сети.

## Решения, принятые планом (владелец может поменять до задач 8 и 10)

1. **«Сам пойму» в листе ввода.** Единого разбора на сервере нет. Клиент шлет фразу параллельно в `food/parse`, `money/parse` и `tasks/parse` и показывает непустые результаты. Риск: лимит 3 открытых разбора на пользователя (429 `too_many_parses`), поэтому разборы для типов, выбранных чипом вручную, идут по одному, а веер из трех только для «Сам пойму». Альтернатива (общий разбор на сервере) требует работы в life-os-cpp и в план не входит.
2. **«Ей есть что сказать».** Серверного источника нет. Реплики считаются правилами на клиенте из уже загруженных снимков (сон меньше 6 ч, не записан прием пищи по времени дня, замер старше 10 дней, встреча в ближайший час без обеда, категория выше бюджета). Правила в одном файле `AniCues.swift`, чтобы заменить их серверным источником одной правкой.
3. **Вкладка «План» в Еде** на сервере не существует: пилюля показывается только в `-demo 1`, в реальном режиме пилюли «Дневник» и «Продукты».
4. **Готовность к тренировке** сервер отдает сырыми числами (`GET workout/readiness`); балл 0–100 считает клиент по формуле из задачи 5. Это формула плана, не сайта.
5. **Цель по шагам** в API нет: константа 8 000 в `BodyModel.stepsGoal`.
6. **Разделы без вкладки** (задачи, привычки, цели, поездки, заметки) из меню аватара открывают страницу сайта в Safari: `/tasks`, `/habits`, `/goals`, `/travel`, `/notes`.

## Review Focus

Случаи, которых нет на снимках, но которые встретит живой пользователь. Тест на каждый добавлен в задачу, которая владеет кодом.

1. `GET food/day` с `targets: null` (профиль не заполнен): число дня без «/ 2 000», без полоски, без «осталось». Задача 2.
2. Отчет по деньгам с двумя валютами, бюджет только в одной: две фигуры, подпись «из …» только у валюты с бюджетом, ничего не суммируется. Задача 3.
3. Пустой ответ браслета (`fitness/summary` без строк за 7 дней) при наличии замеров сантиметром: сводка пустая, замеры показаны. Задача 4.
4. Подход, отправленный повторно из очереди после перезапуска (тот же uuid), и тот же подход уже в ответе сервера: в списке один подход. Задача 5.
5. Разбор, который не вышел из `queued` за 45 с, или 429 `too_many_parses`: лист показывает ошибку с выбором типа, не висит. Задача 8.

---

## Task 0. Ветка и тестовая цель

**Файлы:**
- Изменить: `project.yml`
- Создать: `Tests/DayTests.swift`

**Интерфейсы:**
- Производит: тестовую цель `LifeOSTests`, схему `LifeOS` с тестами, команду прогона, которую используют все задачи ниже.

- [ ] **Шаг 1: перенести слой данных в `design-v3`**

```bash
cd /Users/moveeeax/Public/github/life-os-ios
git merge --ff-only claude/compassionate-tesla-e98c60
git worktree remove --force .claude/worktrees/compassionate-tesla-e98c60   # внутри только игнорируемые build и xcodeproj
git branch -d claude/compassionate-tesla-e98c60
git log --oneline -1   # b86b60e
```

Файл `.gitignore` с добавленной строкой `.superpowers/` закоммитить вместе с задачей.

- [ ] **Шаг 2: тестовая цель в `project.yml`**

Добавить цель `LifeOSTests` типа `bundle.unit-test`, платформа iOS, `sources: [Tests]`, `dependencies: [{target: LifeOS}]`, `settings.base.GENERATE_INFOPLIST_FILE: YES`. Добавить явную схему:

```yaml
schemes:
  LifeOS:
    build: { targets: { LifeOS: all, LifeOSTests: [test] } }
    run: { config: Debug }
    test: { targets: [LifeOSTests] }
```

- [ ] **Шаг 3: первый тест**

```swift
import Testing
@testable import LifeOS

struct DayTests {
    @Test func clockDropsLeadingZero() {
        #expect(Day.clock("08:30") == "8:30")
        #expect(Day.clock("18:00") == "18:00")
    }

    @Test func waitingDeclension() {
        #expect(OfflineStrip.waiting(1) == "1 запись ждет")
        #expect(OfflineStrip.waiting(2) == "2 записи ждут")
        #expect(OfflineStrip.waiting(5) == "5 записей ждут")
        #expect(OfflineStrip.waiting(11) == "11 записей ждут")
    }
}
```

- [ ] **Шаг 4: прогнать**

```bash
xcodegen generate
xcodebuild test -project LifeOS.xcodeproj -scheme LifeOS -derivedDataPath build/dd \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -quiet
```

Ожидание: `** TEST SUCCEEDED **`. Эта команда дальше называется «прогон тестов»; с `-only-testing:LifeOSTests/<Suite>` она гонит один набор.

- [ ] **Шаг 5: коммит**

```bash
git add project.yml Tests .gitignore
git commit -m "Unit test target for the data layer"
```

---

## Task 1. Общие слова и склонения

**Файлы:**
- Изменить: `App/Data/Day.swift` (enum `Words`), `App/Design/Parts.swift:413-428` (`OfflineStrip.waiting`)
- Тест: `Tests/WordsTests.swift`

**Интерфейсы:**
- Производит: `Words.plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String` («1 запись», «2 записи», «5 записей»; возвращает число и слово); `Words.records(_ n: Int) -> String` (запись/записи/записей); `Words.accounts(_ n: Int) -> String` (счет/счета/счетов); `Words.duration(_ minutes: Int) -> String` («7 ч 12», «45 мин»); `Words.monthName(_ date: Date) -> String` («ноябрь», в нижнем регистре); `Words.dayLabel(_ yyyymmdd: String) -> String` («5 нояб.», «вчера», «сегодня» относительно `Day.string()`).

- [ ] **Шаг 1: тесты**

```swift
@Test func plural() {
    #expect(Words.records(1) == "1 запись")
    #expect(Words.records(3) == "3 записи")
    #expect(Words.records(12) == "12 записей")
    #expect(Words.accounts(2) == "2 счета")
}
@Test func duration() {
    #expect(Words.duration(432) == "7 ч 12")
    #expect(Words.duration(45) == "45 мин")
    #expect(Words.duration(420) == "7 ч 00")
}
@Test func dayLabel() {
    #expect(Words.dayLabel(Day.string()) == "сегодня")
    #expect(Words.dayLabel(Day.string(-1)) == "вчера")
    #expect(Words.dayLabel("2026-11-05") == "5 нояб.")
}
```

- [ ] **Шаг 2: прогон, FAIL (символы не найдены)**
- [ ] **Шаг 3: реализовать в `Words`; `OfflineStrip.waiting` переписать через `Words.plural(n, "запись ждет", "записи ждут", "записей ждут")`**
- [ ] **Шаг 4: прогон `DayTests` и `WordsTests`, PASS**
- [ ] **Шаг 5: коммит** `git commit -m "Words: plural forms, durations and day labels shared by the screens"`

---

## Task 2. Еда из API

**Файлы:**
- Создать: `App/Data/FoodWire.swift`, `App/Data/FoodModel.swift`
- Изменить: `App/Design/Food.swift`, `App/Design/Shell.swift` (`Shell.knob`, модели, `load`, `refresh`), `App/Data/Link.swift` (`Effect`)
- Тест: `Tests/FoodTests.swift`

**Интерфейсы:**
- Потребляет: `Link.get`, `Outbox.send`, `Words.*`, `Day.*`.
- Производит:
  - `FoodWire.swift`: `FoodDay` уже есть в `Wire.swift`, переносится сюда и дополняется `meals.*[].grams: Double?`, `itemId: String?`; `FoodWater: Decodable { date: String; ml: Int; goalMl: Int }`; `FoodItem: Decodable, Identifiable { id, name, brand, per: String, kcal, proteinG, fatG, carbsG: Double; servings: [Serving]; struct Serving { label: String; grams: Double } }`; `FoodList: Decodable { data: [FoodItem] }` не нужен: `Link.get` снимает обертку `{data}`, `count` и `total` отбрасываются.
  - `FoodModel` (`@MainActor @Observable`): `phase: Phase`, `day: Snapshot`, `reload() async`, `addWater() `, `add(_ item: FoodItem)`, `init(demo: Bool)`.
  - `FoodModel.Snapshot`: `kcal: Double`, `kcalTarget: Int?`, `protein, fat, carbs: Double`, `proteinTarget, fatTarget, carbsTarget: Int?`, `meals: [Meal]` (всегда 4, порядок Завтрак, Обед, Перекус, Ужин), `waterMl: Int`, `waterGoalMl: Int`, `frequent: [FoodItem]`, `products: [FoodItem]`, `entries: Int`; `var empty: Bool { entries == 0 }`; `static let demo`.
  - `FoodModel.Meal: Identifiable { id: String (ключ API: breakfast/lunch/snack/dinner); title: String; time: String?; kcal: Int?; items: String? }`.
  - `nonisolated static func meal(at hour: Int) -> (key: String, title: String)`: 5–10 Завтрак, 11–15 Обед, 16–17 Перекус, иначе Ужин (переезжает из `Sample.meal`).
  - `nonisolated static func rows(_ day: FoodDay) -> [Meal]`: время первой записи `logged_at` (`Day.clock`), ккал суммой, продукты через «, », не больше трех имен, дальше « и еще N».
  - `nonisolated static func apply(_ effects: [Effect], to snapshot: inout Snapshot, date: String)`.
  - Новые случаи `Effect`: `.water(date: String, ml: Int)`, `.foodEntry(date: String, meal: String, name: String, kcal: Double, proteinG: Double)`.
  - `Shell.food: FoodModel`; `Shell.knob` для `.food` берет `FoodModel.meal(at: hour).title`.

- [ ] **Шаг 1: тесты декодирования и сборки**

Фикстуры как строковые литералы JSON в тесте по схемам `FoodDay`, `FoodWater`, `FoodItem` (поля из openapi: `totals.protein_g`, `meals.breakfast[].logged_at`, `targets`, `water_ml`, `goal_ml`, `servings[].grams`).

```swift
@MainActor struct FoodTests {
    @Test func rowsFromDay() {
        let day = try! Wire.decode(FoodDay.self, from: fixtureDay)  // завтрак 2 записи в 08:40, обед 1 запись
        let rows = FoodModel.rows(day)
        #expect(rows.map(\.title) == ["Завтрак", "Обед", "Перекус", "Ужин"])
        #expect(rows[0].time == "8:40")
        #expect(rows[0].kcal == 520)
        #expect(rows[0].items == "Омлет, хлеб")
        #expect(rows[2].kcal == nil)
    }
    @Test func noTargets() {   // Review Focus 1
        let day = try! Wire.decode(FoodDay.self, from: fixtureDayNoTargets)
        #expect(day.targets == nil)
    }
    @Test func mealByHour() {
        #expect(FoodModel.meal(at: 8).title == "Завтрак")
        #expect(FoodModel.meal(at: 14).key == "lunch")
        #expect(FoodModel.meal(at: 17).title == "Перекус")
        #expect(FoodModel.meal(at: 22).key == "dinner")
    }
    @Test func waterEffectOverlay() {
        var s = FoodModel.Snapshot.demo
        FoodModel.apply([.water(date: "2026-11-09", ml: 250)], to: &s, date: "2026-11-09")
        #expect(s.waterMl == 1500)   // demo: 1250 + 250
        FoodModel.apply([.water(date: "2026-11-08", ml: 250)], to: &s, date: "2026-11-09")
        #expect(s.waterMl == 1500)   // другой день не считается
    }
    @Test func entryEffectOverlay() {
        var s = FoodModel.Snapshot.demo
        FoodModel.apply([.foodEntry(date: "2026-11-09", meal: "snack", name: "Банан", kcal: 90, proteinG: 1)], to: &s, date: "2026-11-09")
        #expect(s.kcal == 1330)
        #expect(s.meals[2].kcal == 90)
        #expect(s.meals[2].items == "Банан")
    }
}
```

- [ ] **Шаг 2: прогон `FoodTests`, FAIL**
- [ ] **Шаг 3: `FoodWire.swift` и `FoodModel.swift`**

`reload()` параллельно: `GET food/day?date&tz`, `GET food/water?date&tz`, `GET food/recent`, `GET food/items?limit=50`. Как в `TodayModel`: билет (`ticket`), выход без снимка, если все четыре `nil` при `phase == .loading` и `link.offline`. `addWater()`: `Write("POST", "food/water", json: ["date": date, "add_ml": 250], effect: .water(...))`, снимок через `apply`. `add(item)`: граммы `item.servings.first?.grams ?? 100`, `Write("POST", "food/entries", json: ["date", "meal": meal(at: hour).key, "item_id", "grams"], effect: .foodEntry(name: item.name, kcal: item.kcal * grams / 100, proteinG: ...))`. Демо-снимок с числами `Sample` (1240 / 2000, белок 58 / 120, жиры 44 / 70, углеводы 142 / 220, вода 1250 из 2000, четыре приема, шесть частых).

- [ ] **Шаг 4: `Food.swift` на модель**

Числа из `shell.food.day`; `part`: пилюли `["Дневник", "Продукты"]`, плюс `"План"` между ними только при `shell.demo`; «План» рисуется как сейчас. «Продукты»: `Card` из `Row(title: item.name, subtitle: brand + " · N ккал / 100 г")` с `PlusButton { model.add(item) }`. Часто ешь: `Button { model.add(item) }` на каждом чипе. Вода: `model.addWater()`, капсул `min(12, goal / 250)`, заполнено `ml / 250`. Hero без цели: только число и «ккал», без полоски и без «осталось». Пустое состояние: `day.empty`. `Shell.load` для `.food` от `food.phase` и `food.day.empty`; `Shell.refresh` зовет `food.reload()`, экран на появлении `.task { await model.reload() }`.

- [ ] **Шаг 5: прогон тестов PASS; снимки**

```bash
xcodegen generate && xcodebuild -project LifeOS.xcodeproj -scheme LifeOS -derivedDataPath build/dd \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -quiet build
tools/shots.sh light food food-empty food-plan && tools/shots.sh dark food food-empty food-plan
git status --short docs/design/shots   # пусто или объяснимо
```

- [ ] **Шаг 6: коммит** `git commit -m "Food from the API: the day, water in one tap, frequent and own products"`

---

## Task 3. Деньги из API

**Файлы:**
- Создать: `App/Data/MoneyWire.swift`, `App/Data/MoneyModel.swift`
- Изменить: `App/Design/BodyMoney.swift` (`MoneyScreen`), `App/Design/Shell.swift`
- Тест: `Tests/MoneyTests.swift`

**Интерфейсы:**
- Производит:
  - `MoneyWire.swift`: `MoneyReport { blocks: [Block]; struct Block { currency: String; income, expense: Double; median3Expense: Double?; categories: [Line]; struct Line { categoryId: String; spent: Double; budget: Double? } } }`; `MoneyCategory: Identifiable { id, name, kind: String; budgetMax: Double?; budgetCurrency: String?; archived: Bool }`; `MoneyAccount: Identifiable { id, name, bank, kind, currency: String; balance: Double; archived: Bool }`; `MoneyBalances: Decodable { currency: String; total: Double; accounts: [MoneyAccount] }` (ответ `data: [MoneyBalances]`); `MoneyTransaction: Identifiable { id, type, date: String; time: String?; accountId, currency: String; amount: Double; categoryId: String?; merchant, name: String; status: String }` (ответ `GET money/transactions` это `{data, total, limit, offset}`, `Link.get` снимает `data`).
  - `MoneyModel`: `phase`, `month: Snapshot`, `reload() async`, `init(demo:)`.
  - `MoneyModel.Snapshot`: `monthName: String`; `totals: [Total]` (`struct Total { currency: String; expense: Double; income: Double; budget: Double? }`, порядок: по убыванию расхода); `todayLine: String?` («Сегодня 8 400 ₸ · вчера 12 900 ₸ и 24 $»); `categories: [Category]` (`struct Category: Identifiable { id, title, currency: String; spent: Double; budget: Double? }`, по убыванию `spent`, только `spent > 0`); `recent: [Tx]` (`struct Tx: Identifiable { id, leading, title, subtitle, value: String; income: Bool }`, 5 штук); `incomes: [Tx]`; `balances: [Balance]` (`struct Balance { currency: String; total: Double; accounts: [Acc] }`, `struct Acc: Identifiable { id, title, bank, balance: String }`); `budgets: [Category]` (с `budget != nil`); `var empty: Bool { totals.allSatisfy { $0.expense == 0 } }`; `static let demo`.
  - Чистые функции: `nonisolated static func totals(_ r: MoneyReport, _ cats: [MoneyCategory]) -> [Total]` (бюджет валюты = сумма `budget_max` категорий `kind == "expense"` с `budget_currency == currency`, иначе `nil`); `nonisolated static func categories(_ r: MoneyReport, _ cats: [MoneyCategory]) -> [Category]`; `nonisolated static func todayLine(_ txs: [MoneyTransaction], today: String, yesterday: String) -> String?`; `nonisolated static func row(_ tx: MoneyTransaction, cats: [MoneyCategory], accounts: [MoneyAccount], today: String, yesterday: String) -> Tx` (leading: время, если сегодня, «вчера», иначе `Words.dayLabel`; title «Категория · Счет»; subtitle: merchant, если не пуст, иначе name; value «2 400 ₸», для дохода «+…»).

- [ ] **Шаг 1: тесты**

```swift
@MainActor struct MoneyTests {
    @Test func totalsPerCurrency() {   // Review Focus 2
        let r = try! Wire.decode(MoneyReport.self, from: fixtureReport)   // KZT expense 186400, USD expense 240
        let cats = try! Wire.decode([MoneyCategory].self, from: fixtureCategories)  // бюджеты только в KZT: 90000+20000+15000+80000, USD без бюджета
        let t = MoneyModel.totals(r, cats)
        #expect(t.map(\.currency) == ["KZT", "USD"])
        #expect(t[0].budget == 205_000)
        #expect(t[1].budget == nil)
    }
    @Test func categoriesSortedAndNamed() {
        let c = MoneyModel.categories(report, cats)
        #expect(c.first?.title == "Жилье")
        #expect(c.allSatisfy { $0.spent > 0 })
    }
    @Test func todayLine() {
        let line = MoneyModel.todayLine(txs, today: "2026-11-09", yesterday: "2026-11-08")
        #expect(line == "Сегодня 8 400 ₸ · вчера 12 900 ₸ и 24 $")
    }
    @Test func rowWords() {
        let row = MoneyModel.row(txToday, cats: cats, accounts: accounts, today: "2026-11-09", yesterday: "2026-11-08")
        #expect(row.leading == "13:20")
        #expect(row.title == "Кафе · Kaspi Gold")
        #expect(row.value == "2 400 ₸")
    }
}
```

- [ ] **Шаг 2: прогон, FAIL**
- [ ] **Шаг 3: `MoneyWire.swift`, `MoneyModel.swift`**

`reload()` параллельно: `GET money/reports/period?kind=month&date=<today>&tz`, `GET money/categories`, `GET money/accounts`, `GET money/reports/balances`, `GET money/transactions?from=<1-е число>&to=<today>&limit=200`. Доходы: транзакции `type == "income"` за месяц. Демо-снимок с числами `Sample` и строк «Последние» из `MoneyScreen`.

- [ ] **Шаг 4: `MoneyScreen` на модель**

Фигуры по `totals` (подпись «из 300 000 · ноябрь» при бюджете, иначе «ноябрь»; `progress` только при бюджете). Красный цвет суммы категории при `spent > budget`. Счета: `Ledger` по `balances` с подписью `Words.accounts(n)`. Чипы «Перевод», «Обмен», «Снять наличные» остаются текстом, как в дизайне (потока для них нет, отмечено в хендоффе). `AniLine` на вкладке бюджетов пока остается с текстом дизайна при `shell.demo`, иначе скрыта (задача 9 подключит реплики). `Shell.load` для `.money`, `Shell.refresh`.

- [ ] **Шаг 5: тесты PASS; снимки `money`**
- [ ] **Шаг 6: коммит** `git commit -m "Money from the API: totals per currency, categories, recent, incomes, balances, budgets"`

---

## Task 4. Тело из API

**Файлы:**
- Создать: `App/Data/FitnessWire.swift`, `App/Data/BodyModel.swift`
- Изменить: `App/Design/BodyMoney.swift` (`BodyScreen`), `App/Design/Shell.swift`
- Тест: `Tests/BodyTests.swift`

**Интерфейсы:**
- Производит:
  - `FitnessWire.swift`: `FitnessSummary { date: String; steps: Int; sleepDurationMinutes: Int?; restingBpm: Int? }`; `FitnessSleep { startAt, endAt: String; durationMinutes: Int; isNap: Bool; stages: [Stage]; struct Stage { stage: String; minutes: Int } }`; `FitnessBody { timestamp: String; weightKg: Double }`; `TapeMeasurement: Identifiable { id, date: String; waistCm, chestCm, hipsCm, neckCm, armCm, thighCm: Double? }`; `WorkoutRoutine: Identifiable { id, name: String; weekday: Int?; exerciseCount: Int }`; `WorkoutSessionSummary: Identifiable { id, name: String; routineId: String?; startedAt, finishedAt: String }`; `WorkoutReadiness { sleepMinutes, sleepMinutesAvg30d, restingBpm, restingBpmAvg30d: Int? }`.
  - `BodyModel`: `phase`, `week: Snapshot`, `reload() async`, `init(demo:)`, `static let stepsGoal = 8000`.
  - `BodyModel.Snapshot`: `sleepMinutes: Int?`, `deepMinutes: Int?`, `sleep7: [Double]` (часы, 7 дней, пропуски как 0), `weight: Double?`, `weightDelta7: Double?`, `weight7: [Double]`, `steps: Int?`, `steps7: [Double]`, `pulse: Int?`, `pulse7: [Double]`, `readiness: Readiness?`, `weekPlan: [Bool]` (Пн..Вс запланировано), `weekDone: [Bool]`, `todayRoutine: Routine?` (`struct Routine { id, name: String; exercises: String; minutes: Int? }`), `activeSessionId: String?`, `routines: [RoutineRow]` (`struct RoutineRow: Identifiable { id, day, name, note: String }`, note «сегодня, 18:30» / «был 4 нояб. · 52 мин»), `measures: [Measure]` (`struct Measure: Identifiable { id: String (ключ waist_cm…); title: String; value: String; note: String }` с датой и разницей к предыдущему замеру того же обхвата), `lastMeasureDate: String?`; `var bandEmpty: Bool { sleep7.allSatisfy { $0 == 0 } && steps7.allSatisfy { $0 == 0 } }`; `static let demo`.
  - `struct Readiness: Equatable { score: Int?; words: String; caption: String }` и `nonisolated static func readiness(_ r: WorkoutReadiness) -> Readiness`: сон 0–60 баллов `60 × min(1, sleep / (avg30 ?? 450))`, пульс 0–40 `avg == nil ? 40 : max(0, 40 − 4 × max(0, bpm − avg))`; `score` только когда есть и сон, и пульс; слова: ≥ 70 «можно по плану», 50–69 «полегче», < 50 «лучше отдых», без балла «мало данных»; caption «сон 7 ч 12 · пульс 58, обычный» (обычный при `bpm ≤ avg + 2`, иначе «выше обычного»).
  - `nonisolated static func weekdayIndex(_ date: Date) -> Int` (0 = Пн), `nonisolated static func measures(_ rows: [TapeMeasurement]) -> [Measure]`, `nonisolated static func weightDelta(_ rows: [FitnessBody], now: Date) -> Double?` (последний вес минус ближайший к семи дням назад).

- [ ] **Шаг 1: тесты**

```swift
@MainActor struct BodyTests {
    @Test func readinessScore() {
        let r = WorkoutReadiness(sleepMinutes: 432, sleepMinutesAvg30d: 450, restingBpm: 58, restingBpmAvg30d: 59)
        let x = BodyModel.readiness(r)
        #expect(x.score == 98)          // 60×432/450 = 57.6, плюс пульс 40, округление 98
        #expect(x.words == "можно по плану")
        #expect(x.caption == "сон 7 ч 12 · пульс 58, обычный")
    }
    @Test func readinessWithoutPulse() {
        let x = BodyModel.readiness(WorkoutReadiness(sleepMinutes: 300, sleepMinutesAvg30d: nil, restingBpm: nil, restingBpmAvg30d: nil))
        #expect(x.score == nil)
        #expect(x.words == "мало данных")
    }
    @Test func measuresWithDelta() {
        let m = BodyModel.measures(try! Wire.decode([TapeMeasurement].self, from: fixtureMeasures))  // талия 84.0 (28 окт) и 85.5 (12 окт)
        #expect(m.first?.title == "Талия")
        #expect(m.first?.value == "84,0 см")
        #expect(m.first?.note == "28 окт. · −1,5")
    }
    @Test func bandEmptyKeepsMeasures() {   // Review Focus 3
        var s = BodyModel.Snapshot.demo
        s.sleep7 = Array(repeating: 0, count: 7); s.steps7 = s.sleep7
        #expect(s.bandEmpty)
        #expect(!s.measures.isEmpty)
    }
    @Test func weekdayIndexMonday() {
        #expect(BodyModel.weekdayIndex(Day.moment("2026-11-09T12:00:00Z")!) == 0)
    }
}
```

- [ ] **Шаг 2: прогон, FAIL**
- [ ] **Шаг 3: `FitnessWire.swift`, `BodyModel.swift`**

`reload()` параллельно: `GET fitness/summary?from=<−6 дн>&to=<today>`, `GET fitness/sleep?from=<−1>&to=<today>` (последний не `is_nap`; глубокий сон из `stages` со `stage == "deep"`), `GET fitness/body?from=<−30>&to=<today>`, `GET fitness/measurements?limit=50`, `GET workout/routines`, `GET workout/sessions?limit=20`, `GET workout/sessions/active`, `GET workout/readiness`. Шаги сегодня из строки `summary` с датой `today`.

- [ ] **Шаг 4: `BodyScreen` на модель**

Сводка: hero `Words.duration(sleepMinutes)`, «глубокий …»; метрики `metric(...)` с реальными рядами; готовность без спарклайна (ряда истории нет: передается пустой массив, `Spark` ничего не рисует). Пустое состояние браслета: первый `EmptyBlock`, когда `bandEmpty`; второй, когда `measures.isEmpty`; оба независимы. «Неделя тренировок» по `weekPlan`/`weekDone`; карточка «Начать» по `todayRoutine`, при `activeSessionId` кнопка «Продолжить». Тренировки: карточка `routines`. Замеры: `measures`. `Shell.load` для `.body`.

- [ ] **Шаг 5: тесты PASS; снимки `body`, `body-ani`**
- [ ] **Шаг 6: коммит** `git commit -m "Body from the API: sleep, weight, steps, pulse, readiness, the week of workouts, tape measurements"`

---

## Task 5. Тренировка в моменте

**Файлы:**
- Создать: `App/Data/WorkoutModel.swift`; дополнить `App/Data/FitnessWire.swift`
- Изменить: `App/Design/Workout.swift`, `App/Design/Shell.swift`, `App/Design/BodyMoney.swift` (кнопки «Начать» и «Продолжить»), `App/Data/Link.swift` (`Effect`)
- Тест: `Tests/WorkoutTests.swift`

**Интерфейсы:**
- Производит:
  - Wire: `WorkoutSession: Identifiable { id, name, startedAt: String; finishedAt: String?; exercises: [Exercise]; struct Exercise: Identifiable { id, exerciseId, exerciseName: String; position: Int; targetSets, targetRepsMin, targetRepsMax, restSeconds: Int?; sets: [Set]; previousSets: [PreviousSet] } ; struct Set: Identifiable { id: String; position: Int; kind: String; weightKg: Double?; reps: Int? }; struct PreviousSet { position: Int; weightKg: Double?; reps: Int? } }`.
  - `WorkoutModel`: `session: WorkoutSession?`, `phase`, `restLeft: Int` (секунды, тикает `Task`), `restTotal: Int`, `start(routineId: String?) async throws`, `resume(sessionId: String) async`, `logNext(exercise: Exercise.ID)`, `log(exercise: Exercise.ID, weightKg: Double?, reps: Int?)`, `skipRest()`, `finish() async throws`, `init(demo:)`.
  - `WorkoutModel.View`-данные: `exercises: [Row]` (`struct Row: Identifiable { id: String; title, last: String; sets: [SetRow]; next: SetRow? }`, `struct SetRow: Identifiable { id: String; weightKg: Double?; reps: Int?; done: Bool }`), `current: Row.ID?`, `header: (name: String, note: String)` («18:34 · 23 мин»), `readiness: BodyModel.Readiness?`.
  - `nonisolated static func rows(_ s: WorkoutSession, effects: [Effect]) -> [Row]`: число строк `max(target_sets ?? previous_sets.count, sets.count)`; сделанные из `sets` (и из ожидающих `Effect.set` с тем же `session_exercise_id`, если их `id` нет в `sets`); незаделанные берут вес и повторы из `previous_sets[position]`, иначе из последнего сделанного, иначе `target_reps_min` без веса.
  - `nonisolated static func last(_ previous: [PreviousSet]) -> String`: «прошлый: 80 × 8, 80 × 8, 80 × 7»; одинаковые подряд схлопываются «70 × 10 × 3»; пусто → «первый раз».
  - `Effect.set(sessionExerciseId: String, setId: String, position: Int, weightKg: Double?, reps: Int?)`.
  - `Shell.training: WorkoutModel`; `Shell.startWorkout(routineId:)`, `Shell.resumeWorkout(id:)`, `Shell.finishWorkout()`; флаг `Shell.workout` как сейчас.

- [ ] **Шаг 1: тесты**

```swift
@MainActor struct WorkoutTests {
    @Test func lastWords() {
        #expect(WorkoutModel.last([p(80,8), p(80,8), p(80,7)]) == "прошлый: 80 × 8, 80 × 8, 80 × 7")
        #expect(WorkoutModel.last([p(70,10), p(70,10), p(70,10)]) == "прошлый: 70 × 10 × 3")
        #expect(WorkoutModel.last([]) == "первый раз")
    }
    @Test func rowsFillFromPrevious() {
        let rows = WorkoutModel.rows(sessionFixture, effects: [])   // присед: 2 сделанных, target_sets 4, previous 80×8 ×3
        #expect(rows[0].sets.count == 4)
        #expect(rows[0].sets[2].done == false)
        #expect(rows[0].sets[2].weightKg == 80)
        #expect(rows[0].next?.id == rows[0].sets[2].id)
    }
    @Test func pendingSetNotDuplicated() {   // Review Focus 4
        let e = Effect.set(sessionExerciseId: "ex1", setId: "set-3", position: 3, weightKg: 80, reps: 8)
        let rows = WorkoutModel.rows(sessionWithSet3, effects: [e])   // сервер уже вернул set-3
        #expect(rows[0].sets.filter(\.done).count == 3)
    }
    @Test func pendingSetShown() {
        let e = Effect.set(sessionExerciseId: "ex1", setId: "new", position: 3, weightKg: 80, reps: 8)
        let rows = WorkoutModel.rows(sessionFixture, effects: [e])
        #expect(rows[0].sets[2].done)
    }
}
```

- [ ] **Шаг 2: прогон, FAIL**
- [ ] **Шаг 3: `WorkoutModel.swift`**

`start`: прямой `LifeOS.shared.call("POST", "workout/sessions", body: {"routine_id"})`, ответ декодировать `Wire.decode(WorkoutSession.self)`; 409 `session_active` → `resume` через `GET workout/sessions/active`. `logNext`: `log` с весом и повторами строки `next`. `log`: `Write("PUT", "workout/sets/\(UUID().uuidString.lowercased())", json: ["session_exercise_id", "position", "kind": "work", "weight_kg", "reps"], effect: .set(...))`; `restTotal = exercise.restSeconds ?? 120`, `restLeft = restTotal`, таймер тикает раз в секунду до нуля. `finish`: прямой `PATCH workout/sessions/{id}` с `{"finish": true}`, затем `session = nil`. Без сети `start` и `finish` бросают `LifeOS.Failure.transport`; экран показывает текст «Нужна сеть, чтобы начать тренировку» в `EmptyBlock`. Демо-снимок повторяет `Sample.session` и отдых 74 из 120.

- [ ] **Шаг 4: `WorkoutScreen` на модель**

Подход «Сделал как прошлый · 80 × 8» → `model.logNext(exercise:)`. «Иначе» раскрывает под кнопкой строку с двумя степперами (вес ±2,5 кг, повторы ±1, шрифт `Typo.row`, высота 44) и кнопкой «Сделал» → `model.log(...)`. «Закончить» → `shell.finishWorkout()`, по успеху `shell.workout = false` и `fitness.reload()`. Заголовок и готовность из модели. `Shell.knob` в тренировке остается `.context("Подход")`; касание кнопки логирует следующий подход текущего упражнения (`training.logNext(current)`), вместо нынешнего `return`.

- [ ] **Шаг 5: тесты PASS; снимок `workout`**
- [ ] **Шаг 6: коммит** `git commit -m "Workout in the moment from the API: start or resume a session, sets by client ids through the outbox, rest timer, finish"`

---

## Task 6. «Сегодня»: неделя, меню разделов, почта

**Файлы:**
- Изменить: `App/Data/TodayModel.swift`, `App/Data/Wire.swift` (`TodayDigest`, новая `Me`), `App/Design/Today.swift`, `App/Design/Shell.swift` (`SectionsMenu`), `App/LifeOS.swift`
- Тест: `Tests/TodayTests.swift`

**Интерфейсы:**
- Производит:
  - `TodayDigest` дополняется: `tasks.today: [TaskRow]` (`{ id, title, status }`), `habits.left: [String]`, `goals: [Goal]?` (`{ id, title: String; progress: Double?; pace: String }`), `travel: Travel?` (`nextTrip: { name: String; daysTo: Int }?`).
  - `Me: Decodable { user: User; struct User { email: String } }`; `LifeOS.me() async throws -> Me` (декодирует без обертки `{data}`).
  - `TodayModel.Week: { kcalPerDay: Double?; kcalTarget: Int?; proteinPerDay: Double?; proteinTarget: Int?; spent: [Spend]; sleepAvgMinutes: Int?; habits: [Habit] }` и `private(set) var week: Week?`; `reload()` при `pill == 3` грузит `GET food/week?from=<Пн>&tz`, `GET money/reports/period?kind=week&date=<today>&tz`, `GET fitness/summary?from=<Пн>&to=<Вс>`, `GET habits/days?from=<Пн>&to=<Вс>&tz`.
  - `nonisolated static func week(_ f: FoodWeek?, _ m: MoneyReport?, _ s: [FitnessSummary]?, _ h: [HabitDays]?) -> Week`: среднее по дням с записями; привычки с `count` «N/7» (ежедневные) или `weekDone/perWeek`.
  - `TodayModel.Snapshot.sections: [Section]` (`struct Section: Identifiable { id: String; title, note: String; url: URL }`) из `TodayDigest`: Задачи «3 на сегодня, 1 просрочена» (`Words.plural(late, "просрочена", "просрочены", "просрочено")`, без просроченных только первая часть), Привычки «2 из 4 сегодня», Цели «<первая цель>: 64%», Поездки «Тбилиси через 18 дней», Заметки «Входящее: 5» (`tasks.inbox_count`). URL: `https://life-os.tarassov.me/<tasks|habits|goals|travel|notes>`.
  - `TodayModel.email: String?` из `LifeOS.me()`; в демо `michael@tarassov.me`.

- [ ] **Шаг 1: тесты**

```swift
@MainActor struct TodayTests {
    @Test func sectionsFromDigest() {
        let d = try! Wire.decode(TodayDigest.self, from: fixtureDigest)
        let s = TodayModel.sections(d)
        #expect(s.map(\.title) == ["Задачи", "Привычки", "Цели", "Поездки", "Заметки"])
        #expect(s[0].note == "3 на сегодня, 1 просрочена")
        #expect(s[3].note == "Тбилиси через 18 дней")
        #expect(s[4].url.path == "/notes")
    }
    @Test func sectionsWithoutModules() {
        let d = try! Wire.decode(TodayDigest.self, from: "{\"data\":{\"focus\":null,\"errors\":[]}}".data(using: .utf8)!)
        #expect(TodayModel.sections(d).map(\.title) == ["Задачи", "Привычки", "Цели", "Поездки", "Заметки"])
        #expect(TodayModel.sections(d)[0].note == "")
    }
    @Test func weekAverages() {
        let w = TodayModel.week(foodWeek, nil, summaries, nil)   // 3 дня с записями: 1800, 2200, 2000; сон 420 и 440
        #expect(w.kcalPerDay == 2000)
        #expect(w.sleepAvgMinutes == 430)
    }
}
```

- [ ] **Шаг 2: прогон, FAIL**
- [ ] **Шаг 3: реализовать**
- [ ] **Шаг 4: экран**

`TodayScreen` при `day == 3` рисует `Ledger` из `week` (подписи «ккал в день», «белок в день», «потрачено за неделю», «сна в среднем»), сетку привычек без касаний, без ленты и «Дальше». `SectionsMenu`: строки `d.sections` как `Button` с `openURL`, подпись Ани из `Words.aniState(d.sleepMinutes)` (вводится в задаче 9; до нее текст дизайна при `shell.demo`, иначе «Поговорить»), почта `model.email ?? ""`.

- [ ] **Шаг 5: тесты PASS; снимки `today*`, `menu`**
- [ ] **Шаг 6: коммит** `git commit -m "Today: the week pill, the sections menu from the digest, the signed-in email"`

---

## Task 7. Сканер штрихкода

**Файлы:**
- Создать: `App/Design/Scanner.swift`
- Изменить: `App/Data/FoodModel.swift`, `App/Design/Food.swift`, `project.yml` (`INFOPLIST_KEY_NSCameraUsageDescription: "Камера читает штрихкод с упаковки"`)
- Тест: `Tests/FoodTests.swift` (дополнить)

**Интерфейсы:**
- `Scanner: View` (`UIViewControllerRepresentable` над `VisionKit.DataScannerViewController`, символики `.ean13, .ean8, .upce`), `init(found: @escaping (String) -> Void)`; при `!DataScannerViewController.isSupported || !isAvailable` рисует `EmptyBlock(text: "Камера недоступна. Введи код: ...")` с `TextField` для кода.
- `FoodModel.addScanned(code: String) async -> String?`: `POST food/items/from-off` с `{"code"}` прямым вызовом, ответ `FoodItem`, затем `add(item)`; возвращает текст проблемы: 404 → «Штрихкод не найден в Open Food Facts», сеть → «Нет сети. Попробуй, когда появится».
- `nonisolated static func validCode(_ s: String) -> Bool` (`^[0-9]{1,20}$`).

- [ ] **Шаг 1: тест** `#expect(FoodModel.validCode("4870001234567"))`, `#expect(!FoodModel.validCode("48-70"))`
- [ ] **Шаг 2: прогон, FAIL**
- [ ] **Шаг 3: реализовать; строка «Сканер штрихкода» в `Food.swift` открывает `Scanner` в `.sheet`; проблема показывается `Text(problem).font(Typo.meta).foregroundStyle(Palette.alert)` под строкой**
- [ ] **Шаг 4: тесты PASS; сборка; снимок `food`**
- [ ] **Шаг 5: коммит** `git commit -m "Barcode scanner: a product from Open Food Facts into the diary"`

---

## Task 8. Разбор фразы и лист ввода

**Файлы:**
- Создать: `App/Data/Parse.swift`, `App/Data/ParseWire.swift`, `App/Data/SheetModel.swift`, `App/Dictation.swift`
- Изменить: `App/Design/InputSheet.swift`, `App/Design/Shell.swift`, `App/Data/Link.swift` (`Effect.measurement`), `project.yml` (`INFOPLIST_KEY_NSMicrophoneUsageDescription`, `INFOPLIST_KEY_NSSpeechRecognitionUsageDescription`)
- Тест: `Tests/ParseTests.swift`, `Tests/SheetTests.swift`

**Интерфейсы:**
- `ParseWire.swift`: `FoodParseJob { id, status: String; result: [FoodParseLine]?; error: String? }`, `FoodParseLine { name: String; grams, kcal, proteinG, fatG, carbsG: Double; itemId: String?; estimated: Bool }`; `MoneyParseJob` с `MoneyParseLine { type, date: String; time: String?; accountId: String?; amount: Double; merchant, name: String; categoryId: String?; confidence: Double }`; `TaskParseJob` с `TaskParseLine { title, area: String; effort: String?; due: String? }`; `Queued { id: String }`.
- `Parse.swift`:
  - `typealias Call = (_ method: String, _ path: String, _ query: [String: String], _ body: Data?) async throws -> Data`; `struct Parse { var call: Call = LifeOS.shared.call; var poll: Duration = .seconds(1); var deadline: Duration = .seconds(45) }`.
  - `func food(_ text: String, meal: String, date: String) async throws -> [FoodParseLine]`, `func money(_ text: String, date: String) async throws -> (id: String, lines: [MoneyParseLine])`, `func task(_ text: String, date: String) async throws -> (id: String, lines: [TaskParseLine])`: POST, затем GET каждые `poll` до `status` `done`/`failed` или `deadline`; `enum Failure: Error { case failed(String), timeout, busy }` (429 `too_many_parses` → `.busy`).
  - `struct Parsed { food: [FoodParseLine]; money: (id: String, lines: [MoneyParseLine])?; tasks: (id: String, lines: [TaskParseLine])?; problems: [String] }`; `func all(_ text: String, meal: String, date: String) async -> Parsed` (три запроса параллельно, ошибка одного не роняет другие).
  - Локальные разборы (`nonisolated static`): `set(_ text: String) -> (name: String, kg: Double, reps: Int)?` («присед 80 на 8», «присед 80 x 8», «присед 80×8»); `water(_ text: String) -> Int?` («стакан» 250, «2 стакана» 500, «литр» 1000, «пол-литра» 500, число ≥ 50 это мл, число < 50 это стаканы); `measure(_ text: String) -> [String: Double]?` («талия 84» → `["waist_cm": 84]`, «талия 84 грудь 102»; ключи waist/chest/hips/neck/arm/thigh по словам талия, грудь, бедра, шея, рука, бедро).
  - `Words.parseFailure(_ kind: Kind, text: String) -> (title: String, hint: String)`: для `.set` «Похоже на подходы, но нет упражнения и веса. Допиши «присед 80 на 8» или выбери тип выше.», остальные по образцу.
- `SheetModel` (`@MainActor @Observable`): `text`, `kind: Kind`, `mode: SheetMode` (добавить `.parsing`), `rows: [Proposal]` (`struct Proposal: Identifiable { id: String; tint: Color; title, sub, value: String; on: Bool; accountId: String?; categoryId: String?; grams: Double? }`), `problem: (title: String, hint: String)?`, `suggest: [Kind]`, `saved: (title: String, sub: String)?`, `canUndo: Bool`; `submit() async`, `save() async`, `undo() async`, `toggle(_ id:)`, `setAccount(_ id:, for:)`, `setGrams(_:, for:)`; `init(kind: Kind, mode: SheetMode, shell: Shell, parse: Parse = Parse())`.
  - `submit`: `.auto` → `parse.all`; `.food` → `parse.food`; `.spend` → `parse.money`; `.task` → `parse.task`; `.water`, `.set`, `.measure` локально. Нет ни одной строки или локальный разбор `nil` → `mode = .error` с `Words.parseFailure` и `suggest` (`[.set, .task]` плюс «Заметка» остается текстом, заметки на сайте через `tasks/parse` не идут).
  - `save`: еда → `POST food/entries/batch` прямым вызовом (ids для `undo` через `DELETE food/entries/{id}`), при `transport` → `Outbox` c `Effect.foodEntry` на строку и `canUndo = false`; деньги → `POST money/parse/{id}/accept` со строками (счет `accountId ?? первый неархивный счет вида card из shell.money`), затем `POST money/transactions/{id}/confirm` на каждую, `undo` через `DELETE money/transactions/{id}`; задачи → `POST tasks/parse/{id}/accept`, `undo` через `DELETE tasks/{id}`; вода → `shell.food.addWater(ml:)` (расширить `addWater(ml: Int = 250)`), `undo` → `add_ml` отрицательный; подход → `shell.training.log(...)` по упражнению, чье имя содержит слово из фразы (без регистра), иначе `problem` «В тренировке нет упражнения «…»»; без начатой тренировки `problem` «Нет начатой тренировки. Начни ее на вкладке Тело.»; замер → `POST fitness/measurements` прямо (ids для `DELETE fitness/measurements/{id}`), при `transport` → `Outbox` с `Effect.measurement(date: String, values: [String: Double])`.
  - `saved`: «Записано: \(Words.records(n))», подпись суммами по типам.
- `Dictation` (`@MainActor @Observable`): `listening: Bool`, `text: String`, `start() async throws`, `stop()`; `SFSpeechRecognizer(locale: ru_RU)`, `AVAudioEngine` вход; `Failure.denied`, `.unavailable`. Аудиосессия `.playAndRecord` с `.defaultToSpeaker`, чтобы не мешать `Voice`.
- Аргумент `-sheet parsed/error/saved` в `-demo` строит `SheetModel` с демо-строками дизайна (трата 2 400 ₸ и перекус ≈ 420 ккал).

- [ ] **Шаг 1: тесты локальных разборов и опроса**

```swift
struct ParseTests {
    @Test func setLine() {
        let s = Parse.set("присед 80 на 8")
        #expect(s?.name == "присед"); #expect(s?.kg == 80); #expect(s?.reps == 8)
        #expect(Parse.set("вчера 3 подхода по") == nil)
    }
    @Test func water() {
        #expect(Parse.water("стакан") == 250)
        #expect(Parse.water("2 стакана") == 500)
        #expect(Parse.water("300") == 300)
        #expect(Parse.water("литр") == 1000)
    }
    @Test func measure() {
        #expect(Parse.measure("талия 84") == ["waist_cm": 84])
        #expect(Parse.measure("талия 84 грудь 102") == ["waist_cm": 84, "chest_cm": 102])
        #expect(Parse.measure("привет") == nil)
    }
    @Test func pollsUntilDone() async throws {
        var n = 0
        let p = Parse(call: { m, path, _, _ in
            if m == "POST" { return queuedJSON }
            n += 1; return n < 3 ? runningJSON : doneFoodJSON
        }, poll: .milliseconds(1))
        let lines = try await p.food("кофе", meal: "snack", date: "2026-11-09")
        #expect(lines.count == 1); #expect(n == 3)
    }
    @Test func timesOut() async {   // Review Focus 5
        let p = Parse(call: { m, _, _, _ in m == "POST" ? queuedJSON : runningJSON }, poll: .milliseconds(1), deadline: .milliseconds(20))
        await #expect(throws: Parse.Failure.timeout) { try await p.food("кофе", meal: "snack", date: "2026-11-09") }
    }
    @Test func busy() async {
        let p = Parse(call: { _, _, _, _ in throw LifeOS.Failure.api(status: 429, code: "too_many_parses", message: "") })
        await #expect(throws: Parse.Failure.busy) { try await p.money("такси 1600", date: "2026-11-09") }
    }
}
```

- [ ] **Шаг 2: прогон, FAIL**
- [ ] **Шаг 3: `ParseWire.swift`, `Parse.swift`, `Dictation.swift`**
- [ ] **Шаг 4: тест `SheetModel` с подменой `Parse`**

```swift
@MainActor struct SheetTests {
    @Test func autoShowsBothKinds() async {
        let shell = Shell()   // -demo не нужен: parse подменен
        let m = SheetModel(kind: .auto, mode: .empty, shell: shell, parse: Parse(call: fakeFoodAndMoney, poll: .milliseconds(1)))
        m.text = "кофе с сырником 2400"
        await m.submit()
        #expect(m.mode == .parsed)
        #expect(m.rows.count == 2)
        #expect(m.rows.map(\.tint) == [Palette.money, Palette.food])
    }
    @Test func nothingParsedIsError() async {
        let m = SheetModel(kind: .set, mode: .empty, shell: Shell(), parse: Parse())
        m.text = "вчера 3 подхода по"
        await m.submit()
        #expect(m.mode == .error)
        #expect(m.problem?.title == "Не понял, что записать")
    }
}
```

- [ ] **Шаг 5: `SheetModel.swift`, `InputSheet.swift` на модель**

Разметка не меняется: `field`, `chips`, `hints`, `parsed`, `failure`, `saved` читают модель. `.parsing`: вместо `hints` три `Placeholder` строки. Микрофон → `Dictation`, текст в поле, `listening` включает `waveform`. Касание строки денег → `Menu` со счетами и категориями из `shell.money`; строки еды → степпер граммов ±10. «Записать обе» получает заголовок `rows.filter(\.on).count == 1 ? "Записать" : "Записать обе"` (три и больше: «Записать все»). «Отменить» виден при `canUndo`.

- [ ] **Шаг 6: тесты PASS; снимки `sheet-*`**
- [ ] **Шаг 7: коммит** `git commit -m "The input sheet parses for real: food, money and tasks on the server, sets, water and tape by hand, dictation"`

---

## Task 9. Реплики Ани: кнопка, строки в разделах, настроение

**Файлы:**
- Создать: `App/Data/AniCues.swift`
- Изменить: `App/Design/Shell.swift` (`aniWants`, `dismissCue`), `App/Design/Today.swift`, `App/Design/Food.swift`, `App/Design/BodyMoney.swift` (все `AniLine` и `mood` шапок), `App/Data/Day.swift` (`Words.aniState`), `App/Design/Parts.swift` (`AniMood.from`)
- Тест: `Tests/CuesTests.swift`

**Интерфейсы:**
- `struct Cue: Identifiable, Equatable { let id: String; let tab: Tab; let text: String; let action: String?; let kind: Kind? }`.
- `enum AniCues { nonisolated static func cues(today: TodayModel.Snapshot, food: FoodModel.Snapshot?, body: BodyModel.Snapshot?, money: MoneyModel.Snapshot?, now: Date) -> [Cue] }`, правила по порядку:
  1. `meeting-soon` (tab `.today`): ближайшая встреча из `today.next` c `kind == "встреча"` через 15–60 минут и обед не записан, час 11–15: «Через N минут созвон. Пообедаем до него?», действие «Обед», `.food`.
  2. `meal-missing` (`.food`): после 13:30 нет записей обеда «Обед еще не записан. Запишем?» («Обед», `.food`); после 20:00 ужин; после 10:30 завтрак.
  3. `sleep-short` (`.body`): `sleepMinutes < 360`: «Спал \(Words.duration). Сегодня полегче: без тяжелых подходов?», без действия.
  4. `measure-stale` (`.body`): `lastMeasureDate` старше 10 дней или нет: «Талию не мерили N дней. Сделаем сегодня?» / «Замеров еще нет. Сделаем первый?», действие «Замер», `.measure`.
  5. `budget-over` (`.money`): первая категория со `spent > budget`: ««Кафе» уже на 3 800 ₸ выше бюджета.», без действия.
- `AniMood.from(sleepMinutes: Int?) -> AniMood`: `nil` → `.fine`, ≥ 420 `.bright`, < 360 `.sleepy`, иначе `.fine`.
- `Words.aniState(_ sleepMinutes: Int?) -> String`: «Бодрая · спал 7 ч 12», «Сонная · спал 5 ч 40», «В порядке · спал 6 ч 30», без сна «В порядке».
- `Shell`: `forcedWants: Bool?` (аргумент `-wants`), `cues: [Cue]` (пересчет после каждого `reload`, без отклоненных сегодня), `aniWants: Bool` вычисляемый (`forcedWants ?? !cues.isEmpty`), `cue(for tab: Tab) -> Cue?`, `dismissCue()` (пишет `dismissed-<Day.string()>-<id>` в `UserDefaults`, первый cue). Свайп на `Knob` зовет `dismissCue()` вместо `aniWants = false`. Демо: cues с текстами дизайна для снимков.

- [ ] **Шаг 1: тесты**

```swift
@MainActor struct CuesTests {
    @Test func meetingSoonWithoutLunch() {
        var f = FoodModel.Snapshot.demo
        f.meals[1] = .init(id: "lunch", title: "Обед", time: nil, kcal: nil, items: nil)
        let c = AniCues.cues(today: .demo, food: f, body: .demo, money: .demo, now: at(14, 20))   // demo: созвон в 15:00
        #expect(c.first?.text == "Через 40 минут созвон. Пообедаем до него?")
        #expect(c.first?.kind == .food)
    }
    @Test func lunchLoggedNoMeetingCue() {
        let c = AniCues.cues(today: .demo, food: .demo, body: .demo, money: nil, now: at(14, 20))
        #expect(!c.contains { $0.id == "meeting-soon" })
    }
    @Test func quietMorning() {
        var t = TodayModel.Snapshot.demo; t.next = []; t.sleepMinutes = 450
        var b = BodyModel.Snapshot.demo; b.lastMeasureDate = Day.string(-2)
        var f = FoodModel.Snapshot.demo
        #expect(AniCues.cues(today: t, food: f, body: b, money: nil, now: at(9, 0)).isEmpty)
    }
    @Test func mood() {
        #expect(AniMood.from(sleepMinutes: 432) == .bright)
        #expect(AniMood.from(sleepMinutes: 340) == .sleepy)
        #expect(AniMood.from(sleepMinutes: nil) == .fine)
        #expect(Words.aniState(432) == "Бодрая · спал 7 ч 12")
    }
}
```

- [ ] **Шаг 2: прогон, FAIL**
- [ ] **Шаг 3: реализовать; все `AniLine` на экранах берут `shell.cue(for:)` (нет cue → строки нет); `Page(mood:)` получает `AniMood.from(sleepMinutes: shell.today.day.sleepMinutes)`**
- [ ] **Шаг 4: тесты PASS; снимки `today-ani`, `body-ani`, `food`, `menu`**
- [ ] **Шаг 5: коммит** `git commit -m "Ani's cues by rules on the client: the knob, the lines in the sections, her mood from sleep"`

---

## Task 10. Экран Ани на настоящем разговоре

**Файлы:**
- Изменить: `App/Design/AniScreen.swift`, `App/AniView.swift` (внешний `Chat`), `App/Chat.swift` (при необходимости `start()` без логина: сессия уже есть)
- Удалить: `App/ChatView.swift` (его `LoginView` заменен `SignIn`, пузырь заменен разметкой `AniScreen`)
- Тест: нет юнит-тестов (вью и сеть); проверка руками по шагу 3.

**Интерфейсы:**
- `AniView.init(chat: Chat? = nil, talks: Bool = true)`: внешний `Chat` используется для `Player(voice: chat.voice)`.
- `AniScreen`: `@State private var chat = Chat()`; `AniView(chat: chat, talks: false)`; карточка-реплика показывает `chat.turn?.reply`, пока хода нет, текст `shell.cue(for: shell.tab)?.text` или «Привет. Что записать?»; во время `chat.state == .waiting` точки `Thinking` (перенести из `ChatView`); предложения = `turn.actions` (pending → «Да» зовет `chat.confirm`, остальное словом `ActionRow.word`, перенести); если хода нет и есть cue с действием, строка предложения с кнопкой действия cue (`shell.open(kind)`); `chat.problem` под карточкой `Typo.meta` цветом `Palette.alert`; поле: отправка `chat.send(text)`, микрофон `Dictation`; пилюля состояния `Words.aniState(shell.today.day.sleepMinutes)`; `.task { await chat.start() }`.

- [ ] **Шаг 1: реализовать**
- [ ] **Шаг 2: сборка; снимок `ani` (в `-demo` без сети: карточка с текстом cue дизайна и двумя предложениями, как на d93d50f)**
- [ ] **Шаг 3: проверка на устройстве или в симуляторе с сетью: войти, написать «запиши кофе 300 ккал», дождаться ответа и голоса, подтвердить действие «Да», увидеть «готово»**
- [ ] **Шаг 4: коммит** `git commit -m "Ani's screen over the real talk: her reply, the actions she proposes, the field, her state from sleep"`

---

## Task 11. Убрать `Sample`, обновить документы, сверить снимки

**Файлы:**
- Удалить: `App/Design/Sample.swift`
- Изменить: `docs/design/handoff.md`, `README.md`, `tools/shots.sh`

- [ ] **Шаг 1: `grep -rn "Sample\." App` пуст; удалить файл; `xcodegen generate`; сборка**
- [ ] **Шаг 2: `tools/shots.sh light && tools/shots.sh dark`; сравнить с d93d50f**

```bash
git diff --stat d93d50f -- docs/design/shots
```

Ожидание: изменились только снимки, чей вид менялся осознанно (строка «Продукты» в Еде, недельная вкладка, если добавлена в `shots.sh`). Каждый такой снимок назван в сообщении коммита.

- [ ] **Шаг 3: `handoff.md`: раздел «Шаги 2–11 сделаны» (по строке на модель, решения из раздела «Решения» этого плана, что осталось на сервере: общий разбор, источник реплик, план питания); `README.md`: абзац «Screens» про `App/Data` и `App/Design`, упоминание `ChatView` заменить на `AniScreen`**
- [ ] **Шаг 4: полный прогон тестов PASS**
- [ ] **Шаг 5: коммит** `git commit -m "Design v3 on the API: Sample removed, handoff and README updated, shots re-taken"`

---

## Самопроверка плана

1. **Покрытие хендоффа.** Вход и сессия: сделано (b86b60e). Сегодня: b86b60e плюс задача 6. Еда: 2 и 7 (план питания скрыт, решение 3). Тело: 4. Тренировка: 5. Деньги: 3 (чек фото не включен: `POST money/parse/receipt` требует UI камеры и входящего, это отдельный план после 8). Лист ввода: 8. Ани: 9 и 10. Состояния: у каждой модели `phase`, `empty`, `offline` через `Shell.load`. Правила: вода из `food/water` отдельно от `habits` (хендофф пункт 4 «Сегодня» тикает привычку «Вода» через `habits/.../add`, а экран Еды пишет в `food/water`; это два разных счетчика на сайте, оба остаются).
2. **Пропущено намеренно:** чек фото; «Перевод», «Обмен», «Снять наличные» в Счетах; кнопка «все задачи» (открывает `/tasks` в Safari, добавить в задаче 6 вместе с меню); недельный вид на снимках (нет эталона).
3. **Типы.** `Shell.food/money/fitness/training/today`; `Effect`: `.habitCheck`, `.habitAdd` (есть), `.water`, `.foodEntry`, `.set`, `.measurement`; `Parse` как структура с инъекцией `call`; `SheetModel` берет `Shell`.
4. **Пропорция.** Код в плане только там, где решение не выводится из спецификации: формула готовности, правила cues, сборка строк, тесты.
