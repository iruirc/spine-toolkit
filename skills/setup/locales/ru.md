# setup — ru

## error_no_platform_installed
Ни один платформенный плагин не установлен. spine-toolkit не может узнать твой стек без него — установи один (spine-platform-swift для Swift, spine-platform-kotlin для Kotlin или другой платформенный плагин) и запусти `/setup` снова.

## platform_choice_question
Установлено несколько платформенных плагинов. Какой обслуживает этот проект?

## auq_platform_confirm
Платформенный плагин `{plugin}` — единственный установленный. Использовать его для этого проекта?

## auq_platform_confirm_options
Yes | Cancel

## error_template_not_found
Шаблон SPINE.md не найден. Проверь `templates/` в корне плагина spine-toolkit или установленные plugin/cache-шаблоны текущего хоста.

## auq_create_tasks_structure
Создать папки задач для управления задачами?

## auq_create_tasks_structure_options
Да | Нет

## auq_work_location
Где живут задачи этого проекта? Spine держит их в `Work/tasks` проекта; `Work` — папка в проекте или ссылка на отдельный репозиторий задач.

## auq_work_location_options
Папка `Work` в проекте, в его git | Папка `Work` в проекте, в игноре git | Отдельный репозиторий задач

## auq_work_path
Путь к репозиторию задач: существующая папка, от корня проекта или абсолютный. Репозиторий setup не создаёт.

## auq_work_link
Коммитить ссылку `Work` вместе с проектом или добавить `/Work` в `.gitignore`?

## auq_work_link_options
Добавить `/Work` в `.gitignore` (рекомендуется: ссылка объявлена в `SPINE.md`, и `/setup` создаёт её в любом клоне) | Коммитить ссылку

## auq_create_work_link
`## Paths` конфига проекта объявляет ссылку `Work -> {target}`, а `Work` в проекте нет. Создать ссылку?

## auq_create_work_link_options
Да, создать ссылку | Нет

## auq_create_link
`## Paths` конфига проекта объявляет ссылку `{path} -> {target}`, а `{path}` в проекте нет. Создать ссылку?

## auq_create_link_options
Да, создать ссылку | Нет

## auq_declare_link
`{path}` — ссылка на `{target}`, и реестр документации читает через неё, но `## Paths` её не объявляет, поэтому в свежем клоне такой ссылки нет. Объявить её?

## auq_declare_link_options
Объявить и убрать из git (рекомендуется) | Объявить и оставить в git | Не объявлять

## auq_create_docs_map
Создать `DocsMap.md` — реестр компонентов документации проекта?

## auq_create_docs_map_options
Да | Нет

## auq_enable_directions
Направления в этом проекте выключены. Включить? Создам папку и допишу `- Directions:` в `## Paths` конфига проекта. Папка — `directions` рядом с корнем задач (`/Work/directions` в новом проекте) или `/Directions`, если задачи лежат в `Tasks` проекта.

## auq_enable_directions_options
Да, в {folder} | Нет

## auq_lang_label
Язык подсказок toolkit

## auq_lang_options
en | ru

## auq_mode_label
Режим воркфлоу

## auq_progress_label
Насколько подробно прогон профиля рассказывает о себе

## auq_manual_checks_style_label
Кто проходит ручные проверки? Я или другой разработчик (brief) / Отдельный тестировщик (full)

## auq_manual_checks_style_options
brief | full

## auq_reconfigure_toolkit
spine-toolkit уже настроен в проекте (`SPINE.md` существует). Что сделать?

## auq_reconfigure_toolkit_options
Cancel | Backup-and-overwrite | Overwrite

## auq_reconfigure_template_blocks
Эти блоки `SPINE.md` отличаются от шаблона toolkit — их поправили в проекте или их писал шаблон прошлой версии: {blocks}. Какую версию взять в новый `SPINE.md`?

## auq_reconfigure_template_blocks_options
Оставить свои | Взять из шаблона

## report_reconfigure_kept_blocks
Сохранено без изменений из старого `SPINE.md`: {kept_blocks}

## auq_migrate_old_format
Обнаружен старый однофайловый формат (`CLAUDE.md` содержит toolkit-секции). Я перенесу его в двухфайловую раскладку: toolkit-секции уедут в `SPINE.md`, твои секции останутся в `CLAUDE.md`, добавится import-строка, оригинал сохранится в `CLAUDE.md.bak`. Продолжить?

## auq_migrate_old_format_options
Migrate-and-backup | Cancel

## auq_migrate_config_name
Найден дораскольный конфиг `CLAUDE-swift-toolkit.md`. Я переименую его в `SPINE.md`, добавлю блок `## Platform` со значением `{plugin}`, сверю `## Stack` с текущими осями этой платформы, перенаправлю import-строку в `CLAUDE.md` и сохраню бэкап оригинала. Всё, на что файл уже отвечает, сохраняется и заново не спрашивается. Продолжить?

## auq_migrate_config_name_options
Migrate-and-backup | Cancel

## auq_migrate_spine_name
Конфиг toolkit в проекте лежит под старым именем `CLAUDE-spine-toolkit.md`. Переименовать в `SPINE.md`? Внутри ничего не меняется, кроме строки заголовка; строка импорта в `CLAUDE.md` обновится. Оставить старое имя тоже можно: все читатели принимают оба.

## auq_migrate_spine_name_options
Переименовать | Оставить старое имя

## report_spine_name_migrated
✅ Переименовано `CLAUDE-spine-toolkit.md` → `SPINE.md`; `CLAUDE.md` теперь импортирует `@./SPINE.md`.

Откат: `mv SPINE.md CLAUDE-spine-toolkit.md` и вернуть строку импорта в `CLAUDE.md` на `@./CLAUDE-spine-toolkit.md`.

## report_spine_name_kept
Оставлен `CLAUDE-spine-toolkit.md`; toolkit читает его как раньше. Запусти `/setup` снова, когда захочешь переименовать в `SPINE.md`.

## setup_done
✅ spine-toolkit настроен в этом проекте.

`SPINE.md` записан:
  - Платформа: {platform}
  - Стек: {stack}
  - Режим: {mode}
  - Прогресс: {progress}
  - Язык: {lang}

Папки задач: {tasks_status}
DocsMap.md: {docs_map_status}
Directions: {directions_status}
{notes}
Следующие шаги:
  - создать первую задачу: /task-new <описание>
  - запустить задачу: /spine-toolkit:task-run <id>
  - посмотреть статус: /task-status

## report_migration_success
✅ Миграция в двухфайловую раскладку выполнена.

Перенесено в `SPINE.md`: {moved_sections}
Осталось в `CLAUDE.md`: {kept_sections}
Заполнено дефолтами: {filled_default_sections}
Поля, оставшиеся на дефолте: {filled_default_fields}
Предупреждения: {warnings}
Бэкап: {backup_path}
{notes}

Откат: `mv {backup_path} CLAUDE.md && rm SPINE.md`

## report_block_migration
✅ `{config_name}` переведён в формат полей 2.0. Ничего не спрашивалось: все значения взяты из самого файла.

Перенесено в поля: {moved_fields}
Поля, оставшиеся на дефолте: {filled_default_fields}
Сохранено без изменений: {kept_blocks}
Бэкап: {backup_path}

Откат: `mv {backup_path} {config_name}`

## report_walkthrough_check_off
[WALKTHROUGH_CHECK] в этом проекте выключен, поэтому Walkthrough.md никогда не перечитывается свежим читателем; поставь auto, чтобы включить проверку, или gist — для более дешёвого чтения только верха файла.

## stack_status_deferred
не задан — у этой платформы нет setup-скилла; оркестратор спросит по осям на первой задаче, которой они понадобятся

## stack_status_deferred_by_caller
не задан — вызывающий отложил его; оркестратор спросит по осям на первой задаче, которой они понадобятся

## tasks_status_created
создана

## tasks_status_already_existed
уже существовала

## tasks_status_skipped
пропущена

## tasks_status_work_refused
не настроены: {reason}

## tasks_status_work_link_missing
не созданы: нет ссылки `Work`; чтобы создать её, запусти `/setup` ещё раз

## tasks_status_work_link_broken
не созданы: {reason}

## report_work_link_commit
Закоммить ссылку `Work` вместе с `SPINE.md`. Ссылка записывает, где репозиторий задач лежит на этом диске; в другом клоне или в CI она может вести в никуда.

## report_work_link_ignore
`/Work` в `.gitignore`, а ссылка объявлена в `SPINE.md`. В новом клоне её создаёт `/setup` или команда `ln -s`, которую toolkit печатает, когда ссылки нет.

## report_link_broken
Объявленная ссылка `{path}` не на месте ({kind}). Setup ничего там не менял; поправь вручную, а пропавшую ссылку `/setup` создаст после ответа «да».

## report_link_declared
Ссылка `{path}` объявлена в `## Paths`: `/setup` в любом клоне создаст её. Закоммить конфиг вместе с этим изменением.

## report_legacy_tasks_layout
Задачи лежат в старой раскладке — `Tasks` в корне проекта; она продолжает работать. Переход на корень `Work` описан в разделе «Older layouts» в `docs/configuration.md` spine-toolkit.

## report_tasks_commit_in_repo
Папки задач созданы в `{tasks_root}`, внутри репозитория задач: закоммить их там.

## docs_map_status_created
создан из шаблона — объяви в нём свои компоненты

## docs_map_status_already_existed
уже существовал, не тронут

## docs_map_status_skipped
пропущен

## directions_status_created
включены: папка и строка `Directions:` на месте

## directions_status_already_on
уже включены, оставлены как были

## directions_status_skipped
пропущены (включить позже можно через `/direction-new`)

## directions_status_refused
не включены: {reason}

## report_agents_md_created
Создан `AGENTS.md`: через него Codex читает конфиг проекта.

## report_agents_md_appended
В конец `AGENTS.md` добавлен блок про конфиг проекта (бэкап: `{backup_path}`).

## report_agents_md_kept
`AGENTS.md` уже указывает Codex на конфиг проекта; оставлен как есть.

## report_agents_md_updated
`AGENTS.md` теперь называет переименованный конфиг проекта (бэкап: `{backup_path}`).

## auq_permissions
В {host} Spine будет спрашивать подтверждение перед некоторыми своими шагами — записью в папку, запуском команды. Он может настроить {host} так, чтобы они шли без вопросов:

{items}

Применить? {how}

## auq_permissions_options
Применить всё | Выбрать по одному | Ничего не менять — подтверждать каждый шаг

## auq_permissions_blocked
В этой сессии Codex отклоняет любой запрос на выход из песочницы и не показывает его тебе. Чаще всего причина в том, что он ещё не доверяет этой папке. Spine не сможет записать свои настройки, пока ты не сменишь режим:

{items}

Чтобы Spine смог их записать:
1. Набери `/permissions` и выбери `Ask for approval`. Режим сменится сразу, без перезапуска.
2. Вернись сюда и ответь одним из вариантов ниже.

{how}

## auq_permissions_blocked_options
Режим сменил — применить всё | Режим сменил — выбрать по одному | Ничего не менять

## auq_permission_item
{item}

Записать эту настройку?

## auq_permission_item_options
Записать | Пропустить

## codex_item_rules_core
- `.codex/rules/spine.rules` в проекте: коммиты после готовой фазы, сборки и тестовые прогоны, которые запускает Spine, и его проверка остатков пойдут без вопроса и вне песочницы — git-хуки проекта тоже. `long-run.sh start -- <команда>` так запускает любую команду, какой бы она ни была.

## codex_item_rules_platform
- `.codex/rules/{file}` в проекте: команды сборки, тестов, симулятора или эмулятора платформы пойдут без вопроса и вне песочницы, а с ними и сборочные скрипты проекта.

## codex_item_menu
- Меню вопросов: вопросы Spine придут меню, где вариант выбирается стрелками, а не нумерованным текстом. В `{config_path}` в раздел `[features]` добавится `default_mode_request_user_input = true`; действует во всех сессиях Codex, и Codex предупредит, что функция «under development».

## codex_item_mcp
- У MCP-сервера `{server}` нет режима одобрения, поэтому Codex может спрашивать перед каждым его вызовом — валидация делает их десятки. С ним Codex спрашивать не будет. В его раздел в `{config_path}` добавится `default_tools_approval_mode = "approve"`.

## perm_item_root_missing
- `{path}`: папка, куда пишет Spine, — задачи, внешние пакеты или документация. Её не покрывает {setting}, поэтому без вопроса эта сессия писать туда не может. Когда путь окажется там, стадии Spine станут писать в эту папку без вопросов.

## codex_item_root_unlisted
- `{path}`: папка, куда пишет Spine, — задачи, внешние пакеты или документация; эта сессия уже может туда писать, но `writable_roots` её не покрывает, поэтому в сессии, запущенной из другой папки, Codex может спросить. Путь добавится в `writable_roots` файла `.codex/config.toml` проекта.

## codex_item_root_stale
- `{path}`: Spine больше не пишет в эту папку — ни задачи, ни внешние пакеты, ни документацию; путь уберётся из `writable_roots` файла `.codex/config.toml` проекта.

## report_permissions_written
Настройки {host} записаны. {when}

## report_permissions_refused
Настройки Codex не записаны: Codex отклонил запись ({error}). Чтобы записать их:
1. Набери `/permissions` и выбери `Ask for approval`.
2. Запусти `/setup` ещё раз. Если он спросит, что делать с готовым конфигом, выбери Cancel: конфиг не изменится, а настройка дойдёт до этого шага.

## report_permissions_declined_blocked
Настройки Codex не изменены. Пока сессия в этом режиме, Codex отклоняет коммиты, сборки и тестовые прогоны, которые Spine запускает вне песочницы. Чтобы это изменить, набери `/permissions`, выбери `Ask for approval` и запусти `/setup` ещё раз; Cancel на его первый вопрос сохранит конфиг.

## perm_how_codex
Codex может один раз попросить подтвердить запись этих файлов. Всё заработает после перезапуска: выйди из Codex, выполни `codex app-server daemon restart` и запусти Codex снова. Чтобы отменить настройку, удали названный файл или строку.

## perm_how_claude_code
Spine запишет их в `.claude/settings.local.json`; чтобы отменить, убери путь из `additionalDirectories`.

## perm_when_codex
Заработают после перезапуска: выйди из Codex, выполни `codex app-server daemon restart` и запусти Codex снова. Если он спросит `Trust this folder?`, выбери `Trust and continue`: Codex читает эти правила только в папке, которой доверяет.

## perm_when_claude_code
Заработают со следующей сессии Claude Code; чтобы папка стала доступна уже в этой, выполни `/add-dir <path>`.

## perm_setting_codex
`writable_roots` в `.codex/config.toml` проекта

## perm_setting_claude_code
`permissions.additionalDirectories` в `.claude/settings.local.json`

## report_permissions_not_ignored
git не игнорирует `{path}`, а в нём пути этой машины: добавь его в `.gitignore`, чтобы он не попал в коммит.

## report_permissions_declined
Настройки {host} не изменены: {host} продолжит спрашивать перед этими шагами.

## auq_models_migrate
В `[MODELS]` конфига проекта для {keys} указан `sonnet`. Этим ролям можно дать уровень `fast`: в Claude Code это `sonnet`, а в Codex — модель, которую выберешь ты, так что один конфиг подходит обоим. Заменить их на `fast` и добавить `fast@claude-code: sonnet` в `[MODEL_TIERS]`?

## auq_models_migrate_options
Да | Нет, оставить как есть

## auq_models_codex_tier
Какую модель использовать для уровня `fast` в Codex? Напиши её имя так, как его пишет твой аккаунт Codex, или оставь модель сессии. Ответ попадёт в `[MODEL_TIERS]` как `fast@codex-cli: <model>` или, если оставить модель сессии, как `fast@codex-cli: session`, и там его можно поменять в любой момент.

## auq_models_codex_tier_options
Оставить модель сессии | Указать модель

## report_models_migrated
Уровни моделей: роли переведены на `fast`: {keys}. Добавлено в `[MODEL_TIERS]`: {tiers}. Модель для `fast` задаёт эта строка: чтобы её сменить, отредактируй строку.

## report_models_tier_added
Уровни моделей: добавлено в `[MODEL_TIERS]`: {tiers}. Модель для `fast` задаёт эта строка: чтобы её сменить, отредактируй строку.

## report_models_migrated_keys_only
Уровни моделей: роли переведены на `fast`: {keys}. Модель для `fast` уже была задана в `[MODEL_TIERS]`; чтобы её сменить, отредактируй эту строку.

## report_models_not_written
Уровни моделей: не удалось записать {config} ({reason}), поэтому этот ответ в файл не попал. Проверь, что файл и его папка доступны для записи, и запусти `/setup` ещё раз.

## warn_config_platform_not_installed
В конфиге проекта указана платформа `{platform}`, но она здесь не установлена. Её агенты, правила и проверки в этот запуск не входят: установи её и запусти `/setup` снова или выбери Overwrite, чтобы выбрать другую.

## report_permissions_error
Не удалось проверить настройки прав Spine: {error}
