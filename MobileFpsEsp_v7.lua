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
local aimbotFov = 160 -- Bán kính vòng FOV (px) - đã thu nhỏ
local aimDistance = 350
local aimTightness = 9
local espLineMode = "Bottom"
local aimPartMode = "Head"

local isCementEnabled = false
local isAimbotEnabled = false
local isEspBoxEnabled = false
local isTeamCheckEnabled = false
local isWallCheckEnabled = false
local isPrioritizeNearestEnabled = true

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

-- Cấu hình mới (v3)
local silentFov = 120 -- Bán kính FOV của Silent Aim (px), chỉnh được trên menu
local isSilentEnabled = false
local isSkeletonEnabled = false
local silentTargetPart = nil
local silentTargetPos = nil
local function cameraLockSilent()
	return isSilentEnabled and silentChannel == "CameraLock"
end
local pinnedFireButton = nil -- nút Fire do người dùng ghim (ưu tiên tuyệt đối)
local isPinMode = false
local activeFireTouch = nil -- InputObject của ngón đang đè nút bắn

local HIT_SHRINK = 0.85 -- vùng nhận chạm của nút Fire = 85% kích thước thật (1.0 = tắt kiểm tra)

local SILENT_GATE_GRACE = 0.15 -- giây: vẫn cho chuyển hướng ngay sau khi nhả nút bắn
local isFireDown = false
local fireDownInput = nil
local silentGateUntil = 0

-- Màu giao diện gọn (ESP / FOV)
local WHITE = Color3.fromRGB(255, 255, 255)
local ON_COLOR = Color3.fromRGB(45, 165, 85)
local OFF_COLOR = Color3.fromRGB(190, 55, 55)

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

-- Vòng tròn FOV: viền trắng, mảnh
local fovCircle = Instance.new("Frame")
fovCircle.Name = "FovCircle"
fovCircle.Size = UDim2.fromOffset(aimbotFov * 2, aimbotFov * 2)
fovCircle.AnchorPoint = Vector2.new(0.5, 0.5)
fovCircle.BackgroundTransparency = 1
fovCircle.Visible = false
fovCircle.Parent = screenGui

Instance.new("UICorner", fovCircle).CornerRadius = UDim.new(1, 0)
local fovStroke = Instance.new("UIStroke", fovCircle)
fovStroke.Color = WHITE
fovStroke.Thickness = 1
fovStroke.Transparency = 0.35

-- Nút Ẩn / Hiện Menu
local miniToggleBtn = Instance.new("TextButton")
miniToggleBtn.Name = "MiniToggleBtn"
miniToggleBtn.Size = UDim2.new(0, 78, 0, 26)
miniToggleBtn.Position = UDim2.new(0, 12, 0.12, 0)
miniToggleBtn.BackgroundColor3 = Color3.fromRGB(32, 32, 42)
miniToggleBtn.Text = "Ẩn Menu"
miniToggleBtn.TextColor3 = WHITE
miniToggleBtn.Font = Enum.Font.GothamBold
miniToggleBtn.TextSize = 11
miniToggleBtn.Active = true
miniToggleBtn.Draggable = true
miniToggleBtn.Parent = screenGui
Instance.new("UICorner", miniToggleBtn).CornerRadius = UDim.new(0, 7)
Instance.new("UIStroke", miniToggleBtn).Color = Color3.fromRGB(90, 90, 120)

-- Vòng FOV Silent Aim (viền trắng mảnh, mờ hơn vòng Aim)
local silentFovCircle = Instance.new("Frame")
silentFovCircle.Name = "SilentFovCircle"
silentFovCircle.Size = UDim2.fromOffset(silentFov * 2, silentFov * 2)
silentFovCircle.AnchorPoint = Vector2.new(0.5, 0.5)
silentFovCircle.BackgroundTransparency = 1
silentFovCircle.Visible = false
silentFovCircle.Parent = screenGui
Instance.new("UICorner", silentFovCircle).CornerRadius = UDim.new(1, 0)
local silentStroke = Instance.new("UIStroke", silentFovCircle)
silentStroke.Color = WHITE
silentStroke.Thickness = 1
silentStroke.Transparency = 0.6

local function updateSilentFovCircleSize()
	silentFovCircle.Size = UDim2.fromOffset(silentFov * 2, silentFov * 2)
end

-- Cửa sổ chính: thanh kéo + khung cuộn (menu dài nên cuộn được)
local windowFrame = Instance.new("Frame")
windowFrame.Name = "WindowFrame"
windowFrame.Size = UDim2.new(0, 208, 0, math.min(440, ((camera and camera.ViewportSize.Y) or 720) * 0.78))
windowFrame.Position = UDim2.new(0, 12, 0.12, 34)
windowFrame.BackgroundColor3 = Color3.fromRGB(20, 20, 26)
windowFrame.BorderSizePixel = 0
windowFrame.Active = true
windowFrame.Draggable = true
windowFrame.Parent = screenGui
Instance.new("UICorner", windowFrame).CornerRadius = UDim.new(0, 9)
Instance.new("UIStroke", windowFrame).Color = Color3.fromRGB(65, 65, 85)

local dragBar = Instance.new("TextLabel")
dragBar.Size = UDim2.new(1, 0, 0, 18)
dragBar.BackgroundTransparency = 1
dragBar.Text = "≡  kéo thanh này để di chuyển"
dragBar.TextColor3 = Color3.fromRGB(130, 135, 155)
dragBar.Font = Enum.Font.Gotham
dragBar.TextSize = 9
dragBar.Parent = windowFrame

local mainFrame = Instance.new("ScrollingFrame")
mainFrame.Name = "MainFrame"
mainFrame.Size = UDim2.new(1, 0, 1, -20)
mainFrame.Position = UDim2.new(0, 0, 0, 20)
mainFrame.BackgroundTransparency = 1
mainFrame.BorderSizePixel = 0
mainFrame.ScrollBarThickness = 3
mainFrame.ScrollingDirection = Enum.ScrollingDirection.Y
mainFrame.CanvasSize = UDim2.new(0, 0, 0, 600)
mainFrame.Parent = windowFrame

-- Khung Console
consoleFrame = Instance.new("Frame")
consoleFrame.Name = "ConsoleFrame"
consoleFrame.Size = UDim2.new(0, 270, 0, 180)
consoleFrame.Position = UDim2.new(0.5, -135, 0.08, 0)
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
consoleTitle.Text = "CONSOLE (LOG NÚT)"
consoleTitle.TextColor3 = Color3.fromRGB(120, 200, 255)
consoleTitle.Font = Enum.Font.GothamBold
consoleTitle.TextSize = 10
consoleTitle.TextXAlignment = Enum.TextXAlignment.Left
consoleTitle.Parent = consoleFrame

local clearConsoleBtn = Instance.new("TextButton")
clearConsoleBtn.Size = UDim2.new(0, 48, 0, 18)
clearConsoleBtn.Position = UDim2.new(1, -106, 0, 5)
clearConsoleBtn.BackgroundColor3 = Color3.fromRGB(55, 55, 70)
clearConsoleBtn.Text = "Xóa"
clearConsoleBtn.TextColor3 = WHITE
clearConsoleBtn.Font = Enum.Font.GothamBold
clearConsoleBtn.TextSize = 10
clearConsoleBtn.Parent = consoleFrame
Instance.new("UICorner", clearConsoleBtn).CornerRadius = UDim.new(0, 5)

local closeConsoleBtn = Instance.new("TextButton")
closeConsoleBtn.Size = UDim2.new(0, 48, 0, 18)
closeConsoleBtn.Position = UDim2.new(1, -54, 0, 5)
closeConsoleBtn.BackgroundColor3 = Color3.fromRGB(185, 55, 55)
closeConsoleBtn.Text = "Đóng"
closeConsoleBtn.TextColor3 = WHITE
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
	windowFrame.Visible = state
	miniToggleBtn.Text = state and "Ẩn Menu" or "Hiện Menu"
end

miniToggleBtn.MouseButton1Click:Connect(function()
	setMenuVisible(not windowFrame.Visible)
end)

-- Bộ đếm vị trí hàng (tự xếp dọc, thêm hàng không cần tính tay)
local layoutY = 4
local function nextRow(h)
	local y = layoutY
	layoutY += (h or 24) + 4
	return y
end

local fpsLabel = Instance.new("TextLabel")
fpsLabel.Size = UDim2.new(1, -16, 0, 16)
fpsLabel.Position = UDim2.new(0, 8, 0, nextRow(16))
fpsLabel.BackgroundTransparency = 1
fpsLabel.Text = "FPS: -- | Lock: Default"
fpsLabel.TextColor3 = Color3.fromRGB(85, 255, 127)
fpsLabel.Font = Enum.Font.GothamBold
fpsLabel.TextSize = 10
fpsLabel.TextXAlignment = Enum.TextXAlignment.Left
fpsLabel.Parent = mainFrame

local serverLabel = Instance.new("TextLabel")
serverLabel.Size = UDim2.new(1, -16, 0, 14)
serverLabel.Position = UDim2.new(0, 8, 0, nextRow(14))
serverLabel.BackgroundTransparency = 1
serverLabel.Text = "Đang quét server..."
serverLabel.TextColor3 = Color3.fromRGB(185, 195, 215)
serverLabel.Font = Enum.Font.Gotham
serverLabel.TextSize = 9
serverLabel.TextXAlignment = Enum.TextXAlignment.Left
serverLabel.Parent = mainFrame

local function makeToggleBtn(yPos, labelText, defaultOn)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -16, 0, 24)
	btn.Position = UDim2.new(0, 8, 0, yPos)
	btn.BackgroundColor3 = defaultOn and ON_COLOR or OFF_COLOR
	btn.Text = labelText .. (defaultOn and ": BẬT" or ": TẮT")
	btn.TextColor3 = WHITE
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 10
	btn.Parent = mainFrame
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)
	return btn
end

local cementBtn = makeToggleBtn(nextRow(), "Map Si Măng", false)
local aimbotBtn = makeToggleBtn(nextRow(), "Aim (Đè Bắn)", false)
local silentBtn = makeToggleBtn(nextRow(), "Silent Aim", false)

local silentChannelBtn = Instance.new("TextButton")
silentChannelBtn.Size = UDim2.new(1, -16, 0, 22)
silentChannelBtn.Position = UDim2.new(0, 8, 0, nextRow(22))
silentChannelBtn.BackgroundColor3 = Color3.fromRGB(42, 42, 54)
silentChannelBtn.Text = "Kênh: chỉ dò (đã dò 0)"
silentChannelBtn.TextColor3 = WHITE
silentChannelBtn.Font = Enum.Font.GothamBold
silentChannelBtn.TextSize = 9
silentChannelBtn.TextTruncate = Enum.TextTruncate.AtEnd
silentChannelBtn.Parent = mainFrame
Instance.new("UICorner", silentChannelBtn).CornerRadius = UDim.new(0, 5)
local espBoxBtn = makeToggleBtn(nextRow(), "ESP Box + Line", false)
local skeletonBtn = makeToggleBtn(nextRow(), "ESP Skeleton", false)
local wallCheckBtn = makeToggleBtn(nextRow(), "Check Tường", isWallCheckEnabled)

wallCheckBtn.MouseButton1Click:Connect(function()
	isWallCheckEnabled = not isWallCheckEnabled
	wallCheckBtn.Text = isWallCheckEnabled and "Check Tường: BẬT" or "Check Tường: TẮT"
	wallCheckBtn.BackgroundColor3 = isWallCheckEnabled and ON_COLOR or OFF_COLOR
	lockedTargetModel = nil
	lockedTargetDist = math.huge
	pushConsole("Check Tường: " .. (isWallCheckEnabled and "BẬT" or "TẮT"))
end)

local aimConfigRow = Instance.new("Frame")
aimConfigRow.Size = UDim2.new(1, -16, 0, 24)
aimConfigRow.Position = UDim2.new(0, 8, 0, nextRow())
aimConfigRow.BackgroundTransparency = 1
aimConfigRow.Parent = mainFrame

local aimTargetBtn = Instance.new("TextButton")
aimTargetBtn.Size = UDim2.new(0.48, 0, 1, 0)
aimTargetBtn.BackgroundColor3 = Color3.fromRGB(52, 95, 175)
aimTargetBtn.Text = "Aim: Đầu"
aimTargetBtn.TextColor3 = WHITE
aimTargetBtn.Font = Enum.Font.GothamBold
aimTargetBtn.TextSize = 10
aimTargetBtn.Parent = aimConfigRow
Instance.new("UICorner", aimTargetBtn).CornerRadius = UDim.new(0, 5)

local teamCheckBtn = Instance.new("TextButton")
teamCheckBtn.Size = UDim2.new(0.49, 0, 1, 0)
teamCheckBtn.Position = UDim2.new(0.51, 0, 0, 0)
teamCheckBtn.BackgroundColor3 = isTeamCheckEnabled and ON_COLOR or OFF_COLOR
teamCheckBtn.Text = isTeamCheckEnabled and "Check Team: BẬT" or "Check Team: TẮT"
teamCheckBtn.TextColor3 = WHITE
teamCheckBtn.Font = Enum.Font.GothamBold
teamCheckBtn.TextSize = 9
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
	teamCheckBtn.BackgroundColor3 = isTeamCheckEnabled and ON_COLOR or OFF_COLOR
	lockedTargetModel = nil
	lockedTargetDist = math.huge
	pushConsole("Check Team: " .. (isTeamCheckEnabled and "BẬT" or "TẮT"))
end)

local priorityBtn = Instance.new("TextButton")
priorityBtn.Size = UDim2.new(1, -16, 0, 24)
priorityBtn.Position = UDim2.new(0, 8, 0, nextRow())
priorityBtn.BackgroundColor3 = isPrioritizeNearestEnabled and Color3.fromRGB(45, 150, 120) or Color3.fromRGB(70, 70, 95)
priorityBtn.Text = isPrioritizeNearestEnabled and "Ưu Tiên: Địch Gần Nhất" or "Ưu Tiên: Gần Tâm FOV"
priorityBtn.TextColor3 = WHITE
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

local lineRow = Instance.new("Frame")
lineRow.Size = UDim2.new(1, -16, 0, 24)
lineRow.Position = UDim2.new(0, 8, 0, nextRow())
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
	btn.TextColor3 = WHITE
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 9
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

local function makeStepperRow(yPos, titleText, initialText, onMinus, onPlus)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, -16, 0, 24)
	row.Position = UDim2.new(0, 8, 0, yPos)
	row.BackgroundColor3 = Color3.fromRGB(30, 30, 38)
	row.BorderSizePixel = 0
	row.Parent = mainFrame
	Instance.new("UICorner", row).CornerRadius = UDim.new(0, 6)

	local minusBtn = Instance.new("TextButton")
	minusBtn.Size = UDim2.new(0, 28, 1, -4)
	minusBtn.Position = UDim2.new(0, 2, 0, 2)
	minusBtn.BackgroundColor3 = Color3.fromRGB(52, 52, 66)
	minusBtn.Text = "-"
	minusBtn.TextColor3 = WHITE
	minusBtn.Font = Enum.Font.GothamBold
	minusBtn.TextSize = 13
	minusBtn.Parent = row
	Instance.new("UICorner", minusBtn).CornerRadius = UDim.new(0, 5)

	local valLabel = Instance.new("TextLabel")
	valLabel.Size = UDim2.new(1, -64, 1, 0)
	valLabel.Position = UDim2.new(0, 32, 0, 0)
	valLabel.BackgroundTransparency = 1
	valLabel.Text = titleText .. ": " .. initialText
	valLabel.TextColor3 = Color3.fromRGB(240, 245, 255)
	valLabel.Font = Enum.Font.GothamBold
	valLabel.TextSize = 10
	valLabel.Parent = row

	local plusBtn = Instance.new("TextButton")
	plusBtn.Size = UDim2.new(0, 28, 1, -4)
	plusBtn.Position = UDim2.new(1, -30, 0, 2)
	plusBtn.BackgroundColor3 = Color3.fromRGB(52, 52, 66)
	plusBtn.Text = "+"
	plusBtn.TextColor3 = WHITE
	plusBtn.Font = Enum.Font.GothamBold
	plusBtn.TextSize = 13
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

makeStepperRow(nextRow(), "Aim FOV", tostring(aimbotFov), function()
	aimbotFov = math.max(40, aimbotFov - 20)
	updateFovCircleSize()
	return tostring(aimbotFov)
end, function()
	aimbotFov = math.min(600, aimbotFov + 20)
	updateFovCircleSize()
	return tostring(aimbotFov)
end)

makeStepperRow(nextRow(), "Silent FOV", tostring(silentFov), function()
	silentFov = math.max(30, silentFov - 10)
	updateSilentFovCircleSize()
	return tostring(silentFov)
end, function()
	silentFov = math.min(500, silentFov + 10)
	updateSilentFovCircleSize()
	return tostring(silentFov)
end)

makeStepperRow(nextRow(), "Tầm Aim", tostring(aimDistance) .. "m", function()
	aimDistance = math.max(25, aimDistance - 25)
	return tostring(aimDistance) .. "m"
end, function()
	aimDistance = math.min(1000, aimDistance + 25)
	return tostring(aimDistance) .. "m"
end)

makeStepperRow(nextRow(), "Độ Chặt", tostring(aimTightness) .. "/10", function()
	aimTightness = math.max(1, aimTightness - 1)
	pushConsole("Độ Chặt Aim: " .. tostring(aimTightness) .. "/10")
	return tostring(aimTightness) .. "/10"
end, function()
	aimTightness = math.min(10, aimTightness + 1)
	pushConsole("Độ Chặt Aim: " .. tostring(aimTightness) .. "/10")
	return tostring(aimTightness) .. "/10"
end)

local fpsRow = Instance.new("Frame")
fpsRow.Size = UDim2.new(1, -16, 0, 24)
fpsRow.Position = UDim2.new(0, 8, 0, nextRow())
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
	btn.TextSize = 10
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

local customFpsBox = Instance.new("TextBox")
customFpsBox.Size = UDim2.new(1, -16, 0, 24)
customFpsBox.Position = UDim2.new(0, 8, 0, nextRow())
customFpsBox.BackgroundColor3 = Color3.fromRGB(34, 34, 44)
customFpsBox.PlaceholderText = "Nhập FPS rồi bấm Done/Enter"
customFpsBox.Text = ""
customFpsBox.TextColor3 = WHITE
customFpsBox.Font = Enum.Font.Gotham
customFpsBox.TextSize = 10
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

-- Hàng ghim nút Fire (chống nhận nhầm nút/vùng chạm bên cạnh)
local pinRow = Instance.new("Frame")
pinRow.Size = UDim2.new(1, -16, 0, 24)
pinRow.Position = UDim2.new(0, 8, 0, nextRow())
pinRow.BackgroundTransparency = 1
pinRow.Parent = mainFrame

local pinBtn = Instance.new("TextButton")
pinBtn.Size = UDim2.new(0.62, -2, 1, 0)
pinBtn.BackgroundColor3 = Color3.fromRGB(52, 95, 175)
pinBtn.Text = "Ghim nút Fire"
pinBtn.TextColor3 = WHITE
pinBtn.Font = Enum.Font.GothamBold
pinBtn.TextSize = 10
pinBtn.Parent = pinRow
Instance.new("UICorner", pinBtn).CornerRadius = UDim.new(0, 5)

local unpinBtn = Instance.new("TextButton")
unpinBtn.Size = UDim2.new(0.38, -2, 1, 0)
unpinBtn.Position = UDim2.new(0.62, 2, 0, 0)
unpinBtn.BackgroundColor3 = Color3.fromRGB(70, 70, 95)
unpinBtn.Text = "Bỏ ghim"
unpinBtn.TextColor3 = WHITE
unpinBtn.Font = Enum.Font.GothamBold
unpinBtn.TextSize = 10
unpinBtn.Parent = pinRow
Instance.new("UICorner", unpinBtn).CornerRadius = UDim.new(0, 5)

local consoleRow = Instance.new("Frame")
consoleRow.Size = UDim2.new(1, -16, 0, 24)
consoleRow.Position = UDim2.new(0, 8, 0, nextRow())
consoleRow.BackgroundTransparency = 1
consoleRow.Parent = mainFrame

local openConsoleBtn = Instance.new("TextButton")
openConsoleBtn.Size = UDim2.new(0.55, -2, 1, 0)
openConsoleBtn.BackgroundColor3 = Color3.fromRGB(65, 55, 130)
openConsoleBtn.Text = "Mở Console"
openConsoleBtn.TextColor3 = WHITE
openConsoleBtn.Font = Enum.Font.GothamBold
openConsoleBtn.TextSize = 10
openConsoleBtn.Parent = consoleRow
Instance.new("UICorner", openConsoleBtn).CornerRadius = UDim.new(0, 6)

local releaseAimBtn = Instance.new("TextButton")
releaseAimBtn.Size = UDim2.new(0.45, -2, 1, 0)
releaseAimBtn.Position = UDim2.new(0.55, 2, 0, 0)
releaseAimBtn.BackgroundColor3 = Color3.fromRGB(140, 85, 35)
releaseAimBtn.Text = "Reset Nhả"
releaseAimBtn.TextColor3 = WHITE
releaseAimBtn.Font = Enum.Font.GothamBold
releaseAimBtn.TextSize = 10
releaseAimBtn.Parent = consoleRow
Instance.new("UICorner", releaseAimBtn).CornerRadius = UDim.new(0, 6)

local fireStatusLabel = Instance.new("TextLabel")
fireStatusLabel.Size = UDim2.new(1, -16, 0, 18)
fireStatusLabel.Position = UDim2.new(0, 8, 0, nextRow(18))
fireStatusLabel.BackgroundTransparency = 1
fireStatusLabel.Text = "Nút Fire: tự dò theo tên"
fireStatusLabel.TextColor3 = Color3.fromRGB(255, 200, 90)
fireStatusLabel.Font = Enum.Font.Gotham
fireStatusLabel.TextSize = 9
fireStatusLabel.TextXAlignment = Enum.TextXAlignment.Left
fireStatusLabel.TextTruncate = Enum.TextTruncate.AtEnd
fireStatusLabel.Parent = mainFrame

mainFrame.CanvasSize = UDim2.new(0, 0, 0, layoutY + 6)

-- Được gán lại ở phần 6 (hiển thị trạng thái nút Fire / ghim)
local refreshFireStatus = function() end

local function forceReleaseFire(reason)
	local wasHolding = isHoldingFire
	isHoldingFire = false
	isMouse1Holding = false
	trackedFireButton = nil
	activeFireTouch = nil
	currentAimTargetPart = nil
	lockedTargetModel = nil
	lockedTargetDist = math.huge
	if isAimbotEnabled then
		refreshFireStatus()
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
		cementBtn.BackgroundColor3 = ON_COLOR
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
		cementBtn.BackgroundColor3 = OFF_COLOR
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
-- 5. ESP GỌN: KHUNG VIỀN TRẮNG MẢNH + LINE MẢNH + HP NHỎ + NHÃN NHỎ + SKELETON
-- ==========================================
-- Tên bộ phận chuẩn của rig Roblox R15 / R6 (không phải offset của game)
local R15_BONES = {
	{"Head", "UpperTorso"}, {"UpperTorso", "LowerTorso"},
	{"UpperTorso", "LeftUpperArm"}, {"LeftUpperArm", "LeftLowerArm"}, {"LeftLowerArm", "LeftHand"},
	{"UpperTorso", "RightUpperArm"}, {"RightUpperArm", "RightLowerArm"}, {"RightLowerArm", "RightHand"},
	{"LowerTorso", "LeftUpperLeg"}, {"LeftUpperLeg", "LeftLowerLeg"}, {"LeftLowerLeg", "LeftFoot"},
	{"LowerTorso", "RightUpperLeg"}, {"RightUpperLeg", "RightLowerLeg"}, {"RightLowerLeg", "RightFoot"},
}
local R6_BONES = {
	{"Head", "Torso"}, {"Torso", "Left Arm"}, {"Torso", "Right Arm"},
	{"Torso", "Left Leg"}, {"Torso", "Right Leg"},
}

local function removeEsp(targetPlr)
	local data = espBoxes[targetPlr]
	if data then
		if data.Box then data.Box:Destroy() end
		if data.Line then data.Line:Destroy() end
		if data.Label then data.Label:Destroy() end
		if data.HpBg then data.HpBg:Destroy() end
		if data.Bones then
			for _, b in ipairs(data.Bones) do b:Destroy() end
		end
		espBoxes[targetPlr] = nil
	end
end

local function ensureEsp(targetPlr)
	local data = espBoxes[targetPlr]
	if not data or not data.Box or not data.Box.Parent then
		removeEsp(targetPlr)

		local box = Instance.new("Frame")
		box.Name = "EspBox_" .. targetPlr.Name
		box.BackgroundTransparency = 1
		box.BorderSizePixel = 0
		box.Visible = false
		box.Parent = screenGui

		local stroke = Instance.new("UIStroke")
		stroke.Color = WHITE
		stroke.Thickness = 1
		stroke.Transparency = 0.1
		stroke.Parent = box

		local line = Instance.new("Frame")
		line.Name = "EspLine_" .. targetPlr.Name
		line.AnchorPoint = Vector2.new(0.5, 0.5)
		line.BackgroundColor3 = WHITE
		line.BackgroundTransparency = 0.55
		line.BorderSizePixel = 0
		line.Visible = false
		line.Parent = screenGui

		local hpBg = Instance.new("Frame")
		hpBg.Name = "EspHpBg_" .. targetPlr.Name
		hpBg.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
		hpBg.BackgroundTransparency = 0.3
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
		label.Size = UDim2.fromOffset(120, 11)
		label.AnchorPoint = Vector2.new(0.5, 1)
		label.BackgroundTransparency = 1
		label.TextColor3 = WHITE
		label.TextStrokeTransparency = 0.45
		label.Font = Enum.Font.GothamMedium
		label.TextSize = 8
		label.TextTruncate = Enum.TextTruncate.AtEnd
		label.Visible = false
		label.Parent = screenGui

		local bones = {}
		for i = 1, #R15_BONES do
			local b = Instance.new("Frame")
			b.Name = "Bone" .. i .. "_" .. targetPlr.Name
			b.AnchorPoint = Vector2.new(0.5, 0.5)
			b.BackgroundColor3 = WHITE
			b.BackgroundTransparency = 0.25
			b.BorderSizePixel = 0
			b.Visible = false
			b.Parent = screenGui
			bones[i] = b
		end

		data = {
			Box = box,
			Line = line,
			Label = label,
			HpBg = hpBg,
			HpFill = hpFill,
			Bones = bones,
		}
		espBoxes[targetPlr] = data
	end
	return data
end

local function hideBoxParts(data)
	if data.Box then data.Box.Visible = false end
	if data.Line then data.Line.Visible = false end
	if data.Label then data.Label.Visible = false end
	if data.HpBg then data.HpBg.Visible = false end
end

local function hideBones(data)
	if data.Bones then
		for _, b in ipairs(data.Bones) do b.Visible = false end
	end
end

local function hideEsp(targetPlr)
	local data = espBoxes[targetPlr]
	if data then
		hideBoxParts(data)
		hideBones(data)
	end
end

local function updateLineBetweenPoints(lineFrame, fromX, fromY, toX, toY)
	local dx = toX - fromX
	local dy = toY - fromY
	local dist = math.sqrt(dx * dx + dy * dy)
	local angleDeg = math.deg(math.atan2(dy, dx))
	lineFrame.Size = UDim2.fromOffset(math.max(dist, 1), 1)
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

local function drawSkeleton(data, char)
	local boneList = char:FindFirstChild("UpperTorso") and R15_BONES or R6_BONES
	for i, frame in ipairs(data.Bones) do
		local pair = boneList[i]
		local drawn = false
		if pair then
			local pa = char:FindFirstChild(pair[1])
			local pb = char:FindFirstChild(pair[2])
			if pa and pb and pa:IsA("BasePart") and pb:IsA("BasePart") then
				local a, aOn = camera:WorldToViewportPoint(pa.Position)
				local b, bOn = camera:WorldToViewportPoint(pb.Position)
				if aOn and bOn and a.Z > 0 and b.Z > 0 then
					updateLineBetweenPoints(frame, a.X, a.Y, b.X, b.Y)
					drawn = true
				end
			end
		end
		if not drawn then
			frame.Visible = false
		end
	end
end

espBoxBtn.MouseButton1Click:Connect(function()
	isEspBoxEnabled = not isEspBoxEnabled
	espBoxBtn.Text = isEspBoxEnabled and "ESP Box + Line: BẬT" or "ESP Box + Line: TẮT"
	espBoxBtn.BackgroundColor3 = isEspBoxEnabled and ON_COLOR or OFF_COLOR
	pushConsole("ESP Box + Line: " .. (isEspBoxEnabled and "BẬT" or "TẮT"))
end)

skeletonBtn.MouseButton1Click:Connect(function()
	isSkeletonEnabled = not isSkeletonEnabled
	skeletonBtn.Text = isSkeletonEnabled and "ESP Skeleton: BẬT" or "ESP Skeleton: TẮT"
	skeletonBtn.BackgroundColor3 = isSkeletonEnabled and ON_COLOR or OFF_COLOR
	pushConsole("ESP Skeleton: " .. (isSkeletonEnabled and "BẬT" or "TẮT"))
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

local GuiService = game:GetService("GuiService")

-- Chỉ nhận nút Fire theo TÊN/TEXT (đã bỏ heuristic "nút tròn nằm bên phải" vì nó nhận nhầm
-- các nút cạnh nút bắn). Nếu game đặt tên nút khó đoán, dùng "Ghim nút Fire" trên menu.
local function getKeywordScore(btn)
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
	return score
end

local function isFireButton(btn)
	if not btn or not btn:IsA("GuiButton") or btn:IsDescendantOf(screenGui) then
		return false
	end
	if pinnedFireButton and not pinnedFireButton:IsDescendantOf(game) then
		pinnedFireButton = nil
		refreshFireStatus()
	end
	if pinnedFireButton then
		return btn == pinnedFireButton
	end
	return getKeywordScore(btn) >= 12
end

local function isVisibleInHierarchy(gui)
	local cur = gui
	while cur and cur ~= game do
		if cur:IsA("GuiObject") and not cur.Visible then
			return false
		end
		if cur:IsA("ScreenGui") and not cur.Enabled then
			return false
		end
		cur = cur.Parent
	end
	return true
end

local function hitTest(btn, p)
	local size = btn.AbsoluteSize
	local pos = btn.AbsolutePosition
	if size.X <= 0 or size.Y <= 0 then
		return false
	end
	local c = pos + size * 0.5
	local aspect = size.X / size.Y
	if aspect > 0.75 and aspect < 1.33 then
		-- nút vuông/tròn: dùng vùng tròn
		local r = math.min(size.X, size.Y) * 0.5 * HIT_SHRINK
		return (p - c).Magnitude <= r
	end
	return math.abs(p.X - c.X) <= size.X * 0.5 * HIT_SHRINK
		and math.abs(p.Y - c.Y) <= size.Y * 0.5 * HIT_SHRINK
end

-- Chạm phải nằm trong tâm nút (kiểm tra cả khi tọa độ lệch GuiInset)
local function isPreciseHit(btn, rawPos)
	if HIT_SHRINK >= 1 then
		return true
	end
	local p = Vector2.new(rawPos.X, rawPos.Y)
	if hitTest(btn, p) then
		return true
	end
	return hitTest(btn, p + GuiService:GetGuiInset())
end

local function isTouchInsideGui(btn, touchPos)
	if not btn or not btn.Parent then return false end
	local pos = btn.AbsolutePosition
	local size = btn.AbsoluteSize
	return touchPos.X >= pos.X and touchPos.X <= (pos.X + size.X)
		and touchPos.Y >= pos.Y and touchPos.Y <= (pos.Y + size.Y)
end

refreshFireStatus = function()
	if isPinMode then
		fireStatusLabel.Text = "Chạm vào nút BẮN để ghim..."
		fireStatusLabel.TextColor3 = Color3.fromRGB(255, 230, 120)
	elseif pinnedFireButton then
		fireStatusLabel.Text = "Nút Fire (ghim): " .. tostring(pinnedFireButton.Name)
		fireStatusLabel.TextColor3 = Color3.fromRGB(120, 200, 255)
	else
		fireStatusLabel.Text = "Nút Fire: tự dò theo tên"
		fireStatusLabel.TextColor3 = Color3.fromRGB(255, 200, 90)
	end
end

local function beginFireHold(btn, sourceName, inputObj)
if not (isAimbotEnabled or cameraLockSilent()) or not btn or isExcludedButton(btn) and btn ~= pinnedFireButton then return end
	trackedFireButton = btn
	activeFireTouch = inputObj
	if not isHoldingFire then
		isHoldingFire = true
		lockedTargetModel = nil
		lockedTargetDist = math.huge
		pushConsole("Đè nút bắn [" .. tostring(btn.Name) .. "] (" .. tostring(sourceName) .. ")")
	end
	fireStatusLabel.Text = "Đang đè: " .. tostring(btn.Name)
	fireStatusLabel.TextColor3 = Color3.fromRGB(85, 255, 127)
end

-- Ghim nút Fire: lấy nút nhỏ nhất trong số các nút nhận cú chạm đó
local pinCandidates = {}
local pinScheduled = false
local function schedulePin(btn)
	pinCandidates[btn] = btn.AbsoluteSize.X * btn.AbsoluteSize.Y
	if pinScheduled then return end
	pinScheduled = true
	task.delay(0.08, function()
		pinScheduled = false
		local best, bestArea
		for b, area in pairs(pinCandidates) do
			if not bestArea or area < bestArea then
				best, bestArea = b, area
			end
		end
		table.clear(pinCandidates)
		isPinMode = false
		pinBtn.BackgroundColor3 = Color3.fromRGB(52, 95, 175)
		if best then
			pinnedFireButton = best
			pushConsole("Đã ghim nút Fire: " .. best.Name .. " (" .. best.ClassName .. ")")
		end
		refreshFireStatus()
	end)
end

pinBtn.MouseButton1Click:Connect(function()
	isPinMode = not isPinMode
	pinBtn.BackgroundColor3 = isPinMode and Color3.fromRGB(190, 150, 40) or Color3.fromRGB(52, 95, 175)
	if isPinMode then
		forceReleaseFire("Vào chế độ ghim")
	end
	refreshFireStatus()
end)

unpinBtn.MouseButton1Click:Connect(function()
	pinnedFireButton = nil
	isPinMode = false
	pinBtn.BackgroundColor3 = Color3.fromRGB(52, 95, 175)
	forceReleaseFire("Bỏ ghim")
	refreshFireStatus()
	pushConsole("Đã bỏ ghim nút Fire")
end)

local lastRejectTick = 0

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

	btn.InputBegan:Connect(function(inp)
		local t = inp.UserInputType
		if t ~= Enum.UserInputType.Touch and t ~= Enum.UserInputType.MouseButton1 then
			return
		end
		if isPinMode then
			schedulePin(btn)
			return
		end
if not (isAimbotEnabled or isSilentEnabled) or not isFireButton(btn) then
return
end
		if not isVisibleInHierarchy(btn) then
			return
		end
		if not isPreciseHit(btn, inp.Position) then
			local now = tick()
			if now - lastRejectTick > 0.5 then
				lastRejectTick = now
				pushConsole("Chạm lệch tâm nút Fire -> bỏ qua")
			end
			return
		end
isFireDown = true
fireDownInput = inp
if isAimbotEnabled or cameraLockSilent() then
	beginFireHold(btn, (t == Enum.UserInputType.Touch) and "Touch" or "Click", inp)
else
	pushConsole("Silent: nhận nút bắn [" .. tostring(btn.Name) .. "]")
end
local conn
conn = inp.Changed:Connect(function()
	if inp.UserInputState == Enum.UserInputState.End then
		conn:Disconnect()
		if fireDownInput == inp then
			isFireDown = false
			fireDownInput = nil
			silentGateUntil = tick() + SILENT_GATE_GRACE
		end
		if activeFireTouch == inp then
			forceReleaseFire("Nhả nút bắn")
		end
	end
end)
	end)
end

-- Chỉ nhả khi ĐÚNG ngón đang đè nút bắn nhấc lên (ngón khác nhấc không ảnh hưởng)
UserInputService.TouchEnded:Connect(function(touchInp)
if fireDownInput and touchInp == fireDownInput then
	isFireDown = false
	fireDownInput = nil
	silentGateUntil = tick() + SILENT_GATE_GRACE
end
if activeFireTouch and touchInp == activeFireTouch then
		forceReleaseFire("Nhả chạm")
	end
end)

UserInputService.InputBegan:Connect(function(inp)
	if inp.UserInputType == Enum.UserInputType.MouseButton1 then
		if isPinMode then return end
		local mousePos = UserInputService:GetMouseLocation()
		if screenGui then
			for _, desc in ipairs(screenGui:GetDescendants()) do
				if desc:IsA("GuiObject") and desc.Visible and desc ~= fovCircle and desc ~= silentFovCircle then
					if isTouchInsideGui(desc, mousePos) then
						return
					end
				end
			end
		end

if isAimbotEnabled or isSilentEnabled then
	isFireDown = true
	fireDownInput = inp
end
if isAimbotEnabled or cameraLockSilent() then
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
if inp.UserInputType == Enum.UserInputType.MouseButton1 then
if fireDownInput and fireDownInput.UserInputType == Enum.UserInputType.MouseButton1 then
	isFireDown = false
	fireDownInput = nil
	silentGateUntil = tick() + SILENT_GATE_GRACE
end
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
	aimbotBtn.BackgroundColor3 = isAimbotEnabled and ON_COLOR or OFF_COLOR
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

local function activeFov()
	return cameraLockSilent() and silentFov or aimbotFov
end

local function activeTightness()
	return cameraLockSilent() and 10 or aimTightness
end

local function getClosestVisibleTarget(centerPos, myRoot)
	if not myRoot or not camera then
		return nil, nil, math.huge
	end

	local bestPart = nil
	local bestName = nil
	local bestModel = nil
	local bestDist = math.huge
	local bestFov = isPrioritizeNearestEnabled and math.huge or activeFov()

	if lockedTargetModel and lockedTargetModel.Parent then
		local lockedPlr = Players:GetPlayerFromCharacter(lockedTargetModel)
		local lockFovLimit = isPrioritizeNearestEnabled and activeFov() or (activeFov() * 1.55)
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
			local fovLimit = isPrioritizeNearestEnabled and activeFov() or bestFov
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
if not (isAimbotEnabled or cameraLockSilent()) or not isHoldingFire then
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
			pushConsole(string.format("Khóa [%s|%s|%dm] (%d/10): %s", modeLabel, prioLabel,math.floor(targetDist), activeTightness(), tostring(targetName)))
		else
pushConsole("Không có địch trong FOV " .. tostring(activeFov()))
		end
	end

	if targetPart then
aimCameraPreservingLean(camera, targetPart.Position, activeTightness())
	end
end

-- ==========================================
-- 6b. SILENT AIM THẬT (hook) - DÒ kênh bắn của game trước, chỉ chuyển hướng đúng kênh đã chọn
--     Không xoay camera. Mặc định ở chế độ "chỉ dò": không sửa bất cứ thứ gì cho tới khi chọn kênh.
-- ==========================================
local mouse = player:GetMouse()
local SILENT_ORIGIN_RADIUS = 15 -- giả định: tia bắn có điểm đầu cách camera/nhân vật <= số studs này
local SILENT_MIN_RAY_LENGTH = 30 -- giả định: bỏ qua tia ngắn (kiểm tra đất, IK tay, camera...)
local SILENT_MAX_ANGLE = 25 -- độ: tia phải lệch hướng nhìn camera <= góc này
local SILENT_REMOTE_FAR_STUDS = 20 -- giả định: Vector3/CFrame gửi lên server xa camera hơn số này coi là "điểm trúng"

local silentChannels = {}
local silentChannelSet = {}
local silentChannel = nil -- nil = chỉ dò; "Raycast" | "FindPartOnRay" | "ViewportRay" | "Remote:<tên>" | "Mouse"
local silentHooksInstalled = false
local mouseHookInstalled = false
local silentLockedModel = nil

local function silentGateOpen()
	return isFireDown or tick() < silentGateUntil
end

local function refreshSilentChannelBtn()
	silentChannelBtn.Text = string.format("Kênh: %s (đã dò %d)", tostring(silentChannel or "chỉ dò"), #silentChannels)
	silentChannelBtn.BackgroundColor3 = silentChannel and Color3.fromRGB(45, 130, 210) or Color3.fromRGB(42, 42, 54)
end

local function noteChannel(key, extra)
	if silentChannelSet[key] or #silentChannels >= 8 then return end
	silentChannelSet[key] = true
	table.insert(silentChannels, key)
	pushConsole("Silent: dò thấy kênh [" .. key .. "]" .. (extra and (" args=" .. extra) or ""))
	refreshSilentChannelBtn()
end

local function silentNearOrigin(origin)
	if typeof(origin) ~= "Vector3" then return false end
	local cam = Workspace.CurrentCamera
	if cam and (origin - cam.CFrame.Position).Magnitude <= SILENT_ORIGIN_RADIUS then
		return true
	end
	local ch = player.Character
	local r = ch and (ch:FindFirstChild("HumanoidRootPart") or ch:FindFirstChild("Head"))
	return r ~= nil and (origin - r.Position).Magnitude <= SILENT_ORIGIN_RADIUS
end

local function silentRayLooksLikeShot(direction)
	if typeof(direction) ~= "Vector3" or direction.Magnitude < SILENT_MIN_RAY_LENGTH then
		return false
	end
	local cam = Workspace.CurrentCamera
	if not cam then return false end
	return direction.Unit:Dot(cam.CFrame.LookVector) >= math.cos(math.rad(SILENT_MAX_ANGLE))
end

local function redirectDirection(origin, length)
	local toTarget = silentTargetPos - origin
	local dist = toTarget.Magnitude
	if dist < 1e-3 then return nil end
	return toTarget.Unit * math.max(length, dist + 2)
end

-- Sửa tham số RemoteEvent: hướng (Vector3 độ dài ~1), điểm trúng (xa camera), CFrame xa camera, BasePart không thuộc mình
local function rewriteRemoteArgs(args)
	local cam = Workspace.CurrentCamera
	if not cam or not silentTargetPos then return false end
	local camPos = cam.CFrame.Position
	local myChar = player.Character
	local changed = false
	for i = 1, args.n do
		local v = args[i]
		local tv = typeof(v)
		if tv == "Vector3" then
			if math.abs(v.Magnitude - 1) < 0.05 then
				local d = silentTargetPos - camPos
				if d.Magnitude > 1e-3 then
					args[i] = d.Unit
					changed = true
				end
			elseif (v - camPos).Magnitude > SILENT_REMOTE_FAR_STUDS then
				args[i] = silentTargetPos
				changed = true
			end
		elseif tv == "CFrame" then
			if (v.Position - camPos).Magnitude > SILENT_REMOTE_FAR_STUDS then
				args[i] = CFrame.new(silentTargetPos)
				changed = true
			end
		elseif tv == "Instance" and silentTargetPart and v:IsA("BasePart") then
			if not (myChar and v:IsDescendantOf(myChar)) and not v:FindFirstAncestorOfClass("Tool") then
				args[i] = silentTargetPart
				changed = true
			end
		end
	end
	return changed
end

local function describeArgs(...)
	local t = {}
	for i = 1, math.min(select("#", ...), 6) do
		t[i] = typeof((select(i, ...)))
	end
	return table.concat(t, ",")
end

-- Trả về: "args", {gói tham số mới}  |  "post", hàm xử lý kết quả  |  nil (không đổi gì)
local function silentHandle(self, method, ...)
	local cam = Workspace.CurrentCamera
	if self == Workspace then
		if method == "Raycast" then
			local origin, direction = ...
			if typeof(origin) == "Vector3" and silentRayLooksLikeShot(direction) and silentNearOrigin(origin) then
				noteChannel("Raycast")
				if silentChannel == "Raycast" and silentTargetPos then
					local nd = redirectDirection(origin, direction.Magnitude)
					if nd then
						local a = table.pack(...)
						a[2] = nd
						return "args", a
					end
				end
			end
		elseif method == "FindPartOnRay" or method == "FindPartOnRayWithIgnoreList" or method == "FindPartOnRayWithWhitelist" then
			local ray = ...
			if typeof(ray) == "Ray" and silentRayLooksLikeShot(ray.Direction) and silentNearOrigin(ray.Origin) then
				noteChannel("FindPartOnRay")
				if silentChannel == "FindPartOnRay" and silentTargetPos then
					local nd = redirectDirection(ray.Origin, ray.Direction.Magnitude)
					if nd then
						local a = table.pack(...)
						a[1] = Ray.new(ray.Origin, nd)
						return "args", a
					end
				end
			end
		end
	elseif cam and self == cam and (method == "ViewportPointToRay" or method == "ScreenPointToRay") then
		noteChannel("ViewportRay")
		if silentChannel == "ViewportRay" and silentTargetPos then
			return "post", function(res)
				if typeof(res) == "Ray" then
					local nd = redirectDirection(res.Origin, 1)
					if nd then
						return Ray.new(res.Origin, nd.Unit)
					end
				end
				return res
			end
		end
	elseif (method == "FireServer" or method == "InvokeServer") and typeof(self) == "Instance"
		and (self:IsA("RemoteEvent") or self:IsA("RemoteFunction")) then
		local aimy = false
		for i = 1, select("#", ...) do
			local tv = typeof((select(i, ...)))
			if tv == "Vector3" or tv == "CFrame" or tv == "Instance" then
				aimy = true
				break
			end
		end
		if aimy then
			local key = "Remote:" .. self.Name
			noteChannel(key, describeArgs(...))
			if silentChannel == key and silentTargetPos then
				local a = table.pack(...)
				if rewriteRemoteArgs(a) then
					return "args", a
				end
			end
		end
	end
	return nil
end

local function installSilentHooks()
	if silentHooksInstalled then return true end
	if not (hookmetamethod and getnamecallmethod and checkcaller) then
		pushConsole("Silent: executor thiếu hookmetamethod/getnamecallmethod/checkcaller")
		return false
	end
	local wrap = newcclosure or function(f) return f end
	local ok, err = pcall(function()
		local oldNamecall
		oldNamecall = hookmetamethod(game, "__namecall", wrap(function(self, ...)
			local method = getnamecallmethod()
			if isSilentEnabled and silentGateOpen() and not checkcaller() then
				-- Mọi xử lý nằm trong pcall: lỗi ở đây không bao giờ làm hỏng lời gọi gốc của game
				local ok2, kind, payload = pcall(silentHandle, self, method, ...)
				if ok2 and kind == "args" then
					if setnamecallmethod then setnamecallmethod(method) end
					return oldNamecall(self, table.unpack(payload, 1, payload.n))
				elseif ok2 and kind == "post" then
					if setnamecallmethod then setnamecallmethod(method) end
					local res = oldNamecall(self, ...)
					local ok3, res2 = pcall(payload, res)
					if ok3 then return res2 end
					return res
				end
			end
			if setnamecallmethod then setnamecallmethod(method) end
			return oldNamecall(self, ...)
		end))
	end)
	if not ok then
		pushConsole("Silent: hook lỗi: " .. tostring(err))
		return false
	end
	silentHooksInstalled = true
	pushConsole("Silent: đã cài hook dò (chưa sửa gì). Hãy bắn thử rồi bấm nút Kênh để chọn.")
	return true
end

local SILENT_SKIP_DEFAULT_SCRIPTS = true -- không giả Mouse.Hit cho script nằm trong PlayerScripts (camera/điều khiển mặc định)
local function isDefaultCallerScript()
	if not SILENT_SKIP_DEFAULT_SCRIPTS or not getcallingscript then return false end
	local ok, sc = pcall(getcallingscript)
	if ok and typeof(sc) == "Instance" then
		local ps = player:FindFirstChild("PlayerScripts")
		return ps ~= nil and sc:IsDescendantOf(ps)
	end
	return false
end

local function installMouseHook()
	if mouseHookInstalled then return true end
	if not (hookmetamethod and checkcaller) then
		pushConsole("Silent: executor thiếu hookmetamethod/checkcaller")
		return false
	end
	local wrap = newcclosure or function(f) return f end
	local ok, err = pcall(function()
		local oldIndex
		oldIndex = hookmetamethod(game, "__index", wrap(function(self, key)
if self == mouse and silentChannel == "Mouse" and isSilentEnabled and silentTargetPart
	and silentGateOpen() and not checkcaller() and not isDefaultCallerScript() then
				if key == "Hit" then
					return CFrame.new(silentTargetPos)
				elseif key == "Target" then
					return silentTargetPart
				end
			end
			return oldIndex(self, key)
		end))
	end)
	if not ok then
		pushConsole("Silent: hook Mouse lỗi: " .. tostring(err))
		return false
	end
	mouseHookInstalled = true
	return true
end

-- Chọn mục tiêu gần tâm nhất trong vòng Silent FOV; giữ mục tiêu cũ cho tới khi ra khỏi 115% FOV
local function updateSilentTarget()
	silentTargetPart = nil
	silentTargetPos = nil
	if not isSilentEnabled then
		silentLockedModel = nil
		return
	end
	camera = Workspace.CurrentCamera
	local myChar = player.Character
	local myRoot = myChar and (myChar:FindFirstChild("HumanoidRootPart") or myChar:FindFirstChild("Head"))
	if not camera or not myRoot then return end

	local center = Vector2.new(camera.ViewportSize.X * 0.5, camera.ViewportSize.Y * 0.5)

	if silentLockedModel and silentLockedModel.Parent then
		local lockedPlr = Players:GetPlayerFromCharacter(silentLockedModel)
		local part = validateCandidateModel(silentLockedModel, lockedPlr, center, myRoot, silentFov * 1.15)
		if part then
			silentTargetPart = part
			silentTargetPos = part.Position
			return
		end
	end
	silentLockedModel = nil

	local bestPart, bestFov, bestModel
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= player and plr.Character then
			local part, fovDist = validateCandidateModel(plr.Character, plr, center, myRoot, silentFov)
			if part and fovDist and (not bestFov or fovDist < bestFov) then
				bestPart, bestFov, bestModel = part, fovDist, plr.Character
			end
		end
	end
	if bestPart then
		silentLockedModel = bestModel
		silentTargetPart = bestPart
		silentTargetPos = bestPart.Position
	end
end

silentBtn.MouseButton1Click:Connect(function()
	if not isSilentEnabled and not installSilentHooks() then
		return -- giữ nguyên TẮT nếu không cài được hook
	end
	isSilentEnabled = not isSilentEnabled
	silentBtn.Text = isSilentEnabled and "Silent Aim: BẬT" or "Silent Aim: TẮT"
	silentBtn.BackgroundColor3 = isSilentEnabled and ON_COLOR or OFF_COLOR
	silentFovCircle.Visible = isSilentEnabled
	if isSilentEnabled then
		scanAllGuiButtons()
	else
		silentTargetPart = nil
		silentTargetPos = nil
	end
	pushConsole("Silent Aim: " .. (isSilentEnabled and "BẬT" or "TẮT"))
end)

silentChannelBtn.MouseButton1Click:Connect(function()
	local options = { false }
	for _, k in ipairs(silentChannels) do
		table.insert(options, k)
	end
table.insert(options, "Mouse")
	table.insert(options, "CameraLock")
	local idx = 1
	for i, k in ipairs(options) do
		if k == (silentChannel or false) then idx = i end
	end
	local nextVal = options[(idx % #options) + 1]
	if nextVal == "Mouse" and not installMouseHook() then
		return
	end
silentChannel = nextVal or nil
	forceReleaseFire("Đổi kênh Silent")
	refreshSilentChannelBtn()
	pushConsole("Silent: kênh = " .. tostring(silentChannel or "chỉ dò"))
end)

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

	if not isEspBoxEnabled and not isSkeletonEnabled then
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

					if isSkeletonEnabled then
						drawSkeleton(data, char)
					else
						hideBones(data)
					end

					if isEspBoxEnabled then
						local rootPos, rootOnScreen = camera:WorldToViewportPoint(root.Position)
						if rootOnScreen and rootPos.Z > 0 then
							local topWorld = head.Position + Vector3.new(0, 0.6, 0)
							local bottomWorld = root.Position - Vector3.new(0, 2.8, 0)
							local topPos = camera:WorldToViewportPoint(topWorld)
							local bottomPos = camera:WorldToViewportPoint(bottomWorld)

							local h = math.clamp(math.abs(bottomPos.Y - topPos.Y), 14, 380)
							local w = math.clamp(h * 0.5, 10, 220)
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

							data.HpBg.Size = UDim2.fromOffset(2, h)
							data.HpBg.Position = UDim2.fromOffset(boxX - 4, ty)
							data.HpBg.Visible = true

							data.HpFill.Size = UDim2.new(1, 0, hpRatio, 0)
							data.HpFill.BackgroundColor3 = Color3.fromRGB(255, 70, 70):Lerp(Color3.fromRGB(75, 255, 110), hpRatio)

							local distNum = myRoot and math.floor((myRoot.Position - root.Position).Magnitude) or 0
							local distText = myRoot and (tostring(distNum) .. "m") or "?m"

							data.Label.Text = string.format("%s · %s", plr.Name, distText)
							data.Label.Position = UDim2.fromOffset(cx, ty - 2)
							data.Label.Visible = true
						else
							hideBoxParts(data)
						end
					else
						hideBoxParts(data)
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

	if isSilentEnabled and camera then
		silentFovCircle.Visible = true
		silentFovCircle.Position = UDim2.fromOffset(screenCenter.X, screenCenter.Y)
	else
		silentFovCircle.Visible = false
	end

if fireDownInput and fireDownInput.UserInputState == Enum.UserInputState.End then
	isFireDown = false
	fireDownInput = nil
	silentGateUntil = now + SILENT_GATE_GRACE
end

-- Lưới an toàn: ngón đè nút bắn đã nhấc mà sự kiện bị lỡ -> nhả
	if activeFireTouch and activeFireTouch.UserInputState == Enum.UserInputState.End then
		forceReleaseFire("Ngón đã nhấc")
	end



pcall(updateSilentTarget)

	if now - lastScanTick >= 2 then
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
end)

pcall(function()
	RunService:UnbindFromRenderStep("MobileAimPostCam")
end)
RunService:BindToRenderStep("MobileAimPostCam", Enum.RenderPriority.Camera.Value + 2, function()
	pcall(applyAimStep)
end)
