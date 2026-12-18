defmodule AgentTalk.Runner.Reader do
  @moduledoc "One demand at a time. The pipe owner keeps draining if its parser dies."
  alias AgentTalk.{Diagnostics, Pi}

  def start(name, open, pi) do
    owner = self()

    parser =
      Task.async(fn ->
        try do
          Process.set_label({:agent_talk, name})

          receive do
            {:source, source} ->
              ref = Process.monitor(source)

              chunks =
                Stream.unfold(source, fn pid ->
                  send(pid, :next)

                  receive do
                    {:bytes, chunk} -> {chunk, pid}
                    :eof -> nil
                    {:DOWN, ^ref, _, _, _} -> throw(:lost)
                  end
                end)

              parse(name, chunks, pi)
          end
        catch
          _, _ -> %{complete: false}
        end
      end)

    {:ok, source} =
      Task.start_link(fn ->
        ref = Process.monitor(parser.pid)
        chunks = open.()
        send(parser.pid, {:source, self()})
        send(owner, {:ready, self()})

        Enum.reduce(chunks, :reading, fn
          _, :drain ->
            :drain

          bytes, :reading ->
            receive do
              :next ->
                send(parser.pid, {:bytes, bytes})
                :reading

              {:DOWN, ^ref, _, _, _} ->
                :drain
            end
        end)

        send(parser.pid, :eof)
      end)

    receive do
      {:ready, ^source} -> parser
      {:EXIT, ^source, _} -> raise "pipe setup failed"
    after
      2000 -> raise "pipe setup timeout"
    end
  end

  defp parse(:stderr, chunks, _), do: Diagnostics.read(chunks)

  defp parse(:stdout, chunks, nil) do
    output =
      Enum.reduce(chunks, "", fn
        chunk, acc when byte_size(acc) + byte_size(chunk) <= 65_536 -> acc <> chunk
        _, _ -> nil
      end)

    {nil, output}
  end

  defp parse(:stdout, chunks, pi), do: Pi.read(chunks, pi)

  def finish(nil), do: nil

  def finish(task) do
    case Task.yield(task, 2000) || Task.shutdown(task, :brutal_kill) do
      {:ok, result} -> result
      _ -> %{complete: false}
    end
  end
end
