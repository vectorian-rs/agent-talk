defmodule AgentTalk.Runner.Fifo do
  @moduledoc "Named pipes with one demand-driven Rust port per observed stream."
  alias AgentTalk.Runner.Reader

  @window 8
  @refill max(1, div(@window, 2))

  def run(dir, cmd, opts, job, supervise) do
    pi = job.command["pi"]
    streams = if pi, do: [:stdout, :stderr], else: [:stderr]

    pipes =
      for name <- streams do
        path = Path.join(dir, Atom.to_string(name))
        {_, 0} = System.cmd("mkfifo", ["-m", "600", path], stderr_to_stdout: true)
        # Keep both ends open across startup. After group exit, closing signals EOF.
        keeper = File.open!(path, [:raw, :binary, :read, :write])
        reader = Reader.start(name, fn -> stream(path) end, pi)
        {name, path, keeper, reader}
      end

    outputs = for {name, path, _, _} <- pipes, do: {name, path}

    readers = Map.new(pipes, fn {name, _, _, task} -> {name, task} end)

    try do
      {:ok, pid, os} = :exec.run_link(cmd, [:stdin | outputs ++ opts])
      # Send in bounded packets. An early stdin close is not a launch failure.
      Task.start_link(fn -> write(pid, job.input) end)
      {supervise.(pid, os), readers}
    after
      for {_, _, keeper, _} <- pipes, do: File.close(keeper)
    end
  end

  defp write(pid, <<packet::binary-size(32768), rest::binary>>) do
    if :exec.send(pid, packet) == :ok, do: write(pid, rest)
  end

  defp write(pid, rest) do
    if rest != "", do: :exec.send(pid, rest)
    :exec.send(pid, :eof)
  end

  defp stream(path) do
    helper = Application.app_dir(:agent_talk, "native/fifo_reader")

    port =
      Port.open({:spawn_executable, helper}, [
        :binary,
        :exit_status,
        packet: 2,
        env: Enum.map(System.get_env(), fn {key, _} -> {String.to_charlist(key), false} end),
        args: [path]
      ])

    receive do
      {^port, {:data, ""}} -> :ok
      {^port, {:exit_status, _}} -> raise "FIFO open failed"
    end

    # Replenish only after the consumer takes a half-window of replies.
    Port.command(port, <<@window>>)

    Stream.unfold(@refill, fn remaining ->
      remaining =
        if remaining == 0 do
          Port.command(port, <<@refill>>)
          @refill
        else
          remaining
        end

      receive do
        {^port, {:data, ""}} ->
          # Acknowledge EOF before the helper exits so a late refill cannot race exit.
          Port.command(port, <<0>>)

          receive do
            {^port, {:exit_status, 0}} -> nil
            {^port, {:exit_status, _}} -> raise "FIFO close failed"
          end

        {^port, {:data, bytes}} ->
          {bytes, remaining - 1}

        {^port, {:exit_status, _}} ->
          raise "FIFO read failed"
      end
    end)
  end
end
