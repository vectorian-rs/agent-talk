defmodule AgentTalk.ExecTest do
  use ExUnit.Case
  alias AgentTalk.Exec

  test "runtime process boundaries are explicit" do
    sites =
      for file <- Path.wildcard("lib/**/*.{ex,eex}"),
          [call] <-
            Regex.scan(
              ~r/(?:System\.(?:cmd|shell)|Port\.open|:os\.cmd|:erlang\.open_port)\s*\([^,]+/,
              File.read!(file)
            ),
          do: {Path.basename(file), call}

    launches =
      for file <- Path.wildcard("native/*/src/**/*.rs"),
          _ <- Regex.scan(~r/Command::new\s*\(/, File.read!(file)),
          do: file

    assert launches == ["native/agent-talk-exec/src/main.rs"]

    assert sites == [
             {"exec.ex", "Port.open({:spawn_executable"},
             {"measurements.ex", ~s|System.cmd("git"|},
             {"prerequisites.ex", ~s|System.cmd("git"|}
           ]
  end

  test "binary output cannot impersonate control frames or a timeout exit code" do
    bytes = <<0, 0, 0, 1, 2, 0, 255>> <> :binary.copy("x", 100_000)
    exe = System.find_executable("elixir")

    script =
      ~S|:io.setopts(:standard_io, encoding: :latin1); IO.binwrite(<<0, 0, 0, 1, 2, 0, 255>> <> :binary.copy("x", 100_000)); System.halt(124)|

    {status, chunks} =
      Exec.run(
        exe,
        ["-e", script],
        [cd: File.cwd!(), timeout: 5000, stderr: :merge],
        [],
        &[&2, &1]
      )

    assert status == {:exit, 124}
    assert IO.iodata_to_binary(chunks) == bytes
  end

  test "closing the owning port stops a child even when it ignores TERM" do
    parent = self()

    owner =
      spawn(fn ->
        Exec.run(
          System.find_executable("elixir"),
          ["test/fixtures/listener_helper.exs"],
          [cd: File.cwd!(), timeout: 10_000, stderr: :inherit],
          "",
          fn data, prev ->
            line = prev <> data
            if String.ends_with?(line, "\n"), do: send(parent, {:ready, String.trim(line)})
            line
          end
        )
      end)

    assert_receive {:ready, port}, 5000
    {:ok, socket} = :gen_tcp.connect({127, 0, 0, 1}, String.to_integer(port), active: false)
    Process.exit(owner, :kill)
    assert :gen_tcp.recv(socket, 0, 2000) in [{:error, :closed}, {:error, :econnreset}]
  end

  @tag :tmp_dir
  test "zero remaining time never launches the child", %{tmp_dir: root} do
    assert {:timeout, []} =
             Exec.run(
               System.find_executable("elixir"),
               ["-e", ~S|File.touch!("started")|],
               [cd: root, timeout: 0, stderr: :merge],
               [],
               &[&2, &1]
             )

    refute File.exists?(Path.join(root, "started"))
  end

  test "launch failure is not a child exit" do
    assert {{:error, reason}, []} =
             Exec.run(
               "/nonexistent/exec",
               [],
               [cd: File.cwd!(), timeout: 1000, stderr: :merge],
               [],
               &[&2, &1]
             )

    assert reason =~ "No such file"
  end
end
