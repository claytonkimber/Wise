-- Tests for core/Retoken.lua — durable macro tokens.
--
-- The whole point of the module is that a macro stored once keeps working when
-- the client's LANGUAGE or a SPELL ID changes. Neither of those can be triggered
-- in the simulator, so these tests pin the two mechanisms that deliver it:
--
--   * expansion resolves an ID to whatever this client calls it right now
--     (a locale change is just a different answer from the same call), and
--   * a /-separated ID list falls through to the first ID that resolves
--     (which is what carries a macro across a spell-ID change).
--
-- Plus the failure modes, which are where the real bugs were, and every place
-- that reads stored macro text (the token must be expanded before WoW or a
-- name match sees it).

local R = Wise.Retoken

local FIREBALL = 133 -- resolves in the sim
local ABUNDANCE = 207383
local HEARTHSTONE_ITEM = 6948
local BOGUS = 99999999 -- resolves nowhere

local function tok(id)
	return "{{spell:" .. id .. "}}"
end

-- ── Expansion ───────────────────────────────────────────────────────────────

test("Retoken: expands a spell token to the client's current name", function()
	local out, resolved, unresolved = R:Expand("/cast " .. tok(FIREBALL))
	assertEquals("/cast Fireball", out)
	assertEquals(1, resolved)
	assertEquals(0, unresolved)
end)

test("Retoken: expands an item token", function()
	local out = R:Expand("/use {{item:" .. HEARTHSTONE_ITEM .. "}}")
	assertEquals("/use Hearthstone", out)
end)

test("Retoken: an ID list falls through to the first ID that resolves", function()
	-- This is the spell-ID-change mechanism: store "new/old" and the same macro
	-- works on both sides of the patch that renumbered the spell.
	assertEquals("/cast Fireball", R:Expand("/cast {{spell:" .. BOGUS .. "/" .. FIREBALL .. "}}"))
	-- Order matters: the FIRST resolvable candidate wins.
	assertEquals("/cast Fireball", R:Expand("/cast {{spell:" .. FIREBALL .. "/" .. ABUNDANCE .. "}}"))
	assertEquals("/cast Abundance", R:Expand("/cast {{spell:" .. ABUNDANCE .. "/" .. FIREBALL .. "}}"))
end)

test("Retoken: an unresolvable token is left VERBATIM, never blanked", function()
	-- Blanking would turn "/cast {{spell:X}}" into a bare "/cast" — a valid
	-- command that silently does nothing. Leaving the token keeps the failure
	-- visible and preserves the stored intent for a character that CAN resolve it
	-- (different class, spell not yet learned).
	local out, resolved, unresolved = R:Expand("/cast " .. tok(BOGUS))
	assertEquals("/cast " .. tok(BOGUS), out)
	assertEquals(0, resolved)
	assertEquals(1, unresolved)
end)

test("Retoken: rejects the APIs' fake 'Unknown' names", function()
	-- Both C_Spell.GetSpellName and C_Item.GetItemInfo return the literal string
	-- "Unknown" for an id that does not exist, rather than nil. Trusting either
	-- would expand to "/cast Unknown" — a silently broken macro that looks like a
	-- Wise bug. GetItemInfoInstant is worse: it echoes back ANY number given, so
	-- it cannot be used as an existence check at all.
	assertEquals(nil, R.Resolvers.spell(BOGUS))
	assertEquals(nil, R.Resolvers.item(BOGUS))
	assertEquals(nil, R.Resolvers.toy(BOGUS))

	local out = R:Expand("/use {{item:" .. BOGUS .. "}}")
	assertEquals(true, out:find("Unknown", 1, true) == nil)
end)

test("Retoken: leaves unknown kinds and non-numeric args alone", function()
	assertEquals("/cast {{bogus:133}}", R:Expand("/cast {{bogus:133}}"))
	assertEquals("/cast {{spell:notanumber}}", R:Expand("/cast {{spell:notanumber}}"))
end)

test("Retoken: text without tokens is returned unchanged", function()
	assertEquals("/cast Fireball", R:Expand("/cast Fireball"))
	assertEquals("", R:Expand(""))
	assertEquals(false, R:HasTokens("/cast Fireball"))
	assertEquals(true, R:HasTokens("/cast " .. tok(FIREBALL)))
end)

test("Retoken: expands every token in a multi-line macro", function()
	local macro = "#showtooltip "
		.. tok(FIREBALL)
		.. "\n/cast [combat] "
		.. tok(ABUNDANCE)
		.. "; "
		.. tok(FIREBALL)
	local out, resolved = R:Expand(macro)
	assertEquals(3, resolved)
	assertEquals(true, out:find("{{", 1, true) == nil)
	assertEquals("#showtooltip Fireball\n/cast [combat] Abundance; Fireball", out)
end)

test("Retoken: Inspect reports each token and whether it resolves", function()
	local list = R:Inspect("/cast " .. tok(FIREBALL) .. " " .. tok(BOGUS))
	assertEquals(2, #list)
	assertEquals("spell", list[1].kind)
	assertEquals("Fireball", list[1].resolved)
	assertEquals(nil, list[2].resolved)
end)

test("Retoken: ExpandMacroTokens returns one value and passes non-text through", function()
	assertEquals(nil, Wise:ExpandMacroTokens(nil))
	assertEquals("/cast Fireball", Wise:ExpandMacroTokens("/cast Fireball"))
	assertEquals("/cast Fireball", Wise:ExpandMacroTokens("/cast " .. tok(FIREBALL)))
	-- One value only: a caller passing it straight into another call must not
	-- pick up Expand's counts as extra arguments.
	assertEquals(1, select("#", Wise:ExpandMacroTokens("/cast " .. tok(FIREBALL))))
end)

-- ── Tokenize (the "Make Durable" button) ────────────────────────────────────

test("Retoken: Tokenize round-trips a plain macro", function()
	local plain = "/cast Fireball"
	local tokenized, count = R:Tokenize(plain)
	assertEquals(1, count)
	assertEquals("/cast " .. tok(FIREBALL), tokenized)
	-- The round trip must return the original text exactly.
	assertEquals(plain, R:Expand(tokenized))
end)

test("Retoken: Tokenize preserves [conditions] and skips non-cast lines", function()
	assertEquals("/cast [combat] " .. tok(FIREBALL), (R:Tokenize("/cast [combat] Fireball")))
	assertEquals("/say hello", (R:Tokenize("/say hello")))
	-- Already tokenized text is left alone (no double-wrapping).
	local already = "/cast " .. tok(FIREBALL)
	assertEquals(already, (R:Tokenize(already)))
	-- A name that does not resolve is left as plain text rather than guessed at.
	assertEquals("/cast NotARealSpellName", (R:Tokenize("/cast NotARealSpellName")))
end)

test("Retoken: Tokenize handles several option groups and ; clauses", function()
	-- The August version only took ONE [..] group before the name, so
	-- "[@mouseover,help][@player] Name" was left as plain text.
	local out, count = R:Tokenize("/cast [@mouseover,help,nodead][@player] Fireball")
	assertEquals("/cast [@mouseover,help,nodead][@player] " .. tok(FIREBALL), out)
	assertEquals(1, count)

	out, count = R:Tokenize("/cast [combat] Fireball; [nocombat] Fireball")
	assertEquals("/cast [combat] " .. tok(FIREBALL) .. "; [nocombat] " .. tok(FIREBALL), out)
	assertEquals(2, count)
end)

test("Retoken: Tokenize keeps the ! prefix outside the token", function()
	assertEquals("/cast !" .. tok(FIREBALL), (R:Tokenize("/cast !Fireball")))
	assertEquals("/cast !Fireball", R:Expand((R:Tokenize("/cast !Fireball"))))
end)

test("Retoken: Tokenize converts /castsequence lists and keeps reset= and NULL", function()
	local plain = "/castsequence [nochanneling] reset=target/5 Fireball, Fireball, NULL "
	local out, count = R:Tokenize(plain)
	assertEquals(
		"/castsequence [nochanneling] reset=target/5 " .. tok(FIREBALL) .. ", " .. tok(FIREBALL) .. ", NULL ",
		out
	)
	assertEquals(2, count)
	assertEquals(plain, R:Expand(out))

	-- reset= with no options in front, and a lower-case null.
	out = R:Tokenize("/castsequence reset=target Fireball, null")
	assertEquals("/castsequence reset=target " .. tok(FIREBALL) .. ", null", out)
end)

test("Retoken: Tokenize changes only names, so the macro reads back exactly", function()
	local plain = "#showtooltip\n"
		.. "/target [@mouseover,harm,nodead]\n"
		.. "/cast [mod:shift] Fireball\n"
		.. "/castsequence [nochanneling] reset=target Fireball, NULL\n"
		.. "/use [combat] 13\n"
		.. "/cast [nochanneling] Fireball\n"
	local out, count = R:Tokenize(plain)
	assertEquals(3, count)
	assertEquals(plain, R:Expand(out))
	-- The non-cast lines are untouched byte for byte.
	assertEquals(true, out:find("/target [@mouseover,harm,nodead]\n", 1, true) ~= nil)
	assertEquals(true, out:find("/use [combat] 13\n", 1, true) ~= nil)
end)

test("Retoken: Tokenize leaves a name alone unless it reads back exactly", function()
	-- "fireball" may look up, but the token would read back as "Fireball": not
	-- the text that was stored, so it is not ours to change.
	assertEquals("/cast fireball", (R:Tokenize("/cast fireball")))
end)

test("Retoken: Tokenize does NOT touch /use lines", function()
	-- Many items share a name with a spell — Hearthstone is item 6948 AND spell
	-- 8690. A name lookup on a /use line silently rebinds an ITEM reference to a
	-- SPELL, and because both expand to the same text the mistake is invisible
	-- until the two diverge. Items have to be tokenized explicitly.
	local out, count = R:Tokenize("/use Hearthstone")
	assertEquals("/use Hearthstone", out)
	assertEquals(0, count)
end)

test("Retoken: an item name is left alone where WoW tries the item first", function()
	-- /castsequence and /castrandom try an ITEM of that name before a spell
	-- (CastSequenceManager / CastRandomManager), /cast tries the spell first. So
	-- "Hearthstone" may become the spell token on /cast but not in a sequence.
	--
	-- The sim cannot look an item up by NAME (C_Item.GetItemInfo("Hearthstone")
	-- is nil there); the live client can for any item it has cached, which
	-- includes everything in your bags. Stand in for that lookup. Fields are
	-- patched on the real table because C_* tables cannot be replaced in the sim.
	local realGetItemInfo = C_Item.GetItemInfo
	C_Item.GetItemInfo = function(item, ...)
		if item == "Hearthstone" then
			return "Hearthstone"
		end
		return realGetItemInfo(item, ...)
	end
	local ok, err = pcall(function()
		local castOut, castCount = R:Tokenize("/cast Hearthstone")
		-- Guard: proves the name IS a spell here, so the next check is not
		-- passing only because nothing resolves.
		assertEquals(1, castCount)
		assertEquals("/cast Hearthstone", R:Expand(castOut))

		local seqOut, seqCount = R:Tokenize("/castsequence Hearthstone, Fireball")
		assertEquals("/castsequence Hearthstone, " .. tok(FIREBALL), seqOut)
		assertEquals(1, seqCount)
	end)
	C_Item.GetItemInfo = realGetItemInfo
	if not ok then
		error(err, 0)
	end
end)

-- ── Every reader expands; nothing writes back ───────────────────────────────

test("Retoken: stored macro text keeps its tokens (expansion is read-only)", function()
	-- The bug this guards: the macro editor used to expand tokens, strip the
	-- colors, and SAVE the plain localized name — so typing a token destroyed it
	-- on the first keystroke, and merely opening the editor destroyed tokens in
	-- existing macros. That defeats the entire feature, and silently.
	local action = { type = "misc", value = "custom_macro", macroText = "/cast " .. tok(FIREBALL) }
	local stored = action.macroText

	-- Every read path expands...
	assertEquals("/cast Fireball", R:Expand(action.macroText))
	local _, _, secureValue = Wise:GetSecureAttributes(action)
	assertEquals("/cast Fireball", secureValue)
	local _, _, icon = Wise:ResolveMacroData(action.macroText)
	assertEquals(true, icon ~= nil)

	-- ...and none of them mutates the stored text.
	assertEquals(stored, action.macroText)
	assertEquals(true, action.macroText:find("{{", 1, true) ~= nil)
end)

test("Retoken: the old editor helper that saved expanded names is gone", function()
	-- Wise:ResolveAndColorMacro expanded tokens to coloured names, and both the
	-- editor's OnTextChanged and its first load wrote the result back to the
	-- macro. It must not come back.
	assertEquals(nil, Wise.ResolveAndColorMacro)
end)

test("Retoken: ResolveMacroData resolves a tokenized macro's icon", function()
	-- Without expansion here the icon is resolved from the literal "{{spell:133}}"
	-- and the button shows a question mark, which reads as a broken action.
	local plainType, plainValue, plainIcon = Wise:ResolveMacroData("#showtooltip Fireball\n/cast Fireball")
	local tokType, tokValue, tokIcon =
		Wise:ResolveMacroData("#showtooltip " .. tok(FIREBALL) .. "\n/cast " .. tok(FIREBALL))
	-- A tokenized macro must resolve to exactly what its plain equivalent does.
	assertEquals(plainType, tokType)
	assertEquals(plainValue, tokValue)
	assertEquals(plainIcon, tokIcon)
end)

test("Retoken: the 255 check measures the expanded text, not the tokens", function()
	-- "/cast {{spell:133}}" is 19 characters stored but 14 sent. Fifteen such
	-- lines are 299 stored and 224 sent: WoW gets all of it, so it must save.
	local lines = {}
	for i = 1, 15 do
		lines[i] = "/cast " .. tok(FIREBALL)
	end
	local text = table.concat(lines, "\n")
	assertEquals(true, string.len(text) > 255)
	assertEquals(true, string.len(R:Expand(text)) <= 255)
	assertEquals(nil, Wise:GetMacroSaveProblem(text, "off"))

	-- And the other way: tokens that expand past 255 are refused.
	local long = {}
	for i = 1, 20 do
		long[i] = "/cast " .. tok(FIREBALL)
	end
	assertEquals(true, Wise:GetMacroSaveProblem(table.concat(long, "\n"), "off") ~= nil)
end)
