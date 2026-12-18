---
name: aside-test-plan
description: Use when a Homeroom feature needs a browser test plan, a QA pass in the real app, a recorded demo video, or a check against its functional spec or design copy, for organizers, families, providers or Homeroom admins, run by the aside browser agent.
---

# Aside test plan

Turns a Homeroom feature into one browser test plan per persona, runs each plan with the aside agent, and hands over a narrated, subtitled video plus a PASS/FAIL table.

Tools (in `~/ghq/github.com/dcluna/dotfiles/homeroom/scripts`, on PATH through `~/.local/bin`):
- `run-aside-test-plan <plan.md> [out-dir]` runs a plan, records the agent's tab and builds the narrated video.
- `aside-narrate <run-dir> [cues]` re-renders the voiceover from edited cues, and cuts pauses where the screen is still and no one speaks down to `MAX_PAUSE` seconds (default 1.5; `MAX_PAUSE=inf` keeps them).

## Where plans go

Write plans to `$ASIDE_TEST_PLANS_DIR`. If it is unset, ask the user for the directory and suggest they export it. Name files `<feature>-<persona>-test-plan.md`, plus `<feature>-coverage.md` and `<plan>.local.env`. A `.local.env` holds data copied from production. If the directory is under git or jj, `git check-ignore <file>` must list it before you write it. Outside any repo, no check is needed.

## Workflow

1. **Collect requirements.** Read the functional spec, design copy (Claude Design `.dc.html` canvases, Figma), ticket and PR descriptions. Number them `R1..Rn`, each with a short quote and its source. Then read the API and frontend branch diffs against `develop`. Use the checkouts the user names. If they named none, use the ones serving `:3000` and `:8080` (`lsof -iTCP:<port> -sTCP:LISTEN`, then the process's cwd). If neither answers it, ask the user. A spec that exists in several checkouts comes from the feature's own checkout. List every changed screen, mutation and permission check. A change no requirement explains goes in the coverage file as "unspecified behavior", plus a question for the user.
2. **Map requirements to personas.** Read [PERSONAS.md](PERSONAS.md). Write `<feature>-coverage.md`: one row per requirement, one column per persona (organizer, family, provider, admin). Each cell is a plan step ID, or `n/a: <reason>`. A requirement with no step in any column is a gap: add a step or ask the user why it can't be tested in the browser. Show the user the table and the gaps before writing plans.
3. **Find test data.** For each case a step needs (e.g. "a family on a payment plan that paid less than the school keeps"), query the dump DB (`LOCAL_DUMP_DB`, read-only SELECTs; **REQUIRED SUB-SKILL:** org-query-log). Confirm each pick with a second query that checks the condition itself. Put names, emails and IDs of real people in `<plan>.local.env` and reference them as `{{KEY}}` in the plan. Record each pick's query in the coverage file so the next run can repeat it. To confirm a condition, read its model and `db/structure.sql` in the API checkout first. If a condition can't be confirmed in SQL, say so in the coverage file and add a screen check for it to the plan. Skip sites with records left by earlier tests (recent hand-made names, `updated_at` in the last few days). If only such sites fit, list the leftovers in the plan's values.
   - **Setup data:** add test-only records (e.g. a new season policy) rather than editing existing settings.
   - **Undoing the run:** if the API checkout serving the stack has a non-empty `tmp/db-branch.url`, its DB is a db-branch fork: plans get no cleanup part, and step 8 resets the fork instead. Without db-branch, the plan's last part deletes the test records and sets back any setting it edited (write the current values in the plan).
   - **Accounts:** prefer staff accounts (`@homeroom.com`, `@joinhomeroom.com`) with the role. When none has it, use a real user's account, and its details go in `.local.env`.
4. **Copy the copy.** Expect lines quote the design and spec strings word for word. Paste them from the source; don't retype them. A Claude Design canvas is read with the Artifact tool's `read` action (or the local `.dc.html`); strip the tags, keep the text. The app uses typographic characters (`−` minus, `’` apostrophe). Note which ones each string uses.
   - **Sources disagree** (design vs spec vs frontend code, e.g. `-` vs `−`): list each conflict as a question in the coverage file. Until the user answers, the Expect line quotes both forms, says either passes, and asks the agent to report which one it saw.
5. **Write the plans.** Start each one from [PLAN-TEMPLATE.md](PLAN-TEMPLATE.md) and keep its fixed sections word for word. Order: log in, setup (as the persona that owns the setting), checks, then a cleanup part only when the stack has no db-branch fork (step 3). Each step gets a `NARRATE:` sentence a person watching would understand. Each Expect line must be checkable on screen.
6. **Preflight.** Check which branches serve `:8080` and `:3000`, and whether the dump DB has every migration they need. Ask the user before stopping their servers or migrating the dump.
7. **Run.** `run-aside-test-plan <plan> &`, one plan per call. Plans that don't share setup can run at the same time. Runs take 10–20 min, so run them in the background.
8. **Reset the fork** (db-branch stacks). After every run on the stack has finished, run `bin/rails db:branch:reset` then `bin/rails db:migrate` in the stack's API checkout: the reset returns to the fork's snapshot, which may predate the branch's migrations. A reset mid-run wipes the other runs' setup.
9. **Polish the video.** Read `narration.cues` beside the transcript. Rewrite cues so they state results ("Refused, naming the existing Camp policy"), not intentions. Merge cues that crowd each other. Run `aside-narrate <run-dir>` again. Cues stay in `recording.mp4` time; the narrated video is shorter, so its times don't match the transcript.
   - **Demo cut** (for coworkers, on request): write `<run-dir>/demo.cues` and run `aside-narrate <run-dir> <run-dir>/demo.cues` for `recording-demo.mp4`. `keep mm:ss-mm:ss` lines pick the moments that show a result (an editor's new choices, a saved summary, an error, the family's screen); login, navigation, impersonation and typing go. Narrate concepts, not clicks: open with what changed and why, then one line per idea. Leave out failed steps; mention them in the handover. Pick ranges from a contact sheet: `ffmpeg -i recording.mp4 -vf "fps=1/5,scale=480:-2,tile=4x5" sheet-%02d.png` (run `LC_ALL=C` for decimal timestamps).
10. **Triage each FAIL.** Find its time in `transcript.log` (times match the silent video) and grab a frame: `ffmpeg -ss <t> -i recording.mp4 -frames:v 1 fail-<step>.png`. Classify it:
   - **Plan bug** (wrong copy, wrong data, ambiguous step): fix the plan. Re-run just the failed parts as `<plan>-rerun.md`: Part 0 login, the setup they need, those parts, and cleanup only without db-branch.
   - **App bug**: draft an issue in `.scratch/` per `docs/agents/issue-tracker.md`, with the requirement ID, the quoted screen text, the frame and the video time.
   - **Flake** (timeout, sign-in hiccup): re-run once. If it fails again, it isn't a flake.
11. **Hand over.** Give `results.md`, the narrated video path, the coverage gaps and the drafted issues. On request, add them to the PR description (forge-pr) or the Airtable ticket (airtable-ticket-sync).

## Common mistakes

| Mistake | Fix |
|---|---|
| Retyped copy, so the plan fails on `-` vs `−` | Paste from the design source; check each string's typographic characters |
| Real emails written into the plan | `{{KEY}}` + `.local.env`, ignored by git |
| Next run starts dirty | db-branch stack: `bin/rails db:branch:reset` + `db:migrate` after the runs. Otherwise a cleanup part that restores every setting, as the persona that changed it |
| A cleanup part on a db-branch stack | Drop it: it lengthens the video, and the reset is faster and complete |
| One huge plan for every persona | One plan per persona; shared setup goes in each plan's setup part |
| A rerun of the full plan to check one fix | `<plan>-rerun.md` with only the failed parts |
| Videos posted outside Homeroom | They show real families from the dump: share them inside Homeroom only |
