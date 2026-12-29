import { Controller } from "@hotwired/stimulus"

// Submits the form when a field changes (on blur or Enter).
export default class extends Controller {
  save() {
    this.element.requestSubmit()
  }
}
