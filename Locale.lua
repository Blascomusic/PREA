-- SPDX-License-Identifier: GPL-3.0-only
-- Copyright (C) 2026 Blasco
-- The language of the addon follows the language of the game. English is written in the code
-- itself: L["Some text"] gives the translation, or the same text when there is none.
local _, ns = ...

ns.L = setmetatable({}, { __index = function(_, text) return text end })

-- Called by the file of each language. Only the language of the game is kept.
-- Mexico uses the Spanish file, and Portugal the Brazilian one.
local SAME = { esMX = "esES", ptPT = "ptBR" }
function ns.Translate(locale, texts)
	local game = GetLocale()
	if locale ~= (SAME[game] or game) then return end
	ns.translated = locale
	for text, translation in pairs(texts) do ns.L[text] = translation end
end
