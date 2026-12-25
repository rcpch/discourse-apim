import DButton from "discourse/ui-kit/d-button";
import { formatNumber, t } from "../../lib/apim.js";
import { describeLimits } from "./plans.gjs";

function limitNote({ quota_calls, quota_tracked, guide_calls_per_month }) {
  const guide = guide_calls_per_month && !quota_tracked;

  // With both, it wouldn't be clear which one the note was about
  if (!quota_calls === !guide) {
    return null;
  }

  return t(guide ? "dashboard.plans.guide" : "dashboard.plans.blocks");
}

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

const canMoveTo = (plan) => plan.published && !plan.hidden && plan.requestable;
const agreed = (plan) => t(`agreed.${plan.agreed ?? "unknown"}`);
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
            <th scope="col">{{t "agreed.label"}}</th>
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
                <span class="apim-table__label">{{t "agreed.label"}}</span>
                {{agreed plan}}
              </td>
              <td>
                <span class="apim-table__label">
                  {{t "dashboard.plans.sign_up"}}
                </span>
                <span>
                  {{signUp plan}}
                  {{#if (canMoveTo plan)}}
                    <span class="apim-table__about">
                      {{t "dashboard.plans.can_move_to"}}
                    </span>
                  {{/if}}
                </span>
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
