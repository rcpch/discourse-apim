import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";

export class ApimUsername {
  @tracked value;
  @tracked saving = false;
  @tracked failed = false;

  constructor(username) {
    this.value = username;
  }

  @action
  updateValue(event) {
    this.value = event.target.value;
  }
}
