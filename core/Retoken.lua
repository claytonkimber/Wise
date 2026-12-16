local addonName, Wise = ...

-- Retoken.lua — durable macro tokens.
--
-- THE PROBLEM
--
-- A macro stored as plain text breaks in two ways that are invisible until they
-- bite:
--
--   1. Localization. "/cast Fireball" is stored on an enUS client and the same
--      account is played on deDE, where the spell is "Feuerball". The macro
--      silently does nothing — no error, the button just fails.
--   2. Spell-ID churn. Blizzard replaces a spell with a new ID across a patch
--      (or a talent rework splits one into several). The stored NAME may still
--      exist as a different, wrong spell, or stop existing entirely.
--
-- Wise's whole premise is that you configure once and it follows you across
-- every character. Storing localized display text directly contradicts that.
-- Spell ACTIONS already store the spell ID and resolve the name at build time
-- (GetSecureAttributes); this module does the same for text typed into a
-- custom macro.
--
-- THE APPROACH
--
-- Store a stable token, resolve it to whatever the current client calls that
-- thing at the moment the macro is used:
--
--     /cast {{spell:133}}          -->  /cast Fireball        (enUS)
--                                  -->  /cast Feuerball       (deDE)
--     /use {{item:6948}}           -->  /use Hearthstone
--     /cast {{spell:999999/133}}   -->  falls back left-to-right; first ID that
--                                       resolves on THIS client wins
--
-- The ID list is the spell-ID-churn answer: put the new ID first and the old one
-- after it, and one stored macro works across the patch boundary in both
-- directions.
--
-- EXPANSION IS READ-ONLY. Tokens are stored verbatim and expanded where macro
-- text is consumed: the secure attribute (GetSecureAttributes, custom_macro),
-- per-press attributes (core/GUI.lua), the icon (Wise:ResolveMacroData), the
-- save check and character count (modules/Macro.lua), name matching for
-- indicator rules and rotation spells, and the tooltip. Nothing writes expanded
-- text back to the stored macro, so a token that cannot resolve today (wrong
-- class, spell not yet learned) still resolves later on a character where it
-- can. Compiled graph steps are rebuilt from their nodes, so they expand on
-- every build too. Any NEW reader of action.macroText that sends it to WoW or
-- matches names in it must go through Wise:ExpandMacroTokens.
--
-- Expansion happens BEFORE the 255-character fit, so the limit is measured on
-- what WoW actually receives, not on the stored token text.
--
-- WHY NOT JUST PORT REWIRE
--
-- OPie's Rewire/Imp pair does far more: it rewrites whole macro bodies, manages
-- named-macro ownership, and drives a secure snippet environment. Wise needs one
-- narrow thing — a durable reference to a spell/item/toy/mount — so this is a
-- self-contained resolver with no secure-frame involvement and no ownership
-- model. Different scope, different name, no shared code.

local Retoken = {}
Wise.Retoken = Retoken

local C_Spell = C_Spell
local C_Item = C_Item
local C_ToyBox = C_ToyBox
local C_MountJournal = C_MountJournal
local tonumber = tonumber
local tostring = tostring
local type = type
local pcall = pcall
local concat = table.concat

-- Token syntax: {{kind:arg}} where arg may be a /-separated fallback list.
-- Kinds are lowercase alpha; args are digits, letters, / and _ so that both
-- numeric IDs and named forms fit.
local TOKEN_PATTERN = "{{(%a+):([%w%d/_]+)}}"

-- ── Resolvers ───────────────────────────────────────────────────────────────
--
-- Each returns the CURRENT client's display string for one id, or nil when the
-- id does not resolve here. Returning nil is what lets the /-list fall through
-- to the next candidate.

-- C_Spell.GetSpellName returns the literal string "Unknown" for an id the client
-- cannot resolve — NOT nil. Writing that into a macro produces "/cast Unknown",
-- which fails silently and looks like a Wise bug. Always gate on GetSpellInfo,
-- which correctly returns nil, and take the name from it.
local function resolveSpell(id)
	local numeric = tonumber(id)
	if not numeric then
		return nil
	end
	if not (C_Spell and C_Spell.GetSpellInfo) then
		return nil
	end
	local ok, info = pcall(C_Spell.GetSpellInfo, numeric)
	if not ok or type(info) ~= "table" then
		return nil
	end
	local name = info.name
	if type(name) ~= "string" or name == "" then
		return nil
	end
	return name
end

-- Both item APIs lie about nonexistent ids, in different ways:
--   * GetItemInfoInstant ECHOES BACK any number it is given (and under
--     wow-ui-sim returns identical placeholder fields for real and bogus ids), so
--     it is useless as an existence check.
--   * GetItemInfo returns the literal string "Unknown" (not nil) for an id that
--     does not exist — the same trap as C_Spell.GetSpellName.
--
-- So the NAME is the only signal, and "Unknown" must be rejected explicitly.
-- Consequence: a real item whose name is genuinely not cached yet cannot be
-- distinguished from a nonexistent one, and both fall through to nil. That is the
-- safe direction — an unresolved token is left visible in the macro rather than
-- expanding to a wrong cast (see Expand).
local UNKNOWN_NAME = "Unknown"

local function resolveItem(id)
	local numeric = tonumber(id)
	if not numeric then
		return nil
	end
	if not (C_Item and C_Item.GetItemInfo) then
		return nil
	end
	local ok, name = pcall(C_Item.GetItemInfo, numeric)
	if ok and type(name) == "string" and name ~= "" and name ~= UNKNOWN_NAME then
		return name
	end
	return nil
end

local function resolveToy(id)
	local numeric = tonumber(id)
	if not numeric then
		return nil
	end
	if not (C_ToyBox and C_ToyBox.GetToyInfo) then
		return nil
	end
	local ok, _, name = pcall(C_ToyBox.GetToyInfo, numeric)
	if ok and type(name) == "string" and name ~= "" then
		return name
	end
	-- Fall back to the item name; toys are items and /use accepts either.
	return resolveItem(numeric)
end

local function resolveMount(id)
	local numeric = tonumber(id)
	if not numeric then
		return nil
	end
	if not (C_MountJournal and C_MountJournal.GetMountInfoByID) then
		return nil
	end
	local ok, name = pcall(C_MountJournal.GetMountInfoByID, numeric)
	if ok and type(name) == "string" and name ~= "" then
		return name
	end
	return nil
end

local RESOLVERS = {
	spell = resolveSpell,
	item = resolveItem,
	toy = resolveToy,
	mount = resolveMount,
}

Retoken.Resolvers = RESOLVERS

-- Resolve one token body. `arg` may be a /-separated candidate list; the first
-- candidate that resolves on this client wins, which is what makes a token
-- survive a spell-ID change (store "new/old").
local function resolveToken(kind, arg)
	local resolver = RESOLVERS[kind]
	if not resolver then
		return nil
	end
	for candidate in tostring(arg):gmatch("[^/]+") do
		local resolved = resolver(candidate)
		if resolved then
			return resolved
		end
	end
	return nil
end

Retoken.ResolveToken = resolveToken

-- ── Public API ──────────────────────────────────────────────────────────────

-- Expand every token in `text` to what this client calls it right now.
--
-- An UNRESOLVABLE token is left verbatim rather than blanked. That is
-- deliberate: a blank turns "/cast {{spell:123}}" into a bare "/cast", which is
-- a valid-but-wrong command that silently does nothing. Leaving the token makes
-- the failure visible in the macro editor and keeps the stored intent intact for
-- a character that CAN resolve it.
--
-- Returns: expandedText, numResolved, numUnresolved
function Retoken:Expand(text)
	if type(text) ~= "string" or text == "" then
		return text, 0, 0
	end
	if not text:find("{{", 1, true) then
		return text, 0, 0 -- fast path: no tokens
	end

	local resolved, unresolved = 0, 0
	local out = text:gsub(TOKEN_PATTERN, function(kind, arg)
		local value = resolveToken(kind:lower(), arg)
		if value then
			resolved = resolved + 1
			return value
		end
		unresolved = unresolved + 1
		return nil -- gsub: nil keeps the original match
	end)
	return out, resolved, unresolved
end

-- Does this text contain at least one token?
function Retoken:HasTokens(text)
	if type(text) ~= "string" or not text:find("{{", 1, true) then
		return false
	end
	return text:find(TOKEN_PATTERN) ~= nil
end

-- Report every token in `text` without expanding, for the editor's status line.
-- Returns an array of { kind, arg, resolved (string or nil) }.
function Retoken:Inspect(text)
	local list = {}
	if type(text) ~= "string" or text == "" then
		return list
	end
	for kind, arg in text:gmatch(TOKEN_PATTERN) do
		list[#list + 1] = {
			kind = kind:lower(),
			arg = arg,
			resolved = resolveToken(kind:lower(), arg),
		}
	end
	return list
end

-- The one call every macro-text consumer uses: the text WoW should receive on
-- this client. Non-strings and token-free text come back unchanged (one plain
-- find), so it is cheap enough for per-update paths.
function Wise:ExpandMacroTokens(text)
	if type(text) ~= "string" or not text:find("{{", 1, true) then
		return text
	end
	return (Retoken:Expand(text))
end

-- ── Authoring helpers ───────────────────────────────────────────────────────
--
-- Tokenize turns spell names typed by hand back INTO tokens, so the editor can
-- offer "make this durable". It only runs when the user asks for it.
--
-- Only exact, unambiguous matches are converted. A name that does not resolve to
-- exactly one id is left alone — guessing here would silently rebind a macro to
-- the wrong spell, which is worse than leaving plain text that at least works on
-- the client it was written on.

-- Commands whose argument names a spell. "list" commands take a comma-separated
-- list. /use and /castrandom's /userandom twin are left out on purpose: many
-- items share a name with a spell (Hearthstone is item 6948 AND spell 8690), so
-- a name lookup on a /use line would silently rebind an ITEM reference to a
-- SPELL, and both expand to the same text, hiding the mistake until they
-- diverge. Items have to be tokenized by hand ({{item:ID}}).
local TOKENIZE_COMMANDS = {
	["/cast"] = "one",
	["/castsequence"] = "list",
	["/castrandom"] = "list",
	["#show"] = "one",
	["#showtooltip"] = "one",
}

-- /cast tries a spell of that name before an item, so a name that is both stays
-- a spell either way. /castsequence, /castrandom and #show resolve an ITEM of
-- that name first (Blizzard's CastSequenceManager / CastRandomManager call
-- GetItemInfo before CastSpellByName), so there a name that is also an item is
-- left alone. GetItemInfo(name) only knows items the client has cached (anything
-- in your bags is). An uncached item that shares a spell's name still becomes
-- the spell token; on this client it reads back as the same text, so the macro
-- behaves the same here.
local ITEM_FIRST = {
	["/castsequence"] = true,
	["/castrandom"] = true,
	["#show"] = true,
	["#showtooltip"] = true,
}

local function isItemName(name)
	if not (C_Item and C_Item.GetItemInfo) then
		return false
	end
	local ok, itemName = pcall(C_Item.GetItemInfo, name)
	return ok and type(itemName) == "string" and itemName ~= "" and itemName ~= UNKNOWN_NAME
end

-- "{{spell:ID}}" for a name that round-trips exactly, else nil.
local function tokenForName(name, itemFirst)
	if name == "" or name:find("{{", 1, true) or name:lower() == "null" then
		return nil
	end
	if not (C_Spell and C_Spell.GetSpellInfo) then
		return nil
	end
	local ok, info = pcall(C_Spell.GetSpellInfo, name)
	if not ok or type(info) ~= "table" or not info.spellID then
		return nil
	end
	-- Round-trip check: the id must resolve back to exactly the same text, or
	-- the lookup was fuzzy (case, a rank suffix, a different spell) and the
	-- stored macro would change meaning.
	if resolveSpell(info.spellID) ~= name then
		return nil
	end
	if itemFirst and isItemName(name) then
		return nil
	end
	return "{{spell:" .. info.spellID .. "}}"
end

-- One spell reference, keeping its surrounding spaces and a leading "!" (the
-- /cast "don't toggle off" prefix).
local function tokenizeEntry(entry, itemFirst)
	local lead, bang, name, trail = entry:match("^(%s*)(!?)(.-)(%s*)$")
	local token = name and tokenForName(name, itemFirst)
	if not token then
		return entry, 0
	end
	return lead .. bang .. token .. trail, 1
end

-- Split `s` on a single-character separator, keeping empty pieces, so joining
-- with the same separator gives back `s` exactly.
local function split(s, sep)
	local parts, start = {}, 1
	while true do
		local at = s:find(sep, start, true)
		if not at then
			parts[#parts + 1] = s:sub(start)
			return parts
		end
		parts[#parts + 1] = s:sub(start, at - 1)
		start = at + 1
	end
end

-- One ";" clause: [options][options] reset=... body. Options and reset= stay
-- exactly as written; only the body's names are touched.
local function tokenizeClause(clause, kind, itemFirst)
	local pos = 1
	while true do
		local _, e = clause:find("^%s*%b[]", pos)
		if not e then
			break
		end
		pos = e + 1
	end
	local head, body = clause:sub(1, pos - 1), clause:sub(pos)
	if kind == "list" then
		local reset, rest = body:match("^(%s*[Rr][Ee][Ss][Ee][Tt]=%S+)(.*)$")
		if reset then
			head, body = head .. reset, rest
		end
		local entries, count = split(body, ","), 0
		for i, entry in ipairs(entries) do
			local n
			entries[i], n = tokenizeEntry(entry, itemFirst)
			count = count + n
		end
		return head .. concat(entries, ","), count
	end
	local out, n = tokenizeEntry(body, itemFirst)
	return head .. out, n
end

-- Returns: tokenizedText, numConverted
function Retoken:Tokenize(text, kind)
	kind = kind or "spell"
	if type(text) ~= "string" or text == "" then
		return text, 0
	end
	if kind ~= "spell" then
		return text, 0 -- only spell-name lookup is reliable enough to reverse
	end

	local count = 0
	local lines = split(text, "\n")
	for i, line in ipairs(lines) do
		local indent, cmd, rest = line:match("^(%s*)([/#]%a+)(.*)$")
		local cmdKind = cmd and TOKENIZE_COMMANDS[cmd:lower()]
		if cmdKind then
			local itemFirst = ITEM_FIRST[cmd:lower()] or false
			local clauses = split(rest, ";")
			for c, clause in ipairs(clauses) do
				local n
				clauses[c], n = tokenizeClause(clause, cmdKind, itemFirst)
				count = count + n
			end
			lines[i] = indent .. cmd .. concat(clauses, ";")
		end
	end
	return concat(lines, "\n"), count
end
