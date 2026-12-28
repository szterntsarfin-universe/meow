#!/usr/bin/env python3
"""Adds Meow's hooks, or takes them out again with --remove. Everything else in each file stays as it is, and the
file as it was before Meow is kept beside it as <file>.before-meow.

Claude Code: the settings.json of every config folder (~/.claude, each one Meow has seen in use, each ~/.claude-<name>).
Codex, when it is installed: one entry in ~/.codex/hooks.json, which Codex asks the user to approve once (/hooks).
Sources/Meow/HookInstaller.swift does the same from the app and must write the same."""
import json
import shlex
import shutil
import sys
from pathlib import Path

HOME = Path.home()
TELL, ASK = (str(HOME / ".claude" / "hooks" / name) for name in ("meow-hook.sh", "meow-ask.sh"))
CODEX = shlex.quote(TELL) + " codex"
PLAIN = ["SessionStart", "UserPromptSubmit", "Notification", "Stop", "StopFailure", "Interrupt", "SessionEnd"]
MATCHED = ["PreToolUse", "PostToolUse", "PostToolUseFailure"]
# event -> (command, timeout, matcher). PermissionRequest is held until it is answered, on the card or in Claude.
CLAUDE_HOOKS = {**{e: (TELL, 5, None) for e in PLAIN}, **{e: (TELL, 5, "*") for e in MATCHED}, "PermissionRequest": (ASK, 86400, "*")}
CODEX_HOOKS = {"PermissionRequest": (CODEX, 5, None)}


def config_folders():
    candidates = [HOME / ".claude"]
    try:
        for entry in json.loads((HOME / "Library/Application Support/Meow/profiles.json").read_text()):
            if entry.get("kind") == "cli" and entry.get("real"):
                candidates.append(Path(entry["real"]))
    except (OSError, ValueError, AttributeError):
        pass
    found, seen = [], set()
    for folder in candidates + sorted(HOME.glob(".claude-*")):
        real = folder.resolve()
        if real in seen or not folder.is_dir() or "backup" in folder.name:
            continue
        if folder == HOME / ".claude" or (folder / "settings.json").exists() or (folder / "projects").is_dir():
            seen.add(real)
            found.append(folder)
    return found


def change(path, wanted):
    """Puts the hooks of `wanted` in one file; with None, takes Meow's out."""
    try:
        settings = json.loads(path.read_text() or "{}") if path.exists() else {}
        hooks = settings.setdefault("hooks", {})
        before = json.dumps(settings)
        if wanted is None:
            for event in list(hooks):
                for group in hooks[event]:
                    group["hooks"] = [h for h in group.get("hooks", []) if h.get("command") not in (TELL, ASK, CODEX)]
                hooks[event] = [g for g in hooks[event] if g["hooks"]]
                if not hooks[event]:
                    del hooks[event]
        else:
            for event, (command, timeout, matcher) in wanted.items():
                groups = hooks.setdefault(event, [])
                if any(h.get("command") == command for g in groups for h in g.get("hooks", [])):
                    continue
                group = {"hooks": [{"type": "command", "command": command, "timeout": timeout}]}
                if matcher:
                    group["matcher"] = matcher
                groups.append(group)
    except (ValueError, AttributeError, TypeError, KeyError):
        print(f"  {path}: could not be read, left as it is")
        return
    if json.dumps(settings) == before:
        return
    if not hooks:
        del settings["hooks"]
    backup = path.with_name(path.name + ".before-meow")
    if not settings and not backup.exists():
        path.unlink()  # (Meow made this file)
        print(f"  {path}: hooks removed")
        return
    if path.exists() and not backup.exists():
        shutil.copy(path, backup)
    path.write_text(json.dumps(settings, indent=2) + "\n")
    print(f"  {path}: hooks " + ("removed" if wanted is None else "added"))


remove = "--remove" in sys.argv
for folder in config_folders():
    change(folder / "settings.json", None if remove else CLAUDE_HOOKS)
if (HOME / ".codex").is_dir():
    change(HOME / ".codex" / "hooks.json", None if remove else CODEX_HOOKS)
    if not remove:
        print("  Codex: type /hooks once in Codex to approve Meow's hook")
