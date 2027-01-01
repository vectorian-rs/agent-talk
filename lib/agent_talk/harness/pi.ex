defmodule AgentTalk.Harness.Pi do
  @moduledoc "One ephemeral Pi process. Only completed assistant messages contribute usage."
  alias AgentTalk.Harness
  alias AgentTalk.Harness.Pi.Protocol

  @flags ~w(-p --mode json --no-session --no-approve --no-skills --no-context-files --no-extensions --no-mcp --no-prompt-templates)
  @read "read,grep,find,ls"
  def run(root, task, input) do
    start = now()
    result = launch(root, task, input, start + task["timeout_seconds"] * 1000)
    Map.put(result, :ms, now() - start)
  end

  defp now, do: System.monotonic_time(:millisecond)

  defp launch(root, task, input, deadline) do
    exe = System.find_executable("pi") || raise "pi not found on PATH"
    # No project or global settings may re-enable retries or add context.
    tmp = Path.expand(System.tmp_dir!())
    check_temp!(tmp, directory_id(root))

    dir =
      Path.join(
        tmp,
        "agent-talk-" <> Base.url_encode64(:crypto.strong_rand_bytes(18))
      )

    File.mkdir!(dir)

    try do
      File.chmod!(dir, 0o700)

      settings = %{
        retry: %{enabled: false, maxRetries: 0, provider: %{maxRetries: 0}},
        compaction: %{enabled: false}
      }

      # Retain provider resolution and Pi's credential store without copying secrets.
      source = Path.expand(System.get_env("PI_CODING_AGENT_DIR", "~/.pi/agent"))

      for name <- ~w(auth.json models.json),
          file = Path.join(source, name),
          File.regular?(file),
          do: File.ln_s!(file, Path.join(dir, name))

      File.write!(Path.join(dir, "settings.json"), JSON.encode!(settings))
      invoke(exe, root, task, input, deadline, dir)
    after
      File.rm_rf!(dir)
    end
  rescue
    error -> %{status: "failed to execute", verdict: "ERR", reason: Exception.message(error)}
  end

  # Let the filesystem resolve each physical parent, including intermediate links.
  defp check_temp!(path, tree) do
    current = directory_id(path)
    if current == tree, do: raise("Temporary storage inside worktree")
    parent = Path.join(path, "..")
    if directory_id(parent) != current, do: check_temp!(parent, tree)
  end

  defp directory_id(path) do
    stat = File.stat!(path)
    {stat.major_device, stat.inode}
  end

  defp invoke(exe, root, task, input, deadline, dir) do
    tools = if task["write_paths"] == [], do: @read, else: @read <> ",edit,write,bash"
    # Pi trims piped stdin. Pass one literal positional message, not @file syntax.
    args =
      @flags ++
        [
          "--agent-dir",
          dir,
          "--system-prompt",
          "/dev/null",
          "--append-system-prompt",
          "/dev/null",
          "--tools",
          tools,
          "--model",
          task["model"],
          "--thinking",
          task["effort"],
          input
        ]

    opts = [
      cd: root,
      timeout: deadline - now(),
      env: [{~c"TMPDIR", String.to_charlist(dir)}]
    ]

    result = Harness.stream(exe, args, opts, Protocol.new(input), &Protocol.push/2)
    {status, code, error} = Harness.outcome(result)
    evidence = Protocol.finish(result.stdout)
    attempt = Map.merge(evidence, %{status: status, code: code, stderr: result.stderr})

    case code do
      0 -> attempt
      nil -> %{attempt | verdict: "ERR", reason: error}
      _ -> %{attempt | verdict: "ERR", reason: "Pi exited with status #{code}"}
    end
  end
end
