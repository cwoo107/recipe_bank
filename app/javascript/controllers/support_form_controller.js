import { Controller } from "@hotwired/stimulus"

// The support form (support_requests/_form): shows the two bug-report
// prompts only while "Report a bug" is the chosen topic. Without JavaScript
// they're simply always there.
export default class extends Controller {
    static targets = ["bugFields"]

    connect() {
        this.toggle()
    }

    toggle() {
        const topic = this.element.querySelector("input[name='support_request[topic]']:checked")
        this.bugFieldsTarget.hidden = topic?.value !== "bug"
    }
}
