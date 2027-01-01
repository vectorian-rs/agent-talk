defmodule AgentTalk.HarnessTest do
  use ExUnit.Case
  alias AgentTalk.Harness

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
             {"completion.ex", ~s|System.cmd("git"|},
             {"harness.ex", "Port.open({:spawn_executable"},
             {"measurements.ex", ~s|System.cmd("git"|}
           ]
  end

  test "binary output cannot impersonate control frames or a timeout exit code" do
    bytes = <<0, 0, 0, 1, 2, 0, 255>> <> :binary.copy("x", 100_000)
    exe = System.find_executable("elixir")

    script =
      ~S|:io.setopts(:standard_io, encoding: :latin1); IO.binwrite(<<0, 0, 0, 1, 2, 0, 255>> <> :binary.copy("x", 100_000)); System.halt(124)|

    assert %{status: {:exit, 124}, stdout: ^bytes, stderr: ""} =
             Harness.run(exe, ["-e", script], cd: File.cwd!(), timeout: 5000)
  end

  test "concurrent invocations own distinct mailboxes and drain both binary streams" do
    caller = self()

    script = ~S"""
    import os, sys
    key = sys.argv[1].encode()
    for _ in range(32):
        os.write(2, key * 8192)
        os.write(1, b'\x00' + key)
    os.close(1)
    os.write(2, b'\xff')
    """

    jobs =
      for key <- ~w(a b c d) do
        Task.async(fn ->
          client = self()
          opts = [cd: File.cwd!(), timeout: 5000]

          fold = fn chunk, {pid, bytes} ->
            assert self() not in [client, caller]
            assert pid == nil or pid == self()
            {self(), bytes <> chunk}
          end

          result =
            Harness.stream(
              System.find_executable("python3"),
              ["-c", script, key],
              opts,
              {nil, ""},
              fold,
              fn {pid, bytes} ->
                assert self() == pid
                {pid, byte_size(bytes), bytes}
              end
            )

          assert %{status: {:exit, 0}, stdout: {pid, 64, bytes}, stderr: err} = result
          assert bytes == :binary.copy(<<0>> <> key, 32)
          assert err == :binary.copy(key, 32 * 8192) <> <<255>>
          pid
        end)
      end

    pids = Task.await_many(jobs, 10_000)
    assert length(Enum.uniq(pids)) == 4
  end

  test "a parser failure reaches the caller and terminates the Port owner" do
    caller = self()

    consume = fn _, _ ->
      send(caller, {:owner, self()})
      raise ArgumentError, "bad chunk"
    end

    assert_raise ArgumentError, "bad chunk", fn ->
      Harness.stream(
        System.find_executable("echo"),
        ["data"],
        [cd: File.cwd!(), timeout: 5000],
        nil,
        consume
      )
    end

    assert_receive {:owner, pid}
    ref = Process.monitor(pid)
    assert_receive {:DOWN, ^ref, :process, ^pid, _}, 1000
  end

  test "generic capture returns both streams for a failed command" do
    assert %Harness.Result{
             stdout: "out",
             stderr: "diagnostic",
             status: {:exit, 7},
             duration_ms: ms
           } =
             Harness.run(
               System.find_executable("python3"),
               ["-c", ~S|import os; os.write(1,b'out'); os.write(2,b'diagnostic'); exit(7)|],
               cd: File.cwd!(),
               timeout: 5000
             )

    assert is_integer(ms) and ms >= 0
  end

  test "timeout keeps the output already received on both pipes" do
    script = ~S|import os, time; os.write(2,b'err'); os.write(1,b'out'); time.sleep(10)|

    assert %{status: :timeout, stdout: "out", stderr: "err"} =
             Harness.run(System.find_executable("python3"), ["-c", script],
               cd: File.cwd!(),
               timeout: 1000
             )
  end

  test "closing the owning port stops a child even when it ignores TERM" do
    parent = self()

    owner =
      spawn(fn ->
        Harness.stream(
          System.find_executable("elixir"),
          ["test/fixtures/listener_helper.exs"],
          [cd: File.cwd!(), timeout: 10_000],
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
    assert %{status: :timeout, stdout: "", stderr: ""} =
             Harness.run(System.find_executable("elixir"), ["-e", ~S|File.touch!("started")|],
               cd: root,
               timeout: 0
             )

    refute File.exists?(Path.join(root, "started"))
  end

  @tag :tmp_dir
  test "an undrained pipe cannot prevent deadline or owner cleanup", %{tmp_dir: root} do
    script = Path.expand("test/fixtures/backpressure.py")
    helper = Application.app_dir(:agent_talk, "priv/agent-talk-exec")
    assert {"", 0} = System.cmd("python3", [script, helper], cd: root, stderr_to_stdout: true)
  end

  @tag :tmp_dir
  test "an executable without a shebang never falls back to a shell", %{tmp_dir: root} do
    file = Path.join(root, "invalid")
    File.write!(file, "echo executed > unexpected\n")
    File.chmod!(file, 0o700)
    opts = [cd: root, timeout: 2000, stderr: :merge]
    result = Harness.run(file, [], opts)
    refute File.exists?(Path.join(root, "unexpected"))
    assert %{status: {:error, reason}, stdout: ""} = result
    assert reason =~ "Exec format error"
    File.write!(file, "#!/usr/bin/env python3\nimport sys\nprint(repr(sys.argv[1:]))\n")
    assert %{status: {:exit, 0}, stdout: output} = Harness.run(file, ["", "a b", "$HOME;*"], opts)
    assert output == "['', 'a b', '$HOME;*']\n"
  end

  test "invalid supervisor options return a helper failure without a child status" do
    assert %{status: {:error, "expected timeout_ms " <> _}, stdout: ""} =
             Harness.run(System.find_executable("elixir"), [],
               cd: File.cwd!(),
               timeout: 1000,
               stderr: :invalid
             )
  end

  test "launch failure is not a child exit" do
    assert %{status: {:error, reason}, stdout: ""} =
             Harness.run("/nonexistent/exec", [], cd: File.cwd!(), timeout: 1000)

    assert reason =~ "No such file"
  end
end
