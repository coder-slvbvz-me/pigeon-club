defmodule PigeonWeb.ResultController do
  @moduledoc "`GET /races/:race_id/results` — protocol results (spec 007)."
  use PigeonWeb, :controller

  def show(conn, %{"race_id" => race_id}) do
    case Pigeon.Club.race_results!(race_id) do
      nil -> conn |> put_status(404) |> json(%{errors: ["race #{race_id} is unknown"]})
      result -> json(conn, Pigeon.Scoring.to_protocol(result))
    end
  end
end
