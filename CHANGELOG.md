# Changelog

Sorry for the long gap between updates — real life, work, and holidays kept me away from this for a while. Back on it now.

## [Unreleased]

### Added
- **Baganator can sort out items worth disenchanting.** With Baganator installed, every bag item that the Disenchant/Convert interface would disenchant answers to the search word `de-worthy`. Make a Baganator custom category with the search `de-worthy` to collect them in one section. It uses the same rule as the Disenchant button (worth more disenchanted than sold at auction or to a vendor, your Disenchant filters, your skip list, and never gear in an equipment set), but it is not limited to the button's queue length. Baganator counts these items as part of a set, so they also match `#set` searches; they get no set icon and no Equipment Sets section. Bank items are not tagged. Not yet tested in game.
- **Rings grow to fit their buttons.** A circle interface now keeps at least 7/8 of an icon (9 px minimum) of space between neighbouring buttons, so their centres are nearly two icons apart. A ring with no radius set starts three icons out instead of two. If its radius is too small for how many buttons it holds, the ring gets bigger; a radius that already fits is left alone. Before, a ring with many slots (13 or more at the default size) drew its icons on top of each other, and the Radius slider's lowest setting only made them touch. Nested rings open at the right distance for their new size. Not yet tested in game.
- **Motion themes for rings and the options window.** Pick one in Settings, under Global Visual Settings: **Slide** (the old animation), **Zoom** (like OPie), **Halo** (like ConsolePort), **Bloom**, **Spiral**, **Ripple**, **Glass**, **Sigil**, **Spring**, **Fan** or **None**. A small ring beside the buttons plays the one you click, and **Preview window** plays its opening on the options window. Each theme sets how a ring opens and closes, how a button grows and eases when you point at it, and some add a pointer, wedge or beam that follows your aim. These ring graphics appear only on interfaces whose type is Circle. Lists, lines and boxes don't move: each button fades in and out where it sits. Nested rings use their parent's theme. One theme now applies to every interface. The per-interface "Animate" checkbox is now an **Animation** button: Use global, None or any theme. In combat, rings only fade in, because the game blocks moving Wise's buttons there. Below 20 fps, or with **Reduce motion** ticked, every ring uses Glass's quick fade. Not yet tested in game.
- **Custom macros can name a spell by its ID, so they keep working in any language.** Write `{{spell:774}}` where you would write `Rejuvenation`. Wise keeps the ID and puts in the name your game uses each time it builds the macro. For when Blizzard changes a spell's ID, `{{spell:NEW/OLD}}` uses the first ID your game knows. `{{item:ID}}`, `{{toy:ID}}` and `{{mount:ID}}` work the same way. A line under the macro box shows what the macro turns into, or which IDs this character can't find. **Make Durable** changes the spell names in `/cast`, `/castsequence`, `/castrandom` and `#showtooltip` lines to IDs for you; `/use` lines are left alone, because many items share a name with a spell. The 255-character limit counts the names, not the IDs. Before, the editor replaced a typed `{{spell:ID}}` with the name at once, so the ID was lost.
- **Blizzard's suggested spell can glow on your Wise buttons.** Turn on "Highlight Blizzard's Suggested Spell" (Settings, under Proc Glows) and Wise lights the button holding the spell Blizzard's Assisted Combat recommends next. It works in combat. The glow defaults to a cyan Pixel style so it never looks like a proc; "Suggestion Glow" cycles through Pixel, Autocast, Button glow and Proc. It only appears for specs where Blizzard offers Assisted Combat, and it is off by default.
- **Out-of-range spells turn red.** As on the default action bars, a spell that can't reach your target gets a red icon; red takes priority over the blue out-of-mana tint. It is on by default, and "Tint Out-of-Range Spells Red" turns it off. Spells and action-bar slots are checked; items are not, because the game restricts item range checks in combat.
- **New indicator-rule metric: your class resource.** Holy Power, Combo Points, Chi, Soul Shards, Arcane Charges, Essence and Runes appear under your class's name. Use it for rules like "Holy Power >= 3 → glow". These resources stay readable in combat, unlike stack counts. If the game ever hides the value, no resource rule fires rather than guessing.
- **`[hero]` / `[hero:<tree>]` conditional** (negate with `[nohero...]`). It is true when your active hero talent tree matches: `[hero:Templar]` by name (case-insensitive), `[hero:31]` by ID, `/` for alternatives (`[hero:Templar/Herald of the Sun]`). Bare `[hero]` means any hero tree is active.
- Bundled **LibCustomGlow-1.0** (the unmodified upstream MIT release) for the new glow styles.
- **Ping macros show what they ping.** A slot whose macro uses `/pingspell <spell>` or `/pingitem <item>` (patch 12.1) shows that spell's or item's icon and cooldown, with a small ping marker in the corner. It lights up whenever a ping would go out right now. It dims if your raid restricts pings to the leader, assistants, or tanks and healers and you are not one of them, or while the game's ping cooldown runs. The spell's own usability doesn't matter: you can ping a spell you can't cast. It is never tinted for range, and its cast-time text reads instant and off the GCD. A bare `/ping` slot keeps its own icon, gets the marker, and shows the ping cooldown swipe.
- **`[game]` knows which game you are in.** `[game:modern]` on retail, `[game:remix]` on a Timerunning character, `[game:forever]` on WoW Forever, and `[game:hc]` on a Forever Hardcore realm. It previously matched `modern` everywhere, Forever included.
- **`[holiday]` / `[holiday:<event>]` conditional.** It is true while a world event is running. Use `veil`, `brew`, `hend`, `fire`, `east`, `luna` or `love`, the long names (`winterveil`, `brewfest`, `hallowsend`, `midsummer`, `noblegarden`, `lunarfestival`, `loveair`), or any calendar holiday by its title or ID (`[holiday:darkmoon faire]`). Bare `[holiday]` counts only the seven events above, so weekly bonus events don't keep it permanently on.
- **`[encounter]` / `[encounter:<id>]` conditional** (alias `[encount]`). It is true while a boss encounter is in progress, or while a specific one is (by encounter ID, `e-<id>`, or name). After a `/reload` mid-fight, bare `[encounter]` still works but a specific ID waits for the next pull.
- **`[ownbuff:<name>]` / `[owndebuff:<name>]` conditionals.** Like `[buff:]` and `[debuff:]`, but only auras you applied to your target, so your DoT is not confused with another player's.
- **Drag things onto "Add New Slot".** Drop a spell, item, toy, mount, battle pet, macro or equipment set on the button to add it as a new slot. Its tooltip now explains this.
- **Spellbook flyouts can be dragged in.** Drop a flyout such as Teleports, Portals or a Hero's Path flyout on "Add New Slot" to get one slot per spell you know, or on an empty slot to put them all in that slot. Hold ALT while dropping to include the spells you haven't learned yet.
- **Talent-granted abilities show up in the spell picker**, even the ones missing from the spellbook (such as Hammer of Light). A macro that casts one by name now shows its icon. The list follows talent, spec and loadout changes without a reload.
- **"Untested WoW version" notice.** When the game moves to a version this copy of Wise does not list, the options window says so in its title bar. Hover it to see both versions.
- **The bug report offers to turn on Lua errors.** If error display is off and no error-catching addon is loaded, a line above the report button turns it on in one click. Reports now also record whether errors were visible, and how far the game is ahead of the version Wise was tested on.
- **WoW Forever: Druids leave a shapeshift form when they press a mount slot.** One press drops Cat, Bear or Travel form and summons the mount. The slot's own conditions still apply, so `[nocombat]` keeps you in form during combat.
- **WoW Forever: lower spell ranks.** Drag a lower rank from the spellbook (with "Show All Spell Ranks" on) and the slot keeps casting that rank. Spells picked from the list cast the top rank and move up as you train new ranks; the picker now offers only the top rank.
- **Experimental: per-press text for macros over 255 characters.** `/wise perpress line` picks, on every press, only the macro lines that can fire right now (flying, modifiers, help/harm, channeling), so more of a long macro fits WoW's 255-character limit. `/wise perpress mod` picks by the modifier keys you hold. `/wise perpress auto` does both: a Shift/Ctrl/Alt combination whose lines fit in 255 is sent by modifier, and one that needs more is checked line by line on every press. `/wise perpress off` (the default) keeps the fitted text. In line and auto modes the macro editor lets a macro pass 255 characters as long as each line, conditions included, is 255 or fewer, and says so above the box; mod mode allows 255 per modifier combination. In auto mode the editor also names any combination that fits neither way (its lines that always apply already pass 255), in orange; the macro still saves. In line and auto modes a red X on the button shows whenever a press made now would still leave something out, and chat says what. `/wise perpress test` builds a "test" interface on F5 to try the modes on. Not yet tested in game.
- **WoW Forever: the Legacy panel.** It can be put on a slot from the UI-panel list, and the Menu Bar gains Spellbook and Legacy buttons, matching Forever's own micro menu.

### Fixed
- **Less memory churn from cooldown and dynamic-interface updates.** Wise's memory use climbs between garbage collections, and most of it came from two updates: the dynamic-interface refresh (about 160 KB each time it ran) and the cooldown pass (about 129 KB). They now reuse what they read: macro text and condition strings are parsed once instead of on every refresh, a cooldown's swipe data is only fetched when the swipe actually changes, a spell's cooldown is read once per frame however many buttons show it, the spellbook layout is cached between spellbook changes, and buff stacks aren't looked up when stack text is off. Nothing you see changes. Wise was not leaking: memory after a full collection stays flat. Not yet measured in game.
- **Combat-only custom macro slots light up when combat starts.** A custom macro or graph slot with a `[combat]` condition, such as a mana-potion chain, is grey out of combat because nothing in it can fire yet. It stayed grey for the whole fight, even though pressing it worked. It now turns to full colour as combat begins.
- **Leaving the game's Edit Mode always takes Wise out of edit mode too.** If you opened Wise's edit mode through the game's Edit Mode, exiting could close the game's panel but leave Wise's frames movable and its "Exit Edit Mode" button on screen. Wise now notices the game's Edit Mode has ended even when the game never sends its usual exit signal. With unsaved layout changes, Wise's "Exit Edit Mode" button now asks first, as the game's own close button does, instead of silently throwing those changes away. An exit during combat finishes when combat ends instead of leaving Wise in edit mode.
- **Slots follow a spec change even if you pull straight away.** When you changed spec and were in combat by the time Wise refreshed (half a second later, or after a Druid form shift), the refresh was skipped and never retried. Slots that change by spec or role, such as a graph slot with a Guardian branch and a Restoration branch, kept the old spec's spells until a `/reload`. Wise now refreshes them when combat ends, but only if your spec, role or talent loadout actually changed.
- **Override and vehicle abilities show and work on special quests again.** On the boat in the Open Sea Fishing world quest, Wise's override slots didn't show or use the boat's abilities. Presses now go to Wise's own buttons, which fire the abilities of the vehicle or override bar directly, whatever kind it is. Vehicles you can't leave are recognised too: Wise used to treat a vehicle as one only when it offered an exit. Existing slots are updated the first time you log in. Override and possess slots 9-12 also work now, where they used to fall back to button 1.
- **`/wise ovrdbg` finds the special bars again.** On 12.1.7 the vehicle, temporary shapeshift and override bars sit at slots 361-396, past the end of its old scan. It now lists each bar's slots wherever the game puts them, and finds interfaces whose override slots were built as a graph.
- **Wise lists patch 12.1.7.** It no longer shows as out of date.
- **Dynamic interfaces can show cooldowns instead of hiding the slot.** A dynamic interface removes a slot while it is on cooldown, and a dynamic ring rebuilds every time it opens, so an item used from a ring (such as a quest item in a nested interface) never showed its cooldown: it disappeared until it was ready. Clear the new "Hide slots on cooldown" option, under Dynamic in the interface's settings, to keep the slot and show its cooldown on the icon. Slots that are unavailable are still hidden. The option is on by default, so existing dynamic interfaces don't change.
- **The Specs interface shows which spec you are in.** It used to leave your active spec out, so you had to work it out from the one that was missing. Every spec is now listed and the active one is highlighted, with a green tick in the icon's corner. Clicking the highlighted spec says it is already active instead of trying to switch to it. An "Activate" spec slot (such as "Activate Guardian") on any bar also lights up while that spec is active.
- **The Spec and Equipment Changer marks the slot you are using.** The slot whose spec, talent loadout and equipment set are all in effect gets a green tick in its icon's corner; parts a slot leaves unset are ignored. A gear set counts as on when everything from it you still have is worn, so one sold or replaced item no longer stops it. Two slots for the same spec no longer look alike: only the one whose loadout and gear match is marked. The tick moves as soon as a switch finishes, even while the list is open.
- **Blizzard's talent window names the loadout the Spec and Equipment Changer applied.** Wise loaded the loadout but never told the game it was selected, so the talent window's loadout list kept showing the one you last picked there.
- **Memory leak with nested interfaces.** A slot that opens another interface (the default "jump" style) built a new copy of that interface's frames each time the parent refreshed, and the game never releases frames, so Wise's memory climbed for the whole session. The nested interface is now built once and reused.
- **No more "Unknown macro option" from long macros.** WoW runs only the first 255 characters of a button's macro and cuts the rest mid-word, so a long merged slot macro could turn `[nooverridebar` into "Unknown macro option: overri". Wise now fits an over-long macro without cutting inside an option and says in chat what was left out. It first drops what changes nothing (trailing spaces, a bare `#showtooltip`), then keeps whole lines, and of the first line that does not fit it keeps the leading `;` options that fit. So a long Lifebloom line still casts on your focus and target instead of disappearing. The chat line names the interface and slot (and state) the macro is in.
- **The macro editor and Conditions fields no longer save text WoW would reject.** An unknown macro option, an unclosed `[`, or a macro over 255 characters shows a red notice, and the slot keeps its last working text until you fix it. A Wise-only conditional such as `[bank]` typed inside a macro is pointed to the Conditions field, where it works.
- **Cooldowns no longer read as "ready" when the game hides their timers (12.x M+/raid/PvP).** When the client made a spell's cooldown start/duration secret, Wise's cooldown check failed silently and reported every spell as off cooldown. Waterfall icons, cooldown filtering on dynamic interfaces and the "Available"/"On cooldown" indicator rules all trusted that answer. Wise now falls back to the on/off cooldown flags Blizzard keeps readable, and treats a cooldown it truly cannot see as unknown.
- **Charge rules no longer fire all fight on a hidden charge count.** A secret charge count was read as 0, so a rule like "Charges <= 0" lit up for an entire boss fight. A hidden count is now unknown and matches no charge rule, except when no recharge is running, which means the spell is at full charges.
- **The Slot Configurator no longer wipes a slot's nodes when they compile to nothing.** A slot can hold saved nodes but zero compiled steps, for example when no path issues a slash command, or after damage from an older compiler. Opening such a slot showed an empty canvas, and Copy Nodes said there was nothing to copy. The next Apply then saved that empty canvas over the nodes. The configurator now always loads a slot's saved nodes.
- **"Available (off CD)" now actually requires the spell to be off cooldown.** It previously relied on the game's usability check alone, which judges resources and requirements but not cooldown.
- **Addon Loading Magic no longer leaves addons permanently enabled on every character.** `EnableAddOn`/`DisableAddOn` were called with no character argument; since patch 10.2.0 that applies the change account-wide instead of to just the current character. A single press of a slot (e.g. a bundle containing AllTheThings/Zygor) silently flipped those addons on for every character on the account. The later un-check pass, which only checks *this* character's enable state, then saw them as "already enabled by the user" on characters that already had them on and never queued them — so they stayed on everywhere, indefinitely, with nothing visibly wrong in SavedVariables. Every `EnableAddOn`/`DisableAddOn` call is now explicitly scoped to `UnitName("player")`.
- **Wise is no longer marked "out of date" on patch 12.1.5.** Its TOC now lists interface 120105.
- **Spells dragged into the Slot Configurator are the right spell.** The drop read the spell's position in the spellbook as its spell ID, so the new node could be a different spell entirely.
- **Battle pets and equipment sets can be dropped into the Slot Configurator.** They were silently ignored there.
- **A toy dragged from the Toy Box is saved as a toy, not as an item.** As an item it counted bag copies (a toy has none), so dynamic interfaces could hide it.
- **Dropping an equipment set works whichever form the game hands over** (the set's ID or its name).

## [1.0.20260827] - 2026-08-27

### Fixed
- **Vehicle, Override, and Possess Bar Fallback & Display Isolation:**
  - **Native Macro Conditionals (`[canexitvehicle]`)**: Replaced non-standard `[vehicleui]` in generated macro strings with WoW's native `[canexitvehicle]` conditional, resolving action bar states accurately in `SecureCmdOptionParse` without macro fallthroughs.
  - **Class Spell Fallthrough Prevention**: Fixed an issue where actions fell back to un-shapeshifted/Balance Druid abilities or dragonriding spells on vehicle mounts (e.g. War Turtle). Whenever a vehicle or override bar is active, slots without abilities now return `empty_override` instead of `nil`, cleanly terminating macro evaluation.
  - **Slot Duplication on Bars with $> 6$ Buttons**: Removed legacy index clamping that mapped button indices $> 6$ back to `OverrideActionBarButton1`. Buttons 7+ now map to their distinct indices (`OverrideActionBarButton7`, etc.) without duplicating ability 1.
  - **Empty Vehicle Slot Icon Display**: Suppressed question mark fallback (`134400`) during dynamic refresh passes on active vehicle bars; unused vehicle slots now remain completely hidden and clean.
  - **Automated Migration (`specialBarVehicleExclusivityV3`)**: Recompiles saved action bar graphs on login, ensuring all existing character slots inherit updated vehicle conditionals and proper negation rules (`[nooverridebar,nocanexitvehicle,nopossessbar,nobonusbar:5]`).

## [1.0.20260826] - 2026-08-26

### Added
- **New Disenchant / Convert Wiser interface.** A dynamic 2-button interface backed by auction-house and vendor pricing data (supporting TradeSkillMaster, ProfitProphet, and Auctionator):
  - **Disenchant slot**: Identifies bag items whose expected disenchant material value exceeds their alternative baseline (vendor or auction market price). Validates armor and weapon equipment locations.
  - **Convert slot**: Identifies stacks of ore or herbs whose prospected or milled value exceeds keeping raw materials, dynamically matching expansion-specific salvage spells (Dragonflight, TWW, Midnight) and required batch sizes (5 or 10).
  - **Ignore auction price option (`ignoreMarket`)**: Disenchant can optionally measure mat value against vendor price only. Essential for gear bought off the auction house specifically to disenchant/flip, where market price sits right near mat value and would otherwise disqualify the items.
  - **Mailing fallback**: If the current character is not an enchanter, the Disenchant slot falls back to a mail-assist macro to send eligible gear to a designated enchanter alt.
  - **Equipment set protection**: Automatically excludes any gear belonging to saved equipment sets (`C_EquipmentSet.GetItemIDs`), preventing accidental destruction of active gear sets (enabled by default, reactive to `EQUIPMENT_SETS_CHANGED`).
  - **Right-click item skips**: Right-clicking a slot skips its top candidate and advances to the next item; skipped items persist across sessions and can be cleared via the properties panel.
  - **Live queue tooltips**: Hovering either slot displays the top candidate item and a preview of upcoming items queued in value/gain order instead of the generic spell tooltip.
  - **Opt-in auto-confirm destroy prompt**: Optional keybind button to quickly dismiss Blizzard's destroy prompt on soulbound gear without affecting unrelated popups.
  - **Independent slot availability**: Uses `[available:<slot>]` conditional so each slot shows only when qualifying items are present in bags.
  - **Asynchronous bag caching & instant cast updates**: Handles cold login item caching with staged retries and refreshes the queue immediately upon `UNIT_SPELLCAST_SUCCEEDED` / `STOP` / `INTERRUPTED` without waiting for bag debounces.
- **Patch 12.1 compatibility foundation (`core/Compat121.lua`).** Centralized feature detection and capability guards for Patch 12.1 APIs, including AuraContainer/AuraButton intrinsic detection (`hasAuraWidgets`), `SetOnUpdateMode`, secrecy queries (`C_Secrets.ShouldAurasBeSecret`), and client secrecy primitives (`issecretvalue`, `issecrettable`). Updated TOC interface versions to include `120007` and `120100`.
- **Custom conditional `[available]` and `[available:<key>]`.** Registered availability provider system allowing modules to dynamically drive slot or group visibility based on whether actionable items/data exist.

### Fixed
- **Multi-slot Override / Possess bars showing duplicate abilities.** Multiple misc "overridebar" or "possessbar" buttons placed on one bar previously resolved base slot 133 or 121 for all buttons, causing every button to render the first ability's icon, cooldown, and tooltip. Each button now resolves its own ordinal position (`meta.overrideIndex` via `Wise:ResolveMiscBarActionID`).
- **Override bar frame bounds checking.** Replaced hardcoded 12-slot assumptions with dynamic probing (`Wise:GetOverrideBarButtonCount` / `Wise:IsValidOverrideBarIndex`) against actual `OverrideActionBarButton<N>` frames created by Blizzard, preventing `/click` macros from targeting missing frames that resulted in "right tooltip, dead button" issues.
- **State driver visibility with exclusive states.** An unconditional state paired with an `exclusive` state (e.g. override bar button with a fallback spell) was mistakenly treated by the visibility driver as always-matching, leaving the fallback visible when the override bar was active. Drivers now compute effective conditions via `Wise:ComputeEffectiveConditions`.
- **Drag & drop variable shadowing and false drops during spell targeting.** Fixed a bug where `type` shadowed the Lua built-in inside `OnDragReceive`, causing errors on drag operations. Added button action timestamping (`Wise:NoteButtonAction`) so cursor changes during spell-targeting casts (like disenchanting or milling) are no longer mistaken for user drag-and-drop actions.
- **Icon greying on profession and salvage abilities.** Trade-skill spells (Disenchant, Milling, Prospecting) live outside the player spell bank and report `IsSpellUsable=false` until a target is selected. Added `alwaysKnown` and `alwaysUsable` action flags so icons retain full color and proper usability states.

## [1.0.20260801] - 2026-08-01

### Added
- **Addon Loading Magic slots now flag a broken selection in red.** A slot's addon can be uninstalled long after it was picked, and there was no way to tell: the slot just looked unloaded and silently failed to ever load whole. A slot with at least one selection that is not installed now carries a red border for as long as the condition persists, its tooltip names the missing addons, and the Editor list marks it `(N missing)`. Pressing a broken slot refuses to load and prints which addons are gone rather than reloading into a bundle that can never come back complete. An addon uninstalled while its slot is loaded is a special case: the slot stays pressable so it can be switched off, and shows both borders (active and broken) until it is.
- **The properties panel can now clear a missing selection.** The addon picker only walks *installed* addons, so an uninstalled name was stuck in the slot with no UI to remove it. Missing entries are listed first with their own Remove button.

### Changed
- **Addon Loading Magic slots are now stackable on-demand loads above your normal addon list.** A press enables the addons of every active slot, reloads, and then immediately un-checks whatever it enabled. Because a WoW addon's *checked* state and its *loaded* state are independent, the client is back to your system addon list the moment the bundle is running — so a manual `/reload`, a logout, or a crash all come back to system state on their own, with nothing left behind to clean up. Multiple slots stack (pressing a second sums both), each keeps its own highlight, and pressing a highlighted slot drops just that one.
- **Overlapping slots share addons correctly.** Turning one slot off keeps any addon another active slot still needs — this falls out of rebuilding the union on every press rather than needing separate bookkeeping.
- **Addons you enabled yourself are never un-checked**, so a slot containing something you run permanently cannot erode your addon list.
- **Slots now carry a stable id.** Deleting a slot `table.remove`s it and shifts every later index, which would have silently re-pointed the active set at the wrong slots; ids are backfilled for existing saved slots.
- **Slot highlight reflects "this slot is active", not "its addons are loaded".** The press un-checks its addons, so the checkboxes no longer record what is active; the active set is stored separately and carried across the reload. That stored set is also what lets a later press rebuild the union and stack. The `aml:` macro conditional reads the same state.

### Fixed
- **`/reload` now actually returns to your system addons.** `C_AddOns.GetAddOnEnableState` takes `(name, character)`, but was being called with the legacy global's `(character, name)` order — which returns 0 for *every* addon, so Wise could not tell which addons were yours.
- **No more `ADDON_ACTION_BLOCKED` on reload.** `ReloadUI` is protected and callable only from a hardware event; an earlier design tried to reload from an event handler to finish cleaning up, which the client blocked. Un-checking proactively removes the need for any follow-up reload.
- **A pressed slot comes back highlighted after its reload.** The restore runs on `ADDON_LOADED`, not at file scope: `WiseDB` is a SavedVariable populated by Wise's own `ADDON_LOADED` handler, so a file-scope read saw `nil`, silently restored no active set, and the bundle returned with its addons loaded but every slot unhighlighted.
- **Other addons no longer see a slot's addons as disabled** (TSM reported "AppHelper is installed but not enabled"). Addons check their dependencies' *enable* state during their own startup, and Wise loads early enough that un-checking on `ADDON_LOADED` pulled that state away before they looked. The un-check is now deferred to just after `PLAYER_LOGIN`, once every addon has run its startup checks — and a slot press flushes any still-pending un-check first, so a press before that point cannot leave addons permanently checked.
- **Active/missing highlights now show on the first build of a group** instead of only after the next refresh cycle: the per-button state was applied *before* the visual reset that hides both highlight textures, so it was immediately overwritten.

## [1.0.20260730] - 2026-07-30

### Fixed
- **Override-bar replacement no longer blanks in skinned vehicles (e.g. the Xeronia drake in the Archival Assault delve).** `Wise:ResolveBarActionID` checked `HasOverrideActionBar()` before `HasVehicleActionBar()`; Blizzard's `ActionBarController_UpdateAll` checks vehicle FIRST, and both flags can be true at once — the actions then live on the vehicle page, so Wise read the (empty) override page and hid every icon while Blizzard's own bar had the spells. Priority now mirrors Blizzard: vehicle → override → temp shapeshift (covered by `tests/override_bar.lua` in the sim suite).
- **Override/vehicle bars that appear mid-combat now populate immediately.** The dynamic-refresh event driver dropped ALL events during combat (perf gate), so a bar swap inside an ongoing fight — standard in delve assault segments — left the replacement slots blank until combat ended. `UPDATE_OVERRIDE_ACTIONBAR`, `UPDATE_VEHICLE_ACTIONBAR`, `UPDATE_BONUS_ACTIONBAR`, and `ACTIONBAR_SLOT_CHANGED` for special-bar slots (121+) now bypass the combat gate; the refresh is visual-only in combat (secure writes still self-guard on `canSetAttrs`).
- **Default click routing for override slots (133-144) now also fires under `[vehicleui]`.** A skinned vehicle bar can raise `[vehicleui]` without `[overridebar]`, yet its actions still sit on `OverrideActionBarButtonN`; the generated `/click` was gated on `[overridebar]` alone and silently no-opped.
- `/wise ovrdbg` now scans slots 121-240 (the 12.0.7 override page is 18 → slots 205-216, which the old 121-180 cap missed) and reports temp-shapeshift state, bar skins (`GetOverrideBarSkin` / `UnitVehicleSkin`), possess/vehicle unit state, and the live `ResolveBarActionID(133)` result.

## [1.0.20260722] - 2026-07-22

### Fixed
- **Proc glows no longer pulse oversized — and now look exactly like Blizzard's.** Two systems shared one glow overlay per button with no ownership: the indicator-rules engine called `HideOverlayGlow` unconditionally on every coalesced pass (any button without a matching rule — e.g. Regrowth on a Guardian, whose Abundance rule never matches in bear form), destroying the proc engine's glow on every aura/cooldown event; the proc engine then re-attached it and replayed the entrance animation, whose outer glow starts at ~2.8x the button. Show/Hide now carry an owner tag (`proc`/`rule`/`generic`) and the overlay is only torn down when no owner still wants it.
- **Glow visual modernized** from the legacy Wrath-era spark/ants overlay (LibButtonGlow adaptation) to Blizzard's current `ActionButtonSpellAlertTemplate` flipbook: one start burst, then a steady 1s loop at 1.4x button size — identical to the default action bars. Proc end hides instantly (as Blizzard does) instead of fading, and transient parent hides pause/resume the loop in place instead of tearing down and re-popping. Also removes the per-frame `OnUpdate` ants animation per active glow (small combat CPU win).

## [1.0.20260707] - 2026-07-07

### Fixed
- **Cooldown swipes / usability tint restored on graph-compiled buttons.** 12.0.7 broke name-based spell resolution for talent/passive spells, so `ResolveMacroData` returned nothing for compiled macros and `meta.spellID` was nil on every slot-configurator button — no cooldown swipe, no usable/OOM tint on the whole kit. Compiled states now resolve their spell from the SOURCE graph node's numeric id (`Wise:ResolveCompiledStateSpellID`, walking the step's path leaf→root) whenever macro-text resolution fails.
- **Sequence/waterfall slot icons no longer freeze during combat.** The event dispatcher deliberately schedules no dynamic refresh in combat (perf, `1ac54d4`), so a sequence slot's icon stopped tracking the secure `isa_seq` pointer mid-fight — the press cast the RIGHT next spell but the button showed a stale one all fight. A press-scoped PostClick hook now resyncs that button's group on the next frame; all secure writes stay self-guarded (`canSetAttrs`), so this is combat-safe and costs nothing while not pressing.
- **Indicator rules stopped lying in combat.** 12.0.7 hides rotationally-relevant player auras (e.g. Abundance's buff 207640) from ALL addon reads during combat — by id, by name, and from enumeration (verified live 2026-07-05). Stacks were silently read as 0, which lit the `<=N` rule red for entire fights and made `>=N` sounds impossible. Hidden now means UNKNOWN: numeric stack rules and buff-missing rules no longer match on unreadable data.
- **In-combat Abundance counter via the sanctioned display API (experimental).** The buff's `auraInstanceID` is learned while it is visible (prehot Rejuvs before the pull) and kept for the fight; in combat the counter is driven by `C_UnitAuras.GetAuraApplicationDisplayCount` — whose secret string goes straight into `SetText` — and rule thresholds by its `minDisplayCount` nil/non-nil signal (self-validated once per session with an impossible `min=999` probe; disabled if the API misbehaves). Every step is pcall-guarded and degrades to the previous hide-the-count behavior. The `>=8` stack sound can fire in combat again **if** the live client honors these APIs — pending the armed Mechanic probe run.
- Corrected the Abundance cast→buff seed to the live client's buff id **207640** (the old `203864` was stale data from an older client and never matched).

## [1.0.20260705] - 2026-07-05

### Fixed
- Action picker usage dots: spells used on slot-configurator graph nodes now clear their dot again. Graph-authored slots compile every node into `misc/custom_macro` states, so `GetActiveRotationSpells` never saw them as plain spell states — every used spell showed the yellow "referenced in a macro" dot (or red when the compiled macro line didn't name-match). The collector now also walks `slotStates.graph.nodes` and registers node spells as bound.
- Indicator rules button matching hardened: `ButtonEntry` also scans a multi-state slot's sibling states (spell value and macro text), so an indicator stays bound if the shown state flips to a step whose macro doesn't mention the ruled spell.
- Indicator rules learn the buff's real aura id from the first successful lookup (persisted as `action.trackedAuraID`) instead of querying the CAST spell id (Abundance casts 207383; the buff is a different id). This restored the counter **out of combat** — in-combat reads turned out to be blocked entirely by 12.0.7 (see 1.0.20260707 above).

## [1.0.20260702] - 2026-07-02

### Fixed
- Audio Cue "Spell ready" trigger now gates on `C_Spell.IsSpellUsable` (matching the IndicatorRules "available" metric) instead of an off-cooldown-only check. A proc-gated override like Maul→Raze reports not-usable while its proc is down, so the cue no longer fires almost constantly on the low-cooldown base spell.
- Charge count text no longer shows a permanent "1" on single-charge spells (e.g. Mangle). Spells are only treated as charge spells when `maxCharges > 1`, matching Blizzard's default action-button convention.

## [1.0.20260619] - 2026-06-19

### Changed
- Slot configurator (Nodes view): connecting two action nodes is now **click-to-connect** instead of drag-and-drop. Click a node's connection dot to arm it (a line follows the cursor), then click the target card to connect. Click empty canvas — or the armed dot again — to cancel. This prevents the previous issue where a mid-drag release could strand a connection off-screen.

## [1.0.20260618] - 2026-06-18

### Changed
- Reworked the action filter into a cumulative scope waterfall: **All → Class → Spec → Build → Character**. Each level shows everything usable at that scope or broader, mirroring runtime visibility (Role remains as an orthogonal cross-cutting filter). The former "Talents" filter is now "Build".

### Added
- New `build:<configID>` visibility tag binding an action to a specific talent loadout; visible only while that loadout is the active config (`Wise:MatchesRestrictionTag`).
- `Wise:GetActionScopeRank` derives an action's scope tier purely from its `visibilityEnable` tags, so legacy configs sort correctly with no data rewrite.

### Fixed
- One-time, idempotent backfill (`scopeWaterfallBackfillV1`) runs every saved interface through the canonical migrator so pre-tag/imported actions gain equivalent scope tags and never break under the new waterfall.
- The Character filter is now exclusive: it shows only actions explicitly pinned to the current character (`char:` tag or legacy character category) instead of every unrestricted action, so "Char" is no longer a near-duplicate of "All".

## [1.0.20260423] - 2026-05-31

### Fixed
- Bypassed class restriction checks for actions with global category (such as custom macros, toys, mounts, items, and neutral spells like Single-Button Assistant), ensuring they properly display under toon-scoped filters (Class, Role, Spec) for all characters.

## [1.0.20260423] - 2026-05-31

### Fixed
- Restricted spec: tags in roleTagDecision to specs belonging to the player's class to prevent spells from other classes (e.g. Starfall) from appearing under the Role filter.


## [1.0.20260423] - 2026-04-23

- [Feature] Add Buff and Debuff wipe interfaces with tracking and configuration
- [Feature] Add ability to name individual slots
- [Feature] Overhaul Addons wiser interface with functional action and properties integration
- [Feature] Add cooldown timer swipes to Cooldown wiser interfaces
- [Feature] Support WoW 12.0.5 (TOC Interface: 120000, 120001, 120005)
- [Fix] Honor `visibilityEnable` tags over spellbook autoclassification in class, role, and spec filters
- [Fix] Fix duplicate spell entries surfacing in Cooldown wiser
- [Fix] Fix utilities and cooldowns not repopulating correctly when swapping specs
- [Fix] Additional taint stripping hardening in core and Cooldown wiser paths

## [1.0.20260404] - 2026-04-04

- [Feature] Add "Addons" Wiser Interface for browsing and launching addon configuration panels
- [Feature] Implement DataBroker and Addon configuration categories in Action Picker [WIP]
- [Feature] Add Edit Mode Layouts Wiser interface with layout switching support
- [Feature] Add Edit Mode layout options to UI Visibility controls
- [Feature] Add option to selectively hide UI during puzzle events (e.g., Delves puzzles) [WIP]
- [Fix] Fix Smart Item tool breaking due to regression
- [Fix] Fix skyriding spells not resolving correctly and spell counter display
- [Fix] Fix spell builder filter regression
- [Fix] Fix wipers not aligning to mask textures
- [Fix] Fix sizing issue in interface layouts
- [Fix] Disable hover highlights and scale effects for hidden empty slots
- [Fix] Fix hotkey display and partial visibility issues across multiple interfaces
- [Fix] Fix action visibility filter logic allowing cross-category restriction overrides
- [Fix] Fix ADDON_ACTION_BLOCKED errors by disabling Edit Mode modifications during combat
- [Changed] Rename "Override" bars to "Special Action" bars and reorganize miscellaneous items
- [Changed] Expand UI visibility button options
- [Chore] Comprehensive wiki documentation overhaul
- [Chore] Integrate Mechanic MCP tooling for addon lifecycle automation

## [1.0.20260327] - 2026-03-27

- [Feature] Add Enabled/Disabled Opacity controls (global in Settings + per-interface override in Properties)
- [Feature] Inactive interfaces can remain visible at reduced opacity instead of fully hiding
- [Feature] Secure gatekeeper supports opacity-based fade for inactive state (combat-safe)
- [Feature] Add "Empty Slot" option to Miscellaneous actions for explicitly clearing slots
- [Feature] Dynamic groups now track cooldown state changes to promptly add/remove slots
- [Fix] Default tooltips to enabled for new installs
- [Fix] Move Debug.lua outside packager debug block so DebugPrint is always available
- [Fix] Add no-op DebugPrint fallback in Wise.lua to prevent errors when Debug.lua is stripped
- [Fix] Fix Smart Item interfaces showing "corrupted or outdated data" by allowing actionless groups in validation
- [Fix] Fix error in RefreshActionsView when opening Smart Item interfaces with no actions table

## [1.0.20260325] - 2026-03-25

- [Feature] Adopt WoW 11.1+ DurationObject API for combat-safe cooldown swipes on spells
- [Feature] Extend press-and-hold trigger to all layout types, firing the hovered slot's action
- [Feature] Add charge-spell recharge tracking via `GetSpellChargeDuration`
- [Feature] Add "Explore Advanced Functionality" step to the tutorial before the finale
- [Fix] Harden cooldown countdown timer against secret numbers with pcall fallbacks
- [Fix] Prevent press trigger from toggling interface visibility instead of casting
- [Fix] Stop CooldownWiser interfaces from hiding actions that are on cooldown
- [Fix] Fix hover scale flicker by scaling icon/hotkey/count textures instead of the button frame
- [Fix] Fix line layout slot overlap on hover by raising FrameLevel
- [Fix] Tighten list layout button hit area to match visible content
- [Fix] Show "Slot Keybind" placeholder in properties when no slot is selected
- [Improve] Tutorial: smarter scroll indicator direction, better step targeting, sidebar auto-scroll, clearer hint text
- [Chore] Wrap debug files in `#@debug@` packager directives for clean releases

## [1.0.20260324] - 2026-03-24

- [Feature] Add Slot Configurator with visual condition picker
- [Feature] Add preliminary press-and-hold support for interface buttons
- [Perf] Optimize Bar Copy Tool by eliminating N+1 API pattern and reducing loop complexity
- [Perf] Improve mouseover performance
- [Fix] Squash multiple sources of taint across secure handlers
- [Fix] Fix single-button assistant sluggishness
- [Fix] Fix visibility filter not updating when selecting a different interface
- [Fix] Fix availability filters and global filters not applying correctly
- [Fix] Prevent deletion of dynamically loaded Wiser interfaces that would be repopulated

## [1.0.20260321] - 2026-03-21

- [Feature] Add Spec and Equipment Changer tool module to Wiser Interfaces
- [Feature] Implement two-column visibility restriction picker with plain English summaries and tree-like navigation
- [Perf] Optimize `Wise:GetTransportation` performance by caching `string.lower` results
- [Fix] Resolve override/vehicle bar icons and correctly hide empty bar slots
- [Fix] Add 'Leave Vehicle' button to Override bars category in the action picker
- [Fix] Fix UI text overlap and update terminology for availability filtering (Show/Hide rules)
- [Fix] Add robustness with nil checks for `C_EquipmentManager`, `C_ClassTalents`, and `C_Traits` APIs to avoid internal errors
- [Fix] Fix visibility show/hide rules and layout clobbering in the properties panel

## [1.0.20260317] - 2026-03-17

- [Feature] Overhaul nesting system with three top-level modes: Jump (Open), Button, and Embedded
- [Feature] Add Button sub-modes (Cycle, Random, Priority) for resolving child actions on parent slots
- [Feature] Embedded nesting mode injects child actions directly into parent layout with automatic rebuild propagation
- [Feature] Add custom name property to states for clearer identification
- [Feature] Allow specific Wiser interfaces in the action picker
- [Feature] Add 'Hide Game Interface' toggle for Cooldowns wiser interface
- [Fix] Fix BUTTON3 (middle mouse) bindings silently failing by passing correct mouseClick arg to SetOverrideBindingClick
- [Fix] Fix spell override resolution for skyriding abilities (Whirling Surge, etc.) using GetOverrideSpellID
- [Fix] Fall back to stored display name when C_Spell.GetSpellInfo fails, preventing broken /cast macros
- [Fix] Broaden IsActionKnown to check bidirectional spell override matching
- [Fix] Fix Dispatcher ApplyBinding to pass key as 5th arg for mouse button input
- [Fix] Fix Cooldowns and Utilities auto-loaded spells disappearing
- [Fix] Fix cooldown spell visual state by storing exact integer spellIDs
- [Fix] Fix spec bleed for dynamically loaded auto-spells in Cooldowns
- [Fix] Fix persistence, spec bleed, and visual issues in dynamic Cooldowns & Utilities
- [Fix] Fix nesting open direction, positioning, and cascade close behavior
- [Fix] Fix Extra Action Button and Zone Ability missing clickbutton handling on release mouseover
- [Fix] Fix Zone Ability and others failing on Release Mouseover due to background ticker
- [Fix] Fix error when comparing secret number aura duration
- [Fix] Ensure deleted interfaces are removed from parent groups
- [Fix] Align visibility and interface style checkboxes to a single column
- [Fix] Correct overlapping elements in properties panel
- [Fix] Fix Cooldowns and Utilities decimal slots not persisting through relogs
- [Fix] Fix multiple sources of taint
- [Fix] Fix XML parser warning in tests.xml
- [Chore] Make tests.xml transparent to deployments

## [1.0.20260312] - 2026-03-12

- [Feature] Enhance debug QA UI with persistent results and LLM export
- [Feature] Add Copy To Clipboard button to debug export UI
- [Feature] Make debug mode persistent and add tests UI
- [Feature] Add a spec chooser for multi-spec action restrictions
- [Feature] Add secure mouse button dispatcher for Button3/4/5 input
- [Feature] Replace build condition with multi-picker talent visibility logic
- [Feature] Support hexagon and octagon button mask shapes
- [Feature] Add custom generated WOW-inspired icons for audio toggles
- [Feature] Output audio state changes to chat and add to miscellaneous actions
- [Fix] Replace protected CopyToClipboard with manual copy selection
- [Fix] Ensure spec picker can open in properties panel
- [Fix] Display keybind text properly for dynamic and animated interface buttons
- [Fix] Stop tutorial items from remaining highlighted
- [Fix] Fix transparent background in spell picker category dropdown
- [Fix] Prevent Masque from overriding button styles when disabled
- [Fix] Separate unit vs ground markers to fix marker bugs
- [Fix] Restrict drag-and-drop on Cooldowns/Utilities and fix list highlights

## [1.0.20260310] - 2026-03-10

- [Feature] Reimplement Cooldowns and Utilities Wiser Interfaces
- [Feature] Add floating Exit Edit Mode button for quicker workflow
- [Feature] Add decimal slots and box defaults for Cooldowns/Utilities
- [Fix] Prevent UI disappearance after WoW-forced interface hides (quest dialogues, cutscenes, dungeon transitions)
- [Fix] Close native Edit Mode from floating exit button
- [Fix] Fix edit mode dragging for Cooldowns/Utilities

## [1.0.20260308] - 2026-03-08

- [Feature] Implement automatic layout growth direction based on anchor point
- [Feature] Replace center crosshairs with interactive 9-point anchor circles in edit mode
- [Feature] Add Interface conditionals to Conditionals tab
- [Feature] Implement Addon Loading Magic (AML) for conditional addon loading and state management
- [Feature] Add `[aml:slotname]` conditional support for interface visibility and action slots
- [Feature] Wise Logo Color Palette added for design consistency in GUI modules
- [Feature] Add "Invisible" icon style for layout placeholders to allow cleaner UI designs
- [Fix] Correct layout offset drift and refine UI growth indicators
- [Fix] Correctly align, perfectly center, and scale anchor indicator rings
- [Fix] Handle invalid negations for `@` targeting conditionals and optimize condition exclusivity checks
- [Fix] Remove raw macro command from inline macro tooltips and display correct names for tradeskill tooltips
- [Fix] Resolved action icon and visibility issues for overrides and PossessBar/Vehicle states
- [Fix] Macro icon selector now correctly opens manual selection when clicking the question mark icon
- [Fix] Remove 10px inset from cooldown wipers (GCD animation) for seamless edge-to-edge rendering
- [Fix] Improved state persistence and reload behavior for Addon Loading Magic slots
- [Fix] Corrected tooltip resolution for vehicle and overridden actions

## [1.0.20260306] - 2026-03-06

- [Feature] Replace hardcoded class spells with programmatic spell override resolution (e.g. Maul→Raze) across all UI surfaces
- [Feature] Drag-to-reorder for slots and states in the Actions panel, replacing arrow buttons
- [Feature] Wiki documentation for the addon covering basics and advanced topics
- [Fix] Spell override resolution, PetActionBar taint, and category detection
- [Fix] Interface visibility in edit mode for undermouse conditions
- [Fix] Store base spell IDs so overrides update automatically on spec change

## [1.0.20260305] - 2026-03-05

- [Feature] Add [undermouse] visibility conditional for showing interfaces on mouseover
- [Feature] Add lock capability to interfaces to prevent accidental modifications
- [Fix] Zone abilities and extra action button not working correctly
- [Fix] ADDON_ACTION_BLOCKED error by avoiding SetPoint on secure proxy anchors in combat
- [Fix] Drag-drop and binding text overlapping with lock icon
- [Fix] Improved [undermouse] performance and added combat restriction notifications

## [1.0.20260304] - 2026-03-04

- [Feature] Drag and drop support for adding and overriding action slots in the options menu and UI buttons
- [Feature] Wise-only Edit Mode button for configuring Wise interfaces without triggering the built-in WoW Edit Mode overlay
- [Fix] Drag and drop now correctly appends or overrides slots based on drop target location
- [Fix] Edit Mode snapping improved for a more comfortable positioning experience
- [Fix] Hammer of Light (Paladin Hero talent) now discoverable in the spell picker via hardcoded Spell ID