import { ajax } from "discourse/lib/ajax";
import DiscourseRoute from "discourse/routes/discourse";

export default class ApimReferenceEndpointRoute extends DiscourseRoute {
  model({ api, endpoint }) {
    return ajax("/apim/apis.json", { data: { api, endpoint } });
  }

  titleToken() {
    const { api, name, url_path } = this.currentModel;
    return [api.name, name ?? url_path];
  }
}
