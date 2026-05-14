--[[
	SetupCommands — example server script that registers commands
	with CmdrServer. Drop into ServerScriptService alongside CmdrServer.
]]

local CmdrServer = require(script.Parent.CmdrServer)

local server = CmdrServer.new()

-- ── Built-in commands ──────────────────────────────────────────────────────

server:Register("help", {
	Description = "List available commands",
	Run = function(context)
		local lines = { "Available commands:" }
		for name, def in pairs(server._commands) do
			lines[#lines + 1] = string.format("  %-16s %s", name, def.Description or "")
		end
		return table.concat(lines, "\n")
	end,
})

server:Register("ping", {
	Description = "Check server latency",
	Run = function(context)
		return "Pong! Server is alive."
	end,
})

server:Register("players", {
	Description = "List connected players",
	Run = function(context)
		local names = {}
		for _, p in game:GetService("Players"):GetPlayers() do
			names[#names + 1] = p.Name
		end
		return "Online (" .. #names .. "): " .. table.concat(names, ", ")
	end,
})

server:Register("tp", {
	Description = "Teleport to a player",
	Args = { { "Target", "Player", "Player to teleport to" } },
	Run = function(context, targetName)
		if not targetName then return "Usage: tp <player>" end
		local target = game:GetService("Players"):FindFirstChild(targetName)
		if not target or not target.Character then
			return "Player not found or has no character: " .. targetName
		end
		local executor = context.Executor
		if executor.Character and executor.Character:FindFirstChild("HumanoidRootPart") then
			executor.Character.HumanoidRootPart.CFrame = target.Character.HumanoidRootPart.CFrame
			return "Teleported to " .. target.Name
		end
		return "Your character is not loaded."
	end,
})

server:Register("kick", {
	Description = "Kick a player from the server",
	Args = { { "Target", "Player", "Player to kick" }, { "Reason", "String", "Kick reason" } },
	Run = function(context, targetName, ...)
		if not targetName then return "Usage: kick <player> [reason]" end
		local target = game:GetService("Players"):FindFirstChild(targetName)
		if not target then return "Player not found: " .. targetName end
		local reason = table.concat({ ... }, " ")
		if #reason == 0 then reason = "Kicked by " .. context.Executor.Name end
		target:Kick(reason)
		return "Kicked " .. target.Name
	end,
})

server:Register("kill", {
	Description = "Kill a player's character",
	Args = { { "Target", "Player", "Player to kill" } },
	Run = function(context, targetName)
		if not targetName then return "Usage: kill <player>" end
		local target = game:GetService("Players"):FindFirstChild(targetName)
		if not target then return "Player not found: " .. targetName end
		local humanoid = target.Character and target.Character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.Health = 0
			return "Killed " .. target.Name
		end
		return target.Name .. " has no character."
	end,
})

server:Register("announce", {
	Description = "Broadcast a message to all players",
	Run = function(context, ...)
		local msg = table.concat({ ... }, " ")
		if #msg == 0 then return "Usage: announce <message>" end
		-- In production, send via a RemoteEvent to client UI
		return "[Server] " .. msg
	end,
})

server:Register("speed", {
	Description = "Set walk speed",
	Args = { { "Speed", "Number", "Walk speed value" } },
	Run = function(context, speedStr)
		local speed = tonumber(speedStr)
		if not speed then return "Usage: speed <number>" end
		local humanoid = context.Executor.Character and context.Executor.Character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.WalkSpeed = speed
			return "Walk speed set to " .. speed
		end
		return "No character loaded."
	end,
})

server:Register("jump", {
	Description = "Set jump power",
	Args = { { "Power", "Number", "Jump power value" } },
	Run = function(context, powerStr)
		local power = tonumber(powerStr)
		if not power then return "Usage: jump <number>" end
		local humanoid = context.Executor.Character and context.Executor.Character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.JumpPower = power
			humanoid.UseJumpPower = true
			return "Jump power set to " .. power
		end
		return "No character loaded."
	end,
})

-- ── Start listening ────────────────────────────────────────────────────────

server:Start()
print("[CmdrServer] Ready — " .. tostring(#server._commands) .. " commands loaded.")
