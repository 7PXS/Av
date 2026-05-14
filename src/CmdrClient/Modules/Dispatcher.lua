--[[
	Dispatcher — command history storage and retrieval.
	Kept lightweight; the server-side dispatcher handles actual execution.
]]

local Dispatcher = {}
Dispatcher.__index = Dispatcher

local MAX_HISTORY = 256

function Dispatcher.new()
	local self = setmetatable({}, Dispatcher)
	self._history = {}
	return self
end

function Dispatcher:PushHistory(entry: string)
	local h = self._history
	h[#h + 1] = entry
	if #h > MAX_HISTORY then
		table.remove(h, 1)
	end
end

function Dispatcher:GetHistory(): { string }
	return self._history
end

function Dispatcher:ClearHistory()
	table.clear(self._history)
end

return Dispatcher
