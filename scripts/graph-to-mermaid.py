#!/usr/bin/env python3
"""graph-to-mermaid.py — render a spec's graph.yml (ADR-0010) as a Mermaid flowchart.

Reuses scripts/ai-paced-graph-run.py's own restricted-YAML parser and validator — one parser for
graph.yml, not two (ADR-0010 Decision §3's reasoning extended to this tool). Prints a ```mermaid
fenced block to stdout — paste it into a markdown file, an Artifact, or anywhere else that renders
Mermaid (GitHub, Obsidian, this project's own decisions/*.md already do).

Usage:
  scripts/graph-to-mermaid.py                      # specs/<current branch>/graph.yml
  scripts/graph-to-mermaid.py path/to/graph.yml     # any graph.yml, e.g. to preview one mid-review

A graph.yml that fails validation is still rendered — a warning goes to stderr instead of refusing
outright, deliberately: seeing the (broken) picture is often exactly how a human spots what's wrong
with it. Agent-name validation against adapters/agents.yml is skipped here on purpose — drawing the
topology doesn't need the registry loaded.
"""

import importlib.util
import subprocess
import sys
from pathlib import Path


def _load_walker():
    repo_root = Path(__file__).resolve().parent.parent
    spec = importlib.util.spec_from_file_location(
        "ai_paced_graph_run", repo_root / "scripts" / "ai-paced-graph-run.py"
    )
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _git_branch():
    out = subprocess.run(
        ["git", "rev-parse", "--abbrev-ref", "HEAD"], capture_output=True, text=True
    )
    return out.stdout.strip() if out.returncode == 0 else "-"


def _mermaid_id(node_id):
    # graph.yml doesn't restrict node-id characters; Mermaid node ids are safest kept to
    # alnum/underscore across renderers — sanitize defensively even though every real example so
    # far already uses plain identifiers.
    return "".join(c if c.isalnum() or c == "_" else "_" for c in node_id)


def _node_label(node):
    lines = [node["id"], ",".join(node["tasks"])]
    if node.get("role"):
        lines.append(f"<i>role: {node['role']}</i>")
    if node.get("agent"):
        lines.append(f"<i>agent: {node['agent']}</i>")
    return "<br/>".join(lines)


def render(graph):
    lines = ["flowchart TD"]
    for node in graph.get("nodes") or []:
        lines.append(f'  {_mermaid_id(node["id"])}["{_node_label(node)}"]')
    for node in graph.get("nodes") or []:
        nid = _mermaid_id(node["id"])
        for dep in node.get("depends_on") or []:
            lines.append(f"  {_mermaid_id(dep)} --> {nid}")
    for edge in graph.get("edges") or []:
        lines.append(
            f'  {_mermaid_id(edge["from"])} -. "on {edge["on"]}" .-> {_mermaid_id(edge["to"])}'
        )
    return "\n".join(lines)


def main():
    walker = _load_walker()
    if len(sys.argv) > 1:
        graph_path = Path(sys.argv[1])
    else:
        graph_path = Path(f"specs/{_git_branch()}/graph.yml")

    if not graph_path.is_file():
        print(f"⛔ no graph.yml at '{graph_path}'.", file=sys.stderr)
        return 4

    try:
        graph = walker.parse_graph_yaml(graph_path.read_text())
    except walker.GraphParseError as e:
        print(f"⛔ {graph_path} is not parseable: {e}", file=sys.stderr)
        return 2

    try:
        walker.validate_graph(graph)
    except walker.GraphError as e:
        print(f"⚠ {graph_path} parsed, but is not a valid graph: {e}", file=sys.stderr)
        print("  Rendering it anyway — the diagram may not reflect a runnable graph.", file=sys.stderr)

    print("```mermaid")
    print(render(graph))
    print("```")
    return 0


if __name__ == "__main__":
    sys.exit(main())
