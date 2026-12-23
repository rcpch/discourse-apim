import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { action } from "@ember/object";
import { trustHTML } from "@ember/template";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import { formatNumber, t } from "../../lib/apim.js";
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

const apiNames = (plan) => t("plans.apis", { names: plan.apis.join(", ") });

export default class ApimPlans extends Component {
  @tracked creating = null;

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

  @action
  async create(plan) {
    this.creating = plan.id;

    try {
      this.args.onCreate(
        await ajax("/apim/keys.json", {
          type: "POST",
          data: { ...this.args.query, plan: plan.id },
        })
      );
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.creating = null;
    }
  }

  <template>
    <section class="apim-plans">
      <h3>{{this.title}}</h3>
      {{#if this.intro}}
        <p>{{this.intro}}</p>
      {{/if}}

      <ul>
        {{#each @plans as |plan|}}
          <li class="apim-plan" data-plan={{plan.id}}>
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
            <DButton
              class={{if @hasKeys "btn-default" "btn-primary"}}
              @action={{fn this.create plan}}
              @disabled={{this.creating}}
              @isLoading={{eq this.creating plan.id}}
              @label={{this.buttonLabel}}
            />
          </li>
        {{/each}}
      </ul>

      {{#unless @plans.length}}
        <ApimAskForHelp @helpGroup={{@helpGroup}} @owner={{@owner}} />
      {{/unless}}
    </section>
  </template>
}
