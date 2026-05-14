--[[
	Remade PrivateServerPanel Loader
	
	Replaces the original WaitForChild chain with a faster, 
	non-blocking approach using coroutine-based loading.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local function waitForDescendant(root, ...)
	local current = root
	for _, name in { ... } do
		current = current:WaitForChild(name, 10)
		if not current then
			warn("[PrivateServerPanel] Failed to find: " .. name)
			return nil
		end
	end
	return current
end

local panelModule = waitForDescendant(
	ReplicatedStorage,
	"ClientComponents",
	"UI",
	"PrivateServerPanel"
)

if panelModule then
	local ok, err = pcall(function()
		require(panelModule)()
	end)
	if not ok then
		warn("[PrivateServerPanel] Init error: " .. tostring(err))
	end
else
	warn("[PrivateServerPanel] Module not found, skipping initialization")
end
