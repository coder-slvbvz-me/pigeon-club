defmodule PigeonWeb.GridHelpers do
  @moduledoc """
  Reads what a `PigeonWeb.Grid` sends to the browser (spec 016): the rows
  are JSON in `data-rows`, drawn by the `DataGrid` hook, so LiveView tests
  check the data, not the drawn markup.
  """
  import Phoenix.LiveViewTest

  @doc "All rows of grid `id` as maps with string keys."
  def grid_rows(view, id) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("##{id}")
    |> LazyHTML.attribute("data-rows")
    |> case do
      [json] -> Jason.decode!(json)
      [] -> raise "no grid ##{id} on the page"
    end
  end

  @doc "The row with `row_id`, or nil."
  def grid_row(view, id, row_id), do: Enum.find(grid_rows(view, id), &(&1["id"] == row_id))

  @doc "Ids of the rows, in the order the server sent them."
  def grid_ids(view, id), do: view |> grid_rows(id) |> Enum.map(& &1["id"])

  @doc "Display text of a cell."
  def cell(row, key), do: get_in(row, ["c", key, "v"])

  @doc "All text of a row's nested blocks, for `=~` checks."
  def nested_text(row), do: row |> Map.get("x", []) |> text()

  defp text(m) when is_map(m), do: m |> Map.values() |> text()
  defp text(l) when is_list(l), do: Enum.map_join(l, " ", &text/1)
  defp text(s) when is_binary(s), do: s
  defp text(_), do: ""
end
