#!/usr/bin/env python3
"""godot-kit installer: puts the kit's project-side files into a Godot project and keeps them updated.

  install.py init   --project DIR [options]   first-time setup (refuses if already set up)
  install.py update --project DIR [--force]   refresh kit files to this plugin version
  install.py status --project DIR             print the project's kit state as JSON
  Add --dry-run to init/update to see what would change without writing anything.

File ownership:
  managed  addons/godot_kit/, tools/gk/, .githooks/pre-commit, .godot-kit/rubric.md and the
           marked block in CLAUDE.md. Updated by `update`; a file you edited by hand is kept and
           the new version is written next to it as <file>.kit-new (or replaced with --force,
           keeping yours as <file>.kit-old).
  seeded   .godot-kit.json, rubric.local.md, .gutconfig.json, gdlintrc, examples, devcontainer.
           Written once if missing, then yours.
  merged   project.godot, .gitignore, .claude/settings.json: keys and lines are added if
           missing; nothing you set is changed.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

PLUGIN_ROOT = Path(__file__).resolve().parent.parent
TEMPLATE = PLUGIN_ROOT / "template"
BLOCK_BEGIN = "<!-- godot-kit:begin (managed by the godot-kit plugin: edit outside this block, or change .godot-kit.json and run /godot-kit:update) -->"
BLOCK_END = "<!-- godot-kit:end -->"
BLOCK_RE = re.compile(r"<!-- godot-kit:begin.*?-->\n?(.*?)<!-- godot-kit:end -->", re.S)
EXECUTABLE = ("tools/gk/", ".githooks/")
EXPORT_DEFAULTS = {
    "web": ("Web", "build/web/index.html"),
    "desktop": ("Linux", "build/linux/game.x86_64"),
    "windows": ("Windows Desktop", "build/windows/game.exe"),
    "macos": ("macOS", "build/macos/game.zip"),
    "android": ("Android", "build/android/game.apk"),
    "ios": ("iOS", "build/ios/game.ipa"),
}


def template_files(base: Path) -> list[Path]:
    """Template files, skipping caches and editor droppings."""
    skip_dirs = {"__pycache__", ".git"}
    return [p for p in sorted(base.rglob("*")) if p.is_file() and not skip_dirs & set(p.parts)
            and p.suffix not in (".pyc", ".pyo") and p.name != ".DS_Store"]


def plugin_version() -> str:
    manifest = json.loads((PLUGIN_ROOT / ".claude-plugin" / "plugin.json").read_text())
    return manifest.get("version", "0.0.0")


def sha(text: str | bytes) -> str:
    data = text.encode() if isinstance(text, str) else text
    return hashlib.sha256(data).hexdigest()


# --- Template rendering --------------------------------------------------------

COND_LINE = re.compile(r"^[ \t]*(\{\{[#/](?:if|unless)\b[^}]*\}\})[ \t]*\n", re.M)
COND_BLOCK = re.compile(r"\{\{#(if|unless) ([^}]+)\}\}((?:(?!\{\{#(?:if|unless) ).)*?)\{\{/\1\}\}", re.S)
VAR = re.compile(r"\{\{([a-z_]+)\}\}")


def _truthy(ctx: dict, cond: str) -> bool:
    if "=" in cond:
        key, want = (part.strip() for part in cond.split("=", 1))
        return str(ctx.get(key, "")) == want
    return bool(ctx.get(cond.strip()))


def render(text: str, ctx: dict) -> str:
    text = COND_LINE.sub(r"\1", text)  # a tag alone on its line takes the line with it
    while True:
        replaced = COND_BLOCK.sub(
            lambda m: m.group(3) if _truthy(ctx, m.group(2)) == (m.group(1) == "if") else "", text)
        if replaced == text:
            break
        text = replaced
    if "{{#" in text or "{{/" in text:
        raise ValueError("unbalanced {{#if}} block in template")

    def var(m: re.Match) -> str:
        if m.group(1) not in ctx:
            raise KeyError(f"template variable {{{{{m.group(1)}}}}} has no value")
        return str(ctx[m.group(1)])

    text = VAR.sub(var, text)
    return re.sub(r"\n{3,}", "\n\n", text)


def context(cfg: dict) -> dict:
    version = cfg["godot_version"]
    semver = version.removesuffix(".stable")
    native = cfg.get("native", {})
    vendored = cfg.get("vendored_addons", ["addons/gut"])
    labels = {"game": "game", "jam": "game jam", "addon": "addon"}
    return {
        "project_name": cfg.get("project_name", "Godot project"),
        "project_slug": re.sub(r"[^a-z0-9]+", "-", cfg.get("project_name", "godot").lower()).strip("-") or "godot",
        "profile": cfg["profile"],
        "profile_label": labels.get(cfg["profile"], cfg["profile"]),
        "dimension": cfg.get("dimension", "2d"),
        "godot_version": version,
        "godot_semver": semver,
        "godot_minor": ".".join(semver.split(".")[:2]),
        "web": "web" in cfg.get("targets", []),
        "native": bool(native.get("enabled")),
        "native_kind": native.get("kind", "gdextension"),
        "native_paths": ", ".join(f"`{p}`" for p in native.get("paths", [])) or "`src/`",
        "core_dir": cfg.get("core_dir", "scripts/core"),
        "unit_dir": cfg.get("tests", {}).get("unit_dir", "tests/unit"),
        "scenarios_dir": cfg.get("scenarios_dir", "res://tests/scenarios").removeprefix("res://"),
        "addon_dir": cfg.get("addon_dir", "addons/<name>"),
        "export_preset": cfg.get("export", {}).get("preset", "Web"),
        "vendored_addons": ", ".join(f"`{v}`" for v in vendored) or "none",
        "review": cfg.get("review", {}).get("claude_commits", "block") != "off",
        "collaboration": cfg.get("collaboration", "drive"),
    }


# --- Project files ------------------------------------------------------------

class Plan:
    """Collects writes so --dry-run can report them without touching the disk."""

    def __init__(self, root: Path, dry: bool):
        self.root, self.dry = root, dry
        self.log: dict[str, list[str]] = {k: [] for k in
                                          ("created", "updated", "unchanged", "kept", "conflicts", "merged", "warnings")}

    def write(self, rel: str, content: str, kind: str = "created") -> None:
        path = self.root / rel
        self.log[kind].append(rel)
        if self.dry:
            return
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content)
        if rel.startswith(EXECUTABLE) and not rel.endswith(".md"):
            path.chmod(path.stat().st_mode | 0o111)

    def warn(self, message: str) -> None:
        self.log["warnings"].append(message)


def managed_files(cfg: dict) -> dict[str, str]:
    """Every managed file's project path -> rendered content."""
    ctx = context(cfg)
    files: dict[str, str] = {}
    base = TEMPLATE / "managed"
    for src in template_files(base):
        files[src.relative_to(base).as_posix()] = src.read_text()
    files[".godot-kit/rubric.md"] = render((TEMPLATE / "rubric.tmpl.md").read_text(), ctx)
    files[".godot-kit/.gdignore"] = ""
    return files


def claude_block(cfg: dict) -> str:
    return render((TEMPLATE / "claude-md.tmpl.md").read_text(), context(cfg)).strip() + "\n"


def seeded_files(cfg: dict, examples: bool, devcontainer: bool) -> dict[str, str]:
    ctx = context(cfg)
    remap = {
        "scripts/core/": cfg.get("core_dir", "scripts/core").rstrip("/") + "/",
        "tests/unit/": ctx["unit_dir"].rstrip("/") + "/",
        "tests/scenarios/": ctx["scenarios_dir"].rstrip("/") + "/",
    }
    files: dict[str, str] = {}
    base = TEMPLATE / "seeded"
    for src in template_files(base):
        rel = src.relative_to(base).as_posix()
        is_example = rel.startswith(tuple(remap))
        if is_example and not examples:
            continue
        if is_example and cfg["profile"] == "jam" and not rel.startswith("tests/scenarios/"):
            continue  # jams get the scenario template only
        if rel.startswith(".devcontainer/") and not devcontainer:
            continue
        for old, new in remap.items():
            if rel.startswith(old):
                rel = new + rel[len(old):]
        text = src.read_text()
        if rel.endswith(".tmpl"):
            rel, text = rel[: -len(".tmpl")], render(text, ctx)
        files[rel] = text
    return files


def merge_claude_md(plan: Plan, cfg: dict, manifest: dict, force: bool) -> str:
    block = claude_block(cfg)
    wrapped = f"{BLOCK_BEGIN}\n{block}{BLOCK_END}\n"
    path = plan.root / "CLAUDE.md"
    if not path.exists():
        intro = (f"# {cfg.get('project_name', 'Godot project')}\n\n## Project\n\n"
                 "<!-- Yours to write: what the game is, who it's for, target platforms, current scope,\n"
                 "     and anything Claude should know that isn't in the kit's rules below. -->\n\n")
        plan.write("CLAUDE.md", intro + wrapped)
        return sha(block)
    text = path.read_text()
    match = BLOCK_RE.search(text)
    if not match:
        plan.write("CLAUDE.md", text.rstrip() + "\n\n" + wrapped, "merged")
        return sha(block)
    current = match.group(1)
    if current == block:
        plan.log["unchanged"].append("CLAUDE.md (kit block)")
        return sha(block)
    edited = manifest.get("claude_md_block") not in (None, sha(current))
    if edited and not force:
        plan.write(".godot-kit/CLAUDE-block.kit-new.md", block, "conflicts")
        plan.warn("CLAUDE.md: the kit block was edited by hand, so it was left alone. "
                  "The new block is in .godot-kit/CLAUDE-block.kit-new.md")
        return manifest.get("claude_md_block", sha(current))
    if edited:
        plan.write(".godot-kit/CLAUDE-block.kit-old.md", current, "kept")
    stale = plan.root / ".godot-kit" / "CLAUDE-block.kit-new.md"
    if stale.exists() and not plan.dry:
        stale.unlink()
    plan.write("CLAUDE.md", text[: match.start()] + wrapped.rstrip("\n") + text[match.end():], "updated")
    return sha(block)


def write_managed(plan: Plan, cfg: dict, manifest: dict, force: bool) -> dict[str, str]:
    hashes: dict[str, str] = {}
    old = manifest.get("files", {})
    for rel, content in managed_files(cfg).items():
        path = plan.root / rel
        new_hash = sha(content)
        if not path.exists():
            plan.write(rel, content)
            hashes[rel] = new_hash
            continue
        current = path.read_text()
        if current == content:
            plan.log["unchanged"].append(rel)
            hashes[rel] = new_hash
            continue
        edited = old.get(rel) != sha(current)
        if edited and not force:
            plan.write(rel + ".kit-new", content, "conflicts")
            hashes[rel] = old.get(rel, sha(current))
            continue
        if edited:
            plan.write(rel + ".kit-old", current, "kept")
        plan.write(rel, content, "updated")
        stale = plan.root / (rel + ".kit-new")
        if stale.exists() and not plan.dry:
            stale.unlink()
        hashes[rel] = new_hash
    for rel in old:
        if rel not in hashes and (plan.root / rel).exists():
            plan.warn(f"{rel} is no longer part of the kit; delete it if nothing uses it")
    return hashes


def write_seeded(plan: Plan, files: dict[str, str], report_existing: bool = True) -> None:
    for rel, content in files.items():
        if not (plan.root / rel).exists():
            plan.write(rel, content)
        elif report_existing:
            plan.log["kept"].append(rel)


# --- project.godot, .gitignore, settings.json ---------------------------------

def set_ini(lines: list[str], section: str, key: str, value: str) -> tuple[list[str], str | None]:
    """Add key=value to [section] if the key is missing. Returns (lines, existing value)."""
    header = f"[{section}]"
    start = next((i for i, l in enumerate(lines) if l.strip() == header), None)
    if start is None:
        while lines and not lines[-1].strip():
            lines.pop()
        return lines + ["", header, "", f"{key}={value}", ""], None
    end = next((i for i in range(start + 1, len(lines)) if lines[i].startswith("[")), len(lines))
    for i in range(start + 1, end):
        if lines[i].split("=", 1)[0].strip() == key:
            return lines, lines[i].split("=", 1)[1].strip()
    last = max((i for i in range(start + 1, end) if lines[i].strip()), default=start + 1)
    return lines[: last + 1] + [f"{key}={value}"] + lines[last + 1:], None


def merge_project_godot(plan: Plan, cfg: dict) -> None:
    path = plan.root / "project.godot"
    if path.exists():
        lines = path.read_text().splitlines()
    else:
        minor = context(cfg)["godot_minor"]
        lines = ["; Engine configuration file.", "; Created by the godot-kit installer.", "",
                 "config_version=5", "", "[application]", "",
                 f'config/name="{cfg.get("project_name", "Godot project")}"',
                 f'config/features=PackedStringArray("{minor}")', ""]
        plan.log["created"].append("project.godot")
    wanted = [
        ("autoload", "GkDevBridge", '"*res://addons/godot_kit/dev/dev_bridge.gd"', None),
        ("autoload", "GkDebugGrid", '"*res://addons/godot_kit/dev/debug_grid_overlay.gd"', None),
        ("debug", "gdscript/warnings/untyped_declaration", "2", "typing isn't enforced: the kit expects 2 (error)"),
        ("debug", "gdscript/warnings/unsafe_property_access", "1", None),
        ("debug", "gdscript/warnings/unsafe_method_access", "1", None),
        ("debug", "gdscript/warnings/unsafe_call_argument", "1", None),
        ("display", "window/stretch/mode", '"canvas_items"', "scenario taps assume canvas_items or disabled"),
    ]
    if context(cfg)["web"]:
        wanted += [
            ("rendering", "renderer/rendering_method", '"gl_compatibility"', "the Web export needs gl_compatibility"),
            ("rendering", "renderer/rendering_method.mobile", '"gl_compatibility"', None),
        ]
    added = []
    for section, key, value, reason in wanted:
        if key == "renderer/rendering_method.mobile" and any(
                "renderer/rendering_method=" in w for w in plan.log["warnings"]):
            continue  # the main renderer was kept as the user set it; don't half-switch
        lines, existing = set_ini(lines, section, key, value)
        if existing is None:
            added.append(f"{section}/{key}")
        elif existing != value and reason and not (key.endswith("stretch/mode") and existing == '"disabled"'):
            plan.warn(f"project.godot keeps {key}={existing}; {reason}")
    if added:
        plan.log["merged"].append("project.godot: " + ", ".join(added))
        if not plan.dry:
            path.write_text("\n".join(lines).rstrip("\n") + "\n")


def merge_gitignore(plan: Plan) -> None:
    path = plan.root / ".gitignore"
    lines = path.read_text().splitlines() if path.exists() else []
    wanted = [".godot/", "/build/", "/.test_traces/", "/.dev_bridge/", "*.kit-old"]
    missing = [w for w in wanted if w not in lines and w.lstrip("/") not in lines]
    if missing:
        plan.log["merged"].append(".gitignore: " + ", ".join(missing))
        if not plan.dry:
            body = "\n".join(lines).rstrip("\n")
            path.write_text((body + "\n\n" if body else "") + "# godot-kit\n" + "\n".join(missing) + "\n")


def merge_settings(plan: Plan, cfg: dict) -> None:
    path = plan.root / ".claude" / "settings.json"
    try:
        settings = json.loads(path.read_text()) if path.exists() else {}
    except json.JSONDecodeError:
        plan.warn(".claude/settings.json isn't valid JSON; permissions not merged")
        return
    allow = ["Bash(tools/gk/check.sh *)", "Bash(tools/gk/test.sh *)", "Bash(tools/gk/scenario.sh *)",
             "Bash(tools/gk/export.sh *)", "Bash(tools/gk/native.sh *)", "Bash(python3 tools/gk/bridge.py *)",
             "Bash(godot --headless *)", "Bash(godot --path . *)", "Bash(godot --version)", "Bash(xvfb-run *)",
             "Bash(git status *)", "Bash(git diff *)", "Bash(git log *)", "Bash(git add *)", "Bash(git commit *)"]
    deny = ["Bash(git push *)", "Bash(git reset --hard *)", "Bash(git commit --no-verify *)", "Bash(git commit -n *)",
            "Edit(/addons/godot_kit/**)", "Edit(/tools/gk/**)", "Edit(/.githooks/**)", "Edit(/.godot/**)",
            "Edit(/.godot-kit/rubric.md)", "Edit(/.godot-kit/rubric.local.md)", "Edit(/.godot-kit/manifest.json)",
            "Edit(/.claude/settings.json)", "Bash(butler login *)", "Bash(butler login)", "Bash(butler logout *)",
            "Bash(butler logout)"]
    # Uploads are outward-facing: always prompt, even if an allow rule would match.
    ask = ["Bash(tools/gk/publish_itch.sh)", "Bash(tools/gk/publish_itch.sh *)", "Bash(butler push *)"]
    deny += [f"Edit(/{v.strip('/')}/**)" for v in cfg.get("vendored_addons", [])]
    # Turning the git hooks or the review off. When a trailing " *" is a rule's only wildcard it also matches
    # nothing after it (so the bare `git config core.hooksPath` read is denied); with a second wildcard it
    # doesn't, hence "KEY*" for unset. `git config --get` must stay free, so no "git config * KEY".
    for key in ("core.hooksPath", "gk.review", "gk.reviewModel"):
        deny += [f"Bash(git config {key} *)", f"Bash(git config *unset* {key}*)", f"Bash(git -c {key}=*)"]
        deny += [f"Bash(git config {form} {key} *)" for form in
                 ("set", "set *", "--local", "--global", "--system", "--worktree", "*--add", "*--replace-all")]
    perms = settings.setdefault("permissions", {})
    added = 0
    for key, rules in (("allow", allow), ("ask", ask), ("deny", deny)):
        existing = perms.setdefault(key, [])
        for rule in rules:
            if rule not in existing:
                existing.append(rule)
                added += 1
    if added:
        plan.log["merged"].append(f".claude/settings.json: {added} permission rules")
        if not plan.dry:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(json.dumps(settings, indent=2) + "\n")


def setup_git_hooks(plan: Plan, cfg: dict) -> None:
    if cfg.get("review", {}).get("human_commits", "advise") == "off":
        return
    if not (plan.root / ".git").exists():
        plan.warn("Not a git repo yet: after `git init`, run `git config core.hooksPath .githooks` "
                  "to review your own commits")
        return
    current = subprocess.run(["git", "config", "--get", "core.hooksPath"], cwd=plan.root,
                             capture_output=True, text=True).stdout.strip()
    if current == ".githooks":
        return
    if current:
        plan.warn(f"core.hooksPath is already '{current}'; the kit's pre-commit review isn't active. "
                  "Call .githooks/pre-commit from your existing hook to enable it")
        return
    plan.log["merged"].append("git config core.hooksPath .githooks")
    if not plan.dry:
        subprocess.run(["git", "config", "core.hooksPath", ".githooks"], cwd=plan.root, check=False)


# --- Commands -------------------------------------------------------------------

def normalize_version(raw: str) -> str:
    match = re.match(r"^v?(\d+)\.(\d+)(?:\.(\d+))?", raw.strip())
    if not match:
        sys.exit(f"godot-kit: can't read Godot version '{raw}' (expected e.g. 4.7.2)")
    major, minor, patch = (int(g) if g else None for g in match.groups())
    if (major, minor) < (4, 5):
        sys.exit(f"godot-kit: needs Godot 4.5 or newer (the scenario runner uses the Logger API); got {raw}")
    return f"{major}.{minor}" + (f".{patch}" if patch else "") + ".stable"


def build_config(args: argparse.Namespace, root: Path) -> dict:
    name = args.name
    project_file = root / "project.godot"
    if not name and project_file.exists():
        found = re.search(r'^config/name="(.*)"', project_file.read_text(), re.M)
        name = found.group(1) if found else None
    name = name or root.name
    targets = [t.strip() for t in args.targets.split(",") if t.strip()]
    for t in targets:
        if t not in EXPORT_DEFAULTS:
            sys.exit(f"godot-kit: unknown target '{t}' (use {', '.join(EXPORT_DEFAULTS)})")
    preset, output = EXPORT_DEFAULTS[targets[0] if targets else "web"]
    if args.profile == "addon" and not args.addon_dir:
        sys.exit("godot-kit: the addon profile needs --addon-dir (e.g. addons/my_addon)")
    jam = args.profile == "jam"
    cfg = {
        "kit_version": plugin_version(),
        "project_name": name,
        "profile": args.profile,
        "dimension": args.dimension,
        "godot_version": normalize_version(args.godot),
        "godot_bin": "godot",
        "targets": targets,
        "core_dir": args.core_dir,
        "tests": {"unit_dir": args.unit_dir},
        "scenarios_dir": "res://" + args.scenarios_dir.removeprefix("res://"),
        "vendored_addons": ["addons/gut"],
        "native": {"enabled": args.native != "none", "kind": args.native if args.native != "none" else "gdextension",
                   "paths": [p.strip() for p in args.native_paths.split(",") if p.strip()],
                   "build": args.native_build, "test": args.native_test},
        "export": {"preset": preset, "output": output},
        "smoke": {"scene_roots": ["res://"], "exclude_dirs": [], "skip": [], "run_frames": 10},
        "scenarios": {"resolution": "1280x720"},
        # Review costs tokens on every commit, so it's opt-in for every profile.
        "review": {"claude_commits": args.review or "off",
                   "human_commits": args.human_review or "off",
                   "model": "sonnet"},
        "gates": {"stop": "check" if jam else "check+test"},
        "collaboration": args.collaboration,
    }
    if args.profile == "addon":
        cfg["addon_dir"] = args.addon_dir.strip("/")
    return cfg


def has_game_code(root: Path) -> bool:
    return any(p for p in root.rglob("*.gd") if "addons" not in p.parts and ".godot" not in p.parts)


def report(plan: Plan, cfg: dict, command: str) -> None:
    head = "DRY RUN: nothing written" if plan.dry else f"godot-kit {command}: done"
    print(f"{head} (kit {cfg['kit_version']}, profile {cfg['profile']}, Godot {cfg['godot_version']})")
    for key, items in plan.log.items():
        if items and key != "unchanged":
            print(f"\n{key}:")
            for item in items:
                print(f"  - {item}")
    if plan.log["unchanged"]:
        print(f"\nunchanged: {len(plan.log['unchanged'])} files")
    if plan.log["conflicts"]:
        print("\nConflicts: you edited these kit files. Compare each with its .kit-new and merge by hand,"
              "\nor re-run with --force to take the kit's version (yours is kept as .kit-old).")


def save_state(plan: Plan, cfg: dict, hashes: dict, block_hash: str) -> None:
    if plan.dry:
        return
    (plan.root / ".godot-kit").mkdir(exist_ok=True)
    manifest = {"kit_version": cfg["kit_version"], "files": hashes, "claude_md_block": block_hash}
    (plan.root / ".godot-kit" / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    (plan.root / ".godot-kit.json").write_text(json.dumps(cfg, indent=2) + "\n")


def cmd_init(args: argparse.Namespace) -> None:
    root = Path(args.project).resolve()
    if not root.is_dir():
        sys.exit(f"godot-kit: {root} is not a folder")
    if (root / ".godot-kit.json").exists():
        sys.exit("godot-kit: this project is already set up; use `update` (or /godot-kit:update)")
    cfg = build_config(args, root)
    examples = args.examples if args.examples is not None else not has_game_code(root)
    if cfg["profile"] == "addon":
        examples = False
    plan = Plan(root, args.dry_run)
    merge_project_godot(plan, cfg)
    hashes = write_managed(plan, cfg, {}, force=False)
    write_seeded(plan, seeded_files(cfg, examples, args.devcontainer))
    block_hash = merge_claude_md(plan, cfg, {}, force=False)
    merge_gitignore(plan)
    merge_settings(plan, cfg)
    setup_git_hooks(plan, cfg)
    plan.log["created"].append(".godot-kit.json")
    save_state(plan, cfg, hashes, block_hash)
    report(plan, cfg, "init")
    print("\nNext: tools/gk/install_gut.sh, then godot --headless --import, then tools/gk/check.sh")


def load_state(root: Path) -> tuple[dict, dict]:
    config_path = root / ".godot-kit.json"
    if not config_path.exists():
        sys.exit("godot-kit: not set up here yet; use `init` (or /godot-kit:init)")
    cfg = json.loads(config_path.read_text())
    manifest_path = root / ".godot-kit" / "manifest.json"
    manifest = json.loads(manifest_path.read_text()) if manifest_path.exists() else {}
    return cfg, manifest


def cmd_update(args: argparse.Namespace) -> None:
    root = Path(args.project).resolve()
    cfg, manifest = load_state(root)
    previous = cfg.get("kit_version", "?")
    cfg["kit_version"] = plugin_version()
    plan = Plan(root, args.dry_run)
    hashes = write_managed(plan, cfg, manifest, args.force)
    block_hash = merge_claude_md(plan, cfg, manifest, args.force)
    write_seeded(plan, seeded_files(cfg, False, args.devcontainer), report_existing=False)
    merge_project_godot(plan, cfg)
    merge_gitignore(plan)
    merge_settings(plan, cfg)
    setup_git_hooks(plan, cfg)
    save_state(plan, cfg, hashes, block_hash)
    print(f"kit {previous} -> {cfg['kit_version']}")
    report(plan, cfg, "update")


def cmd_status(args: argparse.Namespace) -> None:
    root = Path(args.project).resolve()
    status = {"project": str(root), "godot_project": (root / "project.godot").exists(),
              "plugin_version": plugin_version(), "set_up": (root / ".godot-kit.json").exists()}
    if status["set_up"]:
        cfg, manifest = load_state(root)
        edited = [rel for rel, h in manifest.get("files", {}).items()
                  if (root / rel).exists() and sha((root / rel).read_text()) != h]
        status.update({"kit_version": cfg.get("kit_version"), "profile": cfg.get("profile"),
                       "godot_version": cfg.get("godot_version"), "edited_kit_files": edited,
                       "pending_kit_new": sorted(str(p.relative_to(root)) for p in root.rglob("*.kit-new")),
                       "gut_installed": (root / "addons/gut/gut_cmdln.gd").exists(),
                       "update_available": cfg.get("kit_version") != plugin_version()})
    godot = shutil.which(os.environ.get("GODOT", "godot"))
    if godot:
        out = subprocess.run([godot, "--version"], capture_output=True, text=True).stdout.strip()
        status["godot_on_path"] = out.splitlines()[0] if out else godot
    print(json.dumps(status, indent=2))


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)

    init = sub.add_parser("init", help="first-time setup")
    init.add_argument("--project", default=".")
    init.add_argument("--profile", choices=["game", "jam", "addon"], default="game")
    init.add_argument("--dimension", choices=["2d", "3d"], default="2d")
    init.add_argument("--godot", required=True, help="pinned Godot version, e.g. 4.7.2")
    init.add_argument("--targets", default="web", help=f"comma list: {', '.join(EXPORT_DEFAULTS)}")
    init.add_argument("--name", help="project name (default: project.godot's, else folder name)")
    init.add_argument("--core-dir", default="scripts/core")
    init.add_argument("--unit-dir", default="tests/unit")
    init.add_argument("--scenarios-dir", default="tests/scenarios")
    init.add_argument("--addon-dir", help="addon profile: the addon being developed, e.g. addons/my_addon")
    init.add_argument("--native", choices=["none", "gdextension", "module"], default="none")
    init.add_argument("--native-paths", default="src/")
    init.add_argument("--native-build", default="", help="shell command that builds the native code")
    init.add_argument("--native-test", default="", help="shell command that runs native tests")
    init.add_argument("--collaboration", choices=["drive", "pair"], default="drive")
    init.add_argument("--review", choices=["block", "off"], help="review Claude's commits with a second Claude session (default: off)")
    init.add_argument("--human-review", choices=["advise", "block", "off"], help="review your own commits in a git pre-commit hook (default: off)")
    init.add_argument("--examples", dest="examples", action="store_true", default=None)
    init.add_argument("--no-examples", dest="examples", action="store_false")
    init.add_argument("--devcontainer", action="store_true", help="add a devcontainer for unattended runs")
    init.add_argument("--dry-run", action="store_true")
    init.set_defaults(func=cmd_init)

    update = sub.add_parser("update", help="refresh kit files to this plugin version")
    update.add_argument("--project", default=".")
    update.add_argument("--force", action="store_true", help="replace kit files you edited (yours kept as .kit-old)")
    update.add_argument("--devcontainer", action="store_true", help="also add .devcontainer/ if it isn't there")
    update.add_argument("--dry-run", action="store_true")
    update.set_defaults(func=cmd_update)

    status = sub.add_parser("status", help="print the project's kit state as JSON")
    status.add_argument("--project", default=".")
    status.set_defaults(func=cmd_status)

    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
