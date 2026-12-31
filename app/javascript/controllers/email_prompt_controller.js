import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  dismiss() {
    document.cookie = "email_prompt_dismissed=1; max-age=7776000; path=/; SameSite=Lax"
    this.element.remove()
  }
}
