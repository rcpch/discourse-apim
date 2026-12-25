import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { popupAjaxError } from "discourse/lib/ajax-error";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { describeUnset, t } from "../../lib/apim.js";
import ApimAgreedSelect from "./agreed-select.gjs";

// What one customer has agreed to, saved as soon as it's chosen
export default class ApimAgreement extends Component {
  @service a11y;

  @tracked choice = null;
  @tracked saving = false;
  @tracked saved = false;

  get value() {
    return this.saving ? this.choice : this.args.apiKey.arrangement;
  }

  get label() {
    return t("agreed.label_for", { customer: this.args.apiKey.customer });
  }

  @action
  async choose(choice) {
    this.choice = choice;
    this.saving = true;
    this.saved = false;

    try {
      await this.args.onChoose(this.args.apiKey, choice);
      this.saved = true;
      this.a11y.announce(t("reports.saved"));
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.saving = false;
    }
  }

  <template>
    <div class="apim-agreement">
      <ApimAgreedSelect
        aria-label={{this.label}}
        class="apim-select"
        @onChange={{this.choose}}
        @unset={{describeUnset @apiKey.plan_agreed}}
        @value={{this.value}}
      />
      <span class="apim-saved">
        {{#if this.saved}}{{dIcon "check"}} {{t "reports.saved"}}{{/if}}
      </span>
    </div>
  </template>
}
