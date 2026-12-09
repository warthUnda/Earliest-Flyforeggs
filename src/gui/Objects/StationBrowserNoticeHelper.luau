--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const TweenService = game:GetService("TweenService") :: TweenService

-- Static References --
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const ApexCore = Shared:WaitForChild("Utilities"):WaitForChild("ApexBirds"):WaitForChild("Core") :: Folder

-- Libraries --
const ApexBirdRules = require(ApexCore:WaitForChild("ApexBirdRules"))

-- Configs --
export type NoticeUi = {
	Gui: ScreenGui,
	Notice: TextLabel,
	NoticeStroke: UIStroke,
	NoticeScale: UIScale,
	NoticeGradient: UIGradient,
}

export type NoticeController = {
	Message: (text: string) -> (),
	ClearQueues: () -> (),
}

const POP_TWEEN_INFO = TweenInfo.new(0.24, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

-- Tables --
const StationBrowserNoticeHelper = {}

-- Functions --

-- ============================================================================
-- 1. APEX & STATION NOTICE QUEUE CONTROLLER
-- ============================================================================

--[=[
	Creates the coalesced Apex announcement and station notice banner presenter.
	@param ui NoticeUi references.
	@param player LocalPlayer.
	@param lifetime Owning Janitor.
	@param isStopped Query returning true after script teardown.
	@return NoticeController with Message and ClearQueues callbacks.
]=]
function StationBrowserNoticeHelper.createNoticeController(
	ui: NoticeUi,
	player: Player,
	lifetime: any,
	isStopped: () -> boolean
): NoticeController
	const ApexNotices: { [string]: boolean } = {
		["You stole the Apex egg!"] = true,
		["New Index Discovery!"] = true,
	}
	for _, Zone in ipairs(ApexBirdRules.Zones) do
		ApexNotices[`Apex bird spotted in {Zone.name}!`] = true
	end

	const AnnouncementQueue = {} :: { string }
	const QueuedAnnouncements = {} :: { [string]: boolean }
	local ActiveApex: string? = nil
	local NoticeSerial = 0

	const function ResizeNotice()
		if ActiveApex then
			ui.Notice.AnchorPoint = Vector2.new(0.5, 0.5)
			ui.Notice.Position = UDim2.new(0.5, 0, 0, math.clamp(ui.Gui.AbsoluteSize.Y * 0.14, 58, 110) + 47)
			ui.Notice.Size = UDim2.new(0.9, 0, 0, 94)
		else
			ui.Notice.AnchorPoint = Vector2.new(0.5, 0)
			ui.Notice.Position, ui.Notice.Size = UDim2.new(0.5, 0, 0, 110), UDim2.new(0.9, 0, 0, 70)
		end
	end

	local ShowNextAnnouncement: () -> ()
	const function ShowNotice(TextValue: string, IsApex: boolean)
		NoticeSerial += 1
		const CurrentSerial = NoticeSerial
		lifetime:Remove("NoticeTimer")
		lifetime:Remove("NoticeTween")

		ui.NoticeScale.Scale = if IsApex then 0.86 else 1
		ui.Notice.TextScaled, ui.Notice.TextSize = IsApex, 30
		ui.Notice.TextColor3 = if IsApex then Color3.new(1, 1, 1) else Color3.fromRGB(255, 247, 218)
		ui.NoticeStroke.Color = if IsApex then Color3.new(0, 0, 0) else Color3.fromRGB(47, 30, 18)
		ui.NoticeStroke.Thickness = if IsApex then 3.5 else 2.5
		ui.NoticeGradient.Enabled = IsApex
		ResizeNotice()
		ui.Notice.Text, ui.Notice.Visible = TextValue, true

		if IsApex then
			const PopTween = TweenService:Create(ui.NoticeScale, POP_TWEEN_INFO, { Scale = 1 })
			lifetime:Add(PopTween, "Cancel", "NoticeTween")
			PopTween:Play()
		end

		lifetime:Add(task.delay(if IsApex then 3.6 else 3, function()
			lifetime:RemoveNoClean("NoticeTimer")
			if not isStopped() and CurrentSerial == NoticeSerial then
				ActiveApex = nil
				ui.Notice.Visible = false
				ShowNextAnnouncement()
			end
		end), true, "NoticeTimer")
	end

	ShowNextAnnouncement = function()
		if isStopped() or ui.Notice.Visible then
			return
		end
		const QueueIndex = if player:GetAttribute("OnboardingComplete") == true
			then 1
			else table.find(AnnouncementQueue, "New Index Discovery!")
		if not QueueIndex then
			return
		end
		const NextText = table.remove(AnnouncementQueue, QueueIndex)
		if NextText then
			QueuedAnnouncements[NextText] = nil
			ActiveApex = NextText
			ShowNotice(NextText, true)
		end
	end

	const function Message(TextValue: string)
		if ApexNotices[TextValue] then
			if QueuedAnnouncements[TextValue] or ActiveApex == TextValue then
				return
			end
			if TextValue == "You stole the Apex egg!" and player:GetAttribute("OnboardingComplete") == true then
				if ActiveApex then
					QueuedAnnouncements[ActiveApex] = true
					table.insert(AnnouncementQueue, 1, ActiveApex)
				end
				ActiveApex = TextValue
				ShowNotice(TextValue, true)
				return
			end
			QueuedAnnouncements[TextValue] = true
			const InsertPos = if TextValue == "You stole the Apex egg!" then 1 else #AnnouncementQueue + 1
			table.insert(AnnouncementQueue, InsertPos, TextValue)
			ShowNextAnnouncement()
		else
			if ActiveApex then
				QueuedAnnouncements[ActiveApex] = true
				table.insert(AnnouncementQueue, 1, ActiveApex)
				ActiveApex = nil
			end
			ShowNotice(TextValue, false)
		end
	end

	lifetime:Add(ui.Gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(ResizeNotice))
	lifetime:Add(player:GetAttributeChangedSignal("OnboardingComplete"):Connect(function()
		if ActiveApex and ActiveApex ~= "New Index Discovery!" and player:GetAttribute("OnboardingComplete") ~= true then
			QueuedAnnouncements[ActiveApex] = true
			table.insert(AnnouncementQueue, 1, ActiveApex)
			ActiveApex = nil
			NoticeSerial += 1
			lifetime:Remove("NoticeTimer")
			lifetime:Remove("NoticeTween")
			ui.Notice.Visible = false
		end
		ShowNextAnnouncement()
	end))

	return {
		Message = Message,
		ClearQueues = function()
			table.clear(AnnouncementQueue)
			table.clear(QueuedAnnouncements)
		end,
	}
end

return StationBrowserNoticeHelper
