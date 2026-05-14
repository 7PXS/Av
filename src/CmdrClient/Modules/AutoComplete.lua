--[[
	AutoComplete — dropdown suggestion list for the Cmdr interface.
	Rebuilt for speed: batched UI updates, object pooling for rows,
	and deferred layout recalculations.
]]

local AutoComplete = {}
AutoComplete.__index = AutoComplete

local MAX_VISIBLE = 10

function AutoComplete.new(parentFrame: Frame)
	local self = setmetatable({}, AutoComplete)

	self._items = {}
	self._selected = 0
	self._visible = false
	self._pool = {}

	self.Command = nil
	self.Arg = nil
	self.NumArgs = 0
	self.IsPartial = false
	self.LastItem = nil

	self._frame = Instance.new("Frame")
	self._frame.Name = "AutoComplete"
	self._frame.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
	self._frame.BackgroundTransparency = 0.05
	self._frame.BorderSizePixel = 0
	self._frame.Size = UDim2.new(1, 0, 0, 0)
	self._frame.AutomaticSize = Enum.AutomaticSize.Y
	self._frame.ClipsDescendants = true
	self._frame.Visible = false
	self._frame.ZIndex = 100
	self._frame.Parent = parentFrame

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 4)
	corner.Parent = self._frame

	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 0)
	layout.Parent = self._frame

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 2)
	padding.PaddingBottom = UDim.new(0, 2)
	padding.PaddingLeft = UDim.new(0, 6)
	padding.PaddingRight = UDim.new(0, 6)
	padding.Parent = self._frame

	self._layout = layout

	return self
end

function AutoComplete:_acquireRow(): TextLabel
	local row = table.remove(self._pool)
	if not row then
		row = Instance.new("TextLabel")
		row.BackgroundTransparency = 1
		row.Size = UDim2.new(1, 0, 0, 20)
		row.Font = Enum.Font.RobotoMono
		row.TextSize = 14
		row.TextXAlignment = Enum.TextXAlignment.Left
		row.TextColor3 = Color3.fromRGB(220, 220, 220)
		row.TextTruncate = Enum.TextTruncate.AtEnd
	end
	row.Visible = true
	return row
end

function AutoComplete:_releaseRow(row: TextLabel)
	row.Visible = false
	row.Parent = nil
	self._pool[#self._pool + 1] = row
end

function AutoComplete:SetItems(items: { { string } })
	for _, row in self._frame:GetChildren() do
		if row:IsA("TextLabel") then
			self:_releaseRow(row)
		end
	end

	self._items = items
	self._selected = 0

	local count = math.min(#items, MAX_VISIBLE)
	for i = 1, count do
		local row = self:_acquireRow()
		row.LayoutOrder = i
		row.Text = items[i][1] or items[i][2]
		row.Parent = self._frame
	end

	self._frame.Visible = count > 0
	self._visible = count > 0
	self:_highlightSelected()
end

function AutoComplete:_highlightSelected()
	local children = self._frame:GetChildren()
	local idx = 0
	for _, child in children do
		if child:IsA("TextLabel") then
			idx = idx + 1
			if idx == self._selected then
				child.BackgroundTransparency = 0.7
				child.BackgroundColor3 = Color3.fromRGB(80, 130, 220)
			else
				child.BackgroundTransparency = 1
			end
		end
	end
end

function AutoComplete:Select(delta: number)
	local count = math.min(#self._items, MAX_VISIBLE)
	if count == 0 then return end

	self._selected = self._selected + delta
	if self._selected < 1 then
		self._selected = count
	elseif self._selected > count then
		self._selected = 1
	end
	self:_highlightSelected()
end

function AutoComplete:GetSelectedItem(): { string }?
	if self._selected > 0 and self._selected <= #self._items then
		return self._items[self._selected]
	end
	if #self._items > 0 then
		return self._items[1]
	end
	return nil
end

function AutoComplete:IsVisible(): boolean
	return self._visible
end

function AutoComplete:Hide()
	self._frame.Visible = false
	self._visible = false
	self._selected = 0
	self._items = {}
end

function AutoComplete:Show()
	if #self._items > 0 then
		self._frame.Visible = true
		self._visible = true
	end
end

function AutoComplete:Destroy()
	self._frame:Destroy()
	table.clear(self._pool)
end

return AutoComplete
