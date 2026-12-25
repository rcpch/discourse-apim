import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";
import { t } from "../lib/apim.js";

export default class ApimApiHealthRoute extends DiscourseRoute {
  model() {
    return ajax("/apim/api-health.json");
  }

  titleToken() {
    return t("api_health.title");
  }
}
