local CourtBrain = require("brains/kingcourtbrain")
local HELPERS = require("helpers")
local KingGuard = Class(function(self, inst)
  self.inst = inst
  self.offset = {x = 0, z = 0}
  inst.components.combat:SetShouldAggroFn(function(_, target)
    return self.hostile and self:IsStoryTarget(target)
  end)
  local native_targetfn = inst.components.combat.targetfn
  inst.components.combat:SetRetargetFunction(1, function()
    local sleeper = inst.components.sleeper
    if sleeper ~= nil and sleeper:IsInDeepSleep() then return nil, true end
    -- Dragonfly and Bee Queen refresh their native group-target lists here;
    -- their summons and special moves depend on those side effects.
    if self.hostile and native_targetfn ~= nil then native_targetfn(inst) end
    return self:FindTarget(), true
  end)
  inst.components.combat:SetKeepTargetFunction(function(_, target) return self:IsStoryTarget(target) end)
  -- Native area attacks must not kill the king or the escaping Lupa.
  local can_target = inst.components.combat.CanTarget
  inst.components.combat.CanTarget = function(combat, target, ...)
    return target ~= nil and not target:HasTag("libellus_court")
      and can_target(combat, target, ...)
  end
  inst:SetBrain(CourtBrain)
  inst:DoPeriodicTask(1, function() self:Update() end)
end)
function KingGuard:IsStoryTarget(target)
  return target ~= nil and target:IsValid() and target:HasTag("player")
    and target.userid == self.enemyuserid and not target:HasTag("playerghost")
    and not target.loadingprotection and target.components.health ~= nil
    and not target.components.health:IsDead()
end
function KingGuard:FindTarget()
  if not self.hostile then return end
  local sleeper = self.inst.components.sleeper
  if sleeper ~= nil and sleeper:IsInDeepSleep() then return end
  for _, player in ipairs(AllPlayers) do
    if self:IsStoryTarget(player) then return player end
  end
end
function KingGuard:GetDestination()
  if self.followuserid ~= nil then
    local leader = self.inst.components.follower:GetLeader()
    return leader ~= nil and leader:IsValid() and leader:GetPosition() or nil
  end
  if self.escaping then return self.escape end
  if self.gathering then return self.gatherpoint end
  local king = self.inst._castle ~= nil and self.inst._castle._king or nil
  if king ~= nil and king:IsValid() then
    local point = king:GetPosition()
    return Vector3(point.x+self.offset.x, 0, point.z+self.offset.z)
  end
end
function KingGuard:FollowPlayer(player)
  self.followuserid = player.userid
  self.escaping, self.escape, self.gathering, self.gatherpoint, self.hostile = nil, nil, nil, nil, false
  self.inst._libellus_owneruserid = player.userid
  local follower = self.inst.components.follower
  follower:SetLeader(player)
  follower.neverexpire, follower.keepdeadleader, follower.keepleaderduringminigame = true, true, true
  follower:KeepLeaderOnAttacked()
  self.inst.components.combat:DropTarget()
  self.inst.components.locomotor:Stop()
  self.inst:ClearBufferedAction()
  self.inst:AddTag("groundpound_immune")
  self.inst.components.locomotor.runspeed = HELPERS.LUPA_FOLLOW_SPEED
  self.inst:SetBrain(CourtBrain)
end
function KingGuard:GatherForBell(userid)
  local king = self.inst._castle ~= nil and self.inst._castle._king or nil
  if king == nil or not king:IsValid() then return end
  local point = king:GetPosition()
  local dx, dz = self.offset.x, self.offset.z
  local distance = math.sqrt(dx*dx+dz*dz)
  if distance == 0 then dx, dz, distance = 1, 0, 1 end
  self.gatherpoint = Vector3(point.x+dx/distance*HELPERS.KING_COURT_GATHER_RADIUS, 0,
    point.z+dz/distance*HELPERS.KING_COURT_GATHER_RADIUS)
  self.gathering, self.hostile, self.enemyuserid = true, false, userid
  self._native_active = nil
  self.inst.components.combat:DropTarget()
  self.inst:ClearBufferedAction()
  local sleeper = self.inst.components.sleeper
  if sleeper ~= nil and not sleeper:IsInDeepSleep() then sleeper:WakeUp() end
  self.inst:SetBrain(CourtBrain)
end
function KingGuard:IsAtGatherPoint()
  return self.gathering and self.gatherpoint ~= nil
    and self.inst:GetDistanceSqToPoint(self.gatherpoint) <= HELPERS.KING_COURT_ARRIVAL_DISTANCE^2
end
function KingGuard:AttackPlayer(userid)
  self.gathering, self.gatherpoint = nil, nil
  self.hostile, self.enemyuserid = true, userid
  self:Update()
end
function KingGuard:Escape(point)
  self.escaping, self.escape, self.hostile = true, point, false
  self.inst:AddTag("groundpound_immune")
  self.inst.components.combat:DropTarget()
  if self.inst.components.sleeper ~= nil then self.inst.components.sleeper:WakeUp() end
  self.inst:ClearBufferedAction()
  self.inst.components.locomotor.runspeed = 12
  self.inst:SetBrain(CourtBrain)
end
function KingGuard:Update()
  local inst = self.inst
  if inst.components.health:IsDead() then return end
  -- A pending betrayal must not cancel the player's native pan-flute timer.
  local sleeper = inst.components.sleeper
  if sleeper ~= nil and sleeper:IsInDeepSleep() then return end
  if self.hostile then
    if not self._native_active then
      self._native_active = true
      inst:SetBrain(inst._king_native_brain)
      if inst.components.sleeper ~= nil then inst.components.sleeper:WakeUp() end
      if inst.components.knownlocations ~= nil then
        inst.components.knownlocations:RememberLocation("spawnpoint", inst:GetPosition(), false)
      end
    end
    local target = self:FindTarget()
    if target ~= nil then inst.components.combat:SetTarget(target) end
  end
end
function KingGuard:OnSave()
  return {hostile = self.hostile, enemyuserid = self.enemyuserid, offset = self.offset,
    followuserid = self.followuserid,
    gathering = self.gathering,
    gatherpoint = self.gatherpoint ~= nil and {x = self.gatherpoint.x, z = self.gatherpoint.z} or nil,
    escaping = self.escaping, escape = self.escape ~= nil and {x = self.escape.x, z = self.escape.z} or nil}
end
function KingGuard:OnLoad(data)
  if data == nil then return end
  self.hostile, self.enemyuserid = data.hostile, data.enemyuserid
  self.followuserid = data.followuserid
  if self.followuserid ~= nil then self.inst:AddTag("groundpound_immune") end
  self.offset, self.escaping = data.offset or self.offset, data.escaping
  self.gathering = data.gathering
  if data.gatherpoint ~= nil then self.gatherpoint = Vector3(data.gatherpoint.x, 0, data.gatherpoint.z) end
  if data.escape ~= nil then self:Escape(Vector3(data.escape.x, 0, data.escape.z)) end
end
return KingGuard
