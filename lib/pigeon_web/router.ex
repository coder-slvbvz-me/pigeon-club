defmodule PigeonWeb.Router do
  use PigeonWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {PigeonWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug PigeonWeb.CSP
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  # Protocol API (see .claude/docs/IDEA.md)
  scope "/", PigeonWeb do
    pipe_through :api

    get "/health", HealthController, :show
    post "/events", EventController, :create
    get "/races/:race_id/results", ResultController, :show
  end

  scope "/", PigeonWeb do
    pipe_through :browser

    get "/", Redirect, to: "/ui/races"
    get "/ui", Redirect, to: "/ui/races"
  end

  scope "/ui", PigeonWeb do
    pipe_through :browser

    # One live session: moving between pages reuses the open socket (no reload).
    live_session :club do
      live "/races", RaceIndexLive
      live "/races/:race_id", RaceShowLive
      live "/timers", TimerIndexLive
      live "/timers/:timer_id", TimerShowLive
      live "/birds", BirdIndexLive
      live "/birds/:ring", BirdShowLive
      live "/events", EventLogLive
    end
  end
end
