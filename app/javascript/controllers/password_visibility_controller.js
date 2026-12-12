import { Controller } from "@hotwired/stimulus"

// The show/hide button inside a password field (shared/_password_field).
// Flips the input between type password and text. Goes back to hidden when
// its form submits and before Turbo caches the page, so a visible password
// isn't offered for saving as plain text or restored from the cache.
export default class extends Controller {
    static targets = ["input", "button", "showIcon", "hideIcon"]

    toggle() {
        this.#render(this.inputTarget.type === "password")
    }

    hide() {
        this.#render(false)
    }

    // Every form's submit reaches here (submit@document) — only ours counts.
    hideOnSubmit(event) {
        if (event.target.contains(this.element)) this.hide()
    }

    #render(visible) {
        this.inputTarget.type = visible ? "text" : "password"
        this.buttonTarget.setAttribute("aria-pressed", visible)
        this.buttonTarget.setAttribute("aria-label", visible ? "Hide password" : "Show password")
        this.showIconTarget.classList.toggle("hidden", visible)
        this.hideIconTarget.classList.toggle("hidden", !visible)
    }
}
