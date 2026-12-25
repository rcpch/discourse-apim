import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import { focusAfterRender, formatNumber, joinList, t } from "../../lib/apim.js";
import ApimAboutForm from "./about-form.gjs";
import ApimAskForHelp from "./ask-for-help.gjs";

const PERIODS = Object.entries({
  days: 86400,
  hours: 3600,
  minutes: 60,
  seconds: 1,
});

// Such as "a minute", or "every 30 days"
function describePeriod(seconds) {
  // Azure's way of saying it never resets
  if (!seconds) {
    return t("plans.period.total");
  }

  const [unit, length] = PERIODS.find((period) => seconds % period[1] === 0);
  return t(`plans.period.${unit}`, { count: seconds / length });
}

const describeLimit = (calls, seconds) =>
  t("plans.limit", {
    calls: formatNumber(calls),
    period: describePeriod(seconds),
  });

export function describeLimits(plan) {
  const { quota_calls, rate_calls, guide_calls_per_month: guide } = plan;

  return [
    quota_calls && describeLimit(quota_calls, plan.quota_seconds),
    guide &&
      !plan.quota_tracked &&
      t("plans.guide", { calls: formatNumber(guide) }),
    rate_calls && describeLimit(rate_calls, plan.rate_seconds),
  ].filter(Boolean);
}

const apiNames = (plan) => t("plans.apis", { names: joinList(...plan.apis) });

const ABOUT_ID = "apim-about-new";

export default class ApimPlans extends Component {
  @service siteSettings;

  @tracked creating = null;

  // The plan they've chosen, while they say what it's for
  @tracked chosen = null;

  get title() {
    const { owner, hasKeys } = this.args;

    if (hasKeys) {
      return t(owner.is_group ? "plans.give" : "plans.more");
    }

    return t(owner.is_group ? "plans.no_keys_group" : "plans.no_keys");
  }

  get intro() {
    if (!this.args.plans.length) {
      return t("plans.contact");
    }

    return this.args.hasKeys || this.args.owner.is_group
      ? null
      : t("plans.choose");
  }

  get buttonLabel() {
    return this.args.owner.is_group
      ? "discourse_apim.plans.give_key"
      : "discourse_apim.plans.get_key";
  }

  // An admin giving a key to a group might not know what it's for
  get askWhatFor() {
    return (
      this.siteSettings.discourse_apim_ask_purpose && !this.args.owner.is_group
    );
  }

  @action
  async create(plan, details) {
    this.args.onCreate(
      await ajax("/apim/keys.json", {
        type: "POST",
        data: { ...this.args.query, ...details, plan_id: plan.id },
      })
    );
    this.chosen = null;
  }

  @action
  async choose(plan) {
    if (this.askWhatFor) {
      this.chosen = plan.id;
      focusAfterRender(`#${ABOUT_ID} input`);
      return;
    }

    this.creating = plan.id;

    try {
      await this.create(plan);
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.creating = null;
    }
  }

  @action
  cancel(plan) {
    this.chosen = null;
    focusAfterRender(`[data-plan="${plan.id}"] .btn`);
  }

  <template>
    <section class="apim-plans">
      <h3>{{this.title}}</h3>
      {{#if this.intro}}
        <p>{{this.intro}}</p>
      {{/if}}

      <ul class="apim-list">
        {{#each @plans as |plan|}}
          <li class="apim-list__row apim-plan" data-plan={{plan.id}}>
            <div class="apim-plan__about">
              <h4>{{plan.name}}</h4>
              {{#if plan.description}}
                <div class="apim-prose">{{trustHTML plan.description}}</div>
              {{/if}}
              {{#each (describeLimits plan) as |limit|}}
                <p class="apim-note">{{limit}}</p>
              {{/each}}
              {{#if plan.apis}}
                <p class="apim-note">{{apiNames plan}}</p>
              {{/if}}
            </div>
            {{#if (eq this.chosen plan.id)}}
              <ApimAboutForm
                @buttonLabel={{this.buttonLabel}}
                @id={{ABOUT_ID}}
                @onCancel={{fn this.cancel plan}}
                @onSave={{fn this.create plan}}
                @organisation={{@organisation}}
              />
            {{else}}
              <DButton
                class={{if @hasKeys "btn-default" "btn-primary"}}
                @action={{fn this.choose plan}}
                @disabled={{this.creating}}
                @isLoading={{eq this.creating plan.id}}
                @label={{this.buttonLabel}}
              />
            {{/if}}
          </li>
        {{/each}}
      </ul>

      {{#unless @plans.length}}
        <ApimAskForHelp @helpGroup={{@helpGroup}} @owner={{@owner}} />
      {{/unless}}
    </section>
  </template>
}
