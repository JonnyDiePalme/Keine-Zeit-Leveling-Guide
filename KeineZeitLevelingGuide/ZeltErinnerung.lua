local ADDON, ns = ...
local TR = ns.TR or function(s) return s end
-- 1.5.00023 (A160, S 17:39 Ja): Erinnerung Lagerzelt und Schlafsack ueber den Buff (UnitAura, kein Kampflog).
-- Lederer (Zelt Rezept bekannt oder Lederverarbeitung ab 20): ist der Zelt Buff aus, Hinweis "Zelt stellen, Schlafsack dazu".
-- Ohne Lederer: nur Schlafsack, alle 1 Std 45 Min (Buff 2 Std, also vor Ablauf), nur wenn ein Schlafsack in der Tasche ist.
-- Hinweis oben im Bild, pulsiert leicht. Nicht im Kampf, nicht auf dem Flug, nicht tot, nicht ab 60. Aus in den Einstellungen.
-- Buff Namen und Zauber IDs liefert S noch: bis dahin Platzhalter (Kandidaten aus OneForAll), Treffer ueber ID oder Name
local ZE = {
  TICK_S = 15,
  -- 1.5.00024 (A169, S 21:54): Zelt Debuff "Verbesserter Ruhebonus" 1229451, 60 Min kein weiterer Bonus vom Zelt.
  -- Gesucht ueber die ID (Name je Sprache anders), Name nur als Rueckfall
  ZELT_SPELL = { 1229451 },
  ZELT_NAME = { "Verbesserter Ruhebonus" },
  ZELT_REZEPT = { 1229432 },       -- 1.5.00026 (A184): Rezept Camp Tent, Lederverarbeitung 20, 5x Leichtes Leder (2318)
  ZELT_ITEM = { 279978 },          -- 1.5.00026 (A184): das fertige Zelt (Camp Tent)
  SACK_ITEM = { 211527 },          -- Platzhalter: Schlafsack Item
  -- 1.5.00025 (A181, S 13:38): Schlafsack Buff "Gut erholt" 429959, plus 3 Prozent XP, 2 Std. Hinweis wenn der Buff fehlt
  -- (hoechstens alle SACK_GAP_S) oder nur noch SACK_REST_S Rest hat (einmal je Buff)
  SACK_SPELL = { 429959 },
  SACK_NAME = { "Gut erholt" },
  SACK_GAP_S = 30 * 60,
  SACK_REST_S = 5 * 60,
  ZELT_WIEDER_S = 30 * 60,         -- Lederer ohne Zelt Buff: Hinweis wieder nach 30 Min
  MIN_SKILL = 20, SHOW_S = 10,
  -- 1.5.00024 (A167, S 19:52): das Zelt geht nur, wenn keine Ruhe XP mehr da sind. Zelt Hinweis erst bei Ruhe XP bis RUHE_MAX
  RUHE_MAX = 0,
}
ns.ZELT_ERINNERUNG = ZE
local LW_SPELL = 2108
local function U(f, ...) if ns.Api and ns.Api.U then return ns.Api.U(f, ...) end local ok, a = pcall(f, ...); if ok then return a end end
local function Num(v) if ns.Api and ns.Api.Num then return ns.Api.Num(v) end return type(v) == "number" and v or nil end
local function Set(list) local t = {}; for _, v in ipairs(list) do t[v] = true end; return t end
local function LWRank()
  if not (GetNumSkillLines and GetSkillLineInfo) then return 0 end
  local nm = GetSpellInfo and U(GetSpellInfo, LW_SPELL)
  for i = 1, (U(GetNumSkillLines) or 0) do
    local name, header, _, rank = GetSkillLineInfo(i)
    if not header and name and (name == nm or name == "Lederverarbeitung" or name == "Leatherworking") then return Num(rank) or 0 end
  end
  return 0
end
local function IsLederer()
  for _, id in ipairs(ZE.ZELT_REZEPT) do if IsSpellKnown and U(IsSpellKnown, id) then return true end end
  return LWRank() >= ZE.MIN_SKILL
end
local function SackCount()
  local n = 0
  for _, id in ipairs(ZE.SACK_ITEM) do n = n + (Num((GetItemCount and U(GetItemCount, id))) or 0) end
  return n
end
-- Buff suchen (hilfreich und schaedlich, falls der Server es als Debuff fuehrt): Name oder Zauber ID
-- gibt zurueck: gefunden, Rest Sekunden (nil wenn unbekannt). Alle Rueckgaben direkt aus pcall (U gibt nur den ersten Wert)
local function HasAura(ids, names)
  if not UnitAura then return false end
  local idS, nmS = Set(ids), Set(names)
  for _, id in ipairs(ids) do local n = GetSpellInfo and U(GetSpellInfo, id); if type(n) == "string" then nmS[n] = true end end
  for _, filt in ipairs({ "HELPFUL", "HARMFUL" }) do
    for i = 1, 40 do
      local ok, name, _, _, _, _, expT, _, _, _, sid = pcall(UnitAura, "player", i, filt)
      if not ok then break end
      -- 1.5.00029 (Review D1.8): erst Secret pruefen, dann auf nil testen (Test auf einen geheimen Wert wirft Fehler)
      local sec = issecretvalue and issecretvalue(name)
      if not sec and name == nil then break end
      sid = Num(sid)
      if (sid and idS[sid]) or (not sec and type(name) == "string" and nmS[name]) then
        expT = Num(expT)
        local rest = (expT and expT > 0 and GetTime) and (expT - GetTime()) or nil
        return true, rest
      end
    end
  end
  return false
end
local function SackIds()
  local ids = {}
  for _, v in ipairs(ZE.SACK_SPELL) do ids[#ids + 1] = v end
  if GetItemSpell then
    for _, it in ipairs(ZE.SACK_ITEM) do local _, sid = U(GetItemSpell, it); sid = Num(sid); if sid then ids[#ids + 1] = sid end end
  end
  return ids
end
-- pulsierender Hinweis oben im Bild
local hint
local function Hint(msg)
  if not hint then
    hint = CreateFrame("Frame", "ForeverWegweiserZeltHinweis", UIParent)
    hint:SetSize(600, 30)
    hint:SetPoint("TOP", UIParent, "TOP", 0, -150)
    hint:SetFrameStrata("HIGH")
    hint.t = hint:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    hint.t:SetPoint("CENTER")
    hint.t:SetTextColor(1, 0.82, 0.2)
    local ag = hint:CreateAnimationGroup()
    ag:SetLooping("BOUNCE")
    local a = ag:CreateAnimation("Alpha")
    a:SetFromAlpha(1); a:SetToAlpha(0.35); a:SetDuration(0.8)
    hint.ag = ag
    hint:Hide()
  end
  hint.t:SetText(msg)
  hint:Show(); hint.ag:Play()
  if C_Timer and C_Timer.After then C_Timer.After(ZE.SHOW_S, function() hint.ag:Stop(); hint:Hide() end) end
end
ns.ZeltHinweis = Hint
local zeltHad, lastZeltHint, lastSackHint, sackSeen = false, 0, 0, nil
local function Check()
  local db = ns.db
  if not db or db.zeltErinnerung == false then return end
  if (UnitLevel("player") or 1) >= 60 then return end
  if U(InCombatLockdown) or U(UnitOnTaxi, "player") or U(UnitIsDeadOrGhost, "player") then return end
  local now = GetTime()
  local sackN = SackCount()
  if IsLederer() then
    local zelt = HasAura(ZE.ZELT_SPELL, ZE.ZELT_NAME)
    if zelt then zeltHad = true; lastZeltHint = now; return end
    local ruhe = Num((U(GetXPExhaustion))) or 0
    if ruhe > (ZE.RUHE_MAX or 0) then
      -- Ruhe XP noch da (zb nach dem Gasthaus): kein Zelt, nur Schlafsack wie ohne Lederer. Sind sie aufgebraucht,
      -- kommt der Zelt Hinweis sofort (zeltHad)
      zeltHad = true
    else
    -- Buff gerade ausgelaufen: sofort, sonst alle 30 Min
    if zeltHad or now - lastZeltHint >= ZE.ZELT_WIEDER_S then
      zeltHad = false; lastZeltHint = now
      local zeltN = 0
      for _, id in ipairs(ZE.ZELT_ITEM or {}) do zeltN = zeltN + (Num((GetItemCount and U(GetItemCount, id))) or 0) end
      local lederN = Num((GetItemCount and U(GetItemCount, ZE.LEDER))) or 0
      local msg
      if zeltN > 0 then msg = sackN > 0 and TR"Zelt stellen und den Schlafsack gleich dazu legen" or TR"Zelt stellen, 1 Minute hinsetzen"
      elseif lederN >= ZE.LEDER_N then msg = TR"Zelt bauen (Lederverarbeitung, 5 Leichtes Leder) und gleich stellen"
      else msg = TR"Zelt bauen geht nicht: dir fehlen Leichtes Leder (5 nötig)" end
      Hint(msg)
      if ns.TestLog then ns.TestLog("BERUF", "Zelt Hinweis, Schlafsack " .. sackN) end
    end
    return
    end
  end
  -- Item ID vom Schlafsack ist noch Platzhalter: wer den Buff schon einmal hatte, hat einen Schlafsack (db.sackGesehen)
  local hat, rest = HasAura(SackIds(), ZE.SACK_NAME)
  if hat and db then db.sackGesehen = true end
  if sackN <= 0 and not (db and db.sackGesehen) then return end
  if hat then
    -- Buff laeuft: nur einmal, wenn er bald ausgeht
    if not rest or rest > (ZE.SACK_REST_S or 300) then sackSeen = nil; return end
    if sackSeen then return end
    sackSeen = true
  else
    sackSeen = nil
    if now - lastSackHint < ZE.SACK_GAP_S then return end
  end
  lastSackHint = now
  Hint(hat and TR"Der Schlafsack Bonus läuft gleich aus, bald neu hinlegen" or TR"Schlafsack hinlegen (Gut erholt, plus 3 Prozent XP)")
  if ns.TestLog then ns.TestLog("BERUF", "Schlafsack Hinweis") end
end
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function()
  -- nicht gleich beim Einloggen: erster Blick nach 2 Minuten
  lastZeltHint = GetTime() - ZE.ZELT_WIEDER_S + 120
  lastSackHint = GetTime() - ZE.SACK_GAP_S + 120
  if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(ZE.TICK_S, function() pcall(Check) end) end
end)
