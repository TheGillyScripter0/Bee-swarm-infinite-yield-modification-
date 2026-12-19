# Bee-swarm-infinite-yield-modification-

Two Bee Swarm Simulator scripts. Credit for Infinite Yield goes to Edge
and the Infinite Yield contributors; credit for Rayfield goes to Sirius.

## uptime.lua — BSW Uptime V1.04

24/7 AFK stability companion. Runs **alongside Atlas**. Atlas drives
progression; this does not farm, convert, move or play. It keeps the
session alive, puts it back after a disconnect, and keeps parallel
windows from overwriting each other's settings.

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/TheGillyScripter0/Bee-swarm-infinite-yield-modification-/main/uptime.lua"))()
```

Rayfield UI, six tabs: Status, Uptime, Watchdog, Perf, Schedule, Instance.

| Module | Behaviour |
|---|---|
| Anti AFK | answers `LocalPlayer.Idled` with VirtualUser input |
| Rejoin | on error prompt or failed teleport; same server or a new one |
| Watchdog | reloads Atlas when nothing has moved or ticked past a timeout |
| Perf | off / low / potato, FPS cap, strips effects and particles |
| Memory guard | rejoins when the client passes a memory ceiling |
| Scheduled restart | rejoins every N hours |
| Stagger | per-account offset so many windows do not rejoin as one wave |
| Profiles | per-account config, shared keys merged on write |
| Log | per-instance file under `bsw_uptime/logs/` |

Set the **Atlas loader URL** in the Watchdog tab once per account. That
is what the watchdog re-runs on a stall, and what gets queued alongside
this script after a rejoin.

`SELF_URL` at the top of the file is already set to this repo's raw
path. If you fork or move the file, change it — it is what
`queue_on_teleport` uses to bring the script back after a rejoin. The
Status tab shows `Self URL: set` when it is wired.

### Storage

- `bsw_uptime/profiles/<UserId>.json` — this account's config and counters
- `bsw_uptime/profiles/shared.json` — keys every window should agree on
- `bsw_uptime/logs/<UserId>.log` — event log, tail-trimmed

Rayfield's own `ConfigurationSaving` is off. Two config systems writing
the same values is how multi-instance setups lose settings.

`_G.BSW_UPTIME` is the live handle if you want to read status elsewhere.

## Infinite yield modified v1.00 — IY-BSW V1.01

Fork of Infinite Yield 6.5 with the settings layer rebuilt for
multi-instance use: `IY_FE.iy` replaced by a shared store plus a
per-account profile, `updatesaves()` made merge-on-write so parallel
windows stop reverting each other, an advisory lock around the shared
write, and a poller that picks up changes made in another window.

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/TheGillyScripter0/Bee-swarm-infinite-yield-modification-/main/Infinite%20yield%20modified%20v1.00"))()
```

Commands added: `farmcfg` `farmreset` `farmsave` `farmload` `farmdel`
`farmlist` `iyprofile` `pullshared` `pushshared` `pinlocal` `unpinlocal`
`syncrate` `instlabel`.

This file is independent of `uptime.lua` — load it only if you also want
Infinite Yield's admin console.

## Licences

- Infinite Yield: MIT, copyright (c) 2026 EdgeIY. See `LICENSE`.
  Upstream: https://github.com/EdgeIY/infiniteyield
- Rayfield Interface Suite: Apache 2.0, by Sirius. See
  `RAYFIELD_LICENSE_Apache2.0`.
  Upstream: https://github.com/SiriusSoftwareLtd/Rayfield
