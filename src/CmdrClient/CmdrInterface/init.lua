--[[
	CmdrInterface — entry point that wires Window, AutoComplete, and
	the rest of the Cmdr client together.
]]

local Window = require(script.Window)

local Interface = {}

function Interface.setup(cmdr)
	local window = Window.new(cmdr)
	window:UpdateLabel()
	return window
end

return Interface
