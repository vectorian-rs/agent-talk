# Translate spec to execution plans

Divide the specification into features. Write one execution plan per feature.
Each plan must deliver a result that a developer can check in one pull request.
Do not implement the work.

## Identify features

Start with the acceptance scenarios. Keep changes together when they deliver
one result, even if they affect different components. Split work when each part
has its own observable result. Give each plan a stable ID and a clear goal.

## Select workflows

Choose from the supplied workflows by the results they produce. Reference each
workflow by name. Give each use a distinct ID and specify its assignment,
inputs and allowed changes. Do not copy task definitions into the plan.

List only the prerequisites each plan and task needs. Keep independent work
parallel. Check the combined result where branches meet. Route failed checks
to the responsible task when known. Keep retries separate from prerequisites.

## Check the plans

Follow the supplied output format. Map every requirement and scenario to a
plan and an observable check. Check for cycles and conflicting writes. List
prerequisite plans first. Report missing decisions or inputs against the affected
plans. Do not invent project policy, tools or approvals.
