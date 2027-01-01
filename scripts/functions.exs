# Parse source without loading application code. Score source-level def/defp only.
defmodule Functions do
  def read(path) do
    ast = Code.string_to_quoted!(File.read!(path), file: path, token_metadata: true)
    collect(ast, [])
  end

  defp collect({:__block__, _, forms}, scope), do: Enum.flat_map(forms, &collect(&1, scope))

  defp collect({:defmodule, _, [name, [do: body]]}, scope),
    do: collect(body, scope ++ [Macro.to_string(name)])

  defp collect({kind, meta, [head, body]} = clause, scope) when kind in [:def, :defp] do
    {name, _, args} =
      case head do
        {:when, _, [call | _]} -> call
        call -> call
      end

    id = Enum.join(scope ++ [name], ".") <> "/#{length(args || [])}"
    last = meta[:end][:line] || meta[:end_of_expression][:line] || last_line(clause)
    [%{name: id, lines: last - meta[:line] + 1, score: score([head, body], 0)}]
  end

  defp collect(_, _), do: []

  defp last_line(ast) do
    for {_, meta, _} <- Macro.prewalker(ast), is_list(meta), reduce: 0 do
      line -> max(line, meta[:end][:line] || meta[:closing][:line] || meta[:line] || 0)
    end
  end

  # Local cognitive complexity proxy: control flow costs 1 + nesting. Anonymous
  # functions deepen nesting, but their branches belong to the enclosing function.
  defp score({op, _, args}, depth)
       when op in [:if, :unless, :case, :cond, :with, :for, :receive, :try],
       do: 1 + depth + score(args, depth + 1)

  defp score({:fn, _, args}, depth), do: score(args, depth + 1)

  defp score({op, _, args}, depth) when op in [:and, :or, :&&, :||, :when],
    do: 1 + score(args, depth)

  defp score({op, _, args}, depth), do: score(op, depth) + score(args, depth)
  defp score({key, value}, depth), do: score(key, depth) + score(value, depth)
  defp score(list, depth) when is_list(list), do: Enum.sum_by(list, &score(&1, depth))
  defp score(_, _), do: 0
end

Path.wildcard("lib/**/*.ex")
|> Enum.flat_map(fn path -> Enum.map(Functions.read(path), &Map.put(&1, :path, path)) end)
|> JSON.encode!()
|> IO.puts()
