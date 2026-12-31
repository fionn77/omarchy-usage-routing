# Usage routing for the Omarchy bar

See what is left of every Claude and Codex subscription behind your
[CLIProxyAPI](https://github.com/router-for-me/CLIProxyAPI), right in the
Omarchy bar.

![The panel, with made-up accounts](preview.png)

- **One total per provider**, for the session and the week. Press it to see the
  accounts it is made of.
- **Even pace and your limits** are marked on every bar: the light line is where
  steady use would be now, the red one is the limit you set.
- **When more comes back:** "+13% in 2h 5m" is the next account to reset.
- **No key needed.** It only reads, and never changes anything in the proxy.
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
- **Arrow keys and Return** open a provider or press a button.
- **Open Usage routing** opens the plugin's page, where you change limits and
  order.

Every account counts the same in a total, because the proxy doesn't say how
large a plan is. Accounts switched off in Usage routing are left out. If you
added a second Claude or Codex account to Omarchy itself with
`omarchy agent account add`, those accounts count too, unless the proxy has one
of the same name.

## What it reads and writes

- It requests `/v0/resource/plugins/usage-routing/usage.json` from the address
  you enter, and nothing else on the network. It follows no redirects.
- It reads Omarchy's list of agent accounts in
  `~/.local/state/omarchy/agents/accounts`. With two or more accounts there, it
  runs Omarchy's own `omarchy-agent-usage-claude` and `omarchy-agent-usage-codex`,
  which ask Anthropic and OpenAI for their usage.
- It reads the current theme's `colors.toml`.
- It saves the address and which providers are open in its own entry in
  `~/.config/omarchy/shell.json`. It writes no other files.

## Update and remove

```sh
omarchy plugin update io.github.fionn77.usage-routing
omarchy plugin remove io.github.fionn77.usage-routing
```

Removing it leaves nothing behind.

## Change and test

```sh
python3 -m unittest discover -s tests             # the reader
python3 -I usage.py http://127.0.0.1:8317         # the numbers alone
python3 -I tests/demo.py 8399 &                   # a stand-in proxy with made-up accounts
tests/run.sh demo tokyo-night http://127.0.0.1:8399 900x1000 shot   # the panel, in a hidden display
```

`tests/run.sh` needs `sway`, `grim` and `wtype`.

MIT License, see [LICENSE](LICENSE). Not affiliated with Omarchy, CLIProxyAPI,
Anthropic or OpenAI.
