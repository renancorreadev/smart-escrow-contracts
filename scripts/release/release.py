#!/usr/bin/env python3
"""Release tooling of smart-escrow-contracts (ADR 0022, D165). Standard library only.

Subcommands:
  next-version --notes FILE   Prints the next version (empty if nothing to release) from the commit subjects since
                              the last vX.Y.Z tag, and writes the release notes in Markdown to FILE.
  package --version V --out DIR
                              Builds the ABI package from out/ (run `forge build` first): an npm package directory
                              and a Maven jar, both with one JSON per contract (abi, function selectors, event topics,
                              error selectors) and a manifest with the version and the source commit.
  abi-diff --base DIR --head DIR
                              Compares two abi/ directories and prints every breaking change. Exit code 1 if any.

Versioning (squash merges: one commit per pull request, subject = Conventional Commits title):
  - "!" after the type/scope, or "BREAKING CHANGE:" in the body, is a breaking change;
  - before 1.0.0, a breaking change or a feat bumps the minor and a fix bumps the patch;
  - from 1.0.0 on, breaking bumps the major, feat the minor and fix the patch;
  - other types (docs, chore, ci, test, refactor, build, style) do not release on their own.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import zipfile
from pathlib import Path

SUBJECT = re.compile(r"^(?P<type>[a-z]+)(?:\((?P<scope>[^)]*)\))?(?P<breaking>!)?: (?P<description>.+)$")
SECTIONS = [
    ("breaking", "Mudanças incompatíveis"),
    ("feat", "Funcionalidades"),
    ("fix", "Correções"),
    ("perf", "Gás e desempenho"),
    ("refactor", "Refatoração"),
    ("docs", "Documentação"),
    ("ci", "Esteira"),
    ("build", "Build"),
]
NPM_NAME = "@renancorreadev/smart-escrow-contracts-abi"
MAVEN_GROUP = "br.com.smartescrow"
MAVEN_ARTIFACT = "contracts-abi"


def git(*args: str) -> str:
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout.strip()


def last_tag() -> str | None:
    tags = [t for t in git("tag", "--list", "v*", "--sort=-v:refname").splitlines() if re.fullmatch(r"v\d+\.\d+\.\d+", t)]
    return tags[0] if tags else None


def commits_since(tag: str | None) -> list[dict[str, str]]:
    rev = f"{tag}..HEAD" if tag else "HEAD"
    raw = git("log", rev, "--format=%H%x1f%s%x1f%b%x1e")
    commits = []
    for record in raw.split("\x1e"):
        record = record.strip("\n")
        if not record:
            continue
        sha, subject, body = (record.split("\x1f") + ["", ""])[:3]
        commits.append({"sha": sha, "subject": subject, "body": body})
    return commits


def bump(version: tuple[int, int, int], commits: list[dict[str, str]]) -> tuple[tuple[int, int, int] | None, dict]:
    """Returns the next version (None if nothing releases) and the commits grouped by section."""
    major, minor, patch = version
    grouped: dict[str, list[dict[str, str]]] = {key: [] for key, _ in SECTIONS}
    level = 0  # 0 none, 1 patch, 2 minor, 3 breaking
    for commit in commits:
        match = SUBJECT.match(commit["subject"])
        if not match:
            continue
        kind = match["type"]
        breaking = bool(match["breaking"]) or "BREAKING CHANGE:" in commit["body"]
        entry = {**commit, "scope": match["scope"] or "", "description": match["description"]}
        if breaking:
            grouped["breaking"].append(entry)
            level = max(level, 3)
        if kind in grouped and kind != "breaking":
            grouped[kind].append(entry)
        if kind == "feat":
            level = max(level, 2)
        elif kind in ("fix", "perf"):
            level = max(level, 1)
    if level == 0:
        return None, grouped
    if level == 3 and major >= 1:
        return (major + 1, 0, 0), grouped
    if level >= 2:
        return (major, minor + 1, 0), grouped
    return (major, minor, patch + 1), grouped


def notes(version: str, previous: str | None, grouped: dict, repository: str) -> str:
    lines = [f"## {version}", ""]
    if previous:
        lines += [f"Mudanças desde {previous}.", ""]
    for key, title in SECTIONS:
        entries = grouped.get(key) or []
        if not entries:
            continue
        lines += [f"### {title}", ""]
        for entry in entries:
            scope = f"**{entry['scope']}:** " if entry["scope"] else ""
            link = f"https://github.com/{repository}/commit/{entry['sha']}" if repository else entry["sha"][:7]
            lines.append(f"- {scope}{entry['description']} ([{entry['sha'][:7]}]({link}))")
        lines.append("")
    lines += [
        "### Pacote de ABIs",
        "",
        f"- npm: `{NPM_NAME}@{version.lstrip('v')}`",
        f"- Maven: `{MAVEN_GROUP}:{MAVEN_ARTIFACT}:{version.lstrip('v')}`",
    ]
    return "\n".join(lines) + "\n"


def cmd_next_version(args: argparse.Namespace) -> int:
    tag = last_tag()
    current = tuple(int(x) for x in tag[1:].split(".")) if tag else (0, 0, 0)
    nxt, grouped = bump(current, commits_since(tag))  # type: ignore[arg-type]
    if nxt is None:
        print("")
        return 0
    version = "v{}.{}.{}".format(*nxt)
    Path(args.notes).write_text(notes(version, tag, grouped, os.environ.get("GITHUB_REPOSITORY", "")))
    print(version)
    return 0


# ---------------------------------------------------------------- ABI package


def contract_names() -> list[str]:
    """Production contracts and their interfaces: every top-level .sol file of src/ and src/interfaces/."""
    names = [p.stem for p in sorted(Path("src").glob("*.sol"))]
    names += [p.stem for p in sorted(Path("src/interfaces").glob("*.sol"))]
    return names


def forge_inspect(name: str, field: str) -> dict[str, str]:
    out = subprocess.run(["forge", "inspect", name, field, "--json"], check=True, capture_output=True, text=True).stdout
    return json.loads(out)


def contract_json(name: str) -> dict:
    artifact = json.loads(Path(f"out/{name}.sol/{name}.json").read_text())
    return {
        "contractName": name,
        "abi": artifact["abi"],
        "functions": {sig: "0x" + sel for sig, sel in sorted(artifact.get("methodIdentifiers", {}).items())},
        "events": dict(sorted(forge_inspect(name, "events").items())),
        "errors": {sig: "0x" + sel.removeprefix("0x") for sig, sel in sorted(forge_inspect(name, "errors").items())},
    }


def write_npm(root: Path, version: str, contracts: dict[str, dict], manifest: dict) -> None:
    (root / "abi").mkdir(parents=True, exist_ok=True)
    for name, data in contracts.items():
        (root / "abi" / f"{name}.json").write_text(json.dumps(data, indent=2) + "\n")
    (root / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")

    js = ["'use strict';", "// Generated by scripts/release/release.py. Do not edit.", "module.exports = {"]
    dts = ["// Generated by scripts/release/release.py. Do not edit.", "// ABIs typed as literals for viem and similar."]
    for name, data in contracts.items():
        js.append(f"  {name}Abi: require('./abi/{name}.json').abi,")
        dts.append(f"export declare const {name}Abi: {json.dumps(data['abi'])};")
    js += ["  manifest: require('./manifest.json'),", "};"]
    dts.append(f"export declare const manifest: {json.dumps(manifest)};")
    (root / "index.js").write_text("\n".join(js) + "\n")
    (root / "index.d.ts").write_text("\n".join(dts) + "\n")

    repository = os.environ.get("GITHUB_REPOSITORY", "renancorreadev/smart-escrow-contracts")
    package = {
        "name": NPM_NAME,
        "version": version,
        "description": "ABIs, selectors and error and event signatures of the Smart Escrow contracts (ADR 0022).",
        "license": "UNLICENSED",
        "main": "index.js",
        "types": "index.d.ts",
        "files": ["abi", "index.js", "index.d.ts", "manifest.json"],
        "repository": {"type": "git", "url": f"https://github.com/{repository}.git"},
        "publishConfig": {"registry": "https://npm.pkg.github.com"},
    }
    (root / "package.json").write_text(json.dumps(package, indent=2) + "\n")


def write_jar(path: Path, version: str, contracts: dict[str, dict], manifest: dict) -> None:
    """A plain jar (zip) with the JSON files under smartescrow/abi/, readable from the classpath."""
    path.parent.mkdir(parents=True, exist_ok=True)
    pom = (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<project xmlns="http://maven.apache.org/POM/4.0.0">\n'
        "  <modelVersion>4.0.0</modelVersion>\n"
        f"  <groupId>{MAVEN_GROUP}</groupId>\n  <artifactId>{MAVEN_ARTIFACT}</artifactId>\n"
        f"  <version>{version}</version>\n  <packaging>jar</packaging>\n"
        "</project>\n"
    )
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as jar:
        jar.writestr("META-INF/MANIFEST.MF", "Manifest-Version: 1.0\nCreated-By: smart-escrow release.py\n")
        jar.writestr(f"META-INF/maven/{MAVEN_GROUP}/{MAVEN_ARTIFACT}/pom.xml", pom)
        jar.writestr("smartescrow/abi/manifest.json", json.dumps(manifest, indent=2) + "\n")
        for name, data in contracts.items():
            jar.writestr(f"smartescrow/abi/{name}.json", json.dumps(data, indent=2) + "\n")
    path.with_suffix(".pom").write_text(pom)


def cmd_package(args: argparse.Namespace) -> int:
    version = args.version.lstrip("v")
    contracts = {name: contract_json(name) for name in contract_names()}
    manifest = {
        "name": NPM_NAME,
        "version": version,
        "commit": os.environ.get("GITHUB_SHA") or git("rev-parse", "HEAD"),
        "contracts": sorted(contracts),
    }
    out = Path(args.out)
    write_npm(out / "npm", version, contracts, manifest)
    write_jar(out / "maven" / f"{MAVEN_ARTIFACT}-{version}.jar", version, contracts, manifest)
    print(f"package {version}: {len(contracts)} contracts -> {out}")
    return 0


# ---------------------------------------------------------------- ABI compatibility


def canonical(param: dict) -> str:
    kind = param["type"]
    if kind.startswith("tuple"):
        return "(" + ",".join(canonical(c) for c in param.get("components", [])) + ")" + kind[len("tuple") :]
    return kind


def surface(abi: list[dict]) -> dict[str, str]:
    """Every item that a consumer depends on, keyed by kind and signature, with what must not change as the value."""
    items: dict[str, str] = {}
    for item in abi:
        kind = item.get("type")
        if kind not in ("function", "event", "error"):
            continue
        signature = f"{item['name']}(" + ",".join(canonical(i) for i in item.get("inputs", [])) + ")"
        if kind == "function":
            value = ",".join(canonical(o) for o in item.get("outputs", [])) + "|" + item.get("stateMutability", "")
        elif kind == "event":
            value = ",".join(str(i.get("indexed", False)) for i in item.get("inputs", []))
        else:
            value = ""
        items[f"{kind} {signature}"] = value
    return items


def cmd_abi_diff(args: argparse.Namespace) -> int:
    base, head = Path(args.base), Path(args.head)
    problems: list[str] = []
    for base_file in sorted(base.glob("*.json")):
        name = base_file.stem
        head_file = head / base_file.name
        if not head_file.exists():
            problems.append(f"{name}: contract removed")
            continue
        old = surface(json.loads(base_file.read_text())["abi"])
        new = surface(json.loads(head_file.read_text())["abi"])
        for key, value in old.items():
            if key not in new:
                problems.append(f"{name}: {key} removed or its parameters changed")
            elif new[key] != value:
                problems.append(f"{name}: {key} changed ({value} -> {new[key]})")
    for problem in problems:
        print(problem)
    return 1 if problems else 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("next-version")
    p.add_argument("--notes", required=True)
    p.set_defaults(func=cmd_next_version)
    p = sub.add_parser("package")
    p.add_argument("--version", required=True)
    p.add_argument("--out", required=True)
    p.set_defaults(func=cmd_package)
    p = sub.add_parser("abi-diff")
    p.add_argument("--base", required=True)
    p.add_argument("--head", required=True)
    p.set_defaults(func=cmd_abi_diff)
    args = parser.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
