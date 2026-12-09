local HELPERS = require("helpers")

local function Populate(inst)
  if inst._populated then return end
  local point = inst:GetPosition()
  local dx, dz = inst._grove_dx or 0, inst._grove_dz or 1
  -- Recheck after deferred spawning before changing any existing resources.
  if not HELPERS.CanPreparePasserSite(point, dx, dz) then inst:Remove(); return end
  local center = HELPERS.GetPasserClearing(point, dx, dz)
  for _, ent in ipairs(HELPERS.GetPasserClearingEntities(center)) do ent:Remove() end
  inst._populated = true
  inst._passer = SpawnPrefab("passer")
  if inst._passer ~= nil then
    inst._passer.Transform:SetPosition(point:Get())
    inst._passer:FacePoint(point.x - dx, 0, point.z - dz)
    inst._passer._grove = inst
  end
  -- Nine rows of nine trees fill the 27-unit square with room to walk between.
  for x = -12, 12, 3 do
    for z = -12, 12, 3 do
      local tree = SpawnPrefab("passer_burnt_tree")
      if tree ~= nil then
        tree.Transform:SetPosition(center.x + x, 0, center.z + z)
        table.insert(inst._trees, tree)
      end
    end
  end
end

local function FreePasser(inst, cage)
  if inst._released or inst._passer ~= cage then return false end
  local bird = SpawnPrefab("passer_free")
  if bird == nil then return false end
  bird.Transform:SetPosition(cage.Transform:GetWorldPosition())
  bird._grove = inst
  local point = inst:GetPosition()
  local dx, dz = inst._grove_dx or 0, inst._grove_dz or 1
  local center = HELPERS.GetPasserClearing(point, dx, dz)
  local distance = HELPERS.PASSER_GROVE_SIZE / 2 + HELPERS.PASSER_GROVE_LANDING_MARGIN
  bird._flight_target = Vector3(center.x - dx * distance, 0, center.z - dz * distance)
  inst._passer, inst._released = bird, true
  -- The encounter belongs to its story player even if a friend hammers it.
  for _, player in ipairs(AllPlayers) do
    local progress = player.components.libellusprogress
    if progress ~= nil then progress:OnPasserFreed(inst) end
  end
  return true
end

local function fn()
  local inst = CreateEntity()
  inst.entity:AddTransform()
  inst.entity:AddNetwork()
  inst:AddTag("NOBLOCK")
  inst:AddTag("NOCLICK")
  inst.entity:SetPristine()
  if not TheWorld.ismastersim then return inst end
  inst._trees = {}
  inst.FreePasser = FreePasser
  inst.ResetForSelection = function(inst, released)
    Populate(inst)
    if not inst:IsValid() then return false end
    if inst._passer ~= nil and inst._passer:IsValid() then inst._passer:Remove() end
    local bird = SpawnPrefab(released and "passer_free" or "passer")
    inst._passer, inst._released = bird, released
    if bird == nil then return false end
    bird._grove = inst
    local point = inst:GetPosition()
    if released then
      local dx, dz = inst._grove_dx or 0, inst._grove_dz or 1
      local center = HELPERS.GetPasserClearing(point, dx, dz)
      local distance = HELPERS.PASSER_GROVE_SIZE / 2 + HELPERS.PASSER_GROVE_LANDING_MARGIN
      point = Vector3(center.x - dx * distance, 0, center.z - dz * distance)
      bird._flight_target, bird._arrived = point, true
    end
    bird.Transform:SetPosition(point:Get())
    return true
  end
  inst.OnSave = function(inst, data)
    data.owneruserid, data.populated = inst._libellus_owneruserid, inst._populated
    data.dx, data.dz = inst._grove_dx, inst._grove_dz
    data.released = inst._released
    data.trees = {}
    local refs = {}
    if inst._passer ~= nil and inst._passer:IsValid() then
      data.passer = inst._passer.GUID
      table.insert(refs, data.passer)
    end
    for _, tree in ipairs(inst._trees) do
      if tree:IsValid() then table.insert(data.trees, tree.GUID); table.insert(refs, tree.GUID) end
    end
    return refs
  end
  inst.OnLoad = function(inst, data)
    if data ~= nil then
      inst._libellus_owneruserid, inst._populated = data.owneruserid, data.populated
      inst._grove_dx, inst._grove_dz = data.dx, data.dz
      inst._released = data.released
    end
  end
  inst.OnLoadPostPass = function(inst, ents, data)
    if data == nil then return end
    inst._passer = data.passer ~= nil and ents[data.passer] ~= nil and ents[data.passer].entity or nil
    if inst._passer ~= nil then inst._passer._grove = inst end
    for _, guid in ipairs(data.trees or {}) do
      if ents[guid] ~= nil then table.insert(inst._trees, ents[guid].entity) end
    end
  end
  inst:DoTaskInTime(0, Populate)
  return inst
end

return Prefab("passer_grove", fn, nil, {"passer", "passer_burnt_tree"})
