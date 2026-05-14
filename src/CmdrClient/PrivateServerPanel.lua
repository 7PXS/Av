--[[
	PrivateServerPanel — lightweight panel that appears on private servers.
	Connects to the Cmdr interface and provides server-info display +
	quick-command buttons for common admin actions.

	Usage:
		require(this)()   -- call the returned function to initialise
]]

local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LocalPlayer = Players.LocalPlayer

local function createPanel()
	local CmdrClient    = require(script.Parent)
	local CmdrInterface = require(script.Parent.CmdrInterface)

	-- ── Build the Cmdr runtime ─────────────────────────────────────────
	local cmdr = CmdrClient.new({
		PlaceName            = game.Name,
		Enabled              = true,
		MashToEnable         = false,
		ActivationKeys       = { Enum.KeyCode.F2 },
		ActivationUnlocksMouse = true,
		HideOnLostFocus      = true,
	})

	local window = CmdrInterface.setup(cmdr)

	-- Wire the processing callback
	window.ProcessEntry = function(text)
		if #text == 0 then return end

		cmdr.Dispatcher:PushHistory(text)
		window:AddLine(window:GetLabel() .. " " .. text)

		-- Forward to server for execution via a RemoteFunction/Event
		local remote = ReplicatedStorage:FindFirstChild("CmdrDispatch")
		if remote then
			local ok, response = pcall(function()
				return remote:InvokeServer(text)
			end)
			if ok and response then
				window:AddLine(response)
			elseif not ok then
				window:AddLine("Error: " .. tostring(response), Color3.fromRGB(255, 100, 100))
			end
		else
			window:AddLine("No server dispatcher found.", Color3.fromRGB(255, 200, 100))
		end
	end

	-- Wire autocomplete text changes (stub — plug your own logic here)
	window.OnTextChanged = function(text)
		-- Future: parse text, look up matching commands, populate autocomplete
	end

	return window
end

return createPanel
