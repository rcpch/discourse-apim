import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";
import { t } from "../lib/apim.js";

export default class ApimFollowUpRoute extends DiscourseRoute {
  model() {
    return ajax("/apim/follow-ups.json");
  }

  titleToken() {
    return t("follow_up.title");
  }
}
