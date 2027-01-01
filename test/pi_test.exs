defmodule AgentTalk.Harness.PiTest do
  use ExUnit.Case
  alias AgentTalk.Harness.Pi
  @moduletag :tmp_dir
  @task %{
    "model" => "model-test",
    "effort" => "high",
    "timeout_seconds" => 3,
    "write_paths" => []
  }
  setup %{tmp_dir: root} do
    path = System.fetch_env!("PATH")
    System.put_env("PATH", Path.expand("test/fixtures/pi") <> ":/usr/bin:/bin")
    for name <- ~w(models.json auth.json), do: File.write!(Path.join(root, name), "{}")
    old = System.get_env("PI_CODING_AGENT_DIR")
    System.put_env("PI_CODING_AGENT_DIR", root)
    System.put_env("PI_TEST_LOG", Path.join(root, "log"))

    on_exit(fn ->
      System.put_env("PATH", path)
      System.delete_env("PI_TEST_LOG")

      if old,
        do: System.put_env("PI_CODING_AGENT_DIR", old),
        else: System.delete_env("PI_CODING_AGENT_DIR")
    end)
  end

  test "new processes deliver exact argv, isolate tools and aggregate authoritative messages", %{
    tmp_dir: root
  } do
    for prompt <- ["## 🐣\n", "## é"] do
      result = Pi.run(root, @task, prompt)

      assert %{
               status: "completed",
               code: 0,
               verdict: "OK",
               output: "OK Fixed <draft>.",
               input_tokens: 3,
               output_tokens: 5,
               cost: 0.5,
               tool_calls: 1
             } = result

      assert result.trace =~ "tool_execution_end"
    end

    launches = File.stream!(Path.join(root, "log")) |> Enum.map(&JSON.decode!/1)
    assert [[^root, a, first], [^root, b, second]] = launches
    refute first == second
    dir = fn args -> Enum.at(args, Enum.find_index(args, &(&1 == "--agent-dir")) + 1) end
    assert "--agent-dir" in a and "--agent-dir" in b
    refute dir.(a) == dir.(b)
    refute File.exists?(dir.(a)) or File.exists?(dir.(b))
    assert List.last(a) == "## 🐣\n" and List.last(b) == "## é"

    for a <- [a, b] do
      for flag <-
            ~w(-p --no-approve --agent-dir --no-extensions --no-context-files --no-skills --no-mcp --no-prompt-templates --no-session),
          do: assert(flag in a)

      for pair <- [
            ~w(--model model-test),
            ~w(--thinking high),
            ~w(--mode json),
            ~w(--tools read,grep,find,ls)
          ],
          do: assert(pair in Enum.chunk_every(a, 2, 1))

      refute Enum.any?(a, &(&1 in ~w(--resume --continue --session)))
    end
  end

  defp replay(root, mode) do
    File.write!(Path.join(root, "scenario"), mode)
    Pi.run(root, @task, "## hello 🐣\n")
  end

  test "a task mentioned in context does not select the fixture response", %{tmp_dir: root} do
    input =
      "## Assignment: develop.implement\n\nContext: review-idea\n## Assignment: check.review-idea"

    assert %{verdict: "OK"} = Pi.run(root, @task, input)
    File.write!(Path.join(root, "scenario"), "negative-review")
    assert %{verdict: "ERR", output: "ERR Audience missing." <> _} = Pi.run(root, @task, input)
  end

  test "Pi diagnostics are not events or answer text", %{tmp_dir: root} do
    assert %{verdict: "OK", output: "OK Fixed <draft>.", stderr: <<"not JSON\n", 255>>} =
             replay(root, "stderr")
  end

  test "an unavailable provider cost is not a measured zero", %{tmp_dir: root} do
    for mode <- ~w(unpriced estimate) do
      assert %{verdict: "OK", cost: nil, currency: nil} = replay(root, mode)
    end

    assert %{verdict: "OK", cost: 0, currency: "USD"} = replay(root, "free")
  end

  test "text answer with and without a leading tool declaration", %{tmp_dir: root} do
    for mode <- ~w(plain text) do
      assert %{verdict: "OK", code: 0, output: "OK Fixed <draft>.", tool_calls: 0} =
               replay(root, mode)
    end
  end

  test "empty completed call cannot precede a text answer without a declaration", %{tmp_dir: root} do
    assert %{verdict: "OK"} = replay(root, "plain")

    assert %{
             verdict: "ERR",
             code: 0,
             reason: "Invalid or incomplete Pi stream",
             output: "OK Fixed <draft>."
           } = replay(root, "empty-call")
  end

  test "tool declarations accept string sections and retain them through agent_end", %{
    tmp_dir: root
  } do
    assert %{verdict: "OK", code: 0, tool_calls: 1} = replay(root, "sections")

    for mode <- ~w(sections-list sections-value sections-extra sections-terminal) do
      assert_invalid(root, mode)
    end
  end

  test "declaration cannot replace input, carry instructions or disappear at agent_end", %{
    tmp_dir: root
  } do
    for mode <-
          ~w(no-user substitution instructions bad-declaration changed-system omit-declaration) do
      assert_invalid(root, mode)
    end
  end

  test "tool turns allow optional declarations and omitted stream updates", %{tmp_dir: root} do
    for mode <- ~w(plain-tool normal no-deltas) do
      assert %{verdict: "OK", tool_calls: 1, input_tokens: 3, output_tokens: 5} =
               replay(root, mode)
    end
  end

  test "completed calls agree with assistant blocks, execution and results", %{tmp_dir: root} do
    for mode <-
          ~w(orphan wrong-id wrong-args wrong-index bad-id bad-name bad-type bad-args execution-args execution-error) do
      assert_invalid(root, mode)
    end
  end

  test "execution updates retain the original arguments", %{tmp_dir: root} do
    assert %{verdict: "OK", tool_calls: 1} = replay(root, "update-valid")
  end

  test "execution updates cannot contradict the original arguments", %{tmp_dir: root} do
    assert_invalid(root, "update-mismatch")
  end

  test "parallel tools may finish in reverse order", %{tmp_dir: root} do
    assert %{verdict: "OK", tool_calls: 2} = replay(root, "parallel-valid")
  end

  test "parallel result messages must follow assistant call order", %{tmp_dir: root} do
    assert_invalid(root, "parallel-reordered")
  end

  defp assert_invalid(root, mode) do
    result = replay(root, mode)

    assert %{
             status: "completed",
             code: 0,
             verdict: "ERR",
             reason: "Invalid or incomplete Pi stream"
           } = result,
           mode
  end

  test "a tool turn is not the final response on early exit", %{tmp_dir: root} do
    File.write!(Path.join(root, "scenario"), "early-exit")
    assert %{verdict: "ERR", code: 7, output: nil} = Pi.run(root, @task, "## hi")
  end

  test "refuses worktree-local temporary storage even through a symlink", %{tmp_dir: root} do
    old = System.get_env("TMPDIR")

    on_exit(fn ->
      if old, do: System.put_env("TMPDIR", old), else: System.delete_env("TMPDIR")
    end)

    link = Path.join(root, "alias")
    File.ln_s!(root, link)
    System.put_env("TMPDIR", link)

    assert %{status: "failed to execute", reason: "Temporary storage inside worktree"} =
             Pi.run(root, @task, "hi")
  end

  test "physical containment follows intermediate links on both sides", %{tmp_dir: root} do
    old = System.get_env("TMPDIR")

    on_exit(fn ->
      if old, do: System.put_env("TMPDIR", old), else: System.delete_env("TMPDIR")
    end)

    tree = Path.join(root, "project")
    File.mkdir_p!(Path.join(tree, "nested/tmp"))
    File.ln_s!("project", Path.join(root, "project-alias"))
    File.ln_s!("project/nested", Path.join(root, "other"))
    System.put_env("TMPDIR", Path.join(root, "other/tmp"))
    alias_path = Path.join(root, "project-alias")
    assert %{reason: "Temporary storage inside worktree"} = Pi.run(alias_path, @task, "hi")
    refute File.exists?(Path.join(root, "log"))

    sibling = Path.join(root, "project-other")
    File.mkdir!(sibling)
    System.put_env("TMPDIR", sibling)
    assert %{verdict: "OK"} = Pi.run(alias_path, @task, "## $HOME ; ' *")
    assert File.ls!(sibling) == []
  end

  test "invalid streams, verdict and status cannot pass", %{tmp_dir: root} do
    for mode <-
          ~w(bad-end bad-update missing-result wrong-result missing-tools missing-stop invalid-stop wrong-turn wrong-end invalid short partial bad bad-block bad-usage no-start no-turn-end missing-end overflow exit missing timeout) do
      File.write!(Path.join(root, "scenario"), mode)
      r = Pi.run(root, Map.put(@task, "timeout_seconds", 1), "## hi")

      case mode do
        "missing" -> assert r.verdict == "OK" and is_nil(r.input_tokens) and is_nil(r.cost)
        "timeout" -> assert r.status == "timed out" and r.verdict == "ERR" and r.ms < 3000
        "exit" -> assert r.code == 9 and r.verdict == "ERR"
        _ -> assert r.verdict == "ERR", mode
      end
    end

    System.put_env("PATH", root)
    assert %{status: "failed to execute", verdict: "ERR"} = Pi.run(root, @task, "hi")
  end
end
