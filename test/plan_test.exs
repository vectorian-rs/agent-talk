defmodule AgentTalk.PlanTest do
  use ExUnit.Case, async: true
  alias AgentTalk.Plan

  setup {Fixture, :scratch}

  setup %{tmp_dir: root} do
    Fixture.copy(root)
    File.cp_r!("prompts", Path.join(root, "prompts"))

    for path <- ~w(AGENTS.md agent-talk/stack.md agent-talk/spec-demo.md),
        do: File.touch!(Path.join(root, path))

    File.cp!("mise.toml", Path.join(root, "mise.toml"))
    dir = Path.join(root, "agent-talk/execution-plans/demo")
    File.mkdir_p!(dir)
    %{root: root, dir: dir}
  end

  defp preview(root, body) do
    File.write!(
      Path.join(root, "agent-talk/execution-plans/demo/99-feature.toml"),
      """
      [plan]
      id = "feature"
      goal = "Preview a feature."
      requirements = ["RUN-01"]
      acceptance = ["Resolve selected tasks."]
      """ <> body
    )

    Plan.preview!(root, "demo", "feature")
  end

  defp override(root, settings),
    do: File.write!(Path.join(root, "agent-talk.toml"), "\n" <> settings, [:append])

  test "the real plan selects develop without requiring any release tasks" do
    preview = Plan.preview!("mvp", "plan-preview")
    assert preview.plan["depends_on"] == ["project-status"]
    assert preview.settings["execution"]["max_concurrent_tasks"] == 3
    assert map_size(preview.tasks) == 3
    assert preview.tasks["develop.verify"]["command"] == ~w(mise run verify)
    assert preview.tasks["develop.review-code"]["depends_on"] == ["develop.verify"]
  end

  test "instances qualify routes, preserve task defaults and append files in order", %{root: root} do
    override(root, """
    [tasks.implement]
    timeout_seconds = 42
    additional_prompts = ["first"]
    files = [{path = "mise.toml", start = 1, end = 2}]
    write_paths = ["src/{name}/"]
    """)

    File.mkdir!(Path.join(root, "api"))
    File.cp!("mise.toml", Path.join(root, "api/mise.toml"))

    preview =
      preview(root, """
      blocked_by = ["needs approval"]
      [workflows.api]
      uses = "develop"
      directory = "api"
      args = ["two words", "--literal"]
      files = [{path = "agent-talk.toml"}]
      [workflows.web]
      uses = "develop"
      write_paths = { implement = ["web/"] }
      """)

    assert preview.plan["blocked_by"] == ["needs approval"]
    assert preview.plan["depends_on"] == []
    tasks = preview.tasks
    assert map_size(tasks) == 6
    assert tasks["web.verify"]["on_failure"] == "web.implement"
    assert tasks["api.verify"]["depends_on"] == ["api.implement"]

    assert tasks["api.verify"]["command"] ==
             ~w(mise -C api run verify --) ++ ["two words", "--literal"]

    assert tasks["web.implement"]["write_paths"] == ["web/"]
    agent = tasks["api.implement"]
    assert agent["write_paths"] == ["src/demo/"]
    assert agent["timeout_seconds"] == 42
    assert agent["max_attempts"] == 3

    assert Enum.map(agent["files"], & &1["path"]) ==
             ~w(AGENTS.md agent-talk/stack.md agent-talk/spec-demo.md agent-talk.toml mise.toml)

    assert List.last(agent["files"])["end"] == 2
    assert [%{"text" => "first"}, %{"file" => path, "sha256" => hash}] = agent["prompts"]
    assert hash == Base.encode16(:crypto.hash(:sha256, File.read!(path)), case: :lower)
    File.write!(Path.join(root, path), "\n", [:append])

    assert_raise ArgumentError, ~r/feature.*SHA-256/, fn ->
      Plan.preview!(root, "demo", "feature")
    end
  end

  test "cross-phase routes and rollback are not success prerequisites", %{root: root} do
    for name <- ~w(prepare deploy smoke rollback) do
      File.write!(
        Path.join(root, "mise.toml"),
        "\n[tasks.\"release:#{name}\"]\nrun = 'false'\n",
        [:append]
      )
    end

    tasks =
      preview(root, """
      [workflows.develop]
      [workflows.deploy]
      depends_on = ["develop.review-code"]
      on_failure = { prepare = "develop.implement" }
      """).tasks

    assert tasks["deploy.prepare"]["phase"] == "deploy"
    assert tasks["deploy.prepare"]["depends_on"] == ["develop.review-code"]
    assert tasks["deploy.prepare"]["on_failure"] == "develop.implement"
    assert tasks["develop.implement"]["depends_on"] == []
    assert tasks["deploy.smoke"]["on_failure"] == "deploy.rollback"
    assert tasks["deploy.rollback"]["recovery"]
    assert tasks["deploy.rollback"]["depends_on"] == []
    assert tasks["deploy.review-release"]["depends_on"] == ["deploy.smoke"]

    assert_raise ArgumentError, ~r/recovery.*deploy.rollback/, fn ->
      preview(root, """
      [workflows.deploy]
      [workflows.integrate]
      depends_on = ["deploy.rollback"]
      """)
    end
  end

  test "agent tasks cannot carry commands", %{root: root} do
    override(root, ~s([tasks.implement]\ncommand = ["mix", "test"]))
    assert_raise ArgumentError, ~r/command/, fn -> preview(root, "[workflows.develop]") end
  end

  test "command tasks cannot carry unchecked agent inputs", %{root: root} do
    override(root, ~s([tasks.verify]\nfiles = [{path = "../outside.md"}]))
    assert_raise ArgumentError, ~r/files/, fn -> preview(root, "[workflows.integrate]") end
  end

  test "reports malformed plan fields against the selected feature", %{root: root} do
    for body <- [
          "[workflows.develop]\nwrite_paths = ['src/']",
          "[workflows.develop]\nfiles = [{path = 'AGENTS.md', start = 2, end = 1}]",
          "blocked_by = 'no'\n[workflows.develop]"
        ] do
      assert_raise ArgumentError, ~r{demo/feature:}, fn -> preview(root, body) end
    end
  end

  test "rejects invalid effective limits", %{root: root} do
    override(root, "[tasks.verify]\nmax_attempts = 0")
    assert_raise ArgumentError, ~r/max_attempts/, fn -> preview(root, "[workflows.integrate]") end
  end

  test "prerequisites are transitive, spec-local and do not resolve other plans' commands", %{
    root: root,
    dir: dir
  } do
    File.mkdir!(Path.join(dir, "../other"))
    File.write!(Path.join(dir, "../other/base.toml"), "[plan]\nid = 'base'")
    File.write!(Path.join(dir, "middle.toml"), "[plan]\nid = 'middle'\ndepends_on = ['base']")
    body = "depends_on = ['middle']\n[workflows.develop]"
    assert_raise ArgumentError, ~r/unknown prerequisite base/, fn -> preview(root, body) end
    base = Path.join(dir, "base.toml")
    File.ln_s!("../other/base.toml", base)
    assert_raise ArgumentError, ~r/outside project/, fn -> preview(root, body) end
    File.rm!(base)
    File.write!(base, "[plan]\nid = 'base'\ndepends_on = ['feature']")
    assert_raise ArgumentError, ~r/cycle/, fn -> preview(root, body) end
    File.write!(base, "[plan]\nid = 'base'\n[workflows.deploy]")
    assert preview(root, body).plan["depends_on"] == ["middle"]
  end

  test "only transitively ordered tasks may overlap writes", %{root: root} do
    body = """
    [workflows.develop]
    write_paths = { implement = ["src/"] }
    [workflows.next]
    uses = "develop"
    write_paths = { implement = ["./src/file"] }
    """

    assert_raise ArgumentError, ~r/conflicting writes/, fn -> preview(root, body) end
    assert preview(root, body <> "depends_on = ['develop.review-code']").tasks["next.implement"]
  end

  test "rejects unknown references and dependency cycles", %{root: root} do
    for {setting, reason} <- [
          {"uses = 'unknown'", ~r/unknown workflow/},
          {"depends_on = ['absent.task']", ~r/unknown prerequisite/},
          {"depends_on = ['develop.verify']", ~r/cycle/},
          {"on_failure = {verify = 'bad.target'}", ~r/unknown failure/},
          {"write_paths = {unknown = ['src/']}", ~r/unknown key/},
          {"on_failure = {unknown = 'develop.verify'}", ~r/unknown key/}
        ] do
      assert_raise ArgumentError, reason, fn ->
        preview(root, "[workflows.develop]\n" <> setting)
      end
    end
  end

  test "checks traversal and symlinks before reading or approving paths", %{root: root} do
    File.ln_s!(File.cwd!(), Path.join(root, "outside"))

    for setting <- [
          "files = [{path = '../AGENTS.md'}]",
          "directory = 'outside'",
          "write_paths = {implement = ['outside/new/']}"
        ] do
      assert_raise ArgumentError, ~r/outside project/, fn ->
        preview(root, "[workflows.develop]\n" <> setting)
      end
    end

    File.rm!(Path.join(root, "mise.toml"))
    File.ln_s!(Path.expand("mise.toml"), Path.join(root, "mise.toml"))

    assert_raise ArgumentError, ~r/outside project/, fn ->
      preview(root, "[workflows.integrate]")
    end
  end

  test "requires the selected local task and rejects extra commands in arguments or plan", %{
    root: root
  } do
    assert_raise ArgumentError, ~r/missing task release:inspect/, fn ->
      preview(root, "[workflows.investigate-env]")
    end

    for setting <- ["args = ['dev', ':::', 'other']", "command = ['mix', 'test']"] do
      assert_raise ArgumentError, fn -> preview(root, "[workflows.integrate]\n" <> setting) end
    end
  end

  test "workflow overrides cannot add commands", %{root: root} do
    override(root, ~s(command = ["mise", "exec", "verify"]))
    assert_raise ArgumentError, ~r/command/, fn -> preview(root, "[workflows.develop]") end
  end

  test "rejects unknown context sources", %{root: root} do
    override(root, ~s([tasks.implement]\ncontext = ["missing"]))

    assert_raise ArgumentError, ~r/unknown context.*missing/, fn ->
      preview(root, "[workflows.develop]")
    end
  end

  test "local tasks require a task table and a task definition", %{root: root} do
    path = Path.join(root, "mise.toml")

    for config <- [
          "tasks = 1",
          "[tasks]\nverify = 42",
          "[tasks.verify]\nrun = false",
          "[tasks.verify]\nrun = {run = 'false'}"
        ] do
      File.write!(path, config)
      assert_raise ArgumentError, ~r/mise.toml/, fn -> preview(root, "[workflows.integrate]") end
    end

    for run <- ["'false'", "['false']", "{ run = ['false'] }"] do
      File.write!(path, "[tasks]\nverify = #{run}")

      assert preview(root, "[workflows.integrate]").tasks["integrate.verify"]["command"] ==
               ~w(mise run verify)
    end
  end

  test "project cannot widen the executable policy", %{root: root} do
    path = Path.join(root, "agent-talk.toml")
    File.write!(path, String.replace(File.read!(path), ~s(["mise"]), ~s(["mise", "mix"])))
    assert_raise ArgumentError, ~r/only mise/, fn -> preview(root, "[workflows.integrate]") end
  end

  for command <- [
        ~w(mix test),
        ~w(mise exec verify),
        ~w(mise run verify ::: other),
        ~w(mise run --help)
      ] do
    test "rejects #{inspect(command)}", %{root: root} do
      override(root, "[tasks.verify]\ncommand = #{unquote(inspect(command))}")
      assert_raise ArgumentError, ~r/mise/, fn -> preview(root, "[workflows.integrate]") end
    end
  end
end
