import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";
import { t } from "../lib/apim.js";

export default class ApimRoute extends DiscourseRoute {
  // So that going back doesn't open the customer they've just closed
  queryParams = { key: { replace: true } };

  model() {
    return ajax("/apim/dashboard.json");
  }

  titleToken() {
    return t("dashboard.title");
  }
}
