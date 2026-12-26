# User login

A returning user needs to sign in before accessing a protected page. The first feature covers sign-in for an existing account, not account creation or recovery.

## Proposed acceptance criteria

- **LOGIN-01:** A valid sign-in lets the user open the protected page.
- **LOGIN-02:** An invalid sign-in gives no access and does not reveal whether the account exists.
- **LOGIN-03:** A request without a valid session cannot access protected data, even if it bypasses the page.
- **LOGIN-04:** The developer can repeat these checks in development before approving the same build for production.

## Constraints

Use Astro for the frontend and Elixir for the API. Package the API as a Docker image for AWS ECS. Publish the static Astro build to S3. Use DynamoDB for persistence. Use the project's existing Terraform modules.

Deliver one feature through one pull request. Agree on the interfaces before the frontend, backend and infrastructure sessions start. Keep credentials and session values out of the repository, prompts and test reports.

## Decisions for the owner

- Which identity provider or existing account store authenticates the user? How does the test environment provision an account?
- Which page and API resource need protection? How long does a session last, and what invalidates it?
- Which data belongs in DynamoDB? Which existing Terraform modules, versions, environments, image registry and deployment roles should the project use?

Resolve these questions before approving the design. Supply references to credentials, never their values.
