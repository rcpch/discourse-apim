import Route from "@ember/routing/route";
import { action } from '@ember/object';
import { ajax } from "discourse/lib/ajax";
import { ApimCredential } from "../../lib/apim-credential";
import { ApimUsername } from "../../lib/apim-username";

export default class GroupApimRoute extends Route {
  async model() {
    const { name } = this.modelFor("group");
    const { api_keys, username } = await ajax(`/apim/groups/${name}`);

    const credentials = api_keys.map(params => new ApimCredential(params));

    return {
      name,
      credentials,
      // Only returned for admins - gates the username editor
      username: username ? new ApimUsername(username) : null
    };
  }

  @action
  refreshModel() {
    this.refresh()
  }
}
