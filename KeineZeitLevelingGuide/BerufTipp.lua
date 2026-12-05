local ADDON, ns = ...
local TR = ns.TR or function(s) return s end
-- 1.5.00022 (A159, S 16:04): Beruf Tipp einmal je Charakter. Ab Level 6, sobald du das erste Mal erholst (Gasthaus oder Stadt,
-- dort stehen die ersten Lehrer): Lederverarbeitung plus Kuerschnerei lernen, ab Lederverarbeitung 20 das Lagerzelt (5 Leichtes Leder),
-- jede Stunde aufstellen und 1 Minute sitzen. Sim: 105.4 auf 97.0 Std wenn immer genutzt, vorsichtig ca 7 bis 8 Prozent schneller.
-- Nicht bei Charakteren mit schon zwei anderen Hauptberufen oder mit Lederverarbeitung. Gemerkt in db.berufTipp (pro Charakter)
local BT = { MIN_L = 6, TICK_S = 5 }
-- 1.5.00026 (A184): Lederer Lehrer, die das Zelt Rezept (1229432) lehren (ForeverRecipes Sources). Steht einer davon als
-- Ziel, unter der Maus oder mit Namensplakette in der Naehe, kommt der Tipp dort. Sonst wie bisher beim ersten Erholen
BT.LEHRER = { [223] = true, [1385] = true, [1466] = true, [1632] = true, [3007] = true, [3008] = true, [3069] = true, [3365] = true }
ns.BERUF_TIPP = BT
-- Hauptberufe ueber die Zauber ID (Name kommt so in jeder Spielsprache richtig)
local MAIN = { LW = 2108, SKIN = 8613, 2366, 2575, 2259, 2018, 3908, 4036, 7411, 25229 }
local function U(f, ...) if ns.Api and ns.Api.U then return ns.Api.U(f, ...) end local ok, a = pcall(f, ...); if ok then return a end end
local function SpellName(id)
  local n = GetSpellInfo and U(GetSpellInfo, id)
  if not n and C_Spell and C_Spell.GetSpellName then n = U(C_Spell.GetSpellName, id) end   -- 1.5.00031 (A250): Forever ohne GetSpellInfo
  return type(n) == "string" and n or nil
end
-- 1.5.00031 (A250): Forever hat GetNumSkillLines und GetSkillLineInfo nicht mehr, nur GetProfessions und GetProfessionInfo
-- (Fertigkeit Linie: Leder 165, Kuerschnerei 393, sonst Hauptberufe)
BT.LINIE = { [165] = "LW", [393] = "SKIN", [171] = "ALC", [164] = "BS", [333] = "ENCH", [202] = "ENG", [182] = "HERB", [186] = "MIN", [197] = "TAIL", [755] = "JC", [773] = "INS" }
local function ProfsNeu()
  local have, other = {}, 0
  local okP, p1, p2 = pcall(GetProfessions)
  if not okP then return have, other end
  for _, ix in ipairs({ p1, p2 }) do
    if ix then
      local ok, name, _, _, _, _, _, line = pcall(GetProfessionInfo, ix)
      local k = ok and BT.LINIE[tonumber(line) or 0]
      if ok and name then
        if k == "LW" or k == "SKIN" then have[k] = true else other = other + 1 end
      end
    end
  end
  return have, other
end
local function Profs()
  local names = {}
  for k, id in pairs(MAIN) do local n = SpellName(id); if n then names[n] = k end end
  names["Lederverarbeitung"] = names["Lederverarbeitung"] or "LW"; names["Leatherworking"] = names["Leatherworking"] or "LW"
  names["Kürschnerei"] = names["Kürschnerei"] or "SKIN"; names["Skinning"] = names["Skinning"] or "SKIN"
  local have, other = {}, 0
  if not (GetNumSkillLines and GetSkillLineInfo) then
    if GetProfessions and GetProfessionInfo then return ProfsNeu() end
    return have, other
  end
  for i = 1, (U(GetNumSkillLines) or 0) do
    local name, header = GetSkillLineInfo(i)
    local k = not header and name and names[name]
    if k then
      have[k] = true
      if k ~= "LW" and k ~= "SKIN" then other = other + 1 end
    end
  end
  return have, other
end
local pop
local function Show()
  local T = ns.T
  local txt = TR"Tipp für schnelleres Leveln: Lerne Lederverarbeitung und Kürschnerei beim Lehrer hier in der Nähe. Ab Lederverarbeitung 20 kannst du ein Lagerzelt bauen (5 Leichtes Leder). Stell es etwa jede Stunde auf und setz dich 1 Minute hinein, das gibt Erholt Bonus. So bist du ca 7 bis 8 Prozent schneller auf 60."
  if not (T and T.Popup and T.Button) then
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffffd200" .. TR"Keine Zeit Leveling Guide" .. ":|r " .. txt) end
    return
  end
  if not pop then
    pop = T.Popup("ForeverWegweiserBerufTipp", 380, TR"Beruf Tipp")
    pop.ok = T.Button(pop, TR"Alles klar", 120, 22, true)
    pop.ok:SetPoint("BOTTOMRIGHT", -14, 12)
    pop.ok:SetScript("OnClick", function() pop:Hide() end)
  end
  pop.body:SetText(txt)
  pop:SetHeight(math.max(130, (pop.body.GetStringHeight and pop.body:GetStringHeight() or 70) + 90))
  pop:Show()
end
ns.BerufTippShow = Show
local function NpcId(unit)
  local g = U(UnitGUID, unit)
  if type(g) ~= "string" or (issecretvalue and issecretvalue(g)) then return nil end
  local kind, _, _, _, _, id = strsplit("-", g)
  if kind ~= "Creature" then return nil end
  return tonumber(id)
end
local function LehrerNah()
  for _, u in ipairs({ "target", "mouseover" }) do local id = NpcId(u); if id and BT.LEHRER[id] then return true end end
  if C_NamePlate and C_NamePlate.GetNamePlates then
    for _, pl in ipairs(C_NamePlate.GetNamePlates() or {}) do
      local u = pl.namePlateUnitToken or (pl.UnitFrame and pl.UnitFrame.unit)
      local id = u and NpcId(u)
      if id and BT.LEHRER[id] then return true end
    end
  end
  return false
end
local function Check()
  local db = ns.db
  if not db or db.berufTipp or ns.BERUF_TIPP_AUS == true then return end
  if (UnitLevel("player") or 1) < BT.MIN_L then return end
  if U(InCombatLockdown) or U(UnitOnTaxi, "player") then return end
  if not (LehrerNah() or U(IsResting)) then return end
  local have, other = Profs()
  db.berufTipp = time and time() or 1
  if have.LW or other >= 2 then
    if ns.TestLog then ns.TestLog("BERUF", "Tipp Lagerzelt nicht gezeigt (Lederer schon da oder zwei andere Hauptberufe)") end
    return
  end
  if ns.TestLog then ns.TestLog("BERUF", "Tipp Lagerzelt gezeigt") end
  Show()
end
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_UPDATE_RESTING")
f:RegisterEvent("PLAYER_LEVEL_UP")
f:RegisterEvent("PLAYER_TARGET_CHANGED")
f:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
f:SetScript("OnEvent", function(_, ev)
  if ev == "PLAYER_LOGIN" and C_Timer and C_Timer.NewTicker then
    -- spaet pruefen, damit nichts beim Einloggen aufpoppt, dann alle paar Sekunden bis gezeigt
    local t; t = C_Timer.NewTicker(BT.TICK_S, function() pcall(Check); if ns.db and ns.db.berufTipp and t then t:Cancel() end end)
  else
    pcall(Check)
  end
end)
