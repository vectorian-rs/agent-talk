defmodule AgentTalk.RunnerBenchmark do
  use ExUnit.Case
  alias AgentTalk.{Config, Prompts, Store, Web}
  @moduletag :tmp_dir
  @moduletag timeout: 180_000

  test "synthetic Pi latency and concurrent stream throughput", %{tmp_dir: dir} do
    {file, raw} = AgentTalk.TestConfig.create(dir)
    exe = Path.join(dir, "synthetic")

    profile = %{
      "executable" => exe,
      "args" => [],
      "timeout_ms" => 150_000,
      "pi" => %{"version" => "1", "provider" => "local", "model" => "fixture", "tools" => []}
    }

    raw = put_in(raw, ["projects", "p1", "profiles", "a1"], profile)
    File.write!(file, JSON.encode!(raw))
    File.write!(exe, "#!/bin/sh\nexit 0\n")
    File.chmod!(exe, 0o700)
    start_supervised!(AgentTalk.Runner.Group)
    start_supervised!({Store, ":memory:"})
    start_supervised!({Task.Supervisor, name: AgentTalk.Workers})
    catalog = Prompts.load("prompts")
    config = Config.load!(catalog, file)
    {:ok, pack} = Prompts.compose(catalog, ["@plan"])
    request = %{labels: ~w(p1 a1 synthetic), parts: ["@plan"], pin: pack.digest, input: "test"}
    ctx = %{config: config, token: raw["token"], request: request}
    run(ctx, 0)

    sizes =
      if System.get_env("RUNNER_STRESS") == "1",
        do: [{100, 1}, {10_240, 1}],
        else: [{0, 21}, {8, 5}, {64, 3}]

    for {mib, count} <- sizes do
      File.write!(exe, """
      #!/bin/sh
      exec 0<&-
      /bin/dd if=/dev/zero bs=16384 count=#{mib * 64} >&2 2>/dev/null &
      /bin/dd if=/dev/zero bs=16384 count=#{mib * 64} 2>/dev/null
      wait
      if [ #{mib} -gt 0 ]; then echo; fi
      echo '{"type":"turn_start"}'
      echo '{"type":"turn_end"}'
      exit 0
      """)

      trials = for _ <- 1..count, do: run(ctx, mib)
      ms = Enum.map(trials, &elem(&1, 0)) |> Enum.sort() |> Enum.at(div(count, 2))
      peak = Enum.map(trials, &elem(&1, 1)) |> Enum.max()

      IO.inspect(
        %{
          mib_per_pipe: mib,
          trials: count,
          median_ms: ms,
          peak_vm_binary_bytes: peak
        },
        label: "FIFO benchmark"
      )
    end
  end

  defp run(ctx, mib) do
    key = Integer.to_string(System.unique_integer([:positive]))
    body = JSON.encode!(Map.put(ctx.request, :request_id, key))
    start = System.monotonic_time(:microsecond)
    %{"id" => id} = call(ctx, :post, "/start", body)
    {result, peak} = poll(ctx, id, 0, mib)
    elapsed = (System.monotonic_time(:microsecond) - start) / 1000
    assert result["state"] == "finished" and result["exit"] == 0
    assert result["diagnostics"]["bytes"] == mib * 1_048_576
    assert result["diagnostics"]["complete"]
    assert result["pi"]["discarded"] == if(mib == 0, do: 0, else: 1)
    {elapsed, peak}
  end

  defp poll(ctx, id, peak, mib) do
    row = call(ctx, :get, "/attempts/" <> id, "")

    if row["state"] in ["accepted", "running"] do
      Process.sleep(if mib == 0, do: 1, else: 5)
      poll(ctx, id, max(peak, :erlang.memory(:binary)), mib)
    else
      {row, peak}
    end
  end

  defp call(ctx, method, path, body) do
    conn =
      Plug.Test.conn(method, "http://127.0.0.1" <> path, body)
      |> Plug.Conn.put_req_header("content-type", "application/json")
      |> Plug.Conn.put_req_header("authorization", "Bearer " <> ctx.token)
      |> Web.call(ctx.config)

    assert conn.status in [200, 202]
    JSON.decode!(conn.resp_body)
  end
end
