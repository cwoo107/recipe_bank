import { Controller } from "@hotwired/stimulus"

// The feature pages' screenshot, which zooms in on the part each point is
// about (static_pages/_feature_tour). Points are picked by hovering, tapping
// or tabbing to them; on narrower screens, where the points scroll by under
// the screenshot, scrolling picks them too.
//
// Each point's data-focus is "x y width": the spot's top-left corner and its
// width, as percentages of the screenshot. data-phone-focus is the same for
// the phone-sized screenshot, on pages that have one.
export default class extends Controller {
    static targets = ["stage", "lens", "item"]

    connect() {
        this.phone = matchMedia("(max-width: 639px)")
        this.stacked = matchMedia("(max-width: 1023px)")
        this.overview()

        this.resizes = new ResizeObserver(() => this.zoom())
        this.resizes.observe(this.stageTarget)
        this.resizes.observe(this.lensTarget)

        this.scrolls = new IntersectionObserver(entries => {
            if (!this.stacked.matches) return
            const entry = entries.find(entry => entry.isIntersecting)
            if (entry) this.activate(entry.target)
        }, { rootMargin: "-60% 0px -35% 0px" })
        this.itemTargets.forEach(item => this.scrolls.observe(item))
    }

    disconnect() {
        this.resizes.disconnect()
        this.scrolls.disconnect()
    }

    show({ currentTarget }) {
        this.activate(currentTarget)
    }

    hover(event) {
        if (event.pointerType === "mouse" && !this.stacked.matches) this.activate(event.currentTarget)
    }

    // Back out to the whole screenshot.
    overview() {
        this.activate(null)
    }

    activate(active) {
        this.active = active
        this.itemTargets.forEach(item => {
            item.toggleAttribute("data-active", item === active)
            item.querySelector("button")?.setAttribute("aria-pressed", item === active)
        })
        active?.toggleAttribute("data-seen", true)
        this.stageTarget.toggleAttribute("data-zoomed", !!active)
        this.zoom()
    }

    zoom() {
        const { focus, phoneFocus } = this.active?.dataset || {}
        const spot = (this.phone.matches && phoneFocus) || focus || "0 0 100"
        const [x, y, width] = spot.split(" ").map(Number)
        const zoom = 100 / width

        // Never past the screenshot's bottom edge.
        const visible = 100 * this.stageTarget.clientHeight / ((this.lensTarget.offsetHeight || Infinity) * zoom)
        const style = this.lensTarget.style
        style.setProperty("--zoom", zoom)
        style.setProperty("--x", Math.min(x, 100 - width))
        style.setProperty("--y", Math.max(0, Math.min(y, 100 - visible)))
    }
}
