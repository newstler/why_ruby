import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["menu"]

  connect() {
    this.close()
    window.addEventListener("pointerdown", this.rememberPress)
  }

  disconnect() {
    window.removeEventListener("pointerdown", this.rememberPress)
  }

  toggle() {
    if (this.menuTarget.classList.contains("hidden")) {
      this.open()
    } else {
      this.close()
    }
  }

  open() {
    this.menuTarget.classList.remove("hidden")
  }

  close() {
    this.menuTarget.classList.add("hidden")
  }

  // Selecting text can start in the menu and end outside it, which the browser
  // reports as a click outside. Where the press began is what counts.
  rememberPress = (event) => {
    this.pressedInside = this.element.contains(event.target)
  }

  hide(event) {
    if (!this.element.contains(event.target) && !this.pressedInside) {
      this.close()
    }
    this.pressedInside = false
  }
} 