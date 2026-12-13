defmodule PigeonWeb.Grid do
  @moduledoc """
  The data grid used by every table in the UI (spec 016).

  The server prepares ready-to-show cells: display text, a sort/filter key,
  links, badge tones. `assets/js/grid.js` (hook `DataGrid`) only orders,
  filters, virtualises and exports them — the UI computes nothing (DESIGN §1).

  Columns: `col(key, label, opts)`; cells: `cell(text, opts)`, `time/2`,
  `num/3`. Rows are `%{id: ..., c: %{key => cell}}`, optionally with
  `tone: "warn" | "bad"` and `href` (where a click on the row leads).

  Grids with thousands of rows (the journal) send `rows` once and then
  `push_event(socket, "grid:" <> id, %{upsert: rows} | %{append: rows})`.
  """
  use Phoenix.Component

  alias PigeonWeb.Format

  attr :id, :string, required: true
  attr :label, :string, required: true, doc: "accessible name and Excel sheet name"
  attr :columns, :list, required: true
  attr :rows, :list, required: true
  attr :sort, :list, default: [], doc: ~s(default sort, e.g. [["place", "asc"]])
  attr :empty, :string, default: "Даних поки немає."
  attr :file, :string, default: nil, doc: "file name for the Excel export"
  attr :class, :string, default: nil
  attr :open, :list, default: [], doc: "ids of rows shown expanded (e.g. from the URL)"

  attr :lazy, :string,
    default: nil,
    doc:
      "event pushed when the user scrolls near the end; the reply rows come as `%{append: rows}`"

  attr :more, :boolean, default: false, doc: "whether the server has more rows for `lazy`"

  attr :total, :integer,
    default: nil,
    doc: "how many rows exist in all (for lazy grids, where only some are loaded)"

  def grid(assigns) do
    ~H"""
    <div
      id={@id}
      class={["dg", @class]}
      phx-hook="DataGrid"
      role="region"
      aria-label={@label}
      data-label={@label}
      data-file={@file || @id}
      data-columns={Jason.encode!(@columns)}
      data-rows={Jason.encode!(@rows)}
      data-sort={Jason.encode!(@sort)}
      data-empty={@empty}
      data-open={Jason.encode!(@open)}
      data-lazy={@lazy}
      data-more={@lazy && to_string(@more)}
      data-total={@total}
    >
      <div id={"#{@id}-ui"} phx-update="ignore" class="dg-ui">
        <div class="dg-skeleton" aria-hidden="true">
          <div :for={_ <- 1..min(max(length(@rows), 3), 8)} class="dg-skeleton-row"></div>
        </div>
      </div>
    </div>
    """
  end

  @doc """
  A column. Options:
    * `:type` — `:text` (default), `:num`, `:ring`, `:badge`, `:time`, `:place`, `:mono`
    * `:width` — px; `:filter` — `:text`, `:select`, `:range` (default by type)
    * `:hidden` — hidden until chosen in «Колонки»; `:align` — `:right`
  """
  def col(key, label, opts \\ []) do
    type = Keyword.get(opts, :type, :text)

    %{
      k: to_string(key),
      l: label,
      t: type,
      w: Keyword.get(opts, :width, default_width(type)),
      a: if(Keyword.get(opts, :align, align(type)) == :right, do: "r", else: "l"),
      f: Keyword.get(opts, :filter, default_filter(type)),
      hide: Keyword.get(opts, :hidden, false),
      tip: Keyword.get(opts, :tip)
    }
    |> compact()
  end

  defp default_width(:num), do: 120
  defp default_width(:place), do: 84
  defp default_width(:time), do: 190
  defp default_width(:badge), do: 160
  defp default_width(:ring), do: 170
  defp default_width(_), do: 160

  defp align(type) when type in [:num, :place], do: :right
  defp align(_), do: :left

  defp default_filter(type) when type in [:num, :place], do: :range
  defp default_filter(:badge), do: :select
  defp default_filter(_), do: :text

  @doc """
  A cell. Options: `:sort` (sort/filter key, defaults to the text), `:href`,
  `:nav` (`:patch` or `:navigate`, default `:navigate`), `:badge` (tone:
  `:ok`, `:warn`, `:bad`, `:info`, `:mute`), `:tip`, `:sub` (second line), `:export` (value for Excel instead of the text or number),
  `:bar` (0..1, drawn under numbers), `:mono`.
  """
  def cell(text, opts \\ []) do
    %{
      v: to_text(text),
      s: Keyword.get(opts, :sort),
      h: Keyword.get(opts, :href),
      nav: if(Keyword.has_key?(opts, :href), do: to_string(Keyword.get(opts, :nav, :navigate))),
      b: opts |> Keyword.get(:badge) |> to_text_or_nil(),
      tt: Keyword.get(opts, :tip),
      sub: Keyword.get(opts, :sub),
      bar: Keyword.get(opts, :bar),
      e: Keyword.get(opts, :export)
    }
    |> compact()
  end

  @doc "An empty cell (sorts last)."
  def blank, do: %{v: "—"}

  @doc "Time in club zone; date and time are shown on two weights, UTC in the tooltip."
  def time(at, opts \\ [])
  def time(nil, _opts), do: blank()

  def time(%DateTime{} = at, opts) do
    prefix = if Keyword.get(opts, :approx, false), do: "≈ ", else: ""
    full = Format.local(at)
    # `same_day: other` drops the date when it is the day of `other` (e.g. the release)
    shown =
      with %DateTime{} = other <- opts[:same_day],
           true <- day(other) == day(at) do
        Format.local_time(at)
      else
        _ -> full
      end

    cell(prefix <> shown,
      sort: DateTime.to_unix(at, :microsecond),
      export: prefix <> full,
      tip: Keyword.get(opts, :tip, full <> " · UTC " <> Format.utc(at))
    )
  end

  defp day(at), do: at |> Format.local() |> String.slice(0, 10)

  @doc "A number with its display text; `nil` is an empty cell."
  def num(value, text, opts \\ [])
  def num(nil, _text, _opts), do: blank()
  def num(value, text, opts), do: cell(text, Keyword.put(opts, :sort, sort_number(value)))

  defp sort_number(%Decimal{} = d), do: Decimal.to_float(d)
  defp sort_number(n) when is_number(n), do: n

  defp to_text(nil), do: "—"
  defp to_text(t) when is_binary(t), do: t
  defp to_text(t), do: to_string(t)

  defp to_text_or_nil(nil), do: nil
  defp to_text_or_nil(t), do: to_string(t)

  defp compact(map), do: map |> Enum.reject(fn {_, v} -> is_nil(v) end) |> Map.new()
end
