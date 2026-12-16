import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
    static targets = ["form"]

    toggleCheck(event) {
        // A light tick in the iOS / Android app; a no-op in the browser.
        window.RubyNative?.haptic("selection")
        this.formTarget.requestSubmit()
    }
}
