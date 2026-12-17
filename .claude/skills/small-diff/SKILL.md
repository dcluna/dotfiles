---
name: small-diff
description: Use before you report a PR, branch or stack change as ready, and before you push - read the full diff against its base and undo every change the task does not need (moves, extractions, renames, reorders, rewritten comments, removed checks or constants), so the reviewer sees only the change.
---

# Small diff

A reviewer reads the diff, not the final code. Each line that the task does not need costs review time and hides the lines that matter. Removed checks are the worst case: they look like cleanup but change behavior.

## When

- Before you report a PR, branch or stack change as ready.
- Before you push.
- After a redesign round, because code from the earlier design stays behind.

## Procedure

1. Get the full diff against the base of the PR, not against the last commit:
   - jj: `jj diff --from <base> --to <branch> --git`
   - git: `git diff <base>...<branch>`
2. Read every hunk. For each hunk, write down the requirement that needs it. If no requirement needs it, it is noise.
3. Undo the noise. Use the checklist below.
4. For each removed line, find where the behavior went. A removal is correct only if the behavior moved to another place, or the task removes it on purpose. Name that place in the PR description.
5. Run the tests again.
6. Report the diff stat before and after.

## Checklist

| Noise | Do this |
|---|---|
| A method extracted for one caller | Inline it again. |
| A constant, lookup hash or `fetch` replaced by a ternary or `if` | Put the constant back with the new keys. A `fetch` fails loudly on an unknown value; a ternary does not. |
| A validation, CHECK constraint or error rule removed | Put it back, unless the task removes it. Then say why in the PR. |
| A field, type or enum value removed from an API | Keep it until no deployed client reads it. Removal breaks clients that deploy later. |
| Code moved to another place in the same file or to a new file | Move it back. |
| A rename the task does not need | Undo it. |
| Reordered arguments, keys, imports or methods | Restore the order. |
| A reworded comment or message the task does not change | Restore the old text. |
| A dependency list or option repeated in many places | Extract one named constant only if the task adds the repeats. |
| Code left from an earlier design round | Delete it. |

## Red flags

- "I cleaned this up while I was there."
- "The new version reads better."
- A removed line with no new line that does the same job.
- The diff stat grows after a review round that asked for small fixes.
