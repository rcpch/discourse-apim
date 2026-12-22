import Controller from "@ember/controller";
import { action } from '@ember/object';
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";

export default class UserApimController extends Controller {
  @action
  async createApiKey(product) {
    const { username } = this.model.user;

    try {
      await ajax(`/apim/users/${username}/products/${product}`, {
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
    const { username } = this.model.user;

    let primaryKey;

    try {
      ({ primaryKey } = await ajax(`/apim/users/${username}/products/${product}/showCredentials`, {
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
      credential.usageThisYear = await ajax(`/apim/users/${this.model.user.username}/products/${product}/usageThisYear`);
    } catch (e) {
      credential.usageThisYearFailed = true;
    } finally {
      credential.loadingUsageThisYear = false;
    }
  }
}

