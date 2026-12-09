# task-status — ru

## error_task_not_found
Задача `{task_id}` не найдена.

## error_no_active_tasks
Нет ACTIVE задач.

## error_profile_undefined
Профиль: не определён, требуется структурированный вопрос.

## error_plan_unparseable
Прогресс: невозможно распарсить (Plan.md повреждён).

## resume_dash
—

## resume_first_stage_research
первая стадия профиля (Research)

## resume_plan_stage
Plan стадия профиля

## resume_plan_being_created
Plan.md создаётся

## resume_ready_for_review
(готово к Review)

## card_active_template
Задача {task_id}: ACTIVE
Профиль: {profile} | Режим: {mode}
Прогресс: {done}/{total} фаз ✅ | {in_progress} 🔵 | {pending} ⚪
Стадия: {stage} → Фаза {phase}
Продолжить: "{resume}"
Артефакты: {artifacts}

## card_todo_template
Задача {task_id}: TODO
Профиль: {profile} (по TASK_TYPE) | Режим: {mode} (по умолчанию)
Прогресс: не начата
Продолжить: {resume}
Артефакты: {artifacts}

## card_done_template
Задача {task_id}: DONE
Профиль: {profile} | Режим: {mode}
Завершена: {date}
Артефакты: {artifacts}

## table_header_active
ACTIVE задачи:

## table_header_columns
| ID  | Название       | Стадия         | Прогресс  | Продолжить с              |
|-----|----------------|----------------|-----------|---------------------------|

## warn_legacy_tasks_layout
⚠️ Старая раскладка: задачи лежат в `Tasks` в корне проекта. Она работает; переход на корень `Work` описан в разделе «Older layouts» в `docs/configuration.md` spine-toolkit.

## warn_walkthrough_stale
`Walkthrough.md` задачи {path} старше её записей ({files}). Обнови его по task-walkthrough → After Done или попроси обновить walkthrough.
