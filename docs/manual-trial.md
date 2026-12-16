# Run one prompt by hand

This trial uses the current CLI. It cannot verify [server execution](mvp-spec.md).

Use synthetic data. Check the [Elixir prerequisites](../README.md#start-the-hub). The terminal examples use Bash and jq.
Only step 3 calls a model provider. Obtain approval for the provider, model and budget before that step.

## 1. Start the hub

In terminal A, [configure the hub](../README.md#register-two-example-projects) in the reviewed checkout. Use the example `p1`/`a1` registration below. Keep the hub running.

~~~bash
mix deps.get
mix run --no-halt
~~~

Open [the dashboard](http://127.0.0.1:4737/). Start terminal B in the same checkout.

## 2. Inspect the input

~~~bash
AT="$PWD/bin/agent-talk"
trial=$(mktemp -d) && cd "$trial" || exit 1
printf '%s\n' 'A form accepts whitespace-only names. Plan the smallest change to reject them and retain valid names. Give one example of each. Use only these facts. Return at most six lines.' > task.md
"$AT" compose @plan > preview.json && jq -r '.components[], .prompt, .digest' preview.json
~~~

Check Ponytail, standard English, Create a plan and the empty external tool policy, in that order. No attempt exists yet.
After review, pin the saved preview. Use a local command to see exactly what the harness will receive on stdin.

~~~bash
pin=$(jq -er .digest preview.json) || exit 1
AGENT_TALK_PIN="${pin:?}" "$AT" run p1 a1 form @plan -- cat < task.md
~~~

Check the reviewed prompt, the Task heading and the task text. The hub records this preview as a separate attempt.

## 3. Run Pi once

Use [Pi event instrumentation](instrumentation.md) for this trial. Pair the client flag `--pi-json` with Pi’s `--mode json`.

Check your configured provider and model first. The live command can incur charges.
Choose a model from `pi --list-models`. Keep the model fixed across comparisons.

~~~bash
read -r -p 'Pi provider/model: ' model
AGENT_TALK_PIN="${pin:?}" "$AT" --pi-json run p1 a1 form @plan -- \
  pi -p --mode json --no-session --no-tools --no-extensions --no-mcp \
  --no-skills --no-prompt-templates --no-context-files --no-approve \
  --model "${model:?}" < task.md > answer.txt
result=$?
printf 'Exit: %s\n' "$result"
cat answer.txt
~~~

Copy the Pi attempt ID from stderr. Print mode reads stdin once. This trial needs no repository access or tools.
This trial disables automatic `AGENTS.md` loading. Pi still supplies its own system instructions.
The digest covers only the public prompt. The [model input](instrumentation.md#input-identity) remains unknown.
The hub saves the model identifier and usage metrics. The answer and arguments stay local.

## 4. Check the result

Use the attempt IDs from stderr to distinguish the Pi result from the preview. Confirm stage, digest, completion, duration and exit status.
Check the answer against these criteria:

- Reject whitespace-only names. Preserve valid names. Give one example and expected result for each.
- Name the input, smallest change and stopping condition. Limit the plan to the supplied facts.
- Use at most six lines. Leave the project files unchanged.

Assess only the Pi attempt. Choose verified if all criteria pass or failed for a demonstrated failure.
Leave missing evidence unassessed. The decision is final for this attempt.

~~~bash
read -r -p 'Pi attempt ID: ' id
"$AT" show "$id" | jq '{manifest, pi, exit}'
read -r -p 'Outcome (verified or failed): ' outcome
"$AT" assess "$id" "$outcome"
~~~

Refresh the dashboard and check the outcome. Keep the local files for comparison or remove them after review.
For a second trial, change one prompt part, preview it again and review its new digest. Keep the task and harness fixed.
One pair gives insufficient evidence for a performance claim.
