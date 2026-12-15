---
name: game-direction-pivot
description: MV-786/787 pivot to a roguelite ambulance run (Last Ambulance); P1 slice behind switch run_mode
---
2026-12-15 Parames asked to change the game's direction. Five pivots proposed (roguelite road run, Dr. Ren triage
sim, moving-fortress TD, async convoy, chaptered campaign); **Parames picked 1+2: roguelite run + ambulance triage**.
Design doc (Claude Doc, Thai): https://claude.ai/artifact/W61eKUsCDqtiF1s6bifhC3 (Plane MV-786).

Parames then said "start P1 vertical slice" (MV-787) without answering the 9 open decisions, so P1 uses Claude's
recommendations: ~30 min run target, the run ends when the hull hits 0 (Ren himself does not die yet), real-time drive with x3, no idle remnants in run mode,
other unrelated work not paused by code. Still open: name, monetisation, old saves, pause other tickets.

P1 (README 4s): `RunSim` + `RunPanel`, switch `run_mode` (build off, staging on), one act Industrial, 10 layers,
6 conditions / 4 supplies, TRIAGE-9 vs conscience, raid, rest, hospital, boss Junk Foreman, meta in Game.s.run_meta,
bot `auto_step()` (wins ~15/20). The idle game is untouched. Next (P2): 3 acts, more node types, meta unlocks,
patient art from PixelLab (ask first), save the run in progress.
