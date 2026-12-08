-- Run through tests/run_lua_tests.py to exercise the installed game's Text wrapping.
package.path = "./scripts/?.lua;" .. package.path

function Class(base, ctor)
  if ctor == nil then ctor, base = base, nil end
  local class = {_ctor = ctor, _base = base}
  class.__index = class
  return setmetatable(class, {__index = base, __call = function(_, ...)
    local object = setmetatable({}, class)
    ctor(object, ...)
    return object
  end})
end

local function Characters(str)
  local chars = {}
  for char in str:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    chars[#chars + 1] = char
  end
  return chars
end
function string:utf8len() return #Characters(self) end
function string:utf8sub(first, last)
  local chars = Characters(self)
  last = last or #chars
  if first < 0 then first = #chars + first + 1 end
  if last < 0 then last = #chars + last + 1 end
  return table.concat(chars, "", first, math.max(first - 1, last))
end

local Widget = Class(function(self)
  self.scale, self.x, self.y = 1, 0, 0
  self.inst = {entity = {}}
  function self.inst.entity:AddTextWidget() end
  local engine = {message = "", size = 35}
  self.inst.TextWidget = engine
  function engine:SetFont() end
  function engine:SetSize(size) self.size = size end
  function engine:SetColour() end
  function engine:SetString(message) self.message = message end
  function engine:GetString() return self.message end
  function engine:ResetRegionSize() end
  function engine:GetRegionSize()
    local width, lines = 0, 0
    for line in (self.message .. "\n"):gmatch("(.-)\n") do
      width = math.max(width, line:utf8len() * self.size / 2)
      lines = lines + 1
    end
    return width, lines * self.size
  end
end)
function Widget:SetScale(scale) self.scale = scale end
function Widget:GetLooseScale() return self.scale, self.scale, self.scale end
function Widget:GetScale()
  local scale = self.scale * (self.parent ~= nil and self.parent.scale or 1)
  return {x = scale, y = scale, z = scale}
end
function Widget:AddChild(child) child.parent = self; return child end
function Widget:GetPosition() return {x = self.x, y = self.y} end
function Widget:SetPosition(x, y) self.x, self.y = x, y end
package.loaded["widgets/widget"] = Widget

local Text = require("widgets/gametext")
package.loaded["widgets/image"] = function(atlas, texture)
  local image = {atlas = atlas, texture = texture}
  function image:SetTint(...) self.tint = {...} end
  function image:SetClickable(value) self.clickable = value end
  function image:MoveToBack() self.behind = true end
  function image:SetSize(width, height) self.width, self.height = width, height end
  function image:SetScale(x, y) self.scalex, self.scaley = x, y end
  function image:Show() self.visible = true end
  function image:Hide() self.visible = false end
  return image
end

local screenwidth, screenheight = 1920, 1080
TheSim = {GetScreenSize = function() return screenwidth, screenheight end}
local HELPERS, DIALOG = require("helpers"), require("libellus")
local Speech = require("storyspeech")
local function Bubble(message, displayed)
  local widget = Widget()
  widget.text = widget:AddChild(Text("talkingfont", 35))
  widget.target = {x = screenwidth / 2, y = screenheight / 2, components = {}}
  function widget:OnUpdate() self:SetPosition(self.target.x, self.target.y) end
  local talker = {Say = function(self, script, duration)
    widget.text:SetString(displayed or script)
    return duration
  end}
  widget.target.components.talker = talker
  Speech.SetupTalker(talker)
  Speech.SetupWidget(widget)
  widget:OnUpdate()
  assert(talker:Say(message, HELPERS.DIALOG_INTERVAL) == HELPERS.DIALOG_INTERVAL)
  return widget
end
local function Visible(widget)
  local bg, scale = widget._libellus_background, widget.text:GetScale()
  local halfwidth, halfheight = bg.width * scale.x / 2, bg.height * scale.y / 2
  local margin = HELPERS.STORY_SPEECH_SCREEN_MARGIN
  assert(widget.x - halfwidth >= margin - .001)
  assert(widget.x + halfwidth <= screenwidth - margin + .001)
  assert(widget.y - halfheight >= margin - .001)
  assert(widget.y + halfheight <= screenheight - margin + .001)
end
local function Words(str) return (str:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")) end

local count = 0
for chapter, lines in pairs(DIALOG) do
  if chapter:match("^ch%d+$") then
    for _, line in ipairs(lines) do
      local widget = Bubble(line.content)
      local bg, text = widget._libellus_background, widget.text
      assert(text:GetSize() == HELPERS.STORY_NPC_FONT_SIZE)
      assert(Words(text:GetString()) == Words(line.content), line.content)
      local width, height = text:GetRegionSize()
      assert(width <= HELPERS.STORY_SPEECH_WRAP_WIDTH)
      assert(bg.width == width + 2 * HELPERS.STORY_SPEECH_PADDING_X)
      assert(bg.height == height + 2 * HELPERS.STORY_SPEECH_PADDING_Y)
      assert(bg.tint[1] == 0 and bg.tint[2] == 0 and bg.tint[3] == 0 and bg.tint[4] == .75)
      assert(bg.visible and bg.behind and not bg.clickable)
      Visible(widget)
      count = count + 1
    end
  end
end
print("PASS all " .. count .. " story lines retain their full text with native wrapping")

screenwidth, screenheight = 800, 600
local message = DIALOG.ch5[4].content
local widget = Bubble(message)
widget.target.x, widget.target.y = screenwidth, screenheight
widget.text:SetScale(1.4)
widget.scale = .8
widget:OnUpdate()
assert(Words(widget.text:GetString()) == Words(message))
assert(widget._libellus_background.scalex == 1.4)
Visible(widget)
local oldwidth = widget._libellus_wrapwidth
screenwidth = 640
widget:OnUpdate()
assert(widget._libellus_wrapwidth < oldwidth)
assert(Words(widget.text:GetString()) == Words(message))
Visible(widget)
widget.target.x, widget.target.y = 0, 0
widget:OnUpdate()
Visible(widget)
print("PASS wrapping, panel scale, and edge placement follow HUD and window changes")

local ordinary = Bubble("Ordinary gameplay speech")
assert(ordinary.text:GetSize() == 35)
assert(ordinary.text:GetString() == "Ordinary gameplay speech")
assert(ordinary._libellus_background == nil)
print("PASS ordinary speech keeps native appearance")

local filtered = Bubble(DIALOG.ch1[1].content, "Filtered story sentence")
assert(filtered._libellus_background ~= nil)
assert(filtered.text:GetString() == "Filtered story sentence")
print("PASS styling identifies replicated speech before local filtering")
