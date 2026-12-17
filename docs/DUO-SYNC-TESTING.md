# Testing duo sync and group play with two real clients

This guide checks duo sync (DuoSync.lua), Level together (Party.lua) and the 10.0 group features (GroupPlay.lua) between two WoW: Forever clients. It takes about 30 minutes.

## What you need

- Two game clients on two accounts, each with this build of AetherGuide. Below they're called **A** and **B**.
- Two characters of the same faction near the same starting zone, at about the same level.
- Optional, for step 8: a third account with AetherGuide 9.0 (an older version).

On both clients, before you start:

1. `/ag settings`, section Group: check that **Level together** is on and **Share my guide step with my group** is on **Always** (or on a duo route with **On duo and group routes**). The three group rows (Level together, Share my guide step, Share my zone shopping list) sit next to each other.
2. Pick the same guide on both (a duo route is best). Put A two or three steps ahead of B.
3. Use the Modern Glass tracker on both. Steps 1 to 7 look at the Glass tracker; step 9 repeats the checks on the classic tracker.

`/ag duo debug` on either client prints the last messages of the group family it sent and heard (S, H, DY, DG, DB), newest first, with how many seconds ago. Use it whenever something below doesn't show.

## 1. Forming the group

| Do | A sees | B sees |
| --- | --- | --- |
| A invites B, B accepts | Under the step: "B: 2 steps behind" (or the real gap) | "A: ahead by 2" and a "Go to their step" button |
| Both type `/ag duo debug` | First line "Group sync: messages for new versions". Sent and Heard list DG | The same |

Neither step moves on its own.

## 2. Same step, kill or collect (10-601)

1. B clicks **Go to their step** (out of combat). Both are now on the same step.
2. Pick a kill or collect step and both pick up the quest.
3. Each kills or loots a little.

Expected, on both:

- The tracker adds a line "Group: X of Y", where X is both counts added (each capped at what the quest needs) and Y is both needs added. With two objectives, each line names its objective.
- Under it, only once the quest data has loaded (open `/ag quest explain <id>` once to load it): for a kill objective "Kills: a party kill near you usually counts for each of you, but each of you needs your own count."; for an item objective "Items: drops are per player, so each of you needs your own." Without the quest data there's no such line.
- The line "Wait for <name>" still shows for the one who's done first.

## 3. Catch up (10-602)

1. A moves on two or more steps; B stays.
2. On B: a button line "Catch up with A: N steps, M quick" shows. Its tooltip says how many are pick-ups and hand-ins close together, how many are travel and how many are left to do.
3. B clicks it (or types `/ag duo catchup`): the map gets a waypoint on A's step, chat says "Waypoint set to A's step." B's own step doesn't move.
4. A one step ahead shows no catch-up line.

## 4. Who needs what (10-603)

1. On both: turn on **Share my zone shopping list with my group**.
2. Walk both guides into a new zone (or type `/ag shoplist zone` on both) so the zone shopping card shows.
3. Expected on both: a line "Who needs what: <zone>: N items" under the tracker, its tooltip one row per item ("Linen Cloth: You 4, B 2"), and a "Who needs what" card on Today. `/ag duo shop` prints the same list.
4. Turn it off on B: B no longer shows the card and sends no more lists. A keeps B's last list until B leaves the group, B stops sharing the step, or 15 minutes pass without a new one.
5. Start a fight on A while the list changes: `/ag duo debug` on A shows no DB sent until the fight ends.

## 5. Combat

1. A starts a fight; B changes step.
2. B's DG goes out only after B's own fight ends (if B is fighting) — check with `/ag duo debug` that no message was sent during B's fight.
3. Nothing in the tracker moves or flickers in combat; the group lines come back after the fight.

## 6. Leaving

1. B leaves the group.
2. A's tracker loses every group line, Today loses "Your group" and "Who needs what".
3. `/reload` both: nothing about the other player is in the saved variables (search the SavedVariables files for B's name).

## 7. Settings

| Do | Expected |
| --- | --- |
| A sets Share my guide step to **Never** | B's duo lines for A go away after the next change; A's Level together line still shows on B if A's Level together is on |
| A turns Level together off | B no longer sees A's line under the step note |
| A turns both off | `/ag duo debug` on A shows nothing sent |

## 8. An older version in the group (10-604)

With the third account on AetherGuide 9.0 (C):

1. Invite C. On A and B, `/ag duo debug`: first line "messages for older versions", and Sent shows S and DY again (not DG).
2. C sees A and B under its step (Level together) and in its duo lines, as before.
3. A and B still see C.
4. C leaves: the next change on A shows DG again, and no S or DY.

## 9. The classic tracker

Switch one client to the classic tracker and repeat steps 2 and 3: the group count, the notes and the catch-up text show as lines under the step (no click on the classic tracker: `/ag duo catchup` sets the waypoint).

## Reporting

For anything that doesn't match, send `/ag duo debug` from both clients and a screenshot of each tracker.
