import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { resettableTracked } from "discourse/lib/tracked-tools";
import {
  ago,
  explainStatus,
  formatNumber,
  joinSentences,
  percentOf,
  t,
  whoAndWhat,
} from "../../lib/apim.js";
import ApimCustomer from "../modal/apim-customer.gjs";
import ApimStatus from "./status.gjs";

const reason = (key) =>
  key.needs_attention ? explainStatus("dashboard.reasons", key) : null;
const usage = ({ calls, rejected, allowance, last_called_at }) =>
  [
    calls &&
      t("customer_summary.calls", {
        calls: formatNumber(calls),
        percent: percentOf(rejected, calls),
      }),
    allowance &&
      t(`customer_summary.${allowance.enforced ? "limit" : "guide"}`, {
        percent: formatNumber(allowance.percent),
        limit: formatNumber(allowance.limit),
      }),
    last_called_at &&
      t("customer_summary.last_call", { ago: ago(last_called_at) }),
  ].filter(Boolean);

// Somebody's keys, for your team to see beside what they've written
export default class ApimCustomerSummary extends Component {
  @service modal;

  @resettableTracked keys = this.args.customer.keys;

  // Until somebody says whose they are
  get likely() {
    return this.args.customer.likely && this.keys.some(({ owner }) => !owner);
  }

  get title() {
    return this.#describe(this.likely ? "likely" : "title");
  }

  get about() {
    const { can_manage, others } = this.args.customer;

    return joinSentences(
      this.likely && this.#describe("likely_about"),
      this.likely && can_manage && this.#describe("likely_manage"),
      others && t("customer_summary.others", { count: others }),
      t("customer_summary.private")
    );
  }

  @action
  open(apiKey) {
    const { can_manage, usage_known } = this.args.customer;

    this.modal.show(ApimCustomer, {
      model: {
        apiKey,
        canManage: can_manage,
        usageKnown: usage_known,
        onUpdate: this.update,
      },
    });
  }

  @action
  update(changed) {
    this.keys = this.keys.map((key) => (key.id === changed.id ? changed : key));
  }

  #describe(name) {
    return t(`customer_summary.${name}`, {
      count: this.keys.length + this.args.customer.others,
    });
  }

  <template>
    <section class="apim-page apim-customer-summary">
      <div class="apim-customer-summary__header">
        <h2 class="apim-small-heading">{{this.title}}</h2>
        <p class="apim-note">{{this.about}}</p>
      </div>
      <ul class="apim-customer-summary__keys">
        {{#each this.keys key="id" as |key|}}
          <li class="apim-customer-summary__key">
            <div class="apim-customer-summary__who">
              <button
                class="apim-link"
                type="button"
                {{on "click" (fn this.open key)}}
              >{{key.customer}}</button>
              <p class="apim-note">{{whoAndWhat key}}</p>
            </div>
            <div>
              <ApimStatus @status={{key.status}} />
              {{#let (reason key) as |text|}}
                {{#if text}}
                  <p class="apim-note">{{text}}</p>
                {{/if}}
              {{/let}}
            </div>
            {{#if @customer.usage_known}}
              <div class="apim-note">
                {{#each (usage key) as |text|}}
                  <p class="apim-customer-summary__figure">{{text}}</p>
                {{/each}}
              </div>
            {{/if}}
          </li>
        {{/each}}
      </ul>
    </section>
  </template>
}
