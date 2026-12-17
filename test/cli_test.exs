defmodule AgentTalk.CLITest do
  use ExUnit.Case
  import Plug.Conn

  @moduletag :tmp_dir
  @cli Path.expand("bin/agent-talk")
  @pin AgentTalk.Prompts.hash("# Plan\n")
  @id String.duplicate("1", 32)
  @track ~w(track p a t --)
  @run ~w(run p a t plan/create-plan --)

  setup context do
    {path, config} = AgentTalk.TestConfig.create(context.tmp_dir)
    caller = self()
    status = Map.get(context, :status, %{})

    hub = fn conn, _ ->
      assert get_req_header(conn, "authorization") == ["Bearer " <> config["token"]]
      {:ok, body, conn} = read_body(conn)
      send(caller, {conn.request_path, JSON.decode!(body)})
      code = Map.get(status, conn.request_path, 200)

      conn =
        put_resp_header(conn, "location", "/redirected") |> put_resp_header("retry-after", "0")

      send_resp(conn, code, JSON.encode!(%{id: @id, prompt: "# Plan\n"}))
    end

    server =
      start_supervised!({Bandit, plug: hub, ip: {127, 0, 0, 1}, port: 0, startup_log: false})

    {:ok, {_, port}} = ThousandIsland.listener_info(server)

    %{
      env: %{
        "AGENT_TALK_PORT" => to_string(port),
        "AGENT_TALK_PIN" => @pin,
        "AGENT_TALK_CONFIG" => path
      }
    }
  end

  defp invoke(ctx, args, input \\ "", env \\ %{}) do
    File.write!(Path.join(ctx.tmp_dir, "input"), input)
    opts = [cd: ctx.tmp_dir, env: Map.to_list(Map.merge(ctx.env, env))]
    script = ~S(exec "$@" <input 2>log)
    {out, code} = System.cmd("sh", ["-c", script, "fixture", @cli | args], opts)
    {code, out, File.read!(Path.join(ctx.tmp_dir, "log"))}
  end

  test "invalid syntax shows usage before checking credentials", ctx do
    missing = %{"AGENT_TALK_CONFIG" => Path.join(ctx.tmp_dir, "missing.json")}

    for args <- [
          [],
          ~w(unknown),
          ~w(compose --text),
          ~w(show invalid),
          ["assess", @id, "maybe"],
          ~w(track p a t),
          ~w(run p a t -- cat),
          ~w(run p a t --text -- cat),
          ~w(track bad/id a t -- cat)
        ] do
      assert {64, "", error} = invoke(ctx, args, "", missing)
      assert error =~ "agent-talk show ATTEMPT"
    end

    assert {1, "", error} = invoke(ctx, ["show", @id], "", missing)
    assert error =~ "invalid private Agent Talk configuration"
    refute_received {"/show", _}
  end

  test "track preserves bytes, literal arguments, directory, environment, stderr and status",
       ctx do
    arg = "$(echo private) * ; ✓"
    input = <<0, 255, 13, 10>>
    File.write!(Path.join(ctx.tmp_dir, ".env"), "TEST_DOTENV=private")
    File.write!(Path.join(ctx.tmp_dir, "mix.exs"), ~S(raise "unrelated project"))
    script = ~S(printf '%s' "$PWD:$1:$TEST_INPUT:$TEST_DOTENV:"; cat; echo fixture >&2; exit 7)

    env = %{
      "HTTP_PROXY" => "http://127.0.0.1:1",
      "http_proxy" => "http://127.0.0.1:1",
      "NO_PROXY" => "",
      "no_proxy" => "",
      "TEST_INPUT" => "kept",
      "TEST_DOTENV" => nil
    }

    args = @track ++ ["sh", "-c", script, "fixture", arg]
    assert {7, out, "attempt " <> log} = invoke(ctx, args, input, env)
    assert log == @id <> "\nfixture\n"
    assert out == ctx.tmp_dir <> ":" <> arg <> ":kept::" <> input
    assert_received {"/start", %{"labels" => ~w(p a t), "parts" => [], "pin" => ""}}
    assert_received {"/finish", %{"id" => @id, "code" => 7}}
  end

  test "blank tasks and changed responses block launch", ctx do
    args = @run ++ ["touch", "started"]
    assert {64, "", _} = invoke(ctx, args, " \t\n")
    refute_received {"/start", _}

    assert {65, "", _} =
             invoke(ctx, args, "task", %{"AGENT_TALK_PIN" => String.duplicate("0", 64)})

    assert_received {"/start", _}
    refute File.exists?(Path.join(ctx.tmp_dir, "started"))
  end

  test "run sends the private task only to stdin and preserves trailing lines", ctx do
    task = "$(echo private) ✓\r\n\n"
    assert {0, out, _} = invoke(ctx, @run ++ ["cat"], task)
    assert out == "# Plan\n\n# Task\n\n" <> task
    assert_received {"/start", request}
    assert request == %{"labels" => ~w(p a t), "parts" => ["plan/create-plan"], "pin" => @pin}
    assert_received {"/finish", result}
    assert result == %{"id" => @id, "code" => 0}
  end

  test "run supports relative commands, simultaneous large streams and status 125", ctx do
    path = Path.join(ctx.tmp_dir, "local")
    File.write!(path, "#!/bin/sh\nhead -c 262144 /dev/zero; cat; exit 125\n")
    File.chmod!(path, 0o700)
    task = String.duplicate("✓", 131_072)
    assert {125, out, "attempt " <> _} = invoke(ctx, @run ++ ["./local"], task)
    assert out == :binary.copy(<<0>>, 262_144) <> "# Plan\n\n# Task\n\n" <> task <> "\n"
    assert_received {"/finish", %{"code" => 125}}
  end

  test "track reads Pi events from stdin and rejects an empty final retry", ctx do
    done = %{
      type: "message_end",
      message: %{
        role: "assistant",
        usage: %{input: 3},
        content: [%{type: "text", text: "private"}]
      }
    }

    start = %{type: "agent_start"}
    events = [start, done, done, start, %{type: "agent_settled"}]
    input = Enum.map_join(events, &(JSON.encode!(&1) <> "\n"))
    assert {0, "", log} = invoke(ctx, ["--pi-json" | @track] ++ ["/bin/cat"], input)
    assert log =~ "Incomplete Pi instrumentation"
    refute log =~ "private"
    assert_received {"/finish", %{"pi" => %{"complete" => false, "messages" => 1, "input" => 3}}}
  end

  test "report missing and non-executable files", ctx do
    assert {127, _, _} = invoke(ctx, @track ++ ["./missing"])
    assert_received {"/finish", %{"code" => 127}}
    assert {126, _, _} = invoke(ctx, @track ++ ["./input"])
    assert_received {"/finish", %{"code" => 126}}
  end

  @tag status: %{"/finish" => 503}
  test "a failed finish preserves a child signal and warns once", ctx do
    assert {143, "", log} = invoke(ctx, @track ++ ["sh", "-c", "kill -TERM $$"])
    assert log =~ "Missing completion for #{@id} (exit 143)"
    assert_received {"/finish", %{"code" => 143}}
    refute_received {"/finish", _}
  end

  @tag status: %{"/start" => 307}
  test "never follow redirects or launch after a failed start", ctx do
    assert {1, "", _} = invoke(ctx, @track ++ ["touch", "started"])
    refute_received {"/redirected", _}
    refute File.exists?(Path.join(ctx.tmp_dir, "started"))
  end

  test "interruption stops the command group and leaves the attempt unfinished", ctx do
    for {args, signal, code} <- [{@track, "-INT", 130}, {@run, "-TERM", 143}] do
      # The fixture waits for its child. A surviving process keeps the output pipe open.
      cmd = ["sh", "-c", "sleep 15 & echo ready; wait"]
      File.write!(Path.join(ctx.tmp_dir, "input"), "task")

      port =
        Port.open({:spawn_executable, "/bin/sh"}, [
          :binary,
          :exit_status,
          :stderr_to_stdout,
          cd: ctx.tmp_dir,
          env: Enum.map(ctx.env, fn {k, v} -> {to_charlist(k), to_charlist(v)} end),
          args: ["-c", ~S(exec "$@" <input), "fixture", @cli | args ++ cmd]
        ])

      {:os_pid, pid} = Port.info(port, :os_pid)
      assert_receive {^port, {:data, "attempt " <> _}}, 5000
      assert_receive {^port, {:data, "ready\n"}}, 5000
      assert {_, 0} = System.cmd("/bin/kill", [signal, to_string(pid)])
      assert_receive {^port, {:exit_status, ^code}}, 4000
      refute_received {"/finish", _}
    end
  end

  test "drain oversized Pi output after the child closes stdin", ctx do
    script = "exec 0<&-; head -c 4194304 /dev/zero; echo diagnostic >&2; exit 8"
    args = ["--pi-json" | @run] ++ ["sh", "-c", script]
    assert {8, "", log} = invoke(ctx, args, String.duplicate("x", 1_048_576))
    assert log =~ "diagnostic"
    assert log =~ "Incomplete Pi instrumentation"
    assert_received {"/finish", %{"code" => 8, "pi" => %{"complete" => false, "discarded" => 1}}}
  end
end
