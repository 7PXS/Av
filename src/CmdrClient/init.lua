--[[
	CmdrClient — top-level client module.
	Holds shared state (activation keys, feature flags, etc.) and
	bootstraps the interface + dispatcher.
]]

local Dispatcher = require(script.Modules.Dispatcher)

local CmdrClient = {}
CmdrClient.__index = CmdrClient

function CmdrClient.new(config)
	local self = setmetatable({}, CmdrClient)

	config = config or {}

	self.PlaceName            = config.PlaceName or game.Name or "Server"
	self.Enabled              = if config.Enabled ~= nil then config.Enabled else true
	self.MashToEnable         = config.MashToEnable or false
	self.ActivationUnlocksMouse = config.ActivationUnlocksMouse or false
	self.HideOnLostFocus      = if config.HideOnLostFocus ~= nil then config.HideOnLostFocus else true

	self.ActivationKeys = {}
	local keys = config.ActivationKeys or { Enum.KeyCode.F2 }
	for _, key in keys do
		self.ActivationKeys[key] = true
	end

	self.Util       = require(script.Modules.Util)
	self.Dispatcher = Dispatcher.new()

	return self
end

function CmdrClient:SetEnabled(enabled: boolean)
	self.Enabled = enabled
end

function CmdrClient:SetActivationKeys(keys: { Enum.KeyCode })
	table.clear(self.ActivationKeys)
	for _, key in keys do
		self.ActivationKeys[key] = true
	end
end

function CmdrClient:SetPlaceName(name: string)
	self.PlaceName = name
end

return CmdrClient
