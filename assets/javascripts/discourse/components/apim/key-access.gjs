import Component from "@glimmer/component";
import getURL from "discourse/lib/get-url";
import { explainLeak, formatDate, t } from "../../lib/apim.js";
import ApimConnection from "./connection.gjs";
import ApimKeySecret from "./key-secret.gjs";
import { describeLimits } from "./plans.gjs";

// The key itself, why it might need replacing, and how to use it
export default class ApimKeyAccess extends Component {
  get leaked() {
    return explainLeak("key", this.args.apiKey);
  }

  get notice() {
    const { kind, overdue, created_at, due_on } = this.args.apiKey.notice;

    return t(`notice.${overdue ? "overdue" : kind}`, {
      date: formatDate(due_on ?? created_at),
    });
  }

  // Once we've replaced it, their systems don't work until they've put the new one in
  get isUrgent() {
    const { kind, overdue } = this.args.apiKey.notice;
    return overdue || kind === "replaced";
  }

  get ownersOnly() {
    const { apiKey, owner } = this.args;
    return apiKey.notice.kind === "replacement_due" && !owner.can_manage;
  }

  // Their spare stops working when they start, and some people use that one
  get checkFirst() {
    const { apiKey, owner } = this.args;
    return (
      apiKey.notice.new_spare && owner.can_manage && !apiKey.replacing_since
    );
  }

  get private() {
    return t("key.private", { name: this.args.owner.title });
  }

  get reference() {
    return t("key.reference", { reference: this.args.apiKey.reference });
  }

  <template>
    <div class="apim-key__secret">
      {{#if this.leaked}}
        <p class="apim-advice {{if @apiKey.leaked.seen '--needs-attention'}}">
          {{~this.leaked~}}
        </p>
      {{/if}}

      {{#if @apiKey.notice}}
        <div
          class="apim-advice apim-key-notice
            {{if this.isUrgent '--needs-attention'}}"
          data-notice={{@apiKey.notice.kind}}
        >
          <p>{{this.notice}}</p>
          <p class="apim-quote">{{@apiKey.notice.reason}}</p>
          {{#if this.ownersOnly}}
            <p>{{t "notice.owners_only"}}</p>
          {{/if}}
          {{#if this.checkFirst}}
            <p>{{t "notice.check_first"}}</p>
          {{/if}}
        </div>
      {{/if}}

      {{#if @apiKey.can_reveal}}
        <ApimKeySecret
          @apiKey={{@apiKey}}
          @canManage={{@owner.can_manage}}
          @onReplace={{@onReload}}
        />
      {{else}}
        <p class="apim-note">{{this.private}}</p>
      {{/if}}

      {{#if @apiKey.apis}}
        <details class="apim-more">
          <summary class="apim-more__summary">{{t "connect.title"}}</summary>
          {{#each @apiKey.apis as |api|}}
            <h4><a href={{getURL api.path}}>{{api.name}}</a></h4>
            <ApimConnection @api={{api}} />
          {{/each}}
          {{#each (describeLimits @apiKey) as |limit|}}
            <p class="apim-note">{{limit}}</p>
          {{/each}}
          <p class="apim-note">{{this.reference}}</p>
        </details>
      {{/if}}
    </div>
  </template>
}
