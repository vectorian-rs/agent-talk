defmodule AgentTalk.HubTest do
  use ExUnit.Case, async: true

  alias AgentTalk.Hub

  setup do
    clock = start_supervised!({Agent, fn -> 0 end})

    hub =
      start_supervised!(
        {Hub,
         name: nil,
         presence_timeout_ms: 1000,
         max_inbox: 2,
         clock: fn -> Agent.get(clock, & &1) end}
      )

    %{hub: hub, clock: clock, pm: register(hub, %{role: "pm"})}
  end

  test "a PM creates a ring and receives credentials and a reusable onboarding template", %{
    pm: pm
  } do
    assert pm.role == "pm"
    assert is_binary(pm.node_id)
    assert is_binary(pm.ring_id)
    assert pm.expires_in_seconds == nil
    assert pm.presence_timeout_seconds == 1
    assert pm.onboarding_prompt_template =~ "<ROLE>"
    assert pm.onboarding_prompt_template =~ "<RING_TOKEN>"
    assert pm.onboarding_prompt_template =~ "name=<LABEL>"
    assert pm.instructions =~ "Save this complete response"
    separate_tokens = pm.token != pm.ring_token
    assert separate_tokens, "node credentials and ring invitations must be distinct"
    template_is_safe = not String.contains?(pm.onboarding_prompt_template, pm.token)
    assert template_is_safe, "onboarding must not disclose the PM's private node token"
  end

  test "agents join with arbitrary roles and a ring invitation", %{hub: hub, pm: pm} do
    worker = join(hub, pm)
    reviewer = join(hub, pm, "reviewer")
    assert worker.role == "worker"
    assert reviewer.role == "reviewer"
    assert worker.ring_id == pm.ring_id
    assert reviewer.ring_id == pm.ring_id
    assert length(Enum.uniq([pm.node_id, worker.node_id, reviewer.node_id])) == 3
    same_invitation = worker.ring_token == pm.ring_token
    assert same_invitation, "saveable registration responses must retain the ring invitation"
  end

  test "display labels can be supplied and updated without changing membership", %{hub: hub} do
    pm = register(hub, %{role: "pm", project: "hiko", name: "hiko / pm"})
    worker = join(hub, pm)
    assert pm.project == "hiko"
    assert pm.name == "hiko / pm"
    assert worker.name == worker.node_id
    send_message(hub, pm, %{to: [worker.node_id], message: "Task"})

    assert {:ok, %{nodes: nodes, inbox: %{pending_messages: 1}}} =
             Hub.list_nodes(auth(worker, %{project: "hiko", name: "hiko / w-1"}), hub)

    assert Enum.find(nodes, &(&1.node_id == worker.node_id)).name == "hiko / w-1"
    assert Enum.find(nodes, &(&1.node_id == pm.node_id)).name == "hiko / pm"

    renewed = register(hub, Map.take(worker, [:role, :node_id, :token]))
    assert renewed.name == "hiko / w-1"
    assert renewed.project == "hiko"
    assert renewed.node_id == worker.node_id
    assert renewed.token == worker.token, "labels must not rotate credentials"
    assert {:ok, %{messages: [%{message: "Task"}]}} = receive_messages(hub, renewed)

    assert {:error, :invalid_token, "invalid node token"} =
             Hub.list_nodes(auth(%{worker | token: "incorrect"}, %{name: "overwrite"}), hub)

    assert {:ok, %{nodes: latest}} = Hub.list_nodes(auth(pm), hub)
    assert Enum.find(latest, &(&1.node_id == worker.node_id)).name == "hiko / w-1"
  end

  test "a purpose line advertises capability and is discoverable in list_nodes", %{hub: hub} do
    pm = register(hub, %{role: "pm"})

    deployer =
      register(hub, %{role: "worker", ring_token: pm.ring_token, purpose: "runs deployments"})

    assert deployer.purpose == "runs deployments"

    assert {:ok, %{nodes: nodes}} = Hub.list_nodes(auth(pm), hub)
    listed = Enum.find(nodes, &(&1.node_id == deployer.node_id))
    assert listed.purpose == "runs deployments"
    assert Enum.find(nodes, &(&1.node_id == pm.node_id)).purpose == nil

    assert {:ok, _} =
             Hub.list_nodes(auth(deployer, %{purpose: "runs deployments and releases"}), hub)

    assert {:ok, %{nodes: updated}} = Hub.list_nodes(auth(pm), hub)

    assert Enum.find(updated, &(&1.node_id == deployer.node_id)).purpose ==
             "runs deployments and releases"

    assert {:error, :invalid_labels, _} =
             Hub.list_nodes(auth(deployer, %{purpose: "bad\npurpose"}), hub)

    assert {:error, :invalid_labels, _} =
             Hub.register(%{role: "worker", ring_token: pm.ring_token, purpose: "\t"}, hub)
  end

  test "invalid labels are rejected and message history retains names while offline", %{
    hub: hub,
    clock: clock
  } do
    for label <- ["", " ", "bad\nname", String.duplicate("x", 129), 42] do
      assert {:error, _, _} = Hub.register(%{role: "pm", name: label}, hub)
    end

    pm = register(hub, %{role: "pm", project: "hiko", name: "hiko / pm"})

    worker =
      register(hub, %{
        role: "worker",
        ring_token: pm.ring_token,
        project: "hiko",
        name: "hiko / w-1"
      })

    assert {:error, _, _} = Hub.list_nodes(auth(worker, %{project: "\n"}), hub)
    assert {:ok, _} = send_message(hub, pm, %{to: [worker.node_id], message: "Task"})
    Agent.update(clock, fn _ -> 1000 end)
    assert {:ok, %{nodes: nodes, messages: [event]}} = Hub.snapshot(hub)
    assert length(nodes) == 3
    assert Enum.all?(nodes, &(not &1.online))
    assert event.project == "hiko"
    assert event.from_name == "hiko / pm"
    assert event.to_names == %{worker.node_id => "hiko / w-1"}
  end

  test "a joining agent needs a valid invitation and cannot choose its own ID", %{
    hub: hub,
    pm: pm
  } do
    assert {:error, _, _} = Hub.register(%{role: "worker"}, hub)

    assert {:error, :invalid_ring_token, "invalid ring token"} =
             Hub.register(%{role: "worker", ring_token: "invalid"}, hub)

    assert {:error, _, _} =
             Hub.register(%{role: "worker", ring_token: pm.ring_token, node_id: "chosen-id"}, hub)

    assert {:error, _, _} = Hub.register(%{role: ""}, hub)
    assert {:error, _, _} = Hub.register(%{role: "all"}, hub)
    assert {:ok, %{nodes: [_]}} = Hub.snapshot(hub)
  end

  test "authenticated discovery is restricted to the caller's ring", %{hub: hub, pm: pm} do
    worker = join(hub, pm)
    other_pm = register(hub, %{role: "pm"})
    join(hub, other_pm)
    assert {:ok, %{ring_id: ring_id, nodes: nodes}} = Hub.list_nodes(auth(pm), hub)
    assert ring_id == pm.ring_id
    assert Enum.map(nodes, & &1.node_id) |> Enum.sort() == Enum.sort([pm.node_id, worker.node_id])
    assert Enum.all?(nodes, &(not Map.has_key?(&1, :token) and not Map.has_key?(&1, :ring_token)))
    assert {:ok, %{nodes: [found]}} = Hub.list_nodes(auth(pm, %{role: "worker"}), hub)
    assert found.node_id == worker.node_id

    assert {:error, :invalid_token, "invalid node token"} =
             Hub.list_nodes(%{node_id: pm.node_id, token: worker.token}, hub)
  end

  test "active renewal preserves ID, tokens, ring and queued messages", %{hub: hub, pm: pm} do
    worker = join(hub, pm)
    assert {:ok, _} = send_message(hub, pm, %{to: [worker.node_id], message: "Task"})
    renewed = register(hub, Map.take(worker, [:role, :node_id, :token]))
    same_credentials = renewed.token == worker.token and renewed.ring_token == worker.ring_token
    assert same_credentials, "renewal must preserve both credentials"
    assert renewed.node_id == worker.node_id
    assert renewed.ring_id == worker.ring_id
    assert {:ok, %{messages: [%{message: "Task"}]}} = receive_messages(hub, renewed)

    assert {:error, :invalid_request, "renewal cannot change role"} =
             Hub.register(%{worker | role: "pm"}, hub)

    assert {:error, :invalid_ring_token, "ring_token does not match this node's ring"} =
             Hub.register(%{worker | ring_token: "wrong-ring"}, hub)
  end

  test "inbox notifications do not consume mail and distinguish successive equal-size batches", %{
    hub: hub,
    pm: pm
  } do
    worker = join(hub, pm)

    assert {:ok, %{message_id: first}} =
             send_message(hub, pm, %{to: [worker.node_id], message: "One"})

    for _ <- 1..2 do
      assert {:ok, %{nodes: [], inbox: %{pending_messages: 1, next_message_id: ^first}}} =
               Hub.list_nodes(auth(worker, %{role: "absent"}), hub)
    end

    assert {:ok, %{messages: [%{id: ^first}]}} = receive_messages(hub, worker)

    assert {:ok, %{inbox: %{pending_messages: 0, next_message_id: nil}}} =
             Hub.list_nodes(auth(worker), hub)

    assert {:ok, %{message_id: second}} =
             send_message(hub, pm, %{to: [worker.node_id], message: "Two"})

    refute first == second

    assert {:ok, %{inbox: %{pending_messages: 1, next_message_id: ^second}}} =
             Hub.list_nodes(auth(worker), hub)
  end

  test "ring invitations never authorize another node's messages or discovery", %{
    hub: hub,
    pm: pm
  } do
    worker = join(hub, pm)

    for token <- [pm.ring_token, pm.token] do
      args = %{node_id: worker.node_id, token: token}
      assert {:error, :invalid_token, "invalid node token"} = Hub.list_nodes(args, hub)

      assert {:error, :invalid_token, "invalid node token"} =
               Hub.communicate(Map.put(args, :action, "receive"), hub)
    end
  end

  test "a PM broadcasts to its workers and receives their private replies", %{hub: hub, pm: pm} do
    workers = [join(hub, pm), join(hub, pm)]

    assert {:ok, %{delivered_to: recipients, message_id: id}} =
             send_message(hub, pm, %{to_role: "worker", message: "Start"})

    assert recipients == Enum.sort(Enum.map(workers, & &1.node_id))

    for worker <- workers do
      assert {:ok, %{messages: [%{id: ^id, from: sender}]}} = receive_messages(hub, worker)
      assert sender == pm.node_id
      assert {:ok, _} = send_message(hub, worker, %{to: [pm.node_id], message: "Ready"})
    end

    assert {:ok, %{messages: replies}} = receive_messages(hub, pm)
    assert Enum.map(replies, & &1.from) |> Enum.sort() == recipients
  end

  test "direct sends and broadcasts cannot cross ring boundaries", %{hub: hub, pm: pm} do
    worker = join(hub, pm)
    other_pm = register(hub, %{role: "pm"})
    outsider = join(hub, other_pm)

    assert {:error, _, _} =
             send_message(hub, pm, %{to: [worker.node_id, outsider.node_id], message: "Mixed"})

    assert {:ok, %{messages: []}} = receive_messages(hub, worker)
    assert {:ok, %{messages: []}} = receive_messages(hub, outsider)

    assert {:ok, %{delivered_to: [recipient]}} =
             send_message(hub, pm, %{to_role: "all", message: "Local"})

    assert recipient == worker.node_id
    assert {:ok, %{messages: []}} = receive_messages(hub, other_pm)
    assert {:ok, %{messages: []}} = receive_messages(hub, outsider)
    assert {:ok, %{messages: []}} = receive_messages(hub, pm)
  end

  test "explicit fan-out deduplicates recipients and preserves FIFO order", %{hub: hub, pm: pm} do
    worker = join(hub, pm)

    assert {:ok, %{delivered_to: [recipient]}} =
             send_message(hub, pm, %{to: [worker.node_id, worker.node_id], message: "First"})

    assert recipient == worker.node_id
    assert {:ok, _} = send_message(hub, pm, %{to: [worker.node_id], message: "Second"})
    assert {:ok, %{messages: messages}} = receive_messages(hub, worker)
    assert Enum.map(messages, & &1.message) == ["First", "Second"]
  end

  test "a received message carries the sender's name and role, not just its id", %{hub: hub} do
    pm = register(hub, %{role: "pm", project: "hiko", name: "hiko / pm"})
    worker = join(hub, pm)

    assert {:ok, %{message_id: id}} =
             send_message(hub, pm, %{to: [worker.node_id], message: "Build it"})

    # The delivered copy names the sender so a recipient need not call list_nodes
    # to learn who messaged it; the id still drives replies.
    assert {:ok, %{messages: [message]}} = receive_messages(hub, worker)
    assert %{id: ^id, from: from, from_name: "hiko / pm", from_role: "pm"} = message
    assert from == pm.node_id
  end

  test "explicit recipients remain atomic and full-inbox errors name every blocker", %{
    hub: hub,
    pm: pm
  } do
    full =
      for name <- ["w-3", "w-4"],
          do: register(hub, %{role: "worker", ring_token: pm.ring_token, name: name})

    available = join(hub, pm)

    assert {:error, :invalid_request, _} =
             send_message(hub, pm, %{to: [available.node_id, "missing"], message: "Unknown"})

    for worker <- full, text <- ["One", "Two"] do
      assert {:ok, _} = send_message(hub, pm, %{to: [worker.node_id], message: text})
    end

    assert {:error, :inbox_full, error} =
             send_message(hub, pm, %{
               to: [available.node_id | Enum.map(full, & &1.node_id)],
               message: "Atomic"
             })

    for worker <- full, do: assert(error =~ "#{worker.name} (#{worker.node_id})")
    assert error =~ "no messages were delivered"
    assert {:ok, %{messages: []}} = receive_messages(hub, available)

    for worker <- full do
      assert {:ok, %{messages: [%{message: "One"}, %{message: "Two"}]}} =
               receive_messages(hub, worker)
    end
  end

  for target <- ["worker", "all"] do
    test "role #{target} skips full offline inboxes without blocking other recipients", %{
      hub: hub,
      clock: clock,
      pm: pm
    } do
      full = register(hub, %{role: "worker", ring_token: pm.ring_token, name: "w-3"})
      available = join(hub, pm)
      for text <- ["One", "Two"], do: send_message(hub, pm, %{to: [full.node_id], message: text})
      Agent.update(clock, fn _ -> 30 * 86_400_000 end)
      full_id = full.node_id
      available_id = available.node_id

      assert {:ok,
              %{
                message_id: id,
                delivered_to: [^available_id],
                skipped: [%{node_id: ^full_id, name: "w-3", reason: "inbox_full"}]
              }} = send_message(hub, pm, %{to_role: unquote(target), message: "New task"})

      assert {:ok, %{messages: [%{id: ^id, to: [^available_id], to_names: names} | _]}} =
               Hub.snapshot(hub)

      assert Map.keys(names) == [available_id]
      assert {:ok, %{sent: [latest | _]}} = Hub.communicate(auth(pm, %{action: "status"}), hub)
      assert latest.to == [available_id]
      assert latest.pending == [available_id]
      assert {:ok, %{messages: [%{id: ^id}]}} = receive_messages(hub, available)

      assert {:ok, %{messages: [%{message: "One"}, %{message: "Two"}]}} =
               receive_messages(hub, full)

      assert {:ok, %{messages: []}} = receive_messages(hub, full)
    end
  end

  test "a role send with every inbox full fails without creating a message", %{hub: hub, pm: pm} do
    worker = register(hub, %{role: "worker", ring_token: pm.ring_token, name: "w-3"})
    for text <- ["One", "Two"], do: send_message(hub, pm, %{to: [worker.node_id], message: text})
    assert {:ok, %{messages: before}} = Hub.snapshot(hub)

    assert {:error, :inbox_full, error} =
             send_message(hub, pm, %{to_role: "worker", message: "Nobody gets this"})

    assert error =~ "w-3 (#{worker.node_id})"
    assert error =~ "no messages were delivered"
    assert {:ok, %{messages: ^before}} = Hub.snapshot(hub)

    assert {:ok, %{messages: [%{message: "One"}, %{message: "Two"}]}} =
             receive_messages(hub, worker)

    assert {:ok, %{messages: []}} = receive_messages(hub, worker)
  end

  test "offline inbox capacity still rejects new mail without deleting accepted mail", %{
    hub: hub,
    clock: clock,
    pm: pm
  } do
    worker = join(hub, pm)
    for text <- ["One", "Two"], do: send_message(hub, pm, %{to: [worker.node_id], message: text})
    Agent.update(clock, fn _ -> 100_000 end)

    assert {:error, :inbox_full, _} =
             send_message(hub, pm, %{to: [worker.node_id], message: "Rejected"})

    assert {:ok, %{messages: [%{message: "One"}, %{message: "Two"}]}} =
             receive_messages(hub, worker)
  end

  test "invalid targeting and messages do not deliver", %{hub: hub, pm: pm} do
    worker = join(hub, pm)

    for fields <- [
          %{to: [], message: "Task"},
          %{to: [worker.node_id], to_role: "worker", message: "Task"},
          %{message: "Task"},
          %{to: [worker.node_id], message: "  "},
          %{to: [worker.node_id]},
          %{to: [worker.node_id], message: String.duplicate("a", 65_537)}
        ] do
      assert {:error, _, _} = send_message(hub, pm, fields)
    end

    assert {:ok, %{messages: []}} = receive_messages(hub, worker)
  end

  test "reply references reach recipients and history without parent existence checks", %{
    hub: hub,
    pm: pm
  } do
    worker = join(hub, pm)

    assert {:ok, %{message_id: task}} =
             send_message(hub, pm, %{to: [worker.node_id], message: "Task"})

    assert {:ok, %{messages: [%{id: ^task, reply_to: nil}]}} = receive_messages(hub, worker)

    assert {:ok, %{message_id: done}} =
             send_message(hub, worker, %{to: [pm.node_id], message: "Done", reply_to: task})

    assert {:ok, %{messages: [%{id: ^done, reply_to: ^task}]}} = receive_messages(hub, pm)
    assert {:ok, %{messages: [%{id: ^done, reply_to: ^task} | _]}} = Hub.snapshot(hub)

    pruned = "message-999999"

    assert {:ok, _} =
             send_message(hub, pm, %{to: [worker.node_id], message: "Ref", reply_to: pruned})

    for invalid <- ["", "x y", String.duplicate("a", 65), 5] do
      assert {:error, :invalid_request, "reply_to must be a message id"} =
               send_message(hub, pm, %{to: [worker.node_id], message: "Bad", reply_to: invalid})
    end

    assert {:error, :invalid_request, _} =
             Hub.communicate(auth(worker, %{action: "receive", reply_to: done}), hub)
  end

  test "public snapshots retain ring routes without exposing credentials or draining inboxes", %{
    hub: hub,
    pm: pm
  } do
    worker = join(hub, pm)

    assert {:ok, %{message_id: id}} =
             send_message(hub, pm, %{to: [worker.node_id], message: "Task"})

    assert {:ok, %{messages: [event]} = snapshot} = Hub.snapshot(hub)
    assert event.id == id
    assert event.ring_id == pm.ring_id
    assert event.to == [worker.node_id]
    assert event.received_by == []
    public_json = Jason.encode!(snapshot)

    credentials_leaked =
      Enum.any?([pm.token, worker.token, pm.ring_token], &String.contains?(public_json, &1))

    refute credentials_leaked, "operator snapshots must not expose invitation or node tokens"
    assert {:ok, %{messages: [%{id: ^id}]}} = receive_messages(hub, worker)
  end

  test "operator history retains the newest 50 sends after inboxes are drained", %{
    hub: hub,
    pm: pm
  } do
    worker = join(hub, pm)

    for number <- 1..55 do
      assert {:ok, _} =
               send_message(hub, pm, %{to: [worker.node_id], message: "Message #{number}"})

      assert {:ok, _} = receive_messages(hub, worker)
    end

    assert {:ok, %{messages: history, history_limit: 50}} = Hub.snapshot(hub)
    assert length(history) == 50
    assert hd(history).message == "Message 55"
    assert List.last(history).message == "Message 6"
    assert {:error, _, _} = send_message(hub, pm, %{to: ["missing"], message: "Failed"})
    assert {:ok, %{messages: ^history}} = Hub.snapshot(hub)
  end

  test "collection status tracks each recipient separately", %{hub: hub, pm: pm} do
    first = join(hub, pm)
    second = join(hub, pm)
    assert {:ok, _} = send_message(hub, pm, %{to_role: "worker", message: "Start"})
    receive_messages(hub, first)
    assert {:ok, %{messages: [%{received_by: [collected]}]}} = Hub.snapshot(hub)
    assert collected == first.node_id
    receive_messages(hub, second)
    assert {:ok, %{messages: [%{received_by: recipients}]}} = Hub.snapshot(hub)
    assert Enum.sort(recipients) == Enum.sort([first.node_id, second.node_id])
  end

  test "status reports a sender's own messages and who has received each", %{hub: hub, pm: pm} do
    first = join(hub, pm)
    second = join(hub, pm)

    assert {:ok, %{message_id: id}} =
             send_message(hub, pm, %{to_role: "worker", message: "Start"})

    assert {:ok, %{sent: [sent]}} = Hub.communicate(auth(pm, %{action: "status"}), hub)
    assert sent.id == id
    assert Enum.sort(sent.to) == Enum.sort([first.node_id, second.node_id])
    assert sent.received_by == []
    assert Enum.sort(sent.pending) == Enum.sort([first.node_id, second.node_id])

    receive_messages(hub, first)
    assert {:ok, %{sent: [updated]}} = Hub.communicate(auth(pm, %{action: "status"}), hub)
    assert updated.received_by == [first.node_id]
    assert updated.pending == [second.node_id]

    # A recipient that has sent nothing sees an empty list, never the PM's send.
    assert {:ok, %{sent: []}} = Hub.communicate(auth(first, %{action: "status"}), hub)

    assert {:error, :invalid_request, _} =
             Hub.communicate(auth(pm, %{action: "status", message: "x"}), hub)
  end

  test "configured history limit trims the log without truncating the inbox" do
    hub =
      start_supervised!(
        Supervisor.child_spec({Hub, name: nil, history_limit: 2}, id: :limited_history)
      )

    pm = register(hub, %{role: "pm"})
    worker = join(hub, pm)

    for number <- 1..4,
        do: send_message(hub, pm, %{to: [worker.node_id], message: "Message #{number}"})

    assert {:ok, %{messages: history, history_limit: 2}} = Hub.snapshot(hub)
    assert Enum.map(history, & &1.message) == ["Message 4", "Message 3"]
    assert {:ok, %{messages: inbox}} = receive_messages(hub, worker)
    assert Enum.map(inbox, & &1.message) == Enum.map(1..4, &"Message #{&1}")
  end

  test "evicting a node frees its slot, discards its mail and invalidates its token", %{
    hub: hub,
    pm: pm
  } do
    worker = join(hub, pm)
    other = join(hub, pm)
    send_message(hub, pm, %{to: [worker.node_id], message: "Queued"})

    assert {:ok, %{evicted: true}} = Hub.evict(worker.node_id, hub)

    assert {:ok, %{nodes: nodes}} = Hub.list_nodes(auth(pm), hub)
    refute Enum.any?(nodes, &(&1.node_id == worker.node_id))
    assert Enum.any?(nodes, &(&1.node_id == other.node_id)), "eviction is scoped to its target"

    assert {:error, :not_registered, _} = Hub.list_nodes(auth(worker), hub)

    # Idempotent: re-evicting or evicting an unknown id is a safe no-op.
    assert {:ok, %{evicted: false}} = Hub.evict(worker.node_id, hub)
    assert {:ok, %{evicted: false}} = Hub.evict("node-999999", hub)
  end

  test "evicting a node releases its parked long-poll waiter as not registered", %{
    hub: hub,
    pm: pm
  } do
    worker = join(hub, pm)
    parked = Task.async(fn -> Hub.list_nodes(auth(worker, %{wait_seconds: 10}), hub) end)
    await_waiter(hub, worker.node_id)
    assert {:ok, %{evicted: true}} = Hub.evict(worker.node_id, hub)
    assert {:error, :not_registered, _} = Task.await(parked, 1000)
    assert :sys.get_state(hub).waiters == %{}
  end

  test "an operator broadcast reaches every ring member as an operator message", %{
    hub: hub,
    pm: pm
  } do
    workers = [join(hub, pm), join(hub, pm)]
    other_pm = register(hub, %{role: "pm"})
    outsider = join(hub, other_pm)

    assert {:ok, %{delivered_to: recipients, message_id: id}} =
             Hub.broadcast(pm.ring_id, "Spec changed, pause", hub)

    assert recipients == Enum.sort([pm.node_id | Enum.map(workers, & &1.node_id)])

    for member <- [pm | workers] do
      assert {:ok, %{messages: [%{id: ^id, from: "operator", message: "Spec changed, pause"}]}} =
               receive_messages(hub, member)
    end

    assert {:ok, %{messages: []}} = receive_messages(hub, outsider), "scoped to the one ring"
  end

  test "an operator broadcast skips full members but still wakes available watchers", %{
    hub: hub,
    pm: pm
  } do
    worker = register(hub, %{role: "worker", ring_token: pm.ring_token, name: "w-3"})
    other_pm = register(hub, %{role: "pm"})
    for text <- ["One", "Two"], do: send_message(hub, pm, %{to: [worker.node_id], message: text})
    task = Task.async(fn -> Hub.list_nodes(auth(pm, %{wait_seconds: 10}), hub) end)
    await_waiter(hub, pm.node_id)
    pm_id = pm.node_id
    worker_id = worker.node_id

    assert {:ok, %{message_id: id, delivered_to: [^pm_id], skipped: [skipped]}} =
             Hub.broadcast(pm.ring_id, "Partial announcement", hub)

    assert skipped == %{node_id: worker_id, name: "w-3", reason: "inbox_full"}
    assert {:ok, %{inbox: %{pending_messages: 1}}} = Task.await(task)
    assert {:ok, %{messages: [%{id: ^id}]}} = receive_messages(hub, pm)
    assert {:ok, %{messages: []}} = receive_messages(hub, other_pm)

    assert {:ok, %{messages: [%{message: "One"}, %{message: "Two"}]}} =
             receive_messages(hub, worker)
  end

  test "an operator broadcast fails when every member is full", %{hub: hub, pm: pm} do
    for text <- ["One", "Two"], do: send_message(hub, pm, %{to: [pm.node_id], message: text})
    assert {:ok, %{messages: before}} = Hub.snapshot(hub)
    assert {:error, :inbox_full, error} = Hub.broadcast(pm.ring_id, "Not delivered", hub)
    assert error =~ pm.node_id
    assert error =~ "no messages were delivered"
    assert {:ok, %{messages: ^before}} = Hub.snapshot(hub)
  end

  test "an operator broadcast wakes a parked long-poll watcher immediately", %{hub: hub, pm: pm} do
    worker = join(hub, pm)
    parked = Task.async(fn -> Hub.list_nodes(auth(worker, %{wait_seconds: 10}), hub) end)
    await_waiter(hub, worker.node_id)
    assert {:ok, %{delivered_to: [_, _]}} = Hub.broadcast(pm.ring_id, "Wake up", hub)
    assert {:ok, %{inbox: %{pending_messages: 1}}} = Task.await(parked, 1000)
  end

  test "an operator broadcast refuses an empty ring and a blank message", %{hub: hub, pm: pm} do
    # A non-numeric ring id can never collide with an allocated "ring-<integer>",
    # unlike a hardcoded number which the global id counter can reach.
    assert {:error, :invalid_request, _} = Hub.broadcast("ring-absent", "Anyone?", hub)
    assert {:error, :invalid_request, _} = Hub.broadcast(pm.ring_id, "   ", hub)

    assert {:ok, %{messages: []}} = receive_messages(hub, pm),
           "a rejected broadcast delivers nothing"
  end

  test "a long-poll return after the presence timeout preserves membership", %{
    hub: hub,
    clock: clock,
    pm: pm
  } do
    worker = join(hub, pm)
    parked = Task.async(fn -> Hub.list_nodes(auth(worker, %{wait_seconds: 10}), hub) end)
    await_waiter(hub, worker.node_id)
    {_from, timer, _args} = :sys.get_state(hub).waiters[worker.node_id]

    Agent.update(clock, fn _ -> 1001 end)
    send(hub, {:timeout, timer, {:waiter_timeout, worker.node_id}})

    assert {:ok, %{inbox: %{pending_messages: 0}}} = Task.await(parked, 1000)
    {:ok, %{nodes: nodes}} = Hub.snapshot(hub)
    assert Enum.find(nodes, &(&1.node_id == worker.node_id)).online
  end

  test "failed presence persistence cannot revoke a parked member" do
    dir = Path.join(System.tmp_dir!(), "agent_talk_p2_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    file = Path.join(dir, "memberships.json")
    on_exit(fn -> File.rm_rf!(dir) end)

    start_supervised!({Phoenix.PubSub, name: AgentTalk.P2PubSub}, id: :p2_pubsub)
    clock = start_supervised!({Agent, fn -> 0 end}, id: :p2_clock)

    hub =
      start_supervised!(
        {Hub,
         name: nil,
         presence_timeout_ms: 1000,
         max_inbox: 2,
         membership_file: file,
         pubsub: AgentTalk.P2PubSub,
         clock: fn -> Agent.get(clock, & &1) end},
        id: :p2_hub
      )

    pm = register(hub, %{role: "pm"})
    worker = join(hub, pm)
    parked = Task.async(fn -> Hub.list_nodes(auth(worker, %{wait_seconds: 10}), hub) end)
    await_waiter(hub, worker.node_id)
    {_from, timer, _args} = :sys.get_state(hub).waiters[worker.node_id]

    # Subscribe after setup so only the presence update reaches this process.
    Phoenix.PubSub.subscribe(AgentTalk.P2PubSub, Hub.topic())

    # The presence timeout passes while the store is temporarily unwritable.
    Agent.update(clock, fn _ -> 1001 end)
    File.rm!(file)
    File.mkdir!(file)

    send(hub, {:timeout, timer, {:waiter_timeout, worker.node_id}})

    assert {:ok, %{inbox: %{pending_messages: 0}}} = Task.await(parked, 1000)
    assert_receive :hub_updated
    {:ok, %{nodes: nodes}} = Hub.snapshot(hub)
    assert Enum.find(nodes, &(&1.node_id == worker.node_id)).online
  end

  test "a long-poll wake does not revert a label changed during the wait", %{hub: hub, pm: pm} do
    worker = join(hub, pm)

    parked =
      Task.async(fn -> Hub.list_nodes(auth(worker, %{wait_seconds: 10, name: "stale"}), hub) end)

    await_waiter(hub, worker.node_id)

    # A newer renewal changes the name while the caller is parked.
    assert {:ok, _} =
             Hub.register(
               %{node_id: worker.node_id, role: "worker", token: worker.token, name: "fresh"},
               hub
             )

    # Mail wakes the waiter, which replays its original (stale-name) request.
    assert {:ok, _} = send_message(hub, pm, %{to: [worker.node_id], message: "wake"})
    assert {:ok, _} = Task.await(parked, 1000)

    {:ok, %{nodes: nodes}} = Hub.list_nodes(auth(pm), hub)
    assert Enum.find(nodes, &(&1.node_id == worker.node_id)).name == "fresh"
  end

  test "IDs are never reused after inactivity or hub replacement within the server VM", %{
    hub: hub,
    clock: clock,
    pm: pm
  } do
    workers = for _ <- 1..20, do: join(hub, pm)
    Agent.update(clock, fn _ -> 1000 end)
    new_pm = register(hub, %{role: "pm", ring_token: pm.ring_token})
    more_workers = for _ <- 1..20, do: join(hub, new_pm)
    replacement = start_supervised!(Supervisor.child_spec({Hub, name: nil}, id: :replacement))

    assert {:error, :invalid_ring_token, "invalid ring token"} =
             Hub.register(%{role: "worker", ring_token: pm.ring_token}, replacement)

    replaced_pm = register(replacement, %{role: "pm"})
    ids = Enum.map([pm, new_pm, replaced_pm | workers ++ more_workers], & &1.node_id)
    assert length(Enum.uniq(ids)) == length(ids)
    assert new_pm.ring_id == pm.ring_id
  end

  test "concurrent role-only joins receive distinct IDs in the same ring", %{hub: hub, pm: pm} do
    results =
      1..40
      |> Enum.map(fn _ -> Task.async(fn -> join(hub, pm) end) end)
      |> Enum.map(&Task.await/1)

    assert length(Enum.uniq_by(results, & &1.node_id)) == 40
    assert Enum.all?(results, &(&1.ring_id == pm.ring_id))
  end

  test "presence sweeps publish offline status without removing membership", %{clock: clock} do
    start_supervised!({Phoenix.PubSub, name: AgentTalk.HubTestPubSub})
    Phoenix.PubSub.subscribe(AgentTalk.HubTestPubSub, Hub.topic())

    hub =
      start_supervised!(
        Supervisor.child_spec(
          {Hub,
           name: nil,
           presence_timeout_ms: 1000,
           clock: fn -> Agent.get(clock, & &1) end,
           pubsub: AgentTalk.HubTestPubSub},
          id: :observed
        )
      )

    register(hub, %{role: "pm"})
    assert_receive :hub_updated
    Agent.update(clock, fn _ -> 1000 end)
    send(hub, :sweep)
    assert_receive :hub_updated
    assert {:ok, %{nodes: [%{online: false}]}} = Hub.snapshot(hub)
  end

  describe "long-poll waits" do
    test "a parked empty-inbox wait wakes the moment mail arrives", %{hub: hub, pm: pm} do
      worker = join(hub, pm)
      parked = Task.async(fn -> Hub.list_nodes(auth(worker, %{wait_seconds: 10}), hub) end)
      await_waiter(hub, worker.node_id)
      send_message(hub, pm, %{to: [worker.node_id], message: "Wake up"})

      assert {:ok, %{inbox: %{pending_messages: 1}, waited_seconds: waited}} =
               Task.await(parked, 1000)

      assert waited > 0
      assert :sys.get_state(hub).waiters == %{}
      assert {:ok, %{messages: [%{message: "Wake up"}]}} = receive_messages(hub, worker)
    end

    test "with no mail the park ends after the clamped grant with an empty payload", %{
      clock: clock
    } do
      hub =
        start_supervised!(
          Supervisor.child_spec(
            {Hub, name: nil, presence_timeout_ms: 100, clock: fn -> Agent.get(clock, & &1) end},
            id: :clamped
          )
        )

      pm = register(hub, %{role: "pm"})

      assert {:ok, %{inbox: %{pending_messages: 0}, waited_seconds: waited}} =
               Hub.list_nodes(auth(pm, %{wait_seconds: 10}), hub)

      assert waited == 0.05, "the grant must be clamped to half the presence interval"
      assert :sys.get_state(hub).waiters == %{}
    end

    test "mail already queued and zero waits return immediately with a zero wait", %{
      hub: hub,
      pm: pm
    } do
      worker = join(hub, pm)
      send_message(hub, pm, %{to: [worker.node_id], message: "Queued"})

      assert {:ok, %{inbox: %{pending_messages: 1}, waited_seconds: 0}} =
               Hub.list_nodes(auth(worker, %{wait_seconds: 10}), hub)

      assert {:ok, %{waited_seconds: 0}} = Hub.list_nodes(auth(pm, %{wait_seconds: 0}), hub)
    end

    test "an offline member remains parked until mail arrives", %{
      hub: hub,
      pm: pm,
      clock: clock
    } do
      worker = join(hub, pm)
      parked = Task.async(fn -> Hub.list_nodes(auth(worker, %{wait_seconds: 10}), hub) end)
      await_waiter(hub, worker.node_id)
      Agent.update(clock, fn _ -> 2000 end)
      send(hub, :sweep)
      assert Map.has_key?(:sys.get_state(hub).nodes, worker.node_id)
      send_message(hub, pm, %{to: [worker.node_id], message: "Still here"})
      assert {:ok, %{inbox: %{pending_messages: 1}}} = Task.await(parked, 1000)
      assert :sys.get_state(hub).waiters == %{}
    end

    test "a second park releases the first and survives the first park's stale timeout", %{
      hub: hub,
      pm: pm
    } do
      worker = join(hub, pm)
      first = Task.async(fn -> Hub.list_nodes(auth(worker, %{wait_seconds: 10}), hub) end)
      await_waiter(hub, worker.node_id)
      {_from, stale_timer, _args} = :sys.get_state(hub).waiters[worker.node_id]
      second = Task.async(fn -> Hub.list_nodes(auth(worker, %{wait_seconds: 10}), hub) end)

      assert {:ok, %{inbox: %{pending_messages: 0}, waited_seconds: waited}} =
               Task.await(first, 1000)

      assert waited > 0
      send(hub, {:timeout, stale_timer, {:waiter_timeout, worker.node_id}})
      assert map_size(:sys.get_state(hub).waiters) == 1
      send_message(hub, pm, %{to: [worker.node_id], message: "For the second park"})
      assert {:ok, %{inbox: %{pending_messages: 1}}} = Task.await(second, 1000)
      assert :sys.get_state(hub).waiters == %{}
    end

    test "plain calls stay byte-identical and bad waits are rejected", %{hub: hub, pm: pm} do
      assert {:ok, plain} = Hub.list_nodes(auth(pm), hub)
      refute Map.has_key?(plain, :waited_seconds)

      for bad <- ["x", -1, 1.5] do
        assert {:error, :invalid_request, message} =
                 Hub.list_nodes(auth(pm, %{wait_seconds: bad}), hub)

        assert message =~ "wait_seconds"
      end
    end
  end

  defp await_waiter(hub, node_id) do
    unless Map.has_key?(:sys.get_state(hub).waiters, node_id) do
      Process.sleep(5)
      await_waiter(hub, node_id)
    end
  end

  test "a status is pending but not actionable, a handoff is both", %{hub: hub, pm: pm} do
    worker = join(hub, pm)

    assert {:ok, _} =
             send_message(hub, pm, %{
               to: [worker.node_id],
               message: "the budget moved",
               kind: "status"
             })

    assert {:ok, %{inbox: inbox}} = Hub.list_nodes(auth(worker), hub)
    assert inbox.pending_messages == 1
    assert inbox.pending_actionable == 0

    assert {:ok, _} =
             send_message(hub, pm, %{
               to: [worker.node_id],
               message: "pick up #1 feature",
               kind: "handoff"
             })

    assert {:ok, %{inbox: inbox}} = Hub.list_nodes(auth(worker), hub)
    assert inbox.pending_actionable == 1
  end

  test "the inbox copy carries kind, recipients and project", %{hub: hub, pm: pm} do
    worker = join(hub, pm)

    assert {:ok, _} =
             send_message(hub, pm, %{to: [worker.node_id], message: "a status", kind: "status"})

    assert {:ok, %{messages: [message]}} = receive_messages(hub, worker)
    assert message.kind == "status"
    assert message.expects_reply == false
    assert message.to == [worker.node_id]
    assert Map.has_key?(message, :project)
  end

  test "information never expects a reply, and there is no receipt kind", %{hub: hub, pm: pm} do
    worker = join(hub, pm)

    for kind <- ["status", "fyi"] do
      assert {:error, :invalid_request, why} =
               send_message(hub, pm, %{
                 to: [worker.node_id],
                 message: "the budget moved",
                 kind: kind,
                 expects_reply: true
               })

      assert why =~ "expects no reply"
    end

    assert {:error, :invalid_request, why} =
             send_message(hub, worker, %{to: [pm.node_id], message: "got it", kind: "ack"})

    assert why =~ "kind must be one of"
    assert {:ok, %{inbox: %{pending_messages: 0}}} = Hub.list_nodes(auth(worker), hub)
  end

  test "information mail cannot crowd work out of an inbox", %{hub: hub, pm: pm} do
    worker = join(hub, pm)
    status = %{to: [worker.node_id], message: "the budget moved", kind: "status"}
    handoff = %{to: [worker.node_id], message: "pick up #1 feature", kind: "handoff"}

    assert {:ok, _} = send_message(hub, pm, status)
    assert {:ok, _} = send_message(hub, pm, status)
    assert {:error, :inbox_full, _} = send_message(hub, pm, status)

    assert {:ok, _} = send_message(hub, pm, handoff)
    assert {:ok, _} = send_message(hub, pm, handoff)
    assert {:error, :inbox_full, _} = send_message(hub, pm, handoff)

    assert {:ok, %{inbox: %{pending_messages: 4, pending_actionable: 2}}} =
             Hub.list_nodes(auth(worker), hub)
  end

  test "a status goes to at most two recipients; a decision may broadcast", %{hub: hub, pm: pm} do
    worker = join(hub, pm)
    second = join(hub, pm)
    third = join(hub, pm)
    everyone = [worker.node_id, second.node_id, third.node_id]

    assert {:error, :invalid_request, why} =
             send_message(hub, pm, %{to: everyone, message: "a status", kind: "status"})

    assert why =~ "the record is the broadcast"

    assert {:ok, _} =
             send_message(hub, pm, %{
               to: everyone,
               message: "the schema is frozen",
               kind: "decision"
             })
  end

  test "an information body is capped; work is not", %{hub: hub, pm: pm} do
    worker = join(hub, pm)
    long = String.duplicate("a", 1_001)

    for kind <- ["status", "fyi"] do
      assert {:error, :invalid_request, why} =
               send_message(hub, pm, %{to: [worker.node_id], message: long, kind: kind})

      assert why =~ "put the detail in the record"
    end

    for kind <- ["message", "handoff", "decision"] do
      assert {:ok, _} =
               send_message(hub, pm, %{to: [worker.node_id], message: long, kind: kind})

      assert {:ok, %{messages: [_]}} = receive_messages(hub, worker)
    end
  end

  defp register(hub, args) do
    {:ok, node} = Hub.register(args, hub)
    node
  end

  defp join(hub, pm, role \\ "worker"),
    do: register(hub, %{role: role, ring_token: pm.ring_token})

  defp auth(node, fields \\ %{}),
    do: Map.merge(%{node_id: node.node_id, token: node.token}, fields)

  defp send_message(hub, node, fields),
    do: Hub.communicate(auth(node, Map.put(fields, :action, "send")), hub)

  defp receive_messages(hub, node), do: Hub.communicate(auth(node, %{action: "receive"}), hub)
end
