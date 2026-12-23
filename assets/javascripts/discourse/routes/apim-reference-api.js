import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";

export default class ApimReferenceApiRoute extends DiscourseRoute {
  model({ api }) {
    return ajax("/apim/apis.json", { data: { api } });
  }

  titleToken() {
    return this.currentModel.name;
  }
}
