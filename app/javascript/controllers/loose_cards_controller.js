import { Controller } from "@hotwired/stimulus"

// Cards on the marketing pages that can be picked up and moved around, the
// way chores and to-dos can in the app (static_pages/_loose_cards). Just for
// fun: nothing is saved. They stay inside the nearest [data-loose-cards-area].
export default class extends Controller {
    static targets = ["card"]

    pickUp(event) {
        if (event.button !== 0 || this.held) return
        event.preventDefault()

        const card = event.currentTarget
        const [x, y] = this.offsetOf(card)
        const box = card.getBoundingClientRect()
        const area = (this.element.closest("[data-loose-cards-area]") || this.element).getBoundingClientRect()

        this.held = {
            card, x, y,
            startX: event.clientX,
            startY: event.clientY,
            left: area.left - box.left, right: area.right - box.right,
            top: area.top - box.top, bottom: area.bottom - box.bottom
        }
        card.setPointerCapture(event.pointerId)
        card.style.zIndex = this.topmost = (this.topmost || this.cardTargets.length) + 1
        card.toggleAttribute("data-held", true)
    }

    move(event) {
        if (event.currentTarget !== this.held?.card) return

        const { card, x, y, startX, startY, left, right, top, bottom } = this.held
        const dx = Math.min(Math.max(event.clientX - startX, left), right)
        const dy = Math.min(Math.max(event.clientY - startY, top), bottom)
        card.style.translate = `${x + dx}px ${y + dy}px`
    }

    // Also when a touch turns out to be a scroll (pointercancel).
    drop(event) {
        if (event.currentTarget !== this.held?.card) return

        this.held.card.removeAttribute("data-held")
        this.held.card.style.rotate = `${(Math.random() * 12 - 6).toFixed(1)}deg`
        this.held = null
    }

    offsetOf(card) {
        const [x = 0, y = 0] = (card.style.translate || "").split(" ").map(parseFloat)
        return [x || 0, y || 0]
    }
}
