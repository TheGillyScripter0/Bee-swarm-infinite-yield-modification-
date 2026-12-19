# Bee Swarm AFK Tool

A small tool that keeps Bee Swarm Simulator running while you are away.

**It does not play the game.** Atlas does that. This sits alongside Atlas
and makes sure the game is still running an hour later — and eight hours
later.

Free to use and share.

---

## Setup

**1. Run this in your executor:**

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/TheGillyScripter0/Bee-swarm-infinite-yield-modification-/main/uptime.lua"))()
```

A menu opens. Every tab explains itself at the top.

**2. Go to the Uptime tab and paste your Atlas URL** into the box.

That is the loadstring link you normally use for Atlas. The tool needs it
so it can start Atlas again after a rejoin - otherwise you come back to an
empty game with nothing running.

**3. Turn on "Start automatically"** on the same tab if you want it to
run every time you open Roblox.

**4. That is it.** Anti AFK and auto rejoin are already on.

If you run more than one account, run the same line in each window. They
will not fight over each other's settings.

---

## What each tab does

### Status
What this window is doing right now. How long it has been up, how many
times it has rejoined, how much memory the game is using.

Three lines at the bottom say **yes** or **NO**. If any says NO, that
feature will not work on your executor — nothing you can fix in the menu.

### Uptime
Keeps you in the game.

- **Anti AFK** — stops Roblox kicking you for standing still. Leave on.
- **Auto rejoin** — puts you back in if you get disconnected. Leave on.
- **Rejoin delay** — how long to wait before going back in.
- **Rejoin into** — `same` goes back to the server you were in, `new`
  finds a different one.
- **Give up after** — stop trying after this many failed rejoins. `0`
  means never give up.
- **Start automatically** — one switch. Writes a small file into your
  executor's autoexec folder so this runs every time you join, even after
  a crash or restarting Roblox. Switch it off and the file is removed.
  If it cannot turn on it tells you why.
- **Atlas URL** — paste your Atlas link here. Used to start Atlas again
  after a rejoin.
- **Start Atlas now** / **Rejoin now** — buttons to test both.

You do **not** need the switch for ordinary rejoins or server shutdowns -
the tool already brings itself and Atlas back on its own. The switch is
only for when Roblox crashes or you close and reopen it, because nothing
is running to notice.

### Perf
Makes the game lighter so it survives a long session.

- **off** — change nothing.
- **low** — no shadows or glow.
- **potato** — also turns off particles, sound and textures.

Use **potato** if you run several windows at once.

- **FPS cap** — lower is lighter. 30 is fine for AFK.
- **Memory guard** — rejoin if the game eats too much memory.

### Schedule
- **Restart every few hours** — rejoining now and then clears out what the
  game piles up. 6 hours is a good starting point.
- **Spread rejoins** — only matters with several windows. Without it they
  all rejoin on the same second and queue behind each other.

### Instance
- **Label** — a name for this window so you can tell them apart.
- **Push settings / Pull settings** — copy settings between your windows.
- **Save a log** — writes what happened to a file.

---

## Where settings are saved

In a `bsw_uptime` folder next to your executor. One file per Roblox
account, so running ten windows does not make them overwrite each other.

---

## Also in this repo

`Infinite yield modified v1.00` — a copy of Infinite Yield with its
settings fixed to work across several windows. Only load it if you also
want Infinite Yield's admin commands. Not needed for the AFK tool.

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/TheGillyScripter0/Bee-swarm-infinite-yield-modification-/main/Infinite%20yield%20modified%20v1.00"))()
```

---

## Credits

- **Infinite Yield** by Edge and contributors — MIT, see `LICENSE`.
  https://github.com/EdgeIY/infiniteyield
- **Rayfield** (the menu) by Sirius — Apache 2.0, see
  `RAYFIELD_LICENSE_Apache2.0`.
  https://github.com/SiriusSoftwareLtd/Rayfield
