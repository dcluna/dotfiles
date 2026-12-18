---
name: ci-diagnose
description: Investigate a failing CI run from a CircleCI or Sentry URL. Explains root causes and structural implications before fixing. Use when user shares a CI failure link, Sentry error URL, or says "fix this CI", "why is CI failing", "diagnose this failure".
---

# CI Diagnose

Investigate CI failures, explain what's wrong and why it matters, then fix.

## Phase 1 — Get failure details

From the URL, determine the source:

**CircleCI URL:** Extract project slug and pipeline/job number, then use CircleCI MCP tools:
```
get_build_failure_logs — get log output for failing jobs
get_job_test_results — get structured test results if available
```

**Sentry URL:** Use Sentry MCP tools:
```
search_issues / get_sentry_resource — get error details, stacktrace, breadcrumbs
```

If MCP tools unavailable, use `WebFetch` on the URL or ask user to paste logs.

## Phase 2 — Categorize and investigate

For each failure, read the relevant source files (test + implementation). Then categorize:

| Type | Action |
|------|--------|
| Test failure | Read test + impl, trace the mismatch |
| Lint/style | Note the rule, check if auto-fixable |
| Type error | Read the type boundary that broke |
| Build/compile | Read the import chain or dep graph |
| Flaky/infra | Flag as non-code — explain pattern to user |

For test failures, also check `git log --oneline -5` on changed files to understand what shifted.

## Phase 3 — Explain to user (MANDATORY)

**Stop and present findings before any code changes.** This is the core of the skill.

Structure the explanation as:

### What's failing
Concrete description of each failure — file, line, assertion, error message.

### Why it fails
Trace the causal chain. Not just "expected X got Y" but WHY the code produces Y.

### Structural considerations
This is the most important section. Flag issues beyond the immediate fix:

- **Schema mismatches** — data model doesn't fit the domain well, will cause similar bugs
- **Time/timezone bugs** — will this fail in production? Different TZ? Around midnight/DST?
- **Ordering assumptions** — test assumes deterministic order where none is guaranteed
- **Missing constraints** — DB/validation gap that lets bad state exist
- **Coupling** — test breaks because it depends on implementation detail, not behavior
- **Contract drift** — API/interface changed but consumers weren't updated

### Proposed fixes
List options from simplest to most involved:

1. **Test-only fix** — if test is wrong or outdated (always list this option)
2. **Minimal code fix** — smallest impl change that resolves the failure
3. **Structural fix** — address the underlying issue (if one exists)

State which you recommend and why.

**Wait for user acknowledgment before proceeding.**

## Phase 4 — Fix

Apply the agreed approach. Rules:

- Start with simplest fix unless user picked otherwise
- Run failing test locally to verify: `bundle exec rspec`, `npx jest`, etc.
- If fix touches more code than discussed, pause and check with user
- Keep changes minimal — fix the failure, don't refactor surroundings

## Phase 5 — Commit (don't push)

```bash
git add -p  # stage only relevant changes
git commit -m "fix: <description>

<root cause explanation in commit body>
CI failure: <link>"
```

Tell user: committed, ready for review. Don't push.

## Integration

- For complex test failures, invoke **diagnose** skill
- For order-dependent failures with JUnit XML, invoke **bisect-failure** skill
- If dispatched as subagent by **ci-fix-stack**, skip Phase 3 dialogue — fix autonomously
