import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import { formatDate, t } from "../../lib/apim.js";

const about = ({ username, plan, created_at }) =>
  t("plan_request.asked", { username, plan, date: formatDate(created_at) });

// For your team, about a customer who's waiting to hear if their key can move to another plan
export default <template>
  <div class="apim-advice apim-plan-request" ...attributes>
    <p>{{about @request}}</p>
    <p class="apim-quote">{{@request.reason}}</p>
    {{#if @request.path}}
      <div class="apim-actions">
        <DButton
          class="btn-default btn-small"
          @href={{getURL @request.path}}
          @label="discourse_apim.plan_request.answer"
        />
      </div>
    {{/if}}
  </div>
</template>
