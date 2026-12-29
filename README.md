# Meow (beta)

A cat for each of your AI sessions, at the edge of your Mac's screen. It works with Claude Code and chats in the Claude app, the ChatGPT app, and Dot, ChatGPT's agent. Answer Claude Code right from its cat; for the others, one click takes you there.

![The strip, the open list and the minimized paw](docs/images/meow.png)

- **Gray cat:** leave it alone. Pink rises and falls in one that is working; an all-gray one is done and seen. **All-pink cat:** your turn. It is always at the top of the list. Purple ? needs you, green check is ready, red ! hit an error.
- **Four sessions show**, with an arrow for the rest, so the strip keeps its size. Minimize it to one paw with the number of sessions waiting for you. Tap the paw to bring the strip back. The × hides Meow. To bring it back, press ⌘ Space, type Meow and press Return, or tell Claude Code "open Meow".
- **Nothing opens by itself.** Click a cat with a purple ? and its card opens. When Claude ends its turn with a question, the card shows what was done and the answers it offers. In the Claude app you can answer from the card too, once you allow it (see below); else it takes you to Claude. Click a finished cat (gray, or pink with a check) to read Claude's last message, then open the session or close the card. Click a working cat, or one with an error, to go to its session.

![The cards](docs/images/cards.png)

## What it works with

| | What its cat shows | What you can do from it |
|---|---|---|
| Claude Code, in the Claude app | Working, needs you, ready, error | Allow, Deny, pick an answer, or open the session |
| Chats in the Claude app | Working, ready, or needs you when the reply ends with a question | See the question or the last message, open the chat |
| ChatGPT app, regular chats | Ready, when a reply arrives | Open ChatGPT |
| Dot, ChatGPT's agent | Working, and ready when it replies or reacts | Open ChatGPT |

These are the ones tested in real use, on one Mac.

## What it does not do

- It does not answer Claude chats, ChatGPT or Dot from the cat. You reply in the app.
- It follows a Claude chat only while it is open in a Claude window, and only once you turn on the Accessibility switch (see below).
- It does not show that a regular ChatGPT chat is working, only that a reply came.
- It cannot see the messages in ChatGPT or Dot: their cards only open the app.
- It has no place to type. To write a reply, open the session.
- It does not start by itself when you turn on your Mac.

## Please know

- **Allow once really runs the command** on your Mac. Read it first.
- Allow is offered only for commands on a short list of known, mostly harmless ones. Everything else says Open session. The list is a help, not a guarantee.
- If you ignore a cat, or Meow is not running, Claude asks you as usual.
- If you answer inside Claude, the ? goes when the session moves on. For a long command, that is when it finishes.
- What Meow reads stays on your Mac, and it uses no Claude tokens. The one thing it fetches by itself is the list of new versions from this page, when it starts and once a day. It sends nothing about you or your sessions, and you can turn it off: right-click Meow, **Check for New Versions**.
- The Accessibility switch lets an app read and control other apps' windows. Meow uses it to read what Claude's windows show (which session is open, whether it works or asks something), to bring the right one forward, and to press the answer you tap on a card. It presses once, and only when that window shows the same session, question and answers. Leave it off if you need neither Claude chats nor these answers. Installing or updating Meow turns it off, unless you ran `bash scripts/local-signing.sh` once before: it makes a signing certificate on your Mac, in a keychain of its own, so that macOS knows each build as the same app. (Any program that got hold of that key could pass for Meow. `--remove` takes it away.)

## Install

You need macOS 13 or newer and Apple's command line tools (`xcode-select --install`).

```
bash install.sh
```

This builds the app into `~/Applications` and adds Meow's hooks to Claude Code's settings. If you have Codex, it adds one there too, though that part is untested (a copy of each file as it was is kept beside it, ending in `.before-meow`). `bash uninstall.sh` removes the app and the hooks.

## New versions

When there is a new version, a row under the list says so. Press **Update** to see what is new, and press it again to install it: Meow downloads the code from this page, builds it on your Mac and restarts. Nothing is installed without your click. If it fails, the Meow you have stays. Your Mac may ask for the Accessibility permission again afterwards; the window tells you when.

Right-click Meow to see which version you have. No version there, and no update offered? Then it is an old one: download and install it once more.

(For whoever publishes: a new `## number` at the top of [WHATS-NEW.md](WHATS-NEW.md) is what offers a version to everyone.)

## Tests

`swift build -c release`, then `python3 scripts/e2e.py` (following sessions) and `bash scripts/selftest.sh` (strip, cards, answers).

## License

MIT, see [LICENSE](LICENSE). Meow is not made or endorsed by Anthropic or OpenAI.
