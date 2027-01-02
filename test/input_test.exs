defmodule AgentTalk.InputTest do
  use ExUnit.Case, async: true
  alias AgentTalk.{Input, Plan}
  setup {Fixture, :scratch}
  @id "demo.onboard-project"
  @prompt "  π\r\nfinish  \r\n"

  setup %{tmp_dir: root} do
    Fixture.copy(root)
    dir = Path.join(root, "agent-talk/execution-plans/demo")
    File.mkdir_p!(dir)

    File.write!(Path.join(dir, "01-feature.toml"), """
    [plan]
    id = "feature"
    goal = "Default"
    requirements = ["A"]
    acceptance = ["Check it."]
    [workflows.demo]
    uses = "onboarding"
    goal = "Specific"
    write_paths = { onboard-project = [] }
    """)

    %{root: root, path: pin(root, @prompt)}
  end

  defp hash(data), do: Base.encode16(:crypto.hash(:sha256, data), case: :lower)

  defp pin(root, data) do
    path = "prompt-#{binary_part(hash(data), 0, 12)}.md"
    File.write!(Path.join(root, path), data)
    path
  end

  defp resolve(root, path, extra \\ "") do
    config = Path.join(root, "agent-talk.toml")
    header = "[tasks.onboard-project]"
    settings = "#{header}\nprompt = {file = '#{path}'}\n#{extra}"
    File.write!(config, String.replace(File.read!(config), header, settings))

    Plan.preview!(root, "demo", "feature")
  end

  test "one verified instruction with or without an empty list", %{root: root, path: path} do
    config = Path.join(root, "agent-talk.toml")
    original = File.read!(config)
    input = resolve(root, path) |> Input.assemble!(@id, evidence: "not requested")
    File.write!(config, original)
    assert input == resolve(root, path, "additional_prompts = []") |> Input.assemble!(@id)
    assert input.prompt_hashes == [hash(@prompt)]
    assert input.markdown =~ @prompt
    assert input.markdown =~ "Specific"
    assert input.markdown =~ "Check it."
    assert input.markdown =~ "read-only"
    assert input.markdown =~ "OK or ERR"
    refute input.markdown =~ "not requested"
    refute input.markdown =~ "toml"
  end

  test "task context gives omitted and empty additional prompts the same identity", %{
    root: root,
    path: path
  } do
    config = Path.join(root, "agent-talk.toml")
    original = File.read!(config)
    context = "context = ['tasks']"
    input = resolve(root, path, context) |> Input.assemble!(@id)
    File.write!(config, original)
    explicit = resolve(root, path, context <> "\nadditional_prompts = []")
    assert input == Input.assemble!(explicit, @id)
  end

  test "task context retains merged definitions no workflow references", %{root: root, path: path} do
    File.write!(
      Path.join(root, "agent-talk.toml"),
      """

      [workflows.investigate-env]
      tasks = ["verify"]
      [tasks.inspect-env]
      timeout_seconds = 42
      """,
      [:append]
    )

    input = resolve(root, path, "context = ['tasks']") |> Input.assemble!(@id)
    entry = Enum.find(input.manifest, &(&1.source == "tasks"))
    tasks = binary_part(input.markdown, entry.offset, entry.length) |> JSON.decode!()

    assert %{
             "executor" => "command",
             "command" => ["mise", "run", "release:inspect"],
             "timeout_seconds" => 42,
             "max_attempts" => 3
           } = tasks["inspect-env"]
  end

  test "manifest slices preserve prompt, range, named context and retry bytes", %{
    root: root,
    path: path
  } do
    data = "omit\r\n中\r\n````\r\nlast"
    File.write!(Path.join(root, "data"), data)
    extra = pin(root, "second\n")

    preview =
      resolve(root, path, """
      additional_prompts = ["  α  ", {file = "#{extra}"}]
      files = [{path="data",start=2,end=3}, {path="data", start=4}]
      context = ["tasks", "evidence", "workflows"]
      output = "Return one fenced CSV table."
      """)

    assert_raise ArgumentError, ~r/evidence/, fn -> Input.assemble!(preview, @id) end
    run = fn feedback -> Input.assemble!(preview, @id, evidence: "proof", feedback: feedback) end
    input = run.("fix π")
    retry = run.("different")
    assert input.sha256 != retry.sha256
    assert input.sha256 == hash(input.markdown)
    assert retry.prompt_hashes == input.prompt_hashes
    assert input.prompt_hashes == Enum.map(["  α  ", "second\n", @prompt], &hash/1)
    assert input.markdown =~ "  α  \n\nsecond\n\n\n" <> @prompt
    assert input.markdown =~ "`````\n中\r\n````\r\n`````"
    assert String.ends_with?(input.markdown, "Return one fenced CSV table.")

    assert Enum.map(input.manifest, & &1.offset) ==
             Enum.sort(Enum.map(input.manifest, & &1.offset))

    slices =
      for part <- input.manifest do
        bytes = binary_part(input.markdown, part.offset, part.length)
        assert hash(bytes) == part.sha256
        bytes
      end

    assert [
             "  α  ",
             "second\n",
             @prompt,
             _,
             "中\r\n````\r\n",
             "last",
             tasks,
             "proof",
             workflows,
             "fix π",
             _
           ] = slices

    assert JSON.decode!(tasks)["onboard-project"]["prompt"] == %{"file" => path}
    assert JSON.decode!(workflows)["develop"]["tasks"] == ~w(implement verify review-code)
    assert Enum.at(input.manifest, 4).source_sha256 == hash(data)
  end

  test "rejects changed instructions, escaping replacements and missing selections", %{
    root: root,
    path: path
  } do
    file = Path.join(root, "data")
    File.write!(file, "only\n")
    preview = resolve(root, path, "files = [{path='data',end=2}]")
    assert_raise ArgumentError, ~r/range/, fn -> Input.assemble!(preview, @id) end
    File.rm!(file)
    assert_raise ArgumentError, ~r/missing/, fn -> Input.assemble!(preview, @id) end
    File.ln_s!(Path.join(File.cwd!(), "AGENTS.md"), file)
    assert_raise ArgumentError, ~r/outside/, fn -> Input.assemble!(preview, @id) end
    File.write!(Path.join(root, path), "changed")
    assert_raise ArgumentError, ~r/SHA-256/, fn -> Input.assemble!(preview, @id) end
  end

  test "a whole file and a one-line selection retain their exact endings", %{
    root: root,
    path: path
  } do
    File.write!(Path.join(root, "notes"), "first\r\nsecond\n")
    plan = resolve(root, path, "files = [{path='notes'}, {path='notes', start=1, end=1}]")
    assert {:ok, input} = plan.inputs[@id]
    assert input.markdown =~ "first\r\nsecond\n"
    assert [_, _, whole, line, _] = input.manifest
    assert whole.sha256 == line.source_sha256
    assert binary_part(input.markdown, line.offset, line.length) == "first\r\n"
    File.write!(Path.join(root, "notes"), "changed\n")
    next = Input.assemble!(plan, @id)
    assert next.sha256 != input.sha256
    assert next.prompt_hashes == input.prompt_hashes
  end

  test "previous output is opt-in and fenced separately from retry findings", %{
    root: root,
    path: path
  } do
    opts = [previous_output: "old ``` draft", feedback: "fix this"]
    original = File.read!(Path.join(root, "agent-talk.toml"))
    refute Input.assemble!(resolve(root, path), @id, opts).markdown =~ "old ``` draft"
    File.write!(Path.join(root, "agent-talk.toml"), original)
    plan = resolve(root, path, "context = ['previous-output']")
    assert Input.assemble!(plan, @id, opts).markdown =~ "````\nold ``` draft\n````\n\n## Feedback"
  end

  test "invalid pins, paths and blank instructions fail closed", %{root: root, path: path} do
    config = Path.join(root, "agent-talk.toml")
    original = File.read!(config)
    File.write!(Path.join(root, "bad.md"), "bad")
    File.write!(Path.join(root, "bad-000000000000.md"), "bad")

    for {name, options} <- [
          {path, "output = 42"},
          {path, "output = ' '"},
          {"bad.md", ""},
          {"bad-000000000000.md", ""},
          {"../outside", ""},
          {"/absolute", ""},
          {pin(root, " \r\n"), ""},
          {path, "additional_prompts = ['  ']"}
        ] do
      File.write!(config, original)
      assert_raise ArgumentError, fn -> resolve(root, name, options) |> Input.assemble!(@id) end
    end
  end
end
