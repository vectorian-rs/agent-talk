# Run one prompt by hand

Try the prompt before adding orchestration or changing the dashboard. Use Bash and synthetic data.
The hub supplies Markdown. You choose the harness, parameters and model. Only the live step calls a provider.

## 1. Start the hub

In terminal A, use the reviewed checkout that contains this guide. Keep the hub running.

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

Check Ponytail, standard English, plan and the empty external tool policy, in that order. No attempt exists yet.
After review, pin the saved preview. Use a local command to see exactly what the harness will receive on stdin.

~~~bash
pin=$(jq -er .digest preview.json) || exit 1
AGENT_TALK_PIN="${pin:?}" "$AT" run demo preview form @plan -- cat < task.md
~~~

Expect the reviewed prompt, a Task heading and the task text. This records a preview attempt, not a model result.

## 3. Run Pi once

This text-mode trial checks prompt quality only. Future [event instrumentation](instrumentation.md) requires `--mode json` and a streaming reader.
Do not treat JSONL as answer text. Changing the flag alone does not collect metrics.

Check your configured provider and model first. The live command can incur charges.
Choose a model from `pi --list-models`. Keep the model fixed across comparisons.

~~~bash
read -r -p 'Pi provider/model: ' model
AGENT_TALK_PIN="${pin:?}" "$AT" run demo pi form @plan -- \
  pi -p --mode text --no-session --no-tools --no-extensions --no-mcp \
  --no-skills --no-prompt-templates --no-context-files --no-approve \
  --model "${model:?}" < task.md > answer.txt
result=$?
printf 'Exit: %s\n' "$result"
cat answer.txt
~~~

Copy the Pi attempt ID from stderr. Print mode reads stdin once. This trial needs no repository access or tools.
This trial disables automatic `AGENTS.md` loading. Pi still supplies its own system instructions.
The digest identifies the composed prompts, not the task or [complete model input](instrumentation.md#input-identity).
The hub does not save the answer, model, arguments, token counts or cost. Record these locally if needed.

## 4. Judge the result

Check the Pi row separately from the preview row. Confirm stage, digest, completion, duration and exit status.
Check the answer against these criteria:

- Reject whitespace-only names. Preserve valid names. Give one example and expected result for each.
- Name the owner, smallest change and stopping condition. Do not invent a framework or claim completed work.
- Use at most six lines. Do not edit files.

Assess only the Pi attempt. Choose verified if all criteria pass or failed for a demonstrated failure.
Leave missing evidence unassessed. The decision is final for this attempt.

~~~bash
read -r -p 'Pi attempt ID: ' id
read -r -p 'Outcome (verified or failed): ' outcome
"$AT" assess "$id" "$outcome"
~~~

Refresh the dashboard and check the outcome. Keep the local files for comparison or remove them after review.
For a second trial, change one prompt part, preview it again and review its new digest. Keep the task and harness fixed.
Do not infer a performance improvement from one pair.
