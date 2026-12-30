# An OS-owned listener lets tests check termination without a process-list utility.
# Deliberately survive TERM and port EOF. Do not leave a permanent listener on failure.
:ok = :os.set_signal(:sigterm, :ignore)
{:ok, socket} = :gen_tcp.listen(0, ip: {127, 0, 0, 1})
{:ok, port} = :inet.port(socket)
IO.puts(port)
Process.sleep(15_000)
