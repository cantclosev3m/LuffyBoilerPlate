# luffy-boilerplate

Roblox game — a checkpoint/inspection game. Players inspect NPCs queueing at a gate, decide
clear-vs-jail, and score against a per-day threshold until the day configs run out.

Rojo + Wally + Rokit + Selene. Luau, `--!strict` throughout.

## Commands

```bash
rokit install                                          # pinned tools (rojo, wally, selene, stylua)
wally install                                          # populates Packages/ + ServerPackages/
rojo sourcemap dev.project.json --output sourcemap.json # LSP needs this
wally-package-types --sourcemap sourcemap.json Packages # type exports for Wally shims

selene src                                             # lint (currently 0 errors, 46 warnings)
rojo serve dev.project.json                            # sync to Studio
```

Re-run steps 2–4 after touching `wally.toml`. Re-run `rojo sourcemap` after adding/moving files
or the LSP silently resolves `require`s against a stale tree.

## Three places, three configs

| Config | Place | Mounts |
|---|---|---|
| `default.project.json` | Lobby | `src/client` (whole), `src/server` |
| `game.project.json` | Game (`10389126020`) | `src/client/{Bootstrapper,UI}`, `src/game/client/Controllers`, `src/game/server` |
| `dev.project.json` | Combined dev | **both** client trees and **both** server trees |

All three additionally mount `src/shared`, `src/config`, `src/server-shared`, `src/client-shared`,
`Packages`, `ServerPackages`. `.vscode` points the LSP at `dev.project.json`.

**`dev.project.json` mounts the lobby and game trees side by side.** This is the source of the
codebase's sharpest footgun — see Naming below.

## Source layout

| Path | Roblox location | Scope |
|---|---|---|
| `src/client/` | `ReplicatedFirst` | Lobby client **and** the shared UI/Bootstrapper framework |
| `src/client/UI/` | `ReplicatedFirst/UI` | Shared UI — mounted by every place |
| `src/client-shared/Controllers/` | `ReplicatedFirst/SharedControllers` | Controllers **both** places need |
| `src/game/client/Controllers/` | `ReplicatedFirst/Controllers` | Game-place client |
| `src/server/` | `ServerStorage/Server` (lobby) | Lobby server |
| `src/game/server/` | `ServerStorage/Server` (game) | Game server |
| `src/server-shared/Services/` | `ServerStorage/ServerShared` | Services **both** places need |
| `src/shared/` | `ReplicatedStorage/Shared` | Shared modules |
| `src/config/` | `ReplicatedStorage/Config` | Config modules |

Note the asymmetry: `src/client/` doubles as *lobby client* and *shared framework*
(`Bootstrapper/`, `UI/`). `src/client/Controllers/` is lobby-only. Shared client code goes in
`src/client-shared/`, mirroring `src/server-shared/`.

Require shared server code by its Roblox path, not a relative one:
`require(ServerStorage.ServerShared.Services.PlayerDataService)`.

## Auto-bootstrapping — naming IS registration

- Any `*Service.luau` **anywhere** under `ServerStorage` → required, then `Init()` (sequential,
  blocking), then `Start()` (`task.spawn`, parallel) once every service has Init'd.
- Any `*Controller.luau` **anywhere** under `ReplicatedFirst` → same lifecycle, gated on a
  `StartEvent` BindableEvent.
- Direct children of `Shared` are eagerly pre-required on both sides to warm the require cache.
- Any module in `src/client/UI/React/Widgets/` is auto-mounted by `UIController` (lobby only —
  `UIController` lives in `src/client/Controllers/`, which the game place does not mount).

No registration lists. Renaming a file to end in `Service`/`Controller` activates it; renaming it
away silently deactivates it.

### Naming: unique across BOTH places, not within one

Because `dev.project.json` mounts both trees, a duplicated name breaks dev:

- Duplicate **service** name → both `Init()`, only one `Start()`s (name-keyed table overwrite).
- Duplicate **controller** name → both fully run, twice.

Both bootstrappers now `warn()` on collision instead of failing silently. If two places need the
same module, it belongs in `server-shared`/`client-shared` — do not copy it.

## Subsystems

- **NPC** (`src/shared/NPC/`) — flat/functional, no OOP. One plain state table per NPC, a plan
  runner over a behavior stack, generation-based cancellation (`isCancelled()` compares a bumped
  `_generation`). Behaviors live in `NPC/Behaviors/`. Debug fields are contributed by each system
  onto the NPC (`NPC.addDebugContributor`) so setup code never names another system's fields.
- **Game loop** (`src/game/server/Services/`) — `RoundService` owns an `FSM` plus the
  `ReplicatedStorage.Round` value objects (`State`/`Day`/`Clock`) that clients watch directly.
  `DayClock`/`NPCSpawner`/`Gate`/`Scoring`/`Event`/`Class` services hang off it.
  Client mirrors it in `GameController`; **every other client controller subscribes to
  `GameController`, never to the value objects directly.**
- **FSM** (`src/shared/FSM.luau`) — generic. `FSM.new{initial, transitions, states}`, `:to()`,
  `:canTo()`, `:onChange()`. Invalid transitions *error*; guard-blocked ones return `false`.
- **UI Juice** (`src/client/UI/Juice/`) — CollectionService-tag + Attribute driven buttons/popups.
  Most UI wiring needs zero Luau: tag the instance, set attributes. `Juice/init.luau` is the
  public API + `Register*` extensibility surface; `UIJuiceController` does discovery/wiring.
- **UI React** (`src/client/UI/React/`) — React-Lua widgets. Import via the `React/Common/`
  wrappers, never straight from `Packages`.
- **PlayerData** (`src/server-shared/Services/PlayerDataService.luau`) — DocumentService-backed.
  Schema in `src/shared/PlayerData/Schema.luau`. `data-*` Cmdr commands for inspection/rollback.
- **Network** (`src/shared/Network/`) — wraps Red; swaps in an in-memory mock under
  `RunContext.IsEdit` so modules load in edit mode.
- **Cmdr** — `F3` opens the console. Commands auto-register from any `CmdrCommands` folder under
  `ServerStorage`.

## Hard rules

- **Game state stays out of `src/client/UI/Juice/`.** A popup module or ClickBehavior must never
  touch a Remote or DataStore. The feature Controller owns state + networking and pushes data into
  the dumb popup; the popup only calls back through callbacks it was handed. Reference:
  `ClassController` + the Classes popup.
- **`--!strict`** on new files.
- Match surrounding style: tabs, double quotes, comments explain *why* not *what*.
- **Do not run `stylua src`.** StyLua is pinned and configured, but the codebase is deliberately
  **not** StyLua-formatted and adopting it is an explicitly declined decision (2026-07-15).
  Running it across `src` reformats 57 of 132 files (~1.6k lines) — chiefly by collapsing the
  aligned-column table style used intentionally in 24 files, which StyLua cannot preserve:

  ```lua
  -- kept (house style)                          -- what stylua would do
  { Name = "Behavior",   Value = "JoinQueue" },  { Name = "Behavior", Value = "JoinQueue" },
  { Name = "PlanDepth",  Value = "1"         },  { Name = "PlanDepth", Value = "1" },
  ```

  It's available for deliberate use on a **single new file** (`stylua path/to/File.luau`).
  Format-on-save is intentionally not enabled. `src/shared/Spr.luau` is vendored third-party and
  is excluded via `.styluaignore` — never reformat it, it must stay diffable against upstream.

## Known-incomplete (scaffolded, not bugs)

- `GateController` / `DayEndController` are `print()` stubs — real UI not wired.
- Jail path: `ScoringService.onJailResult` exists but nothing calls it.
- `Classes.luau` is placeholder data — every class points both weapon slots at "Desert Eagle";
  nothing is applied to the character yet (no morph/weld, armor HP not wired to Humanoid).
- Only one event exists (`PowerOutage`) and it has no real gameplay effect.
- No tests anywhere in the repo.
