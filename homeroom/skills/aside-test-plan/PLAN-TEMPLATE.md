# Plan template

The sections between the `---` lines are read by `run-aside-test-plan` and `aside-narrate`. Keep their wording. Fill in the `<...>` parts. Delete a safety rule only when the plan cannot reach that action.

---

# <Feature>: <persona> UI test plan

You are testing a web app in the browser. Follow the steps in order. After each step, check the "Expect" lines and report PASS or FAIL for each one. When something fails, say what you saw instead, quote the exact text on screen, and continue with the next step. Do not change any setting that the steps do not mention.

Many "Expect" lines quote copy from the approved design. Compare the text on screen word for word, including punctuation. A difference in wording is a FAIL: quote what the screen says. <Typographic characters the copy uses, e.g.: The app uses a minus sign (−) before amounts taken away, and curly apostrophes (’).>

At the end, print a table with one row per step: step number, PASS/FAIL, and a one-line note. Print the line `=== RESULTS ===` right before the table and the line `=== END RESULTS ===` right after it, each on its own line, and print nothing after the second line.

Before step 0, open your own agent tab for this test with `const testTab = await openTab('http://localhost:8080/login')`, then immediately run `console.log('TEST_TAB=' + testTab.targetId)` so the line `TEST_TAB=<id>` appears in your output. The recording follows that tab. Do every step in that tab: it is for your use only. Do NOT attach to, reuse, navigate, or close any tab that was already open (do not use `attachBrowserTab` or `attachActiveBrowserTab`, and do not list the user's tabs). If you ever have to open a different test tab, print its `TEST_TAB=<id>` line the same way. Google sign-in happens inside your test tab; return to it if the app opens anything else.

Keep the browser window in the foreground and do not minimize it: the screen is being recorded. Pause about a second after each page loads and after each save, so the recording shows the result.

The recording gets a voiceover. Each step below starts with a "Narrate" sentence. Right before you do that step, write it in your reply as a line of its own that starts with `NARRATE: `, for example `NARRATE: Opening the season's withdrawal policies.` After you check a step, write one more `NARRATE: ` line that says what you found, in plain words, under 20 words. Do not print NARRATE lines with console.log.

## Safety rules

<Why they matter, e.g.: The families in this test are real accounts copied from production. The app runs locally with Stripe test keys and does not send email or texts, but keep to these rules anyway.>

- NEVER click "<the destructive button, e.g. Yes, withdraw>".
- <If the plan pays:> Pay only in step <ID>, and only with the Stripe test card below. NEVER pay with a card the family already has saved: those are real cards copied from production. <If it never pays:> NEVER place an order or pay.
- When a step says to cancel or close a modal, do that before moving on.

## Values for this run

- App URL: `http://localhost:8080` (<frontend checkout>, talking to <API checkout> on the dump DB)
- Your login: `dluna@homeroom.com`, through Google ("Sign in with Google"). It is an admin account.
- <Each school, season, activity and person the plan uses, with IDs. Real people as {{KEY}} from the .local.env file.>
- <Only if the plan pays:> Stripe test card: number `4242 4242 4242 4242`, expiry `12/34`, CVC `123`, ZIP `60637`.

To impersonate someone: go to `http://localhost:8080/admin2/users`, type the email into the search box, and click "Impersonate" on the one row listed. To stop: use "Stop impersonating" in the account menu. Stop before every new impersonation.

## Part 0: Log in

Narrate: Opening a fresh test tab and signing in with Google as an admin.

1. Go to `http://localhost:8080/login`.
2. Click the "Sign in with Google" button (an image button). In the Google account chooser, pick `dluna@homeroom.com`. If Google asks for a password or a second factor, stop and report it; do not type any password.

Expect:
- You are back in the app and logged in.

---

## Step shape

```markdown
### B1. <What this step proves> (R3, R7)

Narrate: <One sentence a viewer understands without the plan.>

1. <Action, naming the exact button or link text.>

Expect:
- <Something visible on screen, with copy quoted from the design.>
```

The requirement IDs in the heading link the step back to `<feature>-coverage.md`. On a stack without a db-branch fork, the last part is "Cleanup", which restores every setting the plan changed. With a fork, leave it out: the fork is reset after the run.
