# 5b. Review one result in the browser

Follow the [session rules](../implementation-plan.md#session-rules), [page map](05a-dashboard.md#page-map) and [R4](../mvp-spec.md#r4-inspect-work-and-review-results).

- Use the authenticated CLI to issue a single-use two-minute code. Exchange it by POST for one 15-minute, HttpOnly, SameSite=Strict review session. A new code, logout or restart revokes access. Keep secrets out of URLs and the API credential out of the browser. Require same-origin POSTs and session-bound forms.
- List attempts privately. Inspect approved answers, named file changes and independent checks as text. Never show task bodies or stdin. Distinguish an unavailable result from an empty one.
- Save independent checks separately from the decision. Reuse the server's validation, expiry and immutable assessment rules. Never run, retry, apply, approve or deploy from review.
- Check the real CLI and loopback server, including rejected origins, replay, logout, expiry, escaping, missing evidence and duplicate decisions. Leave project browsing, execution controls and comparisons to separate work.
