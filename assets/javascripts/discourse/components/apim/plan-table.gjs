import { fn } from "@ember/helper";
import DButton from "discourse/ui-kit/d-button";
import { formatNumber, t } from "../../lib/apim.js";
import { describeLimits } from "./plans.gjs";

const limitNote = (plan) =>
  plan.quota_calls
    ? t("dashboard.plans.blocks")
    : plan.guide_calls_per_month
      ? t("dashboard.plans.guide")
      : null;

function signUp(plan) {
  if (!plan.published) {
    return t("dashboard.plans.unpublished");
  }

  if (plan.hidden) {
    return t("dashboard.plans.hidden");
  }

  return t(
    plan.self_service
      ? "dashboard.plans.self_service"
      : "dashboard.plans.by_admin"
  );
}

const editLabel = (plan) => t("dashboard.plans.set", { name: plan.name });

export default <template>
  <section class="apim-plan-table">
    <h2>{{t "dashboard.plans.title"}}</h2>
    <div class="apim-table-container">
      <table class="apim-table --plans">
        <thead>
          <tr>
            <th scope="col">{{t "dashboard.plans.name"}}</th>
            <th class="--calls" scope="col">{{t "dashboard.plans.keys"}}</th>
            {{#if @usageKnown}}
              <th class="--calls" scope="col">{{t "dashboard.plans.calls"}}</th>
            {{/if}}
            <th scope="col">{{t "dashboard.plans.limit"}}</th>
            <th scope="col">{{t "dashboard.plans.sign_up"}}</th>
            {{#if @canManage}}
              <td></td>
            {{/if}}
          </tr>
        </thead>
        <tbody>
          {{#each @plans key="id" as |plan|}}
            <tr data-plan-id={{plan.id}}>
              <td class="--name">{{plan.name}}</td>
              <td class="--calls">
                <span class="apim-table__label">
                  {{t "dashboard.plans.keys"}}
                </span>
                {{formatNumber plan.keys}}
              </td>
              {{#if @usageKnown}}
                <td class="--calls">
                  <span class="apim-table__label">
                    {{t "dashboard.plans.calls"}}
                  </span>
                  {{formatNumber plan.calls}}
                </td>
              {{/if}}
              <td>
                <span class="apim-table__label">
                  {{t "dashboard.plans.limit"}}
                </span>
                <span>
                  {{#each (describeLimits plan) as |limit|}}
                    <span class="apim-table__line">{{limit}}</span>
                  {{else}}
                    {{t "dashboard.plans.none"}}
                  {{/each}}
                  {{#let (limitNote plan) as |note|}}
                    {{#if note}}
                      <span class="apim-table__about">{{note}}</span>
                    {{/if}}
                  {{/let}}
                </span>
              </td>
              <td>
                <span class="apim-table__label">
                  {{t "dashboard.plans.sign_up"}}
                </span>
                {{signUp plan}}
              </td>
              {{#if @canManage}}
                <td class="--edit">
                  <DButton
                    class="btn-default btn-small"
                    @action={{fn @onEdit plan}}
                    @icon="pencil"
                    @translatedAriaLabel={{editLabel plan}}
                    @translatedTitle={{editLabel plan}}
                  />
                </td>
              {{/if}}
            </tr>
          {{/each}}
        </tbody>
      </table>
    </div>
  </section>
</template>
