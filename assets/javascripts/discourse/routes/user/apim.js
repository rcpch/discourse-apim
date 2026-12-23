import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";
import { t } from "../../lib/apim.js";

export default class UserApimRoute extends DiscourseRoute {
  async model() {
    const query = { username: this.modelFor("user").username };
    return { query, data: await ajax("/apim/keys.json", { data: query }) };
  }

  titleToken() {
    return t("title");
  }
}
