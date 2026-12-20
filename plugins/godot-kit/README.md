# godot-kit plugin

Claude Code setup for Godot 4.5+ projects. Run `/godot-kit:init` in a Godot project to install a headless check and test loop, GUT unit tests, scripted play-throughs that save screenshots and game state, hooks that check every edit and gate the end of each turn, an optional reviewer for the commits Claude makes (off by default, since it costs tokens on every commit), and a strict CLAUDE.md for the project's profile (game, jam or addon; 2D or 3D; optional native C++). The hooks do nothing in folders that aren't set up with the kit.

See the repository README for the full guide: commands, the files it adds to a project, and every setting in `.godot-kit.json`.

Install (replace `you/godot-kit` with the GitHub repo you push this to):

```
/plugin marketplace add you/godot-kit
/plugin install godot-kit@godot-kit-marketplace
```
