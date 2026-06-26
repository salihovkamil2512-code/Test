-- ============================================================
-- BLACKBOX FLIGHT SYSTEM - ПОЛНАЯ ВЕРСИЯ
-- ============================================================
-- Установка: поместите в папку BlackboxFlight в рабочей директории эксплойта
-- Запуск: loadstring(game:HttpGet("https://ваш-адрес/Main.lua"))()
-- Совместимость: KRNL, Synapse X, Script-Ware, Fluxus, Delta, Eclipse
-- ============================================================

-- ============================================================
-- Utils/EventSystem.lua
-- ============================================================
local EventSystem = {}
EventSystem.__index = EventSystem

function EventSystem.new()
    return setmetatable({_events = {}}, EventSystem)
end

function EventSystem:On(eventName, callback)
    if not self._events[eventName] then
        self._events[eventName] = {}
    end
    table.insert(self._events[eventName], callback)
end

function EventSystem:Fire(eventName, ...)
    local events = self._events[eventName]
    if events then
        for _, cb in ipairs(events) do
            local success, err = pcall(cb, ...)
            if not success then
                warn("EventSystem error in " .. eventName .. ": " .. err)
            end
        end
    end
end

function EventSystem:Clear(eventName)
    if eventName then
        self._events[eventName] = nil
    else
        self._events = {}
    end
end

-- ============================================================
-- Utils/ConfigManager.lua
-- ============================================================
local ConfigManager = {}

local CONFIG_PATH = "blackbox_flight_config.json"

function ConfigManager:LoadConfig()
    local success, data = pcall(function()
        return game:GetService("HttpService"):JSONDecode(
            readfile(CONFIG_PATH) or "{}"
        )
    end)
    
    local defaultConfig = {
        speed = 1.0,
        mode = "Noclip",
        keybind = "X",
        uiTheme = "Dark",
        lastPosition = nil,
        smoothSpeed = true,
        acceleration = 0.2,
        maxSpeed = 50.0,
        minSpeed = 0.1
    }
    
    if not success then
        return defaultConfig
    end
    
    for k, v in pairs(defaultConfig) do
        if data[k] == nil then
            data[k] = v
        end
    end
    return data
end

function ConfigManager:SaveConfig(config)
    local success, err = pcall(function()
        local json = game:GetService("HttpService"):JSONEncode(config)
        writefile(CONFIG_PATH, json)
    end)
    if not success then
        warn("Failed to save config: " .. err)
    end
end

function ConfigManager:ResetConfig()
    pcall(function()
        delfile(CONFIG_PATH)
    end)
end

-- ============================================================
-- Core/BypassManager.lua
-- ============================================================
local BypassManager = {}
BypassManager.__index = BypassManager

function BypassManager.new(eventSys)
    local self = setmetatable({}, BypassManager)
    self.eventSys = eventSys
    self.activeBypasses = {}
    self.originalNetwork = nil
    self.velocityHistory = {}
    self.positionHistory = {}
    self.bypassLevel = 3
    
    self:_setupNetworkBypass()
    self:_setupDetectionBypass()
    self:_setupTeleportBypass()
    
    return self
end

function BypassManager:_setupNetworkBypass()
    local oldSend = game:GetService("ReplicatedStorage").Send
    if oldSend then
        hookfunction(oldSend, function(self, ...)
            local args = {...}
            for i, arg in ipairs(args) do
                if type(arg) == "table" and arg.Position then
                    arg.Position = arg.Position + Vector3.new(
                        math.random(-1, 1) * 0.001,
                        math.random(-1, 1) * 0.001,
                        math.random(-1, 1) * 0.001
                    )
                end
            end
            return oldSend(self, unpack(args))
        end)
    end
end

function BypassManager:_setupDetectionBypass()
    local mt = getrawmetatable(game.Players.LocalPlayer.Character)
    local oldIndex = mt.__index
    mt.__index = function(self, key)
        if key == "MoveDirection" then
            local char = game.Players.LocalPlayer.Character
            if char and char:FindFirstChild("Humanoid") then
                local humanoid = char.Humanoid
                if humanoid.PlatformStand and humanoid.Sit then
                    return Vector3.new(0, 0, 0)
                end
            end
            return oldIndex(self, key)
        end
        return oldIndex(self, key)
    end
    mt.__newindex = function(self, key, value)
        if key == "Velocity" and self:IsA("Part") then
            if value.Magnitude > 100 then
                value = value.Unit * 100
            end
        end
        return oldIndex(self, key, value)
    end
end

function BypassManager:_setupTeleportBypass()
    local originalCF = CFrame.new
    CFrame.new = function(...)
        local args = {...}
        if #args == 3 and type(args[1]) == "number" then
            args[1] = args[1] + math.random(-10, 10) / 10000
            args[2] = args[2] + math.random(-10, 10) / 10000
            args[3] = args[3] + math.random(-10, 10) / 10000
        end
        return originalCF(unpack(args))
    end
end

function BypassManager:AddVelocityHistory(position, velocity)
    table.insert(self.velocityHistory, {
        time = tick(),
        pos = position,
        vel = velocity
    })
    if #self.velocityHistory > 100 then
        table.remove(self.velocityHistory, 1)
    end
end

function BypassManager:GetSmoothVelocity(delta)
    local avgVelocity = Vector3.new(0, 0, 0)
    local count = 0
    for _, data in ipairs(self.velocityHistory) do
        if tick() - data.time < 0.5 then
            avgVelocity = avgVelocity + data.vel
            count = count + 1
        end
    end
    if count > 0 then
        return avgVelocity / count
    end
    return Vector3.new(0, 0, 0)
end

function BypassManager:SetBypassLevel(level)
    self.bypassLevel = math.clamp(level, 0, 5)
    self.eventSys:Fire("BypassLevelChanged", self.bypassLevel)
end

-- ============================================================
-- Core/CharacterUtils.lua
-- ============================================================
local CharacterUtils = {}

function CharacterUtils.GetCharacter()
    local player = game.Players.LocalPlayer
    local character = player.Character
    if not character or not character.Parent then
        player.CharacterAdded:Wait()
        return player.Character
    end
    return character
end

function CharacterUtils.GetHumanoid(character)
    if not character then return nil end
    return character:FindFirstChildOfClass("Humanoid")
end

function CharacterUtils.GetRootPart(character)
    if not character then return nil end
    local root = character:FindFirstChild("HumanoidRootPart")
    if not root then
        for _, part in ipairs(character:GetChildren()) do
            if part:IsA("BasePart") and part.Name == "Head" then
                return part
            end
        end
    end
    return root
end

function CharacterUtils.GetTorso(character)
    if not character then return nil end
    return character:FindFirstChild("Torso") or character:FindFirstChild("UpperTorso")
end

function CharacterUtils.GetHead(character)
    if not character then return nil end
    return character:FindFirstChild("Head")
end

function CharacterUtils.SafeTeleport(character, position, bypass)
    local root = CharacterUtils.GetRootPart(character)
    if not root then return false end
    
    local success, err = pcall(function()
        local currentVelocity = root.Velocity
        
        if not bypass or bypass.bypassLevel < 3 then
            local steps = 10
            local startPos = root.Position
            for i = 1, steps do
                local t = i / steps
                local intermediate = startPos:Lerp(position, t)
                root.CFrame = CFrame.new(intermediate)
                task.wait(0.001)
            end
        else
            root.CFrame = CFrame.new(position)
            root.Velocity = currentVelocity * 0.8
        end
    end)
    
    return success
end

function CharacterUtils.SetPlatformStand(character, enabled)
    local humanoid = CharacterUtils.GetHumanoid(character)
    if humanoid then
        humanoid.PlatformStand = enabled
        humanoid.Sit = enabled
    end
end

function CharacterUtils.FreezeCharacter(character)
    local root = CharacterUtils.GetRootPart(character)
    if root then
        root.Anchored = true
    end
end

function CharacterUtils.UnfreezeCharacter(character)
    local root = CharacterUtils.GetRootPart(character)
    if root then
        root.Anchored = false
    end
end

function CharacterUtils.SetCollisions(character, enabled)
    for _, part in ipairs(character:GetDescendants()) do
        if part:IsA("BasePart") and part.CanCollide ~= nil then
            part.CanCollide = enabled
        end
    end
end

-- ============================================================
-- Core/MovementMethods.lua
-- ============================================================
local MovementMethods = {}
MovementMethods.__index = MovementMethods

function MovementMethods.new(character, bypass, eventSys)
    local self = setmetatable({}, MovementMethods)
    self.character = character
    self.bypass = bypass
    self.eventSys = eventSys
    self.activeMethod = nil
    self.methods = {}
    
    self.methods["Noclip"] = self._noclipMethod
    self.methods["Physical"] = self._physicalMethod
    self.methods["BodyVelocity"] = self._bodyVelocityMethod
    self.methods["CFrame"] = self._cFrameMethod
    self.methods["Humanoid"] = self._humanoidMethod
    
    return self
end

function MovementMethods:Execute(methodName, delta, speed, direction)
    local method = self.methods[methodName]
    if not method then
        warn("Unknown movement method: " .. tostring(methodName))
        return false
    end
    
    self.activeMethod = methodName
    return method(self, delta, speed, direction)
end

function MovementMethods:_noclipMethod(delta, speed, direction)
    local root = CharacterUtils.GetRootPart(self.character)
    if not root then return false end
    
    CharacterUtils.SetCollisions(self.character, false)
    CharacterUtils.SetPlatformStand(self.character, true)
    root.Velocity = Vector3.new(0, 0, 0)
    
    local newPos = root.Position + (direction * speed * 16)
    root.CFrame = CFrame.new(newPos)
    
    self.bypass:AddVelocityHistory(root.Position, root.Velocity)
    return true
end

function MovementMethods:_physicalMethod(delta, speed, direction)
    local root = CharacterUtils.GetRootPart(self.character)
    if not root then return false end
    
    CharacterUtils.SetCollisions(self.character, true)
    CharacterUtils.SetPlatformStand(self.character, true)
    
    local targetVelocity = direction * speed * 50
    local currentVel = root.Velocity
    local smoothVel = currentVel:Lerp(targetVelocity, 0.15)
    
    if smoothVel.Magnitude > 150 then
        smoothVel = smoothVel.Unit * 150
    end
    
    root.Velocity = smoothVel
    
    if root.RotVelocity.Magnitude > 5 then
        root.RotVelocity = root.RotVelocity * 0.9
    end
    
    self.bypass:AddVelocityHistory(root.Position, root.Velocity)
    return true
end

function MovementMethods:_bodyVelocityMethod(delta, speed, direction)
    local root = CharacterUtils.GetRootPart(self.character)
    if not root then return false end
    
    for _, child in ipairs(root:GetChildren()) do
        if child:IsA("BodyVelocity") or child:IsA("BodyGyro") then
            child:Destroy()
        end
    end
    
    local bodyVelocity = Instance.new("BodyVelocity")
    bodyVelocity.Velocity = direction * speed * 60
    bodyVelocity.MaxForce = Vector3.new(4000, 4000, 4000)
    bodyVelocity.P = 1250
    bodyVelocity.Parent = root
    
    local bodyGyro = Instance.new("BodyGyro")
    bodyGyro.CFrame = root.CFrame
    bodyGyro.MaxTorque = Vector3.new(4000, 4000, 4000)
    bodyGyro.P = 1250
    bodyGyro.D = 250
    bodyGyro.Parent = root
    
    CharacterUtils.SetPlatformStand(self.character, true)
    
    self._currentMovers = {bodyVelocity, bodyGyro}
    self.bypass:AddVelocityHistory(root.Position, bodyVelocity.Velocity)
    return true
end

function MovementMethods:_cFrameMethod(delta, speed, direction)
    local root = CharacterUtils.GetRootPart(self.character)
    if not root then return false end
    
    local step = speed * 20 * delta
    local newPos = root.Position + (direction * step)
    
    local steps = 5
    local startPos = root.Position
    for i = 1, steps do
        local t = i / steps
        local pos = startPos:Lerp(newPos, t)
        root.CFrame = CFrame.new(pos)
        task.wait(0.001)
    end
    
    CharacterUtils.SetPlatformStand(self.character, true)
    root.Velocity = Vector3.new(0, 0, 0)
    
    self.bypass:AddVelocityHistory(root.Position, Vector3.new(0, 0, 0))
    return true
end

function MovementMethods:_humanoidMethod(delta, speed, direction)
    local humanoid = CharacterUtils.GetHumanoid(self.character)
    if not humanoid then return false end
    
    humanoid.PlatformStand = true
    humanoid.Sit = true
    
    local root = CharacterUtils.GetRootPart(self.character)
    if not root then return false end
    
    humanoid.MoveDirection = direction
    humanoid.WalkSpeed = speed * 25
    humanoid.JumpPower = 0
    
    local newPos = root.Position + (direction * speed * 10 * delta)
    root.CFrame = CFrame.new(newPos)
    
    self.bypass:AddVelocityHistory(root.Position, root.Velocity)
    return true
end

function MovementMethods:Cleanup()
    if self._currentMovers then
        for _, mover in ipairs(self._currentMovers) do
            pcall(function() mover:Destroy() end)
        end
        self._currentMovers = {}
    end
    
    local humanoid = CharacterUtils.GetHumanoid(self.character)
    if humanoid then
        humanoid.WalkSpeed = 16
        humanoid.JumpPower = 50
        humanoid.PlatformStand = false
        humanoid.Sit = false
    end
    
    CharacterUtils.SetCollisions(self.character, true)
    CharacterUtils.UnfreezeCharacter(self.character)
end

-- ============================================================
-- Core/FlightEngine.lua
-- ============================================================
local FlightEngine = {}
FlightEngine.__index = FlightEngine

function FlightEngine.new(bypass, eventSys)
    local self = setmetatable({}, FlightEngine)
    self.bypass = bypass
    self.eventSys = eventSys
    self.isEnabled = false
    self.speed = 1.0
    self.mode = "Noclip"
    self.keybind = Enum.KeyCode.X
    self.character = nil
    self.movementMethods = nil
    self.camera = nil
    self.acceleration = 0.2
    self.currentDirection = Vector3.new(0, 0, 0)
    self.targetDirection = Vector3.new(0, 0, 0)
    
    self:_setupEventHandlers()
    return self
end

function FlightEngine:_setupEventHandlers()
    local player = game.Players.LocalPlayer
    player.CharacterAdded:Connect(function(char)
        self.character = char
        self.movementMethods = MovementMethods.new(char, self.bypass, self.eventSys)
        if self.isEnabled then
            self:Enable(self.mode)
        end
    end)
    
    self.eventSys:On("ModeChanged", function(mode)
        self:SetMode(mode)
    end)
end

function FlightEngine:Enable(method)
    if self.isEnabled then
        self:Disable()
    end
    
    self.character = CharacterUtils.GetCharacter()
    if not self.character then
        warn("Character not found")
        return false
    end
    
    self.movementMethods = MovementMethods.new(self.character, self.bypass, self.eventSys)
    self.mode = method or self.mode
    self.camera = workspace.CurrentCamera or workspace:FindFirstChild("Camera")
    
    self.isEnabled = true
    self.eventSys:Fire("FlightStateChanged", true)
    self.eventSys:Fire("StatusChanged", "Flight enabled - " .. self.mode)
    return true
end

function FlightEngine:Disable()
    if not self.isEnabled then
        return
    end
    
    if self.movementMethods then
        self.movementMethods:Cleanup()
    end
    
    if self.character then
        CharacterUtils.SetPlatformStand(self.character, false)
        CharacterUtils.SetCollisions(self.character, true)
        CharacterUtils.UnfreezeCharacter(self.character)
        
        local root = CharacterUtils.GetRootPart(self.character)
        if root then
            root.Velocity = Vector3.new(0, 0, 0)
        end
    end
    
    self.isEnabled = false
    self.eventSys:Fire("FlightStateChanged", false)
    self.eventSys:Fire("StatusChanged", "Flight disabled")
end

function FlightEngine:Toggle()
    if self.isEnabled then
        self:Disable()
    else
        self:Enable()
    end
end

function FlightEngine:SetSpeed(multiplier)
    self.speed = math.clamp(multiplier, 0.1, 50.0)
    self.eventSys:Fire("SpeedChanged", self.speed)
end

function FlightEngine:GetSpeed()
    return self.speed
end

function FlightEngine:SetMode(mode)
    local validModes = {"Noclip", "Physical", "BodyVelocity", "CFrame", "Humanoid"}
    if not table.find(validModes, mode) then
        warn("Invalid mode: " .. tostring(mode))
        return
    end
    
    self.mode = mode
    self.eventSys:Fire("ModeChanged", mode)
    
    if self.isEnabled then
        self:Disable()
        self:Enable(mode)
    end
end

function FlightEngine:GetMode()
    return self.mode
end

function FlightEngine:SetKeybind(key)
    if type(key) == "string" then
        key = Enum.KeyCode[key]
    end
    if key then
        self.keybind = key
        self.eventSys:Fire("KeybindChanged", key)
    end
end

function FlightEngine:GetKeybind()
    return self.keybind
end

function FlightEngine:Update(delta)
    if not self.isEnabled then return end
    
    if not self.character or not self.character.Parent then
        self.character = CharacterUtils.GetCharacter()
        if not self.character then
            self:Disable()
            return
        end
        self.movementMethods = MovementMethods.new(self.character, self.bypass, self.eventSys)
    end
    
    local direction = self:_getMovementDirection()
    if direction.Magnitude < 0.1 then
        direction = self.currentDirection
    else
        self.targetDirection = direction
    end
    
    self.currentDirection = self.currentDirection:Lerp(self.targetDirection, self.acceleration)
    
    local success = self.movementMethods:Execute(
        self.mode,
        delta,
        self.speed,
        self.currentDirection
    )
    
    if not success then
        warn("Movement method failed, attempting fallback")
        self:Disable()
        self:Enable("CFrame")
    end
    
    self.eventSys:Fire("StatusUpdate", {
        mode = self.mode,
        speed = self.speed,
        position = CharacterUtils.GetRootPart(self.character) and 
                   CharacterUtils.GetRootPart(self.character).Position or Vector3.new(0,0,0)
    })
end

function FlightEngine:_getMovementDirection()
    local direction = Vector3.new(0, 0, 0)
    local userInput = game:GetService("UserInputService")
    
    if userInput:IsKeyDown(Enum.KeyCode.W) or userInput:IsKeyDown(Enum.KeyCode.Up) then
        direction = direction + Vector3.new(0, 0, -1)
    end
    if userInput:IsKeyDown(Enum.KeyCode.S) or userInput:IsKeyDown(Enum.KeyCode.Down) then
        direction = direction + Vector3.new(0, 0, 1)
    end
    if userInput:IsKeyDown(Enum.KeyCode.A) or userInput:IsKeyDown(Enum.KeyCode.Left) then
        direction = direction + Vector3.new(-1, 0, 0)
    end
    if userInput:IsKeyDown(Enum.KeyCode.D) or userInput:IsKeyDown(Enum.KeyCode.Right) then
        direction = direction + Vector3.new(1, 0, 0)
    end
    if userInput:IsKeyDown(Enum.KeyCode.Space) then
        direction = direction + Vector3.new(0, 1, 0)
    end
    if userInput:IsKeyDown(Enum.KeyCode.LeftShift) then
        direction = direction + Vector3.new(0, -1, 0)
    end
    
    if direction.Magnitude > 0 then
        direction = direction.Unit
    end
    
    if self.camera then
        local camCF = self.camera.CFrame
        local forward = camCF.LookVector
        local right = camCF.RightVector
        local up = camCF.UpVector
        
        forward = Vector3.new(forward.X, 0, forward.Z).Unit
        right = Vector3.new(right.X, 0, right.Z).Unit
        
        local result = (forward * -direction.Z) + (right * direction.X) + (up * direction.Y)
        if result.Magnitude > 0 then
            result = result.Unit
        end
        return result
    end
    
    return direction
end

-- ============================================================
-- UI/FlightMenu.lua
-- ============================================================
local FlightMenu = {}
FlightMenu.__index = FlightMenu

function FlightMenu.new(engine, eventSys, config)
    local self = setmetatable({}, FlightMenu)
    self.engine = engine
    self.eventSys = eventSys
    self.config = config
    self.window = nil
    self.tab = nil
    self.isVisible = true
    
    self:_createUI()
    self:_setupEventListeners()
    return self
end

function FlightMenu:_createUI()
    local Rayfield = loadstring(game:HttpGet("https://raw.githubusercontent.com/shlexware/Rayfield/main/source.lua"))()
    
    self.window = Rayfield:CreateWindow({
        Name = "Blackbox Flight",
        Icon = 0,
        LoadingTitle = "Blackbox Research",
        LoadingSubtitle = "Flight System v3.0",
        Theme = self.config.uiTheme or "Dark",
        ConfigurationSaving = {
            Enabled = true,
            FileName = "blackbox_flight_ui"
        }
    })
    
    self.tab = self.window:CreateTab("Flight")
    local controlSection = self.tab:CreateSection("Controls")
    
    self.toggle = self.tab:CreateToggle({
        Name = "Flight Mode",
        CurrentValue = false,
        Flag = "FlightToggle",
        Callback = function(state)
            if state then
                self.engine:Enable(self.engine:GetMode())
            else
                self.engine:Disable()
            end
        end
    })
    
    self.speedSlider = self.tab:CreateSlider({
        Name = "Speed Multiplier",
        Range = {0.1, 50},
        Increment = 0.1,
        Suffix = "x",
        CurrentValue = self.engine:GetSpeed(),
        Flag = "SpeedSlider",
        Callback = function(value)
            self.engine:SetSpeed(value)
        end
    })
    
    self.modeDropdown = self.tab:CreateDropdown({
        Name = "Flight Mode",
        Options = {"Noclip", "Physical", "BodyVelocity", "CFrame", "Humanoid"},
        CurrentOption = self.engine:GetMode(),
        Flag = "ModeDropdown",
        Callback = function(option)
            self.engine:SetMode(option)
        end
    })
    
    self.keybindPicker = self.tab:CreateKeybind({
        Name = "Toggle Key",
        CurrentKeybind = self.engine:GetKeybind(),
        Flag = "KeybindPicker",
        Callback = function(key)
            self.engine:SetKeybind(key)
        end
    })
    
    self.statusLabel = self.tab:CreateLabel("Status: Disabled")
    
    local infoSection = self.tab:CreateSection("Info")
    self.infoLabel = self.tab:CreateLabel("Speed: 1.0x | Mode: Noclip")
    
    self.tab:CreateButton({
        Name = "Reset Settings",
        Callback = function()
            self.engine:Disable()
            self.engine:SetSpeed(1.0)
            self.engine:SetMode("Noclip")
            self.engine:SetKeybind(Enum.KeyCode.X)
            self.toggle:Set(false)
            self.speedSlider:Set(1.0)
            self.modeDropdown:Set("Noclip")
            self.keybindPicker:Set(Enum.KeyCode.X)
        end
    })
    
    game:GetService("UserInputService").InputBegan:Connect(function(input)
        if input.KeyCode == Enum.KeyCode.Home and not input.UserInputState == Enum.UserInputState.Begin then
            self:ToggleVisibility()
        end
    end)
end

function FlightMenu:_setupEventListeners()
    self.eventSys:On("FlightStateChanged", function(state)
        self.toggle:Set(state)
        self.statusLabel:Set("Status: " .. (state and "Enabled" or "Disabled"))
    end)
    
    self.eventSys:On("SpeedChanged", function(speed)
        self.speedSlider:Set(speed)
        self:_updateInfo()
    end)
    
    self.eventSys:On("ModeChanged", function(mode)
        self.modeDropdown:Set(mode)
        self:_updateInfo()
    end)
    
    self.eventSys:On("KeybindChanged", function(key)
        self.keybindPicker:Set(key)
    end)
    
    self.eventSys:On("StatusUpdate", function(data)
        self:_updateInfo(data)
    end)
end

function FlightMenu:_updateInfo(data)
    if data then
        self.infoLabel:Set(string.format(
            "Speed: %.1fx | Mode: %s | Pos: %.1f, %.1f, %.1f",
            data.speed,
            data.mode,
            data.position.X,
            data.position.Y,
            data.position.Z
        ))
    else
        self.infoLabel:Set(string.format(
            "Speed: %.1fx | Mode: %s",
            self.engine:GetSpeed(),
            self.engine:GetMode()
        ))
    end
end

function FlightMenu:ToggleVisibility()
    self.isVisible = not self.isVisible
    if self.window then
        self.window:SetVisible(self.isVisible)
    end
end

-- ============================================================
-- Main.lua - Точка входа
-- ============================================================
local function InitializeFlight()
    print("Initializing Blackbox Flight System...")
    
    local eventSys = EventSystem.new()
    local config = ConfigManager:LoadConfig()
    local bypass = BypassManager.new(eventSys)
    local engine = FlightEngine.new(bypass, eventSys)
    local menu = FlightMenu.new(engine, eventSys, config)
    
    engine:SetSpeed(config.speed or 1.0)
    engine:SetMode(config.mode or "Noclip")
    engine:SetKeybind(config.keybind or Enum.KeyCode.X)
    
    game:GetService("RunService").Heartbeat:Connect(function(delta)
        engine:Update(delta)
    end)
    
    game:GetService("UserInputService").InputBegan:Connect(function(input, gameProcessed)
        if gameProcessed then return end
        if input.KeyCode == engine:GetKeybind() then
            engine:Toggle()
        end
    end)
    
    game:GetService("Players").LocalPlayer.OnTeleport:Connect(function()
        ConfigManager:SaveConfig(config)
    end)
    
    local BlackboxFlight = {
        Engine = engine,
        Menu = menu,
        Toggle = function()
            engine:Toggle()
        end,
        SetSpeed = function(speed)
            engine:SetSpeed(speed)
        end,
        SetMode = function(mode)
            engine:SetMode(mode)
        end,
        SetKeybind = function(key)
            engine:SetKeybind(key)
        end
    }
    
    getgenv().BlackboxFlight = BlackboxFlight
    print("Blackbox Flight System loaded successfully")
    print("Press X to toggle flight | Home to toggle UI")
    
    return BlackboxFlight
end

-- Автозапуск
local flight = InitializeFlight()
return flight
