--[[
	Util — lightweight helpers for the Cmdr interface.
	Optimised replacements for the heavier originals.
]]

local Util = {}

local TAB_WIDTH = 8
local TAB_CHAR = string.rep(" ", TAB_WIDTH)

function Util.EmulateTabstops(text: string, tabWidth: number?): string
	if not text then return "nil" end
	local tw = tabWidth or TAB_WIDTH
	local pad = string.rep(" ", tw)

	local result = {}
	local col = 0
	for i = 1, #text do
		local ch = text:sub(i, i)
		if ch == "\t" then
			local spaces = tw - (col % tw)
			result[#result + 1] = string.rep(" ", spaces)
			col = col + spaces
		else
			result[#result + 1] = ch
			col = col + 1
			if ch == "\n" then col = 0 end
		end
	end
	return table.concat(result)
end

function Util.TrimWhitespace(text: string): string
	return (text:match("^%s*(.-)%s*$"))
end

function Util.QuoteIfNeeded(segment: string): string
	if segment:find(" ") or segment == "" then
		return '"' .. segment:gsub("\\", "\\\\"):gsub('"', '\\"') .. '"'
	end
	return segment
end

return Util
