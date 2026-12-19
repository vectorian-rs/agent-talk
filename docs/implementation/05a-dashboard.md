# 5a. Build the read-only dashboard

Follow the [session rules](../implementation-plan.md#session-rules). Require steps 1–4 on main. Implement only the public portion of [R4](../mvp-spec.md#r4-inspect-work-and-review-results).

## Stack decision

Use the existing Bandit listener and Plug routes. Compile EEx templates with the Mix application. Render each page independently with a shared layout, small helpers and local CSS. Use ordinary links and GET forms. Keep filters and pagination in the URL, not a session or browser storage. Treat data as text: EEx does not escape HTML for us.

This is a local monitor. It needs neither client-side application state nor a persistent connection. Astro would add a separate build pipeline for pages backed by live SQLite queries. Phoenix and LiveView would add dependencies we do not need for navigation or refresh. Reconsider LiveView only if operators need continuous, incremental updates. No JavaScript, Node build, CDN or separate UI service in the MVP.

Adapt the OpexOpt workspace style: Source Serif 4 headings, IBM Plex Sans body, IBM Plex Mono labels and figures, paper and ink colors, fine rules, fluid spacing and system light/dark mode. Ship local fonts with licenses. Keep focus visible and state readable without color.

## Page map

| Step | GET path | Question | Access |
|---|---|---|---|
| 5a | `/` | What is running? What finished and what was verified? | Loopback summary |
| 5a | `/runs` | Which attempts match a project and execution state? | Loopback summary |
| P1 | `/projects` | Which enabled projects have an active execution plan? | Local read opt-in |
| P1 | `/projects/:id` | Which specification and execution plan apply? Which tasks depend on others and which are verified? | Local read opt-in |
| 5b | `/review` | Which attempt should I inspect? | Sign-in or private list |
| 5b | `/review/:id` | What did it produce and what did I verify? | Authenticated |
| Later | `/comparisons` | How do comparable profiles and prompt versions perform? | Authenticated |

## Change and verify

- Replace the inline dashboard. Show current work, recent attempts and group totals on the overview. Keep the latest 100 on the first unfiltered history page. Filter before pagination, order newest first and bound each page.
- Reuse the Store's summary projection. Keep host and origin checks, no-store responses, restrictive content policy and API authentication. Serve only approved static files. Do not fetch private records to render public pages.
- Test real HTTP requests against synthetic attempts. Check active and empty states, filters, pagination, escaping, exit versus verification, missing values and private markers. Confirm direct navigation, local assets, narrow layouts and no script dependency. Record the remaining R4.S1 checks.
