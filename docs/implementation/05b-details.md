# 5b. Review one result in the browser

Follow the [session rules](../implementation-plan.md#session-rules), [page map](05a-dashboard.md#page-map) and [R4](../mvp-spec.md#r4-inspect-work-and-review-results).

- Open `/review` directly on loopback. Require same-origin POSTs with path-specific anti-forgery tokens. Never expose API credentials.
- List attempts locally. Inspect approved answers, named file changes and independent checks as text. Never show task bodies or stdin. Distinguish an unavailable result from an empty one.
- Save independent checks separately from the decision. Reuse the server's validation, expiry and immutable assessment rules. Never run, retry, apply, approve or deploy from review.
- Check the real CLI and loopback server, including rejected origins, forged forms, escaping, missing evidence and duplicate decisions. Leave project browsing, execution controls and comparisons to separate work.
