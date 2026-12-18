---
name: org-query-log
description: Log SQL queries to org-babel-compatible org files via emacsclient. TRIGGER when writing or executing any SQL query. DO NOT TRIGGER for non-SQL code.
---

# Org Query Log

When you write or execute a SQL query, log it to an org-babel-compatible org file so the user can review and re-run it in Emacs.

## Prerequisites

The user's Emacs must be running with `emacsclient` available. The following elisp functions must be loaded (defined in the Claude Query Log section of `spacemacs.org`, tangled to `spacemacs-user-config.el`):

- `dcl/claude-query-log-enabled` — defvar, check before logging
- `dcl/claude-query-log-setup TOPIC CONNECTION` — creates the log file, returns its path. Never prompts when called with arguments.
- `dcl/claude-query-log-current` — returns cached session config
- `dcl/claude-query-log-append` — appends a query block
- `dcl/claude-query-log-append-with-results` — appends a query block with results

## When to trigger

Any time you write a SQL query in conversation — whether or not you execute it.

## Goal: never block on the user

Never ask the user for a topic, file name, or connection — not in chat, not in Emacs. Pick them yourself and tell the user what you picked.

## Flow

### First query in a conversation

1. Check if logging is enabled:
   ```bash
   emacsclient --eval 'dcl/claude-query-log-enabled'
   ```
   If this returns `nil`, skip logging silently for the rest of the conversation.

2. Pick a **topic**: a short title (3–6 words) for what this conversation is investigating, e.g. `Waitlisted Students Without Site`. The file becomes `~/Projects/YYYY-MM-DD-<slugified-topic>.org`.

3. Pick a **connection** from the service names in `~/.pg_service.conf` (section headers only — never read the rest of the file):
   ```bash
   rg -o '^\[(.+)\]' -r '$1' ~/.pg_service.conf
   ```
   Choose by what the query targets: a database the user named, the environment the conversation is about (production data → a follower/read-only replica, staging → a staging service, local work → a local one). Prefer read-only services. If nothing points anywhere, use the first read-only production follower.

4. Call setup:
   ```bash
   emacsclient --eval '(dcl/claude-query-log-setup "Waitlisted Students Without Site" "follower")'
   ```
   It returns the file path. **Tell the user right away**, in one line: `Logging queries to <path> (connection: <name>)`.

   If it errors with `Unknown SQL connection`, pick another service from the list and retry once. On any other error, write the query in conversation without logging and retry setup on the next query.

### Every query (after setup succeeds)

1. Check if logging is still enabled:
   ```bash
   emacsclient --eval 'dcl/claude-query-log-enabled'
   ```
   If `nil`, skip logging silently. The user may have toggled it mid-session.

2. Write the SQL body to a temp file:
   ```bash
   # Write to /tmp/claude-query-<query_name>.sql
   ```

3. Call append via emacsclient:
   ```bash
   emacsclient --eval '(dcl/claude-query-log-append "query_name" "Brief description of what the query does." "/tmp/claude-query-query_name.sql")'
   ```

4. If you also executed the query and have results, format them as an org table, write to a temp file, and use `append-with-results` instead:
   ```bash
   emacsclient --eval '(dcl/claude-query-log-append-with-results "query_name" "Description." "/tmp/claude-query-query_name.sql" "/tmp/claude-query-query_name-results.org")'
   ```

5. If append errors with `No query log session` (Emacs restarted), re-run setup with the same topic and connection — it reuses the existing file — then append again.

### Switching databases

If a later query targets a different database, call setup again with the same topic and the new connection. Same file, new connection for the blocks that follow. Tell the user the connection changed.

## Arguments

- **query_name**: snake_case identifier derived from the query's purpose (e.g., `waitlisted_without_site_student`)
- **description**: one-sentence natural language explanation
- **SQL body**: written to temp file, never passed as a string argument (avoids quoting issues)
- **results**: org table written to temp file

## Org table formatting for results

When you have query results to include, format them as an org table:

```
| column1 | column2 |
|---------+---------|
| value1  | value2  |
| value3  | value4  |
```

## One query per src block

**Each `#+begin_src sql` block must contain exactly one SQL statement.** This is critical for org-babel: `C-c C-c` executes the entire block, so multiple statements in one block produce confusing results or errors.

When you have multiple related queries (e.g., comparing different slices of the same data), log each as a **separate call** to `dcl/claude-query-log-append` with its own `query_name`, description, and temp file. Each gets its own org heading.

**Wrong** — three SELECTs in one block:
```
* Coverage Comparison
#+begin_src sql
SELECT count(*) AS set_a FROM ...;
SELECT count(*) AS set_b FROM ...;
SELECT count(*) AS overlap FROM ...;
#+end_src
```

**Right** — one SELECT per block:
```
* Coverage Set A
#+begin_src sql
SELECT count(*) AS set_a FROM ...;
#+end_src

* Coverage Set B
#+begin_src sql
SELECT count(*) AS set_b FROM ...;
#+end_src

* Coverage Overlap
#+begin_src sql
SELECT count(*) AS overlap FROM ...;
#+end_src
```

## Important

- **Never read connection credentials.** You only need connection names, not passwords or hostnames.
- **Never prompt.** Pick topic and connection yourself. The only message to the user is the one-line file path report after setup.
- **The only way to disable logging** is `(setq dcl/claude-query-log-enabled nil)`.
