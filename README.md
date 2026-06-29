# luffy-boilerplate

A structured Roblox game boilerplate using Rojo, Wally, Selene, and a custom service/controller architecture with React-Lua for UI.

---

## Toolchain

| Tool | Purpose |
|---|---|
| [Rokit](https://github.com/rojo-rbx/rokit) | Manages the per-project tool versions |
| [Rojo](https://rojo.space) | Syncs files between your filesystem and Roblox Studio |
| [Wally](https://wally.run) | Lua package manager |
| [wally-package-types](https://github.com/JohnnyMorganz/wally-package-types) | Patches Wally shims with Luau type exports so the LSP works |
| [Selene](https://kampfkarren.github.io/selene) | Static analysis / linter for Luau |

---

## First-time setup

Run these four commands in order whenever you clone or pull fresh dependencies:

```bash
rokit install
wally install
rojo sourcemap --output sourcemap.json
wally-package-types --sourcemap sourcemap.json Packages
```

**What each step does:**
1. `rokit install` — downloads the exact tool versions pinned in `rokit.toml` (rojo, wally, selene, wally-package-types).
2. `wally install` — resolves `wally.toml` and populates `Packages/` and `ServerPackages/` with the Lua source.
3. `rojo sourcemap` — generates `sourcemap.json`, which maps Roblox instance paths to filesystem paths. The Luau LSP uses this to resolve `require()` calls.
4. `wally-package-types` — rewrites each Wally shim (e.g. `Packages/React.lua`) to include proper `export type` declarations. Without this step the LSP cannot resolve types from Wally packages.

> Re-run steps 2–4 any time you add, remove, or update a Wally package.

### Starting the sync

```bash
rojo serve
```

Then connect from the Rojo plugin inside Roblox Studio. Changes to files on disk sync live into Studio.

---

## Project structure

```
src/
  client/           → ReplicatedFirst
    Bootstrapper/   → entry point LocalScript + template scripts
    Controllers/    → client-side controller modules
    Modules/        → miscellaneous client modules
    UI/
      Common/       → React, ReactRoblox, Ripple, RootState, StoryBuilder wrappers
      Components/   → reusable React components
      Hooks/        → custom React hooks (useMotion, useTimer)
      Widgets/      → top-level UI screens mounted by UIController

  server/           → ServerStorage/Server
    Services/       → server-side service modules
    Modules/        → miscellaneous server modules
    main.server.luau → server entry point

  shared/           → ReplicatedStorage/Shared
    Network/        → Red networking wrapper + edit-mode mock
    RunContext.luau → environment flags (IsServer, IsStudio, etc.)
    Signal.luau     → re-exports sleitnick/signal
    Future.luau     → re-exports red-blox/future

  config/           → ReplicatedStorage/Config (game config modules)

Packages/           → ReplicatedStorage/Packages (populated by wally)
ServerPackages/     → ServerStorage/ServerPackages (populated by wally)
```

---

## Architecture

### Server — Services

`src/server/main.server.luau` scans all descendants of `ServerStorage` at startup. Any `ModuleScript` whose name ends in `Service` is automatically required and initialised.

**Lifecycle:**
1. All matching services are required and `Init` is called synchronously (in sequence). This is the safe phase to set up state that other services might depend on.
2. After all services have initialised, `Start` is called on each one via `task.spawn` (in parallel). Use `Start` for anything that runs continuously or needs to wait on other services.

**Creating a service:**

```lua
-- src/server/Services/MyService.luau
--!strict
local MyService = {}

function MyService.Init()
    -- runs synchronously before Start on any service
    print("MyService initialised")
end

function MyService.Start()
    -- runs in its own thread after all Init calls complete
    while true do
        task.wait(5)
        print("MyService tick")
    end
end

return MyService
```

The file just needs to be named `*Service.luau` and live anywhere under `src/server/`. No registration needed.

---

### Client — Controllers

`src/client/Bootstrapper/init.client.luau` is the client entry point. It scans `ReplicatedFirst` for any `ModuleScript` whose name ends in `Controller` and injects a template `LocalScript` (the `Controller` child) directly into that module.

The injected script (`Bootstrapper/Controller/init.client.luau`) handles the lifecycle:

1. **Require** — the controller module is required with error wrapping.
2. **Init** — if the module has an `Init` function, it is called synchronously.
3. **Wait for start** — the script waits on a `BindableEvent` called `StartEvent` (fired ~0.1s after all controllers have been injected). This gives all controllers a chance to initialise before any `Start` runs.
4. **Start** — if the module has a `Start` function, it is called via `task.spawn`.

**Creating a controller:**

```lua
-- src/client/Controllers/MyController.luau
--!strict
local MyController = {}

function MyController.Init()
    -- safe to require other modules, set up state
    print("MyController initialised")
end

function MyController.Start()
    -- runs after all controllers have initialised
    print("MyController started")
end

return MyController
```

The file just needs to be named `*Controller.luau` anywhere under `src/client/`. No registration needed.

---

### Shared modules

After `Start` fires on the client, the bootstrapper also injects a `Module` loader script into each direct child of `ReplicatedStorage/Shared`. This causes each shared module to be eagerly pre-required on the client side so they are warm in the require cache by the time controllers or UI code needs them.

On the server side, `main.server.luau` does the same: all direct children of `Shared` are pre-required via `task.spawn` after services start.

---

## Network

`src/shared/Network/init.luau` wraps [Red](https://github.com/red-blox/red) and provides a thin edit-mode shim.

- **In game / playtesting:** returns the real `Red` module.
- **In Studio edit mode** (`RunContext.IsEdit = true`): returns `mockNetwork.luau`, which routes events through in-memory signals so modules that depend on networking can be tested or previewed without an active server.

**Defining a network event:**

```lua
-- src/shared/Network/init.luau (or a separate NetworkDefs module)
local Network = require(game.ReplicatedStorage.Shared.Network)

local MyEvent = Network.Event("MyEvent", Guard.String)
```

See the [Red documentation](https://github.com/red-blox/red) for the full API.

---

## UI system

UI is built with [React-Lua](https://github.com/jsdotlua/react-lua) (`jsdotlua/react`). The `UIController` automatically mounts every widget in `src/client/UI/Widgets/`.

### Widgets

A widget is a `ModuleScript` in `src/client/UI/Widgets/` that returns one of three things:

| Return type | What UIController does |
|---|---|
| `function` | Treats it as an `FC<any>` and renders it into a new `ScreenGui` via React |
| `table` with `.Render` | Same as above using `table.Render` |
| `table` with `.Mount` | Calls `Mount(screenGui)` and parents the result to `PlayerGui` |

**Minimal React widget:**

```lua
-- src/client/UI/Widgets/HudWidget.luau
--!strict
local UI = script:FindFirstAncestor("UI")
local React = require(UI.Common.React)

local function HudWidget()
    return React.createElement("TextLabel", {
        Size = UDim2.fromOffset(200, 40),
        Text = "Hello, world!",
        BackgroundTransparency = 1,
        TextColor3 = Color3.new(1, 1, 1),
    })
end

return HudWidget
```

Drop the file in `Widgets/` and it is mounted automatically at runtime. No registration needed.

### RootState

Every React root is wrapped in `RootState.Driver`. This provides a React context with screen GUI properties (display order, insets, safe area, etc.) that components deeper in the tree can read and change via `RootState.Context`.

### Common wrappers

`src/client/UI/Common/` contains thin re-export wrappers for the UI packages:

| File | What it re-exports |
|---|---|
| `React.luau` | `jsdotlua/react` with all types |
| `ReactRoblox.luau` | `jsdotlua/react-roblox` |
| `Ripple.luau` | `littensy/ripple` (animation/motion) |
| `RootState.luau` | `Driver` component + `Context` |
| `StoryBuilder.luau` | Story creation helpers (see below) |

Always import from these wrappers, not directly from `Packages`, so you keep one import path and get the type annotations.

### Hooks

`src/client/UI/Hooks/`

- **`useMotion(initialValue)`** — creates a Ripple `Motion` object and returns a React binding that updates at 60 fps as the motion steps. Use this for any spring or tween animation.
- **`useTimer(framerate, callback, deps)`** — runs `callback(dt)` at the given framerate inside a `useEffect`. Used internally by `useMotion`.

---

## Stories (UI development)

The `StoryBuilder` module and `StoryController` let you preview widgets in isolation in Studio without running the full game.

**Writing a story:**

```lua
-- src/client/UI/Widgets/HudWidget.story.luau
--!strict
local UI = script:FindFirstAncestor("UI")
local StoryBuilder = require(UI.Common.StoryBuilder)
local HudWidget = require(script.Parent:WaitForChild("HudWidget"))

return StoryBuilder.Custom(HudWidget, {
    -- initial props
})
```

`StoryController` calls `mountStory("HudWidget.story")` on startup (edit the file to choose which story to preview). The returned callable mounts/unmounts the story into a `ScreenGui` in `PlayerGui`.

`StoryBuilder` also supports reactive props via `StoryBuilder.Binding(initialValue)` — values are stored as instance attributes so you can tweak them live in Studio's Properties panel while the story is mounted.

---

## RunContext

`src/shared/RunContext.luau` returns a frozen table of environment flags. Use it anywhere you need to branch on where code is running:

| Flag | True when |
|---|---|
| `IsServer` | Running on the server |
| `IsClient` | Running on the client |
| `IsStudio` | Running in Roblox Studio |
| `IsEdit` | Studio edit mode (not a test play) |
| `IsTestRun` | Studio playtest (not edit mode) |
| `IsOnline` | Live server (`JobId ~= ""`) |
| `IsRCC` | Live dedicated server |
| `IsTouch` | Touch device without keyboard |
| `IsTenFoot` | Console / ten-foot UI |
| `IsVR` | VR headset |

---

## Included packages

| Package | Used for |
|---|---|
| `jsdotlua/react` | Component-based UI |
| `jsdotlua/react-roblox` | React renderer for Roblox |
| `littensy/ripple` | Animations and motion |
| `red-blox/red` | Networking (client↔server events and functions) |
| `red-blox/future` | Async primitives (like Promise, but lighter) |
| `sleitnick/signal` | Typed in-process events |
| `sleitnick/trove` | Cleanup / connection management |
| `sleitnick/table-util` | Table utility functions |
| `red-blox/guard` | Runtime type validation |
| `evaera/promise` | Promise implementation |
| `anthony0br/documentservice` | *(server)* Data persistence |

---

## Adding a new Wally package

1. Add it to `wally.toml` under `[dependencies]` (or `[server-dependencies]`).
2. Run the setup sequence again:
   ```bash
   wally install
   rojo sourcemap --output sourcemap.json
   wally-package-types --sourcemap sourcemap.json Packages
   ```
3. Require it through a wrapper in `src/shared/` or `src/client/UI/Common/` so the rest of the codebase has a single import path.

---

## Linting

```bash
selene src
```

Config is in `selene.toml` (`std = "roblox+luau"`, `allow_unused_self = true`). The Roblox standard library definitions live in `roblox.yml` (generated by `selene generate-roblox-std` — re-run this when Roblox updates APIs).
