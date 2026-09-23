# TV Cast — Runbook (Multisession Workflow)

> Этот документ описывает, как работать с проектом TV Cast через Bionic skills, не засоряя контекст одной сессии.

## Идея
Один длинный чат = засоренный контекст = ошибки.  
Вместо этого:
- **Оркестратор** (1 сессия) — планирует, решает, делегирует.
- **Агенты** (новые сессии) — пишут код, тесты, спеки, проверяют quality gate.
- Каждая сессия имеет ровно 1 skill и 1 задачу.

## Карта skills

| Skill | Когда использовать |
|---|---|
| `@tv-cast-orchestrator` | Главная сессия. Планирование, выбор задачи, мерж, архитектурные решения. |
| `@tv-cast-mac-engineer` | Любая задача под `mac/` — код, тесты, рефакторинг. |
| `@tv-cast-tv-engineer` | Любая задача под `tv/` — код, тесты, рефакторинг. |
| `@tv-cast-tools-engineer` | Инструменты Python, Makefile, скрипты эмулятора, упаковка. |
| `@tv-cast-spec-writer` | Написание Gherkin-спек и golden vectors перед реализацией. |
| `@tv-cast-quality-gate` | Ревью ветки перед мержем (TDD, архитектура, CRAP, mutation). |
| `@tv-cast-emulator-tester` | Проверка checkpoint'ов на эмуляторе (CP-A … CP-D). |
| `@tdd-cycle` | Подсказки по строгому TDD (red-green-refactor). |
| `@clean-architecture` | Проверка слоев и направления зависимостей. |
| `@crap-reduction` | Работа с CRAP-оценкой и цикломатической сложностью. |
| `@mutation-hardening` | Улучшение mutation score, убийство выживших мутантов. |
| `@git-workflow` | Правила веток, conventional commits, merge. |
| `@gherkin-specs` | Правила написания Gherkin и векторов. |
| `@emulator-checkpoint` | Чек-лист прогона checkpoint'а на эмуляторе. |

## Типичный цикл работы

### 1. Запуск оркестратора
Открой **новую сессию** (Cmd+N / Ctrl+N) и напиши:
```
@tv-cast-orchestrator
```

Скажи, например:
> "Начни milestone M1" или "Что следующая готовая задача?"

Оркестратор прочитает `docs/plan.md` и ответит примерно так:
> Готовы к работе T1.2 (mac), T1.3 (mac), T1.4 (tv), T1.5 (tv), T1.6 (tv).  
> Deps T1.1 уже в main. Можно запускать параллельно.

### 2. Делегирование задачи
Оркестратор даст **готовый промпт**:
> Открой новую сессию, напиши `@tv-cast-mac-engineer`, и вставь:
> ```
> Task T1.2 — CastProtocol: MediaPacketHeader encode/decode, ControlFrameCodec, ControlMessage JSON.
> Branch: feature/T1.2-protocol-codecs
> Read specs/vectors/media_header.json and specs/vectors/control_frames.json.
> ```

Ты открываешь **новую сессию**, триггеришь skill, вставляешь задачу. Агент работает самостоятельно.

### 3. Quality gate
Когда агент отрапортует "готово", открой **ещё одну новую сессию**:
```
@tv-cast-quality-gate
Branch: feature/T1.2-protocol-codecs
```

Гейт прогонит checklist и даст вердикт:
- `VERDICT: APPROVE` → можно мержить
- `VERDICT: CHANGES_REQUESTED` → возвращаешь ветку агенту на доработку

### 4. Мерж
Возвращаешься в **сессию оркестратора** и говоришь:
> "Ветка feature/T1.2-protocol-codecs APPROVE, сделай мерж"

Оркестратор выполняет `git merge --no-ff` (если `make gate` зеленый) и удаляет ветку.

### 5. Checkpoint
Когда весь milestone завершен, оркестратор скажет:
> Открой сессию `@tv-cast-emulator-tester` и прогони CP-A.

Тестер запишет `reports/checkpoints/cp-A/REPORT.md`.

## Правила, чтобы не засорять контекст
- **1 сессия = 1 skill = 1 задача.** Не мешай оркестратора и кодера в одном чате.
- **Не копируй CLAUDE.md вручную.** Skills уже содержат нужный контекст.
- **Оркестратор не пишет код.** Если оркестратор предлагает "давай я сам поправлю" — останови его и открой агентскую сессию.
- **Модель:** оркестратору не нужна дорогая модель — `sonnet` достаточно. Агенты тоже `sonnet`, сложные задачи (tier L) — `opus`.

## Эскалация
Если агент застрял или не проходит gate дважды:
1. Сохрани failure notes.
2. Скажи оркестратору: "Escalate T1.2 — два фейла".
3. Оркестратор переназначит задачу на tier L (`opus`) с теми же notes.
