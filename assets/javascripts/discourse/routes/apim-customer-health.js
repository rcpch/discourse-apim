import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";
import { t } from "../lib/apim.js";

export default class ApimCustomerHealthRoute extends DiscourseRoute {
  model() {
    return ajax("/apim/health-report.json");
  }

  titleToken() {
    return t("health.title");
  }
}
