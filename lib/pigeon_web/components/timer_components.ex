defmodule PigeonWeb.TimerComponents do
  @moduledoc "Texts for timer pages (spec 012). Only words for what `Clock` found."
  use Phoenix.Component

  @types %{arrival: "захід", power_on: "⚡ світло увімкнули", clock_check: "звірка годинника"}

  def type_label(type), do: Map.fetch!(@types, type)

  @doc "A clock anomaly from `Pigeon.Scoring.Clock.anomalies/1` in words."
  def anomaly_text({:unverified_segment, _segment, power_on_seq}),
    do: "Після вимкнення світла (seq #{power_on_seq}) годинник не звіряли: час заходів невідомий."

  def anomaly_text({:inconsistent_checks, _segment, seqs}),
    do:
      "Звірки годинника #{Enum.map_join(seqs, ", ", &"seq #{&1}")} не збігаються між собою (> 1 с)."

  def anomaly_text({:check_mismatch, 0, seq}),
    do:
      "Звірка seq #{seq} показала інший час ще до першого вимкнення світла, коли годинник мав бути точним."

  def anomaly_text({:gap_in_seq, a, b}),
    do: "Пропущено події між seq #{a} і seq #{b}: вони ще не надійшли або втрачені."
end
