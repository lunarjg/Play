# Notes for agents

This branch (`winter-planner`) holds the Mac app and phone page, now presented to users as **Math Atlas**.
The project-wide handoff record lives on branch `claude/friendly-hopper-ofbvjq`:
`AGENTS.md` (rules, where things live) and `math-book-atlas/HANDOFF.md` (status, next steps).
The user is building the website version first there; this app is paused until then.

- Build and run: `WinterPlanner/README.md`. What was and was not verified: `WinterPlanner/VERIFICATION.md`.
- Phone checks: `node WinterPlanner/Scripts/test-mobile.mjs WinterPlanner/Tests/mobile-fixture.json`
  (synthetic data only; never use real schedules or research data in tests).
- Bundled catalog: `python3 WinterPlanner/Scripts/refresh-catalog.py <path to math-book-atlas/catalog.json>`.
- Never commit to `main`. Report Mac/Android/Drive steps that were not run on real devices separately.
