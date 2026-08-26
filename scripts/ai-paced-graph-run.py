#!/usr/bin/env python3
"""ai-paced, graph strategy (ADR-0010) — the walker. TOOL-NEUTRAL, stdlib-only.

Reads specs/<spec>/graph.yml — a small topology layered OVER the existing tasks.md, never
replacing it — and walks it: resolves which nodes are ready (dependencies satisfied), dispatches
each ready node to the UNMODIFIED scripts/ai-paced-run.sh scoped to that node's task IDs via
TASK_ID_FILTER, and routes failures across `on: fail` edges, bounded by the same
max_fix_iterations knob loop mode already uses (run-modes.yml) — per edge, never resetting on
unrelated progress (methods/write-graph.md, Decision §6 of ADR-0010).

Every node's brain/gate/provenance is identical to loop mode — this file adds only topology
(dependency resolution, bounded parallel dispatch, conditional routing). It never reimplements
the gate or the brain call.

Zero third-party dependencies (ADR-0010 Decision §3): this includes a small parser for the
restricted graph.yml subset methods/write-graph.md defines — flat node/edge mappings with
scalar or flow-list (`[a, b]`) values only, no nested mappings, no block-style lists — NOT a
general-purpose YAML engine. A line outside that subset is a hard parse error (fail loud), never
a silent misparse.

"Reopening" a node after a routed failure means literally unchecking that node's own tasks in
tasks.md — the same file-is-the-state-of-record approach the rest of this project uses (no
parallel in-memory tracking of "this node needs rework"). The very next scoped run of
ai-paced-run.sh then sees open work and re-invokes the brain, through the exact same
next-unchecked-task mechanic loop mode already relies on.

A node counts as SUCCEEDED only when its dispatched ai-paced-run.sh process exits 0 — never
merely because its tasks are checked in tasks.md. This mirrors loop mode's own invariant (it
only exits 0 right after a same-iteration, freshly green gate check) and matters concretely: a
node can mark its tasks done and still exit non-zero (its gate stayed red after exhausting
fix attempts) — that node must stay eligible for a routed retry, not look "done" from a stale
checkbox. `succeeded` is in-memory and empty at every walker start; restarting after a crash
just re-verifies already-checked nodes cheaply (an immediate gate re-check, no brain calls
needed unless something has actually regressed) rather than trusting stale state.
"""

import os
import re
import subprocess
import sys
import time
from pathlib import Path

TASK_ID_RE = re.compile(r"T\d{3}")
TASK_LINE_RE = re.compile(r"^(?P<prefix>\s*-\s\[)(?P<mark>[ xX])(?P<suffix>\]\s*)(?P<id>T\d{3})\b")


# ---------------------------------------------------------------------------
# Restricted graph.yml parser — see the module docstring for the exact subset
# supported. Anything outside it is a GraphParseError, not a guess.
# ---------------------------------------------------------------------------

class GraphParseError(Exception):
    pass


class GraphError(Exception):
    """A structurally invalid graph — parsed fine, but violates a graph invariant."""


def _parse_scalar(v):
    v = v.strip()
    if len(v) >= 2 and v[0] == v[-1] and v[0] in ("'", '"'):
        return v[1:-1]
    return v


def _parse_value(v):
    v = v.strip()
    if v.startswith("[") and v.endswith("]"):
        inner = v[1:-1].strip()
        return [] if not inner else [_parse_scalar(x) for x in inner.split(",")]
    return _parse_scalar(v)


def _split_key_value(s, lineno):
    if ":" not in s:
        raise GraphParseError(f"line {lineno}: expected 'key: value', got: {s!r}")
    k, _, v = s.partition(":")
    return k.strip(), v


def parse_restricted_yaml(text, list_keys=("nodes", "edges")):
    """Parse the restricted YAML subset (see module docstring) into a dict. `list_keys` names which
    top-level keys hold a block-sequence of flat mappings — "nodes"/"edges" for graph.yml, "agents"
    for adapters/agents.yml (ADR-0011) — every other top-level key is a plain scalar. One parser,
    reused for both files, rather than a second subtly-different one."""
    result = {k: [] for k in list_keys}
    top_key = None          # a name in list_keys, or None (scalar top-level key just consumed)
    current_list = None     # points at result[top_key] while inside one
    current_item = None
    dash_indent = None
    item_key_indent = None

    def flush_item():
        nonlocal current_item
        if current_item is not None:
            current_list.append(current_item)
            current_item = None

    lines = text.splitlines()
    for lineno, raw in enumerate(lines, start=1):
        line = raw.split(" #", 1)[0] if " #" in raw else raw
        if raw.lstrip().startswith("#"):
            line = ""
        stripped = line.strip()
        if not stripped:
            continue
        indent = len(line) - len(line.lstrip(" "))

        if indent == 0:
            flush_item()
            current_list = None
            top_key = None
            dash_indent = None
            item_key_indent = None
            key, val = _split_key_value(stripped, lineno)
            if key in list_keys:
                top_key = key
                current_list = result[key]
            else:
                result[key] = _parse_value(val)
            continue

        if current_list is None:
            raise GraphParseError(
                f"line {lineno}: indented content outside {'/'.join(repr(k)+':' for k in list_keys)} — {raw!r}"
            )

        if stripped.startswith("- "):
            if dash_indent is None:
                dash_indent = indent
            elif indent != dash_indent:
                raise GraphParseError(f"line {lineno}: inconsistent list-item indentation")
            flush_item()
            current_item = {}
            item_key_indent = None
            key, val = _split_key_value(stripped[2:], lineno)
            current_item[key] = _parse_value(val)
            continue

        if current_item is None:
            raise GraphParseError(f"line {lineno}: key with no active list item — {raw!r}")
        if item_key_indent is None:
            item_key_indent = indent
        elif indent != item_key_indent:
            raise GraphParseError(f"line {lineno}: inconsistent key indentation within item")
        key, val = _split_key_value(stripped, lineno)
        current_item[key] = _parse_value(val)

    flush_item()
    return result


def parse_graph_yaml(text):
    return parse_restricted_yaml(text, list_keys=("nodes", "edges"))


def parse_agents_yaml(text):
    return parse_restricted_yaml(text, list_keys=("agents",))


def validate_graph(graph, known_agents=None):
    """Fail loud on anything a mis-authored graph.yml could get wrong. Returns nothing; raises
    GraphError with a specific, actionable message on any violation. `known_agents` (ADR-0011) — a
    set of names from adapters/agents.yml — is checked against, when given; omit it to skip agent
    validation (e.g. a caller that hasn't loaded the registry)."""
    nodes = graph.get("nodes") or []
    if not nodes:
        raise GraphError("graph.yml has no nodes")

    node_ids = set()
    task_owner = {}
    for n in nodes:
        nid = n.get("id")
        if not nid:
            raise GraphError("a node is missing 'id'")
        if nid in node_ids:
            raise GraphError(f"duplicate node id: '{nid}'")
        node_ids.add(nid)
        tasks = n.get("tasks") or []
        if not tasks:
            raise GraphError(f"node '{nid}' has no tasks")
        for t in tasks:
            if not TASK_ID_RE.fullmatch(t):
                raise GraphError(f"node '{nid}' has a task id that isn't Txxx-shaped: '{t}'")
            if t in task_owner:
                raise GraphError(
                    f"task {t} is claimed by both node '{task_owner[t]}' and '{nid}' — "
                    "a task belongs to exactly one node"
                )
            task_owner[t] = nid
        agent = n.get("agent")
        if agent and known_agents is not None and agent not in known_agents:
            raise GraphError(
                f"node '{nid}' names unknown agent '{agent}' — not in adapters/agents.yml"
            )

    for n in nodes:
        for dep in n.get("depends_on") or []:
            if dep not in node_ids:
                raise GraphError(f"node '{n['id']}' depends_on unknown node '{dep}'")

    edges = graph.get("edges") or []
    for e in edges:
        for key in ("from", "on", "to"):
            if not e.get(key):
                raise GraphError(f"an edge is missing '{key}'")
        if e["on"] != "fail":
            raise GraphError(f"unsupported edge condition '{e['on']}' — only 'fail' is supported")
        if e["from"] not in node_ids:
            raise GraphError(f"edge 'from' references unknown node '{e['from']}'")
        if e["to"] not in node_ids:
            raise GraphError(f"edge 'to' references unknown node '{e['to']}'")

    # The structural depends_on graph must be acyclic — routing edges (on: fail) are a SEPARATE
    # concern and are explicitly allowed to form a cycle (that's their purpose); they are bounded
    # by max_fix_iterations instead of forbidden outright.
    indeg = {nid: 0 for nid in node_ids}
    adj = {nid: [] for nid in node_ids}
    for n in nodes:
        for dep in n.get("depends_on") or []:
            adj[dep].append(n["id"])
            indeg[n["id"]] += 1
    queue = [nid for nid in node_ids if indeg[nid] == 0]
    visited = 0
    while queue:
        cur = queue.pop()
        visited += 1
        for nxt in adj[cur]:
            indeg[nxt] -= 1
            if indeg[nxt] == 0:
                queue.append(nxt)
    if visited != len(node_ids):
        raise GraphError(
            "the depends_on graph has a cycle — a structural dependency cycle is never allowed "
            "(that's what 'edges' with 'on: fail' is for, and it's bounded separately)"
        )


# ---------------------------------------------------------------------------
# tasks.md drives readiness bookkeeping for the internal ai-paced-run.sh loop of each
# dispatched node (its own next-unchecked-task mechanic, unmodified) — reopen_node() is the
# only place graph mode ever writes to it. It is deliberately NOT the signal for "did this node
# succeed" (see the module docstring) — that signal is the dispatched process's exit code.
# ---------------------------------------------------------------------------

def reopen_node(node, tasks_path):
    """Uncheck this node's own tasks in tasks.md. This IS what 'route a failure back to a node'
    means, concretely — no separate in-memory 'needs rework' state. The next scoped run of
    ai-paced-run.sh sees open work again and re-invokes the brain through the ordinary
    next-unchecked-task path, unmodified."""
    ids = set(node["tasks"])
    lines = Path(tasks_path).read_text().splitlines(keepends=True)
    changed = False
    for i, line in enumerate(lines):
        m = TASK_LINE_RE.match(line)
        if m and m.group("id") in ids and m.group("mark") != " ":
            lines[i] = (
                m.group("prefix") + " " + m.group("suffix") + m.group("id") + line[m.end("id"):]
            )
            changed = True
    if changed:
        Path(tasks_path).write_text("".join(lines))
    return changed


# ---------------------------------------------------------------------------
# run-modes.yml — reuse the SAME max_fix_iterations knob loop mode uses (ADR-0010
# Decision §6: no new config surface). Mirrors ai-paced-run.sh's own awk lookup exactly
# (first "ai-paced:" occurrence, then first "max_fix_iterations:" occurrence after it).
# ---------------------------------------------------------------------------

def read_max_fix_iterations(policy_path="run-modes.yml", default=5):
    try:
        lines = Path(policy_path).read_text().splitlines()
    except OSError:
        return default
    seen_ai_paced = False
    for line in lines:
        if not seen_ai_paced:
            if "ai-paced:" in line:
                seen_ai_paced = True
            continue
        m = re.search(r"max_fix_iterations:\s*(\d+)", line)
        if m:
            return int(m.group(1))
    return default


# ---------------------------------------------------------------------------
# git plumbing — same conventions ai-paced-run.sh uses (repo root, current branch).
# ---------------------------------------------------------------------------

def git_toplevel():
    out = subprocess.run(
        ["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True, check=True
    )
    return out.stdout.strip()


def git_branch():
    out = subprocess.run(
        ["git", "rev-parse", "--abbrev-ref", "HEAD"], capture_output=True, text=True
    )
    return out.stdout.strip() if out.returncode == 0 else "-"


# ---------------------------------------------------------------------------
# Named-agent registry (ADR-0011) — adapters/agents.yml, optional. A node's `agent:` field names an
# entry here; resolving it asks that entry's adapter script (in "resolve mode",
# AI_PACED_RESOLVE_ONLY=1) what its env would be, WITHOUT running anything — see either
# adapters/<tool>/run-ai-paced.sh's own resolve-mode block.
# ---------------------------------------------------------------------------

AGENT_ENV_KEYS = (
    "PROVENANCE_AGENT",
    "PROVENANCE_MODEL",
    "AI_PACED_BRAIN_IDLE_TIMEOUT",
    "AI_PACED_BRAIN_HARDCAP",
    "AI_PACED_AGENT_CMD",
)


def load_agent_registry(repo_root, path="adapters/agents.yml"):
    """Returns {name: {adapter, provider?, model?}}, or {} if the file doesn't exist — the registry
    is optional infrastructure (ADR-0011); no graph.yml naming an `agent` means it's never read."""
    full = Path(repo_root) / path
    if not full.is_file():
        return {}
    try:
        parsed = parse_agents_yaml(full.read_text())
    except GraphParseError as e:
        raise GraphError(f"adapters/agents.yml is invalid: {e}")
    registry = {}
    for a in parsed.get("agents") or []:
        name = a.get("name")
        if not name:
            raise GraphError("adapters/agents.yml has an agent with no 'name'")
        if name in registry:
            raise GraphError(f"adapters/agents.yml: duplicate agent name '{name}'")
        if not a.get("adapter"):
            raise GraphError(f"adapters/agents.yml: agent '{name}' has no 'adapter'")
        registry[name] = a
    return registry


def resolve_agent_env(agent_cfg, repo_root):
    """Ask the named agent's adapter (in resolve mode) what its env would be — two subprocess hops,
    not naive text parsing: the adapter prints `declare -x VAR="value"` lines (exactly reusable
    shell, safe with any content — quotes, newlines — that a hand-rolled KEY=VALUE parser would
    mangle); a second bash replays them via eval and dumps the result with `env -0` (NUL-delimited,
    unambiguous), which this function parses. Raises RuntimeError with the adapter's own stderr on
    failure (e.g. the CLI isn't installed, or the local model server isn't reachable)."""
    adapter = agent_cfg["adapter"]
    script = f"adapters/{adapter}/run-ai-paced.sh"
    env = os.environ.copy()
    env["AI_PACED_RESOLVE_ONLY"] = "1"
    if agent_cfg.get("provider"):
        env["PROVIDER"] = agent_cfg["provider"]
    if agent_cfg.get("model"):
        env["MODEL"] = agent_cfg["model"]
        if adapter == "claude-code":
            env["PROVENANCE_MODEL"] = agent_cfg["model"]

    resolved = subprocess.run(
        ["bash", script], cwd=repo_root, env=env, capture_output=True, text=True
    )
    if resolved.returncode != 0:
        raise RuntimeError(
            f"resolving agent '{agent_cfg.get('name', '?')}' via {script} failed: "
            f"{resolved.stderr.strip() or resolved.stdout.strip()}"
        )

    replay = subprocess.run(
        ["bash", "-c", 'eval "$(cat)"; env -0'],
        input=resolved.stdout, cwd=repo_root, env=env, capture_output=True, text=True,
    )
    values = {}
    for entry in replay.stdout.split("\0"):
        if "=" in entry:
            k, _, v = entry.partition("=")
            values[k] = v
    return {k: values[k] for k in AGENT_ENV_KEYS if k in values}


# ---------------------------------------------------------------------------
# Dispatch — every node is executed by the UNMODIFIED loop-mode script, scoped via
# TASK_ID_FILTER (ADR-0010 Decision §4). This file never reimplements gate/brain/provenance.
# ---------------------------------------------------------------------------

def resolve_node_agent(node, agents, repo_root):
    """Returns the env overrides for node['agent'], or {} if the node names none. Called
    synchronously for EVERY ready node in a dispatch round BEFORE any of that round's processes
    launch (see main()) — resolving agent B must never race a concurrently-running agent A's own
    read of a shared resource an adapter's resolve touches (e.g. opencode.json, merged not
    overwritten per ADR-0011, but still safest never written to while something might be reading it)."""
    agent_name = node.get("agent")
    if not agent_name:
        return {}
    return resolve_agent_env(agents[agent_name], repo_root)


def launch_node(node, repo_root, agent_env=None):
    env = os.environ.copy()
    env["TASK_ID_FILTER"] = ",".join(node["tasks"])
    if node.get("role"):
        # Both shipped adapters (adapters/claude-code, adapters/opencode) read this and prefix the
        # brain's prompt with it, deferred-expanded per node from AI_PACED_AGENT_CMD (built once,
        # globally, by the adapter) — see the ROLE_INSTRUCTION comment in either run-ai-paced.sh.
        env["AI_PACED_NODE_ROLE"] = node["role"]
    if agent_env:
        env.update(agent_env)  # per-node agent (ADR-0011) overrides the walker's own inherited default
    return subprocess.Popen(["bash", "scripts/ai-paced-run.sh"], cwd=repo_root, env=env)


def find_fail_edge(graph, node_id):
    for e in graph.get("edges") or []:
        if e["from"] == node_id:
            return e
    return None


# ---------------------------------------------------------------------------
# The walk
# ---------------------------------------------------------------------------

def main():
    try:
        repo_root = git_toplevel()
    except subprocess.CalledProcessError:
        print("⛔ not a git repository.", file=sys.stderr)
        return 2
    os.chdir(repo_root)
    branch = git_branch()

    graph_path = os.environ.get("GRAPH_FILE", f"specs/{branch}/graph.yml")
    tasks_path = os.environ.get("TASKS_FILE", f"specs/{branch}/tasks.md")

    if not os.path.isfile(graph_path):
        print(f"⛔ graph mode needs a topology: no graph.yml at '{graph_path}'.")
        print("   Use scripts/ai-paced-run.sh directly for loop mode, or author graph.yml (methods/write-graph.md).")
        return 4
    if not os.path.isfile(tasks_path):
        print(f"⛔ ai-paced needs an approved plan: no tasks.md at '{tasks_path}'.")
        return 4

    try:
        graph = parse_graph_yaml(Path(graph_path).read_text())
        agents = load_agent_registry(repo_root)
        validate_graph(graph, known_agents=set(agents))
    except (GraphParseError, GraphError) as e:
        print(f"⛔ graph.yml is invalid: {e}")
        return 2

    strategy = graph.get("strategy")
    if strategy and strategy != "graph":
        print(f"⚠ graph.yml has strategy: {strategy!r}, expected 'graph' — proceeding anyway "
              f"(plan.md is the authoritative place strategy is declared, ADR-0010 Decision §1).")

    nodes_by_id = {n["id"]: n for n in graph["nodes"]}
    max_fix_iterations = read_max_fix_iterations()
    max_parallel = int(os.environ.get("AI_PACED_GRAPH_MAX_PARALLEL", "4"))
    edge_counts = {}   # (from, to) -> traversal count. In-memory, per run, NEVER reset
                        # on unrelated progress (ADR-0010 Decision §6) — a specific edge
                        # cycling is a structural signal in its own right.
    running = {}         # node_id -> Popen
    succeeded = set()    # node_id, added ONLY when its process exits 0 — see module docstring

    print(
        f"▶ run mode: ai-paced (graph) — {graph_path}  (spec: {branch}, nodes: {len(nodes_by_id)}, "
        f"max_fix_iterations: {max_fix_iterations}, max_parallel: {max_parallel})"
    )

    while True:
        for nid in list(running):
            proc = running[nid]
            rc = proc.poll()
            if rc is None:
                continue
            del running[nid]
            print(f"  ◆ node '{nid}' finished — exit {rc}")

            if rc == 0:
                succeeded.add(nid)
                continue

            if rc in (3, 4):
                print(
                    f"⛔ node '{nid}' hit a mandatory human gate (exit {rc}) → escalate to a "
                    "human. (run-modes.yml — a routed 'on: fail' edge never bypasses this.)"
                )
                return rc

            edge = find_fail_edge(graph, nid)
            if edge is None:
                print(f"⛔ on_failure: node '{nid}' failed with no 'on: fail' edge → stop and report to a human.")
                return 1

            key = (edge["from"], edge["to"])
            edge_counts[key] = edge_counts.get(key, 0) + 1
            if edge_counts[key] > max_fix_iterations:
                print(
                    f"⛔ on_failure: edge '{edge['from']}'→'{edge['to']}' exceeded "
                    f"{max_fix_iterations} traversals without passing → stop and report to a "
                    "human. (methods/write-graph.md)"
                )
                return 1

            reopen_node(nodes_by_id[edge["to"]], tasks_path)
            succeeded.discard(edge["to"])  # it must become eligible for redispatch again
            print(
                f"  ↩ routing failure: '{edge['from']}' → '{edge['to']}' "
                f"(traversal {edge_counts[key]}/{max_fix_iterations})"
            )

        # Checked HERE — right after reaping this iteration's results, before dispatch — not at
        # the top of the loop. A node that just finished successfully is reflected in `succeeded`
        # a few lines above; checking earlier would see stale state from before this iteration's
        # reap and could report "stuck" on the very iteration where the graph actually finished.
        if len(succeeded) == len(nodes_by_id) and not running:
            print("✓ graph complete (all nodes done) and verification gate GREEN on every node.")
            print("→ on_green: open a change request for human review (merge is a human gate).")
            return 0

        ready = []
        for nid, node in nodes_by_id.items():
            if len(running) + len(ready) >= max_parallel:
                break
            if nid in succeeded or nid in running:
                continue
            deps = node.get("depends_on") or []
            if not all(d in succeeded for d in deps):
                continue
            ready.append((nid, node))

        # Resolve EVERY ready node's agent (ADR-0011) before launching ANY of them — an adapter's
        # resolve can have a side effect (opencode.json is merged, not overwritten, but still a
        # write); doing all of this round's resolves first, then all the launches, means no node's
        # freshly-started process can ever read that file mid-write by another node's resolve.
        try:
            to_launch = [(nid, node, resolve_node_agent(node, agents, repo_root)) for nid, node in ready]
        except RuntimeError as e:
            print(f"⛔ {e}")
            return 2

        for nid, node, agent_env in to_launch:
            print(f"  → dispatching node '{nid}' (tasks: {','.join(node['tasks'])})"
                  + (f" [agent: {node['agent']}]" if node.get("agent") else ""))
            running[nid] = launch_node(node, repo_root, agent_env)

        if not running:
            print(
                "⛔ no node is ready and nothing is running → stuck (an unmet dependency, or "
                "routing exhausted) → stop and report to a human."
            )
            return 1

        time.sleep(2)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        print("\n⛔ interrupted → stop and report to a human.")
        sys.exit(130)
