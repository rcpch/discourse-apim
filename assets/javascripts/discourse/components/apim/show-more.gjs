import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DButton from "discourse/ui-kit/d-button";
import { focusAfterRender, t } from "../../lib/apim.js";

const PAGE_SIZE = 25;

// A long list of customers, some at a time
export default class ApimShowMore extends Component {
  @tracked shown = PAGE_SIZE;

  get customers() {
    return this.args.customers.slice(0, this.shown);
  }

  get label() {
    const more = Math.min(this.args.customers.length - this.shown, PAGE_SIZE);
    return more > 0 ? t("dashboard.show_more", { count: more }) : null;
  }

  @action
  showMore() {
    const { key } = this.args.customers[this.shown];
    this.shown += PAGE_SIZE;
    focusAfterRender(`[data-key-id="${key.id}"] .apim-link`);
  }

  <template>
    {{yield this.customers}}
    {{#if this.label}}
      <div>
        <DButton
          class="btn-default"
          @action={{this.showMore}}
          @translatedLabel={{this.label}}
        />
      </div>
    {{/if}}
  </template>
}
