# Usage routing for the Omarchy bar

See what is left of every Claude and Codex subscription behind your
[CLIProxyAPI](https://github.com/router-for-me/CLIProxyAPI), right in the
Omarchy bar.

![The panel, with made-up accounts](preview.png)

- **One total per provider**, for the session and the week. Press it to see the
  accounts it is made of.
- **Even pace and your limits** are marked on every bar: the light line is where
  steady use would be now, the red one is the limit you set. What a limit holds
  back is faded, and the numbers leave it out.
- **Drag a limit** to change it, where Usage routing allows that.
- **When more comes back:** "+13% in 2h 5m" is the next account to reset.
- **No key needed**, neither to read nor to change a limit. Nothing else can be
  changed from here.
- It takes the colours of your Omarchy theme.

## Requirements

- Omarchy 4.5 or newer (`python3` comes with it)
- CLIProxyAPI with the
  [Usage routing](https://github.com/fionn77/cliproxy-usage-routing) plugin 1.28
  or newer and its controller, on this machine or one it can reach

## Install

```sh
omarchy plugin add https://github.com/fionn77/omarchy-usage-routing.git --enable
```

If CLIProxyAPI runs on this machine at its usual address, that's all.
Otherwise open the panel and enter the proxy's address.

## Use

- **Click** the two bars to open the panel. They show the first provider's
  session and week.
- **Middle-click**, or `R` in the panel, checks now. It checks by itself every
  minute.
- **Drag a red line** to change a limit. Drag it out of a bar's left edge to set
  one, and back to the edge to remove it. It is saved when you let go; **Undo**
  or `Ctrl+Z` puts it back. A limit above what is left pauses the account.
- **Arrow keys and Return** open a provider, press a button or pick up a limit:
  then left and right move it by 1, up and down by 5, Return saves it and Escape
  puts it back.
- **Open Usage routing** opens the plugin's page, for the order and everything
  else.

### Changing limits

Limits can be dragged once Usage routing says where to save them. That needs
version 1.29 of the plugin and its controller, with these two lines in
`~/.config/cliproxy-usage/env` on the proxy's machine, then
`scripts/install.sh` there:

```sh
CLIPROXY_MCP=1
CLIPROXY_LIMITS_URL=http://127.0.0.1:8318
```

This works for a proxy on this machine. For one elsewhere, publish port 8318 to
your own devices and name that address, or a path on the proxy's own address;
see [Setting limits from another program](https://github.com/fionn77/cliproxy-usage-routing/blob/main/docs/REFERENCE.md#setting-limits-from-another-program).
It has no login: whoever can reach it can change limits. Without it the panel
only reads. A limit that keeps to pace moves by itself and can't be dragged.

Every account counts the same in a total, because the proxy doesn't say how
large a plan is. Accounts switched off in Usage routing are left out. If you
added a second Claude or Codex account to Omarchy itself with
`omarchy agent account add`, those accounts count too, unless the proxy has one
of the same name.

## What it reads and writes

- It requests `/v0/resource/plugins/usage-routing/usage.json` from the address
  you enter. When you change a limit, it sends the account's name, the window and
  the percentage to the address that file names, if that is on the same host.
  Nothing else on the network, and it follows no redirects.
- It reads Omarchy's list of agent accounts in
  `~/.local/state/omarchy/agents/accounts`. With two or more accounts there, it
  runs Omarchy's own `omarchy-agent-usage-claude` and `omarchy-agent-usage-codex`,
  which ask Anthropic and OpenAI for their usage.
- It reads the current theme's `colors.toml`.
- It saves the address and which providers are open in its own entry in
  `~/.config/omarchy/shell.json`. It writes no other files.

## Update and remove

```sh
omarchy plugin update io.github.fionn77.usage-routing && omarchy restart shell
omarchy plugin remove io.github.fionn77.usage-routing
```

Without the restart the bar can keep running the version it already loaded.

Removing it leaves nothing behind.

## Change and test

```sh
python3 -m unittest discover -s tests             # the reader
python3 -I usage.py http://127.0.0.1:8317         # the numbers alone
python3 -I tests/demo.py 8399 &                   # a stand-in proxy with made-up accounts
tests/limits.sh                                   # drags limits in the panel, in hidden displays
tests/run.sh demo tokyo-night http://127.0.0.1:8399 900x1000 shot   # the panel, in a hidden display
```

`tests/run.sh` and `tests/limits.sh` need `sway`, `grim` and `wtype`.

MIT License, see [LICENSE](LICENSE). Not affiliated with Omarchy, CLIProxyAPI,
Anthropic or OpenAI.
