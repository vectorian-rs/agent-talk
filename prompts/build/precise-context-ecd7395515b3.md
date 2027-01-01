# Precise Context

Give an implementation agent the instructions and code it needs to complete one task. Leave out unrelated code.

## Input

- A task description and its acceptance criteria.
- Access to the codebase.
- A token budget, if supplied.

## Select the context

1. Identify the expected result, acceptance criteria and constraints. Ask for clarification if a missing decision prevents you from selecting the code.
2. Locate the code that implements the relevant behavior. Check its callers, dependencies and tests.
3. Select the smallest set of files and line ranges that explains what must change and how to check the result.
4. Include only the selected paths in the file tree. Use paths relative to the project root.
5. Check each selection against the current files. Remove duplicate content. Leave enough of the token budget for the agent's response.

## Choose a selection mode

| Mode      | Include                                                                                   | Use when                                           |
| --------- | ----------------------------------------------------------------------------------------- | -------------------------------------------------- |
| `full`    | The exact file contents.                                                                  | The agent needs the whole file to make the change. |
| `slice`   | The exact text from an inclusive range of lines, numbered from 1.                         | Only part of a large file matters.                 |
| `codemap` | Relevant function signatures, class declarations and types without implementation bodies. | The agent needs to know how to use an interface.   |

Use a separate slice for each range. Include the enclosing declaration when the selected lines need it. If the required context exceeds the budget, report what does not fit instead of silently omitting it.

## Output

Return one XML document. Do not edit files or implement the task.

Use the structure below. Replace each placeholder with content from the task or the codebase. Include one entry per acceptance criterion and one per file selection. Omit unused modes and optional sections. Escape XML special characters so the decoded source text matches the file exactly.

```xml
<task>
  <instructions>
    <summary>{What to change}</summary>
    <objective>{Expected result}</objective>
    <acceptance_criteria>
      <criterion>{How to check the result}</criterion>
    </acceptance_criteria>
    <constraints>{Limits from the task}</constraints>
  </instructions>
  <context>
    <tree root=".">{Selected paths}</tree>
    <files>
      <file path="{path}" mode="full">{File contents}</file>
      <file path="{path}" mode="slice" lines="{first}-{last}">{Selected lines}</file>
      <file path="{path}" mode="codemap">{Signatures and declarations}</file>
    </files>
  </context>
  <guidance>{Relevant conventions from the task or codebase}</guidance>
</task>
```
