import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";
import { t } from "../lib/apim.js";

export default class ApimUsageRoute extends DiscourseRoute {
  @service a11y;

  queryParams = { period: { refreshModel: true } };

  model({ period }) {
    return ajax("/apim/usage.json", { data: { period } });
  }

  // Choosing another year or month changes the whole page, which screen readers don't say
  afterModel({ period }, { from, to }) {
    if (from?.name === to.name) {
      this.a11y.announce(t("usage_report.heading", { period: period.name }));
    }
  }

  titleToken() {
    return t("usage_report.title");
  }
}
