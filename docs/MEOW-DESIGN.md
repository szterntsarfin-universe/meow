# Meow (beta)

**What it is:** a Mac widget that shows each open AI session as a cat, and can answer Claude Code.

**Why:** answer Claude from one place, without opening each session.

**In:** the cat (gray = leave it alone, with pink rising and falling in one that works; all pink = your turn; purple ?, green check, red !), a permission card (Allow once, Deny, Open session), a multiple-choice card (pick and Send). To answer in words, Open session.

**Size:** the strip always has room for four sessions, with an arrow to the rest. It can be minimized to one pink paw, Meow's logo, with the number of sessions that wait for you: questions, errors, and finished ones you have not opened.

**Opening a card:** only a click on a cat that waits. Nothing opens by itself, and there are no pop-up notices.

**Not only Claude Code:** Codex, ChatGPT, Cowork, Claude chats and claude.ai in Chrome are followed too (tested in real use: ChatGPT and Dot, its agent; the others are not yet). Meow does not answer those, a plan, or a question that is only Claude's last line: the card opens the session.

**A question in the Claude app's next-step box** can be answered from the card once macOS allows it (`OneTap.swift`): Meow opens the session, checks that the window shows the same session, question and every answer, and presses that button once. If anything differs it presses nothing. The app's own buttons (Commit and such) are never pressed.

**Safety rules**
- Allow is offered only for calls on a short list of known, harmless ones (`AskRules.swift`). Everything else says Open session.
- Never "always allow". The full command is always shown.
- Only a click answers. No keyboard shortcut allows anything, and Allow waits a moment after the card appears.
- No answer means no decision: Claude asks as usual, also when Meow is not running.
