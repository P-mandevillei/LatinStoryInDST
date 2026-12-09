-- Run from the mod root, or with tests/run_lua_tests.py for native pet-leash checks.
LIBELLUS_KING_TEST_HARNESS = true
local H = dofile("tests/king_test.lua")
LIBELLUS_KING_TEST_HARNESS = nil
H.factories.critter_puppy = Prefabs.critter_puppy.fn
local DIALOG, HELPERS = require("libellus"), require("helpers")
local Progress, Selection = require("components/libellusprogress"), require("dialogselection")
local Scene = require("kingscene")
local count = 0
local function equal(a, b) assert(a == b, "expected " .. tostring(b) .. ", got " .. tostring(a)) end
local function test(name, fn)
  H.reset()
  fn()
  count = count+1
  print("PASS " .. name)
end
local function World()
  local player, progress, castle = H.Encounter()
  function TheWorld.Map:GetTileAtPoint() return WORLD_TILES.FOREST end
  for index, spec in ipairs({{"_casa", "casa", "EnsureCasa"},
    {"_farm", "agricola_farm", "EnsureFarm"}, {"_navis", "navis", "EnsureNavis"},
    {"_passer_grove", "passer_grove", "EnsurePasser"}}) do
    local encounter = SpawnPrefab(spec[2])
    encounter.Transform:SetPosition(index*1000, 0, index*1000)
    encounter._libellus_owneruserid = player.userid
    progress[spec[1]] = encounter
    local field = spec[1]
    progress[spec[3]] = function(self) return self[field] end
  end
  local king = SpawnPrefab("pigking")
  king.Transform:SetPosition(100, 0, 100)
  progress._rex = king
  H.advance(0)
  return player, progress, castle, king
end
local function Select(progress, chapter, line)
  assert(Selection.Apply(progress.inst, chapter, line))
  assert(progress:SyncSelectedProgress(), "the selected scene prerequisites should be ready")
end

test("rewinding the last animal-king speech grants both rewards again only after it ends", function()
  local player, progress, _, king = World()
  player.position = king:GetPosition()
  for replay = 1, 2 do
    Select(progress, "ch4", DIALOG.CH4_SEP[2])
    equal(progress._rex_panflute_received, nil)
    equal(progress._rex_bell_received, nil)
    progress:DialogLoop(player)
    H.advance(HELPERS.DIALOG_INTERVAL-.01)
    equal(H.CountPrefab("panflute"), replay-1)
    equal(H.CountPrefab("bell"), replay-1)
    H.advance(.01)
    equal(H.CountPrefab("panflute"), replay)
    equal(H.CountPrefab("bell"), replay)
    assert(progress._rex_panflute_received and progress._rex_bell_received)
  end
end)

test("jumping forward supplies gifts, clears captivity, releases Passer, and prepares Senex", function()
  local player, progress = World()
  Select(progress, "ch5", DIALOG.CH5_SEP[1]+1)
  equal(progress._publius.components.follower:GetLeader(), player)
  assert(progress._casa_cleared and progress._casa._encounter_cleared)
  equal(#progress._casa._soldiers, 0)
  equal(progress._casa._lupa, nil)
  assert(progress._passer_grove._released)
  assert(progress:GetPasser():HasTag("libellus_passer_free"))
  assert(progress:GetPasser()._rex_guided)
  assert(progress:GetSenex().components.sleeper:IsAsleep())
  assert(progress:GetSenex()._ch5_sleep_prepared)
  for _, name in ipairs({"panflute", "bell"}) do
    equal(H.CountPrefab(name), 1)
    for _, ent in pairs(Ents) do
      if ent.prefab == name then
        equal(ent:GetPosition().x, player:GetPosition().x)
        equal(ent:GetPosition().z, player:GetPosition().z)
        assert(ent.name ~= nil)
      end
    end
  end
  progress:SetProgress("ch5", DIALOG.CH5_SEP[2])
  H.advance(0)
  equal(H.CountPrefab("panflute"), 1)
  equal(H.CountPrefab("bell"), 1)
end)

test("rewinding restores dead or displaced NPCs without rebuilding their encounters or supply chest", function()
  local player, progress = World()
  local casa, farm, grove, navis = progress._casa, progress._farm, progress._passer_grove, progress._navis
  casa._supplies_spawned = true
  local chest = SpawnPrefab("treasurechest")
  casa._supplychest = chest
  local walls, trees, soil, ship = H.CountPrefab("wall_stone"), #grove._trees, #farm._soil, navis._ship
  casa:ClearEncounter()
  farm._agricola:Remove()
  navis._senex._shore_home = Vector3(9000, 0, 9000)
  navis._senex.components.health:DoDelta(-navis._senex.components.health.maxhealth)
  Select(progress, "ch2", DIALOG.CH2_SEP[3]+1)
  assert(not casa._encounter_cleared and #casa._soldiers >= 3 and casa._lupa:IsValid())
  assert(farm._agricola:IsValid())
  equal(navis._ship, ship)
  equal(navis._senex._shore_home, nil)
  equal(navis._senex:GetCurrentPlatform(), ship)
  equal(navis._senex.components.sleeper:IsAsleep(), false)
  assert(not grove._released and grove._passer.prefab == "passer")
  equal(H.CountPrefab("wall_stone"), walls)
  equal(#grove._trees, trees)
  equal(#farm._soil, soil)
  equal(casa._supplychest, chest)
  assert(casa._supplies_spawned)
  Select(progress, "ch1", DIALOG.CH1_SEP[2])
  equal(progress._publius.components.follower:GetLeader(), nil)
  equal(progress._publius.persists, true)
end)

test("castle replay replaces dead king and Animi and cancels old stomps without changing another player's progress", function()
  local player, progress, castle = World()
  local _, other = H.Player("other")
  other:SetProgress("ch3", DIALOG.CH3_SEP[2])
  Select(progress, "ch6", DIALOG.CH6_SEP[4])
  assert(H.GiftBell(player, castle))
  local footer, calls = TheWorld.components.bigfooter, 0
  footer.stompTask = player:DoTaskInTime(1, function() calls = calls+1 end)
  local foot = H.Entity()
  foot.Stomp = function() calls = calls+1 end
  foot.components.groundpounder = {DestroyRing = function() calls = calls+1 end}
  Scene.SetupFoot(foot)
  local oldstomp, oldring = foot.Stomp, foot.components.groundpounder.DestroyRing
  for _, guard in ipairs(castle._guards) do guard.components.health:DoDelta(-HELPERS.KING_COURT_HEALTH) end
  castle._king.components.health:DoDelta(-HELPERS.KING_HEALTH)
  local walls = H.CountPrefab("wall_stone")
  Select(progress, "ch6", DIALOG.CH6_SEP[2]+1)
  assert(castle._king:IsValid() and not castle._king.components.health:IsDead())
  equal(#castle._guards, HELPERS.KING_COURT_COUNT)
  for _, guard in ipairs(castle._guards) do
    equal(guard.components.health.currenthealth, HELPERS.KING_COURT_HEALTH)
    assert(not guard.components.kingguard.hostile and not guard.components.kingguard.gathering)
  end
  equal(castle._betrayed, nil)
  equal(castle._king_dead, nil)
  equal(progress._king_defeated, false)
  equal(H.CountPrefab("wall_stone"), walls)
  oldstomp(foot)
  oldring(foot.components.groundpounder)
  H.advance(1.1)
  equal(calls, 0)
  equal(other.chapter, "ch3")
  equal(other.dialog, DIALOG.CH3_SEP[2])
end)

test("forward rescue and reunion restore Lupa and Publilius while rewinding retains ordinary pets", function()
  local player, progress, castle, king = World()
  local ordinary = player.components.petleash:SpawnPetAt(0, 0, 0, "critter_puppy")
  Select(progress, "ch6", DIALOG.CH6_SEP[5])
  assert(progress._king_defeated and castle._king_dead)
  equal(castle._king, nil)
  equal(#castle._guards, 0)
  equal(progress:GetLupa().components.follower:GetLeader(), player)
  assert(player:IsNear(progress:GetLupa(), HELPERS.LUPA_MEETING_DISTANCE))
  local senex = progress:GetSenex()
  assert(senex._shore_home ~= nil)
  equal(senex:GetCurrentPlatform(), nil)
  Select(progress, "ch6", DIALOG.CH6_SEP[7])
  assert(progress._closing_ready)
  equal(H.CountPrefab("publilius"), 1)
  equal(progress._publilius_spoken, false)
  equal(king.components.libelluscelebration.untiltime, nil)
  Select(progress, "ch6", DIALOG.CH6_SEP[9])
  equal(H.CountPrefab("publilius"), 1)
  assert(progress._publilius_spoken and progress._closing_started)
  assert(king.components.libelluscelebration.untiltime ~= nil)
  Select(progress, "ch6", DIALOG.CH6_SEP[6])
  equal(H.CountPrefab("publilius"), 0)
  equal(king.components.libelluscelebration.untiltime, nil)
  assert(ordinary:IsValid() and ordinary.components.follower:GetLeader() == player)
  equal(player.components.petleash:GetNumPetsForPrefab("publilius"), 0)
end)

test("unfinished scene synchronization saves and resumes once without repeating supplied rewards", function()
  local player, progress, castle = World()
  progress.EnsureCastle = function() end
  assert(Selection.Apply(player, "ch6", DIALOG.CH6_SEP[3]))
  equal(progress:SyncSelectedProgress(), false)
  local saved = progress:OnSave()
  assert(saved.selection_sync.castle)
  equal(H.CountPrefab("bell"), 1)
  local restored = Progress(player)
  player.components.libellusprogress = restored
  restored:OnLoad(saved)
  restored._castle = castle
  assert(restored:SyncSelectedProgress())
  equal(restored._selection_sync, nil)
  assert(saved.selection_sync.castle, "save data must remain a snapshot")
  equal(H.CountPrefab("bell"), 1)
  local king = castle._king
  assert(restored:SyncSelectedProgress())
  equal(castle._king, king)
end)

test("every selectable line establishes its prerequisites in both forward and reverse order", function()
  local player, progress, castle = World()
  local choices = {}
  for _, chapter in ipairs(Selection.GetChapterOptions()) do
    for _, line in ipairs(Selection.GetLineOptions(chapter.data)) do
      choices[#choices+1] = {chapter = chapter.data, line = line.data}
    end
  end
  local walls, gifts = H.CountPrefab("wall_stone"), 0
  for _, direction in ipairs({1, -1}) do
    for step = 1, #choices do
      local choice = choices[direction == 1 and step or #choices-step+1]
      local number = tonumber(choice.chapter:sub(3))
      Select(progress, choice.chapter, choice.line)
      equal(progress.chapter, choice.chapter)
      equal(progress.dialog, choice.line)
      equal(progress._publius.components.follower:GetLeader(), number > 1 and player or nil)
      equal(progress._casa._encounter_cleared, number > 2)
      equal(progress._passer_grove._released, number >= 4)
      local defeated = number == 6 and choice.line >= DIALOG.CH6_SEP[5]
      equal(progress._king_defeated, defeated)
      equal(castle._king == nil, defeated)
      equal(#castle._guards, defeated and 0 or HELPERS.KING_COURT_COUNT)
      if number >= 5 then gifts = gifts+1 end
      equal(H.CountPrefab("panflute"), gifts)
      equal(H.CountPrefab("bell"), gifts)
      equal(H.CountPrefab("publilius"), number == 6 and choice.line > DIALOG.CH6_SEP[6] and 1 or 0)
      equal(progress:GetSenex().components.sleeper:IsAsleep(), number == 5 and choice.line <= DIALOG.CH5_SEP[1]+1)
      equal(progress:GetSenex()._shore_home ~= nil, number > 5)
      equal(H.CountPrefab("wall_stone"), walls)
    end
  end
end)

print(count .. " dialogue selector state synchronization tests passed")
