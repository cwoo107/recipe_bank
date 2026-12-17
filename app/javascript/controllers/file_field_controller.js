import { Controller } from "@hotwired/stimulus"

// Shows the chosen file's name beside a custom-labelled file button. Browsers
// don't allow the native button's "Choose File" text to be changed, so the
// real input is visually hidden and its own name display goes with it.
export default class extends Controller {
  static targets = ["input", "name"]
  static values = { empty: { type: String, default: "No file chosen" } }

  connect() {
    this.update()
  }

  update() {
    this.nameTarget.textContent = this.inputTarget.files[0]?.name || this.emptyValue
  }
}
