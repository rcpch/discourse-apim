import { fn } from "@ember/helper";
import RouteTemplate from "ember-route-template";
import ApimCredential from "../components/apim-credential";
import ReportingSubscriptionsList from "../components/reporting-subscriptions-list";

export default RouteTemplate(
  <template>
    <div class="user-content apim" id="user-content">
      {{#each @model.credentials as |credential|}}
        <ApimCredential
          @credential={{credential}}
          @showApiKey={{fn @controller.showApiKey credential.product}}
          @createApiKey={{fn @controller.createApiKey credential.product}}
        />
      {{/each}}
      {{#if @model.showReportingSubscriptions}}
        <div class="reporting-subscriptions">
          <div class="reporting-subscription-title">
            Additional reporting subscriptions (RCPCH administrators only)
          </div>
          API usage through these subscriptions will be assigned to this group.
          <ReportingSubscriptionsList
            @values={{@model.reportingSubscriptions}}
            @onChange={{@controller.setReportingSubscriptions}}
          />
        </div>
      {{/if}}
    </div>
  </template>
);
