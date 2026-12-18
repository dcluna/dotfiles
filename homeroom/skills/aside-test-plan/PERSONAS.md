# Personas

The tester logs in as a Homeroom admin and impersonates everyone else.

To impersonate: go to `/admin2/users`, search the email, and click "Impersonate" on the one row listed. To stop: "Stop impersonating" in the account menu. Stop before every new impersonation.

| Persona | Who | Where they work | Typical checks |
|---|---|---|---|
| Organizer | School staff who run a site's programs | `/organizer/:site/...` (setup, seasons, enrollments, reports, team) | Settings and policies, season and activity setup, enrollment management, what they may and may not edit |
| Family | Parents enrolling their children | `/activities/:id`, cart and checkout, `/family/...` (schedule, people, payments) | What the activity page shows, checkout rules, withdraw/change flows, amounts and wording |
| Provider | Outside companies that run activities at schools | `/provider/:company/...` (activities, courses, schedule, instructors) | What they see of school settings, activity setup, invites |
| Admin | Homeroom staff | `/admin2/...` (schools, providers, users, enrollments, mutations, history) | Overrides, support tools, audit history of the change |

For each requirement, ask of every persona: do they **set** it, **see** it, or are they **blocked** by it? Is something they shouldn't reach really hidden? A permission requirement needs a step for a persona who is denied, not just one who is allowed.

## Finding accounts

Roles come from rolify: `roles (name, resource_type, resource_id)` joined to users through `users_roles`. List the role names before writing a query:

```sql
SELECT name, resource_type, count(*) FROM roles GROUP BY 1, 2 ORDER BY 3 DESC;
```

Then pick users by role on the site (`resource_type = 'Site'`) or company the plan uses. Prefer `@homeroom.com` organizer accounts when one has the role you need. Families are always real people: their details go in `.local.env`.
