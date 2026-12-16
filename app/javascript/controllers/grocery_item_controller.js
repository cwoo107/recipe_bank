import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
    static targets = ["form", "units"]

    increment(event) {
        event.preventDefault()
        const currentUnits = parseInt(this.unitsTarget.value)
        this.unitsTarget.value = currentUnits + 1
        this.#announceUnits()
        this.submitForm()
    }

    decrement(event) {
        event.preventDefault()
        const currentUnits = parseInt(this.unitsTarget.value)
        if (currentUnits > 1) {
            this.unitsTarget.value = currentUnits - 1
            this.#announceUnits()
            this.submitForm()
        }
    }

    // The quantity's a hidden field, so setting it fires nothing — tell the
    // list's subtotal (grocery_subtotal_controller.js) straight away rather
    // than after the row comes back from the server.
    #announceUnits() {
        this.unitsTarget.dispatchEvent(new Event("input", { bubbles: true }))
    }

    toggleCheck(event) {
        // A tick in the iOS / Android app; nothing on the web, where
        // window.RubyNative is undefined.
        window.RubyNative?.haptic("selection")

        // Store scroll position before submit
        const scrollPosition = window.scrollY

        // Restore scroll after turbo processes the response
        const restoreScroll = () => {
            window.scrollTo(0, scrollPosition)
            document.removeEventListener('turbo:render', restoreScroll)
        }

        document.addEventListener('turbo:render', restoreScroll)

        this.submitForm()
    }

    submitForm() {
        const scrollPosition = window.scrollY

        const restoreScroll = () => {
            window.scrollTo(0, scrollPosition)
            document.removeEventListener('turbo:render', restoreScroll)
        }

        document.addEventListener('turbo:render', restoreScroll)

        this.formTarget.requestSubmit()
    }
}