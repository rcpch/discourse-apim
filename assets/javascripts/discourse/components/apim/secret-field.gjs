import DCopyButton from "discourse/ui-kit/d-copy-button";
import { t } from "../../lib/apim.js";

export default <template>
  <div class="apim-secret">
    <span class="apim-secret__label">{{@label}}</span>
    {{#if @value}}
      <code class="apim-secret__value">{{@value}}</code>
      <DCopyButton
        @copyClass="btn-default"
        @translatedLabel={{t "key.copy"}}
        @translatedLabelAfterCopy={{t "key.copied"}}
        @value={{@value}}
      />
    {{else}}
      <span class="apim-secret__value --hidden">
        <span aria-hidden="true">••••••••••••••••</span>
        <span class="sr-only">{{t "key.hidden"}}</span>
      </span>
    {{/if}}
  </div>
</template>
