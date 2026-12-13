defmodule PigeonWeb.Layouts do
  @moduledoc """
  This module holds layouts and related functionality
  used by your application.
  """
  use PigeonWeb, :html

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  @doc """
  Renders your app layout.

  This function is typically invoked from every template,
  and it often contains your application menu, sidebar,
  or similar.

  ## Examples

      <Layouts.app flash={@flash}>
        <h1>Content</h1>
      </Layouts.app>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://phoenix.hexdocs.pm/scopes.html)"

  slot :inner_block, required: true

  attr :active, :atom, default: :races, doc: "the active navigation item"

  def app(assigns) do
    assigns = assign(assigns, :nav, nav())

    ~H"""
    <div class="shell">
      <aside id="sidebar" class="sidebar" aria-label="Головне меню">
        <.link
          navigate={~p"/ui/races"}
          class="brand"
          data-tip="Клуб поштових голубів"
        >
          <.ring_mark />
          <span class="brand-text">
            <span class="brand-name">Голубиний клуб</span>
            <span class="brand-sub">сезон наживо</span>
          </span>
        </.link>

        <nav class="nav">
          <.link
            :for={{key, label, icon, path} <- @nav}
            navigate={path}
            id={"nav-#{key}"}
            class="nav-item"
            aria-current={if @active == key, do: "page"}
            data-tip={label}
          >
            <.icon name={icon} class="nav-icon" />
            <span class="nav-label">{label}</span>
          </.link>
        </nav>

        <div class="sidebar-foot">
          <div class="live" data-tip="Оновлюється наживо">
            <span class="live-dot" aria-hidden="true"></span>
            <span class="live-label">наживо</span>
          </div>
          <.theme_toggle />
          <button
            type="button"
            class="collapse-btn"
            data-sidebar-toggle
            data-tip="Згорнути / розгорнути меню"
            aria-label="Згорнути або розгорнути меню"
          >
            <.icon name="hero-chevron-double-left-micro" class="size-4 collapse-icon" />
            <span class="nav-label">Згорнути</span>
          </button>
        </div>

        <div
          class="sidebar-resize"
          data-sidebar-resize
          role="separator"
          aria-orientation="vertical"
          aria-label="Ширина меню"
          tabindex="0"
        >
        </div>
      </aside>

      <main class="content">
        <div class="page">
          {render_slot(@inner_block)}
        </div>
      </main>
    </div>

    <.flash_group flash={@flash} />
    """
  end

  defp nav do
    [
      {:races, "Перегони", "hero-trophy", ~p"/ui/races"},
      {:timers, "Таймери", "hero-clock", ~p"/ui/timers"},
      {:birds, "Птахи", "hero-tag", ~p"/ui/birds"},
      {:events, "Журнал", "hero-queue-list", ~p"/ui/events"}
    ]
  end

  @doc "The leg ring: the club's mark."
  def ring_mark(assigns) do
    ~H"""
    <svg class="ring-mark" viewBox="0 0 40 40" aria-hidden="true">
      <defs>
        <linearGradient id="sheen" x1="0" y1="0" x2="1" y2="1">
          <stop offset="0" stop-color="var(--sheen-a)" />
          <stop offset="1" stop-color="var(--sheen-b)" />
        </linearGradient>
      </defs>
      <ellipse cx="20" cy="13" rx="13" ry="6" fill="none" stroke="url(#sheen)" stroke-width="3" />
      <path
        d="M7 13v13c0 3.3 5.8 6 13 6s13-2.7 13-6V13"
        fill="none"
        stroke="url(#sheen)"
        stroke-width="3"
      />
      <path d="M13 24h14M15 28h10" stroke="currentColor" stroke-width="1.6" opacity=".55" />
    </svg>
    """
  end

  @doc """
  Tabs that switch a page between lists; each tab is a patch link, so the
  chosen tab lives in the URL. `tabs` are `{key, label, count, path}`.
  """
  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :tabs, :list, required: true
  attr :active, :atom, required: true

  def tabs(assigns) do
    ~H"""
    <nav id={@id} class="page-tabs" role="tablist" aria-label={@label}>
      <.link
        :for={{key, label, count, path} <- @tabs}
        id={"#{@id}-#{key}"}
        patch={path}
        replace
        role="tab"
        aria-selected={to_string(key == @active)}
        class="page-tab"
      >
        <span>{label}</span>
        <span :if={count} class="page-tab-count">{count}</span>
      </.link>
    </nav>
    """
  end

  @doc """
  The top of a page: breadcrumbs, title, a short line under it, the time of
  the last update and optional actions.
  """
  attr :title, :string, required: true
  attr :crumbs, :list, default: [], doc: "[{label, path}]"
  attr :updated_at, DateTime, default: nil
  attr :id, :string, default: "page-header"
  slot :subtitle
  slot :actions

  def page_header(assigns) do
    ~H"""
    <header class="page-header" id={@id}>
      <nav :if={@crumbs != []} class="crumbs" aria-label="Шлях">
        <%= for {label, path} <- @crumbs do %>
          <.link navigate={path}>{label}</.link>
          <.icon name="hero-chevron-right-micro" class="size-3.5 opacity-50" />
        <% end %>
        <span aria-current="page">{@title}</span>
      </nav>
      <div class="page-title-row">
        <h1 class="page-title">{@title}</h1>
        <div class="page-actions">
          {render_slot(@actions)}
          <span
            :if={@updated_at}
            class="updated"
            title="Час останнього оновлення даних"
          >
            <span class="live-dot" aria-hidden="true"></span>
            оновлено о {PigeonWeb.Format.local_time(@updated_at)}
          </span>
        </div>
      </div>
      <p :if={@subtitle != []} class="page-sub">{render_slot(@subtitle)}</p>
    </header>
    """
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title="We can't find the internet"
        phx-disconnected={
          show(".phx-client-error #client-error")
          |> JS.remove_attribute("hidden", to: ".phx-client-error #client-error")
        }
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        Attempting to reconnect
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title="Something went wrong!"
        phx-disconnected={
          show(".phx-server-error #server-error")
          |> JS.remove_attribute("hidden", to: ".phx-server-error #server-error")
        }
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        Attempting to reconnect
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end

  @doc """
  Provides dark vs light theme toggle based on themes defined in app.css.

  See <head> in root.html.heex which applies the theme before page load.
  """
  def theme_toggle(assigns) do
    ~H"""
    <div class="theme" role="group" aria-label="Тема">
      <button
        :for={
          {theme, icon, label} <- [
            {"system", "hero-computer-desktop-micro", "Як у системі"},
            {"light", "hero-sun-micro", "Світла"},
            {"dark", "hero-moon-micro", "Темна"}
          ]
        }
        type="button"
        class="theme-btn"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme={theme}
        data-tip={label}
        aria-label={label}
      >
        <.icon name={icon} class="size-4" />
      </button>
    </div>
    """
  end
end
