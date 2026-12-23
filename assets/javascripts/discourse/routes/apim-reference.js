import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";
import { t } from "../lib/apim.js";

export default class ApimReferenceRoute extends DiscourseRoute {
  @service router;

  model() {
    return ajax("/apim/apis.json");
  }

  // There's no need for a list of one
  afterModel({ apis }) {
    if (apis.length === 1) {
      this.router.replaceWith("apim-reference-api", apis[0].id);
    }
  }

  titleToken() {
    return t("reference.title");
  }
}
