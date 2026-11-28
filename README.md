# ziks-exitalarm

Crash / disconnect tracker for FiveM (Qbox). When a player crashes, times out or quits, a semi-transparent **ghost ped** in their last outfit stays where they were, and staff get a persistent **exit log** with combat-log and handcuff flags.

> Hard-RP friendly: regular players learn almost nothing. Staff get the details.

## Features

- **Ghost ped** at the exact drop position (server-read, never client coords), copy of the last outfit, local-only (no network entities), 2 min by default.
- **Two audiences**
  - Regular players (within 5 m): "Connection lost" and how long ago. No name, ID, reason or crash-vs-combat-log hint.
  - Staff (within 40 m): character and account name, server ID, kind (crash / timeout / left / kick), severity, handcuffed flag, time since drop.
- **`/exitlog`**: NUI panel with the persistent history (200 entries, survives restarts). Filters, search by name / character / ID / license, per-row teleport.
  - **Red rows** for an exit or crash during a fight (`COMBAT LOG` = quit within 30 s of damage between players, `IN FIGHT` = crash/timeout within the window).
  - **Red rows + badge** for an exit while **handcuffed**.
- **`/tptoexit`**: teleport to the most recent exit place (works after the ghost expired).
- **Notifications** (ox_lib, native feed fallback) to staff only for exits/crashes during a fight. Handcuffed-only toast is opt-in (`Config.NotifyCuffed`).
- **Discord webhook** with license, coordinates, last-fight timing and handcuff state.

## Requirements

- FiveM with OneSync, a recent artifact (Lua 5.4).
- [Qbox](https://github.com/Qbox-project/qbx_core) (`qbx_core`) for character names and the handcuff flag. Without it the resource still works; names fall back to the account name and the handcuff flag stays off.
- [ox_lib](https://github.com/overextended/ox_lib) is optional (notifications). It is a soft dependency.

## Install

1. Put the folder in `resources/` as `ziks-exitalarm`.
2. `server.cfg`:
   ```cfg
   ensure ziks-exitalarm

   # staff permission (any one of the ACEs in Config.StaffAces)
   add_ace group.admin ziks-exitalarm.staff allow

   # optional Discord webhook
   set ziks_exitalarm_webhook "https://discord.com/api/webhooks/..."
   ```
3. Requires `oxmysql`. The table `ziks_exitalarm_log` is created automatically on start; entries older than 30 days are pruned. Restart the resource.

## Commands (staff only)

| Command | What it does |
|---|---|
| `/exitlog` | Opens the exit history panel |
| `/tptoexit` | Teleports you to the most recent exit place |

The client commands are unrestricted on purpose. The server decides who is staff and re-checks every NUI callback, so ACEs granted through `group.admin` or Qbox permissions work too.

## Handcuffs

The state is read from `PlayerData.metadata.ishandcuffed` (set by Qbox police resources, tested against the `pb_police_action` layout) at the moment of the drop. If qbx already removed the player, the last 5 s sample is used. A cuff and disconnect inside the same 5 s window can be missed in that case.

## Config

`config.lua`: locale (`en` / `ru`), staff ACEs, TTL per severity, combat window, kinds enabled (kick is off by default), text radii, colours, `LogMax`, `NotifyCuffed`, webhook convar.

## Security notes

- Positions come from the server. The outfit snapshot is client-reported, validated (types, lengths, size) before being broadcast, and used only for cosmetics.
- The combat flag is client-reported: use it for labels and the webhook, never for automatic punishment.
- Licenses are shown only to staff and in the webhook.

## Tests

```sh
lua5.4 tests/harness.lua        # classification + mocked server flow, log, teleport, cuffs
lua5.4 tests/client_smoke.lua   # panels draw, notification rules, /exitlog NUI flow
```

NUI visuals and in-game rendering are not covered by the tests: verify in game.

## License

MIT
