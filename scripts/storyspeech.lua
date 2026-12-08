local HELPERS = require("helpers")
local DIALOG = require("libellus")
local Speech = {}

local storylines = {}
for chapter, lines in pairs(DIALOG) do
  if chapter:match("^ch%d+$") then
    for _, line in ipairs(lines) do
      storylines[line.content] = true
    end
  end
end

function Speech.SetupTalker(talker)
  local Say = talker.Say
  talker.Say = function(self, script, ...)
    -- Identify the original replicated sentence before DST filters its displayed text.
    -- This also covers the player, native pig celebrants, and child voice entities.
    self._libellus_storyspeech = type(script) == "string" and storylines[script] == true
    return Say(self, script, ...)
  end
end

local function IsStorySpeech(widget)
  local target = widget.target
  local talker = target ~= nil and target.components ~= nil and target.components.talker or nil
  return talker ~= nil and talker._libellus_storyspeech == true
end

local function Layout(widget)
  local text = widget.text
  local scale = text:GetScale()
  local screenwidth, screenheight = TheSim:GetScreenSize()
  local margin = HELPERS.STORY_SPEECH_SCREEN_MARGIN
  local paddingx, paddingy = HELPERS.STORY_SPEECH_PADDING_X, HELPERS.STORY_SPEECH_PADDING_Y
  local wrapwidth = math.max(HELPERS.STORY_NPC_FONT_SIZE,
    math.min(HELPERS.STORY_SPEECH_WRAP_WIDTH,
      (screenwidth - 2 * margin) / scale.x - 2 * paddingx))

  if widget._libellus_wrapwidth ~= wrapwidth then
    widget._libellus_wrapwidth = wrapwidth
    text:ResetRegionSize()
    -- A byte-count line budget can hold even one UTF-8 character per line.
    -- Native wrapping measures the actual font and inserts breaks without a height limit.
    text:SetMultilineTruncatedString(widget._libellus_message,
      math.max(1, #widget._libellus_message), wrapwidth, nil, false)
  end

  local width, height = text:GetRegionSize()
  local background = widget._libellus_background
  background:SetSize(width + 2 * paddingx, height + 2 * paddingy)
  background:SetScale(text:GetLooseScale())

  -- Keep both the text and its padding visible when a speaker nears a screen edge.
  local halfwidth, halfheight = (width / 2 + paddingx) * scale.x, (height / 2 + paddingy) * scale.y
  local position = widget:GetPosition()
  widget:SetPosition(
    math.max(halfwidth + margin, math.min(position.x, screenwidth - halfwidth - margin)),
    math.max(halfheight + margin, math.min(position.y, screenheight - halfheight - margin)))
end

function Speech.SetupWidget(widget)
  local SetString = widget.text.SetString
  widget.text.SetString = function(text, message, ...)
    if not IsStorySpeech(widget) then
      return SetString(text, message, ...)
    end

    SetString(text, message, ...)
    text:SetSize(HELPERS.STORY_NPC_FONT_SIZE)
    widget._libellus_message = message or ""
    widget._libellus_wrapwidth = nil
    if widget._libellus_background == nil then
      local Image = require("widgets/image")
      local background = widget:AddChild(Image("images/ui.xml", "white.tex"))
      background:SetTint(unpack(HELPERS.STORY_SPEECH_BACKGROUND_COLOUR))
      background:SetClickable(false)
      background:MoveToBack()
      widget._libellus_background = background
    end
    if #widget._libellus_message > 0 then
      widget._libellus_background:Show()
      Layout(widget)
    else
      widget._libellus_background:Hide()
    end
  end

  local OnUpdate = widget.OnUpdate
  widget.OnUpdate = function(self, ...)
    OnUpdate(self, ...)
    if self._libellus_message ~= nil and #self._libellus_message > 0 then
      -- HUD scale and window size can change while a line is on screen.
      Layout(self)
    end
  end
end

return Speech
