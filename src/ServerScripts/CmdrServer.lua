--[[
	CmdrServer — server-side command dispatcher.
	Drop this into ServerScriptService.

	Registers a RemoteFunction that the client invokes, parses the
	command string, and returns a response string.

	Register commands via CmdrServer:Register(name, definition).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players           = game:GetService("Players")

local CmdrServer = {}
CmdrServer.__index = CmdrServer

local _instance = nil

function CmdrServer.new()
	if _instance then return _instance end

	local self = setmetatable({}, CmdrServer)
	self._commands = {}
	self._remote = nil

	_instance = self
	return self
end

function CmdrServer:Start()
	local remote = Instance.new("RemoteFunction")
	remote.Name = "CmdrDispatch"
	remote.Parent = ReplicatedStorage
	self._remote = remote

	remote.OnServerInvoke = function(player, rawInput)
		return self:_dispatch(player, rawInput)
	end
end

function CmdrServer:Register(name: string, definition)
	--[[
		definition = {
			Description = "...",
			Group       = "Admin",        -- optional
			Args        = { {Name, Type, Description}, ... },
			Run         = function(context, ...) -> string end,
		}
	]]
	self._commands[name:lower()] = definition
end

function CmdrServer:_dispatch(player: Player, rawInput: string): string
	local parts = self:_tokenize(rawInput)
	if #parts == 0 then return "" end

	local cmdName = parts[1]:lower()
	local def = self._commands[cmdName]

	if not def then
		return "Unknown command: " .. cmdName
	end

	local context = {
		Executor  = player,
		RawInput  = rawInput,
		Arguments = { table.unpack(parts, 2) },
	}

	local ok, result = pcall(def.Run, context, table.unpack(parts, 2))
	if not ok then
		return "Command error: " .. tostring(result)
	end
	return tostring(result or "")
end

function CmdrServer:_tokenize(input: string): { string }
	local tokens = {}
	local i = 1
	local len = #input

	while i <= len do
		local ch = input:sub(i, i)

		if ch:match("%s") then
			i = i + 1

		elseif ch == '"' or ch == "'" then
			local quote = ch
			i = i + 1
			local buf = {}
			while i <= len do
				local c = input:sub(i, i)
				if c == "\\" and i + 1 <= len then
					buf[#buf + 1] = input:sub(i + 1, i + 1)
					i = i + 2
				elseif c == quote then
					i = i + 1
					break
				else
					buf[#buf + 1] = c
					i = i + 1
				end
			end
			tokens[#tokens + 1] = table.concat(buf)

		else
			local start = i
			while i <= len and not input:sub(i, i):match("%s") do
				i = i + 1
			end
			tokens[#tokens + 1] = input:sub(start, i - 1)
		end
	end

	return tokens
end

return CmdrServer
