defmodule AgentTalk.Runner.Group do
  @moduledoc "Own the command group across worker and Store restarts."
  # Losing the owner loses proof of cleanup. Do not restart with an empty slot.
  use GenServer, restart: :temporary

  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  def available? do
    GenServer.call(__MODULE__, :available, 1000)
  catch
    :exit, _ -> false
  end

  def launch(store, cmd, opts) do
    :erlang.monitor(:process, __MODULE__, tag: :group_down)
    # Do not print arguments or environment in a GenServer request log.
    GenServer.call(__MODULE__, {:launch, store, fn -> :exec.run_link(cmd, opts) end}, :infinity)
  catch
    :exit, _ -> exit(:shutdown)
  end

  @impl true
  def init(nil) do
    Process.flag(:trap_exit, true)
    {:ok, nil}
  end

  @impl true
  def handle_call(:available, _, group), do: {:reply, is_nil(group), group}

  def handle_call({:launch, store, run}, {worker, _}, nil) do
    # An old worker may still be preparing a snapshot when its Store is replaced.
    if Process.whereis(AgentTalk.Store) == store and Process.alive?(worker) do
      case run.() do
        {:ok, pid, os} = reply ->
          group = %{worker: worker, ref: Process.monitor(worker), pid: pid, os: os, cleanup: nil}
          {:reply, reply, group}

        {:error, _} ->
          {:reply, :error, nil}
      end
    else
      {:reply, :error, nil}
    end
  end

  def handle_call({:launch, _, _}, _, group), do: {:reply, :error, group}

  @impl true
  def handle_info({:DOWN, ref, _, _, _}, %{ref: ref} = group) do
    if group.pid, do: :exec.stop(group.pid)
    {:noreply, group}
  end

  # The leader exit and the group notification come from different senders.
  def handle_info({:EXIT, pid, reason}, %{pid: pid} = group) do
    send(group.worker, {:command_exit, pid, reason})
    complete(%{group | pid: nil})
  end

  def handle_info({:group_exit, os, result}, %{os: os} = group) do
    complete(%{group | cleanup: result})
  end

  defp complete(%{pid: nil, cleanup: result} = group) when not is_nil(result) do
    Process.demonitor(group.ref, [:flush])
    send(group.worker, {:group_exit, group.os, result})
    {:noreply, if(result == :ok, do: nil, else: :blocked)}
  end

  defp complete(group), do: {:noreply, group}
end
