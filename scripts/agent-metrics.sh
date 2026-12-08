#!/usr/bin/env bash
set -euo pipefail

# The only file in this repo that knows where Claude Code keeps its run state
# and agent transcripts. Those paths are not a public contract: when they move,
# this script is the whole blast radius.

usage() {
  cat <<'USAGE'
usage: agent-metrics.sh [--session <id>] [--run <wf_id>] [--task <id>] [--all]
                        [--project-sessions] [--live-action <action>]
                        [--format json|md|panel]

  --project-sessions  with --task, gather the task's runs from every session
                      of the project, not only the latest one
  --live-action       the action of a run of this session still in flight: it
                      has no state file to carry args.action yet, so a Done
                      stage measuring its own fix-review run names it here
USAGE
}

session=""
run=""
task=""
all=0
project_sessions=0
format="json"
live_action=""

# Without this guard `shift 2` on a valueless flag trips set -e and exits 1 in
# silence, which is the one failure mode the argument contract forbids.
need_value() {
  [ "$#" -ge 2 ] || { echo "agent-metrics: missing value for $1" >&2; exit 2; }
}

while [ $# -gt 0 ]; do
  case "$1" in
    --session) need_value "$@"; session="$2"; shift 2 ;;
    --run)     need_value "$@"; run="$2"; shift 2 ;;
    --task)    need_value "$@"; task="$2"; shift 2 ;;
    --format)  need_value "$@"; format="$2"; shift 2 ;;
    --live-action) need_value "$@"; live_action="$2"; shift 2 ;;
    --all)     all=1; shift ;;
    --project-sessions) project_sessions=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "agent-metrics: unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

case "$format" in
  json|md|panel) ;;
  *) echo "agent-metrics: unknown format: $format" >&2; exit 2 ;;
esac

if ! command -v python3 >/dev/null 2>&1; then
  echo "agent-metrics: python3 not found — telemetry unavailable" >&2
  exit 2
fi

session="${session:-${CLAUDE_CODE_SESSION_ID:-}}"
config_dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"

python3 - "$config_dir" "$session" "$run" "$task" "$format" "$all" "$project_sessions" "$live_action" <<'PY'
import glob, json, os, re, sys

CONFIG_DIR, SESSION, RUN_FILTER, TASK_FILTER, FORMAT, WANT_ALL, PROJECT_SESSIONS, LIVE_ACTION = sys.argv[1:9]
WANT_ALL = WANT_ALL == "1"
# Without --task there is no one task to follow across sessions, so the flag changes nothing.
PROJECT_SESSIONS = PROJECT_SESSIONS == "1" and bool(TASK_FILTER)

GLYPH = {"done": "✅", "running": "🔄", "error": "❌",
         "queued": "⬜", "todo": "⬜", "unknown": "⬜"}


def human_tokens(value):
    if not value:
        return "—"
    if value >= 1000000:
        return "%.1fM" % (value / 1000000.0)
    if value >= 1000:
        return "%.1fk" % (value / 1000.0)
    return str(value)


def human_time(value):
    if not value:
        return "—"
    total = int(value // 1000)
    if total < 60:
        return "%ds" % total
    minutes, seconds = divmod(total, 60)
    if minutes < 60:
        return "%dm %02ds" % (minutes, seconds)
    hours, minutes = divmod(minutes, 60)
    return "%dh %02dm %02ds" % (hours, minutes, seconds)


def text_fields(record):
    # The JSON consumer would otherwise format milliseconds itself and drift
    # from what the panel shows for the same run.
    return {"outText": human_tokens(record["out"]),
            "ctxText": human_tokens(record["ctx"]),
            "cacheWriteText": human_tokens(record["cacheWrite"]),
            "cacheReadText": human_tokens(record["cacheRead"]),
            "elapsedText": human_time(record["elapsedMs"])}


def short(agent_type):
    return (agent_type or "—").split(":")[-1]


def tuning_label(model, effort):
    return " ".join(part for part in (model, effort) if part) or "—"


def short_model(model):
    # Panel width is tight; drop the claude- prefix and a trailing -YYYYMMDD pin date, never the effort.
    model = re.sub(r"^claude-", "", model or "")
    return re.sub(r"-\d{8}$", "", model)


def phase_totals(mine):
    # A stage runs read-plan, its phases and the walkthrough on different models, so its report
    # folds every agent rather than quoting whichever came first.
    tuning = []
    for agent in mine:
        pair = next((t for t in tuning if (t["model"], t["effort"]) == (agent["model"], agent["effort"])), None)
        if pair is None:
            pair = {"model": agent["model"], "effort": agent["effort"], "agents": 0}
            tuning.append(pair)
        pair["agents"] += 1
    totals = {"agents": len(mine), "tuning": tuning,
              "out": sum(a["out"] for a in mine),
              "reqs": sum(a["reqs"] for a in mine),
              "cacheWrite": sum(a["cacheWrite"] for a in mine),
              "cacheRead": sum(a["cacheRead"] for a in mine),
              "tools": sum(a["tools"] or 0 for a in mine),
              "ctx": max([a["ctx"] or 0 for a in mine] or [0]),
              "elapsedMs": sum(a["elapsedMs"] or 0 for a in mine) or None}
    totals.update(text_fields(totals))
    totals["tuningText"] = " + ".join(
        tuning_label(t["model"], t["effort"]) + (" ×%d" % t["agents"] if t["agents"] > 1 else "")
        for t in tuning) or "—"
    return totals


def render_md(doc):
    if not doc["runs"]:
        return doc.get("reason") or "no runs found"
    lines = []
    for run in doc["runs"]:
        head = run["workflow"] or run["runId"] or "direct dispatch"
        if run["task_id"]:
            head = "%s · task %s" % (head, run["task_id"])
        lines += ["**%s** — %s · %s" % (head, run["status"] or "—",
                                        human_time(run["elapsedMs"])),
                  "",
                  "| Stage | Agent | Tuning | reqs | out | ctx | cache-w | cache-r | tools | time |",
                  "|---|---|---|---|---|---|---|---|---|---|"]
        for agent in run["agents"]:
            lines.append("| %s | %s | %s | %s | %s | %s | %s | %s | %s | %s |" % (
                agent["phase"] or "—", short(agent["agentType"]), agent["tuningText"],
                agent["reqs"], human_tokens(agent["out"]), human_tokens(agent["ctx"]),
                agent["cacheWriteText"], agent["cacheReadText"],
                agent["tools"] or 0, human_time(agent["elapsedMs"])))
        lines.append("")
    totals = doc["totals"]
    lines.append("%d agents · %s out · %s" % (
        totals["agents"], human_tokens(totals["out"]), human_time(totals["elapsedMs"])))
    if totals["total"]:
        lines.append("%s total · %s cache-read · %s cache-write · %s in" % (
            human_tokens(totals["total"]), human_tokens(totals["cacheRead"]),
            human_tokens(totals["cacheWrite"]), human_tokens(totals["in"])))
    return "\n".join(lines)


def render_panel(doc):
    if not doc["runs"]:
        return doc.get("reason") or "no runs found"
    lines = []
    for run in doc["runs"]:
        head = " · ".join(part for part in [
            "task %s" % run["task_id"] if run["task_id"] else None,
            run["workflow"] or run["runId"] or "direct dispatch",
            run["status"], human_time(run["elapsedMs"])] if part)
        lines += [head, ""]
        for agent in run["agents"]:
            tail = "  %s" % agent["lastTool"] if agent["state"] == "running" and agent["lastTool"] else ""
            lines.append("  %s %-12s %-18s %-24s %7s out · %7s ctx · %3s tools · %8s%s" % (
                GLYPH.get(agent["state"], "⬜"), (agent["phase"] or "—")[:12],
                short(agent["agentType"])[:18],
                tuning_label(short_model(agent["model"]), agent["effort"]), human_tokens(agent["out"]),
                human_tokens(agent["ctx"]), agent["tools"] or 0,
                human_time(agent["elapsedMs"]), tail))
        for phase in run["phases"]:
            if not any(a["phase"] == phase["title"] for a in run["agents"]):
                lines.append("  %s %-12s" % (GLYPH.get(phase["state"], "⬜"),
                                             (phase["title"] or "")[:12]))
        lines.append("")
    totals = doc["totals"]
    lines.append("  %d agents · %s out · %s" % (
        totals["agents"], human_tokens(totals["out"]), human_time(totals["elapsedMs"])))
    if totals["total"]:
        lines.append("  %s total · %s cache-read · %s cache-write · %s in" % (
            human_tokens(totals["total"]), human_tokens(totals["cacheRead"]),
            human_tokens(totals["cacheWrite"]), human_tokens(totals["in"])))
    return "\n".join(lines)


def emit(doc):
    if FORMAT == "json":
        print(json.dumps(doc, ensure_ascii=False))
    elif FORMAT == "md":
        print(render_md(doc))
    else:
        print(render_panel(doc))
    sys.exit(0)


def empty(reason):
    emit({"session": SESSION or None, "runs": [], "totals": None, "reason": reason})


def slug(path):
    return re.sub(r"[^A-Za-z0-9]", "-", path)


SESSION_ID_RE = re.compile(r"^[0-9a-f-]{36}$")


def looks_like_session(path):
    # A project directory's children are not all sessions — e.g. `memory/`
    # sits alongside them. A session either has session-id shape or holds
    # the run-state subdirectories this script actually reads.
    if SESSION_ID_RE.match(os.path.basename(path)):
        return True
    return (os.path.isdir(os.path.join(path, "workflows"))
            or os.path.isdir(os.path.join(path, "subagents")))


def project_sessions(here):
    return [p for p in glob.glob(os.path.join(here, "*"))
            if os.path.isdir(p) and looks_like_session(p)]


def session_dir():
    projects = os.path.join(CONFIG_DIR, "projects")
    if SESSION:
        hits = [p for p in glob.glob(os.path.join(projects, "*", SESSION))
                if os.path.isdir(p)]
        return hits[0] if hits else None
    dirs = project_sessions(os.path.join(projects, slug(os.getcwd())))
    return max(dirs, key=os.path.getmtime) if dirs else None


sess = session_dir()
if not sess:
    empty("session directory not found")

import time, calendar


def load_jsonl(path):
    # The last line can be half-written: the file is appended to as we read it.
    rows = []
    try:
        with open(path, encoding="utf-8") as fh:
            for line in fh:
                line = line.strip()
                if not line:
                    continue
                try:
                    rows.append(json.loads(line))
                except ValueError:
                    continue
    except OSError:
        pass
    return rows


def ms(stamp):
    try:
        return calendar.timegm(time.strptime(stamp[:19], "%Y-%m-%dT%H:%M:%S")) * 1000
    except (TypeError, ValueError):
        return None


def transcript(path):
    tools = ctx = 0
    model = first = last = None
    effort = None
    # A request writes one row per content block, each repeating its input usage; the last
    # row carries the final output count. A row with neither id stands for itself.
    requests = {}
    for n, row in enumerate(load_jsonl(path)):
        stamp = row.get("timestamp")
        if stamp:
            first = first or stamp
            last = stamp
        if row.get("type") != "assistant":
            continue
        message = row.get("message") or {}
        model = message.get("model") or model
        effort = row.get("effort") or effort
        usage = message.get("usage") or {}
        key = row.get("requestId") or message.get("id") or n
        requests[key] = usage or requests.get(key) or {}
        # Context is the size of the last request, not a sum over requests.
        ctx = (usage.get("input_tokens", 0)
               + usage.get("cache_creation_input_tokens", 0)
               + usage.get("cache_read_input_tokens", 0)) or ctx
        for block in message.get("content") or []:
            if isinstance(block, dict) and block.get("type") == "tool_use":
                tools += 1
    def total(key):
        return sum(usage.get(key) or 0 for usage in requests.values())
    return {"out": total("output_tokens"), "ctx": ctx, "tools": tools, "model": model,
            "effort": effort, "reqs": len(requests), "inTok": total("input_tokens"),
            "cacheWrite": total("cache_creation_input_tokens"),
            "cacheRead": total("cache_read_input_tokens"),
            "first": ms(first), "last": ms(last)}


def meta_type(run_dir, agent_id):
    meta = load_json(os.path.join(run_dir, "agent-%s.meta.json" % agent_id)) or {}
    return meta.get("agentType")


def journal(run_dir):
    started, results = [], {}
    for row in load_jsonl(os.path.join(run_dir, "journal.jsonl")):
        agent_id = row.get("agentId")
        if row.get("type") == "started" and agent_id not in started:
            started.append(agent_id)
        elif row.get("type") == "result":
            results[agent_id] = row.get("result") or {}
    return started, results


def load_json(path):
    try:
        with open(path, encoding="utf-8") as fh:
            return json.load(fh)
    except (OSError, ValueError):
        return None


def epoch(value):
    # startTime and startedAt are epoch ms in every sample seen; a string is
    # tolerated so a format change degrades to "no time" instead of a crash.
    return int(value) if isinstance(value, (int, float)) else None


def now_ms():
    return int(time.time() * 1000)


def agent_record(run_dir, agent_id, rec, state):
    rec = rec or {}
    seen = transcript(os.path.join(run_dir, "agent-%s.jsonl" % agent_id))
    started_ms = epoch(rec.get("startedAt")) or seen["first"]
    elapsed = rec.get("durationMs")
    if elapsed is None:
        started = epoch(rec.get("startedAt"))
        last_progress = epoch(rec.get("lastProgressAt"))
        # lastProgressAt is the agent's last sign of life. Preferring it over
        # now - startedAt means a killed-but-still-"running" agent reports how
        # long it actually worked, not how long it has sat dead — with no
        # need to know which state names count as terminal.
        if started and last_progress:
            elapsed = last_progress - started
        elif state == "running" and started:
            elapsed = now_ms() - started
        elif seen["first"] and seen["last"]:
            elapsed = seen["last"] - seen["first"]
    record = {
        "agentId": agent_id,
        "agentType": rec.get("agentType") or meta_type(run_dir, agent_id),
        "phase": rec.get("phaseTitle"),
        "model": rec.get("model") or seen["model"],
        "effort": seen["effort"],
        "state": state,
        "out": seen["out"],
        "reqs": seen["reqs"],
        "ctx": rec.get("tokens") or seen["ctx"],
        "inTok": seen["inTok"],
        "cacheWrite": seen["cacheWrite"],
        "cacheRead": seen["cacheRead"],
        "tools": rec.get("toolCalls") or seen["tools"],
        "elapsedMs": elapsed,
        "startedMs": started_ms,
        "lastTool": rec.get("lastToolName"),
        "artifact": None,
        "summary": None,
    }
    record.update(text_fields(record))
    record["tuningText"] = tuning_label(record["model"], record["effort"])
    return record


def span_fields(span):
    return {"spanMs": span, "spanText": human_time(span) if span is not None else None}


def on_clock(agent):
    return (isinstance(agent.get("startedMs"), (int, float))
            and isinstance(agent.get("elapsedMs"), (int, float)))


def wall_span(mine):
    # Wall-clock time of one run's stage: parallel agents overlap, so their summed
    # elapsedMs overstates it. An agent with no start or no elapsed has no place on the clock;
    # phase_states counts it in untimed, since the span then leaves its time out.
    timed = [(a["startedMs"], a["startedMs"] + a["elapsedMs"]) for a in mine if on_clock(a)]
    if not timed:
        return None
    return int(max(end for _, end in timed) - min(start for start, _ in timed))


def phase_states(phases, agents):
    out = []
    for phase in phases:
        mine = [a for a in agents if a.get("phase") == phase.get("title")]
        if any(a["state"] == "running" for a in mine):
            state = "running"
        elif mine and all(a["state"] in ("done", "error") for a in mine):
            state = "done"
        else:
            state = "todo"
        row = dict(phase, state=state, **phase_totals(mine))
        row.update(span_fields(wall_span(mine)))
        row["untimed"] = sum(1 for a in mine if not on_clock(a))
        out.append(row)
    return out


def normalize_state(raw):
    # The runtime's own state vocabulary is not ours and is not a contract.
    return {"progress": "running", "in_progress": "running",
            "queued": "queued"}.get(raw, raw)


def run_action(wf):
    args = wf.get("args")
    action = args.get("action") if isinstance(args, dict) else None
    return action if isinstance(action, str) else None


def build_run(sess, wf):
    run_id = wf.get("runId") or ""
    run_dir = os.path.join(sess, "subagents", "workflows", run_id)
    progress = wf.get("workflowProgress") or []

    agents = [agent_record(run_dir, r.get("agentId"), r,
                           normalize_state(r.get("state") or "unknown"))
              for r in progress if r.get("type") == "workflow_agent"]

    started, results = journal(run_dir)
    if not agents:
        agents = [agent_record(run_dir, agent_id, None,
                               "done" if agent_id in results else "running")
                  for agent_id in started]
    for agent in agents:
        result = results.get(agent["agentId"])
        if result:
            agent["artifact"] = result.get("artifact_path")
            agent["summary"] = result.get("summary")

    phases = [{"index": p.get("index"), "title": p.get("title")}
              for p in progress if p.get("type") == "workflow_phase"]
    if not phases:
        phases = [{"index": i + 1, "title": (p or {}).get("title")}
                  for i, p in enumerate(wf.get("phases") or [])]

    status = wf.get("status")
    if status is None:
        status = "running" if any(a["state"] == "running" for a in agents) else "done"

    elapsed = wf.get("durationMs")
    if elapsed is None and epoch(wf.get("startTime")):
        elapsed = now_ms() - epoch(wf["startTime"])
    if elapsed is None:
        agent_elapsed = [a["elapsedMs"] for a in agents if a["elapsedMs"] is not None]
        elapsed = max(agent_elapsed) if agent_elapsed else None

    return {
        "runId": run_id,
        "workflow": wf.get("workflowName"),
        "task_id": (wf.get("args") or {}).get("task_id"),
        "action": run_action(wf),
        "status": status,
        "elapsedMs": elapsed,
        "phases": phase_states(phases, agents),
        "agents": agents,
    }


TASK_LINE_RE = re.compile(r'^Task id: (\S+) — profile (\S+), stage ([^.\n]+)\.$', re.M)


def first_prompt(path):
    # Only the first line: it is always the dispatch prompt, and a transcript can be long.
    try:
        with open(path, encoding="utf-8") as fh:
            row = json.loads(fh.readline())
    except (OSError, ValueError):
        return None
    content = (row.get("message") or {}).get("content")
    return content if row.get("type") == "user" and isinstance(content, str) else None


def recover_from_prompt(run_dir, run):
    # A run still in flight has no state file. But spine-toolkit writes its agents'
    # prompts itself (workflows/profile-*.js), so parsing its own text back out is safe.
    for agent in run["agents"]:
        text = first_prompt(os.path.join(run_dir, "agent-%s.jsonl" % agent["agentId"]))
        match = text and TASK_LINE_RE.search(text)
        if not match:
            continue
        run["task_id"] = run["task_id"] or match.group(1)
        run["workflow"] = run["workflow"] or "profile-" + match.group(2).lower()
        agent["phase"] = agent["phase"] or match.group(3)
    return run


def task_labels(main_transcript):
    """Maps agentId -> the dispatch call that spawned it, through the tool_use id.

    The dispatch tool is named "Agent" on current Claude Code and "Task" on
    older versions; both are accepted.
    """
    calls, links = {}, {}
    for row in load_jsonl(main_transcript):
        for block in ((row.get("message") or {}).get("content") or []):
            if not isinstance(block, dict):
                continue
            if block.get("type") == "tool_use" and block.get("name") in ("Agent", "Task"):
                calls[block.get("id")] = block.get("input") or {}
            elif block.get("type") == "tool_result":
                found = re.search(r"agentId: ([0-9a-f]+)",
                                  json.dumps(block.get("content") or "", ensure_ascii=False))
                if found:
                    links[found.group(1)] = block.get("tool_use_id")
    return {agent_id: calls.get(use_id) or {} for agent_id, use_id in links.items()}


def method_b_run(sess):
    directory = os.path.join(sess, "subagents")
    labels = task_labels(sess + ".jsonl")
    agents = []
    for path in sorted(glob.glob(os.path.join(directory, "agent-*.jsonl"))):
        agent_id = os.path.basename(path)[len("agent-"):-len(".jsonl")]
        call = labels.get(agent_id) or {}
        # No journal here: a transcript touched seconds ago is still being written.
        fresh = (now_ms() - int(os.path.getmtime(path) * 1000)) < 30000
        agent = agent_record(directory, agent_id, None, "running" if fresh else "done")
        agent["agentType"] = agent["agentType"] or call.get("subagent_type")
        agent["phase"] = call.get("description")
        agents.append(agent)
    if not agents:
        return None
    status = "running" if any(a["state"] == "running" for a in agents) else "done"
    elapsed = max((a["elapsedMs"] for a in agents if a["elapsedMs"] is not None),
                  default=None)
    return {"runId": None, "workflow": None, "task_id": None, "action": None, "status": status,
            "elapsedMs": elapsed, "phases": [], "agents": agents}


def fold_group(group):
    # Manual mode dispatches one workflow run per stage, so a task's phase list is
    # only true once its runs are folded together — a lone run just folds to itself.
    if len(group) == 1:
        return group[0]
    agents = [a for run in group for a in run["agents"]]
    base = next((run["phases"] for run in group if run["phases"]), [])
    raw_phases = [{"index": p.get("index"), "title": p.get("title")} for p in base]
    running = any(a["state"] == "running" for a in agents)
    phases = phase_states(raw_phases, agents)
    # A stage's span is summed run by run: from the first start to the last finish
    # across runs would count the owner's wait between them as the stage's time.
    for phase in phases:
        spans = [p["spanMs"] for run in group for p in run["phases"]
                 if p.get("title") == phase["title"] and p.get("spanMs") is not None]
        phase.update(span_fields(sum(spans) if spans else None))
    actions = set(run.get("action") for run in group)
    return {
        "runId": None,
        "workflow": next((run["workflow"] for run in group if run["workflow"]), None),
        "task_id": group[0]["task_id"],
        "action": actions.pop() if len(actions) == 1 else None,
        "status": "running" if running else group[-1]["status"],
        "elapsedMs": sum(run["elapsedMs"] or 0 for run in group) or None,
        "phases": phases,
        "agents": agents,
    }


def merge_by_task(runs):
    # A null task_id never joins another run, even another null one — each stays solo.
    order, buckets = [], {}
    for i, run in enumerate(runs):
        key = run["task_id"] if run["task_id"] is not None else ("solo", i)
        if key not in buckets:
            buckets[key] = []
            order.append(key)
        buckets[key].append(run)
    return [fold_group(buckets[key]) for key in order]


# The code-changing stage of each profile: FEATURE and EPIC Execute, BUG Fix, REFACTOR Refactor,
# TEST Write, QUICK Edit. It is workflow-src/prelude.js's CODE_STAGES, and
# scripts/lint-workflows.sh fails when the two differ.
CODE_STAGES = ("Fix", "Execute", "Refactor", "Write", "Edit")
# The stages whose runs stop at a gate of the run forecast in manual mode.
GATE_STAGES = CODE_STAGES + ("Validation", "Review")


# The format is not a contract (P8): a shape neither this script nor its
# fixtures anticipated must degrade to an empty result, not a traceback.
def task_totals(runs):
    # What a Done stage turns into the actual figure of a run forecast. A fix-review
    # round is counted apart, so a stage re-run by it does not inflate the stage.
    stage_spans, fix_rounds, fix_span, gate_runs = {}, 0, 0, 0
    # A stage with an agent off the clock has a span short of its time, in a fix round too.
    untimed = {}
    for run in runs:
        for phase in run["phases"]:
            if phase.get("untimed") and phase.get("title") is not None:
                untimed[phase["title"]] = untimed.get(phase["title"], 0) + phase["untimed"]
        timed = [p for p in run["phases"] if p.get("spanMs") is not None]
        # In manual each run that reaches the code stage, Validation or Review stops at a gate;
        # a Research or Plan run is not one of the forecast's gates.
        if any(p.get("title") in GATE_STAGES and p.get("agents") for p in run["phases"]):
            gate_runs += 1
        if run.get("action") == "fix-review":
            if any(p.get("title") in CODE_STAGES and p.get("agents") for p in run["phases"]):
                fix_rounds += 1
            fix_span += sum(p["spanMs"] for p in timed)
            continue
        for phase in timed:
            if phase.get("title") is not None:
                stage_spans[phase["title"]] = stage_spans.get(phase["title"], 0) + phase["spanMs"]
    return {"runs": len(runs), "gateRuns": gate_runs, "stageSpans": stage_spans,
            "fixRounds": fix_rounds, "fixSpanMs": fix_span, "untimedStages": untimed}


def session_runs(sess, live_action=None):
    """Every run of one session as (state-file mtime, run), oldest first.

    live_action is the action of a run with no state file yet: in auto a fix-review
    round runs through Done in one run, and Done measures it while it is still live.
    """
    finished = {}
    for path in sorted(glob.glob(os.path.join(sess, "workflows", "wf_*.json"))):
        wf = load_json(path)
        if wf and wf.get("runId"):
            finished[wf["runId"]] = (wf, path)

    # The state file lands only when a run ends; a run still in flight has no
    # workflows/wf_*.json yet, so its live subagents/workflows/<rid> dir counts too.
    live_root = os.path.join(sess, "subagents", "workflows")
    live_ids = [os.path.basename(p) for p in glob.glob(os.path.join(live_root, "wf_*"))
                if os.path.isdir(p)]

    def run_mtime(rid):
        if rid in finished:
            return os.path.getmtime(finished[rid][1])
        return os.path.getmtime(os.path.join(live_root, rid))

    run_ids = sorted(set(finished) | set(live_ids), key=run_mtime)
    def live_state(rid):
        return {"runId": rid, "args": {"action": live_action}} if live_action else {"runId": rid}

    runs = [build_run(sess, finished[rid][0] if rid in finished else live_state(rid))
            for rid in run_ids]
    for rid, run in zip(run_ids, runs):
        recover_from_prompt(os.path.join(sess, "subagents", "workflows", rid), run)
        if not run["phases"]:
            # No wf_*.json yet to name the phases: fall back to the stages recovered
            # onto the agents themselves, in the order they first appear.
            titles = list(dict.fromkeys(a["phase"] for a in run["agents"] if a["phase"]))
            run["phases"] = phase_states(
                [{"index": i + 1, "title": t} for i, t in enumerate(titles)], run["agents"])
    return [(run_mtime(rid), run) for rid, run in zip(run_ids, runs)]


def all_session_runs(sess):
    # A task interrupted and continued in a new session leaves its runs in both.
    # One session whose state this script cannot read costs only its own runs, and is
    # named, so a figure built from the rest is never taken for the whole task.
    timed, skipped = [], []
    for other in project_sessions(os.path.dirname(sess)):
        try:
            timed += session_runs(other, LIVE_ACTION if other == sess else None)
        except Exception:
            if other == sess:
                raise
            skipped.append(os.path.basename(other))
    return [run for _, run in sorted(timed, key=lambda pair: pair[0])], sorted(skipped)


try:
    skipped_sessions = []
    if PROJECT_SESSIONS:
        runs, skipped_sessions = all_session_runs(sess)
    else:
        runs = [run for _, run in session_runs(sess, LIVE_ACTION)]

    if RUN_FILTER:
        runs = [r for r in runs if r["runId"] == RUN_FILTER]
    if TASK_FILTER:
        runs = [r for r in runs if r["task_id"] == TASK_FILTER]
    if not (RUN_FILTER or TASK_FILTER) and (WANT_ALL or not runs):
        extra = method_b_run(sess)
        if extra:
            runs.append(extra)

    by_task = dict(task_totals(runs), skippedSessions=skipped_sessions) if TASK_FILTER else None
    runs = merge_by_task(runs)

    totals = {
        "agents": sum(len(r["agents"]) for r in runs),
        "out": sum(a["out"] for r in runs for a in r["agents"]),
        "in": sum(a["inTok"] for r in runs for a in r["agents"]),
        "cacheWrite": sum(a["cacheWrite"] for r in runs for a in r["agents"]),
        "cacheRead": sum(a["cacheRead"] for r in runs for a in r["agents"]),
        "elapsedMs": sum(r["elapsedMs"] or 0 for r in runs) or None,
    }
    totals["total"] = totals["in"] + totals["cacheWrite"] + totals["cacheRead"] + totals["out"]
    totals["outText"] = human_tokens(totals["out"])
    totals["inText"] = human_tokens(totals["in"])
    totals["cacheWriteText"] = human_tokens(totals["cacheWrite"])
    totals["cacheReadText"] = human_tokens(totals["cacheRead"])
    totals["totalText"] = human_tokens(totals["total"])
    totals["elapsedText"] = human_time(totals["elapsedMs"])
    if by_task is not None:
        totals.update(by_task)
    emit({"session": os.path.basename(sess), "runs": runs, "totals": totals, "reason": None})
except Exception:
    empty("could not parse run state")
PY
