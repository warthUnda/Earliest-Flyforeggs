--!strict
--!native
--!optimize 2

-- Configs --
const UPRIGHT_FRAME = CFrame.Angles(math.pi * 0.5, 0, 0)

export type SavedJointState = {
	transform: CFrame,
	fixed: any,
	pose: any,
}

-- Tables --
const PilotPoseIkHelper = {
	UPRIGHT_FRAME = UPRIGHT_FRAME,
}

-- Functions --
-- ============================================================================
-- 1. AVATAR LIMB IK CONTROLS & R6 RIGID AIMING
-- ============================================================================

--[=[
	Writes `Transform`, `PilotPoseTransform`, and `PilotPoseFixed` onto a character Motor6D or AnimationConstraint.
	@param Joint any -- Motor6D or AnimationConstraint instance.
	@param NextTransform CFrame -- Target local joint transform.
]=]
function PilotPoseIkHelper.setJointTransform(Joint: any, NextTransform: CFrame)
	Joint.Transform = NextTransform
	Joint:SetAttribute("PilotPoseTransform", NextTransform)
	Joint:SetAttribute("PilotPoseFixed", true)
end

const function RelativePartFrame(TargetPart: BasePart, RootPart: BasePart, JointsByPart: { [BasePart]: any }): CFrame
	if TargetPart == RootPart then
		return CFrame.identity
	end
	const AttachedJoint = JointsByPart[TargetPart]
	if AttachedJoint and AttachedJoint.Part0 then
		return RelativePartFrame(AttachedJoint.Part0, RootPart, JointsByPart)
			* AttachedJoint.C0
			* AttachedJoint.Transform
			* AttachedJoint.C1:Inverse()
	end
	return RootPart.CFrame:ToObjectSpace(TargetPart.CFrame)
end

--[=[
	Attaches R15 `IKControl`s (or aims R6 rigid limbs) toward `PilotLeft/RightGrip` and `PilotLeft/RightFoot` attachments.
	@param Character Model -- Pilot character model.
	@param Humanoid Humanoid -- Pilot Humanoid.
	@param RootPart BasePart -- Pilot `HumanoidRootPart`.
	@param VisualModel Model -- Mounted sled or glider visual model.
	@param JointsByName { [string]: any } -- Character joints keyed by `Part1.Name`.
	@param JointsByPart { [BasePart]: any } -- Character joints keyed by `Part1`.
	@param SavedJoints { [Instance]: SavedJointState } -- Original joint snapshot map.
	@return { IKControl } -- Created `IKControl` instances to destroy on pose teardown.
]=]
function PilotPoseIkHelper.bindLimbTargets(
	Character: Model,
	Humanoid: Humanoid,
	RootPart: BasePart,
	VisualModel: Model,
	JointsByName: { [string]: any },
	JointsByPart: { [BasePart]: any },
	SavedJoints: { [Instance]: SavedJointState }
): { IKControl }
	const CreatedControls = {} :: { IKControl }
	for _, Side: string in ipairs({ "Left", "Right" }) do
		for _, LimbKind: string in ipairs({ "Grip", "Foot" }) do
			const TargetAttachment = VisualModel:FindFirstChild("Pilot" .. Side .. LimbKind, true)
			if not TargetAttachment or not TargetAttachment:IsA("Attachment") then
				continue
			end
			const IsArm = LimbKind == "Grip"
			const FirstName = Side .. (if IsArm then "UpperArm" else "UpperLeg")
			const MidName = Side .. (if IsArm then "LowerArm" else "LowerLeg")
			const EndName = Side .. (if IsArm then "Hand" else "Foot")
			const FirstPart = Character:FindFirstChild(FirstName)
			const EndPart = Character:FindFirstChild(EndName)

			if FirstPart and FirstPart:IsA("BasePart") and EndPart and EndPart:IsA("BasePart") then
				for _, ChainName: string in ipairs({ FirstName, MidName, EndName }) do
					const ChainJoint = JointsByName[ChainName]
					if ChainJoint and SavedJoints[ChainJoint] then
						ChainJoint.Transform = CFrame.identity
						ChainJoint:SetAttribute("PilotPoseFixed", false)
						ChainJoint:SetAttribute("PilotPoseTransform", nil)
					end
				end

				const Control = Instance.new("IKControl")
				Control.Name = "Pilot" .. Side .. LimbKind
				Control.Type = Enum.IKControlType.Position
				Control.ChainRoot, Control.EndEffector, Control.Target = FirstPart, EndPart, TargetAttachment
				Control.SmoothTime, Control.Priority = 0, 10
				Control.Parent = Humanoid
				table.insert(CreatedControls, Control)
			else
				const RigidJoint = JointsByName[Side .. (if IsArm then " Arm" else " Leg")]
				if RigidJoint and RigidJoint.Part0 and RigidJoint.Part1 then
					const ParentFrame = RelativePartFrame(RigidJoint.Part0, RootPart, JointsByPart)
					const LocalTarget = ParentFrame:PointToObjectSpace(
						RootPart.CFrame:PointToObjectSpace(TargetAttachment.WorldPosition)
					)
					const AimVector = LocalTarget - RigidJoint.C0.Position
					if AimVector.Magnitude > 0.001 then
						const ReferenceUp = if math.abs(AimVector.Unit.Y) > 0.99 then Vector3.zAxis else Vector3.yAxis
						const PosedFrame = CFrame.new(RigidJoint.C0.Position)
							* CFrame.lookAt(Vector3.zero, AimVector, ReferenceUp)
							* UPRIGHT_FRAME
							* RigidJoint.C1.Rotation
						PilotPoseIkHelper.setJointTransform(RigidJoint, RigidJoint.C0:Inverse() * PosedFrame)
					end
				end
			end
		end
	end
	return CreatedControls
end

return table.freeze(PilotPoseIkHelper)
