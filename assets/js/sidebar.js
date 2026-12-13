// Sidebar: drag to resize, collapse to icons, remember both (spec 016).
// The saved state is applied before the first paint by the script in root.html.heex.
const MIN = 200, MAX = 380
const root = document.documentElement

const setWidth = (w) => {
  const px = Math.round(Math.min(MAX, Math.max(MIN, w)))
  root.style.setProperty("--sidebar-w", `${px}px`)
  return px
}

const toggle = () => {
  const collapsed = root.dataset.sidebar !== "collapsed"
  if (collapsed) root.dataset.sidebar = "collapsed"
  else delete root.dataset.sidebar
  localStorage.setItem("ui:sidebar", collapsed ? "collapsed" : "open")
}

export function installSidebar() {
  document.addEventListener("click", (e) => {
    if (e.target.closest("[data-sidebar-toggle]")) toggle()
    // mark the clicked menu item at once, before the next page arrives
    const item = e.target.closest(".nav-item")
    if (item && !e.metaKey && !e.ctrlKey && !e.shiftKey) {
      document.querySelectorAll(".nav-item[aria-current]").forEach((n) => n.removeAttribute("aria-current"))
      item.setAttribute("aria-current", "page")
    }
  })

  document.addEventListener("keydown", (e) => {
    if ((e.metaKey || e.ctrlKey) && e.key === "\\") { e.preventDefault(); toggle() }
    const handle = e.target.closest?.("[data-sidebar-resize]")
    if (handle && (e.key === "ArrowLeft" || e.key === "ArrowRight")) {
      e.preventDefault()
      const cur = parseInt(getComputedStyle(root).getPropertyValue("--sidebar-w"), 10) || 248
      localStorage.setItem("ui:sidebar-w", setWidth(cur + (e.key === "ArrowRight" ? 16 : -16)))
    }
  })

  document.addEventListener("pointerdown", (e) => {
    const handle = e.target.closest("[data-sidebar-resize]")
    if (!handle || e.button !== 0) return
    e.preventDefault()
    if (root.dataset.sidebar === "collapsed") toggle()
    const aside = handle.closest(".sidebar")
    const left = aside.getBoundingClientRect().left
    handle.setPointerCapture(e.pointerId)
    root.classList.add("is-sidebar-resizing")
    let last = null
    const move = (ev) => { last = setWidth(ev.clientX - left) }
    const up = (ev) => {
      handle.releasePointerCapture(ev.pointerId)
      handle.removeEventListener("pointermove", move)
      handle.removeEventListener("pointerup", up)
      root.classList.remove("is-sidebar-resizing")
      if (last) localStorage.setItem("ui:sidebar-w", last)
    }
    handle.addEventListener("pointermove", move)
    handle.addEventListener("pointerup", up)
  })

  // double click on the edge: back to the default width
  document.addEventListener("dblclick", (e) => {
    if (!e.target.closest("[data-sidebar-resize]")) return
    root.style.removeProperty("--sidebar-w")
    localStorage.removeItem("ui:sidebar-w")
  })
}
