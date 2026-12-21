defmodule Mix.Tasks.Compile.Native do
  use Mix.Task.Compiler

  @impl true
  def run(args) do
    dir = Path.join(Mix.Project.app_path(), "native")
    sources = ~w(mix.exs native/Cargo.toml native/Cargo.lock native/lib.rs native/fifo_reader.rs)
    ext = if :os.type() == {:unix, :darwin}, do: "dylib", else: "so"

    artifacts = %{
      "fifo_reader" => Path.join(dir, "fifo_reader"),
      "libagent_talk_native.#{ext}" => Path.join(dir, "agent_talk_native.so")
    }

    if "--force" in args or Mix.Utils.stale?(sources, Map.values(artifacts)) do
      build = Path.join(Mix.Project.build_path(), "native")
      flags = ["build", "--release", "--locked", "--target-dir", build]
      {output, status} = System.cmd("cargo", flags, cd: "native", stderr_to_stdout: true)
      if status != 0, do: Mix.raise(output)

      File.mkdir_p!(dir)

      for {file, target} <- artifacts do
        # Never overwrite a library mapped by a running hub.
        temporary = target <> ".new"
        File.cp!(Path.join([build, "release", file]), temporary)
        File.rename!(temporary, target)
      end

      {:ok, []}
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
      compilers: [:native | Mix.compilers()],
      deps: deps()
    ]
  end

  def application do
    [extra_applications: [:crypto, :eex, :inets], mod: {AgentTalk.Application, []}]
  end

  defp deps do
    [
      {:erlexec, "~> 2.7.0"},
      {:bandit, "~> 1.14"},
      {:plug, "~> 1.20"},
      {:exqlite, "~> 0.44.0"},
      {:jsv, "~> 0.28.3"},
      {:toml_elixir, "~> 3.3.0"}
    ]
  end
end
