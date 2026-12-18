defmodule AgentTalk.CLITest do
  use ExUnit.Case
  import Plug.Conn

  @moduletag :tmp_dir
  @cli Path.expand("bin/agent-talk")
  @pin AgentTalk.Prompts.hash("# Plan\n")
  @id String.duplicate("1", 32)
  @track ~w(track p a t --request-id req)
  @run ~w(run p a t plan/create-plan --pin) ++ [@pin, "--request-id", "req"]

  setup context do
    {path, config} = AgentTalk.TestConfig.create(context.tmp_dir)
    caller = self()
    status = Map.get(context, :status, %{})

    hub = fn conn, _ ->
      assert get_req_header(conn, "authorization") == ["Bearer " <> config["token"]]
      {:ok, body, conn} = read_body(conn)
      send(caller, {conn.request_path, JSON.decode!(body)})
      code = Map.get(status, conn.request_path, 202)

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

  test "submit only identifiers and pinned input, without loading project code", ctx do
    File.write!(Path.join(ctx.tmp_dir, "mix.exs"), ~S(raise "unrelated project"))
    task = "$(echo private) ✓\r\n\n"
    assert {0, _, ""} = invoke(ctx, @track)
    assert_received {"/start", request}
    assert request == %{"labels" => ~w(p a t), "request_id" => "req"}
    assert {0, out, ""} = invoke(ctx, @run, task)
    assert out == @id <> "\n"

    assert_received {"/start",
                     %{"pin" => @pin, "input" => ^task, "parts" => ["plan/create-plan"]}}

    refute_received {"/finish", _}
  end

  test "reject blank, invalid and oversized input before contacting the hub", ctx do
    for input <- [" \t\n", <<255>>, String.duplicate("x", 65537)] do
      assert {64, "", _} = invoke(ctx, @run, input)
    end

    refute_received {"/start", _}
  end

  @tag status: %{"/start" => 307}
  test "never follow redirects or accept non-202 submissions", ctx do
    assert {1, "", _} = invoke(ctx, @track)
    refute_received {"/redirected", _}
  end
end
