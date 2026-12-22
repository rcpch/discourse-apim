import { fn } from "@ember/helper";
import RouteTemplate from "ember-route-template";
import ApimCredential from "../../components/apim-credential";
import ApimUsername from "../../components/apim-username";

export default RouteTemplate(
  <template>
    <div class="user-content apim" id="user-content">
      {{#if @model.username}}
        <ApimUsername
          @username={{@model.username}}
          @save={{@controller.saveApimUsername}}
        />
      {{/if}}
      {{#each @model.credentials as |credential|}}
        <ApimCredential
          @credential={{credential}}
          @showApiKey={{fn @controller.showApiKey credential.product}}
          @showUsageThisYear={{fn @controller.showUsageThisYear credential.product}}
          @createApiKey={{fn @controller.createApiKey credential.product}}
        />
      {{/each}}
    </div>
  </template>
);
