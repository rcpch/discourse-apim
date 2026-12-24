import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";

export default class ApimUsageController extends Controller {
  // Such as 2026 or 2026-11
  @tracked period = null;

  queryParams = ["period"];

  @action
  choosePeriod(period) {
    this.period = period;
  }
}
