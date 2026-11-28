defmodule AgentTalk.MCPTest do
  use ExUnit.Case, async: false
  @moduletag :capture_log

  setup_all do
    start_supervised!({Finch, name: Anubis.Finch})

    listener =
      start_supervised!(
        {Bandit, plug: AgentTalk.Router, ip: {127, 0, 0, 1}, port: 0, startup_log: false}
      )

    {:ok, {_ip, port}} = ThousandIsland.listener_info(listener)
    %{url: "http://127.0.0.1:#{port}"}
  end

  test "three MCP clients create a ring, join from the invitation, discover and exchange messages",
       %{url: url} do
    for name <- [AgentTalk.TestPM, AgentTalk.TestW1, AgentTalk.TestW2], do: client(name, url)
    assert {:ok, tools} = Anubis.Client.list_tools(AgentTalk.TestPM)

    assert Enum.sort(Enum.map(tools.result["tools"], & &1["name"])) == [
             "communicate",
             "list_nodes",
             "register_node"
           ]

    schema = Enum.find(tools.result["tools"], &(&1["name"] == "register_node"))["inputSchema"]
    assert "role" in schema["required"]
    refute "node_id" in schema["required"]
    refute "ring_token" in schema["required"]
    refute Map.has_key?(schema["properties"]["role"], "enum")

    pm =
      call(AgentTalk.TestPM, "register_node", %{role: "pm", project: "hiko", name: "hiko / pm"})

    assert pm["onboarding_prompt_template"] =~ "<RING_TOKEN>"
    assert pm["name"] == "hiko / pm"

    workers =
      for name <- [AgentTalk.TestW1, AgentTalk.TestW2] do
        {name,
         call(name, "register_node", %{
           role: "worker",
           ring_token: pm["ring_token"],
           purpose: "runs deployments"
         })}
      end

    ids = Enum.map(workers, fn {_client, node} -> node["node_id"] end) |> Enum.sort()
    nodes = call(AgentTalk.TestPM, "list_nodes", auth(pm, %{role: "worker"}))
    assert nodes["ring_id"] == pm["ring_id"]

    assert nodes["inbox"] == %{
             "pending_messages" => 0,
             "pending_actionable" => 0,
             "next_message_id" => nil
           }

    assert Enum.map(nodes["nodes"], & &1["node_id"]) == ids

    assert Enum.all?(nodes["nodes"], &(&1["purpose"] == "runs deployments")),
           "purpose must reach peers so they can route by capability"

    assert Enum.all?(
             nodes["nodes"],
             &(not Map.has_key?(&1, "ring_token") and not Map.has_key?(&1, "token"))
           )

    renewed = call(AgentTalk.TestPM, "register_node", Map.take(pm, ["role", "node_id", "token"]))

    same_credentials =
      renewed["token"] == pm["token"] and renewed["ring_token"] == pm["ring_token"]

    assert same_credentials, "renewal must return complete, unchanged credentials"
    assert renewed["node_id"] == pm["node_id"]
    assert renewed["expires_in_seconds"] == nil
    assert renewed["presence_timeout_seconds"] == 60

    sent =
      call(
        AgentTalk.TestPM,
        "communicate",
        auth(renewed, %{action: "send", to_role: "worker", message: "Build it"})
      )

    assert sent["delivered_to"] == ids

    for {name, node} <- workers do
      inbox_status =
        call(
          name,
          "list_nodes",
          auth(node, %{role: "absent", project: "hiko", name: "hiko / worker"})
        )

      assert inbox_status["nodes"] == []

      assert inbox_status["inbox"] == %{
               "pending_messages" => 1,
               "pending_actionable" => 1,
               "next_message_id" => sent["message_id"]
             }

      named = call(name, "list_nodes", auth(node, %{}))

      assert Enum.find(named["nodes"], &(&1["node_id"] == node["node_id"]))["name"] ==
               "hiko / worker"

      received = call(name, "communicate", auth(node, %{action: "receive"}))
      assert Enum.map(received["messages"], & &1["from"]) == [pm["node_id"]]
      assert Enum.map(received["messages"], & &1["ring_id"]) == [pm["ring_id"]]

      call(
        name,
        "communicate",
        auth(node, %{
          action: "send",
          to: [pm["node_id"]],
          message: "Done",
          reply_to: sent["message_id"]
        })
      )
    end

    status = call(AgentTalk.TestPM, "communicate", auth(pm, %{action: "status"}))
    build_it = Enum.find(status["sent"], &(&1["id"] == sent["message_id"]))
    assert build_it, "status must list the sender's own message"

    assert Enum.sort(build_it["received_by"]) == ids and build_it["pending"] == [],
           "status must show every recipient received the assignment"

    inbox = call(AgentTalk.TestPM, "communicate", auth(pm, %{action: "receive"}))
    assert Enum.map(inbox["messages"], & &1["from"]) |> Enum.sort() == ids

    assert Enum.all?(inbox["messages"], &(&1["reply_to"] == sent["message_id"])),
           "replies must carry the answered message id end to end"

    assert {:error, _} = Anubis.Client.call_tool(AgentTalk.TestPM, "register_node", %{})
    assert {:error, _} = Anubis.Client.call_tool(AgentTalk.TestPM, "list_nodes", %{})

    assert {:error, _} =
             Anubis.Client.call_tool(
               AgentTalk.TestPM,
               "communicate",
               auth(pm, %{action: "unknown"})
             )
  end

  test "a parked wait blocks only its own session, and a send unblocks it fast", %{url: url} do
    for name <- [AgentTalk.TestParkPM, AgentTalk.TestParkWatch], do: client(name, url)
    pm = call(AgentTalk.TestParkPM, "register_node", %{role: "pm"})

    worker =
      call(AgentTalk.TestParkPM, "register_node", %{role: "worker", ring_token: pm["ring_token"]})

    parked =
      Task.async(fn ->
        call(AgentTalk.TestParkWatch, "list_nodes", auth(worker, %{wait_seconds: 10}))
      end)

    # Let the park reach the hub, then prove independent sessions stay live:
    # Anubis serializes within a session, so this tests across sessions.
    Process.sleep(200)

    {elapsed_us, listed} =
      :timer.tc(fn -> call(AgentTalk.TestParkPM, "list_nodes", auth(pm, %{})) end)

    other_sessions_live = elapsed_us < 2_000_000
    assert other_sessions_live, "a parked session must not block other MCP sessions"
    refute Map.has_key?(listed, "waited_seconds"), "plain replies must stay byte-identical"

    sent_at = System.monotonic_time(:millisecond)

    call(
      AgentTalk.TestParkPM,
      "communicate",
      auth(pm, %{action: "send", to: [worker["node_id"]], message: "Unblock the watch"})
    )

    woken = Task.await(parked, 5_000)
    unblocked_ms = System.monotonic_time(:millisecond) - sent_at
    assert unblocked_ms < 2_000, "a send must unblock the parked watch promptly"
    assert woken["inbox"]["pending_messages"] == 1
    assert woken["waited_seconds"] > 0
  end

  test "ring scoping and invitation versus node credentials are enforced over MCP", %{url: url} do
    name = AgentTalk.TestScope
    client(name, url)
    pm = call(name, "register_node", %{role: "pm"})
    worker = call(name, "register_node", %{role: "reviewer", ring_token: pm["ring_token"]})
    other_pm = call(name, "register_node", %{role: "pm"})

    outsider =
      call(name, "register_node", %{role: "reviewer", ring_token: other_pm["ring_token"]})

    found = call(name, "list_nodes", auth(pm, %{role: "reviewer"}))
    assert Enum.map(found["nodes"], & &1["node_id"]) == [worker["node_id"]]

    assert tool_error(name, "register_node", %{role: "worker", ring_token: "invalid"}) ==
             "invalid ring token"

    assert tool_error(name, "list_nodes", %{node_id: worker["node_id"], token: pm["ring_token"]}) ==
             "invalid node token"

    assert tool_error(name, "register_node", %{role: "worker", node_id: "chosen"}) =~
             "renewal requires both"

    assert tool_error(
             name,
             "communicate",
             auth(pm, %{
               action: "send",
               to: [worker["node_id"], outsider["node_id"]],
               message: "Mixed"
             })
           ) =~ "unknown or revoked recipients"

    assert call(name, "communicate", auth(worker, %{action: "receive"}))["messages"] == []

    sent =
      call(name, "communicate", auth(pm, %{action: "send", to_role: "all", message: "Ring only"}))

    assert sent["delivered_to"] == [worker["node_id"]]
    assert call(name, "communicate", auth(outsider, %{action: "receive"}))["messages"] == []
  end

  test "tool errors carry machine-readable codes in structured content", %{url: url} do
    name = AgentTalk.TestCodes
    client(name, url)
    pm = call(name, "register_node", %{role: "pm"})

    for {args, code} <- [
          {%{role: "worker", ring_token: "wrong"}, "invalid_ring_token"},
          {%{role: "pm", node_id: pm["node_id"], token: "wrong"}, "invalid_token"},
          {%{role: "pm", node_id: "node-absent", token: "wrong"}, "not_registered"},
          {%{role: "pm", name: "\n"}, "invalid_labels"},
          {%{role: "all"}, "invalid_request"}
        ] do
      assert {:ok, response} = Anubis.Client.call_tool(name, "register_node", args)
      assert response.is_error
      error = response.result["structuredContent"]["error"]
      assert error["code"] == code
      assert is_binary(error["message"]) and error["message"] != ""
    end
  end

  test "MCP exposes partial role delivery and names atomic and all-full blockers", %{url: url} do
    previous_limit = :sys.get_state(AgentTalk.Hub).max_inbox
    :sys.replace_state(AgentTalk.Hub, &%{&1 | max_inbox: 1})
    on_exit(fn -> :sys.replace_state(AgentTalk.Hub, &%{&1 | max_inbox: previous_limit}) end)
    name = AgentTalk.TestPartialSend
    client(name, url)
    pm = call(name, "register_node", %{role: "pm"})

    full =
      call(name, "register_node", %{role: "worker", ring_token: pm["ring_token"], name: "w-3"})

    available =
      call(name, "register_node", %{role: "worker", ring_token: pm["ring_token"], name: "w-4"})

    call(name, "communicate", auth(pm, %{action: "send", to: [full["node_id"]], message: "Full"}))

    blocked =
      tool_error(
        name,
        "communicate",
        auth(pm, %{
          action: "send",
          to: [available["node_id"], full["node_id"]],
          message: "Atomic"
        })
      )

    assert blocked =~ "w-3 (#{full["node_id"]})"
    assert blocked =~ "no messages were delivered"
    assert call(name, "communicate", auth(available, %{action: "receive"}))["messages"] == []

    result =
      call(
        name,
        "communicate",
        auth(pm, %{action: "send", to_role: "worker", message: "New task"})
      )

    assert result["delivered_to"] == [available["node_id"]]

    assert result["skipped"] == [
             %{"node_id" => full["node_id"], "name" => "w-3", "reason" => "inbox_full"}
           ]

    assert {:ok, response} =
             Anubis.Client.call_tool(
               name,
               "communicate",
               auth(pm, %{action: "send", to_role: "worker", message: "Nobody gets this"})
             )

    assert response.is_error,
           "expected all-full tool error (response omitted to protect credentials)"

    error = response.result["structuredContent"]["error"]
    assert error["code"] == "inbox_full"
    assert error["message"] =~ "w-3 (#{full["node_id"]})"
    assert error["message"] =~ "w-4 (#{available["node_id"]})"
    refute Map.has_key?(response.result["structuredContent"], "message_id")

    assert [%{"id" => id, "message" => "New task"}] =
             call(name, "communicate", auth(available, %{action: "receive"}))["messages"]

    assert id == result["message_id"]

    assert [%{"message" => "Full"}] =
             call(name, "communicate", auth(full, %{action: "receive"}))["messages"]
  end

  test "raw MCP initialization provides ring onboarding and exactly three tools", %{url: url} do
    response =
      post(url, %{
        jsonrpc: "2.0",
        id: 1,
        method: "initialize",
        params: %{
          protocolVersion: "2025-11-25",
          capabilities: %{},
          clientInfo: %{name: "raw-test", version: "1"}
        }
      })

    assert response.status == 200
    result = decode(response.body)["result"]
    assert result["protocolVersion"] == "2025-11-25"
    assert result["serverInfo"]["version"] == to_string(Application.spec(:agent_talk, :vsn))
    assert result["instructions"] =~ "ring_token"
    session = List.keyfind(response.headers, "mcp-session-id", 0) |> elem(1)
    headers = [{"mcp-session-id", session}, {"mcp-protocol-version", "2025-11-25"}]

    assert post(url, %{jsonrpc: "2.0", method: "notifications/initialized"}, headers).status ==
             202

    response = post(url, %{jsonrpc: "2.0", id: 2, method: "tools/list", params: %{}}, headers)
    assert response.status == 200
    assert length(decode(response.body)["result"]["tools"]) == 3
  end

  test "rejects foreign browser origins", %{url: url} do
    assert post(url, %{jsonrpc: "2.0", id: 1, method: "tools/list"}, [
             {"origin", "https://example.com"}
           ]).status == 403
  end

  defp client(name, url) do
    start_supervised!(
      {Anubis.Client,
       name: name,
       transport: {:streamable_http, base_url: url},
       client_info: %{"name" => to_string(name), "version" => "1"},
       capabilities: %{}}
    )

    assert :ok = Anubis.Client.await_ready(name)
  end

  defp call(client, tool, args) do
    assert {:ok, response} = Anubis.Client.call_tool(client, tool, args)
    refute response.is_error, "MCP tool failed (response omitted to protect credentials)"
    response.result["structuredContent"]
  end

  defp tool_error(client, tool, args) do
    assert {:ok, response} = Anubis.Client.call_tool(client, tool, args)
    assert response.is_error, "expected a tool error (response omitted to protect credentials)"
    Enum.map_join(response.result["content"], "\n", & &1["text"])
  end

  defp auth(node, fields),
    do: Map.merge(%{node_id: node["node_id"], token: node["token"]}, fields)

  defp post(url, body, headers \\ []) do
    request =
      Finch.build(
        :post,
        url <> "/mcp",
        [
          {"content-type", "application/json"},
          {"accept", "application/json, text/event-stream"} | headers
        ],
        Jason.encode!(body)
      )

    {:ok, response} = Finch.request(request, Anubis.Finch)
    response
  end

  defp decode("{" <> _ = body), do: Jason.decode!(body)

  defp decode(body),
    do:
      body
      |> String.split("\n")
      |> Enum.find(&String.starts_with?(&1, "data: "))
      |> String.replace_prefix("data: ", "")
      |> Jason.decode!()
end
