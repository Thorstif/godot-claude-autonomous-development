#!/usr/bin/env python3
"""Send one command to a running game's DevBridge and print the JSON reply.

Start the game first (debug build, from the project folder):
    godot --path . -- --dev-bridge            # add --grid for the labelled overlay

Examples:
    python3 tools/gk/bridge.py ping
    python3 tools/gk/bridge.py state
    python3 tools/gk/bridge.py screenshot          # reply has the PNG path: open it to look
    python3 tools/gk/bridge.py tap 640 360
    python3 tools/gk/bridge.py action ui_accept
    python3 tools/gk/bridge.py call . debug_cell_to_screen '[5, 3]'
    python3 tools/gk/bridge.py scene res://scenes/battle/battle.tscn
    python3 tools/gk/bridge.py wait 30
    python3 tools/gk/bridge.py quit

Exit code: 0 if the game replied ok, 1 if it replied with an error, 2 on no reply.
"""
import argparse
import json
import os
import pathlib
import sys
import time
import uuid


def project_root() -> pathlib.Path:
    here = pathlib.Path.cwd().resolve()
    for directory in (here, *here.parents):
        if (directory / "project.godot").exists():
            return directory
    sys.exit("bridge: no project.godot in this folder or above it")


def build_command(op: str, args: list) -> dict:
    try:
        if op in ("ping", "state", "screenshot", "quit"):
            return {"op": op}
        if op == "tap":
            return {"op": "tap", "x": float(args[0]), "y": float(args[1])}
        if op == "action":
            return {"op": "action", "name": args[0]}
        if op == "call":
            call_args = json.loads(args[2]) if len(args) > 2 else []
            if not isinstance(call_args, list):
                call_args = [call_args]
            return {"op": "call", "node": args[0], "method": args[1], "args": call_args}
        if op == "scene":
            return {"op": "scene", "path": args[0]}
        if op == "wait":
            return {"op": "wait", "frames": int(args[0]) if args else 1}
    except (IndexError, ValueError, json.JSONDecodeError) as error:
        sys.exit(f"bridge: bad arguments for '{op}': {error}")
    sys.exit(f"bridge: unknown op '{op}'")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("op")
    parser.add_argument("args", nargs="*")
    parser.add_argument("--timeout", type=float, default=10.0, help="seconds to wait for a reply")
    ns = parser.parse_args()

    command = build_command(ns.op, ns.args)
    bridge_dir = project_root() / ".dev_bridge"
    inbox, outbox = bridge_dir / "inbox", bridge_dir / "outbox"
    if not inbox.is_dir():
        sys.exit("bridge: .dev_bridge/inbox missing. Is the game running with `-- --dev-bridge`?")

    command_id = uuid.uuid4().hex[:12]
    command["id"] = command_id
    request = inbox / f"{command_id}.json"
    tmp = inbox / f"{command_id}.json.tmp"
    tmp.write_text(json.dumps(command), encoding="utf-8")
    os.replace(tmp, request)  # atomic: the game never sees a half-written file

    reply_path = outbox / f"{command_id}.json"
    deadline = time.monotonic() + ns.timeout
    while time.monotonic() < deadline:
        if reply_path.exists():
            try:
                reply = json.loads(reply_path.read_text(encoding="utf-8"))
            except json.JSONDecodeError:
                time.sleep(0.05)
                continue
            reply_path.unlink(missing_ok=True)
            print(json.dumps(reply, indent=2))
            sys.exit(0 if reply.get("ok") else 1)
        time.sleep(0.05)

    request.unlink(missing_ok=True)
    print(f"bridge: no reply within {ns.timeout}s (game paused on a breakpoint, crashed, "
          "or not started with --dev-bridge?)", file=sys.stderr)
    sys.exit(2)


if __name__ == "__main__":
    main()
