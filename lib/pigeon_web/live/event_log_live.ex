defmodule PigeonWeb.EventLogLive do
  @moduledoc """
  `/ui/events` — raw protocol events as they arrived, newest first (spec 014).

  The grid gets the newest page of events once; new events and retries come
  as `push_event("grid:events", %{upsert: rows})`. Older pages load lazily
  when the user scrolls near the end (the grid pushes `"more"`, rows come
  back as `%{append: rows}`), so the page never resends the whole journal (spec 016).
  Search and filters work in the grid; each row expands into its JSON.
  """
  use PigeonWeb, :live_view

  alias Pigeon.Ingest.Notify
  alias PigeonWeb.{Format, Grid, LiveRefresh}

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Notify.subscribe("events")
    page = journal(%{}, limit: page_size())

    {:ok,
     socket
     |> assign(page_title: "Журнал подій", refresh_queued: false, seen_new: 0, seen_dups: 0)
     |> assign(rows: Enum.map(page.results, &row/1), total: Pigeon.Club.count_raw_events!())
     |> assign(newest_at: newest(page.results, nil), loaded: ids(page.results))
     |> assign_page(page)}
  end

  @impl true
  def handle_event("more", _params, %{assigns: %{more?: false}} = socket),
    do: {:noreply, socket}

  def handle_event("more", _params, socket) do
    page = journal(%{}, after: socket.assigns.cursor, limit: page_size())

    {:noreply,
     socket
     |> assign(loaded: MapSet.union(socket.assigns.loaded, ids(page.results)))
     |> assign_page(page)
     |> push_event("grid:events", %{append: Enum.map(page.results, &row/1)})}
  end

  @impl true
  def handle_info({:event_ingested, _}, socket), do: {:noreply, LiveRefresh.queue(socket)}

  def handle_info(:refresh, socket) do
    new = journal(%{"newer_than" => socket.assigns.newest_at}, limit: 500).results

    {:noreply,
     socket
     |> LiveRefresh.done()
     |> assign(total: Pigeon.Club.count_raw_events!())
     |> assign(
       seen_new: socket.assigns.seen_new + length(new),
       newest_at: newest(new, socket.assigns.newest_at),
       loaded: MapSet.union(socket.assigns.loaded, ids(new))
     )
     |> push_rows(new)}
  end

  # A retry adds no row, but it is activity: the row (loaded or not) comes
  # to the page with its new counters and sorts to the top by "Активність".
  def handle_info({:event_duplicate, %{key: key}}, socket) do
    socket = assign(socket, seen_dups: socket.assigns.seen_dups + 1)

    case Pigeon.Club.get_raw_event(key) do
      {:ok, %{id: id} = event} ->
        {:noreply,
         socket
         |> assign(loaded: MapSet.put(socket.assigns.loaded, id))
         |> push_rows([event])}

      _ ->
        {:noreply, socket}
    end
  end

  defp page_size, do: Application.get_env(:pigeon, :journal_page, 300)

  defp push_rows(socket, []), do: socket

  defp push_rows(socket, events),
    do: push_event(socket, "grid:events", %{upsert: Enum.map(events, &row/1)})

  defp journal(filters, page) do
    args =
      for {k, v} <- filters, not is_nil(v), into: %{}, do: {String.to_existing_atom(k), v}

    Pigeon.Club.raw_event_journal!(args, page: page)
  end

  defp assign_page(socket, page) do
    cursor =
      case List.last(page.results) do
        nil -> socket.assigns[:cursor]
        last -> Ash.Resource.get_metadata(last, :keyset)
      end

    assign(socket, cursor: cursor, more?: page.more?)
  end

  defp newest([], fallback), do: fallback
  defp newest([first | _], _), do: first.received_at

  defp ids(events), do: MapSet.new(events, & &1.id)

  @doc false
  def row(e) do
    seq = e.payload["seq"]

    %{
      id: to_string(e.id),
      tone: if(e.conflict_count > 0, do: "warn"),
      x: payload_blocks(e),
      c: %{
        "received" => Grid.time(e.received_at),
        "activity" => Grid.time(e.last_duplicate_at || e.received_at),
        "type" => Grid.cell(e.type, badge: type_tone(e.type)),
        "timer" =>
          if(e.timer_id,
            do:
              Grid.cell(e.timer_id, href: ~p"/ui/timers/#{e.timer_id}", sub: seq && "seq #{seq}"),
            else: Grid.blank()
          ),
        "race" =>
          if(e.race_id,
            do: Grid.cell(e.race_id, href: ~p"/ui/races/#{e.race_id}"),
            else: Grid.blank()
          ),
        "dups" =>
          Grid.num(e.duplicate_count, Format.integer(e.duplicate_count), tip: duplicate_title(e)),
        "conflicts" =>
          if(e.conflict_count > 0,
            do:
              Grid.cell("⚠ #{e.conflict_count} з іншим вмістом",
                badge: :warn,
                sort: e.conflict_count
              ),
            else: Grid.cell("—", sort: 0)
          ),
        "key" => Grid.cell(e.idempotency_key)
      }
    }
  end

  defp payload_blocks(e) do
    [
      %{kind: "code", title: "Подія, як її прийнято", v: Jason.encode!(e.payload, pretty: true)}
      | if(e.last_conflict_payload,
          do: [
            %{
              kind: "code",
              b: "warn",
              title:
                "Останній повтор з тим самим ключем, але іншим вмістом. Не прийнято: перемагає перша версія.",
              v: Jason.encode!(e.last_conflict_payload, pretty: true)
            }
          ],
          else: []
        )
    ]
  end

  defp type_tone("arrival"), do: :ok
  defp type_tone("power_on"), do: :warn
  defp type_tone("clock_check"), do: :info
  defp type_tone("race"), do: :info
  defp type_tone(_), do: :mute

  defp duplicate_title(%{last_duplicate_at: nil}), do: nil
  defp duplicate_title(%{last_duplicate_at: at}), do: "Останній повтор: " <> Format.local(at)

  defp columns do
    [
      Grid.col(:activity, "Активність",
        type: :time,
        width: 200,
        tip: "Коли подія надійшла востаннє, разом із повторами"
      ),
      Grid.col(:received, "Отримано", type: :time, width: 200, tip: "Коли подію прийнято вперше"),
      Grid.col(:type, "Тип", type: :badge, width: 160),
      Grid.col(:timer, "Таймер", type: :mono, width: 160),
      Grid.col(:race, "Перегони", type: :mono, width: 140),
      Grid.col(:dups, "Повторів", type: :num, width: 120),
      Grid.col(:conflicts, "Конфлікти", type: :badge, width: 220),
      Grid.col(:key, "Ключ ідемпотентності", type: :mono, width: 280, hidden: true)
    ]
  end

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :columns, columns())

    ~H"""
    <Layouts.app flash={@flash} active={:events}>
      <Layouts.page_header title="Журнал подій">
        <:actions>
          <span
            id="journal-live"
            class="live-count"
            title="З моменту відкриття сторінки: нові події і повтори вже відомих"
          >
            <span class="live-dot" aria-hidden="true"></span>
            <b>+{Format.integer(@seen_new)}</b>
            {Format.plural(@seen_new, "нова", "нові", "нових")} · <b>{Format.integer(@seen_dups)}</b>
            {Format.plural(@seen_dups, "повтор", "повтори", "повторів")}
          </span>
        </:actions>
      </Layouts.page_header>

      <Grid.grid
        id="events"
        label="Журнал подій"
        file="zhurnal"
        columns={@columns}
        rows={@rows}
        sort={[["activity", "desc"]]}
        lazy="more"
        more={@more?}
        total={@total}
        empty="Подій немає. Їх надсилають таймери і клуб через POST /events."
      />
    </Layouts.app>
    """
  end
end
