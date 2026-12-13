defmodule PigeonWeb.HealthController do
  use PigeonWeb, :controller

  def show(conn, _params) do
    case Ecto.Adapters.SQL.query(Pigeon.Repo, "SELECT 1", []) do
      {:ok, _} -> json(conn, %{status: "ok"})
      {:error, _} -> conn |> put_status(503) |> json(%{status: "db_unavailable"})
    end
  end
end
