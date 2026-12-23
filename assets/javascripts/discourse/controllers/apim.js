import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";

export default class ApimController extends Controller {
  @tracked key = null;

  // Links to one customer, such as /apim?key=12
  queryParams = ["key"];

  @action
  clearKey() {
    this.key = null;
  }
}
