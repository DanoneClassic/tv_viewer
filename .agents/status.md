# TV Cast — orchestrator status

> Живой снимок состояния для новой сессии `@tv-cast-orchestrator`. Обновляется оркестратором после каждого мержа. Формат см. `.agents/runbook.md`.

## Среда (облако Linux)
- Mac-задачи (Swift, Muter) здесь невозможны: T0.8, T1.2, T1.3, T2.2, T2.3, T3.1 — «только на Mac», не трогать.
- JDK 17 не предустановлен: `apt-get install -y openjdk-17-jdk-headless`, затем `export JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64`. pytest: `pip install pytest`.
- Android SDK нет → только JVM-модули: `cd tv && ./gradlew :domain:test :protocol:test :transport:test`. Maven Central иногда отвечает 429 — подождать 15–20 с и повторить.
- Gate-команды: `python3 -m tools.archlint --config tools/archlint/layers.toml --root .`; `python3 -m tools.crap kotlin --jacoco-glob 'tv/*/build/reports/jacoco/test/jacocoTestReport.xml' --out reports/crap/tv --changed-since origin/main`; `./gradlew :<m>:pitest`.
- Хук guard-main смотрит на ветку каталога сессии и распознаёт только `git checkout -b X` (не `checkout -q -b`). Merge в main делать отдельной командой (например, во временном `git worktree`, отдельно от рабочей ветки сессии).
- Push в main и в feature/* разрешён. Удаление веток на origin прокси запрещает (403) — удаляет пользователь.
- Коммиты: одна короткая строка `type(scope): Name`, без тела и трейлеров. Merge: `git merge --no-ff … -m "merge: Tx.y …"`, только после VERDICT: APPROVE и зелёных тестов на main.
- Модели: S→haiku, M→sonnet, L→opus; quality-gate на sonnet, для L — opus.

## Состояние main
Смержены: T0.2–T0.6, T0.9 (CRAP changed-детекция), T1.1, T1.4, T1.5, T1.6, T1.7, T2.1, T2.4, T2.5, T3.2, ADR-005.
На main: `:domain` 226, `:protocol` 208, `:transport` 166 тестов, 0 skipped; PIT `:protocol` 395/398, `:domain` 177/183 (96.7 %), `:transport` ~207/276 (≈75 %, колеблется на 1–2 TIMED_OUT-мутанта); arch 0 нарушений; pytest 133.

## Последние два мержа (эта сессия)
- **T3.2** (tv `:transport` `TcpControlServer`/`ControlConnection`, tier L) — прошла три раунда quality-gate, все блокеры закрыты (delayedExecutor → writer-поток с дедлайном, animal-sniffer API 28 на `:domain`/`:protocol`/`:transport`, backpressure- и timeout-тесты, KDoc про единственный поток отправителя и про close() не с главного потока, accept продолжает работать после сбоя создания соединения). Смержена `--no-ff`.
- **T2.5** (tv domain follow-ups из гейта T3.2, tier L) — вынесла решения из transport в domain: `ReceiverIdentity` в `Effect.SendHelloAck`, `ProtocolErrorReceived`, обработка неизвестных типов по §2.2 (protocol error в рукопожатии, no-op + heartbeat-активность после), `StreamReconfigureReceived`, `Effect.SendStreamStarted(mediaPort)`, события отказа адаптеров (`MediaStartFailed`/`MediaStopFailed`/`TrustStoreFailed`), единственная константа `PROTOCOL_VERSION`. `TcpControlServer`/`ControlWireMapping` теперь только маппинг. Два раунда quality-gate: первый — CHANGES_REQUESTED (не хватало Gherkin-сценариев и одного transport-теста на отказ адаптера при подключённом пире), второй — APPROVE (только test/spec-коммиты, production-код не менялся). Смержена `--no-ff`.

Мелкие незакрытые заметки ревьюера по T2.5 (не блокеры, можно доделать отдельной мелкой задачей): нет отдельного Cucumber-сценария «unknown type in connected» (есть только для streaming); шаги для BYE-эффектов в `ReceiverSessionSteps.kt` проверяют `contains`, а не `containsExactly`; в `reports/mutation/equivalent.md` неточная формулировка про то, какие категории мутантов «зафиксированы».

## Дальше
- **T3.3** (`NsdAdvertiser`, `PrefsTrustStore`, экраны Idle/Pairing) — нужен Android SDK (commandlinetools + platform 35 с dl.google.com) либо Mac.
- **T3.1, T3.4, T3.5** и **CP-A** требуют Mac (T3.1 — Mac-only задача, эмулятор для CP-A — тоже Mac).
- Принятые решения по протоколу: `RECEIVER_REPORT.lateFrames` = опоздавшие + устаревшие кадры (внести в `protocol.md` в T4.5); вызывающий код использует `DecodabilityGate.admit` (сначала потери, потом кадр).
- В этой облачной сессии (без Mac/Android SDK) следующая доступная работа — задачи, ограниченные JVM-модулями `tv/domain`, `tv/protocol`, `tv/transport` и `tools/` (Python). На момент этой записи все такие задачи из `docs/plan.md` смержены; следующий шаг по плану (T3.3) уже требует Android SDK.

## Пользователю удалить на GitHub
Смержены и годятся к удалению (прокси сессии удалять ветки не даёт): `docs/commit-style`, `feature/T1.4-…`, `feature/T1.5-…`, `feature/T1.6-…`, `feature/T0.9-…`, `feature/T3.2-tv-tcp-control-server`, `feature/T2.5-tv-domain-followups`.
