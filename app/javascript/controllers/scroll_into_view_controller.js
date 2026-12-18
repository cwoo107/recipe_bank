import { Controller } from "@hotwired/stimulus"

// Scrolls its element into view when it connects — e.g. today's day on the
// mobile meal plan. Skipped when the element is hidden (display: none, like
// the sm:hidden mobile list on desktop) so wider layouts don't jump.
export default class extends Controller {
    connect() {
        if (this.element.offsetParent === null) return

        requestAnimationFrame(() => {
            this.element.scrollIntoView({ block: "start", behavior: "instant" })
        })
    }
}
