-- FWW_Geber_Korrektur.lua (B 29.11. 21:35, A417, K ok): Questgeber mit falschem Ort in den Questie Daten.
-- Quelle: Koordination\daten_korrektur_geber.json (gepflegt von B und Pr). Das Addon nimmt diesen Ort statt des ersten Questie Spawns.
-- FWW_GEBER_KORREKTUR[npcId] = { uiMap, x, y }  (x, y wie C_Map, 0 bis 1)
FWW_GEBER_KORREKTUR = {
  [251362] = { 2521, 0.430, 0.232 },   -- Ailee Farheart (Coming of Age), Thendal Village. Questie hatte 54,8 31,4 (warcrafttavern Walkthrough: 43,0 23,2)
}
