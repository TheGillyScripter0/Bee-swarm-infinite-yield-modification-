# Uptime — universal AFK keeper for Roblox

Keeps a Roblox session alive while you are away. **Works in any game.**

It does not play the game. Whatever script you use for that still does
the playing; this stops you getting kicked for idling, puts you back in
after a disconnect or a crash, waits out an internet outage, and keeps
several windows from overwriting each other's settings.

Free to use and share.

## Setup

**1. Run this in your executor:**

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/TheGillyScripter0/Bee-swarm-infinite-yield-modification-/main/uptime.lua"))()
```

A menu opens. Every tab explains itself at the top.

**2. If you run another script that plays the game**, paste its loadstring
URL into the box on the Uptime tab.

The tool restarts it after a rejoin - otherwise you come back to an empty
game with nothing running. Leave it blank if you only want this tool.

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
- **Different server** — with this on, *every* way of being
  disconnected puts you in a different server: kicked, dropped, server
  shut down, memory ceiling, scheduled restart, or the Rejoin button.
  It asks Roblox for the public server list and picks one at random
  that is not the one you left and is not full.
- **Server tries** — how many times to retry that lookup before giving
  up. If it does give up, you still get put back into the same place
  rather than left sitting there, and the log says so.

### Watchdog tab

Two things the other checks miss.

When your internet drops, Roblox does not always put an error on screen
— sometimes the window just sits there connected to nothing. The other
detectors stand down during an outage because they assume something
else is handling it. This is the something else.

- **Watchdog on** — the master switch for both of the below.
- **Rejoin when the internet comes back** — after a real outage, rejoin,
  because the session will not have survived it.
- **How long the internet has to be gone first** — default 20s. A
  three-second dip does not kill a session and the client rides it out;
  past twenty seconds the server has almost certainly dropped you.
  Raise it if your connection dips often, lower it if you come back to
  dead windows. The log says which way it went each time.
  Needs **Check internet** on, in the Uptime tab.
- **Check the join worked** — a rejoin can land you at the menu, stall
  on the loading screen, or put you in with no character. Without this
  the script would report itself running while you are nowhere.
- **Wait this long before checking** — default 30s. Everything it looks
  at is briefly false during a normal join, so checking too early would
  fail every one. Raise it on a slow connection or a heavy game.
- **Give up after** — default 90s. If the session has not come up by
  then it is written off and rejoined.

What counts as being in: your character exists and has a root part, the
game reports itself loaded, and the ping is still moving. The Status
tab shows the verdict for the join you are in now.
- **Give up after** — stop trying after this many failed rejoins. `0`
  means never give up.
- **Start automatically** — one switch. Writes a small file into your
  executor's autoexec folder so this runs every time you join, even after
  a crash or restarting Roblox. Switch it off and the file is removed.
  If it cannot turn on it tells you why.
- **Wait out outages** — if your internet drops, the tool waits for it to
  come back instead of burning retries. Waiting never trips the crash
  breaker, so the window returns whenever your connection does, minutes
  or hours later. **Leave this on.**
- **Check every / Wait at most** — how often it tests the connection, and
  whether to ever give up. `0` means wait forever, which is usually right.
- **Test connection** — checks right now and tells you.
- **Healthy after** — a session shorter than this looks like a crash.
  Longer, and a disconnect is treated as a bad connection instead.
- **Watch ping** — notices the server connection dying even when no error
  box appears, by watching whether ping is still moving.
- **Ping frozen for** — how long a frozen ping means the link is gone.
- **Script URL** — your other script's loadstring link. Restarted after a
  rejoin.
- **Start script now** / **Rejoin now** — buttons to test both.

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

### RAM
Cuts how much memory the game holds. Safe to turn all of it on for a
window you are not watching.

- **Background preset** — one button: potato graphics, 20 fps, textures
  and sounds gone.
- **Unload textures / Remove sounds / Low mesh detail / No terrain grass**
  — each one individually.
- **Remove other players** — saves the most in a busy server. Only
  affects your own view. Turn it off if anything you run needs to see
  other players.
- **Stop drawing** — the screen goes black, the game keeps running. Not
  all executors are allowed to do this; it tells you if yours is not.
- **Sweep every** — new scenery loads as you move, so it sweeps again on
  a timer.
- **Sweep now** — shows memory before and after.
- **Resume sweeps** — if five sweeps in a row free under 20 Mb, the
  timer stops by itself: that game is not giving the memory back and
  sweeping it is wasted CPU. This starts it again.

Nothing here can force Roblox to release memory. It can only stop it
holding things it does not need.

### Crash
Keeping the window alive overnight, and not making things worse when it
is not.

- **Hide the Roblox interface** — chat, topbar, backpack and playerlist
  are rendered UI an unattended window has no use for.
- **Kill new effects** — the RAM sweep runs on a timer, so effects that
  spawn in between are drawn until the next one. This catches them as
  they appear.
- **Panic at** — rejoin *before* the client dies. It sweeps first and
  only rejoins if that was not enough. `0` turns it off.
- **Log errors** — off by default. It catches *every* error the client
  throws, including the game's own, so the log fills with problems that
  are not yours. Rate limited to 10 a minute and each line is marked
  `[ours]` or `[game]`.

Turning the graphics off entirely is on the RAM tab as **Stop drawing**.

**If it keeps crashing.** With *Start automatically* on, a crash loop
restarts itself every launch and nothing else here would stop it. The
breaker counts rejoins across sessions — too many too fast and it stops
and says so, rather than hammering the server all night.

- **Stop after / within** — how many *short* sessions in how many minutes
  trips it. Five in ten minutes by default.

Only sessions that died fast count. If your wifi drops you after a good
run, that is a bad connection rather than a loop, and it is not held
against you — so unreliable internet will not stop the tool.
- **Backoff** — each retry waits longer than the last, 10 seconds
  doubling up to five minutes, so a bad server is not hit on a loop.
- **Reset breaker** — clears it and starts trying again.

The Status tab shows `Breaker: TRIPPED` when it has stopped, and counts
how many times the client died without warning.

### Emulator
For MuMu, LDPlayer, BlueStacks and friends.

This script runs inside Roblox, so it **cannot change your emulator's
settings**. The tab shows MuMu's own recommended numbers so you can set
them in MuMu yourself, and gives you one button that sets up the in-game
side.

Per instance MuMu suggests starting at **2 CPU cores and 2048 MB**, then
adjusting. Their multi-instance FAQ wants at least **8 GB system RAM plus
an SSD**, with **virtualisation (VT-x / AMD-V) on in your BIOS** — without
that every instance is slow whatever else you do. Their performance page
also lists **Audio → Close system sound** as a CPU saving.

Rule of thumb for how many windows fit: leave about 4 GB for Windows,
divide the rest by what you gave each instance. Going over is worse than
running fewer windows — the host swaps to disk and they all crawl.

### Schedule
- **Restart every few hours** — rejoining now and then clears out what the
  game piles up. 6 hours is a good starting point.
- **Spread rejoins** — only matters with several windows. Without it they
  all rejoin on the same second and queue behind each other.

### Instance
- **Label** — a name for this window so you can tell them apart.
- **Save now** — settings already save the moment you change them, and
  again every 30 seconds as a backstop. The one case that needs this
  button: a text box only counts once you click away from it, so if you
  type something and rejoin straight away, press this first.
- **Push settings / Pull settings** — copy settings between your windows.
- **Save a log** — writes what happened to a file.

---

## Saving

Everything saves automatically. Every control writes the moment you
change it, there is a 30 second backstop for anything a control misses,
and the Status tab shows how long ago the last save happened.

## Where settings are saved

In a `uptime` folder next to your executor. One file per Roblox
account, so running ten windows does not make them overwrite each other.

---

## bsx_cases.lua

A separate BloxStrike script — buys and opens cases and talks to a
Discord bot. Load it alongside this one if you want it; it is not
needed for the AFK tool.

## Also in this repo

`Infinite yield modified v1.00` — a copy of Infinite Yield with its
settings fixed to work across several windows, originally built for Bee
Swarm Simulator. Only load it if you want Infinite Yield's admin
commands. Not needed for the AFK tool.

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
