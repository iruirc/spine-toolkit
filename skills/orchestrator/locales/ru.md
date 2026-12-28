# orchestrator — ru

## error_no_task_id
Укажи номер задачи, например `запусти 026` / `/spine-toolkit:task-run 026`.

## error_task_not_found
Задача `{task_id}` не найдена в `{tasks}`. Проверь номер и проект; чтобы создать новую задачу, запусти `/task-new <описание>`.

## error_task_ambiguous
Под `{task_id}` подходит больше одной задачи:
{matches}
Назови её полным именем папки или путём.

## dispatch_task_not_typed
Последняя набранная тобой задача — {typed}, а не {task_id}. Агент workflow слышит только набранный текст и откажется. Чтобы запустить {task_id}, набери: `{command}`

## dispatch_task_not_named
В твоих сообщениях не было задачи, а агент workflow слышит только набранный текст. Чтобы запустить {task_id}, набери: `{command}`

## dispatch_depends_unmet
{task_id} ждёт задачи, которые ещё не закрыты:
{deps}
«Да» запустит её всё равно.

## dispatch_depends_unmet_stop
{task_id} ждёт задачи, которые ещё не закрыты:
{deps}
В режиме auto я её не запускаю. Чтобы запустить всё равно, с вопросом перед стартом, набери: `{command}`

## depends_line_open
- {ref} — {status}; запустить: `{command}`

## depends_line_closed
- {ref} — {status}: зависимость так и не выполнена

## depends_line_missing
- {ref} — такой задачи нет, проверь `[DEPENDS]`

## error_task_outside_tasks
`{path}` — не задача внутри `{tasks}`. Открой задачу через корень задач этого проекта.

## error_no_project_config
В проекте нет `SPINE.md` — ничто не говорит, какая платформа его обслуживает, а без платформы некому диспетчеризовать стадии. Запусти `/setup`, чтобы подключить toolkit к этому проекту (он же мигрирует конфиг, оставшийся от прежней версии toolkit), либо точку инициализации платформенного плагина, если самого проекта ещё нет. Затем запусти задачу снова.

## error_no_platform_manifest
Манифест платформы не найден. В конфиге проекта указана платформа «{plugin}», но её скилл-манифест не загрузился. Установи платформенный плагин или поправь ## Platform в конфиге.

## error_core_older_than_platform
`{platform}` {platform_version} требует spine-toolkit `{requires}`, а сессия работает на {core}. Перезапусти сессию.

## fallback_profile_question
Какой профиль? (1) FEATURE (2) BUG (3) REFACTOR (4) TEST (5) REVIEW (6) EPIC (7) RESEARCH

## confirm_dispatch
Профиль: `{profile}`, режим: `{mode}`, стек: `{stack}`, старт: `{start_stage}`. Верно?

## error_research_required
Стадия `{stage}` требует `Research.md`. Запусти Research или используй `--skip-research`.

## error_redo_no_artifact
Нечего переделывать — артефакта `{stage}` нет. Используй `run --from {from}`.

## restart_confirm
Перезапустить {task_id} со стадии {stage}? Эти документы переедут в _archive/: {documents}.

## restart_confirm_none
Перезапустить {task_id} со стадии {stage}? Все документы останутся в папке задачи.

## error_restart_no_plan
Нельзя перезапустить со стадии `{stage}` — у задачи нет `Plan.md`. Начни с Plan: `run --from Plan`.

## info_restart_archived
Перед перезапуском в архив ушли:
{paths}

## restart_phases_note
Фаз плана, которые снова станут невыполненными и пройдут ещё раз поверх нынешнего кода: {phases}. Код и его коммиты останутся.

## restart_rounds_note
Фаз доработки `R<n>`, которые уйдут из плана: {rounds}. Это исправления после Review или работа, добавленная после ручной проверки. Их код останется, а новый Review может снова поднять находку, которую раньше решено было не исправлять.

## restart_skipped_note
Пропущенных фаз плана, которые так и останутся пропущенными и не запустятся: {skipped}. Если нужна такая фаза, попроси переделать её по номеру.

## restart_findings_left_note
После раунда R{n} остались находки, которые ждут твоего решения. Этот запуск заменит `Review.md`, поэтому они будут записаны как оставленные тобой, без исправления:
{findings}

## restart_epic_note
Законченные шаги заново не пройдут: перезапусти каждый отдельно, по его номеру.

## redo_stage_confirm
Переделать {stage} задачи {task_id}? Фаз плана, которые пройдут ещё раз поверх нынешнего кода: {phases}. Код, его коммиты и фазы `R<n>` останутся.

## redo_phase_confirm
Переделать фазу {phase} задачи {task_id}? Невыполненной снова станет только она. Код и его коммиты останутся.

## redo_epic_confirm
Переделать {stage} эпика {task_id}? Его план, код и коммиты останутся.

## stage_done_prompt
`{stage}` готова. Перейти к следующей?

## stage_done_prompt_with_questions
`{stage}` готова, но в артефакте остались открытые вопросы:

{questions}

Что делаем?

## stage_done_prompt_unparsed_questions
`{stage}` готова, но в артефакте есть похожее на открытые вопросы, которые гейт не смог прочитать:

{warnings}

Если продолжить, они уйдут дальше нерешёнными. Чтобы задать их здесь, перенеси их прямо под заголовок, который начинается с `Open Questions`: по пункту списка `- Q1. …` на вопрос, без подзаголовков.

Что делаем?

## stage_done_unparsed_note
Часть вопросов гейт прочитать не смог:

{warnings}

## stage_done_option_continue
Перейти к следующей стадии

## stage_done_option_resolve
Ответить на вопросы сейчас

## stage_done_option_edit
Править артефакт вручную

## stage_done_option_stop
Остановить прогон

## stage_done_dialog_question
Вопрос {n}/{total} — `{section}`: {text}

## stage_done_dialog_accept
Принять рекомендацию

## stage_done_dialog_defer
Отложить (DEFERRED)

## stage_done_dialog_skip
Пропустить (вернуться позже)

## stage_done_dialog_option
Вариант {n}

## stage_done_dialog_skip_word
пропустить

## stage_done_dialog_cancel_word
отмена

## stage_done_dialog_hidden_hint
Чтобы пропустить вопрос или прервать диалог, напиши «{skip_word}» или «{cancel_word}» в «Другое».

## stage_done_dialog_free_text_hint
Ответов кнопками нет — ответь своими словами в «Другое».

## stage_done_dialog_many_options_hint
Вариантов больше трёх, кнопками их не показать — назови выбранный в «Другое».

## stage_done_options_note
У этих вопросов нет вариантов, нет ровно одного рекомендованного или предложение записано в строке вопроса — по правилу 5 варианты пишут вложенными пунктами, а рекомендованный помечают (recommended):

{option_warnings}

## auq_stage_recovery_question
Стадия `{invalid_stage}` не входит в профиль `{profile}`. Допустимы: {profile_stages_list}. Выбери одну:

## auq_stage_override_question
Выбери другую стартовую стадию для профиля `{profile}`:

## auq_stage_recovery_recommended_suffix
(Рекомендуется)

## auq_confirm_dispatch_pick_stage
Поправить стартовую стадию

## error_stage_not_in_profile
`{invalid_stage}` — недопустимая стадия профиля `{profile}`. Допустимы: {profile_stages_list}.

## confirm_dispatch_yes
Да

## confirm_dispatch_cancel
Отмена

## confirm_step_dispatch
Шаг `{step_id}` эпика `{epic_id}`: профиль `{profile}`, стек `{stack}`, старт `{start_stage}`. Запустить сейчас?

## confirm_step_dispatch_run
Запустить

## confirm_step_dispatch_later
Не сейчас: шаг и эпик ждут

## confirm_step_dispatch_skip
Закрыть без прогона (SKIPPED)

## info_step_postponed
Шаг `{step_id}` отложен — он и следующие шаги эпика `{epic_id}` ждут, их статус не меняется. Продолжить: `продолжи {epic_id}`.

## scale_lite_suggest
Похоже на маленькую задачу: {reason}. Её можно вести на `lite` — артефакты короче, проверки те же. Размер всё равно можно позже поднять до `full`.

## scale_lite_suggest_option
Да, запустить на lite

## auq_axis_ui_question
Какой UI-фреймворк использует эта задача?

## auq_axis_async_question
Какой async-подход использует эта задача?

## auq_axis_di_question
Какой подход Dependency Injection использует эта задача?

## auq_axis_architecture_question
Какую архитектуру использует эта задача?

## auq_axis_baseline_question
Какой baseline платформы у этой задачи?

## auq_axis_tests_question
Какой тестовый фреймворк использует эта задача?

## auq_axis_generic_question
Какое значение оси `{axis}` использует эта задача?

## auq_research_agent_question
Какой агент должен выполнить стадию Research?

## auq_research_agent_architect
Architect — feasibility, сравнительный анализ, исследование домена

## auq_research_agent_diagnostics
Diagnostics — аудит, инвентарь, поиск паттерна

## auq_research_agent_security
Security — OWASP, уязвимость, certificate pinning

## research_agent_diagnostics_keywords
audit; inventory; grep all; аудит; найди все

## research_agent_security_keywords
security; OWASP; vulnerability; certificate pinning; безопасность

## research_experiment_announce
Опыт: агент Research может менять код на ветке `{branch}`, собирать его и запускать приложение. Ветка не вливается.

## stage_error_prompt
Стадия {stage} вернула ошибку: {reason}. Диапазон останавливается здесь — следующая стадия строила бы работу на незавершённой.

## stage_error_option_retry
Повторить {stage}

## stage_error_option_stop
Остановиться и вернуть управление

## open_header
{profile} {task} · {start} → {end} · Progress: {progress} · {method}

## open_method_a
Method A

## open_method_b
Method B ({skill}): {why}

## open_stages
Стадии:

## open_workflows
Ход — во вьюхе /workflows: каждый диспатч там отдельная строка {workflow}, новые сверху.

## open_run_setting
Только на этот прогон: {field} {from} → {to}

## open_run_setting_kept
Только на этот прогон: {field} {to}, как и было

## open_directive
Уточнение владельца, дословно уходит стадии {stage}: {directive}

## open_directive_all
Уточнение владельца, дословно уходит каждой стадии: {directive}

## open_decision
Решение владельца по находкам {ids}, дословно: {text}

## open_gate
Гейт владельца, дословно — спрошу перед стадией, которая это делает: {gate}

## warn_directive_stage_unknown
Внимание: стадии {stage} в этом запуске нет, поэтому уточнение выше не дойдёт ни до одной стадии. Чтобы оно дошло, напиши его снова и назови стадию из списка выше.

## open_live_a
Панель токенов: запусти `bash "{script}" --session {session}` в соседней панели терминала.

## open_live_b
Каждый вызов агента хост рисует сам; панель токенов добавляет цифры, которых он не показывает.

## open_settings
Настройки:

## open_settings_rest
ещё {n} по умолчанию.

## open_core_lag
ядро {core} (установлено {installed}) · {platform} {platform_version} — перезапусти сессию, чтобы подхватить обновление

## open_core_incompatible
ядро {core} · {platform} {platform_version} требует spine-toolkit {requires} — перезапусти сессию

## progress_stage_metrics
{tuning} · {out} out · {ctx} ctx · {cacheWrite} cache-w · {cacheRead} cache-r · {tools} tools · {elapsed}

## progress_run_totals
{agents} агентов · {out} out · {elapsed}

## progress_run_volume
{total} итого · {cacheRead} cache-read · {cacheWrite} cache-write · {in} in

## dispatch_blocked_prompt
Тул Workflow доступен, и у профиля {profile} есть workflow-скрипт, но запуску мешает {reason}. Method B прогонит те же стадии через скилл.

## dispatch_blocked_option_a
Запустить через workflow (Method A)

## dispatch_blocked_option_b
Запустить через скилл (Method B)

## deviation_role_absent
Роль `{role}` на этой платформе не закрыта ни одним агентом, поэтому стадия {stage} выполняется здесь, в основном контексте.

## routing_project_init
Создание проекта с нуля — дело платформенного плагина: запусти его точку инициализации (агент, которым платформа закрывает роль `init`, обычно за собственной слэш-командой). Оркестратор ведёт задачи в корне задач, а не бутстрап.

## scale_escalated
Размер повышен до `full` на стадии {stage}: {reason}. В `Task.md` записано `[SCALE] = [full]`; оставшиеся стадии идут на полной глубине.

## task_doc_anchor_missing
`{step}`: якорь `{anchor}` в `Task.md` отсутствует, пуст или стоит голый прочерк. Возвращаю архитектору: заполнить якорь или написать `— <причина>`, если он неприменим.

## warn_budget_unrecognised
`{line}` в `[BUDGETS]` файла `Task.md` или конфига проекта не называет ключ, который знает резолвер, или значение не целое положительное число, поэтому решает следующий источник ниже. Ключ один: `words-per-sentence`, считается в словах.

## warn_budget_retired
`{line}`: потолки строк больше не читаются, запись ничего не меняет, её можно удалить.

## lang_mismatch
`{artifact}` → `{section}`: проза не на языке проекта (`{lang}`). Возвращаю файл автору: переписать эту прозу на `{lang}`, структуру не трогать.

## lang_mismatch_persists
`{artifact}` → `{section}` после одного переписывания всё ещё не на языке проекта. Оставляю как есть, прогон продолжается.

## lang_mismatch_unowned
`{artifact}` → `{section}`: проза не на языке проекта (`{lang}`). Этот файл не пишет ни одна роль этого прогона, поэтому он не возвращается на переписывание и остаётся как есть.

## lang_readers_disagree
Проверка языка мерила прозу по `{measured}`, а этот прогон пишет на `{lang}`: два прочтения `[LANG]` расходятся, поэтому ни один файл не возвращается на переписывание.

## walkthrough_lint_finding
{line}. Возвращаю `Walkthrough.md` автору на исправление.

## walkthrough_lint_style
{line}. Находка стиля: попадает в отчёт, а `Walkthrough.md` за неё не возвращается — автор её уже получал один раз.

## walkthrough_lint_persists
{line} — осталось и после одного прохода. Оставляю `Walkthrough.md` как есть, прогон продолжается.

## leftover_process
Стадия оставила работающий процесс: `{cmd}` (pid {pid}, {age}, родитель {parent}).

## leftover_tree
Стадия оставила `{path}` в `{root}` ({change}), и её отчёт этого не объясняет.

## leftovers_prompt
Что сделать с тем, что оставила стадия?

## leftovers_prompt_several
Можно выбрать несколько.

## leftovers_option_kill
Остановить перечисленные процессы

## leftovers_option_restore
Вернуть изменённые и удалённые файлы к закоммиченному состоянию

## leftovers_option_leave
Оставить всё как есть

## leftovers_option_remove_added
Удалить файлы, которые стадия добавила в папку задачи

## leftover_tree_again
Стадия снова переписала `{path}` в `{root}` тем же содержимым, что было до восстановления: его переписывает сама сборка или среда, и восстановление до конца задачи не поможет.

## leftovers_option_restore_again
пути, переписанные повторно, следующая стадия перепишет снова

## leftovers_held
`{path}` в `{root}` изменён во время задачи и не закоммичен: верни или закоммить его сам перед мержем.

## driver_session_open
Пока шла задача, на {device} открылась сессия драйвера `{session}`. Имени задачи у неё нет: либо её открыла эта задача, либо другой чат. Если с этим устройством больше никто не работает, напиши «закрой сессию {session}».

## driver_end_failed
Драйвер не завершён после стадии: {what}. Причина: {reason}. Возможно, он всё ещё занимает устройство.

## stage_call_hung
Агент `{agent}` ждёт `{tool}` уже {age}, а инструмент не отвечает. Процессы под ним:

## stage_call_hung_option_kill
Остановить один из этих процессов — инструмент вернёт ошибку, стадия продолжится

## stage_call_hung_option_wait
Подождать ещё

## stage_call_hung_option_stop
Остановить стадию

## stage_watch_failed
Наблюдатель за зависшими вызовами завершился с кодом {code}: до конца стадии зависшие вызовы инструментов не отслеживаются. Его последняя строка:

## warn_walkthrough_pre_depth
`on` — значение, оставшееся от времён до оси глубины, поэтому оно читается как `deep`: словарь терминов, порядок коммитов и раздел на каждый коммит, тогда как `on` давал сводку и журнал по буллету на коммит. `on` проекта всё равно заканчивается на `off`, если `scale` этой задачи — `lite`: гейт стоит ниже собственного поля задачи и выше проектного. Чтобы сохранить прежнюю форму, напиши `brief` в `[WALKTHROUGH]` — в `Task.md` или в конфиге проекта.

## warn_artifact_check_pre_split
`[ARTIFACT_CHECK]` — написание времён до разделения на два поля, поэтому оно прочитано и как `[PLAN_CHECK]`, и как `[DONE_CHECK]` — каждое там, где не решает более близкая собственная строка. Прогон идёт дальше с тем, что получилось. Чтобы записать это по-нынешнему, замени вручную строку `[ARTIFACT_CHECK] = [X]` — в `Task.md` или в конфиге проекта — двумя строками `[PLAN_CHECK] = [X]` и `[DONE_CHECK] = [X]` с тем же `X`; если в файле эти две строки уже есть, впиши `X` в них и удали строку `[ARTIFACT_CHECK]`.

## warn_walkthrough_unrecognised
`{value}` — не одна из трёх глубин walkthrough, поэтому запись пропущена и решает остаток цепочки: `off`, если `scale` этой задачи — `lite`; иначе `[WALKTHROUGH]` проекта, если он что-то называет, и `deep`, если не называет ничего. Глубины такие: `brief`, `deep` и `off` — исправь значение в `[WALKTHROUGH]` — в `Task.md` или в конфиге проекта. Глубину, до которой этот прогон в итоге дорезолвил, называют настройки выше.

## warn_tuning_unrecognised
`{entry}` в {source} — не ключ и значение, которые этот прогон умеет применить, поэтому запись пропущена и действует следующая настройка. Ключи моделей — `light`, `walkthrough`, `done` и восемь ролей, со значениями `opus`, `sonnet`, `haiku`, `fable`, `fast` или `session`; ключи effort — `walkthrough`, `done` и восемь ролей, со значениями `low`, `medium`, `high`, `xhigh`, `max` или `session`.

## warn_model_read_as_session
`{entry}` в {source} называет модель Claude Code, которой в {runtime} нет, поэтому эта роль работает на модели сессии. Чтобы выбрать модель для этого runtime, задай там значение `fast` и добавь `fast@{runtime}: <модель>` в `[MODEL_TIERS]` конфига проекта; `/setup` может добавить строку `[MODEL_TIERS]`.

## warn_model_tier_unset
`{entry}` в {source}: в `[MODEL_TIERS]` нет строки `fast@{runtime}`, поэтому эта роль работает на модели сессии. Чтобы выбрать модель, добавь `fast@{runtime}: <модель>` в `[MODEL_TIERS]` конфига проекта: `[MODEL_TIERS]` в `Task.md` не читается.

## warn_effort_method_b
Effort, заданный для {roles}, в этом прогоне не действует: профиль идёт через свой скилл, а вызов агента из скилла не передаёт effort, поэтому все стадии работают на effort этой сессии. Выбор моделей по-прежнему действует.

## warn_driver_plugin_missing
Драйвер `{driver}` разрешён для этого прогона, но его манифест не резолвится — плагин не
установлен. Стадия, которая ведёт приложение, — валидация или опыт RESEARCH — отдаст свои
UI-проверки тебе. Поставь плагин или напиши `[DRIVER] = [—]` в конфиге проекта,
если так и задумано.

## warn_driver_server_missing
Драйвер `{driver}` установлен, но в этой сессии нет ни одного инструмента под объявленными им
префиксами ({namespaces}) — либо его MCP-сервер не подключён, либо зарегистрирован под другим
именем. Стадия, которая ведёт приложение, — валидация или опыт RESEARCH — отдаст свои UI-проверки
тебе. Запусти сервер, зарегистрируй его под одним из этих имён или напиши `[DRIVER] = [—]`
в конфиге проекта, если так и задумано.

## auq_catch_up_question
Задача была закончена, но после её Done появились коммиты:
{counts}
Что делаем?

## auq_catch_up_option
Догнать: проверить, отревьюить и закрыть только эти коммиты

## warn_catch_up_whole_task
В Done.md не записано, где стояли репозитории, поэтому Review прочитает всю задачу.

## warn_review_ranges_full
Review прочитал {repos} от базы задачи: их запись прошлого ревью переписана или её не было. Где нет и известной базы, он ревьюил собственные коммиты задачи в этом репозитории.

## error_catch_up_not_done
Нельзя догнать `{task_id}` — у задачи нет `Done.md`, она не была закончена. Продолжи её через `run {task_id}`.

## info_catch_up_nothing
Догонять нечего: ни в одном репозитории `{task_id}` нет коммитов после её Done.

## error_fix_review_nothing
У задачи `{task_id}` fix-review нечего исправлять: нет Review.md, его вердикт DISCUSSION или в нём нет ни одной находки.

## error_review_status_missing
Задачу `{task_id}` нельзя вести в Done: в первой строке `{path}` нет `[REVIEW_STATUS]` или там значение не из APPROVED, CHANGES_REQUESTED и DISCUSSION, и вердикт её Review неизвестен. Исправь строку или переделай Review.

## info_fix_incomplete
Review fixes {n}: остались неисправленные находки: {findings}

## info_round_no_code
Раунд R{n} не тронул код: пропущено — {skipped}. Полную проверку можно вернуть через redo Validation.

## validation_repeat_info
Validation не прошла, но эти падения не доказывают ошибку в коде задачи: {failures}. {reason}

## validation_repeat_info_round
Эти падения не доказывают ошибку в коде задачи. {reason}

## validation_repeat_accept
Принять {entries} в этой задаче и повторить Validation

## validation_repeat_rerun
Повторить Validation: {how}

## validation_repeat_both
Принять {entries} и повторить Validation: {how}

## info_validation_way_dropped
Модуль {module} не удалось запустить так, как ты разрешил: {how}. Это разрешение снято, следующая Validation запустит модуль обычным способом.

## round_validation_failed_info
Validation после раунда R{n} не прошла: {failures}. Чтобы задать свой способ, выбери «Стоп» и набери переделку фазы R{n} с этим способом.

## round_validation_failed_prompt
Validation после раунда R{n} не прошла. Что дальше?

## round_validation_failed_redo
Переделать R{n} по этим падениям

## round_validation_failed_revert
Откатить R{n}, находки оставить

## round_validation_failed_stop
Стоп

## round_revert_dirty
Откат не начат: в {repos} незакоммиченные изменения, переписанная история или нет строки [REVIEWED_COMMIT] в Review.md.

## round_revert_conflict
Откат отменён, ничего не изменено: обратный diff не применяется в {repo}.

## round_revert_rollback_failed
Откат не удался и не отменён: в {repos} откат остался. Проверь их, прежде чем продолжать.

## info_round_reverted
Раунд R{n} откачен: {commits}. Его находки оставлены владельцем.

## fix_choice_prompt
{verdict}
{findings}
{recommendation}
{outcomes}
{line}

## fix_choice_outcomes_approved
Отправь строку как есть или свою; «все» — исправить все находки, кроме тех, что закроет Done или ревьюер советует оставить как есть; «дальше» — к Done; «стоп» — остановиться:

## fix_choice_outcomes_blocking
Отправь строку как есть или свою; «все» — исправить все находки, кроме тех, что закроет Done или ревьюер советует оставить как есть; «стоп» — остановиться. Review не одобрен, поэтому к Done задача перейдёт только после исправлений или через вариант «Закрыть с нерешёнными»; словом её не закрыть:

## fix_choice_outcomes_incomplete
Отправь строку как есть или свою; «все» — исправить новым раундом все, кроме тех, что закроет Done; «дальше» — оставить их и перейти к Validation; «стоп» — остановиться:

## fix_choice_outcomes_rounds_spent
Отправь строку как есть или свою; «все» — ещё один раунд по ним, кроме тех, что закроет Done или ревьюер советует оставить как есть; «дальше» — оставить их тебе; «стоп» — остановиться:

## fix_choice_blocking_needs_fix
Review не одобрен, поэтому сам прогон к Done не перейдёт: назови находки, которые исправить, выбери «Закрыть с нерешёнными», чтобы закрыть задачу с открытыми находками, или напиши «стоп».

## fix_choice_unknown
В ревью нет находки {tokens}. Ничего не запущено; отправь строку ещё раз с id из списка.

## warn_fix_choice_unreadable
Review.md прочитан не полностью, причины ниже. Находку без id, если она есть, можно взять только словом «все». Находки с одним id идут в раунд вместе: ответ, назвавший этот id, отправляет их все:
{warnings}

## fix_choice_auq_intro
{verdict}
{recommendation}

## fix_choice_reason_out_of_task
вне задачи

## fix_choice_reason_needs_way
нужно твоё решение, как исправить

## fix_choice_reason_cosmetic
косметика

## fix_choice_reason_done_closes
это закроет стадия Done

## fix_choice_reason_validation_closes
это проверит стадия Validation

## fix_choice_reason_not_now
ревьюер советует не сейчас; с галочкой раунд сделает это сейчас:

## fix_choice_auq_findings_header
Находки {n}/{total}

## fix_choice_auq_recommended
(рекомендую)

## fix_choice_auq_action_question
Что делаем?

## fix_choice_auq_action_fix
Исправить отмеченные

## fix_choice_auq_action_name_findings
Назвать находки, которые исправить

## fix_choice_auq_action_fix_desc
Раунд исправлений по находкам, отмеченным выше

## fix_choice_auq_action_go_on_approved
Дальше — к Done

## fix_choice_auq_action_go_on_approved_desc
Находки остаются как есть, задача идёт к Done

## fix_choice_auq_action_go_on_incomplete
Дальше — оставить их и перейти к Validation

## fix_choice_auq_action_go_on_incomplete_desc
Находки остаются неисправленными, прогон идёт дальше с Validation

## fix_choice_auq_action_go_on_rounds_spent
Дальше — оставить их мне

## fix_choice_auq_action_go_on_rounds_spent_desc
Раундов больше нет, находки исправишь сам

## fix_choice_auq_action_close_unresolved
Закрыть с нерешёнными

## fix_choice_auq_action_close_unresolved_desc
Done запускается сейчас, а Done.md записывает находки, которые остаются открытыми: {ids}

## fix_choice_auq_action_stop
Стоп

## fix_choice_auq_action_stop_desc
Остановить прогон здесь

## review_not_approved_prompt
Review вернул {verdict}, поэтому просто перейти к Done нельзя. Открытыми остаются находки:
{findings}
Что делаем?

## review_not_approved_resolve
Разобрать вопросы и находки Review

## review_not_approved_resolve_desc
Ты решаешь каждую находку, потом Research перерабатывает отчёт, и Review проходит заново

## warn_research_review_unreadable
Review.md прочитан не полностью, причины ниже. Находку без id, если она есть, и находки с одним id, каждую своей строкой, разбирают в диалоге по заголовку:
{warnings}

## review_not_approved_close
Закрыть с нерешёнными

## review_not_approved_close_desc
Done запускается сейчас, а Done.md записывает находки, которые остаются открытыми: {ids}

## review_not_approved_close_unreadable_desc
Done запускается сейчас, а Done.md записывает находки, которые остаются открытыми: {ids}. Находки без id в этот список не вошли, и Done.md их не запишет

## warn_done_open_findings_missing
В разделе ## Open review findings файла Done.md названы не все находки, оставленные открытыми. Проверка нашла:
{missing}

## fix_choice_ways_prompt
Для {ids} нужно твоё решение: агент раунда берёт способ только из набранного ответа, галочки ему недостаточно. Отправь строку ниже как есть, свою или «<id>: оставить», чтобы не трогать находку.
{findings}
Ответ, который можно отправить как есть:
{line}

## fix_choice_done_closes_hint
У находки, которую закроет стадия Done, нет галочки: Done сделает то, что сказано выше, без раунда. Чтобы раунд исправлений сделал для неё больше или чтобы ответить на то, чего ждёт её пункт (подтверждение, выбор), отправь сообщение вместо ответа здесь: назови все находки, которые нужно исправить, через `;`, и напиши, что сделать, сразу после id той находки, к которой это относится, в виде `<id>; <id>: что сделать`.

## fix_choice_other_way_hint
Чтобы исправить находку не рекомендованным способом, отправь сообщение вместо ответа здесь: назови все находки, которые нужно исправить, через `;`, и напиши способ сразу после id той, что отходит от рекомендованного, в виде `<id>; <id>: способ`.

## fix_choice_own_way
{id}: ревьюер советовал «{reviewer}»; я предлагаю «{mine}», потому что {why}.

## fix_choice_own_way_none
{id}: ревьюер способа не назвал; я предлагаю «{mine}», потому что {why}.

## fix_choice_not_now
Ревьюер советует не сейчас: «{not_now}».

## fix_choice_not_now_view
Моё мнение, не ревьюера: {view}.

## fix_choice_reason_as_is
ревьюер советует оставить как есть:

## fix_choice_as_is_hint
У находки, которую ревьюер советует оставить как есть, нет галочки: правка для неё не названа. Чтобы раунд её исправил, отправь сообщение вместо ответа здесь: назови все находки, которые нужно исправить, через `;`, и напиши, что сделать, сразу после id той находки, к которой это относится, в виде `<id>; <id>: что сделать`.

## info_fix_choice_as_is_only
Ревьюер советует оставить эти находки как есть, поэтому выбирать нечего; чтобы раунд исправил одну из них, пришли `<id>: что сделать` вместо ответа здесь:
{findings}

## info_fix_choice_as_is_dropped
{ids}: ревьюер советует оставить как есть, а что сделать, не сказано, поэтому раунд их не берёт.

## fix_choice_as_is_only
Для {ids} не названо, что исправить: ревьюер советует оставить как есть. Чтобы отправить находку в раунд, пришли `<id>: что сделать`. «стоп» — остановиться. Любой другой ответ вернёт к выбору находок.

## info_fix_choice_echo_dropped
Эти строки повторяют мою подсказку, и я не считаю их твоими словами:
{lines}

## fix_choice_ways_missing
В ответе нет способа или решения для {ids}. Ничего не запущено; отправь строку ещё раз со всеми ними.

## fix_choice_done_only
{ids} закроет стадия Done, раунд исправлений — не может. Чтобы раунд сделал больше, отправь id и что сделать. Любой другой ответ вернёт к выбору находок.

## info_fix_round
Круг исправлений {n} из {max}: {count} находок из Review уходят в одну фазу плана.

## info_fix_done_only
Блокирующие находки Review {ids} закрывает стадия Done, а не раунд исправлений: раунд не запускается, задача идёт к Done.

## info_fix_choice_done_only_approved
{ids} закроет стадия Done; раунд исправлений их бы оставил, поэтому выбирать здесь нечего.

## info_fix_choice_left_next_stage
Раунд оставил {ids} стадии, которая закроет каждую; в раунд исправлений они не идут.

## info_for_done_restored
Ревью переписало Review.md без этих пунктов ## For Done прошлого ревью: {ids}. Они возвращены дословно; их закроет Done. Переформулированы без отметки **Dropped:**: {changed}.

## warn_for_done_restored_after_done
Done уже прошёл, а в Review.md не было этих пунктов ## For Done прошлого ревью: {ids}. Они возвращены дословно и останутся открытыми, пока Done не пройдёт снова.

## warn_for_done_reworded
Ревью переформулировало эти пункты ## For Done прошлого ревью без отметки **Dropped:**: {changed}. Done закроет их в нынешней формулировке Review.md.

## info_fix_choice_left_by_owner
{ids} оставлены как есть, раунд их не берёт.

## info_fix_choice_reference_dropped
{ids} упомянуты только внутри способа другой находки, а их совет — не менять сейчас, поэтому раунд их не берёт; чтобы взять такую находку, назови её отдельно.

## fix_choice_leave_word
оставить

## fix_choice_line_for_title
для «{title}» — {way}

## fix_choice_line_as_review
как рекомендует ревью

## info_fix_choice_done_dropped
{ids} закроет стадия Done; в раунд они не идут.

## warn_fix_round_unrecorded
Круг исправлений {n} не оставил в Plan.md строки `R{n}`: фаза исправлений не записана, поэтому автоматический цикл останавливается здесь.

## auq_fix_rounds_spent
Автоматические круги исправлений исчерпаны, а Review всё ещё требует изменений:
{findings}

## quick_escalation_stop
Задача `{task_id}` — не QUICK-правка: {reason}. Ничего не изменено. Поменяй `[TASK_TYPE]` в её `Task.md` на BUG, FEATURE или REFACTOR и запусти заново.

## out_of_profile_stop
Задача `{task_id}` остановилась на {stage}: {reason}. {notes}

## out_of_profile_prompt
Что делаем с работой, из-за которой остановился запуск?

## out_of_profile_option_new_task
Создать для неё задачу {profile} через task-new

## out_of_profile_option_stop
Остановить и вернуть управление

## known_failures_outside
Падения вне задачи:
{list}

## known_failures_add_flaky
Внести нестабильные в реестр известных падений как `flaky` и продолжить

## known_failures_add_permanent
Внести красные в реестр известных падений как `permanent` и повторить Validation

## known_failures_flaky_prompt
Validation этого раунда прошла, но мигнули тесты вне задачи, перечисленные выше. Внести их в реестр известных падений?

## known_failures_skip
Не вносить

## known_failures_cleared
{ids} больше не падают. Перенести их в `## Removed` реестра известных падений?

## known_failures_remove
Перенести в `## Removed`

## known_failures_keep
Оставить в реестре

## auq_run_resume_question
Прошлый прогон этой задачи ({started}) не закончен. Он шёл с настройками: {settings}; слова владельца, которые он хранит:
{directive}
Применить их к этому запуску?

## auq_run_resume_apply
Применить

## auq_run_resume_discard
Отбросить

## info_run_resumed
Этот запуск продолжает прошлый ({started}): настройки {settings}; слова владельца, которые он хранит:
{directive}

## auq_standing_preference_question
{origin}: {field} — {preference}. В этом запуске {field} — {value}, источник — {source}. Записать {preference} в файл настроек, чтобы следующие запуски брали его?

## auq_standing_preference_project
Записать в конфиг проекта

## auq_standing_preference_task
Записать в Task.md задачи

## auq_standing_preference_epic
Записать в Task.md эпика

## auq_standing_preference_skip
Не записывать

## info_standing_preference_auto
{field} — {value}, источник — {source}, а постоянное предпочтение — {preference}. Ничего не записано; чтобы оно действовало, задай его {files}.

## info_standing_preference_in_project
в конфиге проекта

## info_standing_preference_in_task
в Task.md задачи

## info_standing_preference_in_epic
в Task.md эпика

## info_standing_preference_or
или

## info_standing_preference_uncommitted
В {file} были свои незакоммиченные правки, поэтому настройка записана, но не закоммичена.

## info_directive_declined
{stage} не выполнила часть уточнения владельца: {what}

## info_plan_again
План пока не учитывает твои ответы: {ids}. Запускаю Plan ещё раз, с ними.

## info_restart_ask_again
Если прогон остановится до начала {stage}, попроси тот же restart или redo ещё раз: `continue` пропустит уже выполненные фазы.

## info_plan_due
План пока не учитывает твои ответы: {ids}. Если продолжишь, ещё раз запустится Plan, с ними, а не следующая стадия.

## info_auto_plan_first
`{stage}` пока не начинаю: сначала Plan, он должен учесть {ids}.

## epic_steps_open
Эпик `{epic_id}` не закрываю: эти шаги запускались, но не закончены.

{steps}

Доведи каждый до конца или закрой без прогона, затем: `продолжи {epic_id}`.

## answer_wait_intro
`{stage}` пока не начать: план ждёт твоих ответов.

{waits}

## answer_wait_unknown
`{stage}` не запускаю: план ждёт ответа, но номер вопроса в этих строках не прочитать, или такого вопроса нет ни в плане, ни в `Questions.md`. Оставь в строке только номера вопросов, например `Q1, Q3`, или запусти Plan ещё раз.

{lines}

## info_replan_dropped
{action} для {task_id} не запускаю: в плане ещё нет твоего ответа. Запуск продолжится как `continue`, с Plan. Находки, выбранные для исправления, и способ, который ты для них написал, не переносятся: Review оценит код заново.

## info_replan_findings_dropped
В этом запуске не исправлены: {ids}. Если новое Review их не назовёт, попроси исправить их ещё раз.

## info_reopened_phases_left
{task_id} ещё не завершена: не выполнены фазы плана: {phases}. Чтобы выполнить их, напиши «продолжи {task_id}».

## answer_wait_plan_kept
Plan уже запускался с этими ответами, но так и не учёл их, поэтому `{stage}` не запускаю:

{lines}

Внеси ответы в `Plan.md` сам и убери из него строки `**Plan again:**` или запусти Plan ещё раз.

## answer_wait_needs_decision
Без этого решения не начать: {phase}. Выбери ответ или отмени запуск.

## answer_wait_discuss_hint
Ответь своими словами: выбери вариант, предложи свой или напиши «{cancel_word}», чтобы остановить запуск.

## assumed_decisions
Решено без тебя: по рекомендации или с причиной в `Questions.md`. Чтобы изменить решение, напиши об этом своими словами.

{lines}

## questions_left_open
Остались без ответа:

{lines}

## info_decision_conflict
{stage} оставила в силе решение, которое ты принял в окне вопроса, хотя твоё последнее набранное сообщение с ним спорит: {what}. Если сообщение — более свежее слово, набери его снова как указание для следующей стадии.

## warn_run_scale_kept
В `Task.md` задачи уже стоит `[SCALE] = [full]`, поэтому «облегчённо на этот запуск» не применено, прогон идёт на `full`. Чтобы прогнать облегчённо, убери эту строку вручную.

## warn_setting_form
`{place}` — эта строка ничего не задаёт: настройка читается только в виде `[ПОЛЕ] = [значение]`, с начала строки. Замени её на:
`{fix}`

## warn_setting_form_now
Сейчас действует `[{field}] = [{value}]`, источник: `{source}`.

## warn_run_setting_refused
`{line}` — настройка на этот запуск не применена, её решают файлы задачи.

## info_task_docs_uncommitted
`{path}` вне git или игнорируется им, поэтому документы задачи не закоммичены.

## info_directions_uncommitted
Файлы направлений изменены, но лежат в другом репозитории, чем задача, поэтому не закоммичены вместе с её документами: {paths}.

## task_docs_two_folders
Задача лежит в двух папках статусов: `{kept}` и `{path}`. Коммитится первая, вторая остаётся как есть и на диске, и в git. Удали ту, которая не нужна.

## task_docs_foreign_file
В папке задачи лежит `{path}`, и это не документ задачи.

## task_docs_changed_file
`{path}` уже лежит в git, а новую версию коммитить нельзя: {reason}.

## task_docs_attachment_secret
Во вложении `{path}` есть строка, похожая на секрет: токен, пароль или ключ.

## task_docs_foreign_prompt
Как закоммитить документы задачи?

## task_docs_foreign_option_exclude
Закоммитить без этих файлов

## task_docs_foreign_option_remove
Удалить те, которых ещё нет в git

## task_docs_foreign_option_commit_all
Закоммитить всё как есть

## task_docs_auto_blocked
Документы задачи не закоммичены: в имени `{path}` есть управляющий символ, поэтому надёжно исключить этот файл из коммита нельзя. Переименуй файл, затем закоммить папку задачи вручную.

## task_docs_blocked_spelling
Документы задачи не закоммичены: git хранит имя `{path}` в другом написании, поэтому надёжно исключить новую версию этого файла из коммита нельзя, а коммитить её нельзя: {reason}. Исправь файл, затем закоммить папку задачи вручную.

## evidence_cleaned
Из папки задачи удалены черновики доказательств: файлов {files}, освобождено {size}. Закоммиченные файлы на месте.

## evidence_clean_failed
Черновики доказательств не удалены из папки задачи: {reason}.

## evidence_local_setting
Файлы доказательств, которые по настройке `[EVIDENCE_COMMIT]` остались только на этом диске: {files}. В другом клоне ссылки на них не откроются.

## evidence_local_rule
Файлы доказательств, которые остались только на этом диске, потому что их скрывает правило `{rule}`: {files}. В другом клоне ссылки на них не откроются.

## task_local_rule
Только на этом диске, скрыто правилом `{rule}`: файлов и папок — {files}, не считая папок с доказательствами.

## task_local_path
Только на этом диске: `{path}`, скрыто правилом `{rule}`.

## task_local_uncommitted
Не закоммичено, есть только на этом диске: `{path}` ({reason}). Если это нужно задаче, закоммить вручную.

## task_local_changed
В git прежняя версия `{path}`, новая есть только на этом диске: {reason}.

## task_size_over
`{root}` занимает в git {git}, этот коммит добавит ещё {add}, а предел — {limit}. Закоммиченный файл останется в истории, даже если потом его удалить.

## task_size_pick
`{path}`, {size}{linked}

## task_size_pick_linked
, на него ссылается документ задачи

## task_size_prompt
Что сделать с этими большими файлами? Для отдельных файлов можешь назвать другой способ, а можешь сжать их сам и попросить посчитать заново.

## task_size_option_hold
Оставить только на этом диске

## task_size_option_remove
Удалить те, которых ещё нет в git: {files}, из них упомянуты в документах: {linked}

## task_size_option_commit
Закоммитить как есть

## task_size_held
Остался только на этом диске, потому что превышен предел размера: `{path}`. В другом клоне ссылка на него не откроется.

## task_size_held_changed
В git прежняя версия `{path}`, новая есть только на этом диске, потому что превышен предел размера.

## task_size_line
Задача занимает {disk} на диске и {git} в git.

## task_size_line_no_git
Задача занимает {disk} на диске; в git её папки нет.

## task_size_git_over
`{root}` занимает в git {git}, это больше предела в {limit}. Если удалить файлы, освободится диск, но не репозиторий: они останутся в истории.

## task_size_disk_over
`{root}` занимает на диске {disk}, это больше предела в {limit}. Самое большое внутри:

## task_size_big
`{path}`, {size}

## task_size_free
Эти файлы не упомянуты ни в одном документе этой задачи, их можно удалить: файлов {files}, всего {size}. Другие документы не проверялись. В git их нет, поэтому восстановить их будет нельзя: {paths}

## task_size_failed
Размер задачи не проверен: {reason}.

## task_size_hold_failed
Не удалось записать большие файлы в `.gitignore`: {reason}. В этот коммит они не вошли.

## local_reason_unmarked
лог не очищен от секретов

## local_reason_secret
внутри есть строка, похожая на секрет

## local_reason_unlisted
скриншот не просмотрен и не отобран

## local_reason_changed
скриншот изменился после того, как его отобрали

## local_reason_other
не документ задачи

## warn_run_file_tracked
`{path}` лежит в git, значит, это не твоё слово на этот запуск, а файл, который мог написать кто угодно: он проигнорирован. Если настройки и уточнение нужны, скажи их снова.

## permissions_outdated
Настройки Spine для {host} неполные. Проверка читает только собственные настройки Spine, а не то, что этой сессии разрешено иначе, поэтому шаг из списка может пройти и без вопроса:
{items}
Задача продолжается. {hint}

## perm_hint_codex
Чтобы записать настройки, запусти `$spine-toolkit:setup`.

## perm_hint_claude_code
Чтобы записать их, запусти `/setup`; только для этой сессии — `/add-dir <path>`.

## perm_setting_codex
`writable_roots` в `.codex/config.toml` проекта

## perm_setting_claude_code
`permissions.additionalDirectories` в `.claude/settings.local.json`

## codex_perm_rules
- `.codex/rules/{file}` нет в проекте: Codex может спросить перед командами, которые он пропускает, — коммитами, сборками, тестовыми прогонами.

## codex_perm_rules_outdated
- `.codex/rules/{file}` отличается от файла установленного Spine: Codex может спросить перед командами, которые пропускает только новая версия.

## codex_perm_menu
- Флаг меню вопросов не задан: вопросы Spine придут нумерованным текстом. Ничего не останавливается.

## codex_perm_mcp
- У MCP-сервера `{server}` в конфиге нет режима одобрения: Codex может спрашивать перед его вызовами, разве что эта сессия их уже одобряет.

## perm_root_missing
- `{path}`: папка, куда пишет Spine, — задачи, внешние пакеты или документация. Её не покрывает {setting}: перед записью туда может появиться вопрос.

## codex_perm_root_unlisted
- `{path}`: папка, куда пишет Spine, — задачи, внешние пакеты или документация. `writable_roots` её не покрывает, но эта сессия может туда писать: в этом запуске ничего не меняется; в сессии, запущенной из другой папки, Codex может спросить.

## codex_perm_root_stale
- `{path}` есть в `writable_roots` от Spine, но Spine больше не пишет в эту папку — ни задачи, ни внешние пакеты, ни документацию. Ничего не останавливается.

## estimation_run_forecast
Прогноз прогона: {best}–{worst}, ворот {gates}, уверенность {confidence}.

## warn_walkthrough_stale
`Walkthrough.md` задачи {path} старше её записей ({files}). Обнови его по task-walkthrough → After Done или попроси обновить walkthrough.

## discuss_answer_hint
Ответь своими словами: выбери вариант, предложи свой или напиши «{defer_word}», «{skip_word}» или «{cancel_word}».{extra}

## discuss_defer_word
отложить

## discuss_question_header
Вопрос {n}/{total} — `{section}`: {id}

## discuss_finding_header
Находка {n}/{total} — {id}: {title}

## discuss_fix_skipped
Не обсуждаем, их закроет более поздняя стадия: {ids}.

## discuss_fix_confirm
Итог по находкам:
{outcomes}

Строка для раунда: `{line}`
Отправь «{confirm_word}», чтобы принять её, или пришли свою строку.

## info_discuss_fix_dispatch
Итог по находкам:
{outcomes}

Запускаю раунд исправлений.

## discuss_confirm_word
да

## discuss_rest_word
остальные по рекомендации

## discuss_rest_hint
«{rest_word}» — решить оставшиеся находки по рекомендации.

## explain_answer_hint
Ответь кнопкой в окне ниже; в «Другое» — свой ответ или вопрос по этому пункту.

## explain_own_option_desc
(мой вариант, в артефакте его нет)

## explain_finding_question
Находка {n}/{total} — {id}: {title}. Что с ней делаем?

## explain_fix_bare
Исправить

## explain_fix_recommended
Исправить рекомендованным способом

## explain_leave
Оставить как есть

## explain_fix_confirm
Итог по находкам:
{outcomes}

Строка для раунда: `{line}`

## explain_fix_confirm_question
Отправить эту строку в раунд исправлений?

## explain_fix_confirm_send
Отправить

## explain_fix_confirm_review
Пересмотреть находки

## estimation_row_question
Условие плана {n}/{total}: {condition}. Ответственный: {owner}. Следующее действие: {evidence}

## estimation_row_accept
Принять (accepted)

## estimation_row_defer
Отложить (deferred)

## info_gate_recorded
Записал гейт: перед стадией, которая это делает, спрошу отдельно — «{gate}».

## info_gate_dropped
Гейт снят: «{gate}».

## gate_prompt
Стадиям {stages} может понадобиться: {gates}. Откуда это: {reason}. Разрешить для этого запуска?

## gate_allow
Разрешить

## gate_stop
Остановиться перед ними

## stage_done_option_continue_gated
Перейти к {stage} и разрешить: {gates}

## stage_done_gate_reason
Почему следующей стадии это нужно: {reason}

## info_gate_refused
{stage} не отправлена: ей нужно «{gate}», а ты не разрешил. Гейт остаётся: разреши в следующий раз, сними его или напиши, как обойтись без этого.

## report_attachment_not_saved
Не сохранено с задачей: {what}. Пути к файлу в чате нет, поэтому в Task.md только его описание. Пришли путь, и я скопирую файл в Attachments/.

## report_attachment_copy_failed
Не сохранено с задачей: {what}. Копия в Attachments/ не удалась: {reason}. В Task.md остался исходный путь. Устрани причину или пришли файл ещё раз, и я скопирую его.
