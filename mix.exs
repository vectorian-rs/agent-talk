defmodule AgentTalk.MixProject do
  use Mix.Project

  def project do
    [
      app: :agent_talk,
      version: "0.1.0",
      elixir: "~> 1.19",
      compilers: [:agent_talk_exec | Mix.compilers()],
      deps: [
        {:toml_elixir, "~> 3.3"},
        {:bandit, "~> 1.16"},
        {:plug, "~> 1.20"},
        {:exqlite, "0.44.0"}
      ]
    ]
  end

  def application, do: [extra_applications: [:crypto, :eex, :logger]]
end

defmodule Mix.Tasks.Compile.AgentTalkExec do
  use Mix.Task.Compiler

  def run(_) do
    crate = "native/agent-talk-exec"
    target = Path.join(Mix.Project.build_path(), "native")
    binary = Path.join(Mix.Project.app_path(), "priv/agent-talk-exec")
    sources = ~w(#{crate}/Cargo.toml #{crate}/Cargo.lock) ++ Path.wildcard("#{crate}/src/**/*.rs")

    if Mix.Utils.stale?(sources, [binary]) do
      args =
        ~w(build --locked --release --manifest-path #{crate}/Cargo.toml --target-dir #{target})

      case System.cmd("cargo", args, stderr_to_stdout: true) do
        {_, 0} ->
          File.mkdir_p!(Path.dirname(binary))
          File.cp!(Path.join(target, "release/agent-talk-exec"), binary)
          {:ok, []}

        {log, _} ->
          Mix.raise(log)
      end
    else
      {:noop, []}
    end
  end
end
