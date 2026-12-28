# Meow (beta)

A cat for each of your AI sessions, at the edge of your Mac's screen: Claude Code, Claude chats, Cowork, Codex and ChatGPT. Answer Claude Code right from its cat; for the others, one click opens the session.

![The strip, the open list and the minimized paw](docs/images/meow.png)

- **Gray cat:** leave it alone. Pink rises and falls in one that is working; an all-gray one is done and seen. **All-pink cat:** your turn. Purple ? needs you, green check is ready, red ! hit an error.
- **Four sessions show**, with an arrow for the rest, so the strip keeps its size. Minimize it to one paw with the number of sessions waiting for you. Tap the paw to bring the strip back.
- **Nothing opens by itself.** Click a cat with a purple ? and its card opens. When Claude ends its turn with a question, the card shows what was done and the answers it offers. In the Claude app you can answer from the card too, once you allow it (see below); else it takes you to Claude. Click any other cat to go to its session.

![The cards](docs/images/cards.png)

## What it follows

| | Shows as a cat | On its card | Setup |
|---|---|---|---|
| Claude Code (terminal, editors, Claude app) | Yes | Allow, Deny, pick an answer, or open the session | Added by the installer |
| Codex | Yes | Open session | Type `/hooks` once in Codex to approve the hook |
| ChatGPT app | Yes, working or done; also Dot, its agent | | None |
| Cowork | Yes | Open session, when the Claude app is watched | Optional: Accessibility switch |
| Chats in the Claude app | Yes, when the Claude app is watched | Open session | Optional: Accessibility switch |
| claude.ai in Chrome | Yes | Open session | Optional: Chrome extension |

The optional parts are in **Set Up Meow...**, in the menu bar. Only Claude Code has been tested in real use so far.

## Please know

- **Allow once really runs the command** on your Mac. Read it first.
- Allow is offered only for commands on a short list of known, mostly harmless ones. Everything else says Open session. The list is a help, not a guarantee.
- If you ignore a cat, or Meow is not running, Claude asks you as usual.
- If you answer inside Claude, the ? goes when the session moves on. For a long command, that is when it finishes.
- What Meow reads stays on your Mac, and it uses no Claude tokens. The Chrome extension asks claude.ai, as the page itself does, for your account's email and the titles of your recent chats, and gives them only to Meow.
- The Accessibility switch lets an app read and control other apps' windows. Meow uses it to see the state of Claude's windows, to bring the right one forward, and to press the answer you tap on a card. It presses once, and only when that window shows the same session, question and answers. Leave it off if you need neither chats nor these answers. Installing Meow again turns it off, unless you ran `bash scripts/local-signing.sh` once before: it makes a signing certificate on your Mac, in a keychain of its own, so that macOS knows each build as the same app. (Any program that got hold of that key could pass for Meow. `--remove` takes it away.)

## Install

You need macOS 13 or newer and Apple's command line tools (`xcode-select --install`).

```
bash install.sh
```

This builds the app into `~/Applications` and adds Meow's hooks to Claude Code's settings and, if you have it, Codex's (a copy of each file as it was is kept beside it, ending in `.before-meow`). `bash uninstall.sh` removes the app and the hooks.

## Tests

`swift build -c release`, then `python3 scripts/e2e.py` (following sessions) and `bash scripts/selftest.sh` (strip, cards, answers).

## License

MIT, see [LICENSE](LICENSE). Meow is not made or endorsed by Anthropic or OpenAI.
