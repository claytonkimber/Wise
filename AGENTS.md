# Wise Addon: Technical Constitution

## Keeping This File Current (MANDATORY)

This file is the shared contract between the agents working on Wise (Claude Code,
Gemini, Jules) and the human. An agent that solves a problem and leaves the
knowledge only in a chat transcript has done half the work: the next agent — or
the next model — starts from zero and re-derives, or worse, re-breaks it.

**Write it down when the learning is durable.** The test is not "was this hard?"
but "would someone reasonably do the wrong thing without knowing this?"

Record here:

- **A behaviour of the WoW client that contradicts the obvious assumption** —
  an API that returns secret/nil where you'd expect a value, a call that silently
  no-ops, a version gate. These are the most expensive things to rediscover
  because the code looks correct.
- **An invariant that spans files** — "these three tables must agree", "this
  field must be carried through that filter". Anything a future edit can break
  from a distance, where the failure surfaces somewhere else.
- **A design decision with a rejected alternative** — especially a feature
  deliberately *not* shipped, or a route already tested and closed. Without the
  "we tried that, here's why it can't work", it gets re-attempted.
- **A tool's real behaviour vs its documented behaviour** — where the sim, the
  scanners, or CodeSight lie or mislead.

Do **not** record: one-off bug fixes with no general lesson, routine
troubleshooting steps, restatements of what the code plainly says, or a
changelog entry (that is what `CHANGELOG.md` and git history are for).

**Rules of upkeep:**

1. **Correct in place; never append a contradiction.** When a measurement
   supersedes an earlier claim, *delete the wrong claim* and say what replaced
   it. Two conflicting paragraphs are worse than none — the reader cannot tell
   which is current. (See the Combat Aura Secrecy section: an earlier, wrong
   theory was deleted outright rather than left alongside the correction.)
2. **Date and attribute measured facts.** Client behaviour is version-specific.
   A claim about secrecy or an API shape should say when it was measured and on
   what build, so a later patch can invalidate it honestly.
3. **Say what was tested and what was assumed.** "Verified in-game 12.1" and
   "inferred from PTR notes" carry different weight for the next agent deciding
   whether to trust it.
4. **A code comment pointing at `AGENTS.md "<Section>"` must resolve.** Several
   modules cross-reference sections by name; if you rename or remove one, fix
   the referring comments (`grep -rn 'AGENTS.md' --include='*.lua'`).
5. **Prune.** If a section describes a workaround for a bug the client has since
   fixed, or a file that no longer exists, remove it. Stale guidance is followed
   just as faithfully as current guidance.

**For cross-project learnings** (the simulator, Mechanic, Perfy), put the fact in
the project it belongs to and cross-reference rather than duplicating — a copy
drifts. Simulator behaviour goes in `_dev_/wow-ui-sim/AGENTS.md`; how *Wise* uses
those tools stays here.

## Project Goal
A high-performance World of Warcraft (Retail 11.0+, plus WoW Forever — see "WoW Forever (Camelot) Support") using pure LUA. Only use libraries if they provide a significant improvement in performance or usability.

## Tech Stack
- Language: Lua (WoW-variant)
- Framework:
- IDE: Antigravity 2026
- Agent Trio: Claude Code (Logic), Jules (Background Ops), Gemini (Arch)
- Tooling: Mechanic (addon lifecycle automation — MCP when connected, otherwise the
  file-queue bridge below); CodeSight MCP (structural map; see its section for current
  limits); wow-ui-sim (headless WoW client for UI-layout & visual verification);
  Perfy (`_dev_/Perfy`, flame-graph profiler for the live addon) — each has its own
  section below
- Docs: this file is the shared agent contract — see "Keeping This File Current"

### Code Editing & Token Efficiency: Direct Replacements & Diffs (MANDATORY)

**This policy applies to every agent working in this repository (Claude Code, Gemini, Jules, etc.):**

- **Always use git diffs and direct replacements instead of Python scripts.** When making changes to any file, always use direct text/block replacement tools (e.g. `replace_file_content`, `multi_replace_file_content`) or standard git diffs/patches.
- **Never write or execute ad-hoc Python scripts to edit files.** Creating temporary Python scripts or one-liners to perform search-and-replace, regex edits, or file rewrites wastes context tokens, incurs unnecessary execution round-trips, risks formatting/newline drift, and leaves extraneous scratch files in the workspace. Direct, targeted replacements and git diffs are significantly more token-efficient, transparent, and deterministic.

### Module Sizing & Architectural Granularity (MANDATORY)

**The aim for modules across this addon is to stay under the size threshold where file length impedes accurate, efficient LLM agent comprehension and modification:**

- **Target Module Size (100–400 lines):** Monolithic files (e.g., 2,000+ lines) must be broken up where possible into focused, single-responsibility modules of approximately 100–400 lines. Prefer a natural behavioural seam inside that range over an arbitrary cut that merely hits a line count — a cohesive 380-line module beats two 190-line halves that have to reach into each other.
- **Why Granularity Matters for LLM Pair Programming:**
  - **Context Window & Token Efficiency:** Compact files can be viewed, analyzed, and edited without saturating context or incurring huge token penalties from chunk offsets.
  - **Pinpoint Editing Accuracy:** Targeted direct replacements (`replace_file_content`) are much more reliable, deterministic, and resilient against misaligned blocks in smaller modules.
  - **Debugging & Isolation:** Decoupled 100–400 line files make localized debugging, unit testing, and sandbox execution (`sandbox-exec`) vastly simpler, faster, and less error-prone.
- **Incremental Refactoring:** When touching or adding to large existing files (such as `core/GUI.lua`), actively look for opportunities to carve out self-contained systems (e.g., specific overlay panels, animation handlers, widget builders, or discrete event drivers) into separate submodules registered in `Wise.toc`.

### Mechanic Usage Policy (token cost)

Mechanic tool calls return very large outputs and burn context tokens fast. **Use Mechanic sparingly:**

- Prefer local/built-in alternatives first: Read/Grep/Glob for navigation, `luacheck`/`stylua` via the shell for lint/format, and your own knowledge of the WoW API before reaching for `api-search`/`api-info`.
- Reserve Mechanic for what only it can do: in-game execution (`lua-queue`/`lua-results`/`addon-output`), sandbox runs with WoW API stubs, and the security/deprecation scanners before a release.
- Run the heavy scanners (`addon-security`, `addon-deprecations`, `addon-deadcode`, `addon-complexity`) once per change-set as a pre-merge gate, not after every edit.
- Never call Mechanic tools speculatively or "just to check" — each call should answer a specific question you cannot answer locally.

### Mechanic: the file-queue bridge (when the MCP is not connected)

**The Mechanic MCP is frequently NOT connected in Claude Code sessions.** When
`mcp__mechanic__*` tools are unavailable, in-game evaluation is still possible —
via a file, which is the path that actually gets used in practice:

- Write `MECHANIC_LUA_QUEUE = { { label = "...", code = [==[ ... ]==] } }` into
  `_dev_/!Mechanic/MechanicQueue.lua`. It executes at `!Mechanic`'s
  `ADDON_LOADED` **on every login and `/reload`** until the file is reset to
  `MECHANIC_LUA_QUEUE = {}`. Reset it when you are done, or your probe keeps
  firing for the rest of the user's play session.
- **It runs before other addons load.** Wrap any probe that inspects Wise (or
  any addon) in `C_Timer.After(n, ...)` — a probe that reads `Wise.VDC` at
  `ADDON_LOADED` sees `nil` and reports a false negative.
- Synchronous return values land in
  `MechanicDB.profiles.Default.luaEvalResults`; **deferred probes must print to
  chat and/or stash into `MechanicDB.profiles.Default.<key>` themselves.**
  SavedVariables are written **at logout**, so a probe result cannot be read back
  until the user exits or reloads.
- Read results from
  `WTF/Account/CLAYTONKIMBER/SavedVariables/!Mechanic.lua`.
- **This is a request to the human, not a self-service tool.** Queuing a probe
  requires the user to reload and, for SavedVariables results, to log out. Batch
  everything you want to learn into one probe rather than iterating one question
  per reload.

### Perfy: flame-graph profiling of the live addon

`_dev_/Perfy` is a fork of Perfy (branch `midnight-compat`) — a Lua flame-graph
profiler. Perfy's core APIs survived the 12.0 API break intact; the fork exists
for toolchain/compat fixes, not a rewrite. It is declared an **optional**
dependency, never a required one.

**Full workflow lives in `tools/README-profiling.md` — read it before profiling.**
`tools/perfy-profile.ps1` instruments the **real** addon at its real path (no
copies, no junction swapping), so what you profile is exactly what runs.

The non-obvious parts worth knowing before you start:

- **Instrumentation rewrites `.lua`/`.toc` files in place, so "restore" means
  git.** Uncommitted tracked changes block `-Instrument`; `-Force` auto-stashes
  and `-Restore` pops that exact stash back by commit sha. Untracked files are
  never touched. `-Restore` is idempotent and safe after a failed run.
- **`/reload` after `/perfy stop` is REQUIRED** — that is what writes the capture
  to disk. Skipping it loses the run.
- **30 seconds is the recommended capture.** The analyzer is the binding
  constraint (~400 bytes of RAM per trace entry: 30s ≈ 2.2M entries ≈ 0.8 GB;
  240s+ tends to OOM), and the client grows ~1 GB/min while tracing because
  Perfy disables the GC to keep measurements clean. **Longer is not better** — a
  long capture averages away the thing you are hunting.
- **Captures are not comparable unless you control the conditions.** Perfy's own
  instrumentation inflates absolute numbers, so only compare runs to each other,
  and only with matched duration, visible button count (the dominant scaling
  factor), and activity level. Wait a few seconds after `/reload` before starting
  so the one-time rebuild does not land in the trace.
- **Choosing between profilers:** `/wise cpu` (see Performance) is the cheap
  first stop for "is Wise costing anything, and where — frames or handlers".
  Reach for Perfy when you need a **call-graph attribution** of that cost, since
  it names the actual functions. Do not instrument to answer a question
  `/wise cpu` already answers.

### UI & Visual Verification (wow-ui-sim)

`wow-ui-sim` is a headless WoW UI client (Rust) that loads the real Blizzard base UI plus Wise and renders/inspects frames **without launching the game**. It lives at `Interface/_dev_/wow-ui-sim` and runs as a Docker image (`wow-ui-sim:12.0.7`). It is the only tool in this stack that can observe **actual frame geometry and rendered pixels** out-of-client.

**Use it ONLY when a task needs out-of-client UI ground truth, specifically:**
- **UI placement / anchoring** — verifying a frame's resolved position, size, anchor point, strata, or parent after an edit-mode / layout change (`dump-tree` returns the computed frame tree with coordinates).
- **Graphics / visual issues** — confirming a texture, mask, atlas crop, color, or layer order actually renders as intended (`screenshot` produces a `.webp` of the rendered UI).
- **Layout refinements** — before/after comparison of a positioning or sizing tweak, where "does it look right" can't be answered by reading Lua.
- **Headless regression of load-time behavior** — `run-tests Wise` runs `Wise/tests/smoke.lua` (addon loads clean, globals present); `lua-errors` dumps unique Lua errors as JSON.

**Do NOT invoke it unless the task is in that scope.** It is a multi-second Docker run (and `screenshot` renders a full frame), far heavier than reading code or running luacheck. Logic, API-signature, taint, and dependency questions never need it — answer those locally or with Mechanic. If a change is purely non-visual (a conditional, a data structure, an event wiring), there is no reason to start the simulator.

**How to run** (Bash tool; PowerShell is unavailable in-session):
```bash
DOCKER="/c/Program Files/Docker/Docker/resources/bin/docker.exe"
WISE="C:\Program Files (x86)\World of Warcraft\_retail_\Interface\AddOns\Wise"

# tests / frame geometry / lua errors — use the current tag (12.1.5, matches live client)
MSYS_NO_PATHCONV=1 "$DOCKER" run --rm \
  -v "${WISE}:/app/Interface/AddOns/Wise" \
  wow-ui-sim:12.1.5 <command>      # run-tests Wise | dump-tree [-f Filter] | lua-errors

# screenshot — also mount a host output dir, then Read the .webp back
OUTDIR="<some scratch dir>"; mkdir -p "$OUTDIR"
MSYS_NO_PATHCONV=1 "$DOCKER" run --rm \
  -v "${WISE}:/app/Interface/AddOns/Wise" \
  -v "${OUTDIR}:/out" \
  wow-ui-sim:12.1.5 screenshot -o /out/wise.webp
```
- `MSYS_NO_PATHCONV=1` stops git-bash mangling the `:/app/...` mount path.
- The Dockerfile's `BLIZZARD_UI_TAG` default tracks the live client (`12.1.5` as
  of 2026-11-07); rebuild with `--build-arg BLIZZARD_UI_TAG=<tag>` after a
  client patch to keep every command (including `run-tests`) current.
- **`screenshot` renders via software Vulkan (Mesa lavapipe) baked into the image** — no GPU/`--gpus` needed, deterministic, ~1600x1200 `.webp`. The `XDG_RUNTIME_DIR is invalid` warning it prints is harmless (offscreen render, no Wayland session). Read the resulting `.webp` to see the rendered UI.
- New UI test cases go in `Wise/tests/*.lua` using the simulator's `test(...)`/`async_test(...)` + `assertEquals` framework — this is separate from the in-client `tests.xml` QA checklist.

#### Simulator gotchas that have cost real debugging time

These are behaviours of the sim itself, not of Wise. A green suite here is not
proof of a working addon, and a red one is not always your bug.

- **There is no test asserting 12.1 intrinsics are absent — a prior version of
  this file claimed one existed (82/82 on 12.0.7 vs 80/82 on 12.1.0) and that
  was wrong; no such test file exists in the repo.** `run-tests` is not pinned
  to any particular image tag; use whichever tag `BLIZZARD_UI_TAG` currently
  defaults to (verified 2026-11-07: identical scores on both `12.0.7` and
  `12.1.5`). As of 2026-11-13 the suite is fully green on `12.1.5`: 155/155. A
  failure is now a real signal, so don't accept a "pre-existing" red count again.
  `Compat.hasAuraWidgets` (`core/Compat121.lua`)
  is `false` on both images regardless of tag — the sim does not implement
  `AuraContainerTemplate`'s `AddAuraSlot`, a sim capability gap (see "Probe the
  capability, not the template name" above), not a version difference. If you
  need to confirm the sim's 12.1 capability surface, probe directly with
  `--exec-lua` rather than trusting image tag alone.
- **A failing sync test prints no failure text — the file just vanishes from the
  output** while its failures still count in the total. To see *why* one failed,
  run the assertions at **file scope** and `error()`: the load-error branch does
  print, with full text. Delete the probe file afterwards.
- **Never stub the global `print` in a test helper.** The runner reports failures
  through it, so a helper that silences `print` swallows every later file's
  failure output and makes a red suite look green.
- **Files in `tests/` share one Lua state and run in alphabetical order, so a
  global a file leaves behind breaks every LATER file.** Assign globals only
  inside a helper that restores them, even on error: `pcall` the body, restore,
  re-raise (`withVehicleEnv` in `vehicle_bar_macros.lua` and `withBarState` in
  `override_bar_exclusive.lua` show the pattern). Never assign at file scope.
  The sim also loads EVERY `.lua` in `tests/`, so a standalone `lua5.1` script
  does not belong there.
  - Measured 2026-11-13: `test_vehicle_bar_fix.lua` was a standalone script. At
    file scope it overwrote `CreateFrame`, `UIParent`, `C_Spell` and more, then
    died on `loadfile` (nil in the sim). All five `tooltips.lua` tests failed
    behind it, though they pass alone. Both read as "pre-existing failures" for
    months. When one file fails, run it alone before debugging it.
- **Find result lines with grep, not `tail`.** A passing file's `✓` line can be
  printed mid-output, between blocks of Blizzard noise (`addon_magic_state.lua`
  did this), so a file missing from the tail has not necessarily failed. The
  final `N tests, X passed, Y failed` line is the authority.
- **TestFramework's `assert*` helpers take no message argument.** Detail passed
  as an extra argument is silently dropped. Raise your own `error(msg, 2)` where
  the failing value matters, as `check()` in `vehicle_bar_macros.lua` does.
- **The sim does not fire a wrapped PreClick on `Click()`, but `SecureHandlerExecute` runs restricted code.** Measured 2026-11-29 on 12.1.5: a `SecureHandlerWrapScript(btn, "PreClick", ...)` body never ran on `btn:Click()`, and `SecureHandlerExecute(frame, body)` did, with `SecureCmdOptionParse` available (no modifier can be held, so `[mod]` is always false). To test secure snippet logic, run it through `SecureHandlerExecute` with `local _rv_ref = self` (see `tests/per_press_macros.lua`).
- **`--exec-lua` is the fastest way to see a failure.** It is a **global** flag,
  not a `run-tests` option, so pair it with a cheap subcommand:
  `--exec-lua '<code>' dump-tree -f NoSuchFrame`. Its `print` output *does*
  reach the output, unlike per-test failure text. A host mount for a script file
  often will not resolve — inline the code rather than using `@/path`.
- **Sim absence ≠ API removal.** `GetUnitSpeed` reads nil under the sim but
  exists in the live client. Before "fixing" a nil API the sim reports, check
  whether other live addons call it, and guard defensively
  (`local fn = Localized or _G.Name`) rather than migrating to a replacement that
  may not exist.
- **Hoisted upvalues defeat `_G` stubbing.** `core/GUI.lua` hoists
  `local InCombatLockdown = InCombatLockdown` at the top, so a test that stubs
  `_G.InCombatLockdown` silently exercises the **live** path and passes for the
  wrong reason. Where a test must control such a value, add an explicit seam
  (e.g. `Wise._forceCombatSampling`, nil in normal play) and **mutation-test** to
  prove the guarded branch is actually reached. APIs resolved at call time
  (`_G.Foo` *inside* the function) remain stubbable.
- **Frame globals and `C_*` namespaces cannot be replaced from test code.**
  `MerchantFrame = {...}` or `_G.C_UnitAuras = {stub}` silently do nothing —
  both resolve through the sim's registries. Patch **fields** on the existing
  table (`C_UnitAuras.GetPlayerAuraBySpellID = stub`) and restore the originals
  afterwards; for frames use `_G.MerchantFrame`, or just `:Show()`/`:Hide()` the
  real one and restore its prior state.
- **Only three non-Blizzard addons exist in the sim:** `Wise`, `TestFramework`,
  `__BuiltIn`. A test needing a second real installed addon must use
  `TestFramework` — anything else returns nil from `C_AddOns.GetAddOnInfo` and
  silently changes what the code under test does.
- **`OnGamePadButtonDown`/`OnGamePadStick` are not recognised script handlers**
  in the sim and throw on `SetScript`, though real WoW and ConsolePort both rely
  on them. See the Gamepad section — the `pcall` lives in the addon code.
- **UIPanel mutual exclusivity is not modelled.** The sim does not reproduce the
  real panel manager's area competition (opening `CharacterFrame` should close
  `MerchantFrame`; they share the "left" slot). A passing suite is not proof that
  code touching two `UIPanelWindows`-registered frames together is safe — verify
  that class of interaction against Blizzard source or in-game.
- **Known harmless noise:** Blizzard `MoneyFormatter`/`GameTooltipConstants`
  errors (`Enum.CurrencyType`, `MoneyFormatterUtil` nil) are pre-existing sim
  gaps, not addon faults.
- **Docker Desktop must be running first** (`Start-Process "C:\Program
  Files\Docker\Docker\Docker Desktop.exe"`, ~1 min to become ready). If the
  daemon is down, the run fails with a `npipe:////./pipe/dockerDesktopLinuxEngine`
  connect error — that is the daemon, not your test.

### Choosing the tool: wow-ui-sim vs Mechanic (token efficiency)

These two are **complementary, not overlapping** — they answer different questions, so pick by what you actually need and don't run both for one question:

| Question you have | Tool | Why |
|---|---|---|
| Where does this frame end up? What's its anchor/size/strata after my change? | **wow-ui-sim** `dump-tree` | Only it computes real resolved frame geometry from the loaded UI. |
| Does this texture/mask/atlas/color render correctly? | **wow-ui-sim** `screenshot` | Only it produces actual rendered pixels. |
| Does the addon load without Lua errors at startup? | **wow-ui-sim** `run-tests`/`lua-errors` | Real Blizzard base UI + full load sequence, no game client. |
| Is this WoW API real / what's its signature / is it deprecated? | **Mechanic** `api-search`/`api-info`/`addon-deprecations` | Mechanic owns the version-pinned API + deprecation DB; the sim doesn't answer API-shape questions. |
| Does this isolated Lua logic behave correctly (no rendering)? | **Mechanic** `sandbox-exec` | Quick API-stubbed logic check; far lighter than booting the sim. |
| Run a snippet inside my **actual** running game and read output? | **Mechanic** `lua-queue`/`lua-results`/`addon-output` | In-client execution — the sim is out-of-client, it can't see live game state. |
| Taint / combat-lockdown / security audit; dead code; complexity; format/lint. | **Mechanic** scanners | Static analyzers; nothing visual, no sim needed. |

**Strong points.** Mechanic = the *static + in-client + API-knowledge* layer (API DB, deprecations, security/taint/dead-code/complexity scanners, sandbox logic runs, real-game execution & output capture, asset/atlas pipeline). wow-ui-sim = the *out-of-client rendering + real-frame-geometry* layer (computed layout, rendered pixels, full base-UI load).

**Rules of thumb for a robust, token-cheap workflow:**
1. **Default to neither** — Read/Grep/Glob + your WoW knowledge + shell `luacheck`/`stylua` answer most questions for free.
2. **Direct replacements over Python scripts** — Always use git diffs and direct editor replacements (`replace_file_content`, `multi_replace_file_content`) instead of Python scripts to modify files, conserving tokens and execution steps.
3. **Reach for Mechanic** for API truth, in-game runs, and pre-merge static scans (used sparingly per the policy above).
4. **Reach for wow-ui-sim** only for the UI-layout / visual / load-time questions in its scope — when "does it look/sit right" genuinely can't be read from the code.
5. **Never run both for the same question.** If you can answer it statically or via API lookup, don't boot the sim; if you need pixels or resolved geometry, the sim is the *only* answer and Mechanic won't help.

## Taint Avoidance (MANDATORY)

WoW's taint system tracks which code "touched" a value or frame. If addon (tainted) code modifies a protected value, the client blocks the action and throws an "action blocked" error. Every rule below exists to prevent taint from propagating into the secure execution path. **These rules are non-negotiable — violating any of them can silently break combat functionality.**

### The Two Worlds: Secure vs Insecure

All addon code executes in one of two contexts. Never mix them.

| | Secure (Restricted) | Insecure (Normal Lua) |
|---|---|---|
| **Runs in** | `SecureHandlerWrapScript` snippets, `_onstate-*`, `_onshow`, `_onhide` attribute handlers | Regular scripts (`OnClick`, `OnUpdate`, `OnShow`, `OnHide`), tickers, event handlers |
| **Can do** | `self:GetAttribute()`, `SetAttribute()`, `GetFrameRef()`, `SetBindingClick()`, `ClearBindings()`, `SecureCmdOptionParse()`, `newtable()`, `tinsert()`, `math.*`, `string.*` (subset), `owner:*` | Full Lua standard library, all WoW API calls, frame creation, texture manipulation |
| **Cannot do** | Call `function` keyword, access global addon tables, call WoW C API, create frames | Modify secure frame attributes during combat, show/hide secure frames during combat |
| **Data bridge** | Read/write via `GetAttribute()`/`SetAttribute()` on the frame itself | Read via `GetAttribute()` anytime; write via `SetAttribute()` only out of combat |

### Rule 1: Guard Every Secure Frame Mutation with `InCombatLockdown()`

Any code that calls `SetAttribute()`, `Show()`, `Hide()`, `SetParent()`, `SetPoint()` (directly on a secure frame), `RegisterStateDriver()`, `UnregisterStateDriver()`, `SetOverrideBindingClick()`, or `ClearOverrideBindings()` on a **secure frame** MUST be wrapped:

```lua
if InCombatLockdown() then return end
frame:SetAttribute("type", "spell")
```

**No exceptions.** If a code path can theoretically reach a secure mutation, it must be gated. This includes callbacks, event handlers, and timer functions that may fire during combat.

### Rule 2: Never Use the `function` Keyword in Restricted Snippets

The WoW restricted execution environment forbids the `function` keyword entirely. To reuse logic across secure snippets, use Lua string concatenation to inline a code block:

```lua
local SHARED_BLOCK = [[
    do
        local count = self:GetAttribute("count") or 0
        -- shared logic here
    end
]]

SecureHandlerWrapScript(btn, "PreClick", btn, [[
    ]] .. SHARED_BLOCK .. [[
    -- additional PreClick logic
]])
```

Wrap reusable inline blocks in `do ... end` to avoid variable name collisions.

### Rule 3: Communicate Between Worlds via Attributes Only

Secure snippets cannot access addon tables, upvalues, or globals. The ONLY data bridge is frame attributes:

```lua
-- Insecure side (out of combat): write data as attributes
btn:SetAttribute("isa_spell_1", "Fireball")
btn:SetAttribute("isa_cond_1", "[harm,nodead]")
btn:SetAttribute("isa_count", 1)

-- Secure side (PreClick snippet): read and act on attributes
local spell = self:GetAttribute("isa_spell_1")
local cond = self:GetAttribute("isa_cond_1")
```

**Never** store complex Lua tables as attributes. Flatten data into indexed key patterns (e.g., `isa_type_1`, `isa_type_2`, ..., `isa_count`).

### Rule 4: Use Frame References, Not `/click` Commands

To toggle or interact with another secure frame from a secure snippet, use `SetFrameRef()` + `GetFrameRef()`:

```lua
-- Insecure setup (out of combat):
parentBtn:SetFrameRef("child_group", childFrame)

-- Secure snippet:
local child = self:GetFrameRef("child_group")
if child then
    child:SetAttribute("state-manual", "show")
end
```

**Never** use `/click FrameName` in macrotext to trigger other secure frames — this is an unreliable taint vector.

### Rule 5: Proxy Anchor Pattern for Combat-Safe Positioning

Secure frames cannot be repositioned during combat. Use an insecure proxy anchor:

```lua
-- Creation (one-time):
local anchor = CreateFrame("Frame", nil, UIParent)  -- insecure, freely movable
local secureFrame = CreateFrame("Frame", name, UIParent, "SecureHandlerStateTemplate")
secureFrame:SetPoint("CENTER", anchor, "CENTER")     -- secure frame follows anchor

-- Runtime (even in combat):
anchor:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x, y)  -- moves the insecure anchor
-- secureFrame follows automatically without any secure mutation
```

### Rule 6: Separate State Drivers from Custom Conditions

`RegisterStateDriver()` accepts only **native WoW macro conditionals** (`[combat]`, `[spec:1]`, `[mounted]`, etc.). Custom addon conditions (bank open, undermouse proximity, addon-specific states) must be evaluated in insecure tickers and pushed to the secure frame via `SetAttribute()`:

```lua
-- CORRECT: Native conditionals in state driver
RegisterStateDriver(frame, "game", "[combat] show; hide")

-- CORRECT: Custom conditions in insecure ticker
C_Timer.NewTicker(0.5, function()
    if InCombatLockdown() then return end
    local state = IsBankOpen() and "show" or "hide"
    frame:SetAttribute("state-custom", state)
end)

-- WRONG: Custom function in state driver string (will taint)
-- RegisterStateDriver(frame, "game", "[combat] show; " .. myAddonCheck())
```

### Rule 7: Reset Attributes Before Reassignment

When changing a button's action, always clear ALL action attributes before setting the new ones. Stale attributes from a previous action type can cause the wrong action to fire:

```lua
btn:SetAttribute("type", nil)
btn:SetAttribute("spell", nil)
btn:SetAttribute("item", nil)
btn:SetAttribute("macro", nil)
btn:SetAttribute("macrotext", nil)

btn:SetAttribute("type", newType)
btn:SetAttribute(newAttr, newValue)
```

### Rule 8: Never Hook, Replace, or Read Protected Blizzard Frames

- **No `hooksecurefunc()`** on Blizzard secure functions unless absolutely necessary and fully understood.
- **No reading** of protected frame properties (e.g., iterating `ActionBarFrame` children) — this spreads taint to your addon's call stack.
- **No `getglobal()`** on Blizzard frame names during combat — use `_G[name]` only out of combat and cache the reference.
- **No overwriting** Blizzard globals or metatable methods.
- **A *global* secure hook (e.g. `hooksecurefunc("RegisterStateDriver", ...)`) fires for every caller in the game, not just Wise's own frames.** Running Wise's closure inside Blizzard's own secure call stack (e.g. compact unit-frame health-color updates during `GROUP_ROSTER_UPDATE`) taints frames Wise never manages, surfacing as `"secret number value"` compare errors deep in Blizzard code. Any global secure hook MUST early-out via a cheap name/identity check (e.g. a precomputed `managedDriverNames` hash set) **before** touching any secure API or doing real work — never run the hook body "just to check" on every frame.

### Numeric Taint Stripping

`tonumber(n)` on an already-numeric tainted value is an **identity operation — it does NOT strip taint.** Only a string→number round-trip or arithmetic produces a fresh, untainted value. When a number originates from a secure frame/API (CooldownViewer children, action bar buttons, spec info, `C_Spell` override/lookup results) and will be used as a table key, in a comparison, or passed back through user code, route it through **`tonumber(tostring(value))`**, not plain `tonumber(value)`.

**Taint ≠ secrecy, and the round-trip does NOT reliably detect a secret.** `tostring(secret)` does *not* throw — it returns a **secret string**, which survives the round-trip and only explodes on the *next* comparison, far from the real cause. Verified in isolation: given a secret, `tonumber(tostring(v))` alone yields a readable number; only `issecretvalue` rejects it.

Use the client primitives instead — **`issecretvalue(v)`** for values, **`issecrettable(t)` before indexing** a possibly-secret table (indexing one throws, and `issecretvalue` cannot catch that). Both are real 12.0 globals, beside `issecure`/`issecurevalue`. Guard for their absence and keep the round-trip as fallback. See `SecretSafeNumber` in `modules/IndicatorRules.lua`.

### Rule 9: Use `SecureCmdOptionParse()` for Condition Evaluation in Restricted Context

Inside secure snippets, `SecureCmdOptionParse()` is the only way to evaluate WoW macro conditionals:

```lua
-- Inside a secure snippet:
local cond = self:GetAttribute("isa_cond_1")
if cond then
    local result = SecureCmdOptionParse(cond)
    if result and result ~= "" then
        -- condition matched
    end
end
```

This function is available in the restricted environment and evaluates standard WoW conditionals (`[combat]`, `[spec:1]`, `[mod:shift]`, etc.) without taint.

### Rule 10: Insecure UI Updates Are Always Safe

The following operations are always safe in insecure context, even referencing secure frames:

- `btn:GetAttribute("type")` — reading attributes never taints
- `SetTexture()`, `SetText()`, `SetVertexColor()` — texture/font updates on any frame
- `SetCooldown()`, `SetDesaturated()` — visual state changes
- `GetCursorInfo()` — reading drag-and-drop state
- `C_Spell.GetSpellInfo()`, `C_Item.GetItemInfo()` — API data lookups
- `CreateFrame()` for non-secure frames (UI chrome, options panels, tooltips)

These insecure updates are safe to run from event handlers, `OnShow`, or tickers. **Prefer event-driven updates over polling tickers** (see Rule 12) — these operations are safe *when* they run, but running them on a fast unconditional ticker is the dominant avoidable CPU cost.

### Rule 12: Drive Updates From Events, Not Polling Tickers (Performance)

Insecure UI updates are safe (Rule 10), but a `C_Timer.NewTicker` that re-runs a per-button refresh loop several times per second — forever, whether or not anything changed — is the single largest source of avoidable idle CPU in this addon. A profiling pass measured one such 0.2s per-group ticker at ~22 ms/sec, ~80% of Wise's total idle cost.

**The rules:**

1. **Default to events.** Dynamic icon/cooldown/state refreshes are driven by a central event frame (`DynamicRefreshDriver` in `core/GUI.lua`). A group registers its refresh closure on `f._dynamicRefresh` + `Wise._dynamicGroups[f]`; the driver runs it only when a relevant event fires (`ACTIONBAR_*`, `UPDATE_*_ACTIONBAR`, `UPDATE_EXTRA_ACTIONBAR`, `SPELL_UPDATE_*`, `UPDATE_SHAPESHIFT_FORM`, `PLAYER_SPECIALIZATION_CHANGED`, `SPELLS_CHANGED`, `PLAYER_TARGET_CHANGED`, `UPDATE_MOUSEOVER_UNIT`, vehicle events, `BAG_UPDATE_COOLDOWN`). Add new dynamic state to the driver's event list, don't add a ticker.

2. **Coalesce event bursts.** Many events fire together (stance + spec + bar swap on a single action). Funnel them through `Wise.CreateCoalescer(fn, name)` (`Wise.lua`) so a burst costs one refresh pass, not N. It is a hidden frame whose shown state is the pending flag and whose `OnUpdate` hides itself before running `fn`: no allocation per schedule, nothing runs while idle, and a throwing `fn` can't wedge it. Don't write new `pending` + `C_Timer.After(0, function() ... end)` coalescers on combat paths: each schedule allocates a closure and a timer, and in combat that was several per frame. (One-off deferrals in the options GUI are fine as they are.)

3. **Skip in combat, flush on exit.** Refreshes that touch secure attributes no-op in combat anyway — don't even schedule them while `InCombatLockdown()`; register `PLAYER_REGEN_ENABLED` to flush a single refresh on combat exit.

4. **Poll only the genuinely event-less.** Three inputs have no event: modifier keys (`[mod:shift]`), spell range, and Blizzard's Assisted Combat suggestion. Flag just the groups with modifier conditions (`f._needsPoll`) and serve them from one shared slow ticker (0.3s), not a ticker per group. Groups without modifier conditions poll zero times. Range and the suggestion each have ONE gated driver frame in `core/effects/`; see "Effect Drivers" below for the gating that keeps them idle.

5. **Gate per-frame `OnUpdate` on visibility.** A mouse-follow / cursor-tracking `OnUpdate` must `if not frame:IsShown() then return end` — `OnShow` handles positioning on appear, so tracking while hidden is pure waste.

6. **Zero-allocation hot loops.** In any per-frame or high-frequency loop, hoist closures out of the loop (reuse one closure with scratch upvalues rather than allocating per iteration); only call `SetTexture`/`SetAttribute`/etc. when the value actually changed (cache the last value and compare). The taint-safe `pcall(closure)` pattern for secret-number arithmetic must reuse a single hoisted closure, never `pcall(function() ... end)` inside a loop.

7. **API calls that return tables or objects are allocations too** (measured 2026-12-19: the cooldown pass was ~129 KB and the dynamic refresh ~160 KB per run, from these, not from closures). In the cooldown pass: read a spell's cooldown and charges through `ReadSpellCooldown` / `ReadSpellCharges` (`core/GUI.lua`). They reuse one read per spell per frame, and their `cdReadGen` counter is bumped by every cooldown-changing event, so add any new event of that kind to its frame. Paint spell swipes with `CooldownUtil.applySpellDuration`, which fetches the DurationObject only when the cached swipe tuple changed: fetching it first and then discarding it on a cache hit was the old cost. Parses of config text (condition strings, macro text) are cached per string in `ConditionString.lua` and `Actions.lua`; cache the PARSE, never the evaluated result, which must follow live state.

**Diagnostics:** `/wise cpu start` → wait → `/wise cpu` measures a time-boxed delta of Wise-owned frames (tagged via `_wiseProfileName`), splitting cost into "in frames" vs "elsewhere (tickers/handlers)". Use it before/after any perf change. For a one-time hitch the instant combat starts (which a sustained window averages away), `/wise cpu enter` arms a `PLAYER_REGEN_DISABLED` probe that times the combat-enter frame (`debugprofilestop` delta) and ranks per-addon CPU across it, separating Wise's share from Blizzard's unavoidable secure-frame re-eval; re-run it to print the breakdown, `/wise cpu enter clear` to reset. Similarly, `/wise cpu leave` (or `/wise cpu exit`) arms a `PLAYER_REGEN_ENABLED` probe that measures the combat-exit frame and subsequent deferred frame (dynamic refresh pass, indicators), ranking per-addon CPU and isolating Wise's internal routines (`UpdateAllCooldowns`, `RefreshAllDynamicGroups`, `UpdateGroupDisplay`, `ResetSequences`). All of this requires `scriptProfile=1` (the command enables it; needs one `/reload` to take effect) and is session-only (no SavedVariables writes).

### Rule 11: Bindings Must Use Secure Channels

Override bindings (`SetOverrideBindingClick`) must be set from insecure code out of combat, OR from secure `_onshow`/`_onhide` handlers:

```lua
-- Secure _onshow: safe to set bindings
f:SetAttribute("_onshow", [[
    local key = self:GetAttribute("keybind_1")
    local btnName = self:GetAttribute("btn_name_1")
    if key and btnName then
        self:SetBindingClick(true, key, btnName)
    end
]])

-- Secure _onhide: always clean up
f:SetAttribute("_onhide", [[
    self:ClearBindings()
]])
```

**Never** set override bindings from an insecure `OnShow` script during combat — use the secure attribute handler instead.

### Automated Security Analysis

Use `mcp__mechanic__addon-security` to detect combat lockdown violations, taint risks, and unsafe eval patterns. Run it once as a pre-merge gate when a change-set touched secure frame code or visibility logic — not after every edit (see Mechanic Usage Policy). This complements the manual checklist below.

### Quick Reference: Taint Danger Checklist

Before merging any code, verify:

- [ ] Every `SetAttribute()` on a secure frame is gated by `if InCombatLockdown() then return end`
- [ ] No `function` keyword appears in any string passed to `SecureHandlerWrapScript` or set as `_onstate-*`/`_onshow`/`_onhide` attribute
- [ ] No secure snippet references global addon tables (`Wise`, `WiseDB`, etc.)
- [ ] No `/click FrameName` used for inter-frame communication (use `SetFrameRef`/`GetFrameRef` instead)
- [ ] All action attributes cleared before reassignment (type, spell, item, macro, macrotext)
- [ ] Custom conditions evaluated in insecure tickers, not inside `RegisterStateDriver()` strings
- [ ] No `hooksecurefunc()` on Blizzard protected functions
- [ ] No direct `SetPoint()`/`Show()`/`Hide()` on secure frames without combat check
- [ ] Override bindings set only from secure handlers or out-of-combat insecure code
- [ ] Inline shared logic uses string concatenation + `do...end` blocks, not `function` definitions

## Coding Standards
- **Locals First:** Always use `local` variables for functions and data to avoid global namespace pollution.
- **Naming:** Use CamelCase for global table `Wise` and functions; use camelCase for local variables.
- **Frames:** Prefer modern `Mixins` over legacy XML templates when possible.
- **Table Management:** When clearing tables, use the built-in `wipe(table)` function to safely and efficiently clear the contents without creating memory garbage collection overhead.
- **Code Organization:** To prevent bloating `Wise.lua`, large default configurations and standard loadout bars (such as the Demo bar) should be created as separate files in the `modules/` directory and dynamically hooked into `Wise.lua` for initialization and resets.
- **Optimization:** Optimize performance where possible, e.g., pre-parsing condition strings or using O(1) lookups in `modules/States.lua`. For per-frame/recurring work, follow Rule 12: event-driven over polling, coalesce bursts, gate `OnUpdate` on visibility, and keep hot loops zero-allocation.
- **Formatting:** Use `mcp__mechanic__addon-format` (StyLua) to auto-format code to match project style guidelines.
- **Deprecations:** Use `mcp__mechanic__addon-deprecations` to scan for deprecated API calls that need updating for current and upcoming WoW versions.
- **Dead Code:** Use `mcp__mechanic__addon-deadcode` to detect unused functions, orphaned files, and dead exports.
- **Complexity:** Use `mcp__mechanic__addon-complexity` to detect deep nesting, long functions, and magic numbers.

## Codebase Navigation (CodeSight MCP)

CodeSight is a local, patched MCP that maps Wise's structure. Because WoW addons
share one global `Wise.*` table instead of importing by path, CodeSight has a
**Tier 2 patch** that builds a namespace symbol graph (which file reads a
`Wise.Foo`/`Wise:Foo` that another file defines).

**Status (verified 2026-09-02): installed, patched, and running — but blast
radius has saturated and is currently NOT trustworthy as a risk signal.**

- The scan itself works. `node node_modules/codesight/dist/index.js .` completes
  in ~100ms, detects the project as `lua` (proving the patch is applied — stock
  CodeSight calls Wise a JavaScript project), and picks up all 97 files
  including everything added since June (`Compat121`, `Filters`,
  `IndicatorRules`, `AudioCues`, `SlotConfigurator`, `wiser/Cursor`,
  `wiser/DisenchantConvert`).
- **Blast radius has degenerated to a binary answer.** As the addon grew, the
  graph became fully connected at the default 3-hop depth, so nearly every
  non-leaf file now returns *the entire addon*. Measured 2026-09-02:
  `core/Polyfill.lua` 47, `core/Text.lua` 47, `modules/Audio.lua` 48, and
  `wiser/Cursor.lua` **47** — even though `Cursor.lua` is a self-contained probe
  module whose only dependent is the `/wise cursor` slash command in `Wise.lua`.
  True leaves (`core/Dispatcher.lua`, `bench.lua`, `tests/smoke.lua`) still
  correctly return 0.
- **Therefore: a large blast-radius number means nothing — do not use it to
  judge whether a change is risky.** It no longer distinguishes `core/Polyfill`
  (genuinely foundational) from a leaf module. Only the `0` answer still carries
  information: it reliably means "nothing reads this file's symbols."
  *(Earlier revisions of this file cited `Polyfill ~26` / `Text ~25` as evidence
  the tool discriminates. Those counts are stale and that conclusion no longer
  holds; they have been removed rather than left to mislead.)*
- **What CodeSight is still good for:** the one-shot orientation map
  (`codesight_get_summary`), the hot-files ranking (`codesight_get_hot_files`) —
  ordering is still meaningful even where absolute counts are not — and
  confirming a file is genuinely unreferenced before deleting it.
- **To answer "what could this change break", read the code.** `Grep` for the
  specific `Wise.Foo` symbol you are changing. That is precise, cheap, and
  currently more reliable than the graph.
- **After editing addon `.lua`/`.toc` files** the MCP serves a cached scan — call
  `mcp__codesight__codesight_refresh` (or re-run the CLI) so the map reflects
  your changes. The map at `.codesight/` is gitignored and regenerates freely.
- **Scope:** CodeSight answers *structural* questions. For *API-level* WoW
  analysis (taint, deprecations, API signatures) use Mechanic — complementary,
  not interchangeable.

**If blast radius is worth repairing**, the lever is in the patch, not upstream:
lower the traversal depth (3 hops is what saturates it) and/or lower
`WOW_HUB_DEFINE_THRESHOLD` in `dist/detectors/graph.js` so more shared-state
symbols are treated as hubs and excluded. Re-measure against a known leaf like
`wiser/Cursor.lua` (expected: a small number, not 47) and a known hub like
`core/Polyfill.lua`; the tool is only useful again when those two differ.

### Maintaining CodeSight (MANDATORY when editing its source)

CodeSight's WoW Lua support lives entirely in a **patch**, not upstream. It is
versioned in git but **excluded from CurseForge packaging** (listed in `.pkgmeta`
`ignore:`), so never add CodeSight files to `Wise.toc` or expect them in the
shipped `.zip`.

- The patch is `patches/codesight+1.14.0.patch`; it modifies only
  `node_modules/codesight/dist/scanner.js` (Lua/`.toc` detection) and
  `dist/detectors/graph.js` (the symbol graph). `node_modules/` and `.codesight/`
  are gitignored and regenerate via `npm install`, which re-applies the patch
  through the `postinstall` hook.
- **If you edit anything under `node_modules/codesight/dist/`, you MUST
  regenerate the patch** or the change is lost on the next `npm install`: with
  node on PATH (`export PATH="/c/Program Files/nodejs:$PATH"` in git-bash, since
  `patch-package` shells out to bare `node`), run `npx patch-package codesight`,
  then commit the updated `patches/codesight+1.14.0.patch`.
- `dist/` files are **minified/bundled** — `grep` for a constant like
  `WOW_HUB_DEFINE_THRESHOLD` reports "Binary file matches". Use
  `grep -a` (or `strings`) to read them.
- The hub threshold (symbols defined in ≥4 files are skipped as shared mutable
  state) and namespace-token detection live in `graph.js`; tune there if the
  symbol graph over- or under-connects after the addon's structure changes.
- If CodeSight is bumped off `1.14.0`, the patch filename version must match the
  installed version — re-run `npx patch-package codesight` after the bump.

## Verification Workflow
- **WoW API:** Assume Retail 11.0+ (The War Within/Midnight) API names. Only when genuinely unsure of a signature, use `mcp__mechanic__api-search` / `mcp__mechanic__api-info` for a specific API — avoid `mcp__mechanic__api-list` namespace browsing, which returns huge outputs (see Mechanic Usage Policy).
- **Automated Tests:** Do not write custom automated tests for the addon, as executing and passing them requires the actual World of Warcraft game client to be running.
- **tests.xml Workflow:** Every bug fix, feature, or test must add a debugging/testing procedure to `tests.xml`. Before every merge, review `tests.xml` to check if existing tests are still needed, ensuring the file stays clean and unpolluted.
- **Syntax Validation:** Use `mcp__mechanic__addon-lint` (Luacheck) to validate Lua syntax and catch code quality issues. Use `mcp__mechanic__addon-validate` to validate the `.toc` file for common issues before release.
- **Unit Testing:** Unit tests that mock core APIs via monkey-patching should be excluded from `Wise.toc` and should always restore the original functions immediately after execution to prevent side effects in the production environment.
- **Sandbox Testing:** Use `mcp__mechanic__sandbox-exec` to test Lua code with WoW API stubs without launching the game. This is the preferred method for quick validation of logic.
- **In-Game Testing:** Use `mcp__mechanic__lua-queue` to queue Lua snippets for in-game execution (requires `/reload` in WoW), then `mcp__mechanic__lua-results` to read the output. Use `mcp__mechanic__addon-output` to get the latest errors, test results, and console output from the game. **When the Mechanic MCP is not connected — which is common in Claude Code sessions — use the file-queue bridge instead** (see "Mechanic: the file-queue bridge"). Either way this needs the human to reload, so batch your questions into one probe.
- **UI-Layout / Visual Verification:** For out-of-client checks of frame placement, anchoring, or rendered graphics (and headless load-time regression), use the `wow-ui-sim` Docker image — see "UI & Visual Verification (wow-ui-sim)" above for when (UI placement / graphics / refinements only) and how. Do not invoke it for non-visual logic, API, or taint questions.

## Textures and Media
- **TGA Format:** Custom `.tga` mask textures for WoW must be saved as uncompressed 32-bit TGA files with an 8-bit alpha channel (RGBA), where the mask shape is opaque white and the background is transparent black.
- **Media Path:** Custom textures (like alpha masks for button shapes) are stored in the `Media/` directory as `.tga` files and referenced in code as `Interface\AddOns\Wise\Media\<FileName>.tga`.
- **Texture Wrapping:** Custom alpha mask textures used with `CreateMaskTexture()` require specific texture wrapping mode arguments `"CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE"` in `SetTexture()` to apply correctly without edge bleeding.
- **Dynamic Masking:** When dynamically applying mask textures to UI elements, ensure `SetTexture(...)` is called outside of the initial `CreateMaskTexture()` creation block so that texture changes update visually at runtime.
- **Generation:** The development environment supports generating custom `.tga` media files using Python's `Pillow` library. Install via `python3 -m pip install pillow --break-system-packages` if missing.
- **Asset Pipeline:** Use `mcp__mechanic__assets-sync` to convert PNG source assets to TGA and sync them to the addon. Use `mcp__mechanic__assets-list` to list current assets.
- **Atlas Icons:** Use `mcp__mechanic__atlas-search` to find Blizzard UI atlas icons by name pattern when selecting icons for UI elements.

## UI Specifics
- **Solid Backgrounds:** When creating solid backgrounds for UI frames in WoW using `BackdropTemplate`, use `Interface\Buttons\WHITE8X8` combined with `SetBackdropColor(r, g, b, a)` for a fully opaque, customizable background.
- **Secure Custom Actions:** To execute arbitrary Lua code securely for custom actions in `core/GUI.lua`, they are implemented as macros by setting `secureType = "macro"`, `secureAttr = "macrotext"`, and using a `/run` command in `secureValue`.
- **Edit Mode Positioning:** When dynamically changing a frame's anchor point during edit mode in `modules/editmode.lua`, the x/y offsets must be recalculated using `GetEffectiveScale()` relative to `UIParent`. Position calculations must use the proxy anchor's center (`f.Anchor:GetCenter()`) rather than the frame's geometric center.
- **Edit Mode exit is not guaranteed to fire `EditMode.Exit`:** Blizzard's `EditModeManagerFrameMixin:ExitEditMode` sets `editModeActive = false` first and calls `EventRegistry:TriggerEvent("EditMode.Exit")` last, so any error in between (taint / secret values, likeliest when addon code started the close) hides the panel without the callback. `modules/editmode.lua` backs this up with `gameEditModeWatcher`, an OnUpdate frame shown only while the game's Edit Mode is on, that exits Wise once `IsEditModeActive()` goes false. Rejected: an `OnHide` HookScript. In wow-ui-sim, an error in the original handler stops the hooks after it (untested live, so don't rely on it). A lock-hide (`CheckHideAndLockEditMode`, e.g. Settings opened from Edit Mode) keeps `editModeActive` true and must not exit Wise. Close the panel with `EditModeManagerFrame.onCloseCallback()`, never a bare `HideUIPanel`: that runs `RevertAllChanges` and silently drops unsaved layout changes. In wow-ui-sim, `ShowUIPanel(EditModeManagerFrame)` fails; use `:Show()`/`:Hide()`.
- **Circle radius always goes through `Wise.Layout.CircleRadius`** (`core/layout/CircleRadius.lua`). It raises the configured radius (or `CircleDefaultRadius`, three icons) until neighbouring icons keep `CircleMinGap(iconSize)` px of empty space (7/8 of an icon, at least 9 px, so centres sit 1.875 icons apart). The user tuned these by eye: a quarter-icon gap with a two-icon default read as cramped in game, and 2026-12-20 they asked for 50% more spacing. Don't shrink them back to "just not overlapping". The layout (`core/GUI.lua`, which stores the result on `frame._wiseCircleRadius`), nested-child positioning (`modules/nesting/Position.lua`, which reads that stored value) and the Properties radius slider's minimum must all use it. Before 2026-12-17 each read `circleRadius` raw: at 13 slots the default radius overlapped icons, and the slider's minimum only made icons touch. A new place that reads `group.circleRadius` directly reintroduces both bugs. Covered by `tests/circle_radius.lua`.
- **Main Options Frame:** `WiseOptionsFrame` is explicitly excluded from `UISpecialFrames` to ensure it remains open when other standard WoW panels are opened. Elements reacting to its visibility should utilize `HookScript("OnShow")` and `HookScript("OnHide")` on the frame directly.
- **Slot Configurator overlay invariant:** the embedded slot configurator (`modules/Properties.lua`/`modules/SlotConfigurator.lua`) renders popups (condition picker, node properties, availability filter, icon picker) as separate right-half overlay hosts. **Exactly one overlay host may be visible at a time**, enforced by (1) a `HideAllConfiguratorOverlays()` helper called before any overlay shows itself, and (2) each popup opener clearing the *other* overlays' flags. The configurator's own chrome (header divider, toolbar) must also hide whenever any overlay flag is set, or it visually bleeds around the popup. When adding a new overlay, wire it into both mechanisms.

## Addon Specifics
- **Conditionals Validation:** `Wise:ValidateVisibilityCondition` in core/Conditionals.lua enforces security by disallowing newline (\n) and carriage return (\r) characters to prevent macro command injection.
- **Talent Visibility:** Talent visibility requirements (stored in `action.talentRequirements`) are displayed as a comma-separated list of resolved spell names using `C_Spell.GetSpellInfo(spellID)`.
- **Interface Conditionals:** Interface conditionals (e.g., `[wise:groupName]`) and Addon Loading Magic conditionals (e.g., `[aml:slotname]`) are dynamically generated and evaluated in `core/Conditionals.lua`.
- **Specializations:** Action visibility based on specializations uses the 'spec' category. The `action.specRequirements` field stores a table of required spec IDs.
- **Nesting Cycles:** `Wise:WouldCreateNestingCycle` in `modules/Nesting.lua` proactively prevents circular interface nesting by traversing the hierarchy via `Wise:GetParentInfo`.
- **`Wise.frames` is keyed by group name OR nested-instance id.** A jump-style nested child is registered as `Parent_<pos>_<Child>` (`CreateGroupFrame(child, instanceId)`), which is never a group name. Code that maps a key back to its group must use `frame.groupName`. Until 2026-11-29 the four `UpdateAll*` passes tested the key against `WiseDB.groups`, which dropped every nested child on the first cooldown or aura event. The parent's next rebuild then made a new child frame tree, and frames are never freed, so Wise memory rose all session. `tests/nested_instance_frames.lua` guards it (mutation-tested).

### Graph Slots / Compiled `custom_macro` Steps

Slot Configurator "graph" nodes (`type="spell"`, `value=spellID`, `icon=textureID`) get compiled into bar-ready `type="misc"`, `value="custom_macro"` entries with a `macroText` body. Several non-obvious rules govern this pipeline — violating any of them reintroduces bugs that have already shipped and been fixed once:

- **`/cast` does not accept a bare numeric spell ID in retail.** `/cast [cond] 12345` parses without error but **casts nothing** — only `/cast [cond] SpellName` fires. This only bites the *conditional* branch of compiled macro text (the unconditional branch uses `type="spell"`, which does accept IDs). Any code generating conditional `/cast` lines must emit the resolved spell **name**, not the ID.
- **Custom macro text may hold `{{spell:id}}` tokens; every reader must expand them.** `core/Retoken.lua` keeps tokens in `action.macroText` exactly as typed, and `Wise:ExpandMacroTokens(text)` gives this client's names. The secure attribute and per-press attributes (`core/GUI.lua`), the 255 checks (`GetMacroSaveProblem`, the editor count), `ResolveMacroData` (icon), indicator-rule and rotation-spell name matching, and the tooltip all call it. A new reader that skips it sends `/cast {{spell:774}}`, which casts nothing, or misses a name match. **Never write the expanded text back to `action.macroText`**: the editor used to, and that replaced each token with the name on the first keystroke. `Tokenize` (Make Durable) changes only names that read back exactly, only on `/cast`, `/castsequence`, `/castrandom` and `#show(tooltip)`, never `/use`. On the commands that try an item first (all but `/cast`) it also skips a name `C_Item.GetItemInfo` knows as an item. The sim cannot look an item up by name (`C_Item.GetItemInfo("Hearthstone")` is nil), so `tests/retoken.lua` stubs that field.
- **Compiled `custom_macro` steps MUST carry `pathNodeIds`.** `UpdateGroupDisplay` (`core/GUI.lua`) only re-filters a step per-character when `pathNodeIds` is present; without it the step fires its canonical macro text verbatim with no availability check, which can leak an off-spec/off-class cast. A step with no `pathNodeIds` but whose slot has a `graph` key is dropped at runtime rather than trusted (hand-authored Custom Macros are exempt — their slot has no `graph` key).
- **Icon resolution priority:** the bar button icon comes from `ResolveMacroData`/`GetActionIcon`, which can return `nil` for untalented/unknown spells (`C_Spell.GetSpellInfo` fails) — the stored **node icon is the ground-truth fallback** and must be carried through `FilterMacroTextForCharacter` (as `liveIcon`/`copy.icon`) to the button renderer, which prefers `actionData.icon` over the live-resolved icon.
- **Override/possess-bar action nodes (`type="action"`, `value` = a raw slot number 121-156) store a literal placeholder icon** (`"Interface\Icons\INV_Misc_QuestionMark"`, numeric `134400`) because the real icon can only be known at runtime via `GetActionTexture()` once `HasOverrideActionBar()`/`HasVehicleActionBar()`/`HasTempShapeshiftActionBar()` is true (see `Wise:ResolveBarActionID`, `core/GUI.lua`). Any icon-priority code must treat this placeholder (both the numeric `134400` AND the `inv_misc_questionmark` path-string form) as "no real icon" and fall through to the next candidate — checking only one form re-introduces a `?` icon bug.
- **The client runs only the first 255 characters of a secure button's `macrotext` and cuts mid-word, with no Lua error.** The cap is documented (warcraft.wiki.gg SecureActionButtonTemplate, since 11.0). The mid-word cut was inferred 2026-11-27, not probed: a saved 442-character compiled step cut at exactly 255 ends in `[nooverri`, and chat showed `Unknown macro option: overri` (the client strips `no` before the lookup). So that error can name a token that exists nowhere in SavedVariables. Canonical (all-class) compiled steps routinely exceed 255; the per-character filter usually brings them under, so a trim of canonical text means some path skipped the filter. `Wise:FitMacroTextForButton` (`modules/Macro.lua`, called from `GetSecureAttributes`) fits the text without cutting inside an option (rules below), prints once, and records `WiseDB.lastMacroTrim` with a stack. The secure RESOLVE_BLOCK stops stacking waterfall lines at 255.
- **A macro button cannot `/click` a button that runs another macro.** The wiki's "macro" row reads "cannot /click buttons that would execute other macros" (read 2026-11-29; no patch given, forum posts date it to 11.0). So chaining hidden Wise buttons to get past 255 is closed. `/click` into a button whose type is `action` still works: Blizzard's action buttons, and Wise's own `WiseVehicleBtnN`/`WiseOverrideBtnN`, which the override-bar lines rely on (see "Vehicle and Override Bars").
- **Over-255 fitting, as of 2026-11-29:** `FitMacroText` first strips trailing spaces and a bare `#showtooltip`, then keeps whole lines, and of the first line that does not fit keeps its leading `;` options (`/cast`, `/use`, `/castsequence`, `/castrandom`, `/userandom` only; never `/run`). Dropping the whole line instead broke Lifebloom on the Resto mouse-wheel button, which the older mid-word cut had kept working by accident.
- **Per-press macrotext is experimental** (`modules/MacroPerPress.lua`, `/wise perpress off|auto|mod|line`, off by default). It picks each press's text inside RESOLVE_BLOCK from a source over 255 characters. Native modifier attributes (`shift-macrotext`) were rejected: the client prefers them over the plain `macrotext` the PreClick writes, so the two would fight, and whether each gets its own 255 is undocumented. Line mode reads every gate before any line runs, so lines after a target, focus or form change are kept ungated. Offline simulation matched the uncapped macro in all 24 test cases. Not yet verified in game, including the in-combat rewrite (tests.xml `WiseDebugTest_PerPressMacros`, and `/wise perpress test`, which builds a "test" interface on F5).
  - **Auto mode is mod where it fits and line where it does not, per modifier combination** (added 2026-11-30). A combination whose usable lines fit in 255 gets an `isa_pp_mv_` text; one over 255 gets none, and BLOCK falls through to line mode when the attribute is nil. So a missing `isa_pp_mv_` attribute is meaningful in auto mode: never fill it with a fitted text. When every combination fits, the button gets plain mod attributes and no model. Mod is preferred because it is exact; line mode keeps every line after a target or form change. `PerPress.ComboPlan` also flags a combination as "neither" when the lines line mode keeps on EVERY such press (ungated, or a `[..]` group of only passing modifier tests and `@unit`) already pass 255. That is a static lower bound, so a combination it calls "line" can still lose something at press time; the red X covers that case.
  - **Line mode's selection exists twice and the copies must agree.** `PerPress.BLOCK` runs in the secure PreClick and cannot report what it left out. `PerPress.Evaluate` repeats the selection in normal Lua with the same `SecureCmdOptionParse`, and `PerPress.CheckPress` adds auto mode's "this combination went by modifier" step (both sides read the same `COMBO_PARSE` string). It drives the red X (`ppFailMark`) and its chat line. `tests/per_press_macros.lua` compares the two texts; change both or neither.
  - "Left out" means a line whose gate is true and cannot fit, or a line cut to fewer `;` options where the option matching now was cut. It does not know whether an earlier line would have cast first, so it can report a loss that changes nothing (Shift+Ctrl+Alt on the test interface still casts Rejuvenation). It errs toward showing the X.
  - **The editor's length rule follows the mode** (`Wise:GetMacroSaveProblem(text, mode)`). Off: 255 in all. Line: no total limit, each line WoW runs (not `#` lines) 255 or fewer. Mod: each modifier combination's usable lines 255 or fewer. Auto: the line rule, plus an orange warning (not a refusal) naming any combination that fits neither way (`Wise:GetAutoModeSummary`). In line and auto modes `FitMacroTextForButton` prints a notice saying how the macro is sent and records no `lastMacroTrim`, since the fitted text is never sent.
  - The check is one gated driver (Rule 12 #4 exception: `[mod]`, mouseover and `[flying]` lack complete events). It runs only while some button has a line-mode model and the mode is "line" or "auto", and `PerPress.Forget` drops a button on rebuild and on `DeleteGroup`.
- **"Unknown macro option" is printed to chat by the client's parser; it is not raised.** No `pcall` can detect it, so bad options must be refused before saving (`Wise:GetMacroSaveProblem` in the macro editor, `IsSavableCondition` in `modules/Properties.lua` for Conditions fields). A macro BODY accepts native options only (`NATIVE_MACRO_OPTIONS` in `modules/Macro.lua`). Wise custom tokens work only in Conditions fields, which Wise evaluates itself, so `VALID_CONDITIONALS` (which mixes both) cannot validate a body.
- **The per-character filter only re-runs on a rebuild, and a rebuild can't happen in combat.** `Wise:ForceRefreshAllDisplays` (`Wise.lua`) sets `_refreshDeferredInCombat` instead of rebuilding in combat. On `PLAYER_REGEN_ENABLED`, `FlushCombatDeferredRefresh` replays it only if `Wise:GetRefreshSignature()` (class, specID, role, talentConfigID) differs from the last rebuild that finished. A Druid's in-combat form shifts ask for a refresh every fight, so replaying unconditionally would add a full rebuild to every combat exit. **If `IsActionAllowed`/`MatchesRestrictionTag` starts reading a new character fact, add it to the signature**, or a change to it in combat stays stale until `/reload`. Before 2026-12-13 the request was dropped outright: swap Resto to Guardian, pull, shift to Bear, and the Thumb graph slots stayed filtered for Resto (role:HEALER branch) until a reload.
- **GCD display coloring must never influence the secure sequencer.** Every configurator-compiled step is on-GCD by construction (one action per press); a shared helper that resolves "what does this macro actually cast" for GCD-color display purposes must not also feed the secure `isa_offgcd_*` attribute that drives multi-step stacking, or steps silently collapse/stop advancing.

### Combat Aura Secrecy (12.0.7) — measured, build 68887

Established by seven in-game probes on 2026-07-26. **Earlier notes claiming
12.0.7 "hides rotationally-relevant auras from all reads in combat" are WRONG
and were deleted — that theory was inferred from reads that also failed out of
combat.** What actually happens:

- **Auras still enumerate in combat** (`GetAuraSlots` / `GetAuraDataBySlot`
  return the aura table normally) — **but enumerating is FORBIDDEN in Wise
  anyway.** The enumeration itself is what spread 'Wise' taint into the shared
  aura records: Blizzard's CooldownViewer reads the same records off the same
  `UNIT_AURA` and threw ~14k "secret value ... while execution tainted by
  'Wise'" errors across one M+10 (2026-08-09, !BugGrabber session 9 — Wise on
  none of the stacks; pcall hides the error, not the taint). Normal combat
  doesn't detonate because full aura secrecy is scoped to M+/raid/PvP-style
  content, so the taint sits silent until it meets a secret. In **12.1** the
  question is moot: slot/index/instanceID aura access hard Lua-errors for
  addons whenever auras are secret; only by-spellID/by-name lookups survive.
- **Individual FIELDS become secret**: `spellId`, `name`, `applications`,
  `points`, `duration`, `expirationTime`. `auraInstanceID`, `isHelpful`,
  `isFromPlayerOrPlayerPet` stay **plain**. `C_Secrets.ShouldAurasBeSecret`
  flips `false`→`true` on combat entry, so this is deliberate, not a bug.
- **Therefore every by-identity lookup fails in combat** — `GetPlayerAuraBySpellID`
  cannot match a plain ID against a secret `spellId`. Do not "fix" this by
  trying another lookup order; they all fail for the same reason.
- **`auraInstanceID` values rotate on combat entry**, so a handle learned
  pre-pull does NOT survive. Any "learn the instance out of combat, use it in
  combat" design is dead on arrival.
- **`GetAuraApplicationDisplayCount(unit, inst, min, max)`**: `minDisplayCount`
  gates correctly **out of combat** (1 stack → `min1="1"`, `min2=""`) — note the
  miss is a **plain empty string, not nil**, so `c == nil` is wrong twice over
  (`""` is truthy, and comparing a secret throws). **In combat every threshold
  returns a secret regardless of N**, so no threshold can be inferred.

**Net rule: in combat a stack count is DISPLAYABLE but not INSPECTABLE.**
`FontString:SetText(secret)` is accepted and the client renders it — this is why
the Abundance counter works. **`StatusBar:SetMinMaxValues`/`SetValue` also accept
raw secret numbers and the client renders the fill correctly** (measured live
2026-09-01 via `/wise cursor bar`; an earlier note here claiming `SetValue` is
*refused* was wrong and has been removed). Widget pass-through is therefore the
general escape hatch: hand the secret to a widget, never inspect it.
Anything that *branches* on the value (border colour, glow, threshold sounds)
cannot work in combat and must degrade to "unknown" — never to 0, which lights
`<=N` rules for an entire fight. Out of combat, everything works normally.

Routes already tested and closed, so nobody re-runs them: lookup by buff/cast
ID/name, full enumeration, pre-learned instance handles, the display-count API
with and without `maxDisplayCount`, `minDisplayCount` gating, the `C_Secrets`
namespace, `C_CooldownViewer` (carries no aura data for Abundance), Blizzard's
rendered CDM FontStrings, `tonumber` coercion into `SetValue`, and
`SetText`→`GetText` laundering. The in-combat slot-scan resolver
(`ResolveLiveAuraInstance`) was itself removed 2026-08-09 for tainting the
shared aura records (see above) — the corner count now hides in combat when
by-id/by-name reads fail, by design.

**12.1 path forward (from PTR API notes):** the sanctioned replacement is the
new `AuraContainer`/`AuraButton` intrinsics — `AddAuraSlot(slotKey,
filterString, options)` to bind a filtered aura, `SetApplicationCount` /
`ApplicationBar` to render live stack counts client-side. The addon styles and
anchors the widget; it never sees the data (AuraButtons are forbidden to
tainted code while auras are secret, so configure out of combat). This is the
route to a working in-combat Abundance counter. Also 12.1: `UNIT_AURA` carries
a fully-secret payload (never index it), and some spells are whitelisted
non-secret — if Abundance lands on that list, plain `GetPlayerAuraBySpellID`
reads work again in combat.

### Addon Loading Magic: EnableAddOn/DisableAddOn Must Carry the Character (`wiser/AddonMagic.lua`)

**Since Patch 10.2.0, `C_AddOns.EnableAddOn(name)`/`DisableAddOn(name)` with the
character argument omitted apply account-wide, to EVERY character — not just
the one currently logged in.** This is easy to miss because `GetAddOnEnableState`
behaves the opposite way by convention (nil character asks about "all
characters" as a read; a specific character scopes the read to just them), so
it is natural to assume the write calls default to "just this character" too.
They do not.

- **Root cause of a real bug (found 2026-11-07):** Addon Loading Magic's
  enable/reload/un-check cycle (see "Execution" comments in `AddonMagic.lua`)
  sampled `GetAddOnEnableState(addon, playerChar)` correctly (scoped to the
  current character) but called `EnableAddOn(addon)` and `DisableAddOn(addon)`
  with no character — so a single press of a slot flipped those addons on for
  every character on the account, permanently. The later un-check pass reads
  per-character state, so on any OTHER character that already had the addon
  enabled (e.g. AllTheThings/Zygor, commonly left on for leveling/questing
  alts), the un-check never queues it — it was never "ours" to un-check by that
  check's own logic — and it silently stays enabled everywhere, forever,
  with nothing wrong-looking left behind in `WiseDB` to reveal why.
- **Every `EnableAddOn`/`DisableAddOn` call in this module must pass
  `UnitName("player")` explicitly**, matching the character the enable-state
  sample already used. This generalises: any future code touching the addon
  list must scope writes to a specific character unless account-wide is the
  explicit intent.
- A corrupted account-wide enable is not self-healing — fixing the code only
  stops new damage. Any character that got silently flipped on needs its
  addon unchecked by hand once (via the Blizzard AddOns list, picking "this
  character" rather than "all characters") to actually come back off.
- **Enable/Disable only change IN-MEMORY state; quitting does not save it.**
  `ReloadUI` writes `AddOns.txt`, but logout/quit does not, so a
  `DisableAddOn` made after the last reload is silently lost. The un-check
  relied on that and broke (2026-12-19: `AddOns.txt` untouched since the press
  reload, `WiseDB` saved 47 min later, excursion addons loaded at next login).
  Call `C_AddOns.SaveAddOns()` after any enable-list change meant to outlive
  the session, as Blizzard's AddonList "Okay" does. It also protects against a
  later `ResetAddOns` (AddonList "Cancel") reverting to the last saved state.
  Same caveat as above: addons left enabled on disk by the old bug read as
  "user baseline" to the next press and are never un-checked, so they must be
  unticked by hand once.

### Wiser Interfaces: Rebuilt vs Seeded (`Wise:UpdateWiserInterfaces`)

- **Every wiser interface is wiped and rebuilt on every refresh unless
  `EnsureWiserGroup` (`Wise.lua`) exempts it by name.** The refresh runs on each
  `SPELLS_CHANGED`, loading screen and spec/talent change, so anything a user
  sets on a rebuilt interface (added slots, keybinds, extra states, slot order)
  is gone within seconds. The Menu Bar shipped that way until 2026-09-27.
- **To let users customise one, seed it instead**, following
  `wiser/MenuBar.lua`. Exempt it from the wipe, set `group.keepsUserSlots`
  (every slot, defaults included, becomes deletable), and record each default in
  `group.seededDefaults` so it is added only once. All three are needed; without
  the record, a default the user deleted comes back on the next refresh.
  `Wise:IsAutoImportedSlot`/`IsAutoImportedAction` (`modules/Actions.lua`) are
  the one delete/remove guard for every wiser interface. Reset to Default calls
  `Wise:ResetKeptSlots`, which clears the record so every default is re-added.
- **Drop the legacy `.buttons` once it has been copied into `.actions`.** It goes
  stale, and `[available]` (`IsGroupAvailableNow`) falls back to it, so an
  interface the user emptied would still read as available.

### Spec and Equipment Changer (`wiser/SpecAndEquip.lua`)

- **`C_ClassTalents.LoadConfig` does not record which saved loadout is
  selected.** Blizzard's talent frame records it itself after loading
  (`ClassTalentsFrameMixin:CheckUpdateLastSelectedConfigID` calls
  `C_ClassTalents.UpdateLastSelectedSavedConfigID(specID, configID)`; read from
  the 12.1.5 UI source, 2026-11-29). An addon that calls `LoadConfig` directly
  leaves `GetLastSelectedSavedConfigID` naming the loadout last picked in that
  frame. Every load goes through `Wise:LoadSpecEquipLoadout`, which records it
  for the spec in effect, so call it only after a spec change has finished.
- **That record is the only way Wise knows the loadout.** The live config
  (`GetActiveConfigID`) has its own ID that never equals a saved loadout's, so
  `IsSpecEquipSlotActive` compares the slot with `GetLastSelectedSavedConfigID`.
  Without the record, the first in-game try (2026-11-29) showed no usable
  marker after a Wise switch.
- **`GetEquipmentSetInfo`'s `isEquipped` is false whenever one item of the set
  cannot be found** (sold, scrapped, replaced or banked). Measured 2026-11-29 on
  Wisecraic: all six sets reported one "lost" item, so every slot read as
  inactive. `IsSetWorn` uses the counts after `isEquipped` instead: on when
  nothing from the set is in the bags and something is worn; a set whose items
  are all lost does not block. Without the counts only `isEquipped` decides.
- **The slot in effect gets a green tick** (`SetActiveTick`, `core/GUI.lua`)
  as well as the faint square `activeHighlight`. The square alone was
  mistaken for the gold hover glow. Only spec and spec-equip slots get the
  tick.

### CooldownViewer Integration (`wiser/Cooldowns.lua`)

- **`C_CooldownViewer` child frames do not reliably expose `cooldownID`** when the native Cooldown Manager viewer is hidden (`hideNativeInterface=true`) — as of 12.0.7, hidden children report `cooldownID=nil`. Detect "did this child actually yield a spell" by checking `child.cooldownID ~= nil`, never by the mere presence of a `GetSpellID` method (every frame has one).
- **The hidden-viewer fallback must filter on the `flags` bit, not just `isKnown`.** `C_CooldownViewer.GetCooldownViewerCategorySet(cat, false)` returns every learned in-spec cooldown, including ones the user/CDM marked "Not Displayed" — `info.isKnown` does not exclude them. `Enum.CooldownViewerCooldownFlag` isn't addon-exposed; test the literal bit (`bit.band(info.flags, 0x2) ~= 0` = hidden).
- **A cache keyed only by spec *index*** (not spec ID) **collides across classes** that share an index (e.g. Guardian Druid and Shadow Priest are both spec-index 3) — key any per-spec cooldown cache by spec ID.
- **Dynamic/linked cooldowns** (`linkedSpellIDs` non-empty, e.g. Flying Serpent Kick / Wild Charge) represent several per-form spell variants; resolving via the child frame's `GetSpellID()` returns one arbitrary currently-active variant. Prefer the cooldown info's `overrideSpellID or spellID` as the representative spell.
- Never let an empty read (0 spells) destructively overwrite an existing populated interface — guard with a `#spells==0` check and a bounded retry before wiping.

### Patch 12.1 Readiness (`core/Compat121.lua`)

*(This is the section `core/Compat121.lua` cross-references by name. Keep it in sync.)*

The `.toc` ships one build for every supported interface version
(`120000..120105`, plus Forever's `16001`), so every 12.1-only call needs a
guard. `core/Compat121.lua`
is the single place those guards live — **detection and thin wrappers only; no
behaviour is switched on merely because a capability exists.** Callers opt in.
One place to read to answer "what does Wise do differently on 12.1?", and one
place to delete when 12.0.x support is dropped.

- **Add each live patch's interface number to `Wise.toc` when it ships.** A
  client whose number is not listed marks Wise "out of date" and loads it only
  if the player allows out-of-date addons. 120105 (12.1.5) was missing until
  2026-11-29, weeks after that patch went live.
- **`Wise.Client.GetUndeclaredInterface()` drives the "Untested WoW version"
  notice** (options title bar) and the bug report's Interface line. It compares
  `C_AddOns.GetAddOnInterfaceVersion("Wise")` with the client's number. How that
  API picks among several listed numbers is **undocumented** (not measured as of
  2026-11-29; the `tests.xml` "Untested WoW Version" entry records what it
  returns). So it only trusts a match from the same family (leading version
  digits) and otherwise reports nothing: a wrong guess hides the notice, never
  shows a false one. Blizzard's own AddOns list decides "out of date" from
  `GetAddOnInfo`'s `reason == "INTERFACE_VERSION"` instead, which cannot tell a
  running addon whether it was loaded out of date.

- **Probe the capability, not the template name.** `CreateFrame` with an unknown
  template does **not** throw — it silently returns an ordinary `Frame`
  (verified in wow-ui-sim 12.0.7). A name-only probe for `AuraContainerTemplate`
  therefore reports a **false positive on every 12.0.x client**, sending callers
  down the 12.1 path to fail at the first `AddAuraSlot`. `Compat.hasAuraWidgets`
  creates the frame and then checks `type(frame.AddAuraSlot) == "function"`.
  This generalises: for any new intrinsic, test the method.
- **`Compat.AreAurasSecret()` is deliberately conservative.** It prefers
  `C_Secrets.ShouldAurasBeSecret()`; the `InCombatLockdown()` fallback
  *over-reports* secrecy in open-world combat, where reads would have worked.
  Callers must treat `true` as "don't trust aura reads", **never** as "hide the
  UI" — over-reporting must cost accuracy, not function.
- **Aura widgets must be created and configured OUT OF COMBAT.**
  `AuraContainer`/`AuraButton` carry Forbidden Aspects while auras are secret
  (script handlers, event registration and input APIs all refuse tainted
  callers), so `Compat.CanUseAuraWidgets()` gates on `not InCombatLockdown()` as
  well as on the intrinsics existing. Showing/hiding afterwards is fine.
- **Why the widget route works where reads do not:** the client owns the number
  and renders it, so Wise never touches — and never taints — the aura record.
  Contrast the removed 12.0.7 slot-scan resolver (see Combat Aura Secrecy).
  By-spellID addressing is the access path that survives secrecy in 12.1; index,
  slot and instanceID lookups hard Lua-error while auras are secret.
- **`Compat.SetOnUpdateWhenVisible(frame)`** asks the client to stop dispatching
  a hidden frame's `OnUpdate` entirely (12.1 `SetOnUpdateMode`). It is a safe
  no-op pre-12.1, so **keep the handler's own early-return** (Rule 12 #5) rather
  than relying on it.
- `/wise compat` prints `Compat.GetReport()` — what this client actually
  supports, including `aurasSecretNow`.

### Self-Resource Secrecy (12.1) — measured 2026-08-31

**`UnitPower("player")` returns a SECRET NUMBER — in the open world, out of
combat, on your own character.** Established by `wiser/Cursor.lua`, a probe
module built specifically to settle the question.

- The prior expectation was that this would work, reasoning that
  `C_Secrets.ShouldAurasBeSecret()` concerns *aura* data and that 12.0 secrecy
  targets what you can learn about *other* units. **That reasoning was wrong:
  self-resource reads are secret too.** This is exactly the class of assumption
  the Abundance investigation warns about — verify, do not infer.
- The verdict is the API's, not a probe fault: `/wise cursor probe` calibrates
  `issecretvalue` against literals (`42`, `0`, `"hello"` and `nil` all report
  READABLE) before trusting its answer on `UnitPower`. Calibrate any future
  secrecy probe the same way.
- UltimateMouseCursor gates its power *and* health rings behind
  `if CURRENT_API >= 120000 then return end`, disabling both outright on 12.x.
  That blanket version gate turns out to be **correct**, if bluntly implemented.
- **Consequence: no addon-side numeric read of self-resources works in 12.1** —
  no amount of `pcall` hygiene helps, because the number never reaches addon
  code. **But the display path WORKS** (confirmed live 2026-09-01):
  `StatusBar:SetMinMaxValues`/`SetValue` accept the raw secret numbers and the
  client renders the fill correctly — `/wise cursor bar` is the working proof.
  So a resource display IS buildable, but **only as pass-through**: hand the
  secret to a widget and never inspect it. No percent math, no thresholds, no
  value-derived colours — anything needing the number itself stays impossible.
  (Survival inside instanced content — delve/M+ — is still untested.)
- `wiser/Cursor.lua` reads **only** `"player"` resource state and performs no
  aura scan, deliberately: the 12.0.7 taint storm came from scanning shared aura
  records. Do not extend it to aura reads without revisiting that history.

**`issecretvalue` is the only reliable secrecy test.** A `tostring`→`tonumber`
round-trip does **not** detect a secret — `tostring` returns a *secret string*
that explodes on the next comparison. An **error from `issecretvalue` means "no
answer", not "secret"**. And there is no safe `v == nil` pre-check: even
comparing a true secret can throw, so the round-trip goes inside the `pcall`.
See also "Numeric Taint Stripping".

### WoW Forever (Camelot) Support (`core/Client.lua`)

The full plan and status are in `docs/forever-port-plan.md`; code comments point
here and there. Findings come from diffing Blizzard's `forever` UI source (1.60.1)
against live 12.1, then **measured in-client with `/wise client` on 2026-09-26
(build 70009)**. `/wise client` also saves its report to `WiseDB.clientReports`, so
it can be read from SavedVariables after a `/reload`.

- **Forever runs the modern Mainline UI and API, not Classic's.** Its API is almost
  a superset of live 12.1. Wise needed no API rewrites, only the two traps below.
- **Its interface number is `16001`.** Any `>= 1xxxxx` gate reads it as an
  ancient client; `HAS_IGNORE_GCD` and exui's `MODERN` both fell for this.
  **Never compare the interface number to mean "modern client."** Probe the
  capability, or use `Wise.IS_FOREVER` for behaviour that is genuinely
  Forever-specific. `WOW_PROJECT_ID` is `WOW_PROJECT_MAINLINE` there (measured), so
  it cannot tell Forever from retail.
- **Class IDs are not contiguous.** On Forever `GetNumClasses()` is 9, but the IDs
  are 1–5, 7–9 and 11, so `for i = 1, GetNumClasses()` **skips Druid** and visits
  a nil hole. Iterate `Wise.Client.GetClassIDs()` instead. Loadouts use
  `Enum.TraitConfigType.CamelotCombat` (4), not `Combat`, so test with
  `Wise.Client.IsCombatTraitConfigType()`. Each class has a single class-named
  "spec" with a new ID (Druid = 1484).
- **Retail's `Blizzard_Deprecated*` shims do not load on Forever.** Its game type
  `camelot` is excluded by their `standard`/`mainline` TOC gates. So bare
  `GetSpecialization`, `GetSpecializationInfo`, `GetItemCount`, `GetItemInfo`,
  `GetItemIcon`, `IsEquippedItem`, `GetCoinTextureString`, etc. are **nil**. Call
  the `C_SpecializationInfo.*` / `C_Item.*` / `C_CurrencyInfo.*` function each shim
  aliased; they exist on both clients. On retail those shims also vanish when the
  `loadDeprecationFallbacks` CVar is off, so this was a latent retail bug too.
  `.luacheckrc` strips these names from the generated globals list so luacheck
  flags any reintroduction. Don't reintroduce the `(C_X and C_X.Y) or Y` fallback
  idiom for them, because the bare-global fallback is exactly what luacheck is
  guarding against.
- **Do not polyfill missing globals into `_G`.** A global defined by addon code
  taints every Blizzard caller (Rule 8). Use file-local aliases.
- **Testing:** `_classic_beta_\Interface\AddOns\Wise` is a junction to `_dev_\Wise`,
  so both clients load the same tree. wow-ui-sim has **no Forever profile**, so
  Forever is verified in-client only. The sim **auto-stubs unknown `C_*`
  functions**: `C_GameRules.GetForeverExperiencePreset` reads as present under the
  retail sim. That is why `IS_FOREVER` keys on the interface range first and never
  on API presence alone.
- **Forever casting rules live in `core/CastRefs.lua`** (added 2026-11-29; read
  from Forever's UI source and the generated API docs, not yet measured
  in-client):
  - **Spell ranks.** The spellbook lists every rank, and casting by name fires
    the top one. A spell added at a lower rank is pinned with `action.rank` (its
    subtext, e.g. "Rank 3") and cast as `Name(Rank 3)`. **The pin is taken when
    the action is added and never inferred later.** A stored ID that has since
    become a lower rank (the player trained a new rank) must keep casting the
    top rank. The spell picker skips `C_SpellBook.IsSpellBookItemLowRank`
    items, so picked spells are never pinned. Only a lower rank dragged from the
    book gets a pin. Subtexts are localized, so a pin is any subtext containing
    a digit, not the word "Rank".
  - **Druid mounts.** Classic rules forbid mounting in a shapeshift form, so a
    Druid's mount button becomes `/cancelform [form,<slot conditions>]` plus the
    summon line. Skipped when the two lines would pass 255 characters: the cut
    would drop the summon line. Druid only, because `[form]` is also true in
    Shadowform, where mounting works. Retail is untouched; whether retail
    cancels forms on its own was not checked.
- **Forever has panels retail lacks.** The micro menu has Spellbook and Legacy
  buttons and no Achievements. Legacy is `LegacyMicroButton`, or
  `ToggleLegacySystemUI()` from the load-on-demand `Blizzard_LegacySystem`. The
  `legacy` uipanel and the Menu Bar's Forever-only defaults
  (`FOREVER_PANELS`, `wiser/MenuBar.lua`) cover it. An audit flagged other
  retail panels (`mythicplus`, `garrison`, `omnium_folio`, the `PVEFrame`
  finder panels, `specialization`'s TabSystem call) as likely inert on Forever.
  They are still offered until someone checks them in-client.
- **A dragged toy becomes a `toy` action only on retail.** Another addon had a
  Forever bug where dragged items were filed as toys, so Forever keeps the plain
  `item` path until a dragged toy is checked there. Toy detection must require
  `PlayerHasToy(id) == true`, never "the toy API returned data"
  (`Wise:CursorItemActionType`).

### Drag and Drop Sources (`modules/DragAndDrop.lua`)

- **`GetCursorInfo()` for a spell is `("spell", bookSlot, bookType, spellID)`.
  The second value is the spellbook POSITION.** The Slot Configurator read it as
  the spell ID until 2026-11-29, so a dragged spell became whatever spell had
  that ID. Use `Wise:SpellIDFromCursor`, and pass every return:
  `Wise:CursorToActionData(GetCursorInfo())`.
- **An equipment set may arrive as a set ID or as its name.** Which one depends
  on the client and is not measured. `Wise:EquipmentSetNameFromCursor` accepts
  both, and Wise stores the name (`/equipset <name>`).
- **"Add New Slot" accepts drops** (`Wise:OnDragReceiveNewSlot`). A spellbook
  flyout makes one new slot per spell; dropped on an existing slot, its spells
  join that slot as actions. ALT includes unlearned spells
  (`Wise:GetFlyoutSpells`). The next index comes from
  `Wise:GetNextNewSlotIndex`, shared with the button's click path so
  CooldownWiser's decimal slots stay consistent. A cursor type nothing handles
  creates no slot (`AddAction` makes the slot only when called).

### Talent-Granted Spells (`core/TalentSpells.lua`)

- **The spellbook omits some talent-granted actives**, Hammer of Light for one.
  `Wise.TalentSpells.GetActiveSpells()` walks the active trait config instead and
  keeps active (non-passive) spells the player has. The cache is dropped on
  talent, spec, loadout and spell events. The spell picker appends these
  entries, and `ResolveMacroTarget` falls back to `FindByName` when a `/cast`
  name lookup fails. This replaced a hardcoded Hammer of Light entry; do not
  re-add per-spell special cases. Real trait data is unverified in-client as of
  2026-11-29 (tests use stubs).

### Custom Conditionals: the Three-Table Rule

Wise implements ~63 visibility tokens WoW's secure state driver does not
understand (`[bank]`, `[mailbox]`, `[zoneability]`, `[undermouse]`,
`[available]`, plus ~40 ported from OPie: zone, instance/in, race, buff/debuff,
ownbuff/owndebuff, holiday, encounter, moving, ready, combo, and so on).
World-state tokens that keep their own event-fed caches (game flavour,
holiday, encounter) live in `core/conditionals/WorldEvents.lua`. OPie's
`[flag:]` is deliberately not ported: it depends on OPie's own secure
`/setflag` macro commands, which Wise's Blizzard-run macrotext cannot add.

- **Three tables must agree, and only one of them actually dispatches.**
  `CUSTOM_VIS_CONDITIONALS` (`core/conditionals/Vocabulary.lua`; it lived in
  `core/GUI.lua` before the 2026-09-09 extraction) is the authority — a token **must**
  be listed there to have any effect. `VALID_CONDITIONALS`
  (`core/Conditionals.lua`) accepts/rejects in the editor, and
  `extendedConditionals` is the displayed reference list. **A token present in
  the latter two but missing from the first passes validation, falls through to
  `SecureCmdOptionParse`, and silently evaluates false forever** — the options UI
  advertises a conditional that does nothing. This has shipped once already (a
  branch reset lost the evaluator while leaving the UI lists intact). When adding
  or removing a token, edit all three.
- **Do not add a token for something an existing one can express.** `[delve]`
  began as its own token and was folded into `instance`/`in` as a synonym
  (`[instance:delve]`, `[in:delve]`, via `C_DelvesUI.HasActiveDelve`): a second
  token for "narrow down scenario content" meant authors had to know about two
  overlapping tokens, and the options tab showed two rows for one underlying
  state. `[instance:scenario]` still matches all scenario content, delves
  included.
- **Never list a conditional that is not implemented.** `[cleanse]`, `[near:]`
  and `[bar:n]` were advertised but never built, and were dropped rather than
  left as false advertising.
- **Negation is not universal.** `NegateConditional` must not emit
  `[nobonusbar:5]` — `bonusbar` has no negation prefix in WoW macros, and the
  invalid token poisons the whole condition string.
- **Combat freeze/thaw:** tokens whose inputs cannot be read in combat are
  *sampled* at `PLAYER_REGEN_DISABLED` and frozen for its duration
  (`Wise.SampleCombatConditionals`), then released at `PLAYER_REGEN_ENABLED`.
  Each `pcall` is isolated so one bad token cannot break combat entry.
- **`[hero]` is cached and event-invalidated, NOT combat-sampled.** It reads
  `C_ClassTalents.GetActiveHeroTalentSpec` plus the tree name, caches both, and
  drops the cache on `TRAIT_CONFIG_UPDATED` / `PLAYER_SPECIALIZATION_CHANGED` /
  `ACTIVE_COMBAT_CONFIG_CHANGED` / `PLAYER_ENTERING_WORLD` (`heroEventFrame` in
  `core/conditionals/Predicates.lua`). The tree cannot change in combat, so
  freezing it would add nothing. Real subTreeID values and the Forever client's
  behaviour are unverified as of 2026-11-13; the options tab's `hero:name` row
  shows the live "name (id)".
- **`[available]` is provider-backed.** A module owning a dynamically-populated
  interface registers `Wise:RegisterAvailabilityProvider(groupName, fn)`;
  interfaces with no registered provider report available whenever they hold any
  action, so `[available]` stays meaningful on ordinary bars too.

### Indicator Rules and Withdrawn Features (`modules/indicators/`)

Per-action rules (`action.indicatorRules`: operator/value/color/glow/sound)
matched against that action's own live state — the generalisation of the old
global, Resto-only "Abundance Colors, Glows & Sounds".

- **"Aura stacks" is deliberately absent from the metric list.** Under combat
  secrecy a stack count is *displayable but not inspectable*, so a stacks-driven
  colour/glow/sound can never fire in combat — the only time it would matter.
  **Shipping it would produce an indicator that silently does nothing in a raid,
  so the option is withdrawn rather than shipped broken.** The stack count still
  *displays* on the button corner; only branching on it is gone.
  **Do not "restore" the stacks metric** without first proving a readable source.
- **The cooldown metrics are only partly secrecy-proof; see "Cooldown and Charge
  Secrecy (12.x)" below.** An earlier version of this section said charges,
  available and on-cooldown "read fine in combat". That was never measured, and
  Blizzard's API docs say otherwise, so it was removed. A hidden charge count is
  now *unknown* (no charges rule matches) instead of 0.
- **The "class resource" metric (added 2026-11-13) reads SECONDARY resources
  only.** It covers Combo Points, Holy Power, Chi, Soul Shards, Arcane Charges,
  Essence and Runes, through `UnitPower("player", type)`. Blizzard's 12.0 notes
  call these non-secret. That is NOT measured, so every read goes through
  `SecretSafeNumber`, and a hidden value is unknown (`resourceKnown=false`, no
  rule matches), never 0. Primary power (mana, energy, rage) is secret on 12.1
  (measured, see "Self-Resource Secrecy") and is deliberately not offered.
  `UNIT_POWER_UPDATE` fires constantly, so `Paint.lua` repaints only when the
  payload token is the class's resource token AND some built rule uses the
  metric (`IR.anyResourceRule`). Unverified: whether `UnitPower(Runes)` returns
  the count of READY runes.
- `Wise.INDICATOR_RULES_REV` is bumped on behaviour changes so an in-game probe
  can confirm which revision the client actually loaded — invaluable when a fix
  appears not to work and the real cause is a stale load.

### Cooldown and Charge Secrecy (12.x)

**Source: Blizzard's generated API docs for 12.1.5 (build 70529), read
2026-11-13. These docs are not measured in-client; the secret cases below have
not yet been seen live, so verify with a probe before building on them.**

- `C_Spell.GetSpellCooldown`: `startTime`/`duration` are
  *SecretWhenCooldownsRestricted*, while `isEnabled`, `isActive` and `isOnGCD`
  are **NeverSecret**. So "is it on cooldown?" stays answerable when "for how
  long?" is not. `isOnGCD` is documented as trustworthy only inside
  `SPELL_UPDATE_COOLDOWN`; cross-check it with the GCD spell 61304's own
  `isActive` (no GCD running means an active cooldown is the spell's own).
- `C_Spell.GetSpellCharges`: only `maxCharges` and `isActive` are NeverSecret.
  `currentCharges` can hide. One case stays decidable: with no recharge running
  (`isActive == false`), the spell is at `maxCharges`.
- Individual spells can be flagged never- or always-secret, which overrides the
  restriction. So a spell reading fine in one test proves nothing about another.
- **The bug this fixed (2026-11-13):** `Wise:IsActionOnCooldown`
  (`modules/Actions.lua`) compared the times inside a `pcall`. A secret made the
  comparison throw, and the function answered "off cooldown" for every spell.
  The waterfall icon, dynamic-group cooldown filtering, the cooldown snapshots
  and the indicator `available`/`cooldown` metrics all believed it. It now falls
  back to the flags and returns `onCooldown, known`. Callers that need certainty
  (indicator rules) check `known`; the rest keep the old false-when-unknown
  default. Read flags with `Wise.CooldownUtil.SafeReadFlag`, which returns nil
  for missing, non-boolean or secret values (`core/cooldown/SecretValues.lua`).
- **Never let a raw cooldown field escape.** `ResolveSpellState` used to store
  `ci.startTime` unread into `st.cdStart` and truth-test it outside any `pcall`.
  It now stores only cleaned numbers; a hidden start reads as 0, which means
  "no recast edge".
- **`CleanSecretNumber` loses float precision** (it strips taint with a
  `tonumber(tostring(v))` round trip). A test that compares a cleaned start time
  with `==` fails at random; compare with a tolerance.

### Vehicle and Override Bars (`core/SpecialBarButtons.lua`)

Override and possess slots press through Wise's own hidden buttons:
`WiseVehicleBtnN` fires vehicle page slot N and `WiseOverrideBtnN` fires
override page slot N, with the page read live from `C_ActionBar`. **The page
numbers change between patches:** 12.0.7 used vehicle 16 / temp shapeshift 17 /
override 18 (slots 181+ / 193+ / 205+); live 12.1.7 returned 31 / 32 / 33 (slots
361+ / 373+ / 385+) on 2026-12-13. Which patch moved them is not known. Never
hard-code a page or a slot range. Every override, possess and
`overridebar`/`possessbar` misc call site builds its macro through
`Wise.SpecialBar.BuildOverrideClickLines` / `BuildPossessClickLines`. Facts that
make this necessary, from 12.1.7 Blizzard source:

- **Blizzard sends a vehicle to one of two frame families, and no macro
  conditional tells you which.** A vehicle with its own bar art (a "skinned"
  one) shows `OverrideActionBar`, whose `actionpage` is set only in
  `OverrideActionBarMixin:Setup()`, which runs only for skinned bars. A plain
  ("unskinned") vehicle repages `MainActionBar` instead, so `OverrideActionBarButtonN` fires a stale or
  default page there. Both kinds keep their abilities on the vehicle page, so a
  button with a fixed `action` slot works for both. Clicking either Blizzard frame
  by name is wrong for one kind; the branch `fix/special-bar-exclusivity` (Aug
  2026, never merged) tried name routing.
- **Never gate a vehicle on `[canexitvehicle]`.** It is false on any vehicle you
  can't leave, which covers most quest vehicles. Main used it from 8cefcd7 (Aug 27) until
  Dec 2026. `[vehicleui]` is true for every vehicle UI. The legacy token is still parsed
  (`buildNodeStates` and migration V9 rewrite it).
- **"In a vehicle" does not mean "vehicle UI".** Open Sea Fishing's boat (the
  report that started this, Dec 2026) has `UnitInVehicle` true but
  `[vehicleui]` false: it shows a skinned override bar and you can leave it
  (`[overridebar]=1 [canexitvehicle]=1`, `/wise ovrdbg` on 2026-12-13). It was
  first blamed on `[canexitvehicle]`, wrongly, because the old gate matched it.
  Why the old `OverrideActionBarButtonN` route failed there was never pinned
  down; `WiseOverrideBtnN` works there. Check a vehicle with `/wise ovrdbg`
  before reasoning about which route it takes.
- **Vehicle first, as Blizzard does.** A skinned vehicle can raise
  `[overridebar]` too (Xeronia, Archival Assault); its abilities are then on
  the vehicle page. The override route carries `novehicleui` and so does the
  possess route's `ActionButtonN` line, so one press fires exactly one route.
- **`/click` sends a key-up press** (`SlashCommands.lua`: `down` defaults to
  false). A plain `SecureActionButtonTemplate` acts on key-down while
  `ActionButtonUseKeyDown` is on, so a /click target needs
  `useOnKeyDown = false` or the click silently does nothing. Blizzard's action
  buttons avoid this through `TriggerSecureClick`'s `isSecureAction = true`.
  This is the one sanctioned exception to Rule 4: the route must be chosen by
  macro conditionals at press time, and the targets are `action` buttons, not
  macros.
- **A slot's stored conditions build its visibility driver**, so they must
  cover every route its macro clicks. The override state's canonical condition is
  `Wise.SpecialBar.OVERRIDE_CONDITIONS` (`[vehicleui][overridebar]`). The possess
  state stays `[possessbar][bonusbar:5]`: two exclusive states with the same
  conditions can't be told apart.
- **Incoming conditions are ANDed into each route by merging tokens into one
  group**, one group per (incoming group × route). Adjacent bracket groups are
  an OR, so a caller's group left standing alone matches with no bar up.

Tests: `tests/vehicle_bar_macros.lua` ("Wise vehicle buttons" compiles
Wisecraic's real slot and simulates a press for every bar state, including the
boat's captured state on page 33). Three mutations were checked on 2026-12-06: a
`[canexitvehicle]` gate fails 8 tests, no `useOnKeyDown` fails 1, and no
vehicle-first guard fails about 6. Verified in game on Open Sea Fishing's boat
on 2026-12-13 (the override route only; tests.xml `WiseDebugTest_VehicleButtons`
covers the rest).

### Dynamic Interfaces Drop Slots on Cooldown (`Wise:HidesSlotsOnCooldown`)

A dynamic interface drops a slot while it is on cooldown, unless the group sets
`hideOnCooldown = false` (the "Hide slots on cooldown" option under Dynamic) or
is a CooldownWiser. A dynamic ring also rebuilds in its `OnShow` out of combat
(`core/GUI.lua`), so whatever a dynamic build drops is never seen when the ring
opens. That is why quest items embedded in a dynamic ring "never showed a
cooldown" (2026-12-05): they were not there.

Four places in `UpdateGroupDisplay` must agree, and all of them go through
`hideOnCooldown` / `Wise:HidesSlotsOnCooldown`: the main slot loop, the legacy
`.buttons` loop, the embedded-interface expansion (either side may drop; a
CooldownWiser on either side never does), and the `_dynamicCDSnapshot` that
triggers rebuilds. With the option off the snapshot tracks availability only, so
a cooldown starting or ending does not force a rebuild. Add any new
cooldown-based filter through the same helper. Item cooldowns
(`C_Item.GetItemCooldown`) are documented never-secret, so an item swipe also
shows in combat. Test: `tests/dynamic_cooldown_slots.lua`.

### Effect Drivers: Suggestion Glow and Range Tint (`core/effects/`)

Added 2026-11-13. Both features are display-only, so they run in combat (Rule
10), and both are documented exceptions to Rule 12's no-polling default.

- **Neither input has an event, so each has one gated driver frame.** Its
  OnUpdate runs only while the frame is shown; hiding it is the "off" state.
  - `AssistGlow.lua` runs only while the setting is on for some interface,
    `C_AssistedCombat.IsAvailable()` is true, and the player is in combat or has
    an attackable target.
  - `RangeTint.lua` runs only while a target exists and the tint is on somewhere.
  - Both repaint only buttons whose state changed, and allocate nothing per
    pass.
  - Blizzard's own AssistedCombatManager polls the same way. It runs an OnUpdate
    every `assistedCombatIconUpdateRate` seconds (CVar, clamped 0..1); read from
    wow-ui-source `Blizzard_ActionBar/Mainline/AssistedCombatManager.lua`,
    2026-11-13. No event fires when the suggestion changes.
- **`GetNextCastSpell(false)`, never `true`.** Blizzard passes `true`
  (`checkForVisibleButton`), which only returns spells on Blizzard's VISIBLE
  action buttons. Wise often hides those bars, so `true` would make the
  suggestion vanish.
- **Range tint has one painter.** `RangeTint.lua` only sets
  `btn._wiseOutOfRange` and calls `Wise:UpdateButtonUsability(btn)` when the
  value flips. The usability pass decides the colour: red beats out-of-mana
  blue, and the unusable branch now resets the tint so a dimmed icon cannot
  stay red. Do not set icon colours from the driver.
- **Items are not range-checked.** `C_Item.IsItemInRange` is restricted in
  combat for many units. The check covers spells and action-bar slots only.
- **Glow styles come from LibCustomGlow-1.0** (`Libs/LibCustomGlow-1.0`, MIT,
  minor 25), wrapped by `core/effects/StyledGlow.lua`.
  - It is the unmodified upstream release, sha256 `d7ddb97f9cfa649f...`
    (identical in BigWigs, EnhanceQoL, WarpDeplete, ProcGlows). Do NOT
    "update" it from RotationMaster's copy, which is a modified build at the
    same minor version.
  - Styled glows are keyed per driver and coexist with the proc overlay.
    LibCustomGlow's ButtonGlow is one-per-frame (no key), so only one driver
    may use the "button" style.
- **Per-interface effect settings** (`showAssistGlow`, `assistGlowStyle`,
  `rangeTint`) go through `Wise.Effects.GroupSetting`. It uses the same
  tri-state override as `showGlows`, deliberately NOT added to
  `GetGroupDisplaySettings`. That function returns ~20 values positionally,
  and every new one shifts its call sites.

### Motion Themes (`core/effects/Motion*.lua`)

Added 2026-12-17; in-game check pending (tests.xml "Motion Themes"). Replaced
`PlaySlideAnimation`'s per-button Translation AnimationGroup.

- **Buttons rest at their slots.** Ring OnShow places every shown button at
  `targetX/Y` first; a run moves it away and back with SetPoint/SetScale each
  frame, and `finishRun` always puts it back. The old slide parked buttons at
  the centre after a close, so a ring first opened in combat (OnShow returns
  before placement) showed every button stacked in the middle.
- **Combat = alpha only.** SetPoint/SetScale on a secure button are blocked in
  combat; SetAlpha is not (Wise already sets button alpha in combat for empty
  slots, GUI.lua). A run that starts in combat only fades. No close animation
  in combat, because it needs `Show()` on the secure ring. Not settled: whether
  an AnimationGroup Translation/Scale may play on a protected frame in combat.
  The wiki doesn't say (checked 2026-12-17), which is why this uses an OnUpdate
  driver and not AnimationGroups.
- **PLAYER_REGEN_DISABLED fires before lockdown.** `Motion:FinishAll` snaps
  every running animation to its end there, the last moment a button may move.
- **Base alpha is captured per run** (`btn._mBaseA`) and restored at the end:
  empty slots sit at alpha 0 and edit mode uses 0.3, so a theme must multiply,
  never set 1.
- **Hover scale goes through `Motion:HoverScale`** (called from
  `HoverIndication.ApplyHoverScale`). It scales the icon, hotkey and count
  regions, never the button, so it works in combat. It also turns the ring's
  pointer, wedge or beam.
- **Decor frame is insecure, parented to UIParent and anchored to
  `frame.Anchor`.** It is created out of combat only.
- **Ring graphics only on interfaces whose own type is circle** (`group.type`,
  not `effectiveDisplayType`). One Button nests Specs, Professions and Menu Bar
  as circles, and the user saw ring graphics on those lists (2026-12-17). A
  list, line or box never gets one, however it is displayed.
- **Non-circle layouts animate in place.** A frame's centre is its anchor, so
  radial travel made a bottom-anchored list's round icons fly out of the anchor
  ("rings coming out of the anchor point", user, 2026-12-18). For any
  `effectiveDisplayType` other than circle, `stepRun` keeps each button at its
  slot at scale 1 and only fades it on the theme's cascade timing.
- **Options window: open animation only.** Delaying its close means re-showing
  it inside its own OnHide, which re-fires every OnShow/OnHide hook on it.
  Rejected: overriding `f.Hide`, because `CloseSpecialWindows` (Escape) would
  then run addon code in Blizzard's secure path.
- **Settings:** `WiseDB.settings.motionTheme`, `WiseDB.settings.reduceMotion`,
  `group.motion` (nil = global). The old `group.animation` flag is no longer
  read. Nested instances without their own `motion` use their parent frame's
  (`frame.parentInstanceId`). This is deliberately not a
  `NESTING_INHERITANCE` rule, which would write the value into the child's
  saved group.
- **The design gallery is the reference:** `_dev_/design/wise-motion-themes.html`
  has the same timings and curves as `MotionThemes.lua`. Change both together.
  Textures come from `tools/gen_motion_media.py`.

### Gamepad / ConsolePort Support (`core/Bindings.lua`)

- **`Bindings.xml` is deliberately absent from `Wise.toc`.** The client
  auto-loads any root-level file named exactly `Bindings.xml` for every enabled
  addon, independent of the `.toc` — listing it there would register the bindings
  **twice**. It declares `BINDING_HEADER_WISE`/`BINDING_NAME_*`, which both
  Blizzard's Key Bindings UI (including its Gamepad tab) and `ConsolePort_Config`
  read from the same globals.
- **`Wise:StartKeybindCapture` is the single capture path** (keyboard, mouse,
  mousewheel, gamepad), centralised from several duplicated call sites in
  `modules/Properties.lua` so gamepad capture only needed adding once. New
  binding widgets go through it rather than re-implementing capture.
- **`SetScript(..., "OnGamePadButtonDown", ...)` is wrapped in `pcall` in the
  addon itself, not just in tests.** Real WoW and ConsolePort both rely on that
  handler existing on any frame, but **wow-ui-sim rejects it as an invalid script
  handler** — the pcall makes gamepad capture degrade to keyboard/mouse under the
  sim instead of throwing. `EnableGamePadButton(true)` itself needs no guard.
- **`Wise:RegisterConsolePortFrame(f)`** adds a frame to ConsolePort's virtual
  cursor stack. It is safe to call unconditionally and at any time — including
  before ConsolePort has loaded, or when it is not installed at all.
  `Wise.HasConsolePort` exists for gating ConsolePort-*specific* extras (such as
  icon glyphs), not for this call.

### Disenchant/Convert (`wiser/DisenchantConvert.lua`)

A wiser interface that queues bag items worth destroying, priced from whichever
auction-house data addon is present.

- **Pricing is provider-ranked and every provider is optional:** `TSM_API` →
  `PP` (ProfitProphet) → `Auctionator`, each detected by probing for the actual
  function (`TSM_API.GetCustomPriceValue`, `PP.Destroying.deValueOf`,
  `Auctionator.API.v1`), with every call `pcall`-wrapped. The interface must stay
  functional with none of them installed.
- **Salvage spells are per-expansion, and batch sizes changed.** The base
  Prospecting/Milling spells no longer work on current-expansion ore/herbs, so
  the spell IDs are keyed by expansion. **Milling consumed 5 through
  Dragonflight but eats 10 in TWW and Midnight** — a hardcoded 5 silently
  under-counts what a cast will consume.
- **The reagent bag is NOT covered by `NUM_TOTAL_EQUIPPED_BAG_SLOTS`.** Scanning
  `BACKPACK_CONTAINER..NUM_TOTAL_EQUIPPED_BAG_SLOTS` misses it entirely; append
  `Enum.BagIndex.ReagentBag` explicitly.
- Equipment-set protection and the `ignoreMarket` filter exist so the queue can
  never propose destroying gear the player has assigned to an equipment set.
- Each slot is a secure button written **out of combat only**, and the queue
  refreshes on coalesced events rather than a ticker (Rule 12).
- **Baganator `de-worthy` search word (`wiser/vdc/Baganator.lua`, 2026-12-19,
  stub-tested only).** Syndicator's `#keyword` table is a file-local, so no
  outside addon can add a `#disenchant` keyword; patching Syndicator was
  rejected because CurseForge updates erase it. The route that works is
  `Baganator.API.RegisterItemSetSource`: Syndicator appends each set NAME to the
  item's plain-text search words, so tagged items match `de-worthy`. Side
  effects are minimised on purpose: no `iconTexture` (no set corner icon) and no
  `getAllSetNames` (no section inside the Equipment Sets category). Unavoidable:
  tagged items match `#set`/`#equipment set`. Publish happens inside `ScanBags`
  BEFORE `Truncate`, otherwise the bag category is capped at the slot's
  `maxItems`. After a change, `RequestItemButtonsRefresh()` with its DEFAULT
  reasons is required: the `Searches` reason is what clears Baganator's
  per-item cache holding Syndicator's computed search words.

## Performance
- **In-game profiler:** `/wise cpu start`, play/idle ~30s, then `/wise cpu` reports a time-boxed CPU delta for Wise-owned frames (split into "in frames" vs "elsewhere"). Requires the `scriptProfile` CVar (the command enables it + prompts a reload on first use). This is the source of truth for idle cost — addon-CPU displays misattribute `UIParent`/child time to whichever addon parents those frames.
- **Design rule:** Updates are event-driven, not ticker-polled — see Rule 12. The central `DynamicRefreshDriver` (`core/GUI.lua`) is where dynamic-group refresh events are registered; add new triggers there rather than introducing tickers.
- **Baselines:** Use `mcp__mechanic__perf-baseline` to record memory/CPU baselines after stable releases. Use `mcp__mechanic__perf-compare` to check for regressions against the baseline after changes.
- **Reports:** Use `mcp__mechanic__perf-report` to view performance history and trends.
- **Call-graph profiling:** when `/wise cpu` says *that* something is expensive but not *what*, instrument with Perfy (`tools/perfy-profile.ps1`, workflow in `tools/README-profiling.md` and the Perfy section above). Restore with `-Restore` when done — instrumentation rewrites source files in place.

## Research
- **Web Search:** Use `mcp__mechanic__research-query` to search the web for addon development information, WoW API behavior, and best practices when documentation is insufficient.
- **SavedVariables:** Use `mcp__mechanic__sv-parse` to extract data from WoW SavedVariables files after game sessions for debugging or data analysis.
