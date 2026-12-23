import Controller from "@ember/controller";
import { action } from '@ember/object';
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";

export default class UserApimController extends Controller {
  @action
  async saveApimUsername() {
    const username = this.model.username;

    username.saving = true;
    username.failed = false;

    try {
      await ajax(`/apim/groups/${this.model.name}/username`, {
        method: 'PUT',
        data: { username: username.value }
      });

      // refresh so the credentials list reflects the APIM user we've just linked
      this.send("refreshModel");
    } catch (e) {
      username.failed = true;
    } finally {
      username.saving = false;
    }
  }

  @action
  async createApiKey(product) {
    try {
      await ajax(`/apim/groups/${this.model.name}/products/${product}`, {
        method: 'POST'
      });
    } catch (error) {
      popupAjaxError(error);
      return;
    }

    // apparently I have to send an action here rather than just getting the router and calling refresh
    // aren't javascript frameworks wonderful they really make life easy
    this.send("refreshModel");
  }

  @action
  async showApiKey(product) {
    let primaryKey;

    try {
      ({ primaryKey } = await ajax(`/apim/groups/${this.model.name}/products/${product}/showCredentials`, {
        method: 'POST'
      }));
    } catch (error) {
      popupAjaxError(error);
      return;
    }

    const credential = this.model.credentials.find(c => c.product === product);
    credential.apiKey = primaryKey;
  }

  @action
  async showUsageThisYear(product) {
    const credential = this.model.credentials.find(credential => credential.product === product);

    credential.loadingUsageThisYear = true;
    credential.usageThisYearFailed = false;

    try {
      credential.usageThisYear = await ajax(`/apim/groups/${this.model.name}/products/${product}/usageThisYear`);
    } catch (e) {
      credential.usageThisYearFailed = true;
    } finally {
      credential.loadingUsageThisYear = false;
    }
  }
}

