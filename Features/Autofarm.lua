local Autofarm = {}

function Autofarm.Build(Tab, App)
	if App._AutofarmBuilt then
		return App._AutofarmBuilt
	end

	local FarmState = App.State.Autofarm or {}
	FarmState.Type = "Level"
	FarmState.Active = FarmState.Active == true
	FarmState.FlySpeed = math.clamp(tonumber(FarmState.FlySpeed) or 300, 1, 350)
	FarmState.HeightAboveTarget = math.clamp(tonumber(FarmState.HeightAboveTarget) or 20, 5, 50)
	FarmState.Target = nil
	FarmState.InRange = false
	App.State.Autofarm = FarmState

	local RAM = {
		Target = nil,
		CurrentQuest = nil,
		RequiredEnemy = nil,
		Status = "Idle",
		LastSlowAttack = 0,
	}

	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local Player = Players.LocalPlayer
	local QuestManager = App.Modules.QuestManager
	local FarmSection = Tab:Section({ Title = "Autofarm" })
	local StatusParagraph = FarmSection:Paragraph({
		Title = "Status",
		Desc = "Idle",
	})

	local function SetStatus(Status)
		if RAM.Status ~= Status then
			RAM.Status = Status
			StatusParagraph:SetDesc(Status)
		end
	end

	local function GetHoverPosition(MobRoot)
		return MobRoot.Position + Vector3.new(0, FarmState.HeightAboveTarget, 4)
	end

	local function IsValidTarget(Target, RequiredEnemy)
		local Humanoid = Target and Target:FindFirstChildOfClass("Humanoid")
		return Target
			and Target.Parent
			and Target.Name == RequiredEnemy
			and Humanoid
			and Humanoid.Health > 0
	end

	local function GetTarget()
		local RequiredEnemy = QuestManager.GetEnemy()
		if not RequiredEnemy then
			return nil
		end
		if IsValidTarget(RAM.Target, RequiredEnemy) then
			return RAM.Target
		end
		RAM.Target = QuestManager.FindNearestEnemy()
		return RAM.Target
	end

	local function MoveToTarget(Target, DeltaTime)
		local Character = Player.Character
		local Root = Character and Character:FindFirstChild("HumanoidRootPart")
		local MobRoot = Target and Target:FindFirstChild("HumanoidRootPart")
		if not Root or not MobRoot then
			return
		end

		local Destination = GetHoverPosition(MobRoot)
		local Offset = Destination - Root.Position
		local Distance = Offset.Magnitude
		if Distance <= 0.01 then
			return
		end

		local Speed = math.clamp(tonumber(FarmState.FlySpeed) or 300, 1, 350)
		local Travel = math.min(Distance, Speed * math.max(DeltaTime, 0))
		local Position = Root.Position + Offset.Unit * Travel
		Root.CFrame = CFrame.lookAt(Position, MobRoot.Position)
	end

	local function AttackTarget(Target)
		local FastAttack = App.State.FastAttack
		if FastAttack and FastAttack.Active then
			return
		end
		if os.clock() - RAM.LastSlowAttack < 0.65 then
			return
		end

		RAM.LastSlowAttack = os.clock()
		local Ok, Sent, Err = pcall(App.Modules.Hitter.SendHit, Target)
		if not Ok or Sent ~= true then
			SetStatus("AttackError: " .. tostring(Ok and Err or Sent))
		end
	end

	local function Update()
		if not FarmState.Active then
			FarmState.Target = nil
			FarmState.InRange = false
			SetStatus("Idle")
			return
		end

		local Character = Player.Character
		local Root = Character and Character:FindFirstChild("HumanoidRootPart")
		if not Root then
			FarmState.InRange = false
			SetStatus("NoCharacter")
			return
		end

		local Action, Reason = QuestManager.EnsureQuest()
		if Action == "accepted" or Action == "switched"
			or Action == "abandoned_boss" or Action == "abandoned_for_better" then
			RAM.Target = nil
		end

		RAM.CurrentQuest = QuestManager.IsActive() and QuestManager.GetState().QuestName or nil
		RAM.RequiredEnemy = QuestManager.GetEnemy()
		if not RAM.CurrentQuest or not RAM.RequiredEnemy then
			FarmState.Target = nil
			FarmState.InRange = false
			SetStatus("NoQuest: " .. tostring(Reason or "waiting"))
			return
		end

		local Target = GetTarget()
		local MobRoot = Target and Target:FindFirstChild("HumanoidRootPart")
		local Humanoid = Target and Target:FindFirstChildOfClass("Humanoid")
		if not Target or not MobRoot or not Humanoid or Humanoid.Health <= 0 then
			RAM.Target = nil
			FarmState.Target = nil
			FarmState.InRange = false
			SetStatus("NoEnemy: " .. RAM.RequiredEnemy)
			return
		end

		FarmState.Target = Target
		FarmState.InRange = (GetHoverPosition(MobRoot) - Root.Position).Magnitude <= 2
		if FarmState.InRange then
			SetStatus("Attacking: " .. Target.Name)
			AttackTarget(Target)
		else
			SetStatus("Flying to: " .. Target.Name)
		end
	end

	local HeartbeatConnection
	local LastUpdate = 0

	local function StartLoop()
		if HeartbeatConnection then
			return
		end
		HeartbeatConnection = RunService.Heartbeat:Connect(function(DeltaTime)
			if not FarmState.Active then
				return
			end

			if RAM.Target and RAM.Target.Parent then
				local Ok, Err = pcall(MoveToTarget, RAM.Target, DeltaTime)
				if not Ok then
					SetStatus("MovementError: " .. tostring(Err))
				end
			end

			local Now = os.clock()
			if Now - LastUpdate >= 0.1 then
				LastUpdate = Now
				local Ok, Err = pcall(Update)
				if not Ok then
					SetStatus("Error: " .. tostring(Err))
				end
			end
		end)
	end

	local function StopLoop()
		if HeartbeatConnection then
			HeartbeatConnection:Disconnect()
			HeartbeatConnection = nil
		end
		FarmState.Target = nil
		FarmState.InRange = false
	end

	local LevelAutofarm = FarmSection:Toggle({
		Title = "Level Autofarm",
		Value = FarmState.Active,
		Callback = function(Enabled)
			FarmState.Active = Enabled == true
			FarmState.Type = "Level"
			QuestManager.SetEnabled(FarmState.Active)
			if FarmState.Active then
				SetStatus("Starting")
				StartLoop()
			else
				RAM.Target = nil
				RAM.CurrentQuest = nil
				RAM.RequiredEnemy = nil
				QuestManager.Reset()
				StopLoop()
				SetStatus("Idle")
			end
		end,
	})

	local FlySpeed = FarmSection:Slider({
		Title = "Fly speed",
		Desc = "Maximum travel speed (1–350 studs per second).",
		Value = {
			Min = 1,
			Max = 350,
			Default = FarmState.FlySpeed,
		},
		Step = 1,
		Callback = function(Value)
			FarmState.FlySpeed = math.clamp(tonumber(Value) or 300, 1, 350)
		end,
	})

	local HeightAboveTarget = FarmSection:Slider({
		Title = "Height above NPC",
		Desc = "Hover height while following the quest target.",
		Value = {
			Min = 5,
			Max = 50,
			Default = FarmState.HeightAboveTarget,
		},
		Step = 1,
		Callback = function(Value)
			FarmState.HeightAboveTarget = math.clamp(tonumber(Value) or 20, 5, 50)
		end,
	})

	App.ConfigFiles:Register("Autofarm.Enabled", LevelAutofarm, false)
	App.ConfigFiles:Register("Autofarm.FlySpeed", FlySpeed, 300)
	App.ConfigFiles:Register("Autofarm.HeightAboveTarget", HeightAboveTarget, 20)

	local Result = {
		LevelAutofarm = LevelAutofarm,
		FlySpeed = FlySpeed,
		HeightAboveTarget = HeightAboveTarget,
		RAM = RAM,
		Update = Update,
		Stop = function()
			FarmState.Active = false
			QuestManager.SetEnabled(false)
			QuestManager.Reset()
			StopLoop()
			SetStatus("Idle")
		end,
	}

	App._AutofarmBuilt = Result
	return Result
end

return Autofarm
