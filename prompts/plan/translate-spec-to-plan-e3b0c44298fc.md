# Translate spec to plan

Turn the specification into a flat list of small, self-contained tasks.
The executor must be able to run the plan without interpreting the
specification or workflows.

## Break down the work

Start with the required behavior and its scenarios. Expand the relevant
workflows into concrete tasks. Give each task one goal and a clear way
to check the result. Split work that requires several independent decisions.

## Define each task

- Assign a unique ID and reference the requirement IDs it covers.
- State the goal, required inputs, files it may change, and time limit.
- Choose an agent for work that needs judgment, a command for deterministic
  work, or a human for a decision that needs their input.
- For an agent, list the exact prompt versions in order. For a command,
  give the command to run. For a human, state the decision needed.
- Derive observable acceptance criteria from the scenarios.

## Order the work

List only the dependencies each task needs to start.
Keep independent tasks independent.
Keep failure routes separate from dependencies.

If a check fails, follow the workflow’s rules for where to send
the findings and which checks to repeat.

## Check the plan

Make sure every requirement is covered, every scenario can be verified,
and no task depends on itself, directly or indirectly.

Flag missing inputs or unresolved decisions that prevent execution.
Do not invent requirements or implement the plan.
