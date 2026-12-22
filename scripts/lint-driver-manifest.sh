#!/usr/bin/env bash
# Checks a driver plugin's manifest skill against the spine-toolkit driver contract.
# The doctrine, and the vocabulary duplicated below: conventions/driver-contract.md.
#
# The vocabulary lives here as a literal rather than being parsed out of the
# convention: a lint that reads its own specification accepts whatever the
# specification drifted into. driver-contract.test.bats is what holds the two
# copies together.
#
# Usage: lint-driver-manifest.sh <plugin-dir>
# Exit: 0 clean, 1 violations listed on stdout, 2 usage.
set -euo pipefail

plugin="${1:-}"
[ -n "$plugin" ] || { echo "usage: $0 <plugin-dir>" >&2; exit 2; }

python3 - "$plugin" <<'PY'
import json, os, re, sys

plugin = sys.argv[1]
manifest = os.path.join(plugin, "skills", "manifest", "SKILL.md")

VOCAB = set("""
launch stop install reset_state
ui_tree find assert screenshot video logs
tap type swipe gesture drag hold key
deeplink background permissions alerts push biometrics camera location
network_conditions viewport locale webview
a11y_audit visual_baseline performance
record_replay multi_device
""".split())

# The eight drivable surfaces. A second literal, hardcoded for the same reason VOCAB
# is: a lint that parses its own specification accepts whatever the specification
# drifted into. driver-contract.test.bats binds this copy to the convention's.
SURFACES = set("""
ios-simulator ios-device
android-emulator android-device
macos windows linux
browser
""".split())

violations = []
def bad(msg): violations.append(msg)

if not os.path.isfile(manifest):
    print(f"no manifest skill at {manifest}")
    sys.exit(1)

lines = open(manifest, encoding="utf-8").read().splitlines()

# Blocks are bounded by the next H2, the way the platform lint bounds its tables:
# an unbounded window reads the following block's rows as this one's and reports
# a malformed row the manifest never wrote.
def block(pred):
    out, inside = [], False
    for ln in lines:
        if ln.startswith("## "):
            inside = pred(ln)
            continue
        if inside:
            out.append(ln)
    return out

driver = block(lambda h: h.strip() == "## Driver")
targets = block(lambda h: h.strip() == "## Targets")

for name, present in (("Driver", any(l.strip() == "## Driver" for l in lines)),
                      ("Targets", any(l.strip() == "## Targets" for l in lines))):
    if not present:
        bad(f"missing block: {name}")

ns_rows = [l for l in driver if re.match(r"^namespace\s*=", l)]
names = []
if len(ns_rows) != 1:
    bad(f"expected exactly one 'namespace =' row in ## Driver, found {len(ns_rows)}")
else:
    names = [p.strip() for p in ns_rows[0].split("=", 1)[1].split(",")]
    if not any(names):
        bad("namespace row lists no name")
    seen_ns = set()
    for n in names:
        if not n:
            bad("empty element in the namespace list")
            continue
        if not re.fullmatch(r"[a-z][a-z0-9_-]*", n):
            bad(f"malformed namespace '{n}' (expected lowercase, starting with a letter)")
        if n in seen_ns:
            bad(f"namespace listed twice: {n}")
        seen_ns.add(n)

# Bare surface names, one per line. Order matters here: a row in the retired
# `target = ecosystem` grammar is caught first and reported, because silently taking
# its left half would let a manifest written against the old contract pass while
# meaning something else. Everything with whitespace after that is prose — a surface
# name is a single token, so this needs no rule about how prose may be capitalised.
declared = []
for l in targets:
    t = l.strip()
    if not t:
        continue
    if re.match(r"^[a-z][a-z0-9-]*[ \t]*=", t):
        bad(f"## Targets row carries a right-hand side (the retired 'target = ecosystem' "
            f"grammar); write the surface alone: {t}")
        continue
    if re.search(r"\s", t):
        continue
    if not re.fullmatch(r"[a-z][a-z0-9-]*", t):
        continue
    if t not in SURFACES:
        bad(f"target outside the surface vocabulary: {t}")
        continue
    if t in declared:
        bad(f"target declared twice (the second row is dead): {t}")
    declared.append(t)

if not declared:
    bad("## Targets declares no target")

# Capability blocks, keyed by the target in their heading.
cap_blocks, current = {}, None
for ln in lines:
    if ln.startswith("## "):
        m = re.fullmatch(r"##\s+Capabilities:\s*(\S+)\s*", ln)
        current = m.group(1) if m else None
        if current is not None and current in cap_blocks:
            bad(f"two capabilities blocks for one target: {current}")
        if current is not None:
            cap_blocks.setdefault(current, [])
        continue
    # Every token here is read as a capability, which is why the contract forbids prose
    # in these blocks: a sentence would be reported word by word.
    if current is not None:
        cap_blocks[current] += ln.split()

if not cap_blocks:
    bad("no '## Capabilities: <target>' block")

for t in cap_blocks:
    if t not in declared:
        bad(f"capabilities block for a target '## Targets' does not declare: {t}")
for t in declared:
    if t not in cap_blocks:
        bad(f"declared target with no capabilities block: {t}")

for t, caps in cap_blocks.items():
    for c in caps:
        if c not in VOCAB:
            bad(f"capability outside the vocabulary, in '{t}': {c}")
    seen = set()
    for c in caps:
        if c in seen:
            bad(f"capability listed twice in '{t}': {c}")
        seen.add(c)

# plugin.json: a name to be addressed by, and a constraint that actually constrains.
pj = os.path.join(plugin, ".claude-plugin", "plugin.json")
try:
    data = json.load(open(pj, encoding="utf-8"))
except Exception as e:
    bad(f"cannot read {pj}: {e}")
    data = None

if isinstance(data, dict):
    if not isinstance(data.get("name"), str) or not data["name"]:
        bad(f'cannot read a top-level "name" from {pj}')
    deps = data.get("dependencies")
    if not isinstance(deps, list) or not deps:
        bad("plugin.json declares no dependencies; core must be one of them")
    else:
        core = [d for d in deps if isinstance(d, dict) and d.get("name") == "spine-toolkit"]
        if any(isinstance(d, str) for d in deps):
            bad("string-form dependency is not permitted (it constrains nothing); use "
                '{"name": ..., "version": ...}')
        if not core:
            bad("plugin.json declares no object-form dependency on spine-toolkit")
        elif not core[0].get("version"):
            bad("the spine-toolkit dependency carries no version range")

# .mcp.json: the server a driver ships (multi-llm milestone 4). Each key is how the server is
# reached in Codex and in a client's own config, plugin_<plugin>_<key> is how Claude Code names a
# plugin's server — both belong in namespace, or the resolver never finds the tools. The package
# npx runs carries an exact version: the manifest's capabilities were checked against one.
mcp_path = os.path.join(plugin, ".mcp.json")
pinned = []   # the packages npx runs for the servers in .mcp.json, kept for the ## Daemons status check
if os.path.isfile(mcp_path):
    try:
        mcp = json.load(open(mcp_path, encoding="utf-8"))
    except Exception as e:
        bad(f"cannot read {mcp_path}: {e}")
        mcp = None
    servers = mcp.get("mcpServers", mcp) if isinstance(mcp, dict) else None
    if mcp is not None and not isinstance(servers, dict):
        bad(".mcp.json: expected an object of servers")
        servers = None
    plugin_name = data.get("name") if isinstance(data, dict) else None
    exact = re.compile(r"^(@[^/@\s]+/)?[^/@\s]+@\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$")
    for key, srv in (servers or {}).items():
        if key not in names:
            bad(f".mcp.json server '{key}' is not in namespace")
        if plugin_name:
            form = f"plugin_{plugin_name}_{key}"
            if form not in names:
                bad(f".mcp.json server '{key}': namespace lacks its Claude Code plugin form '{form}'")
        env = srv.get("env") if isinstance(srv, dict) else None
        for var, val in (env or {}).items() if isinstance(env, dict) else ():
            if isinstance(val, str) and "${" in val:
                bad(f".mcp.json server '{key}': env {var} is a ${{…}} reference, which Codex passes literally; "
                    f"pass the variable by name in env_vars instead")
        if isinstance(srv, dict) and srv.get("command") == "npx":
            pkg = next((a for a in srv.get("args", []) if isinstance(a, str) and not a.startswith("-")), None)
            if pkg is None or not exact.match(pkg):
                bad(f".mcp.json server '{key}': '{pkg}' does not pin an exact version")
            if pkg is not None:
                pinned.append(pkg)
    # The resolver takes the first prefix as the server key (conventions/driver-contract.md).
    if servers and names and names[0] not in servers:
        bad(f"namespace must start with a .mcp.json server key, not '{names[0]}'")

# ## Daemons (optional): the processes the server keeps between calls. Rows are `key = value`;
# a line without one at its start is prose, as in ## Driver. Only the first block is read, so a
# second one is reported and not merged into the rules.
daemon_heads = [l for l in lines if l.strip() == "## Daemons"]
if daemon_heads:
    if len(daemon_heads) > 1:
        bad("two ## Daemons blocks")
    inside, seen_block, rows = False, False, []
    for ln in lines:
        if ln.startswith("## "):
            if ln.strip() == "## Daemons":
                if seen_block:
                    break
                inside = seen_block = True
            else:
                inside = False
            continue
        m = re.match(r"^([a-z][a-z0-9_-]*)[ \t]*=(.*)$", ln) if inside else None
        if m:
            rows.append((m.group(1), m.group(2).strip()))
    for key in dict.fromkeys(k for k, _ in rows):
        if key not in ("process", "ends", "status"):
            bad(f"unknown row in ## Daemons: {key}")
    procs = [v for k, v in rows if k == "process"]
    ends = [v for k, v in rows if k == "ends"]
    status = [v for k, v in rows if k == "status"]
    if not procs:
        bad("## Daemons lists no process")
    for v in procs:
        if len(v) < 12:
            bad(f"process pattern shorter than 12 characters: {v}")
    if len(ends) != 1:
        bad(f"expected exactly one 'ends =' row in ## Daemons, found {len(ends)}")
    elif ends[0] not in ("session", "kill"):
        bad(f"ends outside session, kill: {ends[0]}")
    if len(status) > 1:
        bad("## Daemons lists two status rows")
    if status and ends != ["session"]:
        bad("status is read only with ends = session")
    # A status that runs a package through npx runs the one .mcp.json pins: another version
    # would fetch a second copy of the server, which is not what the user installed.
    if status and status[0].split()[:1] == ["npx"] and pinned:
        ran = next((a for a in status[0].split()[1:] if not a.startswith("-")), None)
        if ran is not None and ran not in pinned:
            bad(f"status runs {ran}, .mcp.json pins {', '.join(pinned)}")

for v in violations:
    print(v)
sys.exit(1 if violations else 0)
PY

echo "driver manifest OK: $plugin"
