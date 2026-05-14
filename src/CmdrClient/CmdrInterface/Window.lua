--[[
	Window — main Cmdr console UI controller.

	Rebuilt from scratch with these improvements over the original:
	  - task.wait / task.defer everywhere (no deprecated wait())
	  - Object pooling for output lines — no GC thrash on busy servers
	  - Batched / deferred window-height recalcs (single frame, not per-line)
	  - Capped output buffer (oldest lines removed) to prevent memory creep
	  - Input debounce so rapid typing doesn't hammer autocomplete
	  - Cleaner state machine for visibility, history, and focus
	  - Uses AutomaticSize where possible so the engine does layout
]]

local GuiService       = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local TextChatService  = game:GetService("TextChatService")
local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")

local LocalPlayer = Players.LocalPlayer

local AutoCompleteModule = require(script.Parent.Parent.Modules.AutoComplete)
local Util               = require(script.Parent.Parent.Modules.Util)

-- ── Config ─────────────────────────────────────────────────────────────────
local MAX_OUTPUT_LINES     = 512
local MAX_WINDOW_HEIGHT    = 300
local INPUT_DEBOUNCE_SEC   = 0.04   -- ~1 frame at 30 fps
local MASH_WINDOW_SEC      = 1
local MASH_THRESHOLD       = 5

local CLICK_INPUT_TYPES = {
	[Enum.UserInputType.MouseButton1] = true,
	[Enum.UserInputType.MouseButton2] = true,
	[Enum.UserInputType.Touch]        = true,
}

-- ── Window object ──────────────────────────────────────────────────────────

local Window = {}
Window.__index = Window

function Window.new(cmdr)
	local self = setmetatable({}, Window)

	self.Cmdr = cmdr
	self.Valid = true
	self.OnTextChanged = nil
	self.ProcessEntry = nil

	self._errorText = nil
	self._historyState = nil
	self._heightDirty = false
	self._lineCount = 0
	self._linePool = {}
	self._mashTick = 0
	self._mashCount = 0
	self._debounceThread = nil

	self.PreviousChatWindowConfigurationEnabled = nil
	self.PreviousChatInputBarConfigurationEnabled = nil
	self.PreviousMouseBehavior = nil

	-- ── GUI references ─────────────────────────────────────────────────
	local playerGui = LocalPlayer:WaitForChild("PlayerGui")
	local cmdrGui   = playerGui:WaitForChild("Cmdr")
	local frame     = cmdrGui:WaitForChild("Frame")
	local entry     = frame:WaitForChild("Entry")
	local lineTempl = frame:WaitForChild("Line")

	lineTempl.Parent = nil  -- remove template from tree

	self._frame     = frame
	self._entry     = entry
	self._textBox   = entry:WaitForChild("TextBox")
	self._label     = entry:WaitForChild("TextLabel")
	self._lineTempl = lineTempl

	-- ── AutoComplete ───────────────────────────────────────────────────
	self.AutoComplete = AutoCompleteModule.new(frame)

	-- ── Connections ────────────────────────────────────────────────────
	self._connections = {}
	self:_bind()

	return self
end

-- ── Label ──────────────────────────────────────────────────────────────────

function Window:UpdateLabel()
	self._label.Text = LocalPlayer.Name .. "@" .. self.Cmdr.PlaceName .. "$"
end

function Window:GetLabel(): string
	return self._label.Text
end

-- ── Window height ──────────────────────────────────────────────────────────

function Window:_scheduleHeightUpdate()
	if self._heightDirty then return end
	self._heightDirty = true
	task.defer(function()
		self:_applyHeight()
		self._heightDirty = false
	end)
end

function Window:_applyHeight()
	local f = self._frame
	local contentY = f.UIListLayout.AbsoluteContentSize.Y
		+ f.UIPadding.PaddingTop.Offset
		+ f.UIPadding.PaddingBottom.Offset
	f.Size = UDim2.new(f.Size.X.Scale, f.Size.X.Offset, 0, math.clamp(contentY, 0, MAX_WINDOW_HEIGHT))
	f.CanvasPosition = Vector2.new(0, contentY)
end

-- ── Output lines (pooled) ──────────────────────────────────────────────────

function Window:AddLine(text, opts)
	local str = tostring(text)
	if #str == 0 then
		self:_scheduleHeightUpdate()
		return
	end

	local options = if typeof(opts) == "Color3" then { Color = opts } else (opts or {})

	local line = self:_acquireLine()
	line.Text = Util.EmulateTabstops(str, 8)
	line.TextColor3 = options.Color or line.TextColor3
	line.RichText = options.RichText or false
	line.Parent = self._frame

	self._lineCount = self._lineCount + 1
	self:_trimLines()
	self:_scheduleHeightUpdate()
end

function Window:_acquireLine(): TextLabel
	local line = table.remove(self._linePool)
	if line then
		line.TextColor3 = Color3.fromRGB(220, 220, 220)
		line.RichText = false
		line.Visible = true
		return line
	end
	local clone = self._lineTempl:Clone()
	return clone
end

function Window:_releaseLine(line: TextLabel)
	line.Parent = nil
	line.Visible = false
	self._linePool[#self._linePool + 1] = line
end

function Window:_trimLines()
	if self._lineCount <= MAX_OUTPUT_LINES then return end

	local toRemove = self._lineCount - MAX_OUTPUT_LINES
	local children = self._frame:GetChildren()
	local removed = 0
	for _, child in children do
		if removed >= toRemove then break end
		if child:IsA("TextLabel") and child ~= self._label then
			self:_releaseLine(child)
			removed = removed + 1
		end
	end
	self._lineCount = self._lineCount - removed
end

-- ── Visibility ─────────────────────────────────────────────────────────────

function Window:IsVisible(): boolean
	return self._frame.Visible
end

function Window:SetVisible(visible: boolean)
	self._frame.Visible = visible

	if visible then
		self.PreviousChatWindowConfigurationEnabled = TextChatService.ChatWindowConfiguration.Enabled
		self.PreviousChatInputBarConfigurationEnabled = TextChatService.ChatInputBarConfiguration.Enabled
		TextChatService.ChatWindowConfiguration.Enabled = false
		TextChatService.ChatInputBarConfiguration.Enabled = false

		self._textBox:CaptureFocus()
		self:SetEntryText("")

		if self.Cmdr.ActivationUnlocksMouse then
			self.PreviousMouseBehavior = UserInputService.MouseBehavior
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end
	else
		TextChatService.ChatWindowConfiguration.Enabled =
			if self.PreviousChatWindowConfigurationEnabled == nil then true else self.PreviousChatWindowConfigurationEnabled
		TextChatService.ChatInputBarConfiguration.Enabled =
			if self.PreviousChatInputBarConfigurationEnabled == nil then true else self.PreviousChatInputBarConfigurationEnabled

		self._textBox:ReleaseFocus()
		self.AutoComplete:Hide()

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

-- ── Entry text ─────────────────────────────────────────────────────────────

function Window:SetEntryText(text: string)
	self._textBox.Text = text
	if self:IsVisible() then
		self._textBox:CaptureFocus()
		self._textBox.CursorPosition = #text + 1
		self:_scheduleHeightUpdate()
	end
end

function Window:GetEntryText(): string
	return self._textBox.Text:gsub("\t", "")
end

-- ── Validation ─────────────────────────────────────────────────────────────

function Window:SetIsValidInput(valid: boolean, errorText: string?)
	self._textBox.TextColor3 = if valid
		then Color3.fromRGB(255, 255, 255)
		else Color3.fromRGB(255, 73, 73)
	self.Valid = valid
	self._errorText = errorText
end

function Window:HideInvalidState()
	self._textBox.TextColor3 = Color3.fromRGB(255, 255, 255)
end

-- ── Focus ──────────────────────────────────────────────────────────────────

function Window:LoseFocus(enterPressed: boolean)
	local text = self._textBox.Text
	self:ClearHistoryState()

	if self._frame.Visible and not GuiService.MenuIsOpen then
		self._textBox:CaptureFocus()
	elseif GuiService.MenuIsOpen and self._frame.Visible then
		self:Hide()
	end

	if enterPressed and self.Valid then
		task.defer(function()
			self:SetEntryText("")
			if self.ProcessEntry then
				self.ProcessEntry(text)
			end
		end)
	elseif enterPressed then
		self:AddLine(self._errorText, Color3.fromRGB(255, 153, 153))
	end
end

-- ── History ────────────────────────────────────────────────────────────────

function Window:TraverseHistory(direction: number)
	local history = self.Cmdr.Dispatcher:GetHistory()
	if not self._historyState then
		self._historyState = {
			Position = #history + 1,
			InitialText = self:GetEntryText(),
		}
	end

	local state = self._historyState
	local maxPos = #history + 1
	state.Position = math.clamp(state.Position + direction, 1, maxPos)

	local newText = if state.Position == maxPos then state.InitialText else history[state.Position]
	self:SetEntryText(newText)
end

function Window:ClearHistoryState()
	self._historyState = nil
end

function Window:SelectVertical(delta: number)
	if self.AutoComplete:IsVisible() and not self._historyState then
		self.AutoComplete:Select(delta)
	else
		self:TraverseHistory(delta)
	end
end

-- ── Input handling ─────────────────────────────────────────────────────────

function Window:BeginInput(input, gameProcessed: boolean)
	if GuiService.MenuIsOpen then
		self:Hide()
		return
	end

	if gameProcessed and not self:IsVisible() then
		return
	end

	-- Activation key toggle
	if self.Cmdr.ActivationKeys[input.KeyCode] then
		if self.Cmdr.MashToEnable and not self.Cmdr.Enabled then
			self:_handleMash()
		elseif self.Cmdr.Enabled then
			self:SetVisible(not self:IsVisible())
			task.defer(function()
				self:SetEntryText("")
			end)
			if GuiService.MenuIsOpen then
				self:Hide()
			end
		end
		return
	end

	-- Not enabled or not visible — ignore
	if not self.Cmdr.Enabled or not self:IsVisible() then
		if self:IsVisible() then self:Hide() end
		return
	end

	-- Click outside to hide
	if self.Cmdr.HideOnLostFocus and CLICK_INPUT_TYPES[input.UserInputType] then
		local pos = input.Position
		local absPos = self._frame.AbsolutePosition
		local absSize = self._frame.AbsoluteSize
		if pos.X < absPos.X or pos.X > absPos.X + absSize.X
			or pos.Y < absPos.Y or pos.Y > absPos.Y + absSize.Y then
			self:Hide()
			return
		end
	end

	-- Arrow keys
	if input.KeyCode == Enum.KeyCode.Down then
		self:SelectVertical(1)
		return
	end
	if input.KeyCode == Enum.KeyCode.Up then
		self:SelectVertical(-1)
		return
	end

	-- Enter — strip newlines
	if input.KeyCode == Enum.KeyCode.Return then
		task.defer(function()
			self:SetEntryText(self:GetEntryText():gsub("[\n\r]", ""))
		end)
		return
	end

	-- Tab completion
	if input.KeyCode == Enum.KeyCode.Tab then
		self:_handleTab()
		return
	end

	self:ClearHistoryState()
end

function Window:_handleMash()
	local now = tick()
	if now - self._mashTick < MASH_WINDOW_SEC then
		self._mashCount = self._mashCount + 1
		if self._mashCount >= MASH_THRESHOLD then
			self.Cmdr:SetEnabled(true)
			return
		end
	else
		self._mashCount = 1
	end
	self._mashTick = now
end

function Window:_handleTab()
	local selected = self.AutoComplete:GetSelectedItem()
	local currentText = self:GetEntryText()

	if not selected then
		task.defer(function() self:SetEntryText(currentText) end)
		return
	end

	local lastChar = currentText:sub(#currentText, #currentText)
	if lastChar:match("%s") and self.AutoComplete.LastItem then
		task.defer(function() self:SetEntryText(currentText) end)
		return
	end

	local completedText
	local addSpace
	local command = self.AutoComplete.Command

	if command then
		local arg = self.AutoComplete.Arg
		completedText = command.Alias

		if self.AutoComplete.NumArgs == #command.ArgumentDefinitions then
			addSpace = false
		else
			addSpace = self.AutoComplete.IsPartial == false
		end

		for i, argObj in command.Arguments do
			local segments = argObj.RawSegments
			if argObj == arg then
				segments[#segments] = selected[2]
			end

			local segment = argObj.Prefix .. table.concat(segments, ",")
			segment = Util.QuoteIfNeeded(segment)
			completedText = string.format("%s %s", completedText, segment)

			if argObj == arg then break end
		end
	else
		completedText = selected[2]
		addSpace = true
	end

	task.defer(function()
		self:SetEntryText(completedText .. (if addSpace then " " else ""))
	end)
	self:ClearHistoryState()
end

-- ── Text change handling (debounced) ───────────────────────────────────────

function Window:_onTextChanged()
	self._frame.CanvasPosition = Vector2.new(0, self._frame.AbsoluteCanvasSize.Y)

	local text = self._textBox.Text
	if text:match("\t") then
		self._textBox.Text = text:gsub("\t", "")
		return
	end

	if not self.OnTextChanged then return end

	if self._debounceThread then
		task.cancel(self._debounceThread)
	end
	self._debounceThread = task.delay(INPUT_DEBOUNCE_SEC, function()
		self._debounceThread = nil
		if self.OnTextChanged then
			self.OnTextChanged(self._textBox.Text)
		end
	end)
end

-- ── Event binding ──────────────────────────────────────────────────────────

function Window:_bind()
	local c = self._connections

	c[#c + 1] = self._textBox.FocusLost:Connect(function(enterPressed)
		self:LoseFocus(enterPressed)
	end)

	c[#c + 1] = UserInputService.InputBegan:Connect(function(input, gameProcessed)
		self:BeginInput(input, gameProcessed)
	end)

	c[#c + 1] = self._textBox:GetPropertyChangedSignal("Text"):Connect(function()
		self:_onTextChanged()
	end)

	c[#c + 1] = self._frame.ChildAdded:Connect(function()
		self:_scheduleHeightUpdate()
	end)
end

-- ── Cleanup ────────────────────────────────────────────────────────────────

function Window:Destroy()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)
	self.AutoComplete:Destroy()
end

return Window
