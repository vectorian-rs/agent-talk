defmodule AgentTalk.View do
  def render({groups, recent}) do
    """
    <!doctype html><html lang="en"><meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta http-equiv="refresh" content="10"><title>Agent Talk</title>
    <style>
    body{font:16px system-ui;color:#172541;background:#f6f8fc;margin:3vw}
    div{overflow:auto}table{width:100%;border-collapse:collapse;background:white}
    th,td{padding:.75rem;text-align:left;border-bottom:1px solid #d6deed;white-space:nowrap}
    th{background:#173454;color:white}h2{margin-top:2rem}code{color:#245e75}
    </style><main><h1>Agent Talk</h1>
    <p>All projects · refreshes every 10 seconds. Exit 0 does not prove acceptance.</p>
    <h2>By project, execution profile and prompt</h2>
    #{table(~w(Project Profile Stage Digest Attempts Finished Zero Mean-ms Assessed Verified), groups)}
    <h2>Latest 100 attempts</h2><p>Missing results include interrupted attempts.</p>
    #{table(~w(Project Profile Stage Digest Started-UTC Elapsed-ms Exit Outcome), Enum.map(recent, &List.delete_at(&1, 2)))}
    </main></html>
    """
  end

  defp table(headers, rows) do
    titles = Enum.map_join(headers, &"<th>#{&1}</th>")
    body = Enum.map_join(rows, fn row -> "<tr>" <> Enum.map_join(row, &cell/1) <> "</tr>" end)
    "<div><table><thead><tr>#{titles}</tr></thead><tbody>#{body}</tbody></table></div>"
  end

  defp cell(nil), do: "<td>—</td>"

  defp cell(<<prefix::binary-size(12), _::binary-size(52)>> = digest),
    do:
      "<td><code title='#{Plug.HTML.html_escape(digest)}'>#{Plug.HTML.html_escape(prefix)}</code></td>"

  defp cell(value), do: "<td>#{Plug.HTML.html_escape(to_string(value))}</td>"
end
