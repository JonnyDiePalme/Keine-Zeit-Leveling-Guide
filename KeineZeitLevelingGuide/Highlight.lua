local ADDON, ns = ...
local TR = ns.TR

-- Quest Mobs hervorheben: Symbol mit Fortschritt ueber der Namensplakette,
-- und alleine automatisch ein Totenkopf auf das Ziel.

local marks = {}
-- 20.1b (FEH 13:27, Sascha: Markieren geht in 20.0 Era nicht): Zaehler fuer die Zeile MARKE im Test Log. Der Code hier
-- ist seit 19.33 gleich, darum zeigt die Zeile, woran es im Spiel liegt (Schalter, Plaketten, Questie Mobs, Blizzard)
local diag = { mob = 0, giver = 0, raid = 0, raidErr = nil, giverName = nil, cmp = {} }
local V_CMP_MAX = 6

-- Fortschritt der Aufgabe, z.B. "1/7"
local function Count(info)
  local q = ns.logProgress and ns.logProgress[info.qid]
  if not q then return "" end
  for _, o in ipairs(q.objs) do
    if o.text and info.obj and o.text:find(info.obj, 1, true) then
      local a, b = o.text:match("(%d+)%s*/%s*(%d+)")
      if a then return a .. "/" .. b end
    end
  end
  return ""
end

-- 20.2 (P11, Sascha: Markieren geht nur manchmal): Erkennung zuerst ueber die NPC Nummer aus der GUID (wie Questie), der
-- Name nur als Rueckfall. Namen koennen im Kampf geheim sein (1.15.9) oder anders geschrieben als bei Questie.
-- Was lesbar war, merkt sich die Plakette (beim naechsten Mal geht es auch, wenn der Wert gerade geheim ist)
local function NpcOf(unit)
  local okG, g = pcall(UnitGUID, unit)
  g = okG and ns.Plain(g) or nil
  if type(g) ~= "string" then return nil end
  local t, _, _, _, _, id = strsplit("-", g)
  if t == "Creature" or t == "Vehicle" then return tonumber(id) end
end
local plateNpc, plateName = {}, {}
local function Ident(unit)
  local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit(unit)
  local id = NpcOf(unit)
  local okN, n = pcall(UnitName, unit)
  local name = okN and ns.Plain(n) or nil
  if plate then
    if id then plateNpc[plate] = id else id = plateNpc[plate] end
    if name then plateName[plate] = name else name = plateName[plate] end
  end
  return id, name
end
local function Info(unit)
  if not (ns.db and ns.db.markMobs ~= false and (ns.objMobs or ns.objMobIds)) then return end
  local okD, dead = pcall(UnitIsDead, unit)
  if okD and ns.Plain(dead) then return end
  local okP, pl = pcall(UnitIsPlayer, unit)
  if okP and ns.Plain(pl) then return end
  local id, name = Ident(unit)
  return (id and ns.objMobIds and ns.objMobIds[id]) or (name and ns.objMobs and ns.objMobs[name])
end

-- Marker sind eigene Frames an UIParent, die jedes Bild der Plakette hinterher geschoben werden. 1.2h: ist die Lage der
-- Plakette geheim, wird der Marker per SetPoint an die Plakette gehaengt (ns.MARK_ANCHOR, Rueckfall). Die UNKNOWN Sperre
-- von frueher kam nicht von hier, sondern vom Kampflog (1.1 P57)
ns.MARK_ANCHOR = true
local follow = {}
local mover = CreateFrame("Frame", nil, UIParent)
mover:SetScript("OnUpdate", function()
  local us = UIParent:GetEffectiveScale()
  for m in pairs(follow) do
    -- versteckte Marker nicht jedes Bild nachfuehren (spart Zeit und Muell)
    if not m:IsShown() then
      -- nichts
    else
    local plate = m.plate
    local ok, x, y = false, nil, nil
    -- okVis: true sichtbar, false versteckt, nil unbekannt (geheim)
    local okVis
    if plate then
      local okV, vis = pcall(plate.IsVisible, plate)
      if okV then okVis = ns.Plain(vis) end
      if okVis == true then ok, x, y = pcall(plate.GetCenter, plate) end
    end
    x, y = ns.Plain(x), ns.Plain(y)
    if ok and type(x) == "number" and type(y) == "number" then
      local okS, ps = pcall(plate.GetEffectiveScale, plate)
      ps = okS and ns.Plain(ps) or us
      local okH, h = pcall(plate.GetHeight, plate)
      h = okH and ns.Plain(h) or 20
      m:ClearAllPoints()
      m:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", x * ps / us, (y + h / 2) * ps / us + (m.dy or 2))
      m.anch = nil
      m:SetAlpha(1)
    elseif plate and ns.MARK_ANCHOR and not (okVis == false) then
      -- 1.2h (P65, K 15:56, Log "Treffer Geber 14, Symbol 0"): auf Forever ist die Lage der Plakette geheim (GetCenter gibt
      -- geheime Werte). Dann den Marker an die Plakette ANHAENGEN (SetPoint auf die Plakette): das Spiel setzt ihn selbst
      -- an die richtige Stelle, ohne dass wir geheime Werte lesen oder vergleichen. Der Marker bleibt unser eigener Frame
      if m.anch ~= plate then
        local okA = pcall(m.ClearAllPoints, m) and pcall(m.SetPoint, m, "BOTTOM", plate, "TOP", 0, m.dy or 2)
        m.anch = okA and plate or false
        if okA then diag.anch = (diag.anch or 0) + 1 end
        if not okA and ns.TestLog and not ns.markAnchorSaid then ns.markAnchorSaid = true; ns.TestLog("MARKE", "Anhaengen an Plakette geht nicht") end
      end
      m:SetAlpha(m.anch and 1 or 0)
    else
      m:SetAlpha(0)
    end
    end
  end
end)
local function Follow(m, plate, dy)
  m.plate, m.dy = plate, dy
  follow[m] = true
end

-- 1.1 (S Wunsch 06.11.: "Symbole ueber Questgebern und Mobs groesser und deutlicher"): Groesse als Faktor, Einstellung
-- db.markScale (Standard MARK_SCALE), dazu Mob Symbole mit dunklem Rand
-- 1.1 (P51, S Bild 12:49 "immer noch zu klein"): Standard 2.5, Schrift groesser. Einstellung Groesse der Symbole
local MARK_SCALE = 2.5
ns.MARK_SCALE_BIG = 3.5
ns.MARK_SCALE_STD = MARK_SCALE
local function MarkScale() return (ns.db and tonumber(ns.db.markScale)) or MARK_SCALE end
-- 1.3n (P95, S 14:27 "Marker ueber dem Questgeber zu gross"): eigener Regler nur fuer den Questgeber Marker, Faktor auf
-- MarkScale. 1.0 = Groesse bis 1.3m, Standard die Haelfte. Neuer Schluessel db.giverMarkScale, darum gilt der neue
-- Standard fuer alle, die noch nichts eingestellt haben
ns.GIVER_MARK_MIN, ns.GIVER_MARK_MAX, ns.GIVER_MARK_STD = 0.2, 2, 0.5
local function GiverScale()
  local f = ns.db and tonumber(ns.db.giverMarkScale) or ns.GIVER_MARK_STD
  return MarkScale() * math.max(ns.GIVER_MARK_MIN, math.min(ns.GIVER_MARK_MAX, f))
end
local function GetMark(plate)
  local m = marks[plate]
  if not m then
    m = CreateFrame("Frame", nil, UIParent)
    m:SetSize(24, 24)
    m:SetScale(MarkScale())
    m.back = m:CreateTexture(nil, "BACKGROUND")
    m.back:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    m.back:SetPoint("CENTER")
    m.back:SetSize(30, 30)
    m.back:SetVertexColor(0, 0, 0, 0.6)
    Follow(m, plate, 2)
    m:SetFrameStrata("HIGH")
    m.icon = m:CreateTexture(nil, "OVERLAY")
    m.icon:SetAllPoints()
    m.icon:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon")
    m.text = m:CreateFontString(nil, "OVERLAY", ns.FontName("GameFontNormalLarge"))
    m.text:SetPoint("LEFT", m, "RIGHT", 0, 0)
    m.text:SetTextColor(1, 0.82, 0)
    marks[plate] = m
  end
  return m
end

local function UpdatePlate(unit)
  local plate = C_NamePlate.GetNamePlateForUnit(unit)
  if not plate then return end
  local info = Info(unit)
  if info then
    diag.mob = diag.mob + 1
    local m = GetMark(plate)
    m.text:SetText(Count(info))
    m:Show()
  elseif marks[plate] then
    marks[plate]:Hide()
  end
end

------------------------------------------------------------
-- Questgeber, zu dem das Addon gerade schickt, gross markieren
------------------------------------------------------------
local giverMarks = {}
local CIRCLE = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"

-- Name und Art (turnin, quest, beides) des aktuellen Questgebers
local function CurrentGiver()
  if not ns.db or ns.db.markGiver == false then return end
  -- optimierte Route: nur der NPC vom aktuellen Schritt (Annehmen oder Abgeben), sonst keiner
  if ns.db.optMode then
    local opt = ns.db.opt
    local st = opt and opt.steps and opt.steps[opt.idx or 1]
    if not st then return end
    local acc, turn, who, npc
    for _, a in ipairs(st.acts or {}) do
      if (a.k == "A" or a.k == "T") and not (ns.OptActDone and ns.OptActDone(a)) then
        if a.k == "A" then acc = true else turn = true end
        who, npc = who or a.who, npc or a.npc
      end
    end
    if not who then return end
    local name = ns.NpcName and ns.NpcName(npc, who) or who
    return name, (acc and turn) and "both" or (turn and "turnin" or "quest"), tonumber(npc)
  end
  local mapID = ns.PlayerMap and ns.PlayerMap()
  if not mapID then return end
  local pos = C_Map.GetPlayerMapPosition(mapID, "player")
  if not pos then return end
  local px, py = pos:GetXY()
  local hub = ns.PendingHub and ns.PendingHub(mapID, px, py)
  local function Both(npc)
    local a, b
    for _, e in ipairs((ns.qEnds and ns.qEnds[mapID]) or {}) do if e.npc == npc then a = true end end
    for _, e in ipairs((ns.qStarts and ns.qStarts[mapID]) or {}) do if e.npc == npc then b = true end end
    return a and b
  end
  if hub and hub.hub and hub.hub.npc then
    return hub[3], Both(hub.hub.npc) and "both" or (hub.turnin and "turnin" or "quest")
  end
  local route = ns.GetRoute(mapID)
  local p = route and route[ns.db.progress[mapID] or 1]
  local t = p and p.tags
  if not t then return end
  local tu = type(t.turnin) == "table" and t.turnin
  local qu = type(t.quest) == "table" and t.quest.npc and t.quest
  if tu and qu then return tu[3], "both" end
  if tu then return tu[3], "turnin" end
  if qu then return qu[3], "quest" end
end
ns.CurrentGiver = CurrentGiver

-- 1.3a (P83, S 23:57 Bild: "das Symbol gerne als etwas anderes, etwas auffaelliger", K 00:06: nur der Geber vom aktuellen
-- Schritt, eigenes Symbol klar anders als das gelbe "!" vom Spiel, gross, leicht pulsierend, Groesse als Einstellung,
-- Annehmen und Abgeben in eigenen Farben): leuchtender Ring mit Raute in der Mitte, darueber ein huepfender Winkel nach
-- unten, darunter das Wort (Annehmen, Abgeben). Alles aus einfachen Flaechen gebaut, kein Bild vom Spiel. Der Ring pulsiert
-- (Helligkeit und Groesse). Farben je Art in ns.MARK_COL, Groesse ueber db.markScale wie bisher
ns.MARK_COL = {
  quest  = { 1, 0.82, 0.1 },   -- Annehmen: gold
  turnin = { 0.25, 1, 0.35 },  -- Abgeben: gruen
  both   = { 1, 0.55, 0.1 },   -- beides: orange Ring, Raute gold, Winkel gruen
}
local WHITE = "Interface\\Buttons\\WHITE8X8"
local function Bar(m, layer, w, h)
  local t = m:CreateTexture(nil, layer)
  t:SetTexture(WHITE)
  t:SetSize(w, h)
  return t
end
local function Rot(t, r) if t.SetRotation then pcall(t.SetRotation, t, r) end end
local function GetGiverMark(plate)
  local m = giverMarks[plate]
  if m then return m end
  m = CreateFrame("Frame", nil, UIParent)
  m:SetSize(56, 56)
  m:SetScale(GiverScale())
  Follow(m, plate, 10)
  m:SetFrameStrata("HIGH")
  -- Leuchten aussen (pulsiert), dunkler Ring innen, Raute in der Mitte
  m.glow = m:CreateTexture(nil, "BACKGROUND")
  m.glow:SetTexture(CIRCLE)
  m.glow:SetSize(56, 56)
  m.glow:SetPoint("CENTER")
  m.inner = m:CreateTexture(nil, "BORDER")
  m.inner:SetTexture(CIRCLE)
  m.inner:SetSize(40, 40)
  m.inner:SetPoint("CENTER")
  m.inner:SetVertexColor(0, 0, 0, 0.8)
  m.dia = Bar(m, "ARTWORK", 18, 18)
  m.dia:SetPoint("CENTER")
  Rot(m.dia, math.pi / 4)
  m.diaIn = Bar(m, "OVERLAY", 8, 8)
  m.diaIn:SetPoint("CENTER")
  Rot(m.diaIn, math.pi / 4)
  m.diaIn:SetVertexColor(1, 1, 1, 0.9)
  -- Winkel nach unten ueber dem Ring (zwei Balken als V)
  m.vL = Bar(m, "OVERLAY", 22, 6)
  m.vL:SetPoint("BOTTOM", m, "TOP", -7, 6)
  Rot(m.vL, -0.7)
  m.vR = Bar(m, "OVERLAY", 22, 6)
  m.vR:SetPoint("BOTTOM", m, "TOP", 7, 6)
  Rot(m.vR, 0.7)
  -- Wort unter dem Ring
  m.label = m:CreateFontString(nil, "OVERLAY", ns.FontName and ns.FontName("GameFontNormal") or "GameFontNormal")
  m.label:SetPoint("TOP", m, "BOTTOM", 0, -1)
  m.label:SetShadowOffset(1, -1)
  if m.CreateAnimationGroup then
    -- ganzer Marker huepft leicht
    local ag = m:CreateAnimationGroup()
    local up = ag:CreateAnimation("Translation")
    up:SetOffset(0, 6); up:SetDuration(0.5); up:SetOrder(1)
    local down = ag:CreateAnimation("Translation")
    down:SetOffset(0, -6); down:SetDuration(0.5); down:SetOrder(2)
    ag:SetLooping("REPEAT")
    m.anim = ag
  end
  if m.glow.CreateAnimationGroup then
    -- Ring pulsiert (heller und etwas groesser, dann zurueck)
    local pg = m.glow:CreateAnimationGroup()
    local a1 = pg:CreateAnimation("Alpha")
    a1:SetFromAlpha(0.55); a1:SetToAlpha(1); a1:SetDuration(0.6); a1:SetOrder(1)
    local a2 = pg:CreateAnimation("Alpha")
    a2:SetFromAlpha(1); a2:SetToAlpha(0.55); a2:SetDuration(0.6); a2:SetOrder(2)
    if pg.CreateAnimation then
      local okS, sc = pcall(pg.CreateAnimation, pg, "Scale")
      if okS and sc and sc.SetScale then
        pcall(sc.SetScale, sc, 1.15, 1.15); sc:SetDuration(0.6); sc:SetOrder(1)
        local okS2, sc2 = pcall(pg.CreateAnimation, pg, "Scale")
        if okS2 and sc2 and sc2.SetScale then pcall(sc2.SetScale, sc2, 1 / 1.15, 1 / 1.15); sc2:SetDuration(0.6); sc2:SetOrder(2) end
      end
    end
    pg:SetLooping("REPEAT")
    m.pulse = pg
  end
  giverMarks[plate] = m
  return m
end

-- Farben und Wort je Art setzen
local function StyleGiver(m, kind)
  m:SetScale(GiverScale()) -- Einstellung Groesse gilt sofort, auch fuer schon gebaute Marker
  local C = ns.MARK_COL
  local ring = C[kind] or C.quest
  local dia = (kind == "both") and C.quest or ring
  local vee = (kind == "both") and C.turnin or ring
  m.glow:SetVertexColor(ring[1], ring[2], ring[3], 0.95)
  m.dia:SetVertexColor(dia[1], dia[2], dia[3], 1)
  m.vL:SetVertexColor(vee[1], vee[2], vee[3], 1)
  m.vR:SetVertexColor(vee[1], vee[2], vee[3], 1)
  m.label:SetText(kind == "both" and TR"Annehmen + Abgeben" or (kind == "turnin" and TR"Abgeben" or TR"Annehmen"))
  m.label:SetTextColor(ring[1], ring[2], ring[3])
end

-- 1.5.00107 (A513/A514, S: im Spiel kommt immer wieder "Raidsymbole setzen wird unterdrueckt", Log 02.12. blockiert 4 mal
-- SetRaidTarget, Orc Hexer, ohne Makro): Symbol nur noch, wenn es sicher erlaubt ist: allein, nicht im Kampf (auch der Spieler
-- nicht), die Einheit darf ein Symbol tragen. Nach dem Setzen kurz nachsehen: hat das Spiel es nicht gesetzt (unterdrueckt),
-- zaehlt das, nach 2 Mal setzen wir in dieser Sitzung keine Symbole mehr (die Meldung kommt dann hoechstens 2 Mal).
-- Uebersprungen kommt als Zeile MARKE ins Test Log, je Grund hoechstens einmal pro Minute
local raidAus, raidFehl, raidSkipAt = false, 0, {}
local function RaidSkip(why)
  local now = GetTime and GetTime() or 0
  if now - (raidSkipAt[why] or -999) < 60 then return end
  raidSkipAt[why] = now
  if ns.TestLog then ns.TestLog("MARKE", "Ziel Symbol uebersprungen: " .. why) end
end
local function RaidOk(unit)
  if ns.db and ns.db.raidIcons == false then return false end
  if raidAus then RaidSkip("in dieser Sitzung aus, das Spiel hat es unterdrueckt"); return false end
  if IsInGroup and IsInGroup() then return false end
  if InCombatLockdown and InCombatLockdown() then RaidSkip("Kampf"); return false end
  if UnitAffectingCombat then
    local okC, c = pcall(UnitAffectingCombat, "player")
    if okC and not (issecretvalue and issecretvalue(c)) and c then RaidSkip("Kampf"); return false end
  end
  if CanBeRaidTarget then
    local okR, can = pcall(CanBeRaidTarget, unit)
    if okR and not (issecretvalue and issecretvalue(can)) and not can then RaidSkip("Einheit darf kein Symbol tragen"); return false end
  end
  return true
end
local function RaidSet(unit, idx)
  local okG, guid = pcall(UnitGUID, unit)
  local ok, err = ns.Api.Prot("SetRaidTarget", SetRaidTarget, unit, idx)
  if ok and okG and guid and not (issecretvalue and issecretvalue(guid)) and C_Timer and C_Timer.After then
    C_Timer.After(0.5, function()
      local okU, g2 = pcall(UnitGUID, unit)
      if not okU or not g2 or (issecretvalue and issecretvalue(g2)) or g2 ~= guid then return end
      local okI, cur = pcall(GetRaidTargetIndex, unit)
      if not okI or (issecretvalue and issecretvalue(cur)) then return end
      if (cur or 0) == (idx or 0) then raidFehl = 0; return end
      raidFehl = raidFehl + 1
      if raidFehl >= 2 and not raidAus then
        raidAus = true
        if ns.TestLog then ns.TestLog("MARKE", "Ziel Symbol: das Spiel setzt es nicht (2 Mal), in dieser Sitzung keine Raid Symbole mehr") end
      end
    end)
  end
  return ok, err
end

local raidMarked -- Name, dem wir ein Symbol gegeben haben
-- 1.5.00023 (A162, S 18:04: Klick Ton Dauerschleife bei Questgeber ohne Quest): zwei NPCs mit gleichem Namen wurden beide
-- als Geber erkannt, das Symbol sprang bei jedem Durchlauf hin und her und jedes SetRaidTarget macht einen Klick.
-- Jetzt: mit bekannter NPC ID zaehlt nur die ID, und Symbol setzen hoechstens alle RAID_MARK_GAP Sekunden
ns.RAID_MARK_GAP = 3
local lastRaidSet = 0
local function MarkGiver(unit, kind)
  if not RaidOk(unit) then return end   -- 1.5.00107 (A513)
  local cur = GetRaidTargetIndex(unit)
  if issecretvalue and issecretvalue(cur) then return end
  local want = (kind == "both") and 1 or 4 -- Stern bei beidem, sonst gruenes Dreieck
  if cur ~= want then
    local now = GetTime and GetTime() or 0
    if now - lastRaidSet < (ns.RAID_MARK_GAP or 3) then return end
    lastRaidSet = now
    local ok, err = RaidSet(unit, want)
    if ok then diag.raid = diag.raid + 1 else diag.raidErr = tostring(err) end
  end
  raidMarked = ns.Plain(UnitName(unit))
end

local function UpdateGiverPlate(unit, giverName, kind, giverNpc)
  local plate = C_NamePlate.GetNamePlateForUnit(unit)
  if not plate then return end
  local id, name = Ident(unit)
  local okP, pl = pcall(UnitIsPlayer, unit)
  local isGiver
  if giverNpc and id then isGiver = (id == giverNpc) else isGiver = (giverName and name == giverName) and true or false end
  -- 1.1 (P54, K 13:30: Treffer Geber 0 bei 10 Plaketten): was verglichen wurde, fuer die Zeile MARKE (je Sitzung wenig)
  if giverName and #diag.cmp < V_CMP_MAX and not (okP and ns.Plain(pl)) then
    local okG, g = pcall(UnitGUID, unit)
    local okN, n = pcall(UnitName, unit)
    local sg = okG and issecretvalue and issecretvalue(g)
    local sn = okN and issecretvalue and issecretvalue(n)
    diag.cmp[#diag.cmp + 1] = ("%s/%s"):format(id and tostring(id) or (sg and "ID geheim" or "ID nil"), name or (sn and "Name geheim" or "Name nil"))
  end
  if okP and ns.Plain(pl) then isGiver = false end
  if isGiver then
    diag.giver = diag.giver + 1
    local m = GetGiverMark(plate)
    StyleGiver(m, kind)
    m:Show()
    if m.anim and not m.anim:IsPlaying() then m.anim:Play() end
    if m.pulse and not m.pulse:IsPlaying() then m.pulse:Play() end
    MarkGiver(unit, kind)
  elseif giverMarks[plate] then
    giverMarks[plate]:Hide()
    -- altes Symbol weg, wenn das nicht mehr das Ziel ist
    if raidMarked and name == raidMarked and RaidOk(unit) then
      local cur = GetRaidTargetIndex(unit)
      if not (issecretvalue and issecretvalue(cur)) and (cur == 1 or cur == 4) then
        RaidSet(unit, 0); lastRaidSet = GetTime and GetTime() or 0
      end
      raidMarked = nil
    end
  end
end

local function UpdateAll()
  if not C_NamePlate then return end
  local giverName, kind, giverNpc = CurrentGiver()
  for _, plate in ipairs(C_NamePlate.GetNamePlates() or {}) do
    local u = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
    if u then
      UpdatePlate(u)
      UpdateGiverPlate(u, giverName, kind, giverNpc)
    end
  end
  -- ohne Plakette: Ziel oder Maus drueber markieren
  for _, u in ipairs({ "target", "mouseover" }) do
    if giverName and ns.Api.U(UnitExists, u) and not ns.Api.U(UnitIsPlayer, u) then
      local id, name = Ident(u)
      local hit
      if giverNpc and id then hit = (id == giverNpc) else hit = (name == giverName) end
      if hit then MarkGiver(u, kind) end
    end
  end
end

-- Nur die Plaketten fuer freundliche NPCs einschalten, sonst sieht man den Marker nicht.
-- Plaketten von anderen Spielern bleiben wie sie sind. Die alten Werte merken wir uns.
local platesPending
ns.PLATE_FAR_YD = 41
local function EnsureFriendlyPlates()
  if not ns.db or ns.db.markGiver == false then return end
  if not (GetCVar and SetCVar) then return end
  if InCombatLockdown and InCombatLockdown() then platesPending = "on"; return end
  -- aeltere Version hat auch die Spieler Plaketten eingeschaltet: das zuruecknehmen
  local old = ns.db.oldCVars
  if old and old.nameplateShowFriends ~= nil then
    ns.Api.Prot("SetCVar", SetCVar, "nameplateShowFriends", old.nameplateShowFriends)
    old.nameplateShowFriends = nil
  end
  local cv = "nameplateShowFriendlyNPCs"
  local ok, v = pcall(GetCVar, cv)
  if ok and v ~= nil and v ~= "1" then
    ns.db.oldCVars = ns.db.oldCVars or {}
    if ns.db.oldCVars[cv] == nil then ns.db.oldCVars[cv] = v end
    ns.Api.Prot("SetCVar", SetCVar, cv, "1")
    ns.Print(TR"Namensplaketten für freundliche NPCs eingeschaltet (Spieler bleiben wie sie sind), damit der Questgeber markiert werden kann. Ausschalten unter Einstellungen: Questgeber markieren.")
  end
  -- 1.1 (P41, S 11:24): Marker von weiter weg. Plaketten (und damit die Marker darueber) bis PLATE_FAR_YD zeigen, das Spiel
  -- begrenzt selbst. Alter Wert wird gemerkt und beim Ausschalten zurueck gesetzt. Aus: db.markFar = false
  -- 1.1 (P48, K 12:55): nur wenn in den Einstellungen gewaehlt (db.markFar == true), nie von selbst
  if ns.db.markFar == true then
    local cf = "nameplateMaxDistance"
    local okF, vf = pcall(GetCVar, cf)
    if okF and vf ~= nil and (tonumber(vf) or 0) < ns.PLATE_FAR_YD then
      ns.db.oldCVars = ns.db.oldCVars or {}
      if ns.db.oldCVars[cf] == nil then ns.db.oldCVars[cf] = vf end
      ns.Api.Prot("SetCVar", SetCVar, cf, tostring(ns.PLATE_FAR_YD))
    end
  end
end

ns.EnsureFriendlyPlates = EnsureFriendlyPlates

local function RestorePlates()
  if not (ns.db and ns.db.oldCVars) then return end
  if InCombatLockdown and InCombatLockdown() then platesPending = "off"; return end
  for cv, v in pairs(ns.db.oldCVars) do ns.Api.Prot("SetCVar", SetCVar, cv, v) end
  ns.db.oldCVars = nil
end

function ns.ToggleMarkGiver()
  ns.db.markGiver = (ns.db.markGiver == false)
  if ns.db.markGiver then
    EnsureFriendlyPlates()
    ns.Print(TR"Questgeber wird markiert")
  else
    RestorePlates()
    for _, m in pairs(giverMarks) do m:Hide() end
    ns.Print(platesPending == "off" and TR"Questgeber wird nicht mehr markiert, Namensplaketten kommen nach dem Kampf zurück"
      or TR"Questgeber wird nicht mehr markiert, Namensplaketten wie vorher")
  end
  UpdateAll()
end

-- Totenkopf auf das Ziel, nur alleine
local function MarkTarget()
  if not (ns.db and ns.db.markMobs ~= false) or ns.db.raidIcons == false then return end
  if not ns.Api.U(UnitExists, "target") or not RaidOk("target") then return end   -- 1.5.00107 (A513)
  if not ns.Api.U(UnitExists, "target") or not Info("target") then return end
  local cur = GetRaidTargetIndex("target")
  if issecretvalue and issecretvalue(cur) then return end
  if cur == nil then
    local ok, err = RaidSet("target", 8)
    if ok then diag.raid = diag.raid + 1 else diag.raidErr = tostring(err) end
  end
end

-- 20.1b: eine Zeile MARKE im Test Log (40 s nach dem Einloggen, dann alle 5 Minuten und wenn sich der Questgeber aendert)
local function MarkDiag(why)
  if not (ns.TestLog and ns.db) then return end
  local function CV(n) local ok, v = pcall(GetCVar, n); return ok and tostring(v) or "?" end
  local plates, fr, en = 0, 0, 0
  if C_NamePlate and C_NamePlate.GetNamePlates then
    for _, plate in ipairs(C_NamePlate.GetNamePlates() or {}) do
      plates = plates + 1
      local u = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
      if u then
        local okF, f = pcall(UnitIsFriend, "player", u)
        if okF and ns.Plain(f) then fr = fr + 1 else en = en + 1 end
      end
    end
  end
  local nm = 0
  for _ in pairs(ns.objMobIds or ns.objMobs or {}) do nm = nm + 1 end
  local g, k = CurrentGiver()
  local blocked = ns.db.forbidden and ns.db.forbidden.SetRaidTarget
  ns.TestLog("MARKE", ("%s | Questgeber %s, Quest Mobs %s, Pause %s | Ziel Geber %s (%s) | Plaketten %d (freundlich %d, sonst %d), CVar freundl. NPC %s, Feinde %s | Questie Mobs %s | Treffer Geber %d, Mobs %d, Symbol gesetzt %d%s%s"):format(
    why, ns.db.markGiver == false and "aus" or "an", ns.db.markMobs == false and "aus" or "an", ns.db.paused and "ja" or "nein",
    tostring(g or "-"), tostring(k or "-"), plates, fr, en, CV("nameplateShowFriendlyNPCs"), CV("nameplateShowEnemies"),
    ns.objMobs and tostring(nm) or "nil", diag.giver, diag.mob, diag.raid,
    diag.raidErr and (", Fehler " .. diag.raidErr:sub(1, 80)) or "", blocked and (", Blizzard blockiert " .. blocked .. " mal") or "")
    .. (" | angehaengt %d"):format(diag.anch or 0)
    .. (" | Instanz %s | gesucht %s/%s | Plaketten gesehen: %s"):format((ns.InInstance and ns.InInstance()) and "ja" or "nein",
      tostring(select(3, CurrentGiver()) or "-"), tostring(g or "-"), #diag.cmp > 0 and table.concat(diag.cmp, ", ") or "-"))
  diag.giver, diag.mob, diag.raid, diag.raidErr = 0, 0, 0, nil
  diag.cmp = {}
end
ns.MarkDiag = MarkDiag

local f = CreateFrame("Frame")
ns.RegEv(f, "NAME_PLATE_UNIT_ADDED")
ns.RegEv(f, "NAME_PLATE_UNIT_REMOVED")
ns.RegEv(f, "PLAYER_TARGET_CHANGED")
ns.RegEv(f, "QUEST_LOG_UPDATE")
local updSoon = false
f:SetScript("OnEvent", function(_, event, unit)
  -- Pause: keine Marker und Symbole setzen (Ausblenden beim Entfernen der Plakette geht weiter)
  if ns.db and ns.db.paused and event ~= "NAME_PLATE_UNIT_REMOVED" then return end
  if event == "NAME_PLATE_UNIT_ADDED" then
    -- 20.2: alte Werte der wiederverwendeten Plakette vergessen, Name und Nummer sind manchmal erst kurz danach lesbar
    local pl0 = C_NamePlate.GetNamePlateForUnit(unit)
    if pl0 then plateNpc[pl0], plateName[pl0] = nil, nil end
    UpdatePlate(unit)
    local g, k, gn = CurrentGiver()
    UpdateGiverPlate(unit, g, k, gn)
    C_Timer.After(0.3, function()
      if not ns.Api.U(UnitExists, unit) then return end
      UpdatePlate(unit)
      local g2, k2, gn2 = CurrentGiver()
      UpdateGiverPlate(unit, g2, k2, gn2)
    end)
  elseif event == "NAME_PLATE_UNIT_REMOVED" then
    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    if plate and marks[plate] then marks[plate]:Hide() end
    if plate and giverMarks[plate] then giverMarks[plate]:Hide() end
    if plate then plateNpc[plate], plateName[plate] = nil, nil end
  elseif event == "PLAYER_TARGET_CHANGED" then
    MarkTarget()
  elseif not updSoon then
    -- QUEST_LOG_UPDATE kommt oft mehrmals hintereinander: einmal reicht
    updSoon = true
    C_Timer.After(0.5, function() updSoon = false; UpdateAll() end) -- Fortschritt hat sich geaendert
  end
end)

function ns.ToggleMarkMobs()
  ns.db.markMobs = (ns.db.markMobs == false)
  ns.Print(ns.db.markMobs and TR"Quest Mobs werden markiert" or TR"Quest Mobs werden nicht mehr markiert")
  UpdateAll()
end

------------------------------------------------------------
-- Glitzern: Quest Gegenstaende funkeln wieder, Kraeuter und Erz bekommen ein Symbol
-- Das Spiel zeigt das Funkeln nur, wenn der Umriss Modus aus ist.
------------------------------------------------------------
local SPARKLE = {
  outlineModeShowLootEffectWhenDisabled = "1",
  graphicsOutlineMode = "0",
  raidGraphicsOutlineMode = "0",
  OutlineEngineMode = "0",
  SoftTargetInteract = "3",        -- naechstes Objekt (Kraut, Erz, Quest Ding) anvisieren
  SoftTargetInteractRange = "30",
  SoftTargetIconGameObject = "1",  -- Symbol ueber dem Objekt
}

local function ApplySparkle()
  if not (ns.db and ns.db.sparkle) or not (GetCVar and SetCVar) then return end
  if InCombatLockdown and InCombatLockdown() then
    ns.sparklePending = true
    return
  end
  ns.db.sparkleOld = ns.db.sparkleOld or {}
  for cv, v in pairs(SPARKLE) do
    local ok, cur = pcall(GetCVar, cv)
    if ok and cur ~= nil then
      if ns.db.sparkleOld[cv] == nil then ns.db.sparkleOld[cv] = cur end
      if cur ~= v then ns.Api.Prot("SetCVar", SetCVar, cv, v) end
    end
  end
end

local function RestoreSparkle()
  if not (ns.db and ns.db.sparkleOld) then return end
  if InCombatLockdown and InCombatLockdown() then return end
  for cv, v in pairs(ns.db.sparkleOld) do ns.Api.Prot("SetCVar", SetCVar, cv, v) end
  ns.db.sparkleOld = nil
end

function ns.ToggleSparkle()
  ns.db.sparkle = not ns.db.sparkle
  if ns.db.sparkle then
    ApplySparkle()
    ns.Print(TR"Glitzern an: Quest Gegenstände funkeln, Kräuter und Erz bekommen ein Symbol (Umriss beim Drüberfahren ist dafür aus)")
  else
    RestoreSparkle()
    ns.Print(TR"Glitzern aus, Grafik Einstellungen wie vorher")
  end
end

-- Grafik Vorlagen schalten den Umriss wieder an: danach neu setzen
local sp = CreateFrame("Frame")
ns.RegEv(sp, "PLAYER_REGEN_ENABLED")
ns.RegEv(sp, "CVAR_UPDATE")
sp:SetScript("OnEvent", function(_, event, name)
  if event == "PLAYER_REGEN_ENABLED" then
    if ns.sparklePending then ns.sparklePending = false; ApplySparkle() end
    if platesPending then
      local p = platesPending
      platesPending = nil
      if p == "on" then EnsureFriendlyPlates() else RestorePlates() end
    end
  elseif ns.db and ns.db.sparkle and (name == "graphicsOutlineMode" or name == "OutlineEngineMode" or name == "GRAPHICS_OUTLINE_MODE") then
    C_Timer.After(1, ApplySparkle)
  end
end)

function ns.InitHighlight()
  -- 1.1 (P59, K 14:33): Forever gibt Plaketten Daten (GUID, Lage) nur als geheime Werte, der Marker ist so nicht sauber
  -- moeglich (Treffer da, Symbol nicht sichtbar). Darum in 1.1 Standard AUS, auch fuer alle bisherigen (einmal). Die
  -- Einstellungen bleiben, wer will, schaltet sie wieder ein. Richtig kommt es in 1.2
  if ns.db.markV ~= 2 then
    ns.db.markV = 2
    ns.db.markGiver, ns.db.markMobs = false, false
  end
  ns.Ticker(1, UpdateAll) -- Ziel und Quest Daten aendern sich
  -- 20.1b: Zeile MARKE im Test Log (keep: auch bei schwachem PC im Takt)
  C_Timer.After(40, function() pcall(MarkDiag, "Start") end)
  ns.Ticker(300, function() pcall(MarkDiag, "5 Min") end, true)
  ns.Ticker(5, function()
    local g = CurrentGiver()
    -- hoechstens 10 Zeilen pro Sitzung fuer neue Questgeber, sonst wird das Log zu voll
    if g ~= diag.giverName then
      diag.giverName = g
      if g and (diag.newN or 0) < 10 then diag.newN = (diag.newN or 0) + 1; pcall(MarkDiag, "neuer Questgeber") end
    end
  end, true)
  C_Timer.After(3, EnsureFriendlyPlates)
  C_Timer.After(2, ApplySparkle)
  -- 1.1 (P41): Kartenpunkt aufs Ziel (siehe WpTick)
  ns.Ticker(ns.WP_EVERY_S, function() pcall(ns.WpTick) end)
end

-- 1.1 (P41, S 11:24): Ziel von weitem und durch Waende. Kennt das Spiel Kartenpunkte (C_Map.SetUserWaypoint, C_SuperTrack),
-- setzt die Route einen Kartenpunkt aufs jetzige Ziel: das Spiel zeigt ihn in der Welt mit Entfernung, auch hinter Waenden.
-- Keine geschuetzte Aktion. Ein Punkt, den du selbst gesetzt hast, bleibt wie er ist. Aus: Einstellungen (db.worldPin = false)
ns.WP_EVERY_S = 1
local wp = { key = nil }
-- 1.5.00007 (A067 Punkt 4, S Test 18:47: C_Map.SetUserWaypoint gibt es auf Forever): vorher wurden alle vier Teile verlangt
-- (dazu GetUserWaypoint, ClearUserWaypoint, UiMapPoint), fehlte einer, hiess es "keine Kartenpunkte". Jetzt reicht
-- SetUserWaypoint, der Punkt wird notfalls selbst gebaut. Im Log steht einmal, welche Teile fehlen.
local function WpApi()
  return C_Map and C_Map.SetUserWaypoint
end
local function WpFehlt()
  local f = {}
  if not (C_Map and C_Map.SetUserWaypoint) then f[#f + 1] = "SetUserWaypoint" end
  if not (C_Map and C_Map.GetUserWaypoint) then f[#f + 1] = "GetUserWaypoint" end
  if not (C_Map and C_Map.ClearUserWaypoint) then f[#f + 1] = "ClearUserWaypoint" end
  if not (UiMapPoint and UiMapPoint.CreateFromCoordinates) then f[#f + 1] = "UiMapPoint" end
  if not CreateVector2D then f[#f + 1] = "CreateVector2D" end
  return table.concat(f, ", ")
end
local function WpPunkt(map, x, y)
  if UiMapPoint and UiMapPoint.CreateFromCoordinates then
    local ok, pt = pcall(UiMapPoint.CreateFromCoordinates, map, x, y)
    if ok and pt then return pt end
  end
  local pos = CreateVector2D and CreateVector2D(x, y) or { x = x, y = y }
  return { uiMapID = map, position = pos }
end
-- nil: gar kein Punkt gesetzt, true: unserer, false: einer vom Spieler
local function WpOurs()
  if not C_Map.GetUserWaypoint then return wp.point and true or nil end
  local ok, p = pcall(C_Map.GetUserWaypoint)
  if not ok or not p then return nil end
  local o = wp.point
  if not (o and p.position and o.position) then return false end
  return p.uiMapID == o.uiMapID and math.abs((p.position.x or 0) - o.position.x) < 1e-4
    and math.abs((p.position.y or 0) - o.position.y) < 1e-4
end
local function WpClear()
  if wp.point and WpOurs() == true and C_Map.ClearUserWaypoint then pcall(C_Map.ClearUserWaypoint) end
  wp.point, wp.key = nil, nil
end
function ns.WpTick()
  if not WpApi() then
    if not wp.said and ns.TestLog then wp.said = true; ns.TestLog("MARKE", "Welt Punkt: Spiel hat keine Kartenpunkte (C_Map.SetUserWaypoint fehlt)") end
    return
  end
  if not wp.saidOk and ns.TestLog then wp.saidOk = true; local f = WpFehlt(); ns.TestLog("MARKE", "Welt Punkt: Kartenpunkte da" .. (f ~= "" and (", fehlt: " .. f) or ", alles da")) end
  local db = ns.db
  -- 1.1 (P48): nur wenn in den Einstellungen gewaehlt (db.worldPin == true), nicht mehr von selbst
  -- 1.5.00007 (A067, S 18:47): bei Objekt Gebern und Item Start Quests von selbst (ausser worldPin ausdruecklich aus)
  local st0 = db and not db.paused and db.optMode and ns.OptTarget and ns.OptTarget()
  local auto = false
  if st0 and db.worldPin ~= false then
    for _, a in ipairs(st0.acts or {}) do if a.k == "A" and (a.objGeber or a.startItem or a.bagItem) then auto = true; break end end
  end
  local on = db and (db.worldPin == true or auto) and not db.paused and db.optMode
  local st = on and st0
  if not (st and st.map and st.x and st.y) or (ns.InInstance and ns.InInstance()) then WpClear(); return end
  local key = st.map .. ":" .. math.floor(st.x * 1000) .. ":" .. math.floor(st.y * 1000)
  local ours = WpOurs()
  if ours == false then wp.point, wp.key = nil, nil; return end
  if key == wp.key and ours == true then return end
  if C_Map.CanSetUserWaypointOnMap then
    local okC, can = pcall(C_Map.CanSetUserWaypointOnMap, st.map)
    if okC and not can then WpClear(); return end
  end
  local okP, pt = pcall(WpPunkt, st.map, st.x, st.y)
  if not (okP and pt) then return end
  if pcall(C_Map.SetUserWaypoint, pt) then
    wp.point, wp.key = pt, key
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true) end
    if not wp.logged and ns.TestLog then wp.logged = true; ns.TestLog("MARKE", "Welt Punkt: an (Kartenpunkt aufs Ziel)") end
  end
end
function ns.ToggleWorldPin()
  ns.db.worldPin = not (ns.db.worldPin == true)
  if not ns.db.worldPin then WpClear() else wp.key = nil; pcall(ns.WpTick) end
end

-- 1.1 (P51): neue Groesse gleich auf alle schon gebauten Symbole
function ns.MarkRescale()
  for _, m in pairs(marks) do pcall(m.SetScale, m, MarkScale()) end
  for _, m in pairs(giverMarks) do pcall(m.SetScale, m, GiverScale()) end
end
function ns.GiverMarkScale() return (ns.db and tonumber(ns.db.giverMarkScale)) or ns.GIVER_MARK_STD end
function ns.SetGiverMarkScale(v)
  if not ns.db then return end
  v = math.floor(math.max(ns.GIVER_MARK_MIN, math.min(ns.GIVER_MARK_MAX, tonumber(v) or ns.GIVER_MARK_STD)) * 10 + 0.5) / 10
  ns.db.giverMarkScale = v
  ns.MarkRescale()
end
