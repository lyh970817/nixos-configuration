---
name: peer-browser
description: Drive a real Chromium window on the user's OTHER machine (the laptop when this session runs on the desktop, and vice versa) over CDP. Use instead of terminal-browser whenever the user is on the other machine or reaching this one over SSH and needs to see or touch the browser — scanning a QR code, typing a login or 2FA code, solving a captcha, or watching a page. The window renders natively on their screen; only small CDP messages cross the link, so it does not stall like terminal-browser's frames over SSH.
---

# Peer browser

`peer-browser` starts Chromium on the peer's graphical session, forwards its
debugging port to `127.0.0.1:19222` here, and drives it with agent-browser
(own `--session peer-browser`, so it never touches terminal-browser's
sessions).

```sh
peer-browser open [url]            # start or reuse the window, navigate if url given
peer-browser action -- snapshot -i # any agent-browser command: snapshot, click @e3,
peer-browser action -- fill @e5 "text"   # fill, eval <js>, get url, screenshot <path>,
peer-browser action -- open <url>        # tab list, wait <sel|ms>, press Enter ...
peer-browser status                # browser unit on peer, forward, current page
peer-browser close                 # close the window and remove the forward
```

- When the user must act (scan, log in, approve), open the page, tell them it
  is on their screen, and wait; then `snapshot` to confirm what they did.
- The profile lives on the peer at `~/.local/share/peer-browser/profile`, so
  logins persist across `close`/`open`.
- The browser's network traffic exits from the peer, not this host: sites see
  the peer's network and proxy, and `localhost` URLs mean the peer's localhost.
- The window sits on the user's live desktop. Do not `close` it, open stray
  tabs, or navigate away while they may be using it; leave it open when they
  are mid-login. Close it when the task is done and they no longer need it.
- `action -- screenshot <path>` writes the file on this host.
- Errors name the cause: peer unreachable over SSH, or no Wayland session on
  the peer (nobody logged in graphically) — report those, do not fall back to
  terminal-browser silently.
