# 5b. Authenticate read-only browser details

**Deferred until sign-in is approved.** Private result retrieval uses the authenticated API, not the browser.

Follow the [session rules](../implementation-plan.md#session-rules) after [accurate telemetry](05a2-telemetry.md). Use the [page map](05a-dashboard.md#page-map) and [R4](../mvp-spec.md#r4-inspect-work-in-a-read-only-browser-ui).

- Agree on a local sign-in and session expiry design before enabling private routes. Never send the API credential to a browser. Use a separate, revocable read-only session with HttpOnly, SameSite cookies and no secrets in URLs. Protect session changes against cross-site requests. Preserve API authorization and host checks.
- Show registered projects, active plan revision, ordered tasks, dependencies and independent assessment status. Handle absent plans and replaced revisions.
- Show an attempt timeline, available usage, reported cost, safe diagnostics and assessment. Mark unavailable values unknown. Keep artifacts and private payloads out of HTML. Only authenticated navigation may include detail links.
- Verify access before sign-in, during a session, after logout and after expiry. Try two projects, unknown IDs, forged origins and attempts to use a browser session as an API credential. Check R4.S1 without changing execution state.
