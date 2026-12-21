# godot-kit

A Claude Code plugin that gives any Godot 4.5+ project a setup where Claude can build, test and *look at* the game from the command line, and can't quietly cut corners.

- **Headless loop:** parse check with typing enforced as an error, GUT unit tests, and Web/desktop/mobile export, all from `tools/gk/`.
- **Eyes:** scripted play-throughs that save a screenshot, the game's `debug_state()` and every engine error per step. A smoke scenario loads every scene. A dev bridge drives a running game, and a labelled A1–L8 grid overlay names screen regions.
- **Hooks:** every edited `.gd`, `.tscn` or `.tres` file is checked immediately. Claude can't finish a turn with failing checks or tests (or a broken native build). Optionally, a separate reviewer checks each commit Claude makes against a project rubric. It's off by default because it costs tokens on every commit. Turn it on with `review.claude_commits: "block"`, then run `/godot-kit:update`.
- **Rules:** a strict, profile-aware block in `CLAUDE.md`, plus permissions that keep Claude out of the kit's own files and vendored addons.
- **Profiles:** `game` (full: checks and unit tests gate every turn), `jam` (fast: only the parse check gates, Claude may tune gameplay), `addon` (the product is one addon). Commit review is a separate choice from the profile. Each can be 2D or 3D, target web/desktop/mobile, and add native C++ (GDExtension or an engine module).

## Install

Push this folder to a GitHub repo (e.g. `you/godot-kit`), then in Claude Code:

```
/plugin marketplace add you/godot-kit
/plugin install godot-kit@godot-kit-marketplace
```

To try it from a local folder without a repo: `claude --plugin-dir ./plugins/godot-kit`.

Requirements where Claude runs: `bash`, `jq`, `python3`, `git` and Godot 4.5+ on PATH (or set `godot_bin`). Optional: `xvfb-run` for screenshots on headless Linux, and `gdtoolkit` for `gdlint`.

## Use

| Command | What it does |
|---|---|
| `/godot-kit:init` | Set up the current project. Asks a few questions, installs, then makes everything pass |
| `/godot-kit:verify` | Full gate: native build, check, tests, smoke, visual scenarios with screenshots looked at |
| `/godot-kit:scenario <name>` | Write, run or debug a play-through scenario |
| `/godot-kit:update` | Bring a project's kit files up to the installed plugin version |
| `/godot-kit:publish-itch [channel]` | Optional: upload builds to itch.io with butler. Walks you through the one-time setup, does a dry run, and uploads only after you confirm (you run this one; Claude won't start it on its own) |
| `/godot-kit:upgrade-godot <version>` | Try a new Godot release on a branch and report what breaks (you run this one; Claude won't start it on its own) |
| `godot-kit:godot-docs` agent | Checks APIs against the class reference for the pinned version |

The hooks do nothing in folders without `.godot-kit.json`, so the plugin is safe to leave enabled everywhere. In a Godot project that isn't set up yet, Claude suggests `/godot-kit:init` once.

## What lands in a project

| Owner | Files | On `/godot-kit:update` |
|---|---|---|
| Kit (managed) | `addons/godot_kit/`, `tools/gk/`, `.githooks/pre-commit`, `.godot-kit/rubric.md`, the marked block in `CLAUDE.md` | Replaced. A file edited by hand is kept, and the new version is written next to it as `.kit-new` |
| You (seeded once) | `.godot-kit.json`, `.godot-kit/rubric.local.md`, `.gutconfig.json`, `gdlintrc`, examples, `.devcontainer/` | Never touched |
| Merged | `project.godot` (autoloads, warnings, stretch mode, renderer for web), `.gitignore`, `.claude/settings.json` | Missing entries added; your values never changed |

## `.godot-kit.json`

The project's settings. Edit them, then run `/godot-kit:update` to re-render the CLAUDE.md block and rubric.

| Key | Meaning |
|---|---|
| `profile`, `dimension`, `targets` | `game`/`jam`/`addon`; `2d`/`3d`; first target is the default export |
| `godot_version`, `godot_bin` | Pinned version (every tool warns on mismatch) and the binary to run |
| `core_dir`, `tests.unit_dir`, `scenarios_dir`, `addon_dir` | Where pure logic, unit tests, scenarios and (addon profile) the addon live |
| `vendored_addons` | Third-party addons: never checked, never edited by Claude |
| `native.{enabled,kind,paths,build,test}` | Native C++: shell commands for build and tests, run by the Stop hook when native files change |
| `export.{preset,output}` | Default for `tools/gk/export.sh` |
| `itch.{project,channels}` | Optional itch.io publishing: `"user/game"` from the page URL, and `{channel, preset, output}` per platform. See below |
| `smoke.{scene_roots,exclude_dirs,skip,run_frames}` | What the smoke scenario loads |
| `review.{claude_commits,human_commits,model}` | `block`/`off` for Claude's commits; `advise`/`block`/`off` for yours (git hook); reviewer model. Both default to `off`. After changing either one, run `/godot-kit:update`. It enables the git hook and adds the review rules to `CLAUDE.md` |
| `gates.stop` | What must pass before Claude finishes a turn: `check+test`, `check` or `off` |
| `collaboration` | `drive` (Claude implements) or `pair` (Claude writes tests and stubs for core logic, you implement) |

## Publishing to itch.io (optional)

`tools/gk/publish_itch.sh` exports each platform and uploads it with [butler](https://itch.io/docs/butler/), itch.io's upload tool. Run `/godot-kit:publish-itch` and Claude walks you through the setup. These are the steps only you can do:

1. **Create the page** at https://itch.io/game/new. butler can't create one. Leave it as a Draft until you're ready. For a web game, set *Kind of project* to **HTML**.
2. **Install butler** from https://itchio.itch.io/butler, put its folder on PATH, then check `butler version` in a new terminal.
3. **Log in** with `butler login` in your own terminal. It opens the browser. On CI, set `BUTLER_API_KEY` instead. Claude never logs in or handles keys.
4. **Export presets and templates**: create a preset per platform once in the editor (Project > Export), and install the export templates for your Godot version.
5. **Config** in `.godot-kit.json`:
   ```json
   "itch": {
     "project": "yourname/your-game",
     "channels": [
       {"channel": "html5", "preset": "Web", "output": "build/web/index.html"},
       {"channel": "windows", "preset": "Windows Desktop", "output": "build/windows/game.exe"}
     ]
   }
   ```
   Channel names containing `windows`, `linux`, `mac` or `android` tag the platform on itch.io.

After the **first** web upload, open the page's *Edit game* screen. Tick *This file will be played in the browser* and set the embed size. If the Web preset has *Thread Support* on, also tick *SharedArrayBuffer support*.

Every upload asks for your permission: the script is on the project's `ask` list, and uncommitted changes are refused unless you pass `--allow-dirty`. `--dry-run` shows what would be uploaded.

## Developing the kit

- Plugin version: `plugins/godot-kit/.claude-plugin/plugin.json`. Bump it on every change you want projects to pick up. Projects on an older version get a nudge to run `/godot-kit:update`.
- Test changes against a scratch project: `python3 plugins/godot-kit/scripts/install.py init --project /tmp/scratch --godot 4.7.2 --dry-run`.
- Validate: `claude plugin validate ./plugins/godot-kit` and `claude plugin validate .`.

## Moving an existing setup over

`/godot-kit:init` merges into an existing `CLAUDE.md` and `.claude/settings.json`, but it doesn't know about an older hand-made kit. Before running it, remove the old `tools/*.sh`, `tests/runner/`, `tools/dev/` autoloads and `.claude/hooks/`, and rename `extends Scenario` to `extends GkScenario` in your scenarios. The old autoloads in `project.godot` (`DevBridge`, `DebugGrid`) should go too, since the kit adds `GkDevBridge` and `GkDebugGrid`.
