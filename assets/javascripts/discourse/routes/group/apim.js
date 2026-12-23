import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";
import { t } from "../../lib/apim.js";

export default class GroupApimRoute extends DiscourseRoute {
  async model() {
    const query = { group_name: this.modelFor("group").name };
    return { query, data: await ajax("/apim/keys.json", { data: query }) };
  }

  titleToken() {
    return t("title");
  }
}
