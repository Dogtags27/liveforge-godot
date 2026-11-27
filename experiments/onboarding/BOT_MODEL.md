# Bot model (v2): how the simulated players behave

The bot crowd plays the real *Patch Day* build headless. All parameters are in [`bot_profiles.json`](bot_profiles.json), mirrored from `demo/patch_day/bots/bot_profiles.gd`. They were chosen a priori, before any experiment traffic. None was tuned by comparing outcomes between arms.

**Principle: information symmetry.** Both onboarding styles convey the same information. A bot may act only on what it has read on screen.

## Perception: the observation only
- The controller (`demo/patch_day/bots/bot_player.gd`) receives one dictionary per physics tick from `demo/patch_day/bot_api.gd`. That dictionary is built from what is drawn on screen:
  - positions of the player, boss, crystal (null once taken), portal, walls and spikes;
  - whether the portal is drawn open;
  - the hearts and key slot shown in the HUD;
  - the visible UI text: the modal panel and the onboarding prompts.
- It never sees flags, the experiment assignment or game internals.
- A GUT test (`test/unit/test_patch_day_bot_blind.gd`) fails the build if the bot folder mentions the SDK, the flag, the arms, the scene tree or engine singletons.
- Everything except the bot's own avatar is perceived `reaction_delay` seconds late.
- Actions (move, dash, confirm) go through the same Input actions a human uses.

## What bots learn from text
- **Reading.** A text is read once it has been visible for `words / reading_speed` seconds. The panel counts as one text, title and button included. If a text disappears first, the partial reading is lost, so a prompt that appears late can be missed or read too late.
- **`knows_goal`** is false at spawn. It becomes true after reading text that mentions the crystal or the portal:
  - guided: the panel;
  - learn_by_doing: "Grab the crystal" or "Portal open — go!".
- **`knows_dash`** is false at spawn. It becomes true after reading text that mentions dashing:
  - guided: the panel;
  - learn_by_doing: "SPACE to dash", shown when the boss first comes within 120 px.
- **Without `knows_goal`**, the bot explores:
  - it walks to a random walkable spot, picking a new one every 2-4 s (seeded per identity);
  - with probability `curiosity` per second, it heads for the visible crystal anyway (shiny objects attract players).
- **With `knows_goal`**, the bot plans an A* path to the crystal, then the portal, steering around the boss.
- It dashes away from a close boss only if `knows_dash`.

## How bots decide to quit
- There is one patience clock, starting at the first perceived frame.
- **Progress** is only:
  - getting 24 px closer (along the path) to a known goal;
  - picking up the crystal.
- **Not progress:** reading, exploring, curious wandering, dying and respawning.
- After `patience` seconds without progress the bot quits:
  - reason `modal` if the guided panel is still unread;
  - otherwise `patience`.
- A session cap of 240 game seconds ends the session as `timeout`. Any session that ends before `room_1_complete` sends `quit_before_room_1`.

## Determinism
- The profile, and every parameter, is drawn from a RNG seeded with `hash(identity)`.
- Motor noise and exploration use separate RNGs seeded from the identity.
- Given the same observations, a bot produces the same actions. Sessions are not bit-identical end to end, because frame and network timing vary.

## A/A check on the same traffic
- Room 1 calls `Liveforge.expose("aa_check")` at the same moment as `Liveforge.expose("onboarding_style")`.
- The game never reads or branches on `aa_check`, so its arms are identical by construction. A GUT test enforces this.
- Flagsmith buckets identities into it, which lets us check the split and confirm the metric shows no difference.

## Disclosure: v1 was unfair, and was fixed before any experiment traffic
- **The flaw.** The first model (v1) always navigated straight to the crystal and the portal, as if it already knew the goal. Only the dash was learned from text. Guided bots paid to read the panel; learn_by_doing bots got the goal for free.
- **What it did.** An offline calibration run of v1 (60 sessions per arm, no network) gave guided 85% vs learn_by_doing 100% completion. Every loss was a novice quitting at the panel.
- **How we found and fixed it.** We spotted the asymmetry during calibration and replaced v1 with v2 (information symmetry) before any experiment traffic.
- **How v2 was checked.** v2 was sanity-checked only to confirm that both arms can complete and nothing crashes. No parameter was changed because of those numbers.

## Limitations
- Bots measure how the two designs interact with this model of behaviour, not real human preference. The human cohort is reported separately as directional.
