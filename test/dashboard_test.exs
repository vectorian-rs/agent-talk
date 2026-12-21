defmodule AgentTalk.DashboardTest do
  use ExUnit.Case
  alias Exqlite.Sqlite3, as: DB

  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    db = Path.join(dir, "history.sqlite3")
    start_supervised!({AgentTalk.Store, db})

    server =
      start_supervised!(
        {Bandit,
         plug:
           {AgentTalk.Web,
            %{
              token_hash: :crypto.strong_rand_bytes(32),
              csrf_key: :crypto.strong_rand_bytes(32),
              projects: %{"p1" => %{}}
            }},
         ip: {127, 0, 0, 1},
         port: 0,
         startup_log: false}
      )

    {:ok, {_, port}} = ThousandIsland.listener_info(server)
    %{url: "http://127.0.0.1:#{port}", db: db}
  end

  defp get(ctx, path, headers \\ []) do
    request = {String.to_charlist(ctx.url <> path), headers}
    {:ok, {{_, code, _}, headers, body}} = :httpc.request(:get, request, [], body_format: :binary)
    {code, Map.new(headers), body}
  end

  test "independent pages and local assets keep the API and other files off limits", ctx do
    for path <- ["/", "/runs"] do
      assert {200, headers, body} = get(ctx, path)
      assert headers[~c"cache-control"] == ~c"no-store"
      assert to_string(headers[~c"content-security-policy"]) =~ "default-src 'none'"
      assert body =~ "No attempts yet"
      assert body =~ ~s(href="/runs")
      assert body =~ ~s(href="/assets/dashboard.css")
      refute body =~ "<script"
      assert {403, _, _} = get(ctx, path, [{~c"origin", ~c"https://example.test"}])
    end

    assert {200, _, css} = get(ctx, "/assets/dashboard.css")
    fonts = Regex.scan(~r{url\("(/assets/[^"\s]+\.woff2)"\)}, css)
    assert length(fonts) == 3

    for [_, path] <- fonts do
      assert {200, _, "wOF2" <> _} = get(ctx, path, [{~c"origin", to_charlist(ctx.url)}])
      assert {403, _, _} = get(ctx, path, [{~c"origin", ~c"https://example.test"}])
    end

    for path <- [
          "/runs/123",
          "/attempts/123",
          "/assets/other",
          "/assets/../schemas/report-v1.schema.json"
        ] do
      assert {401, _, _} = get(ctx, path)
    end

    assert {403, _, _} = get(ctx, "/attempts/123", [{~c"origin", to_charlist(ctx.url)}])

    for query <- ["state=invalid", "page=0", "page=1x", "project=%3Cscript%3E", "project=%FF"] do
      assert {400, _, _} = get(ctx, "/runs?" <> query)
    end
  end

  test "project history keeps legacy attempts without details across pages", ctx do
    {:ok, db} = DB.open(ctx.db)

    :ok =
      DB.execute(db, """
      WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i < 101)
      INSERT INTO attempts SELECT printf('%032d',i),'p1','old','label','build',NULL,0,NULL,0,NULL FROM n;
      """)

    :ok = DB.close(db)
    path = "/projects/p1/history"
    assert {200, _, first} = get(ctx, path)
    assert first =~ ~s(href="#{path}?page=2")
    assert {200, _, last} = get(ctx, path <> "?page=2")
    review = "/review/" <> String.pad_leading("1", 32, "0")
    assert last =~ review and last =~ "Unknown"
    assert {200, _, details} = get(ctx, review)
    assert details =~ "Ordered components unknown"
    assert details =~ "Estimated USD: Unknown"
  end

  test "history filters before paging and only renders escaped summary fields", ctx do
    {:ok, db} = DB.open(ctx.db)

    :ok =
      DB.execute(db, """
      WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i < 101)
      INSERT INTO attempts SELECT 'hidden-'||i,'p1','profile-'||i,'hidden-task','build',NULL,0,45,0,'verified' FROM n;
      INSERT INTO attempts VALUES ('hidden-102','p1','<bad>','hidden-task',NULL,NULL,0,200,NULL,NULL);
      INSERT INTO attempts VALUES ('hidden-103','p2','other','hidden-task',NULL,NULL,0,32,7,'failed');
      """)

    :ok = DB.close(db)
    assert {200, _, overview} = get(ctx, "/")
    assert overview =~ "&lt;bad&gt;"
    assert overview =~ "<dt>Attempts</dt><dd>103</dd>"
    assert overview =~ "<dt>Finished</dt><dd>102</dd>"
    assert overview =~ "<dt>Assessed</dt><dd>102</dd>"
    assert overview =~ "<dt>Verified</dt><dd>101</dd>"
    assert overview =~ "<td>45 ms</td>"
    refute overview =~ "<td>200 ms</td><td>0</td><td>0</td>"
    assert {200, _, history} = get(ctx, "/runs")
    assert history =~ "&lt;bad&gt;"
    assert history =~ "Failed"
    assert length(Regex.scan(~r/data-state=/, history)) == 100
    query = "/runs?project=p1&state=finished"
    assert {200, _, first} = get(ctx, query)
    assert first =~ "profile-101<"
    refute first =~ "profile-1<"
    refute first =~ "&lt;bad&gt;"
    refute first =~ "other<"
    assert first =~ ~s(href="/runs?project=p1&amp;state=finished&amp;page=2")
    assert {200, _, last} = get(ctx, query <> "&page=2")
    assert last =~ "profile-1<"
    refute last =~ "profile-2<"
    assert {200, _, empty} = get(ctx, "/runs?state=running")
    assert empty =~ "No matching attempts"

    for page <- [overview, history, first, last] do
      refute page =~ "hidden-"
      refute page =~ "<bad>"
    end
  end
end
