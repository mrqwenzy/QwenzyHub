local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage:WaitForChild("Modules"):WaitForChild("Net"))
local RegisterHitEvent = Net:RemoteEvent("RegisterHit", true)

local ValidLimbNames = {
	RightUpperArm = true,
	RightLowerArm = true,
	RightHand = true,
	RightUpperLeg = true,
	RightLowerLeg = true,
	RightFoot = true,
	LeftUpperArm = true,
	LeftLowerArm = true,
	LeftHand = true,
	LeftUpperLeg = true,
	LeftLowerLeg = true,
	LeftFoot = true,
	UpperTorso = true,
	LowerTorso = true,
	Torso = true,
	Head = true,
	ModelHitbox = true,
}

local HitThread = coroutine.create(function()
	local Token = tostring(Players.LocalPlayer.UserId):sub(2, 4)
		.. tostring(coroutine.running()):sub(11, 15)

	RegisterHitEvent:FireServer(Token)

	while true do
		local TargetLimb, HitData = coroutine.yield()
		RegisterHitEvent:FireServer(TargetLimb, HitData, nil, Token)
	end
end)

local Started, StartError = coroutine.resume(HitThread)
if not Started then
	warn("[Qwenzy] Could not initialize hit registration: " .. tostring(StartError))
end

local function AddTargetParts(Target, Parts, Seen)
	if typeof(Target) ~= "Instance" then
		return
	end

	if Target:IsA("BasePart") then
		if ValidLimbNames[Target.Name] and not Seen[Target] then
			Seen[Target] = true
			table.insert(Parts, Target)
		end
		return
	end

	if not Target:IsA("Model") then
		return
	end

	for LimbName in pairs(ValidLimbNames) do
		local Part = Target:FindFirstChild(LimbName, true)
		if Part and Part:IsA("BasePart") and not Seen[Part] then
			Seen[Part] = true
			table.insert(Parts, Part)
		end
	end
end

local function SendHit(Target)
	local Parts = {}
	local Seen = {}

	if typeof(Target) == "table" then
		for _, Item in ipairs(Target) do
			AddTargetParts(type(Item) == "table" and Item.Model or Item, Parts, Seen)
		end
	else
		AddTargetParts(Target, Parts, Seen)
	end

	if #Parts == 0 then
		return false, "No supported hit parts found on target."
	end

	for _, Part in ipairs(Parts) do
		RegisterHitEvent:FireServer(Part)
	end

	local PrimaryPart = table.remove(Parts, 1)
	task.wait()

	local Resumed, ResumeError = coroutine.resume(HitThread, PrimaryPart, Parts)
	if not Resumed then
		warn("[Qwenzy] Hit registration failed: " .. tostring(ResumeError))
		return false, tostring(ResumeError)
	end
	return true
end

return {
	SendHit = SendHit,
}
