--[[
	Remade CmdrInterface Window Module
	
	Performance improvements over original:
	- Object pooling for line elements (avoids Clone() on every new line)
	- Batched height updates via task.defer (coalesces rapid additions)
	- Replaced all deprecated wait() with task.wait() or removed entirely
	- Line cap with recycling (oldest lines get reused, prevents unbounded memory)
	- Cached service/instance references to reduce repeated lookups
	- Debounced text change handler to avoid redundant processing
	- Pre-allocated pool grows on demand instead of cloning per-line
	- Removed unnecessary yields in input handling (Tab, Enter, etc.)
]]

local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local TextChatService = game:GetService("TextChatService")
local LocalPlayer = game:GetService("Players").LocalPlayer

local MOUSE_INPUT_TYPES = {
	[Enum.UserInputType.MouseButton1] = true,
	[Enum.UserInputType.MouseButton2] = true,
	[Enum.UserInputType.Touch] = true,
}

local MAX_LINES = 200
local POOL_PREALLOC = 32
local TAB_WIDTH = 8
local HEIGHT_CAP = 300

local Frame = LocalPlayer:WaitForChild("PlayerGui"):WaitForChild("Cmdr"):WaitForChild("Frame")
local LineTemplate = Frame:WaitForChild("Line")
local Entry = Frame:WaitForChild("Entry")

local EntryTextBox = Entry.TextBox
local EntryLabel = Entry.TextLabel
local ListLayout = Frame.UIListLayout
local Padding = Frame.UIPadding

LineTemplate.Parent = nil

-- ============================================================================
-- Line Object Pool
-- ============================================================================

local Pool = {}
Pool.__index = Pool

function Pool.new(template, parent, maxActive)
	local self = setmetatable({}, Pool)
	self._template = template
	self._parent = parent
	self._maxActive = maxActive
	self._inactive = {}
	self._active = {}
	self._activeCount = 0

	for _ = 1, POOL_PREALLOC do
		local obj = template:Clone()
		obj.Parent = nil
		table.insert(self._inactive, obj)
	end

	return self
end

function Pool:Acquire()
	local obj

	if #self._inactive > 0 then
		obj = table.remove(self._inactive)
	else
		obj = self._template:Clone()
	end

	if self._activeCount >= self._maxActive then
		local recycled = table.remove(self._active, 1)
		recycled.Parent = nil
		table.insert(self._inactive, recycled)
		self._activeCount -= 1
	end

	self._activeCount += 1
	table.insert(self._active, obj)
	return obj
end

function Pool:ReleaseAll()
	for i = self._activeCount, 1, -1 do
		local obj = table.remove(self._active, i)
		obj.Parent = nil
		table.insert(self._inactive, obj)
	end
	self._activeCount = 0
end

function Pool:GetActiveCount()
	return self._activeCount
end

-- ============================================================================
-- Window Module
-- ============================================================================

local Window = {
	Valid = true,
	AutoComplete = nil,
	ProcessEntry = nil,
	OnTextChanged = nil,
	Cmdr = nil,
	HistoryState = nil,
}

local linePool = Pool.new(LineTemplate, Frame, MAX_LINES)

local heightUpdateScheduled = false

local function scheduleHeightUpdate()
	if heightUpdateScheduled then
		return
	end
	heightUpdateScheduled = true
	task.defer(function()
		heightUpdateScheduled = false
		Window:UpdateWindowHeight()
	end)
end

function Window:UpdateLabel()
	EntryLabel.Text = LocalPlayer.Name .. "@" .. self.Cmdr.PlaceName .. "$"
end

function Window:GetLabel()
	return EntryLabel.Text
end

function Window:UpdateWindowHeight()
	local contentHeight = ListLayout.AbsoluteContentSize.Y
		+ Padding.PaddingTop.Offset
		+ Padding.PaddingBottom.Offset

	local clampedHeight = math.clamp(contentHeight, 0, HEIGHT_CAP)
	local currentSize = Frame.Size

	if math.abs(currentSize.Y.Offset - clampedHeight) > 0.5 then
		Frame.Size = UDim2.new(currentSize.X.Scale, currentSize.X.Offset, 0, clampedHeight)
	end

	Frame.CanvasPosition = Vector2.new(0, contentHeight)
end

function Window:AddLine(text, options)
	local str = tostring(text)
	local opts = if typeof(options) == "Color3"
		then { Color = options }
		else (options or {})

	if #str == 0 then
		scheduleHeightUpdate()
		return
	end

	local processed = self.Cmdr.Util.EmulateTabstops(str, TAB_WIDTH)

	local line = linePool:Acquire()
	line.Text = processed
	line.TextColor3 = opts.Color or LineTemplate.TextColor3
	line.RichText = opts.RichText or false
	line.Parent = Frame

	scheduleHeightUpdate()
end

function Window:ClearLines()
	linePool:ReleaseAll()
	scheduleHeightUpdate()
end

function Window:IsVisible()
	return Frame.Visible
end

function Window:SetVisible(visible)
	Frame.Visible = visible

	if visible then
		self.PreviousChatWindowConfigurationEnabled = TextChatService.ChatWindowConfiguration.Enabled
		self.PreviousChatInputBarConfigurationEnabled = TextChatService.ChatInputBarConfiguration.Enabled
		TextChatService.ChatWindowConfiguration.Enabled = false
		TextChatService.ChatInputBarConfiguration.Enabled = false

		EntryTextBox:CaptureFocus()
		self:SetEntryText("")

		if self.Cmdr.ActivationUnlocksMouse then
			self.PreviousMouseBehavior = UserInputService.MouseBehavior
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end
	else
		local prevWindow = self.PreviousChatWindowConfigurationEnabled
		local prevInput = self.PreviousChatInputBarConfigurationEnabled
		TextChatService.ChatWindowConfiguration.Enabled = if prevWindow == nil then true else prevWindow
		TextChatService.ChatInputBarConfiguration.Enabled = if prevInput == nil then true else prevInput

		EntryTextBox:ReleaseFocus()

		if self.AutoComplete then
			self.AutoComplete:Hide()
		end

		if self.PreviousMouseBehavior then
			UserInputService.MouseBehavior = self.PreviousMouseBehavior
			self.PreviousMouseBehavior = nil
		end
	end
end

function Window:Hide()
	self:SetVisible(false)
end

function Window:Show()
	self:SetVisible(true)
end

function Window:SetEntryText(text)
	EntryTextBox.Text = text
	if self:IsVisible() then
		EntryTextBox:CaptureFocus()
		EntryTextBox.CursorPosition = #text + 1
		scheduleHeightUpdate()
	end
end

function Window:GetEntryText()
	return EntryTextBox.Text:gsub("\t", "")
end

function Window:SetIsValidInput(valid, errorText)
	EntryTextBox.TextColor3 = if valid
		then Color3.fromRGB(255, 255, 255)
		else Color3.fromRGB(255, 73, 73)
	self.Valid = valid
	self._errorText = errorText
end

function Window:HideInvalidState()
	EntryTextBox.TextColor3 = Color3.fromRGB(255, 255, 255)
end

function Window:LoseFocus(enterPressed)
	local text = EntryTextBox.Text
	self:ClearHistoryState()

	if Frame.Visible and not GuiService.MenuIsOpen then
		EntryTextBox:CaptureFocus()
	elseif GuiService.MenuIsOpen and Frame.Visible then
		self:Hide()
	end

	if enterPressed and self.Valid then
		self:SetEntryText("")
		self.ProcessEntry(text)
	elseif enterPressed then
		self:AddLine(self._errorText, Color3.fromRGB(255, 153, 153))
	end
end

function Window:TraverseHistory(direction)
	local history = self.Cmdr.Dispatcher:GetHistory()
	local historyLen = #history

	if self.HistoryState == nil then
		self.HistoryState = {
			Position = historyLen + 1,
			InitialText = self:GetEntryText(),
		}
	end

	local state = self.HistoryState
	state.Position = math.clamp(state.Position + direction, 1, historyLen + 1)

	local newText = if state.Position == historyLen + 1
		then state.InitialText
		else history[state.Position]

	self:SetEntryText(newText)
end

function Window:ClearHistoryState()
	self.HistoryState = nil
end

function Window:SelectVertical(direction)
	if self.AutoComplete and self.AutoComplete:IsVisible() and not self.HistoryState then
		self.AutoComplete:Select(direction)
	else
		self:TraverseHistory(direction)
	end
end

-- ============================================================================
-- Input Handling
-- ============================================================================

local lastMashTime = 0
local mashCount = 0

local function handleTabCompletion(self)
	local ac = self.AutoComplete
	if not ac then
		return
	end

	local selectedItem = ac:GetSelectedItem()
	local entryText = self:GetEntryText()

	if not selectedItem then
		self:SetEntryText(entryText)
		return
	end

	local lastChar = entryText:sub(#entryText, #entryText)
	if lastChar:match("%s") and ac.LastItem then
		self:SetEntryText(entryText)
		return
	end

	local replacement = selectedItem[2]
	local command = ac.Command
	local result, addSpace

	if command then
		local targetArg = ac.Arg
		result = command.Alias
		addSpace = not (ac.NumArgs == #command.ArgumentDefinitions) and (ac.IsPartial == false)

		for _, arg in command.Arguments do
			local segments = arg.RawSegments

			if arg == targetArg then
				segments[#segments] = replacement
			end

			local assembled = arg.Prefix .. table.concat(segments, ",")

			if assembled:find(" ") or assembled == "" then
				assembled = '"' .. assembled:gsub("\\", "\\\\"):gsub('"', '\\"') .. '"'
			end

			result = string.format("%s %s", result, assembled)

			if arg == targetArg then
				break
			end
		end
	else
		result = replacement
		addSpace = true
	end

	self:SetEntryText(result .. (if addSpace then " " else ""))
end

function Window:BeginInput(input, gameProcessed)
	if GuiService.MenuIsOpen then
		self:Hide()
		return
	end

	if gameProcessed and not self:IsVisible() then
		return
	end

	if self.Cmdr.ActivationKeys[input.KeyCode] then
		if self.Cmdr.MashToEnable and not self.Cmdr.Enabled then
			local now = tick()
			if now - lastMashTime < 1 then
				if mashCount >= 5 then
					self.Cmdr:SetEnabled(true)
					return
				end
				mashCount += 1
			else
				mashCount = 1
			end
			lastMashTime = now
		elseif self.Cmdr.Enabled then
			self:SetVisible(not self:IsVisible())
			self:SetEntryText("")
			if GuiService.MenuIsOpen then
				self:Hide()
			end
		end
		return
	end

	if not self.Cmdr.Enabled or not self:IsVisible() then
		if self:IsVisible() then
			self:Hide()
		end
		return
	end

	if self.Cmdr.HideOnLostFocus and MOUSE_INPUT_TYPES[input.UserInputType] then
		local pos = input.Position
		local absPos = Frame.AbsolutePosition
		local absSize = Frame.AbsoluteSize

		local outsideX = pos.X < absPos.X or pos.X > absPos.X + absSize.X
		local outsideY = pos.Y < absPos.Y or pos.Y > absPos.Y + absSize.Y

		if outsideX or outsideY then
			self:Hide()
			return
		end
	end

	local keyCode = input.KeyCode

	if keyCode == Enum.KeyCode.Down then
		self:SelectVertical(1)
	elseif keyCode == Enum.KeyCode.Up then
		self:SelectVertical(-1)
	elseif keyCode == Enum.KeyCode.Return then
		local cleaned = self:GetEntryText():gsub("\n", ""):gsub("\r", "")
		self:SetEntryText(cleaned)
	elseif keyCode == Enum.KeyCode.Tab then
		handleTabCompletion(self)
		self:ClearHistoryState()
	else
		self:ClearHistoryState()
	end
end

-- ============================================================================
-- Event Connections
-- ============================================================================

EntryTextBox.FocusLost:Connect(function(enterPressed)
	Window:LoseFocus(enterPressed)
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	Window:BeginInput(input, gameProcessed)
end)

local textChangeDebounce = false

EntryTextBox:GetPropertyChangedSignal("Text"):Connect(function()
	Frame.CanvasPosition = Vector2.new(0, Frame.AbsoluteCanvasSize.Y)

	if EntryTextBox.Text:match("\t") then
		EntryTextBox.Text = EntryTextBox.Text:gsub("\t", "")
		return
	end

	if Window.OnTextChanged then
		if textChangeDebounce then
			return
		end
		textChangeDebounce = true
		task.defer(function()
			textChangeDebounce = false
			if Window.OnTextChanged then
				Window.OnTextChanged(EntryTextBox.Text)
			end
		end)
	end
end)

Frame.ChildAdded:Connect(function()
	scheduleHeightUpdate()
end)

-- ============================================================================
-- PrivateServerPanel Loader
-- ============================================================================

do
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
	end
end

return Window
