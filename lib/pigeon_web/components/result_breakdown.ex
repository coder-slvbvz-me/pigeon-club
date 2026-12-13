defmodule PigeonWeb.ResultBreakdown do
  @moduledoc """
  Where a bird's result comes from (spec 011), as nested blocks of a grid
  row (spec 016): every arrival with the reason it was counted or ignored,
  the clock correction, the ring chain and the speed formula with the
  numbers filled in. Only shows what `Pigeon.Scoring` returned.
  """
  use PigeonWeb, :verified_routes

  import PigeonWeb.RaceComponents, only: [reason_text: 1, status_label: 1, status_tone: 1]

  alias PigeonWeb.{Format, Grid}

  @notes %{
    counted: {"зараховано", "ok"},
    before_release: {"до випуску — не враховується", "mute"},
    repeat: {"повторний захід — враховується лише перший", "mute"},
    unknown_time: {"час невідомий: світло вимикали, звірки годинника ще немає", "bad"},
    not_first: {"міг бути не першим: раніше є захід з невідомим часом", "warn"}
  }

  @doc "Nested blocks for a ranked or unranked bird from `Scoring.Result`."
  def blocks(bird, release_at) do
    [facts(bird, release_at), arrivals(bird), conclusion(bird)]
    |> Enum.reject(&is_nil/1)
  end

  defp facts(bird, release_at) do
    %{
      kind: "kv",
      items: [
        %{l: "Птах", c: Grid.cell("історія сезону", href: ~p"/ui/birds/#{bird.ring}")},
        %{l: "Голубʼятня", c: Grid.cell(bird.loft_id)},
        %{
          l: "Відстань",
          c:
            Grid.cell(
              if(bird.distance_m,
                do: Format.integer(bird.distance_m) <> " м",
                else: "немає в перегонах"
              )
            )
        },
        %{l: "Випуск", c: Grid.time(release_at)}
      ]
    }
  end

  defp arrivals(%{arrivals: []}),
    do: %{kind: "note", v: "Таймери не надсилали заходів цього птаха."}

  defp arrivals(bird) do
    %{
      kind: "table",
      title: "Усі заходи птаха в цих перегонах",
      cols: [
        %{k: "timer", l: "Таймер · seq"},
        %{k: "ring", l: "Кільце"},
        %{k: "clock", l: "Годинник таймера"},
        %{k: "true", l: "Справжній час"},
        %{k: "note", l: "Висновок"}
      ],
      rows: Enum.map(bird.arrivals, &arrival_row/1)
    }
  end

  defp arrival_row(a) do
    {note, tone} = Map.fetch!(@notes, a.note)

    %{
      id: "arrival-#{a.timer_id}-#{a.seq}",
      em: a.counted?,
      c: %{
        "timer" => Grid.cell("#{a.timer_id} · ##{a.seq}", href: ~p"/ui/timers/#{a.timer_id}"),
        "ring" => Grid.cell(Enum.join(a.ring_chain, " → ")),
        "clock" => Grid.cell(Format.clock(a.clock)),
        "true" =>
          a.true_time
          |> Grid.time(approx: a.clock_status == :corrected)
          |> Map.merge(clock_note(a)),
        "note" => Grid.cell(note, badge: tone)
      }
    }
  end

  defp clock_note(%{clock_status: :corrected} = a),
    do: %{
      sub:
        "світло вимкнули (power_on ##{a.power_on_seq}), годинник звірено (clock_check ##{a.check_seq}), поправка #{Format.offset(a.offset_us)}"
    }

  defp clock_note(%{clock_status: :unverified} = a),
    do: %{sub: "світло вимкнули (power_on ##{a.power_on_seq}), звірки ще немає"}

  defp clock_note(_), do: %{}

  defp conclusion(%{speed: speed} = bird) when not is_nil(speed) do
    %{
      kind: "formula",
      id: "formula-#{bird.ring}",
      v:
        "Швидкість = відстань ÷ хвилини польоту = #{Format.integer(bird.distance_m)} м ÷ (#{Format.seconds(bird.flight_us)} с ÷ 60) =",
      strong: Format.speed(speed),
      sub: "округлення до сотих, половина — вгору"
    }
  end

  defp conclusion(%{reason: reason}) when not is_nil(reason) do
    %{
      kind: "note",
      b: status_tone(reason),
      badge: status_label(reason),
      v: reason_text(reason)
    }
  end

  defp conclusion(_), do: nil
end
