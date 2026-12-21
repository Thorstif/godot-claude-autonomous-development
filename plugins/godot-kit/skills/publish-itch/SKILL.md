---
name: publish-itch
description: Set up and run uploads of a godot-kit project's builds to itch.io with butler. Walks through the one-time setup (itch.io page, butler, login), then exports, does a dry run and uploads after the user confirms. Use when the user wants to publish or upload the game to itch.io.
argument-hint: "[channel, e.g. html5]"
disable-model-invocation: true
---

Publishing makes builds public or visible on the user's itch.io page, so **every upload needs the user's go-ahead in this conversation**, even if they published before. A dry run needs no go-ahead.

## 1. Check the setup

Read the `itch` section of `.godot-kit.json`, `export_presets.cfg` and `butler version`. Also check for `~/.config/itch/butler_creds` (macOS: `~/Library/Application Support/itch/butler_creds`) or `BUTLER_API_KEY`. Only look at whether the file exists, never at what's in it. Go straight to step 3 if everything is in place.

## 2. One-time setup, explained step by step

Tell the user what's missing, in order, and what each step is for. They do the website and login steps themselves. You never log in, never handle an API key, and never type into itch.io.

1. **Create the itch.io page** at https://itch.io/game/new. butler uploads files to an existing page but can't create one. The page can stay a **draft** (Visibility: Draft) until they're ready, and uploads to a draft aren't public. For a web build, set **Kind of project** to **HTML**. The URL slug they pick (`yourname.itch.io/your-game`) gives the `user/game` value.
2. **Install butler**, itch.io's upload tool. Get it from https://itchio.itch.io/butler, unzip it to a folder (e.g. `C:\butler` or `~/bin`), and add that folder to PATH. Then open a **new** terminal and check `butler version`. If they have the itch desktop app, it carries its own butler, but a separate install on PATH is simpler.
3. **Log in**: they run `butler login` in their own terminal. It opens the browser to authorize butler. On a CI machine, set `BUTLER_API_KEY` instead, using a key from https://itch.io/user/settings/api-keys. Never ask them to paste a key into the chat.
4. **Export presets**: each platform needs a preset in `export_presets.cfg`, created once in the editor (Project > Export), plus the export templates for the pinned Godot version (Editor > Manage Export Templates).
5. **Config**: with their go-ahead, add to `.godot-kit.json`:
   ```json
   "itch": {
     "project": "yourname/your-game",
     "channels": [
       {"channel": "html5", "preset": "Web", "output": "build/web/index.html"}
     ]
   }
   ```
   Add one entry per platform they want on the page. Use the preset names from `export_presets.cfg`. Channel names tag the platform on itch.io: a name containing `windows`/`win`, `linux`, `mac`/`osx` or `android` gets that tag. `html5` gets no automatic tag (see step 5). Without `channels`, the default export goes to one channel.
6. **Version**: if `config/version` in `project.godot` (Project Settings > Application > Config > Version) is set, the upload is labelled with it. Otherwise it uses `git describe`.

## 3. Make sure it's worth publishing

Run `/godot-kit:verify` gates 1 to 4. Publish only if they pass, unless the user says to go ahead anyway. The script refuses uncommitted changes, so commit first or ask the user about `--allow-dirty`.

## 4. Dry run, then upload

1. `tools/gk/publish_itch.sh --dry-run $ARGUMENTS` exports each channel into a clean `build/` folder, then shows what butler would upload. Summarize it: channels, file counts and sizes, version label.
2. Ask: "Upload <channels> to <user>/<game> as version <v>?" Name whether the page is a draft if you know it.
3. Only on a clear yes, run `tools/gk/publish_itch.sh --skip-export $ARGUMENTS`. The builds from the dry run are uploaded as they are. butler sends only what changed, and `--if-changed` skips a channel identical to its last upload.

## 5. After the first upload of a channel

Tell the user what only they can set on the page's **Edit game** screen:
- **Web (`html5`)**: tick **This file will be played in the browser** on the upload. Then pick the embed: **Embed in page** with a viewport size matching the game (e.g. the project's window size), or **Click to launch in fullscreen**. **Mobile friendly** is optional. If the Web export preset has **Thread Support** on, also tick **SharedArrayBuffer support**. Godot's threaded web builds don't start without it.
- **Desktop and Android**: check that the upload shows the right platform icon. Fix the tag there if a channel name didn't set it.
- **Visibility**: change Draft to Restricted or Public when they're ready. This is their call; never suggest doing it for them.

Report the page URL (`https://<user>.itch.io/<game>`), what was uploaded, and the version label.

## If it fails

- `invalid target (bad user)` / `(bad game)`: `itch.project` doesn't match the page URL, or the page doesn't exist yet.
- Not logged in: they run `butler login` themselves.
- Export failed: missing preset or export templates. The message from `tools/gk/export.sh` says which.
- A web upload over 1000 files or 500 MB: itch.io won't take it. Look for stray assets in the export (Resources tab of the preset).
