import Component from "@glimmer/component";
import ReviewableCreatedBy from "discourse/components/reviewable/created-by";
import getURL from "discourse/lib/get-url";
import { PENDING } from "discourse/models/reviewable";
import { formatNumber, t } from "../../lib/apim.js";
import { describeLimits } from "../apim/plans.gjs";

const PlanLimits = <template>
  <p>{{@plan.name}}</p>
  {{#each (describeLimits @plan) as |limit|}}
    <p class="apim-note">{{limit}}</p>
  {{/each}}
</template>;

// What your team needs to know to answer a customer who's asked for a different plan
export default class ReviewableApimPlanRequest extends Component {
  get waiting() {
    return this.args.reviewable.status === PENDING;
  }

  // null if it's what the customer's called, as groups often are
  get organisation() {
    const { customer, organisation } = this.args.reviewable;
    return organisation === customer ? null : organisation;
  }

  // Once it's been answered, the key might be on the new one
  get from() {
    const { plan_now, payload } = this.args.reviewable;
    return (this.waiting && plan_now) || { name: payload.current_plan };
  }

  // It could have been deleted in Azure since
  get to() {
    const { wanted_plan, payload } = this.args.reviewable;
    return wanted_plan ?? { name: payload.plan };
  }

  get payment() {
    const { agreed } = this.args.reviewable;
    return this.waiting && ["paying", "free"].includes(agreed)
      ? t(`plan_request.review.${agreed}`)
      : null;
  }

  <template>
    <div class="review-item__meta-content apim-plan-review">
      {{#if @reviewable.customer}}
        <div class="review-item__meta-label">
          {{t "dashboard.columns.customer"}}
        </div>
        <div class="review-item__meta-value">
          <a
            href={{getURL @reviewable.dashboard_path}}
          >{{@reviewable.customer}}</a>
        </div>
      {{/if}}

      {{#if this.organisation}}
        <div class="review-item__meta-label">
          {{t "dashboard.details.organisation"}}
        </div>
        <div class="review-item__meta-value">{{this.organisation}}</div>
      {{/if}}

      <div class="review-item__meta-label">
        {{t "plan_request.review.asked_by"}}
      </div>
      <div class="review-item__meta-value">
        <ReviewableCreatedBy @user={{@reviewable.created_by}} />
      </div>

      <div class="review-item__meta-label">
        {{t "plan_request.review.from"}}
      </div>
      <div class="review-item__meta-value">
        <PlanLimits @plan={{this.from}} />
      </div>

      <div class="review-item__meta-label">{{t "plan_request.review.to"}}</div>
      <div class="review-item__meta-value">
        <PlanLimits @plan={{this.to}} />
        {{#if this.payment}}
          <p class="apim-note">{{this.payment}}</p>
        {{/if}}
      </div>

      <div class="review-item__meta-label">
        {{t "plan_request.review.reason"}}
      </div>
      <div class="review-item__meta-value apim-about__purpose">
        {{~@reviewable.payload.reason~}}
      </div>

      {{#if @reviewable.purpose}}
        <div class="review-item__meta-label">
          {{t "dashboard.details.purpose"}}
        </div>
        <div class="review-item__meta-value apim-about__purpose">
          {{~@reviewable.purpose~}}
        </div>
      {{/if}}

      {{#if @reviewable.customer}}
        <div class="review-item__meta-label">
          {{t "dashboard.columns.calls"}}
        </div>
        <div class="review-item__meta-value">
          {{formatNumber @reviewable.calls}}
        </div>
      {{/if}}
    </div>

    {{yield}}
  </template>
}
