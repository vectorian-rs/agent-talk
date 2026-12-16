defmodule AgentTalk.Runner do
  @moduledoc "Run one trusted command in the caller's directory. Keep stderr separate."
  alias Exile.Process, as: Child

  def run([name | args], input, pi) do
    path =
      if String.contains?(name, "/"), do: Path.absname(name), else: System.find_executable(name)

    {:ok, _} = :exec.start_link([])
    {:ok, _} = System.trap_signal(:sigterm, fn -> System.halt(143) end)

    cond do
      is_nil(path) or not File.exists?(path) -> failed(127)
      not File.regular?(path) or is_nil(System.find_executable(path)) -> failed(126)
      input == :inherit and not pi -> inherit(path, args)
      true -> pipe([path | args], input, pi)
    end
  end

  defp failed(code) do
    IO.puts(:stderr, "Cannot start command")
    {code, nil}
  end

  defp inherit(path, args) do
    port = Port.open({:spawn_executable, path}, [:nouse_stdio, :exit_status, args: args])
    monitor_group(Port.info(port, :os_pid))

    receive do
      {^port, {:exit_status, code}} -> {code, nil}
    end
  rescue
    e in ErlangError -> failed(if e.original == :enoent, do: 127, else: 126)
  end

  # A regular port cannot close stdin independently or apply backpressure to stdout.
  defp pipe(command, input, pi) do
    :ok = :io.setopts(encoding: :latin1)
    {:ok, _} = Application.ensure_all_started(:exile)
    {:ok, child} = Child.start_link(command, stderr: :console)
    monitor_group(Child.os_pid(child))

    writer =
      Task.async(fn ->
        receive do
          :write -> write(child, input)
        end
      end)

    :ok = Child.change_pipe_owner(child, :stdin, writer.pid)
    send(writer.pid, :write)
    metrics = consume(child, pi)
    {:ok, code} = Child.await_exit(child, :infinity)
    Task.shutdown(writer, :brutal_kill)
    {code, metrics}
  end

  defp write(child, input) do
    chunks = if input == :inherit, do: IO.binstream(:stdio, 16_384), else: input

    Enum.reduce_while(chunks, :ok, fn bytes, _ ->
      case Child.write(child, bytes) do
        :ok -> {:cont, :ok}
        {:error, _} -> {:halt, :closed}
      end
    end)
  end

  defp chunks(child) do
    Stream.unfold(child, fn child ->
      case Child.read(child, 16_384) do
        {:ok, bytes} -> {IO.iodata_to_binary(bytes), child}
        :eof -> nil
      end
    end)
  end

  defp consume(child, false) do
    Enum.each(chunks(child), &IO.binwrite/1)
    nil
  end

  defp consume(child, true) do
    {metrics, answer} = AgentTalk.Pi.read(chunks(child))
    unless metrics["complete"], do: IO.puts(:stderr, "Incomplete Pi instrumentation")
    IO.binwrite(answer)
    metrics
  rescue
    _ ->
      IO.puts(:stderr, "Pi reader failed. Metrics unavailable.")
      Stream.run(chunks(child))
      nil
  end

  # The native monitor survives abrupt VM exits, including Ctrl-C.
  # A short command can exit before the port reports its PID.
  defp monitor_group({_, pid}) do
    case :exec.manage(pid, [:kill_group, kill_timeout: 1]) do
      {:ok, _, ^pid} ->
        :ok

      {:error, :not_found} ->
        :ok

      {:error, _} ->
        IO.puts(
          :stderr,
          "Cannot monitor command. Check for running processes after interruption."
        )
    end
  end

  defp monitor_group(_), do: :ok
end
