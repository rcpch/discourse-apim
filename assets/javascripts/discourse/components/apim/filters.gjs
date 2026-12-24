import { fn } from "@ember/helper";
import DButton from "discourse/ui-kit/d-button";
import { t } from "../../lib/apim.js";

// Which of a list to show, with how many there are of each
export default <template>
  <div
    aria-label={{t "dashboard.filters.label"}}
    class="apim-filters"
    role="group"
  >
    {{#each @filters key="id" as |filter|}}
      <DButton
        class="btn-small {{if filter.selected 'btn-primary' 'btn-default'}}"
        data-filter={{filter.id}}
        @action={{fn @onChoose filter.id}}
        @ariaPressed={{filter.selected}}
        @translatedLabel={{filter.label}}
      />
    {{/each}}
  </div>
</template>
