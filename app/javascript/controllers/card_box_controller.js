import { Controller } from "@hotwired/stimulus"

// The home page's box of feature cards. The cards stack up by themselves
// while scrolling (position: sticky); this makes their tabs work, by
// scrolling to where that card is on top.
export default class extends Controller {
    static targets = ["card"]

    pull({ currentTarget }) {
        this.scrollTo(this.cardTargets.find(card => card.contains(currentTarget)))
    }

    // Tabbing to a link on a covered card brings that card up.
    focus({ target }) {
        if (target.matches("a:focus-visible")) this.pull({ currentTarget: target })
    }

    // A stuck card reports where it's stuck, not where it belongs, so add up
    // the cards before it instead.
    scrollTo(card) {
        const before = this.cardTargets.slice(0, this.cardTargets.indexOf(card))
        const top = [...before, card].reduce((sum, c) => sum + parseFloat(getComputedStyle(c).marginTop), 0)
            + before.reduce((sum, c) => sum + c.offsetHeight, 0)
        const calm = matchMedia("(prefers-reduced-motion: reduce)").matches

        window.scrollTo({
            top: window.scrollY + this.element.getBoundingClientRect().top + top - parseFloat(getComputedStyle(card).top),
            behavior: calm ? "auto" : "smooth"
        })
    }
}
