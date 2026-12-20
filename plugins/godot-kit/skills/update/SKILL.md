---
name: update
description: Update a godot-kit project's kit files (runner, tools, hooks' scripts, rubric, CLAUDE.md block) to the installed plugin version, or re-render them after .godot-kit.json changed. Use when the session says the kit is outdated, or the user asks to update the kit.
---

1. Run `python3 "${CLAUDE_PLUGIN_ROOT}/scripts/install.py" update --project . --dry-run` and summarize what would change in a few lines. If the user asked for a devcontainer, add `--devcontainer` to both runs. It adds `.devcontainer/` if that folder is missing.
2. Run it again without `--dry-run`.
3. **Conflicts** are kit files someone edited by hand. The kit's new version sits next to each as `<file>.kit-new` (for the CLAUDE.md block: `.godot-kit/CLAUDE-block.kit-new.md`). For each one:
   - Show the user a short diff (`diff -u <file> <file>.kit-new`) and what the local edit seems to be for.
   - Recommend one of: take the kit's version (`--force` re-run, which keeps theirs as `.kit-old`), keep theirs, or merge by hand. If the local edit is a fix the kit should have, say so: it belongs in the plugin.
   - You can't edit kit files yourself (they're denied in `.claude/settings.json`). The user decides, or approves a `--force` run.
4. Delete `.kit-new` files once each conflict is settled.
5. Run `/godot-kit:verify` gates 1 to 4, and report the version change and results.

The update never changes `.godot-kit.json` settings (except `kit_version`), seeded files, or anything outside the kit block in `CLAUDE.md`. `project.godot`, `.gitignore` and settings only gain missing entries.
