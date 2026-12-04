if not game:IsLoaded() then
	game.Loaded:Wait()
end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")
local CoreGui = game:GetService("CoreGui")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local camera = Workspace.CurrentCamera

-- ==========================================
-- 1. CẤU HÌNH MẶC ĐỊNH
-- ==========================================
local aimbotFov = 220 -- Bán kính vòng FOV (px)
local aimDistance = 350 -- Khoảng cách tối đa (m)
local aimTightness = 9 -- Độ chặt aim (1 -> 10, 10 = khóa chặt nhất)
local espLineMode = "Bottom" -- "Top" (trên xuống), "Bottom" (dưới lên), "Center" (giữa tâm)
local aimPartMode = "Head" -- "Head" (đầu) hoặc "Body" (thân)

local isCementEnabled = false
local isAimbotEnabled = false
local isEspBoxEnabled = false
local isTeamCheckEnabled = false
local isWallCheckEnabled = false
local isPrioritizeNearestEnabled = true -- Ưu tiên địch gần nhất thay vì người ở xa trước

local isHoldingFire = false
local isMouse1Holding = false
local trackedFireButton = nil
local detectedFireButtons = {}
local learnedFireButtons = {}
local currentAimTargetPart = nil
local lockedTargetModel = nil
local lockedTargetDist = math.huge
local hookedFireButtons = {}
local hookedScreenButtons = {}
local consoleLines = {}
local lastAimDebugTick = 0
local lastButtonLogName = nil
local lastButtonLogTick = 0

local savedProps = {}
local espBoxes = {}

-- ==========================================
-- 2. GUI, VÒNG FOV & BẢNG CONSOLE
-- ==========================================
local guiParent = (gethui and gethui()) or CoreGui or playerGui

if guiParent:FindFirstChild("MobileFpsEspGui") then
	guiParent.MobileFpsEspGui:Destroy()
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "MobileFpsEspGui"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.DisplayOrder = 999
screenGui.Parent = guiParent

local consoleFrame
local consoleLogLabel

local function pushConsole(msg)
	local stamp = os.date("%H:%M:%S")
	table.insert(consoleLines, 1, string.format("[%s] %s", stamp, tostring(msg)))
	while #consoleLines > 16 do
		table.remove(consoleLines)
	end
	if consoleLogLabel then
		consoleLogLabel.Text = (#consoleLines > 0) and table.concat(consoleLines, "\n") or "Chưa có log..."
	end
end

local function logScreenButtonPress(btn, actionType)
	if not btn or not btn:IsA("GuiButton") then return end
	local btnLabel = (btn:IsA("TextButton") and btn.Text ~= "" and btn.Text) or btn.Name
	local now = tick()
	if btnLabel == lastButtonLogName and (now - lastButtonLogTick) < 0.15 then
		return
	end
	lastButtonLogName = btnLabel
	lastButtonLogTick = now
	local zone = btn:IsDescendantOf(screenGui) and "GUI" or "Game"
	pushConsole(string.format("[%s][%s] %s (%s)", zone, tostring(actionType), tostring(btnLabel), btn.Name))
end

-- Vòng tròn FOV căn giữa màn hình
local fovCircle = Instance.new("Frame")
fovCircle.Name = "FovCircle"
fovCircle.Size = UDim2.fromOffset(aimbotFov * 2, aimbotFov * 2)
fovCircle.AnchorPoint = Vector2.new(0.5, 0.5)
fovCircle.BackgroundTransparency = 1
fovCircle.Visible = false
fovCircle.Parent = screenGui

Instance.new("UICorner", fovCircle).CornerRadius = UDim.new(1, 0)
local fovStroke = Instance.new("UIStroke", fovCircle)
fovStroke.Color = Color3.fromRGB(0, 255, 170)
fovStroke.Thickness = 1.6
fovStroke.Transparency = 0.25

-- Nút Ẩn / Hiện Menu
local miniToggleBtn = Instance.new("TextButton")
miniToggleBtn.Name = "MiniToggleBtn"
miniToggleBtn.Size = UDim2.new(0, 92, 0, 32)
miniToggleBtn.Position = UDim2.new(0, 12, 0.17, 0)
miniToggleBtn.BackgroundColor3 = Color3.fromRGB(32, 32, 42)
miniToggleBtn.Text = "Ẩn Menu"
miniToggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
miniToggleBtn.Font = Enum.Font.GothamBold
miniToggleBtn.TextSize = 12
miniToggleBtn.Active = true
miniToggleBtn.Draggable = true
miniToggleBtn.Parent = screenGui
Instance.new("UICorner", miniToggleBtn).CornerRadius = UDim.new(0, 8)
Instance.new("UIStroke", miniToggleBtn).Color = Color3.fromRGB(90, 90, 120)

-- Khung điều khiển chính
local mainFrame = Instance.new("Frame")
mainFrame.Name = "MainFrame"
mainFrame.Size = UDim2.new(0, 224, 0, 488)
mainFrame.Position = UDim2.new(0, 12, 0.15, 0)
mainFrame.BackgroundColor3 = Color3.fromRGB(20, 20, 26)
mainFrame.BorderSizePixel = 0
mainFrame.Active = true
mainFrame.Draggable = true
mainFrame.Parent = screenGui
Instance.new("UICorner", mainFrame).CornerRadius = UDim.new(0, 10)
Instance.new("UIStroke", mainFrame).Color = Color3.fromRGB(65, 65, 85)

-- Khung Console ngay trong GUI
consoleFrame = Instance.new("Frame")
consoleFrame.Name = "ConsoleFrame"
consoleFrame.Size = UDim2.new(0, 285, 0, 195)
consoleFrame.Position = UDim2.new(0.5, -142, 0.08, 0)
consoleFrame.BackgroundColor3 = Color3.fromRGB(14, 14, 20)
consoleFrame.BorderSizePixel = 0
consoleFrame.Active = true
consoleFrame.Draggable = true
consoleFrame.Visible = false
consoleFrame.Parent = screenGui
Instance.new("UICorner", consoleFrame).CornerRadius = UDim.new(0, 8)
Instance.new("UIStroke", consoleFrame).Color = Color3.fromRGB(70, 130, 255)

local consoleTitle = Instance.new("TextLabel")
consoleTitle.Size = UDim2.new(1, -125, 0, 24)
consoleTitle.Position = UDim2.new(0, 8, 0, 2)
consoleTitle.BackgroundTransparency = 1
consoleTitle.Text = "GUI CONSOLE (LOG NÚT)"
consoleTitle.TextColor3 = Color3.fromRGB(120, 200, 255)
consoleTitle.Font = Enum.Font.GothamBold
consoleTitle.TextSize = 11
consoleTitle.TextXAlignment = Enum.TextXAlignment.Left
consoleTitle.Parent = consoleFrame

local clearConsoleBtn = Instance.new("TextButton")
clearConsoleBtn.Size = UDim2.new(0, 52, 0, 20)
clearConsoleBtn.Position = UDim2.new(1, -114, 0, 4)
clearConsoleBtn.BackgroundColor3 = Color3.fromRGB(55, 55, 70)
clearConsoleBtn.Text = "Xóa"
clearConsoleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
clearConsoleBtn.Font = Enum.Font.GothamBold
clearConsoleBtn.TextSize = 10
clearConsoleBtn.Parent = consoleFrame
Instance.new("UICorner", clearConsoleBtn).CornerRadius = UDim.new(0, 5)

local closeConsoleBtn = Instance.new("TextButton")
closeConsoleBtn.Size = UDim2.new(0, 52, 0, 20)
closeConsoleBtn.Position = UDim2.new(1, -58, 0, 4)
closeConsoleBtn.BackgroundColor3 = Color3.fromRGB(185, 55, 55)
closeConsoleBtn.Text = "Đóng"
closeConsoleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
closeConsoleBtn.Font = Enum.Font.GothamBold
closeConsoleBtn.TextSize = 10
closeConsoleBtn.Parent = consoleFrame
Instance.new("UICorner", closeConsoleBtn).CornerRadius = UDim.new(0, 5)

consoleLogLabel = Instance.new("TextLabel")
consoleLogLabel.Size = UDim2.new(1, -16, 1, -32)
consoleLogLabel.Position = UDim2.new(0, 8, 0, 26)
consoleLogLabel.BackgroundTransparency = 1
consoleLogLabel.Text = "Chưa có log..."
consoleLogLabel.TextColor3 = Color3.fromRGB(220, 230, 240)
consoleLogLabel.Font = Enum.Font.Code
consoleLogLabel.TextSize = 9
consoleLogLabel.TextWrapped = true
consoleLogLabel.TextXAlignment = Enum.TextXAlignment.Left
consoleLogLabel.TextYAlignment = Enum.TextYAlignment.Top
consoleLogLabel.Parent = consoleFrame

local function refreshConsoleText()
	consoleLogLabel.Text = (#consoleLines > 0) and table.concat(consoleLines, "\n") or "Chưa có log..."
end

clearConsoleBtn.MouseButton1Click:Connect(function()
	table.clear(consoleLines)
	refreshConsoleText()
end)

closeConsoleBtn.MouseButton1Click:Connect(function()
	consoleFrame.Visible = false
end)

local function setMenuVisible(state)
	mainFrame.Visible = state
	miniToggleBtn.Text = state and "Ẩn Menu" or "Hiện Menu"
end

miniToggleBtn.MouseButton1Click:Connect(function()
	setMenuVisible(not mainFrame.Visible)
end)

-- FPS & Server
local fpsLabel = Instance.new("TextLabel")
fpsLabel.Size = UDim2.new(1, -16, 0, 20)
fpsLabel.Position = UDim2.new(0, 8, 0, 6)
fpsLabel.BackgroundTransparency = 1
fpsLabel.Text = "FPS: -- | Lock: Default"
fpsLabel.TextColor3 = Color3.fromRGB(85, 255, 127)
fpsLabel.Font = Enum.Font.GothamBold
fpsLabel.TextSize = 11
fpsLabel.TextXAlignment = Enum.TextXAlignment.Left
fpsLabel.Parent = mainFrame

local serverLabel = Instance.new("TextLabel")
serverLabel.Size = UDim2.new(1, -16, 0, 18)
serverLabel.Position = UDim2.new(0, 8, 0, 24)
serverLabel.BackgroundTransparency = 1
serverLabel.Text = "Đang quét server..."
serverLabel.TextColor3 = Color3.fromRGB(185, 195, 215)
serverLabel.Font = Enum.Font.Gotham
serverLabel.TextSize = 10
serverLabel.TextXAlignment = Enum.TextXAlignment.Left
serverLabel.Parent = mainFrame

local function makeToggleBtn(yPos, labelText, defaultOn)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -16, 0, 27)
	btn.Position = UDim2.new(0, 8, 0, yPos)
	btn.BackgroundColor3 = defaultOn and Color3.fromRGB(45, 165, 85) or Color3.fromRGB(190, 55, 55)
	btn.Text = labelText .. (defaultOn and ": BẬT" or ": TẮT")
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 11
	btn.Parent = mainFrame
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)
	return btn
end

local cementBtn = makeToggleBtn(44, "Map Si Măng", false)
local aimbotBtn = makeToggleBtn(74, "Aim (Đè Bắn)", false)
local espBoxBtn = makeToggleBtn(104, "ESP Box + Line", false)
local wallCheckBtn = makeToggleBtn(134, "Check Tường", isWallCheckEnabled)

wallCheckBtn.MouseButton1Click:Connect(function()
	isWallCheckEnabled = not isWallCheckEnabled
	wallCheckBtn.Text = isWallCheckEnabled and "Check Tường: BẬT" or "Check Tường: TẮT"
	wallCheckBtn.BackgroundColor3 = isWallCheckEnabled and Color3.fromRGB(45, 165, 85) or Color3.fromRGB(190, 55, 55)
	lockedTargetModel = nil
	lockedTargetDist = math.huge
	pushConsole("Check Tường: " .. (isWallCheckEnabled and "BẬT" or "TẮT"))
end)

-- Hàng chọn Aim Đầu / Thân + Check Team
local aimConfigRow = Instance.new("Frame")
aimConfigRow.Size = UDim2.new(1, -16, 0, 26)
aimConfigRow.Position = UDim2.new(0, 8, 0, 164)
aimConfigRow.BackgroundTransparency = 1
aimConfigRow.Parent = mainFrame

local aimTargetBtn = Instance.new("TextButton")
aimTargetBtn.Size = UDim2.new(0.48, 0, 1, 0)
aimTargetBtn.Position = UDim2.new(0, 0, 0, 0)
aimTargetBtn.BackgroundColor3 = Color3.fromRGB(52, 95, 175)
aimTargetBtn.Text = "Aim: Đầu"
aimTargetBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
aimTargetBtn.Font = Enum.Font.GothamBold
aimTargetBtn.TextSize = 10
aimTargetBtn.Parent = aimConfigRow
Instance.new("UICorner", aimTargetBtn).CornerRadius = UDim.new(0, 5)

local teamCheckBtn = Instance.new("TextButton")
teamCheckBtn.Size = UDim2.new(0.49, 0, 1, 0)
teamCheckBtn.Position = UDim2.new(0.51, 0, 0, 0)
teamCheckBtn.BackgroundColor3 = isTeamCheckEnabled and Color3.fromRGB(45, 165, 85) or Color3.fromRGB(190, 55, 55)
teamCheckBtn.Text = isTeamCheckEnabled and "Check Team: BẬT" or "Check Team: TẮT"
teamCheckBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
teamCheckBtn.Font = Enum.Font.GothamBold
teamCheckBtn.TextSize = 10
teamCheckBtn.Parent = aimConfigRow
Instance.new("UICorner", teamCheckBtn).CornerRadius = UDim.new(0, 5)

aimTargetBtn.MouseButton1Click:Connect(function()
	if aimPartMode == "Head" then
		aimPartMode = "Body"
		aimTargetBtn.Text = "Aim: Thân"
		aimTargetBtn.BackgroundColor3 = Color3.fromRGB(155, 95, 40)
	else
		aimPartMode = "Head"
		aimTargetBtn.Text = "Aim: Đầu"
		aimTargetBtn.BackgroundColor3 = Color3.fromRGB(52, 95, 175)
	end
	pushConsole("Đổi vị trí Aim: " .. (aimPartMode == "Head" and "Đầu" or "Thân"))
end)

teamCheckBtn.MouseButton1Click:Connect(function()
	isTeamCheckEnabled = not isTeamCheckEnabled
	teamCheckBtn.Text = isTeamCheckEnabled and "Check Team: BẬT" or "Check Team: TẮT"
	teamCheckBtn.BackgroundColor3 = isTeamCheckEnabled and Color3.fromRGB(45, 165, 85) or Color3.fromRGB(190, 55, 55)
	lockedTargetModel = nil
	lockedTargetDist = math.huge
	pushConsole("Check Team: " .. (isTeamCheckEnabled and "BẬT" or "TẮT"))
end)

-- Hàng nút chọn Ưu Tiên Gần Nhất / Gần Tâm FOV
local priorityBtn = Instance.new("TextButton")
priorityBtn.Size = UDim2.new(1, -16, 0, 25)
priorityBtn.Position = UDim2.new(0, 8, 0, 194)
priorityBtn.BackgroundColor3 = isPrioritizeNearestEnabled and Color3.fromRGB(45, 150, 120) or Color3.fromRGB(70, 70, 95)
priorityBtn.Text = isPrioritizeNearestEnabled and "Ưu Tiên: Địch Gần Nhất" or "Ưu Tiên: Gần Tâm FOV"
priorityBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
priorityBtn.Font = Enum.Font.GothamBold
priorityBtn.TextSize = 10
priorityBtn.Parent = mainFrame
Instance.new("UICorner", priorityBtn).CornerRadius = UDim.new(0, 5)

priorityBtn.MouseButton1Click:Connect(function()
	isPrioritizeNearestEnabled = not isPrioritizeNearestEnabled
	priorityBtn.Text = isPrioritizeNearestEnabled and "Ưu Tiên: Địch Gần Nhất" or "Ưu Tiên: Gần Tâm FOV"
	priorityBtn.BackgroundColor3 = isPrioritizeNearestEnabled and Color3.fromRGB(45, 150, 120) or Color3.fromRGB(70, 70, 95)
	lockedTargetModel = nil
	lockedTargetDist = math.huge
	pushConsole("Ưu Tiên Aim: " .. (isPrioritizeNearestEnabled and "Địch Gần Nhất" or "Gần Tâm FOV"))
end)

-- Hàng chọn 3 loại ESP Line riêng: Trên xuống / Dưới lên / Giữa tâm
local lineRow = Instance.new("Frame")
lineRow.Size = UDim2.new(1, -16, 0, 26)
lineRow.Position = UDim2.new(0, 8, 0, 223)
lineRow.BackgroundTransparency = 1
lineRow.Parent = mainFrame

local lineModes = {
	{ key = "Top", text = "Trên" },
	{ key = "Bottom", text = "Dưới" },
	{ key = "Center", text = "Tâm" }
}
local lineModeBtns = {}

local function refreshLineModeButtons()
	for _, info in ipairs(lineModes) do
		local btn = lineModeBtns[info.key]
		if btn then
			local active = (espLineMode == info.key)
			btn.BackgroundColor3 = active and Color3.fromRGB(45, 130, 210) or Color3.fromRGB(42, 42, 54)
		end
	end
end

for idx, info in ipairs(lineModes) do
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(0.32, 0, 1, 0)
	btn.Position = UDim2.new((idx - 1) * 0.34, 0, 0, 0)
	btn.Text = "Line " .. info.text
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 10
	btn.Parent = lineRow
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 5)
	lineModeBtns[info.key] = btn

	btn.MouseButton1Click:Connect(function()
		espLineMode = info.key
		refreshLineModeButtons()
		pushConsole("Đổi ESP Line: " .. info.text)
	end)
end

refreshLineModeButtons()

-- Bộ chỉnh FOV, Tầm Aim & Độ Chặt Aim (1 -> 10) trên GUI
local function makeStepperRow(yPos, titleText, initialText, onMinus, onPlus)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, -16, 0, 27)
	row.Position = UDim2.new(0, 8, 0, yPos)
	row.BackgroundColor3 = Color3.fromRGB(30, 30, 38)
	row.BorderSizePixel = 0
	row.Parent = mainFrame
	Instance.new("UICorner", row).CornerRadius = UDim.new(0, 6)

	local minusBtn = Instance.new("TextButton")
	minusBtn.Size = UDim2.new(0, 30, 1, -4)
	minusBtn.Position = UDim2.new(0, 2, 0, 2)
	minusBtn.BackgroundColor3 = Color3.fromRGB(52, 52, 66)
	minusBtn.Text = "-"
	minusBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	minusBtn.Font = Enum.Font.GothamBold
	minusBtn.TextSize = 14
	minusBtn.Parent = row
	Instance.new("UICorner", minusBtn).CornerRadius = UDim.new(0, 5)

	local valLabel = Instance.new("TextLabel")
	valLabel.Size = UDim2.new(1, -68, 1, 0)
	valLabel.Position = UDim2.new(0, 34, 0, 0)
	valLabel.BackgroundTransparency = 1
	valLabel.Text = titleText .. ": " .. initialText
	valLabel.TextColor3 = Color3.fromRGB(240, 245, 255)
	valLabel.Font = Enum.Font.GothamBold
	valLabel.TextSize = 11
	valLabel.Parent = row

	local plusBtn = Instance.new("TextButton")
	plusBtn.Size = UDim2.new(0, 30, 1, -4)
	plusBtn.Position = UDim2.new(1, -32, 0, 2)
	plusBtn.BackgroundColor3 = Color3.fromRGB(52, 52, 66)
	plusBtn.Text = "+"
	plusBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	plusBtn.Font = Enum.Font.GothamBold
	plusBtn.TextSize = 14
	plusBtn.Parent = row
	Instance.new("UICorner", plusBtn).CornerRadius = UDim.new(0, 5)

	minusBtn.MouseButton1Click:Connect(function()
		valLabel.Text = titleText .. ": " .. onMinus()
	end)

	plusBtn.MouseButton1Click:Connect(function()
		valLabel.Text = titleText .. ": " .. onPlus()
	end)
end

local function updateFovCircleSize()
	fovCircle.Size = UDim2.fromOffset(aimbotFov * 2, aimbotFov * 2)
end

makeStepperRow(254, "FOV", tostring(aimbotFov), function()
	aimbotFov = math.max(40, aimbotFov - 20)
	updateFovCircleSize()
	return tostring(aimbotFov)
end, function()
	aimbotFov = math.min(600, aimbotFov + 20)
	updateFovCircleSize()
	return tostring(aimbotFov)
end)

makeStepperRow(285, "Tầm Aim", tostring(aimDistance) .. "m", function()
	aimDistance = math.max(25, aimDistance - 25)
	return tostring(aimDistance) .. "m"
end, function()
	aimDistance = math.min(1000, aimDistance + 25)
	return tostring(aimDistance) .. "m"
end)

makeStepperRow(316, "Độ Chặt Aim", tostring(aimTightness) .. "/10", function()
	aimTightness = math.max(1, aimTightness - 1)
	pushConsole("Độ Chặt Aim: " .. tostring(aimTightness) .. "/10")
	return tostring(aimTightness) .. "/10"
end, function()
	aimTightness = math.min(10, aimTightness + 1)
	pushConsole("Độ Chặt Aim: " .. tostring(aimTightness) .. "/10")
	return tostring(aimTightness) .. "/10"
end)

-- Hàng nút Lock FPS
local fpsRow = Instance.new("Frame")
fpsRow.Size = UDim2.new(1, -16, 0, 28)
fpsRow.Position = UDim2.new(0, 8, 0, 350)
fpsRow.BackgroundTransparency = 1
fpsRow.Parent = mainFrame

local fpsCaps = {30, 60, 120, 999}
local currentCap = "Default"

for i, cap in ipairs(fpsCaps) do
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(0.23, 0, 1, 0)
	btn.Position = UDim2.new((i - 1) * 0.256, 0, 0, 0)
	btn.BackgroundColor3 = Color3.fromRGB(45, 45, 58)
	btn.Text = (cap == 999) and "Max" or tostring(cap)
	btn.TextColor3 = Color3.fromRGB(240, 240, 240)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 11
	btn.Parent = fpsRow
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 5)

	btn.MouseButton1Click:Connect(function()
		if setfpscap then
			setfpscap(cap)
			currentCap = (cap == 999) and "Max" or tostring(cap)
			pushConsole("Lock FPS: " .. currentCap)
		end
	end)
end

-- Ô nhập FPS tùy chỉnh
local customFpsBox = Instance.new("TextBox")
customFpsBox.Size = UDim2.new(1, -16, 0, 26)
customFpsBox.Position = UDim2.new(0, 8, 0, 384)
customFpsBox.BackgroundColor3 = Color3.fromRGB(34, 34, 44)
customFpsBox.PlaceholderText = "Nhập FPS rồi bấm Done/Enter"
customFpsBox.Text = ""
customFpsBox.TextColor3 = Color3.fromRGB(255, 255, 255)
customFpsBox.Font = Enum.Font.Gotham
customFpsBox.TextSize = 11
customFpsBox.ClearTextOnFocus = false
customFpsBox.Parent = mainFrame
Instance.new("UICorner", customFpsBox).CornerRadius = UDim.new(0, 6)

customFpsBox.FocusLost:Connect(function()
	local num = tonumber(customFpsBox.Text)
	if num and num >= 10 and setfpscap then
		setfpscap(num)
		currentCap = tostring(num)
		pushConsole("Lock FPS tùy chỉnh: " .. currentCap)
	end
	customFpsBox.Text = ""
end)

local openConsoleBtn = Instance.new("TextButton")
openConsoleBtn.Size = UDim2.new(0.55, -10, 0, 26)
openConsoleBtn.Position = UDim2.new(0, 8, 0, 416)
openConsoleBtn.BackgroundColor3 = Color3.fromRGB(65, 55, 130)
openConsoleBtn.Text = "Mở Console"
openConsoleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
openConsoleBtn.Font = Enum.Font.GothamBold
openConsoleBtn.TextSize = 10
openConsoleBtn.Parent = mainFrame
Instance.new("UICorner", openConsoleBtn).CornerRadius = UDim.new(0, 6)

local releaseAimBtn = Instance.new("TextButton")
releaseAimBtn.Size = UDim2.new(0.45, -10, 0, 26)
releaseAimBtn.Position = UDim2.new(0.55, 2, 0, 416)
releaseAimBtn.BackgroundColor3 = Color3.fromRGB(140, 85, 35)
releaseAimBtn.Text = "Reset Nhả"
releaseAimBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
releaseAimBtn.Font = Enum.Font.GothamBold
releaseAimBtn.TextSize = 10
releaseAimBtn.Parent = mainFrame
Instance.new("UICorner", releaseAimBtn).CornerRadius = UDim.new(0, 6)

local fireStatusLabel = Instance.new("TextLabel")
fireStatusLabel.Size = UDim2.new(1, -16, 0, 20)
fireStatusLabel.Position = UDim2.new(0, 8, 0, 452)
fireStatusLabel.BackgroundTransparency = 1
fireStatusLabel.Text = "Nút Fire: Đang tự dò | Nhả"
fireStatusLabel.TextColor3 = Color3.fromRGB(255, 200, 90)
fireStatusLabel.Font = Enum.Font.Gotham
fireStatusLabel.TextSize = 10
fireStatusLabel.TextXAlignment = Enum.TextXAlignment.Left
fireStatusLabel.Parent = mainFrame

local function forceReleaseFire(reason)
	local wasHolding = isHoldingFire
	isHoldingFire = false
	isMouse1Holding = false
	trackedFireButton = nil
	currentAimTargetPart = nil
	lockedTargetModel = nil
	lockedTargetDist = math.huge
	if isAimbotEnabled then
		fireStatusLabel.Text = "Nút Fire: Tự dò | Nhả"
		fireStatusLabel.TextColor3 = Color3.fromRGB(255, 200, 90)
	end
	if wasHolding then
		pushConsole("Nhả bắn -> Hết Aim (" .. tostring(reason) .. ")")
	end
end

openConsoleBtn.MouseButton1Click:Connect(function()
	consoleFrame.Visible = not consoleFrame.Visible
	refreshConsoleText()
end)

releaseAimBtn.MouseButton1Click:Connect(function()
	forceReleaseFire("Reset nút")
end)

-- ==========================================
-- 3. MAP SI MĂNG
-- ==========================================
local function applyCement(obj)
	if obj:IsA("BasePart") then
		if not savedProps[obj] then
			savedProps[obj] = { Material = obj.Material, CastShadow = obj.CastShadow }
		end
		obj.Material = Enum.Material.SmoothPlastic
		obj.CastShadow = false
	elseif obj:IsA("Decal") or obj:IsA("Texture") then
		if not savedProps[obj] then
			savedProps[obj] = { Transparency = obj.Transparency }
		end
		obj.Transparency = 1
	elseif obj:IsA("ParticleEmitter") or obj:IsA("Trail") or obj:IsA("Beam") then
		if not savedProps[obj] then
			savedProps[obj] = { Enabled = obj.Enabled }
		end
		obj.Enabled = false
	end
end

cementBtn.MouseButton1Click:Connect(function()
	isCementEnabled = not isCementEnabled

	if isCementEnabled then
		Lighting.GlobalShadows = false
		Lighting.FogEnd = 9e9
		pcall(function()
			settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
		end)

		for _, v in ipairs(Workspace:GetDescendants()) do
			applyCement(v)
		end

		cementBtn.Text = "Map Si Măng: BẬT"
		cementBtn.BackgroundColor3 = Color3.fromRGB(45, 165, 85)
		pushConsole("Đã bật Map Si Măng.")
	else
		Lighting.GlobalShadows = true
		for obj, props in pairs(savedProps) do
			if obj and obj.Parent then
				for k, v in pairs(props) do
					obj[k] = v
				end
			end
		end
		table.clear(savedProps)

		cementBtn.Text = "Map Si Măng: TẮT"
		cementBtn.BackgroundColor3 = Color3.fromRGB(190, 55, 55)
		pushConsole("Đã tắt Map Si Măng.")
	end
end)

Workspace.DescendantAdded:Connect(function(v)
	if isCementEnabled then
		applyCement(v)
	end
end)

-- ==========================================
-- 4. CHECK TEAM, CHECK TƯỜNG & BỘ PHẬN AIM
-- ==========================================
local function isSameTeam(targetPlr, targetChar)
	if not isTeamCheckEnabled then
		return false
	end
	if targetPlr then
		if player.Team and targetPlr.Team and player.Team == targetPlr.Team then
			return true
		end
		if player.TeamColor and targetPlr.TeamColor and player.TeamColor == targetPlr.TeamColor then
			return true
		end
	end
	if targetChar and player.Character then
		local tTeamAttr = targetChar:GetAttribute("Team")
		local mTeamAttr = player.Character:GetAttribute("Team")
		if tTeamAttr ~= nil and mTeamAttr ~= nil and tTeamAttr == mTeamAttr then
			return true
		end
		local myTeamVal = player:FindFirstChild("Team")
		local tTeamVal = targetChar:FindFirstChild("Team")
		if myTeamVal and tTeamVal and tTeamVal.Value == myTeamVal.Value then
			return true
		end
	end
	return false
end

local function isValidActiveCharacter(char)
	if not char or not char.Parent then
		return false, nil, nil, nil, nil
	end

	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum and hum.MaxHealth > 0 and hum.Health <= 0 then
		return false, nil, nil, nil, nil
	end

	local root = (hum and hum.RootPart) or char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso") or char:FindFirstChild("Head")
	if not root or not root:IsA("BasePart") then
		for _, desc in ipairs(char:GetDescendants()) do
			if desc:IsA("BasePart") then
				root = desc
				break
			end
		end
	end
	if not root or not root:IsA("BasePart") then
		return false, nil, nil, nil, nil
	end

	local head = char:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") then
		head = root
	end

	local body = char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso") or root
	local chosenAimPart = (aimPartMode == "Body") and body or head
	if not chosenAimPart or not chosenAimPart:IsA("BasePart") then
		chosenAimPart = root
	end

	return true, head, root, chosenAimPart, hum
end

local function isPartVisibleFromCamera(targetPart, targetChar)
	if not isWallCheckEnabled then
		return true
	end
	if not camera or not targetPart or not targetChar then
		return false
	end

	local origin = camera.CFrame.Position
	local direction = targetPart.Position - origin
	local dist = direction.Magnitude
	if dist <= 1 then
		return true
	end

	local ignoreList = { targetChar }
	if player.Character then
		table.insert(ignoreList, player.Character)
	end

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.IgnoreWater = true

	for _ = 1, 4 do
		rayParams.FilterDescendantsInstances = ignoreList
		local hit = Workspace:Raycast(origin, direction, rayParams)
		if not hit then
			return true
		end
		local hitInst = hit.Instance
		if hitInst:IsDescendantOf(targetChar) then
			return true
		end
		if hitInst.Transparency >= 0.85 or not hitInst.CanCollide then
			table.insert(ignoreList, hitInst)
		else
			return false
		end
	end

	return false
end

-- ==========================================
-- 5. ESP BOX + 3 LOẠI LINE RIÊNG + HP + KHOẢNG CÁCH
-- ==========================================
local function removeEsp(targetPlr)
	local data = espBoxes[targetPlr]
	if data then
		if data.Box then data.Box:Destroy() end
		if data.Line then data.Line:Destroy() end
		if data.Label then data.Label:Destroy() end
		if data.HpBg then data.HpBg:Destroy() end
		espBoxes[targetPlr] = nil
	end
end

local function ensureEsp(targetPlr)
	local data = espBoxes[targetPlr]
	if not data or not data.Box or not data.Box.Parent then
		removeEsp(targetPlr)

		local box = Instance.new("Frame")
		box.Name = "EspBox_" .. targetPlr.Name
		box.BackgroundColor3 = Color3.fromRGB(255, 70, 70)
		box.BackgroundTransparency = 0.88
		box.BorderSizePixel = 0
		box.Visible = false
		box.Parent = screenGui

		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromRGB(255, 80, 80)
		stroke.Thickness = 1.5
		stroke.Parent = box

		local line = Instance.new("Frame")
		line.Name = "EspLine_" .. targetPlr.Name
		line.AnchorPoint = Vector2.new(0.5, 0.5)
		line.BackgroundColor3 = Color3.fromRGB(255, 110, 110)
		line.BackgroundTransparency = 0.2
		line.BorderSizePixel = 0
		line.Visible = false
		line.Parent = screenGui

		local hpBg = Instance.new("Frame")
		hpBg.Name = "EspHpBg_" .. targetPlr.Name
		hpBg.BackgroundColor3 = Color3.fromRGB(25, 25, 25)
		hpBg.BorderSizePixel = 0
		hpBg.Visible = false
		hpBg.Parent = screenGui

		local hpFill = Instance.new("Frame")
		hpFill.Name = "HpFill"
		hpFill.AnchorPoint = Vector2.new(0, 1)
		hpFill.Position = UDim2.new(0, 0, 1, 0)
		hpFill.Size = UDim2.new(1, 0, 1, 0)
		hpFill.BackgroundColor3 = Color3.fromRGB(80, 255, 110)
		hpFill.BorderSizePixel = 0
		hpFill.Parent = hpBg

		local label = Instance.new("TextLabel")
		label.Name = "EspLabel_" .. targetPlr.Name
		label.Size = UDim2.fromOffset(150, 14)
		label.AnchorPoint = Vector2.new(0.5, 1)
		label.BackgroundTransparency = 1
		label.TextColor3 = Color3.fromRGB(255, 255, 255)
		label.TextStrokeTransparency = 0.25
		label.Font = Enum.Font.GothamBold
		label.TextSize = 9
		label.TextTruncate = Enum.TextTruncate.AtEnd
		label.Visible = false
		label.Parent = screenGui

		data = {
			Box = box,
			Line = line,
			Label = label,
			HpBg = hpBg,
			HpFill = hpFill
		}
		espBoxes[targetPlr] = data
	end
	return data
end

local function hideEsp(targetPlr)
	local data = espBoxes[targetPlr]
	if data then
		if data.Box then data.Box.Visible = false end
		if data.Line then data.Line.Visible = false end
		if data.Label then data.Label.Visible = false end
		if data.HpBg then data.HpBg.Visible = false end
	end
end

local function updateLineBetweenPoints(lineFrame, fromX, fromY, toX, toY)
	local dx = toX - fromX
	local dy = toY - fromY
	local dist = math.sqrt(dx * dx + dy * dy)
	local angleDeg = math.deg(math.atan2(dy, dx))
	lineFrame.Size = UDim2.fromOffset(math.max(dist, 1), 1.4)
	lineFrame.Position = UDim2.fromOffset((fromX + toX) * 0.5, (fromY + toY) * 0.5)
	lineFrame.Rotation = angleDeg
	lineFrame.Visible = true
end

local function applyEspLine(lineFrame, viewW, viewH, cx, ty, h)
	local midX = viewW * 0.5
	if espLineMode == "Top" then
		updateLineBetweenPoints(lineFrame, midX, 0, cx, ty)
	elseif espLineMode == "Center" then
		updateLineBetweenPoints(lineFrame, midX, viewH * 0.5, cx, ty + h * 0.5)
	else
		updateLineBetweenPoints(lineFrame, midX, viewH * 0.96, cx, ty + h)
	end
end

espBoxBtn.MouseButton1Click:Connect(function()
	isEspBoxEnabled = not isEspBoxEnabled
	espBoxBtn.Text = isEspBoxEnabled and "ESP Box + Line: BẬT" or "ESP Box + Line: TẮT"
	espBoxBtn.BackgroundColor3 = isEspBoxEnabled and Color3.fromRGB(45, 165, 85) or Color3.fromRGB(190, 55, 55)

	if not isEspBoxEnabled then
		for plr in pairs(espBoxes) do
			removeEsp(plr)
		end
	end
	pushConsole("ESP Box + Line: " .. (isEspBoxEnabled and "BẬT" or "TẮT"))
end)

Players.PlayerRemoving:Connect(removeEsp)

-- ==========================================
-- 6. TỰ DÒ NÚT BẮN ĐA GAME & CHUỘT TRÁI (M1 PC)
-- ==========================================
local fireKeywords = {
	"fire", "shoot", "shooter", "attack", "atk", "trigger", "primary",
	"bắn", "tan cong", "tấn công", "đánh", "danh", "slash", "cast", "gun", "weapon", "shot"
}

local excludedMoveOrLeanKeywords = {
	"jump", "nhảy", "nhay", "hop", "vault", "climb", "leo",
	"lean", "nghiêng", "nghieng", "peek", "tilt", "bên", "ben",
	"left", "right", "trái", "trai", "phải", "phai", "strafe",
	"crouch", "ngồi", "ngoi", "agachar", "prone", "nằm", "nam",
	"slide", "trượt", "truot", "lăn", "lan", "roll",
	"sprint", "chạy", "chay", "run", "walk", "move", "joystick", "thumbstick",
	"reload", "nạp", "nap", "scope", "zoom", "aim", "nhắm", "ngắm",
	"heal", "bag", "backpack", "map", "emote", "cảm xúc", "cam xuc", "chat", "menu", "shop", "drop", "thả", "tha"
}

local function isExcludedButton(btn)
	if not btn then return true end
	local nameLower = string.lower(btn.Name)
	local textLower = (btn:IsA("TextButton") and string.lower(btn.Text)) or ""
	for _, kw in ipairs(excludedMoveOrLeanKeywords) do
		if string.find(nameLower, kw, 1, true) then
			return true
		end
		if textLower ~= "" and string.find(textLower, kw, 1, true) then
			return true
		end
	end
	return false
end

local function getFireCandidateScore(btn)
	if not btn or not btn:IsA("GuiButton") or btn:IsDescendantOf(screenGui) then
		return 0
	end
	if isExcludedButton(btn) then
		return 0
	end

	local nameLower = string.lower(btn.Name)
	local textLower = (btn:IsA("TextButton") and string.lower(btn.Text)) or ""
	local score = 0

	for _, kw in ipairs(fireKeywords) do
		if string.find(nameLower, kw, 1, true) then
			score += 12
		end
		if textLower ~= "" and string.find(textLower, kw, 1, true) then
			score += 12
		end
	end

	-- Nút hành động dạng nút tròn/vuông ở vùng bên phải màn hình (như nút BẮN trong game)
	local size = btn.AbsoluteSize
	local pos = btn.AbsolutePosition
	local viewW = (camera and camera.ViewportSize.X) or 1280
	local viewH = (camera and camera.ViewportSize.Y) or 720
	local minSide = math.min(size.X, size.Y)
	local maxSide = math.max(size.X, size.Y)
	local centerX = pos.X + size.X * 0.5
	local centerY = pos.Y + size.Y * 0.5

	if minSide >= 44 and maxSide <= 190 and centerX > (viewW * 0.65) and centerY > (viewH * 0.35) then
		score += 8
	end

	return score
end

local function isTouchInsideGui(btn, touchPos)
	if not btn or not btn.Parent then return false end
	local pos = btn.AbsolutePosition
	local size = btn.AbsoluteSize
	return touchPos.X >= pos.X and touchPos.X <= (pos.X + size.X)
		and touchPos.Y >= pos.Y and touchPos.Y <= (pos.Y + size.Y)
end

local function beginFireHold(btn, sourceName)
	if not isAimbotEnabled or not btn or isExcludedButton(btn) then return end
	trackedFireButton = btn
	if not isHoldingFire then
		isHoldingFire = true
		lockedTargetModel = nil
		lockedTargetDist = math.huge
		pushConsole("Đè nút bắn [" .. tostring(btn.Name) .. "] (" .. tostring(sourceName) .. ")")
	end
	fireStatusLabel.Text = "Đang đè: " .. tostring(btn.Name)
	fireStatusLabel.TextColor3 = Color3.fromRGB(85, 255, 127)
end

local function registerFireButton(btn, reason)
	if not btn or not btn:IsA("GuiButton") or btn:IsDescendantOf(screenGui) then return end
	if isExcludedButton(btn) then return end
	if not detectedFireButtons[btn] then
		detectedFireButtons[btn] = true
		pushConsole("Đã nhận nút bắn [" .. tostring(reason) .. "]: " .. btn.Name)
	end
end

local function findButtonsAtTouchPos(touchPos)
	local found = {}
	local containers = { playerGui }
	if CoreGui then
		table.insert(containers, CoreGui)
	end
	for _, rootGui in ipairs(containers) do
		pcall(function()
			for _, desc in ipairs(rootGui:GetDescendants()) do
				if desc:IsA("GuiButton") and not desc:IsDescendantOf(screenGui) and desc.Visible then
					if isTouchInsideGui(desc, touchPos) then
						table.insert(found, desc)
					end
				end
			end
		end)
	end
	return found
end

local function hookButtonForAutoFireAndLog(btn)
	if not btn:IsA("GuiButton") then return end

	if not hookedScreenButtons[btn] then
		hookedScreenButtons[btn] = true
		btn.MouseButton1Down:Connect(function()
			logScreenButtonPress(btn, "Down")
		end)
		btn.InputBegan:Connect(function(inp)
			if inp.UserInputType == Enum.UserInputType.Touch then
				logScreenButtonPress(btn, "Touch")
			end
		end)
		btn.Activated:Connect(function()
			logScreenButtonPress(btn, "Tap")
		end)
	end

	if hookedFireButtons[btn] then return end
	if btn:IsDescendantOf(screenGui) then return end

	hookedFireButtons[btn] = true
	local score = getFireCandidateScore(btn)
	if score >= 8 then
		registerFireButton(btn, "Tự dò score " .. score)
	end

	local function tryStartFireFromBtn(kind)
		if isExcludedButton(btn) then return end
		local currentScore = getFireCandidateScore(btn)
		if currentScore >= 8 or detectedFireButtons[btn] or learnedFireButtons[btn] then
			learnedFireButtons[btn] = true
			registerFireButton(btn, kind)
			beginFireHold(btn, kind)
		end
	end

	btn.MouseButton1Down:Connect(function()
		tryStartFireFromBtn("Down")
	end)
	btn.MouseButton1Up:Connect(function()
		forceReleaseFire("Up nút bắn")
	end)
	btn.InputBegan:Connect(function(inp)
		if inp.UserInputType == Enum.UserInputType.Touch or inp.UserInputType == Enum.UserInputType.MouseButton1 then
			tryStartFireFromBtn("Touch")
		end
	end)
	btn.InputEnded:Connect(function(inp)
		if inp.UserInputType == Enum.UserInputType.Touch or inp.UserInputType == Enum.UserInputType.MouseButton1 then
			forceReleaseFire("Nhả nút bắn")
		end
	end)
end

UserInputService.TouchStarted:Connect(function(touchInp)
	local pos = touchInp.Position
	local hitButtons = findButtonsAtTouchPos(pos)
	for _, btn in ipairs(hitButtons) do
		logScreenButtonPress(btn, "TouchStart")
		if isAimbotEnabled and not isExcludedButton(btn) then
			local score = getFireCandidateScore(btn)
			if score >= 8 or detectedFireButtons[btn] or learnedFireButtons[btn] then
				learnedFireButtons[btn] = true
				registerFireButton(btn, "Chạm nút")
				beginFireHold(btn, "TouchStart")
				break
			end
		end
	end
end)

UserInputService.TouchEnded:Connect(function()
	if not isMouse1Holding and isHoldingFire then
		forceReleaseFire("Nhả chạm")
	end
end)

UserInputService.InputBegan:Connect(function(inp)
	if inp.UserInputType == Enum.UserInputType.MouseButton1 then
		local mousePos = UserInputService:GetMouseLocation()
		if screenGui then
			for _, desc in ipairs(screenGui:GetDescendants()) do
				if desc:IsA("GuiObject") and desc.Visible and desc ~= fovCircle then
					if isTouchInsideGui(desc, mousePos) then
						return
					end
				end
			end
		end

		if isAimbotEnabled then
			isMouse1Holding = true
			if not isHoldingFire then
				isHoldingFire = true
				lockedTargetModel = nil
				lockedTargetDist = math.huge
				pushConsole("Đè chuột trái [M1 PC]")
			end
			fireStatusLabel.Text = "Đang đè: Chuột trái (M1)"
			fireStatusLabel.TextColor3 = Color3.fromRGB(85, 255, 127)
		end
	end
end)

UserInputService.InputEnded:Connect(function(inp)
	if inp.UserInputType == Enum.UserInputType.Touch then
		if not isMouse1Holding and isHoldingFire then
			forceReleaseFire("Nhả tay")
		end
	elseif inp.UserInputType == Enum.UserInputType.MouseButton1 then
		if isMouse1Holding then
			isMouse1Holding = false
			forceReleaseFire("Nhả chuột trái M1")
		end
	end
end)

local function scanAllGuiButtons()
	for _, desc in ipairs(playerGui:GetDescendants()) do
		if desc:IsA("GuiButton") then
			hookButtonForAutoFireAndLog(desc)
		end
	end
	if CoreGui then
		pcall(function()
			for _, desc in ipairs(CoreGui:GetDescendants()) do
				if desc:IsA("GuiButton") and not desc:IsDescendantOf(screenGui) then
					hookButtonForAutoFireAndLog(desc)
				end
			end
		end)
	end
	for _, desc in ipairs(screenGui:GetDescendants()) do
		if desc:IsA("GuiButton") then
			hookButtonForAutoFireAndLog(desc)
		end
	end
end

scanAllGuiButtons()

playerGui.DescendantAdded:Connect(function(desc)
	if desc:IsA("GuiButton") then
		hookButtonForAutoFireAndLog(desc)
	end
end)

screenGui.DescendantAdded:Connect(function(desc)
	if desc:IsA("GuiButton") then
		hookButtonForAutoFireAndLog(desc)
	end
end)

aimbotBtn.MouseButton1Click:Connect(function()
	isAimbotEnabled = not isAimbotEnabled
	aimbotBtn.Text = isAimbotEnabled and "Aim (Đè Bắn): BẬT" or "Aim (Đè Bắn): TẮT"
	aimbotBtn.BackgroundColor3 = isAimbotEnabled and Color3.fromRGB(45, 165, 85) or Color3.fromRGB(190, 55, 55)
	fovCircle.Visible = isAimbotEnabled
	forceReleaseFire(isAimbotEnabled and "Bật Aim" or "Tắt Aim")
	if isAimbotEnabled then
		scanAllGuiButtons()
	end
end)

local function validateCandidateModel(model, ownerPlr, centerPos, myRoot, maxAllowedFov)
	if isSameTeam(ownerPlr, model) then return nil end

	local valid, head, root, aimPart, hum = isValidActiveCharacter(model)
	if not valid then
		return nil
	end

	local worldDist = (myRoot.Position - root.Position).Magnitude
	if worldDist > aimDistance then
		return nil
	end

	local screenPos, onScreen = camera:WorldToViewportPoint(aimPart.Position)
	if not onScreen or screenPos.Z <= 0 then
		return nil
	end

	local fovDist = (Vector2.new(screenPos.X, screenPos.Y) - centerPos).Magnitude
	if fovDist > maxAllowedFov then
		return nil
	end

	if not isPartVisibleFromCamera(aimPart, model) then
		return nil
	end

	return aimPart, fovDist, worldDist, head, root, hum
end

local function isCandidateBetter(candDist, candFov, bestDist, bestFov)
	if isPrioritizeNearestEnabled then
		if bestDist == math.huge then
			return true
		end
		if candDist < (bestDist - 4) then
			return true
		elseif math.abs(candDist - bestDist) <= 4 then
			return candFov < bestFov
		end
		return false
	else
		return candFov < bestFov
	end
end

local function getClosestVisibleTarget(centerPos, myRoot)
	if not myRoot or not camera then
		return nil, nil, math.huge
	end

	local bestPart = nil
	local bestName = nil
	local bestModel = nil
	local bestDist = math.huge
	local bestFov = isPrioritizeNearestEnabled and math.huge or aimbotFov

	if lockedTargetModel and lockedTargetModel.Parent then
		local lockedPlr = Players:GetPlayerFromCharacter(lockedTargetModel)
		local lockFovLimit = isPrioritizeNearestEnabled and aimbotFov or (aimbotFov * 1.55)
		local validPart, lockFovDist, lockWorldDist = validateCandidateModel(lockedTargetModel, lockedPlr, centerPos, myRoot, lockFovLimit)
		if validPart then
			bestPart = validPart
			bestName = lockedPlr and lockedPlr.Name or lockedTargetModel.Name
			bestModel = lockedTargetModel
			bestDist = lockWorldDist
			bestFov = lockFovDist
		else
			lockedTargetModel = nil
			lockedTargetDist = math.huge
		end
	end

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= player and plr.Character then
			local fovLimit = isPrioritizeNearestEnabled and aimbotFov or bestFov
			local aimPart, fovDist, worldDist = validateCandidateModel(plr.Character, plr, centerPos, myRoot, fovLimit)
			if aimPart and fovDist and worldDist then
				if isCandidateBetter(worldDist, fovDist, bestDist, bestFov) then
					bestDist = worldDist
					bestFov = fovDist
					bestPart = aimPart
					bestName = plr.Name
					bestModel = plr.Character
				end
			end
		end
	end

	lockedTargetModel = bestModel
	lockedTargetDist = bestDist
	return bestPart, bestName, bestDist
end

local function getAlphaFromTightness(tightness)
	local t = math.clamp(tonumber(tightness) or 9, 1, 10)
	if t >= 10 then
		return 1.0
	end
	return math.clamp(0.25 + ((t - 1) / 9) * 0.72, 0.25, 0.97)
end

local function aimCameraPreservingLean(cam, targetWorldPos, tightness)
	local camPos = cam.CFrame.Position
	local desiredDir = (targetWorldPos - camPos)
	if desiredDir.Magnitude < 1e-4 then
		return
	end
	desiredDir = desiredDir.Unit

	local currentRight = cam.CFrame.RightVector
	local projectedRight = currentRight - desiredDir * currentRight:Dot(desiredDir)
	if projectedRight.Magnitude < 1e-4 then
		projectedRight = Vector3.yAxis:Cross(desiredDir)
	end
	local finalRight = projectedRight.Unit
	local finalUp = finalRight:Cross(desiredDir).Unit

	local goalCFrame = CFrame.fromMatrix(camPos, finalRight, finalUp, -desiredDir)
	local alpha = getAlphaFromTightness(tightness)
	if alpha >= 1.0 then
		cam.CFrame = goalCFrame
	else
		cam.CFrame = cam.CFrame:Lerp(goalCFrame, alpha)
	end
end

local function applyAimStep()
	if not isAimbotEnabled or not isHoldingFire then
		currentAimTargetPart = nil
		lockedTargetModel = nil
		lockedTargetDist = math.huge
		return
	end

	camera = Workspace.CurrentCamera
	local myChar = player.Character
	local myRoot = myChar and (myChar:FindFirstChild("HumanoidRootPart") or myChar:FindFirstChild("Head"))
	if not camera or not myRoot then
		return
	end

	local screenCenter = Vector2.new(camera.ViewportSize.X * 0.5, camera.ViewportSize.Y * 0.5)
	local targetPart, targetName, targetDist = getClosestVisibleTarget(screenCenter, myRoot)
	currentAimTargetPart = targetPart

	local now = tick()
	if now - lastAimDebugTick >= 0.8 then
		lastAimDebugTick = now
		local modeLabel = (aimPartMode == "Body") and "Thân" or "Đầu"
		local prioLabel = isPrioritizeNearestEnabled and "Gần" or "FOV"
		if targetPart then
			pushConsole(string.format("Khóa [%s|%s|%dm] (%d/10): %s", modeLabel, prioLabel, math.floor(targetDist), aimTightness, tostring(targetName)))
		else
			pushConsole("Không có địch trong FOV " .. tostring(aimbotFov))
		end
	end

	if targetPart then
		aimCameraPreservingLean(camera, targetPart.Position, aimTightness)
	end
end

-- ==========================================
-- 7. CẬP NHẬT ESP (HEARTBEAT) & AIM
-- ==========================================
local frames = 0
local lastFpsTick = tick()
local lastScanTick = 0

local function updateEspFrame()
	camera = Workspace.CurrentCamera
	if not camera then return end

	local allPlayers = Players:GetPlayers()
	local myRoot = player.Character and (player.Character:FindFirstChild("HumanoidRootPart") or player.Character:FindFirstChild("Head"))
	local viewW = camera.ViewportSize.X
	local viewH = camera.ViewportSize.Y
	local activePlayers = {}

	for _, plr in ipairs(allPlayers) do
		if plr ~= player then
			activePlayers[plr] = true
		end
	end

	for trackedPlr in pairs(espBoxes) do
		if not activePlayers[trackedPlr] or trackedPlr.Parent ~= Players then
			removeEsp(trackedPlr)
		end
	end

	if not isEspBoxEnabled then
		for plr in pairs(espBoxes) do
			hideEsp(plr)
		end
		return
	end

	for _, plr in ipairs(allPlayers) do
		if plr ~= player then
			local char = plr.Character
			if isSameTeam(plr, char) then
				hideEsp(plr)
			else
				local valid, head, root, _, hum = isValidActiveCharacter(char)
				if valid and head and root then
					local data = ensureEsp(plr)
					local rootPos, rootOnScreen = camera:WorldToViewportPoint(root.Position)

					if rootOnScreen and rootPos.Z > 0 then
						local topWorld = head.Position + Vector3.new(0, 0.85, 0)
						local bottomWorld = root.Position - Vector3.new(0, 2.9, 0)
						local topPos = camera:WorldToViewportPoint(topWorld)
						local bottomPos = camera:WorldToViewportPoint(bottomWorld)

						local h = math.clamp(math.abs(bottomPos.Y - topPos.Y), 16, 380)
						local w = math.clamp(h * 0.58, 12, 260)
						local cx = rootPos.X
						local ty = math.min(topPos.Y, bottomPos.Y)
						local boxX = cx - w * 0.5

						data.Box.Size = UDim2.fromOffset(w, h)
						data.Box.Position = UDim2.fromOffset(boxX, ty)
						data.Box.Visible = true

						applyEspLine(data.Line, viewW, viewH, cx, ty, h)

						local hpVal = hum and hum.Health or 100
						local maxHp = hum and math.max(hum.MaxHealth, 1) or 100
						local hpRatio = math.clamp(hpVal / maxHp, 0, 1)

						data.HpBg.Size = UDim2.fromOffset(4, h)
						data.HpBg.Position = UDim2.fromOffset(boxX - 7, ty)
						data.HpBg.Visible = true

						data.HpFill.Size = UDim2.new(1, 0, hpRatio, 0)
						data.HpFill.BackgroundColor3 = Color3.fromRGB(255, 70, 70):Lerp(Color3.fromRGB(75, 255, 110), hpRatio)

						local distNum = myRoot and math.floor((myRoot.Position - root.Position).Magnitude) or 0
						local distText = myRoot and (tostring(distNum) .. "m") or "?m"
						local yOffset = (distNum < 40) and -12 or -3

						data.Label.Text = string.format("%s | %s | %dHP", plr.Name, distText, math.floor(hpVal))
						data.Label.Position = UDim2.fromOffset(cx, ty + yOffset)
						data.Label.Visible = true
					else
						hideEsp(plr)
					end
				else
					removeEsp(plr)
				end
			end
		end
	end
end

RunService.Heartbeat:Connect(function()
	pcall(updateEspFrame)
end)

RunService.RenderStepped:Connect(function()
	camera = Workspace.CurrentCamera
	local now = tick()
	local allPlayers = Players:GetPlayers()

	local screenCenter = camera and Vector2.new(camera.ViewportSize.X * 0.5, camera.ViewportSize.Y * 0.5) or Vector2.zero

	if isAimbotEnabled and camera then
		fovCircle.Visible = true
		fovCircle.Position = UDim2.fromOffset(screenCenter.X, screenCenter.Y)
	else
		fovCircle.Visible = false
	end

	if now - lastScanTick >= 0.5 then
		scanAllGuiButtons()
		local aliveCount = 0
		for _, plr in ipairs(allPlayers) do
			if plr ~= player and not isSameTeam(plr, plr.Character) then
				local valid = isValidActiveCharacter(plr.Character)
				if valid then
					aliveCount += 1
				end
			end
		end
		serverLabel.Text = string.format("Địch: %d | Server: %d/%d | Tầm: %dm", aliveCount, #allPlayers, Players.MaxPlayers, aimDistance)
		lastScanTick = now
	end

	frames += 1
	if now - lastFpsTick >= 0.5 then
		local fps = math.floor(frames / (now - lastFpsTick))
		fpsLabel.Text = string.format("FPS: %d | Lock: %s", fps, currentCap)
		frames = 0
		lastFpsTick = now
	end

	pcall(applyAimStep)
end)

pcall(function()
	RunService:UnbindFromRenderStep("MobileAimPostCam")
end)
RunService:BindToRenderStep("MobileAimPostCam", Enum.RenderPriority.Camera.Value + 2, function()
	pcall(applyAimStep)
end)
