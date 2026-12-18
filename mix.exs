defmodule Mix.Tasks.Compile.FifoReader do
  use Mix.Task.Compiler

  @impl true
  def run(args) do
    source = "native/fifo_reader.rs"
    target = Path.join(Mix.Project.app_path(), "native/fifo_reader")

    if "--force" in args or Mix.Utils.stale?([source, "mix.exs"], [target]) do
      File.mkdir_p!(Path.dirname(target))

      case System.cmd("rustc", ["--edition=2021", "-O", source, "-o", target],
             stderr_to_stdout: true
           ) do
        {_, 0} -> {:ok, []}
        {message, _} -> Mix.raise(message)
      end
    else
      {:noop, []}
    end
  end
end

defmodule AgentTalk.MixProject do
  use Mix.Project

  def project do
    [
      app: :agent_talk,
      version: "0.1.0",
      elixir: "~> 1.19",
      compilers: [:fifo_reader | Mix.compilers()],
      deps: deps()
    ]
  end

  def application do
    [extra_applications: [:crypto, :inets], mod: {AgentTalk.Application, []}]
  end

  defp deps do
    [
      {:erlexec, "~> 2.7.0"},
      {:bandit, "~> 1.14"},
      {:plug, "~> 1.20"},
      {:exqlite, "~> 0.44.0"},
      {:jsv, "~> 0.28.3"}
    ]
  end
end
