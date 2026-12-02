# TV Cast — orchestrator status

> Снимок специфики сессии для `@tv-cast-orchestrator`. Список смерженных задач здесь не ведётся: `make next` / `docs/tasks.yaml` выводят его из коммитов `merge: Tx.y`.

## Текущая точка
- Тег `cp-A` (CP-A пройден вручную на эмуляторе). В свежем клоне: `git fetch origin tag cp-A`, иначе `make next` выдаёт CP-A.
- Смержены все задачи плана, кроме T7.2 (шифрование: ждёт решения пользователя (а) X25519+PIN или (б) PAKE). Чекпойнты CP-B, CP-C, CP-D ждут Mac+эмулятор (в облаке нет KVM). Весь Mac-код после T4 не компилировался: `.agents/mac-check-M4.md`. Mac-код T4.1–T4.3 не компилировался: чек-лист в `.agents/mac-check-M4.md`. В облаке теперь есть Android SDK (/opt/android-sdk) и Swift 6.1.2 для Linux (/opt/swift), ставятся в начале сессии; Gradle через init-script с зеркалом Google Maven Central.

## Облачная среда (Linux)
- Нет Mac и Android SDK. Невозможно: все Swift-задачи (T4.1, T4.2, T4.3, T4.5-Mac, Muter), Android-модули (:platform :presentation :app), эмулятор, чекпойнты CP-B+.
- Возможно: JVM-модули tv/domain, tv/protocol, tv/transport, tv/receiver-cli и Python в tools/.
- Setup: `apt-get install -y openjdk-17-jdk-headless`; `export JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64`; `pip install pytest`. Maven Central 429 -> подождать 15-20 с и повторить.
- Тесты tools: `python3 -m pytest tools -q -k "not real_run"` (полный `make test-tools` не запускать).

## Git и хуки
- Хук guard-main блокирует коммиты, пока cwd сессии на main. Коммитящие субагенты работают в worktree-изоляции, `git checkout -b feature/<id>-<slug>` отдельной командой. Хук не обходить.
- Worktree клонируются из origin: `git push origin main` после каждого мержа. Удаление веток на origin даёт 403 (удаляет пользователь).
- Коммит: одна короткая строка `type(scope): Name`, без тела и трейлеров. Merge `--no-ff -m "merge: Tx.y name"` только после quality-gate VERDICT: APPROVE и зелёных тестов на main.

## Модели
- S haiku, M sonnet, L opus; gate на sonnet (opus для L). Интеграционные задачи tools даже tier S -> sonnet, с реальными снятыми фикстурами.

## ПРАВИЛО ПОЛЬЗОВАТЕЛЯ: мутации
- НЕ запускать mutation testing (PIT/Muter/ручные кампании) до самого конца разработки.
- `make merge-task` сейчас отклоняет любую ветку (секция mutation в tools.gate падает: "no mutation score table"; баг Muter 16 на NWControlChannel.send на Mac, Muter на Linux нет) -> мержить вручную; починка отложена до конца вместе с возвращением мутаций.

## Ждёт Mac
T4.1, T4.2, T4.3, T4.5, MediaCodecVideoSink + реальный display-mode для TXT `res` (сейчас 1920x1080 захардкожено в ReceiverRuntime; нужен Android SDK), CP-B, починка Muter-baseline на NWControlChannel (ветка fix/mutation-baseline-nwcontrolchannel есть только в локальном репо пользователя), `interop` в `make gate`, стабильная подпись приложения (Keychain спрашивает при каждом connect для ad-hoc сборок), оверлей-анимация Connected на TV (T6.2), сессия игнорирует `trustStoreFailed` (токен молча не сохраняется), Mac logging adapter, Mac-сторона vector-теста discovery_txt.

## Открытые решения (по умолчанию приняты, если пользователь не возразит)
- AIMD: стартовый битрейт = максимум профиля (lowLatency сразу 12 Мбит/с).
- Mac connect timeout 5 с.
- Нет domain-порта для ControlChannel (риск интеграции T3.5).
- У отправителя нет своего 120 с лимита на ввод PIN (считает TV и шлёт BYE).

## Пользователю удалить на GitHub
Смержены и годятся к удалению (прокси сессии удалять ветки не даёт): `docs/commit-style`, `feature/T1.4-…`, `feature/T1.5-…`, `feature/T1.6-…`, `feature/T0.9-…`, `feature/T3.2-tv-tcp-control-server`, `feature/T2.5-tv-domain-followups`.
