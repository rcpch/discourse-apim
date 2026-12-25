import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import {
  ago,
  focusAfterRender,
  formatDate,
  formatNumber,
  t,
  whoAndWhat,
} from "../../lib/apim.js";
import ApimCustomer from "../modal/apim-customer.gjs";
import ApimAgreement from "./agreement.gjs";
import ApimFigure from "./figure.gjs";
import ApimFollowUpCustomer from "./follow-up-customer.gjs";
import ApimNote from "./note.gjs";
import ApimShowMore from "./show-more.gjs";
import ApimStaffHeader from "./staff-header.gjs";

// Each customer is listed under the first of their reasons. The server has the same order.
const KINDS = [
  "asked",
  "not_replaced",
  "blocked",
  "over_guide",
  "off_plan",
  "repeat",
  "busier",
];

const until = ({ hidden_until }) =>
  t("follow_up.hidden_until", {
    date: formatDate(hidden_until, { year: "numeric" }),
  });
const restoreLabel = ({ customer }) =>
  t("follow_up.restore_customer", { customer });

// Customers your team might want to talk to, and what's been agreed with each
export default class ApimFollowUp extends Component {
  @service modal;

  @tracked newData = null;

  // What they've changed since the list was made, and how many would be on it now
  @tracked changed = {};
  @tracked newCount = null;

  get data() {
    return this.newData ?? this.args.data;
  }

  get toContact() {
    return this.newCount ?? this.data.customers.length;
  }

  get updated() {
    const { synced_at } = this.data;
    return synced_at ? t("updated", { ago: ago(synced_at) }) : null;
  }

  get groups() {
    return KINDS.map((kind) => ({
      kind,
      title: t(`follow_up.${kind}.title`),
      about: t(`follow_up.${kind}.about`),
      customers: this.data.customers.filter(
        (customer) => customer.kind === kind
      ),
    })).filter(({ customers }) => customers.length);
  }

  get unlimitedNote() {
    const { plans_without_limits: count, can_manage } = this.data;
    return count && can_manage && this.groups.length
      ? t("follow_up.plans_without_limits", { count })
      : null;
  }

  get figures() {
    return this.data.agreed.map(({ id, keys, calls }) => ({
      label: t(`agreed.${id}`),
      calls: formatNumber(calls),
      keys: t("problems.keys", { count: keys, number: formatNumber(keys) }),
    }));
  }

  @action
  latest(apiKey) {
    return this.changed[apiKey.id] ?? apiKey;
  }

  // Leaves everyone where they are, so nothing moves while someone's working down the list
  @action
  async agree(apiKey, arrangement) {
    const key = await ajax(`/apim/dashboard/keys/${apiKey.id}.json`, {
      type: "PUT",
      data: { arrangement: arrangement ?? "" },
    });
    this.changed = { ...this.changed, [key.id]: key };

    const { agreed, customers } = await ajax("/apim/follow-ups.json");
    this.newData = { ...this.data, agreed };
    this.newCount = customers.length;
  }

  show(data) {
    this.newData = data;
    this.changed = {};
    this.newCount = null;
  }

  @action
  async reload() {
    try {
      this.show(await ajax("/apim/follow-ups.json"));
    } catch (error) {
      popupAjaxError(error);
    }
  }

  // They might have just been taken off the list
  @action
  async reloadAfterNote() {
    await this.reload();
    focusAfterRender("#apim-to-contact", { onlyIfLost: true });
  }

  @action
  async restore({ key }) {
    try {
      this.show(
        await ajax(`/apim/follow-ups/${key.id}/restore.json`, { type: "PUT" })
      );
      focusAfterRender(`[data-key-id="${key.id}"] .apim-link`);
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  open(apiKey) {
    this.modal.show(ApimCustomer, {
      model: {
        apiKey,
        canManage: this.data.can_manage,
        usageKnown: this.data.ready,
        onUpdate: this.reload,
        onNote: this.reload,
      },
    });
  }

  <template>
    <div class="apim-page apim-dashboard apim-follow-up">
      <ApimStaffHeader
        @apiProblems={{this.data.api_problems}}
        @toContact={{this.toContact}}
      >
        {{#if this.updated}}
          <span class="apim-note">{{this.updated}}</span>
        {{/if}}
      </ApimStaffHeader>

      <section class="apim-section">
        <div>
          <h2 id="apim-to-contact" tabindex="-1">{{t "follow_up.title"}}</h2>
          {{#if this.groups}}
            <p class="apim-note">{{t "follow_up.about"}}</p>
          {{else}}
            <p class="apim-note">
              {{t (if this.data.ready "follow_up.none" "follow_up.not_ready")}}
            </p>
          {{/if}}
          {{#if this.unlimitedNote}}
            <p class="apim-note">{{this.unlimitedNote}}</p>
          {{/if}}
        </div>

        {{#each this.groups key="kind" as |group|}}
          <div class="apim-follow-up__group" data-kind={{group.kind}}>
            <h3 class="apim-subheading">{{group.title}}</h3>
            <p class="apim-note">{{group.about}}</p>
            <ApimShowMore @customers={{group.customers}} as |customers|>
              <ul class="apim-list apim-follow-up__list">
                {{#each customers key="key.id" as |customer|}}
                  <ApimFollowUpCustomer
                    @apiKey={{this.latest customer.key}}
                    @canManage={{this.data.can_manage}}
                    @customer={{customer}}
                    @onAgree={{this.agree}}
                    @onNote={{this.reloadAfterNote}}
                    @onOpen={{this.open}}
                  />
                {{/each}}
              </ul>
            </ApimShowMore>
          </div>
        {{/each}}
      </section>

      {{#if this.data.ready}}
        <section class="apim-section apim-who-pays">
          <div>
            <h2>{{t "follow_up.paying"}}</h2>
            <p class="apim-note">{{t "follow_up.paying_about"}}</p>
          </div>
          <dl class="apim-figures">
            {{#each this.figures as |figure|}}
              <ApimFigure
                @label={{figure.label}}
                @note={{figure.keys}}
                @value={{figure.calls}}
              />
            {{/each}}
          </dl>

          {{#if this.data.unrecorded}}
            <div>
              <h3 class="apim-subheading">{{t "follow_up.unrecorded"}}</h3>
              <p class="apim-note">
                {{t
                  (if
                    this.data.can_manage
                    "follow_up.unrecorded_choose"
                    "follow_up.unrecorded_about"
                  )
                }}
              </p>
            </div>
            <ApimShowMore @customers={{this.data.unrecorded}} as |customers|>
              <ul class="apim-list">
                {{#each customers key="key.id" as |customer|}}
                  {{#let (this.latest customer.key) as |apiKey|}}
                    <li
                      class="apim-list__row apim-who-pays__customer"
                      data-key-id={{apiKey.id}}
                    >
                      <div>
                        <button
                          class="apim-link"
                          type="button"
                          {{on "click" (fn this.open apiKey)}}
                        >{{apiKey.customer}}</button>
                        <span class="apim-table__about">{{whoAndWhat
                            apiKey
                          }}</span>
                      </div>
                      <div>
                        {{#each customer.reasons as |reason|}}
                          <p>{{reason}}</p>
                        {{/each}}
                      </div>
                      {{#if this.data.can_manage}}
                        <ApimAgreement
                          @apiKey={{apiKey}}
                          @onChoose={{this.agree}}
                        />
                      {{/if}}
                    </li>
                  {{/let}}
                {{/each}}
              </ul>
            </ApimShowMore>
          {{/if}}
        </section>
      {{/if}}

      {{#if this.data.hidden}}
        <section class="apim-section">
          <div>
            <h2>{{t "follow_up.hidden"}}</h2>
            <p class="apim-note">{{t "follow_up.hidden_about"}}</p>
          </div>
          <ApimShowMore @customers={{this.data.hidden}} as |customers|>
            <ul class="apim-list">
              {{#each customers key="key.id" as |customer|}}
                <li
                  class="apim-list__row apim-follow-up__customer"
                  data-key-id={{customer.key.id}}
                >
                  <div class="apim-follow-up__who">
                    <button
                      class="apim-link"
                      type="button"
                      {{on "click" (fn this.open customer.key)}}
                    >{{customer.key.customer}}</button>
                    <span class="apim-table__about">{{until customer}}</span>
                  </div>
                  <div class="apim-follow-up__why">
                    {{#if customer.note}}
                      <ApimNote @note={{customer.note}} @withoutDate={{true}} />
                    {{/if}}
                    <div>
                      <DButton
                        class="btn-default btn-small"
                        @action={{fn this.restore customer}}
                        @label="discourse_apim.follow_up.restore"
                        @translatedAriaLabel={{restoreLabel customer.key}}
                      />
                    </div>
                  </div>
                </li>
              {{/each}}
            </ul>
          </ApimShowMore>
        </section>
      {{/if}}
    </div>
  </template>
}
