defmodule AgentTalk.HistoryPageTest do
  use ExUnit.Case
  alias AgentTalk.{History, Server}
  setup {Fixture, :scratch}
  defp request(path), do: Plug.Test.conn(:get, "http://localhost" <> path)
  defp get(path), do: Server.call(request(path), [])

  test "plan evidence remains text and links the failed check", %{tmp_dir: root} do
    File.cd!(root, fn ->
      plan = %{
        project: "<demo>",
        spec: "mvp",
        id: "story",
        revision: "<revision>",
        files: %{"<stack>" => "<source>"},
        workflows: %{"w" => %{}},
        tasks: %{"w.t" => %{}}
      }

      run = History.start_plan!(root, plan)

      result = fn ->
        %{
          status: "completed",
          verdict: "ERR",
          ms: 384_937,
          input_tokens: 36_420,
          output: "ERR\n<summary>",
          approval_wait_ms: 0,
          trace: "<trace>",
          diff: <<255>>
        }
      end

      id = History.record_plan!(root, run, "w", "t", %{}, result)

      retry =
        History.record_plan!(
          root,
          run,
          "w",
          "t",
          %{trigger: id, prompts: ["<prompt>"], assembled: "input"},
          result
        )

      html = get("/attempts/#{retry}").resp_body

      for value <- ~w(demo revision stack source trace prompt),
          do: assert(html =~ "&lt;#{value}&gt;")

      assert html =~ ~s(href="/ui/attempts/#{id}")
      assert html =~ "Binary data"
      assert html =~ ~s(<p class="result-summary">ERR &lt;summary&gt;</p>)
      assert html =~ ~s(title="384937 ms">6m 24s</span>)
      assert html =~ "<dd>36,420</dd>"
      assert html =~ ~r|<dt>Approval wait \[ms\]</dt>\s*<dd>0</dd>|
      assert html =~ "<pre><code>&lt;revision&gt;</code></pre>"
    end)
  end

  test "empty, local read only, escaped list and evidence", %{tmp_dir: root} do
    File.cd!(root, fn ->
      assert get("/attempts").resp_body =~ "No attempts"
      refute File.exists?(".agent-talk.sqlite3")

      History.record!(root, "<w>", "&t", %{}, %{"command" => ["mise"]}, fn ->
        {"completed", 1, "<reason>", "<script>" <> <<0, 255>>, 2, "<file>"}
      end)

      for path <- ["/attempts", "/attempts/1"] do
        conn = request(path)

        for bad <- [
              %{conn | method: "POST"},
              %{conn | remote_ip: {10, 0, 0, 2}},
              %{conn | host: "bad"},
              %{conn | req_headers: [{"host", "bad"}]}
            ],
            do: assert(Server.call(bad, []).status == 404)

        page = get(path)
        assert Plug.Conn.get_resp_header(page, "cache-control") == ["no-store"]
        assert page.resp_body =~ "&lt;w&gt;.&amp;t"
        assert page.resp_body == get(path).resp_body
      end

      for id <- ["", "0", "-1", "01", "2", "1.0", "abc", String.duplicate("9", 100)],
          do: assert(get("/attempts/" <> id).status == 404)

      html = get("/attempts/1").resp_body
      assert String.valid?(html) and not String.contains?(html, <<0>>)
      assert html =~ "&lt;script&gt;" and html =~ "&lt;file&gt;" and html =~ "&lt;reason&gt;"
      assert html =~ "<details" and html =~ ~s(href="/ui/attempts")
    end)
  end
end
