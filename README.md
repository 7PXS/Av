# Cmdr Interface Remake

A rebuilt, performance-optimised Cmdr (command-line) interface for Roblox private servers.

## Why this exists

The original decompiled Cmdr interface had several performance issues:

| Problem | Fix in this remake |
|---|---|
| Uses deprecated `wait()` everywhere | All calls replaced with `task.wait` / `task.defer` / `task.delay` |
| Every output line clones a template — never cleaned up | **Object pooling** for output lines + a 512-line rolling buffer |
| Window height recalculated synchronously on every line add | **Deferred batched** height updates (once per frame) |
| No cap on stored output | `MAX_OUTPUT_LINES` constant trims oldest lines automatically |
| Autocomplete rows are never recycled | **Row pooling** in AutoComplete module |
| Rapid typing fires autocomplete on every keystroke | **Debounced** `OnTextChanged` (configurable, default ~40 ms) |
| Mash-to-enable uses global upvalues | Clean instance state on the Window object |
| No cleanup path | `Window:Destroy()` and `AutoComplete:Destroy()` disconnect all events |

## Project structure

```
src/
├── CmdrClient/
│   ├── init.lua                 -- Top-level client module (config, flags)
│   ├── PrivateServerPanel.lua   -- Entry point: require(this)() to start
│   ├── CmdrInterface/
│   │   ├── init.lua             -- Wires Window + Cmdr together
│   │   └── Window.lua           -- Main console UI controller
│   └── Modules/
│       ├── AutoComplete.lua     -- Dropdown suggestion list (pooled rows)
│       ├── Dispatcher.lua       -- Command history storage
│       └── Util.lua             -- Lightweight helpers (tabstops, quoting)
└── ServerScripts/
    ├── CmdrServer.lua           -- Server-side command dispatcher
    └── SetupCommands.lua        -- Example commands (help, tp, kick, etc.)
```

## Setup in Roblox Studio

### Client side

1. Copy the `src/CmdrClient` folder into **ReplicatedStorage**.
2. Create a **ScreenGui** named `Cmdr` inside **StarterGui** with:
   - A **ScrollingFrame** named `Frame` (the console window)
     - Add a **UIListLayout** (`SortOrder = LayoutOrder`)
     - Add a **UIPadding** (e.g. 8px all sides)
     - A **TextLabel** named `Line` (the output-line template)
     - A **Frame** named `Entry` containing:
       - A **TextLabel** (the prompt label, e.g. `Player@Server$`)
       - A **TextBox** (where the user types commands)
3. In a **LocalScript** (StarterPlayerScripts or StarterGui), run:

```lua
local PrivateServerPanel = require(game.ReplicatedStorage.CmdrClient.PrivateServerPanel)
PrivateServerPanel()
```

### Server side

1. Copy `src/ServerScripts` into **ServerScriptService**.
2. In a server **Script**, run:

```lua
require(script.Parent.SetupCommands)  -- registers commands + starts listening
```

### Configuration

Pass a config table when creating `CmdrClient`:

```lua
CmdrClient.new({
    PlaceName              = "My Server",
    Enabled                = true,
    MashToEnable           = false,       -- require rapid key presses to enable
    ActivationKeys         = { Enum.KeyCode.F2 },
    ActivationUnlocksMouse = true,        -- free cursor while console is open
    HideOnLostFocus        = true,        -- hide console on outside click
})
```

### Adding custom commands

```lua
local CmdrServer = require(path.to.CmdrServer)
local server = CmdrServer.new()

server:Register("mycommand", {
    Description = "Does something cool",
    Run = function(context, arg1, arg2)
        return "Result: " .. tostring(arg1)
    end,
})
```

## Key binds

| Key | Action |
|---|---|
| **F2** (default) | Toggle console |
| **Tab** | Accept autocomplete suggestion |
| **Up / Down** | Browse command history or autocomplete list |
| **Enter** | Execute command |
| **Click outside** | Hide console (when `HideOnLostFocus` is on) |

## Performance notes

- **Object pooling**: Output lines and autocomplete rows are recycled rather than destroyed/re-created. This eliminates GC pressure during heavy logging.
- **Deferred layout**: `_scheduleHeightUpdate` ensures the window size is recalculated at most once per frame regardless of how many lines are added in a batch.
- **Input debounce**: `OnTextChanged` fires after a short delay, preventing autocomplete storms from fast typing.
- **Rolling buffer**: Output is capped at 512 lines. Oldest lines are pooled (not destroyed) for reuse.

## License

Do whatever you want with it.
